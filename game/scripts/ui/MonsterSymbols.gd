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
const BLADE_OUTLINE := Color("#383b45")
const CHIP_TIP := 1.04
const CHIP_CENTER := 0.405
const CHIP_INK := Color("#421b3a")
const BROKEN_TINT := Color("#644577")

# Coordonnées locales de la feuille, la pointe est orientée selon l'axe Y.
static var _leaf_outline := PackedVector2Array([
	Vector2(0, 1.02), Vector2(-0.10, 0.87), Vector2(-0.32, 0.65),
	Vector2(-0.46, 0.46), Vector2(-0.49, 0.32), Vector2(-0.44, 0.18),
	Vector2(-0.34, 0.06), Vector2(0, -0.16), Vector2(0.34, 0.06),
	Vector2(0.44, 0.18), Vector2(0.49, 0.32), Vector2(0.46, 0.46),
	Vector2(0.32, 0.65), Vector2(0.10, 0.87)
])
static var _leaf_vein := PackedVector2Array([Vector2(-0.065, -0.06), Vector2(0, 0.68), Vector2(0.065, -0.06)])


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


## Le même profil de base reste visible sur les lames intactes et brisées.
static func draw_blade(canvas: CanvasItem, base: Vector2, outward: Vector2, width: float,
		depth: float, kind: String, broken: bool, frame_center: Vector2) -> void:
	if kind == "swarm":
		_draw_leaf(canvas, base, outward, width, depth, broken)
		return
	if kind == "random":
		_draw_chip(canvas, base, outward, depth, broken)
		return
	var color := LONG if kind == "long" else GOLD
	var axis := outward * depth * (1.28 if kind == "long" else 1.0)
	var tangent := Vector2(-outward.y, outward.x)
	var left := base - tangent * width * 0.5
	var right := base + tangent * width * 0.5
	var tip := base + axis
	var body := PackedVector2Array([left, right, tip])
	if broken:
		var left_break := left.lerp(tip, 0.58)
		var right_break := right.lerp(tip, 0.58)
		var middle := base + axis * 0.635
		var offset := axis * 0.13 + tangent * axis.length() * 0.045
		body = PackedVector2Array([left, right, right_break, middle, left_break])
		color = color.lerp(BROKEN_TINT, 0.72)
		var shard := PackedVector2Array([left_break + offset, middle + offset,
			right_break + offset, tip + offset])
		_fill_blade(canvas, shard, color.darkened(0.08), true)
	_fill_blade(canvas, body, color, broken)
	if broken:
		var crack := PackedVector2Array([left.lerp(tip, 0.58), base + axis * 0.635, right.lerp(tip, 0.58)])
		canvas.draw_polyline(crack, MIASMA, maxf(1.2, axis.length() * 0.10), true)
		canvas.draw_circle(base + axis * 0.755, maxf(1.2, axis.length() * 0.08), Color(0.58, 0.26, 0.70, 0.45))
	elif kind == "long":
		var inner := PackedVector2Array()
		for point in body:
			inner.append(point.lerp(frame_center, 0.28))
		canvas.draw_colored_polygon(inner, GOLD)


## Les trajectoires utilisent le centre du projectile, les cartes la base de la lame.
static func draw_flying_blade(canvas: CanvasItem, center: Vector2, direction: Vector2,
		length: float, kind: String, alpha: float = 1.0) -> void:
	var forward := direction if not direction.is_zero_approx() else Vector2.UP
	if kind == "random":
		var depth := length / (CHIP_TIP - CHIP_CENTER)
		_draw_chip(canvas, center - forward * depth * CHIP_CENTER, forward, depth, false, alpha)
	elif kind == "swarm":
		_draw_leaf(canvas, center - forward * length * 0.6, forward, length * 1.4,
			length * 1.6, false, alpha)


static func _draw_leaf(canvas: CanvasItem, base: Vector2, outward: Vector2,
		width: float, depth: float, broken: bool, alpha: float = 1.0) -> void:
	var across := Vector2(-outward.y, outward.x) * minf(width, depth * 1.12) * 0.81
	var local := Transform2D(across, outward * depth * 0.98, base)
	var points := local * _leaf_outline
	if broken:
		var split := local * PackedVector2Array([Vector2(-0.39, 0.55), Vector2(0, 0.63), Vector2(0.39, 0.55)])
		var lower := points.slice(3, 12)
		lower.append_array(PackedVector2Array([split[2], split[1], split[0]]))
		var upper := points.slice(12) + points.slice(0, 3) + split
		var offset := outward * depth * 0.13 + across * 0.045
		var dim := SWARM.lerp(BROKEN_TINT, 0.72)
		_fill_blade(canvas, lower, dim, true)
		_fill_blade(canvas, Transform2D(0.0, offset) * upper, dim.darkened(0.08), true)
		canvas.draw_polyline(split, MIASMA, maxf(1.2, depth * 0.10), true)
		return
	canvas.draw_colored_polygon(points, Color("#5ab051", alpha))
	canvas.draw_colored_polygon(points.slice(0, 8), Color("#92da65", alpha))
	canvas.draw_colored_polygon(local * _leaf_vein, Color("#2b5b39", alpha))
	points.append(points[0])
	canvas.draw_polyline(points, Color(BLADE_OUTLINE, alpha), minf(1.5, depth * 0.12), true)


static func _draw_chip(canvas: CanvasItem, base: Vector2, outward: Vector2, depth: float,
		broken: bool, alpha: float = 1.0) -> void:
	var axis := outward * depth
	var across := Vector2(-axis.y, axis.x)
	var center := base + axis * CHIP_CENTER
	var ink := Color(CHIP_INK, alpha)
	var face := FORTUNE.lerp(BROKEN_TINT, 0.72) if broken else Color(FORTUNE, alpha)
	var tip_base := base + axis * 0.59
	var tip := PackedVector2Array([tip_base - across * 0.32,
		base + axis * CHIP_TIP, tip_base + across * 0.32])
	canvas.draw_colored_polygon(tip, face)
	tip.append(tip[0])
	canvas.draw_polyline(tip, Color("#351932", alpha), clampf(depth * 0.055, 0.95, 2.1), true)
	canvas.draw_circle(center, depth * 0.414, ink, true, -1, true)
	canvas.draw_circle(center, depth * 0.373, face, true, -1, true)
	for i in range(8):
		var ray := axis.rotated(i * TAU / 8)
		canvas.draw_line(center + ray * 0.265, center + ray * 0.39, ink, depth * 0.115, true)
	canvas.draw_circle(center, depth * 0.243, ink, true, -1, true)
	canvas.draw_circle(center, depth * 0.172, face, true, -1, true)
	if broken:
		var crack := PackedVector2Array([center - across * 0.40, center + axis * 0.12,
			center - axis * 0.07, center + across * 0.40 + axis * 0.07])
		canvas.draw_polyline(crack, MIASMA, maxf(1.2, depth * 0.10), true)


static func _fill_blade(canvas: CanvasItem, points: PackedVector2Array, color: Color, broken: bool) -> void:
	canvas.draw_colored_polygon(points, color)
	var outline := points.duplicate()
	outline.append(points[0])
	canvas.draw_polyline(outline, Color("#35243d") if broken else BLADE_OUTLINE, 1.5, true)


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
