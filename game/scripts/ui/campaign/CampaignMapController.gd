## CampaignMapController.gd
## Navigation de la carte virtuelle. Le contrôleur demande les états au service,
## ouvre la fiche d'un niveau, restaure une position relative à une ancre et
## transmet le lancement au contexte applicatif. Aucune règle de déverrouillage
## ni aucun contenu de niveau ici.
extends Control

const Routes := preload("res://scripts/ui/GameRoutes.gd")
const GodIdentityModel := preload("res://scripts/data/GodIdentity.gd")
const EncounterPresenter := preload("res://scripts/ui/campaign/CampaignEncounterPresenter.gd")
const FocusScope := preload("res://scripts/ui/input/FocusScope.gd")

@onready var background: MenuBackground = $Background
@onready var back_button: Button = $Root/Header/BackButton
@onready var title_label: Label = $Root/Header/TitleLabel
@onready var progress_label: Label = $Root/Header/ProgressLabel
@onready var scroll: ScrollContainer = $Root/Scroll
@onready var map_view: CampaignMapView = $Root/Scroll/MapView
@onready var status_label: Label = $Root/StatusLabel
@onready var loading_hint: Label = $LoadingHint
@onready var dialog: CampaignLevelDialog = $LevelDialog

var _service: CampaignService = null
var _setup_done := false
var _nav_ready := false
var _restoring := false
var _stream_update_queued := false
var _position_save_timer: Timer = null
var _loading_timer: Timer = null
var _replay_in_progress := false
var _launch_in_progress := false
var _keyboard_nodes: Array[String] = []
var _focus_pending := ""


func _ready() -> void:
	back_button.pressed.connect(_go_back)
	map_view.node_activated.connect(_on_node_activated)
	dialog.launch_requested.connect(_on_launch_requested)
	dialog.edit_deck_requested.connect(_edit_deck)
	dialog.replay_requested.connect(_on_replay_requested)
	dialog.closed.connect(_on_dialog_closed)
	map_view.streaming_changed.connect(_on_streaming_changed)
	scroll.get_v_scroll_bar().value_changed.connect(_on_scroll_changed)
	scroll.scroll_ended.connect(_on_scroll_ended)
	scroll.resized.connect(_on_viewport_resized)
	_setup_timers()
	_service = CampaignContext.get_service()
	if not _service.is_ready():
		_show_unavailable()
		return
	var recovery_error := CampaignContext.recover_pending_result()
	background.set_god(GodIdentityModel.player(PlayerData.player_god_id))
	title_label.text = (_service.graph().title if _service.graph().title != ""
		else "CARTE DE CAMPAGNE").to_upper()
	# La carte ne doit pas apparaître au offset 0 puis sauter sur l'ancre après
	# la première frame de layout. Elle est révélée avec la bonne position.
	map_view.modulate.a = 0.0
	_refresh()
	if CampaignContext.match_start_error != "":
		status_label.text = CampaignContext.match_start_error
		status_label.add_theme_color_override("font_color", UITheme.COL_ERROR)
		CampaignContext.match_start_error = ""
	elif recovery_error != OK:
		status_label.text = "Le résultat précédent reste à enregistrer (%s)." % error_string(recovery_error)
		status_label.add_theme_color_override("font_color", UITheme.COL_ERROR)
	_register_story_anchors()
	StoryService.notify_screen(Routes.CAMPAIGN_MAP)
	_restore_map_position.call_deferred()


func _setup_timers() -> void:
	_position_save_timer = Timer.new()
	_position_save_timer.one_shot = true
	_position_save_timer.wait_time = 0.65
	_position_save_timer.timeout.connect(_save_position_now)
	add_child(_position_save_timer)
	_loading_timer = Timer.new()
	_loading_timer.one_shot = true
	_loading_timer.wait_time = 0.28
	_loading_timer.timeout.connect(_show_loading_hint)
	add_child(_loading_timer)
	loading_hint.visible = false


func _show_unavailable() -> void:
	## Une campagne invalide ne s'ouvre pas partiellement : les diagnostics
	## restent lisibles pour corriger les données.
	CampaignContext.take_requested_node()
	map_view.visible = false
	loading_hint.visible = false
	dialog.visible = false
	title_label.text = "CARTE INDISPONIBLE"
	progress_label.text = ""
	var problems := _service.problems()
	status_label.text = problems[0] if not problems.is_empty() else "Campagne indisponible."
	status_label.add_theme_color_override("font_color", UITheme.COL_ERROR)


