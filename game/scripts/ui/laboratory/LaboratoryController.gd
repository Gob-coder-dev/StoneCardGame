## Navigation des familles, aperçu au-dessus de la grille et achats du laboratoire.
extends Control

const TouchAction := preload("res://scripts/ui/input/TouchButton.gd")
const Config := preload("res://scripts/data/economy/EconomyConfig.gd")
const Identity := preload("res://scripts/data/GodIdentity.gd")
const TankView := preload("res://scripts/ui/laboratory/LaboratoryTank.gd")
const Preferences := preload("res://scripts/ui/laboratory/LaboratoryPreferences.gd")

@onready var scroll: ScrollContainer = $Content/Scroll
@onready var page: VBoxContainer = $Content/Scroll/Page
@onready var power: Label = $Content/Header/Power
@onready var families: HBoxContainer = $Content/Families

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


func _ready() -> void:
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
		_filter = clampi(int(request.get("filter", 0)), 0, 3)
		offset = maxi(0, int(request.get("offset", 0)))
		_prepare_art()
	_render(offset)


func menu_swipe_allowed() -> bool:
	return not _busy


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and not get_meta("menu_preview", false):
		MenuNavigation.cancel_for_back()


func _render(offset: int = 0) -> void:
	_inventory = PlayerInventory.from_dict(PlayerData.inventory_dict())
	_access = ProgressionAccessService.new().state(bool(get_meta("menu_preview", false)))
	_prices = Config.get_config()
	if PlayerInventory.affinity_of(_lineage) != _family:
		_lineage = _first_lineage()
	_clear(families)
	_clear(page)
	_card_buttons.clear()
	$Background.set_god(Identity.player("" if _family == "neutral" else _family))
	power.text = "Puissance  %d / 3" % clampi(_access.lab_tier - 1, 1, 3)
	_draw_families()
	_preview = VBoxContainer.new()
	_preview.add_theme_constant_override("separation", 13)
	page.add_child(_preview)
	_draw_catalogue()
	_prioritize_first_cards()
	_draw_preview()
	scroll.set_deferred("scroll_vertical", offset)


func _draw_families() -> void:
	for family in PlayerInventory.family_ids():
		var tab := _button("", 114)
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.tooltip_text = _family_name(family)
		var accent := _accent_for(family)
		var selected := family == _family
		tab.add_theme_stylebox_override("normal", UITheme.panel_style(
			accent.darkened(0.82) if selected else Color("#211f26"),
			accent if selected else Color("#38333e"), 2, 10))
		tab.add_theme_stylebox_override("hover", UITheme.panel_style(
			accent.darkened(0.77), accent.darkened(0.25), 2, 10))
		var portrait := GodPortrait.new()
		portrait.setup(Identity.player("" if family == "neutral" else family))
		portrait.modulate = Color.WHITE if _inventory.has_section(family) else Color(0.63, 0.63, 0.65)
		tab.add_child(portrait)
		portrait.set_anchors_preset(Control.PRESET_CENTER_TOP)
		portrait.offset_left = -37
		portrait.offset_right = 37
		portrait.offset_top = 7
		portrait.offset_bottom = 81
		var caption := _label(_family_name(family), 19)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tab.add_child(caption)
		caption.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		caption.offset_top = -27
		tab.pressed.connect(_select_section.bind(family))
		families.add_child(tab)


