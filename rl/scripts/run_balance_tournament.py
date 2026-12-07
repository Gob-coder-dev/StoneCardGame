#!/usr/bin/env python3
"""Tournoi d'équilibrage Godot avec une politique figée et deux decks par dieu."""

from __future__ import annotations

import argparse
import csv
import hashlib
import io
import json
import os
from collections import defaultdict
from contextlib import ExitStack
from itertools import combinations, product
from pathlib import Path

import torch
import yaml

from samstone_rl.bridge.process_pool import GodotProcessPool
from samstone_rl.decks import DeckCandidate, DeckCatalog, GodotDeckValidator
from samstone_rl.evaluation import (
    BatchedDeckEvaluator,
    EvaluationOpponent,
    MatchStore,
    common_schedule,
)
from samstone_rl.utils.checkpoints import atomic_text, file_checksum
from samstone_rl.utils.run_layout import artifact_path
from samstone_rl.utils.run_lock import RunLock

RL_ROOT = Path(__file__).resolve().parents[1]
RUNS = RL_ROOT / "runs"
REFERENCE = RL_ROOT / "artifacts/02_self_play"
DECK_RUN = RUNS / "03_recherche_decks/approfondie"
LINEUPS = ("impose", "meilleur")


def read_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def write_json(path: Path, value) -> None:
    atomic_text(path, json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False) + "\n")


def strongest_available(
    catalog: DeckCatalog, god: str, deck_runs: list[Path], reference: dict
) -> dict:
    for run in deck_runs:
        gate = artifact_path(run / "reports", f"deck_search_gate_{god}.json")
        state = run / f"state_{god}.json"
        if gate.is_file():
            saved = read_json(gate)
            decks = saved["finalists"]
            status = "finaliste_valide" if saved["passed"] else "finaliste_non_valide"
            source = gate
        elif state.is_file():
            saved = read_json(state)
            decks = [row["candidate"] for row in saved["ranking"]]
            status = f"provisoire_generation_{saved['generation']}"
            source = state
        else:
            continue
        for rank, deck in enumerate(decks, 1):
            ids = deck["stone_ids"]
            if not all(card in catalog.variants for card in ids):
                continue
            candidate = DeckCandidate.build(god, ids, catalog)
            if not catalog.problems(candidate):
                return {
                    "cards": list(candidate.stone_ids),
                    "source": str(source.resolve()),
                    "status": status,
                    "rank": rank,
                }
    return {**reference, "status": "impose_par_defaut"}


def load_roster(catalog: DeckCatalog, config_path: Path, deck_runs: list[Path]) -> dict:
    config = yaml.safe_load(config_path.read_text(encoding="utf-8"))
    imposed = {entry["god"]: entry["deck"] for entry in config["opponents"]}
    if len(imposed) != len(config["opponents"]) or imposed.keys() != set(catalog.gods):
        raise ValueError("la configuration doit fournir exactement un deck impose par dieu")
    roster = {}
    for god in catalog.gods:
        reference = {
            "cards": list(catalog.canonicalize(imposed[god])),
            "source": str(config_path.resolve()),
            "status": "impose",
        }
        roster[god] = {
            "impose": reference,
            "meilleur": strongest_available(catalog, god, deck_runs, reference),
        }
        for deck in roster[god].values():
            deck["cost"] = catalog.cost(deck["cards"])
            deck["family_cards"] = sum(
                catalog.variants[card].affinity == god for card in deck["cards"]
            )
    return roster


def stats(wins: int, draws: int, losses: int) -> dict:
    games = wins + draws + losses
    return {
        "games": games,
        "wins": wins,
        "draws": draws,
        "losses": losses,
        "win_rate": wins / games,
        "loss_rate": losses / games,
        "score": (wins + 0.5 * draws) / games,
    }


def write_report(output: Path, roster: dict, rows: list[dict], combinations_total: int) -> None:
    counts = defaultdict(lambda: [0, 0, 0])
    for row in rows:
        first, second = row["god_a"], row["god_b"]
        results = (row["wins"], row["draws"], row["losses"])
        for god, lineup, outcome in (
            (first, row["lineup_a"], results),
            (second, row["lineup_b"], results[::-1]),
        ):
            groups = [lineup, "ensemble"]
            if row["lineup_a"] == row["lineup_b"]:
                groups.append(f"{lineup}_contre_{lineup}")
            for group in groups:
                for index, value in enumerate(outcome):
                    counts[god, group][index] += value
    by_god = {
        god: {group: stats(*outcome) for (owner, group), outcome in counts.items() if god == owner}
        for god in roster
    }
    buffer = io.StringIO(newline="")
    writer = csv.DictWriter(buffer, fieldnames=list(rows[0]))
    writer.writeheader()
    writer.writerows(rows)
    atomic_text(output / "matchups.csv", buffer.getvalue())
    write_json(
        output / "report.json",
        {
            "complete": len(rows) == combinations_total,
            "completed_matchups": len(rows),
            "total_matchups": combinations_total,
            "games": sum(row["games"] for row in rows),
            "roster": roster,
            "by_god": by_god,
            "matchups": rows,
        },
    )


