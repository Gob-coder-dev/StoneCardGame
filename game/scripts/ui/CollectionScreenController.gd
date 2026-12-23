## Coordonne l'écran Cartes. Les règles du deck et les panneaux complexes
## vivent dans des composants séparés.
extends Control

const Routes := preload("res://scripts/ui/GameRoutes.gd")
const GodIdentityModel := preload("res://scripts/data/GodIdentity.gd")

const SortMode = CollectionGridView.SortMode
const Gesture := preload("res://scripts/ui/input/TapGesture.gd")

## Dans l'ordre de SortMode et des boutons du menu de tri.
const SORT_LABELS: Array[String] = ["FAMILLE", "COÛT", "RARETÉ", "NOM"]
const SORT_PATH := "user://collection_view.cfg"
const DeckPanelView := preload("res://scripts/ui/collection/DeckPanel.gd")
const CollectionGridView := preload("res://scripts/ui/collection/CollectionGrid.gd")
const GodSelectorView := preload("res://scripts/ui/collection/GodSelector.gd")
const NumberedSelector := preload("res://scripts/ui/collection/NumberedSelector.gd")
const Drawer := preload("res://scripts/ui/collection/CollectionDrawer.gd")
const DeckActions := preload("res://scripts/application/CollectionDeckActions.gd")
## Ancre du bouton que le tutoriel peut mettre en surbrillance dans le tiroir.
const GUIDED_DRAWER_ANCHOR := "collection.action.primary"
const CLEAR_DECK_CONFIRMATION: String = "Voulez-vous vraiment supprimer complètement ce deck ?"
var _deck_panel: RefCounted
var _collection_grid: RefCounted
var _god_selector: RefCounted
var _deck_slot_selector: NumberedSelector
var _level_selector: NumberedSelector
var _preview_level := 1
var _return_node := ""
var _active_page := false
var _last_lineage := ""
var _restore_view := {}

@onready var scroll: ScrollContainer = $Content/Scroll
@onready var background: MenuBackground = $Background
@onready var god_button: Button = $Content/Scroll/Page/GodDeckPanel/GodDeckContent/GodDeckRow/GodButton
@onready var god_portrait: GodPortrait = $Content/Scroll/Page/GodDeckPanel/GodDeckContent/GodDeckRow/GodButton/Portrait
@onready var god_name: Label = $Content/Scroll/Page/GodDeckPanel/GodDeckContent/GodDeckRow/IdentityDeck/GodName
@onready var god_title: Label = $Content/Scroll/Page/GodDeckPanel/GodDeckContent/GodDeckRow/IdentityDeck/GodTitle
@onready var god_family: Label = $Content/Scroll/Page/GodDeckPanel/GodDeckContent/GodDeckRow/IdentityDeck/GodFamily
@onready var god_change_label: Label = $Content/Scroll/Page/GodDeckPanel/GodDeckContent/GodDeckRow/GodButton/ChangeLabel
@onready var god_description: Label = $Content/Scroll/Page/GodDeckPanel/GodDeckContent/GodDescription
@onready var god_menu: PanelContainer = $Content/Scroll/Page/GodMenu
@onready var god_options: GridContainer = $Content/Scroll/Page/GodMenu/GodOptions
@onready var deck_rows: VBoxContainer = $Content/Scroll/Page/DeckPanel/DeckContent/DeckRows
@onready var deck_count_label: Label = $Content/Scroll/Page/DeckPanel/DeckContent/DeckHeader/DeckCount
@onready var clear_deck_button: Button = \
	$Content/Scroll/Page/DeckPanel/DeckContent/DeckHeader/ClearDeckButton
@onready var collection_rows: VBoxContainer = $Content/Scroll/Page/CollectionRows
@onready var locked_collection_rows: VBoxContainer = $Content/Scroll/Page/LockedCollectionRows
@onready var locked_collection_title: Label = $Content/Scroll/Page/LockedCollectionTitle
@onready var pending_rewards_button: Button = \
	$Content/Scroll/Page/CollectionTitle/PendingRewardsButton
@onready var pending_rewards_badge: Label = \
	$Content/Scroll/Page/CollectionTitle/PendingRewardsButton/Badge
