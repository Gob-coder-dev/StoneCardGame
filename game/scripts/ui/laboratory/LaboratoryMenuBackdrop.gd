## Décor dessiné derrière la cuve dans le menu du laboratoire.
extends RefCounted

const WALL := Color("#1b1924")
const WOOD := Color("#3d2c2d")
const WOOD_EDGE := Color("#685045")
const STEEL := Color("#2a2a3a")
const STEEL_EDGE := Color("#504958")
const SHADOW := Color("#101019")


static func draw_room(canvas: CanvasItem, tank: Rect2, power: int, accent: Color,
		installation: float) -> void:
	var clearance := tank.size.x * 0.028
	var width := tank.position.x - clearance * 2.0
	if width < tank.size.x * 0.14:
		return
	var left := Rect2(Vector2(clearance, tank.position.y), Vector2(width, tank.size.y))
	var right := Rect2(Vector2(tank.end.x + clearance, tank.position.y), left.size)
	match power:
		1: _draw_makeshift(canvas, left, right, accent)
		2: _draw_classic(canvas, left, right, accent)
		3: _draw_advanced(canvas, left, right, accent, installation)


static func _draw_makeshift(canvas: CanvasItem, left: Rect2, right: Rect2, accent: Color) -> void:
	# Briques apparentes, rayonnage et montants de récupération.
	for bay: Rect2 in [left, right]:
		for row in range(3):
			var x := 0.12 + 0.13 * (row % 2)
			_panel(canvas, _box(bay, x, 0.16 + row * 0.088, 0.29, 0.064), WALL, Color("#28232e"))
			_panel(canvas, _box(bay, x + 0.32, 0.16 + row * 0.088, 0.28, 0.064), WALL, Color("#28232e"))
	for x: float in [0.13, 0.76]:
		_panel(canvas, _box(left, x, 0.67, 0.10, 0.24), WOOD, WOOD_EDGE)
	_panel(canvas, _box(left, 0.13, 0.82, 0.73, 0.041), WOOD, WOOD_EDGE)
	_panel(canvas, _box(left, 0.04, 0.64, 0.92, 0.060), WOOD, WOOD_EDGE)
	_flask(canvas, _box(left, 0.12, 0.40, 0.37, 0.24), accent.darkened(0.39))
	_flask(canvas, _box(left, 0.54, 0.47, 0.28, 0.17), Color("#a17555"))
	_panel(canvas, _box(right, 0.13, 0.49, 0.74, 0.047), WOOD, WOOD_EDGE)
	_tube(canvas, _box(right, 0.23, 0.33, 0.15, 0.16), Color("#8d745f"))
	_tube(canvas, _box(right, 0.51, 0.37, 0.20, 0.12), accent.darkened(0.41))
	var crate := _box(right, 0.25, 0.72, 0.55, 0.18)
	_panel(canvas, crate, WOOD, WOOD_EDGE)
	canvas.draw_line(crate.position + Vector2(4, crate.size.y - 4),
		crate.end - Vector2(4, crate.size.y - 4), WOOD_EDGE, 5.0, true)


static func _draw_classic(canvas: CanvasItem, left: Rect2, right: Rect2, accent: Color) -> void:
	for bay: Rect2 in [left, right]:
		_panel(canvas, _box(bay, 0.07, 0.25, 0.86, 0.57), WALL, Color("#302b38"))
		var rail := _box(bay, 0.13, 0.34, 0.74, 0.022)
		canvas.draw_rect(rail, STEEL_EDGE.darkened(0.27))
		_metal_bench(canvas, _box(bay, 0.06, 0.66, 0.88, 0.24))
	# Les éprouvettes dépassent des deux traverses de leur support.
	for index in range(4):
		var height := 0.18 + 0.04 * (index % 2)
		_tube(canvas, _box(left, 0.17 + index * 0.17, 0.65 - height, 0.116, height),
			accent.darkened(0.32 + index * 0.08))
	for y: float in [0.54, 0.638]:
		_panel(canvas, _box(left, 0.11, y, 0.77, 0.028), STEEL, STEEL_EDGE)
	_flask(canvas, _box(right, 0.12, 0.47, 0.33, 0.19), Color("#7d79a2"))
	_flask(canvas, _box(right, 0.50, 0.40, 0.38, 0.26), accent.darkened(0.33))


static func _draw_advanced(canvas: CanvasItem, left: Rect2, right: Rect2, accent: Color,
		installation: float) -> void:
	var current := 1.0 if installation < 0.0 else installation
	for bay: Rect2 in [left, right]:
		_panel(canvas, _box(bay, 0.06, 0.15, 0.88, 0.74), WALL, STEEL_EDGE.darkened(0.27))
		var trim := _box(bay, 0.12, 0.196, 0.76, 0.009)
		canvas.draw_rect(trim, accent.darkened(lerpf(0.94, 0.65, smoothstep(0.0, 0.24, current))))
	_metal_bench(canvas, _box(left, 0.06, 0.67, 0.88, 0.23))
	_screen(canvas, _box(left, 0.10, 0.35, 0.52, 0.23), _powered_ink(accent, current, 0.04), true)
	_screen(canvas, _box(left, 0.66, 0.41, 0.25, 0.17), _powered_ink(accent, current, 0.19), false)
	for x: float in [0.30, 0.75]:
		_panel(canvas, _box(left, x, 0.58, 0.09, 0.09), STEEL, STEEL_EDGE)
	_panel(canvas, _box(right, 0.11, 0.76, 0.78, 0.14), STEEL, STEEL_EDGE)
	for index in range(2):
		var x := 0.18 + index * 0.37
		var top := 0.29 + index * 0.10
		_tube(canvas, _box(right, x, top, 0.27, 0.76 - top), accent.darkened(0.14 + index * 0.17),
			smoothstep(0.24 + index * 0.14, 0.85 + index * 0.14, current))
		for y: float in [top - 0.014, 0.741]:
			_panel(canvas, _box(right, x - 0.045, y, 0.36, 0.034), STEEL, STEEL_EDGE)
	for index in range(3):
		canvas.draw_rect(_box(right, 0.23 + index * 0.10, 0.81, 0.055, 0.018),
			_powered_ink(accent.darkened(0.31 + index * 0.14), current, 0.49 + index * 0.12))


