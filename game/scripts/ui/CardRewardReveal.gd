## Révélation après enregistrement de la récompense. Aucun changement de profil ici.
extends Control

signal dismissed

const INTENSITY := {"common": 0.32, "rare": 0.50, "epic": 0.68, "legendary": 0.85, "secret": 1.0}

const Banner := preload("res://scripts/ui/SecretQuestBanner.gd")
const Focus := preload("res://scripts/ui/input/FocusScope.gd")
var _focus := Focus.new()
var _close: Button
var _clock := 0.0
var _revealed := false
var _stage: Control
var _tint := Color.WHITE
var _intensity := 1.0
var _burst := 0.0


func present(id: String, deferred := false, already_received := false) -> void:
	var data := MonsterLoader.get_monster(id)
	var rarity_id := str(data["rarity"])
	var secret := rarity_id == "secret"
	var evolution := id == MonsterLoader.variant_id(MonsterLoader.SECRET_LINEAGE, 2)
	_tint = UITheme.rarity_color(rarity_id)
	_intensity = float(INTENSITY.get(rarity_id, 0.32))
	name = "CardRewardReveal"
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	z_index = 100
	mouse_filter = MOUSE_FILTER_STOP
	mouse_force_pass_scroll_events = false
	_focus.capture(self)
	var center := CenterContainer.new()
	center.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(center)
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var column := VBoxContainer.new()
	column.mouse_filter = MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 38)
	column.custom_minimum_size.x = 900
	center.add_child(column)
	# En mouvement réduit, le premier dessin peut précéder le placement final.
	center.sort_children.connect(queue_redraw)
	column.sort_children.connect(queue_redraw)
	var heading_text := "CARTE DE QUÊTE" if already_received else "NOUVELLE CARTE"
	var heading := Banner.label("QUÊTE SECRÈTE" if secret else heading_text, 44, Banner.GOLD)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(heading)
	_stage = Control.new()
	_stage.size_flags_horizontal = SIZE_SHRINK_CENTER
	_stage.custom_minimum_size = Vector2(620, 620)
	column.add_child(_stage)
	var card := MonsterCard.new()
	card.mouse_filter = MOUSE_FILTER_IGNORE
	card.set_show_cost(true)
	_stage.add_child(card)
	card.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	# Charger l'illustration pendant que le dos de la carte est encore visible.
	if not evolution:
		card.setup(data)
	var back := Banner.mystery()
	_stage.add_child(back)
	back.size = Vector2(410, 550)
	back.position = Vector2(105, 35)
	back.get_child(0).add_theme_font_size_override("font_size", 196)
	back.visible = not evolution
	card.visible = evolution
	if evolution:
		card.setup(MonsterLoader.get_monster(MonsterLoader.variant_id(MonsterLoader.SECRET_LINEAGE, 1)))
	var details := VBoxContainer.new()
	details.add_theme_constant_override("separation", 15)
	details.modulate.a = 0
	column.add_child(details)
	var title := Banner.label(data["name"], 62, Banner.IVORY)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.add_child(title)
	var rarity := Banner.label("%s   •   N%d" % [UIFormat.rarity_label(rarity_id).to_upper(),
		int(data["level"])], 36, _tint)
	rarity.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	details.add_child(rarity)
	var text := str(data["description"])
	if evolution:
		text = "Anti-pouvoir\n" + str(data["power_text"])
	var description := Banner.label(text, 32, UITheme.COL_TEXT)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	details.add_child(description)
	var vault := Banner.label("Placé dans le coffre", 34, Banner.GOLD)
	vault.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vault.visible = deferred
	vault.modulate.a = 0.0
	details.add_child(vault)
	_close = Banner.action("CONTINUER")
	_close.size_flags_horizontal = SIZE_SHRINK_CENTER
	_close.custom_minimum_size = Vector2(460, 110)
	_close.disabled = true
	_close.pressed.connect(dismiss)
	column.add_child(_close)
	_close.modulate.a = 0
	_animate(back, card, details, vault, data, evolution)


func _animate(back: Control, card: MonsterCard, details: Control, vault: Label,
		data: Dictionary, evolution: bool) -> void:
	set_process(not Accessibility.reduced_motion)
	_stage.pivot_offset = _stage.custom_minimum_size * 0.5
	if Accessibility.reduced_motion:
		_show_card(back, card, data, evolution)
		details.modulate.a = 1.0
		vault.modulate.a = 1.0
		_enable_continue()
		return
	var tween := create_tween()
	if evolution:
		for i in 8:
			tween.tween_property(_stage, "rotation", (0.012 + i * 0.006) * (-1 if i % 2 else 1), 0.07)
		tween.tween_property(_stage, "rotation", 0.0, 0.06)
	else:
		tween.tween_interval(0.52)
	tween.tween_property(_stage, "scale:x", 0.01, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(_show_card.bind(back, card, data, evolution))
	tween.tween_property(_stage, "scale:x", 1.0, 0.38).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(details, "modulate:a", 1.0, 0.22)
	if vault.visible:
		tween.tween_property(vault, "modulate:a", 1.0, 0.22)
	tween.tween_callback(_enable_continue)


func _show_card(back: Control, card: MonsterCard, data: Dictionary, evolution: bool) -> void:
	back.hide()
	if evolution:
		card.setup(data)
	card.show()
	_revealed = true
	_burst = 0.0 if Accessibility.reduced_motion else 1.0
	queue_redraw()
	Audio.play_sfx(AudioCatalog.SFX_MEDAL)


func _enable_continue() -> void:
	_close.modulate.a = 1.0
	_close.disabled = false
	_close.grab_focus()


func dismiss() -> void:
	if not visible or _close.disabled:
		return
	_focus.restore()
	hide()
	queue_free()
	dismissed.emit()


func _input(event: InputEvent) -> void:
	if visible:
		_focus.handle(event, [_close], get_viewport())


func _process(delta: float) -> void:
	_clock += delta
	_burst = maxf(0.0, _burst - delta * 1.8)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#100d18"))
	var origin := _stage.get_global_transform() * (_stage.size * 0.5) - global_position
	var tint := _tint if _revealed else Banner.GOLD
	var strength := _intensity if _revealed else 0.5
	var glow := strength * (1.0 + _burst)
	for i in 20:
		draw_circle(origin, 260 + 19 * i, Color(tint, 0.031 * glow))
	if _burst > 0.0:
		draw_arc(origin, 300.0 + (1.0 - _burst) * 370.0, 0, TAU, 96,
			Color(tint, _burst * strength), 4.0 + 8.0 * _burst, true)
	var rays := 12 + roundi(16 * strength)
	for i in rays:
		var angle := TAU * i / rays + _clock * 0.07
		draw_colored_polygon(PackedVector2Array([origin, origin + Vector2.from_angle(angle) * 950,
			origin + Vector2.from_angle(angle + 0.09) * 950]), Color(tint, 0.047 * glow))
		var position_on_ray := origin + Vector2.from_angle(angle) * (360 + 13 * (i % 14))
		if absf(position_on_ray.y - origin.y) < 365:
			Banner.spark(self, position_on_ray, (6 + sin(_clock * 2.6 + i) * 5) * (0.55 + 0.45 * glow))
