extends Control

const Challenges := preload("res://scripts/application/campaign/BossChallenges.gd")
const Progress := preload("res://scripts/domain/BossChallengeProgress.gd")
const Routes := preload("res://scripts/ui/GameRoutes.gd")
const CardScene := preload("res://scenes/ui/PantheonCard.tscn")
const Card := preload("res://scripts/ui/pantheon/PantheonCard.gd")
const SCROLL_KEY := &"pantheon_scroll"

@onready var scroll: ScrollContainer = $Content/Scroll
@onready var cards: VBoxContainer = $Content/Scroll/Cards
@onready var status: Label = $Content/Status
@onready var back: Button = $Content/Header/Back
@onready var challenge := $Challenge
@onready var hint: PanelContainer = $Hint
@onready var hide_hint: Timer = $HideHint
var scene_changer: Callable


func _ready() -> void:
	back.pressed.connect(_on_back)
	challenge.fight_requested.connect(_launch)
	challenge.edit_requested.connect(_leave.bind(ScreenId.COLLECTION))
	hide_hint.timeout.connect(hint.hide)
	scroll.get_v_scroll_bar().value_changed.connect(_on_scroll)
	hint.add_theme_stylebox_override("panel", UITheme.panel_style(
		UITheme.COL_BG, UITheme.COL_WARNING, 3, 18))
	$Background.set_god({"color": "#e9ab65", "secondary_color": "#bd6946"})
	var insertion: Dictionary = get_tree().get_meta(Routes.PANTHEON_INSERTION, {})
	get_tree().remove_meta(Routes.PANTHEON_INSERTION)
	if not Challenges.available():
		$Content/Summary.hide()
		_show_status("Remportez le marathon du Pr. Stone pour débloquer le Panthéon.")
		return
	var gods := DivineCatalog.gods(DivineCatalog.PANTHEON)
	var progress := PlayerData.pantheon_results()
	$Content/Summary/Victories.text = "%d/%d dieux vaincus" % [progress.size(), gods.size()]
	$Content/Summary/Medals.text = "%d/%d médailles" % [
		Progress.medal_count(progress), gods.size() * gods.size()]
	var target: Card
	for god in gods:
		var card := CardScene.instantiate() as Card
		cards.add_child(card)
		var new_winner := ""
		if god["id"] == insertion.get("opponent"):
			target = card
			new_winner = insertion["player"]
		card.setup(god, gods, progress, new_winner)
		card.challenge_requested.connect(_open_challenge)
		card.medal_selected.connect(_show_hint)
	# Le défilement natif ne connaît ses bornes qu'après la disposition des fiches.
	if get_tree().has_meta(SCROLL_KEY) or target != null:
		await get_tree().process_frame
		if not is_inside_tree():
			return
		scroll.scroll_vertical = int(get_tree().get_meta(SCROLL_KEY, 0))
		if target != null:
			await get_tree().process_frame
			if is_inside_tree():
				scroll.ensure_control_visible(target)


func _open_challenge(god_id: String, opener: Button) -> void:
	hint.hide()
	challenge.open(god_id, opener)


func _launch(god_id: String) -> void:
	var problem := Challenges.begin(god_id)
	if problem.is_empty():
		_leave(ScreenId.PRE_BATTLE)
	else:
		challenge.show_problem(problem)


func _show_hint(button: Button, message: String) -> void:
	$Hint/Message.text = message
	hint.show()
	hint.reset_size()
	var anchor := button.get_global_rect()
	var x := anchor.get_center().x - hint.size.x * 0.5
	var y := anchor.position.y - hint.size.y - UITheme.GAP_SMALL
	if y < $Content.position.y:
		y = anchor.end.y + UITheme.GAP_SMALL
	hint.global_position = Vector2(clampf(x, UITheme.MARGIN_SCREEN,
		size.x - hint.size.x - UITheme.MARGIN_SCREEN), y)
	hide_hint.start()


func _on_scroll(_value: float) -> void:
	hint.hide()


func _show_status(message: String) -> void:
	status.text = message
	status.show()


func _leave(route: String) -> void:
	get_tree().set_meta(SCROLL_KEY, scroll.scroll_vertical)
	Routes.go_with_override(get_tree(), scene_changer, route)


func _on_back() -> void:
	if challenge.visible:
		challenge.dismiss()
	elif hint.visible:
		hint.hide()
	else:
		_leave(ScreenId.MAIN_MENU)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_back()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_on_back()