static func _powered_ink(accent: Color, current: float, start: float) -> Color:
	return WALL.lerp(accent, smoothstep(start, start + 0.16, current))


static func _metal_bench(canvas: CanvasItem, bounds: Rect2) -> void:
	_panel(canvas, _box(bounds, 0.04, 0.11, 0.92, 0.89), SHADOW, STEEL_EDGE)
	_panel(canvas, _box(bounds, 0.09, 0.26, 0.82, 0.32), STEEL, STEEL_EDGE)
	_panel(canvas, _box(bounds, 0.09, 0.60, 0.82, 0.32), STEEL, STEEL_EDGE)
	for y: float in [0.37, 0.71]:
		canvas.draw_rect(_box(bounds, 0.41, y, 0.18, 0.073), STEEL_EDGE.lightened(0.13))
	_panel(canvas, _box(bounds, 0.0, 0.0, 1.0, 0.18), STEEL, STEEL_EDGE)


static func _flask(canvas: CanvasItem, bounds: Rect2, liquid: Color) -> void:
	var rim := PackedVector2Array()
	for point: Vector2 in [Vector2(0.36, 0.04), Vector2(0.64, 0.04), Vector2(0.64, 0.35),
			Vector2(0.94, 0.84), Vector2(0.84, 0.99), Vector2(0.16, 0.99),
			Vector2(0.06, 0.84), Vector2(0.36, 0.35), Vector2(0.36, 0.04)]:
		rim.append(bounds.position + bounds.size * point)
	canvas.draw_colored_polygon(rim.slice(0, -1), Color("#242430"))
	var fill := PackedVector2Array()
	for point: Vector2 in [Vector2(0.245, 0.60), Vector2(0.755, 0.60), Vector2(0.91, 0.84),
			Vector2(0.83, 0.972), Vector2(0.17, 0.972), Vector2(0.09, 0.84)]:
		fill.append(bounds.position + bounds.size * point)
	canvas.draw_colored_polygon(fill, liquid.darkened(0.25))
	canvas.draw_polyline(rim, STEEL_EDGE.lightened(0.14), 3.0, true)
	_panel(canvas, _box(bounds, 0.28, 0.0, 0.44, 0.12), STEEL, STEEL_EDGE)


static func _tube(canvas: CanvasItem, bounds: Rect2, liquid: Color, fill: float = 1.0) -> void:
	_panel(canvas, bounds, Color("#20202b"), STEEL_EDGE.lightened(0.12))
	if fill > 0.0:
		_panel(canvas, _box(bounds, 0.16, 0.94 - fill * 0.55, 0.68, fill * 0.55), liquid.darkened(0.35), liquid)
	canvas.draw_rect(_box(bounds, 0.23, 0.18, 0.12, 0.58), Color("#8a8496b0"))
	_panel(canvas, _box(bounds, -0.07, 0.0, 1.14, 0.095), STEEL, STEEL_EDGE)


static func _screen(canvas: CanvasItem, bounds: Rect2, accent: Color, waveform: bool) -> void:
	_panel(canvas, bounds, STEEL, STEEL_EDGE.lightened(0.17))
	_panel(canvas, _box(bounds, 0.10, 0.10, 0.80, 0.72), SHADOW, accent.darkened(0.59))
	if waveform:
		var trace := PackedVector2Array()
		for point: Vector2 in [Vector2(0.17, 0.49), Vector2(0.34, 0.49), Vector2(0.45, 0.28),
				Vector2(0.54, 0.63), Vector2(0.67, 0.47), Vector2(0.83, 0.47)]:
			trace.append(bounds.position + bounds.size * point)
		canvas.draw_polyline(trace, accent.darkened(0.22), 3.0, true)
	else:
		for index in range(3):
			canvas.draw_rect(_box(bounds, 0.24, 0.24 + index * 0.16, 0.49 - index * 0.09, 0.055),
				accent.darkened(0.28 + index * 0.11))


static func _panel(canvas: CanvasItem, bounds: Rect2, fill: Color, border: Color) -> void:
	canvas.draw_rect(bounds, fill)
	canvas.draw_rect(bounds, border, false, 2.0)


static func _box(bounds: Rect2, x: float, y: float, width: float, height: float) -> Rect2:
	return Rect2(bounds.position + bounds.size * Vector2(x, y), bounds.size * Vector2(width, height))
