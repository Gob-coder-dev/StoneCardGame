## Écran Quêtes : trois quotidiennes figées pour la journée et des objectifs à
## paliers cumulatifs. Les compteurs et les récompenses restent dans QuestService.
extends Control

const Sections := preload("res://scripts/ui/presentation/QuestSections.gd")
const Routes := preload("res://scripts/ui/GameRoutes.gd")
const QuestServiceModel := preload("res://scripts/application/quests/QuestService.gd")
const Calendar := preload("res://scripts/domain/quests/QuestCalendar.gd")
const GodIdentityModel := preload("res://scripts/data/GodIdentity.gd")
const TouchButtonScript := preload("res://scripts/ui/input/TouchButton.gd")
const ModeIcons := preload("res://scripts/ui/campaign/CampaignModeIcons.gd")

@onready var background: MenuBackground = $Background
@onready var content: VBoxContainer = $Root/Scroll/Content
@onready var scroll: ScrollContainer = $Root/Scroll
@onready var daily_panel: PanelContainer = $Root/Scroll/Content/DailyPanel
@onready var unique_panel: PanelContainer = $Root/Scroll/Content/UniquePanel
@onready var daily_list: VBoxContainer = $Root/Scroll/Content/DailyPanel/DailyContent/DailyList
@onready var unique_list: VBoxContainer = $Root/Scroll/Content/UniquePanel/UniqueList
@onready var status_label: Label = $Root/Status
@onready var claimed_souls: HFlowContainer = $Root/ClaimedSouls

const SecretBanner := preload("res://scripts/ui/SecretQuestBanner.gd")
const CardRewardReveal := preload("res://scripts/ui/CardRewardReveal.gd")
var _secret_list: VBoxContainer
var _reveal: CardRewardReveal
var _service := QuestServiceModel.new()
var _read_calendar: Callable = Calendar.current
var _displayed_day := -1
var _daily_subtitle: Label
var _unique_subtitle: Label
var _show_finished := false
## Vignettes en attente de leur illustration, par chemin d'asset.
var _card_art: Dictionary = {}


func _ready() -> void:
	background.set_god(GodIdentityModel.player(PlayerData.player_god_id))
	_style_sections()
	_build_headers()
	CardArtCache.texture_ready.connect(_on_card_art_ready)
	_build()
	var tick := Timer.new()
	tick.name = "DayCheck"
	tick.wait_time = 1.0
	tick.autostart = true
	tick.timeout.connect(_check_calendar)
	add_child(tick)


func menu_page_activated() -> void:
	_rebuild_for_date(_read_calendar.call())


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and not get_meta("menu_preview", false):
		if MenuNavigation.cancel_for_back():
			return
		_close()
	elif (what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED) \
			and is_node_ready() \
			and not get_meta("menu_preview", false):
		_check_calendar()


func menu_swipe_allowed() -> bool:
	return not is_instance_valid(_reveal) or not _reveal.visible


func _close() -> void:
	if not menu_swipe_allowed():
		_reveal.dismiss()
		return
	Routes.go(get_tree(), ScreenId.MAIN_MENU)


## ─── Sections ────────────────────────────────────────────────────────────────

## Chaque famille a sa couleur et son cadre : les deux listes ne se confondent
## plus, alors que les cartes gardent exactement le même langage visuel.
func _style_sections() -> void:
	daily_panel.add_theme_stylebox_override("panel",
		_section_style(UITheme.COL_ACCENT))
	unique_panel.add_theme_stylebox_override("panel",
		_section_style(UITheme.COL_NEON))


func _section_style(accent: Color) -> StyleBoxFlat:
	var style := UITheme.panel_style(UITheme.COL_PANEL_BG, accent, 3, 18)
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 20
	style.content_margin_bottom = 20
	return style


