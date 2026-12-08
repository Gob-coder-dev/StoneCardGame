extends Control

const Challenges := preload("res://scripts/application/campaign/BossChallenges.gd")
const Routes := preload("res://scripts/ui/GameRoutes.gd")
const TouchButton := preload("res://scripts/ui/input/TouchButton.gd")
const HONOR := "L’HONNEUR ET LA GLOIRE"

@onready var cards: GridContainer = $Content/Scroll/Cards
@onready var status: Label = $Content/Status
@onready var back: Button = $Content/Header/Back


func _ready() -> void:
	back.pressed.connect(_on_back)
	if not Challenges.available():
		_show_status("Remportez le marathon du Pr. Stone pour débloquer ces défis.")
		return
	for god in MonsterLoader.get_all_gods():
		_add_challenge(god)


func _add_challenge(god: Dictionary) -> void:
	var accent := Color(str(god.get("color", "#e7a282")))
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var frame := UITheme.panel_style(Color("#21161b"), accent.darkened(0.35), 2, 20)
	frame.set_content_margin_all(18)
	panel.add_theme_stylebox_override("panel", frame)
	cards.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)
	var portrait := TextureRect.new()
	portrait.custom_minimum_size.y = 205
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture = load(str(god["asset"])) as Texture2D
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(portrait)
	column.add_child(_label(str(god["name"]).to_upper(), 42, accent))
	column.add_child(_label("DIFFICULTÉ MAX", 26, UITheme.COL_TEXT))
	column.add_child(_label("PUISSANCE DES CARTES MAX", 22, UITheme.COL_TEXT))
	column.add_child(_label("RÉCOMPENSE", 19, UITheme.COL_TEXT_DIM))
	column.add_child(_label(HONOR, 28, Color("#ffd299")))
	var launch := TouchButton.new()
	launch.theme_type_variation = &"PrimaryButton"
	launch.custom_minimum_size.y = 68
	launch.text = "AFFRONTER • FT3"
	launch.add_theme_font_size_override("font_size", 30)
	launch.pressed.connect(_launch.bind(str(god["id"])))
	column.add_child(launch)


static func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.custom_minimum_size.y = font_size + 8
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _launch(god_id: String) -> void:
	var problem := Challenges.begin(god_id)
	if problem != "":
		_show_status(problem)
		return
	Routes.go(get_tree(), Routes.PRE_BATTLE)


func _show_status(message: String) -> void:
	status.text = message
	status.show()


func _on_back() -> void:
	Routes.go(get_tree(), Routes.MAIN_MENU)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_back()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_on_back()
