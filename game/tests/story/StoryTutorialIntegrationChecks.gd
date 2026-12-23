## Intégration du parcours Pr. Stone : les vrais contrôles de l'accueil, du
## cabinet, de la carte et du plateau exposent les ancres attendues ; le match
## guidé joue le premier coup du plan ; l'échange de carte passe par le vrai
## tiroir et le vrai panneau de remplacement.
extends "res://tests/support/CombatTestSuite.gd"

const ContentModel := preload("res://scripts/data/campaign/CampaignContentLoader.gd")
const GraphModel := preload("res://scripts/domain/campaign/CampaignGraph.gd")
const ProgressModel := preload("res://scripts/domain/campaign/CampaignProgress.gd")
const StoreModel := preload("res://scripts/data/campaign/CampaignProgressStore.gd")
const ServiceModel := preload("res://scripts/application/campaign/CampaignService.gd")
const Codec := preload("res://scripts/data/PlayerSaveCodec.gd")
const InventoryModel := preload("res://scripts/domain/economy/PlayerInventory.gd")
const ProfileFixture := preload("res://tests/support/PlayerProfileFixture.gd")
const Challenges := preload("res://scripts/application/campaign/BossChallenges.gd")
const FreeMatch := preload("res://scripts/application/FreeCombat.gd")
const PATH := "user://story_tutorial_integration_checks.json"
const SWAP_PATH := "user://story_swap_checks.json"
const SWAP_DECK := [
	"gueule_de_travers_n1", "ecorche_angle_n1", "ogre_droitier_n1",
	"rampant_des_fosses_n1", "le_drape_du_seuil_n1", "avortons_des_caves_n1",
	"mordeur_des_combles_n1", "mache_mur_n1",
]
const SWAP_INCOMING := "le_sac_a_murmures_n1"


class LaboratoryCampaign extends CampaignService:
	func laboratory_test_profile() -> bool:
		return true


func run() -> void:
	_cleanup()
	var content := ContentModel.read()
	if not bool(content.get("ok", false)):
		_check(false, "intégration tuto : la campagne est valide")
		return
	var graph: CampaignGraph = GraphModel.build(content["definition"])
	var service := ServiceModel.new(graph, ProgressModel.new(),
		StoreModel.new(PATH), [])
	CampaignContext.set_service_for_tests(service)
	StoryService.stop_tutorial()
	StoryService._memory_states.clear()
	StoryService.auto_start_tutorials = false
	_test_laboratory_tutorial_entry(service)
	await _test_screen_anchors()
	await _test_journey_crosses_screens()
	StoryService.auto_start_tutorials = true
	await _test_board_guidance(service)
	StoryService.auto_start_tutorials = false
	await _test_collection_swap()
	await _test_replay_is_gone()
	await _test_rules_research(service)
	StoryService.stop_tutorial()
	StoryService.auto_start_tutorials = false
	StoryService._memory_states.clear()
	CampaignContext.reset_for_tests()
	_cleanup()


