## Cuve native commune au laboratoire et à la scène d’incubation.
extends Control

const CreatureShader := preload("res://scripts/ui/laboratory/IncubationReveal.gdshader")
const FluidShader := preload("res://scripts/ui/laboratory/LaboratoryFluid.gdshader")
const MenuBackdrop := preload("res://scripts/ui/laboratory/LaboratoryMenuBackdrop.gd")
const CHAMBER := Color("#15151f")
const SHADOW := Color("#0c0c14")
const METAL := Color("#302c37")
const EDGE := Color("#595260")
const BRASS := Color("#9a7a5a")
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

var _power := 1
var _installation := -1.0
var _card := MonsterCard.new()
var _origin_card := MonsterCard.new()
var _origin := TextureRect.new()
var _subject := TextureRect.new()
var _origin_material := ShaderMaterial.new()
var _subject_material := ShaderMaterial.new()
var _fluid := ColorRect.new()
var _fluid_material := ShaderMaterial.new()
var _underwater := Control.new()
var _hardware := Control.new()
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
	_hardware.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hardware.draw.connect(_draw_hardware)
	add_child(_hardware)
	_hardware.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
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


func set_lab_tier(tier: int) -> void:
	_power = clampi(tier - 1, 1, 3)
	if is_node_ready():
		_layout()


func installation_bounds() -> Rect2:
	return _square


func set_installation(progress: float) -> void:
	_installation = progress
	queue_redraw()
	_hardware.queue_redraw()


func show_card(monster: Dictionary, accent: Color, silhouette := false) -> void:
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
		_card.silhouette = silhouette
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
	_hardware.queue_redraw()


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
	_window = _box(0.207, 0.163, 0.586, 0.671)
	var center := _window.get_center()
	for card in [_card, _origin_card]:
		card.size = Vector2.ONE * extent * 0.58
		card.pivot_offset = card.size * 0.5
		card.position = center - card.pivot_offset
	_fluid.position = _window.position
	_fluid.size = _window.size
	_fluid_material.set_shader_parameter("cut_glass", _power == 3)
	for texture in [_origin, _subject]:
		texture.position = _window.position + _window.size * Vector2(0.11, 0.18)
		texture.size = _window.size * Vector2(0.78, 0.62)
	queue_redraw()
	_underwater.queue_redraw()
	_hardware.queue_redraw()


func _draw() -> void:
	if _square.size.x <= 0.0:
		return
	_draw_room_floor()
	if not full_screen_stage:
		MenuBackdrop.draw_room(self, _square, _power, _accent, _installation)
	if _power == 3:
		_draw_alcove()
		_draw_confinement_tank()
	else:
		_draw_workroom()
		if _power == 1:
			_draw_workbench_tank()
		else:
			_draw_crucible_tank()


func _draw_confinement_tank() -> void:
	var extent := _square.size.x
	var gasket := _window.grow(extent * 0.025)
	var glass_corner := _window.size * Vector2(0.12, 0.082)
	var gasket_corner := glass_corner + Vector2.ONE * extent * 0.008
	draw_colored_polygon(_chamfer(gasket.grow(extent * 0.018), gasket_corner), SHADOW)
	draw_colored_polygon(_chamfer(gasket, gasket_corner), _accent.darkened(0.67))
	draw_colored_polygon(_chamfer(_window.grow(extent * 0.008), glass_corner), Color("#1c1924"))
	draw_colored_polygon(_chamfer(_window, glass_corner), Color("#11131c"))

	# The lid and plinth carry most of the weight of the silhouette.
	_draw_metal(_box(0.151, 0.063, 0.698, 0.104), 0.031, METAL)
	_draw_metal(_box(0.271, 0.041, 0.458, 0.058), 0.022, Color("#24212c"))
	# Condenseur de Sève au-dessus du couvercle.
	_draw_metal(_box(0.382, 0.008, 0.236, 0.069), 0.022, Color("#383444"))
	draw_rect(_box(0.409, 0.024, 0.182, 0.027), _accent.darkened(0.52))
	for index in range(5):
		draw_rect(_box(0.419 + index * 0.034, 0.024, 0.008, 0.027), _accent.lightened(0.25))
	_draw_metal(_box(0.244, 0.130, 0.512, 0.031), 0.011, Color("#1a1924"))
	draw_rect(_box(0.403, 0.142, 0.194, 0.006), _accent.darkened(0.37))
	_draw_metal(_box(0.150, 0.829, 0.700, 0.102), 0.025, METAL)
	_draw_metal(_box(0.124, 0.911, 0.752, 0.045), 0.015, Color("#25212c"))
	for side in [0.178, 0.742]:
		_draw_metal(_box(side, 0.939, 0.08, 0.033), 0.009, Color("#26212b"))
	for side in [0.25, 0.69]:
		for index in range(3):
			var vent := _box(side + index * 0.024, 0.870, 0.014, 0.032)
			draw_rect(vent, SHADOW)
			draw_rect(Rect2(vent.position, Vector2(vent.size.x, extent * 0.005)), EDGE.darkened(0.20))
	for relative: Vector2 in [Vector2(0.22, 0.111), Vector2(0.78, 0.111),
			Vector2(0.195, 0.881), Vector2(0.805, 0.881)]:
		var bolt := _square.position + relative * _square.size
		var radius := extent * 0.012
		draw_circle(bolt, radius * 1.28, SHADOW, true, -1.0, true)
		draw_circle(bolt, radius, BRASS.darkened(0.33), true, -1.0, true)
		draw_line(bolt + Vector2(-0.49, 0.3) * radius, bolt + Vector2(0.49, -0.3) * radius,
			SHADOW, maxf(1.0, radius * 0.26), true)


