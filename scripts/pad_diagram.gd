class_name FpvPadDiagram
extends Control

## Line drawing of a controller with a label on every control the game uses.
## Whatever is pressed lights up, so it also shows whether the controller works.

const INK := Color(0.09, 0.10, 0.11)
const LINE := Color(0.86, 0.89, 0.90)
const SOFT := Color(0.52, 0.56, 0.59)
const LIT := Color(0.25, 0.98, 0.88)
const MIDDLE := 400.0
const RIGHT_TEXT := 622.0

const TOP_VIEW := 278.0  # y of the second picture

## Right halves of the shapes, x from the middle. Front view first.
const BODY := [Vector2(0, 12), Vector2(40, 12.6), Vector2(69, 13.7), Vector2(100, 17), Vector2(130, 24), Vector2(144, 34), Vector2(156, 50), Vector2(164, 66.5), Vector2(173, 90), Vector2(180.5, 114), Vector2(187, 138), Vector2(193, 162), Vector2(198, 186), Vector2(201.5, 206), Vector2(202.5, 222), Vector2(201.5, 235), Vector2(197, 250.5), Vector2(188, 264), Vector2(176, 273.5), Vector2(161, 278.5), Vector2(150, 275), Vector2(138, 265), Vector2(122, 243), Vector2(104, 218), Vector2(91, 203), Vector2(80, 198.5), Vector2(66, 197.5), Vector2(0, 197.5)]
const ARCH := [Vector2(0, 187.5), Vector2(66, 187.5), Vector2(79, 189.5), Vector2(90, 196), Vector2(98, 203.5), Vector2(109, 219), Vector2(126, 243), Vector2(141, 265), Vector2(150, 275)]
const PANEL := [Vector2(69, 13.7), Vector2(57, 45), Vector2(44.5, 77), Vector2(40, 84.5), Vector2(33, 87.5), Vector2(0, 87.5)]
const SHOULDER := [Vector2(78.3, 15), Vector2(79.8, 7), Vector2(92.8, 5.2), Vector2(111.5, 8.2), Vector2(129.5, 15.5), Vector2(129, 24.2), Vector2(104, 18), Vector2(78.3, 15)]
## Seen from above the triggers.
const TOP_BODY := [Vector2(0, 39), Vector2(62, 39), Vector2(143, 40), Vector2(159, 44.7), Vector2(172, 51.5), Vector2(184, 64), Vector2(194, 78), Vector2(200, 92), Vector2(202.5, 107), Vector2(201.5, 122), Vector2(198, 140), Vector2(192, 154), Vector2(184, 162.5), Vector2(173, 167), Vector2(161, 168.6), Vector2(148, 166), Vector2(134, 159.5), Vector2(120, 150), Vector2(104, 145), Vector2(86, 137), Vector2(76, 129), Vector2(69, 123), Vector2(58, 119.4), Vector2(0, 119.4)]
const SEAM := [Vector2(0, 72.5), Vector2(138, 72.5), Vector2(160, 74.5), Vector2(175, 79), Vector2(188, 87), Vector2(198, 97), Vector2(202.5, 107)]
const TOP_PANEL := [Vector2(57, 39.5), Vector2(65, 43), Vector2(69, 52), Vector2(70.5, 72)]
const HOUSING := [Vector2(68, 73), Vector2(69.5, 95), Vector2(74, 113), Vector2(81, 126), Vector2(88, 134)]
const HOUSING_OUT := [Vector2(62.5, 73), Vector2(64, 95), Vector2(68, 112), Vector2(76, 126), Vector2(87, 137)]
const PALM := [Vector2(139, 87.5), Vector2(158, 89.5), Vector2(167, 93), Vector2(169, 99), Vector2(166, 110), Vector2(157, 125), Vector2(143, 139), Vector2(133, 146), Vector2(122, 149.5), Vector2(113, 146)]
const BUMPER := [Vector2(76.5, 81.5), Vector2(77, 62), Vector2(80, 56.5), Vector2(88, 53.5), Vector2(104, 51.8), Vector2(119, 53.5), Vector2(127, 56), Vector2(130, 62), Vector2(130.5, 81.5)]
const TRIGGER := [Vector2(81, 93), Vector2(126.5, 93), Vector2(125.5, 110), Vector2(122.5, 128), Vector2(118, 138), Vector2(112, 143.5), Vector2(104, 145), Vector2(94, 143), Vector2(87.5, 138), Vector2(84, 128), Vector2(82, 110)]

var drone: FpvDrone
var _font: Font
var _body: PackedVector2Array
var _top_body: PackedVector2Array


