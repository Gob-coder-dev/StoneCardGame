## Pillage : chaque symbole volé devient un bouclier sur une autre face que
## celle qui a attaqué. Le tirage privilégie les cases libres, puis occupées,
## puis les bords et les cases bloquées.
## Le tirage utilise le hasard de la partie ; la vue ne relance aucun tirage.
extends RefCounted
const BattleMonsterModel := preload("res://scripts/engine/BattleMonster.gd")
const SIDES = MonsterSide.ALL

static func resolve(state: GameState, source: BattleMonsterModel, row: int, col: int, origins: Array) -> Array:
	var effects: Array = []
	var shields_before := source.shields.duplicate()
	var placements: Array[String] = []
	var transfers: Array = []
	for origin in origins:
		var attacking_side := str(origin["direction"])
		for marker_index in origin.get("stolen_markers", []):
			var candidates: Array[String] = []
			var best_priority := 2
			for side in SIDES:
				if side == attacking_side or source.free_marker_slots(side) == 0:
					continue
				var priority := _placement_priority(state, row, col, side)
				if priority < best_priority:
					candidates.clear()
					best_priority = priority
				if priority == best_priority:
					candidates.append(side)
			# Sans place sur les trois autres faces, ce symbole est perdu.
			if candidates.is_empty():
				continue
			var destination := candidates[state.draw_random_index(candidates.size())]
			source.shields[destination] = int(source.shields.get(destination, 0)) + 1
			placements.append(destination)
			transfers.append({
				"row": origin["row"], "col": origin["col"],
				"direction": attacking_side,
				"defense_side": origin["defense_side"],
				"marker_index": marker_index,
				# Faces possibles au moment du tirage : l'animation les fait clignoter.
				"candidate_sides": candidates,
				"destination_side": destination
			})
	if not transfers.is_empty():
		effects.append(CombatEvents.shield_theft(row, col, placements, shields_before, origins, transfers))
	return effects


static func _placement_priority(state: GameState, row: int, col: int, side: String) -> int:
	var direction: Vector2i = MonsterSide.GRID[side]
	var neighbor_row := row + direction.x
	var neighbor_col := col + direction.y
	if not state.in_bounds(neighbor_row, neighbor_col):
		return 2
	var cell := state.get_cell(neighbor_row, neighbor_col)
	if cell["cell_type"] == GameState.CELL_BLOCKED:
		return 2
	return 0 if cell["owner"] == GameState.PLAYER_NONE else 1
