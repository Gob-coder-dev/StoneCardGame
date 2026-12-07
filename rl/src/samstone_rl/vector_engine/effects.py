from __future__ import annotations

import numpy as np

from samstone_rl.fast_engine.combat_effects import (
    SWARM_ROTATIONS,
    advanced_swarm_orders,
    shield_destinations,
    shield_face_priorities,
)
from samstone_rl.fast_engine.core import BattleStone, FastSimulator, FastState, _stable_seed
from samstone_rl.fast_engine.preview import PreviewRandom, preview_seed
from samstone_rl.fast_engine.state import MAX_MARKERS, Cell

from .catalog import PREVIEW_SAMPLES, VectorStoneCatalog
from .geometry import (
    ACTION_CELLS,
    ADJACENCY,
    OPPOSITE_SIDES,
    ORIGIN_RAY_TARGETS,
    SIDES,
)


class VectorEffectResolver:
    """Resolve the effects that can change the dense combat preview."""

    def __init__(self, catalog: VectorStoneCatalog) -> None:
        self.catalog = catalog
        self._swarm_simulator = FastSimulator(catalog.numeric.source)

    def add_source_swarm(
        self,
        states: list[FastState],
        observers: list[int],
        board_stones: np.ndarray,
        owners: np.ndarray,
        instance_ids: np.ndarray,
        source_indices: np.ndarray,
        legal: np.ndarray,
        source_attack: np.ndarray,
        source_defense: np.ndarray,
    ) -> np.ndarray:
        """Apply the pre-attack Swarm bonus to hypothetical source stones."""
        changed = np.zeros_like(legal)
        source_effects = self.catalog.effect_flags[source_indices, 2]
        source_affinities = self.catalog.affinity_indices[source_indices]
        for batch, (state, player) in enumerate(zip(states, observers, strict=True)):
            god = self.catalog.numeric.god_index(state.gods[player])
            active_board = self._active_swarm_mask(state, owners[batch], board_stones[batch])
            for action in np.flatnonzero(legal[batch] & source_effects[batch]):
                if source_affinities[batch, action] not in (0, god):
                    continue
                origin = int(ACTION_CELLS[action])
                if not np.any(
                    active_board[ADJACENCY[origin]] & (owners[batch, ADJACENCY[origin]] == player)
                ):
                    continue
                active = active_board.copy()
                active[origin] = True
                hypothetical_owners = owners[batch].copy()
                hypothetical_owners[origin] = player
                component = self._component(active, hypothetical_owners, origin, player)
                if len(component) <= 1:
                    continue
                changed[batch, action] = True
                source_instance = int(state.next_instance_id)
                component_instances = instance_ids[batch].copy()
                component_instances[origin] = source_instance
                stone_index = int(source_indices[batch, action])
                stones = board_stones[batch].copy()
                stones[origin] = stone_index
                sample_count = PREVIEW_SAMPLES if self.catalog.stochastic[stone_index] else 1
                for sample in range(sample_count):
                    self._apply_member_bonus(
                        source_attack[batch, action, sample],
                        source_defense[batch, action, sample],
                        component,
                        origin,
                        component_instances,
                        stones,
                        state,
                        hypothetical_owners,
                    )
                if sample_count == 1:
                    source_attack[batch, action, 1:] = source_attack[batch, action, 0]
                    source_defense[batch, action, 1:] = source_defense[batch, action, 0]
        return changed

    def apply_post_move_effects(
        self,
        states: list[FastState],
        observers: list[int],
        board_stones: np.ndarray,
        source_indices: np.ndarray,
        captures: np.ndarray,
        ties: np.ndarray,
        legal: np.ndarray,
        source_swarm_changed: np.ndarray,
        raw_after: np.ndarray,
        source_shields: np.ndarray,
        defenses: np.ndarray,
    ) -> None:
        self._apply_shield_theft(
            states,
            source_indices,
            captures,
            ties,
            legal,
            raw_after,
            source_shields,
            defenses,
        )
        self._recalculate_changed_swarm(
            states,
            observers,
            board_stones,
            source_indices,
            captures,
            legal,
            source_swarm_changed,
            raw_after,
            source_shields,
        )

    def _apply_shield_theft(
        self,
        states: list[FastState],
        source_indices: np.ndarray,
        captures: np.ndarray,
        ties: np.ndarray,
        legal: np.ndarray,
        raw_after: np.ndarray,
        source_shields: np.ndarray,
        defenses: np.ndarray,
    ) -> None:
        pillage = self.catalog.effect_flags[source_indices, 3]
        candidates = legal & pillage & (captures.any(axis=(2, 3)) | ties.any(axis=(2, 3)))
        for batch, state in enumerate(states):
            for action in np.flatnonzero(candidates[batch]):
                origin = int(ACTION_CELLS[action])
                priorities = shield_face_priorities(state, origin)
                stone_index = int(source_indices[batch, action])
                stone_id = self.catalog.numeric.stone_ids[stone_index]
                definition = self.catalog.numeric.source.definition(stone_id)
                sample_count = PREVIEW_SAMPLES if self.catalog.stochastic[stone_index] else 1
                resolved: list[np.ndarray] = []
                for sample in range(sample_count):
                    shields = source_shields[batch, action, sample].copy()
                    marker_counts = (raw_after[batch, action, sample, origin] + shields).astype(
                        np.int8
                    )
                    rng = self._placement_rng(stone_id, definition, origin, sample)
                    miasma = "weaken_adjacent" in definition.get("effects", ()) and str(
                        definition["affinity"]
                    ) in ("neutral", state.gods[state.current_player])
                    for hits, tied in ((captures, False), (ties, True)):
                        for side, ray in enumerate(ORIGIN_RAY_TARGETS[origin]):
                            for distance, target in enumerate(ray):
                                if target < 0:
                                    break
                                if not hits[batch, action, sample, target]:
                                    continue
                                cell = state.board[int(target)]
                                defense_side = int(OPPOSITE_SIDES[side])
                                marker_total = int(defenses[batch, target, defense_side])
                                if distance == 0:
                                    marker_total = max(
                                        marker_total - int(miasma), cell.stone.shields[defense_side]
                                    )
                                if tied:
                                    marker_total = (marker_total + 1) // 2
                                for _ in range(marker_total):
                                    destinations = shield_destinations(
                                        priorities, side, marker_counts
                                    )
                                    if not destinations:
                                        break
                                    destination = destinations[rng.randrange(len(destinations))]
                                    shields[destination] += 1
                                    marker_counts[destination] += 1
                    resolved.append(shields)
                for sample in range(PREVIEW_SAMPLES):
                    chosen = resolved[sample if sample < sample_count else 0]
                    source_shields[batch, action, sample] = chosen

    def _recalculate_changed_swarm(
        self,
        states: list[FastState],
        observers: list[int],
        board_stones: np.ndarray,
        source_indices: np.ndarray,
        captures: np.ndarray,
        legal: np.ndarray,
        source_swarm_changed: np.ndarray,
        raw_after: np.ndarray,
        source_shields: np.ndarray,
    ) -> None:
        board_swarm = (board_stones >= 0) & self.catalog.effect_flags[
            np.maximum(board_stones, 0), 2
        ]
        captured_swarm = (captures & board_swarm[:, None, None, :]).any(axis=-1)
        changed = legal & (source_swarm_changed | captured_swarm.any(axis=-1))
        for batch, (state, player) in enumerate(zip(states, observers, strict=True)):
            swarm_cells = np.flatnonzero(board_swarm[batch])
            for action in np.flatnonzero(changed[batch]):
                origin = int(ACTION_CELLS[action])
                source_index = int(source_indices[batch, action])
                source_id = self.catalog.numeric.stone_ids[source_index]
                sample_count = PREVIEW_SAMPLES if self.catalog.stochastic[source_index] else 1
                for sample in range(sample_count):
                    joined = source_swarm_changed[batch, action]
                    captured = captured_swarm[batch, action, sample]
                    if not (joined or captured):
                        continue
                    preview = FastState(
                        state.catalog, board=[cell.clone() for cell in state.board], gods=state.gods
                    )
                    raw = self.catalog.attacks[source_index, origin, sample]
                    shields = self.catalog.defenses[source_index, origin, sample] - raw
                    # Allocation only needs the total occupied slots per face.
                    source = BattleStone(
                        source_id,
                        state.next_instance_id,
                        raw.tolist(),
                        [0] * 4,
                        [0] * 4,
                        shields.tolist(),
                        [0] * 4,
                    )
                    preview.board[origin] = Cell(stone_id=source_id, stone=source, owner=player)
                    if joined:
                        self._swarm_simulator._recalculate_swarm(preview)
                    if captured:
                        source.shields[:] = source_shields[batch, action, sample].tolist()
                        for target in np.flatnonzero(captures[batch, action, sample]):
                            preview.board[target].owner = player
                        self._swarm_simulator._recalculate_swarm(preview)
                    after = raw_after[batch, action, sample]
                    after[origin] = raw + source.swarm
                    for index in swarm_cells:
                        before = state.board[index].stone
                        resolved = preview.board[index].stone
                        if before.swarm != resolved.swarm:
                            after[index] += np.asarray(resolved.swarm, dtype=np.int8) - before.swarm
                if sample_count == 1:
                    raw_after[batch, action, 1:] = raw_after[batch, action, 0]

    @staticmethod
    def _component(active: np.ndarray, owners: np.ndarray, origin: int, owner: int) -> list[int]:
        reachable = {int(origin)}
        pending = [int(origin)]
        while pending:
            current = pending.pop()
            for neighbor in VectorEffectResolver._ordered_neighbors(current):
                if (
                    neighbor not in reachable
                    and active[neighbor]
                    and int(owners[neighbor]) == int(owner)
                ):
                    reachable.add(neighbor)
                    pending.append(neighbor)
        # Re-run from the same lowest start and neighbor order as the scalar
        # engine because contribution order influences saturated faces.
        start = min(reachable)
        ordered: list[int] = []
        visited = {start}
        pending = [start]
        while pending:
            current = pending.pop()
            ordered.append(current)
            for neighbor in VectorEffectResolver._ordered_neighbors(current):
                if neighbor in reachable and neighbor not in visited:
                    visited.add(neighbor)
                    pending.append(neighbor)
        return ordered

    def _active_swarm_mask(
        self, state: FastState, owners: np.ndarray, stones: np.ndarray
    ) -> np.ndarray:
        valid = stones >= 0
        safe = np.maximum(stones, 0)
        swarm = valid & self.catalog.effect_flags[safe, 2]
        affinities = self.catalog.affinity_indices[safe]
        god_indices = np.asarray(
            [
                0,
                self.catalog.numeric.god_index(state.gods[1]),
                self.catalog.numeric.god_index(state.gods[2]),
            ],
            dtype=np.int8,
        )
        return swarm & ((affinities == 0) | (affinities == god_indices[owners]))

    def _apply_member_bonus(
        self,
        attacks: np.ndarray,
        defenses: np.ndarray,
        component: list[int],
        member: int,
        instance_ids: np.ndarray,
        stones: np.ndarray,
        state: FastState,
        owners: np.ndarray,
    ) -> None:
        member_instance = int(instance_ids[member])
        orders = SWARM_ROTATIONS
        if self.catalog.advanced_swarm[stones[member]]:
            orders = advanced_swarm_orders(state, member, int(owners[member]), owners=owners)
        for other in component:
            other_instance = int(instance_ids[other])
            first, second = sorted((member_instance, other_instance))
            start = _stable_seed(first, second, member_instance) % SIDES
            for side in orders[start]:
                if defenses[side] < MAX_MARKERS:
                    attacks[side] += 1
                    defenses[side] += 1
                    break

    @staticmethod
    def _ordered_neighbors(origin: int) -> list[int]:
        return [int(target) for target in ORIGIN_RAY_TARGETS[origin, :, 0] if target >= 0]

    @staticmethod
    def _placement_rng(stone_id: str, definition: dict, origin: int, sample: int) -> PreviewRandom:
        rng = PreviewRandom(preview_seed(stone_id, origin // 4, origin % 4, sample))
        stone = BattleStone.from_definition(stone_id, definition)
        for _ in range(int(definition.get("random_blades", 0))):
            candidates = [side for side in range(SIDES) if stone.free_slots(side) > 0]
            if not candidates:
                break
            stone.random_blades[candidates[rng.randrange(len(candidates))]] += 1
        if definition.get("coin_flip", ""):
            rng.randrange(2)
        return rng
