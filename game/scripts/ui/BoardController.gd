## BoardController.gd
## Coordinateur de l'écran de jeu. Ne dessine rien lui-même : il relie les
## briques entre elles.
##   - MatchDriver   : campagne (bot) ou PVP local (commandes réseau validées)
##   - TurnManager   : logique de jeu (émet les signaux)
##   - BoardView     : affichage du plateau
##   - HandView      : affichage de la main
##
## Rôle : écouter les signaux du TurnManager, dire aux vues de se rafraîchir,
## transmettre les gestes du joueur, enchaîner vers l'écran suivant.
extends Control

const CombatResolverModel := preload("res://scripts/engine/CombatResolver.gd")
const Symbols := preload("res://scripts/ui/MonsterSymbols.gd")
const CardInspector := preload("res://scripts/ui/combat/BattleCardInspector.gd")
const CardDragController := preload("res://scripts/ui/CardDragController.gd")
const CampaignDriver := preload("res://scripts/ui/match/CampaignMatchDriver.gd")
const LanDriver := preload("res://scripts/ui/match/LanMatchDriver.gd")
const Routes := preload("res://scripts/ui/GameRoutes.gd")
const BattleLayoutModel := preload("res://scripts/ui/BattleLayout.gd")
const PowerHelpPopover := preload("res://scripts/ui/PowerHelpPopover.gd")
const FocusScope := preload("res://scripts/ui/input/FocusScope.gd")

@onready var root: VBoxContainer = $Root
@onready var turn_manager: TurnManager = $TurnManager
@onready var board_area: Control = $Root/BoardArea
@onready var board_view: BoardView = $Root/BoardArea/BoardView
@onready var hand_label: Label = $Root/HandLabel
@onready var hand_view: HandView = $Root/HandView
@onready var hud: BattleHUD = $Root/HUD
@onready var background: MenuBackground = $Background
@onready var _power_help := PowerHelpPopover.new()
@onready var _card_inspector := CardInspector.new()

var _driver: MatchDriver = null
var _selected_monster_id: String = ""
var _local_captures: int = 0
var _move_captures: int = 0
var _best_move_captures: int = 0
var _card_drag: CardDragController = null  ## couche du glisser-déposer
var _leaving := false
var _keyboard_play := false
var _opponent_hand: HBoxContainer
## Un match PVP terminé passe la main à l'écran de résultat, qui garde la
## session ouverte pour proposer une revanche.
var _finished_pvp := false


func _ready() -> void:
	_connect_signals()
	## Un chapitre de niveau doit être actif avant le driver : c'est lui qui
	## fournit la géométrie du plateau et ses cases bloquées.
	if BattleContext.campaign_node_id != "":
		StoryService.start_tutorial_for_node(BattleContext.campaign_node_id)
	if PvpMatchContext.is_active():
		_driver = LanDriver.new()
	else:
		_driver = CampaignDriver.new()
	add_child(_driver)
	_driver.setup(turn_manager)
	_driver.aborted.connect(_on_match_aborted)
	_driver.finished.connect(_on_match_finished)
	_driver.interaction_changed.connect(_update_interaction)
	if not _driver.start():
		_on_start_failed()
		return
	_apply_match_identity()
	## Le layout doit être stabilisé avant la construction des cases. Sinon la
	## zone extensible prend toute la hauteur d'un téléphone 20:9 et crée un vide
	## entre le plateau carré et la main.
	_initialize_view.call_deferred()
	get_viewport().size_changed.connect(_on_viewport_size_changed)


func _initialize_view() -> void:
	if BattleContext.free_combat != null and BattleContext.free_combat.options.visible:
		_opponent_hand = HBoxContainer.new()
		_opponent_hand.alignment = BoxContainer.ALIGNMENT_CENTER
		_opponent_hand.custom_minimum_size.y = 112
		hud.add_opponent_hand(_opponent_hand)
		_refresh_opponent_hand()
	_apply_responsive_layout()
	var state := turn_manager.get_state()
	if state != null:
		board_view.configure_board_size(state.board_size)
	board_view.build()
	_refresh_after_build()
	_register_story_anchors()
	StoryService.notify_screen(Routes.BOARD)


