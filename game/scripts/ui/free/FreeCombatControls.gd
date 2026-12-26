## Composants communs des deux écrans mobiles de combat libre.
extends Control

const Choices := preload("res://scripts/ui/presentation/GodChoices.gd")

const Touch := preload("res://scripts/ui/input/TouchButton.gd")
const GOLD := Color("#ffc474")
const DIM := Color("#c8bcd1")
const INK := Color("#171220f5")

@onready var body: VBoxContainer = $Content/Scroll/Body
@onready var scroll: ScrollContainer = $Content/Scroll
@onready var actions: VBoxContainer = $Content/Actions
@onready var message: Label = $Content/Message
@onready var title: Label = $Content/Header/Title

@onready var pinned: VBoxContainer = $Content/Pinned
@onready var clear_dialog: ConfirmPopup = preload("res://scenes/ui/ConfirmPopup.tscn").instantiate()
var _pending_action: Callable

func _setup_confirmation() -> void:
	add_child(clear_dialog)
	clear_dialog.confirmed.connect(_apply_confirmation)
	clear_dialog.cancelled.connect(func(): _pending_action = Callable())

func _ask_confirmation(prompt: String, verb: String, action: Callable) -> void:
	_pending_action = action
	clear_dialog.open(prompt, verb, null, "ANNULER")

func _apply_confirmation() -> void:
	var action := _pending_action
	_pending_action = Callable()
	if action.is_valid():
		action.call()

func _page(heading: String, hint := "") -> void:
	clear_box(pinned)
	pinned.hide()
	clear_box(body)
	clear_box(actions)
	title.text = heading
	scroll.scroll_vertical = 0
	message.visible = hint != ""
	message.text = hint
	message.add_theme_color_override("font_color", DIM)

func _error(value: String) -> void:
	message.visible = true
	message.text = value
	message.add_theme_color_override("font_color", Color("#ff9385"))

func clear_box(parent: Control) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func row(parent: Control, gap := 14) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", gap)
	parent.add_child(box)
	return box

func column(parent: Control, gap := 12) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", gap)
	parent.add_child(box)
	return box

func grid(parent: Control, count: int) -> GridContainer:
	var box := GridContainer.new()
	box.columns = count
	box.add_theme_constant_override("h_separation", 12)
	box.add_theme_constant_override("v_separation", 12)
	parent.add_child(box)
	return box

func section(parent: Control) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.panel_style(INK, Color("#574565"), 2, 20))
	parent.add_child(panel)
	return column(panel, 16)

func label(parent: Control, caption: String, font := 32, color := DIM) -> Label:
	var item := Label.new()
	item.text = caption
	item.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	item.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	item.add_theme_font_size_override("font_size", font)
	item.add_theme_color_override("font_color", color)
	parent.add_child(item)
	return item

func button(parent: Control, caption: String, action: Callable, selected := false,
		font := 32, height := 94) -> Button:
	var b := Touch.new()
	b.text = caption
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = height
	b.add_theme_font_size_override("font_size", font)
	b.add_theme_color_override("font_color", GOLD if selected else Color("#f4eef9"))
	for state in ["normal", "hover", "pressed", "disabled"]:
		var fill := Color("#542f16") if selected else Color("#231c30")
		if state in ["hover", "pressed"]:
			fill = fill.lightened(0.13)
		var style := UITheme.panel_style(fill, GOLD if selected else Color("#625472"), 2, 14)
		style.set_content_margin_all(6)
		b.add_theme_stylebox_override(state, style)
	if action.is_valid():
		b.pressed.connect(action)
	parent.add_child(b)
	return b

func primary(parent: Control, caption: String, action: Callable) -> Button:
	var b := Touch.new()
	b.text = caption
	b.theme_type_variation = &"PrimaryButton"
	b.add_theme_font_size_override("font_size", 42)
	b.custom_minimum_size.y = 126
	b.pressed.connect(action)
	parent.add_child(b)
	Audio.set_button_sfx(b, AudioCatalog.SFX_BUTTON_2)
	return b

func portrait(parent: Control, god: Dictionary, height: int) -> void:
	var holder := Control.new()
	holder.custom_minimum_size.y = height
	parent.add_child(holder)
	var face := GodPortrait.new()
	holder.add_child(face)
	face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	face.setup(god)
	if god.id == "*":
		var question := label(holder, "?", 108, GOLD)
		question.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func god_card(parent: Control, god: Dictionary, height: int, action: Callable, selected := false) -> Button:
	var ink := Color.from_string(str(god.get("color", "")), GOLD).lightened(0.18)
	var b := button(parent, "", action, selected, 32, height)
	b.disabled = not action.is_valid()
	b.accessibility_name = str(god.name)
	b.custom_minimum_size.x = 0
	for state in ["normal", "hover", "pressed", "disabled"]:
		var active: bool = selected or state in ["hover", "pressed"]
		var bg := INK.lerp(ink, 0.26 if state == "pressed" else 0.09)
		var style := UITheme.panel_style(bg, GOLD if selected else ink, 5 if active else 3, 18)
		style.set_content_margin_all(0)
		if active:
			style.shadow_color = Color(ink, 0.45)
			style.shadow_size = 8
			style.shadow_offset = Vector2.ZERO
		b.add_theme_stylebox_override(state, style)
	var visual := VBoxContainer.new()
	b.add_child(visual)
	visual.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
	visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if god.id == "*":
		var question := label(visual, "?", 120, ink)
		question.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		var picture := TextureRect.new()
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		picture.size_flags_vertical = Control.SIZE_EXPAND_FILL
		if not str(god.get("asset", "")).is_empty():
			picture.texture = load(god.asset)
		visual.add_child(picture)
	var band := label(visual, str(god.name).to_upper(), 36, GOLD if selected else Color.WHITE)
	band.custom_minimum_size.y = 73
	var strip := StyleBoxFlat.new()
	strip.bg_color = Color(ink, 0.17)
	strip.border_color = Color(ink, 0.6)
	strip.border_width_top = 2
	strip.corner_radius_bottom_left = 12
	strip.corner_radius_bottom_right = 12
	band.add_theme_stylebox_override("normal", strip)
	if not Accessibility.reduced_motion:
		b.button_down.connect(func(): visual.position.y = 11)
		b.button_up.connect(func(): visual.position.y = 6)
	return b

func star(parent: Control, number: int, filled: bool, action: Callable) -> void:
	var b := button(parent, "", action, false, 32, 99)
	b.accessibility_name = "Difficulté %d sur 6" % number
	b.draw.connect(func():
		var points := PackedVector2Array()
		for i in range(10):
			var radius := 36.0 if i % 2 == 0 else 17.0
			points.append(b.size * 0.5 + Vector2.from_angle(PI * i / 5 - PI / 2) * radius)
		b.draw_colored_polygon(points, GOLD if filled else Color("#50435f"))
		points.append(points[0])
		b.draw_polyline(points, Color("#ffe4a3") if filled else DIM, 2, true))
