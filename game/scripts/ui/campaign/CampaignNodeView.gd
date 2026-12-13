## CampaignNodeView.gd
## Rond d'un nœud de campagne. Il reçoit un nœud déjà résolu et un état de
## progression : aucune règle de déblocage, aucun accès au profil. La forme du
## symbole distingue tutoriel, mini-boss et boss en plus de la couleur.
class_name CampaignNodeView
extends "res://scripts/ui/campaign/PathNodeButton.gd"

const ModeIcons := preload("res://scripts/ui/campaign/CampaignModeIcons.gd")
const EncounterPresenter := preload("res://scripts/ui/campaign/CampaignEncounterPresenter.gd")
const RANDOM_RING := [
	Color("#e75aa8"), Color("#9b6bc7"), Color("#5fa8ff"),
	Color("#72c7d8"), Color("#7fc95b"), Color("#ef8b45"),
]

const NodeModel := preload("res://scripts/domain/campaign/CampaignNode.gd")
const UnlockRulesModel := preload("res://scripts/domain/campaign/CampaignUnlockRules.gd")

var node_id: String = ""
var state: int = UnlockRulesModel.State.LOCKED
var chosen: bool = false
var node_type: String = NodeModel.TYPE_NORMAL

var _accent := UITheme.COL_NEON_PINK
var _opponent_kind := ""
var _mode_icon: Texture2D
var _lab_power := 0
var _style_key: String = ""


func _ready() -> void:
	text = ""
	clip_text = true
	set_process(false)
	resized.connect(_on_resized)
	# Le parent appelle configure() juste après l'ajout : inutile de construire
	# des styles verrouillés pour les remplacer dans la même frame.


func configure(node: CampaignNode, node_state: int, accent: Color,
		is_chosen: bool = false) -> void:
	visible = true
	node_id = node.id if node != null else ""
	node_type = node.type if node != null else NodeModel.TYPE_NORMAL
	_accent = accent
	chosen = is_chosen
	state = node_state
	_opponent_kind = EncounterPresenter.opponent_kind(node) if node != null else ""
	var mode := ModeIcons.for_node(node) if node != null else GameModeRules.MODE_CLASSIC
	_mode_icon = ModeIcons.icon(mode)
	var opponent := EncounterPresenter.opponent_god_label(node)
	tooltip_text = "%s • %s • %s" % [node.name, opponent, ModeIcons.label(mode)] if node != null else ""
	_lab_power = int(EncounterPresenter.lab_upgrade(node_id).get("power", 0))
	if _lab_power > 0:
		tooltip_text += " • " + EncounterPresenter.lab_upgrade_label(_lab_power)
		if state == UnlockRulesModel.State.COMPLETED:
			tooltip_text += " obtenu"
	accessibility_name = tooltip_text
	accessibility_description = UnlockRulesModel.state_label(state)
	# Même verrouillé, le niveau donne accès à sa fiche.
	disabled = node == null
	focus_mode = Control.FOCUS_NONE if disabled else Control.FOCUS_ALL
	_set_pulse(state == UnlockRulesModel.State.AVAILABLE)
	_refresh()


## Prépare le bouton pour le pool de la carte. Aucune animation ni aucun
## traitement ne doit continuer tant que le Control est détaché de la scène.
func recycle() -> void:
	_set_pulse(false)
	node_id = ""
	state = UnlockRulesModel.State.LOCKED
	chosen = false
	disabled = true
	focus_mode = Control.FOCUS_NONE
	tooltip_text = ""
	_lab_power = 0
	_style_key = ""
	visible = false


func set_chosen(value: bool) -> void:
	if chosen == value:
		return
	chosen = value
	_refresh()


func _on_resized() -> void:
	_refresh()


