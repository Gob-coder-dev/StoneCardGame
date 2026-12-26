## Fiche détaillée d'un monstre, indépendante de l'écran de collection.
class_name MonsterInfoSheet
extends Control
signal use_requested(monster_id: String)
signal upgrade_requested(lineage_id: String)
const NumberedSelector := preload("res://scripts/ui/collection/NumberedSelector.gd")
const PowerHelp := preload("res://scripts/ui/PowerHelp.gd")
const PowerHelpPopover := preload("res://scripts/ui/PowerHelpPopover.gd")
const Symbols := preload("res://scripts/ui/MonsterSymbols.gd")
const FocusScope := preload("res://scripts/ui/input/FocusScope.gd")

@onready var title_label: Label = $InfoPanel/InfoContent/Header/Title
@onready var summary_label: Label = $InfoPanel/InfoContent/Scroll/Page/Summary
@onready var description_label: Label = $InfoPanel/InfoContent/Scroll/Page/Description
@onready var power_row: HBoxContainer = $InfoPanel/InfoContent/Scroll/Page/PowerRow
@onready var power_badges: HBoxContainer = $InfoPanel/InfoContent/Scroll/Page/PowerRow/Badges
@onready var power_label: Label = $InfoPanel/InfoContent/Scroll/Page/PowerRow/Power
@onready var stats_label: Label = $InfoPanel/InfoContent/Scroll/Page/Stats
@onready var card_container: MarginContainer = $InfoPanel/InfoContent/Scroll/Page/Card
@onready var close_button: Button = $InfoPanel/InfoContent/Header/CloseButton
@onready var use_button: UpgradePriceButton = $InfoPanel/InfoContent/UseButton
@onready var error_label: Label = $InfoPanel/InfoContent/Error
@onready var _power_help := PowerHelpPopover.new()
@onready var _levels: HBoxContainer = $InfoPanel/InfoContent/Levels
@onready var _panel: PanelContainer = $InfoPanel
@onready var _scroll: ScrollContainer = $InfoPanel/InfoContent/Scroll
@onready var _page: VBoxContainer = $InfoPanel/InfoContent/Scroll/Page

const Gesture := preload("res://scripts/ui/input/TapGesture.gd")
var _backdrop_tap := Gesture.new()
var _selector: NumberedSelector
var _card: MonsterCard
var _lineage := ""
var _shown_variant := ""
var _deck: Array = []
var _god_help: VBoxContainer
var _god_label: Label
var _power_button: Button
var _focus := FocusScope.new()
var _focus_controls: Array[Control] = []
var _combat := false
var _temporary := false
var _read_only := false
var _available := {}
var _appear: Tween


func _ready() -> void:
	close_button.pressed.connect(close_sheet)
	$Backdrop.gui_input.connect(_on_backdrop_input)
	use_button.pressed.connect(_on_primary_pressed)
	_card = MonsterCard.new()
	_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card.set_edge_margin_ratio(UITheme.CARD_PREVIEW_EDGE_MARGIN)
	_card.set_power_badge_scale(UITheme.CARD_PREVIEW_POWER_BADGE_SCALE)
	_card.set_show_cost(true)
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_container.add_child(_card)
	card_container.resized.connect(_fit_card)
	_fit_card.call_deferred()
	_build_god_help()
	add_child(_power_help)
	_power_help.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false


func _build_god_help() -> void:
	_god_help = VBoxContainer.new()
	_god_help.alignment = BoxContainer.ALIGNMENT_CENTER
	_god_help.add_theme_constant_override("separation", 4)
	power_row.add_child(_god_help)
	_god_label = Label.new()
	_god_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_god_label.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	_god_help.add_child(_god_label)
	_power_button = PowerHelpPopover.make_button()
	_power_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_power_button.pressed.connect(_open_power_help)
	_god_help.add_child(_power_button)


## La hauteur participe réellement au VBox et au défilement de la fiche.
func _fit_card() -> void:
	var side := card_container.size.x
	if _temporary:
		side = minf(side, minf(600.0, size.y * 0.32))
		_card.custom_minimum_size.x = side
	if _combat:
		var horizontal_padding := _panel.get_theme_stylebox("panel").get_minimum_size().x
		var scrollbar_width := _scroll.get_v_scroll_bar().get_combined_minimum_size().x
		var available_width := _combat_panel_width() - horizontal_padding - scrollbar_width
		side = maxf(0.0, minf(available_width, minf(620.0, size.y * 0.42)))
		if not is_equal_approx(_card.custom_minimum_size.x, side):
			_card.custom_minimum_size.x = side
	if side > 0 and not is_equal_approx(card_container.custom_minimum_size.y, side):
		card_container.custom_minimum_size.y = side


