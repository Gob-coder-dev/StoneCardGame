## Une fracture commune révèle les deux modes de fin de campagne.
extends Control

const HEIGHT := 104.0
const INTACT_TIME := 0.65
const RISE_TIME := 2.15
const CHARGE_TIME := 4.65
const BURST_TIME := 1.60
const RESIDUAL_LIGHT := 0.55
const EMBER := Color("#ff693b")
const CRACK_RED := Color("#ff3048")
const CRACK_BLUE := Color("#258aff")
const ICE := Color("#3abcff")
const SKY := Color("#a5ecff")
const GOLD := Color("#ffbd77")
const CORE := Color("#fff1c8")
const SURFACE := Color("#18161c")
const SPOKES := 14

var _elapsed := -1.0:
	set(value):
		_elapsed = value
		queue_redraw()

var _shards: Array[Dictionary] = []
var _seams: Array[Dictionary] = []

@onready var modes: HBoxContainer = $Modes
@onready var pantheon_button: Button = $Modes/PantheonButton
@onready var free_button: Button = $Modes/FreeCombatButton


func _ready() -> void:
	_style_button(pantheon_button, Color("#761f2a"), Color("#ff7266"))
	_style_button(free_button, Color("#123d79"), Color("#5dc5ff"))
	resized.connect(_prepare_surface)
	_prepare_surface()


func _style_button(button: Button, fill: Color, rim: Color) -> void:
	var face := UITheme.panel_style(fill, rim, 3, 12)
	button.add_theme_stylebox_override("normal", face)
	button.add_theme_stylebox_override("disabled", face)
	button.add_theme_color_override("font_disabled_color", button.get_theme_color("font_color"))
	button.add_theme_stylebox_override("hover", UITheme.panel_style(
		fill.lightened(0.13), rim.lightened(0.28), 3, 12))
	button.add_theme_stylebox_override("pressed", UITheme.panel_style(
		fill.darkened(0.25), rim.darkened(0.12), 3, 12))


func play(summary: Control, lift: float, reduced: bool) -> void:
	Audio.play_sfx(AudioCatalog.SFX_EXTRA_CONTENT_CHARGE)
	modes.modulate.a = 0.0
	pantheon_button.disabled = true
	free_button.disabled = true
	var resting_z := z_index
	var tween := create_tween().set_parallel()
	if reduced:
		tween.tween_property(modes, "modulate:a", 1.0, 0.30)
	else:
		_elapsed = 0.0
		z_index = 4
		summary.position.y = lift
		tween.tween_property(self, "_elapsed", CHARGE_TIME + BURST_TIME, CHARGE_TIME + BURST_TIME)
		tween.tween_property(summary, "position:y", 0.0, RISE_TIME) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tween.tween_property(modes, "modulate:a", 1.0, 0.50).set_delay(CHARGE_TIME) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await tween.finished
	_elapsed = -1.0
	z_index = resting_z
	pantheon_button.disabled = false
	free_button.disabled = false


## Les branches sortent de la zone d'impact. Les arêtes internes découpent les éclats.
func _prepare_surface() -> void:
	_shards.clear()
	_seams.clear()
	if size.x <= 48.0 or size.y <= 20.0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 4839
	var origin := _impact_center()
	var inner := PackedVector2Array()
	var outer := PackedVector2Array()
	for index in SPOKES:
		var ray := Vector2.from_angle(TAU * (index + rng.randf_range(-0.36, 0.36)) / SPOKES)
		var reach := ray * Vector2(size.x * 0.39, size.y * 0.96)
		var edge := origin + reach * rng.randf_range(0.64, 1.10)
		var join := origin.lerp(edge, rng.randf_range(0.23, 0.72))
		inner.append(join)
		outer.append(edge)
		_add_seam([origin, join, edge], rng.randf_range(0.00, 0.23), rng.randf_range(0.64, 1.0))
		var spread := ray.rotated(rng.randf_range(-0.37, 0.37)) * Vector2(size.x * 0.25, size.y * 2.8)
		var branch := _jagged_path(edge, spread * rng.randf_range(0.50, 1.05), rng)
		_add_seam(branch, rng.randf_range(0.32, 0.49), rng.randf_range(0.59, 0.92))
		for fork in [-1.0, 1.0]:
			var offshoot := spread.rotated(fork * rng.randf_range(0.56, 1.22)) * rng.randf_range(0.32, 0.70)
			_add_seam(_jagged_path(branch[1 if fork < 0.0 else 2], offshoot, rng),
				rng.randf_range(0.46, 0.70), rng.randf_range(0.32, 0.64))
	for index in SPOKES:
		var next := (index + 1) % SPOKES
		_add_seam([inner[index], inner[next]], rng.randf_range(0.26, 0.52), rng.randf_range(0.34, 0.78))
		_add_piece([origin, inner[index], inner[next]], origin, rng)
		_add_piece([inner[index], outer[index], outer[next], inner[next]], origin, rng)
	_add_residual_cracks(rng)
	queue_redraw()


