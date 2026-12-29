class_name FpvLessonCard
extends Control

## Animated instructions for the flying lessons, drawn as vector shapes: a small drone does
## the move while the keys, mouse or sticks that cause it move along. A new lesson opens
## large, then shrinks to the top of the screen. A finished one gets a tick.

const CARD := Vector2(460.0, 168.0)
const SCENE := Vector2(186.0, 40.0)  # top left of the drone picture
const GROUND := 98.0
const INTRO := 2.6  # seconds the card stays large
const TICK := 0.75

const INK := Color(0.07, 0.07, 0.08)
const PAPER := Color(0.94, 0.95, 0.95)
const GREY := Color(0.42, 0.44, 0.47)
const DIM := Color(0.24, 0.25, 0.27)
const LIT := Color(0.25, 0.98, 0.88)
const CORAL := Color(0.95, 0.42, 0.30)

## Seconds per loop.
const LOOPS := {
	"climb": 2.8, "hover": 3.4, "sink": 3.0, "turn": 4.0, "forward": 3.6,
	"side": 3.2, "height": 3.8, "curve": 4.0, "boost": 3.0, "land": 4.0,
}

var lessons: FpvLessons

var _font: Font
var _base := Transform2D.IDENTITY
var _seen: int = -1  # attempt being shown
var _shown: int = 0  # lesson index being shown
var _time: float = 0.0
var _tick: float = 0.0
var _keys := {}  # what is held at this point of the loop: name -> 0..1
var _mouse := Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = get_theme_default_font()


func _process(delta: float) -> void:
	if not visible or lessons == null:
		return
	if lessons.attempt != _seen:
		if _seen >= 0 and lessons.index > _shown:
			_tick = TICK
		_seen = lessons.attempt
		_shown = lessons.index
		_time = 0.0
	if _tick > 0.0:
		_tick -= delta
	else:
		_time += delta
	queue_redraw()


func _draw() -> void:
	if lessons == null or not lessons.active:
		return
	var large := 1.0 - _ease(_time, INTRO, INTRO + 0.45)
	var zoom := lerpf(0.88, 1.5, large) * minf(1.0, size.x / 720.0)
	if _tick <= 0.0:
		zoom *= lerpf(0.9, 1.0, _ease(_time, 0.0, 0.18))
	_base = Transform2D(0.0, Vector2(zoom, zoom), 0.0, Vector2((size.x - CARD.x * zoom) * 0.5, lerpf(14.0, 56.0, large)))
	draw_set_transform_matrix(_base)
	_panel(Rect2(Vector2.ZERO, CARD), Color(INK, 0.9), 8.0)
	if _tick > 0.0:
		_draw_tick(1.0 - _tick / TICK)
		return

	_text(Vector2(16.0, 26.0), lessons.title(), 17, PAPER)
	_draw_steps()
	var id := lessons.id()
	var loop: float = LOOPS[id]
	_keys = {}
	_mouse = Vector2.ZERO
	_draw_scene(id, fmod(_time, loop) / loop)
	if lessons.uses_sticks():
		_draw_sticks(id)
	else:
		_draw_keys(id)
	draw_set_transform_matrix(_base)
	draw_rect(Rect2(16.0, 154.0, CARD.x - 32.0, 5.0), DIM)
	draw_rect(Rect2(16.0, 154.0, (CARD.x - 32.0) * lessons.progress(), 5.0), LIT)


