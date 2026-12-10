## Cuve native commune au laboratoire et à la scène d’incubation.
extends Control

const CreatureShader := preload("res://scripts/ui/laboratory/IncubationReveal.gdshader")
const FluidShader := preload("res://scripts/ui/laboratory/LaboratoryFluid.gdshader")
const CHAMBER := Color("#12161e")
const METAL := Color("#252530")
const EDGE := Color("#464653")
const MAX_BUBBLES := 76


class Bubble:
	var x: float
	var y: float
	var radius: float
	var lift: float
	var phase: float
	var drift: float
	var opacity: float

@export var full_screen_stage := false

var _card := MonsterCard.new()
var _origin_card := MonsterCard.new()
var _origin := TextureRect.new()
var _subject := TextureRect.new()
var _origin_material := ShaderMaterial.new()
var _subject_material := ShaderMaterial.new()
var _fluid := ColorRect.new()
var _fluid_material := ShaderMaterial.new()
var _underwater := Control.new()
var _accent := Color("#b09ed1")
var _square := Rect2()
var _window := Rect2()
var _bubble_delay := 0.0
var _bubbles: Array[Bubble] = []
var _rng := RandomNumberGenerator.new()
var _contour := PackedVector2Array()
var _shock := 0.0
var _flow_time := 0.0
var _pressure := 0.0
var _intake := 0.0
var _rupture := 0.0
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
	_underwater.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_underwater.draw.connect(_draw_underwater)
	add_child(_underwater)
	_underwater.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for index in range(13):
		_spawn_bubble(_rng.randf_range(0.10, 0.90), _rng.randf_range(0.14, 0.94))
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
	resized.connect(_layout)
	visibility_changed.connect(_refresh_processing)
	CardArtCache.texture_ready.connect(_on_texture_ready)
	_layout()
	_refresh_processing()


func _refresh_processing() -> void:
	set_process(is_visible_in_tree())


func _process(delta: float) -> void:
	var motion := 0.68 if Accessibility.reduced_motion else 1.0
	var travel := delta * lerpf(0.25, 1.34, _pressure) * motion
	_move_bubbles(delta, travel, motion)
	_flow_time += delta * lerpf(0.75, 2.45, _pressure) * motion
	_fluid_material.set_shader_parameter("flow_time", _flow_time)
	_underwater.queue_redraw()


func show_card(monster: Dictionary, accent: Color) -> void:
	_animating = false
	_elapsed = 0.0
	_pressure = 0.0
	_shock = 0.0
	_contour.clear()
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
	_fluid_material.set_shader_parameter("pressure", 0.0)
	_fluid_material.set_shader_parameter("shock", 0.0)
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
	_read_contour(_origin.texture if _evolving else _subject.texture)
	_origin.visible = _origin.texture != null and _evolving
	_subject.visible = _subject.texture != null
	_origin_material.set_shader_parameter("essence", accent)
	_origin_material.set_shader_parameter("molting", true)
	_subject_material.set_shader_parameter("essence", accent.lightened(0.32))
	_fluid_material.set_shader_parameter("tint", accent)
	_layout()
	advance(0.0)


func advance(progress: float) -> void:
	_elapsed = progress
	# The valves open first, then the specimen ruptures and the chamber loses pressure.
	_intake = (0.32 + 0.68 * smoothstep(0.0, 0.065, progress)) * (1.0 - smoothstep(0.14, 0.33, progress))
	_rupture = smoothstep(0.36, 0.65, progress) * (1.0 - smoothstep(0.71, 0.89, progress))
	_pressure = clampf((_intake + _rupture) * _intensity, 0.0, 1.0)
	_shock = clampf((progress - 0.71) / 0.20, 0.0, 1.0)
	_fluid_material.set_shader_parameter("pressure", _pressure * (0.62 if _gentle else 1.0))
	_fluid_material.set_shader_parameter("shock", _shock)
	_fluid_material.set_shader_parameter("shock_strength", 0.55 if _gentle else 1.0)

	var intake_progress := smoothstep(0.02, 0.30, progress)
	var growth := smoothstep(0.22, 0.79, progress)
	var transfer := smoothstep(0.68, 0.96, progress)
	var shear := _rupture * (0.19 if _gentle else 0.46)
	if _evolving:
		_origin_card.modulate.a = 1.0 - smoothstep(0.09, 0.34, progress)
		_origin_card.scale = Vector2.ONE if _gentle else Vector2.ONE * lerpf(1.0, 0.83, intake_progress)
		_origin_card.rotation = 0.0 if _gentle else deg_to_rad(lerpf(0.0, -7.0, intake_progress))
		_origin_material.set_shader_parameter("formation", 1.0 - smoothstep(0.29, 0.74, progress))
		_origin_material.set_shader_parameter("transparency", smoothstep(0.11, 0.24, progress)
			* (1.0 - smoothstep(0.58, 0.77, progress)))
		_origin_material.set_shader_parameter("phase", progress + 0.09)
		_origin_material.set_shader_parameter("shear", shear)
	_card.modulate.a = smoothstep(0.72, 0.89, progress)
	_card.scale = Vector2.ONE if _gentle else Vector2.ONE * lerpf(0.90, 1.0, transfer)
	_card.rotation = 0.0
	_subject_material.set_shader_parameter("formation", growth)
	_subject_material.set_shader_parameter("transparency", smoothstep(0.19, 0.38, progress)
		* (1.0 - smoothstep(0.80, 0.94, progress)))
	_subject_material.set_shader_parameter("phase", progress)
	_subject_material.set_shader_parameter("shear", shear)
	_underwater.queue_redraw()


