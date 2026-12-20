extends "res://scripts/ui/combat/animations/CardRevealAnimation.gd"

const RED := Color("#ff3455")
const LIGHT := Color("#ffe3bd")
const DURATION := 0.8
var _restore := {}
var _targets: Array[MonsterCard] = []
var _origin: Vector2

func hold(blocks: Dictionary) -> void:
	for target: MonsterCard in blocks:
		_targets.append(target)
		var shown := target.displayed_monster()
		_restore[target] = null if shown == target.get_battle_monster() else shown
		target.set_combat_preview(blocks[target])

func play(source: MonsterCard) -> void:
	_prepare(source)
	_origin = _card_transform * source.power_badge_center()
	Audio.play_sfx(AudioCatalog.SFX_ANTI_POWER)
	_start(DURATION)

func _update_preview() -> void:
	if progress >= 0.45 and not _restore.is_empty():
		_restore_preview()

func _restore_preview() -> void:
	for target in _restore:
		if is_instance_valid(target):
			target.set_combat_preview(_restore[target])
	_restore.clear()

func _phase(start: float, end: float) -> float:
	return clampf((progress * 800.0 - start) / (end - start), 0.0, 1.0)

func _draw() -> void:
	if _square <= 0.0:
		return
	var u := _square / 240.0
	var launch := _phase(0, 220)
	if not Accessibility.reduced_motion and launch < 1:
		var alpha := sin(PI * launch)
		draw_arc(_origin, (11 + launch * 18) * u, 0, TAU, 48, Color(RED, alpha), 4*u, true)
		draw_arc(_origin, (10 + launch * 9) * u, 0, TAU, 48, Color(LIGHT, alpha), 2*u, true)
	for target in _targets:
		if is_instance_valid(target):
			var xf := get_global_transform().affine_inverse() * target.get_global_transform()
			_draw_seal(xf * (target.size * 0.5) - Vector2(0, 8*u), xf * target.power_badge_center(), u)

func _stroke(a: Vector2, b: Vector2, width: float, alpha: float, u: float) -> void:
	draw_line(a, b, Color(RED, alpha * 0.23), width + 8*u, true)
	draw_line(a, b, Color(RED, alpha), width, true)
	draw_line(a, b, Color(LIGHT, alpha), 2*u, true)

func _draw_seal(dest: Vector2, badge: Vector2, u: float) -> void:
	var still := Accessibility.reduced_motion
	var beam := minf(_phase(60, 125), 1 - _phase(305, 380))
	if not still and beam > 0:
		var q := _phase(80, 312)
		var tip := _origin.lerp(dest, q)
		draw_line(_origin, tip, Color(RED, beam * 0.47), 2*u, true)
		_stroke(_origin.lerp(dest, maxf(0, q - 0.48)), tip, 5*u, beam, u)
	var rise := _phase(260, 360)
	if rise <= 0:
		return
	var retract := 0.0 if still else ease(_phase(465, 780), 0.33)
	var p := dest.lerp(badge, retract)
	var size_px := 43.0 if still else 43 * (1.26 - 0.26 * rise) + 5 * sin(PI * _phase(360, 446))
	var r := lerpf(size_px, 13, retract) * u
	var alpha := rise * (1 - _phase(695, 800))
	draw_circle(p, r, Color("#230818", alpha * 0.72))
	var start := -0.75 * PI
	var end := start + TAU * (1.0 if still else rise)
	draw_arc(p, r, start, end, 64, Color(RED, alpha * 0.23), 16*u, true)
	draw_arc(p, r, start, end, 64, Color(RED, alpha), 8*u, true)
	draw_arc(p, r, start, end, 64, Color(LIGHT, alpha), 2*u, true)
	var slash := 1.0 if still else ease(_phase(314, 386), 0.33)
	var d := Vector2.ONE * r * 0.7
	if slash > 0:
		_stroke(p - d, (p - d).lerp(p + d, slash), 9*u, alpha, u)
	var impact := _phase(360, 525)
	if still or impact <= 0 or impact >= 1:
		return
	var fade := pow(1 - impact, 2)
	draw_arc(dest, (45 + impact * 31)*u, 0, TAU, 64, Color("#ff9b95", fade), 3*u, true)
	for i in range(10):
		var unit := Vector2.from_angle(i * TAU / 10 + 0.18) * u
		var a := dest + unit * (51 + impact * (25 + i % 3 * 9))
		draw_line(a, a + unit * 9 * (1 - impact), Color(LIGHT, fade), 3*u, true)