func _refresh_opponent_hand() -> void:
	if _opponent_hand == null:
		return
	for child in _opponent_hand.get_children():
		_opponent_hand.remove_child(child)
		child.queue_free()
	for id in turn_manager.get_state().ai_hand:
		var card := MonsterCard.new()
		card.custom_minimum_size = Vector2(108, 108)
		card.setup(MonsterLoader.get_monster(id), MonsterCard.OWNER_AI)
		card.card_pressed.connect(func(_id): _card_inspector.inspect(card))
		_opponent_hand.add_child(card)


func _on_viewport_size_changed() -> void:
	_apply_responsive_layout.call_deferred()


func _apply_responsive_layout() -> void:
	if root.size.x <= 0.0 or root.size.y <= 0.0:
		return
	var fixed_height := hud.get_combined_minimum_size().y \
		+ hand_label.get_combined_minimum_size().y
	var layout := BattleLayoutModel.calculate(root.size, fixed_height,
		float(root.get_theme_constant("separation")), float(UITheme.GAP_MEDIUM),
		DeckRules.DECK_SIZE)
	var board_side := float(layout["board_side"])
	board_area.custom_minimum_size.y = board_side
	board_area.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hand_view.configure(int(layout["hand_columns"]), float(layout["hand_card_size"]))
	# Le VBox applique les nouvelles tailles à la frame suivante. Le plateau ne
	# recalcule alors que sa géométrie visuelle, jamais son état de jeu.
	board_view.update_geometry.call_deferred()


func _refresh_after_build() -> void:
	var state := turn_manager.get_state()
	if state == null:
		return
	board_view.refresh(state)
	hand_view.refresh(state.hand_of(_driver.local_side))
	_update_interaction()


func _register_story_anchors() -> void:
	StoryService.register_anchor("board.hand.first_card", hand_view.card_at(0))
	var state := turn_manager.get_state()
	if state == null:
		return
	for monster_id in state.hand_of(_driver.local_side):
		var card := hand_view.card_for_monster(str(monster_id))
		if card != null:
			StoryService.register_anchor("board.hand.card.%s" % str(monster_id), card)
	# start_game() émet turn_started avant que la vue différée ne soit construite.
	# Aucune ancre de case ne doit être lue tant que les slots n'existent pas.
	if not board_view.is_built():
		return
	for row in range(state.board_size):
		for col in range(state.board_size):
			StoryService.register_anchor("board.cell.%d.%d" % [row, col],
				board_view.slot_at(row, col))


func _apply_match_identity() -> void:
	background.set_gods(_driver.local_god, _driver.opponent_god)
	hud.set_names(_driver.local_name, _driver.opponent_name)
	hud.set_gods(_driver.local_god, _driver.opponent_god)
	hud.set_scores(0, 0)
	## Les cases colorées suivent le camp du joueur local sur chaque appareil.
	board_view.local_owner = _driver.local_side


func _on_start_failed() -> void:
	if BattleContext.free_combat != null:
		BattleContext.free_combat.error = _driver.start_error
		Routes.go.call_deferred(get_tree(), Routes.FREE_COMBAT)
	elif PvpMatchContext.is_active():
		PvpMatchContext.clear()
		LanSession.leave_with_notice("Impossible de démarrer la partie PVP.")
		call_deferred("_return_to_pvp_lobby")
	elif BattleContext.has_campaign_node() and _driver.start_error != "":
		StoryService.stop_tutorial()
		CampaignContext.match_start_error = _driver.start_error
		Routes.go.call_deferred(get_tree(), Routes.CAMPAIGN_MAP)
	else:
		call_deferred("_return_to_cards")


func _return_to_cards() -> void:
	Routes.go(get_tree(), Routes.COLLECTION)


