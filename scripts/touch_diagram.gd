class_name FpvTouchDiagram
extends FpvPadDiagram

## The settings picture for phones: which thumb does what.


func _draw() -> void:
	var easy := drone != null and drone.easy
	var acro := drone != null and not drone.easy and not drone.angle_mode
	draw_set_transform(Vector2(MIDDLE, 0.0))
	_box(Rect2(-205, 80, 410, 212), 26, false)
	draw_rect(Rect2(-180, 92, 360, 188), LINE, false, 1.2)
	if easy:
		# Up and down buttons, and a free area to swipe in.
		for s: float in [-1.0, 1.0]:
			var at := Vector2(152, 222 + 24 * s)
			_ring(at, 17.0, false)
			draw_polyline(PackedVector2Array([at + Vector2(-6, -3 * s), at + Vector2(0, 3 * s), at + Vector2(6, -3 * s)]), LINE, 2.0, true)
		for i in 4:
			var way := Vector2.from_angle(i * PI * 0.5)
			var tip := Vector2(82, 222) + way * 26.0
			draw_polyline(PackedVector2Array([tip - way * 6.0 + way.orthogonal() * 6.0, tip, tip - way * 6.0 - way.orthogonal() * 6.0]), LINE, 2.0, true)
	for side: float in ([-1.0] if easy else [-1.0, 1.0]):
		var at := Vector2(118.0 * side, 220)
		_ring(at, 42.0, false)
		_ring(at, 17.0, false)
		for i in 4:
			var way := Vector2.from_angle(i * PI * 0.5)
			var tip := at + way * 35.0
			draw_colored_polygon(PackedVector2Array([tip, tip - way * 8.0 + way.orthogonal() * 5.0, tip - way * 8.0 - way.orthogonal() * 5.0]), SOFT)
	_ring(Vector2(-148, 142), 17.0, false)
	draw_polyline(PackedVector2Array([Vector2(-154, 146), Vector2(-148, 139), Vector2(-142, 146)]), LINE, 2.0, true)
	_ring(Vector2(148, 142), 17.0, false)
	for i in 8:
		var way := Vector2.from_angle(i * PI * 0.25)
		draw_line(Vector2(148, 142) + way * 4.0, Vector2(148, 142) + way * 9.0, LINE, 1.5, true)
	_ring(Vector2(160, 108), 10.0, false)
	draw_rect(Rect2(156, 104, 3, 8), LINE)
	draw_rect(Rect2(161, 104, 3, 8), LINE)
	_ring(Vector2(132, 108), 10.0, false)
	draw_arc(Vector2(132, 108), 4.5, -PI * 0.25, PI * 1.4, 16, LINE, 1.5, true)
	_ring(Vector2(104, 108), 10.0, false)
	draw_circle(Vector2(104, 108), 3.0, LINE, true, -1.0, true)
	draw_set_transform(Vector2.ZERO)

	_left(142.0, [["BOOST", "Tap on, tap off"]], [Vector2(-165, 142)])
	if easy:
		_left(220.0, [["LEFT THUMB", ""], ["", "Move"]], [Vector2(-160, 220)])
		_right(198.0, [["UP / DOWN", "Buttons"]], [Vector2(169, 198)])
		_right(262.0, [["SWIPE", "Look around"]], [Vector2(82, 262), Vector2(82, 252)])
		return
	_left(220.0, [["LEFT THUMB", ""], ["Up / down", "Throttle" if acro else "Climb, sink"], ["Sideways", "Yaw" if acro else "Turn"]], [Vector2(-160, 220)])
	_right(48.0, [["NIGHT VISION", ""]], [Vector2(104, 48), Vector2(104, 98)])
	_right(75.0, [["RESTART", ""]], [Vector2(132, 75), Vector2(132, 98)])
	_right(108.0, [["PAUSE", ""]], [Vector2(170, 108)])
	_right(142.0, [["BOOM", "Kamikaze only"]], [Vector2(165, 142)])
	_right(220.0, [["RIGHT THUMB", ""], ["Up / down", "Pitch"], ["Sideways", "Roll"]] if acro else [["RIGHT THUMB", ""], ["", "Lean to move"]], [Vector2(160, 220)])