func _ready() -> void:
	custom_minimum_size = Vector2(800.0, 450.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = get_theme_default_font()
	_body = _whole(BODY)
	_top_body = _whole(TOP_BODY)


## A smooth line through the points.
func _smooth(points: Array, side := 1.0) -> PackedVector2Array:
	var curve := Curve2D.new()
	for i in points.size():
		var before: Vector2 = points[maxi(i - 1, 0)]
		var after: Vector2 = points[mini(i + 1, points.size() - 1)]
		var here: Vector2 = points[i]
		var way := (after - before).normalized()
		var back := minf(here.distance_to(before), 26.0) / 3.0
		var ahead := minf(here.distance_to(after), 26.0) / 3.0
		curve.add_point(here, -way * back, way * ahead)
	var line := curve.tessellate(4, 2.0)
	for i in line.size():
		line[i].x *= side
	return line


## Both halves of an outline that starts and ends in the middle.
func _whole(points: Array) -> PackedVector2Array:
	var line := _smooth(points)
	for i in range(line.size() - 2, 0, -1):
		line.append(Vector2(-line[i].x, line[i].y))
	return line


func _shape(outline: PackedVector2Array, fill: Color, width := 1.6) -> void:
	draw_colored_polygon(outline, fill)
	var closed := outline.duplicate()
	closed.append(outline[0])
	draw_polyline(closed, LINE, width, true)


func _process(_delta: float) -> void:
	if is_visible_in_tree():
		queue_redraw()


func _draw() -> void:
	_draw_front()
	_draw_top()
	draw_set_transform(Vector2.ZERO)

	var easy := drone != null and drone.easy
	var acro := drone != null and not drone.easy and not drone.angle_mode
	var up := "More throttle" if acro else "Climb"
	var down := "Less throttle" if acro else "Sink"
	_left(33.0, [["VIEW", "Restart"]], [Vector2(-62, 33), Vector2(-45, 46)])
	if easy:
		_left(91.0, [["LEFT STICK", ""], ["", "Move"]], [Vector2(-107, 91)])
	else:
		_left(88.0, [["LEFT STICK", ""], ["Up / down", "Throttle" if acro else "Climb, sink"], ["Sideways", "Yaw" if acro else "Turn"]], [Vector2(-107, 88)])
	_left(164.0, [["D-PAD", ""], ["Up / down", "Camera tilt"], ["Right", "Skip a lesson"]], [Vector2(-200, 164), Vector2(-170, 146), Vector2(-53, 146)])
	_left(TOP_VIEW + 62.0, [["LB", "Night vision"]], [Vector2(-121, TOP_VIEW + 62.0)])
	if not down.is_empty():
		_left(TOP_VIEW + 126.0, [["LT", down]], [Vector2(-112, TOP_VIEW + 126.0)])

	_right(33.0, [["MENU", "Fly / pause"]], [Vector2(62, 33), Vector2(45, 46)])
	_right(50.0, [["X", "Detonate (kamikaze)"]], [Vector2(79, 50), Vector2(79, 79)])
	_right(68.0, [["Y", "Flight mode"]], [Vector2(119.5, 68)])
	_right(93.0, [["B", "Back"]], [Vector2(145.5, 93)])
	_right(118.0, [["A", "Select in menus"]], [Vector2(119.5, 118)])
	_right(166.0 if acro else 150.0, [["RIGHT STICK", ""], ["Up / down", "Pitch"], ["Sideways", "Roll"]] if acro else [["RIGHT STICK", ""], ["", "Look around" if easy else "Lean to move"]], [Vector2(200, 166), Vector2(172, 150), Vector2(52, 150)] if acro else [Vector2(52, 150)])
	_right(TOP_VIEW + 62.0, [["RB", "Boost"]], [Vector2(121, TOP_VIEW + 62.0)])
	_right(TOP_VIEW + 126.0, [["RT", up]], [Vector2(112, TOP_VIEW + 126.0)])


func _draw_front() -> void:
	draw_set_transform(Vector2(MIDDLE, 0.0))
	_shape(_body, INK)
	for side: float in [-1.0, 1.0]:
		draw_polyline(_smooth(ARCH, side), LINE, 1.2, true)
		draw_polyline(_smooth(PANEL, side), LINE, 2.2, true)
		_shape(_smooth(SHOULDER, side), LIT if _bumper(side) else INK)
	_ring(Vector2(0, 46), 13.5, _down(JOY_BUTTON_GUIDE))
	_ring(Vector2(0, 46), 9.0, _down(JOY_BUTTON_GUIDE))
	_pill(Vector2(-40, 55), -0.36, _down(JOY_BUTTON_BACK))
	_pill(Vector2(40, 55), 0.36, _down(JOY_BUTTON_START))
	for at: Vector2 in [Vector2(-42, 51), Vector2(-39, 55)]:
		draw_rect(Rect2(at, Vector2(5, 5)), LINE, false, 1.0)
	for i in 3:
		draw_line(Vector2(37, 51.5 + i * 3.5), Vector2(43, 51.5 + i * 3.5), LINE, 1.2)
	_pill(Vector2(0, 75), PI * 0.5, _down(JOY_BUTTON_MISC1))
	draw_arc(Vector2(0, 75), 3.5, 0.0, TAU, 20, LINE, 1.2, true)
	_pill(Vector2(0, 173), PI * 0.5, false)
	draw_string(_font, Vector2(-4, 177), "M", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, LINE)
	_stick(Vector2(-107, 91), Vector2(_axis(JOY_AXIS_LEFT_X), _axis(JOY_AXIS_LEFT_Y)))
	_stick(Vector2(52, 146), Vector2(_axis(JOY_AXIS_RIGHT_X), _axis(JOY_AXIS_RIGHT_Y)))
	_dpad(Vector2(-53, 146))
	for b: Array in [["Y", Vector2(105.5, 67), JOY_BUTTON_Y], ["X", Vector2(79, 93), JOY_BUTTON_X], ["B", Vector2(131.5, 93), JOY_BUTTON_B], ["A", Vector2(105.5, 118.5), JOY_BUTTON_A]]:
		var on := _down(b[2])
		_ring(b[1], 13.8, on)
		_word(b[1], b[0], on)


## The edge with the bumpers and triggers.
func _draw_top() -> void:
	draw_set_transform(Vector2(MIDDLE, TOP_VIEW))
	for x: float in [-107.0, 52.0]:
		draw_line(Vector2(x - 11, 20), Vector2(x - 11, 36), LINE, 1.5, true)
		draw_line(Vector2(x + 11, 20), Vector2(x + 11, 36), LINE, 1.5, true)
		_shape(PackedVector2Array([Vector2(x - 23.5, 20.5), Vector2(x - 23, 15), Vector2(x - 19, 10), Vector2(x + 19, 10), Vector2(x + 23, 15), Vector2(x + 23.5, 20.5)]), INK)
		draw_polyline(PackedVector2Array([Vector2(x - 36, 39), Vector2(x - 29, 35), Vector2(x + 29, 35), Vector2(x + 36, 39)]), LINE, 1.3, true)
	for x: float in [79.0, 105.0, 131.0]:
		draw_polyline(PackedVector2Array([Vector2(x - 11, 39), Vector2(x - 9, 35), Vector2(x + 9, 35), Vector2(x + 11, 39)]), LINE, 1.3, true)
	_shape(_top_body, INK)
	for side: float in [-1.0, 1.0]:
		draw_polyline(_smooth(SEAM, side), LINE, 2.4, true)
		draw_polyline(_smooth(TOP_PANEL, side), LINE, 2.2, true)
		draw_polyline(_smooth(HOUSING, side), LINE, 1.1, true)
		draw_polyline(_smooth(HOUSING_OUT, side), LINE, 1.1, true)
		draw_polyline(_smooth([Vector2(135, 73), Vector2(134, 92), Vector2(130, 114), Vector2(124, 130)], side), LINE, 1.1, true)
		draw_polyline(_smooth([Vector2(139.5, 73), Vector2(139, 90), Vector2(134, 113), Vector2(123, 133)], side), LINE, 1.1, true)
		draw_polyline(_smooth(PALM, side), LINE, 1.6, true)
		draw_arc(Vector2(52.0 * side, 111.5), 5.5, 0.0, TAU, 24, LINE, 1.5, true)
		var bumper := _bumper(side)
		var trigger := _axis(JOY_AXIS_TRIGGER_RIGHT if side > 0.0 else JOY_AXIS_TRIGGER_LEFT) > 0.2
		_shape(_smooth(BUMPER, side), LIT if bumper else INK, 2.0)
		draw_line(Vector2(77 * side, 76), Vector2(130 * side, 76), INK if bumper else LINE, 1.2)
		_shape(_smooth(TRIGGER, side), LIT if trigger else INK, 2.0)
		draw_line(Vector2(82 * side, 99), Vector2(126 * side, 99), INK if trigger else LINE, 1.2)
		_word(Vector2(103.5 * side, 65), "RB" if side > 0.0 else "LB", bumper)
		_word(Vector2(104.0 * side, 112), "RT" if side > 0.0 else "LT", trigger)
	draw_set_transform(Vector2(MIDDLE, TOP_VIEW))
	_box(Rect2(-12.5, 83.5, 25, 9.5), 5, false)


func _bumper(side: float) -> bool:
	return _down(JOY_BUTTON_RIGHT_SHOULDER if side > 0.0 else JOY_BUTTON_LEFT_SHOULDER)


# --- Labels -------------------------------------------------------------------

func _left(y: float, rows: Array, path: Array) -> void:
	_label(0.0, y, rows, path, true)


func _right(y: float, rows: Array, path: Array) -> void:
	_label(RIGHT_TEXT, y, rows, path, false)


## Rows of [name, action] around height y, and a dashed line along path to the part.
func _label(x: float, y: float, rows: Array, path: Array, on_left: bool) -> void:
	var widest := 0.0
	for i in rows.size():
		var at := Vector2(x, y + (i - (rows.size() - 1) * 0.5) * 18.0 + 5.0)
		var wide := 0.0
		if not rows[i][0].is_empty():
			draw_string(_font, at, rows[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, SOFT if rows[i][1] and rows.size() > 1 else LIT)
			wide = _font.get_string_size(rows[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 8.0
		draw_string(_font, at + Vector2(wide, 0), rows[i][1], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, LINE)
		widest = maxf(widest, wide + _font.get_string_size(rows[i][1], HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x)
	var from := Vector2(x + widest + 8.0 if on_left else x - 8.0, y)
	for p: Vector2 in path:
		var to := p + Vector2(MIDDLE, 0)
		draw_dashed_line(from, to, SOFT, 1.0, 4.0)
		from = to
	draw_circle(from, 2.5, LIT, true, -1.0, true)


# --- Parts --------------------------------------------------------------------

func _box(box: Rect2, radius: int, on: bool) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = LIT if on else INK
	style.border_color = LINE
	style.set_border_width_all(2)
	style.set_corner_radius_all(radius)
	draw_style_box(style, box)


func _ring(at: Vector2, radius: float, on: bool) -> void:
	draw_circle(at, radius, LIT if on else INK, true, -1.0, true)
	draw_arc(at, radius, 0.0, TAU, 48, LINE, 1.6, true)


func _word(at: Vector2, text: String, on: bool) -> void:
	var wide := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	draw_string(_font, at + Vector2(-wide * 0.5, 5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, INK if on else LINE)


func _pill(at: Vector2, turn: float, on: bool) -> void:
	draw_set_transform(Vector2(MIDDLE, 0) + at, turn)
	_box(Rect2(-6.5, -13, 13, 26), 6, on)
	draw_set_transform(Vector2(MIDDLE, 0))


func _stick(at: Vector2, push: Vector2) -> void:
	push = push.limit_length(1.0)
	var on := push.length() > 0.2
	_ring(at, 36.5, false)
	var knob := at + push * 8.0
	_ring(knob, 29.0, on)
	for radius: float in [26.5, 15.0]:
		draw_arc(knob, radius, 0.0, TAU, 40, INK if on else LINE, 1.4, true)


func _dpad(at: Vector2) -> void:
	for grow: float in [0.0, 2.5]:
		var w := 11.7 - grow
		var r := 32.0 - grow
		var cross := PackedVector2Array()
		for i in 4:
			var turn := i * PI * 0.5
			for p: Vector2 in [Vector2(-w, -w), Vector2(-w, -r + 4), Vector2(-w + 3, -r + 0.8), Vector2(0, -r), Vector2(w - 3, -r + 0.8), Vector2(w, -r + 4)]:
				cross.append(at + p.rotated(turn))
		cross.append(cross[0])
		draw_polyline(cross, LINE, 1.6 if grow == 0.0 else 1.0, true)
	for d: Array in [[Vector2.UP, JOY_BUTTON_DPAD_UP], [Vector2.DOWN, JOY_BUTTON_DPAD_DOWN], [Vector2.LEFT, JOY_BUTTON_DPAD_LEFT], [Vector2.RIGHT, JOY_BUTTON_DPAD_RIGHT]]:
		var dir: Vector2 = d[0]
		var tip := at + dir * 26.0
		var side := dir.orthogonal() * 3.6
		draw_colored_polygon(PackedVector2Array([tip, tip - dir * 5.5 + side, tip - dir * 5.5 - side]), LIT if _down(d[1]) else SOFT)


func _pad() -> int:
	return drone.control.pad if drone != null and drone.control != null else -1


func _down(button: JoyButton) -> bool:
	return _pad() >= 0 and Input.is_joy_button_pressed(_pad(), button)


func _axis(axis: JoyAxis) -> float:
	return Input.get_joy_axis(_pad(), axis) if _pad() >= 0 else 0.0
