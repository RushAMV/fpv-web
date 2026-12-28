class_name FpvOsd
extends Control

## Vector OSD drawn directly on a Control: crosshair, artificial horizon,
## battery, throttle, altitude, speed, gate/lap timing, and transient notices.

var drone: FpvDrone
var notice: String = ""
var notice_time: float = 0.0
var _font: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = get_theme_default_font()
	queue_redraw()


func set_drone(p_drone: FpvDrone) -> void:
	drone = p_drone
	queue_redraw()


func show_notice(text: String, duration: float = 1.5) -> void:
	notice = text
	notice_time = duration
	queue_redraw()


func format_time(t: float) -> String:
	return _fmt_time(t)


func _process(delta: float) -> void:
	if notice_time > 0.0:
		notice_time -= delta
		if notice_time <= 0.0:
			notice = ""
	queue_redraw()


func _draw() -> void:
	if _font == null or drone == null:
		return
	var c := size * 0.5
	var cyan := Color(0.25, 0.98, 0.88, 0.92)
	var orange := Color(1.0, 0.62, 0.22, 0.92)
	var white := Color(0.92, 0.97, 0.98, 0.90)
	var warn := Color(1.0, 0.25, 0.25, 0.95)
	var margin := 22.0

	# Center crosshair
	var ch := 14.0
	draw_line(c + Vector2(-ch, 0), c + Vector2(-4, 0), cyan, 2.0)
	draw_line(c + Vector2(4, 0), c + Vector2(ch, 0), cyan, 2.0)
	draw_line(c + Vector2(0, -ch), c + Vector2(0, -4), cyan, 2.0)
	draw_line(c + Vector2(0, 4), c + Vector2(0, ch), cyan, 2.0)
	draw_circle(c, 2.0, white)

	# Artificial horizon from drone attitude
	var euler := Basis(drone.orientation).get_euler(EulerOrder.EULER_ORDER_YXZ)
	var horizon_len := minf(size.x, size.y) * 0.34
	var roll := euler.z
	var pitch_offset := rad_to_deg(euler.x) * 3.5
	var horizon_dir := Vector2(cos(roll), sin(roll))
	var normal := Vector2(-horizon_dir.y, horizon_dir.x)
	var hc := c + normal * pitch_offset
	draw_line(hc - horizon_dir * horizon_len, hc - horizon_dir * 44, orange, 1.5, true)
	draw_line(hc + horizon_dir * 44, hc + horizon_dir * horizon_len, orange, 1.5, true)

	# Top-left: status and battery
	var status := "CRASHED" if drone.crashed_state else ("ARMED" if drone.armed else "DISARMED")
	var status_color := warn if drone.crashed_state else (cyan if drone.armed else white)
	_text(Vector2(margin, margin), status + "   " + ("ANGLE" if drone.angle_mode else "ACRO"), 18, status_color)

	var bat_color := cyan if drone.battery > 25.0 else warn
	_text(Vector2(margin, margin + 28), "BATT  %.0f%%   %.1fV" % [drone.battery, 16.4 * drone.battery / 100.0], 16, bat_color)
	if drone.battery <= 25.0:
		_text(Vector2(margin, margin + 52), "LOW BATTERY", 16, warn)

	# Top-right: gates and lap timing
	var total := drone.gates.size()
	_text(Vector2(size.x - margin, margin), "GATE %d / %d" % [drone.gate_index, total], 18, orange, HORIZONTAL_ALIGNMENT_RIGHT)
	_text(Vector2(size.x - margin, margin + 28), "LAP   %s" % _fmt_time(drone.lap_time), 16, white, HORIZONTAL_ALIGNMENT_RIGHT)
	var best := "--:--.-" if drone.best_time <= 0.0 else _fmt_time(drone.best_time)
	_text(Vector2(size.x - margin, margin + 52), "BEST  " + best, 16, cyan, HORIZONTAL_ALIGNMENT_RIGHT)

	# Bottom-left: throttle bar, speed, altitude
	var bar_y := size.y - margin - 14
	draw_rect(Rect2(margin, bar_y, 160, 10), Color(0.1, 0.15, 0.2, 0.6))
	draw_rect(Rect2(margin, bar_y, 160 * drone.throttle_smooth, 10), cyan)
	_text(Vector2(margin, bar_y - 26), "THR %3.0f%%   SPD %4.1f m/s   ALT %4.1f m" % [drone.throttle_smooth * 100.0, drone.velocity.length(), drone.position.y], 14, white)

	# Bottom-right: link quality
	_text(Vector2(size.x - margin, size.y - margin - 14), "RSSI 98%%   2.4G   %s" % ("WEBGL2" if OS.has_feature("web") else "NATIVE"), 14, cyan, HORIZONTAL_ALIGNMENT_RIGHT)

	if not notice.is_empty():
		_text(c + Vector2(0, -minf(size.y, size.x) * 0.28), notice, 20, orange, HORIZONTAL_ALIGNMENT_CENTER)


func _text(pos: Vector2, text: String, font_size: int, color: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(_font, pos, text, align, -1, font_size, color)


func _fmt_time(t: float) -> String:
	var mins := int(t) / 60
	var secs := fmod(t, 60.0)
	return "%02d:%04.1f" % [mins, secs]