func _refresh() -> void:
	if node_id == "":
		return
	var diameter := maxf(minf(size.x, size.y), float(UITheme.CAMPAIGN_NODE_SIZE) * 0.4)
	var radius := int(diameter * 0.5)
	var key := "%d|%d|%s|%s" % [state, radius, _opponent_kind, _accent.to_html()]
	if key == _style_key:
		queue_redraw()
		return
	_style_key = key
	var fill := UITheme.COL_NODE_LOCKED_BG
	var border := _accent.lerp(UITheme.COL_NODE_LOCKED_BORDER, 0.43)
	var border_width := 4
	match state:
		UnlockRulesModel.State.COMPLETED:
			fill = _accent.darkened(0.55)
			border = _accent
			border_width = 5
		UnlockRulesModel.State.AVAILABLE:
			fill = UITheme.COL_SELECTED
			border = _accent.lightened(0.14)
			border_width = 5
	if _opponent_kind == EncounterPresenter.OPPONENT_RANDOM:
		border = UITheme.COL_NODE_LOCKED_BORDER
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.shadow_color = Color(0.06, 0.02, 0.07, 0.55)
	style.shadow_size = 8
	style.shadow_offset = Vector2(0.0, 6.0)
	var hover := style.duplicate() as StyleBoxFlat
	hover.bg_color = fill.lightened(0.07)
	var pressed_style := style.duplicate() as StyleBoxFlat
	pressed_style.bg_color = fill.darkened(0.12)
	add_theme_stylebox_override("normal", style)
	add_theme_stylebox_override("hover", hover)
	add_theme_stylebox_override("pressed", pressed_style)
	add_theme_stylebox_override("hover_pressed", pressed_style)
	add_theme_stylebox_override("disabled", style)
	var focus_style := UITheme.focus_ring(radius)
	focus_style.set_expand_margin_all(8)
	add_theme_stylebox_override("focus", focus_style)
	queue_redraw()


func _type_color() -> Color:
	match node_type:
		NodeModel.TYPE_TUTORIAL:
			return UITheme.COL_CAMPAIGN_TUTORIAL
		NodeModel.TYPE_MINI_BOSS:
			return UITheme.COL_CAMPAIGN_MINIBOSS
		NodeModel.TYPE_BOSS:
			return UITheme.COL_CAMPAIGN_BOSS
	return _accent


## Dessine les symboles sans dépendre d'une police : anneau du niveau ouvert,
## cadenas, coche, livre, losange ou couronne.
func _draw() -> void:
	if node_id.is_empty() or size.x <= 0.0:
		return
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.5
	var ink := _type_color()
	_draw_identity_ring(center, radius)
	if chosen:
		draw_arc(center, radius + 5.0, 0.0, TAU, 48, UITheme.COL_ACCENT_LIGHT, 2.5, true)
	match state:
		UnlockRulesModel.State.LOCKED:
			_draw_lock(center, radius)
		UnlockRulesModel.State.AVAILABLE:
			var pulse_ink := _accent
			pulse_ink.a = 0.16 + 0.22 * (1.0 - _pulse)
			draw_arc(center, radius + 7.0 + 12.0 * _pulse, 0.0, TAU, 56, pulse_ink, 3.0, true)
			_draw_type_glyph(center, radius, ink)
		UnlockRulesModel.State.COMPLETED:
			_draw_check(center, radius, ink)
			var type_side := -0.62 if _lab_power > 0 else 0.62
			_draw_type_badge(center + Vector2(type_side, -0.62) * radius, radius, ink)
	var badge_radius := radius * 0.35
	var mode_ink := Color("#d0c3d6") if state == UnlockRulesModel.State.LOCKED else Color("#ffefdc")
	_draw_icon_badge(center + Vector2(0.63, 0.63) * radius, badge_radius, _mode_icon,
		Color("#1b1823"), Color("#63566b"), mode_ink)
	if _lab_power > 0:
		_draw_lab_badge(center + Vector2(0.63, -0.63) * radius, badge_radius)


func _draw_identity_ring(center: Vector2, radius: float) -> void:
	var stroke := maxf(2.5, radius * 0.095)
	var locked := state == UnlockRulesModel.State.LOCKED
	match _opponent_kind:
		EncounterPresenter.OPPONENT_RANDOM:
			var span := TAU / RANDOM_RING.size()
			for index in range(RANDOM_RING.size()):
				var color: Color = RANDOM_RING[index]
				var start := -PI * 0.5 + index * span
				draw_arc(center, radius - stroke * 0.55, start + 0.035, start + span - 0.035,
					12, color.darkened(0.30) if locked else color, stroke, true)
		EncounterPresenter.OPPONENT_MARATHON:
			draw_arc(center, radius - stroke * 1.65, 0.0, TAU, 48,
				_accent.darkened(0.30) if locked else _accent, 2.25, true)


func _draw_icon_badge(center: Vector2, radius: float, badge_texture: Texture2D,
		fill: Color, rim: Color, ink: Color) -> void:
	if badge_texture == null:
		return
	draw_circle(center, radius, fill, true, -1.0, true)
	draw_circle(center, radius, rim, false, 1.8, true)
	var extent := Vector2.ONE * radius * 1.42
	draw_texture_rect(badge_texture, Rect2(center - extent * 0.5, extent), false, ink)