func _refresh() -> void:
	var states := _service.states()
	_keyboard_nodes = _service.graph().node_ids()
	var anchor := _initial_anchor()
	var selected := _service.last_selected_node_id()
	if selected == "" or not _service.has_node(selected):
		selected = anchor
	if not _setup_done:
		map_view.setup(_service.graph(), states, selected, anchor, scroll.size.y)
		_setup_done = true
	else:
		map_view.refresh_states(states, selected)
	var total := _service.graph().node_count()
	var completed := _service.completed_count()
	progress_label.text = "%d / %d niveaux terminés" % [completed, total]
	_restore_status()


func _initial_anchor() -> String:
	if _service.has_map_navigation():
		var saved = _service.map_navigation_state()
		if _service.has_node(saved.anchor_node_id):
			return saved.anchor_node_id
	return _service.graph().start_node_id


## Centrage initial sans construire les nœuds intermédiaires : la position est
## calculée depuis les coordonnées logiques, puis le ScrollContainer est placé
## avant que la file de lots ne devienne visible.
func _restore_map_position() -> void:
	await get_tree().process_frame
	if not is_inside_tree() or not _setup_done:
		return
	if scroll.size.y <= 0.0:
		await get_tree().process_frame
		if not is_inside_tree():
			return
	_restoring = true
	map_view.relayout()
	var target := 0.0
	var requested := CampaignContext.requested_node()
	if requested != "" and _service.has_node(requested):
		# Une demande venue du résultat prime sur la dernière position : le
		# joueur doit voir le niveau dont la fiche va s'ouvrir.
		target = map_view.scroll_for_anchor(requested, 0.0)
	elif _service.has_map_navigation():
		var saved = _service.map_navigation_state()
		if _service.has_node(saved.anchor_node_id):
			target = map_view.scroll_for_anchor(saved.anchor_node_id, saved.offset_y)
	var maximum := maxf(0.0, scroll.get_v_scroll_bar().max_value - scroll.size.y)
	scroll.scroll_vertical = int(clampf(target, 0.0, maximum))
	_update_streaming()
	_restoring = false
	_nav_ready = true
	map_view.modulate.a = 1.0
	_register_story_anchors()
	_open_requested_node.call_deferred()


## Le résultat dépose le joueur sur la carte avec la fiche déjà ouverte. C'est
## la fiche qui décide du lancement : la carte n'affronte jamais d'elle-même.
func _open_requested_node() -> void:
	var node_id := CampaignContext.take_requested_node()
	if node_id == "" or not is_inside_tree() or dialog.visible:
		return
	if not _service.has_node(node_id):
		return
	_on_node_activated(node_id)


## Les nœuds sont construits par lots : on réenregistre l'ancre du niveau
## d'entrée dès qu'elle existe, ainsi que le bouton de la fiche ouverte.
func _register_story_anchors() -> void:
	var node: Control = map_view.node_control("tuto_01")
	if node != null:
		StoryService.register_anchor("map.node.tuto_01", node)
	if dialog.visible:
		StoryService.register_anchor("map.launch", dialog.launch_button)


func _on_node_activated(node_id: String) -> void:
	var node := _service.node(node_id)
	if node == null:
		return
	var state := _service.state_for(node_id)
	var playable := state != CampaignUnlockRules.State.LOCKED
	if playable:
		var error := _service.select_node(node_id)
		if error != OK:
			status_label.text = "Sélection non enregistrée (%s)." % error_string(error)
			status_label.add_theme_color_override("font_color", UITheme.COL_ERROR)
			return
		CampaignContext.focus_node_id = node_id
		map_view.set_selected(node_id)
	var summary := EncounterPresenter.summary(node, PlayerData.player_god_id)
	if playable and not StoryService.is_tutorial_running():
		if summary.launch_problem.is_empty():
			summary.launch_problem = CampaignContext.deck_problem(node, PlayerData.get_active_deck())
		summary.can_edit_deck = not summary.launch_problem.is_empty()
	dialog.open(summary, state, map_view.node_control(node_id))
	if playable:
		_register_story_anchors()
		StoryService.notify_event("campaign_node_opened", {"node_id": node_id})


