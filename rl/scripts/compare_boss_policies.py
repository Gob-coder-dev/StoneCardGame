#!/usr/bin/env python3
"""Compare the six specialist policies against their shared initial network."""

import argparse
import hashlib
import json
from contextlib import ExitStack
from pathlib import Path

import torch

from samstone_rl.envs.samstone_env import SamStoneEnv
from samstone_rl.evaluation.tournament import run_tournament
from samstone_rl.models.policy import act_from_info
from samstone_rl.opponents.checkpoint import CheckpointOpponent
from samstone_rl.specialization.roster import BossRoster, require_pilot_source
from samstone_rl.training.self_play_protocol import duel_cases, duel_summary, score_lower_bound
from samstone_rl.utils.checkpoints import atomic_text, file_checksum, load_checkpoint
from samstone_rl.utils.provenance import provenance
from samstone_rl.utils.run_lock import RunLock


def specialist(run, roster, deck, current):
    directory = run / deck.god_id
    status = json.loads((directory / "specialization_status.json").read_text(encoding="utf-8"))
    if status["status"] == "completed":
        name = status["checkpoint"]
    elif status["status"] == "budget_exhausted":
        name = next(
            name for name in ("palier_1.pt", "best.pt", "latest.pt") if (directory / name).is_file()
        )
    else:
        raise ValueError(f"{deck.god_id}: attendre la fin de la spécialisation")
    path = directory / name
    checkpoint = load_checkpoint(path)
    spec = checkpoint["specialization"]
    if (
        any(checkpoint["provenance"][key] != current[key] for key in ("content", "game_rules"))
        or spec["god_id"] != deck.god_id
        or tuple(spec["deck"]) != deck.stone_ids
        or spec["universal_checksum"] != roster.policy_checksum
        or spec["roster_checksum"] != roster.checksum()
    ):
        raise ValueError(f"{deck.god_id}: checkpoint incompatible avec le registre et les règles")
    return path, {**status, "checkpoint": name, "sha256": file_checksum(path)}


def play(env, case, roster, actors):
    left, right = roster.decks[case["left"]], roster.decks[case["right"]]
    env.agent_player = case["player"]
    god = left.god_id if env.agent_player == 1 else right.god_id
    obs, info = env.reset(
        seed=case["seed"],
        options={
            "config": {
                "human_god": left.god_id,
                "ai_god": right.god_id,
                "human_deck": list(left.stone_ids),
                "ai_deck": list(right.stone_ids),
                "first_player": case["first"],
            }
        },
    )
    while "episode" not in info:
        with torch.no_grad():
            action, _, _ = act_from_info(actors[god], obs, info)
        obs, _, _, _, info = env.step(int(action.item()))
    return {"winner": int(info["winner"])}


def summarize(cases, results, scenarios, seed):
    summary = duel_summary(cases, results, scenarios)
    paired = summary.pop("paired_scores")
    summary["score_lower_95"] = score_lower_bound(paired, 0.95, 4000, seed)
    for index, scenario in enumerate(scenarios):
        god = scenario["god"]
        mirror_cases, mirror_results = zip(
            *(
                (case, result)
                for case, result in zip(cases, results, strict=True)
                if case["left"] == case["right"] == index
            ),
            strict=True,
        )
        mirror_summary = duel_summary(mirror_cases, mirror_results, scenarios)
        paired = mirror_summary["paired_scores"]
        summary["by_god"][god]["mirror_score_lower_95"] = score_lower_bound(
            paired, 0.95, 4000, seed + index
        )
    return summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", type=Path, help="dossier de spécialisation des six dieux")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument(
        "--repetitions", type=int, default=16, help="parties par placement et premier joueur"
    )
    parser.add_argument("--workers", type=int, default=8)
    parser.add_argument("--seed", type=int, default=9137000000000)
    args = parser.parse_args()
    if min(args.repetitions, args.workers) < 1:
        parser.error("--repetitions et --workers doivent être positifs")

    roster = BossRoster.load(args.run / "boss_roster.json")
    reference = Path(roster.self_play_checkpoint)
    require_pilot_source(load_checkpoint(reference))
    if file_checksum(reference) != roster.policy_checksum:
        raise ValueError("le checkpoint généraliste a changé depuis la spécialisation")

    torch.set_num_threads(1)
    universal = CheckpointOpponent(reference)
    current = provenance()
    actors, checkpoints = {}, {}
    for deck in roster.decks:
        path, details = specialist(args.run, roster, deck, current)
        actors[deck.god_id] = CheckpointOpponent(path).model
        checkpoints[deck.god_id] = details

    cases = duel_cases(len(roster.decks), args.repetitions, args.seed)
    args.output.mkdir(parents=True, exist_ok=True)
    with ExitStack() as stack:
        stack.callback(RunLock(args.output).close)
        environments = []
        for _ in range(min(args.workers, len(cases))):
            env = SamStoneEnv(opponent=universal, tactical_features=True)
            stack.callback(env.close)
            environments.append(env)
        with environments[0].bridge:
            manifest = environments[0].bridge.engine_manifest()
        engine = hashlib.sha256(
            json.dumps(manifest, sort_keys=True, separators=(",", ":")).encode()
        ).hexdigest()
        if engine != roster.engine_checksum:
            raise ValueError("l'arbitre Godot ne correspond plus à la spécialisation")
        identity = dict(
            protocol="generaliste_specialistes_v1",
            roster=roster.to_dict(),
            engine=manifest,
            checkpoints=checkpoints,
            seed=args.seed,
            repetitions=args.repetitions,
        )
        print(f"Tournoi Godot: {len(cases)} parties", flush=True)
        results = run_tournament(
            cases,
            environments,
            lambda env, case: play(env, case, roster, actors),
            args.output,
            identity,
        )
        summary = summarize(
            cases, results, [{"god": deck.god_id} for deck in roster.decks], args.seed
        )
        atomic_text(
            args.output / "rapport.json",
            json.dumps(
                {
                    "perspective": "specialists",
                    "protocol": identity,
                    "results": summary,
                },
                ensure_ascii=False,
                indent=2,
            ),
        )
        print(f"Score spécialistes: {summary['score']:.1%}")
        print(f"Rapport: {args.output / 'rapport.json'}")


if __name__ == "__main__":
    main()
