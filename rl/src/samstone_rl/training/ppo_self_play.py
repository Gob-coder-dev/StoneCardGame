"""Phase 5: PPO learner, validated champions and automatic campaign completion."""

from __future__ import annotations

import argparse
import json
import os
import shutil
from contextlib import ExitStack, redirect_stdout
from copy import deepcopy
from pathlib import Path

import numpy as np
import yaml

from samstone_rl.models.policy import policy_spec
from samstone_rl.training.kharun_transfer import (
    load_adaptation_source,
    load_balance_transfer,
    load_catalogue_transfer,
    load_kharun_transfer,
    load_swarm_transfer,
)
from samstone_rl.training.league import LeagueOpponent, SelfPlayLeague
from samstone_rl.training.phase_five_arena import PhaseFiveArena
from samstone_rl.training.phase_five_curriculum import ChampionCurriculum
from samstone_rl.training.phase_five_decks import training_deck, validate_deck_pools
from samstone_rl.training.phase_five_gate import focus_judgement
from samstone_rl.training.phase_five_protocol import validate_settings
from samstone_rl.training.ppo_cleanrl import PPOTrainer
from samstone_rl.training.self_play_metrics import log_self_play
from samstone_rl.training.validation import wilson_lower
from samstone_rl.utils.certification import require_certified
from samstone_rl.utils.checkpoints import file_checksum, load_checkpoint, state_checksum
from samstone_rl.utils.provenance import provenance
from samstone_rl.utils.resources import close_on_error


def _compatible_provenance(recorded, current, allow_python_source_change, transfer_rules):
    allowed = {"python_source"} if allow_python_source_change else set()
    if transfer_rules:
        allowed.update(("game_rules", "python_source"))
    return all(
        key in allowed or current.get(key) == recorded.get(key)
        for key in current.keys() | recorded.keys()
    )


def verify_phase_four(
    checkpoint, current, allow_python_source_change, *, transfer_rules=False, previous_content=None
):
    """Verify the original certificate and the permitted differences in provenance."""
    recorded = checkpoint.get("provenance", {})
    require_certified(checkpoint, "phase4", recorded)
    if previous_content is not None and recorded.get("content") == previous_content:
        current = {**current, "content": previous_content}
    if not _compatible_provenance(recorded, current, allow_python_source_change, transfer_rules):
        raise ValueError(
            "phase 4 incompatible; une migration Python exige --allow-python-source-change"
        )


def _verified_promotion(root, reports, entry, provenance, phase4_checksum):
    """Find the recorded passing gate that committed the selected incumbent."""
    certificates = (root / "evaluations/phase5/candidates").resolve()
    for relative in reversed(reports):
        path = (root / relative).resolve()
        if not path.is_relative_to(certificates) or not path.name.endswith(".report.json"):
            raise ValueError("rapport de promotion hors du run source")
        report = json.loads(path.read_text(encoding="utf-8"))
        if (
            report.get("passed") is True
            and report.get("protocol") == "champion_v1"
            and report.get("candidate_policy") == entry["policy"]
            and report.get("champion_generation") == entry["generation"] - 1
            and report.get("provenance") == provenance
            and report.get("phase4_reference_sha256") == phase4_checksum
        ):
            candidate = path.with_name(path.name.removesuffix(".report.json") + ".pt")
            if file_checksum(candidate) != report.get("candidate_sha256"):
                raise ValueError("checkpoint evalue pendant la promotion source altere")
            if state_checksum(load_checkpoint(candidate)["model"]) != entry["policy"]:
                raise ValueError("poids du checkpoint evalue differents du champion promu")
            return str(path.relative_to(root)), file_checksum(path)
    raise ValueError("aucune promotion verifiee pour le champion source")


