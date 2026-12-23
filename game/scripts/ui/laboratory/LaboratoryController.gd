## Navigation des familles, aperçu au-dessus de la grille et achats du laboratoire.
extends Control

const TouchAction := preload("res://scripts/ui/input/TouchButton.gd")
const Config := preload("res://scripts/data/economy/EconomyConfig.gd")
const Identity := preload("res://scripts/data/GodIdentity.gd")
const TankView := preload("res://scripts/ui/laboratory/LaboratoryTank.gd")
const PowerReveal := preload("res://scripts/ui/laboratory/LaboratoryPowerReveal.gd")
const Preferences := preload("res://scripts/ui/laboratory/LaboratoryPreferences.gd")

@onready var scroll: ScrollContainer = $Content/Scroll
@onready var page: VBoxContainer = $Content/Scroll/ReadingMargin/Page
@onready var power: Label = $Content/Header/Power
@onready var families: VBoxContainer = $Content/Families
@onready var bottom_nav: Control = $BottomNav

var scene_changer: Callable
var _economy := EconomyService.new()
var _family := "neutral"
var _lineage := ""
var _filter := 0
var _inventory: PlayerInventory
var _access: ContentAccessState
var _prices: Dictionary
var _busy := false
var _preview: VBoxContainer
var _card_buttons: Dictionary = {}
var _power_reveal: PowerReveal
var _power_tween: Tween
var _reveal_input_shield: Control
var _nav_process_mode: ProcessMode


func _ready() -> void:
	set_process_input(false)
	$Background.room = MenuBackground.Room.PROFILE
	var remembered := Preferences.family()
	if PlayerInventory.family_ids().has(remembered):
		_family = remembered
	menu_page_activated()


func menu_page_activated() -> void:
	_busy = false
	var offset := scroll.scroll_vertical
	if not get_meta("menu_preview", false) and get_tree().has_meta("laboratory_target"):
		var request: Dictionary = get_tree().get_meta("laboratory_target")
		get_tree().remove_meta("laboratory_target")
		var family := str(request.get("family", ""))
		if PlayerInventory.family_ids().has(family):
			_family = family
			_remember_family()
		_lineage = str(request.get("lineage", ""))
		_filter = clampi(int(request.get("filter", 0)), 0, 2)
		offset = maxi(0, int(request.get("offset", 0)))
		_prepare_art()
	_render(offset)
	if not get_meta("menu_preview", false):
		_reveal_pending_power()


func menu_page_deactivated() -> void:
	_cancel_power_reveal()


func _reveal_pending_power() -> void:
	var service := CampaignContext.get_service()
	var previous := service.pending_laboratory_upgrade()
	if previous <= 0 or previous >= _access.lab_tier:
		return
	var tank := _preview.get_node("Tank") as TankView
	_busy = true
	_reveal_input_shield = Control.new()
	_reveal_input_shield.mouse_filter = Control.MOUSE_FILTER_STOP
	_reveal_input_shield.mouse_force_pass_scroll_events = false
	add_child(_reveal_input_shield)
	_reveal_input_shield.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_nav_process_mode = bottom_nav.process_mode
	bottom_nav.process_mode = Node.PROCESS_MODE_DISABLED
	set_process_input(true)
	scroll.set_deferred("scroll_vertical", 0)
	_show_power(previous)
	tank.set_lab_tier(previous)
	var notice := tank.get_node_or_null("Notice") as Label
	if notice != null and _inventory.has_section(_family):
		var id := MonsterLoader.variant_id(_lineage, maxi(1, _inventory.unlocked_level(_lineage)))
		var card := MonsterLoader.get_monster(id)
		if not card.is_empty():
			notice.hide()
			tank.show_card(card, _accent_for(_family), _inventory.unlocked_level(_lineage) == 0)
	_power_reveal = PowerReveal.new()
	var target := _access.lab_tier
	_power_reveal.power_ready.connect(_show_revealed_power.bind(target))
	_power_tween = _power_reveal.play(self, tank, target, _accent_for(_family))
	_power_tween.finished.connect(_finish_power_reveal.bind(service, target))


func _show_power(tier: int) -> void:
	power.text = "Puissance  %d / 3" % clampi(tier - 1, 1, 3)


