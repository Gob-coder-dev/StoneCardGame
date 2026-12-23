extends "res://scripts/ui/free/FreeCombatControls.gd"

const Match := preload("res://scripts/application/FreeCombat.gd")
const Identity := preload("res://scripts/data/GodIdentity.gd")
const Picker := preload("res://scenes/ui/FreeDeckPicker.tscn")
const SOURCE_NAMES := {"slot0": "Deck 1", "slot1": "Deck 2", "slot2": "Deck 3",
	"random": "Aléatoire", "custom": "Personnalisé"}
const MAIN := "COMBAT LIBRE"
const ADVANCED := "PARAMÈTRES AVANCÉS"
var duel: Match
var cfg: Dictionary
var _picker: Control
var _settings := {}
var _leaving := false

func _ready() -> void:
	_setup_confirmation()
	$Content/Header/Back.pressed.connect(_back)
	if not Match.Challenges.available():
		_page(MAIN, "Remporte le marathon du Pr. Stone pour débloquer le Combat libre.")
		return
	if BattleContext.free_combat != null:
		duel = BattleContext.free_combat
	else:
		duel = Match.new()
		duel.restore()
	cfg = duel.options
	if not duel.result.is_empty():
		_results()
	else:
		_main()
		if not duel.error.is_empty():
			_error(duel.error)

func _identity(side: String) -> Dictionary:
	if side == "right" and cfg.mode == "mirror":
		return _identity("left")
	var god: String = cfg[side]
	if god == Match.RANDOM:
		return {"id": "*", "name": "Aléatoire", "color": "#c49966"}
	return Identity.player(god)

func _main() -> void:
	if BattleContext.free_combat != null:
		BattleContext.clear_campaign_node()
	duel.result.clear()
	var hint := "Seuls les decks aléatoires peuvent inclure des monstres que tu ne possèdes pas."
	_page(MAIN, "Aucun gain en combat libre. " + hint)
	$Background.set_gods(_identity("left"), _identity("right"))
	var camps := row(body, 20)
	_camp(camps, "left")
	label(camps, "VS", 48, GOLD)
	_camp(camps, "right")
	var settings := section(body)
	label(settings, "MODE DE COMBAT", 28)
	var modes := grid(settings, 2)
	for mode in GameModeRules.MODES:
		button(modes, GameModeRules.LEGACY_MODE_LABELS[GameModeRules.MODES.find(mode)], _set_option.bind("mode", mode), cfg.mode == mode, 34)
	label(settings, "DIFFICULTÉ", 28, GOLD)
	var stars := row(settings)
	for i in range(1, 7):
		star(stars, i, i <= cfg.level, _set_option.bind("level", i))
	label(settings, "VICTOIRES REQUISES", 28)
	var series := row(settings, 14)
	for format in SeriesRules.FORMATS:
		button(series, str(SeriesRules.wins_needed(format)), _set_option.bind("series", format), cfg.series == format)
	button(body, "Paramètres avancés     ›", _open_settings)
	var reset := button(body, "Réinitialiser", _reset, false, 30, 78)
	reset.flat = true
	reset.add_theme_color_override("font_color", DIM)
	primary(actions, "COMBATTRE", _launch.bind(false))
	# Seuls les choix validés ont rejoint les options du duel à ce stade.
	if duel.save_if_changed() != OK:
		_error("Impossible d’enregistrer les réglages du combat libre.")

func _camp(parent: Control, side: String) -> void:
	var box := column(parent)
	var god := _identity(side)
	var mirror: bool = side == "right" and cfg.mode == "mirror"
	var choose := Callable() if mirror else _gods.bind(side)
	label(box, "TOI" if side == "left" else "ADVERSAIRE", 30, GOLD)
	god_card(box, god, 382, choose)
	if mirror or cfg.mode in ["draft", "random"]:
		var caption := "Même deck" if mirror else ("Sélection" if cfg.mode == "draft" else "Deck aléatoire")
		label(box, caption, 33).custom_minimum_size.y = 94
	else:
		var caption: String = SOURCE_NAMES[cfg[side + "_source"]]
		if cfg[side + "_source"] == "random":
			caption = "Deck aléatoire"
		else:
			caption += "   %d/8" % duel.selected_deck(side).size()
		button(box, caption + "  ›", _sources.bind(side), false, 31)

func _reset() -> void:
	if not cfg.left_custom.is_empty() or not cfg.right_custom.is_empty():
		_ask_confirmation("Réinitialiser le Combat libre et effacer les decks personnalisés des deux camps ?",
			"RÉINITIALISER", _apply_reset)
		return
	_apply_reset()

func _apply_reset() -> void:
	duel.reset()
	cfg = duel.options
	_main()

func _set_option(key: String, value: Variant) -> void:
	cfg[key] = value
	if key == "mode" and value == "draft":
		for side in ["left", "right"]:
			if cfg[side] == "":
				cfg[side] = MonsterLoader.default_god_id()
				cfg[side + "_source"] = "random"
	_main()

func _gods(side: String) -> void:
	_page("TON DIEU" if side == "left" else "DIEU ADVERSE")
	var choices := MonsterLoader.get_all_gods()
	if cfg.mode != "draft":
		choices.append(Identity.player_godless())
	if side == "right":
		choices.append({"id": "*", "name": "Aléatoire", "color": "#c49966"})
	var list := grid(body, 2)
	for god in choices:
		god_card(list, god, 375, _choose_god.bind(side, god.id), cfg[side] == god.id)

func _choose_god(side: String, id: String) -> void:
	if cfg[side] != id and not cfg[side + "_custom"].is_empty():
		var camp := "ton camp" if side == "left" else "l’adversaire"
		_ask_confirmation("Changer de dieu effacera le deck personnalisé de %s." % camp,
			"CHANGER", _apply_god.bind(side, id))
		return
	_apply_god(side, id)

