## Suit le même seuil que le glisser-déposer et ouvre une fiche de consultation.
extends Control

signal opened

const InfoScene := preload("res://scenes/ui/MonsterInfoSheet.tscn")
const Gesture := preload("res://scripts/ui/input/DragGesture.gd")
const HOLD_SECONDS := UITheme.CARD_HOLD_SECONDS

var _allowed: Callable
var _gesture := Gesture.new()
var _source: MonsterCard
var _elapsed := 0.0
var _sheet: MonsterInfoSheet
var _outline: StyleBoxFlat


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 60
	_outline = UITheme.focus_ring(14)
	_sheet = InfoScene.instantiate() as MonsterInfoSheet
	add_child(_sheet)
	_sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sheet.configure_combat()
	_sheet.visibility_changed.connect(_on_sheet_visibility)
	set_process(false)
	set_process_input(false)


func setup(allowed: Callable) -> void:
	_allowed = allowed


func begin(card: MonsterCard, pointer: int, position_on_canvas: Vector2) -> void:
	if _sheet.visible or not _allowed.call():
		return
	if _gesture.is_active():
		# Deux appuis simultanés ne doivent pas ouvrir la fiche.
		_cancel_hold()
		return
	_source = card
	_elapsed = 0.0
	_gesture.begin(pointer, position_on_canvas)
	set_process(true)
	set_process_input(true)


func inspect(card: MonsterCard) -> void:
	if _sheet.visible or not _allowed.call():
		return
	_cancel_hold()
	_source = card
	_open_sheet(card)


func back() -> bool:
	return (is_instance_valid(_sheet) and _sheet.visible and _sheet.close_power_help()) or close()


func close() -> bool:
	if not is_instance_valid(_sheet):
		return false
	if _sheet.visible:
		_sheet.close_sheet()
		return true
	_cancel_hold()
	return false


func _process(delta: float) -> void:
	if not is_instance_valid(_source) or not _source.is_visible_in_tree() or not _allowed.call():
		close()
		return
	if _sheet.visible:
		_sheet.update_combat_card(_source)
	else:
		_elapsed += delta
		if _elapsed >= HOLD_SECONDS:
			_open_sheet(_source)
	queue_redraw()


func _open_sheet(card: MonsterCard) -> void:
	# La levée du doigt doit terminer la consultation, pas sélectionner ni poser la carte.
	card.cancel_tap()
	opened.emit()
	_sheet.open_in_combat(card)
	set_process(true)
	queue_redraw()


func _input(event: InputEvent) -> void:
	if _sheet.visible:
		if event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag:
			_gesture.update(event)
			get_viewport().set_input_as_handled()
			if not _gesture.is_active():
				set_process_input(false)
		return
	if _gesture.update(event) != Gesture.Result.NONE:
		_cancel_hold()


func _draw() -> void:
	if not is_instance_valid(_source):
		return
	var alpha := 1.0 if _sheet.visible or Accessibility.reduced_motion \
		else lerpf(0.18, 1.0, clampf(_elapsed / HOLD_SECONDS, 0.0, 1.0))
	_outline.border_color = Color(UITheme.COL_ACCENT_LIGHT, alpha)
	draw_set_transform_matrix(get_global_transform_with_canvas().affine_inverse() * _source.get_global_transform_with_canvas())
	draw_style_box(_outline, Rect2(Vector2.ZERO, _source.size).grow(2.0))


func _on_sheet_visibility() -> void:
	if not _sheet.visible:
		_cancel_hold()


func _cancel_hold() -> void:
	_gesture.cancel()
	_source = null
	set_process(false)
	set_process_input(false)
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_gesture.cancel()
		set_process_input(false)
		if is_instance_valid(_sheet) and not _sheet.visible:
			_cancel_hold()