@onready var pending_rewards_vault: PendingRewardsVault = $PendingRewardsVault
@onready var sort_button: Button = $Content/Scroll/Page/CollectionHeader/SortButton
@onready var copy_button: Button = $Content/Scroll/Page/CollectionHeader/CopyButton
@onready var deck_slots: HBoxContainer = $Content/Scroll/Page/GodDeckPanel/GodDeckContent/GodDeckRow/IdentityDeck/DeckSlots
var _copy_source := -1
var _copy_target := -1
var _copy_revision := -1
var _copy_pulse: Tween
@onready var sort_menu: PanelContainer = $Content/Scroll/Page/SortMenu
@onready var sort_options: VBoxContainer = $Content/Scroll/Page/SortMenu/SortOptions
@onready var status_label: Label = $Content/StatusLabel
@onready var info_sheet: MonsterInfoSheet = $MonsterInfoSheet
@onready var replacement_panel: ReplacementPanel = $ReplacementPanel
@onready var confirm_popup: ConfirmPopup = $ConfirmPopup
@onready var level_button: Button = $Content/Scroll/Page/LevelButton
@onready var level_menu: PanelContainer = $Content/Scroll/Page/LevelMenu
@onready var action_drawer_layer: Control = $ActionDrawerLayer
@onready var bottom_spacer: Control = $Content/Scroll/Page/BottomSpacer

@onready var _drawer := Drawer.new(action_drawer_layer, scroll, bottom_spacer)

var _current_deck: Array = []
var _sort_mode: int = SortMode.FAMILY
var _deck_actions := DeckActions.new(MonsterLoader, PlayerData.owns_monster, PlayerData.set_player_deck)
var _replacement_monster_id: String = ""
var _scroll_tap := Gesture.new()
var _outside_pointer: int = -1
var _outside_origin := Vector2.ZERO
var _outside_canceled: bool = false
var _suppress_scroll_tap: bool = false
var _clearing_scroll_tap: bool = false


func _ready() -> void:
	_active_page = not get_meta("menu_preview", false)
	if not get_meta("menu_preview", false) and get_tree().has_meta("deck_return_node"):
		_return_node = get_tree().get_meta("deck_return_node")
		get_tree().remove_meta("deck_return_node")
		$Content/Header/ReturnToLevel.show()
		$Content/Header/ReturnToLevel.pressed.connect(_return_to_level)
	_load_view()
	_current_deck = PlayerData.get_active_deck()
	_prepare_card_art()
	scroll.gui_input.connect(_on_scroll_gui_input)
	scroll.scroll_started.connect(_on_scroll_started)
	scroll.get_v_scroll_bar().value_changed.connect(_on_scroll_value_changed)
	action_drawer_layer.resized.connect(_drawer.position_drawer)
	god_button.pressed.connect(_toggle_god_menu)
	_deck_panel = DeckPanelView.new(deck_rows)
	_collection_grid = CollectionGridView.new(collection_rows, locked_collection_rows,
		locked_collection_title)
	_collection_grid.set_preview_level(_preview_level)
	_god_selector = GodSelectorView.new(
		god_button, god_portrait, god_name, god_title, god_family,
		god_description, god_change_label, god_menu, god_options
	)
	_deck_slot_selector = NumberedSelector.new(deck_slots, DeckRules.DECKS_PER_GOD, 0)
	_setup_copy_highlights()
	_level_selector = NumberedSelector.new($Content/Scroll/Page/LevelMenu/Levels, MonsterEvolutionRules.MAX_PREVIEW_LEVEL)
	_deck_panel.card_requested.connect(_open_card_actions)
	_deck_panel.empty_slot_requested.connect(_show_collection)
	_collection_grid.card_requested.connect(_open_card_actions)
	_god_selector.god_selected.connect(_select_god)
	_deck_slot_selector.value_selected.connect(_select_deck)
	_level_selector.value_selected.connect(_select_preview_level)
	_level_selector.refresh(_preview_level)
	level_button.pressed.connect(_toggle_level_menu)
	info_sheet.use_requested.connect(_request_use)
	info_sheet.upgrade_requested.connect(_open_card_in_laboratory)
	_setup_sort()
	sort_button.pressed.connect(_toggle_sort_menu)
	replacement_panel.replacement_requested.connect(_on_replacement_requested)
	pending_rewards_button.pressed.connect(_open_pending_rewards)
	pending_rewards_vault.laboratory_requested.connect(_open_laboratory_from_vault)
	clear_deck_button.pressed.connect(_request_clear_deck)
	copy_button.pressed.connect(_toggle_copy)
	confirm_popup.confirmed.connect(_confirm_deck_action)
	confirm_popup.cancelled.connect(_cancel_copy_preview)
	if not PlayerData.inventory_changed.is_connected(_on_inventory_changed):
		PlayerData.inventory_changed.connect(_on_inventory_changed)
	sort_menu.visible = false
	_refresh_all(false, true)
	StoryService.spotlight_requested.connect(_on_story_spotlight_requested)
	if not get_meta("menu_preview", false):
		_restore_position()
		StoryService.notify_screen(Routes.COLLECTION)