## Un seul constructeur pour les deux en-têtes : alignement et typographie
## restent identiques, seule la couleur distingue les familles.
func _build_headers() -> void:
	_secret_list = VBoxContainer.new()
	content.add_child(_secret_list)
	content.move_child(_secret_list, 0)
	var daily := _make_header("QUÊTES QUOTIDIENNES", UITheme.COL_ACCENT)
	var daily_root := daily["root"] as Control
	content.add_child(daily_root)
	content.move_child(daily_root, daily_panel.get_index())
	_daily_subtitle = daily["subtitle"] as Label

	var unique := _make_header("QUÊTES UNIQUES", UITheme.COL_NEON)
	var unique_root := unique["root"] as Control
	content.add_child(unique_root)
	content.move_child(unique_root, unique_panel.get_index())
	_unique_subtitle = unique["subtitle"] as Label


func _make_header(title: String, accent: Color) -> Dictionary:
	var root := VBoxContainer.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_theme_constant_override("separation", 8)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 16)
	root.add_child(row)
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", UITheme.FONT_SUBTITLE)
	label.add_theme_color_override("font_color", accent)
	row.add_child(label)
	var rule := ColorRect.new()
	rule.color = Color(accent, 0.45)
	rule.custom_minimum_size = Vector2(0, 2)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(rule)
	var subtitle := Label.new()
	subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	subtitle.add_theme_font_size_override("font_size", UITheme.FONT_SMALL - 6)
	subtitle.add_theme_color_override("font_color", UITheme.COL_TEXT_DIM)
	root.add_child(subtitle)
	return {"root": root, "subtitle": subtitle}


## ─── Construction ────────────────────────────────────────────────────────────

func _build(date: Dictionary = {}) -> void:
	if date.is_empty():
		date = _read_calendar.call()
	_card_art.clear()
	_clear(_secret_list)
	_secret_list.hide()
	_clear(daily_list)
	_clear(unique_list)
	var view := _service.view(int(date["day_index"]), not get_meta("menu_preview", false))
	if not bool(view.get("ok", false)):
		_displayed_day = -1
		_daily_subtitle.text = ""
		_unique_subtitle.text = ""
		_show_status(str(view.get("reason", "Quêtes indisponibles.")), true)
		return
	_displayed_day = int(view["day_index"])
	_show_status("")
	var daily: Array = view.get("daily", [])
	var unique: Array = view.get("unique", [])
	for entry in daily:
		daily_list.add_child(_quest_card(entry))
	var sections := Sections.group(unique)
	var finished: Array = sections["finished"]
	for entry in sections["secrets"]:
		var banner := SecretBanner.new()
		banner.setup(entry, _claim)
		_secret_list.add_child(banner)
		_secret_list.show()
	for entry in sections["active"]:
		unique_list.add_child(_quest_card(entry))
	if not finished.is_empty():
		_add_archive(finished)
	_unique_subtitle.text = "%d / %d terminées" % [finished.size(), unique.size()]
	_update_countdown(date)


func _add_archive(finished: Array) -> void:
	var button := TouchButtonScript.new() as Button
	button.name = "ToggleFinished"
	button.custom_minimum_size.y = 84
	button.add_theme_font_size_override("font_size", 28)
	button.text = "%s les quêtes terminées (%d)" % [
		"Masquer" if _show_finished else "Afficher", finished.size()]
	button.pressed.connect(_toggle_finished)
	unique_list.add_child(button)
	if _show_finished:
		for entry in finished:
			unique_list.add_child(_quest_card(entry))


func _toggle_finished() -> void:
	_show_finished = not _show_finished
	_rebuild_for_date(_read_calendar.call())


func _check_calendar() -> void:
	var date: Dictionary = _read_calendar.call()
	if int(date["day_index"]) > _displayed_day:
		_rebuild_for_date(date)
	else:
		_update_countdown(date)


func _rebuild_for_date(date: Dictionary) -> void:
	var offset := scroll.scroll_vertical
	_build(date)
	_restore_scroll.call_deferred(offset)


