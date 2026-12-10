## Révèle un achat déjà enregistré et revient à la carte qui l’a lancé.
extends Control

const TankView := preload("res://scripts/ui/laboratory/LaboratoryTank.gd")
const Preferences := preload("res://scripts/ui/laboratory/LaboratoryPreferences.gd")
const MIN_DURATION := 6.4
const HIGH_TIER_DURATION := 7.3

@onready var tank: TankView = $Content/Tank
@onready var skip_hint: Label = $Content/Bar/SkipHint
@onready var title_label: Label = $Content/Bar/Title
@onready var monster_label: Label = $Content/Monster
@onready var status: Label = $Content/Footer/Status
@onready var return_button: Button = $Content/Footer/Return

var scene_changer: Callable
var _receipt: Dictionary = {}
var _target: Dictionary = {}
var _accent := Color("#b09ed1")
var _tween: Tween
var _finished := false
var _can_skip := false
var _tap := TapGesture.new()


func _ready() -> void:
	var tree := get_tree()
	if tree.has_meta("laboratory_incubation"):
		_receipt = tree.get_meta("laboratory_incubation")
		tree.remove_meta("laboratory_incubation")
	var target_id := str(_receipt.get("target", ""))
	_target = MonsterLoader.get_monster(target_id)
	if _target.is_empty() or not PlayerData.owns_monster(target_id):
		_return_to_lab.call_deferred()
		return
	var before := MonsterLoader.get_monster(str(_receipt.get("previous", "")))
	var family := MonsterLoader.monster_affinity(target_id)
	_accent = Color(str(MonsterLoader.get_god(family).get("color", "#a99bc7")))
	monster_label.text = str(_target.get("name", ""))
	title_label.text = "CRÉATION" if before.is_empty() else "ÉVOLUTION"
	title_label.add_theme_color_override("font_color", _accent.lightened(0.55))
	status.add_theme_color_override("font_color", _accent.lightened(0.54))
	return_button.add_theme_stylebox_override("normal", UITheme.panel_style(
		_accent.darkened(0.60), _accent.lightened(0.25), 2, 12))
	return_button.add_theme_color_override("font_color", Color("#f0eee7"))
	return_button.pressed.connect(_return_to_lab)
	_can_skip = Preferences.can_skip()
	skip_hint.visible = _can_skip

	var high_tier := MonsterLoader.monster_power_tier(target_id) == 4
	var duration := HIGH_TIER_DURATION if high_tier else MIN_DURATION
	tank.begin(before, _target, _accent, 1.38 if high_tier else 1.0)
	Audio.play_sfx(AudioCatalog.SFX_WOOSH)
	_tween = create_tween().set_parallel(true)
	_tween.tween_method(tank.advance, 0.0, 1.0, duration)
	_tween.tween_callback(Audio.play_sfx.bind(AudioCatalog.SFX_LITTLE_FLAME)).set_delay(duration * 0.35)
	_tween.tween_callback(Audio.play_sfx.bind(AudioCatalog.SFX_REVEAL)).set_delay(duration * 0.73)
	_tween.chain().tween_callback(_finish.bind(true))


func _finish(full_reveal: bool) -> void:
	if _finished:
		return
	_finished = true
	if full_reveal:
		Preferences.record_full_reveal()
	if is_instance_valid(_tween) and _tween.is_running():
		_tween.kill()
	_tween = null
	tank.show_card(_target, _accent)
	status.text = "Niveau %d acquis" % int(_target.get("level", 1))
	skip_hint.hide()
	return_button.show()
	return_button.grab_focus()


func _return_to_lab() -> void:
	var tree := get_tree()
	tree.set_meta("laboratory_target", _receipt.get("catalogue", {}))
	GameRoutes.go_with_override(tree, scene_changer, GameRoutes.LABORATORY)


func _back() -> void:
	if _finished:
		_return_to_lab()
	elif _can_skip:
		_finish(false)


func _input(event: InputEvent) -> void:
	if _can_skip and not _finished and _tap.update(event, self) == TapGesture.Result.TAP:
		get_viewport().set_input_as_handled()
		_finish(false)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_back()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_node_ready():
		_back()
