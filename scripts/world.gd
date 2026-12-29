class_name FpvWorld
extends Node3D

## Base map and simple training course: sky, fog, ground grid, eight racing gates,
## and height/scale reference pylons. Everything is generated in code so the
## download stays small.

@export var low_quality: bool = false

var gates: Array[Dictionary] = []
var spawn_position := Vector3(0.0, 0.4, 18.0)
var spawn_yaw: float = 0.0
var center := Vector2(0.0, -20.0)
var flight_radius: float = 140.0
var water_level: float = -1000.0
var grade: float = 0.0  # bodycam colours: faded, contrasty, blown highlights
var free_roam: bool = false  # no gates, laps or battery drain

var night: bool = false
var goggles: bool = false  # thermal night vision on
var people: FpvPeople
var _day := {}  # daylight values, to come back to
var _plain_view := {}  # how the picture looks without the thermal camera
var _gate_rings: Array[MeshInstance3D] = []

var _mat_gate_a: StandardMaterial3D
var _mat_gate_b: StandardMaterial3D
var _mat_pylon: StandardMaterial3D
var _mat_pad: StandardMaterial3D
var _sun: DirectionalLight3D


func ground_height(_x: float, _z: float) -> float:
	return 0.0


## Baked light at a point: x = sky, y = bounced sun. Plain maps are lit everywhere.
func light_at(_p: Vector3) -> Vector2:
	return Vector2(1.0, 0.0)


func set_low_quality(enabled: bool) -> void:
	low_quality = enabled
	if _sun != null:
		if not _day.is_empty():
			_sun.light_energy = _day["sun"]
		_sun.shadow_enabled = not enabled


## How bright a person at this point looks.
func people_light(p: Vector3) -> float:
	return 0.35 + 0.65 * light_at(p).x


## Moonlight or daylight. Call after set_low_quality, which restores the daytime sun.
func set_night(on: bool) -> void:
	night = on
	var thermal := goggles
	set_goggles(false)
	var env := (find_children("*", "WorldEnvironment", false, false)[0] as WorldEnvironment).environment
	if _day.is_empty():
		_day = {"sky": env.background_energy_multiplier, "ambient": env.ambient_light_energy, "fog": env.fog_light_color, "color": _sun.light_color}
	_day["sun"] = _sun.light_energy
	_dim(env)
	_sun.light_energy = _day["sun"] * (0.20 if on else 1.0)
	_sun.light_color = Color(0.62, 0.76, 1.0) if on else _day["color"]
	set_goggles(thermal)


func _dim(env: Environment) -> void:
	env.background_energy_multiplier = _day["sky"] * (0.13 if night else 1.0)
	env.ambient_light_energy = _day["ambient"]
	env.fog_light_color = Color(0.040, 0.052, 0.078) if night else _day["fog"]


## The thermal camera sees heat instead of light, so day and night look the same. Our own
## shaders show their heat; everything else is lit evenly and its brightness is used.
func set_goggles(on: bool) -> void:
	if on == not _plain_view.is_empty():
		goggles = on
		return
	goggles = on
	RenderingServer.global_shader_parameter_set("thermal", 1.0 if on else 0.0)
	var env := (find_children("*", "WorldEnvironment", false, false)[0] as WorldEnvironment).environment
	_sun.visible = not on
	if not on:
		for key: String in _plain_view:
			env.set(key, _plain_view[key])
		_plain_view.clear()
		return
	var view := {
		"background_mode": Environment.BG_COLOR, "background_color": Color(0.10, 0.10, 0.10), "background_energy_multiplier": 1.0,
		"ambient_light_source": Environment.AMBIENT_SOURCE_COLOR, "ambient_light_color": Color(0.8, 0.8, 0.8), "ambient_light_energy": 0.5,
		"reflected_light_source": Environment.REFLECTION_SOURCE_DISABLED, "tonemap_mode": Environment.TONE_MAPPER_LINEAR,
		"tonemap_exposure": 1.0, "fog_light_color": Color(0.36, 0.36, 0.36),
	}
	for key: String in view:
		_plain_view[key] = env.get(key)
		env.set(key, view[key])