func _edit_deck(node_id: String) -> void:
	if _launch_in_progress or _replay_in_progress or not _service.is_available(node_id):
		return
	_save_position_now()
	get_tree().set_meta("deck_return_node", node_id)
	if Routes.go(get_tree(), ScreenId.COLLECTION) != OK:
		get_tree().remove_meta("deck_return_node")


func _on_launch_requested(node_id: String) -> void:
	if _launch_in_progress or _replay_in_progress:
		return
	_launch_in_progress = true
	var started := CampaignContext.enter_node(node_id)
	if not bool(started.get("ok", false)):
		_launch_in_progress = false
		dialog.show_error(str(started.get("reason", "Lancement impossible.")))
		return
	_save_position_now()
	dialog.close()
	# L'intro est jouée sur la carte, avant la préparation ou l'avant-combat.
	# Une séquence déjà vue renvoie null : le lancement reste immédiat.
	var story := StoryService.play_level_start(node_id)
	if story != null:
		await story.finished
	if not is_inside_tree():
		return
	Routes.go(get_tree(), ScreenId.CAMPAIGN_PREPARATION
		if bool(started.get("needs_preparation", false)) else ScreenId.PRE_BATTLE)


## Toutes les séquences déjà vues du niveau sont relues dans l'ordre : une
## conclusion de victoire suit la présentation de lancement.
func _on_replay_requested(sequence_ids: Array[String]) -> void:
	if _replay_in_progress or _launch_in_progress:
		return
	_replay_in_progress = true
	# Le dialogue est déjà fermé par le bouton, mais ses contrôles peuvent encore
	# garder le focus. On isole ensuite la carte et la liste pendant toute la
	# lecture : un relâchement tardif ne peut plus atteindre le niveau.
	dialog.close()
	var map_filter := map_view.mouse_filter
	var scroll_filter := scroll.mouse_filter
	map_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	await get_tree().process_frame
	for sequence_id in sequence_ids:
		var session := StoryService.play_sequence(str(sequence_id), {"replay": true})
		if session != null:
			await session.finished
	if is_inside_tree():
		map_view.mouse_filter = map_filter
		scroll.mouse_filter = scroll_filter
	_replay_in_progress = false


func _on_dialog_closed() -> void:
	_restore_status()


func _restore_status() -> void:
	var notice := _service.load_notice()
	status_label.text = "Toutes les branches terminées restent accessibles." if notice.is_empty() else notice
	status_label.add_theme_color_override("font_color", UITheme.COL_TEXT_DIM if notice.is_empty() else UITheme.COL_WARNING)


func _on_scroll_changed(_value: float) -> void:
	if not _nav_ready or _restoring:
		return
	_queue_stream_update()
	_queue_position_save()


## Un seul recalcul de secteurs par frame, même si le ScrollContainer émet
## plusieurs changements pendant une inertie tactile.
func _queue_stream_update() -> void:
	if _stream_update_queued:
		return
	_stream_update_queued = true
	_deferred_stream_update.call_deferred()


func _deferred_stream_update() -> void:
	_stream_update_queued = false
	if not is_inside_tree() or not _setup_done:
		return
	_update_streaming()


func _update_streaming() -> void:
	if not _setup_done or scroll.size.y <= 0.0:
		return
	map_view.update_streaming(scroll.scroll_vertical, scroll.size.y)


func _on_scroll_ended() -> void:
	if _nav_ready and not _restoring:
		_queue_position_save()


func _on_viewport_resized() -> void:
	if not _setup_done or not _nav_ready or _restoring:
		return
	# Conserver l'ancre visible lors d'un passage téléphone/tablette.
	var state: Dictionary = _current_navigation()
	map_view.relayout()
	var target := map_view.scroll_for_anchor(state["anchor_node_id"],
		float(state["offset_y"]))
	var maximum := maxf(0.0, scroll.get_v_scroll_bar().max_value - scroll.size.y)
	scroll.scroll_vertical = int(clampf(target, 0.0, maximum))
	_queue_stream_update()
	_queue_position_save()


func _queue_position_save() -> void:
	if _nav_ready and _service != null and _position_save_timer != null:
		_position_save_timer.start()