func _cleanup() -> void:
	for path in [PATH, PATH + ".tmp", PATH + ".unreadable",
			SWAP_PATH, SWAP_PATH + ".tmp", SWAP_PATH + ".unreadable"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _wait_until(predicate: Callable, frames: int = 240) -> bool:
	for _frame in range(frames):
		if bool(predicate.call()):
			return true
		await get_tree().process_frame
	return bool(predicate.call())


func _close_dialogue_lines(count: int = 8) -> void:
	for _line in range(count):
		if not StoryLayer._dialogue.visible:
			return
		StoryLayer._dialogue._typing = false
		StoryLayer._dialogue._advance()
		await get_tree().process_frame


func _test_laboratory_tutorial_entry(normal_campaign: CampaignService) -> void:
	var progress := ProgressModel.new()
	var lab_campaign := LaboratoryCampaign.new(normal_campaign.graph(), progress,
		StoreModel.new(PATH), [])
	CampaignContext.set_service_for_tests(lab_campaign)
	StoryService.auto_start_tutorials = true
	_check(not StoryService.match_setup_for_node("tuto_01", true).is_empty(),
		"profil labo : le tutoriel reste disponible tant que le chapitre est inachevé")
	progress.set_story_state("chapter:first_journey:done", true)
	CampaignContext.set_service_for_tests(LaboratoryCampaign.new(normal_campaign.graph(),
		progress, StoreModel.new(PATH), []))
	_check(StoryService.match_setup_for_node("tuto_01", true).is_empty(),
		"profil labo : le tutoriel terminé ne reprend pas au prochain lancement")
	CampaignContext.set_service_for_tests(normal_campaign)
	StoryService.auto_start_tutorials = false


func _test_screen_anchors() -> void:
	var menu: Control = (load("res://scenes/menus/MainMenu.tscn") as PackedScene).instantiate()
	add_child(menu)
	await get_tree().process_frame
	_check(StoryService.get_anchor("nav.deck") != null
		and StoryService.get_anchor("nav.home") != null
		and StoryService.get_anchor("menu.campaign") != null,
		"accueil : les onglets DECKS/ACCUEIL et la Campagne sont des ancres réelles")
	menu.queue_free()
	await get_tree().process_frame

	var map: Control = (load("res://scenes/campaign/CampaignMap.tscn") as PackedScene).instantiate()
	add_child(map)
	var node_ready := await _wait_until(func() -> bool:
		return StoryService.get_anchor("map.node.tuto_01") != null, 180)
	_check(node_ready, "carte : Le Seuil est une ancre réelle")
	var opened := [false]
	var handler := func(name: String, _payload: Dictionary) -> void:
		if name == "campaign_node_opened":
			opened[0] = true
	StoryService.event_received.connect(handler)
	if node_ready:
		map._on_node_activated("tuto_01")
	await get_tree().process_frame
	_check(opened[0] and StoryService.get_anchor("map.launch") != null,
		"carte : ouvrir Le Seuil publie l'événement et expose AFFRONTER")
	StoryService.event_received.disconnect(handler)
	map.queue_free()
	await get_tree().process_frame


func _test_journey_crosses_screens() -> void:
	# Une suite précédente peut laisser un dialogue ouvert : le parcours doit
	# démarrer sur un overlay libre pour que sa première réplique soit la bonne.
	await _close_dialogue_lines()
	StoryService.auto_start_tutorials = true
	var menu: Control = (load("res://scenes/menus/MainMenu.tscn") as PackedScene).instantiate()
	add_child(menu)
	var started := await _wait_until(func() -> bool:
		return StoryLayer._dialogue.visible and StoryLayer._dialogue._lines.size() >= 3, 180)
	_check(started, "parcours : Pr. Stone ouvre le parcours dès l'accueil")
	if not started:
		StoryService.stop_tutorial()
		menu.queue_free()
		StoryService.auto_start_tutorials = false
		return
	_check(str(StoryLayer._dialogue._lines[0].get("text", "")).contains("Beastpact"),
		"parcours : la première phrase accueille le joueur dans Beastpact")
	await _close_dialogue_lines(6)
	var deck_ready := await _wait_until(func() -> bool:
		return StoryLayer._spotlight.visible and StoryService._tutorial._wait_for == "screen_opened", 180)
	_check(deck_ready and StoryLayer._spotlight._target == StoryService.get_anchor("nav.deck"),
		"parcours : DECKS est mis en surbrillance après l'accueil")
	menu.queue_free()
	await get_tree().process_frame

	var fixture := ProfileFixture.new()
	var collection: Control = (load("res://scenes/menus/CollectionScreen.tscn") as PackedScene).instantiate()
	add_child(collection)
	var deck_intro := await _wait_until(func() -> bool:
		return StoryLayer._dialogue.visible and StoryService._tutorial._current_step.get("id", "") == "deck_intro", 240)
	_check(deck_intro, "parcours : ouvrir DECKS reprend le chapitre sur le cabinet")
	if deck_intro:
		await _close_dialogue_lines(6)
		var deck_spot := await _wait_until(func() -> bool:
			return StoryLayer._spotlight.visible and StoryService._tutorial._wait_for == "tutorial_advance" and StoryLayer._spotlight._target == StoryService.get_anchor("collection.deck_panel"), 180)
		_check(deck_spot and StoryLayer._spotlight._advance_button.visible,
			"parcours : le deck est présenté avec SUIVANT")
		StoryLayer._spotlight._advance_button.pressed.emit()
		var home_spot := await _wait_until(func() -> bool:
			return StoryLayer._spotlight.visible and StoryLayer._spotlight._target == StoryService.get_anchor("nav.home"), 180)
		_check(home_spot and StoryLayer._spotlight._prompt.text.contains("ACCUEIL"),
			"parcours : le retour à l'accueil est guidé")
	collection.queue_free()
	fixture.restore()
	StoryService.stop_tutorial()
	StoryService.auto_start_tutorials = false
	await get_tree().process_frame


func _test_board_guidance(service: CampaignService) -> void:
	var saved_node := BattleContext.campaign_node_id
	var saved_npc := BattleContext.selected_npc_id
	var saved_opponent := BattleContext.selected_opponent
	var saved_first := BattleContext.forced_first_player
	var saved_service := BattleContext.campaign_service
	BattleContext.campaign_node_id = "tuto_01"
	BattleContext.select_opponent(preload("res://tests/support/OpponentFixture.gd").get_npc("disciple_muraille"))
	BattleContext.forced_first_player = GameState.PLAYER_AI
	BattleContext.campaign_service = service
	var chapter := StoryService.chapter("first_journey")
	var first_card_index := -1
	var steps: Array = chapter.get("steps", [])
	for index in range(steps.size()):
		if str(steps[index].get("id", "")) == "first_card":
			first_card_index = index
			break
	if first_card_index < 0:
		_check(false, "guidage : l'étape de la première carte existe")
		return
	StoryService._tutorial.start(chapter, "res://scenes/game/Board.tscn")
	StoryService._tutorial._step_index = first_card_index
	StoryService._tutorial._waiting = false
	StoryService._tutorial._current_step = {}
	StoryService._tutorial._wait_for = ""
	var board: Control = (load("res://scenes/game/Board.tscn") as PackedScene).instantiate()
	add_child(board)
	var card_step := await _wait_until(func() -> bool:
		return StoryLayer._dialogue.visible and StoryService._tutorial._current_step.get("id", "") == "first_card", 240)
	var card_ready := false
	if card_step:
		await _close_dialogue_lines(6)
		card_ready = await _wait_until(func() -> bool:
			return StoryLayer._spotlight.visible and StoryService._tutorial._wait_for == "card_selected", 120)
	_check(card_ready and StoryLayer._spotlight._target
			== StoryService.get_anchor("board.hand.card.gueule_de_travers_n1"),
		"guidage : la Gueule de travers est la carte mise en surbrillance")
	var state: GameState = board.turn_manager.get_state()
	_check(state.current_player == GameState.PLAYER_HUMAN
		and state.empty_playable_cells == 9
		and state.get_cell(0, 1)["owner"] == GameState.PLAYER_NONE,
		"guidage : le plateau du tutoriel démarre entièrement vide")
	if card_ready:
		var card := StoryService.get_anchor("board.hand.card.gueule_de_travers_n1")
		await get_tree().process_frame
		_check(get_viewport().gui_get_focus_owner() == card,
			"guidage : la carte désignée reçoit le focus")
		_validate_with_key()
		var place_step := await _wait_until(func() -> bool:
			return StoryLayer._dialogue.visible and StoryService._tutorial._current_step.get("id", "") == "place_first", 180)
		if place_step:
			await _close_dialogue_lines(4)
		var placement_ready := await _wait_until(func() -> bool:
			return StoryLayer._spotlight.visible and StoryService._tutorial._wait_for == "monster_placed", 180)
		var cell: Control = StoryService.get_anchor("board.cell.0.0")
		_check(placement_ready and StoryLayer._spotlight._target == cell
			and cell != null and cell.mouse_filter == Control.MOUSE_FILTER_STOP,
			"guidage : la case (0,0) est la seule cible de pose")
		if placement_ready:
			await get_tree().process_frame
			_check(get_viewport().gui_get_focus_owner() == cell,
				"guidage : la case désignée reçoit le focus")
			_validate_with_key()
	var placed := await _wait_until(func() -> bool:
		return state.get_cell(0, 0)["owner"] == GameState.PLAYER_HUMAN, 120)
	_check(placed and state.get_cell(0, 1)["owner"] == GameState.PLAYER_NONE,
		"guidage : la première pose ne capture encore rien")
	var bot_played := await _wait_until(func() -> bool:
		return state.get_cell(2, 2)["owner"] == GameState.PLAYER_AI and str(state.get_cell(2, 2)["monster_id"]) == "le_drape_du_seuil_n1", 420)
	_check(bot_played, "guidage : le bot pose le Drap dans le coin opposé, sans hasard")
	StoryService.stop_tutorial()
	board.queue_free()
	await get_tree().process_frame
	BattleContext.campaign_node_id = saved_node
	BattleContext.selected_npc_id = saved_npc
	BattleContext.selected_opponent = saved_opponent
	BattleContext.forced_first_player = saved_first
	BattleContext.campaign_service = saved_service


func _validate_with_key() -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_SPACE
	event.pressed = true
	get_viewport().push_input(event)
	event.pressed = false
	get_viewport().push_input(event)


func _test_collection_swap() -> void:
	var deck: Array = SWAP_DECK.duplicate()
	if not DeckRules.is_deck_valid(MonsterLoader, deck, ""):
		_check(false, "échange : le deck de test doit être valide")
		return
	var previous_profile := PlayerData.get_profile()
	var previous_path := PlayerData._save_path
	PlayerData._save_path = SWAP_PATH
	var profile := Codec.starter_profile()
	profile["player_god_id"] = ""
	profile["decks_by_god"]["neutral"][0] = deck.duplicate()
	profile["selected_deck_by_god"]["neutral"] = 0
	var inventory := InventoryModel.from_dict(profile.get("inventory", {}))
	for monster_id in deck + [SWAP_INCOMING]:
		inventory.discover(MonsterLoader.monster_lineage(str(monster_id)))
	profile["inventory"] = inventory.to_dict()
	PlayerData._apply_profile(profile)
	_check(PlayerData.owns_monster(SWAP_INCOMING)
		and PlayerData.get_active_deck().size() == DeckRules.DECK_SIZE,
		"échange : le profil de test possède la nouvelle carte et un deck plein")
	var collection: Control = (load("res://scenes/menus/CollectionScreen.tscn") as PackedScene).instantiate()
	add_child(collection)
	var anchor_ready := await _wait_until(func() -> bool:
		return StoryService.get_anchor("collection.card.%s" % SWAP_INCOMING) != null, 180)
	_check(anchor_ready, "échange : la nouvelle carte est une ancre réelle")
	if anchor_ready:
		var wrapper := StoryService.get_anchor("collection.card.%s" % SWAP_INCOMING) as VBoxContainer
		collection._open_card_actions(SWAP_INCOMING, wrapper, CardActionDrawer.Source.COLLECTION)
		var action_ready := await _wait_until(func() -> bool:
			return StoryService.get_anchor("collection.action.primary") != null, 60)
		_check(action_ready, "échange : UTILISER est exposé dans le tiroir")
		var saved_dialogue_beat := StoryService._tutorial.dialogue_beat
		var saved_action_beat := StoryService._tutorial.action_beat
		StoryService._tutorial.dialogue_beat = 0.02
		StoryService._tutorial.action_beat = 0.02
		StoryService._tutorial.start(_guided_swap_chapter(),
			"res://scenes/menus/CollectionScreen.tscn")
		var guided := await _wait_until(func() -> bool:
			return StoryLayer._spotlight.visible \
				and StoryLayer._spotlight._target == StoryService.get_anchor("collection.action.primary"))
		_check(guided and StoryService.is_guiding_anchor("collection.action.primary"),
			"échange : l'étape guide réellement le bouton UTILISER")
		var drawer := collection._drawer.drawer as CardActionDrawer
		_tap_at(collection, drawer.get_global_rect().position + Vector2(-80.0, -80.0))
		await get_tree().process_frame
		_check(is_instance_valid(collection._drawer.drawer),
			"échange : un appui à côté ne referme plus le tiroir guidé")
		collection._on_scroll_started()
		_check(is_instance_valid(collection._drawer.drawer),
			"échange : un défilement ne referme plus le tiroir guidé")
		collection._drawer.close()
		var lost := await _wait_until(func() -> bool:
			return not StoryLayer._spotlight.visible \
				and StoryService._tutorial._wait_for == "")
		_check(lost and StoryService._tutorial._current_step.get("id", "") == "swap_use",
			"échange : la disparition de l'ancre ne valide pas l'étape")
		collection._open_card_actions(SWAP_INCOMING, wrapper, CardActionDrawer.Source.COLLECTION)
		var rearmed := await _wait_until(func() -> bool:
			return StoryLayer._spotlight.visible \
				and StoryLayer._spotlight._target == StoryService.get_anchor("collection.action.primary"))
		_check(rearmed and StoryService._tutorial._current_step.get("id", "") == "swap_use",
			"échange : rouvrir la carte remet la même consigne en place")
		var guided_drawer := collection._drawer.drawer as CardActionDrawer
		guided_drawer.primary_button.pressed.emit()
		var target_ready := await _wait_until(func() -> bool:
			return StoryService.get_anchor("collection.replace.first") != null and collection.replacement_panel.visible, 120)
		_check(target_ready, "échange : une carte du deck à remplacer est mise en surbrillance")
		if target_ready:
			var target := StoryService.get_anchor("collection.replace.first")
			var old_card := target.get_child(0) as MonsterCard
			var old_id := old_card.get_monster_id()
			collection._on_replacement_requested(old_id)
			var current := PlayerData.get_active_deck()
			_check(current.has(SWAP_INCOMING) and not current.has(old_id),
				"échange : la nouvelle carte remplace l'ancienne dans le deck")
			_check(not collection.replacement_panel.visible,
				"échange : le panneau se referme après le remplacement")
			var epilogue := await _wait_until(func() -> bool:
				return StoryLayer._dialogue.visible, 180)
			_check(epilogue and StoryService.is_chapter_done("guided_swap_probe"),
				"échange : le parcours guidé se conclut après le remplacement")
			await _close_dialogue_lines(6)
		StoryService.stop_tutorial()
		_check(not StoryService.is_tutorial_beat_active()
			and not StoryLayer._shield.visible,
			"échange : la fin du parcours rend les entrées")
		StoryService._tutorial.dialogue_beat = saved_dialogue_beat
		StoryService._tutorial.action_beat = saved_action_beat
	collection.queue_free()
	await get_tree().process_frame
	PlayerData._apply_profile(previous_profile)
	PlayerData._save_path = previous_path
	_cleanup()


## Les trois étapes réelles de l'échange, isolées dans un chapitre de test :
## le parcours démarre directement sur le bouton UTILISER du tiroir ouvert.
func _guided_swap_chapter() -> Dictionary:
	var source := StoryService.chapter("first_journey")
	var wanted := ["swap_use", "swap_target", "swap_done"]
	var steps: Array = []
	for value in source.get("steps", []):
		if value is Dictionary and wanted.has(str(value.get("id", ""))):
			steps.append((value as Dictionary).duplicate(true))
	return {"id": "guided_swap_probe", "steps": steps}


## Reproduit l'appui « à côté » du joueur : l'écran de collection écoute
## `_input` avant le GUI, donc le spotlight ne peut pas l'intercepter lui-même.
func _tap_at(collection: Control, position: Vector2) -> void:
	var press := InputEventScreenTouch.new()
	press.index = 0
	press.position = position
	press.pressed = true
	collection._input(press)
	var release := InputEventScreenTouch.new()
	release.index = 0
	release.position = position
	release.pressed = false
	collection._input(release)


func _test_replay_is_gone() -> void:
	var dialog: CampaignLevelDialog = (load("res://scenes/campaign/CampaignLevelDialog.tscn") as PackedScene).instantiate()
	add_child(dialog)
	dialog.open({"id": "tuto_01", "name": "Le Seuil"}, 2)
	_check(not dialog.replay_button.visible,
		"replay : l'ancienne intro supprimée ne propose plus REVOIR")
	dialog.queue_free()
	await get_tree().process_frame


func _test_rules_research(service: CampaignService) -> void:
	var fixture := ProfileFixture.new()
	var saved_node := BattleContext.campaign_node_id
	var saved_service := BattleContext.campaign_service
	var saved_opponent := BattleContext.selected_opponent
	var saved_npc := BattleContext.selected_npc_id
	var saved_beats := [StoryService._tutorial.dialogue_beat, StoryService._tutorial.action_beat]
	StoryService.stop_tutorial()
	StoryService._memory_states.clear()
	StoryService._events.clear()
	_check(StoryService._chapter_for_scene(GameRoutes.CAMPAIGN_RESULT).is_empty(),
		"recherches : le carnet n'est pas présenté avant la victoire contre Énigma")
	service.complete_node("init_enigma")
	service.mark_story_state("chapter:first_journey:done", true)
	_check(StoryService._chapter_for_scene(GameRoutes.CAMPAIGN_RESULT).is_empty(),
		"recherches : les félicitations sont lues avant la visite guidée")
	StoryService.auto_start_tutorials = true
	StoryService._tutorial.dialogue_beat = 0.0
	StoryService._tutorial.action_beat = 0.0
	BattleContext.enter_campaign_node("init_enigma", service)
	BattleContext.select_opponent({"id": "campaign_init_enigma", "name": "Énigma", "god_id": "enigma"})
	BattleContext.record_result(GameState.PLAYER_HUMAN, 10, 4)
	var result: Control = load(GameRoutes.CAMPAIGN_RESULT).instantiate()
	result.victory_dialogue_beat = 0.0
	add_child(result)
	var congratulations := await _wait_until(func() -> bool:
		return StoryLayer._dialogue.visible and StoryService._active_session != null \
			and StoryService._active_session.sequence_id == "mirror_enigma_victory")
	_check(congratulations, "recherches : la victoire conserve les félicitations du professeur")
	await _close_dialogue_lines(2)
	var intro := await _wait_until(func() -> bool:
		return StoryLayer._dialogue.visible and StoryService._active_session != null \
			and StoryService._active_session.sequence_id == "rules_research_intro")
	_check(intro, "recherches : le professeur présente ensuite son carnet de règles")
	await _close_dialogue_lines(2)
	var home_ready := await _wait_until(func() -> bool:
		return StoryLayer._spotlight.visible and StoryLayer._spotlight._target == result.menu_btn)
	_check(home_ready, "recherches : le résultat guide le joueur vers l'accueil")
	result.queue_free()
	var home: Control = load(GameRoutes.MAIN_MENU).instantiate()
	add_child(home)
	var rules_ready := await _wait_until(func() -> bool:
		return StoryLayer._spotlight.visible \
			and StoryService._tutorial.guided_anchor_id() == "nav.rules")
	_check(rules_ready and not StoryService.is_chapter_done("rules_research"),
		"recherches : RÈGLES est désigné et la visite n'est pas encore acquise")
	# Un menu préchargé par le swipe ne constitue pas une visite.
	var rules: Control = load(GameRoutes.HOW_TO_PLAY).instantiate()
	rules.set_meta("menu_preview", true)
	add_child(rules)
	await get_tree().process_frame
	_check(not StoryService.is_chapter_done("rules_research"),
		"recherches : le préchargement des règles ne termine pas le tutoriel")
	rules.remove_meta("menu_preview")
	rules.menu_page_activated()
	var done := await _wait_until(func() -> bool:
		return StoryService.is_chapter_done("rules_research") and not StoryService.is_tutorial_running())
	_check(done and not StoryLayer._spotlight.visible and not StoryLayer._dialogue.visible,
		"recherches : la visite se termine à l'ouverture des règles")
	_check(StoreModel.new(PATH).load_progress().story_state("chapter:rules_research:done")
		and StoryService._chapter_for_scene(GameRoutes.CAMPAIGN_RESULT).is_empty(),
		"recherches : la visite est sauvegardée et ne sera plus redemandée")
	var route := []
	home.scene_changer = func(path): route.append(path)
	home._refresh()
	home.extra_content.free_button.pressed.emit()
	var locked := FreeMatch.new()
	_check(not home.extra_content.visible and route.is_empty() and not locked.begin(),
		"accueil : la visite des règles ne donne accès à aucun des deux modes")
	service.complete_node(service.graph().final_node_id)
	home._refresh()
	_check(home._new_challenge_unlock(service) and not home.extra_content.visible,
		"accueil : le marathon prépare la révélation commune")
	service.mark_story_state(Challenges.REVEAL_STATE)
	home._refresh()
	home.extra_content.pantheon_button.pressed.emit()
	home.extra_content.free_button.pressed.emit()
	_check(home.extra_content.visible and route == [GameRoutes.BOSS_CHALLENGES, GameRoutes.FREE_COMBAT],
		"accueil : les deux modes deviennent accessibles ensemble après la révélation")
	_test_free_ownership()
	_test_free_combat()
	rules.queue_free()
	home.queue_free()
	await get_tree().process_frame
	StoryService.auto_start_tutorials = false
	StoryService._tutorial.dialogue_beat = saved_beats[0]
	StoryService._tutorial.action_beat = saved_beats[1]
	BattleContext.clear_campaign_node()
	BattleContext.campaign_node_id = saved_node
	BattleContext.campaign_service = saved_service
	BattleContext.selected_opponent = saved_opponent
	BattleContext.selected_npc_id = saved_npc
	fixture.restore()


func _test_free_ownership() -> void:
	var original := PlayerData.get_profile()
	var limited := original.duplicate(true)
	limited.inventory.cards[MonsterLoader.monster_lineage("de_boiteux_n1")].unlocked_level = 1
	limited.inventory.cards.erase(MonsterLoader.monster_lineage("avortons_des_caves_n1"))
	PlayerData._apply_profile(limited)
	var free := FreeMatch.new()
	free.settings_path = "user://test_free_combat.cfg"
	var owned := free.monster_pool().map(func(m): return m.id)
	_check(owned.has("de_boiteux_n1") and not owned.has("de_boiteux_n2")
		and not owned.has("avortons_des_caves_n1"),
		"combat libre : la sélection des deux camps respecte les formes réellement acquises")
	_check(free.monster_pool(true).any(func(m): return not PlayerData.owns_monster(m.id)),
		"combat libre : les tirages peuvent sortir de la collection")
	for side in ["right", "left"]:
		free.reset()
		free.options[side] = "veskar"
		free.options[side + "_source"] = "custom"
		free.options[side + "_custom"] = PlayerData.get_active_deck().duplicate()
		free.options[side + "_custom"][0] = "de_boiteux_n2"
		_check(not free.begin() and free.error.contains("indisponible"),
			"combat libre : refus au lancement d'une forme non acquise pour " + side)
	PlayerData._apply_profile(original)


func _test_free_combat() -> void:
	var free := preload("res://scripts/application/FreeCombat.gd").new()
	free.settings_path = "user://test_free_combat.cfg"
	var profile := PlayerData.get_profile().duplicate(true)
	_test_free_picker(free)
	var options := free.options
	options.right = "nerava"
	options.level = 6
	options.series = "ft2"
	options.first = 2
	options.blocks = -2
	options.cells = [0, 7]
	for mode in ["classic", "random", "mirror", "draft"]:
		options.mode = mode
		var ok := free.begin()
		_check(ok, "combat libre : lancement %s (%s)" % [mode, free.error])
		if not ok:
			continue
		if mode == "draft":
			BattleContext.advance_mode_preparation(64.0)
		_check(BattleContext.has_prepared_loadouts(), "combat libre : deux decks valides • " + mode)
		if mode == "mirror":
			_check(BattleContext.effective_player_deck() == BattleContext.effective_opponent_deck(),
				"combat libre : le miroir copie le deck choisi")
		var data := BattleContext.current_opponent()
		_check(data.ai.anticipation and data.ai.precision == 1.0 and data.match_setup.board_size == 4
			and data.match_setup.blocked_cells == [[0, 0], [1, 3]] and BattleContext.forced_first_player == 2,
			"combat libre : terrain manuel, premier joueur et anticipation")
		BattleContext.confirm_mode_preparation()
		free.record(1, 5, 2)
		_check(not free.result.finished and free.next_round(), "combat libre : deuxième manche")
		BattleContext.clear_campaign_node()
	var restored := preload("res://scripts/application/FreeCombat.gd").new()
	restored.settings_path = free.settings_path
	restored.restore()
	_check(restored.options == options, "combat libre : restauration des réglages")
	DirAccess.remove_absolute(free.settings_path)
	_check(PlayerData.get_profile() == profile and BattleContext.free_combat == null
		and not BattleContext.has_mode_session(), "combat libre : aucun résultat inscrit au profil")


func _read_free_options(path: String) -> Dictionary:
	var reopened := preload("res://scripts/application/FreeCombat.gd").new()
	reopened.settings_path = path
	reopened.restore()
	return reopened.options


func _test_free_settings(view) -> void:
	var defaults: Dictionary = view.cfg.duplicate(true)
	var path: String = view.duel.settings_path
	view._set_option("level", 5)
	view._set_option("series", "ft3")
	view._set_option("mode", "random")
	view._choose_god("right", "nerava")
	_check(_read_free_options(path) == view.cfg, "combat libre : réglages conservés avant tout lancement")
	view._open_settings()
	view._change("first", 2)
	view._change("blocks", -2)
	view._block(4)
	view._settings.visible = true
	view._apply_settings()
	var confirmed: Dictionary = view.cfg.duplicate(true)
	view._open_settings()
	view._block(7)
	view._back()
	_check(_read_free_options(path) == confirmed and confirmed.cells == [4],
		"combat libre : les paramètres avancés annulés ne remplacent pas les choix confirmés")
	view._reset()
	_check(_read_free_options(path) == defaults, "combat libre : réinitialisation conservée sans combattre")


func _test_free_picker(free) -> void:
	var view = load(GameRoutes.FREE_COMBAT).instantiate()
	add_child(view)
	view.duel = free
	view.cfg = free.options
	view._main()
	_test_free_settings(view)
	var saved: Dictionary = free.options.duplicate(true)
	view._sources("left")
	var picker = view._picker
	picker._tab(1)
	var empty := 0
	for row in picker._panel.deck_rows.get_children():
		for slot in row.get_children():
			if slot.get_child(0) is Panel:
				empty += 1
	_check(empty == 8 and picker._confirm.disabled and view._picker == picker,
		"combat libre : deck vide affiché avec huit cases sans validation")
	picker._tab(0)
	_check(not picker._confirm.disabled and picker.deck == PlayerData.get_active_deck(),
		"combat libre : consulter un deck complet sans en sortir")
	picker._editor()
	var sorts := []
	for i in range(4):
		sorts.append(picker._catalogue._sort_mode)
		if i < 3:
			picker._next_sort()
	_check(sorts == [picker.Sort.COST, picker.Sort.RARITY, picker.Sort.NAME, picker.Sort.COST],
		"combat libre : le tri par famille ne double pas les filtres")
	picker._write(picker.deck.slice(0, 3))
	_check(picker._confirm.disabled and picker._panel.deck_rows.get_child(0).get_child(3).get_child(0) is Panel,
		"combat libre : un deck temporaire incomplet conserve ses cases vides")
	picker.back()
	picker.back()
	_check(free.options == saved and _read_free_options(free.settings_path) == saved,
		"combat libre : annuler ne publie aucune modification")
	view._sources("right")
	picker = view._picker
	picker._copy()
	_check(picker.deck == PlayerData.get_active_deck() and free.options == saved,
		"combat libre : l'aperçu de copie ne change ni le mode ni le dieu")
	picker._editor()
	var old_id: String = picker.deck[0]
	var first = picker._panel.deck_rows.get_child(0).get_child(0).get_child(0)
	first.card_pressed.emit(old_id)
	_check(picker.sheet.visible, "combat libre : le deck fixe ouvre la fiche du bestiaire")
	picker.sheet._select_level(2)
	picker.sheet.use_button.pressed.emit()
	_check(picker.deck[0] == "de_boiteux_n2" and picker.deck.size() == 8,
		"combat libre : changer de forme conserve l'emplacement")
	picker._filter_by("neutral")
	var cards = picker._catalogue._owned_grid
	var lineages := {}
	for wrapper in cards.get_children():
		var id: String = wrapper.get_child(0).get_monster_id()
		lineages[MonsterLoader.monster_lineage(id)] = true
	_check(lineages.size() == cards.get_child_count() and not lineages.is_empty(),
		"combat libre : une seule entrée par lignée dans le filtre neutre")
	picker._equip("avortons_des_caves_n1")
	_check(picker._incoming == "avortons_des_caves_n1", "combat libre : le neuvième monstre attend un remplacement")
	picker._panel.deck_rows.get_child(0).get_child(0).get_child(0).card_pressed.emit(picker.deck[0])
	picker._commit()
	_check(free.options.mode == "classic" and free.options.right_source == "custom"
		and free.options.right == free.options.left and free.options.right_custom[0] == "avortons_des_caves_n1"
		and free.selected_deck("left")[0] == old_id, "combat libre : copie indépendante et modifiable")
	_check(_read_free_options(free.settings_path) == free.options,
		"combat libre : deck temporaire confirmé conservé sans lancer de partie")
	view._sources("right")
	view._picker._random()
	view._picker._commit()
	_check(free.options.right_source == "random", "combat libre : quitter la copie sans passer par le mode miroir")
	var protected: Dictionary = free.options.duplicate(true)
	view._reset()
	_check(view.clear_dialog.is_open() and free.options == protected, "combat libre : la réinitialisation attend l'accord")
	view._back()
	_check(not view.clear_dialog.is_open() and _read_free_options(free.settings_path) == protected,
		"combat libre : retour préserve le deck personnalisé même si le tirage aléatoire est actif")
	view._choose_god("right", "nerava")
	_check(view.clear_dialog.is_open() and free.options == protected, "combat libre : changement de dieu protégé")
	view.clear_dialog.dismiss()
	view._sources("right")
	view._picker._choose_god("nerava")
	view._picker._commit()
	_check(view._picker != null and view._picker.clear_dialog.is_open() and free.options == protected,
		"combat libre : le sélecteur conserve le deck personnalisé jusqu'à confirmation")
	view._back()
	view._back()
	_check(free.options == protected, "combat libre : abandon du changement sans perte")
	view._choose_god("right", "nerava")
	view.clear_dialog.yes_btn.pressed.emit()
	_check(free.options.right == "nerava" and free.options.right_custom.is_empty()
		and free.options.left == protected.left and free.options.left_custom == protected.left_custom,
		"combat libre : seul le camp confirmé perd sa composition")
	view.queue_free()
	free.options.merge(saved, true)