def play_tournament(catalog, pool, store, args, manifest) -> None:
    roster = manifest["roster"]
    candidates = {
        (god, lineup): catalog.candidate(god, deck["cards"])
        for god, lineups in roster.items()
        for lineup, deck in lineups.items()
    }
    bridge = pool.processes[0]
    GodotDeckValidator(bridge, catalog).require_all_valid(candidates.values())
    write_json(args.output / "manifest.json", manifest)
    opponents = {
        (god, lineup): EvaluationOpponent(
            f"{god}/{candidate.deck_hash}",
            god,
            candidate.stone_ids,
        )
        for (god, lineup), candidate in candidates.items()
    }
    evaluator = BatchedDeckEvaluator(
        pool,
        args.checkpoint,
        tuple(opponents.values()),
        store,
        manifest["engine_checksum"],
        catalog.checksum,
        args.batch_size,
        "cpu",
        action_sample_rate=0.0,
    )
    if evaluator.policy_checksum != manifest["checkpoint_sha256"]:
        raise ValueError("le checkpoint a change pendant la preparation")
    pairs = tuple(combinations(catalog.gods, 2))
    expected_games = 4 * args.games_per_side_order
    total = len(pairs) * len(LINEUPS) ** 2
    rows = []
    for index, (first, second) in enumerate(pairs):
        for a, b in product(LINEUPS, repeat=2):
            candidate = candidates[first, a]
            opponent = opponents[second, b]
            schedule = common_schedule(
                (opponent.opponent_id,),
                args.games_per_side_order,
                args.seed + index * expected_games,
            )
            result = evaluator.evaluate(candidate, schedule)
            keys = {(spec.seed, spec.agent_player, spec.first_player) for spec in schedule}
            records = [
                row
                for row in store.records_for(
                    evaluator.engine_checksum,
                    catalog.checksum,
                    evaluator.policy_checksum,
                    candidate.deck_hash,
                )
                if row.opponent_id == opponent.opponent_id
                and (row.seed, row.agent_player, row.first_player) in keys
            ]
            if len(records) != expected_games:
                raise RuntimeError(
                    f"reprise incomplete pour {first}/{second}: {len(records)} matchs"
                )
            starting = [row for row in records if row.agent_player == row.first_player]
            second_turn = [row for row in records if row.agent_player != row.first_player]
            rows.append(
                {
                    "god_a": first,
                    "lineup_a": a,
                    "god_b": second,
                    "lineup_b": b,
                    **stats(result.wins, result.draws, result.losses),
                    "mean_margin": sum(row.score_candidate - row.score_opponent for row in records)
                    / len(records),
                    "a_win_rate_starting": sum(row.won for row in starting) / len(starting),
                    "a_win_rate_second": sum(row.won for row in second_turn) / len(second_turn),
                    "b_win_rate_starting": sum(not row.won and not row.draw for row in second_turn)
                    / len(second_turn),
                    "b_win_rate_second": sum(not row.won and not row.draw for row in starting)
                    / len(starting),
                }
            )
            write_report(args.output, roster, rows, total)
            print(
                f"{len(rows)}/{total} {first} ({a}) - {second} ({b})"
                f"  {result.wins} V / {result.draws} N / {result.losses} D",
                flush=True,
            )
    metrics = evaluator.metrics_snapshot()
    print(
        f"Tournoi termine : {int(metrics['games_played'])} nouvelles parties,"
        f" {int(metrics['cache_hits'])} resultats repris.",
        flush=True,
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--checkpoint", type=Path, default=REFERENCE / "latest.pt")
    parser.add_argument("--config", type=Path, default=RL_ROOT / "configs/recherche_decks.yaml")
    parser.add_argument(
        "--deck-run", type=Path, action="append", help="sources des decks, par priorite"
    )
    parser.add_argument("--output", type=Path, default=RUNS / "tournoi_equilibrage")
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN"))
    parser.add_argument("--games-per-side-order", type=int, default=100)
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--batch-size", type=int, default=128)
    parser.add_argument("--seed", type=int, default=7600000000)
    args = parser.parse_args()
    if min(args.games_per_side_order, args.workers, args.batch_size) <= 0:
        parser.error("games-per-side-order, workers et batch-size doivent etre positifs")
    args.output = args.output.resolve()
    torch.set_num_threads(1)
    torch.set_num_interop_threads(1)
    args.output.mkdir(parents=True, exist_ok=True)
    with ExitStack() as stack:
        stack.callback(RunLock(args.output).close)
        pool = stack.enter_context(GodotProcessPool(args.workers, godot_path=args.godot))
        bridge = pool.processes[0]
        catalog = DeckCatalog(bridge.deck_catalog())
        oracle = bridge.engine_manifest()
        identity = {
            "version": 1,
            "checkpoint_sha256": file_checksum(args.checkpoint),
            "engine_checksum": hashlib.sha256(
                json.dumps(oracle, sort_keys=True, separators=(",", ":")).encode()
            ).hexdigest(),
            "catalog_checksum": catalog.checksum,
            "seed": args.seed,
            "games_per_side_order": args.games_per_side_order,
        }
        manifest_path = args.output / "manifest.json"
        if manifest_path.exists():
            manifest = read_json(manifest_path)
            if any(manifest.get(key) != value for key, value in identity.items()):
                raise ValueError("ce dossier correspond a un autre tournoi ; utiliser --output")
        else:
            deck_runs = args.deck_run or [DECK_RUN]
            roster = load_roster(catalog, args.config, deck_runs)
            manifest = {**identity, "roster": roster, "oracle": oracle}
        store = stack.enter_context(MatchStore(args.output / "matches.sqlite3"))
        print(f"Rapports : {args.output}", flush=True)
        play_tournament(catalog, pool, store, args, manifest)


if __name__ == "__main__":
    main()
