"""Phase 2: PPO learner, validated champions and automatic campaign completion."""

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
from samstone_rl.training.foundation import PPOTrainer
from samstone_rl.training.league import LeagueOpponent, SelfPlayLeague
from samstone_rl.training.self_play_arena import SelfPlayArena
from samstone_rl.training.self_play_curriculum import ChampionCurriculum
from samstone_rl.training.self_play_decks import training_deck, validate_deck_pools
from samstone_rl.training.self_play_gate import focus_judgement
from samstone_rl.training.self_play_metrics import log_self_play
from samstone_rl.training.self_play_protocol import validate_settings
from samstone_rl.training.self_play_transfer import (
    load_adaptation_source,
    load_catalogue_transfer,
)
from samstone_rl.training.validation import wilson_lower
from samstone_rl.utils.certification import require_certified
from samstone_rl.utils.checkpoints import file_checksum, load_checkpoint, state_checksum
from samstone_rl.utils.provenance import provenance
from samstone_rl.utils.resources import close_on_error
from samstone_rl.utils.run_layout import (
    accepts_layout_migration,
    artifact_path,
    artifact_paths,
    canonical_config,
    reference_checksum,
)


def _compatible_provenance(recorded, current, allow_python_source_change, transfer_rules):
    allowed = {"python_source"} if allow_python_source_change else set()
    if transfer_rules:
        allowed.update(("game_rules", "python_source"))
    return all(
        key in allowed or current.get(key) == recorded.get(key)
        for key in current.keys() | recorded.keys()
    )


def verify_foundation(
    checkpoint, current, allow_python_source_change, *, transfer_rules=False, previous_content=None
):
    """Verify the original certificate and the permitted differences in provenance."""
    recorded = checkpoint.get("provenance", {})
    require_certified(checkpoint, "foundation", recorded)
    if previous_content is not None and recorded.get("content") == previous_content:
        current = {**current, "content": previous_content}
    if not _compatible_provenance(recorded, current, allow_python_source_change, transfer_rules):
        raise ValueError(
            "socle universel incompatible; une migration Python exige --allow-python-source-change"
        )


def _verified_promotion(root, reports, entry, provenance, foundation_checksum):
    """Find the recorded passing gate that committed the selected incumbent."""
    certificates = [
        path.resolve() for path in artifact_paths(root, "evaluations/self_play/candidates")
    ]
    for relative in reversed(reports):
        path = (root / relative).resolve()
        if not any(
            path.is_relative_to(parent) for parent in certificates
        ) or not path.name.endswith(".report.json"):
            raise ValueError("rapport de promotion hors du run source")
        report = json.loads(path.read_text(encoding="utf-8"))
        if (
            report.get("passed") is True
            and report.get("protocol") == "champion_v1"
            and report.get("candidate_policy") == entry["policy"]
            and report.get("champion_generation") == entry["generation"] - 1
            and report.get("provenance") == provenance
            and reference_checksum(report) == foundation_checksum
        ):
            candidate = path.with_name(path.name.removesuffix(".report.json") + ".pt")
            if file_checksum(candidate) != report.get("candidate_sha256"):
                raise ValueError("checkpoint evalue pendant la promotion source altere")
            if state_checksum(load_checkpoint(candidate)["model"]) != entry["policy"]:
                raise ValueError("poids du checkpoint evalue differents du champion promu")
            return str(path.relative_to(root)), file_checksum(path)
    raise ValueError("aucune promotion verifiee pour le champion source")


def _transferred_champion(source_path, source, *, transfer_rules=False, transfer_promoted=False):
    """Verify the incumbent and foundation reference recorded by the source run."""
    self_play = source.get("self_play", {})
    curriculum = self_play.get("champion_curriculum", {})
    champions = curriculum.get("champions", [])
    if len(champions) < 2:
        raise ValueError("le transfert exige un champion promu dans le run source")
    entry = champions[-1]
    root = source_path.parent
    reference = artifact_path(root, "foundation_baseline.pt")
    champion = (root / entry["path"]).resolve()
    if (
        not champion.is_relative_to((root / "league").resolve())
        or file_checksum(champion) != entry["sha256"]
        or file_checksum(reference) != self_play["initial_policy_checksum"]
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
            self_play["initial_policy_checksum"],
        )
        transfer.update(promotion_report=report, promotion_report_sha256=checksum)
    elif transfer_rules:
        require_certified(source, "self_play", source.get("provenance", {}))
        if source["certification"]["weights"] != entry["policy"]:
            raise ValueError("la certification ne correspond pas au champion source")
    return reference, initial, transfer