func _update_countdown(date: Dictionary) -> void:
	var days_left := maxi(0, _displayed_day - int(date["day_index"]))
	var seconds := int(date["seconds_to_reset"]) + days_left * Calendar.SECONDS_PER_DAY
	var hours := floori(seconds / 3600.0)
	var minutes := floori(float(seconds % 3600) / 60.0)
	var caption := "Nouvelles quêtes dans %d h %02d" % [hours, minutes]
	if _daily_subtitle.text != caption:
		_daily_subtitle.text = caption


func _quest_card(entry: Dictionary) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UITheme.panel_style(
		UITheme.COL_PANEL_BG,
		UITheme.COL_WARNING if bool(entry["claimable"]) else UITheme.COL_BORDER, 3, 14))
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 18)
	panel.add_child(row)

	var card_content := VBoxContainer.new()
	card_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_content.add_theme_constant_override("separation", 8)
	row.add_child(card_content)
	var title := _label(str(entry["title"]), UITheme.FONT_SUBTITLE - 6,
		SecretBanner.GOLD if entry.get("kind") == "secret" else UITheme.COL_ACCENT_LIGHT)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card_content.add_child(title)
	var description := _label(str(entry["description"]), UITheme.FONT_SMALL - 4,
		UITheme.COL_TEXT_DIM)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card_content.add_child(description)
	if entry.has("families") or entry.has("modes"):
		card_content.add_child(_objectives(entry))
	else:
		card_content.add_child(_gauge(entry))
	var rewards := _reward_row(entry)
	if rewards.get_child_count() > 0:
		card_content.add_child(rewards)
	else:
		rewards.free()

	var action := VBoxContainer.new()
	action.mouse_filter = Control.MOUSE_FILTER_IGNORE
	action.custom_minimum_size = Vector2(240, 0)
	action.add_theme_constant_override("separation", 8)
	row.add_child(action)
	var button := TouchButtonScript.new() as Button
	Audio.set_button_sfx(button, AudioCatalog.SFX_BUTTON_2)
	button.custom_minimum_size = Vector2(240, 92)
	button.add_theme_font_size_override("font_size", 30)
	if bool(entry["claimable"]):
		button.text = "RÉCOLTER"
	elif bool(entry["finished"]):
		button.text = "TERMINÉ"
	else:
		button.text = "EN COURS"
	button.disabled = not bool(entry["claimable"])
	button.mouse_filter = Control.MOUSE_FILTER_IGNORE if button.disabled \
		else Control.MOUSE_FILTER_PASS
	button.pressed.connect(_claim.bind(str(entry["id"]), int(entry["tier_index"])))
	action.add_child(button)
	if int(entry["tiers"]) > 1 and not bool(entry["finished"]):
		action.add_child(_label("Palier %d / %d" % [int(entry["tier_index"]) + 1,
			int(entry["tiers"])], UITheme.FONT_SMALL - 8, UITheme.COL_TEXT_DIM,
			HORIZONTAL_ALIGNMENT_CENTER))
	return panel


func _objectives(entry: Dictionary) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("h_separation", 10)
	row.add_theme_constant_override("v_separation", 8)
	for id in entry.get("modes", {}):
		var won := bool(entry["modes"][id])
		var caption := ModeIcons.label(id)
		row.add_child(_objective(ModeIcons.icon(id), caption, caption, won, won))
	for id in entry.get("families", {}):
		var progress: Dictionary = entry["families"][id]
		var count := int(progress["count"])
		var target := int(progress["target"])
		var caption := "Reçu" if progress["paid"] else "%d/%d" % [count, target]
		row.add_child(_objective(SoulDisplay.icon(id), caption, _god_name(id),
			count >= target or progress["paid"], progress["paid"]))
	return row