## Les fissures persistantes restent dans la rangée du bouton, hors des libellés.
func _add_residual_cracks(rng: RandomNumberGenerator) -> void:
	for side in 2:
		var inward := 1.0 if side == 0 else -1.0
		var edge := size.x * side
		for index in 5:
			var y := size.y * (index + 0.5) / 5.0
			var start := Vector2(edge + inward * rng.randf_range(86.0, 110.0), y)
			var spread := Vector2(-inward * rng.randf_range(58.0, 115.0),
				(y - size.y * 0.5) * 0.27 + rng.randf_range(-18.0, 18.0))
			var crack := _jagged_path(start, spread, rng)
			var fork := _jagged_path(crack[2], Vector2(inward * rng.randf_range(-20.0, 20.0),
				rng.randf_range(17.0, 32.0) * (1.0 if index % 2 == side else -1.0)), rng)
			for path: PackedVector2Array in [crack, fork]:
				for point in path.size():
					path[point].y = clampf(path[point].y, 4.0, size.y - 4.0)
				_add_seam(path, rng.randf_range(0.49, 0.72), rng.randf_range(0.46, 0.93), true)
		var rim := size.y * side
		for index in 4:
			var x := size.x * (0.20 + 0.20 * index + rng.randf_range(-0.035, 0.035))
			var reach := rng.randf_range(28.0, 64.0) * (1.0 if index % 2 == side else -1.0)
			_add_seam([
				Vector2(x, rim + inward * 15.0),
				Vector2(x + reach * 0.22, rim + inward * 5.0),
				Vector2(x + reach * 0.60, rim + inward * 7.0),
				Vector2(x + reach, rim + inward * 2.0),
			], rng.randf_range(0.52, 0.72), rng.randf_range(0.50, 0.76), true)


func _impact_center() -> Vector2:
	return size * Vector2(0.5, 0.56)


func _jagged_path(start: Vector2, spread: Vector2, rng: RandomNumberGenerator) -> PackedVector2Array:
	var kink := spread.orthogonal() * rng.randf_range(0.09, 0.21)
	if rng.randf() < 0.5:
		kink = -kink
	return PackedVector2Array([
		start, start + spread * 0.28 + kink, start + spread * 0.61 - kink * 0.70, start + spread,
	])


func _add_piece(points: PackedVector2Array, origin: Vector2, rng: RandomNumberGenerator) -> void:
	var center := Vector2.ZERO
	for point in points:
		center += point
	center /= points.size()
	var direction := ((center - origin) / size).normalized().rotated(rng.randf_range(-0.60, 0.60))
	for index in points.size():
		points[index] -= center
	_shards.append({
		"position": center,
		"velocity": direction * rng.randf_range(460.0, 1150.0),
		"spin": rng.randf_range(-11.0, 11.0),
		"life": rng.randf_range(0.92, BURST_TIME),
		"color": SURFACE.lerp(Color("#9a373a") if center.x < origin.x else Color("#245d9c"),
			rng.randf_range(0.10, 0.72)),
		"points": points,
	})


func _add_seam(points: PackedVector2Array, delay: float, heat: float, remains: bool = false) -> void:
	_seams.append({"points": points, "delay": delay, "heat": heat, "remains": remains})


func _draw() -> void:
	if _elapsed < 0.0:
		_draw_cracks(1.0, 0.0, RESIDUAL_LIGHT)
	elif _elapsed < CHARGE_TIME:
		_draw_charge(_impact_center(), _elapsed / CHARGE_TIME)
	else:
		_draw_burst(_impact_center(), _elapsed - CHARGE_TIME)


func _draw_charge(center: Vector2, progress: float) -> void:
	var strength := smoothstep(0.0, 1.0, progress)
	_draw_cracks(smoothstep(0.03, 0.89, progress), strength)
	for index in 28:
		var phase := fposmod(progress * (1.3 + float(index % 5) * 0.18)
			+ float(index) * 0.381966, 1.0)
		var angle := float(index) * 2.399963 + phase * 1.12
		var radius := 1.0 - phase
		var point := center + Vector2.from_angle(angle) * Vector2(size.x * 0.54, 280.0) * radius
		var tail := center + Vector2.from_angle(angle - 0.15) * Vector2(size.x * 0.54, 280.0) * (radius + 0.09)
		var brightness := sin(phase * PI) * strength
		var left := point.x < center.x
		draw_line(tail, point, Color(EMBER if left else ICE, brightness * 0.72), 2.0 + 2.0 * strength, true)
		draw_circle(point, 2.0 + 2.3 * strength, Color(GOLD if left else SKY, brightness), true, -1.0, true)
	_draw_glow(center, 18.0 + 128.0 * strength, strength)
	_draw_glow(center, size.x * 0.25, pow(strength, 4.0) * 0.44)
	var orbit := 18.0 + 18.0 * strength
	var arc_rotation := progress * TAU
	draw_arc(center, orbit, arc_rotation, arc_rotation + PI * 0.95, 24, Color(GOLD, strength), 3.0, true)
	draw_arc(center, orbit * 1.35, -arc_rotation, -arc_rotation + PI * 0.66, 24, Color(ICE, strength), 2.0, true)
	draw_circle(center, 5.0 + 11.0 * strength, Color(CORE, strength), true, -1.0, true)