func _on_texture_ready(path: String, texture: Texture2D) -> void:
	if not _animating:
		return
	if path == _origin_path:
		_origin.texture = texture
		_origin.show()
		if _evolving:
			_read_contour(texture)
	if path == _subject_path:
		_subject.texture = texture
		_subject.show()
		if not _evolving:
			_read_contour(texture)


func _layout() -> void:
	var extent := minf(size.x * 0.88, size.y)
	var stage_center := size * 0.5
	if full_screen_stage:
		extent = minf(size.x * 1.24, size.y * 0.67)
		stage_center.y = size.y * 0.48
	_square = Rect2(stage_center - Vector2.ONE * extent * 0.5, Vector2.ONE * extent)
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
	_underwater.queue_redraw()


func _draw() -> void:
	if _square.size.x <= 0.0:
		return
	var edge_tint := _accent.darkened(0.55)
	if not full_screen_stage:
		_plate(Rect2(Vector2(1, 1), size - Vector2(2, 2)), CHAMBER, EDGE, 16, 2)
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


func _spawn_bubble(x: float, y: float) -> void:
	var bubble := Bubble.new()
	bubble.x = x
	bubble.y = y
	bubble.radius = _rng.randf_range(0.003, 0.013)
	bubble.lift = _rng.randf_range(0.53, 1.46) + bubble.radius * 16.0
	bubble.phase = _rng.randf_range(0.0, TAU)
	bubble.drift = _rng.randf_range(-0.19, 0.19)
	bubble.opacity = _rng.randf_range(0.38, 0.85)
	_bubbles.append(bubble)


func _move_bubbles(delta: float, travel: float, motion: float) -> void:
	for index in range(_bubbles.size() - 1, -1, -1):
		var bubble := _bubbles[index]
		bubble.y -= travel * bubble.lift
		bubble.x = clampf(bubble.x + travel * (bubble.drift + sin(bubble.phase + bubble.y * 12.0) * 0.08), 0.06, 0.94)
		if bubble.y < 0.095:
			_bubbles.remove_at(index)
	_bubble_delay -= delta * motion
	if _bubble_delay > 0.0:
		return
	_bubble_delay = _rng.randf_range(0.13, 0.32) / lerpf(1.0, 3.3, _pressure)
	var vent := _rng.randf_range(0.12, 0.26)
	if _rng.randf() < 0.5:
		vent = 1.0 - vent
	if _rng.randf() < lerpf(0.35, 0.09, _pressure):
		vent = _rng.randf_range(0.28, 0.72)
	var count := _rng.randi_range(1, 4) + roundi(_pressure * _rng.randf_range(2.0, 6.0))
	for index in range(mini(count, MAX_BUBBLES - _bubbles.size())):
		_spawn_bubble(vent + _rng.randf_range(-0.055, 0.055), _rng.randf_range(0.86, 0.95))


func _draw_underwater() -> void:
	if _square.size.x <= 0.0:
		return
	var rim := _accent.lightened(0.55)
	var wave_front := lerpf(0.12, 0.82, _shock)
	var wave_strength := sin(_shock * PI) * (0.65 if _gentle else 1.0)
	for bubble in _bubbles:
		var uv := Vector2(bubble.x, bubble.y)
		var offset := uv - Vector2(0.5, 0.5)
		var push := wave_strength * exp(-pow((offset.length() - wave_front) * 15.0, 2.0))
		uv.x = clampf(uv.x + push * offset.x * 0.46, 0.06, 0.94)
		var point := _window.position + uv * _window.size
		var radius := bubble.radius * _square.size.x
		var fade := smoothstep(0.095, 0.21, uv.y) * (1.0 - smoothstep(0.84, 0.97, uv.y))
		var opacity := fade * bubble.opacity
		_underwater.draw_circle(point, radius, Color(rim, opacity * 0.72), false, 1.3, true)
		_underwater.draw_arc(point, radius * 0.75, PI * 1.08, PI * 1.62, 6,
			Color(rim.lightened(0.36), opacity), 1.1, true)
	if _animating and not _contour.is_empty():
		_draw_tissue()


