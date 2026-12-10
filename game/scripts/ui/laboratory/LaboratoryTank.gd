## Cuve native commune au laboratoire et à la scène d’incubation.
extends Control

const CreatureShader := preload("res://scripts/ui/laboratory/IncubationReveal.gdshader")
const FluidShader := preload("res://scripts/ui/laboratory/LaboratoryFluid.gdshader")
const CHAMBER := Color("#12161e")
const METAL := Color("#252530")
const EDGE := Color("#464653")

var _card := MonsterCard.new()
var _origin_card := MonsterCard.new()
var _origin := TextureRect.new()
var _subject := TextureRect.new()
var _origin_material := ShaderMaterial.new()
var _subject_material := ShaderMaterial.new()
var _fluid := ColorRect.new()
var _fluid_material := ShaderMaterial.new()
var _glass := Control.new()
var _accent := Color("#b09ed1")
var _square := Rect2()
var _window := Rect2()
var _idle := 0.0
var _elapsed := 0.0
var _origin_path := ""
var _subject_path := ""
var _animating := false
var _evolving := false
var _intensity := 1.0
var _gentle := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fluid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fluid_material.shader = FluidShader
	_fluid.material = _fluid_material
	add_child(_fluid)
	_origin_material.shader = CreatureShader
	_subject_material.shader = CreatureShader
	for texture in [_origin, _subject]:
		texture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		add_child(texture)
		texture.hide()
	_origin.material = _origin_material
	_subject.material = _subject_material
	for card in [_origin_card, _card]:
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.set_show_cost(false)
		add_child(card)
		card.hide()
	_glass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glass.draw.connect(_draw_glass)
	add_child(_glass)
	_glass.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)
	visibility_changed.connect(_refresh_idle_processing)
	CardArtCache.texture_ready.connect(_on_texture_ready)
	_layout()
	_refresh_idle_processing()


func _refresh_idle_processing() -> void:
	set_process(is_visible_in_tree() and not Accessibility.reduced_motion)


func _process(delta: float) -> void:
	if not _animating:
		_idle = fposmod(_idle + delta * 0.19, 1.0)
		_glass.queue_redraw()


func show_card(monster: Dictionary, accent: Color) -> void:
	_animating = false
	_elapsed = 0.0
	_accent = accent
	_origin_path = ""
	_subject_path = ""
	_origin_card.hide()
	_origin.hide()
	_subject.hide()
	_card.visible = not monster.is_empty()
	if _card.visible:
		_card.setup(monster, MonsterCard.OWNER_NONE)
		_card.modulate = Color.WHITE
		_card.scale = Vector2.ONE
		_card.rotation = 0.0
	_fluid_material.set_shader_parameter("tint", accent)
	_fluid_material.set_shader_parameter("timepoint", 0.0)
	_layout()


func begin(previous: Dictionary, monster: Dictionary, accent: Color, intensity: float) -> void:
	_accent = accent
	_animating = true
	_evolving = not previous.is_empty()
	_gentle = Accessibility.reduced_motion
	_intensity = intensity
	_card.setup(monster, MonsterCard.OWNER_NONE)
	_card.show()
	_origin_card.visible = _evolving
	if _evolving:
		_origin_card.setup(previous, MonsterCard.OWNER_NONE)
	_origin_path = str(previous.get("asset", ""))
	_subject_path = str(monster.get("asset", ""))
	_origin.texture = CardArtCache.texture(_origin_path)
	_subject.texture = CardArtCache.texture(_subject_path)
	_origin.visible = _origin.texture != null and _evolving
	_subject.visible = _subject.texture != null
	_origin_material.set_shader_parameter("essence", accent)
	_subject_material.set_shader_parameter("essence", accent.lightened(0.32))
	_fluid_material.set_shader_parameter("tint", accent)
	_layout()
	advance(0.0)