func menu_page_activated() -> void:
	_active_page = true
	_restore_position()
	_prepare_card_art()
	_register_story_anchors()
	StoryService.notify_screen(Routes.COLLECTION)


func _load_view() -> void:
	if StoryService.is_tutorial_running():
		return
	var config := ConfigFile.new()
	if config.load(SORT_PATH) == OK:
		var saved: Variant = config.get_value("collection", "sort", SortMode.FAMILY)
		if saved is int and saved >= 0 and saved < SORT_LABELS.size():
			_sort_mode = saved
	if _return_node != "":
		return
	var view: Dictionary = get_tree().get_meta("collection_view", {})
	if view.get("god") == PlayerData.player_god_id:
		_restore_view = view
		_preview_level = view.level
		level_button.text = "AFFICHER : NIVEAU %d ▼" % _preview_level


func _restore_position() -> void:
	if _restore_view.is_empty():
		return
	await get_tree().process_frame
	if is_inside_tree() and _active_page and not StoryService.is_tutorial_running():
		_collection_grid.restore_anchor(scroll, _restore_view)
		_restore_view = {}


func menu_page_deactivated() -> void:
	# Les pages préchargées et les balayages annulés ne remplacent pas la vue active.
	if not _active_page:
		return
	_active_page = false
	if _copy_source >= 0:
		_dismiss_confirm_popup()
		_set_copy_mode(false)
	if not StoryService.is_tutorial_running():
		var state := {}
		if scroll.scroll_vertical > 0:
			state = _collection_grid.scroll_anchor(scroll, _last_lineage)
		state.merge({"god": PlayerData.player_god_id, "level": _preview_level, "scroll": scroll.scroll_vertical})
		get_tree().set_meta("collection_view", state)
	_return_node = ""
	$Content/Header/ReturnToLevel.hide()


func _exit_tree() -> void:
	if _active_page:
		menu_page_deactivated()


func menu_swipe_allowed() -> bool:
	return not confirm_popup.is_open() and not pending_rewards_vault.visible \
		and not info_sheet.visible and not replacement_panel.visible \
		and not is_instance_valid(_drawer.drawer) and not god_menu.visible \
		and not sort_menu.visible and not level_menu.visible and _copy_source < 0


func _toggle_level_menu() -> void:
	_suppress_scroll_tap_once()
	_drawer.close()
	god_menu.visible = false
	sort_menu.visible = false
	_update_sort_labels()
	_refresh_god_panel()
	level_menu.visible = not level_menu.visible


func _select_preview_level(level: int) -> void:
	_drawer.close()
	_preview_level = level
	_prepare_card_art()
	level_menu.visible = false
	level_button.text = "AFFICHER : NIVEAU %d ▼" % level
	_level_selector.refresh(level)
	_collection_grid.set_preview_level(level)
	_register_story_anchors()


func _toggle_god_menu() -> void:
	_suppress_scroll_tap_once()
	_drawer.close()
	level_menu.visible = false
	sort_menu.visible = false
	_update_sort_labels()
	god_menu.visible = not god_menu.visible
	_refresh_god_panel()


func _select_god(next_god_id: String) -> void:
	if _copy_source >= 0:
		return
	if next_god_id == PlayerData.player_god_id:
		god_menu.visible = false
		_refresh_god_panel()
		return
	if not PlayerData.set_player_god(next_god_id):
		_show_error("Impossible de changer de dieu : la sauvegarde a échoué.")
		return
	_close_card_panels()
	_current_deck = PlayerData.get_active_deck()
	_prepare_card_art()
	god_menu.visible = false
	sort_menu.visible = false
	_update_sort_labels()
	_clear_status()
	_refresh_all(true, true)


func _select_deck(slot: int) -> void:
	if _copy_source >= 0:
		_request_copy(slot)
		return
	if not PlayerData.set_selected_deck(slot):
		_show_error("Impossible de changer de deck : la sauvegarde a échoué.")
		_refresh_god_panel()
		return
	_close_card_panels()
	_current_deck = PlayerData.get_active_deck()
	_prepare_card_art()
	god_menu.visible = false
	sort_menu.visible = false
	_update_sort_labels()
	_clear_status()
	_refresh_all()


func _close_card_panels() -> void:
	_drawer.close()
	_dismiss_confirm_popup()
	info_sheet.close_sheet()
	replacement_panel.close_panel()
	_replacement_monster_id = ""
	level_menu.visible = false