func _draw_workroom() -> void:
	var extent := _square.size.x
	var built := _power == 2
	var wall := _box(0.069, 0.060, 0.862, 0.845)
	var wall_ink := Color("#24232c") if built else Color("#211b21")
	draw_colored_polygon(_chamfer(wall, Vector2.ONE * extent * 0.022), wall_ink)
	draw_rect(_box(0.090, 0.489, 0.82, 0.405), wall_ink.darkened(0.22))
	var shade := Color("#695149") if not built else Color("#5d5260")
	for side: float in [0.105, 0.864]:
		draw_rect(_box(side, 0.101, 0.031, 0.765), shade.darkened(0.60))
	if built:
		for side: float in [0.104, 0.833]:
			_draw_metal(_box(side, 0.677, 0.063, 0.181), 0.012, Color("#29252d"))
		draw_rect(_box(0.117, 0.111, 0.766, 0.016), shade.darkened(0.30))
	else:
		# La lampe éclaire l'établi depuis le côté, hors de la zone de lecture.
		var cone := PackedVector2Array([
			_box(0.111, 0.224, 0.0, 0.0).position, _box(0.168, 0.224, 0.0, 0.0).position,
			_box(0.345, 0.846, 0.0, 0.0).position, _box(0.068, 0.846, 0.0, 0.0).position,
		])
		draw_colored_polygon(cone, Color(0.63, 0.42, 0.21, 0.14))
		draw_rect(_box(0.120, 0.077, 0.010, 0.135), shade)
		_draw_metal(_box(0.087, 0.185, 0.101, 0.048), 0.017, Color("#534036"))
		draw_rect(_box(0.105, 0.218, 0.060, 0.009), Color("#e0a66f"))
		var cracks := PackedVector2Array([
			_box(0.844, 0.331, 0.0, 0.0).position, _box(0.834, 0.392, 0.0, 0.0).position,
			_box(0.853, 0.414, 0.0, 0.0).position, _box(0.839, 0.470, 0.0, 0.0).position,
		])
		draw_polyline(cracks, Color("#4b3b40"), maxf(1.0, extent * 0.003), true)


func _draw_workbench_tank() -> void:
	var extent := _square.size.x
	draw_rect(_window.grow(extent * 0.018), Color("#100e17"))
	draw_rect(_window.grow(extent * 0.009), Color("#66515a"))
	draw_rect(_window, Color("#12131b"))
	_draw_metal(_box(0.182, 0.127, 0.636, 0.043), 0.009, Color("#3d3035"))
	_draw_metal(_box(0.180, 0.829, 0.640, 0.035), 0.010, Color("#3d3035"))
	var clamps := [_box(0.178, 0.271, 0.029, 0.120), _box(0.792, 0.655, 0.037, 0.104)]
	for clamp_bounds: Rect2 in clamps:
		_draw_metal(clamp_bounds, 0.007, Color("#76544a"))
		draw_circle(clamp_bounds.get_center(), extent * 0.006, Color("#b5906b"), true, -1.0, true)
	for x: float in [0.145, 0.802]:
		_draw_metal(_box(x, 0.861, 0.053, 0.103), 0.009, Color("#473437"))
	_draw_metal(_box(0.105, 0.860, 0.790, 0.051), 0.013, Color("#695047"))
	draw_rect(_box(0.132, 0.901, 0.736, 0.011), Color("#342831"))


