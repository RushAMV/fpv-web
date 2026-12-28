class_name FpvHud
extends CanvasLayer

## OSD, analog feed overlay, start/pause menus, and mobile virtual sticks.

signal flight_started()
signal flight_paused()
signal reset_requested()
signal mode_toggled()
signal quality_changed(quality: int)
signal stick_left_changed(value: Vector2)
signal stick_right_changed(value: Vector2)

var drone: FpvDrone
var quality: int = 0  # 0 = High, 1 = Mobile
var touch_mode: bool = false

var analog_fx: ColorRect
var osd: FpvOsd
var start_overlay: Control
var pause_overlay: Control
var stick_left: TouchStick
var stick_right: TouchStick


func _ready() -> void:
	_build_analog_fx()
	_build_osd()
	_build_sticks()
	_build_overlays()
	set_quality(quality)


func set_drone(p_drone: FpvDrone) -> void:
	drone = p_drone
	osd.set_drone(drone)


func set_quality(q: int) -> void:
	quality = clampi(q, 0, 1)
	if analog_fx != null:
		analog_fx.visible = quality == 0
	if stick_left != null and stick_right != null:
		var show_sticks := touch_mode or quality == 1
		stick_left.visible = show_sticks
		stick_right.visible = show_sticks
	quality_changed.emit(quality)


func set_touch_mode(enabled: bool) -> void:
	touch_mode = enabled
	set_quality(quality)


func show_start(show: bool) -> void:
	start_overlay.visible = show
	if show:
		pause_overlay.visible = false


func show_pause(show: bool) -> void:
	pause_overlay.visible = show
	if show:
		start_overlay.visible = false


func is_menu_open() -> bool:
	return start_overlay.visible or pause_overlay.visible


func show_notice(text: String, duration: float = 1.5) -> void:
	osd.show_notice(text, duration)


func format_time(t: float) -> String:
	return osd.format_time(t)


func _build_analog_fx() -> void:
	analog_fx = ColorRect.new()
	analog_fx.name = "AnalogFX"
	analog_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	analog_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := load("res://shaders/analog_fx.gdshader") as Shader
	var mat := ShaderMaterial.new()
	mat.shader = shader
	analog_fx.material = mat
	add_child(analog_fx)


func _build_osd() -> void:
	osd = FpvOsd.new()
	osd.name = "Osd"
	osd.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(osd)


func _build_sticks() -> void:
	stick_left = TouchStick.new()
	stick_left.name = "StickLeft"
	stick_left.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	stick_left.offset_left = 24
	stick_left.offset_top = -250
	stick_left.offset_right = 244
	stick_left.offset_bottom = -20
	stick_left.vector_changed.connect(func(v: Vector2): stick_left_changed.emit(v))
	add_child(stick_left)

	stick_right = TouchStick.new()
	stick_right.name = "StickRight"
	stick_right.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	stick_right.offset_left = -244
	stick_right.offset_top = -250
	stick_right.offset_right = -24
	stick_right.offset_bottom = -20
	stick_right.vector_changed.connect(func(v: Vector2): stick_right_changed.emit(v))
	add_child(stick_right)


func _build_overlays() -> void:
	start_overlay = _make_menu("FPV // WEB", "Godot 4 WebGL2 Drone Simulator", "CLICK TO FLY")
	start_overlay.name = "StartOverlay"
	add_child(start_overlay)

	pause_overlay = _make_menu("PAUSED", "Pointer lock released", "CLICK TO RESUME")
	pause_overlay.name = "PauseOverlay"
	add_child(pause_overlay)
	pause_overlay.visible = false


func _make_menu(title: String, subtitle: String, button_text: String) -> Control:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.07, 0.11, 0.82)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg)

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.offset_left = -320
	box.offset_right = 320
	box.offset_top = -220
	box.offset_bottom = 220
	box.add_theme_constant_override("separation", 14)
	root.add_child(box)

	box.add_child(_label(title, 40, Color(0.16, 0.92, 0.85)))
	box.add_child(_label(subtitle, 18, Color(0.78, 0.86, 0.92)))

	var help := _label(
		"Desktop: mouse = yaw/pitch, Shift/Ctrl = throttle, W/S/A/D = pitch/roll, Q/E = yaw\n"
		+ "Gamepad (Mode 2): left stick throttle + yaw, right stick pitch + roll\n"
		+ "Mobile: on-screen virtual sticks (drag both to fly)\n"
		+ "F = ACRO / ANGLE    R = reset    H = analog FX    ESC = pause",
		14,
		Color(0.65, 0.74, 0.82)
	)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(help)

	var start_btn := Button.new()
	start_btn.text = button_text
	start_btn.custom_minimum_size = Vector2(260, 54)
	start_btn.pressed.connect(func(): flight_started.emit())
	box.add_child(start_btn)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)

	var high_btn := Button.new()
	high_btn.text = "Quality: HIGH"
	high_btn.pressed.connect(func(): set_quality(0))
	row.add_child(high_btn)

	var mobile_btn := Button.new()
	mobile_btn.text = "Quality: MOBILE"
	mobile_btn.pressed.connect(func(): set_quality(1))
	row.add_child(mobile_btn)

	var reset_btn := Button.new()
	reset_btn.text = "Reset Drone"
	reset_btn.pressed.connect(func(): reset_requested.emit())
	row.add_child(reset_btn)

	return root


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l
