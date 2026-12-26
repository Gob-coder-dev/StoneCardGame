## La consultation du défi ne crée aucune session de combat.
extends Control

signal fight_requested(god_id: String)
signal edit_requested

const Challenges := preload("res://scripts/application/campaign/BossChallenges.gd")
const Card := preload("res://scripts/ui/pantheon/PantheonCard.gd")
const Medal := preload("res://scripts/ui/pantheon/PantheonMedal.gd")
const Layout := preload("res://scripts/ui/collection/CardGridLayout.gd")
const FocusScope := preload("res://scripts/ui/input/FocusScope.gd")

@onready var panel: PanelContainer = %Panel
@onready var portrait: TextureRect = %Portrait
@onready var deck: GridContainer = %Deck
@onready var reward: HBoxContainer = %Reward
@onready var badge: Control = %Badge
@onready var medal_label: Label = %MedalLabel
@onready var problem: Label = %Problem
@onready var action: Button = %Action
@onready var close_button: Button = %Close
@onready var inspector: MonsterInfoSheet = %Inspector

var _opponent_id := ""
var _accent: Color
var _complete := false
var _edit := false
var _focus := FocusScope.new()
var _controls: Array[Control] = []
var _tap := TapGesture.new()


func _ready() -> void:
	inspector.configure_combat()
	close_button.accessibility_name = "Fermer le défi"
	close_button.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	close_button.pressed.connect(dismiss)
	action.pressed.connect(_confirm)
	Audio.set_button_sfx(action, AudioCatalog.SFX_BUTTON_2)
	badge.draw.connect(_draw_badge)
	%Title.add_theme_color_override("font_color", UITheme.COL_TEXT_DIM)
	%Rules.text = "%d manches gagnantes" % SeriesRules.wins_needed(Challenges.SERIES)


func open(god_id: String, opener: Button) -> void:
	if visible:
		return
	var god := MonsterLoader.get_god(god_id)
	_focus.capture(self, opener)
	_opponent_id = god_id
	_accent = Color(god["color"])
	var ring := UITheme.focus_ring(48)
	ring.border_color = Color(_accent.lightened(0.25), 0.72)
	ring.set_border_width_all(3)
	close_button.add_theme_stylebox_override("focus", ring)
	var style := UITheme.panel_style(UITheme.COL_PANEL_BG.lerp(_accent, 0.06), _accent, 3, 32)
	style.set_content_margin_all(40)
	panel.add_theme_stylebox_override("panel", style)
	portrait.texture = load(god["asset"])
	%God.text = str(god["name"]).to_upper()
	%God.add_theme_color_override("font_color", _accent.lightened(0.3))
	var title: String = god["title"]
	%Title.text = title.left(1).to_upper() + title.substr(1)
	var progress := PlayerData.pantheon_results()
	var cards := Challenges.revealed_deck(god_id)
	_fill_deck(cards)
	_show_reward(progress.get(god_id, []))
	var unavailable := progress.has(god_id) and cards.is_empty()
	show_problem("Le deck adverse est indisponible." if unavailable else "")
	_tap.reset()
	show()
	close_button.grab_focus()


func _fill_deck(cards: Array) -> void:
	Layout.clear_children(deck)
	_controls.assign([close_button])
	for i in DeckRules.DECK_SIZE:
		if cards.is_empty():
			var back := Control.new()
			back.mouse_filter = Control.MOUSE_FILTER_IGNORE
			back.custom_minimum_size = Vector2.ONE * UITheme.CARD_DECK
			back.draw.connect(_draw_back.bind(back))
			deck.add_child(back)
		else:
			var monster := MonsterLoader.get_monster(cards[i])
			var card := Layout.make_monster_card(monster, MonsterCard.OWNER_NONE, UITheme.CARD_DECK)
			card.custom_minimum_size.x = UITheme.CARD_DECK
			card.focus_mode = Control.FOCUS_ALL
			card.card_pressed.connect(_inspect.bind(card))
			deck.add_child(card)
			_controls.append(card)
	_controls.append(action)


func _inspect(_id: String, card: MonsterCard) -> void:
	if visible and not inspector.visible:
		Audio.play_sfx(AudioCatalog.SFX_BUTTON)
		inspector.open_in_combat(card)


func _show_reward(winners: Array) -> void:
	Layout.clear_children(badge)
	var player := PlayerData.player_god_id
	_complete = winners.size() == DivineCatalog.ids(DivineCatalog.PANTHEON).size()
	badge.queue_redraw()
	reward.visible = _complete or player != ""
	if _complete:
		medal_label.text = "Collection complète"
		medal_label.add_theme_color_override("font_color", Card.GOLD)
	elif player != "":
		var god := MonsterLoader.get_god(player)
		var medal := Medal.new(god, true)
		badge.add_child(medal)
		medal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var state := "obtenue" if winners.has(player) else "à obtenir"
		medal_label.text = "Médaille %s %s" % [Medal.of_god(god["name"]), state]
		medal_label.add_theme_color_override("font_color", Color(god["color"]).lightened(0.42))


func _draw_badge() -> void:
	if _complete:
		badge.draw_set_transform(badge.size * 0.5, 0.0, Vector2.ONE * 1.5)
		Card.draw_crown(badge)


## Un dos identique pour les huit cases, sans référence au monstre masqué.
func _draw_back(back: Control) -> void:
	var center := back.size * 0.5
	var ink := _accent.lightened(0.18)
	var rect := Rect2(Vector2(10, 10), back.size - Vector2(20, 20))
	back.draw_style_box(UITheme.panel_style(UITheme.COL_BG.lerp(_accent, 0.09),
		_accent.darkened(0.36), 3, 16), rect)
	back.draw_style_box(UITheme.panel_style(Color.TRANSPARENT, Color(ink, 0.32), 2, 10), rect.grow(-9))
	back.draw_set_transform(center)
	var hex := PackedVector2Array()
	for i in 6:
		var axis := Vector2.from_angle(PI / 3.0 * i - PI * 0.5)
		hex.append(axis * 54.0)
		back.draw_circle(axis * 64.0, 3.0, Color(ink, 0.65))
	hex.append(hex[0])
	back.draw_polyline(hex, Color(ink, 0.48), 3.0, true)
	back.draw_arc(Vector2(0, -6), 13, PI, TAU, 24, ink, 6, true)
	back.draw_style_box(UITheme.panel_style(ink, ink, 0, 6), Rect2(-20, -6, 40, 30))
	back.draw_circle(Vector2(0, 6), 5, UITheme.COL_BG)
	back.draw_line(Vector2(0, 6), Vector2(0, 16), UITheme.COL_BG, 5)


func show_problem(message: String) -> void:
	var deck_error := Challenges.deck_problem()
	_edit = not deck_error.is_empty()
	problem.text = deck_error if _edit else message
	problem.visible = not problem.text.is_empty()
	action.text = "MODIFIER MON DECK" if _edit else "AFFRONTER"
	action.disabled = not _edit and problem.visible


func _confirm() -> void:
	if not visible or inspector.visible or action.disabled:
		return
	action.disabled = true
	if _edit:
		edit_requested.emit()
	else:
		fight_requested.emit(_opponent_id)


func dismiss() -> void:
	if inspector.visible:
		inspector.close_sheet()
	elif visible:
		hide()
		_focus.restore()


func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and not inspector.visible:
		_focus.handle(event, _controls, get_viewport())


func _gui_input(event: InputEvent) -> void:
	if _tap.update(event, self) == TapGesture.Result.TAP:
		dismiss()
		accept_event()
