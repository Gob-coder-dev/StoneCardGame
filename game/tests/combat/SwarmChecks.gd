extends "res://tests/support/CombatTestSuite.gd"

func run() -> void:
	await _test_swarm()
	_test_fixed_placements()

func _test_swarm() -> void:
	var state := _state_with_hands(["fx_swarm_a", "fx_swarm_b", "fx_swarm_c"], [])
	CombatResolverModel.apply_move(state, 0, 0, "fx_swarm_a", GameState.PLAYER_HUMAN)
	var second := CombatResolverModel.apply_move(state, 0, 1, "fx_swarm_b", GameState.PLAYER_HUMAN)
	var third := CombatResolverModel.apply_move(state, 0, 2, "fx_swarm_c", GameState.PLAYER_HUMAN)
	var a: BattleMonsterModel = state.get_cell(0, 0)["monster"]
	var b: BattleMonsterModel = state.get_cell(0, 1)["monster"]
	var c: BattleMonsterModel = state.get_cell(0, 2)["monster"]
	# Trois membres N1 : chacun contribue une lame au groupe.
	_check(_sum(a.swarm_blades) == 3 and _sum(b.swarm_blades) == 3 and _sum(c.swarm_blades) == 3,
		"trois cartes N1 reçoivent trois lames chacune")
	var second_event: Dictionary = second["placement"]["swarm_events"][0]
	var third_event: Dictionary = third["placement"]["swarm_events"][0]
	_check(second_event["members"].size() == 2 and second_event["links_after"].size() == 1,
		"la pose décrit les deux membres et leur nouvelle liaison Essaim")
	_check(third_event["members"].size() == 3 and third_event["links_after"].size() == 2,
		"l'impulsion de renfort reçoit toute la composante connectée")
	_check(CombatResolverModel.swarm_links(state).size() == 2,
		"le moteur expose les deux lianes persistantes du groupe sans règle visuelle dupliquée")
	state.get_cell(0, 1)["owner"] = GameState.PLAYER_AI
	CombatResolverModel.recalculate_swarm(state)
	_check(_sum(a.swarm_blades) == 0 and _sum(c.swarm_blades) == 0, "capturer un maillon casse immédiatement l'aura")

	var captured := _state_with_hands(
		["fx_swarm_a", "fx_swarm_b", "fx_swarm_c"], ["fx_strong_wall"])
	CombatResolverModel.apply_move(captured, 1, 0, "fx_swarm_a", GameState.PLAYER_HUMAN)
	CombatResolverModel.apply_move(captured, 1, 1, "fx_swarm_b", GameState.PLAYER_HUMAN)
	CombatResolverModel.apply_move(captured, 1, 2, "fx_swarm_c", GameState.PLAYER_HUMAN)
	var capture_result := CombatResolverModel.apply_move(
		captured, 0, 1, "fx_strong_wall", GameState.PLAYER_AI)
	var break_event: Dictionary = capture_result["swarm_events"][0]
	_check(capture_result["captures"].size() == 1
		and break_event["links_before"].size() == 2
		and break_event["links_after"].is_empty(),
		"la capture d'un maillon décrit les deux filaments rompus")
	var every_bonus_retracted := true
	for member in break_event["members"]:
		every_bonus_retracted = every_bonus_retracted \
			and _sum(member["before"]) == 3 and _sum(member["after"]) == 0
	_check(every_bonus_retracted,
		"la rupture fournit chaque lame à rétracter sans recalcul visuel")

	# Les cinq membres bénéficient tous du groupe ; la carte isolée n'en fait pas partie.
	var cross := _state_with_hands([], [])
	for cell in [[1, 1], [0, 1], [2, 1], [1, 0], [1, 2]]:
		_force_instance(cross, cell[0], cell[1], "fx_swarm_a", GameState.PLAYER_HUMAN)
	_force_instance(cross, 3, 3, "fx_swarm_a", GameState.PLAYER_HUMAN)
	CombatResolverModel.recalculate_swarm(cross)
	_check(_sum(cross.get_cell(1, 1)["monster"].swarm_blades) == 5
		and _sum(cross.get_cell(0, 1)["monster"].swarm_blades) == 5
		and _sum(cross.get_cell(3, 3)["monster"].swarm_blades) == 0,
		"cinq cartes N1 gagnent cinq lames chacune ; la carte isolée ne gagne rien")
	for side in MonsterSide.ALL:
		_check(cross.get_cell(0, 1)["monster"].marker_count(side) <= BattleMonster.MAX_MARKERS_PER_SIDE,
			"l'Essaim préserve la limite physique sur la face " + side)

	_test_god_rule()
	var mixed := _state_with_hands([], [])
	mixed.human_god_id = "sylkha"
	_force_instance(mixed, 0, 0, "porte_nid_n1", GameState.PLAYER_HUMAN)
	_force_instance(mixed, 0, 1, "bourgeon_mordant_n3", GameState.PLAYER_HUMAN)
	_force_instance(mixed, 0, 2, "nud_vivant_n4", GameState.PLAYER_HUMAN)
	CombatResolverModel.recalculate_swarm(mixed)
	for col in range(3):
		_check(_sum(mixed.get_cell(0, col)["monster"].swarm_blades) == 3,
			"un groupe N1/N3/N4 reçoit trois lames par membre")
	_test_advanced_priority()
	var tiers := _state_with_hands([], [])
	tiers.human_god_id = "sylkha"
	var ids := ["porte_nid_n1", "la_nourrice_nouee_n1", "le_cur_de_la_colonie_n1"]
	for col in ids.size():
		_force_instance(tiers, 2, col, ids[col], GameState.PLAYER_HUMAN)
	CombatResolverModel.recalculate_swarm(tiers)
	for col in ids.size():
		_check(_sum(tiers.get_cell(2, col)["monster"].swarm_blades) == 3,
			"rare N1, épique N1 et légendaire N1 contribuent chacun une lame")