func _return_to_pvp_lobby() -> void:
	Routes.go(get_tree(), Routes.PVP_LOBBY)


func _connect_signals() -> void:
	board_view.cell_pressed.connect(_on_cell_pressed)
	board_view.cell_held.connect(_on_cell_held)
	hand_view.card_selected.connect(_on_card_selected)
	hand_view.card_keyboard_selected.connect(_on_card_keyboard_selected)
	turn_manager.turn_started.connect(_on_turn_started)
	turn_manager.monster_placed.connect(_on_monster_placed)
	turn_manager.monster_captured.connect(_on_monster_captured)
	turn_manager.turn_ended.connect(_on_turn_ended)
	turn_manager.game_over.connect(_on_game_over)
	turn_manager.invalid_move.connect(_on_invalid_move)
	turn_manager.presentation_requested.connect(_on_presentation_requested)
	StoryService.tutorial_step_changed.connect(_update_interaction)
	## Glisser une carte de la main : la couche est ajoutée en dernier pour
	## que la copie de la carte passe au-dessus du plateau et de la main.
	_card_drag = CardDragController.new()
	_card_drag.name = "CardDrag"
	add_child(_card_drag)
	_card_drag.setup(board_view, _can_drop)
	hand_view.card_press_started.connect(_on_card_press_started)
	_card_drag.drag_started.connect(_on_card_drag_started)
	_card_drag.drop_requested.connect(_on_card_dropped)
	_power_help.name = "PowerHelp"
	add_child(_power_help)
	_power_help.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.god_help_requested.connect(_open_god_help)
	_card_inspector.name = "CardInspector"
	add_child(_card_inspector)
	_card_inspector.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_card_inspector.setup(_can_inspect_card)
	_card_inspector.opened.connect(_card_drag.cancel)
	_card_inspector.opened.connect(board_view.cancel_placement_tap)
	board_view.card_press_started.connect(_card_inspector.begin)
	board_view.card_inspected.connect(_card_inspector.inspect)


func _open_god_help(god_id: String, anchor: Button) -> void:
	board_view.cancel_placement_tap()
	_card_inspector.close()
	_card_drag.cancel()
	_power_help.open_for_god(god_id, anchor)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_node_ready():
		board_view.cancel_placement_tap()
		if _card_inspector.back() or _power_help.close():
			return
		if _card_drag != null:
			_card_drag.cancel()
		if _human_can_play() and _selected_monster_id != "" and not StoryService.is_tutorial_running():
			_clear_selection()


## ─── Gestes du joueur ─────────────────────────────────────────────────────────

func _on_card_selected(monster_id: String) -> void:
	if _driver == null or not _driver.can_submit():
		return
	if not StoryService.selection_allowed({"monster_id": monster_id}):
		return
	board_view.cancel_placement_tap()
	if _selected_monster_id == monster_id and not StoryService.is_tutorial_running():
		_clear_selection()
		Audio.play_sfx(AudioCatalog.SFX_BUTTON)
		return
	_selected_monster_id = monster_id
	board_view.set_miasma_preview(_miasma_axis(monster_id),
		func(row: int, col: int) -> bool: return _can_drop(monster_id, row, col))
	hand_view.set_selected(monster_id)
	hud.clear_move_feedback()
	Audio.play_sfx(AudioCatalog.SFX_BUTTON)
	StoryService.notify_event("card_selected", {"monster_id": monster_id})


func _clear_selection() -> void:
	_selected_monster_id = ""
	board_view.set_miasma_preview("")
	hand_view.clear_selection()
	hud.clear_move_feedback()


func _on_cell_pressed(row: int, col: int) -> void:
	if _selected_monster_id.is_empty() or _card_drag.is_dragging():
		return
	if _try_place(_selected_monster_id, row, col, true):
		_clear_selection()


