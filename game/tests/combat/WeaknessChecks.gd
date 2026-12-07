extends "res://tests/support/CombatTestSuite.gd"

const WeaknessSystemModel := preload("res://scripts/engine/effects/WeaknessSystem.gd")

func run() -> void:
	await _test_weakening()

func _test_weakening() -> void:
	var local := _state_with_hands(["fx_weaken_local"], [])
	_force_instance(local, 1, 2, "fx_plain", GameState.PLAYER_AI)
	_force_instance(local, 1, 0, "fx_plain", GameState.PLAYER_HUMAN)
	var local_result := CombatResolverModel.apply_move(local, 1, 1, "fx_weaken_local", GameState.PLAYER_HUMAN)
	var neighbor: BattleMonsterModel = local.get_cell(1, 2)["monster"]
	var ally: BattleMonsterModel = local.get_cell(1, 0)["monster"]
	_check(neighbor.miasma_weakness == 1 and neighbor.attack("left") == 0, "l'aura du Miasme touche chaque face de la voisine")
	_check(ally.miasma_weakness == 0, "le Miasme épargne les pierres du lanceur")
	var pre_effects: Array = local_result["placement"]["pre_attack_effects"]
	_check(pre_effects.size() == 1
		and pre_effects[0].get("source_row", -1) == 1
		and pre_effects[0].get("weakness_before", -1) == 0
		and pre_effects[0].get("weakness_after", -1) == 1,
		"le Miasme décrit sa source et les valeurs visuelles avant/après")

	var equal_duel := _state_with_hands(["fx_weaken_attack1", "fx_plain"], [])
	_force_instance(equal_duel, 1, 2, "fx_plain", GameState.PLAYER_AI)
	var equal_result := CombatResolverModel.apply_move(equal_duel, 1, 1, "fx_weaken_attack1", GameState.PLAYER_HUMAN)
	var equal_target: BattleMonsterModel = equal_duel.get_cell(1, 2)["monster"]
	_check(equal_result["captures"].size() == 1 and equal_duel.get_cell(1, 2)["owner"] == GameState.PLAYER_HUMAN,
		"le Miasme fait basculer une égalité en capture dès sa pose")
	_check(equal_target.miasma_weakness == 0 and equal_target.defense("left") == 1,
		"la voisine récupère sa force après avoir rejoint le camp du Miasme")

	var winning_duel := _state_with_hands(["fx_weaken_attack2"], [])
	_force_instance(winning_duel, 1, 2, "fx_plain", GameState.PLAYER_AI)
	var winning_result := CombatResolverModel.apply_move(winning_duel, 1, 1, "fx_weaken_attack2", GameState.PLAYER_HUMAN)
	var captured_neighbor: BattleMonsterModel = winning_duel.get_cell(1, 2)["monster"]
	_check(winning_result["captures"].size() == 1 and winning_duel.get_cell(1, 2)["owner"] == GameState.PLAYER_HUMAN
		and captured_neighbor.miasma_weakness == 0, "le Miasme épargne une voisine que le coup vient de capturer")

	_test_miasma_aura()
	_test_axis_auras()