func _objective(texture: Texture2D, caption: String, title: String, complete: bool,
		collected: bool) -> PanelContainer:
	var chip := PanelContainer.new()
	chip.mouse_filter = Control.MOUSE_FILTER_PASS
	var color := UITheme.COL_SUCCESS if collected else (
		UITheme.COL_WARNING if complete else UITheme.COL_BORDER)
	var style := _thumb_style(color)
	style.content_margin_left = 9
	style.content_margin_right = 9
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	chip.add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(column)
	var icon := TextureRect.new()
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.texture = texture
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(76, 46)
	icon.modulate.a = 1.0 if complete else 0.48
	column.add_child(icon)
	column.add_child(_label(caption, 22, UITheme.COL_TEXT if complete else UITheme.COL_TEXT_DIM,
		HORIZONTAL_ALIGNMENT_CENTER))
	chip.accessibility_name = title + " · " + ("Validé" if collected else caption)
	chip.tooltip_text = chip.accessibility_name
	return chip


func _gauge(entry: Dictionary) -> HBoxContainer:
	var gauge := HBoxContainer.new()
	gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gauge.add_theme_constant_override("separation", 12)
	var threshold := maxi(1, int(entry["threshold"]))
	var current := mini(maxi(0, int(entry["value"])), threshold)
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 30)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.show_percentage = false
	bar.max_value = threshold
	bar.value = current
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bar_background := StyleBoxFlat.new()
	bar_background.bg_color = Color("#111016")
	bar_background.border_color = UITheme.COL_BORDER
	bar_background.set_border_width_all(2)
	bar_background.set_corner_radius_all(9)
	bar.add_theme_stylebox_override("background", bar_background)
	var fill := StyleBoxFlat.new()
	fill.bg_color = UITheme.COL_SUCCESS if bool(entry["claimable"]) else UITheme.COL_ACCENT
	fill.set_corner_radius_all(7)
	bar.add_theme_stylebox_override("fill", fill)
	gauge.add_child(bar)
	gauge.add_child(_label("%d / %d" % [current, threshold], UITheme.FONT_SMALL - 6,
		UITheme.COL_TEXT))
	return gauge


## Les récompenses tiennent sur une seule ligne compacte : une puce par lot,
## qui passe à la ligne plutôt que d'élargir la carte de quête.
func _reward_row(entry: Dictionary) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("h_separation", 18)
	row.add_theme_constant_override("v_separation", 8)
	var souls: Dictionary = entry.get("souls", {})
	_fill_souls(row, souls)
	for card in entry.get("cards", []):
		if card is Dictionary:
			row.add_child(_card_chip(card))
	return row


func _fill_souls(row: Container, souls: Dictionary, earned: bool = false) -> void:
	var compact := not earned and souls.size() >= 6
	if compact:
		row.add_theme_constant_override("h_separation", 8)
	for family in PlayerInventory.family_ids():
		var value := int(souls.get(family, 0))
		if value > 0:
			var amount := SoulDisplay.amount(family, value, 24 if compact else UITheme.FONT_SMALL - 4,
				"+%s" % UIFormat.integer(value) if earned else "")
			if compact:
				amount.add_theme_constant_override("separation", 5)
			row.add_child(amount)


func _card_chip(card: Dictionary) -> HBoxContainer:
	var card_name := str(card.get("name", ""))
	var rarity := str(card.get("rarity", "common"))
	var maxed := bool(card.get("maxed", false))
	var deferred := bool(card.get("deferred", false))
	var suffix := ""
	if maxed:
		suffix = " · carte maximale"
	elif deferred:
		suffix = " · après %s" % _god_name(str(card.get("god_id", "")))
	var chip := HBoxContainer.new()
	# PASS conserve l'infobulle à la souris tout en laissant le geste remonter
	# au ScrollContainer sur mobile.
	chip.mouse_filter = Control.MOUSE_FILTER_PASS
	chip.add_theme_constant_override("separation", 6)
	chip.tooltip_text = "%s · %s%s" % [card_name, UIFormat.rarity_label(rarity).to_lower(), suffix]
	var frame := PanelContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel",
		_thumb_style(UITheme.rarity_color(rarity)))
	var art := TextureRect.new()
	art.custom_minimum_size = Vector2(44, 44)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if deferred:
		art.modulate = Color(0.7, 0.7, 0.78, 0.85)
	var asset := str(card.get("asset", ""))
	frame.add_child(art)
	chip.add_child(frame)
	if asset != "":
		if not _card_art.has(asset):
			_card_art[asset] = []
		(_card_art[asset] as Array).append(art)
		var loaded := CardArtCache.texture(asset)
		if loaded != null:
			art.texture = loaded
	var text := "Réservée" if bool(card.get("deferred", false)) else "Carte"
	chip.add_child(_label(text, UITheme.FONT_SMALL - 7, UITheme.COL_TEXT_DIM))

	return chip