class SelfPlayTrainer(ChampionCurriculum, PPOTrainer):
    @close_on_error
    def __init__(
        self,
        config_path: str | Path,
        *,
        foundation_checkpoint: str | Path | None = None,
        resume: str | Path | None = None,
        transfer_from: str | Path | None = None,
        adapt_from: Path | None = None,
        catalogue_report: Path | None = None,
        transfer_rules: bool = False,
        transfer_promoted: bool = False,
        allow_python_source_change: bool = False,
        migrate_legacy_self_play: bool = False,
        output_override: str | Path | None = None,
    ) -> None:
        if (
            sum(
                item is not None
                for item in (
                    foundation_checkpoint,
                    resume,
                    transfer_from,
                    adapt_from,
                    catalogue_report,
                )
            )
            != 1
        ):
            raise ValueError("fournir une seule source de poids")
        if transfer_rules and transfer_from is None:
            raise ValueError("transfer_rules exige transfer_from")
        if transfer_promoted and not transfer_rules:
            raise ValueError("transfer_promoted exige transfer_rules")
        transfer = None
        if adapt_from is not None:
            reference_path, source, transfer = load_adaptation_source(adapt_from)
        elif catalogue_report is not None:
            reference_path, source, transfer = load_catalogue_transfer(catalogue_report)
        else:
            source_path = Path(foundation_checkpoint or resume or transfer_from).resolve()
            source = load_checkpoint(source_path)
            reference_path = source_path
        original = source.get("self_play", {})
        if foundation_checkpoint is not None and not source.get("curriculum", {}).get("completed"):
            raise ValueError("le self-play exige foundation_validated.pt")
        if resume is not None and not original.get("initial_policy_checksum"):
            raise ValueError("resume exige un checkpoint de self-play")
        legacy = resume is not None and "champion_curriculum" not in original
        if legacy and not migrate_legacy_self_play:
            raise ValueError(
                "ancien plan self-play : utiliser --migrate-legacy-self-play pour conserver poids et Adam"
            )
        requested = canonical_config(yaml.safe_load(Path(config_path).read_text(encoding="utf-8")))
        validate_settings(requested["self_play"])
        gods = [item["god"] for item in requested["environment"]["scenarios"]]
        focus = requested["self_play"].get("focus_god")
        god_weights = requested["self_play"].get("training_god_weights", {})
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
        if requested.get("foundation_automation", {}).get("enabled", False):
            raise ValueError("le self-play ne doit pas activer foundation_automation")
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
            verify_foundation(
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
                raise ValueError("contrat du modele different de la socle universel")
            for key in ("scenarios", "reward"):
                before = source.get("config", {}).get("environment", {}).get(key)
                after = requested["environment"][key]
                if transfer and key == "scenarios":
                    if sorted(case["god"] for case in before) != sorted(
                        case["god"] for case in after
                    ):
                        raise ValueError("le transfert exige les memes dieux")
                elif before is not None and before != after:
                    raise ValueError(
                        f"self-play et socle universel n'utilisent pas les memes {key}"
                    )
        self.self_play_state = {}
        self._last_screening = (source.get("evaluation") or {}) if resume else {}
        layout_migration = resume is not None and accepts_layout_migration(source, provenance())
        self._allow_pending_source_restart = allow_python_source_change or layout_migration
        self.self_play_completed = False
        mutable_self_play = (("self_play", "maximum_updates_without_promotion"),)
        if "adaptive_opponents" not in source.get("config", {}).get("self_play", {}):
            mutable_self_play += (("self_play", "adaptive_opponents"),)
        super().__init__(
            config_path,
            output_override=output_override,
            mode="resume" if resume else "create",
            resume_config_paths=(("self_play",), ("evaluation",)) if legacy else mutable_self_play,
        )
        self.foundation_baseline = artifact_path(self.output, "foundation_baseline.pt")
        self.league_directory = self.output / "league"
        if resume is None:
            self.foundation_checksum = file_checksum(reference_path)
            if self.foundation_baseline.exists() or self.league_directory.exists():
                raise ValueError("run de self-play deja initialise; utiliser --resume")
            shutil.copy2(reference_path, self.foundation_baseline)
        else:
            self.foundation_checksum = str(original["initial_policy_checksum"])
            if (
                not self.foundation_baseline.exists()
                or file_checksum(self.foundation_baseline) != self.foundation_checksum
            ):
                raise ValueError("politique initiale absente ou alteree")
            initial_transfer = original.get("champion_curriculum", {}).get("initial_transfer") or {}
            verify_foundation(
                load_checkpoint(self.foundation_baseline),
                self.provenance,
                allow_python_source_change
                or layout_migration
                or (
                    source.get("provenance") == self.provenance
                    and "champion_curriculum" in original
                ),
                transfer_rules=bool(initial_transfer.get("transfer_rules")),
                previous_content=initial_transfer.get("previous_content"),
            )
        self.tracker.update_manifest(checksums={"initial_policy": self.foundation_checksum})
        self.league = SelfPlayLeague(
            self.league_directory,
            self.config["self_play"]["training_weights"],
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
        self.arena = SelfPlayArena(self)
        self.self_play_completed = self.self_play_state["status"] == "completed"
        if resume is None or legacy:
            self._save("latest.pt", self._resume_global_step, {}, self._resume_update)
            self._publish_self_play()

    def _training_opponent(self):
        return LeagueOpponent(self.league)

    def _evaluation_game_count(self):
        return (
            4
            * len(self.config["environment"]["scenarios"]) ** 2
            * int(self.config["self_play"]["screen_games_per_slice"])
        )

    def _evaluation_stage_name(self):
        return f"champion_{self.self_play_state['promotions']:04d}"

    def _sample_training_scenario(self):
        if self._training_god_probabilities is not None:
            return int(self.rng.choice(len(self.scenarios), p=self._training_god_probabilities))
        focus = self.config["self_play"].get("focus_god")
        if focus is None:
            return super()._sample_training_scenario()
        if self.rng.random() < 1 / 3:
            return next(i for i, scenario in enumerate(self.scenarios) if scenario["god"] == focus)
        choices = [i for i, scenario in enumerate(self.scenarios) if scenario["god"] != focus]
        return int(self.rng.choice(choices))

    def _training_scenario_options(self, scenario_index, agent_player, blocked=None):
        own = self.scenarios[scenario_index]
        focus = self.config["self_play"].get("focus_god")
        choices = list(range(len(self.scenarios)))
        if focus is not None:
            facing_focus = own["god"] != focus and self.rng.random() < 0.5
            choices = [
                i
                for i in choices
                if (self.scenarios[i]["god"] == focus) == facing_focus and i != scenario_index
            ]
        else:
            mirror = float(self.config["self_play"].get("mirror_probability", 0.1))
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
        state, settings = self.self_play_state, self.config["self_play"]
        actor = self.arena.live_actor()
        champion = self.output / state["champions"][-1]["path"]
        cases, _, result = self.arena.duels(
            actor,
            champion,
            int(settings["screen_games_per_slice"]),
            self._self_play_seed(0, self._evaluation_round),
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
            champion_generation=self.self_play_state["promotions"],
        )
        return False

    def _after_training_update(self, global_step, update, episodes, evaluation):
        self._current_global_step, self._current_update = global_step, update
        log_self_play(self, global_step, update, episodes)
        if evaluation is not None:
            self._last_screening = evaluation
        self._evaluate_opponent_sampling(global_step, update, self._last_screening)
        state = self.self_play_state
        if (
            evaluation
            and evaluation["screening_eligible"]
            and update >= state["next_attempt_update"]
        ):
            if self._start_candidate(global_step, update, evaluation):
                return True
        if self._plateau_reached(update):
            self._stop_self_play("plateau", global_step, update, evaluation)
            return True
        self._publish_self_play()
        return False

    def _checkpoint_extra(self):
        return {
            "self_play": dict(
                completed=self.self_play_completed,
                initial_policy_checksum=self.foundation_checksum,
                champion_curriculum=deepcopy(self.self_play_state),
            )
        }


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Phase 2 : candidat PPO et paliers de champions valides."
    )
    parser.add_argument(
        "--config",
        type=Path,
        default=Path(__file__).resolve().parents[3] / "configs/self_play.yaml",
    )
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--foundation", type=Path)
    source.add_argument("--resume", type=Path)
    source.add_argument(
        "--adapt-from",
        type=Path,
        help="repartir des poids d'un candidat de self-play dans un nouveau run",
    )
    source.add_argument("--transfer-catalogue-report", type=Path)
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
    parser.add_argument("--migrate-legacy-self-play", action="store_true")
    parser.add_argument("--quiet", action="store_true")
    args = parser.parse_args(argv)
    if args.migrate_legacy_self_play and args.resume is None:
        parser.error("--migrate-legacy-self-play exige --resume")
    if args.transfer_rules and args.transfer_from is None:
        parser.error("--transfer-rules exige --transfer-from")
    if args.transfer_promoted and not args.transfer_rules:
        parser.error("--transfer-promoted exige --transfer-rules")
    with ExitStack() as resources:
        if args.quiet:
            sink = resources.enter_context(open(os.devnull, "w", encoding="utf-8"))
            resources.enter_context(redirect_stdout(sink))
        trainer = resources.enter_context(
            SelfPlayTrainer(
                args.config,
                foundation_checkpoint=args.foundation,
                resume=args.resume,
                transfer_from=args.transfer_from,
                adapt_from=args.adapt_from,
                catalogue_report=args.transfer_catalogue_report,
                transfer_rules=args.transfer_rules,
                transfer_promoted=args.transfer_promoted,
                allow_python_source_change=args.allow_python_source_change,
                migrate_legacy_self_play=args.migrate_legacy_self_play,
                output_override=args.output,
            )
        )
        trainer.train()
        return trainer._self_play_exit_code


if __name__ == "__main__":
    raise SystemExit(main())
