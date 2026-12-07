extends "res://tests/support/CombatTestSuite.gd"

const Geometry := preload("res://scripts/ui/combat/BoardEffectGeometry.gd")

func run() -> void:
	await _test_pillage_view_animation()
	await _test_pillage_closed_gate()
	await _test_weakness_view_animation()
	await _test_weakness_groups()
	await _test_axial_wave("row")
	await _test_axial_wave("column", true)
	await _test_quiet_cast_and_later_entry()


func _test_axial_wave(axis: String, reduced_motion := false) -> void:
	var monster_id := "fx_miasma_" + axis
	var origin := Vector2i(1, 1)
	var near := BoardView.axis_cell(origin, axis, 0)
	var far := BoardView.axis_cell(origin, axis, 3)
	var blocked := BoardView.axis_cell(origin, axis, 2)
	var state := _state_with_hands([monster_id], [])
	state.human_god_id = "nerava"
	state.get_cell(blocked.x, blocked.y)["cell_type"] = GameState.CELL_BLOCKED
	_force_instance(state, near.x, near.y, "fx_wall", GameState.PLAYER_AI)
	_force_instance(state, far.x, far.y, "fx_wall", GameState.PLAYER_AI)
	var view := BoardView.new()
	view.size = Vector2(740, 670)
	add_child(view)
	view.build()
	view.refresh(state)
	var placement := CombatResolverModel.place_monster(state, origin.x, origin.y,
		monster_id, GameState.PLAYER_HUMAN)
	view.refresh(state, true)
	var near_card := view.card_at(near.x, near.y)
	var far_card := view.card_at(far.x, far.y)
	_check(near_card.displayed_weakness() == 0 and far_card.displayed_weakness() == 0,
		"le placement Miasme %s garde les valeurs avant le passage de la vague" % axis)
	var cast := CombatPresentation.new(CombatPresentation.Kind.PLACEMENT, origin.x, origin.y,
		GameState.PLAYER_HUMAN)
	view.animations.present(cast)
	await cast.finished
	var step := CombatPresentation.new(CombatPresentation.Kind.EFFECTS, origin.x, origin.y,
		GameState.PLAYER_HUMAN, placement["pre_attack_effects"])
	_clear_sfx()
	var previous_motion := Accessibility.reduced_motion
	Accessibility.reduced_motion = reduced_motion
	view.animations.present(step)
	Accessibility.reduced_motion = previous_motion
	var wave: Control = view.animations.get_node("WeaknessReveal")
	_check(wave.mode == "wave" and wave._targets.size() == 2 and not step.completed
		and wave._reduced_foam == reduced_motion,
		"le Miasme %s révèle deux cibles dans une seule vague avant l'attaque" % axis)
	_check(_requested_sfx(AudioCatalog.SFX_WEAKNESS_WAVE) == 1
		and _requested_sfx(AudioCatalog.SFX_WEAKNESS) == 0,
		"la vague %s joue uniquement son propre son" % axis)
	var axis_direction := Vector2.RIGHT if axis == "row" else Vector2.DOWN
	_check(wave._wave_axis.is_equal_approx(axis_direction) and wave._wave_slots.size() == view.board_size(),
		"la vague parcourt chaque case de l'axe " + axis)
	var near_time := INF
	var far_time := 0.0
	for target in wave._targets:
		near_time = minf(near_time, target["arrival"])
		far_time = maxf(far_time, target["arrival"])
	var blocked_time: float = wave._wave_time(wave._wave_slots[2].get_center()) / wave._wave_duration
	_check(near_time < blocked_time and blocked_time < far_time
		and wave._wave_time(wave._wave_slots[0].get_center()) != wave._wave_time(wave._wave_slots[2].get_center()),
		"le passage sur la case bloquée sépare les impacts successifs")
	wave.progress = blocked_time
	_check(near_card.displayed_weakness() == 1 and far_card.displayed_weakness() == 0,
		"la cible proche est affaiblie avant la cible au-delà d'une case bloquée")
	wave.progress = 1.0
	_check(far_card.displayed_weakness() == 1, "la vague traverse la case bloquée")
	step.cancel()
	_check(near_card._visual_weakness_override == -1 and far_card._visual_weakness_override == -1,
		"l'annulation de la vague retire ses aperçus")
	var aftermath := CombatPresentation.new(CombatPresentation.Kind.EFFECTS, origin.x, origin.y,
		GameState.PLAYER_HUMAN, placement["pre_attack_effects"])
	view.animations.present(aftermath)
	_check(view.animations.get_node("WeaknessReveal").mode == CombatEvents.WEAKEN,
		"un autre effet du même coup ne déclenche pas une deuxième vague")
	aftermath.cancel()
	view.queue_free()
	await get_tree().process_frame