## Présentation en lecture seule de la forme réellement jouée.
func configure_combat() -> void:
	_combat = true
	_levels.hide()
	use_button.hide()
	_god_help.hide()
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	var panel_style := UITheme.panel_style(UITheme.COL_PANEL_BG, UITheme.COL_BORDER, 3, 22)
	panel_style.set_content_margin_all(26.0)
	_panel.add_theme_stylebox_override("panel", panel_style)
	$Backdrop.color = Color(0.03, 0.02, 0.035, 0.60)
	close_button.accessibility_name = "Fermer la fiche"
	close_button.tooltip_text = "Fermer la fiche"
	_card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_card.set_edge_margin_ratio(MonsterCard.BLADE_MARGIN)
	_card.set_power_badge_art_ratio(0.06)
	_card.set_show_cost(false)
	_page.move_child(card_container, 1)
	_page.move_child(power_row, 2)
	stats_label.hide()
	resized.connect(_fit_combat_panel, CONNECT_DEFERRED)
	_page.minimum_size_changed.connect(_fit_combat_panel, CONNECT_DEFERRED)


func open_in_combat(source: MonsterCard) -> void:
	var monster_id := source.get_monster_id()
	var monster := MonsterLoader.get_monster(monster_id)
	if monster.is_empty():
		return
	_focus.capture(self, source)
	_focus_controls.assign([close_button])
	_shown_variant = monster_id
	title_label.text = str(monster.get("name", monster_id))
	summary_label.text = "%s  •  Niv. %d" % [
		UIFormat.rarity_label(monster.get("rarity", "")), MonsterLoader.monster_level(monster_id)
	]
	_refresh_power_row(monster, MonsterLoader.get_god(str(monster.get("god_id", "neutral"))))
	_card.setup(monster, MonsterCard.OWNER_NONE)
	_card.clear_visual_weakness()
	update_combat_card(source)
	if source.displayed_monster() != null and source.displayed_monster().neutralized and power_row.visible:
		power_row.hide()
		description_label.text = "Pouvoir neutralisé pour cette manche."
		description_label.show()
	visible = true
	_fit_combat_panel()
	_scroll.set_deferred("scroll_vertical", 0)
	close_button.grab_focus()
	if not Accessibility.reduced_motion:
		modulate.a = 0.0
		_appear = create_tween()
		_appear.tween_property(self, "modulate:a", 1.0, 0.16)


func update_combat_card(source: MonsterCard) -> void:
	var current := source.displayed_monster()
	if current == null:
		return
	_card.set_battle_monster(current)
	_card.set_visual_weakness(source.displayed_weakness())


func _combat_panel_width() -> float:
	return minf(860.0, size.x * 0.88)


func _fit_combat_panel() -> void:
	if not visible or size.x <= 0.0 or size.y <= 0.0:
		return
	_fit_card()
	var width := _combat_panel_width()
	var chrome: float = _panel.get_theme_stylebox("panel").get_minimum_size().y \
		+ close_button.get_parent().get_combined_minimum_size().y + 20.0
	var height := minf(size.y * 0.84, chrome + _page.get_combined_minimum_size().y)
	_panel.offset_left = -width * 0.5
	_panel.offset_right = width * 0.5
	_panel.offset_top = -height * 0.5
	_panel.offset_bottom = height * 0.5



## Le catalogue de l'adversaire peut inclure des formes non acquises par le joueur.
func open_temporary(monster_id: String, deck: Array, opener: Control, available: Dictionary,
		read_only: bool, extra_actions: Array) -> void:
	_temporary = true
	_card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_read_only = read_only
	_available = available
	use_button.visible = not read_only
	open_for(monster_id, deck, opener)
	_focus_controls.append_array(extra_actions)
	_fit_card.call_deferred()


