#!/usr/bin/env python3
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

import torch
import yaml

from samstone_rl.bridge.godot_process import GodotProcess
from samstone_rl.bridge.process_pool import GodotProcessPool
from samstone_rl.decks import DeckCatalog, GodotDeckValidator
from samstone_rl.decks.generator import DeckGenerator
from samstone_rl.evaluation import (
    BatchedDeckEvaluator,
    EvaluationOpponent,
    MatchStore,
    common_schedule,
)
from samstone_rl.evaluation.deck_search_gate import DeckSearchGate, write_gate_result
from samstone_rl.evaluation.reporting import write_deck_search_report
from samstone_rl.observability import RunTracker, build_run_manifest
from samstone_rl.training.deck_evolution import (
    DeckEvolution,
    EvolutionConfig,
    EvolutionStateStore,
    RankedCandidate,
)
from samstone_rl.utils.certification import require_certified
from samstone_rl.utils.checkpoints import file_checksum, load_checkpoint
from samstone_rl.utils.provenance import provenance


def main() -> int:
    parser = argparse.ArgumentParser(description="Recherche évolutionnaire de decks SamStone.")
    parser.add_argument("god_id")
    parser.add_argument("checkpoint", type=Path)
    parser.add_argument(
        "--config",
        type=Path,
        default=Path(__file__).resolve().parents[1] / "configs" / "recherche_decks.yaml",
    )
    parser.add_argument("--godot")
    parser.add_argument(
        "--quick", action="store_true", help="presélection courte pour un tournoi pilote"
    )
    parser.add_argument(
        "--reevaluate", action="store_true", help="evaluer les decks sans evolution"
    )
    parser.add_argument(
        "--seed-finalists",
        type=Path,
        help="proposer les decks d'un ancien rapport comme candidats, avec une nouvelle evaluation",
    )
    parser.add_argument(
        "--output",
        type=Path,
        help="dossier de run; utiliser un dossier distinct pour chaque politique",
    )
    admission = parser.add_mutually_exclusive_group()
    admission.add_argument(
        "--pilot",
        action="store_true",
        help="autorise un essai technique avant validation complète de le self-play",
    )
    admission.add_argument(
        "--accept-self-play-report",
        type=Path,
        help="accepte explicitement le candidat d'un rapport de promotion pour cette recherche",
    )
    args = parser.parse_args()
    if args.quick and (not args.pilot or args.reevaluate):
        parser.error("--quick exige --pilot et une recherche de decks")
    config_path = args.config.resolve()
    config = yaml.safe_load(config_path.read_text(encoding="utf-8"))
    if args.quick:
        torch.set_num_threads(1)
        torch.set_num_interop_threads(1)
        config["output_dir"] = f"{config['output_dir']}_quick"
        config.setdefault("parallel", {}).update(workers=8, batch_size=128)
        config.setdefault("monitoring", {})["tensorboard"] = False
        config.setdefault("telemetry", {})["action_sample_rate"] = 0.0
        config["evolution"].update(
            population_size=12,
            elites=2,
            crossover_children=2,
            strong_mutations=3,
            random_immigrants=5,
            generations=1,
            minimum_family_cards=4,
            family_immigrants=[4, 5, 6, 7, 8],
        )
        config["evolution_by_god"] = {}
        config["evaluation"].update(
            short_games_per_side_order=1,
            medium_games_per_side_order=2,
            final_games_per_side_order=4,
            medium_finalists=5,
            final_finalists=2,
        )
    checkpoint = load_checkpoint(args.checkpoint)
    self_play_completed = bool(checkpoint.get("self_play", {}).get("completed", False))
    current = provenance()
    acceptance = None
    if args.accept_self_play_report:
        acceptance = json.loads(args.accept_self_play_report.read_text(encoding="utf-8"))
        recorded = checkpoint.get("provenance", {})
        game_contract = ("schema", "content", "game_rules", "feature_schema")
        if (
            acceptance.get("protocol") != "champion_v1"
            or acceptance.get("candidate_sha256") != file_checksum(args.checkpoint)
            or acceptance.get("provenance") != recorded
            or any(recorded.get(key) != current[key] for key in game_contract)
            or not acceptance.get("guards", {}).get("passed")
            or not acceptance.get("confirmations")
        ):
            raise ValueError("rapport de self-play incompatible avec le candidat ou les regles")
    elif not args.pilot and not self_play_completed:
        raise RuntimeError(
            "la recherche de decks exige un checkpoint ayant validé le self-play; utiliser --pilot uniquement pour les tests"
        )
    elif not args.pilot:
        require_certified(checkpoint, "self_play", current)
    output = args.output or Path(config["output_dir"])
    if not output.is_absolute():
        output = config_path.parent.parent / output
    output.mkdir(parents=True, exist_ok=True)

    bridge = GodotProcess(godot_path=args.godot)
    store = MatchStore(output / "matches.sqlite3")
    parallel = config.get("parallel", {})
    pool = GodotProcessPool(int(parallel.get("workers", 1)), godot_path=args.godot)
    tracker: RunTracker | None = None
    try:
        bridge.start()
        pool.start()
        catalog_snapshot = bridge.deck_catalog()
        catalog = DeckCatalog(catalog_snapshot)
        catalog_path = output / "catalog_snapshot.json"
        catalog_temp = catalog_path.with_suffix(".json.tmp")
        catalog_temp.write_text(json.dumps(catalog_snapshot, indent=2), encoding="utf-8")
        catalog_temp.replace(catalog_path)
        if args.god_id not in catalog.gods:
            raise ValueError(f"dieu inconnu: {args.god_id}")
        validator = GodotDeckValidator(bridge, catalog)
        opponents = tuple(
            EvaluationOpponent(str(item["id"]), str(item["god"]), tuple(item["deck"]))
            for item in config["opponents"]
        )
        validator.require_all_valid(catalog.candidate(item.god_id, item.deck) for item in opponents)
        manifest = bridge.engine_manifest()
        if acceptance is not None and manifest != acceptance.get("oracle"):
            raise ValueError("le moteur Godot differe de celui des confirmations de self-play")
        engine_checksum = hashlib.sha256(
            json.dumps(manifest, sort_keys=True, separators=(",", ":")).encode()
        ).hexdigest()
        evaluator = BatchedDeckEvaluator(
            pool,
            args.checkpoint,
            opponents,
            store,
            engine_checksum,
            catalog.checksum,
            int(parallel.get("batch_size", 64)),
            config.get("device", "cpu"),
            action_sample_rate=float(config.get("telemetry", {}).get("action_sample_rate", 0.10)),
        )
        tracker = RunTracker(
            output / "monitoring" / args.god_id,
            "deck_evolution",
            tensorboard=bool(config.get("monitoring", {}).get("tensorboard", True)),
        )
        tracker.initialize_manifest(
            build_run_manifest(
                "deck_evolution",
                config,
                config_path,
                int(config["seed"]),
                checksums={
                    "engine": engine_checksum,
                    "catalog": catalog.checksum,
                    "policy": evaluator.policy_checksum,
                },
                extra={
                    "god_id": args.god_id,
                    "checkpoint": str(args.checkpoint.resolve()),
                    "pilot": bool(args.pilot),
                    "self_play_manual_acceptance": (
                        {
                            "report_sha256": file_checksum(args.accept_self_play_report),
                            "checkpoint_sha256": acceptance["candidate_sha256"],
                            "promotion_passed": acceptance["passed"],
                            "checkpoint_python_source": acceptance["provenance"]["python_source"],
                            "current_python_source": current["python_source"],
                        }
                        if acceptance is not None
                        else None
                    ),
                    "engine_manifest": manifest,
                },
            )
        )
        opponent_ids = tuple(item.opponent_id for item in opponents)
        evaluation = config["evaluation"]
        short_schedule = common_schedule(
            opponent_ids,
            int(evaluation["short_games_per_side_order"]),
            int(evaluation["short_seed_base"]),
        )
        evolution_config = EvolutionConfig(
            **{**config["evolution"], **config.get("evolution_by_god", {}).get(args.god_id, {})}
        )

        def record_generation(generation: int, metrics: dict[str, float]) -> None:
            assert tracker is not None
            tracker.log(
                "deck_evolution/generation",
                generation,
                {**metrics, **evaluator.metrics_snapshot(reset=True)},
                {"god_id": args.god_id},
            )

        evolution = DeckEvolution(
            catalog,
            validator,
            lambda candidate: evaluator.evaluate(candidate, short_schedule),
            evaluator.policy_checksum,
            evolution_config,
            EvolutionStateStore(output / f"state_{args.god_id}.json", engine_checksum),
            int(config["seed"]),
            on_generation=record_generation,
        )
        baseline_data = next(
            (item for item in config["opponents"] if item["god"] == args.god_id), None
        )
        baselines = list(
            ()
            if baseline_data is None
            else (catalog.candidate(args.god_id, baseline_data["deck"]),)
        )
        if args.seed_finalists is not None:
            previous = json.loads(args.seed_finalists.read_text(encoding="utf-8"))
            if previous.get("god_id") != args.god_id:
                raise ValueError("les anciens finalistes doivent appartenir au dieu evalue")
            decks = previous.get("finalists")
            if decks is None:
                decks = [
                    item["candidate"]
                    for item in previous["ranking"][: int(evaluation["final_finalists"])]
                ]
            generator = DeckGenerator(catalog)
            for item in decks:
                cards = item["stone_ids"]
                if args.quick and catalog.cost(cards) > catalog.deck_budget:
                    cards = generator.match_budget(args.god_id, cards, catalog.deck_budget)
                baselines.append(catalog.candidate(args.god_id, cards))

        medium_schedule = common_schedule(
            opponent_ids,
            int(evaluation["medium_games_per_side_order"]),
            int(evaluation["medium_seed_base"]),
        )
        final_schedule = common_schedule(
            opponent_ids,
            int(evaluation["final_games_per_side_order"]),
            int(evaluation["final_seed_base"]),
        )
        if args.reevaluate:
            decks = list(
                {deck.deck_hash: deck for deck in baselines if evolution.eligible(deck)}.values()
            )
            if not decks:
                raise ValueError(f"aucun deck a reevaluer pour {args.god_id}")
            validator.require_all_valid(decks)
            final = _evaluate_decks(decks, evaluator, final_schedule)
        else:
            ranking = evolution.run(args.god_id, baselines)
            medium = _rerank(
                evolution.shortlist(ranking, int(evaluation["medium_finalists"])),
                evaluator,
                medium_schedule,
            )
            tracker.log(
                "deck_evolution/medium",
                evolution_config.generations + 1,
                {**_ranking_metrics(medium), **evaluator.metrics_snapshot(reset=True)},
                {"god_id": args.god_id},
            )
            final = _rerank(medium[: int(evaluation["final_finalists"])], evaluator, final_schedule)
        tracker.log(
            "deck_evolution/final",
            evolution_config.generations + 2,
            {**_ranking_metrics(final), **evaluator.metrics_snapshot(reset=True)},
            {"god_id": args.god_id},
        )
        final_keys = {
            (item.opponent_id, item.seed, item.agent_player, item.first_player)
            for item in final_schedule
        }
        records = tuple(
            record
            for item in final
            for record in store.records_for(
                evaluator.engine_checksum,
                evaluator.catalog_checksum,
                evaluator.policy_checksum,
                item.candidate.deck_hash,
            )
            if (record.opponent_id, record.seed, record.agent_player, record.first_player)
            in final_keys
        )
        write_deck_search_report(output / "reports", args.god_id, final, records)
        gate_config = config["final_gate"]
        gate = DeckSearchGate(
            float(gate_config["minimum_win_rate"]), float(gate_config["minimum_worst_matchup"])
        )
        gate_result = write_gate_result(
            output / "reports" / f"deck_search_gate_{args.god_id}.json",
            args.god_id,
            final,
            gate,
            evaluator.engine_checksum,
            evaluator.catalog_checksum,
            evaluator.policy_checksum,
            official=not args.pilot,
        )
        passed = bool(gate_result["passed"])
        if args.pilot:
            threshold_status = "atteints" if gate_result["thresholds_passed"] else "non atteints"
            print(
                f"Pilote recherche de decks {args.god_id} termine; seuils {threshold_status}; "
                f"rapport non officiel: {output / 'reports'}"
            )
            return 0
        print(
            f"Phase 3 {args.god_id}: {'VALIDEE' if passed else 'NON VALIDEE'}; "
            f"rapport: {output / 'reports'}"
        )
        return 0 if passed else 1
    finally:
        if tracker is not None:
            tracker.close()
        store.close()
        pool.close()
        bridge.close()


