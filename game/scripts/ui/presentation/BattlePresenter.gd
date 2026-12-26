## Même vérification pour le clavier, un appui et l'aperçu du glisser-déposer.
## Le driver reste seul responsable de la soumission et du tour local.
extends RefCounted

const Symbols := preload("res://scripts/ui/MonsterSymbols.gd")


static func can_play(driver: MatchDriver) -> bool:
	return driver != null and driver.can_submit() \
		and not StoryService.blocks_placement()


static func placement_problem(driver: MatchDriver, monster_id: String, row: int, col: int) -> String:
	if driver == null or not driver.can_submit():
		return "Attends ton tour."
	if monster_id.is_empty():
		return "Choisis d’abord une carte."
	if StoryService.blocks_placement() or not StoryService.placement_allowed({"row": row,
			"col": col, "monster_id": monster_id, "owner": driver.local_side}):
		return "Suis l’indication du tutoriel."
	var state := driver.turn_manager.get_state()
	if PlacementRules.is_valid(state, row, col, monster_id, driver.local_side):
		return ""
	if state.in_bounds(row, col):
		var cell := state.get_cell(row, col)
		if cell["cell_type"] == GameState.CELL_BLOCKED:
			return "Cette case est bloquée."
		if cell["owner"] != GameState.PLAYER_NONE:
			return "Cette case est occupée."
	return "Choisis une case libre."


static func miasma_axis(driver: MatchDriver, monster_id: String) -> String:
	var affinity := MonsterLoader.monster_affinity(monster_id)
	if affinity != "neutral" and affinity != driver.turn_manager.get_state().god_of(driver.local_side):
		return ""
	for axis in Symbols.AXIAL_MIASMA:
		if MonsterLoader.has_effect(monster_id, Symbols.AXIAL_MIASMA[axis]):
			return axis
	return ""


static func local_turn(driver: MatchDriver) -> bool:
	var state := driver.turn_manager.get_state()
	return state != null and not state.is_game_over \
		and state.current_player == driver.local_side and driver.can_submit()


static func scores(local_side: int, first: int, second: int) -> Vector2i:
	return Vector2i(first, second) if local_side == GameState.PLAYER_ONE else Vector2i(second, first)