## Le retour, un changement de dieu ou d'emplacement annulent la demande en
## cours : aucune confirmation ne doit survivre au deck qu'elle décrivait.
func _dismiss_confirm_popup() -> void:
	if confirm_popup.is_open():
		confirm_popup.dismiss()


## Les menus de dieu, de tri et de niveau sont posés dans le défilement.
## Le retour Android les referme avant de quitter l'écran.
func _close_inline_menus() -> void:
	god_menu.visible = false
	sort_menu.visible = false
	level_menu.visible = false
	_update_sort_labels()
	_refresh_god_panel()


## Un appui sur une zone vide referme le tiroir ou les menus ouverts. Les
## boutons et les cartes laissent passer leur relâchement jusqu'au défilement :
## on ignore donc le premier appui qui suit l'ouverture d'un panneau.
func _on_scroll_gui_input(event: InputEvent) -> void:
	if _scroll_tap.update(event, scroll) != Gesture.Result.TAP:
		return
	if _suppress_scroll_tap:
		return
	if info_sheet.visible or replacement_panel.visible:
		return
	if is_instance_valid(_drawer.drawer):
		if not _drawer_must_stay_open():
			_drawer.close()
	elif god_menu.visible or sort_menu.visible or level_menu.visible:
		_close_inline_menus()


func _suppress_scroll_tap_once() -> void:
	_suppress_scroll_tap = true
	if _clearing_scroll_tap:
		return
	_clearing_scroll_tap = true
	_clear_scroll_tap_deferred()


func _clear_scroll_tap_deferred() -> void:
	await get_tree().process_frame
	_suppress_scroll_tap = false
	_clearing_scroll_tap = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_go_back()
		get_viewport().set_input_as_handled()


## Les panneaux flottants ne doivent pas dépendre du contrôle situé sous le
## doigt : un Label ou un bouton peut consommer l'événement avant le Scroll.
## On ferme donc ici tout panneau touché depuis l'extérieur, au relâchement
## d'un véritable appui. Un glissement ou un geste annulé ne ferme rien.
func _input(event: InputEvent) -> void:
	if not _outside_tap_released(event):
		return
	if is_instance_valid(_drawer.drawer) \
			and not _event_hits_control(event, _drawer.drawer) \
			and not _event_hits_control(event, _drawer.card) \
			and not _drawer_must_stay_open():
		_drawer.close()
	if sort_menu.visible \
			and not _event_hits_control(event, sort_menu) \
			and not _event_hits_control(event, sort_button):
		_close_inline_menus()
	elif level_menu.visible \
			and not _event_hits_control(event, level_menu) \
			and not _event_hits_control(event, level_button):
		_close_inline_menus()
	elif god_menu.visible \
			and not _event_hits_control(event, god_menu) \
			and not _event_hits_control(event, god_button):
		_close_inline_menus()


func _outside_tap_released(event: InputEvent) -> bool:
	var pointer := -1
	var card_position := Vector2.ZERO
	var pressed := false
	var released := false
	var canceled := false
	if event is InputEventScreenTouch:
		pointer = event.index
		card_position = event.position
		pressed = event.pressed
		released = not event.pressed
		canceled = event.canceled
	elif event is InputEventScreenDrag:
		pointer = event.index
		card_position = event.position
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		pointer = -2
		card_position = event.position
		pressed = event.pressed
		released = not event.pressed
		canceled = event.canceled
	elif event is InputEventMouseMotion and _outside_pointer == -2:
		pointer = -2
		card_position = event.position
	else:
		return false
	if pressed:
		if _outside_pointer == -1:
			_outside_pointer = pointer
			_outside_origin = card_position
			_outside_canceled = false
		return false
	if pointer != _outside_pointer:
		return false
	if card_position.distance_to(_outside_origin) > UITheme.TOUCH_SLOP:
		_outside_canceled = true
	if not released:
		return false
	var tapped := not canceled and not _outside_canceled
	_outside_pointer = -1
	_outside_canceled = false
	return tapped


func _event_hits_control(event: InputEvent, control: Control) -> bool:
	if not is_instance_valid(control) or not control.is_visible_in_tree():
		return false
	var local_event := control.make_input_local(event)
	return Rect2(Vector2.ZERO, control.size).has_point(local_event.position)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and not get_meta("menu_preview", false):
		if MenuNavigation.cancel_for_back():
			return
		_go_back()