func _test_quiet_cast_and_later_entry() -> void:
	var state := _state_with_hands(["fx_miasma_column"], ["fx_wall"])
	state.human_god_id = "nerava"
	var placement := CombatResolverModel.place_monster(state, 0, 0, "fx_miasma_column", GameState.PLAYER_HUMAN)
	var view := BoardView.new()
	view.size = Vector2(670, 670)
	add_child(view)
	view.build()
	view.refresh(state)
	var cast := CombatPresentation.new(CombatPresentation.Kind.PLACEMENT, 0, 0, GameState.PLAYER_HUMAN)
	_clear_sfx()
	view.animations.present(cast)
	_check(placement["pre_attack_effects"].is_empty()
		and view.animations.get_node_or_null("WeaknessReveal") == null
		and _requested_sfx(AudioCatalog.SFX_WEAKNESS_WAVE) == 0
		and _requested_sfx(AudioCatalog.SFX_WEAKNESS) == 0,
		"une pose Miasme sans cible ne lance ni vague ni son de pouvoir")
	await cast.finished
	view.animations.present(CombatPresentation.new(CombatPresentation.Kind.EFFECTS, 0, 0, GameState.PLAYER_HUMAN))
	var result := CombatResolverModel.apply_move(state, 2, 0, "fx_wall", GameState.PLAYER_AI)
	view.refresh(state)
	var arrival := CombatPresentation.new(CombatPresentation.Kind.PLACEMENT, 2, 0, GameState.PLAYER_AI)
	view.animations.present(arrival)
	await arrival.finished
	var entry := CombatPresentation.new(CombatPresentation.Kind.EFFECTS, 2, 0,
		GameState.PLAYER_AI, result["effects"])
	view.animations.present(entry)
	_check(result["effects"].is_empty()
		and view.animations.get_node_or_null("WeaknessReveal") == null
		and _requested_sfx(AudioCatalog.SFX_WEAKNESS) == 0
		and _requested_sfx(AudioCatalog.SFX_WEAKNESS_WAVE) == 0,
		"une carte qui entre plus tard dans la colonne ne déclenche aucun poison")
	entry.cancel()
	view.queue_free()
	await get_tree().process_frame


func _clear_sfx() -> void:
	for player in Audio._sfx_players:
		player.stop()
		player.stream = null


func _requested_sfx(id: String) -> int:
	var count := 0
	for player in Audio._sfx_players:
		if player.stream != null and player.stream.resource_path == AudioCatalog.sfx_path(id):
			count += 1
	return count


## Deux sources et une cible partagée : un seul aperçu doit porter toute la
## transition de cette cible, tandis que chaque source garde sa traînée.
func _test_weakness_groups() -> void:
	var state := _state_with_hands([], [])
	_force_instance(state, 0, 1, "fx_weaken_local", GameState.PLAYER_HUMAN)
	_force_instance(state, 2, 1, "fx_weaken_local", GameState.PLAYER_HUMAN)
	_force_instance(state, 1, 1, "fx_wall", GameState.PLAYER_AI)
	_force_instance(state, 0, 0, "fx_wall", GameState.PLAYER_AI)
	_force_instance(state, 2, 0, "fx_wall", GameState.PLAYER_AI)
	state.get_cell(1, 1)["monster"].miasma_weakness = 2
	state.get_cell(0, 0)["monster"].miasma_weakness = 1
	state.get_cell(2, 0)["monster"].miasma_weakness = 1
	var events := [
		CombatEvents.weakness(CombatEvents.WEAKEN, 1, 1, 0, 1, 0, 1),
		CombatEvents.weakness(CombatEvents.WEAKEN, 1, 1, 1, 2, 2, 1),
		CombatEvents.weakness(CombatEvents.WEAKEN, 0, 0, 0, 1, 0, 1),
		CombatEvents.weakness(CombatEvents.WEAKEN, 2, 0, 0, 1, 2, 1)]
	var saved_events := events.duplicate(true)
	var view := BoardView.new()
	view.size = Vector2(900, 900)
	add_child(view)
	view.build()
	view.refresh(state)
	var groups := Geometry.new(view).weakness_groups(events)
	_check(groups.size() == 2 and groups[0]["source"] == view.card_at(0, 1)
		and groups[1]["source"] == view.card_at(2, 1),
		"la géométrie prépare un groupe visuel par source de poison")
	var shared: Dictionary = groups[0]["targets"][0]
	_check(groups[0]["targets"].size() == 2 and groups[1]["targets"].size() == 1
		and shared["card"] == view.card_at(1, 1) and shared["before"] == 0 and shared["after"] == 2
		and events == saved_events,
		"une cible commune fusionne du premier avant au dernier après sans modifier les événements")
	view.animations.animate_effects(events, 0.55)
	_check(view.animations.get_child_count() == 2 and view.card_at(1, 1).displayed_weakness() == 0,
		"deux sources animent leur poison sans révéler trop tôt la cible commune")
	await get_tree().create_timer(0.60).timeout
	_check(view.card_at(1, 1).displayed_weakness() == 2
		and view.card_at(0, 0).displayed_weakness() == 1 and view.card_at(2, 0).displayed_weakness() == 1
		and view.card_at(1, 1)._visual_weakness_override == -1,
		"les deux animations révèlent leurs malus et libèrent les aperçus")
	view.queue_free()
	await get_tree().process_frame