func _draw_burst(center: Vector2, elapsed: float) -> void:
	var shock := exp(-elapsed * 5.2)
	var spread := 1.0 - exp(-elapsed * 3.2)
	_draw_cracks(1.0, shock * shock, RESIDUAL_LIGHT * (1.0 - shock))
	_draw_glow(center, lerpf(125.0, 260.0, spread), shock)
	var flare := exp(-elapsed * 13.0)
	draw_line(center, center - Vector2(280.0, 0.0), Color(EMBER, flare * 0.85), 19.0, true)
	draw_line(center, center + Vector2(280.0, 0.0), Color(ICE, flare * 0.85), 19.0, true)
	draw_line(center - Vector2(160.0, 0.0), center + Vector2(160.0, 0.0),
		Color(CORE, flare), 5.0, true)
	draw_set_transform(center, 0.0, Vector2(1.0, 0.64))
	var radius := 51.0 + spread * 490.0
	draw_arc(Vector2.ZERO, radius, PI * 0.5, PI * 1.5, 24, Color(GOLD, shock * 0.8), 3.5, true)
	draw_arc(Vector2.ZERO, radius, -PI * 0.5, PI * 0.5, 24, Color(SKY, shock * 0.8), 3.5, true)
	draw_set_transform(Vector2.ZERO)
	for shard in _shards:
		var life := float(shard["life"])
		if elapsed >= life:
			continue
		var alpha := 1.0 - smoothstep(life * 0.43, life, elapsed)
		var velocity: Vector2 = shard["velocity"]
		var point: Vector2 = shard["position"] + velocity * (1.0 - exp(-elapsed * 1.65)) / 1.65
		point.y += 230.0 * elapsed * elapsed
		var tail := point - velocity * 0.025 * shock
		var left := point.x < center.x
		draw_line(tail, point, Color(EMBER if left else ICE, alpha * shock), 2.0, true)
		draw_set_transform(point, float(shard["spin"]) * elapsed, Vector2.ONE)
		var points: PackedVector2Array = shard["points"]
		draw_colored_polygon(points, Color(shard["color"], alpha))
		draw_line(points[0], points[1], Color(GOLD if left else SKY, alpha * (0.35 + shock * 0.65)), 2.0, true)
		draw_set_transform(Vector2.ZERO)


func _draw_glow(center: Vector2, radius: float, intensity: float) -> void:
	for layer in range(7, 0, -1):
		var fraction := float(layer) / 7.0
		var offset := Vector2(radius * fraction * 0.34, 0.0)
		var alpha := intensity * lerpf(0.15, 0.025, fraction)
		draw_circle(center - offset, radius * fraction, Color(GOLD.lerp(EMBER, fraction), alpha))
		draw_circle(center + offset, radius * fraction, Color(SKY.lerp(ICE, fraction), alpha))
	draw_circle(center, radius * 0.105, Color(CORE, intensity), true, -1.0, true)


func _draw_cracks(fracture: float, light: float, residual: float = 0.0) -> void:
	for seam in _seams:
		var intensity := light + residual if seam["remains"] else light
		var advance := clampf((fracture - float(seam["delay"])) * 4.8, 0.0, 1.0)
		if advance <= 0.0 or intensity <= 0.0:
			continue
		var points: PackedVector2Array = seam["points"]
		var traveled := advance * float(points.size() - 1)
		var heat := float(seam["heat"])
		var brightness := minf(1.0, intensity * (0.65 + heat))
		var width := lerpf(1.4, 4.0, heat)
		for index in ceili(traveled):
			var start := points[index]
			var end := start.lerp(points[index + 1], minf(1.0, traveled - index))
			var left := start.x + end.x < size.x
			var base := CRACK_RED if left else CRACK_BLUE
			var hot := EMBER if left else ICE
			draw_line(start, end, Color(base, brightness * 0.23), width * 3.4, true)
			draw_line(start, end, Color(base.lerp(hot, heat * light * 0.52), brightness), width, true)
			draw_line(start, end, Color(CORE, brightness * heat * light * 0.63), width * 0.37, true)
