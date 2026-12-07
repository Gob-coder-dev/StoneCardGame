"""Shared placement rules for combat and tactical previews."""

from collections.abc import Sequence

from .geometry import RAYS
from .state import CELL_BLOCKED, MAX_MARKERS, PLAYER_NONE, FastState


def swarm_prioritizes_attack(tier: int) -> bool:
    return tier >= 3


WEAKNESS_EFFECTS = ("weaken_adjacent", "weaken_row", "weaken_column")
WEAKNESS_SCOPES = ("adjacent", "row", "column")
WEAKNESS_TARGETS = (
    tuple(tuple(ray[0] for ray in rays if ray) for rays in RAYS),
    tuple(rays[2] + rays[3] for rays in RAYS),
    tuple(rays[0] + rays[1] for rays in RAYS),
)


def weakness_kind(effects: Sequence[str]) -> int:
    return next((i + 1 for i, effect in enumerate(WEAKNESS_EFFECTS) if effect in effects), 0)


SWARM_ROTATIONS = tuple(tuple((start + offset) % 4 for offset in range(4)) for start in range(4))


def advanced_swarm_orders(
    state: FastState,
    origin: int,
    owner: int,
    *,
    owners: Sequence[int] | None = None,
) -> tuple[tuple[int, ...], ...]:
    """Rank faces, retaining the original cyclic order inside each priority."""
    priorities = [2] * 4
    for side, ray in enumerate(RAYS[origin]):
        if not ray or state.board[ray[0]].cell_type == CELL_BLOCKED:
            continue
        neighbor = state.board[ray[0]].owner if owners is None else owners[ray[0]]
        if neighbor != owner:
            priorities[side] = 1 if neighbor == PLAYER_NONE else 0
    return tuple(tuple(sorted(order, key=priorities.__getitem__)) for order in SWARM_ROTATIONS)


def shield_face_priorities(state: FastState, origin: int) -> tuple[list[int], ...]:
    groups: tuple[list[int], ...] = ([], [], [])
    for side, ray in enumerate(RAYS[origin]):
        neighbor = state.board[ray[0]] if ray else None
        if neighbor is None or neighbor.cell_type == CELL_BLOCKED:
            groups[2].append(side)
        else:
            groups[int(neighbor.owner != PLAYER_NONE)].append(side)
    return groups


def shield_destinations(
    priorities: tuple[list[int], ...], attacking_side: int, marker_counts: Sequence[int]
) -> list[int]:
    for sides in priorities:
        available = [
            side for side in sides if side != attacking_side and marker_counts[side] < MAX_MARKERS
        ]
        if available:
            return available
    return []