func _go_back() -> void:
	if confirm_popup.is_open():
		confirm_popup.dismiss()
		return
	if _copy_source >= 0:
		_set_copy_mode(false)
		return
	if pending_rewards_vault.visible:
		pending_rewards_vault.close()
		return
	if info_sheet.visible:
		if not info_sheet.close_power_help():
			info_sheet.close_sheet()
		return
	if replacement_panel.visible:
		replacement_panel.close_panel()
		_replacement_monster_id = ""
		return
	if is_instance_valid(_drawer.drawer):
		_drawer.close()
		return
	if god_menu.visible or sort_menu.visible or level_menu.visible:
		_close_inline_menus()
		return
	if _return_node != "":
		_return_to_level()
		return
	Routes.go(get_tree(), Routes.MAIN_MENU)


func _return_to_level() -> void:
	CampaignContext.request_node(_return_node)
	if Routes.go(get_tree(), Routes.CAMPAIGN_MAP) != OK:
		CampaignContext.take_requested_node()


func _setup_sort() -> void:
	for index in range(sort_options.get_child_count()):
		var option := sort_options.get_child(index) as Button
		if option != null:
			option.pressed.connect(_select_sort.bind(index))
	_update_sort_labels()


func _toggle_sort_menu() -> void:
	_suppress_scroll_tap_once()
	_drawer.close()
	level_menu.visible = false
	god_menu.visible = false
	_refresh_god_panel()
	sort_menu.visible = not sort_menu.visible
	sort_button.text = "TRIER : %s %s" % [
		SORT_LABELS[_sort_mode], "▲" if sort_menu.visible else "▼"
	]


func _select_sort(index: int) -> void:
	_sort_mode = index
	if not StoryService.is_tutorial_running():
		var config := ConfigFile.new()
		config.set_value("collection", "sort", index)
		config.save(SORT_PATH)
	_update_sort_labels()
	sort_menu.visible = false
	_populate_collection()


func _update_sort_labels() -> void:
	sort_button.text = "TRIER : %s ▼" % SORT_LABELS[_sort_mode]
	for index in range(sort_options.get_child_count()):
		var option := sort_options.get_child(index) as Button
		if option != null:
			option.text = "%s  %s" % ["✓" if index == _sort_mode else "  ", SORT_LABELS[index]]


func _refresh_all(preserve_scroll: bool = true, rebuild_collection: bool = false) -> void:
	var previous_scroll := scroll.scroll_vertical
	_drawer.close()
	_display_deck(_current_deck)
	if rebuild_collection:
		_populate_collection()
	else:
		_collection_grid.update_deck(_current_deck)
	_refresh_god_panel()
	_refresh_pending_rewards()
	clear_deck_button.disabled = _current_deck.is_empty() or _copy_source >= 0
	copy_button.visible = not _current_deck.is_empty() and not StoryService.is_tutorial_running()
	if preserve_scroll:
		_restore_scroll_deferred(previous_scroll)
	_register_story_anchors()


func _display_deck(cards: Array) -> void:
	_deck_panel.refresh(cards)
	var cost := DeckRules.deck_cost(MonsterLoader, cards)
	deck_count_label.text = "%d/%d  •  %s/%d pts" % [
		cards.size(), DeckRules.DECK_SIZE, UIFormat.cost(cost), DeckRules.DECK_BUDGET
	]
	deck_count_label.add_theme_color_override(
		"font_color",
		UITheme.COL_SUCCESS if DeckRules.is_deck_valid(MonsterLoader, cards, PlayerData.player_god_id) else UITheme.COL_WARNING
	)


func _open_pending_rewards() -> void:
	_close_card_panels()
	_close_inline_menus()
	pending_rewards_vault.open()


func _open_laboratory_from_vault(family: String = "") -> void:
	pending_rewards_vault.close()
	Routes.open_laboratory(get_tree(), family)


func _refresh_pending_rewards() -> void:
	var count := PlayerData.pending_card_reward_count()
	pending_rewards_badge.visible = count > 0
	pending_rewards_badge.text = str(count)
	pending_rewards_button.tooltip_text = "%d récompense%s en attente" % [
		count, "s" if count != 1 else ""] if count > 0 else "Aucune récompense en attente"
	if pending_rewards_vault.visible:
		pending_rewards_vault.rebuild()


func _on_inventory_changed() -> void:
	_refresh_pending_rewards()


func _refresh_god_panel() -> void:
	var god := GodIdentityModel.player(PlayerData.player_god_id)
	background.set_god(god)
	_god_selector.refresh(PlayerData.player_god_id)
	_deck_slot_selector.refresh(PlayerData.get_selected_deck())


## Action destructive : elle ne modifie rien avant le OUI et ne concerne que
## l'emplacement affiché. Un deck déjà vide ne propose pas de confirmation.
func _request_clear_deck() -> void:
	if _current_deck.is_empty() or _copy_source >= 0:
		return
	_close_card_panels()
	_close_inline_menus()
	confirm_popup.open(CLEAR_DECK_CONFIRMATION, "VIDER LE DECK", null, "ANNULER", clear_deck_button)