func _draw_lab_badge(center: Vector2, radius: float) -> void:
	var obtained := state == UnlockRulesModel.State.COMPLETED
	_draw_icon_badge(center, radius, EncounterPresenter.LAB_UPGRADE_ICON,
		Color("#24231e") if obtained else Color("#39291d"),
		Color("#726b52") if obtained else Color("#ab8052"),
		Color("#beb39a") if obtained else Color("#ffdc99"))
	if obtained:
		var check_center := center + Vector2(0.70, 0.65) * radius
		var check_radius := radius * 0.39
		draw_circle(check_center, check_radius, Color("#24332b"), true, -1.0, true)
		draw_circle(check_center, check_radius, Color("#6a8971"), false, 1.5, true)
		var points := PackedVector2Array([
			check_center + Vector2(-0.50, 0.02) * check_radius,
			check_center + Vector2(-0.13, 0.35) * check_radius,
			check_center + Vector2(0.54, -0.34) * check_radius,
		])
		draw_polyline(points, Color("#c4e1bd"), 2.2, true)


func _draw_type_glyph(center: Vector2, radius: float, ink: Color) -> void:
	match node_type:
		NodeModel.TYPE_TUTORIAL:
			_draw_book(center, radius, ink)
		NodeModel.TYPE_MINI_BOSS:
			_draw_diamond(center, radius * 0.30, ink)
		NodeModel.TYPE_BOSS:
			_draw_crown(center, radius * 0.34, ink)
		_:
			draw_circle(center, radius * 0.11, ink)
			draw_arc(center, radius * 0.24, 0.0, TAU, 24, ink, 2.0, true)


func _draw_type_badge(center: Vector2, radius: float, ink: Color) -> void:
	match node_type:
		NodeModel.TYPE_MINI_BOSS:
			_draw_diamond(center, radius * 0.14, ink)
		NodeModel.TYPE_BOSS:
			_draw_crown(center, radius * 0.16, ink)
		NodeModel.TYPE_TUTORIAL:
			draw_circle(center, radius * 0.07, ink)


func _draw_check(center: Vector2, radius: float, ink: Color) -> void:
	var points := PackedVector2Array([
		center + Vector2(-radius * 0.28, radius * 0.02),
		center + Vector2(-radius * 0.08, radius * 0.24),
		center + Vector2(radius * 0.32, -radius * 0.24),
	])
	draw_polyline(points, ink, maxf(4.0, radius * 0.09), true)


func _draw_diamond(center: Vector2, extent: float, ink: Color) -> void:
	var points := PackedVector2Array([
		center + Vector2(0.0, -extent),
		center + Vector2(extent * 0.72, 0.0),
		center + Vector2(0.0, extent),
		center + Vector2(-extent * 0.72, 0.0),
		center + Vector2(0.0, -extent),
	])
	draw_polyline(points, ink, maxf(3.0, extent * 0.22), true)


func _draw_crown(center: Vector2, extent: float, ink: Color) -> void:
	var points := PackedVector2Array([
		center + Vector2(-extent, extent * 0.55),
		center + Vector2(-extent * 0.72, -extent * 0.30),
		center + Vector2(-extent * 0.20, extent * 0.10),
		center + Vector2(0.0, -extent * 0.62),
		center + Vector2(extent * 0.20, extent * 0.10),
		center + Vector2(extent * 0.72, -extent * 0.30),
		center + Vector2(extent, extent * 0.55),
		center + Vector2(-extent, extent * 0.55),
	])
	draw_polyline(points, ink, maxf(3.0, extent * 0.18), true)


func _draw_book(center: Vector2, radius: float, ink: Color) -> void:
	var half := radius * 0.28
	var top := center + Vector2(0.0, -radius * 0.22)
	var bottom := center + Vector2(0.0, radius * 0.24)
	draw_line(top, bottom, ink, 3.0, true)
	draw_polyline(PackedVector2Array([
		top + Vector2(-half, radius * 0.04),
		top + Vector2(0.0, -radius * 0.02),
		top + Vector2(half, radius * 0.04),
		bottom + Vector2(half, radius * 0.02),
		bottom,
		bottom + Vector2(-half, radius * 0.02),
		top + Vector2(-half, radius * 0.04),
	]), ink, 3.0, true)
