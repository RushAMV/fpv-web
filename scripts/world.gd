class_name FpvWorld
extends Node3D

## Procedural FPV practice course: sky, fog, ground grid, eight racing gates,
## and height/scale reference pylons. Everything is generated in code so the
## web export stays tiny and loads almost instantly.

@export var low_quality: bool = false

var gates: Array[Dictionary] = []

var _mat_gate_a: StandardMaterial3D
var _mat_gate_b: StandardMaterial3D
var _mat_pylon: StandardMaterial3D
var _mat_pad: StandardMaterial3D
var _sun: DirectionalLight3D


func set_low_quality(enabled: bool) -> void:
	low_quality = enabled
	if _sun != null:
		_sun.shadow_enabled = not enabled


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
	_mat_gate_b.albedo_color = Color(1.0, 0.52, 0.14)
	_mat_gate_b.emission_enabled = true
	_mat_gate_b.emission = Color(0.75, 0.28, 0.04)
	_mat_gate_b.emission_energy_multiplier = 1.2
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
	ring.rings = 8
	ring.ring_segments = 32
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
		Vector3(0.0, 5.0, 0.0),
		Vector3(18.0, 5.5, -14.0),
		Vector3(30.0, 4.5, -36.0),
		Vector3(12.0, 6.0, -56.0),
		Vector3(-14.0, 5.0, -52.0),
		Vector3(-30.0, 4.5, -30.0),
		Vector3(-20.0, 6.5, -8.0),
		Vector3(0.0, 5.0, 12.0),
	]

	gates.clear()
	for i in points.size():
		var p: Vector3 = points[i]
		var next_p: Vector3 = points[(i + 1) % points.size()]
		var forward := next_p - p
		forward.y = 0.0
		forward = forward.normalized()
		gates.append({"position": p, "radius": 4.0, "forward": forward})
		_add_gate(p, forward, i % 2 == 0)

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


func _add_gate(p: Vector3, forward: Vector3, color_a: bool) -> void:
	var y_axis := forward.normalized()
	var x_axis := Vector3.UP.cross(y_axis).normalized()
	if x_axis.length_squared() < 0.001:
		x_axis = Vector3.RIGHT
	var z_axis := x_axis.cross(y_axis).normalized()

	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 3.55
	ring_mesh.outer_radius = 4.0
	ring_mesh.rings = 10
	ring_mesh.ring_segments = 32

	var ring := MeshInstance3D.new()
	ring.name = "GateRing"
	ring.mesh = ring_mesh
	ring.material_override = _mat_gate_a if color_a else _mat_gate_b
	ring.transform = Transform3D(Basis(x_axis, y_axis, z_axis), p)
	add_child(ring)

	# Two support legs to the ground.
	var leg_mesh := CylinderMesh.new()
	leg_mesh.top_radius = 0.14
	leg_mesh.bottom_radius = 0.20
	leg_mesh.height = maxf(p.y - 4.0, 0.5)
	leg_mesh.radial_segments = 6
	for side in [-1.0, 1.0]:
		var leg := MeshInstance3D.new()
		leg.mesh = leg_mesh
		leg.material_override = _mat_pylon
		leg.position = p + x_axis * (3.75 * side) - Vector3.UP * (p.y - leg_mesh.height * 0.5)
		add_child(leg)