## Capture par la droite : la recherche ne parcourt que les trois autres conduits.
func _test_pillage_closed_gate() -> void:
	var state := _state_with_hands(["fx_thief"], [])
	_force_instance(state, 1, 2, "fx_wall", GameState.PLAYER_AI)
	var result := CombatResolverModel.apply_move(state, 1, 1, "fx_thief", GameState.PLAYER_HUMAN)
	var view := BoardView.new()
	view.size = Vector2(900, 900)
	add_child(view)
	view.build()
	view.refresh(state)
	view.animations.animate_effects(result["effects"], Timeline.PILLAGE)
	var animation: Control = view.animations.get_node("PillageReveal")
	var right_gate: int = animation.GATE_SIDES.find("right")
	var searched: Array[String] = []
	for gate in animation._searchable_gates:
		searched.append(animation.GATE_SIDES[gate])
	searched.sort()
	_check(not animation._searchable_gates.has(right_gate) and searched == ["bottom", "left", "top"],
		"le conduit de la face qui a capturé reste éteint pendant la répartition")
	view.queue_free()
	await get_tree().process_frame

func _test_pillage_view_animation() -> void:
	var state := _state_with_hands(["fx_thief"], [])
	_force_instance(state, 0, 1, "fx_wall", GameState.PLAYER_AI)
	_force_instance(state, 1, 0, "fx_wall", GameState.PLAYER_AI)
	_force_instance(state, 1, 2, "fx_wall", GameState.PLAYER_AI)
	var result := CombatResolverModel.apply_move(state, 1, 1, "fx_thief", GameState.PLAYER_HUMAN)
	var saved_rng := state.random_state
	var view := BoardView.new()
	view.size = Vector2(900, 900)
	add_child(view)
	view.build()
	view.refresh(state)
	view.animations.animate_effects(result["effects"], Timeline.PILLAGE)
	var card: MonsterCard = view.get_node("cell_1_1").get_child(0)
	_check(_sum(card.displayed_monster().shields) == 0 and _sum(card.get_battle_monster().shields) == 4,
		"les nouveaux boucliers attendent la fin de la répartition aléatoire")
	var animation: Control = view.animations.get_node("PillageReveal")
	var robbed: MonsterCard = view.get_node("cell_0_1").get_child(0)
	_check(animation._transfers.size() == 4 and animation._targets.size() == 4
		and is_zero_approx(robbed._animated_marker_growth("bottom", 0)),
		"les symboles volés se détachent et convergent vers leurs bonnes destinations")
	await get_tree().create_timer(1.85).timeout
	_check(card._combat_preview == null and state.random_state == saved_rng
		and _sum(card.displayed_monster().shields) == 4
		and is_equal_approx(robbed._animated_marker_growth("bottom", 0), 1.0),
		"le Pillage fait repousser les symboles et révèle les boucliers sans nouveau hasard")
	view.queue_free()
	await get_tree().process_frame