## One dot per lesson, and the skip button.
func _draw_steps() -> void:
	var total := FpvLessons.STEPS.size()
	var x := CARD.x - 16.0
	var skip := lessons.skip_key()
	if not skip.is_empty():
		for i in 2:
			var tip := Vector2(x - i * 7.0, 20.0)
			draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-7, -5), tip + Vector2(-7, 5)]), GREY)
		x -= 20.0
		var wide := _font.get_string_size(skip, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 10.0
		_panel(Rect2(x - wide, 12.0, wide, 16.0), DIM, 3.0)
		_text(Vector2(x - wide + 5.0, 24.0), skip, 11, PAPER)
		x -= wide + 16.0
	for i in total:
		var at := Vector2(x - (total - 1 - i) * 13.0 - 4.0, 20.0)
		draw_circle(at, 4.0 if i == lessons.index else 3.0, LIT if i <= lessons.index else DIM, true, -1.0, true)


func _draw_tick(t: float) -> void:
	var c := CARD * 0.5
	draw_circle(c, 46.0 * _ease(t, 0.0, 0.25), LIT, true, -1.0, true)
	var points := [c + Vector2(-20, 1), c + Vector2(-6, 15), c + Vector2(21, -14)]
	var first := _ease(t, 0.2, 0.35)
	var second := _ease(t, 0.35, 0.6)
	if first > 0.0:
		draw_line(points[0], points[0].lerp(points[1], first), INK, 7.0, true)
	if second > 0.0:
		draw_circle(points[1], 3.5, INK)
		draw_line(points[1], points[1].lerp(points[2], second), INK, 7.0, true)


# --- The move -----------------------------------------------------------------

## p runs 0..1 over the loop. Also records which controls are held at that moment.
func _draw_scene(id: String, p: float) -> void:
	var fade := minf(_ease(p, 0.0, 0.05), 1.0 - _ease(p, 0.95, 1.0))
	match id:
		"climb":
			_ground()
			_height_line(28.0)
			var up := _ease(p, 0.18, 0.75)
			_keys["up"] = _held(p, 0.15, 0.75)
			_side_drone(Vector2(130.0, lerpf(GROUND - 7.0, 28.0, up)), 0.0, fade)
			_arrow(Vector2(186.0, 74.0), Vector2.UP, _keys["up"])
		"hover":
			_ground()
			_height_line(42.0)
			_keys["up"] = _held(p, 0.0, 0.25)
			var y := lerpf(74.0, 42.0, _ease(p, 0.0, 0.32)) + sin(p * 30.0) * 1.2 * _ease(p, 0.32, 0.4)
			# A clock fills while nothing is pressed.
			var wait := clampf((p - 0.35) / 0.55, 0.0, 1.0)
			draw_set_transform_matrix(_base * Transform2D(0.0, SCENE))
			draw_arc(Vector2(130.0, y), 33.0, 0.0, TAU, 48, Color(DIM, fade), 3.0, true)
			if wait > 0.0:
				draw_arc(Vector2(130.0, y), 33.0, -PI * 0.5, -PI * 0.5 + TAU * wait, 48, Color(LIT, fade), 3.0, true)
			_side_drone(Vector2(130.0, y), 0.0, fade)
		"sink":
			_ground()
			_height_line(72.0)
			_keys["down"] = _held(p, 0.15, 0.8)
			_side_drone(Vector2(130.0, lerpf(16.0, 72.0, _ease(p, 0.15, 0.85))), 0.0, fade)
			_arrow(Vector2(186.0, 24.0), Vector2.DOWN, _keys["down"])
		"turn":
			# Left, back to the middle, right, back.
			var left := _ease(p, 0.08, 0.28) - _ease(p, 0.46, 0.60)
			var right := _ease(p, 0.60, 0.76) - _ease(p, 0.92, 1.0)
			var swing := right - left
			_mouse = Vector2(swing, 0.0)
			_keys["yaw"] = signf(swing) * minf(absf(_slope(func(q): return _ease(q, 0.08, 0.28) + _ease(q, 0.60, 0.76), p)), 1.0)
			_ball(Vector2(36.0, 56.0), left > 0.95)
			_ball(Vector2(224.0, 56.0), right > 0.95)
			_top_drone(Vector2(130.0, 60.0), swing * PI * 0.5, 1.0, true)
		"forward":
			_ground()
			var arrive := _ease(p, 0.80, 0.86)
			_beam(210.0, arrive)
			_keys["forward"] = _held(p, 0.10, 0.45)
			# Lean, let go early, slide on and stop.
			var x := lerpf(28.0, 210.0, _ease(p, 0.10, 0.80))
			var tilt := 0.42 * (_ease(p, 0.10, 0.2) - _ease(p, 0.45, 0.55)) - 0.2 * (_ease(p, 0.5, 0.6) - _ease(p, 0.68, 0.8))
			_side_drone(Vector2(x, 60.0), tilt, fade)
		"side":
			_ground()
			var way := -1.0 if lessons.goes_left() else 1.0
			_beam(130.0 + way * 80.0, _ease(p, 0.80, 0.86))
			_keys["left" if way < 0.0 else "right"] = _held(p, 0.10, 0.45)
			var tilt := 0.45 * (_ease(p, 0.10, 0.2) - _ease(p, 0.45, 0.55)) - 0.2 * (_ease(p, 0.5, 0.6) - _ease(p, 0.68, 0.8))
			_side_drone(Vector2(130.0 + way * lerpf(-80.0, 80.0, _ease(p, 0.10, 0.80)), 60.0), tilt * way, fade, false)
		"height":
			_ground()
			_hoop(Vector2(120.0, 26.0), p > 0.47)
			_hoop(Vector2(216.0, 70.0), p > 0.83)
			var path := func(q: float) -> Vector2:
				return Vector2(lerpf(14.0, 252.0, q), lerpf(lerpf(66.0, 26.0, _ease(q, 0.08, 0.44)), 70.0, _ease(q, 0.48, 0.84)))
			var at: Vector2 = path.call(p)
			var slope := _slope(func(q): return path.call(q).y, p) * 0.02
			_keys["forward"] = 1.0
			_keys["up"] = maxf(-slope * 2.0, 0.0)
			_keys["down"] = maxf(slope * 2.0, 0.0)
			_mouse = Vector2(0.0, clampf(slope * 1.6, -1.0, 1.0))
			_sight(at, Vector2(1.0, slope * 0.55), fade)
			_side_drone(at, 0.2 + slope * 0.1, fade)
		"curve":
			var path := func(q: float) -> Vector2:
				var a := lerpf(-PI * 1.02, PI * 0.02, q)
				return Vector2(130.0 + cos(a) * 92.0, 92.0 + sin(a) * 76.0)
			for i in 4:
				var q := 0.2 + i * 0.2
				var way: Vector2 = path.call(q + 0.01) - path.call(q - 0.01)
				_bar(path.call(q), way.angle(), p > q)
			var way: Vector2 = path.call(p + 0.01) - path.call(p - 0.01)
			_keys["forward"] = 1.0
			_keys["yaw"] = 0.6
			var swipe := fmod(p * 3.0, 1.0)  # swipe right, lift, swipe again
			_mouse = Vector2(lerpf(0.16, 1.0, _ease(swipe, 0.0, 0.75) - _ease(swipe, 0.8, 1.0)), 0.0)
			_top_drone(path.call(p), way.angle() + PI * 0.5, fade, false)
		"boost":
			_ground()
			var on := _ease(p, 0.32, 0.42) - _ease(p, 0.86, 0.95)
			_keys["forward"] = 1.0
			_keys["boost"] = _held(p, 0.30, 0.86)
			_streaks(p, on)
			_side_drone(Vector2(110.0 + 46.0 * on, 52.0), 0.28 + 0.2 * on, 1.0)
		"land":
			_ground()
			var touched := _ease(p, 0.86, 0.90)
			draw_set_transform_matrix(_base * Transform2D(0.0, SCENE))
			draw_rect(Rect2(98.0, GROUND - 3.0, 64.0, 5.0), LIT if touched > 0.5 else CORAL)
			_keys["forward"] = _held(p, 0.03, 0.22)
			_keys["down"] = _held(p, 0.46, 0.84)
			var x := lerpf(20.0, 130.0, _ease(p, 0.03, 0.42))
			var tilt := 0.35 * (_ease(p, 0.03, 0.1) - _ease(p, 0.22, 0.3)) - 0.15 * (_ease(p, 0.27, 0.34) - _ease(p, 0.36, 0.44))
			_side_drone(Vector2(x, lerpf(26.0, GROUND - 10.0, _ease(p, 0.46, 0.86))), tilt, fade)
			_arrow(Vector2(186.0, 48.0), Vector2.DOWN, _keys["down"])


# --- Things in the picture ----------------------------------------------------

func _ground() -> void:
	draw_set_transform_matrix(_base * Transform2D(0.0, SCENE))
	draw_line(Vector2(0.0, GROUND), Vector2(258.0, GROUND), GREY, 2.0)


## Height to reach.
func _height_line(y: float) -> void:
	draw_dashed_line(Vector2(66.0, y), Vector2(194.0, y), LIT, 1.5, 6.0)


## Seen from the side, nose to the right, or from behind.
func _side_drone(at: Vector2, tilt: float, alpha: float, nose := true) -> void:
	draw_set_transform_matrix(_base * Transform2D(tilt, SCENE + at))
	var white := Color(PAPER, alpha)
	draw_line(Vector2(-19, 0), Vector2(19, 0), white, 3.5, true)
	draw_rect(Rect2(-9, -5, 18, 9), white)
	if nose:
		draw_rect(Rect2(8, -6, 5, 6), Color(LIT, alpha))
	for side: float in [-1.0, 1.0]:
		draw_line(Vector2(19 * side, 1), Vector2(19 * side, -6), white, 3.0, true)
		var wing := 5.0 + 8.0 * absf(sin(_time * 31.0 + side))
		draw_line(Vector2(19 * side - wing, -7), Vector2(19 * side + wing, -7), white, 2.0, true)


## Seen from above, nose up at heading 0.
func _top_drone(at: Vector2, heading: float, alpha: float, cone: bool) -> void:
	draw_set_transform_matrix(_base * Transform2D(heading, SCENE + at))
	if cone:
		draw_colored_polygon(PackedVector2Array([Vector2(0, -8), Vector2(-20, -62), Vector2(20, -62)]), Color(LIT, 0.22 * alpha))
	var white := Color(PAPER, alpha)
	for corner: Vector2 in [Vector2(-13, -13), Vector2(13, -13), Vector2(13, 13), Vector2(-13, 13)]:
		draw_line(Vector2.ZERO, corner, white, 3.0, true)
		draw_arc(corner, 7.0, 0.0, TAU, 20, white, 1.5, true)
		var blade := Vector2.from_angle(_time * 23.0) * 6.0
		draw_line(corner - blade, corner + blade, white, 1.5, true)
	draw_rect(Rect2(-5, -8, 10, 16), white)
	draw_colored_polygon(PackedVector2Array([Vector2(-5, -9), Vector2(5, -9), Vector2(0, -16)]), Color(LIT, alpha))


func _ball(at: Vector2, lit: bool) -> void:
	draw_set_transform_matrix(_base * Transform2D(0.0, SCENE))
	draw_circle(at, 9.0, LIT if lit else CORAL, true, -1.0, true)


## Circle to stop in, with its beam of light.
func _beam(x: float, lit: float) -> void:
	draw_set_transform_matrix(_base * Transform2D(0.0, SCENE))
	draw_rect(Rect2(x - 28.0, 14.0, 56.0, GROUND - 14.0), Color(LIT, 0.14 + 0.3 * lit))
	draw_line(Vector2(x - 28.0, GROUND), Vector2(x + 28.0, GROUND), LIT, 4.0)


## A gate from the side.
func _hoop(at: Vector2, passed: bool) -> void:
	draw_set_transform_matrix(_base * Transform2D(0.0, SCENE))
	draw_line(at + Vector2(0, 20), Vector2(at.x, GROUND), GREY, 2.0)
	draw_set_transform_matrix(_base * Transform2D(0.0, Vector2(0.36, 1.0), 0.0, SCENE + at))
	draw_arc(Vector2.ZERO, 20.0, 0.0, TAU, 40, LIT if passed else CORAL, 4.0, true)


## A gate from above.
func _bar(at: Vector2, way: float, passed: bool) -> void:
	draw_set_transform_matrix(_base * Transform2D(way, SCENE + at))
	draw_line(Vector2(0, -17), Vector2(0, 17), Color(LIT if passed else CORAL, 0.55), 2.0, true)
	for side: float in [-17.0, 17.0]:
		draw_circle(Vector2(0, side), 3.5, LIT if passed else CORAL, true, -1.0, true)


func _sight(at: Vector2, way: Vector2, alpha: float) -> void:
	draw_set_transform_matrix(_base * Transform2D(0.0, SCENE))
	var dir := way.normalized()
	var tip := at + dir * 46.0
	if tip.x > 256.0:
		return
	draw_dashed_line(at + dir * 24.0, tip, Color(LIT, alpha), 1.5, 4.0)
	draw_arc(tip, 4.0, 0.0, TAU, 16, Color(LIT, alpha), 1.5, true)


func _arrow(at: Vector2, dir: Vector2, on: float) -> void:
	draw_set_transform_matrix(_base * Transform2D(dir.angle(), SCENE + at))
	var shift := fmod(_time * 1.6, 1.0) * 5.0 * on
	for i in 2:
		var x := i * 10.0 + shift
		draw_polyline(PackedVector2Array([Vector2(x - 5, -8), Vector2(x + 2, 0), Vector2(x - 5, 8)]), LIT if on > 0.5 else DIM, 3.0, true)


## Air rushing past; longer and faster with boost.
func _streaks(p: float, on: float) -> void:
	draw_set_transform_matrix(_base * Transform2D(0.0, SCENE))
	var travel := p * 3.0 + maxf(p - 0.36, 0.0) * 6.0
	for i in 9:
		var x := 258.0 * (1.0 - fposmod(travel + fmod(i * i * 0.283, 1.0), 1.0))
		var y := 8.0 + i * 10.0
		var long := lerpf(12.0, 52.0, on)
		draw_line(Vector2(x, y), Vector2(minf(x + long, 258.0), y), LIT if on > 0.5 else GREY, 2.0)


# --- The controls -------------------------------------------------------------

func _draw_keys(id: String) -> void:
	match id:
		"climb", "hover":
			_key(Rect2(26, 74, 126, 34), "SPACE", "up")
		"sink":
			_key(Rect2(68, 72, 42, 40), "C", "down")
		"turn":
			_draw_mouse(Vector2(89, 90), true, false)
		"forward":
			_key(Rect2(68, 72, 42, 40), "W", "forward")
		"side":
			_key(Rect2(40, 72, 42, 40), "A", "left")
			_key(Rect2(96, 72, 42, 40), "D", "right")
		"height":
			_key(Rect2(14, 72, 42, 40), "W", "forward")
			_draw_mouse(Vector2(124, 90), false, true)
		"curve":
			_key(Rect2(14, 72, 42, 40), "W", "forward")
			_draw_mouse(Vector2(124, 90), true, false)
		"boost":
			_key(Rect2(90, 48, 42, 40), "W", "forward")
			_key(Rect2(26, 98, 78, 34), "SHIFT", "boost")
		"land":
			_key(Rect2(74, 48, 42, 40), "W", "forward")
			_key(Rect2(74, 98, 42, 40), "C", "down")


## A key that sinks and lights up while held.
func _key(box: Rect2, text: String, action: String) -> void:
	draw_set_transform_matrix(_base)
	var on: float = _keys.get(action, 0.0)
	_panel(Rect2(box.position + Vector2(0, 5), box.size), GREY, 6.0)
	box.position.y += 4.0 * on
	_panel(box, PAPER.lerp(LIT, on), 6.0)
	var wide := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
	_text(box.get_center() + Vector2(-wide * 0.5, 6.0), text, 17, INK)


func _draw_mouse(at: Vector2, sideways: bool, upright: bool) -> void:
	draw_set_transform_matrix(_base)
	if sideways:
		for side: float in [-1.0, 1.0]:
			_chevron(at + Vector2(44.0 * side, 0), Vector2(side, 0), _mouse.x * side > 0.15)
	if upright:
		for side: float in [-1.0, 1.0]:
			_chevron(at + Vector2(0, 47.0 * side), Vector2(0, side), _mouse.y * side > 0.15)
	at += _mouse * (Vector2(18.0, 0.0) if sideways else Vector2(0.0, 13.0))
	_panel(Rect2(at - Vector2(15, 22), Vector2(30, 44)), PAPER, 14.0)
	draw_line(at + Vector2(0, -22), at + Vector2(0, -4), GREY, 1.5)
	draw_line(at + Vector2(-15, -4), at + Vector2(15, -4), GREY, 1.5)
	draw_line(at + Vector2(0, -17), at + Vector2(0, -10), INK, 4.0)


func _chevron(at: Vector2, dir: Vector2, on: bool) -> void:
	var side := dir.orthogonal() * 7.0
	draw_polyline(PackedVector2Array([at - dir * 4.0 + side, at + dir * 4.0, at - dir * 4.0 - side]), LIT if on else GREY, 3.0, true)


## Controller, radio or touch: both sticks, and the bumper for boost.
func _draw_sticks(id: String) -> void:
	draw_set_transform_matrix(_base)
	if id == "boost" and not lessons.on_touch():
		_draw_bumper()
		return
	var left := Vector2(_keys.get("yaw", 0.0), _keys.get("down", 0.0) - _keys.get("up", 0.0))
	var right := Vector2(_keys.get("right", 0.0) - _keys.get("left", 0.0), -_keys.get("forward", 0.0))
	if id == "boost":
		var on: float = _keys["boost"]
		_stick(Vector2(134, 104), right)
		draw_circle(Vector2(54, 84), 34.0, GREY.lerp(LIT, on), true, -1.0, true)
		if on > 0.5:
			var pulse := fmod(_time * 1.8, 1.0)
			draw_arc(Vector2(54, 84), 36.0 + 9.0 * pulse, 0.0, TAU, 48, Color(LIT, 1.0 - pulse), 2.5, true)
		for i in 2:
			var y := 82.0 - i * 11.0
			draw_polyline(PackedVector2Array([Vector2(43, y + 5), Vector2(54, y - 5), Vector2(65, y + 5)]), INK if on > 0.5 else PAPER, 4.0, true)
		_text(Vector2(35, 103), "BOOST", 12, INK if on > 0.5 else PAPER)
		return
	_stick(Vector2(50, 96), left)
	_stick(Vector2(128, 96), right)


## The whole controller, so it is clear where RB is. The stick is only held forward.
func _draw_bumper() -> void:
	var on: float = _keys["boost"]
	for x: float in [34.0, 144.0]:
		draw_circle(Vector2(x, 122), 19.0, DIM, true, -1.0, true)
	_panel(Rect2(18, 76, 142, 52), DIM, 20.0)
	_panel(Rect2(24, 66, 46, 14), GREY, 5.0)
	draw_circle(Vector2(50, 97), 11.0, GREY, true, -1.0, true)
	draw_circle(Vector2(112, 108), 12.0, INK, true, -1.0, true)
	draw_circle(Vector2(112, 102), 9.0, PAPER, true, -1.0, true)
	draw_polyline(PackedVector2Array([Vector2(107, 91), Vector2(112, 86), Vector2(117, 91)]), PAPER, 2.0, true)
	_key(Rect2(94, 42, 66, 32), "RB", "boost")
	if on > 0.5:
		var pulse := fmod(_time * 1.8, 1.0)
		draw_arc(Vector2(127, 62), 40.0 + 9.0 * pulse, -PI * 0.86, -PI * 0.14, 24, Color(LIT, 1.0 - pulse), 2.5, true)


func _stick(at: Vector2, push: Vector2) -> void:
	push = push.limit_length(1.0)
	var on := push.length() > 0.25
	draw_circle(at, 32.0, DIM, true, -1.0, true)
	draw_arc(at, 32.0, 0.0, TAU, 40, GREY, 2.0, true)
	var knob := at + push * 16.0
	draw_line(at, knob, GREY, 7.0, true)
	draw_circle(knob, 17.0, LIT if on else PAPER, true, -1.0, true)
	draw_arc(knob, 11.0, 0.0, TAU, 28, INK, 1.5, true)


# --- Helpers ------------------------------------------------------------------

func _ease(t: float, from: float, to: float) -> float:
	return smoothstep(from, to, t)


## 1 while held, with a quick press and release.
func _held(p: float, from: float, to: float) -> float:
	return _ease(p, from - 0.02, from + 0.02) - _ease(p, to - 0.02, to + 0.02)


func _slope(f: Callable, p: float) -> float:
	return (f.call(p + 0.01) - f.call(p - 0.01)) / 0.02 * 0.25


func _panel(box: Rect2, color: Color, radius: float) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(int(radius))
	style.corner_detail = 10
	draw_style_box(style, box)


## Text at the real pixel size, so it stays sharp when the card is large.
func _text(at: Vector2, text: String, font_size: int, color: Color) -> void:
	var zoom := _base.get_scale().x
	draw_set_transform_matrix(Transform2D.IDENTITY)
	draw_string(_font, _base * at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(font_size * zoom), color)
	draw_set_transform_matrix(_base)