# Sample the actual silhouette so each filament or piece of skin meets the artwork.
func _read_contour(texture: Texture2D) -> void:
	_contour.clear()
	if texture == null:
		return
	var image := texture.get_image()
	if image == null or image.is_empty():
		return
	if image.is_compressed() and image.decompress() != OK:
		return
	var pixels := Vector2(image.get_size() - Vector2i.ONE)
	for index in range(24):
		var angle := (float(index) + _rng.randf_range(0.05, 0.95)) * TAU / 24.0
		var ray := Vector2.from_angle(angle)
		for step in range(34):
			var uv := (Vector2(0.5, 0.5) + ray * (0.68 - step * 0.020)).clamp(Vector2.ZERO, Vector2.ONE)
			if image.get_pixelv(Vector2i(uv * pixels)).a >= 0.52:
				_contour.append(uv)
				break


func _draw_tissue() -> void:
	var specimen := _origin if _evolving else _subject
	if specimen.texture == null:
		return
	var source_size := specimen.texture.get_size()
	var artwork_size := source_size * minf(specimen.size.x / source_size.x, specimen.size.y / source_size.y)
	var artwork := Rect2(specimen.position + (specimen.size - artwork_size) * 0.5, artwork_size)
	var center := artwork.get_center()
	var ink := _accent.darkened(0.82)
	var edge := _accent.lightened(0.46)
	var reach := minf(_window.size.x, _window.size.y) * (0.62 if _gentle else 1.0)
	for index in range(_contour.size()):
		var uv := _contour[index]
		var contact := artwork.position + uv * artwork.size
		var ray := (contact - center).normalized()
		var lateral := ray.orthogonal()
		var stagger := fposmod(float(index) * 0.618034, 1.0)
		if _evolving:
			var start := 0.30 + (1.0 - uv.y) * 0.24 + stagger * 0.07
			var peel := smoothstep(start, start + 0.28, _elapsed)
			var dissolve := smoothstep(start, start + 0.035, _elapsed) * (1.0 - smoothstep(0.48, 1.0, peel))
			if dissolve <= 0.01:
				continue
			var piece := contact + ray * peel * reach * (0.13 + stagger * 0.19)
			piece.y -= peel * reach * 0.16
			if not _window.grow(-reach * 0.05).has_point(piece):
				continue
			var curl := lateral.rotated(peel * (1.2 + stagger * 2.1))
			var width := reach * (0.021 + stagger * 0.020) * (1.0 - peel * 0.66)
			var fold := curl.orthogonal()
			var scrap := PackedVector2Array([piece - curl * width, piece + fold * width * 0.76,
				piece + curl * width * 0.80, piece - fold * width])
			_underwater.draw_colored_polygon(scrap, Color(ink, dissolve * 0.94))
			_underwater.draw_polyline(scrap.slice(0, 3), Color(edge, dissolve * 0.80), 1.4, true)
		else:
			var arrival := 0.37 + (1.0 - uv.y) * 0.28 + stagger * 0.14
			var draw_in := smoothstep(arrival - 0.36, arrival, _elapsed)
			var fade := smoothstep(0.0, 0.24, draw_in) * (1.0 - smoothstep(0.83, 1.0, draw_in))
			if fade <= 0.01:
				continue
			var strand := PackedVector2Array()
			for segment in range(6):
				var t := float(segment) / 5.0
				var distance := (1.0 - draw_in) * (0.26 + stagger * 0.32) + t * 0.16
				var curl := sin(t * PI + _flow_time * 2.1 + index) * reach * 0.05
				var point := contact + ray * reach * distance + lateral * curl
				strand.append(point.clamp(_window.position + Vector2(5, 18), _window.end - Vector2(5, 5)))
			_underwater.draw_polyline(strand, Color(ink, fade * 0.92), reach * 0.029, true)
			_underwater.draw_polyline(strand, Color(edge, fade * 0.62), 1.25, true)


func _box(x: float, y: float, w: float, h: float) -> Rect2:
	return Rect2(_square.position + Vector2(x, y) * _square.size, Vector2(w, h) * _square.size)


func _plate(bounds: Rect2, fill: Color, rim: Color, corner: int, stroke: int) -> void:
	draw_style_box(UITheme.panel_style(fill, rim, stroke, corner), bounds)