func _show_revealed_power(tier: int) -> void:
	_show_power(tier)
	power.add_theme_color_override("font_color", _accent_for(_family).lightened(0.62))


func _finish_power_reveal(service: CampaignService, target: int) -> void:
	var error := service.acknowledge_laboratory_upgrade(target)
	if error != OK:
		push_warning("Impossible d’enregistrer la révélation du laboratoire (%s)." % error_string(error))
	_power_tween = null
	_cancel_power_reveal()
	_draw_preview()


func _cancel_power_reveal() -> void:
	if not is_instance_valid(_power_reveal):
		return
	if _power_tween != null:
		_power_tween.kill()
		_power_tween = null
	Audio.restore_scene_music(self)
	_power_reveal.queue_free()
	_power_reveal = null
	_reveal_input_shield.hide()
	_reveal_input_shield.queue_free()
	_reveal_input_shield = null
	bottom_nav.process_mode = _nav_process_mode
	set_process_input(false)
	power.remove_theme_color_override("font_color")
	_busy = false


func menu_swipe_allowed() -> bool:
	return not _busy


func _input(_event: InputEvent) -> void:
	get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and not _busy and not get_meta("menu_preview", false):
		if not MenuNavigation.cancel_for_back() and not StoryService.is_playing() \
				and not StoryService.is_tutorial_running():
			GameRoutes.go_with_override(get_tree(), scene_changer, GameRoutes.MAIN_MENU)


func _render(offset: int = 0) -> void:
	_inventory = PlayerInventory.from_dict(PlayerData.inventory_dict())
	_access = ProgressionAccessService.new().state(bool(get_meta("menu_preview", false)))
	_prices = Config.get_config()
	if MonsterLoader.variant_id(_lineage, 1).is_empty() \
			or PlayerInventory.affinity_of(_lineage) != _family or _is_hidden_quest(_lineage):
		_lineage = _first_lineage()
	_clear(families)
	_clear(page)
	_card_buttons.clear()
	$Background.set_god(Identity.player("" if _family == "neutral" else _family))
	_show_power(_access.lab_tier)
	_draw_families()
	_preview = VBoxContainer.new()
	_preview.add_theme_constant_override("separation", 15)
	page.add_child(_preview)
	page.add_child(_divider())
	_draw_catalogue()
	_prioritize_first_cards()
	_draw_preview()
	scroll.set_deferred("scroll_vertical", offset)


func _draw_families() -> void:
	var ids := PlayerInventory.family_ids()
	for row_ids in [ids.slice(0, 4), ids.slice(4)]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		families.add_child(row)
		if row_ids.size() < 4:
			_add_family_spacer(row)
		for family: String in row_ids:
			row.add_child(_family_tab(family))
		if row_ids.size() < 4:
			_add_family_spacer(row)


static func _add_family_spacer(row: HBoxContainer) -> void:
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.size_flags_stretch_ratio = 0.5
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)


func _family_tab(family: String) -> Button:
	var tab := _button("", 112)
	tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab.accessibility_name = _family_name(family)
	tab.tooltip_text = tab.accessibility_name
	var accent := _accent_for(family)
	var selected := family == _family
	tab.add_theme_stylebox_override("normal", UITheme.panel_style(
		accent.darkened(0.76) if selected else Color("#211f26"),
		accent if selected else Color("#38333e"), 3 if selected else 2, 11))
	tab.add_theme_stylebox_override("hover", UITheme.panel_style(
		accent.darkened(0.70), accent.darkened(0.25), 2, 11))
	var content := HBoxContainer.new()
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation", 9)
	tab.add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var portrait := GodPortrait.new()
	portrait.setup(Identity.player("" if family == "neutral" else family))
	portrait.custom_minimum_size = Vector2(83, 83)
	portrait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	portrait.modulate = Color.WHITE if _inventory.has_section(family) else Color(0.66, 0.65, 0.69)
	content.add_child(portrait)
	var caption := _label(_family_name(family), 26)
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if selected:
		caption.add_theme_color_override("font_color", accent.lightened(0.55))
	content.add_child(caption)
	tab.pressed.connect(_select_section.bind(family))
	return tab