func _draw_crucible_tank() -> void:
	var extent := _square.size.x
	var casing := _window.grow(extent * 0.038)
	draw_colored_polygon(_chamfer(casing, Vector2.ONE * extent * 0.019), Color("#181620"))
	draw_colored_polygon(_chamfer(casing.grow(-extent * 0.011), Vector2.ONE * extent * 0.014), Color("#514653"))
	draw_rect(_window, Color("#16141c"))
	for x: float in [0.172, 0.793]:
		_draw_metal(_box(x, 0.224, 0.035, 0.549), 0.009, Color("#38303c"))
		for y: float in [0.267, 0.724]:
			draw_circle(_box(x + 0.0175, y, 0.0, 0.0).position, extent * 0.009, BRASS, true, -1.0, true)
	_draw_metal(_box(0.150, 0.102, 0.700, 0.067), 0.021, Color("#493c46"))
	_draw_metal(_box(0.137, 0.828, 0.726, 0.134), 0.031, Color("#3b3038"))
	var vents := _box(0.206, 0.866, 0.588, 0.052)
	draw_colored_polygon(_chamfer(vents, Vector2.ONE * extent * 0.012), SHADOW)
	_draw_metal(_box(0.119, 0.942, 0.762, 0.034), 0.014, Color("#28232b"))


func _draw_room_floor() -> void:
	var extent := _square.size.x
	var wall := Rect2(Vector2(1, 1), size - Vector2(2, 2))
	if not full_screen_stage:
		draw_style_box(UITheme.panel_style(CHAMBER, EDGE.darkened(0.24), 2, 16), wall)
	var floor_top := _square.position.y + extent * 0.897
	draw_rect(Rect2(Vector2(2, floor_top), Vector2(maxf(size.x - 4.0, 0.0),
		maxf(size.y - floor_top - 2.0, 0.0))), Color("#101019"))


func _draw_alcove() -> void:
	var extent := _square.size.x
	# Large silhouettes keep the wall readable behind the glass on narrow screens.
	var recess := _box(0.054, 0.022, 0.892, 0.891)
	draw_colored_polygon(_chamfer(recess, Vector2.ONE * extent * 0.109), Color("#211d29"))
	draw_colored_polygon(_chamfer(recess.grow(-extent * 0.030),
		Vector2.ONE * extent * 0.094), Color("#100f19"))
	var wash := _box(0.188, 0.102, 0.624, 0.807)
	draw_colored_polygon(_chamfer(wash, Vector2.ONE * extent * 0.083), Color(_accent.darkened(0.78), 0.53))
	for side in [0.108, 0.834]:
		var rib := _box(side, 0.199, 0.058, 0.665)
		var bevel := Vector2.ONE * extent * 0.022
		draw_colored_polygon(_chamfer(rib, bevel), Color("#28232e"))
		draw_colored_polygon(_chamfer(rib.grow(-extent * 0.011), bevel * 0.72), Color("#1a1722"))
	for x: float in [0.078, 0.884]:
		draw_rect(_box(x, 0.339, 0.038, 0.190), Color("#22212c"))
		draw_rect(_box(x + 0.013, 0.365, 0.012, 0.113), _accent.darkened(0.61))
	var footprint := _box(0.068, 0.932, 0.864, 0.061)
	draw_colored_polygon(_chamfer(footprint, Vector2(extent * 0.055, footprint.size.y * 0.47)),
		Color(0.022, 0.022, 0.040, 0.77))


func _draw_metal(bounds: Rect2, cut: float, fill: Color) -> void:
	var extent := _square.size.x
	var bevel := Vector2.ONE * extent * cut
	draw_colored_polygon(_chamfer(bounds, bevel), SHADOW)
	var lip := bounds.grow(-extent * 0.004)
	draw_colored_polygon(_chamfer(lip, bevel), EDGE)
	draw_colored_polygon(_chamfer(lip.grow(-extent * 0.004), bevel * 0.82), fill)
	var ledge := lip.position + Vector2(bevel.x, extent * 0.011)
	draw_line(ledge, Vector2(lip.end.x - bevel.x, ledge.y),
		Color(fill.lightened(0.36), 0.59), maxf(1.0, extent * 0.004), true)