func _on_cell_held(cell: Vector2i, pointer: int, canvas_position: Vector2) -> void:
	if _selected_monster_id.is_empty() or _card_drag.is_dragging() or StoryService.is_tutorial_running() \
			or not _can_drop(_selected_monster_id, cell.x, cell.y):
		return
	var source := hand_view.card_for_monster(_selected_monster_id)
	if source == null:
		return
	board_view.cancel_placement_tap()
	_card_drag.begin(_selected_monster_id, source, pointer, canvas_position, true)


func _on_card_keyboard_selected(monster_id: String) -> void:
	_keyboard_play = true
	var current := get_viewport().gui_get_focus_owner()
	if _selected_monster_id != monster_id or current == null or not hand_view.is_ancestor_of(current):
		return
	for row in range(board_view.board_size()):
		for col in range(board_view.board_size()):
			if _can_drop(monster_id, row, col):
				board_view.slot_at(row, col).grab_focus()
				return


func _unhandled_input(event: InputEvent) -> void:
	if not _human_can_play() or not board_view.is_built():
		return
	if event.is_action_pressed("ui_cancel") and _selected_monster_id != "" and not StoryService.is_tutorial_running():
		var card := hand_view.card_for_monster(_selected_monster_id)
		board_view.cancel_placement_tap()
		_card_drag.cancel()
		_clear_selection()
		if FocusScope.can_focus(card):
			card.grab_focus()
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if is_node_ready() and _human_can_play() and not StoryService.is_playing() \
			and not StoryService.is_tutorial_running() and get_viewport().gui_get_focus_owner() == null \
			and FocusScope.navigation_step(event) != 0:
		_keyboard_play = true
		_focus_hand()
		get_viewport().set_input_as_handled()


func _focus_hand() -> void:
	if get_viewport().gui_get_focus_owner() != null:
		return
	for index in range(hand_view.card_count()):
		var card := hand_view.card_at(index)
		if FocusScope.can_focus(card) and StoryService.selection_allowed({"monster_id": card.get_monster_id()}):
			card.grab_focus()
			return


func _can_inspect_card() -> bool:
	var state := turn_manager.get_state()
	return state != null and not state.is_game_over and not _leaving and not _power_help.visible \
		and not StoryService.is_playing()


## Le glissement n'est suivi que lorsque le joueur peut réellement jouer.
func _on_card_press_started(monster_id: String, card: MonsterCard, pointer: int, canvas_position: Vector2) -> void:
	board_view.cancel_placement_tap()
	_card_inspector.begin(card, pointer, canvas_position)
	if _human_can_play():
		_keyboard_play = false
		_card_drag.begin(monster_id, card, pointer, canvas_position)


## Une carte glissée n'est pas sélectionnée : une sélection précédente est retirée.
func _on_card_drag_started(monster_id: String) -> void:
	board_view.cancel_placement_tap()
	_selected_monster_id = ""
	board_view.set_miasma_preview(_miasma_axis(monster_id))
	hand_view.clear_selection()
	Audio.play_sfx(AudioCatalog.SFX_BUTTON)


func _on_card_dropped(monster_id: String, row: int, col: int) -> void:
	if _try_place(monster_id, row, col, false) and _selected_monster_id == monster_id:
		_clear_selection()


func _try_place(monster_id: String, row: int, col: int, notify_press: bool) -> bool:
	var reason := _placement_problem(monster_id, row, col)
	if not reason.is_empty():
		_on_invalid_move(reason)
		return false
	if notify_press:
		StoryService.notify_event("cell_pressed", {"row": row, "col": col})
	if _driver.request_move(row, col, monster_id):
		hud.clear_move_feedback()
		return true
	_on_invalid_move("La pose n’a pas été acceptée. Réessaie.")
	return false


