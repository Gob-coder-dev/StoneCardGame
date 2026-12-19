## Le journal ne montre aucune carte avant la validation de la récolte.
extends PanelContainer

const Touch := preload("res://scripts/ui/input/TouchButton.gd")
const GOLD := Color("#ffda63")
const IVORY := Color("#fff4d3")
var _clock := 0.0


func setup(entry: Dictionary, claim: Callable) -> void:
	name = "SecretQuest"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := UITheme.panel_style(Color("#37200f"), GOLD, 4, 20)
	style.shadow_color = Color("#ffb42182")
	style.shadow_size = 12
	style.set_content_margin_all(28)
	add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	var seal := mystery()
	seal.custom_minimum_size = Vector2(135, 174)
	seal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(seal)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 7)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(column)
	column.add_child(label("QUÊTE SECRÈTE    %d / %d" % [entry["value"], entry["threshold"]], 26, GOLD))
	column.add_child(label(entry["title"], 42, IVORY))
	var detail := label(entry["description"], 27, IVORY)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(detail)
	var button := action("RÉCOLTER")
	button.custom_minimum_size = Vector2(240, 98)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.pressed.connect(claim.bind(entry["id"], 0))
	row.add_child(button)
	set_process(not Accessibility.reduced_motion)


static func label(text: String, pixels: int, color: Color) -> Label:
	var item := Label.new()
	item.text = text
	item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	item.add_theme_color_override("font_color", color)
	item.add_theme_font_size_override("font_size", pixels)
	return item


static func mystery() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UITheme.panel_style(Color("#241521"), GOLD, 4, 14))
	var mark := label("?", 78, GOLD)
	mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(mark)
	panel.draw.connect(func() -> void:
		var center := panel.size * 0.5
		var radius := panel.size.x * 0.41
		var points := PackedVector2Array()
		for i in 5:
			points.append(center + Vector2.from_angle(i * PI / 2) * Vector2(radius, panel.size.y * 0.43))
		panel.draw_polyline(points, Color(GOLD, 0.55), 3.0, true))
	return panel


static func action(text: String) -> Button:
	var button := Touch.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 32)
	button.add_theme_color_override("font_focus_color", Color("#301b0c"))
	button.add_theme_stylebox_override("focus", UITheme.focus_ring(16))
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var color := GOLD if state == "normal" else (IVORY if state == "hover" else Color("#ffae3d"))
		button.add_theme_stylebox_override(state, UITheme.panel_style(color, IVORY, 3, 16))
		var key: String = "font_color" if state == "normal" else "font_" + state + "_color"
		button.add_theme_color_override(key, Color("#301b0c"))
	return button


func _process(delta: float) -> void:
	_clock += delta
	queue_redraw()


func _draw() -> void:
	for i in 22:
		draw_circle(Vector2(90, size.y * 0.5), 16.0 + 5.0 * i, Color(GOLD, 0.022))
	for i in 20:
		var x := 22.0 + fmod(97.0 * i, maxf(1, size.x - 44))
		var y := 10.0 if i % 2 == 0 else size.y - 10.0
		spark(self, Vector2(x, y), 4.0 + 3.8 * sin(i + _clock * 2.8))


static func spark(canvas: CanvasItem, at: Vector2, radius: float) -> void:
	if radius < 1.5:
		return
	var points := PackedVector2Array()
	for i in 8:
		points.append(at + Vector2.from_angle(i * PI / 4) * radius * (1.0 if i % 2 == 0 else 0.28))
	canvas.draw_colored_polygon(points, IVORY)
