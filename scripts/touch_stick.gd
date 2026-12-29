class_name TouchStick
extends Control

## On-screen virtual gimbal stick. Works with both touch and mouse drag so it
## can be tested in a desktop browser without a phone.

signal vector_changed(value: Vector2)

@export var stick_radius: float = 120.0

var _active_pointer: int = -1
var _value: Vector2 = Vector2.ZERO
var _theme_font: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_theme_font = get_theme_default_font()
	custom_minimum_size = Vector2(stick_radius * 2.4, stick_radius * 2.4)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed and _active_pointer == -1:
			_active_pointer = t.index
			_update_from_point(t.position)
			get_viewport().set_input_as_handled()
		elif not t.pressed and t.index == _active_pointer:
			_active_pointer = -1
			_value = Vector2.ZERO
			vector_changed.emit(_value)
			queue_redraw()
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _active_pointer:
			_update_from_point(d.position)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_active_pointer = 0
				_update_from_point(mb.position)
				get_viewport().set_input_as_handled()
			else:
				_active_pointer = -1
				_value = Vector2.ZERO
				vector_changed.emit(_value)
				queue_redraw()
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _active_pointer == 0:
		_update_from_point((event as InputEventMouseMotion).position)
		get_viewport().set_input_as_handled()


func _update_from_point(point: Vector2) -> void:
	var offset := point - size * 0.5
	if offset.length() > stick_radius:
		offset = offset.normalized() * stick_radius
	_value = offset / stick_radius
	vector_changed.emit(_value)
	queue_redraw()


func _draw() -> void:
	var center := size * 0.5
	var ring_color := Color(0.25, 0.95, 0.88, 0.30)
	var knob_color := Color(0.25, 0.95, 0.88, 0.55)
	draw_circle(center, stick_radius, Color(0.05, 0.10, 0.14, 0.30))
	draw_arc(center, stick_radius, 0.0, TAU, 48, ring_color, 2.0, true)
	draw_line(center - Vector2(stick_radius, 0), center + Vector2(stick_radius, 0), Color(1, 1, 1, 0.10), 1.0)
	draw_line(center - Vector2(0, stick_radius), center + Vector2(0, stick_radius), Color(1, 1, 1, 0.10), 1.0)
	draw_circle(center + _value * stick_radius, 26.0, knob_color)
	if _theme_font != null:
		draw_string(_theme_font, center + Vector2(-12.0, stick_radius + 22.0), "THR / YAW" if name == "StickLeft" else "PITCH / ROLL", HORIZONTAL_ALIGNMENT_CENTER, -1, 12, Color(1, 1, 1, 0.55))