func advance(progress: float) -> void:
	_elapsed = progress
	_fluid_material.set_shader_parameter("timepoint", progress)
	var intake := smoothstep(0.02, 0.30, progress)
	var growth := smoothstep(0.22, 0.73, progress)
	var transfer := smoothstep(0.67, 0.96, progress)
	if _evolving:
		_origin_card.modulate.a = 1.0 - smoothstep(0.09, 0.34, progress)
		_origin_card.scale = Vector2.ONE if _gentle else Vector2.ONE * lerpf(1.0, 0.83, intake)
		_origin_card.rotation = 0.0 if _gentle else deg_to_rad(lerpf(0.0, -7.0, intake))
		_origin_material.set_shader_parameter("formation", 1.0 - growth * 0.33)
		_origin_material.set_shader_parameter("transparency", smoothstep(0.10, 0.25, progress)
			* (1.0 - smoothstep(0.36, 0.68, progress)))
	_card.modulate.a = smoothstep(0.70, 0.92, progress)
	_card.scale = Vector2.ONE if _gentle else Vector2.ONE * lerpf(0.90, 1.0, transfer)
	_card.rotation = 0.0
	_subject_material.set_shader_parameter("formation", growth)
	_subject_material.set_shader_parameter("transparency", smoothstep(0.22, 0.47, progress)
		* (1.0 - smoothstep(0.70, 0.88, progress)))
	_subject.position.y = _window.position.y + _window.size.y * (0.18 + (0.0 if _gentle else 0.065 * (1.0 - growth)))
	_glass.queue_redraw()


func _on_texture_ready(path: String, texture: Texture2D) -> void:
	if not _animating:
		return
	if path == _origin_path:
		_origin.texture = texture
		_origin.show()
	if path == _subject_path:
		_subject.texture = texture
		_subject.show()


func _layout() -> void:
	var extent := minf(size.x * 0.88, size.y)
	_square = Rect2((size - Vector2.ONE * extent) * 0.5, Vector2.ONE * extent)
	_window = _box(0.222, 0.124, 0.556, 0.727)
	var center := _window.get_center()
	for card in [_card, _origin_card]:
		card.size = Vector2.ONE * extent * 0.59
		card.pivot_offset = card.size * 0.5
		card.position = center - card.pivot_offset
	_fluid.position = _window.position
	_fluid.size = _window.size
	for texture in [_origin, _subject]:
		texture.position = _window.position + _window.size * Vector2(0.11, 0.18)
		texture.size = _window.size * Vector2(0.78, 0.62)
	queue_redraw()
	_glass.queue_redraw()


func _draw() -> void:
	if _square.size.x <= 0.0:
		return
	var edge_tint := _accent.darkened(0.55)
	_plate(Rect2(Vector2(1, 1), size - Vector2(2, 2)), CHAMBER, EDGE, 16, 2)
	# Deux conduites latérales débouchent dans le châssis de la cuve.
	var span := minf(size.x * 0.46, _square.size.x * 0.85)
	var mid := _square.get_center()
	for side in [-1.0, 1.0]:
		var points := PackedVector2Array([
			mid + Vector2(side * span, -_square.size.y * 0.28),
			mid + Vector2(side * span * 0.78, -_square.size.y * 0.28),
			mid + Vector2(side * span * 0.64, -_square.size.y * 0.07),
			mid + Vector2(side * _square.size.x * 0.31, -_square.size.y * 0.07)])
		draw_polyline(points, Color("#0c0d15"), 18.0, true)
		draw_polyline(points, METAL.lightened(0.1), 11.0, true)
		draw_polyline(points, edge_tint, 3.0, true)
		var dial := mid + Vector2(side * span * 0.88, _square.size.y * 0.22)
		draw_circle(dial, 19.0, Color("#0b0e16"), true, -1.0, true)
		draw_arc(dial, 14.0, 0.65, TAU - 0.65, 24, edge_tint, 2.5, true)
		draw_line(dial, dial + Vector2(6.0 * side, -7.0), _accent, 2.5, true)
	_plate(_window.grow(_square.size.x * 0.028), METAL, EDGE, 29, 4)
	_plate(_window, Color("#101221"), edge_tint, 19, 3)
	_plate(_box(0.184, 0.054, 0.632, 0.098), METAL, EDGE, 13, 3)
	_plate(_box(0.172, 0.826, 0.656, 0.101), METAL, EDGE, 13, 3)
	for index in range(5):
		var socket := _box(0.405 + index * 0.043, 0.864, 0.021, 0.016)
		draw_rect(socket, _accent.darkened(0.45 if index % 2 == 0 else 0.65))
	for bolt_offset: Vector2 in [Vector2(0.23, 0.101), Vector2(0.77, 0.101), Vector2(0.23, 0.879), Vector2(0.77, 0.879)]:
		var bolt := _square.position + bolt_offset * _square.size
		draw_circle(bolt, 6.0, Color("#11121a"), true, -1.0, true)
		draw_line(bolt - Vector2(3.0, 0.0), bolt + Vector2(3.0, 0.0), EDGE.lightened(0.25), 2.0, true)


