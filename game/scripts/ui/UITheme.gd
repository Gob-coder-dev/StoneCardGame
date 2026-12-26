## Styles de l'interface actuelle. Les composants gardent l'API UITheme
## et les écrans futurs peuvent reprendre la palette sans les tailles mobiles.
class_name UITheme
extends "res://scripts/ui/mobile/MobileMetrics.gd"

## Surface d'ardoise commune aux panneaux, fiches et listes.
static func panel_style(bg: Color = COL_PANEL_BG, border: Color = COL_BORDER, border_w: int = 2, radius: int = 16) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = GAP_MEDIUM
	sb.content_margin_right = GAP_MEDIUM
	sb.content_margin_top = GAP_SMALL
	sb.content_margin_bottom = GAP_SMALL
	sb.shadow_color = Color(0.10, 0.035, 0.09, 0.48)
	sb.shadow_size = 5
	sb.shadow_offset = Vector2(0, 6)
	return sb


static func focus_ring(radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.draw_center = false
	style.border_color = COL_TEXT
	style.set_border_width_all(5)
	style.set_corner_radius_all(radius)
	return style


static func nav_tab_style(selected: bool, highlighted: bool = false) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = COL_SELECTED if selected else COL_TAB_IDLE
	if highlighted:
		style.bg_color = style.bg_color.lightened(0.08)
	style.border_color = COL_NEON_PINK if selected else COL_TAB_BORDER
	style.set_border_width_all(3 if selected else 2)
	style.set_corner_radius_all(12)
	return style


## Cadre commun des portraits ; l'écran garde la responsabilité de leur taille.
static func god_portrait_style(family_color: Color, emphasized: bool = false) -> StyleBoxFlat:
	var style := panel_style(COL_BG.darkened(0.12),
		COL_NEON if emphasized else family_color, 6 if emphasized else 3, 14)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	return style


## Relief et états communs aux boutons de tous les écrans.
static func button_style(primary: bool = false, pressed: bool = false, hovered: bool = false) -> StyleBoxFlat:
	var bg := COL_ACCENT if primary else COL_SURFACE
	if pressed:
		bg = bg.darkened(0.16)
	elif hovered:
		bg = bg.lightened(0.09)
	var style := panel_style(bg, COL_ACCENT_LIGHT if primary else COL_BORDER, 2, 14)
	style.border_width_bottom = 3 if pressed else 6
	style.content_margin_top = 20
	style.content_margin_bottom = 20
	style.shadow_size = 2 if pressed else 4
	style.shadow_offset = Vector2(0, 2 if pressed else 5)
	return style