def _transferred_champion(source_path, source, *, transfer_rules=False, transfer_promoted=False):
    """Verify the incumbent and phase-4 reference recorded by the source run."""
    phase5 = source.get("phase5", {})
    curriculum = phase5.get("champion_curriculum", {})
    champions = curriculum.get("champions", [])
    if len(champions) < 2:
        raise ValueError("le transfert exige un champion promu dans le run source")
    entry = champions[-1]
    root = source_path.parent
    reference = root / "phase4_baseline.pt"
    champion = (root / entry["path"]).resolve()
    if (
        not champion.is_relative_to((root / "league").resolve())
        or file_checksum(champion) != entry["sha256"]
        or file_checksum(reference) != phase5["initial_policy_checksum"]
    ):
        raise ValueError("references du run source incompatibles")
    initial = load_checkpoint(champion)
    if state_checksum(initial["model"]) != entry["policy"]:
        raise ValueError("les poids du champion source ne correspondent pas au registre")
    transfer = dict(
        source=str(source_path),
        champion=str(champion),
        sha256=entry["sha256"],
        transfer_rules=transfer_rules,
    )
    if transfer_promoted:
        report, checksum = _verified_promotion(
            root,
            curriculum["reports"],
            entry,
            initial["provenance"],
            phase5["initial_policy_checksum"],
        )
        transfer.update(promotion_report=report, promotion_report_sha256=checksum)
    elif transfer_rules:
        require_certified(source, "phase5", source.get("provenance", {}))
        if source["certification"]["weights"] != entry["policy"]:
            raise ValueError("la certification ne correspond pas au champion source")
    return reference, initial, transfer