func _placement_problem(monster_id: String, row: int, col: int) -> String:
	if _driver == null or not _driver.can_submit():
		return "Attends ton tour."
	if monster_id.is_empty():
		return "Choisis d’abord une carte."
	if StoryService.blocks_placement() or not StoryService.placement_allowed({"row": row,
			"col": col, "monster_id": monster_id, "owner": _driver.local_side}):
		return "Suis l’indication du tutoriel."
	var state := turn_manager.get_state()
	if PlacementRules.is_valid(state, row, col, monster_id, _driver.local_side):
		return ""
	if state.in_bounds(row, col):
		var cell := state.get_cell(row, col)
		if cell["cell_type"] == GameState.CELL_BLOCKED:
			return "Cette case est bloquée."
		if cell["owner"] != GameState.PLAYER_NONE:
			return "Cette case est occupée."
	return "Choisis une case libre."


## Mêmes règles que pour un appui : PlacementRules décide, au tour du joueur.
func _can_drop(monster_id: String, row: int, col: int) -> bool:
	return _human_can_play() \
		and not StoryService.blocks_placement() \
		and StoryService.placement_allowed({"row": row, "col": col,
			"monster_id": monster_id, "owner": _driver.local_side}) \
		and PlacementRules.is_valid(turn_manager.get_state(), row, col, monster_id, _driver.local_side)


func _miasma_axis(monster_id: String) -> String:
	var affinity := MonsterLoader.monster_affinity(monster_id)
	if affinity != "neutral" and affinity != turn_manager.get_state().god_of(_driver.local_side):
		return ""
	for axis in Symbols.AXIAL_MIASMA:
		if MonsterLoader.has_effect(monster_id, Symbols.AXIAL_MIASMA[axis]):
			return axis
	return ""


func _human_can_play() -> bool:
	return _driver != null and _driver.can_submit() \
		and not StoryService.blocks_placement()


## Seul le camp local peut toucher le plateau, et seulement quand le driver
## autorise réellement un coup (en PVP : après confirmation de l'hôte).
func _update_interaction() -> void:
	if _driver == null:
		return
	var state := turn_manager.get_state()
	var local_turn := state != null and not state.is_game_over \
		and state.current_player == _driver.local_side and _driver.can_submit()
	hand_view.set_keyboard_enabled(local_turn)
	board_view.set_input_enabled(local_turn and not StoryService.blocks_placement())
	if local_turn and _keyboard_play:
		_focus_hand.call_deferred()


## ─── Réactions aux signaux du TurnManager ────────────────────────────────────

func _on_turn_started(player: int) -> void:
	_move_captures = 0
	var state := turn_manager.get_state()
	board_view.refresh(state)
	## Le plateau n'est construit qu'à la première frame : il n'y a encore
	## aucun lien d'Essaim à dessiner avant le premier coup.
	if board_view.animations != null:
		board_view.animations.set_swarm_links(CombatResolverModel.swarm_links(state))
	hand_view.refresh(state.hand_of(_driver.local_side))
	_register_story_anchors()
	StoryService.notify_event("turn_started", {"player": player})
	## Surligne la plaque du joueur actif : la plaque de gauche est toujours le
	## joueur local, même lorsque le camp réseau est PLAYER_TWO.
	hud.set_active_player(GameState.PLAYER_HUMAN if player == _driver.local_side else GameState.PLAYER_AI)

	## Le PVP n'ouvre son tour qu'après la confirmation de l'hôte : l'écoute de
	## `interaction_changed` réactive les cases à ce moment-là.
	_update_interaction()
	_driver.on_turn_started(player)


func _on_monster_placed(row: int, col: int, _monster_id: String, _owner: int) -> void:
	var state := turn_manager.get_state()
	if _owner == GameState.PLAYER_AI:
		_refresh_opponent_hand()
	board_view.set_miasma_preview("")
	board_view.refresh(state, true)
	hand_view.refresh(state.hand_of(_driver.local_side))
	_register_story_anchors()
	board_view.set_input_enabled(false)
	hand_view.set_keyboard_enabled(false)
	Audio.play_sfx(AudioCatalog.SFX_MONSTER_PLACE_LOCAL if _owner == _driver.local_side
		else AudioCatalog.SFX_MONSTER_PLACE_REMOTE)
	StoryService.notify_event("monster_placed", {
		"row": row, "col": col, "monster_id": _monster_id, "owner": _owner,
	})


