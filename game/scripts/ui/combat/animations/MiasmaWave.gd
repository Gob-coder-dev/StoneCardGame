## Nappe de poison vue du dessus, en coordonnées du plateau.
extends RefCounted

const DEEP := Color("#48216f")
const POISON := Color("#b350f0")
const FOAM := Color("#f7eaff")
## Chaque point indique une position sur l'axe et l'opacité de la nappe.
const LENGTH_STOPS := [Vector2(-1.54, 0.0), Vector2(-1.11, 0.28), Vector2(-0.64, 0.54),
	Vector2(-0.21, 0.83), Vector2(0.05, 0.75), Vector2(0.23, 0.0)]
const WIDTH_STOPS := [Vector2(-0.51, 0.0), Vector2(-0.41, 1.0),
	Vector2(0.41, 1.0), Vector2(0.51, 0.0)]


static func draw_front(canvas: CanvasItem, at: Vector2, axis: Vector2, scale: Vector2,
		fade: float, phase: float, reduced: bool) -> void:
	var forward := axis * scale.x
	var across := axis.orthogonal() * scale.y
	for i in range(LENGTH_STOPS.size() - 1):
		var start: Vector2 = LENGTH_STOPS[i]
		var finish: Vector2 = LENGTH_STOPS[i + 1]
		var deep := DEEP.lerp(POISON, start.y)
		var light := DEEP.lerp(POISON, finish.y)
		for j in range(WIDTH_STOPS.size() - 1):
			var left: Vector2 = WIDTH_STOPS[j]
			var right: Vector2 = WIDTH_STOPS[j + 1]
			canvas.draw_polygon(PackedVector2Array([
				at + forward * start.x + across * left.x, at + forward * finish.x + across * left.x,
				at + forward * finish.x + across * right.x, at + forward * start.x + across * right.x,
			]), PackedColorArray([
				Color(deep, fade * start.y * left.y), Color(light, fade * finish.y * left.y),
				Color(light, fade * finish.y * right.y), Color(deep, fade * start.y * right.y),
			]))
	_draw_ripples(canvas, at, forward, across, fade, 0.0 if reduced else phase, 1 if reduced else 2)


static func _draw_ripples(canvas: CanvasItem, at: Vector2, forward: Vector2, across: Vector2,
		fade: float, phase: float, count: int) -> void:
	for band in range(count):
		var crest := PackedVector2Array()
		var colors := PackedColorArray()
		for i in range(17):
			var t := i / 16.0
			var lateral := (t - 0.5) * (0.91 - band * 0.14) + sin(band * 2.4) * 0.09
			var swell := sin(t * TAU * 1.25 - phase * 7.0 + band * 0.9) * (0.08 - band * 0.015)
			var depth := 0.01 - band * 0.41 + swell
			crest.append(at + forward * depth + across * lateral)
			colors.append(Color(FOAM, fade * sin(t * PI) * (0.38 - band * 0.15)))
		canvas.draw_polyline_colors(crest, colors, maxf(1.0, across.length() * (0.065 - band * 0.015)), true)