func _show_collection() -> void:
	if _copy_source >= 0 or StoryService.is_tutorial_running():
		return
	_drawer.close()
	_close_inline_menus()
	await get_tree().process_frame
	scroll.scroll_vertical += roundi($Content/Scroll/Page/CollectionTitle.global_position.y - scroll.global_position.y)


func _setup_copy_highlights() -> void:
	var style := UITheme.panel_style(Color(UITheme.COL_ACCENT_LIGHT, 0.18), UITheme.COL_ACCENT_LIGHT, 5, 14)
	for button in deck_slots.get_children():
		var highlight := Panel.new()
		highlight.name = "CopyTarget"
		highlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
		highlight.add_theme_stylebox_override("panel", style)
		button.add_child(highlight)
		highlight.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		highlight.hide()


func _toggle_copy() -> void:
	if confirm_popup.is_open() or _current_deck.is_empty() or StoryService.is_tutorial_running():
		return
	_suppress_scroll_tap_once()
	_close_card_panels()
	_close_inline_menus()
	_clear_status()
	_set_copy_mode(_copy_source < 0)
	if _copy_source >= 0:
		scroll.ensure_control_visible(deck_slots)


func _set_copy_mode(enabled: bool) -> void:
	_copy_source = PlayerData.get_selected_deck() if enabled else -1
	_copy_revision = PlayerData.profile_revision() if enabled else -1
	_copy_target = -1
	copy_button.text = "ANNULER" if enabled else "COPIER LE DECK"
	copy_button.theme_type_variation = &"DangerButton" if enabled else &""
	# TouchButton conserve le style normal au survol du clic émulé.
	if copy_button.has_theme_stylebox_override("hover"):
		copy_button.add_theme_stylebox_override("hover", copy_button.get_theme_stylebox("normal"))
	deck_slots.get_node("../DeckLabel").text = "COPIER LE DECK %d VERS" % (_copy_source + 1) if enabled else "DECK SAUVEGARDÉ"
	for button in [god_button, sort_button, level_button, pending_rewards_button]:
		button.disabled = enabled
	clear_deck_button.disabled = enabled or _current_deck.is_empty()
	for rows in [deck_rows, collection_rows, locked_collection_rows]:
		rows.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED if enabled else Control.MOUSE_BEHAVIOR_INHERITED
		rows.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if enabled else Control.FOCUS_BEHAVIOR_INHERITED
	if _copy_pulse != null:
		_copy_pulse.kill()
		_copy_pulse = null
	for button in deck_slots.get_children():
		var destination: bool = enabled and button.get_index() != _copy_source
		var highlight := button.get_node("CopyTarget") as Panel
		highlight.visible = destination
		highlight.modulate.a = 1.0
		button.accessibility_name = "Copier vers le deck %s" % button.text if destination else "Deck %s" % button.text
	if enabled and not Accessibility.reduced_motion:
		_copy_pulse = create_tween().set_loops().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_copy_pulse.tween_method(_set_copy_contrast, 1.0, 0.32, 0.65)
		_copy_pulse.tween_method(_set_copy_contrast, 0.32, 1.0, 0.65)


func _set_copy_contrast(alpha: float) -> void:
	for button in deck_slots.get_children():
		button.get_node("CopyTarget").modulate.a = alpha


func _request_copy(slot: int) -> void:
	if slot == _copy_source or _copy_source < 0 or confirm_popup.is_open():
		return
	_copy_target = slot
	var cards := PlayerData.get_deck(PlayerData.player_god_id, slot)
	# Aperçu uniquement. La sélection du profil et la source restent intactes.
	_display_deck(cards)
	_deck_slot_selector.refresh(slot)
	if _copy_pulse != null:
		_copy_pulse.pause()
	_set_copy_contrast(0.0)
	scroll.scroll_vertical = 0
	var prompt := "Veux-tu vraiment remplacer le deck %d par une copie du deck %d ?" % [slot + 1, _copy_source + 1]
	if cards.is_empty():
		prompt = "Veux-tu copier le deck %d dans l’emplacement vide %d ?" % [_copy_source + 1, slot + 1]
	# Garder les deux rangées du deck visibles sous la confirmation.
	confirm_popup.get_node("Center").anchor_bottom = 0.34
	confirm_popup.get_node("Dim").modulate.a = 0.65
	confirm_popup.open(prompt, "VALIDER", null, "ANNULER", deck_slots.get_child(slot))


