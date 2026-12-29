class_name FpvSchool
extends FpvWorld

## Open field for the flying lessons. Gates, circles and beacons are put up for one
## lesson at a time by FpvLessons.

const CIRCLE_RADIUS := 4.5

var _props: Array[Node] = []
var _beam: StandardMaterial3D
var _circle: Node3D


func _ready() -> void:
	free_roam = true
	center = Vector2(0.0, -30.0)
	flight_radius = 150.0
	super()
	# Clear air, so the next goal is easy to see.
	var env := (get_node("WorldEnvironment") as WorldEnvironment).environment
	env.fog_density = 0.0016
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.6


## Mown grass with faint lines, to read speed and height from.
func _make_grid_texture() -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var img := Image.create(128, 128, true, Image.FORMAT_RGBA8)
	for y in 128:
		for x in 128:
			var c := Color(0.17, 0.25, 0.09) if (x / 32) % 2 == 0 else Color(0.21, 0.30, 0.11)
			c = c * rng.randf_range(0.82, 1.12)
			if x % 64 == 0 or y % 64 == 0:
				c = Color(0.42, 0.48, 0.30)
			c.a = 1.0
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _build_course() -> void:
	# Poles and blocks around the edge make height and speed easy to judge.
	for i in 20:
		var angle := TAU * i / 20.0
		var at := Vector3(cos(angle), 0.0, sin(angle)) * (96.0 + (i % 3) * 9.0) + Vector3(0.0, 0.0, -30.0)
		_add_pole(at, 9.0)
		if i % 2 == 0:
			var box := BoxMesh.new()
			box.size = Vector3(7.0, 4.0 + (i % 3) * 3.0, 7.0)
			var block := MeshInstance3D.new()
			block.mesh = box
			block.material_override = _mat_pad
			block.position = at * 1.12 + Vector3.UP * box.size.y * 0.5
			block.create_convex_collision()
			add_child(block)
	_beam = StandardMaterial3D.new()
	_beam.albedo_color = Color(0.10, 0.90, 0.82, 0.16)
	_beam.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam.cull_mode = BaseMaterial3D.CULL_DISABLED


func clear_props() -> void:
	for node in _props:
		node.queue_free()
	_props.clear()
	_gate_rings.clear()
	_circle = null
	gates.clear()


## Gates to fly through in this order.
func put_gates(points: Array, way_in: Vector3) -> void:
	var before := get_child_count()
	for i in points.size():
		var p: Vector3 = points[i]
		var from: Vector3 = way_in if i == 0 else points[i - 1]
		var to: Vector3 = points[i + 1] if i + 1 < points.size() else p + (p - from)
		var a := Vector3(p.x - from.x, 0.0, p.z - from.z).normalized()
		var b := Vector3(to.x - p.x, 0.0, to.z - p.z).normalized()
		var forward := (a + b).normalized()
		gates.append({"position": p, "radius": 3.55, "forward": forward, "ring_radius": 3.775, "tube_radius": 0.225})
		_add_gate(p, forward)
	set_active_gate(0)
	for node in get_children().slice(before):
		_props.append(node)


## A circle on the ground with a beam of light, to stop in.
func put_circle(at: Vector3) -> void:
	if _circle != null:
		_circle.position = at
		return
	_circle = Node3D.new()
	_circle.position = at
	add_child(_circle)
	_props.append(_circle)
	var ring := TorusMesh.new()
	ring.inner_radius = CIRCLE_RADIUS - 0.35
	ring.outer_radius = CIRCLE_RADIUS
	ring.rings = 48
	ring.ring_segments = 8
	var ring_node := MeshInstance3D.new()
	ring_node.mesh = ring
	ring_node.material_override = _mat_gate_a
	ring_node.position.y = 0.12
	_circle.add_child(ring_node)
	var tube := CylinderMesh.new()
	tube.top_radius = CIRCLE_RADIUS - 0.2
	tube.bottom_radius = CIRCLE_RADIUS - 0.2
	tube.height = 14.0
	tube.cap_top = false
	tube.cap_bottom = false
	var beam := MeshInstance3D.new()
	beam.mesh = tube
	beam.material_override = _beam
	beam.position.y = 7.0
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_circle.add_child(beam)


## A pole with a ball on top, to turn towards.
func put_beacon(at: Vector3) -> void:
	var before := get_child_count()
	_add_pole(Vector3(at.x, 0.0, at.z), at.y)
	var ball := SphereMesh.new()
	ball.radius = 0.9
	ball.height = 1.8
	var node := MeshInstance3D.new()
	node.mesh = ball
	node.material_override = _mat_gate_b
	node.position = at
	add_child(node)
	_gate_rings.append(node)  # lit like a gate when it is the current goal
	for child in get_children().slice(before):
		_props.append(child)


func _add_pole(at: Vector3, height: float) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.18
	mesh.bottom_radius = 0.28
	mesh.height = height
	mesh.radial_segments = 8
	var pole := MeshInstance3D.new()
	pole.mesh = mesh
	pole.material_override = _mat_pylon
	pole.position = at + Vector3.UP * height * 0.5
	add_child(pole)
	_add_pole_body(pole.position, 0.28, height)