func _test_advanced_priority() -> void:
	var state := _state_with_hands([], [])
	state.human_god_id = "sylkha"
	_force_instance(state, 1, 1, "le_cur_de_la_colonie_n1", GameState.PLAYER_HUMAN)
	_force_instance(state, 1, 0, "porte_nid_n1", GameState.PLAYER_HUMAN)
	_force_instance(state, 0, 1, "fx_plain", GameState.PLAYER_AI)
	state.apply_blocked_cells([[2, 1]])
	var advanced: BattleMonsterModel = state.get_cell(1, 1)["monster"]
	var basic: BattleMonsterModel = state.get_cell(1, 0)["monster"]
	advanced.base_blades["top"] = 3
	advanced.base_blades["right"] = 2
	CombatResolverModel.recalculate_swarm(state)
	_check(advanced.swarm_blades["top"] == 1 and advanced.swarm_blades["right"] == 1
		and advanced.swarm_blades["bottom"] == 0 and advanced.swarm_blades["left"] == 0,
		"l'Essaim légendaire N1 remplit la face ennemie puis la face libre")
	_check(_sum(basic.swarm_blades) == 2 and advanced.marker_count("top") == 4,
		"la priorité conserve le total et la capacité physique des faces")


func _test_fixed_placements() -> void:
	var state := _state_with_hands(["tisse_griffe_n3", "larve_dancrage_n3"], [])
	state.human_god_id = "sylkha"
	_force_instance(state, 1, 0, "nud_vivant_n3", GameState.PLAYER_HUMAN)
	_force_instance(state, 1, 2, "avortons_des_caves_n3", GameState.PLAYER_AI)
	CombatResolverModel.place_monster(state, 1, 1, "tisse_griffe_n3", GameState.PLAYER_HUMAN)
	var source: BattleMonster = state.get_cell(1, 1)["monster"]
	var before := source.swarm_blades.duplicate()
	var placements := source.swarm_placements.duplicate(true)
	var capture := CombatResolverModel.finish_move(state, 1, 1, GameState.PLAYER_HUMAN)
	_check(before["right"] == 2 and capture["captures"].size() == 1
		and capture["swarm_events"].is_empty() and source.swarm_blades == before,
		"les lames d'Essaim restent sur la face d'attaque après la capture")
	var branch := state.clone()
	CombatResolverModel.place_monster(branch, 0, 1, "larve_dancrage_n3", GameState.PLAYER_HUMAN)
	var cloned: BattleMonster = branch.get_cell(1, 1)["monster"]
	var same_faces := true
	for donor in placements:
		same_faces = same_faces and cloned.swarm_placements[donor] == placements[donor]
	_check(same_faces and cloned.swarm_placements.size() == placements.size() + 1
		and source.swarm_placements == placements,
		"une nouvelle liaison ajoute ses lames et conserve celles des autres donneurs")
	branch.get_cell(0, 1)["owner"] = GameState.PLAYER_AI
	CombatResolverModel.recalculate_swarm(branch)
	_check(cloned.swarm_blades == before and cloned.swarm_placements == placements,
		"perdre un donneur retire seulement ses lames")


## Règle des dieux : seules les pierres Essaim d'un camp Ōkuninushi se relient.
func _test_god_rule() -> void:
	var state := _state_with_hands([], [])
	state.human_god_id = "sylkha"
	state.ai_god_id = "kharun"
	_force_instance(state, 0, 0, "fx_swarm_okuni_a", GameState.PLAYER_HUMAN)
	_force_instance(state, 0, 1, "fx_swarm_okuni_b", GameState.PLAYER_HUMAN)
	CombatResolverModel.recalculate_swarm(state)
	var first: BattleMonsterModel = state.get_cell(0, 0)["monster"]
	var second: BattleMonsterModel = state.get_cell(0, 1)["monster"]
	_check(_sum(first.swarm_blades) == 2 and _sum(second.swarm_blades) == 2,
		"deux pierres Essaim reliées dans le camp d'Ōkuninushi gagnent 2 lames chacune")
	state.get_cell(0, 0)["owner"] = GameState.PLAYER_AI
	state.get_cell(0, 1)["owner"] = GameState.PLAYER_AI
	CombatResolverModel.recalculate_swarm(state)
	_check(_sum(first.swarm_blades) == 0 and _sum(second.swarm_blades) == 0
		and CombatResolverModel.swarm_links(state).is_empty(),
		"capturées par un autre dieu, les pierres Essaim ne se relient plus")
	state.ai_god_id = "sylkha"
	CombatResolverModel.recalculate_swarm(state)
	_check(_sum(first.swarm_blades) == 2 and CombatResolverModel.swarm_links(state).size() == 1,
		"capturées par un joueur d'Ōkuninushi, elles se relient dans son camp")