func _reset_copy_preview() -> void:
	_copy_target = -1
	confirm_popup.get_node("Center").anchor_bottom = 1.0
	confirm_popup.get_node("Dim").modulate.a = 1.0


func _cancel_copy_preview() -> void:
	if _copy_target < 0:
		return
	_reset_copy_preview()
	_display_deck(_current_deck)
	_deck_slot_selector.refresh(_copy_source)
	_set_copy_contrast(1.0)
	if _copy_pulse != null:
		_copy_pulse.play()
	_register_story_anchors()


func _confirm_deck_action() -> void:
	if _copy_source < 0:
		_commit_operation(DeckRules.try_clear(_current_deck))
		return
	if _copy_target < 0:
		return
	var unchanged := _copy_revision == PlayerData.profile_revision() and _copy_source == PlayerData.get_selected_deck()
	var copied := unchanged and PlayerData.copy_active_deck_to(_copy_target)
	_reset_copy_preview()
	_set_copy_mode(false)
	_current_deck = PlayerData.get_active_deck()
	_prepare_card_art()
	_refresh_all()
	if not unchanged:
		_show_error("La sélection a changé. La copie a été annulée.")
	elif not copied:
		_show_error("La sauvegarde a échoué. Les decks sont inchangés.")
	else:
		_clear_status()


func _populate_collection() -> void:
	_drawer.close()
	_collection_grid.rebuild(PlayerData.player_god_id, _current_deck, _sort_mode)
	_register_story_anchors()


func _register_story_anchors() -> void:
	if get_meta("menu_preview", false):
		return
	StoryService.register_anchor("collection.deck_panel", $Content/Scroll/Page/DeckPanel)
	for row in deck_rows.get_children():
		for wrapper in row.get_children():
			if wrapper.get_child_count() == 0:
				continue
			var card := wrapper.get_child(0) as MonsterCard
			if card != null:
				StoryService.register_anchor("collection.deck.%s" % card.get_monster_id(), wrapper)
	if _collection_grid != null:
		_collection_grid.register_story_anchors()


## Une cible de spotlight peut être plus bas que la zone visible (la nouvelle
## carte, par exemple). On la fait apparaître avant que le trou ne soit dessiné.
func _on_story_spotlight_requested(target: Control, _prompt: String, _show_advance: bool) -> void:
	if is_instance_valid(target) and scroll.is_ancestor_of(target):
		scroll.ensure_control_visible(target)


func _open_card_actions(monster_id: String, wrapper: VBoxContainer, source: int) -> void:
	if _copy_source >= 0:
		return
	_last_lineage = MonsterLoader.monster_lineage(monster_id)
	_suppress_scroll_tap_once()
	if not MonsterLoader.has_monster(monster_id):
		return
	if not PlayerData.owns_monster(monster_id):
		var lineage := MonsterLoader.monster_lineage(monster_id)
		if lineage != MonsterLoader.SECRET_LINEAGE and not StoryService.is_tutorial_running() \
				and int(PlayerData.card_entry(lineage).get("unlocked_level", 0)) > 0:
			_drawer.close()
			_close_inline_menus()
			_clear_status()
			Audio.play_sfx(AudioCatalog.SFX_BUTTON)
			info_sheet.open_for(monster_id, _current_deck, wrapper.get_child(0))
			return
		_show_error("Cette carte ou ce niveau n'est pas encore débloqué.")
		return
	Audio.play_sfx(AudioCatalog.SFX_BUTTON)
	var card_source := source as CardActionDrawer.Source
	if _drawer.matches(monster_id, card_source):
		_drawer.close()
		return
	_drawer.close()
	level_menu.visible = false
	god_menu.visible = false
	_refresh_god_panel()
	sort_menu.visible = false
	_update_sort_labels()
	var drawer := _drawer.open(monster_id, wrapper, card_source)
	drawer.info_requested.connect(_on_info_requested)
	drawer.primary_requested.connect(_on_primary_requested)
	drawer.upgrade_requested.connect(_open_card_in_laboratory)
	StoryService.register_anchor(GUIDED_DRAWER_ANCHOR, drawer.primary_button)
	StoryService.register_anchor("collection.action.info", drawer.info_button)
	StoryService.notify_event("collection_card_opened", {"monster_id": monster_id, "source": source})


func _on_scroll_value_changed(_value: float) -> void:
	# Une superposition ne doit jamais poursuivre sa carte pendant le scroll.
	# Le prochain appui la rouvrira à la bonne position.
	if not _drawer.adjusting_scroll and not _drawer_must_stay_open():
		_drawer.close()


func _on_scroll_started() -> void:
	if not _drawer_must_stay_open():
		_drawer.close()


