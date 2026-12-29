class_name FpvOsd
extends Control

## Vector OSD drawn directly on a Control: crosshair, artificial horizon,
## battery, throttle, altitude, speed, gate/lap timing, and transient notices.

var drone: FpvDrone
var lens: FpvLens
var lessons: FpvLessons
var touch: bool = false  # thumbs cover the bottom corners
var margins := Vector2.ZERO  # left and right space taken by a notch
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
	if drone.crashed_state and drone.strike == null:
		return  # the crash is seen from outside
	var c := size * 0.5
	var cyan := Color(0.25, 0.98, 0.88, 0.92)
	var orange := Color(1.0, 0.62, 0.22, 0.92)
	var white := Color(0.92, 0.97, 0.98, 0.90)
	var warn := Color(1.0, 0.25, 0.25, 0.95)
	var margin := 22.0

	if not drone.crashed_state:  # after a crash the camera is outside
		_draw_aim(c, cyan, orange, white, warn)

	# Top-left: status and battery
	var status := "CRASHED" if drone.crashed_state else ("ARMED" if drone.armed else "DISARMED")
	var status_color := warn if drone.crashed_state else (cyan if drone.armed else white)
	_text(Vector2(margins.x + margin, margin), status + "   " + drone.mode_name(), 18, status_color)

	var bat_color := cyan if drone.battery > 25.0 else warn
	_text(Vector2(margins.x + margin, margin + 28), "BATT  %.0f%%   %.1fV" % [drone.battery, 16.4 * drone.battery / 100.0], 16, bat_color)
	if drone.battery <= 25.0:
		_text(Vector2(margins.x + margin, margin + 52), "LOW BATTERY", 16, warn)

	# Top-right: gates and lap timing
	if drone.strike != null:
		var s := drone.strike
		_text(Vector2(size.x - margins.y - margin, margin), "TARGETS %d / %d" % [s.destroyed, s.targets.size()], 18, orange, HORIZONTAL_ALIGNMENT_RIGHT)
		_text(Vector2(size.x - margins.y - margin, margin + 28), "DRONES  %d" % s.drones_left, 16, white, HORIZONTAL_ALIGNMENT_RIGHT)
		_text(Vector2(size.x - margins.y - margin, margin + 52), "SCORE  %d" % s.score, 16, cyan, HORIZONTAL_ALIGNMENT_RIGHT)
	elif lessons != null and lessons.active:
		_text(Vector2(size.x - margins.y - margin, margin), "FLYING SCHOOL", 18, orange, HORIZONTAL_ALIGNMENT_RIGHT)
		_text(Vector2(size.x - margins.y - margin, margin + 28), "%d km/h" % roundi(drone.velocity.length() * 3.6), 16, white, HORIZONTAL_ALIGNMENT_RIGHT)
	elif drone.world.free_roam:
		var home := drone.position.distance_to(drone.world.spawn_position)
		_text(Vector2(size.x - margins.y - margin, margin), "FREE ROAM", 18, orange, HORIZONTAL_ALIGNMENT_RIGHT)
		_text(Vector2(size.x - margins.y - margin, margin + 28), "HOME  %d m" % roundi(home), 16, white, HORIZONTAL_ALIGNMENT_RIGHT)
		_text(Vector2(size.x - margins.y - margin, margin + 52), "%d km/h" % roundi(drone.velocity.length() * 3.6), 16, cyan, HORIZONTAL_ALIGNMENT_RIGHT)
	else:
		_draw_lap(margin, orange, white, cyan)

	if touch:
		_text(Vector2(c.x, size.y - margin), "%d km/h    %d m" % [roundi(drone.velocity.length() * 3.6), roundi(drone.position.y)], 18, white, HORIZONTAL_ALIGNMENT_CENTER)
	else:
		_draw_bottom(margin, cyan, white, orange)

	if not notice.is_empty():
		# Below the crosshair in the lessons, where the card is at the top.
		var drop := 0.2 if lessons != null and lessons.active else -0.28
		_text(c + Vector2(0, minf(size.y, size.x) * drop), notice, 20, orange, HORIZONTAL_ALIGNMENT_CENTER)