func _test_weakness_view_animation() -> void:
	var state := _state_with_hands(["fx_weaken_local"], [])
	_force_instance(state, 1, 0, "fx_plain", GameState.PLAYER_HUMAN)
	_force_instance(state, 1, 2, "fx_wall", GameState.PLAYER_AI)
	var result := CombatResolverModel.apply_move(state, 1, 1, "fx_weaken_local", GameState.PLAYER_HUMAN)
	var view := BoardView.new()
	view.size = Vector2(900, 900)
	add_child(view)
	view.build()
	view.refresh(state)
	view.animations.animate_effects(result["placement"]["pre_attack_effects"], 0.55)
	var animation: Control = view.animations.get_node("WeaknessReveal")
	var target: MonsterCard = view.get_node("cell_1_2").get_child(0)
	# La voisine alliée en (1,0) est épargnée : seule la voisine adverse est visée.
	_check(animation._targets.size() == 1
		and target.displayed_weakness() == 0,
		"le Miasme masque les fissures jusqu'à l'arrivée de l'aura locale")
	await get_tree().create_timer(0.34).timeout
	var every_face_broken := true
	for side in BattleMonsterModel.SIDES:
		every_face_broken = every_face_broken and target.broken_blade_count(side) == 1
	_check(target.displayed_weakness() == 1 and every_face_broken
		and target.get_battle_monster().shields["left"] == 1,
		"l'impact brise une lame par face sans désactiver le bouclier")
	await get_tree().create_timer(0.30).timeout
	_check(view.animations.get_node_or_null("WeaknessReveal") == null and target._visual_weakness_override == -1,
		"l'aura locale nettoie son aperçu sans retirer le malus d'aura")
	view.queue_free()
	await get_tree().process_frame

	# Une carte posée entre deux pierres Miasme : un seul aperçu, malus total 2.
	state = _state_with_hands([], ["fx_wall"])
	state.human_god_id = "nerava"
	_force_instance(state, 1, 1, "fx_miasma_guard", GameState.PLAYER_HUMAN)
	_force_instance(state, 1, 3, "fx_miasma_guard", GameState.PLAYER_HUMAN)
	result = CombatResolverModel.apply_move(state, 1, 2, "fx_wall", GameState.PLAYER_AI)
	view = BoardView.new()
	view.size = Vector2(900, 900)
	add_child(view)
	view.build()
	view.refresh(state)
	view.animations.animate_effects(result["effects"], 0.55)
	var reveals := 0
	for child in view.animations.get_children():
		if str(child.name).begins_with("WeaknessReveal"):
			reveals += 1
	animation = view.animations.get_node("WeaknessReveal")
	_check(reveals == 1 and animation._targets.size() == 1
		and int(animation._targets[0]["after"]) == 2,
		"une carte posée près de deux pierres Miasme reçoit un seul aperçu de son malus total")
	view.queue_free()
	await get_tree().process_frame

	# La rangée touche la carte éloignée, mais pas la carte hors de l'axe.
	state = _state_with_hands(["fx_miasma_row"], [])
	state.human_god_id = "nerava"
	state.ai_god_id = "kharun"
	_force_instance(state, 1, 3, "fx_plain", GameState.PLAYER_AI)
	_force_instance(state, 0, 0, "fx_plain", GameState.PLAYER_AI)
	result = CombatResolverModel.apply_move(state, 1, 1, "fx_miasma_row", GameState.PLAYER_HUMAN)
	view = BoardView.new()
	view.size = Vector2(900, 900)
	add_child(view)
	view.build()
	view.refresh(state)
	view.animations.animate_effects(result["placement"]["pre_attack_effects"], 0.55)
	animation = view.animations.get_node("WeaknessReveal")
	target = view.get_node("cell_1_3").get_child(0)
	var far_card: MonsterCard = view.get_node("cell_0_0").get_child(0)
	_check(animation._targets.size() == 1 and animation._targets[0]["card"] == target
		and target.displayed_weakness() == 0,
		"le poison de rangée atteint la carte éloignée")
	await get_tree().create_timer(0.39).timeout
	_check(target.displayed_weakness() == 1 and target.broken_blade_count("left") == 1
		and far_card.displayed_weakness() == 0,
		"le poison révèle les lames brisées à son impact, sans toucher les autres pierres")
	view.queue_free()
	await get_tree().process_frame

	state.get_cell(1, 1)["owner"] = GameState.PLAYER_AI
	var expiry := preload("res://scripts/engine/effects/WeaknessSystem.gd").update_miasma(state, 1, 1)
	view = BoardView.new()
	view.size = Vector2(900, 900)
	add_child(view)
	view.build()
	view.refresh(state)
	view.animations.animate_effects(expiry, 0.35)
	target = view.get_node("cell_1_3").get_child(0)
	_check(target.displayed_weakness() == 1 and view.animations.get_node_or_null("WeaknessRepair") != null,
		"une faiblesse expirée conserve brièvement ses fissures pour la réparation")
	await get_tree().create_timer(0.20).timeout
	_check(target.displayed_weakness() == 0 and target.broken_blade_count("top") == 0,
		"les lames temporaires se réparent à l'expiration du poison")
	view.queue_free()
	await get_tree().process_frame