## Instantané relatif : le centre visible est ramené à un nœud ancre. Le pixel
## absolu n'est conservé que comme secours pour une version future du layout.
func _current_navigation() -> Dictionary:
	var map_scale := maxf(0.001, map_view.scale_factor())
	var logical_top := float(scroll.scroll_vertical) / map_scale
	var logical_height := float(scroll.size.y) / map_scale
	var center := Vector2(UITheme.CAMPAIGN_MAP_WIDTH * 0.5,
		logical_top + logical_height * 0.5)
	var anchor := map_view.nearest_node_id(center)
	if anchor == "":
		anchor = _service.graph().start_node_id
	var node := _service.node(anchor)
	var offset := logical_top - (node.position.y if node != null else 0.0)
	return {
		"anchor_node_id": anchor,
		"offset_y": offset,
		"scroll_vertical": float(scroll.scroll_vertical),
	}


func _save_position_now() -> void:
	if not _nav_ready or _service == null or not _setup_done:
		return
	if _position_save_timer != null:
		_position_save_timer.stop()
	var state := _current_navigation()
	var error := _service.save_map_navigation(str(state["anchor_node_id"]),
		float(state["offset_y"]), float(state["scroll_vertical"]))
	if error != OK and is_inside_tree():
		status_label.text = "Position de carte non enregistrée (%s)." % error_string(error)
		status_label.add_theme_color_override("font_color", UITheme.COL_WARNING)


func _on_streaming_changed(pending_count: int) -> void:
	_register_story_anchors()
	_apply_pending_focus()
	if _loading_timer == null or loading_hint == null:
		return
	if pending_count > 0:
		if not loading_hint.visible:
			_loading_timer.start()
	else:
		_loading_timer.stop()
		loading_hint.visible = false


func _show_loading_hint() -> void:
	if map_view.is_streaming() and is_inside_tree():
		loading_hint.visible = true


func _go_back() -> void:
	if dialog.visible:
		dialog.close()
		return
	_save_position_now()
	_nav_ready = false
	Routes.go(get_tree(), ScreenId.MAIN_MENU)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_go_back()
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if not is_node_ready() or not is_visible_in_tree() or _replay_in_progress:
		return
	if event is InputEventScreenTouch or event is InputEventMouseButton:
		_focus_pending = ""
		return
	if dialog.visible and not StoryService.is_playing() and not StoryService.is_guiding_anchor("map.launch"):
		dialog.handle_navigation(event)
		return
	if not _nav_ready or StoryService.is_playing() or StoryService.is_tutorial_running():
		return
	var step := FocusScope.navigation_step(event)
	if step != 0 and not _keyboard_nodes.is_empty() and _navigate_levels(event, step):
		get_viewport().set_input_as_handled()


func _navigate_levels(event: InputEvent, step: int) -> bool:
	var current := get_viewport().gui_get_focus_owner()
	var index := _keyboard_nodes.find(_focus_pending)
	if current is CampaignNodeView and index == -1:
		index = _keyboard_nodes.find(current.node_id)
	var tab := event.is_action_pressed("ui_focus_next", true, true) \
		or event.is_action_pressed("ui_focus_prev", true, true)
	if index == -1:
		if current != null and current != back_button:
			return false
		var anchor := _keyboard_nodes.find(_initial_anchor())
		_focus_level(_keyboard_nodes[maxi(0, anchor)])
		return true
	var next := index + step
	if tab and (next < 0 or next >= _keyboard_nodes.size()):
		_focus_pending = ""
		back_button.grab_focus()
	else:
		_focus_level(_keyboard_nodes[clampi(next, 0, _keyboard_nodes.size() - 1)])
	return true


func _focus_level(node_id: String) -> void:
	_focus_pending = node_id
	var view := map_view.node_control(node_id)
	if FocusScope.can_focus(view):
		_apply_pending_focus()
		return
	scroll.scroll_vertical = roundi(map_view.scroll_for_anchor(node_id, 0.0))
	_update_streaming()


func _apply_pending_focus() -> void:
	if _focus_pending.is_empty() or dialog.visible or StoryService.is_playing():
		return
	var view := map_view.node_control(_focus_pending)
	if FocusScope.can_focus(view):
		_focus_pending = ""
		scroll.ensure_control_visible(view)
		view.grab_focus()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_go_back()


func _exit_tree() -> void:
	if _position_save_timer != null:
		_position_save_timer.stop()
	if _loading_timer != null:
		_loading_timer.stop()
	if _setup_done and _nav_ready:
		_save_position_now()