func _draw_preview() -> void:
	_clear(_preview)
	var available := _inventory.has_section(_family)
	var tint := _accent_for(_family)
	var balance := _inventory.balance(_family)
	var identity := HBoxContainer.new()
	identity.name = "Identity"
	var name_label := _label(_family_name(_family), 52)
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.add_theme_color_override("font_color", tint.lightened(0.48))
	identity.add_child(name_label)
	var wallet := PanelContainer.new()
	var wallet_style := UITheme.panel_style(tint.darkened(0.82), tint.darkened(0.27), 2, 12)
	wallet_style.content_margin_left = 15
	wallet_style.content_margin_right = 15
	wallet_style.content_margin_top = 4
	wallet_style.content_margin_bottom = 4
	wallet.add_theme_stylebox_override("panel", wallet_style)
	wallet.add_child(SoulDisplay.amount(_family, balance, 49))
	identity.add_child(wallet)
	_preview.add_child(identity)

	var level := _inventory.unlocked_level(_lineage)
	var current_id := MonsterLoader.variant_id(_lineage, maxi(1, level))
	var current := MonsterLoader.get_monster(current_id)
	var tank := TankView.new()
	tank.set_lab_tier(_access.lab_tier)
	tank.name = "Tank"
	tank.custom_minimum_size = Vector2(0, 489)
	_preview.add_child(tank)
	if not available:
		_show_blocked_tank(tank, "Laboratoire indisponible")
		var section_cost := int(_prices.get("section_price", 0))
		var buy := _primary("Acheter", tint)
		buy.name = "Purchase"
		buy.disabled = balance < section_cost
		SoulDisplay.configure_price(buy, _family, "Acheter", section_cost)
		buy.pressed.connect(_buy_section)
		_preview.add_child(buy)
		if buy.disabled:
			_preview.add_child(_label(EconomyService.missing_souls_message(section_cost - balance), 25))
		return

	if current.is_empty():
		tank.show_card({}, tint)
		return
	var offer := _economy.card_offer(_lineage, _inventory, _access, _prices)
	var target_id := str(offer.get("monster_id", ""))
	var target := MonsterLoader.get_monster(target_id)
	var reason := str(offer.get("reason", ""))
	var required := int(offer.get("required_lab_tier", 0))
	if required > 0:
		_show_blocked_tank(tank, "Laboratoire pas assez puissant\nPuissance %d / 3 requise" % clampi(required - 1, 1, 3))
		reason = ""
	else:
		tank.show_card(current, tint, level == 0)
		CardArtCache.promote_pending(str(current.get("asset", "")))
	if level > 0 and not target.is_empty():
		_draw_comparison(current, target, tint)
	var price := int(offer.get("price", 0))
	if price > 0:
		var verb := "Créer" if level == 0 else "Améliorer"
		var action := _primary(verb, tint)
		action.name = "Action"
		action.disabled = not bool(offer.get("ok", false))
		SoulDisplay.configure_price(action, _family, verb, price)
		action.pressed.connect(_improve.bind(level))
		_preview.add_child(action)
	if reason != "" and not _has_max_level(_lineage, level):
		var message := _label(reason, 25)
		message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_preview.add_child(message)


func _show_blocked_tank(tank: TankView, message: String) -> void:
	tank.show_card({}, Color("#757580"))
	var plaque := _label(message, 36)
	plaque.name = "Notice"
	plaque.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plaque.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	plaque.add_theme_stylebox_override("normal", UITheme.panel_style(
		Color("#181820"), Color("#5f5966"), 2, 13))
	tank.add_child(plaque)
	plaque.anchor_left = 0.13
	plaque.anchor_right = 0.87
	plaque.anchor_top = 0.5
	plaque.anchor_bottom = 0.5
	plaque.offset_top = -53
	plaque.offset_bottom = 53


