## Fiche d'un adversaire. Les médailles servent uniquement à consulter le palmarès.
extends PanelContainer

signal challenge_requested(opponent_id: String, opener: Button)
signal medal_selected(button: Button, message: String)

const Medal := preload("res://scripts/ui/pantheon/PantheonMedal.gd")
const TouchButton := preload("res://scripts/ui/input/TouchButton.gd")
const GOLD := Color("#ffd487")

@onready var portrait: TextureRect = $Row/Portrait
@onready var god_name: Label = $Row/Details/Identity/Names/God
@onready var title: Label = $Row/Details/Identity/Names/Title
@onready var mark: Control = $Row/Details/Identity/Mark
@onready var medals: HBoxContainer = $Row/Details/Medals
@onready var launch: Button = $Row/Details/Launch

var _accent: Color
var _halo := GradientTexture2D.new()


func setup(opponent: Dictionary, gods: Array, progress: Dictionary, new_winner := "") -> void:
	var id: String = opponent["id"]
	var winners: Array = progress.get(id, [])
	var complete := winners.size() == gods.size()
	_accent = Color(opponent["color"])
	var edge := GOLD if complete else (_accent if progress.has(id) else UITheme.COL_BORDER)
	var style := UITheme.panel_style(UITheme.COL_PANEL_BG.lerp(_accent, 0.055), edge,
		4 if complete else 2, 24)
	style.set_content_margin_all(24)
	add_theme_stylebox_override("panel", style)
	portrait.texture = load(opponent["asset"])
	portrait.resized.connect(queue_redraw)
	_halo.fill = GradientTexture2D.FILL_RADIAL
	_halo.fill_from = Vector2(0.5, 0.5)
	_halo.fill_to = Vector2(1.0, 0.5)
	_halo.gradient = Gradient.new()
	_halo.gradient.colors = PackedColorArray([Color(_accent, 0.42), Color(_accent, 0.0)])
	god_name.text = str(opponent["name"]).to_upper()
	god_name.add_theme_color_override("font_color", _accent.lightened(0.3))
	var epithet: String = opponent["title"]
	title.text = epithet.left(1).to_upper() + epithet.substr(1)
	title.add_theme_color_override("font_color", UITheme.COL_TEXT_DIM)
	mark.visible = progress.has(id)
	mark.draw.connect(_draw_mark.bind(complete))
	launch.pressed.connect(challenge_requested.emit.bind(id, launch))
	for god in gods:
		var earned := winners.has(god["id"])
		var medal := _add_medal(god, opponent["name"], earned)
		if earned and god["id"] == new_winner:
			medal.insert()


func _add_medal(god: Dictionary, opponent: String, earned: bool) -> Medal:
	var button := TouchButton.new()
	button.name = god["id"]
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.flat = true
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "hover_pressed", "pressed"]:
		button.add_theme_stylebox_override(state, empty)
	button.add_theme_stylebox_override("focus", UITheme.focus_ring(14))
	var medal := Medal.new(god, earned)
	button.add_child(medal)
	medal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var message := "Victoire %s contre %s" % [Medal.of_god(god["name"]), opponent] if earned \
		else "Battez %s avec %s\npour obtenir cette médaille." % [opponent, god["name"]]
	button.accessibility_name = message
	button.pressed.connect(medal_selected.emit.bind(button, message))
	medals.add_child(button)
	return medal


## Le halo et les anneaux passent derrière l'illustration transparente.
func _draw() -> void:
	if not is_node_ready() or portrait.texture == null:
		return
	var center := portrait.global_position - global_position + portrait.size * 0.5
	var radius := minf(portrait.size.x, portrait.size.y) * 0.51
	draw_texture_rect(_halo, Rect2(center - Vector2.ONE * radius, Vector2.ONE * radius * 2.0), false)
	for i in 4:
		var angle := i * PI * 0.5
		draw_arc(center, radius * 0.91, angle + 0.09, angle + PI * 0.5 - 0.09, 40,
			Color(_accent, 0.5), 3.0, true)
		draw_arc(center, radius, angle + 0.32, angle + PI * 0.5 - 0.32, 32,
			Color(_accent, 0.25), 2.0, true)
		draw_circle(center + Vector2.from_angle(angle) * radius * 0.91, 4.0, _accent)


func _draw_mark(complete: bool) -> void:
	var ink := GOLD if complete else _accent.lightened(0.32)
	var center := mark.size * 0.5
	mark.draw_circle(center, 38, Color(ink, 0.08))
	mark.draw_circle(center, 38, ink, false, 3.0, true)
	mark.draw_set_transform(center)
	if complete:
		draw_crown(mark)
	else:
		mark.draw_polyline(PackedVector2Array([Vector2(-19, -1), Vector2(-5, 13),
			Vector2(20, -14)]), ink, 7.0, true)


static func draw_crown(canvas: Control) -> void:
	canvas.draw_colored_polygon(PackedVector2Array([Vector2(-24, -12), Vector2(-11, -3),
		Vector2(0, -21), Vector2(11, -3), Vector2(24, -12), Vector2(18, 11),
		Vector2(-18, 11)]), GOLD)
	canvas.draw_line(Vector2(-17, 17), Vector2(17, 17), GOLD, 4.0)