func _ready() -> void:
	_make_materials()
	_build_environment()
	_build_ground()
	_build_course()


func _make_materials() -> void:
	_mat_gate_a = StandardMaterial3D.new()
	_mat_gate_a.albedo_color = Color(0.10, 0.90, 0.82)
	_mat_gate_a.emission_enabled = true
	_mat_gate_a.emission = Color(0.04, 0.65, 0.60)
	_mat_gate_a.emission_energy_multiplier = 1.4
	_mat_gate_a.roughness = 0.35

	_mat_gate_b = StandardMaterial3D.new()
	_mat_gate_b.albedo_color = Color(0.95, 0.36, 0.24)
	_mat_gate_b.emission_enabled = true
	_mat_gate_b.emission = Color(0.75, 0.16, 0.08)
	_mat_gate_b.emission_energy_multiplier = 0.4
	_mat_gate_b.roughness = 0.35

	_mat_pylon = StandardMaterial3D.new()
	_mat_pylon.albedo_color = Color(0.88, 0.90, 0.92)
	_mat_pylon.roughness = 0.7

	_mat_pad = StandardMaterial3D.new()
	_mat_pad.albedo_color = Color(0.14, 0.18, 0.22)
	_mat_pad.roughness = 0.9


func _build_environment() -> void:
	var env_node := WorldEnvironment.new()
	env_node.name = "WorldEnvironment"
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.16, 0.40, 0.76)
	sky_mat.sky_horizon_color = Color(0.74, 0.86, 0.96)
	sky_mat.ground_bottom_color = Color(0.22, 0.28, 0.24)
	sky_mat.ground_horizon_color = Color(0.56, 0.63, 0.58)
	sky.sky_material = sky_mat
	env.sky = sky
	env.fog_enabled = true
	env.fog_light_color = Color(0.74, 0.86, 0.96)
	env.fog_depth_begin = 45.0
	env.fog_depth_end = 180.0
	env_node.environment = env
	add_child(env_node)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-48.0, 35.0, 0.0)
	sun.light_energy = 1.3
	sun.shadow_enabled = not low_quality
	if not low_quality:
		sun.directional_shadow_max_distance = 90.0
	add_child(sun)
	_sun = sun


func _build_ground() -> void:
	var tex := _make_grid_texture()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.uv1_scale = Vector3(60.0, 60.0, 1.0)
	mat.roughness = 0.94

	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	var plane := PlaneMesh.new()
	plane.size = Vector2(320.0, 320.0)
	ground.mesh = plane
	ground.material_override = mat
	add_child(ground)

	var pad := MeshInstance3D.new()
	pad.name = "LaunchPad"
	var pad_mesh := CylinderMesh.new()
	pad_mesh.top_radius = 3.0
	pad_mesh.bottom_radius = 3.2
	pad_mesh.height = 0.08
	pad_mesh.radial_segments = 24
	pad.mesh = pad_mesh
	pad.material_override = _mat_pad
	pad.position = Vector3(0.0, 0.04, 18.0)
	add_child(pad)

	var pad_ring := MeshInstance3D.new()
	var ring := TorusMesh.new()
	ring.inner_radius = 2.8
	ring.outer_radius = 3.0
	ring.rings = 32
	ring.ring_segments = 8
	pad_ring.mesh = ring
	pad_ring.material_override = _mat_gate_b
	pad_ring.position = Vector3(0.0, 0.1, 18.0)
	add_child(pad_ring)


func _make_grid_texture() -> ImageTexture:
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var grid := (x % 32 == 0) or (y % 32 == 0)
			var checker := ((x / 32) + (y / 32)) % 2
			var c := Color(0.20, 0.27, 0.22) if checker == 0 else Color(0.23, 0.30, 0.25)
			if grid:
				c = Color(0.37, 0.45, 0.36)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


