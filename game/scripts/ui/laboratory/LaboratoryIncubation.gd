## Confirme une création ou une amélioration et révèle la forme acquise.
extends Control

const TankView := preload("res://scripts/ui/laboratory/LaboratoryTank.gd")
const Preferences := preload("res://scripts/ui/laboratory/LaboratoryPreferences.gd")
const Config := preload("res://scripts/data/economy/EconomyConfig.gd")
const MIN_DURATION := 6.4
const HIGH_TIER_DURATION := 7.3

@onready var tank: TankView = $Tank
@onready var skip_hint: Label = $Content/Header/Bar/SkipHint
@onready var title_label: Label = $Content/Header/Bar/Title
@onready var monster_label: Label = $Content/Header/Monster
@onready var status: Label = $Content/Footer/Status
@onready var confirm_button: Button = $Content/Footer/Confirm
@onready var water: AudioStreamPlayer = $Water
@onready var bubble: AudioStreamPlayer = $Bubble
@onready var flame: AudioStreamPlayer = $Flame
@onready var reveal_sound: AudioStreamPlayer = $RevealSound
@onready var return_button: Button = $Content/Footer/Return

var scene_changer: Callable
var _request: Dictionary = {}
var _economy := EconomyService.new()
var _lineage := ""
var _level := -1
var _before: Dictionary = {}
var _started := false
var _target: Dictionary = {}
var _accent := Color("#b09ed1")
var _tween: Tween
var _finished := false
var _can_skip := false
var _tap := TapGesture.new()


func _ready() -> void:
	var tree := get_tree()
	if tree.has_meta("laboratory_incubation"):
		_request = tree.get_meta("laboratory_incubation")
		tree.remove_meta("laboratory_incubation")
	_lineage = str(_request.get("lineage", ""))
	_level = int(_request.get("level", -1))
	var inventory := PlayerInventory.from_dict(PlayerData.inventory_dict())
	if _lineage.is_empty() or _level < 0 or inventory.unlocked_level(_lineage) != _level:
		_return_to_lab.call_deferred()
		return
	var access := ProgressionAccessService.new().state()
	tank.set_lab_tier(access.lab_tier)
	var offer := _economy.card_offer(_lineage, inventory, access, Config.get_config())
	var target_id := str(offer.get("monster_id", ""))
	_target = MonsterLoader.get_monster(target_id)
	if _target.is_empty():
		_return_to_lab.call_deferred()
		return
	_before = MonsterLoader.get_monster(MonsterLoader.variant_id(_lineage, _level))
	var family := MonsterLoader.monster_affinity(target_id)
	_accent = Color(str(MonsterLoader.get_god(family).get("color", "#a99bc7")))
	monster_label.text = str(_target.get("name", ""))
	title_label.text = "CRÉATION" if _before.is_empty() else "ÉVOLUTION"
	title_label.add_theme_color_override("font_color", _accent.lightened(0.55))
	status.add_theme_color_override("font_color", _accent.lightened(0.54))
	confirm_button.add_theme_stylebox_override("normal", UITheme.panel_style(
		_accent.darkened(0.64), _accent.darkened(0.18), 2, 12))
	return_button.add_theme_stylebox_override("normal", UITheme.panel_style(
		Color(0.12, 0.11, 0.15, 0.72), Color(_accent, 0.33), 1, 11))
	var focus := UITheme.panel_style(Color.TRANSPARENT, _accent.lightened(0.34), 2, 12)
	focus.draw_center = false
	for button in [confirm_button, return_button]:
		button.add_theme_stylebox_override("focus", focus)
		button.add_theme_color_override("font_color", Color("#f0eee7"))
	var verb := "Créer" if _before.is_empty() else "Améliorer"
	confirm_button.disabled = not offer.get("ok", false)
	SoulDisplay.configure_price(confirm_button, family, verb, int(offer.get("price", 0)))
	status.text = str(offer.get("reason", ""))
	status.visible = not status.text.is_empty()
	Audio.set_button_silent(confirm_button)
	confirm_button.pressed.connect(_confirm)
	return_button.pressed.connect(_return_to_lab)
	tank.show_card(_target if _before.is_empty() else _before, _accent, _before.is_empty())
	water.play()
	if confirm_button.disabled:
		return_button.grab_focus()
	else:
		confirm_button.grab_focus()


func _confirm() -> void:
	if _started or confirm_button.disabled:
		return
	_started = true
	var result := _economy.improve_card(_lineage, _level)
	if not result.get("ok", false):
		_started = false
		status.text = str(result.get("reason", "Action indisponible."))
		status.show()
		return
	confirm_button.hide()
	return_button.hide()
	status.hide()
	_can_skip = Preferences.can_skip()
	skip_hint.visible = _can_skip
	var target_id := str(_target.get("id", ""))
	var high_tier := MonsterLoader.monster_power_tier(target_id) == 4
	var duration := HIGH_TIER_DURATION if high_tier else MIN_DURATION
	tank.begin(_before, _target, _accent, 1.38 if high_tier else 1.0)
	bubble.play()
	_tween = create_tween().set_parallel(true)
	_tween.tween_method(tank.advance, 0.0, 1.0, duration)
	_tween.tween_callback(flame.play).set_delay(duration * 0.35)
	_tween.tween_callback(reveal_sound.play).set_delay(duration * 0.73)
	_tween.chain().tween_callback(_finish.bind(true))


func _finish(full_reveal: bool) -> void:
	if _finished:
		return
	_finished = true
	bubble.stop()
	flame.stop()
	if full_reveal:
		Preferences.record_full_reveal()
	else:
		reveal_sound.stop()
	if is_instance_valid(_tween) and _tween.is_running():
		_tween.kill()
	_tween = null
	tank.show_card(_target, _accent)
	status.text = "Niveau %d acquis" % int(_target.get("level", 1))
	status.show()
	skip_hint.hide()
	return_button.show()
	return_button.grab_focus()


func _return_to_lab() -> void:
	var tree := get_tree()
	tree.set_meta("laboratory_target", _request.get("catalogue", {}))
	GameRoutes.go_with_override(tree, scene_changer, GameRoutes.LABORATORY)


func _back() -> void:
	if _finished or not _started:
		_return_to_lab()
	elif _can_skip:
		_finish(false)


func _input(event: InputEvent) -> void:
	if _started and _can_skip and not _finished and _tap.update(event, self) == TapGesture.Result.TAP:
		get_viewport().set_input_as_handled()
		_finish(false)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_back()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_node_ready():
		_back()