func _thumb_style(color: Color) -> StyleBoxFlat:
	var style := UITheme.panel_style(UITheme.COL_BG, color, 2, 10)
	style.content_margin_left = 2
	style.content_margin_right = 2
	style.content_margin_top = 2
	style.content_margin_bottom = 2
	style.shadow_size = 0
	return style


func _on_card_art_ready(path: String, texture: Texture2D) -> void:
	for node in _card_art.get(path, []):
		if is_instance_valid(node):
			(node as TextureRect).texture = texture


func _god_name(god_id: String) -> String:
	return str(MonsterLoader.get_god(god_id).get("name", god_id))


func _label(text: String, font_size: int, color: Color,
		alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.horizontal_alignment = alignment
	return label


func _clear(node: Node) -> void:
	# Détacher avant de libérer permet de reconstruire la liste depuis le signal
	# du bouton lui-même sans détruire l'émetteur en pleine notification.
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


## ─── Réclamation ─────────────────────────────────────────────────────────────

func _claim(quest_id: String, tier: int) -> void:
	if not menu_swipe_allowed():
		return
	var date: Dictionary = _read_calendar.call()
	if int(date["day_index"]) > _displayed_day:
		_rebuild_for_date(date)
		return
	var offset := scroll.scroll_vertical
	var result := _service.claim(quest_id, tier)
	if not bool(result.get("ok", false)):
		_build()
		_show_status(str(result.get("reason", "Récompense indisponible.")), true)
		await _restore_scroll(offset)
		return
	_build()
	if not result.has("secret"):
		_show_status(_reward_message(result))
		_fill_souls(claimed_souls, result.get("souls", {}), true)
		claimed_souls.visible = claimed_souls.get_child_count() > 0
	_restore_scroll(0 if result.has("secret") else offset)
	await _reveal_cards(result.get("cards", []))


func _reveal_cards(cards: Array) -> void:
	for card in cards:
		_reveal = CardRewardReveal.new()
		add_child(_reveal)
		_reveal.present(card["id"], card.get("deferred", false), card.get("already_received", false))
		await _reveal.dismissed


func _restore_scroll(offset: int) -> void:
	await get_tree().process_frame
	scroll.scroll_vertical = offset


func _reward_message(result: Dictionary) -> String:
	var parts: Array[String] = []
	for card in result.get("cards", []):
		var card_name := str(card.get("name", "Carte"))
		parts.append("%s (à récupérer après ouverture de la section %s)" % [
			card_name, _god_name(str(card.get("god_id", ""))) ] if card.get("deferred", false) else card_name)
	if not parts.is_empty():
		return "Récompense reçue · %s" % ", ".join(parts)
	return "Récompense déjà versée." if result.get("already_paid", false) else "Récompense reçue"


func _show_status(message: String, is_error: bool = false) -> void:
	SoulDisplay.clear(claimed_souls)
	claimed_souls.hide()
	status_label.text = message
	status_label.visible = message != ""
	status_label.add_theme_color_override("font_color",
		UITheme.COL_ERROR if is_error else UITheme.COL_SUCCESS)
