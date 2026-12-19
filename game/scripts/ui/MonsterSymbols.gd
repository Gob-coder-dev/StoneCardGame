## Dessin partagé des pouvoirs : cartes, légendes des règles et animations.
## Aucun tirage ni état de combat n'est modifié par ce composant.
extends RefCounted

const Effects := preload("res://scripts/domain/MonsterEffects.gd")

const FORTUNE := Color("#ff55c8")
const SHIELD := Color("#92e7f2")
const LONG := Color("#4fa9ff")
const SWARM := Color("#83d85d")
const MIASMA := Color("#e889d4")
const AXIAL_MIASMA := {"row": Effects.WEAKEN_ROW, "column": Effects.WEAKEN_COLUMN}
const THEFT := Color("#ef8b45")
const GOLD := Color("#ffe9a8")


static func badges_for(monster: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var count := int(monster.get("random_blades", 0))
	if count > 0:
		result.append({"kind": "fortune", "count": count})
	var axis := str(monster.get("coin_flip", ""))
	if axis != "":
		result.append({"kind": "coin_" + axis})
	if _sum(monster.get("shields", {})) > 0:
		result.append({"kind": "shield"})
	if _sum(monster.get("long_blades", {})) > 0:
		result.append({"kind": "long"})
	for effect in monster.get("effects", []):
		match str(effect):
			Effects.WEAKEN_ROW: result.append({"kind": "weaken_row"})
			Effects.WEAKEN_COLUMN: result.append({"kind": "weaken_column"})
			Effects.WEAKEN_ADJACENT: result.append({"kind": "weaken_adjacent"})
			Effects.SWARM:
				var tier := CardPowerTierRules.effective_tier(monster)
				result.append({"kind": "swarm_advanced" if Effects.swarm_prioritizes_attack(tier) else "swarm"})
			Effects.ANTI_POWER: result.append({"kind": "anti_power"})
			Effects.SHIELD_THEFT: result.append({"kind": "theft"})
	return result


static func badge_width(radius: float, count: int = 0) -> float:
	if count <= 0:
		return radius * 2.0
	# Un petit espace fixe après le dessin, puis la vraie largeur du texte.
	# Les proportions seules éloignaient trop le compteur sur les petites cartes.
	return radius * 2.03 + _counter_size(radius, count).x


static func _counter_size(radius: float, count: int) -> Vector2:
	var font_size := maxi(8, int(radius * 0.82 * 1.45))
	return ThemeDB.fallback_font.get_string_size("×%d" % count, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)


## center désigne le centre du pictogramme ; le compteur s'étend à droite.
static func draw_badge(canvas: CanvasItem, center: Vector2, radius: float, kind: String, color: Color, count: int = 0) -> void:
	var extra := badge_width(radius, count) - radius * 2.0
	var box := StyleBoxFlat.new()
	box.bg_color = Color("#20152df5")
	box.border_color = color.lightened(0.22)
	box.set_border_width_all(maxi(1, int(radius * 0.13)))
	box.set_corner_radius_all(int(radius))
	canvas.draw_style_box(box, Rect2(center - Vector2.ONE * radius, Vector2(radius * 2.0 + extra, radius * 2.0)))
	draw_icon(canvas, center, radius * 0.64, kind)
	if count > 0:
		var text_center := center + Vector2(radius * 0.78 + _counter_size(radius, count).x * 0.5, 0)
		draw_text(canvas, text_center, radius * 0.82, "×%d" % count, Color.WHITE)


static func draw_icon(canvas: CanvasItem, center: Vector2, radius: float, kind: String) -> void:
	var line_width := maxf(1.2, radius * 0.20)
	match kind:
		"anti_power", "disabled":
			var ink := Color("#ff5368") if kind == "anti_power" else Color("#bab7c3")
			canvas.draw_arc(center, radius * 0.88, 0, TAU, 28, ink, line_width, true)
			var slash := Vector2(0.61, 0.61) * radius
			canvas.draw_line(center - slash, center + slash, ink, line_width, true)
		"fortune":
			for direction in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				var tangent := Vector2(-direction.y, direction.x)
				canvas.draw_colored_polygon(PackedVector2Array([
					center + direction * radius,
					center + direction * radius * 0.18 + tangent * radius * 0.28,
					center + direction * radius * 0.18 - tangent * radius * 0.28
				]), FORTUNE)
			canvas.draw_circle(center, radius * 0.22, Color.WHITE)
		"coin_horizontal", "coin_vertical":
			canvas.draw_circle(center, radius * 0.94, GOLD)
			var axis := Vector2.RIGHT if kind == "coin_horizontal" else Vector2.UP
			var tangent := Vector2(-axis.y, axis.x)
			var ink := Color("#602862")
			canvas.draw_line(center - axis * radius * 0.72, center + axis * radius * 0.72, ink, line_width)
			for sign_value in [-1.0, 1.0]:
				var tip: Vector2 = center + axis * radius * 0.72 * sign_value
				for direction in [-1.0, 1.0]:
					canvas.draw_line(tip, tip - axis * radius * 0.38 * sign_value + tangent * radius * 0.30 * direction, ink, line_width)
		"shield":
			draw_shield(canvas, center + Vector2(0, radius * 0.52), radius * 1.9, radius * 1.2, Vector2.UP, SHIELD)
		"long":
			var points := PackedVector2Array([
				center + Vector2(0, -radius),
				center + Vector2(radius * 0.54, radius * 0.78),
				center + Vector2(-radius * 0.54, radius * 0.78)
			])
			canvas.draw_colored_polygon(points, LONG)
			var inner := PackedVector2Array()
			for point in points:
				inner.append(point.lerp(center, 0.38))
			canvas.draw_colored_polygon(inner, GOLD)
		"weaken_adjacent", "weaken_row", "weaken_column":
			_draw_miasma(canvas, center, radius, kind, line_width)
		"swarm", "swarm_advanced":
			_draw_swarm_icon(canvas, center, radius, kind == "swarm_advanced")
		"theft":
			canvas.draw_arc(center, radius * 0.72, 0.0, TAU, 20, THEFT, line_width)
			canvas.draw_line(center + Vector2(-radius * 0.42, 0), center + Vector2(radius * 0.42, 0), Color.WHITE, line_width)
			canvas.draw_line(center + Vector2(0, -radius * 0.42), center + Vector2(0, radius * 0.42), Color.WHITE, line_width)


static func _draw_swarm_icon(canvas: CanvasItem, center: Vector2, radius: float, advanced: bool) -> void:
	if advanced:
		_draw_helix(canvas, center + Vector2(-0.41, 0.07) * radius, radius * 0.82, 0.0)
		_draw_helix(canvas, center + Vector2(0.39, -0.07) * radius, radius * 0.82, 0.28)
	else:
		_draw_helix(canvas, center, radius, 0.0)


static func _draw_helix(canvas: CanvasItem, center: Vector2, radius: float, tilt: float) -> void:
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in range(25):
		var phase := i / 24.0
		var bend := cos(phase * TAU) * 0.46
		var y := (phase * 2.0 - 1.0) * 0.91
		left.append(center + Vector2(-bend, y).rotated(tilt) * radius)
		right.append(center + Vector2(bend, y).rotated(tilt) * radius)
	var width := maxf(0.83, radius * 0.145)
	for rung in [2, 9, 12, 15, 22]:
		canvas.draw_line(left[rung], right[rung], SWARM.lightened(0.55), width * 0.74, true)
	canvas.draw_polyline(left, SWARM.darkened(0.14), width, true)
	canvas.draw_polyline(right, SWARM.lightened(0.27), width, true)


static func _draw_miasma(canvas: CanvasItem, center: Vector2, radius: float, kind: String, width: float) -> void:
	var directions := [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]
	if kind == "weaken_row":
		directions.resize(2)
	elif kind == "weaken_column":
		directions = directions.slice(2)
	var reach := 0.72 if kind == "weaken_adjacent" else 0.87
	for direction in directions:
		var tip: Vector2 = center + direction * radius * reach
		canvas.draw_line(center, tip, MIASMA, width, true)
		canvas.draw_circle(tip, radius * 0.14, MIASMA, true, -1.0, true)
	canvas.draw_circle(center, radius * 0.32, MIASMA, true, -1.0, true)
	canvas.draw_circle(center, radius * 0.13, MIASMA.lightened(0.60), true, -1.0, true)


## Demi-disque tourné vers l'extérieur, base plate contre le cadre.
static func draw_shield(canvas: CanvasItem, base: Vector2, width: float, height: float, outward: Vector2, color: Color) -> void:
	var tangent := Vector2(-outward.y, outward.x)
	var points := PackedVector2Array()
	for i in range(17):
		var angle := PI * float(i) / 16.0
		points.append(base + tangent * cos(angle) * width * 0.5 + outward * sin(angle) * height)
	canvas.draw_colored_polygon(points, color.darkened(0.70))
	points.append(points[0])
	canvas.draw_polyline(points, color, maxf(1.5, width * 0.12), true)


static func draw_text(canvas: CanvasItem, center: Vector2, radius: float, value: String, color: Color) -> void:
	var font := ThemeDB.fallback_font
	var font_size := maxi(8, int(radius * 1.45))
	var text_size := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	canvas.draw_string(font, center + Vector2(-text_size.x * 0.5, font.get_ascent(font_size) * 0.5 - font.get_descent(font_size) * 0.5), value,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


static func _sum(values: Dictionary) -> int:
	var total := 0
	for value in values.values():
		total += int(value)
	return total
