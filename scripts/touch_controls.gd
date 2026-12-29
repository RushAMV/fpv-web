class_name FpvTouchControls
extends Control

## On-screen controls for phones and tablets. Each thumb gets a stick that appears where
## it lands; buttons light up while held. Reads touches directly, so any number of
## fingers work at once, and stays out of the way of the menus.

signal pause_pressed()
signal restart_pressed()
signal skip_pressed()
signal detonate_pressed()
signal goggles_pressed()

const RADIUS := 92.0
const ZONE_TOP := 0.46  # sticks can start below this part of the screen
const LIT := Color(0.25, 0.98, 0.88)
const PAPER := Color(0.94, 0.95, 0.95)
const INK := Color(0.07, 0.07, 0.08)

var control: FlightInput
var lessons: FpvLessons
var kamikaze: bool = false
var margins := Vector2.ZERO  # left and right space taken by a notch

var _finger := [-1, -1]  # finger on the left and right stick
var _base := [Vector2.ZERO, Vector2.ZERO]
var _value := [Vector2.ZERO, Vector2.ZERO]
var _held := {}  # finger -> button name
var _font: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = get_theme_default_font()
	visibility_changed.connect(release)


## Lets go of everything, for example when a menu opens.
func release() -> void:
	_finger = [-1, -1]
	_value = [Vector2.ZERO, Vector2.ZERO]
	_held.clear()
	if control != null:
		control.touch_boost = false
	_send()


func _process(_delta: float) -> void:
	if visible:
		queue_redraw()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed and not touch.canceled:
			_press(touch.index, touch.position)
		else:
			_let_go(touch.index)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var side := _finger.find((event as InputEventScreenDrag).index)
		if side >= 0:
			_push(side, (event as InputEventScreenDrag).position)
		get_viewport().set_input_as_handled()


func _press(finger: int, at: Vector2) -> void:
	var buttons := _buttons()
	for button: String in buttons:
		if at.distance_to(buttons[button][0]) > buttons[button][1] + 12.0:
			continue
		_held[finger] = button
		match button:
			"PAUSE":
				pause_pressed.emit()
			"RESTART":
				restart_pressed.emit()
			"SKIP":
				skip_pressed.emit()
			"EYE":
				goggles_pressed.emit()
			"BOOM":
				detonate_pressed.emit()
			"BOOST":
				control.touch_boost = not control.touch_boost
		return
	if at.y < size.y * ZONE_TOP:
		return
	var side := 0 if at.x < size.x * 0.5 else 1
	if _finger[side] != -1:
		return
	_finger[side] = finger
	# Keep the whole stick on screen.
	_base[side] = at.clamp(Vector2(margins.x + RADIUS + 8.0, 0.0), Vector2(size.x - margins.y - RADIUS - 8.0, size.y - RADIUS - 8.0))
	_push(side, at)


func _push(side: int, at: Vector2) -> void:
	_value[side] = ((at - _base[side]) / RADIUS).limit_length(1.0)
	_send()


func _let_go(finger: int) -> void:
	_held.erase(finger)
	var side := _finger.find(finger)
	if side < 0:
		return
	_finger[side] = -1
	_value[side] = Vector2.ZERO
	if side == 1:
		control.touch_boost = false  # stopping ends the boost
	_send()


func _send() -> void:
	if control != null:
		control.touch_left = _value[0]
		control.touch_right = _value[1]


## name -> [centre, radius]
func _buttons() -> Dictionary:
	var right := size.x - margins.y
	var all := {
		"PAUSE": [Vector2(right - 48.0, 128.0), 30.0],
		"RESTART": [Vector2(right - 124.0, 128.0), 30.0],
		"BOOST": [Vector2(margins.x + 82.0, size.y * ZONE_TOP - 62.0), 44.0],
	}
	if lessons != null and lessons.active:
		all["SKIP"] = [Vector2(right - 200.0, 128.0), 30.0]
	else:
		all["EYE"] = [Vector2(right - 200.0, 128.0), 30.0]
	if kamikaze:
		all["BOOM"] = [Vector2(right - 82.0, size.y * ZONE_TOP - 62.0), 44.0]
	return all


func _draw() -> void:
	for side in 2:
		var idle: bool = _finger[side] < 0
		var at: Vector2 = _base[side]
		if idle:
			at = Vector2(margins.x + 150.0 if side == 0 else size.x - margins.y - 150.0, size.y - 142.0)
		draw_circle(at, RADIUS, Color(INK, 0.22 if idle else 0.4), true, -1.0, true)
		draw_arc(at, RADIUS, 0.0, TAU, 64, Color(PAPER, 0.35 if idle else 0.7), 2.5, true)
		var knob: Vector2 = at + _value[side] * (RADIUS - 24.0)
		draw_circle(knob, 34.0, Color(PAPER, 0.4) if idle else Color(LIT, 0.9), true, -1.0, true)
	var buttons := _buttons()
	for button: String in buttons:
		var at: Vector2 = buttons[button][0]
		var radius: float = buttons[button][1]
		var on: bool = _held.values().has(button) or (button == "BOOST" and control.touch_boost)
		draw_circle(at, radius, Color(LIT, 0.95) if on else Color(INK, 0.55), true, -1.0, true)
		draw_arc(at, radius, 0.0, TAU, 48, Color(PAPER, 0.8), 2.0, true)
		_icon(button, at, INK if on else PAPER)


func _icon(button: String, at: Vector2, color: Color) -> void:
	match button:
		"PAUSE":
			draw_rect(Rect2(at + Vector2(-9, -11), Vector2(6, 22)), color)
			draw_rect(Rect2(at + Vector2(3, -11), Vector2(6, 22)), color)
		"RESTART":
			draw_arc(at, 11.0, -PI * 0.15, PI * 1.35, 28, color, 3.5, true)
			# Arrow head at the end of the arc, pointing along it.
			var tip := at + Vector2.from_angle(PI * 1.35) * 11.0
			var way := Vector2.from_angle(PI * 1.85)
			draw_colored_polygon(PackedVector2Array([tip + way * 11.0, tip - way.orthogonal() * 7.0, tip + way.orthogonal() * 7.0]), color)
		"EYE":
			for s: float in [-1.0, 1.0]:
				draw_arc(at + Vector2(0, 9.0 * s), 17.0, -s * PI * 0.5 - 0.95, -s * PI * 0.5 + 0.95, 20, color, 2.5, true)
			draw_circle(at, 4.5, color, true, -1.0, true)
		"SKIP":
			for i in 2:
				var x := at.x - 9.0 + i * 10.0
				draw_colored_polygon(PackedVector2Array([Vector2(x, at.y - 9), Vector2(x + 10, at.y), Vector2(x, at.y + 9)]), color)
		"BOOST":
			for i in 2:
				var y := at.y + 2.0 - i * 13.0
				draw_polyline(PackedVector2Array([Vector2(at.x - 13, y + 6), Vector2(at.x, y - 6), Vector2(at.x + 13, y + 6)]), color, 4.5, true)
			_word(at + Vector2(0, 26), "BOOST", color)
		"BOOM":
			for i in 8:
				var way := Vector2.from_angle(i * PI * 0.25)
				draw_line(at + Vector2(0, -6) + way * 7.0, at + Vector2(0, -6) + way * 16.0, color, 3.5, true)
			_word(at + Vector2(0, 26), "BOOM", color)


func _word(at: Vector2, text: String, color: Color) -> void:
	var wide := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	draw_string(_font, at - Vector2(wide * 0.5, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, color)