class PhaseFiveTrainer(ChampionCurriculum, PPOTrainer):
    @close_on_error
    def __init__(
        self,
        config_path: str | Path,
        *,
        phase4_checkpoint: str | Path | None = None,
        resume: str | Path | None = None,
        transfer_from: str | Path | None = None,
        adapt_from: Path | None = None,
        kharun_report: Path | None = None,
        balance_report: Path | None = None,
        swarm_report: Path | None = None,
        catalogue_report: Path | None = None,
        previous_kharun: Path | None = None,
        transfer_rules: bool = False,
        transfer_promoted: bool = False,
        allow_python_source_change: bool = False,
        migrate_legacy_phase5: bool = False,
        output_override: str | Path | None = None,
    ) -> None:
        if (
            sum(
                item is not None
                for item in (
                    phase4_checkpoint,
                    resume,
                    transfer_from,
                    adapt_from,
                    kharun_report,
                    balance_report,
                    swarm_report,
                    catalogue_report,
                )
            )
            != 1
        ):
            raise ValueError("fournir une seule source de poids")
        if (kharun_report is None) != (previous_kharun is None):
            raise ValueError("le transfert Kharun exige le rapport et l'ancien catalogue Kharun")
        if transfer_rules and transfer_from is None:
            raise ValueError("transfer_rules exige transfer_from")
        if transfer_promoted and not transfer_rules:
            raise ValueError("transfer_promoted exige transfer_rules")
        transfer = None
        if adapt_from is not None:
            reference_path, source, transfer = load_adaptation_source(adapt_from)
        elif balance_report is not None:
            reference_path, source, transfer = load_balance_transfer(balance_report)
        elif catalogue_report is not None:
            reference_path, source, transfer = load_catalogue_transfer(catalogue_report)
        elif swarm_report is not None:
            reference_path, source, transfer = load_swarm_transfer(swarm_report)
        elif kharun_report is not None:
            reference_path, source, transfer = load_kharun_transfer(kharun_report, previous_kharun)
        else:
            source_path = Path(phase4_checkpoint or resume or transfer_from).resolve()
            source = load_checkpoint(source_path)
            reference_path = source_path
        original = source.get("phase5", {})
        if phase4_checkpoint is not None and not source.get("curriculum", {}).get("completed"):
            raise ValueError("la phase 5 exige phase4_validated.pt")
        if resume is not None and not original.get("initial_policy_checksum"):
            raise ValueError("resume exige un checkpoint de phase 5")
        legacy = resume is not None and "champion_curriculum" not in original
        if legacy and not migrate_legacy_phase5:
            raise ValueError(
                "ancien plan phase 5 : utiliser --migrate-legacy-phase5 pour conserver poids et Adam"
            )
        requested = yaml.safe_load(Path(config_path).read_text(encoding="utf-8"))
        validate_settings(requested["phase5"])
        gods = [item["god"] for item in requested["environment"]["scenarios"]]
        focus = requested["phase5"].get("focus_god")
        god_weights = requested["phase5"].get("training_god_weights", {})
        if focus is not None and (focus not in gods or len(set(gods)) < 3):
            raise ValueError("un dieu cible exige au moins deux autres scenarios")
        if god_weights and (focus is not None or god_weights.keys() - set(gods)):
            raise ValueError("les poids par dieu exigent des scenarios connus sans focus unique")
        self._training_god_probabilities = None
        if god_weights:
            values = np.asarray([god_weights.get(god, 1.0) for god in gods], dtype=np.float64)
            self._training_god_probabilities = values / values.sum()
        if resume is None:
            validate_deck_pools(requested["environment"])
        if requested.get("phase4_automation", {}).get("enabled", False):
            raise ValueError("la phase 5 ne doit pas activer phase4_automation")
        if transfer_from is not None:
            reference_path, source, transfer = _transferred_champion(
                source_path,
                source,
                transfer_rules=transfer_rules,
                transfer_promoted=transfer_promoted,
            )
        if resume is None:
            current = provenance()
            reference = load_checkpoint(reference_path) if transfer else source
            verify_phase_four(
                reference,
                current,
                allow_python_source_change,
                transfer_rules=bool(transfer and transfer["transfer_rules"]),
                previous_content=transfer.get("previous_content") if transfer else None,
            )
            if transfer_from is not None:
                if not _compatible_provenance(
                    source["provenance"], current, allow_python_source_change, transfer_rules
                ):
                    raise ValueError("provenance du champion source incompatible")
            if policy_spec(source.get("config", {})) != policy_spec(requested):
                raise ValueError("contrat du modele different de la phase 4")
            for key in ("scenarios", "reward"):
                before = source.get("config", {}).get("environment", {}).get(key)
                after = requested["environment"][key]
                if transfer and key == "scenarios":
                    if sorted(case["god"] for case in before) != sorted(
                        case["god"] for case in after
                    ):
                        raise ValueError("le transfert exige les memes dieux")
                elif before is not None and before != after:
                    raise ValueError(f"phase 5 et phase 4 n'utilisent pas les memes {key}")
        self.phase5_state = {}
        self._last_screening = (source.get("evaluation") or {}) if resume else {}
        self._allow_pending_source_restart = allow_python_source_change
        self.phase5_completed = False
        mutable_phase5 = (("phase5", "maximum_updates_without_promotion"),)
        if "adaptive_opponents" not in source.get("config", {}).get("phase5", {}):
            mutable_phase5 += (("phase5", "adaptive_opponents"),)
        super().__init__(
            config_path,
            output_override=output_override,
            mode="resume" if resume else "create",
            resume_config_paths=(("phase5",), ("evaluation",)) if legacy else mutable_phase5,
        )
        self.phase4_baseline = self.output / "phase4_baseline.pt"
        self.league_directory = self.output / "league"
        if resume is None:
            self.phase4_checksum = file_checksum(reference_path)
            if self.phase4_baseline.exists() or self.league_directory.exists():
                raise ValueError("run de phase 5 deja initialise; utiliser --resume")
            shutil.copy2(reference_path, self.phase4_baseline)
        else:
            self.phase4_checksum = str(original["initial_policy_checksum"])
            if (
                not self.phase4_baseline.exists()
                or file_checksum(self.phase4_baseline) != self.phase4_checksum
            ):
                raise ValueError("politique initiale absente ou alteree")
            initial_transfer = original.get("champion_curriculum", {}).get("initial_transfer") or {}
            verify_phase_four(
                load_checkpoint(self.phase4_baseline),
                self.provenance,
                allow_python_source_change
                or (
                    source.get("provenance") == self.provenance
                    and "champion_curriculum" in original
                ),
                transfer_rules=bool(initial_transfer.get("transfer_rules")),
                previous_content=initial_transfer.get("previous_content"),
            )
        self.tracker.update_manifest(checksums={"initial_policy": self.phase4_checksum})
        self.league = SelfPlayLeague(
            self.league_directory,
            self.config["phase5"]["training_weights"],
            "cpu",
            self.curriculum.stages,
        )
        self._resources.callback(self.league.flush_results)
        if resume is not None:
            self.load_checkpoint(source_path, allow_python_source_change=allow_python_source_change)
            self.curriculum.completed = True
            self.curriculum.awaiting_final_validation = False
            self.curriculum.bootstrap_evaluation_completed = True
        else:
            self.model.load_state_dict(source["model"])
            self.curriculum.load_state_dict(source["curriculum"])
        self._initialize_champions(source, legacy=legacy, transfer=transfer)
        self.arena = PhaseFiveArena(self)
        self.phase5_completed = self.phase5_state["status"] == "completed"
        if resume is None or legacy:
            self._save("latest.pt", self._resume_global_step, {}, self._resume_update)
            self._publish_phase5()

    def _training_opponent(self):
        return LeagueOpponent(self.league)

    def _evaluation_game_count(self):
        return (
            4
            * len(self.config["environment"]["scenarios"]) ** 2
            * int(self.config["phase5"]["screen_games_per_slice"])
        )

    def _evaluation_stage_name(self):
        return f"champion_{self.phase5_state['promotions']:04d}"

    def _sample_training_scenario(self):
        if self._training_god_probabilities is not None:
            return int(self.rng.choice(len(self.scenarios), p=self._training_god_probabilities))
        focus = self.config["phase5"].get("focus_god")
        if focus is None:
            return super()._sample_training_scenario()
        if self.rng.random() < 1 / 3:
            return next(i for i, scenario in enumerate(self.scenarios) if scenario["god"] == focus)
        choices = [i for i, scenario in enumerate(self.scenarios) if scenario["god"] != focus]
        return int(self.rng.choice(choices))

    def _training_scenario_options(self, scenario_index, agent_player, blocked=None):
        own = self.scenarios[scenario_index]
        focus = self.config["phase5"].get("focus_god")
        choices = list(range(len(self.scenarios)))
        if focus is not None:
            facing_focus = own["god"] != focus and self.rng.random() < 0.5
            choices = [
                i
                for i in choices
                if (self.scenarios[i]["god"] == focus) == facing_focus and i != scenario_index
            ]
        else:
            mirror = float(self.config["phase5"].get("mirror_probability", 0.1))
            if len(choices) > 1 and self.rng.random() >= mirror:
                choices.remove(scenario_index)
            else:
                choices = [scenario_index]
        other = self.scenarios[choices[int(self.rng.integers(len(choices)))]]
        home, away = (own, other) if agent_player == 1 else (other, own)
        config = dict(
            human_god=home["god"],
            ai_god=away["god"],
            human_deck=list(training_deck(home, self.rng)),
            ai_deck=list(training_deck(away, self.rng)),
        )
        if blocked is not None:
            config["blocked"] = blocked
        return {"config": config}

    def evaluate(self, seed_offset=0):
        del seed_offset
        state, settings = self.phase5_state, self.config["phase5"]
        actor = self.arena.live_actor()
        champion = self.output / state["champions"][-1]["path"]
        cases, _, result = self.arena.duels(
            actor,
            champion,
            int(settings["screen_games_per_slice"]),
            self._phase5_seed(0, self._evaluation_round),
            "screening",
        )
        result.update(
            anchors={},
            by_blocked_count={},
            mean_margin=0.0,
            mean_turns=0.0,
            wilson_lower=wilson_lower(result["wins"], result["games"]),
            champion_generation=state["promotions"],
            screening_eligible=result["score"] >= float(settings["screen_minimum_score"]),
        )
        if (focus := settings.get("focus_god")) is not None:
            reference = self.arena.champion_reference(cases, champion, "focus_screening_reference")
            result["focus"] = focus_judgement(result, reference, focus, 0.02)
            result["screening_eligible"] = result["focus"]["passed"]
        return result

    def _evaluation_score(self, results):
        return float(results["score"])

    def _consider_evaluation_promotion(self, results):
        # A screening score never promotes a champion by itself.
        results["promotion"] = dict(
            eligible=False,
            screening_eligible=results["screening_eligible"],
            champion_generation=self.phase5_state["promotions"],
        )
        return False

    def _after_training_update(self, global_step, update, episodes, evaluation):
        self._current_global_step, self._current_update = global_step, update
        log_self_play(self, global_step, update, episodes)
        if evaluation is not None:
            self._last_screening = evaluation
        self._evaluate_opponent_sampling(global_step, update, self._last_screening)
        state = self.phase5_state
        if (
            evaluation
            and evaluation["screening_eligible"]
            and update >= state["next_attempt_update"]
        ):
            if self._start_candidate(global_step, update, evaluation):
                return True
        if self._plateau_reached(update):
            self._stop_phase5("plateau", global_step, update, evaluation)
            return True
        self._publish_phase5()
        return False

    def _checkpoint_extra(self):
        return {
            "phase5": dict(
                completed=self.phase5_completed,
                initial_policy_checksum=self.phase4_checksum,
                champion_curriculum=deepcopy(self.phase5_state),
            )
        }


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Phase 5 : candidat PPO et paliers de champions valides."
    )
    parser.add_argument(
        "--config",
        type=Path,
        default=Path(__file__).resolve().parents[3] / "configs/ppo_self_play_v2.yaml",
    )
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--phase4", type=Path)
    source.add_argument("--resume", type=Path)
    source.add_argument(
        "--adapt-from", type=Path, help="repartir des poids d'un candidat de phase 5 dans un nouveau run"
    )
    source.add_argument("--transfer-kharun-report", type=Path)
    source.add_argument("--transfer-balance-report", type=Path)
    source.add_argument("--transfer-swarm-report", type=Path)
    source.add_argument("--transfer-catalogue-report", type=Path)
    parser.add_argument("--previous-kharun-catalog", type=Path)
    source.add_argument(
        "--transfer-from",
        type=Path,
        help="importer le champion d'un run termine ou en cours avec de nouveaux decks",
    )
    parser.add_argument("--allow-python-source-change", action="store_true")
    parser.add_argument(
        "--transfer-rules",
        action="store_true",
        help="transferer un champion certifie vers de nouvelles regles, avec le meme catalogue",
    )
    parser.add_argument("--output", type=Path, help="dossier du run a creer ou reprendre")
    parser.add_argument(
        "--transfer-promoted",
        action="store_true",
        help="importer seulement les poids d'un champion promu et de son rapport verifie",
    )
    parser.add_argument("--migrate-legacy-phase5", action="store_true")
    parser.add_argument("--quiet", action="store_true")
    args = parser.parse_args(argv)
    if args.migrate_legacy_phase5 and args.resume is None:
        parser.error("--migrate-legacy-phase5 exige --resume")
    if args.transfer_rules and args.transfer_from is None:
        parser.error("--transfer-rules exige --transfer-from")
    if args.transfer_promoted and not args.transfer_rules:
        parser.error("--transfer-promoted exige --transfer-rules")
    with ExitStack() as resources:
        if args.quiet:
            sink = resources.enter_context(open(os.devnull, "w", encoding="utf-8"))
            resources.enter_context(redirect_stdout(sink))
        trainer = resources.enter_context(
            PhaseFiveTrainer(
                args.config,
                phase4_checkpoint=args.phase4,
                resume=args.resume,
                transfer_from=args.transfer_from,
                adapt_from=args.adapt_from,
                kharun_report=args.transfer_kharun_report,
                balance_report=args.transfer_balance_report,
                swarm_report=args.transfer_swarm_report,
                catalogue_report=args.transfer_catalogue_report,
                previous_kharun=args.previous_kharun_catalog,
                transfer_rules=args.transfer_rules,
                transfer_promoted=args.transfer_promoted,
                allow_python_source_change=args.allow_python_source_change,
                migrate_legacy_phase5=args.migrate_legacy_phase5,
                output_override=args.output,
            )
        )
        trainer.train()
        return trainer._phase5_exit_code


if __name__ == "__main__":
    raise SystemExit(main())