## Le Miasme est une aura : il touche aussi les cartes posées plus tard, se
## cumule et disparaît quand sa pierre passe chez un autre dieu.
func _test_miasma_aura() -> void:
	var later := _state_with_hands(["fx_plain"], ["fx_attack2"])
	later.human_god_id = "nerava"
	later.ai_god_id = "kharun"
	_force_instance(later, 1, 1, "fx_miasma_guard", GameState.PLAYER_HUMAN)
	# fx_attack2 (2 lames à droite) contre une défense de 1 : la capture n'a lieu
	# que si la carte posée frappe avant de subir l'aura (sinon 1 contre 1).
	var arrival := CombatResolverModel.apply_move(later, 1, 0, "fx_attack2", GameState.PLAYER_AI)
	var newcomer: BattleMonsterModel = later.get_cell(1, 0)["monster"]
	_check(arrival["captures"].size() == 1 and later.get_cell(1, 1)["owner"] == GameState.PLAYER_AI,
		"une carte posée à côté du Miasme attaque d'abord avec toute sa force")
	_check(newcomer.miasma_weakness == 0,
		"un Miasme capturé par un autre dieu n'affaiblit pas son nouveau voisin")

	var placed_next := _state_with_hands(["fx_plain"], ["fx_plain"])
	placed_next.human_god_id = "nerava"
	placed_next.ai_god_id = "kharun"
	_force_instance(placed_next, 1, 1, "fx_miasma_nerava", GameState.PLAYER_HUMAN)
	_force_instance(placed_next, 1, 3, "fx_miasma_nerava", GameState.PLAYER_HUMAN)
	var between := CombatResolverModel.apply_move(placed_next, 1, 2, "fx_plain", GameState.PLAYER_AI)
	var squeezed: BattleMonsterModel = placed_next.get_cell(1, 2)["monster"]
	_check(between["captures"].size() == 2 and squeezed.miasma_weakness == 0,
		"une carte qui capture les pierres Miasme voisines ne subit pas leur aura")

	var cumulative := _state_with_hands(["fx_plain"], ["fx_wall"])
	cumulative.human_god_id = "nerava"
	cumulative.ai_god_id = "kharun"
	# Les deux gardes résistent au mur posé entre elles, qui reste donc adverse.
	_force_instance(cumulative, 1, 1, "fx_miasma_guard", GameState.PLAYER_HUMAN)
	_force_instance(cumulative, 1, 3, "fx_miasma_guard", GameState.PLAYER_HUMAN)
	_force_instance(cumulative, 0, 1, "fx_strong_wall", GameState.PLAYER_HUMAN)
	var walled := CombatResolverModel.apply_move(cumulative, 1, 2, "fx_wall", GameState.PLAYER_AI)
	var wall: BattleMonsterModel = cumulative.get_cell(1, 2)["monster"]
	var weaken_events := 0
	for event in walled["effects"]:
		if event.get("type", "") == CombatEvents.WEAKEN:
			weaken_events += 1
	_check(wall.miasma_weakness == 2 and wall.attack("left") == 0 and wall.defense("left") == 1,
		"deux pierres Miasme voisines retirent 2 de force, sans toucher les boucliers")
	_check(weaken_events == 1 and walled["effects"][0].get("weakness_after", -1) == 2,
		"la carte posée reçoit un seul événement avec son malus total")

	# Capturer la pierre Miasme (1,1) pour le camp IA éteint son aura.
	cumulative.get_cell(1, 1)["owner"] = GameState.PLAYER_AI
	var relief := WeaknessSystemModel.update_miasma(cumulative, 1, 1)
	_check(wall.miasma_weakness == 1 and relief.size() == 1
		and relief[0].get("type", "") == CombatEvents.WEAKNESS_EXPIRED,
		"une pierre Miasme capturée par un autre dieu perd son aura et soulage sa voisine")
	cumulative.ai_god_id = "nerava"
	WeaknessSystemModel.update_miasma(cumulative, 1, 1)
	_check(cumulative.get_cell(0, 1)["monster"].miasma_weakness == 1,
		"chez un adversaire du même dieu, le Miasme capturé agit pour son nouveau camp")


func _test_axis_auras() -> void:
	var state := _state_with_hands(["fx_miasma_row", "fx_miasma_column"], ["fx_ranged_target"])
	state.human_god_id = "nerava"
	state.ai_god_id = "kharun"
	state.apply_blocked_cells([[1, 2]])
	_force_instance(state, 1, 3, "fx_wall", GameState.PLAYER_AI)
	_force_instance(state, 0, 3, "fx_plain", GameState.PLAYER_AI)
	_force_instance(state, 0, 1, "fx_plain", GameState.PLAYER_AI)
	_force_instance(state, 1, 0, "fx_plain", GameState.PLAYER_HUMAN)
	var row := CombatResolverModel.apply_move(state, 1, 1, "fx_miasma_row", GameState.PLAYER_HUMAN)
	var shared: BattleMonsterModel = state.get_cell(1, 3)["monster"]
	_check(row["placement"]["pre_attack_effects"].size() == 1
		and row["placement"]["pre_attack_effects"][0]["scope"] == "row" and shared.miasma_weakness == 1,
		"le Miasme de rangée atteint un ennemi au-delà d'une case bloquée")
	_check(state.get_cell(0, 1)["monster"].miasma_weakness == 0
		and state.get_cell(1, 0)["monster"].miasma_weakness == 0,
		"le Miasme de rangée épargne les alliés et les autres rangées")
	CombatResolverModel.apply_move(state, 2, 3, "fx_miasma_column", GameState.PLAYER_HUMAN)
	_check(shared.miasma_weakness == 2 and state.get_cell(0, 3)["monster"].miasma_weakness == 1,
		"le Miasme de colonne atteint deux ennemis et se cumule avec celui de rangée")
	var branch := state.clone()
	var later := CombatResolverModel.apply_move(branch, 3, 3, "fx_ranged_target", GameState.PLAYER_AI)
	_check(later["effects"].is_empty() and branch.get_cell(3, 3)["monster"].miasma_weakness == 0
		and branch.get_cell(1, 3)["monster"].miasma_weakness == 2,
		"une nouvelle cible sur l’axe reste indemne tandis que les cibles initiales gardent leur malus")
	state.get_cell(1, 1)["owner"] = GameState.PLAYER_AI
	WeaknessSystemModel.update_miasma(state, 1, 1)
	_check(shared.miasma_weakness == 1, "la capture du Miasme de rangée retire seulement sa contribution")
	state.get_cell(1, 3)["owner"] = GameState.PLAYER_HUMAN
	WeaknessSystemModel.update_miasma(state, 1, 3)
	state.get_cell(1, 3)["owner"] = GameState.PLAYER_AI
	WeaknessSystemModel.update_miasma(state, 1, 3)
	_check(shared.miasma_weakness == 0, "une vague ne se réactive pas quand une cible change à nouveau de camp")
