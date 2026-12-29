class_name FpvFuse
extends Control

## The contact fuse of a one-way drone: two springy wires that cross in front of the
## camera and end in loops. Drawn after the lens effect, because motion blur must not
## smear something that moves with the camera.

# One wire, in screen heights from the middle (x) and from the top (y).
const PATH: Array[Vector2] = [
	Vector2(-0.62, 1.06), Vector2(-0.34, 0.965), Vector2(-0.12, 0.885), Vector2(0.03, 0.838),
	Vector2(0.14, 0.812), Vector2(0.24, 0.800), Vector2(0.335, 0.802), Vector2(0.375, 0.818),
	Vector2(0.345, 0.836), Vector2(0.25, 0.842), Vector2(0.16, 0.834), Vector2(0.115, 0.820),
]

var drone: FpvDrone
var _curve: PackedVector2Array
var _lag := Vector2.ZERO
var _lag_speed := Vector2.ZERO
var _light: float = 1.0
var _time: float = 0.0


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var steps := 7
	for i in PATH.size() - 1:
		var a := PATH[maxi(i - 1, 0)]
		var d := PATH[mini(i + 2, PATH.size() - 1)]
		for k in steps:
			_curve.append(PATH[i].cubic_interpolate(PATH[i + 1], a, d, float(k) / steps))
	_curve.append(PATH[-1])


func _process(delta: float) -> void:
	if drone == null or not visible:
		return
	_time += delta
	# The free ends trail behind turns and spring back.
	var turn := drone.angular_velocity
	var pull := Vector2(turn.y * 0.010, turn.x * 0.008).limit_length(0.05)
	var step := minf(delta, 0.03)
	_lag_speed += ((pull - _lag) * 420.0 - _lag_speed * 13.0) * step
	_lag += _lag_speed * step
	var l := drone.world.light_at(drone.camera.global_position)
	_light = lerpf(_light, clampf(0.22 + 0.9 * l.x + 0.3 * l.y, 0.2, 1.0), 1.0 - exp(-delta * 6.0))
	queue_redraw()


func _draw() -> void:
	if drone == null:
		return
	for side: float in [1.0, -1.0]:
		_wire(side)


func _wire(side: float) -> void:
	var points := PackedVector2Array()
	var n := _curve.size()
	var buzz := 0.0011 * (0.3 + drone.throttle_smooth)
	for i in n:
		var t := float(i) / (n - 1)
		var give := t * t
		var p := _curve[i]
		p.x *= side
		p += _lag * give + Vector2(0.0, _lag.x * side * 0.7 * give)
		p += Vector2(sin(_time * 211.0 + t * 9.0), sin(_time * 173.0 + t * 7.0 + side)) * buzz * give
		points.append(Vector2(size.x * 0.5 + p.x * size.y, p.y * size.y))
	var unit := size.y / 720.0
	for i in n - 1:
		var t := float(i) / (n - 1)
		var a := points[i]
		var b := points[i + 1]
		var along := (b - a).normalized()
		var across := Vector2(-along.y, along.x)
		if across.y > 0.0:
			across = -across  # towards the sky
		var w := lerpf(8.0, 3.5, minf(t * 1.6, 1.0)) * unit
		var tip := along * 0.6 * unit
		# Colour fringes of a cheap lens, stronger towards the edge of the picture.
		var fringe := absf(a.x / size.x - 0.5) * 3.0 * unit
		draw_line(a + across * (w * 0.4 + fringe), b + across * (w * 0.4 + fringe) + tip, Color(0.95, 0.55, 0.40, 0.28 * _light), w * 0.6, true)
		draw_line(a - across * (w * 0.4 + fringe), b - across * (w * 0.4 + fringe) + tip, Color(0.35, 0.50, 0.98, 0.30 * _light), w * 0.6, true)
		draw_line(a, b + tip, Color(0.20, 0.195, 0.19).lerp(Color(0.50, 0.49, 0.47), _light), w, true)
		# Bare metal catches the sky where it lies flat.
		var shine := pow(absf(along.x), 3.0) * (0.55 + 0.45 * sin(t * 17.0 + _lag.y * 60.0 + side))
		draw_line(a + across * w * 0.18, b + across * w * 0.18 + tip, Color(0.97, 0.965, 0.94, (0.25 + 0.7 * shine) * _light), w * 0.42, true)
