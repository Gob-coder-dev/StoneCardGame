## Géométrie pure de la carte. Même calcul pour le rendu, les marqueurs et les tests.
extends RefCounted

const DEFAULT_MARGIN := 0.12
const MIN_FONT_SIZE := 8
const NAME_PADDING := 6.0


static func frame(bounds: Vector2, edge_ratio: float) -> Rect2:
	var square := minf(bounds.x, bounds.y)
	var extent := Vector2.ONE * (square - 2.0 * square * edge_ratio)
	return Rect2((bounds - extent) * 0.5, extent)


static func calculate(bounds: Vector2, edge_ratio: float = DEFAULT_MARGIN) -> Dictionary:
	var square := minf(bounds.x, bounds.y)
	var outer := frame(bounds, edge_ratio)
	var border := maxf(2.0, square * 0.022)
	var rarity := clampf(square * 0.016, 2.0, maxf(2.0, border * 0.8))
	var inner := outer.grow(-rarity * 0.6)
	var art := inner.grow(-square * 0.035)
	var name_height := inner.size.y * 0.16
	art.size.y -= name_height
	var label := Rect2(art.position.x, art.end.y + 2.0, art.size.x, name_height - 2.0)
	return {"square": square, "frame": outer, "border_width": border, "rarity_width": rarity,
		"art_rect": art, "name_rect": label}


static func fit_name(rect: Rect2, font: Font, text: String) -> Dictionary:
	var width := rect.size.x - NAME_PADDING
	var font_size := clampi(int(rect.size.y * 0.55), MIN_FONT_SIZE, UITheme.CARD_NAME_MAX_FONT_SIZE)
	var measured := font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
	while measured.x > width and font_size > MIN_FONT_SIZE:
		font_size -= 1
		measured = font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
	var origin := rect.get_center() + Vector2(-measured.x, measured.y) * 0.5 - Vector2(0, font_size * 0.25)
	return {"font_size": font_size, "origin": origin, "width": measured.x}