func open_for(monster_id: String, deck: Array = [], opener: Control = null) -> void:
	if not MonsterLoader.has_monster(monster_id):
		return
	if MonsterLoader.monster_rarity(monster_id) == "secret" and not PlayerData.owns_monster(monster_id):
		return
	_focus.capture(self, opener)
	_lineage = MonsterLoader.monster_lineage(monster_id)
	_deck = deck.duplicate()
	for button in _levels.get_children():
		_levels.remove_child(button)
		button.queue_free()
	var maximum := MonsterLoader.lineage_max_level(_lineage)
	if _lineage == MonsterLoader.SECRET_LINEAGE:
		maximum = int(PlayerData.card_entry(_lineage).get("unlocked_level", 0))
	if _temporary:
		while maximum > 1 and not _available.has(MonsterLoader.variant_id(_lineage, maximum)):
			maximum -= 1
	_levels.visible = maximum > 1 and not _read_only
	_selector = NumberedSelector.new(_levels, maximum)
	_selector.value_selected.connect(_select_level)
	_selector.show_unlocked_through(maximum if _temporary else int(PlayerData.card_entry(_lineage).get("unlocked_level", 0)))
	_refresh_form(monster_id)
	$InfoPanel/InfoContent/Scroll.scroll_vertical = 0
	visible = true
	_focus_controls.assign([close_button] + _levels.get_children() + [_power_button, use_button])
	close_button.grab_focus()


func _select_level(level: int) -> void:
	var id := MonsterLoader.variant_id(_lineage, level)
	if _temporary and (_read_only or not _available.has(id)):
		return
	if _lineage == MonsterLoader.SECRET_LINEAGE and not PlayerData.owns_monster(id):
		return
	if id != "":
		_refresh_form(id)


func _refresh_form(monster_id: String) -> void:
	_power_help.close(false)
	_shown_variant = monster_id
	var monster := MonsterLoader.get_monster(monster_id)
	var level := MonsterLoader.monster_level(monster_id)
	var owned := _available.has(monster_id) if _temporary else PlayerData.owns_monster(monster_id)
	var unlocked_level := int(PlayerData.card_entry(_lineage).get("unlocked_level", 0))
	var is_next_level := not owned and level == unlocked_level + 1
	_selector.refresh(level)
	if _temporary:
		var equipped := DeckRules.lineage_index(MonsterLoader, _deck, _lineage) >= 0
		_set_action_state("CHANGER DE FORME" if equipped else "AJOUTER AU DECK",
			not owned or _deck.has(monster_id), false)
	elif owned:
		_set_action_state("UTILISER", _deck.has(monster_id), false)
	elif is_next_level:
		_set_action_state("VOIR AU LABO", false, false)
	else:
		_set_action_state("NIVEAU VERROUILLÉ", true, false)
	error_label.visible = false
	title_label.text = monster.get("name", monster_id)
	var god := MonsterLoader.get_god(str(monster.get("god_id", "neutral")))
	var family := "Neutre" if god.is_empty() else str(god.get("family_name", ""))
	summary_label.text = "%s • %s • Niv. %d • %s points" % [
		UIFormat.rarity_label(monster.get("rarity", "")), family, level,
		UIFormat.cost(MonsterLoader.monster_cost(monster_id))
	]
	description_label.text = monster.get("description", "")
	if monster.get("effects", []).has("anti_power"):
		description_label.text += "\n" + str(monster["power_text"])
	_refresh_power_row(monster, god)
	var blades: Dictionary = monster.get("blades", {})
	stats_label.text = "H %d   •   B %d   •   G %d   •   D %d%s" % [
		blades.get("top", 0), blades.get("bottom", 0),
		blades.get("left", 0), blades.get("right", 0), _special_summary(monster)
	]
	_card.setup(monster, MonsterCard.OWNER_NONE)
	if _temporary:
		summary_label.text = "%s   %s   Niv. %d" % [UIFormat.rarity_label(monster.get("rarity", "")), family, level]
		stats_label.text = stats_label.text.replace("•", "")
		power_label.text = power_label.text.replace(" • ", "   ")
	_card.silhouette = not _temporary and not owned
	_card.modulate = Color(0.38, 0.38, 0.43, 0.72) if _temporary and not owned else Color.WHITE


