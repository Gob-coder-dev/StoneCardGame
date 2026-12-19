## Plan d'attaque pur. Les impacts sont calculés avant toute capture ou effet.
extends RefCounted
const BattleMonsterModel := preload("res://scripts/engine/BattleMonster.gd")
const SIDES = MonsterSide.ALL
const Board := preload("res://scripts/engine/combat/CombatBoard.gd")
const DIRECTIONS = MonsterSide.GRID
const OPPOSITE = MonsterSide.OPPOSITE
const Effects := preload("res://scripts/domain/MonsterEffects.gd")

static func resolve(state: GameState, row: int, col: int, player: int, source: BattleMonsterModel) -> Dictionary:
	var captures: Array = []
	var pillage_ties: Array = []
	var attacks: Array = []
	for direction in SIDES:
		var normal_count := source.normal_blades(direction)
		var long_count := int(source.long_blades.get(direction, 0))
		if normal_count + long_count == 0:
			continue
		var delta: Vector2i = DIRECTIONS[direction]
		var hits: Array = []
		var adjacent_enemy := false
		var endpoint := {}
		for distance in range(1, state.board_size + 1):
			var target_row := row + delta.x * distance
			var target_col := col + delta.y * distance
			endpoint = {"row": target_row, "col": target_col, "distance": distance, "type": "exit"}
			if not state.in_bounds(target_row, target_col):
				break
			if distance > 1 and long_count == 0:
				break
			var target_cell := state.get_cell(target_row, target_col)
			if target_cell["cell_type"] == GameState.CELL_BLOCKED:
				endpoint["type"] = "blocked"
				break
			if not Board.is_enemy(target_cell, player):
				continue
			adjacent_enemy = adjacent_enemy or distance == 1
			var target := Board.monster_at(target_cell)
			var defense_side: String = OPPOSITE[direction]
			var strength := source.attack(direction) if distance == 1 else source.ranged_attack(direction)
			var defense := target.defense(defense_side)
			var success := strength > defense
			hits.append({
				"row": target_row, "col": target_col, "distance": distance,
				"attack": strength, "defense": defense, "success": success
			})
			if success:
				captures.append(_capture_result(target_row, target_col, direction, distance, target, defense_side))
			elif (distance == 1 and strength > 0 and strength == defense
					and not source.neutralized and MonsterLoader.has_effect(source.monster_id, Effects.SHIELD_THEFT)):
				var tied := _capture_result(target_row, target_col, direction, distance, target, defense_side)
				tied["stolen_markers"] = tied["stolen_markers"].slice(0, ceili(defense / 2.0))
				tied["stolen_strength"] = tied["stolen_markers"].size()
				pillage_ties.append(tied)
			if not success or long_count == 0:
				endpoint["type"] = "enemy"
				break
			# Une capture laisse continuer les seules lames bleues, à leur force
			# distante initiale. Une résistance ou une case bloquée arrêtera le tir.
		if not hits.is_empty():
			attacks.append({
				"direction": direction, "adjacent_enemy": adjacent_enemy,
				"normal_count": normal_count if adjacent_enemy else 0,
				"long_count": long_count, "hits": hits, "endpoint": endpoint
			})
	return {"captures": captures, "attacks": attacks, "pillage_ties": pillage_ties}


static func _capture_result(row: int, col: int, direction: String, distance: int, target: BattleMonsterModel, defense_side: String) -> Dictionary:
	return {
		"row": row,
		"col": col,
		"direction": direction,
		"distance": distance,
		"defense_side": defense_side,
		"stolen_strength": target.attack(defense_side) + int(target.shields.get(defense_side, 0)),
		"stolen_markers": target.defending_marker_indices(defense_side)
	}