func _apply_god(side: String, id: String) -> void:
	if cfg[side] != id:
		cfg[side] = id
		cfg[side + "_custom"] = []
		var slot := PlayerData.get_selected_deck(id)
		cfg[side + "_source"] = "slot%d" % slot if side == "left" and PlayerData.get_deck(id, slot).size() == 8 else "random"
	_main()

func _sources(side: String) -> void:
	_picker = Picker.instantiate()
	$Content.hide()
	add_child(_picker)
	_picker.finished.connect(_close_picker)
	_picker.open(duel, side)

func _close_picker() -> void:
	_picker.queue_free()
	_picker = null
	$Content.show()
	_main()

func _open_settings() -> void:
	_settings = cfg.duplicate(true)
	_advanced()

func _advanced() -> void:
	var offset := scroll.scroll_vertical if title.text == ADVANCED else 0
	_page(ADVANCED)
	var settings := section(body)
	_options(settings, "PREMIER JOUEUR", "first", [0, 1, 2], ["Hasard", "Moi", "IA"])
	_options(settings, "CASES CONDAMNÉES", "blocks", [-1, 0, 1, 2], ["Hasard", "0", "1", "2"])
	button(settings, "Placement manuel", _change.bind("blocks", -2), _settings.blocks == -2)
	if _settings.blocks == -2:
		label(settings, "Touche jusqu’à deux cases à condamner.", 28)
		var board := grid(row(settings), 4)
		for i in range(16):
			var selected: bool = _settings.cells.has(i)
			var tile := button(board, "×" if selected else "", _block.bind(i), selected, 48, 122)
			tile.custom_minimum_size.x = 122
			tile.accessibility_name = "Case %d" % (i + 1)
	_toggle(settings, "Main adverse visible", "visible")
	if PlayerData.owns_monster("chamallow_n1"):
		_toggle(settings, "Monstres secrets", "secret")
	primary(actions, "CONFIRMER", _apply_settings)
	scroll.set_deferred("scroll_vertical", offset)

func _toggle(panel: Control, caption: String, key: String) -> void:
	var toggle := button(panel, "  " + caption, Callable(), false, 36, 112)
	toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	toggle.toggle_mode = true
	toggle.button_pressed = _settings[key]
	toggle.toggled.connect(func(on): _settings[key] = on)
	toggle.draw.connect(_draw_switch.bind(toggle))

func _draw_switch(toggle: Button) -> void:
	var track := StyleBoxFlat.new()
	track.set_corner_radius_all(32)
	track.bg_color = GOLD if toggle.button_pressed else Color("#675d72")
	var center := Vector2(toggle.size.x - 91, toggle.size.y * 0.5)
	toggle.draw_style_box(track, Rect2(center - Vector2(62, 32), Vector2(124, 64)))
	var knob := center + Vector2(30 if toggle.button_pressed else -30, 0)
	toggle.draw_circle(knob, 24.0, INK if toggle.button_pressed else Color.WHITE, true, -1, true)

func _apply_settings() -> void:
	for key in ["blocks", "cells", "visible", "secret", "first"]:
		cfg[key] = _settings[key]
	_main()

func _options(panel: Control, caption: String, key: String, values: Array, names: Array) -> void:
	label(panel, caption, 33, GOLD)
	var choices := row(panel)
	for i in range(values.size()):
		button(choices, names[i], _change.bind(key, values[i]), _settings[key] == values[i], 32)

func _change(key: String, value: Variant) -> void:
	_settings[key] = value
	_advanced()

func _block(i: int) -> void:
	if _settings.cells.has(i):
		_settings.cells.erase(i)
	elif _settings.cells.size() < 2:
		_settings.cells.append(i)
	_advanced()

func _launch(continuing: bool) -> void:
	if _leaving:
		return
	var started := duel.next_round() if continuing else duel.begin()
	if not started:
		_error(duel.error)
		return
	_go(duel.route())

func _results() -> void:
	var result := duel.result
	var winner: int = result.overall if result.finished else result.winner
	_page(MAIN, "Aucun gain en combat libre")
	$Background.set_gods(_identity("left"), _identity("right"))
	label(body, ["ÉGALITÉ", "VICTOIRE", "DÉFAITE"][winner], 74, GOLD)
	var camps := row(body)
	for side in ["left", "right"]:
		var panel := column(camps)
		var god := Identity.player(BattleContext.effective_player_god_id() if side == "left" else BattleContext.effective_opponent_god_id())
		portrait(panel, god, 400)
		label(panel, god.name, 44)
		label(panel, str(result.human if side == "left" else result.ai), 82, GOLD)
	if cfg.series != "ft1":
		label(body, "Victoires    %d  –  %d" % [result.wins_one, result.wins_two], 46)
	primary(actions, "REVANCHE" if result.finished else "MANCHE SUIVANTE", _launch.bind(not result.finished))
	button(actions, "MODIFIER LE COMBAT", _main)
	button(actions, "ACCUEIL", _home)

func _home() -> void:
	BattleContext.clear_campaign_node()
	_go(GameRoutes.MAIN_MENU)

func _go(path: String) -> void:
	if _leaving:
		return
	_leaving = true
	if GameRoutes.go(get_tree(), path) != OK:
		_leaving = false
		_error("Impossible d’ouvrir cet écran.")

func _back() -> void:
	if clear_dialog.is_open():
		clear_dialog.dismiss()
	elif _picker != null:
		_picker.back()
	elif title.text == MAIN:
		_home()
	else:
		_main()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_back()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_node_ready():
		_back()