func _draw_aim(c: Vector2, cyan: Color, orange: Color, white: Color, warn: Color) -> void:
	# Center crosshair
	if drone.world != null and drone.world.goggles:
		# The thermal camera has its own thin sight.
		for d in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
			draw_line(c + d * 5.0, c + d * 13.0, white, 1.5, true)
	else:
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

	if drone.strike != null:
		_draw_targets(warn)
	elif drone.guard != null and drone.guard.hull < 100.0:
		_draw_hull(drone.guard.hull, warn)
	elif lessons != null and lessons.active:
		var goal: Variant = lessons.marker()
		if goal != null:
			_draw_marker(goal, cyan)
	elif drone.gate_index < drone.gates.size():
		_draw_marker(drone.gates[drone.gate_index]["position"], cyan)


func _draw_bottom(margin: float, cyan: Color, white: Color, orange: Color) -> void:
	# Left: throttle bar, speed, altitude
	var bar_y := size.y - margin - 14
	draw_rect(Rect2(margin, bar_y, 160, 10), Color(0.1, 0.15, 0.2, 0.6))
	draw_rect(Rect2(margin, bar_y, 160 * drone.throttle_smooth, 10), cyan)
	_text(Vector2(margin, bar_y - 26), "THR %3.0f%%   SPD %4.1f m/s   ALT %4.1f m" % [drone.throttle_smooth * 100.0, drone.velocity.length(), drone.position.y], 14, white)
	if not drone.angle_mode and not drone.easy and drone.control != null:
		# ACRO: both sticks, like the overlay in flight videos.
		_draw_stick(Vector2(size.x * 0.5 - 46.0, size.y - margin - 34.0), drone.control.left_stick, white, cyan)
		_draw_stick(Vector2(size.x * 0.5 + 46.0, size.y - margin - 34.0), drone.control.right_stick, white, cyan)
	if drone.boost > 0.3:
		_text(Vector2(margin, bar_y - 48), "BOOST", 16, orange)
	# Right: link quality
	_text(Vector2(size.x - margin, size.y - margin - 14), "RSSI 98%   2.4G", 14, cyan, HORIZONTAL_ALIGNMENT_RIGHT)


func _draw_stick(c: Vector2, at: Vector2, frame: Color, dot: Color) -> void:
	const HALF := 32.0
	draw_rect(Rect2(c - Vector2(HALF, HALF), Vector2(HALF, HALF) * 2.0), Color(0.03, 0.06, 0.09, 0.45))
	draw_rect(Rect2(c - Vector2(HALF, HALF), Vector2(HALF, HALF) * 2.0), frame, false, 1.5)
	draw_circle(c + Vector2(at.x, -at.y).clamp(-Vector2.ONE, Vector2.ONE) * (HALF - 5.0), 5.0, dot, true, -1.0, true)


func _draw_lap(margin: float, orange: Color, white: Color, cyan: Color) -> void:
	var total := drone.gates.size()
	_text(Vector2(size.x - margins.y - margin, margin), "GATE %d / %d" % [drone.gate_index, total], 18, orange, HORIZONTAL_ALIGNMENT_RIGHT)
	_text(Vector2(size.x - margins.y - margin, margin + 28), "LAP   %s" % _fmt_time(drone.lap_time), 16, white, HORIZONTAL_ALIGNMENT_RIGHT)
	var best := "--:--.-" if drone.best_time <= 0.0 else _fmt_time(drone.best_time)
	_text(Vector2(size.x - margins.y - margin, margin + 52), "BEST  " + best, 16, cyan, HORIZONTAL_ALIGNMENT_RIGHT)