func _draw_comparison(before: Dictionary, after: Dictionary, tint: Color) -> void:
	var row := HBoxContainer.new()
	row.name = "Comparison"
	row.add_theme_constant_override("separation", 10)
	_preview.add_child(row)
	for after_form in [false, true]:
		var form := after if after_form else before
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.add_theme_stylebox_override("panel", UITheme.panel_style(
			Color("#191925"), tint.darkened(0.34) if after_form else Color("#34313c"), 2, 12))
		row.add_child(panel)
		var column := VBoxContainer.new()
		column.alignment = BoxContainer.ALIGNMENT_CENTER
		panel.add_child(column)
		var label := _label("%s  ·  Niv. %d" % ["Après" if after_form else "Avant", int(form.get("level", 1))], 25)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if after_form:
			label.add_theme_color_override("font_color", tint.lightened(0.52))
		column.add_child(label)
		var view := MonsterCard.new()
		view.set_show_cost(false)
		view.mouse_filter = Control.MOUSE_FILTER_IGNORE
		view.custom_minimum_size = Vector2(330, 330)
		view.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		view.setup(form, MonsterCard.OWNER_NONE)
		view.silhouette = after_form
		column.add_child(view)


func _draw_catalogue() -> void:
	var available := _inventory.has_section(_family)
	var filters := HBoxContainer.new()
	filters.name = "Filters"
	page.add_child(filters)
	filters.add_theme_constant_override("separation", 8)
	for index in range(3):
		var filter := _button(["Toutes", "À créer", "Possédées"][index], 69)
		filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		filter.disabled = not available or index == _filter
		filter.pressed.connect(_select_filter.bind(index))
		filters.add_child(filter)
	var grid := GridContainer.new()
	grid.name = "Cards"
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	page.add_child(grid)

	var maxed: Array[String] = []
	for definition in MonsterLoader.get_all_monsters():
		var id := str(definition["id"])
		if MonsterLoader.monster_level(id) != 1 or MonsterLoader.monster_affinity(id) != _family:
			continue
		var lineage := MonsterLoader.monster_lineage(id)
		var level := _inventory.unlocked_level(lineage)
		if _is_hidden_quest(lineage) or (_filter == 1 and level > 0) or (_filter == 2 and level == 0):
			continue
		if _has_max_level(lineage, level):
			maxed.append(lineage)
		else:
			grid.add_child(_card_tile(lineage, level, available, false))
	for lineage in maxed:
		grid.add_child(_card_tile(lineage, _inventory.unlocked_level(lineage), available, true))
	if grid.get_child_count() == 0:
		page.add_child(_label("Aucune carte dans ce filtre.", 26))


func _card_tile(lineage: String, level: int, available: bool, maxed: bool) -> Button:
	var definition := MonsterLoader.get_monster(MonsterLoader.variant_id(lineage, maxi(1, level)))
	var tile := _button("", 278)
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.disabled = not available
	tile.modulate = Color.WHITE if available else Color(0.49, 0.48, 0.53)
	tile.tooltip_text = str(definition.get("name", ""))
	tile.accessibility_name = tile.tooltip_text
	var card := MonsterCard.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.set_show_cost(false)
	card.setup(definition, MonsterCard.OWNER_NONE)
	card.silhouette = level == 0
	tile.add_child(card)
	card.set_anchors_preset(Control.PRESET_CENTER_TOP)
	card.offset_left = -117
	card.offset_right = 117
	card.offset_top = 10
	card.offset_bottom = 244
	if level > 0:
		var metadata := _label("Max" if maxed else "Niv. %d" % level, 24)
		metadata.name = "Level"
		metadata.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if maxed:
			metadata.add_theme_color_override("font_color", _accent_for(_family))
		elif available and _economy.card_offer(lineage, _inventory, _access, _prices).get("ok", false):
			metadata.text += "  ↑ Évolution"
			tile.tooltip_text += " — Évolution disponible"
			tile.accessibility_name = tile.tooltip_text
		tile.add_child(metadata)
		metadata.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		metadata.offset_top = -32
	_card_buttons[lineage] = tile
	tile.pressed.connect(_select_card.bind(lineage))
	_style_tile(tile, lineage == _lineage)
	return tile


func _is_hidden_quest(lineage: String) -> bool:
	return _inventory.unlocked_level(lineage) == 0 and QuestConfig.is_exclusive_lineage(lineage)


static func _has_max_level(lineage: String, level: int) -> bool:
	return level > 0 and level >= MonsterLoader.lineage_max_level(lineage)

func _prioritize_first_cards() -> void:
	var visible_lineages := _card_buttons.keys().slice(0, 6)
	visible_lineages.reverse()
	for lineage in visible_lineages:
		var level := maxi(1, _inventory.unlocked_level(str(lineage)))
		var id := MonsterLoader.variant_id(str(lineage), level)
		CardArtCache.promote_pending(str(MonsterLoader.get_monster(id).get("asset", "")))