func _draw_glass() -> void:
	var extent := _square.size.x
	if extent <= 0.0:
		return
	var shine := Color(_accent.lightened(0.3), 0.48)
	for side: float in [0.035, 0.965]:
		var x := _window.position.x + _window.size.x * side
		_glass.draw_line(Vector2(x, _window.position.y + 14.0),
			Vector2(x, _window.end.y - 14.0), shine, 2.0, true)
	var fluid_y := _window.position.y + _window.size.y * lerpf(0.36, 0.16,
		smoothstep(0.04, 0.57, _elapsed) if _animating else 0.0)
	for side: Vector2 in [Vector2(0.035, 0.21), Vector2(0.79, 0.965)]:
		_glass.draw_line(Vector2(_window.position.x + side.x * _window.size.x, fluid_y),
			Vector2(_window.position.x + side.y * _window.size.x, fluid_y),
			Color(_accent.lightened(0.3), 0.37), 2.0, true)
	var current := _elapsed if _animating else _idle
	var bubbles := 12 if _gentle or not _animating else 28
	for index in range(bubbles):
		var phase := fposmod(current * (0.5 if _gentle else 1.0) * (1.0 + float(index % 5) * 0.14) + float(index) * 0.19, 1.0)
		var x := 0.09 + fposmod(float(index) * 0.38197, 0.82)
		var y := lerpf(0.94, 0.35 if not _animating else 0.14, phase)
		var fade := sin(phase * PI) * (0.73 if _animating else 0.28)
		var center := _window.position + Vector2(x, y) * _window.size
		_glass.draw_circle(center, extent * (0.003 + float(index % 4) * 0.002),
			Color(_accent.lightened(0.5), fade), false, 1.5, true)
	if not _animating:
		return
	_draw_growth(extent)


func _draw_growth(extent: float) -> void:
	var center := _window.get_center()
	var hatch := smoothstep(0.24, 0.56, _elapsed) * (1.0 - smoothstep(0.65, 0.87, _elapsed))
	var pulse := smoothstep(0.63, 0.76, _elapsed) * (1.0 - smoothstep(0.76, 0.96, _elapsed))
	if hatch > 0.015:
		for index in range(7 if _gentle else 13):
			var ray := Vector2.from_angle(float(index) * TAU / 13.0 + 0.17)
			var normal := ray.orthogonal()
			var base := center + ray * extent * 0.18
			var point := base + ray * extent * hatch * (0.033 + float(index % 4) * 0.013)
			_glass.draw_colored_polygon(PackedVector2Array([base - normal * extent * 0.011,
				point, base + normal * extent * 0.011]), Color(_accent.lightened(0.33), hatch * 0.88))
	for index in range(22 if _gentle else 52):
		var phase := float(index) / 52.0
		var entry := float(index % 9) * 0.014
		var flow := smoothstep(entry, 0.79 + entry, _elapsed)
		var fade := smoothstep(entry, entry + 0.09, _elapsed) * (1.0 - smoothstep(0.70, 0.98, _elapsed))
		var side := -1.0 if index % 2 == 0 else 1.0
		var start := _square.position + Vector2(0.5 + side * lerpf(0.28, 0.49, phase),
			lerpf(0.14, 0.85, phase)) * extent
		var ray := Vector2.from_angle(TAU * phase + flow * 5.2)
		var p := start.lerp(center + ray * extent * 0.14, flow)
		_glass.draw_line(p, p + ray * extent * (0.015 + phase * 0.032),
			Color(_accent, fade * 0.75), 2.2, true)
		_glass.draw_circle(p, extent * lerpf(0.002, 0.005, phase),
			Color(_accent.lightened(0.51), fade), true, -1.0, true)
	var radius := extent * (0.22 + 0.23 * smoothstep(0.65, 0.97, _elapsed))
	_glass.draw_arc(center, radius, 0.2, TAU - 0.2, 56, Color(_accent, pulse * (0.30 if _gentle else 0.67) * _intensity), 3.5, true)
	_glass.draw_rect(_window.grow(-8.0), Color(_accent.lightened(0.45), pulse * (0.045 if _gentle else 0.18) * _intensity), true)


func _box(x: float, y: float, w: float, h: float) -> Rect2:
	return Rect2(_square.position + Vector2(x, y) * _square.size, Vector2(w, h) * _square.size)


func _plate(bounds: Rect2, fill: Color, rim: Color, corner: int, stroke: int) -> void:
	draw_style_box(UITheme.panel_style(fill, rim, stroke, corner), bounds)