func _set_action_state(title: String, disabled: bool, upgrading: bool,
		price: int = 0) -> void:
	# Le texte natif reste renseigné pour l'accessibilité et les contrôles, mais
	# son rendu est transparent : la composition sur deux lignes vit au-dessus.
	use_button.text = title
	use_button.disabled = disabled
	use_button.theme_type_variation = &"UpgradeButton" if upgrading else &"PrimaryButton"
	var title_color := UITheme.COL_WARNING if upgrading else (
		UITheme.COL_TEXT_DIM if disabled else UITheme.COL_INK)
	use_button.set_content(title, upgrading, price, title_color)


func _on_primary_pressed() -> void:
	if _shown_variant == "":
		return
	if _temporary:
		if not _read_only and _available.has(_shown_variant):
			use_requested.emit(_shown_variant)
		return
	if PlayerData.owns_monster(_shown_variant):
		use_requested.emit(_shown_variant)
		return
	var shown_level := MonsterLoader.monster_level(_shown_variant)
	var unlocked_level := int(PlayerData.card_entry(_lineage).get("unlocked_level", 0))
	if shown_level == unlocked_level + 1:
		upgrade_requested.emit(_lineage)


## Conserve le niveau consulté après la transaction et actualise son état.
func refresh_inventory_state() -> void:
	if _shown_variant == "" or _selector == null:
		return
	_selector.show_unlocked_through(
		int(PlayerData.card_entry(_lineage).get("unlocked_level", 0)))
	_refresh_form(_shown_variant)


func _refresh_power_row(monster: Dictionary, god: Dictionary) -> void:
	var family_color := Color(str(god.get("color", UITheme.COL_TEXT_DIM.to_html())))
	for child in power_badges.get_children():
		power_badges.remove_child(child)
		child.queue_free()
	var titles: Array[String] = []
	var power_text := str(monster.get("power_text", "")).strip_edges()
	for definition in Symbols.badges_for(monster):
		var kind := str(definition["kind"])
		var count := int(definition.get("count", 0))
		if _combat and kind in ["swarm", "swarm_advanced"]:
			power_text = PowerHelp.description(kind)
		titles.append(PowerHelp.title(kind))
		power_badges.add_child(PowerHelp.make_badge(kind, family_color, count, 68.0 if _combat else 96.0))
	power_label.text = "Sans pouvoir de famille." if titles.is_empty() else " • ".join(titles)
	power_label.add_theme_color_override("font_color", family_color.lightened(0.2))
	power_badges.visible = not titles.is_empty()
	_god_label.text = str(god.get("name", ""))
	_god_label.add_theme_color_override("font_color", family_color.lightened(0.2))
	_god_help.visible = not _combat and not PowerHelp.powers(str(god.get("id", ""))).is_empty()
	if _combat:
		power_row.visible = not titles.is_empty()
		description_label.text = power_text
		description_label.visible = not power_text.is_empty()


func _open_power_help() -> void:
	_power_help.open_for_god(MonsterLoader.monster_affinity(_shown_variant), _power_button)


func close_power_help() -> bool:
	return _power_help.close()


func show_error(message: String) -> void:
	error_label.text = message
	error_label.visible = true


func close_sheet() -> void:
	if _appear != null:
		_appear.kill()
		_appear = null
		modulate.a = 1.0
	_power_help.close(false)
	visible = false
	_focus.restore()
	_backdrop_tap.reset()
	_shown_variant = ""
	_deck.clear()


func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and not _power_help.visible:
		if _combat and event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			close_sheet()
			return
		_focus.handle(event, _focus_controls, get_viewport())


func _on_backdrop_input(event: InputEvent) -> void:
	if _backdrop_tap.update(event, $Backdrop) == Gesture.Result.TAP:
		close_sheet()


func _special_summary(monster: Dictionary) -> String:
	var pieces: Array[String] = []
	var random_count := int(monster.get("random_blades", 0))
	if random_count > 0:
		pieces.append(_count_label(random_count, "hasard"))
	var shield_count := 0
	for value in monster.get("shields", {}).values():
		shield_count += int(value)
	if shield_count > 0:
		pieces.append(_count_label(shield_count, "bouclier"))
	var long_count := 0
	for value in monster.get("long_blades", {}).values():
		long_count += int(value)
	if long_count > 0:
		pieces.append(_count_label(long_count, "longue"))
	return "" if pieces.is_empty() else "   •   " + " / ".join(pieces)


## « 1 bouclier », « 2 boucliers ».
static func _count_label(count: int, word: String) -> String:
	return "%d %s%s" % [count, word, "s" if count > 1 else ""]