func _draw_hardware() -> void:
	var extent := _square.size.x
	if extent <= 0.0:
		return
	if _power == 1:
		return
	if _power == 2:
		_draw_crucible_heat(extent)
		return
	var settled := _latch_amount()
	if _installation >= 0.0:
		settled = 1.0 - smoothstep(0.52, 1.0, _installation)
	var travel := settled * (0.66 if _gentle else 1.0)
	var signal_tint := _accent.lerp(Color("#e89a5c"), smoothstep(0.61, 0.98, _pressure))
	var latch_size := Vector2.ONE * extent * 0.079
	for side: float in [-1.0, 1.0]:
		var pivot := _box(0.5 + side * 0.322, 0.142, 0.0, 0.0).position
		var center := pivot + Vector2(-side * 0.032 * travel, 0.044 * travel) * extent
		var shell := _chamfer(Rect2(center - latch_size * 0.5, latch_size),
			Vector2.ONE * extent * 0.014)
		_hardware.draw_colored_polygon(shell, SHADOW)
		var face := _chamfer(Rect2(center - latch_size * 0.41, latch_size * 0.82),
			Vector2.ONE * extent * 0.011)
		_hardware.draw_colored_polygon(face, BRASS.darkened(0.50))
		var pin := center - Vector2(0.0, extent * 0.012)
		_hardware.draw_circle(pin, extent * 0.011, SHADOW, true, -1.0, true)
		var light := Rect2(center + Vector2(-0.022, 0.012) * extent, Vector2(0.044, 0.009) * extent)
		_hardware.draw_rect(light, Color(signal_tint.lightened(0.26), lerpf(0.36, 0.90, settled)))
	_draw_gauge(_box(0.50, 0.889, 0.0, 0.0).position, extent * 0.051, signal_tint)


func _draw_crucible_heat(extent: float) -> void:
	var heat := smoothstep(0.12, 0.92, _pressure) * (0.66 if _gentle else 1.0)
	var ember := Color("#865445").lerp(Color("#ff905c"), heat)
	for x: float in [0.235, 0.637]:
		for index in range(4):
			_hardware.draw_rect(_box(x + index * 0.028, 0.876, 0.015, 0.030),
				ember.darkened(float(index) * 0.045))
	_draw_gauge(_box(0.50, 0.895, 0.0, 0.0).position, extent * 0.046, ember)


func _latch_amount() -> float:
	if not _animating:
		return 0.0
	return smoothstep(0.0, 0.056, _elapsed) * (1.0 - smoothstep(0.91, 1.0, _elapsed))


func _draw_gauge(center: Vector2, radius: float, warning: Color) -> void:
	var first := PI * 0.82
	var last := PI * 2.18
	var tremor := 0.0 if _gentle else sin(_elapsed * 92.0) * _rupture * 0.075
	var reading := clampf(0.12 + _pressure * 0.79 + tremor, 0.06, 0.98)
	_hardware.draw_circle(center, radius * 1.12, SHADOW, true, -1.0, true)
	_hardware.draw_circle(center, radius, BRASS.darkened(0.25), true, -1.0, true)
	_hardware.draw_circle(center, radius * 0.86, Color("#1a1620"), true, -1.0, true)
	_hardware.draw_arc(center, radius * 0.69, lerpf(first, last, 0.74), last, 13,
		Color("#c06648"), maxf(1.0, radius * 0.11), true)
	for index in range(7):
		var angle := lerpf(first, last, float(index) / 6.0)
		var tick := Vector2.from_angle(angle) * radius
		_hardware.draw_line(center + tick * 0.58, center + tick * 0.72, BRASS.lightened(0.48),
			maxf(1.0, radius * 0.053), true)
	var needle := Vector2.from_angle(lerpf(first, last, reading)) * radius * 0.59
	_hardware.draw_line(center - needle * 0.19, center + needle, warning.lightened(0.44),
		maxf(1.65, radius * 0.09), true)
	_hardware.draw_circle(center, radius * 0.12, BRASS.lightened(0.44), true, -1.0, true)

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


static func _chamfer(bounds: Rect2, corner: Vector2) -> PackedVector2Array:
	var cut := corner.min(bounds.size * 0.48)
	var top_left := bounds.position
	var bottom_right := bounds.end
	return PackedVector2Array([
		top_left + Vector2(cut.x, 0.0), Vector2(bottom_right.x - cut.x, top_left.y),
		Vector2(bottom_right.x, top_left.y + cut.y), bottom_right - Vector2(0.0, cut.y),
		bottom_right - Vector2(cut.x, 0.0), Vector2(top_left.x + cut.x, bottom_right.y),
		Vector2(top_left.x, bottom_right.y - cut.y), top_left + Vector2(0.0, cut.y),
	])