## Pendant une étape guidée, le tiroir qui porte le bouton en surbrillance ne
## doit pas se refermer sous le doigt du joueur : la consigne disparaîtrait avec
## lui et l'étape ne pourrait plus être accomplie. Les fermetures programmées
## (UTILISER, changement de deck) n'utilisent pas ce garde.
func _drawer_must_stay_open() -> bool:
	if not is_instance_valid(_drawer.drawer):
		return false
	return StoryService.is_tutorial_beat_active() \
		or StoryService.is_guiding_anchor(GUIDED_DRAWER_ANCHOR)


func _on_info_requested(monster_id: String) -> void:
	var opener := _drawer.card
	_drawer.close()
	info_sheet.open_for(monster_id, _current_deck, opener)


func _open_card_in_laboratory(lineage: String) -> void:
	_last_lineage = lineage
	_close_card_panels()
	Routes.open_laboratory(get_tree(), PlayerInventory.affinity_of(lineage), lineage)


func _on_primary_requested(monster_id: String, source: CardActionDrawer.Source) -> void:
	if source == CardActionDrawer.Source.DECK:
		_commit_operation(DeckRules.try_remove(MonsterLoader, _current_deck, monster_id))
		return
	_request_use(monster_id)


func _request_use(monster_id: String) -> void:
	var operation := _deck_actions.equip(_current_deck, monster_id, PlayerData.player_god_id)
	if operation["success"]:
		if _commit_operation(operation):
			info_sheet.close_sheet()
		return
	match operation["reason"]:
		DeckActions.REASON_NOT_OWNED:
			_show_error("Cette carte ou ce niveau n'est pas encore débloqué.")
		DeckRules.REASON_FULL:
			_drawer.close()
			info_sheet.close_sheet()
			_replacement_monster_id = monster_id
			replacement_panel.open_for(_current_deck, monster_id)
			_register_replacement_anchor(monster_id)
			StoryService.notify_event("replacement_opened", {"monster_id": monster_id})
		DeckRules.REASON_BUDGET:
			_show_error("Budget dépassé : %s/%d points." % [
				UIFormat.cost(operation["cost"]), DeckRules.DECK_BUDGET
			])


func _on_replacement_requested(old_id: String) -> void:
	var incoming_id := _replacement_monster_id
	var operation := _deck_actions.replace(_current_deck, old_id, incoming_id, PlayerData.player_god_id)
	if not operation["success"]:
		if operation["reason"] == DeckRules.REASON_BUDGET:
			replacement_panel.show_budget_error(operation["cost"])
		return
	if _commit_operation(operation):
		replacement_panel.close_panel()
		_replacement_monster_id = ""
		StoryService.notify_event("deck_card_replaced", {
			"old_id": old_id, "new_id": incoming_id,
		})


## Le panneau de remplacement choisit la première carte du deck compatible
## avec le budget. Le scénario n'a pas à connaître son identifiant : il vise
## l'alias stable `collection.replace.first`.
func _register_replacement_anchor(incoming_id: String) -> void:
	var target_id := ""
	for old_id in _current_deck:
		if _deck_actions.replace(_current_deck, str(old_id), incoming_id, PlayerData.player_god_id)["success"]:
			target_id = str(old_id)
			break
	if target_id == "" and not _current_deck.is_empty():
		target_id = str(_current_deck[0])
	if target_id == "":
		return
	var wrapper: Control = replacement_panel.wrapper_for(target_id)
	if wrapper != null:
		StoryService.register_anchor("collection.replace.first", wrapper)


func _commit_operation(operation: Dictionary) -> bool:
	if not operation.get("success", false):
		return false
	var new_deck: Array = operation["deck"]
	if not _deck_actions.commit(new_deck):
		_show_error("Impossible de modifier ce deck : la sauvegarde a échoué.")
		return false
	_current_deck = new_deck.duplicate()
	_prepare_card_art()
	_clear_status()
	_refresh_all()
	return true


func _prepare_card_art() -> void:
	if not get_meta("menu_preview", false):
		CardArtCache.activate_god(PlayerData.player_god_id, _preview_level, _current_deck)


func _show_error(message: String) -> void:
	if replacement_panel.visible:
		replacement_panel.show_error(message)
		return
	if info_sheet.visible:
		info_sheet.show_error(message)
		return
	status_label.text = message
	status_label.add_theme_color_override("font_color", UITheme.COL_ERROR)
	status_label.visible = true


func _clear_status() -> void:
	status_label.text = ""
	status_label.visible = false


func _restore_scroll_deferred(value: int) -> void:
	await get_tree().process_frame
	scroll.scroll_vertical = value