func _build_course() -> void:
	var points := [
		Vector3(0.0, 5.0, 12.0),  # straight ahead of the launch pad
		Vector3(0.0, 5.0, 0.0),
		Vector3(18.0, 5.5, -14.0),
		Vector3(30.0, 4.5, -36.0),
		Vector3(12.0, 6.0, -56.0),
		Vector3(-14.0, 5.0, -52.0),
		Vector3(-30.0, 4.5, -30.0),
		Vector3(-20.0, 6.5, -8.0),
	]

	gates.clear()
	for i in points.size():
		var p: Vector3 = points[i]
		var next_p: Vector3 = points[(i + 1) % points.size()]
		var forward := next_p - p
		forward.y = 0.0
		forward = forward.normalized()
		if i > 0:
			# Face halfway between the way in and the way out, so no gate is edge-on.
			var way_in: Vector3 = p - points[i - 1]
			way_in.y = 0.0
			forward = (forward + way_in.normalized()).normalized()
		gates.append({"position": p, "radius": 3.55, "forward": forward, "ring_radius": 3.775, "tube_radius": 0.225})
		_add_gate(p, forward)
	set_active_gate(0)

	# Pylons give strong motion/height cues while flying.
	var pylon_mesh := CylinderMesh.new()
	pylon_mesh.top_radius = 0.18
	pylon_mesh.bottom_radius = 0.28
	pylon_mesh.height = 7.0
	pylon_mesh.radial_segments = 8
	for i in range(12):
		var angle := TAU * float(i) / 12.0
		var radius := 46.0 + (i % 3) * 5.0
		var pylon := MeshInstance3D.new()
		pylon.mesh = pylon_mesh
		pylon.material_override = _mat_pylon
		pylon.position = Vector3(cos(angle) * radius, 3.5, -24.0 + sin(angle) * radius)
		add_child(pylon)
		_add_pole_body(pylon.position, 0.28, 7.0)


func show_gates(enabled: bool) -> void:
	for ring in _gate_rings:
		ring.visible = enabled


## The next gate to fly through is cyan, all others are orange.
func set_active_gate(index: int) -> void:
	for i in _gate_rings.size():
		_gate_rings[i].material_override = _mat_gate_a if i == index else _mat_gate_b


func _add_gate(p: Vector3, forward: Vector3) -> void:
	var x_axis := _add_ring(p, forward, 3.55, 4.0)

	# Two support legs from the ground up to the sides of the ring.
	var leg_mesh := CylinderMesh.new()
	leg_mesh.top_radius = 0.14
	leg_mesh.bottom_radius = 0.20
	leg_mesh.height = p.y
	leg_mesh.radial_segments = 6
	for side in [-1.0, 1.0]:
		var leg := MeshInstance3D.new()
		leg.mesh = leg_mesh
		leg.material_override = _mat_pylon
		leg.position = p + x_axis * (3.9 * side) - Vector3.UP * (p.y * 0.5)
		add_child(leg)
		_add_pole_body(leg.position, 0.18, p.y)


func _add_pole_body(at: Vector3, radius: float, height: float) -> void:
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	var node := CollisionShape3D.new()
	node.shape = shape
	var body := StaticBody3D.new()
	body.position = at
	body.add_child(node)
	add_child(body)


## A glowing hoop facing along forward.
func _add_ring(p: Vector3, forward: Vector3, inner: float, outer: float) -> Vector3:
	var y_axis := forward.normalized()
	var x_axis := Vector3.UP.cross(y_axis).normalized()
	if x_axis.length_squared() < 0.001:
		x_axis = Vector3.RIGHT
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = inner
	ring_mesh.outer_radius = outer
	ring_mesh.rings = 48
	ring_mesh.ring_segments = 10
	var ring := MeshInstance3D.new()
	ring.name = "GateRing"
	ring.mesh = ring_mesh
	ring.transform = Transform3D(Basis(x_axis, y_axis, x_axis.cross(y_axis).normalized()), p)
	add_child(ring)
	_gate_rings.append(ring)
	return x_axis