func _text(pos: Vector2, text: String, font_size: int, color: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	# draw_string ignores alignment without a width, so offset by the text size.
	var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	if align == HORIZONTAL_ALIGNMENT_RIGHT:
		pos.x -= width
	elif align == HORIZONTAL_ALIGNMENT_CENTER:
		pos.x -= width * 0.5
	draw_string_outline(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 6, Color(0.03, 0.06, 0.09, 0.85))
	draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _draw_hull(hull: float, color: Color) -> void:
	var hull_color := Color(0.25, 0.98, 0.88, 0.92) if hull > 40.0 else color
	_text(Vector2(margins.x + 22, 104), "HULL", 16, hull_color)
	draw_rect(Rect2(margins.x + 72, 92, 110, 12), Color(0.03, 0.06, 0.09, 0.7))
	draw_rect(Rect2(margins.x + 72, 92, 110.0 * hull / 100.0, 12), hull_color)


## Marks every target: type, distance and whether it is shooting. The closest one gets
## full brackets, or an arrow at the screen edge when it is out of view.
func _draw_targets(color: Color) -> void:
	if drone.camera == null or drone.crashed_state:
		return
	var to_camera := drone.camera.global_transform.affine_inverse()
	var closest := {}
	var best := INF
	for t in drone.strike.targets:
		var d: float = t["node"].position.distance_to(drone.position)
		if t["alive"] and d < best:
			best = d
			closest = t
	for t in drone.strike.targets:
		if not t["alive"]:
			continue
		var at: Vector3 = t["node"].position + Vector3.UP * 1.4
		var local := to_camera * at
		var distance := local.length()
		var main_one: bool = t == closest
		if local.z > -0.5:
			if main_one:
				_draw_marker(at, color)
			continue
		var c := lens.to_screen(local)
		if main_one and not Rect2(Vector2.ZERO, size).grow(-50.0).has_point(c):
			_draw_marker(at, color)
			continue
		var firing: bool = t["alert"] > 0.0
		var tone := color if firing or main_one else Color(0.95, 0.92, 0.88, 0.75)
		var r := clampf(330.0 / distance, 12.0, 110.0)
		var top := c + Vector2(0, -r - 10.0)
		if main_one:
			for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var q := c + corner * r
				draw_line(q, q - Vector2(corner.x * r * 0.4, 0), tone, 2.5)
				draw_line(q, q - Vector2(0, corner.y * r * 0.4), tone, 2.5)
		else:
			top = c + Vector2(0, -16.0)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-6, -11), c + Vector2(6, -11), c + Vector2(0, -3)]), tone)
		if main_one or distance < 60.0:
			_text(top, "%s  %d m" % [t["kind"], roundi(distance)], 15 if main_one else 12, tone, HORIZONTAL_ALIGNMENT_CENTER)
		if firing and fmod(Time.get_ticks_msec() / 1000.0, 0.3) < 0.18:
			_text(top + Vector2(0, -17), "FIRING", 12, color, HORIZONTAL_ALIGNMENT_CENTER)

	_draw_hull(drone.strike.hull, color)
	for m in drone.strike.missiles:
		_draw_marker(m["node"].position, Color(1.0, 0.55, 0.15))
		if fmod(Time.get_ticks_msec() / 1000.0, 0.4) < 0.25:
			_text(size * Vector2(0.5, 0.80), "MISSILE - TURN HARD OR TAKE COVER", 20, color, HORIZONTAL_ALIGNMENT_CENTER)


## Distance label on a place to go to, or an arrow at the screen edge if it is out of view.
func _draw_marker(target: Vector3, color: Color) -> void:
	if drone.camera == null:
		return
	var local := drone.camera.global_transform.affine_inverse() * target
	var label := "%d m" % roundi(local.length())
	var area := Rect2(Vector2.ZERO, size).grow(-70.0)
	if local.z < -0.1:
		var on_screen := lens.to_screen(local)
		if area.has_point(on_screen):
			draw_arc(on_screen, 9.0, 0.0, TAU, 24, color, 2.0, true)
			_text(on_screen + Vector2(0, 30), label, 16, color, HORIZONTAL_ALIGNMENT_CENTER)
			return
	var dir := Vector2(local.x, -local.y).normalized()
	if dir == Vector2.ZERO:
		dir = Vector2.RIGHT
	var c := size * 0.5
	var reach := minf(area.size.x * 0.5 / maxf(absf(dir.x), 0.001), area.size.y * 0.5 / maxf(absf(dir.y), 0.001))
	var tip := c + dir * reach
	var side := dir.orthogonal() * 12.0
	draw_colored_polygon(PackedVector2Array([tip, tip - dir * 24.0 + side, tip - dir * 24.0 - side]), color)
	_text(tip - dir * 48.0 + Vector2(0, 6), label, 16, color, HORIZONTAL_ALIGNMENT_CENTER)


func _fmt_time(t: float) -> String:
	var mins := int(t) / 60
	var secs := fmod(t, 60.0)
	return "%02d:%04.1f" % [mins, secs]