func _on_monster_captured(row: int, col: int, new_owner: int) -> void:
	if new_owner == _driver.local_side:
		_local_captures += 1
		_move_captures += 1
		_best_move_captures = maxi(_best_move_captures, _move_captures)
	board_view.animations.animate_capture(row, col, new_owner)
	StoryService.notify_event("monster_captured", {
		"row": row, "col": col, "owner": new_owner,
	})


func _on_turn_ended(score_human: int, score_ai: int) -> void:
	## Le HUD affiche toujours le local à gauche.
	var local_score := score_human if _driver.local_side == GameState.PLAYER_ONE else score_ai
	var remote_score := score_ai if _driver.local_side == GameState.PLAYER_ONE else score_human
	hud.set_scores(local_score, remote_score)
	_driver.on_turn_ended()


func _on_game_over(winner: int, score_human: int, score_ai: int) -> void:
	hud.set_game_over()
	if BattleContext.free_combat != null:
		BattleContext.free_combat.record(winner, score_human, score_ai)
		await get_tree().create_timer(1.5).timeout
		if is_inside_tree():
			Routes.go(get_tree(), Routes.FREE_COMBAT)
		return
	if _driver.records_campaign_stats and winner == GameState.PLAYER_HUMAN:
		StoryService.notify_event("match_won", {
			"winner": winner, "score_human": score_human, "score_ai": score_ai,
		})
	if _driver.records_campaign_stats:
		BattleContext.last_board_size = turn_manager.get_state().board_size
		BattleContext.last_best_move_captures = _best_move_captures
		BattleContext.prepare_result(winner, score_human, score_ai, _local_captures)
		# Le format de campagne décide de la victoire du niveau avant la sauvegarde.
		if BattleContext.has_mode_session() or BattleContext.campaign_marathon != null:
			BattleContext.record_mode_round(winner, score_human, score_ai)
		BattleContext.persist_result()
		await get_tree().create_timer(1.5).timeout
		Routes.go(get_tree(), Routes.CAMPAIGN_RESULT)
		return
	_driver.on_game_over(winner, score_human, score_ai)


func _on_invalid_move(reason: String) -> void:
	hud.show_move_feedback(reason)


## Relais unique de présentation ; les annonces métier ne déclenchent aucun dessin.
func _on_presentation_requested(step: CombatPresentation) -> void:
	if step.kind == CombatPresentation.Kind.EFFECTS:
		board_view.refresh(turn_manager.get_state())
	board_view.animations.present(step)


## ─── Fin de match PVP local ──────────────────────────────────────────────────

func _on_match_finished(winner: int, score_one: int, score_two: int) -> void:
	if _leaving:
		return
	_leaving = true
	PvpMatchContext.record_result(winner, score_one, score_two)
	PvpMatchContext.prepare_profile_result(_local_captures, _best_move_captures, turn_manager.get_state().board_size)
	PvpMatchContext.persist_profile_result()
	await get_tree().create_timer(1.5).timeout
	## Le verdict, le score et la revanche appartiennent à l'écran de résultat :
	## la session réseau reste ouverte jusqu'à ce qu'il soit quitté.
	_finished_pvp = true
	Routes.go(get_tree(), Routes.PVP_RESULT)


func _on_match_aborted(message: String) -> void:
	if _leaving:
		return
	_leaving = true
	PvpMatchContext.clear()
	LanSession.leave_with_notice(message)
	Routes.go(get_tree(), Routes.PVP_LOBBY)


func _exit_tree() -> void:
	# Le parcours de Pr. Stone survit au changement de scène : c'est l'écran de
	# résultat qui reprend l'étape suivante, pas la sortie du plateau.
	if _driver != null:
		_driver.shutdown()
	if _finished_pvp:
		return
	if PvpMatchContext.is_active():
		## Quitter le plateau ferme toujours la session réseau, même si la scène
		## est libérée avant la fin du match.
		PvpMatchContext.clear()
		LanSession.reset()