func _draw_preview() -> void:
	_clear(_preview)
	var available := _inventory.has_section(_family)
	var tint := _accent_for(_family)
	var balance := _inventory.balance(_family)
	var identity := HBoxContainer.new()
	var name_label := _label(_family_name(_family), 39)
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
	wallet.add_child(SoulDisplay.amount(_family, balance, 37))
	identity.add_child(wallet)
	_preview.add_child(identity)

	var level := _inventory.unlocked_level(_lineage)
	var current_id := MonsterLoader.variant_id(_lineage, maxi(1, level))
	var current := MonsterLoader.get_monster(current_id)
	var tank := TankView.new()
	tank.custom_minimum_size = Vector2(0, 489)
	_preview.add_child(tank)
	tank.show_card(current if available else {}, tint if available else Color("#757580"))
	if available:
		CardArtCache.promote_pending(str(current.get("asset", "")))

	if not available:
		var plaque := _label("Laboratoire indisponible", 40)
		plaque.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		plaque.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		plaque.add_theme_stylebox_override("normal", UITheme.panel_style(
			Color("#181820"), Color("#5f5966"), 2, 13))
		tank.add_child(plaque)
		plaque.anchor_left = 0.18
		plaque.anchor_right = 0.82
		plaque.anchor_top = 0.5
		plaque.anchor_bottom = 0.5
		plaque.offset_top = -45
		plaque.offset_bottom = 45
		var section_cost := int(_prices.get("section_price", 0))
		var buy := _primary("Acheter", tint)
		buy.disabled = balance < section_cost
		SoulDisplay.configure_price(buy, _family, "Acheter", section_cost)
		buy.pressed.connect(_buy_section)
		_preview.add_child(buy)
		if buy.disabled:
			_preview.add_child(_label("Il manque %s âmes." % UIFormat.integer(section_cost - balance), 25))
		return

	var offer := _economy.card_offer(_lineage, _inventory, _access, _prices)
	var target_id := str(offer.get("monster_id", ""))
	var target := MonsterLoader.get_monster(target_id)
	if level > 0 and not target.is_empty():
		_draw_comparison(current, target, tint)
	var reason := str(offer.get("reason", ""))
	var quest := "" if level > 0 else QuestConfig.exclusive_quest(_lineage)
	if quest != "":
		reason = "À obtenir en quête · %s" % quest
	if reason.begins_with("Labo de puissance"):
		var required := maxi(int(offer.get("tier", 1)),
			3 if offer.get("rarity") == "epic" else 4 if offer.get("rarity") == "legendary" else 1)
		reason = "Puissance %d / 3 requise" % clampi(required - 1, 1, 3)
	var price := int(offer.get("price", 0))
	if price > 0 and quest == "":
		var verb := "Créer" if level == 0 else "Améliorer"
		var action := _primary(verb, tint)
		action.disabled = not bool(offer.get("ok", false))
		SoulDisplay.configure_price(action, _family, verb, price)
		action.pressed.connect(_improve.bind(level))
		_preview.add_child(action)
	if reason != "":
		_preview.add_child(_label(reason, 25))


func _draw_comparison(before: Dictionary, after: Dictionary, tint: Color) -> void:
	var row := HBoxContainer.new()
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
		column.add_child(view)


func _draw_catalogue() -> void:
	var available := _inventory.has_section(_family)
	var filters := HBoxContainer.new()
	page.add_child(filters)
	filters.add_theme_constant_override("separation", 8)
	for index in range(4):
		var filter := _button(["Toutes", "À créer", "Possédées", "Quêtes"][index], 69)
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
	for definition in MonsterLoader.get_all_monsters():
		var id := str(definition["id"])
		if MonsterLoader.monster_level(id) != 1 or MonsterLoader.monster_affinity(id) != _family:
			continue
		var lineage := MonsterLoader.monster_lineage(id)
		var level := _inventory.unlocked_level(lineage)
		var exclusive := QuestConfig.is_exclusive_lineage(lineage)
		if (_filter == 1 and (level > 0 or exclusive)) or (_filter == 2 and level == 0) \
				or (_filter == 3 and not exclusive):
			continue
		var tile := _button("", 278)
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tile.disabled = not available
		tile.modulate = Color.WHITE if available else Color(0.49, 0.48, 0.53)
		tile.tooltip_text = str(definition.get("name", ""))
		var card := MonsterCard.new()
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.set_show_cost(false)
		card.setup(MonsterLoader.get_monster(MonsterLoader.variant_id(lineage, maxi(1, level))),
			MonsterCard.OWNER_NONE)
		tile.add_child(card)
		card.set_anchors_preset(Control.PRESET_CENTER_TOP)
		card.offset_left = -117
		card.offset_right = 117
		card.offset_top = 10
		card.offset_bottom = 244
		var metadata := _label("Quête" if level == 0 and exclusive else ("Niv. %d" % level if level > 0 else ""), 22)
		metadata.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tile.add_child(metadata)
		metadata.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		metadata.offset_top = -28
		_card_buttons[lineage] = tile
		tile.pressed.connect(_select_card.bind(lineage))
		_style_tile(tile, lineage == _lineage)
		grid.add_child(tile)
	if grid.get_child_count() == 0:
		page.add_child(_label("Aucune carte dans ce filtre.", 26))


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
	_filter = filter
	_render(scroll.scroll_vertical)


func _select_card(lineage: String) -> void:
	if _busy or not _inventory.has_section(_family) or PlayerInventory.affinity_of(lineage) != _family:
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
	var lineage := _lineage
	var result := _economy.improve_card(lineage, level)
	if not bool(result.get("ok", false)):
		_busy = false
		_render(scroll.scroll_vertical)
		_preview.add_child(_label(str(result.get("reason", "Action indisponible.")), 25))
		return
	var tree := get_tree()
	tree.set_meta("laboratory_incubation", {
		"previous": MonsterLoader.variant_id(lineage, level),
		"target": str(result["monster_id"]),
		"catalogue": {"family": _family, "lineage": lineage, "filter": _filter, "offset": scroll.scroll_vertical},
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
		if MonsterLoader.monster_level(id) == 1 and MonsterLoader.monster_affinity(id) == _family:
			return MonsterLoader.monster_lineage(id)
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


static func _primary(text: String, tint: Color) -> Button:
	var button := _button(text, 89)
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
