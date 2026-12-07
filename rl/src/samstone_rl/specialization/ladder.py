"""Two frozen-champion promotions for a specialist with a fixed deck."""

import hashlib
import json
import random

from samstone_rl.training.league import LeagueOpponent
from samstone_rl.training.self_play_arena import SelfPlayArena
from samstone_rl.training.self_play_decks import training_deck
from samstone_rl.training.self_play_protocol import (
    duel_cases,
    duel_summary,
    outcome_stats,
    promotion_judgement,
)
from samstone_rl.training.validation import wilson_lower
from samstone_rl.utils.checkpoints import atomic_text, file_checksum, policy_checksum
from samstone_rl.utils.resources import close_on_error

from .roster import BOSS_GODS, require_pilot_source
from .trainer import BossSpecialistTrainer


class BossLadderTrainer(BossSpecialistTrainer):
    @close_on_error
    def __init__(
        self,
        config_path,
        god_id,
        roster_path,
        *,
        universal_checkpoint=None,
        resume=None,
        output_root=None,
    ):
        state = self._read_checkpoint(resume)["specialization"] if resume else {}
        self.ladder = state.get("ladder")
        if resume and self.ladder is None:
            raise ValueError("ce checkpoint provient d'un autre mode de specialisation")
        if self.ladder is None:
            self.ladder = {"champions": [], "pending": None}
        super().__init__(
            config_path,
            god_id,
            roster_path,
            universal_checkpoint=universal_checkpoint,
            resume=resume,
            output_root=output_root,
        )
        if not self.roster.pilot or self.evaluation_backend != "godot":
            raise ValueError("les paliers pilotes exigent un registre pilote et un arbitre Godot")
        baseline = self._read_checkpoint(self.universal_baseline)
        self._opponent_scenarios = baseline["config"]["environment"]["scenarios"]
        if {scenario["god"] for scenario in self._opponent_scenarios} != set(BOSS_GODS) or any(
            not scenario.get("training_decks") or not scenario.get("holdout_decks")
            for scenario in self._opponent_scenarios
        ):
            raise ValueError(
                "le checkpoint universel doit fournir des decks varies pour les six dieux"
            )
        self.ladder_settings = self.config["specialization"]["ladder"]
        weights = self.ladder_settings["weights"]
        self._categories = ("best", "godot", "current")
        self._probabilities = [float(weights[name]) for name in self._categories]
        if (
            abs(sum(self._probabilities) - 1) > 1e-10
            or min(self._probabilities) <= 0
            or not 0.10 <= weights["current"] <= 0.15
        ):
            raise ValueError("repartition d'adversaires invalide")
        self.league.set_weights(weights)
        self.curriculum.bootstrap_evaluation_completed = True
        self.arena = SelfPlayArena(self, namespace="specialization", progress=self._progress)
        self.arena.scenarios = [self._specialist_scenario, *self._opponent_scenarios]
        self._activate_champion()

    def _output_root(self, settings):
        return settings["ladder"]["output_root"]

    def _check_universal(self, checkpoint):
        if not self.roster.pilot:
            raise ValueError("--pilot-ladder exige un registre pilote")
        require_pilot_source(checkpoint)

    def _champion_path(self):
        if not self.ladder["champions"]:
            return self.universal_baseline
        champion = self.ladder["champions"][-1]
        path = self.output / champion["file"]
        if file_checksum(path) != champion["sha256"]:
            raise ValueError("checkpoint du dernier palier modifie")
        return path

    def _activate_champion(self):
        champion = self._champion_path()
        self.league.entries = [entry for entry in self.league.entries if entry.category == "best"]
        step = self.ladder["champions"][-1]["step"] if self.ladder["champions"] else 0
        self.league.register(champion, step, 0.0, "current")

    def _training_opponent(self):
        category = str(self.rng.choice(self._categories, p=self._probabilities))
        return LeagueOpponent(self.league, category=category)

    def _training_match_options(self, scenario_index, agent_player, *, blocked, opponent):
        if opponent.category == "current":
            other = (
                self._specialist_scenario
                if self.ladder["champions"]
                else self._roster_scenarios[int(self.rng.integers(len(self._roster_scenarios)))]
            )
        else:
            scenario = self._opponent_scenarios[
                int(self.rng.integers(len(self._opponent_scenarios)))
            ]
            other = {"god": scenario["god"], "deck": training_deck(scenario, self.rng)}
        options = self._match_options(self._specialist_scenario, other, agent_player)
        if blocked is not None:
            options["config"]["blocked"] = blocked
        return options

    def _checkpoint_extra(self):
        extra = super()._checkpoint_extra()
        extra["specialization"]["ladder"] = self.ladder
        return extra

    def _status(self, status, **fields):
        atomic_text(
            self.output / "specialization_status.json",
            json.dumps(
                {
                    "god": self.god_id,
                    "status": status,
                    "promotions": len(self.ladder["champions"]),
                    "target": 2,
                    **fields,
                },
                indent=2,
            ),
        )

    def _progress(self, label, completed, total):
        if completed in (0, total) or completed % 100 == 0:
            self._status(
                "evaluation",
                **self.ladder["pending"],
                suite=label,
                matches_completed=completed,
                matches_total=total,
            )

    def _before_training(self):
        if self.ladder["pending"]:
            self._evaluate_pending()
        if len(self.ladder["champions"]) >= 2:
            self._status("completed", checkpoint=self.ladder["champions"][-1]["file"])
            return True
        if self._resume_update >= int(self.ladder_settings["maximum_updates"]):
            self._status("budget_exhausted", update=self._resume_update)
            return True
        oracle = self._evaluation_manifest()
        identity = hashlib.sha256(
            json.dumps(oracle, sort_keys=True, separators=(",", ":")).encode()
        ).hexdigest()
        if identity != self.roster.engine_checksum:
            raise ValueError("l'arbitre Godot differe de celui des rapports de decks")
        self._status("training", update=self._resume_update)
        return False

    def _evaluation_stage_name(self):
        return f"boss_palier_{len(self.ladder['champions'])}"

    def _evaluation_score(self, results):
        return results["score"]

    def _consider_evaluation_promotion(self, results):
        results["promotion"] = {"eligible": results["ladder_promoted"]}
        return results["ladder_promoted"]

    def evaluate(self, seed_offset=0):
        self.ladder["pending"] = {
            "step": self._current_global_step,
            "update": self._current_update,
            "offset": seed_offset,
        }
        self._save("latest.pt", self._current_global_step, {}, self._current_update)
        return self._evaluate_pending()

    def _evaluate_pending(self):
        settings = self.ladder_settings
        step, update, offset = (self.ladder["pending"][key] for key in ("step", "update", "offset"))
        base = int(settings["seed_base"]) + int(offset) * 100
        actor = self.arena.live_actor()
        champion = self.arena.opponent(self._champion_path())

        def duel(label, count, seed):
            cases = duel_cases(1, count, seed)
            result = self.arena.run(
                cases, actor, lambda _: champion, label, policy_checksum(champion.model)
            )
            summary = duel_summary(cases, result, self.arena.scenarios)
            judgement = promotion_judgement(summary, settings, seed)
            del summary["paired_scores"]
            return summary, judgement

        summary, screen = duel("screen", int(settings["screen_games_per_slice"]), base)
        confirmation, guards = None, {}
        promoted = False
        if summary["score"] >= settings["minimum_score"]:
            _, confirmation = duel(
                "confirmation", int(settings["confirmation_games_per_slice"]), base + 1000
            )
            if confirmation["passed"]:
                guards = self._retention(actor, base + 2000)
                promoted = all(
                    guard["delta"] >= -float(settings["maximum_retention_regression"])
                    for guard in guards.values()
                )
        report = {
            "screen": screen,
            "confirmation": confirmation,
            "retention": guards,
            "passed": promoted,
        }
        atomic_text(self.output / f"promotion_{update:05d}.json", json.dumps(report, indent=2))
        result = {
            **summary,
            "anchors": {},
            "by_blocked_count": {},
            "ladder_promoted": promoted,
            "wilson_lower": wilson_lower(summary["wins"], summary["games"]),
            "ladder_report": report,
        }
        if promoted:
            name = f"palier_{len(self.ladder['champions']) + 1}.pt"
            self._save(name, step, result, update)
            self.ladder["champions"].append(
                {"file": name, "sha256": file_checksum(self.output / name), "step": step}
            )
            self._activate_champion()
            self._training_envs_need_reset = True
        self.ladder["pending"] = None
        self._save("latest.pt", step, result, update)
        self._status("training", update=update)
        return result

    def _retention(self, actor, seed):
        universal = self.arena.opponent(self.universal_baseline)
        rng = random.Random(seed)
        cases = []
        for index, scenario in enumerate(self._opponent_scenarios, 1):
            decks = [deck for group in scenario["holdout_decks"].values() for deck in group]
            for first in (1, 2):
                for _ in range(int(self.ladder_settings["guard_games_per_slice"])):
                    deck = rng.choice(decks)
                    cases.append(
                        dict(left=0, right=index, player=1, first=first, seed=seed, right_deck=deck)
                    )
                    cases.append(
                        dict(left=index, right=0, player=2, first=first, seed=seed, left_deck=deck)
                    )
                    seed += 1
        stages = self.curriculum.stages[-3:]
        bots = tuple(stage.opponent() for stage in stages)
        result = {}
        for label, opponent, identity in (
            ("universal", lambda _: universal, policy_checksum(universal.model)),
            ("godot", lambda case: bots[case["seed"] % len(bots)], [s.name for s in stages]),
        ):
            scores = {}
            for name, model in (("candidate", actor), ("reference", universal.model)):
                outcomes = self.arena.run(cases, model, opponent, f"{label}_{name}", identity)
                scores[name] = outcome_stats(
                    [
                        0.5 if game["winner"] == 0 else float(game["winner"] == case["player"])
                        for case, game in zip(cases, outcomes, strict=True)
                    ]
                )
            candidate, reference = scores["candidate"], scores["reference"]
            result[label] = {**scores, "delta": candidate["score"] - reference["score"]}
        return result

    def _after_training_update(self, global_step, update, episodes, evaluation):
        if update % 25 == 0 or evaluation:
            self._status("training", update=update)
        if len(self.ladder["champions"]) >= 2:
            self._status(
                "completed", update=update, checkpoint=self.ladder["champions"][-1]["file"]
            )
            return True
        if update >= int(self.ladder_settings["maximum_updates"]):
            self._save("latest.pt", global_step, evaluation or {}, update)
            self._status("budget_exhausted", update=update)
            return True
        return False