func _select_section(family: String) -> void:
	if _busy or family == _family:
		return
	_family = family
	_lineage = ""
	_filter = 0
	_remember_family()
	_prepare_art()
	_render()


func _remember_family() -> void:
	if get_meta("menu_preview", false):
		return
	Preferences.set_family(_family)


func _prepare_art() -> void:
	if not get_meta("menu_preview", false):
		CardArtCache.activate_god("" if _family == "neutral" else _family)


func _select_filter(filter: int) -> void:
	if _busy:
		return
	_filter = filter
	_render(scroll.scroll_vertical)


func _select_card(lineage: String) -> void:
	if _busy or not _inventory.has_section(_family) or not _card_buttons.has(lineage):
		return
	var old := _card_buttons.get(_lineage) as Button
	if old != null:
		_style_tile(old, false)
	_lineage = lineage
	var tile := _card_buttons.get(_lineage) as Button
	if tile != null:
		_style_tile(tile, true)
	_draw_preview()
	scroll.set_deferred("scroll_vertical", 0)


func _buy_section() -> void:
	if _busy:
		return
	var result := _economy.open_section(_family)
	if bool(result.get("ok", false)):
		_render()
	else:
		_preview.add_child(_label(str(result.get("reason", "Achat indisponible.")), 25))


func _improve(level: int) -> void:
	if _busy:
		return
	_busy = true
	var tree := get_tree()
	tree.set_meta("laboratory_incubation", {
		"lineage": _lineage,
		"level": level,
		"catalogue": {"family": _family, "lineage": _lineage, "filter": _filter, "offset": scroll.scroll_vertical},
	})
	if GameRoutes.go_with_override(tree, scene_changer, GameRoutes.LABORATORY_INCUBATION) != OK:
		tree.remove_meta("laboratory_incubation")
		_busy = false
		_render()


func _style_tile(button: Button, selected: bool) -> void:
	var tint := _accent_for(_family)
	button.add_theme_stylebox_override("normal", UITheme.panel_style(
		Color("#262534") if selected else Color("#1b1b25"),
		tint if selected else tint.darkened(0.73), 2, 12))
	button.add_theme_stylebox_override("hover", UITheme.panel_style(
		Color("#29293a"), tint.darkened(0.30), 2, 12))


func _first_lineage() -> String:
	for definition in MonsterLoader.get_all_monsters():
		var id := str(definition["id"])
		if MonsterLoader.monster_level(id) != 1 or MonsterLoader.monster_affinity(id) != _family:
			continue
		var lineage := MonsterLoader.monster_lineage(id)
		if not _is_hidden_quest(lineage):
			return lineage
	return ""


static func _accent_for(family: String) -> Color:
	return Color(str(MonsterLoader.get_god(family).get("color", "#a99bc7")))


static func _family_name(family: String) -> String:
	return "Neutres" if family == "neutral" else str(MonsterLoader.get_god(family).get("name", family))


static func _clear(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


static func _button(text: String, height: int) -> Button:
	var button := TouchAction.new() as Button
	button.text = text
	button.custom_minimum_size.y = height
	button.clip_text = true
	button.add_theme_font_size_override("font_size", 25)
	return button


static func _divider() -> MarginContainer:
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	var divider := ColorRect.new()
	divider.color = Color("#514758")
	divider.custom_minimum_size.y = 2
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(divider)
	return margin


static func _primary(text: String, tint: Color) -> Button:
	var button := _button(text, 89)
	button.custom_minimum_size.x = 422
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", 28)
	button.theme_type_variation = &"PrimaryButton"
	button.add_theme_stylebox_override("normal", UITheme.panel_style(
		tint.darkened(0.62), tint.lightened(0.25), 2, 12))
	button.add_theme_stylebox_override("hover", UITheme.panel_style(
		tint.darkened(0.48), tint.lightened(0.36), 2, 12))
	button.add_theme_color_override("font_color", Color("#f0eee7"))
	button.add_theme_color_override("font_hover_color", Color("#f0eee7"))
	button.add_theme_color_override("font_focus_color", Color("#f0eee7"))
	return button


static func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
