## Mise sous tension du décor autour de la cuve lors d'un agrandissement du laboratoire.
extends Control

signal power_ready

const TankView := preload("res://scripts/ui/laboratory/LaboratoryTank.gd")
const UPGRADE_SOUND := preload("res://data/audio/sfx/ui/labo_upgrade.wav")
const START_DELAY := 0.3
const FADE_OUT := 0.75
const BLACK_HOLD := 3.7
const FADE_IN := 0.75
const AUDIO_TAIL := 0.22
const MUSIC_GAIN_DB := -12.0

var _tank: TankView
var _target_tier: int
var _ink: Color
var _elapsed := 0.0
var _black := 0.0
var _installed := false
var _reduced := false


func play(menu: Control, tank: TankView, tier: int, accent: Color) -> Tween:
	_tank = tank
	_target_tier = tier
	_ink = accent.lightened(0.45) if tier == 4 else Color("#ffb67e")
	_reduced = Accessibility.reduced_motion
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	tank.add_child(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var sound := AudioStreamPlayer.new()
	sound.stream = UPGRADE_SOUND
	sound.bus = Audio.SFX_BUS
	add_child(sound)
	Audio.attenuate_scene_music(menu, MUSIC_GAIN_DB)

	var timeline := create_tween()
	timeline.tween_interval(START_DELAY)
	timeline.tween_method(_fade_black, 0.0, 1.0, FADE_OUT)
	timeline.tween_callback(_install)
	timeline.tween_callback(sound.play)
	# Le nouveau décor reste masqué pendant toute la lecture de la mise sous tension.
	timeline.tween_property(sound, "volume_db", -45.0, AUDIO_TAIL).set_delay(BLACK_HOLD - AUDIO_TAIL)
	timeline.tween_callback(sound.stop)
	timeline.tween_callback(power_ready.emit)
	timeline.tween_method(_reveal, 0.0, 1.0, FADE_IN)
	return timeline


func _fade_black(value: float) -> void:
	_black = value
	queue_redraw()


func _install() -> void:
	_installed = true
	_tank.set_lab_tier(_target_tier)
	if not _reduced:
		_tank.set_installation(0.0)


func _reveal(value: float) -> void:
	_elapsed = value
	if not _reduced:
		_tank.set_installation(smoothstep(0.10, 0.87, value))
	_fade_black(1.0 - value)


func _draw() -> void:
	if _black >= 1.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)
		return
	if _installed and not _reduced and is_instance_valid(_tank):
		var chamber := _tank.installation_bounds()
		_draw_pulse(chamber)
		if _target_tier == 4:
			_draw_power_lines(chamber)
		else:
			_draw_steam(chamber)
	if _black > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, _black))


func _draw_pulse(chamber: Rect2) -> void:
	var reach := smoothstep(0.34, 0.58, _elapsed)
	var opacity := sin(PI * reach) * 0.62
	var y := lerpf(chamber.position.y, chamber.end.y, reach)
	var extent := chamber.size.x * lerpf(0.12, 0.46, reach)
	var middle := chamber.get_center().x
	draw_line(Vector2(middle - extent, y), Vector2(middle + extent, y), Color(_ink, opacity * 0.29), 20.0)
	draw_line(Vector2(middle - extent, y), Vector2(middle + extent, y), Color(_ink, opacity), 4.0)


func _draw_steam(chamber: Rect2) -> void:
	for side: float in [-1.0, 1.0]:
		for plume in range(7):
			var phase := clampf((_elapsed - 0.36 - 0.018 * plume) / 0.31, 0.0, 1.0)
			var radius := chamber.size.x * lerpf(0.012, 0.055, phase) * (1.0 + 0.08 * (plume % 3))
			var x := chamber.get_center().x + side * chamber.size.x * (0.36 + 0.13 * phase + 0.025 * (plume % 3))
			var y := chamber.end.y - chamber.size.y * (0.12 + phase * (0.13 + 0.025 * plume))
			var steam := Color("#d8c2bd").lerp(_ink, 0.22)
			draw_circle(Vector2(x, y), radius, Color(steam, sin(PI * phase) * 0.30), true, -1.0, true)


func _draw_power_lines(chamber: Rect2) -> void:
	var rail_y := chamber.end.y - chamber.size.y * 0.14
	var start := Vector2(size.x * 0.16, rail_y)
	var end := Vector2(size.x * 0.84, rail_y)
	draw_line(start, end, Color(_ink, 0.35 * sin(PI * smoothstep(0.39, 0.82, _elapsed))), 3.0)
	for impulse in range(3):
		var travel := smoothstep(0.39 + 0.055 * impulse, 0.66 + 0.055 * impulse, _elapsed)
		var pin := start.lerp(end, travel)
		var opacity := sin(PI * travel) * (0.86 - 0.13 * impulse)
		draw_line(pin - Vector2(39.0, 0), pin, Color(_ink, opacity), 5.0, true)
		draw_circle(pin, 7.0, Color(_ink.lightened(0.32), opacity), true, -1.0, true)

