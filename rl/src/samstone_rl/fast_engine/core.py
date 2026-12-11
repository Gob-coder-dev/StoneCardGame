from __future__ import annotations

import math
import random
from typing import Any

from .anticipation import ReplyThreatProfile
from .catalog import StoneCatalog, power_tier
from .combat_effects import (
    SWARM_ROTATIONS,
    WEAKNESS_SCOPES,
    WEAKNESS_TARGETS,
    advanced_swarm_orders,
    shield_destinations,
    shield_face_priorities,
    swarm_prioritizes_attack,
    weakness_kind,
)
from .geometry import BOARD_SIZE, DELTAS, OPPOSITE, RAYS, SIDE_INDEX, SIDES
from .preview import PreviewRandom
from .preview import preview_seed as seed_for_preview
from .state import (
    CELL_BLOCKED,
    PLAYER_AI,
    PLAYER_HUMAN,
    PLAYER_NONE,
    BattleStone,
    Cell,
    FastState,
)


class FastSimulator:
    """Pure Python implementation of the headless Godot match rules."""

    def __init__(self, catalog: StoneCatalog | None = None) -> None:
        self.catalog = catalog or StoneCatalog()
        self.state: FastState | None = None
        self.opponent_rng = random.Random()
        self._preview_sources: dict[tuple[str, int], BattleStone] = {}
        self._reply_threat_cache = self.catalog.reply_threat_cache

    def reset(self, config: dict[str, Any]) -> dict[str, Any]:
        self._validate_config(config)
        seed = int(config["seed"])
        setup_rng = random.Random(seed)
        state = FastState(self.catalog)
        state.rng.seed(seed)
        if config.get("portable_rng", False):
            state.rng = PreviewRandom(seed)
        state.hands = {1: list(config["human_deck"]), 2: list(config["ai_deck"])}
        state.gods = {1: str(config["human_god"]), 2: str(config["ai_god"])}
        blocked = (
            [list(item) for item in config["blocked"]]
            if "blocked" in config
            else self._draw_blocked(setup_rng)
        )
        self._validate_blocked(blocked)
        for row, col in blocked:
            state.board[_index(int(row), int(col))].cell_type = CELL_BLOCKED
            state.empty_playable_cells -= 1
        first = int(config.get("first_player", 0))
        if first == 0:
            first = PLAYER_HUMAN if setup_rng.randrange(2) == 0 else PLAYER_AI
        if first not in (PLAYER_HUMAN, PLAYER_AI):
            raise ValueError("first_player doit valoir 1 ou 2")
        state.current_player = first
        self.state = state
        self.opponent_rng.seed(seed ^ 0x5A17C9)
        self._update_outcome()
        return {"success": True, "blocked": blocked, "first_player": first}

    def legal_actions(self) -> list[dict[str, Any]]:
        state = self._require_state()
        if state.is_game_over:
            return []
        result: list[dict[str, Any]] = []
        for index, cell in enumerate(state.board):
            if cell.cell_type == CELL_BLOCKED or cell.owner != PLAYER_NONE:
                continue
            row, col = divmod(index, BOARD_SIZE)
            for stone_id in state.hands[state.current_player]:
                result.append({"row": row, "col": col, "stone_id": stone_id})
        return result

    def step(self, action: dict[str, Any]) -> dict[str, Any]:
        state = self._require_state()
        if state.is_game_over:
            raise ValueError("la partie est terminee")
        player = state.current_player
        result = self.apply_move(
            state,
            int(action.get("row", -1)),
            int(action.get("col", -1)),
            str(action.get("stone_id", "")),
            player,
        )
        self._update_outcome()
        if not state.is_game_over:
            state.current_player = _other(player)
        return {
            "success": True,
            "player": player,
            "done": state.is_game_over,
            "winner": state.winner,
            **result,
        }

    def choose_profile_action(self, precision: float, anticipation: bool) -> dict[str, Any]:
        state = self._require_state()
        moves = self.legal_actions()
        if not moves:
            raise RuntimeError("aucune decision possible")
        if precision <= 0.0:
            return dict(moves[self.opponent_rng.randrange(len(moves))])
        plays_best = self.opponent_rng.random() < precision
        values = self.profile_action_scores(anticipation)
        hand = state.hands[state.current_player]
        scored = [
            (move, values[hand.index(move["stone_id"]) * 16 + move["row"] * 4 + move["col"]])
            for move in moves
        ]
        best = max(value for _move, value in scored)
        temperature = (1.0 - precision) / precision
        weights = [1.0 if best - value <= 1e-6 else 0.0 for _move, value in scored]
        if not plays_best:
            weights = [
                math.exp(-(best - value) / temperature) if temperature > 0 else 0.0
                for _move, value in scored
            ]
        return dict(scored[_weighted_index(weights, self.opponent_rng)][0])

    def profile_action_scores(self, anticipation: bool) -> dict[int, float]:
        """Native teacher policy; never substitute the RL feature envelope."""
        from .profile_teacher import ProfileEvaluator

        return ProfileEvaluator(self, anticipation).scores()

    def tactical_action_scores(
        self, observer: int, action_filter: set[int] | None = None
    ) -> dict[int, tuple[float, ...]]:
        """Return deterministic public consequences for every legal action.

        These are the independent RL features, not the native teacher scores.
        They never select an action or consume match/opponent RNG.
        """
        state = self._require_state()
        if observer not in (PLAYER_HUMAN, PLAYER_AI):
            raise ValueError("observer doit valoir 1 ou 2")
        if state.is_game_over or state.current_player != observer:
            return {}
        hand = state.hands[observer]
        reply_player = _other(observer)
        reply_profile = self._reply_threat_profile(state, reply_player)
        result: dict[int, tuple[float, ...]] = {}
        for move in self.legal_actions():
            stone_id = str(move["stone_id"])
            hand_slot = hand.index(stone_id)
            action = hand_slot * 16 + int(move["row"]) * 4 + int(move["col"])
            if action_filter is not None and action not in action_filter:
                continue
            immediate, anticipated = self._anticipated_consequences(state, move, reply_profile)
            definition = self.catalog.definition(stone_id)
            stochastic = bool(definition.get("random_blades", 0) or definition.get("coin_flip", ""))
            reply_threat = max(0.0, immediate - anticipated)
            # Placement is +1 material; converting an enemy owner is +2.
            material_delta = 1.0 + 2.0 * immediate
            result[action] = (
                float(immediate),
                float(anticipated),
                float(reply_threat),
                float(stochastic),
                float(material_delta),
            )
        return result

    def _anticipated_consequences(
        self, state: FastState, move: dict[str, Any], reply_profile: ReplyThreatProfile
    ) -> tuple[float, float]:
        """Return captures and anticipated value from the same simulations.

        Tactical features need both values. Previously every action was
        previewed once for immediate captures and then cloned four more times
        for anticipation. Captures are already known inside the anticipated
        simulations, so reusing them removes a redundant rules pass.
        """
        definition = self.catalog.definition(str(move["stone_id"]))
        samples = (
            4 if bool(definition.get("random_blades", 0) or definition.get("coin_flip", "")) else 1
        )
        reply_player = _other(state.current_player)
        capture_total = 0.0
        anticipated_total = 0.0
        for sample in range(samples):
            preview_seed = seed_for_preview(
                str(move["stone_id"]), int(move["row"]), int(move["col"]), sample
            )
            simulation = state.clone()
            simulation.rng = PreviewRandom(preview_seed)
            result = self.apply_move(
                simulation,
                int(move["row"]),
                int(move["col"]),
                str(move["stone_id"]),
                state.current_player,
            )
            captures = float(len(result["captures"]))
            capture_total += captures
            anticipated_total += captures - self._public_reply_threat(
                simulation, reply_player, reply_profile
            )
        return capture_total / samples, anticipated_total / samples

    def apply_move(
        self, state: FastState, row: int, col: int, stone_id: str, player: int
    ) -> dict[str, Any]:
        if not self._valid_placement(state, row, col, stone_id, player):
            raise ValueError("invalid_placement")
        definition = self.catalog.definition(stone_id)
        stone = BattleStone.from_definition(stone_id, definition, state.next_instance_id)
        state.next_instance_id += 1
        placement_effects = self._placement_effects(state, stone, definition)
        cell = state.board[_index(row, col)]
        cell.stone_id, cell.stone, cell.owner, cell.placed_by = stone_id, stone, player, player
        state.empty_playable_cells -= 1
        state.hands[player].remove(stone_id)
        pre_attack_effects = self._update_miasma(state, row, col, skip_new_monster=True)
        self._recalculate_swarm(state)
        attack_plan = self._resolve_attacks(state, row, col, player, stone)
        captures = attack_plan["captures"]
        for capture in captures:
            captured = state.board[_index(capture["row"], capture["col"])]
            captured.owner = player
            captured.stone.miasma_targets = 0
        effects = self._post_attack_effects(state, stone, row, col, attack_plan)
        self._recalculate_swarm(state)
        return {
            "captures": captures,
            "attacks": attack_plan["attacks"],
            "effects": effects,
            "placement_effects": placement_effects,
            "pre_attack_effects": pre_attack_effects,
            "placement": {
                "row": row,
                "col": col,
                "stone_id": stone_id,
                "owner": player,
                "placement_effects": placement_effects,
                "pre_attack_effects": pre_attack_effects,
            },
        }

    def serialize_for_player(self, observer: int) -> dict[str, Any]:
        state = self._require_state()
        opponent = _other(observer)
        board: list[dict[str, Any]] = []
        for cell in state.board:
            board.append(
                {
                    "cell_type": cell.cell_type,
                    "owner": cell.owner,
                    "placed_by": cell.placed_by,
                    "stone": self._serialize_stone(cell.stone) if cell.stone else None,
                }
            )
        return {
            "schema_version": 1,
            "observer": observer,
            "board_size": BOARD_SIZE,
            "board": board,
            "hand": [self._serialize_definition(stone_id) for stone_id in state.hands[observer]],
            "opponent_hand_size": len(state.hands[opponent]),
            "current_player": state.current_player,
            "empty_playable_cells": state.empty_playable_cells,
            "score_human": state.score_human,
            "score_ai": state.score_ai,
            "is_game_over": state.is_game_over,
            "winner": state.winner,
            "human_god": state.gods[1],
            "ai_god": state.gods[2],
        }

    def _move_value(
        self,
        state: FastState,
        move: dict[str, Any],
        anticipation: bool,
        reply_profile: ReplyThreatProfile | None = None,
    ) -> float:
        definition = self.catalog.definition(str(move["stone_id"]))
        stochastic = bool(definition.get("random_blades", 0) or definition.get("coin_flip", ""))
        samples = 4 if stochastic else 1
        reply_player = _other(state.current_player)
        if anticipation and reply_profile is None:
            reply_profile = self._reply_threat_profile(state, reply_player)
        total = 0.0
        for sample in range(samples):
            preview_seed = seed_for_preview(
                str(move["stone_id"]), int(move["row"]), int(move["col"]), sample
            )
            if not anticipation:
                if "swarm" in definition.get("effects", ()):
                    total += self._preview_swarm_capture_count(
                        state,
                        int(move["row"]),
                        int(move["col"]),
                        str(move["stone_id"]),
                        state.current_player,
                    )
                else:
                    total += self._preview_capture_count(
                        state,
                        int(move["row"]),
                        int(move["col"]),
                        str(move["stone_id"]),
                        state.current_player,
                        preview_seed,
                    )
                continue
            simulation = state.clone()
            simulation.rng = PreviewRandom(preview_seed)
            result = self.apply_move(
                simulation,
                int(move["row"]),
                int(move["col"]),
                str(move["stone_id"]),
                state.current_player,
            )
            value = float(len(result["captures"]))
            if anticipation:
                value -= self._public_reply_threat(simulation, reply_player, reply_profile)
            total += value
        return total / samples

    def _preview_capture_count(
        self, state: FastState, row: int, col: int, stone_id: str, player: int, seed: int
    ) -> float:
        """Score a non-swarm move without cloning or mutating the match.

        Post-attack effects cannot change captures already decided by
        AttackResolver. Avoiding them is equivalent to Godot's immediate
        capture evaluator and makes profile opponents inexpensive.
        """
        definition = self.catalog.definition(stone_id)
        key = (stone_id, seed)
        source = self._preview_sources.get(key)
        if source is None:
            source = BattleStone.from_definition(stone_id, definition)
            rng = PreviewRandom(seed)
            for _ in range(int(definition.get("random_blades", 0))):
                candidates = [side for side in range(4) if source.free_slots(side) > 0]
                if not candidates:
                    break
                source.random_blades[candidates[rng.randrange(len(candidates))]] += 1
            axis = str(definition.get("coin_flip", ""))
            if axis:
                source.coin_flipped = rng.randrange(2) == 1
                if source.coin_flipped:
                    first, second = (2, 3) if axis == "horizontal" else (0, 1)
                    for values in (source.base, source.random_blades, source.long, source.shields):
                        values[first], values[second] = values[second], values[first]
            self._preview_sources[key] = source
        return float(self._count_captures(state, row, col, player, source))

    def _preview_swarm_capture_count(
        self, state: FastState, row: int, col: int, stone_id: str, player: int
    ) -> float:
        source = BattleStone.from_definition(
            stone_id, self.catalog.definition(stone_id), state.next_instance_id
        )
        if self.catalog.affinity(stone_id) not in ("neutral", state.gods[player]):
            return float(self._count_captures(state, row, col, player, source))
        source_index = _index(row, col)
        active = {
            index
            for index, cell in enumerate(state.board)
            if cell.owner == player and self._active_power(state, cell, "swarm")
        }
        active.add(source_index)
        members = self._swarm_component(active, source_index)
        # The full resolver starts from the lowest index in the component.
        if min(members) != source_index:
            members = self._swarm_component(set(members), min(members))
        self._apply_swarm_bonus(state, source, source_index, members, player)
        return float(self._count_captures(state, row, col, player, source))

    @staticmethod
    def _swarm_component(active: set[int], start: int) -> list[int]:
        members: list[int] = []
        pending = [start]
        visited = {start}
        while pending:
            current = pending.pop()
            members.append(current)
            current_row, current_col = divmod(current, BOARD_SIZE)
            for neighbor in _adjacent_indices(current_row, current_col):
                if neighbor in active and neighbor not in visited:
                    visited.add(neighbor)
                    pending.append(neighbor)
        return members

    @staticmethod
    def _apply_swarm_bonus(
        state: FastState,
        stone: BattleStone,
        member: int,
        component: list[int],
        owner: int,
    ) -> None:
        placements = stone.swarm_placements
        if len(component) < 2:
            if placements:
                placements.clear()
                stone.swarm[:] = [0] * 4
            return
        donors = [stone if index == member else state.board[index].stone for index in component]
        if len(placements) == len(donors) and all(
            donor.instance_id in placements for donor in donors
        ):
            return
        active = {donor.instance_id for donor in donors}
        for donor_id in placements.keys() - active:
            for side in placements.pop(donor_id):
                stone.swarm[side] -= 1
        orders = SWARM_ROTATIONS
        if swarm_prioritizes_attack(power_tier(state.catalog.definition(stone.stone_id))):
            orders = advanced_swarm_orders(state, member, owner)
        for donor in donors:
            placed = placements.setdefault(donor.instance_id, [])
            if placed:
                continue
            first, second = sorted((stone.instance_id, donor.instance_id))
            start_side = _stable_seed(first, second, stone.instance_id) % 4
            for side in orders[start_side]:
                if stone.free_slots(side) > 0:
                    stone.swarm[side] += 1
                    placed.append(side)
                    break

    def _count_captures(
        self, state: FastState, row: int, col: int, player: int, source: BattleStone
    ) -> int:
        """Allocation-free capture count used only by the profile evaluator."""
        captures = 0
        aura_kind = 0
        if source.stone_id and state.catalog.affinity(source.stone_id) in (
            "neutral",
            state.gods[player],
        ):
            aura_kind = weakness_kind(state.catalog.definition(source.stone_id).get("effects", ()))
        affected = WEAKNESS_TARGETS[aura_kind - 1][_index(row, col)] if aura_kind else ()
        for side, (dr, dc) in enumerate(DELTAS):
            long_count = source.long[side]
            if source.normal(side) + long_count == 0:
                continue
            adjacent_strength = source.attack(side)
            ranged_strength = source.ranged_attack(side)
            for distance in range(1, BOARD_SIZE + 1):
                target_row, target_col = row + dr * distance, col + dc * distance
                if not _inside(target_row, target_col) or (distance > 1 and long_count == 0):
                    break
                cell = state.board[_index(target_row, target_col)]
                if cell.cell_type == CELL_BLOCKED:
                    break
                if cell.owner in (PLAYER_NONE, player) or cell.stone is None:
                    continue
                strength = adjacent_strength if distance == 1 else ranged_strength
                defense_side = OPPOSITE[side]
                defense = cell.stone.defense(defense_side)
                if _index(target_row, target_col) in affected:
                    defense = max(defense - 1, cell.stone.shields[defense_side])
                success = strength > defense
                captures += int(success)
                if not success or long_count == 0:
                    break
        return captures

    def _reply_threat_profile(self, state: FastState, player: int) -> ReplyThreatProfile:
        played_lineages = {
            self.catalog.lineage(cell.stone_id)
            for cell in state.board
            if cell.placed_by == player and cell.stone_id
        }
        return self._reply_threat_cache.profile(
            state.gods[player], played_lineages, len(state.hands[player])
        )

    def _public_reply_threat(
        self, state: FastState, player: int, profile: ReplyThreatProfile | None = None
    ) -> float:
        """Public upper bound used exclusively by the RL feature contract.

        The native teacher integrates hidden lineages in profile_teacher.py.
        This separate feature combines a directional attack envelope and never
        reads the real hidden cards. Do not use it to select teacher moves.
        """
        profile = profile or self._reply_threat_profile(state, player)
        if profile.god_id != state.gods[player]:
            raise ValueError("profil de riposte incompatible avec le dieu")
        if not profile.has_cards:
            return 0.0
        best = 0
        for index, cell in enumerate(state.board):
            if cell.cell_type == CELL_BLOCKED or cell.owner != PLAYER_NONE:
                continue
            captures = sum(
                self._directional_reply_captures(
                    state, index, player, side, profile.adjacent[side], profile.ranged[side]
                )
                for side in range(4)
            )
            best = max(best, captures)
        return float(best)

    @staticmethod
    def _directional_reply_captures(
        state: FastState, origin: int, player: int, side: int, adjacent: int, ranged: int
    ) -> int:
        if adjacent <= 0:
            return 0
        captures = 0
        for distance, target in enumerate(RAYS[origin][side], start=1):
            if distance > 1 and ranged <= 0:
                break
            cell = state.board[target]
            if cell.cell_type == CELL_BLOCKED:
                break
            if cell.owner in (PLAYER_NONE, player) or cell.stone is None:
                continue
            strength = adjacent if distance == 1 else ranged
            success = strength > cell.stone.defense(OPPOSITE[side])
            captures += int(success)
            if not success or ranged <= 0:
                break
        return captures

    def _resolve_attacks(
        self, state: FastState, row: int, col: int, player: int, source: BattleStone
    ) -> dict[str, Any]:
        captures: list[dict[str, Any]] = []
        attacks: list[dict[str, Any]] = []
        pillage_ties: list[dict[str, Any]] = []
        for side, (dr, dc) in enumerate(DELTAS):
            normal_count, long_count = source.normal(side), source.long[side]
            if normal_count + long_count == 0:
                continue
            hits: list[dict[str, Any]] = []
            adjacent_enemy = False
            endpoint: dict[str, Any] = {}
            for distance in range(1, BOARD_SIZE + 1):
                target_row, target_col = row + dr * distance, col + dc * distance
                endpoint = {
                    "row": target_row,
                    "col": target_col,
                    "distance": distance,
                    "type": "exit",
                }
                if not _inside(target_row, target_col):
                    break
                if distance > 1 and long_count == 0:
                    break
                target_cell = state.board[_index(target_row, target_col)]
                if target_cell.cell_type == CELL_BLOCKED:
                    endpoint["type"] = "blocked"
                    break
                if (
                    target_cell.owner == PLAYER_NONE
                    or target_cell.owner == player
                    or target_cell.stone is None
                ):
                    continue
                adjacent_enemy = adjacent_enemy or distance == 1
                target = target_cell.stone
                defense_side = OPPOSITE[side]
                strength = source.attack(side) if distance == 1 else source.ranged_attack(side)
                defense = target.defense(defense_side)
                success = strength > defense
                hit = {
                    "row": target_row,
                    "col": target_col,
                    "distance": distance,
                    "attack": strength,
                    "defense": defense,
                    "success": success,
                }
                hits.append(hit)
                tied = (
                    distance == 1
                    and strength > 0
                    and strength == defense
                    and self.catalog.has_effect(source.stone_id, "shield_theft")
                )
                if success or tied:
                    markers = target.defending_marker_indices(defense_side)
                    if tied:
                        markers = markers[: (defense + 1) // 2]
                    (pillage_ties if tied else captures).append(
                        {
                            "row": target_row,
                            "col": target_col,
                            "direction": SIDES[side],
                            "distance": distance,
                            "defense_side": SIDES[defense_side],
                            "stolen_strength": len(markers),
                            "stolen_markers": markers,
                        }
                    )
                if not success or long_count == 0:
                    endpoint["type"] = "enemy"
                    break
            if hits:
                attacks.append(
                    {
                        "direction": SIDES[side],
                        "adjacent_enemy": adjacent_enemy,
                        "normal_count": normal_count if adjacent_enemy else 0,
                        "long_count": long_count,
                        "hits": hits,
                        "endpoint": endpoint,
                    }
                )
        return {"captures": captures, "attacks": attacks, "pillage_ties": pillage_ties}

    def _placement_effects(
        self, state: FastState, stone: BattleStone, definition: dict[str, Any]
    ) -> list[dict[str, Any]]:
        events: list[dict[str, Any]] = []
        for _ in range(int(definition.get("random_blades", 0))):
            candidates = [side for side in range(4) if stone.free_slots(side) > 0]
            if not candidates:
                break
            chosen = candidates[state.draw_index(len(candidates))]
            stone.random_blades[chosen] += 1
            events.append({"type": "random_blade", "side": SIDES[chosen]})
        axis = str(definition.get("coin_flip", ""))
        if axis:
            flipped = state.draw_index(2) == 1
            stone.coin_flipped = flipped
            if flipped:
                first, second = (2, 3) if axis == "horizontal" else (0, 1)
                for values in (stone.base, stone.random_blades, stone.long, stone.shields):
                    values[first], values[second] = values[second], values[first]
            events.append({"type": "coin_flip", "axis": axis, "flipped": flipped})
        return events

    def _post_attack_effects(
        self, state: FastState, source: BattleStone, row: int, col: int, attack_plan: dict
    ) -> list[dict[str, Any]]:
        events = self._update_miasma(state, row, col)
        if self.catalog.has_effect(source.stone_id, "shield_theft"):
            origins = attack_plan["captures"] + attack_plan["pillage_ties"]
            events.extend(self._shield_theft(state, source, row, col, origins))
        return events

    def _update_miasma(
        self, state: FastState, source_row: int, source_col: int, *, skip_new_monster: bool = False
    ) -> list[dict[str, Any]]:
        source_index = _index(source_row, source_col)
        strength = [0] * len(state.board)
        origins = [-1] * len(state.board)
        kinds = [0] * len(state.board)
        for index, cell in enumerate(state.board):
            if (
                cell.stone is None
                or cell.owner == PLAYER_NONE
                or self.catalog.affinity(cell.stone_id) not in ("neutral", state.gods[cell.owner])
            ):
                continue
            kind = weakness_kind(self.catalog.definition(cell.stone_id).get("effects", ()))
            if not kind:
                continue
            kinds[index] = kind
            new_cast = skip_new_monster and index == source_index
            for target in WEAKNESS_TARGETS[kind - 1][index]:
                owner = state.board[target].owner
                if new_cast and owner not in (PLAYER_NONE, cell.owner):
                    cell.stone.miasma_targets |= 1 << target
                if not cell.stone.miasma_targets & (1 << target):
                    continue
                strength[target] += 1
                if origins[target] < 0 or index == source_index:
                    origins[target] = index

        events: list[dict[str, Any]] = []
        for index, cell in enumerate(state.board):
            if cell.stone is None or (skip_new_monster and index == source_index):
                continue
            aura = strength[index]
            if aura == cell.stone.miasma_weakness:
                continue
            before = cell.stone.weakness
            increased = aura > cell.stone.miasma_weakness
            cell.stone.miasma_weakness = aura
            row, col = divmod(index, BOARD_SIZE)
            origin = origins[index]
            origin_row, origin_col = divmod(origin, BOARD_SIZE) if increased else (-1, -1)
            events.append(
                {
                    "type": "weaken" if increased else "weakness_expired",
                    "row": row,
                    "col": col,
                    "amount": abs(cell.stone.weakness - before),
                    "weakness_before": before,
                    "weakness_after": cell.stone.weakness,
                    "source_row": origin_row,
                    "source_col": origin_col,
                    "scope": WEAKNESS_SCOPES[kinds[origin] - 1] if increased else "adjacent",
                }
            )
        return events

    def _shield_theft(
        self,
        state: FastState,
        source: BattleStone,
        row: int,
        col: int,
        origins: list[dict[str, Any]],
    ) -> list[dict[str, Any]]:
        before = _side_dict(source.shields)
        placements: list[str] = []
        transfers: list[dict[str, Any]] = []
        priorities = shield_face_priorities(state, _index(row, col))
        marker_counts = [source.marker_count(side) for side in range(4)]
        for origin in origins:
            attacking = SIDE_INDEX[origin["direction"]]
            for marker_index in origin["stolen_markers"]:
                candidates = shield_destinations(priorities, attacking, marker_counts)
                if not candidates:
                    continue
                destination = candidates[state.draw_index(len(candidates))]
                source.shields[destination] += 1
                marker_counts[destination] += 1
                placements.append(SIDES[destination])
                transfers.append(
                    {
                        "row": origin["row"],
                        "col": origin["col"],
                        "direction": origin["direction"],
                        "defense_side": origin["defense_side"],
                        "marker_index": marker_index,
                        "candidate_sides": [SIDES[item] for item in candidates],
                        "destination_side": SIDES[destination],
                    }
                )
        if not transfers:
            return []
        return [
            {
                "type": "shield_theft",
                "row": row,
                "col": col,
                "amount": len(transfers),
                "placements": placements,
                "shields_before": before,
                "origins": origins,
                "transfers": transfers,
            }
        ]

    def _recalculate_swarm(self, state: FastState) -> None:
        members: dict[int, set[int]] = {PLAYER_HUMAN: set(), PLAYER_AI: set()}
        for index, cell in enumerate(state.board):
            if cell.stone is None or not self.catalog.has_effect(cell.stone.stone_id, "swarm"):
                continue
            if self._active_power(state, cell, "swarm"):
                members[cell.owner].add(index)
            elif cell.stone.swarm_placements:
                cell.stone.swarm_placements.clear()
                cell.stone.swarm[:] = [0] * 4
        for remaining in members.values():
            while remaining:
                component = self._swarm_component(remaining, min(remaining))
                remaining.difference_update(component)
                for member in component:
                    stone = state.board[member].stone
                    assert stone is not None
                    self._apply_swarm_bonus(
                        state, stone, member, component, state.board[member].owner
                    )

    def _active_power(self, state: FastState, cell: Cell, effect: str) -> bool:
        if cell.owner == PLAYER_NONE or cell.stone is None:
            return False
        if not self.catalog.has_effect(cell.stone.stone_id, effect):
            return False
        affinity = self.catalog.affinity(cell.stone.stone_id)
        return bool(affinity and affinity in ("neutral", state.gods[cell.owner]))

    def _serialize_definition(self, stone_id: str) -> dict[str, Any]:
        definition = self.catalog.definition(stone_id)
        return {
            "stone_id": stone_id,
            "affinity": definition["affinity"],
            "level": int(definition.get("level", 1)),
            "power_tier": power_tier(definition),
            "blades": dict(definition.get("blades", {})),
            "long_blades": dict(definition.get("long_blades", {})),
            "shields": dict(definition.get("shields", {})),
            "random_blades": int(definition.get("random_blades", 0)),
            "effects": list(definition.get("effects", [])),
            "coin_flip": str(definition.get("coin_flip", "")),
        }

    def _serialize_stone(self, stone: BattleStone) -> dict[str, Any]:
        result = self._serialize_definition(stone.stone_id)
        result.update(
            {
                "instance_id": stone.instance_id,
                "base_blades": _side_dict(stone.base),
                "random_blade_sides": _side_dict(stone.random_blades),
                "long_blade_sides": _side_dict(stone.long),
                "shield_sides": _side_dict(stone.shields),
                "swarm_blades": _side_dict(stone.swarm),
                "swarm_placements": {
                    str(donor): [SIDES[side] for side in sides]
                    for donor, sides in stone.swarm_placements.items()
                },
                "miasma_weakness": stone.miasma_weakness,
                "miasma_targets": stone.miasma_targets,
                "temporary_weakness": stone.temporary_weakness,
                "temporary_weakness_owner": stone.temporary_weakness_owner,
                "coin_flipped": stone.coin_flipped,
            }
        )
        return result

    def _update_outcome(self) -> None:
        state = self._require_state()
        state.score_human = sum(cell.owner == PLAYER_HUMAN for cell in state.board)
        state.score_ai = sum(cell.owner == PLAYER_AI for cell in state.board)
        state.is_game_over = state.empty_playable_cells <= 0
        if state.is_game_over:
            state.winner = (
                PLAYER_HUMAN
                if state.score_human > state.score_ai
                else PLAYER_AI
                if state.score_ai > state.score_human
                else PLAYER_NONE
            )

    def _valid_placement(
        self, state: FastState, row: int, col: int, stone_id: str, player: int
    ) -> bool:
        if player not in (1, 2) or not _inside(row, col) or stone_id not in state.hands[player]:
            return False
        cell = state.board[_index(row, col)]
        return cell.cell_type != CELL_BLOCKED and cell.owner == PLAYER_NONE and not cell.stone_id

    def _validate_config(self, config: dict[str, Any]) -> None:
        if "seed" not in config or int(config["seed"]) != config["seed"]:
            raise ValueError("seed entier obligatoire")
        for side in ("human", "ai"):
            god = str(config.get(f"{side}_god", ""))
            deck = config.get(f"{side}_deck")
            if god not in self.catalog.gods:
                raise ValueError(f"dieu inconnu pour {side}")
            if not isinstance(deck, (list, tuple)) or len(deck) != 8:
                raise ValueError(f"{side}_deck invalide")
            if any(stone_id not in self.catalog.definitions for stone_id in deck):
                raise ValueError(f"pierre inconnue dans {side}_deck")

    @staticmethod
    def _validate_blocked(blocked: list[list[int]]) -> None:
        positions = {(int(row), int(col)) for row, col in blocked}
        if len(blocked) > 2 or len(positions) != len(blocked):
            raise ValueError("terrain bloque invalide")
        if any(not _inside(row, col) for row, col in positions):
            raise ValueError("case bloquee hors plateau")

    @staticmethod
    def _draw_blocked(rng: random.Random) -> list[list[int]]:
        roll = rng.randrange(100)
        count = 0 if roll < 40 else 1 if roll < 75 else 2
        cells = [[index // 4, index % 4] for index in range(16)]
        result: list[list[int]] = []
        for _ in range(count):
            result.append(cells.pop(rng.randrange(len(cells))))
        return result

    def _require_state(self) -> FastState:
        if self.state is None:
            raise RuntimeError("aucune partie active")
        return self.state


def _side_dict(values: list[int]) -> dict[str, int]:
    return {side: int(values[index]) for index, side in enumerate(SIDES)}


def _index(row: int, col: int) -> int:
    return row * BOARD_SIZE + col


def _inside(row: int, col: int) -> bool:
    return 0 <= row < BOARD_SIZE and 0 <= col < BOARD_SIZE


def _adjacent_indices(row: int, col: int) -> list[int]:
    return [_index(row + dr, col + dc) for dr, dc in DELTAS if _inside(row + dr, col + dc)]


def _other(player: int) -> int:
    return PLAYER_AI if player == PLAYER_HUMAN else PLAYER_HUMAN


def _weighted_index(weights: list[float], rng: random.Random) -> int:
    target = rng.random() * sum(weights)
    chosen = 0
    for index, weight in enumerate(weights):
        if weight <= 0:
            continue
        chosen = index
        target -= weight
        if target < 0:
            break
    return chosen


def _stable_seed(*parts: object) -> int:
    """Godot String.hash (DJB2/32), used by the production Swarm rule."""
    value = 5381
    for char in ":".join(map(str, parts)):
        value = (value * 33 + ord(char)) & 0xFFFFFFFF
    return value