def _rerank(ranking, evaluator: BatchedDeckEvaluator, schedule) -> tuple[RankedCandidate, ...]:
    return _evaluate_decks((item.candidate for item in ranking), evaluator, schedule)


def _evaluate_decks(
    decks, evaluator: BatchedDeckEvaluator, schedule
) -> tuple[RankedCandidate, ...]:
    return tuple(
        sorted(
            (RankedCandidate(deck, evaluator.evaluate(deck, schedule)) for deck in decks),
            key=lambda item: item.evaluation.fitness,
            reverse=True,
        )
    )


def _ranking_metrics(ranking: tuple[RankedCandidate, ...]) -> dict[str, float]:
    if not ranking:
        raise ValueError("classement vide")
    fitness = [item.evaluation.fitness for item in ranking]
    best = ranking[0].evaluation
    return {
        "candidates": float(len(ranking)),
        "fitness_best": max(fitness),
        "fitness_mean": sum(fitness) / len(fitness),
        "fitness_worst": min(fitness),
        "best_win_rate": best.win_rate,
        "best_wilson_lower": best.wilson_lower,
        "best_worst_matchup_win_rate": best.worst_matchup_win_rate,
        "best_mean_margin": best.mean_margin,
    }


if __name__ == "__main__":
    raise SystemExit(main())
