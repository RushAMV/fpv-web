class_name FpvVehicles
extends RefCounted

## Models and weapon data of the kamikaze targets. Everything faces -Z. Painted parts
## use the camouflage texture, small parts (tyres, glass, lights) plain colours.

const RUBBER := Color(0.045, 0.045, 0.048)
const STEEL := Color(0.16, 0.16, 0.165)
const DARK := Color(0.07, 0.07, 0.075)
const GLASS := Color(0.05, 0.08, 0.10)
const LAMP := Color(0.92, 0.90, 0.80)
const TAIL := Color(0.55, 0.05, 0.04)
const CANVAS := Color(0.30, 0.29, 0.20)

static var _camo: ShaderMaterial
static var _sand: ShaderMaterial
static var _grey: ShaderMaterial
static var _plain: ShaderMaterial


static func paint(tex: String, tint: Color) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/surface.gdshader")
	mat.set_shader_parameter("albedo_tex", load("res://assets/tex/%s.jpg" % tex))
	mat.set_shader_parameter("normal_tex", load("res://assets/tex/%s_n.jpg" % tex))
	mat.set_shader_parameter("noise_tex", load("res://assets/tex/noise.png"))
	mat.set_shader_parameter("object_space", true)
	mat.set_shader_parameter("tile", 3.4)
	mat.set_shader_parameter("grime", 0.25)
	mat.set_shader_parameter("moss", 0.0)
	mat.set_shader_parameter("base_roughness", 0.62)
	mat.set_shader_parameter("tint", tint)
	return mat


## Vertex colours only; heat is how bright it looks to a thermal camera.
static func plain(heat: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/plain.gdshader")
	mat.set_shader_parameter("heat", heat)
	return mat


static func _materials() -> void:
	if _camo != null:
		return
	_camo = paint("camo", Color(1.0, 1.0, 1.0))
	_sand = paint("camo", Color(1.0, 0.86, 0.72))
	_grey = paint("concrete", Color(0.80, 0.80, 0.78))
	for mat in [_camo, _sand]:
		mat.set_shader_parameter("heat", 0.80)
	_plain = plain(0.66)
	_plain.set_shader_parameter("roughness", 0.45)
	_plain.set_shader_parameter("metal", 0.2)


## Builds a target under node and returns its data (see strike.gd for how it is used).
static func build(kind: String, node: Node3D, rng: RandomNumberGenerator) -> Dictionary:
	_materials()
	match kind:
		"TANK":
			return _tank(node, rng)
		"CAR":
			return _car(node, rng)
		"TRUCK":
			return _truck(node, rng)
		"SAM":
			return _sam(node, rng)
	return _fuel(node)


static func _data(points: int, half: Vector3) -> Dictionary:
	return {"points": points, "half": half, "turret": null, "gun": null, "spinner": null}


static func _joint(parent: Node3D, at: Vector3) -> Node3D:
	var node := Node3D.new()
	node.position = at
	parent.add_child(node)
	return node


## Tube lying along X (wheels) or pointing to -Z (barrels).
static func _wheel(kit: MeshKit, at: Vector3, radius: float, width: float, hub := STEEL) -> void:
	var side := Basis(Vector3.BACK, PI * 0.5)
	kit.tube(Transform3D(side, at + Vector3(width * 0.5, 0, 0)), width, radius, radius, 0.0, 20, 1, 2.0, RUBBER, {}, true, false)
	kit.tube(Transform3D(side, at + Vector3(width * 0.5 + 0.015, 0, 0)), width + 0.03, radius * 0.56, radius * 0.56, 0.0, 14, 1, 2.0, hub, {}, true, false)
	kit.tube(Transform3D(side, at + Vector3(width * 0.5 + 0.04, 0, 0)), width + 0.08, radius * 0.16, radius * 0.16, 0.0, 8, 1, 2.0, DARK, {}, true, false)


static func _barrel(kit: MeshKit, at: Vector3, length: float, radius: float, color := STEEL) -> void:
	kit.tube(Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), at), length, radius, radius * 0.85, 0.0, 12, 1, 2.0, color, {}, true, false)


static func _tank(node: Node3D, rng: RandomNumberGenerator) -> Dictionary:
	var body := MeshKit.new()
	var bits := MeshKit.new()
	# Tracks: links around sprocket, road wheels and idler.
	for s: float in [-1.0, 1.0]:
		var x := 1.42 * s
		for z: float in [-1.9, -1.15, -0.4, 0.35, 1.1, 1.85]:
			_wheel(bits, Vector3(x, 0.42, z), 0.36, 0.42, Color(0.17, 0.18, 0.12))
		_wheel(bits, Vector3(x, 0.72, -2.75), 0.32, 0.40, Color(0.17, 0.18, 0.12))
		_wheel(bits, Vector3(x, 0.72, 2.65), 0.32, 0.40, Color(0.17, 0.18, 0.12))
		var path := [Vector2(-1.95, 0.05), Vector2(1.9, 0.05), Vector2(2.85, 0.45), Vector2(2.95, 0.80), Vector2(2.65, 1.06), Vector2(-2.75, 1.06), Vector2(-3.05, 0.80), Vector2(-2.95, 0.45)]
		for i in path.size():
			var a: Vector2 = path[i]
			var b: Vector2 = path[(i + 1) % path.size()]
			var count := maxi(1, roundi(a.distance_to(b) / 0.17))
			var turn := Basis(Vector3.RIGHT, -atan2(b.y - a.y, b.x - a.x))
			for k in count:
				var q := a.lerp(b, (k + 0.5) / count)
				bits.box(Vector3(x, q.y, q.x), Vector3(0.54, 0.08, 0.13), DARK, turn, false)
		# Fender, skirt plates, stowage.
		body.box(Vector3(x, 1.16, -0.05), Vector3(0.66, 0.06, 6.1), Color.WHITE)
		for k in 5:
			body.box(Vector3(s * 1.74, 0.92, -1.9 + k * 0.95), Vector3(0.05, 0.46, 0.90), Color(0.92, 0.92, 0.92) * rng.randf_range(0.9, 1.05), Basis.IDENTITY, false)
		body.box(Vector3(x, 1.32, 1.7), Vector3(0.5, 0.28, 1.1), Color(0.9, 0.9, 0.9), Basis.IDENTITY, false)
		body.box(Vector3(x, 1.30, 0.2), Vector3(0.46, 0.22, 0.8), Color(0.95, 0.95, 0.95), Basis.IDENTITY, false)
		bits.box(Vector3(s * 1.0, 1.30, -2.62), Vector3(0.24, 0.18, 0.12), LAMP, Basis.IDENTITY, false)
		bits.box(Vector3(s * 1.35, 0.98, 3.0), Vector3(0.18, 0.10, 0.05), TAIL, Basis.IDENTITY, false)
		bits.tube(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(s * 0.75, 1.12, 2.8)), 0.45, 0.10, 0.10, 0.03, 10, 1, 2.0, STEEL, {}, false, false)
	# Hull with a sloped nose and an engine deck.
	body.box(Vector3(0, 0.80, 0.15), Vector3(2.3, 0.80, 5.4))
	body.box(Vector3(0, 1.22, 0.55), Vector3(2.5, 0.30, 4.5))
	body.box(Vector3(0, 1.10, -2.35), Vector3(2.3, 0.10, 1.7), Color.WHITE, Basis(Vector3.RIGHT, -0.36))
	body.box(Vector3(0, 0.62, -2.72), Vector3(2.3, 0.10, 0.85), Color.WHITE, Basis(Vector3.RIGHT, 0.85))
	for k in 7:
		bits.box(Vector3(0, 1.39, 1.55 + k * 0.17), Vector3(1.6, 0.03, 0.08), DARK, Basis.IDENTITY, false)
	body.tube(Transform3D(Basis.IDENTITY, Vector3(0.55, 1.36, -1.35)), 0.09, 0.30, 0.28, 0.0, 16, 1, 2.0, Color.WHITE, {}, true, false)
	for s: float in [-0.7, 0.7]:
		bits.box(Vector3(s, 0.72, -2.98), Vector3(0.14, 0.2, 0.12), STEEL, Basis.IDENTITY, false)
	body.commit(node, _camo)
	bits.commit(node, _plain)

	# Turret.
	var turret := _joint(node, Vector3(0, 1.38, 0.05))
	var top := MeshKit.new()
	var kit := MeshKit.new()
	top.tube(Transform3D(Basis(Vector3.UP, PI / 8.0).scaled(Vector3(1.0, 1.0, 1.0)), Vector3(0, 0, 0.1)), 0.66, 1.42, 1.02, 0.0, 8, 1, 2.0, Color.WHITE, {}, true)
	top.box(Vector3(0, 0.34, 1.45), Vector3(1.7, 0.42, 0.75), Color(0.94, 0.94, 0.94))
	top.tube(Transform3D(Basis.IDENTITY, Vector3(0.42, 0.66, 0.35)), 0.20, 0.34, 0.30, 0.0, 14, 1, 2.0, Color.WHITE, {}, true)
	top.tube(Transform3D(Basis.IDENTITY, Vector3(-0.45, 0.66, 0.30)), 0.07, 0.30, 0.28, 0.0, 14, 1, 2.0, Color.WHITE, {}, true, false)
	kit.box(Vector3(-0.35, 0.78, -0.45), Vector3(0.26, 0.22, 0.30), DARK, Basis.IDENTITY, false)
	kit.box(Vector3(-0.35, 0.79, -0.61), Vector3(0.18, 0.13, 0.02), GLASS, Basis.IDENTITY, false)
	for s: float in [-1.0, 1.0]:
		for k in 3:
			kit.tube(Transform3D(Basis(Vector3.RIGHT, -0.9), Vector3(s * (1.02 + k * 0.10), 0.42, -0.52 + k * 0.16)), 0.26, 0.05, 0.05, 0.0, 8, 1, 2.0, DARK, {}, true, false)
	kit.beam(Vector3(0.75, 0.6, 1.3), Vector3(0.85, 2.5, 1.45), 0.025, DARK, false)
	for k in 4:
		kit.box(Vector3(0, 0.14 + k * 0.13, 1.86), Vector3(1.6, 0.03, 0.04), STEEL, Basis.IDENTITY, false)
	top.commit(turret, _camo)
	kit.commit(turret, _plain)
	var gun := _joint(turret, Vector3(0, 0.34, -1.0))
	var arm := MeshKit.new()
	arm.box(Vector3(0, 0, -0.18), Vector3(0.72, 0.44, 0.50), Color(0.95, 0.95, 0.95), Basis.IDENTITY, false)
	_barrel(arm, Vector3(0, 0, -0.4), 3.3, 0.095, Color(0.9, 0.9, 0.9))
	_barrel(arm, Vector3(0, 0, -1.9), 0.55, 0.145, Color(0.85, 0.85, 0.85))
	arm.commit(gun, _camo)
	var tip := MeshKit.new()
	_barrel(tip, Vector3(0, 0, -3.65), 0.34, 0.13, DARK)
	tip.commit(gun, _plain)
	var data := _data(100, Vector3(1.75, 1.15, 3.1))
	data.merge({"turret": turret, "gun": gun, "muzzles": [Vector3(0, 0, -4.1)], "weapon": "flak", "speed": 62.0, "rounds": 1, "gap": 0.1, "reload": 1.9, "spread": 0.028, "damage": 26.0, "max_pitch": 1.0, "pitch": 0.62}, true)
	return data


## Pickup with a machine gun on the bed.
static func _car(node: Node3D, rng: RandomNumberGenerator) -> Dictionary:
	var body := MeshKit.new()
	var bits := MeshKit.new()
	for z: float in [-1.55, 1.45]:
		for x: float in [-0.86, 0.86]:
			_wheel(bits, Vector3(x, 0.42, z), 0.42, 0.28, Color(0.30, 0.29, 0.26))
			# Wheel arch.
			body.box(Vector3(x * 1.02, 0.92, z), Vector3(0.34, 0.10, 1.06))
			for e: float in [-1.0, 1.0]:
				body.box(Vector3(x * 1.02, 0.78, z + e * 0.56), Vector3(0.34, 0.34, 0.10), Color.WHITE, Basis(Vector3.RIGHT, e * 0.45), false)
	bits.box(Vector3(0, 0.50, 0), Vector3(1.25, 0.18, 4.6), DARK)
	body.box(Vector3(0, 0.80, -1.72), Vector3(1.55, 0.44, 1.25))
	body.box(Vector3(0, 1.05, -1.66), Vector3(1.62, 0.08, 1.30), Color.WHITE, Basis(Vector3.RIGHT, 0.05))
	body.box(Vector3(0, 0.76, -0.25), Vector3(1.80, 0.52, 1.75))
	# Cabin: roof on raked pillars with glass between.
	body.box(Vector3(0, 1.72, -0.10), Vector3(1.50, 0.07, 1.20))
	for x: float in [-0.75, 0.75]:
		body.beam(Vector3(x * 1.10, 1.02, -1.05), Vector3(x * 0.97, 1.70, -0.62), 0.08, Color.WHITE, false)
		body.beam(Vector3(x * 1.10, 1.02, 0.52), Vector3(x * 0.97, 1.70, 0.44), 0.10, Color.WHITE, false)
		body.beam(Vector3(x * 1.10, 1.02, -0.18), Vector3(x * 0.98, 1.70, -0.14), 0.07, Color.WHITE, false)
		bits.box(Vector3(x * 1.03, 1.36, -0.22), Vector3(0.03, 0.62, 1.30), GLASS, Basis(Vector3.BACK, signf(x) * 0.13))
		bits.box(Vector3(x * 1.21, 0.95, -0.05), Vector3(0.03, 0.05, 0.16), DARK, Basis.IDENTITY, false)
		bits.box(Vector3(x * 1.38, 1.14, -0.88), Vector3(0.20, 0.16, 0.07), DARK, Basis.IDENTITY, false)
		bits.box(Vector3(x * 1.205, 0.76, -0.17), Vector3(0.012, 0.48, 0.02), DARK, Basis.IDENTITY, false)
		bits.box(Vector3(x * 0.86, 0.84, -2.36), Vector3(0.30, 0.18, 0.05), LAMP, Basis.IDENTITY, false)
		bits.box(Vector3(x * 1.05, 0.86, 2.40), Vector3(0.12, 0.24, 0.05), TAIL, Basis.IDENTITY, false)
	bits.box(Vector3(0, 1.37, -0.83), Vector3(1.42, 0.78, 0.03), GLASS, Basis(Vector3.RIGHT, 0.56))
	bits.box(Vector3(0, 1.36, 0.49), Vector3(1.38, 0.58, 0.03), GLASS, Basis(Vector3.RIGHT, -0.12))
	for k in 5:
		bits.box(Vector3(0, 0.70 + k * 0.06, -2.36), Vector3(0.92, 0.025, 0.04), DARK, Basis.IDENTITY, false)
	bits.box(Vector3(0, 0.52, -2.50), Vector3(1.75, 0.16, 0.14), STEEL)
	for x: float in [-0.45, 0.45]:
		bits.beam(Vector3(x, 0.5, -2.58), Vector3(x, 1.0, -2.52), 0.05, STEEL, false)
	bits.beam(Vector3(-0.45, 1.0, -2.52), Vector3(0.45, 1.0, -2.52), 0.05, STEEL, false)
	bits.box(Vector3(0, 0.55, 2.46), Vector3(1.7, 0.14, 0.12), STEEL)
	# Load bed.
	body.box(Vector3(0, 0.74, 1.50), Vector3(1.70, 0.10, 1.80))
	for x: float in [-0.86, 0.86]:
		body.box(Vector3(x, 0.98, 1.50), Vector3(0.08, 0.44, 1.80))
	body.box(Vector3(0, 0.98, 2.38), Vector3(1.70, 0.42, 0.07))
	bits.box(Vector3(-0.55, 0.95, 0.85), Vector3(0.42, 0.32, 0.30), CANVAS * rng.randf_range(0.8, 1.2), Basis.IDENTITY, false)
	bits.box(Vector3(0.58, 0.92, 2.0), Vector3(0.36, 0.28, 0.5), Color(0.17, 0.19, 0.12), Basis.IDENTITY, false)
	for x: float in [-0.70, 0.70]:
		bits.beam(Vector3(x, 0.8, 0.66), Vector3(x, 1.86, 0.66), 0.06, DARK, false)
	bits.beam(Vector3(-0.70, 1.86, 0.66), Vector3(0.70, 1.86, 0.66), 0.06, DARK, false)
	bits.tube(Transform3D(Basis.IDENTITY, Vector3(0, 0.78, 1.45)), 0.95, 0.12, 0.06, 0.0, 10, 1, 2.0, STEEL, {}, true, false)
	body.commit(node, _sand)
	bits.commit(node, _plain)

	var turret := _joint(node, Vector3(0, 1.75, 1.45))
	var gun := _joint(turret, Vector3(0, 0.12, 0))
	_machine_gun(gun, 0.0, 1.25)
	var plate := MeshKit.new()
	for x: float in [-0.34, 0.34]:
		plate.box(Vector3(x, 0.08, -0.42), Vector3(0.44, 0.62, 0.04), Color.WHITE, Basis(Vector3.UP, x * 0.7), false)
	plate.commit(gun, _sand)
	var data := _data(60, Vector3(1.05, 1.05, 2.5))
	data.merge({"turret": turret, "gun": gun, "muzzles": [Vector3(0, 0, -1.75)], "weapon": "gun", "speed": 72.0, "rounds": 6, "gap": 0.11, "reload": 1.7, "spread": 0.028, "damage": 12.0, "max_pitch": 1.25, "pitch": 1.25}, true)
	return data


static func _machine_gun(parent: Node3D, x: float, length: float) -> void:
	var kit := MeshKit.new()
	kit.box(Vector3(x, 0, 0.05), Vector3(0.16, 0.20, 0.85), DARK, Basis.IDENTITY, false)
	kit.box(Vector3(x + 0.18, -0.06, 0.0), Vector3(0.20, 0.24, 0.32), Color(0.17, 0.19, 0.12), Basis.IDENTITY, false)
	_barrel(kit, Vector3(x, 0.02, -0.35), length, 0.032, STEEL)
	_barrel(kit, Vector3(x, 0.02, -0.38), length * 0.5, 0.055, DARK)
	_barrel(kit, Vector3(x, 0.02, -0.35 - length), 0.14, 0.05, DARK)
	for s: float in [-0.07, 0.07]:
		kit.box(Vector3(x + s, 0.02, 0.55), Vector3(0.03, 0.18, 0.05), DARK, Basis.IDENTITY, false)
	kit.commit(parent, _plain)


## Six-wheeled truck with twin anti-aircraft guns.
static func _truck(node: Node3D, rng: RandomNumberGenerator) -> Dictionary:
	var body := MeshKit.new()
	var bits := MeshKit.new()
	for z: float in [-2.15, 1.05, 2.15]:
		for x: float in [-1.02, 1.02]:
			_wheel(bits, Vector3(x, 0.52, z), 0.52, 0.36, Color(0.20, 0.21, 0.14))
			body.box(Vector3(x, 1.14, z), Vector3(0.44, 0.06, 1.16), Color.WHITE, Basis.IDENTITY, false)
	for x: float in [-0.45, 0.45]:
		bits.box(Vector3(x, 0.80, 0.1), Vector3(0.14, 0.22, 6.2), DARK)
	bits.box(Vector3(0, 0.52, 1.6), Vector3(0.36, 0.30, 0.36), DARK, Basis.IDENTITY, false)
	# Cab.
	body.box(Vector3(0, 1.32, -2.35), Vector3(2.16, 0.80, 1.55))
	body.box(Vector3(0, 2.48, -2.12), Vector3(1.98, 0.09, 1.30))
	body.box(Vector3(0, 2.02, -1.55), Vector3(1.98, 0.90, 0.08))
	for x: float in [-1.0, 1.0]:
		body.beam(Vector3(x, 1.70, -3.02), Vector3(x * 0.95, 2.46, -2.68), 0.10, Color.WHITE, false)
		body.beam(Vector3(x, 1.70, -1.62), Vector3(x * 0.96, 2.46, -1.60), 0.10, Color.WHITE, false)
		bits.box(Vector3(x * 0.98, 2.08, -2.22), Vector3(0.03, 0.70, 1.12), GLASS)
		bits.box(Vector3(x * 1.09, 1.34, -2.30), Vector3(0.012, 0.74, 0.02), DARK, Basis.IDENTITY, false)
		bits.box(Vector3(x * 1.09, 1.52, -1.92), Vector3(0.03, 0.05, 0.18), DARK, Basis.IDENTITY, false)
		bits.beam(Vector3(x, 2.1, -2.95), Vector3(x * 1.26, 2.15, -3.0), 0.03, DARK, false)
		bits.box(Vector3(x * 1.28, 2.05, -3.0), Vector3(0.06, 0.40, 0.20), DARK, Basis.IDENTITY, false)
		bits.box(Vector3(x * 0.78, 1.18, -3.15), Vector3(0.28, 0.22, 0.05), LAMP, Basis.IDENTITY, false)
		bits.box(Vector3(x * 0.95, 0.98, 3.22), Vector3(0.22, 0.14, 0.04), TAIL, Basis.IDENTITY, false)
		bits.tube(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(x * 0.92, 0.82, -1.05)), 1.1, 0.27, 0.27, 0.0, 14, 1, 2.0, Color(0.17, 0.18, 0.12), {}, true, false)
	bits.box(Vector3(0, 2.08, -2.86), Vector3(1.86, 0.80, 0.03), GLASS, Basis(Vector3.RIGHT, 0.42))
	for k in 6:
		bits.box(Vector3(0, 1.08 + k * 0.09, -3.14), Vector3(1.05, 0.035, 0.05), DARK, Basis.IDENTITY, false)
	bits.box(Vector3(0, 0.78, -3.22), Vector3(2.2, 0.24, 0.16), STEEL)
	bits.tube(Transform3D(Basis.IDENTITY, Vector3(1.06, 1.1, -1.42)), 1.75, 0.07, 0.07, 0.0, 10, 1, 2.0, STEEL, {}, true, false)
	# Flat bed with boards and hoops.
	body.box(Vector3(0, 1.22, 0.95), Vector3(2.3, 0.12, 4.5))
	for x: float in [-1.13, 1.13]:
		for k in 3:
			body.box(Vector3(x, 1.40 + k * 0.19, 0.95), Vector3(0.05, 0.15, 4.4), Color(1.0, 1.0, 1.0) * rng.randf_range(0.85, 1.05), Basis.IDENTITY, k == 1)
		for k in 5:
			bits.box(Vector3(x * 1.02, 1.55, -1.15 + k * 1.05), Vector3(0.06, 0.66, 0.08), DARK, Basis.IDENTITY, false)
	bits.box(Vector3(-0.7, 1.50, -0.85), Vector3(0.7, 0.44, 0.5), CANVAS, Basis.IDENTITY, false)
	bits.box(Vector3(0.55, 1.46, -0.90), Vector3(0.9, 0.36, 0.4), Color(0.17, 0.19, 0.12), Basis.IDENTITY, false)
	body.tube(Transform3D(Basis.IDENTITY, Vector3(0, 1.28, 1.35)), 0.42, 0.80, 0.55, 0.0, 16, 1, 2.0, Color(0.9, 0.9, 0.9), {}, true)
	body.commit(node, _camo)
	bits.commit(node, _plain)

	var turret := _joint(node, Vector3(0, 1.72, 1.35))
	var mount := MeshKit.new()
	mount.box(Vector3(0, 0.08, 0.1), Vector3(1.1, 0.14, 1.1))
	for x: float in [-0.42, 0.42]:
		mount.box(Vector3(x, 0.40, 0.05), Vector3(0.08, 0.62, 0.50), Color.WHITE, Basis.IDENTITY, false)
	mount.box(Vector3(0, 0.35, 0.72), Vector3(0.5, 0.10, 0.42), Color(0.7, 0.7, 0.7), Basis.IDENTITY, false)
	mount.commit(turret, _camo)
	var gun := _joint(turret, Vector3(0, 0.58, 0))
	for x: float in [-0.24, 0.24]:
		_machine_gun(gun, x, 1.9)
	var shield := MeshKit.new()
	for x: float in [-0.52, 0.52]:
		shield.box(Vector3(x, 0.12, -0.34), Vector3(0.50, 0.80, 0.05), Color.WHITE, Basis(Vector3.UP, x * 0.55), false)
	shield.commit(gun, _camo)
	var data := _data(80, Vector3(1.25, 1.3, 3.25))
	data.merge({"turret": turret, "gun": gun, "muzzles": [Vector3(-0.24, 0.02, -2.45), Vector3(0.24, 0.02, -2.45)], "weapon": "gun", "speed": 80.0, "rounds": 10, "gap": 0.08, "reload": 2.1, "spread": 0.031, "damage": 12.0, "max_pitch": 1.4, "pitch": 1.0}, true)
	return data


## Tracked missile launcher with a spinning search radar.
static func _sam(node: Node3D, _rng: RandomNumberGenerator) -> Dictionary:
	var body := MeshKit.new()
	var bits := MeshKit.new()
	for s: float in [-1.0, 1.0]:
		for z: float in [-2.0, -1.2, -0.4, 0.4, 1.2, 2.0]:
			_wheel(bits, Vector3(s * 1.2, 0.40, z), 0.34, 0.34, Color(0.17, 0.18, 0.12))
		for k in 30:
			bits.box(Vector3(s * 1.2, 0.04, -2.35 + k * 0.162), Vector3(0.44, 0.07, 0.12), DARK, Basis.IDENTITY, false)
			bits.box(Vector3(s * 1.2, 0.84, -2.35 + k * 0.162), Vector3(0.44, 0.07, 0.12), DARK, Basis.IDENTITY, false)
		for e: float in [-1.0, 1.0]:
			bits.box(Vector3(s * 1.2, 0.44, e * 2.52), Vector3(0.44, 0.82, 0.08), DARK, Basis.IDENTITY, false)
		bits.box(Vector3(s * 0.9, 1.30, -2.72), Vector3(0.24, 0.16, 0.06), LAMP, Basis.IDENTITY, false)
	body.box(Vector3(0, 0.72, 0), Vector3(1.95, 0.74, 5.2))
	body.box(Vector3(0, 1.18, 0.1), Vector3(2.75, 0.50, 5.0))
	body.box(Vector3(0, 1.72, -1.75), Vector3(2.35, 0.62, 1.25))
	body.box(Vector3(0, 1.58, -2.50), Vector3(2.35, 0.08, 0.72), Color.WHITE, Basis(Vector3.RIGHT, -0.85))
	for x: float in [-0.55, 0.55]:
		bits.box(Vector3(x, 1.72, -2.44), Vector3(0.70, 0.30, 0.04), GLASS, Basis(Vector3.RIGHT, 0.72), false)
	for k in 5:
		bits.box(Vector3(1.0, 1.44, 0.2 + k * 0.2), Vector3(0.5, 0.03, 0.09), DARK, Basis.IDENTITY, false)
	# Radar mast.
	body.tube(Transform3D(Basis.IDENTITY, Vector3(-0.75, 2.0, -1.6)), 0.95, 0.12, 0.09, 0.0, 12, 1, 2.0, Color.WHITE, {}, true, false)
	body.commit(node, _camo)
	bits.commit(node, _plain)
	var spinner := _joint(node, Vector3(-0.75, 3.05, -1.6))
	var dish := MeshKit.new()
	for k in 7:
		var x := (k - 3) * 0.24
		dish.box(Vector3(x, 0.22, -0.20 + x * x * -0.22 + 0.12), Vector3(0.25, 0.62, 0.04), Color(0.27, 0.28, 0.22), Basis(Vector3.UP, x * 0.42), false)
	dish.box(Vector3(0, 0.0, 0.08), Vector3(0.22, 0.22, 0.36), DARK, Basis.IDENTITY, false)
	dish.beam(Vector3(0, -0.02, 0), Vector3(0, 0.18, -0.62), 0.04, DARK, false)
	dish.commit(spinner, _plain)

	var turret := _joint(node, Vector3(0, 1.45, 0.85))
	var base := MeshKit.new()
	base.tube(Transform3D(Basis.IDENTITY, Vector3.ZERO), 0.26, 0.95, 0.85, 0.0, 18, 1, 2.0, Color.WHITE, {}, true)
	for x: float in [-0.40, 0.40]:
		base.box(Vector3(x, 0.60, 0.1), Vector3(0.12, 0.80, 0.70), Color(0.95, 0.95, 0.95))
	base.commit(turret, _camo)
	var gun := _joint(turret, Vector3(0, 0.85, 0.1))
	var tubes := MeshKit.new()
	var missiles := MeshKit.new()
	var muzzles := []
	for x: float in [-0.80, 0.80]:
		for y: float in [-0.18, 0.28]:
			tubes.box(Vector3(x, y, 0), Vector3(0.44, 0.42, 2.6), Color(0.95, 0.95, 0.95), Basis.IDENTITY, false)
			missiles.box(Vector3(x, y, -1.31), Vector3(0.36, 0.34, 0.02), DARK, Basis.IDENTITY, false)
			missiles.tube(Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(x, y, -1.2)), 0.30, 0.11, 0.01, 0.0, 12, 1, 2.0, Color(0.72, 0.72, 0.68), {}, false, false)
			for z: float in [-0.9, 0.0, 0.9]:
				missiles.box(Vector3(x, y, z), Vector3(0.47, 0.45, 0.06), STEEL, Basis.IDENTITY, false)
			muzzles.append(Vector3(x, y, -1.9))
	tubes.box(Vector3(0, 0.05, 0.1), Vector3(1.2, 0.16, 0.4), Color.WHITE, Basis.IDENTITY, false)
	tubes.commit(gun, _camo)
	missiles.commit(gun, _plain)
	gun.rotation.x = 0.35
	var data := _data(120, Vector3(1.45, 1.35, 2.7))
	data.merge({"turret": turret, "gun": gun, "spinner": spinner, "muzzles": muzzles, "weapon": "missile", "speed": 25.0, "rounds": 1, "gap": 0.1, "reload": 7.5, "spread": 0.0, "damage": 55.0, "max_pitch": 1.3, "pitch": 0.5}, true)
	return data


static func build_missile(node: Node3D) -> void:
	_materials()
	var kit := MeshKit.new()
	_barrel(kit, Vector3(0, 0, 0.7), 1.3, 0.085, Color(0.74, 0.74, 0.70))
	kit.tube(Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0, -0.6)), 0.32, 0.075, 0.005, 0.0, 12, 1, 2.0, Color(0.55, 0.08, 0.06), {}, false, false)
	for k in 4:
		var turn := Basis(Vector3.BACK, PI * 0.25 + PI * 0.5 * k)
		kit.box(turn * Vector3(0, 0.18, 0.55), Vector3(0.02, 0.24, 0.28), STEEL, turn, false)
		kit.box(turn * Vector3(0, 0.13, -0.25), Vector3(0.02, 0.14, 0.16), STEEL, turn, false)
	kit.commit(node, _plain)


## Two tanks in a bund, with pipework and warning stripes.
static func _fuel(node: Node3D) -> Dictionary:
	var body := MeshKit.new()
	var bits := MeshKit.new()
	body.box(Vector3(0, 0.08, 0), Vector3(4.3, 0.16, 5.4), Color(0.8, 0.8, 0.8))
	for x: float in [-2.1, 2.1]:
		body.box(Vector3(x, 0.28, 0), Vector3(0.14, 0.40, 5.4), Color(0.85, 0.85, 0.85))
	for z: float in [-2.65, 2.65]:
		body.box(Vector3(0, 0.28, z), Vector3(4.3, 0.40, 0.14), Color(0.85, 0.85, 0.85))
	var flat := Basis(Vector3.RIGHT, PI * 0.5)
	for x: float in [-0.98, 0.98]:
		body.tube(Transform3D(flat, Vector3(x, 1.30, -1.95)), 3.9, 0.82, 0.82, 0.0, 28, 2, 2.0, Color(1.25, 1.23, 1.18), {}, true)
		for e: float in [-1.0, 1.0]:
			body.tube(Transform3D(Basis(Vector3.RIGHT, PI * 0.5 * e), Vector3(x, 1.30, 1.95 * e)), 0.22, 0.82, 0.45, 0.0, 28, 1, 2.0, Color(1.2, 1.18, 1.12), {}, true, false)
		for z: float in [-1.45, 0.0, 1.45]:
			bits.tube(Transform3D(flat, Vector3(x, 1.30, z - 0.06)), 0.12, 0.845, 0.845, 0.0, 28, 1, 2.0, STEEL, {}, true, false)
		# Red band marks fuel.
		bits.tube(Transform3D(flat, Vector3(x, 1.30, -0.95)), 0.42, 0.832, 0.832, 0.0, 28, 1, 2.0, Color(0.50, 0.06, 0.05), {}, true, false)
		for z: float in [-1.3, 1.3]:
			body.box(Vector3(x, 0.42, z), Vector3(1.30, 0.55, 0.28), Color(0.7, 0.7, 0.7))
		bits.tube(Transform3D(Basis.IDENTITY, Vector3(x, 2.08, 0.5)), 0.20, 0.24, 0.24, 0.0, 14, 1, 2.0, STEEL, {}, true, false)
		bits.beam(Vector3(x, 2.2, 0.5), Vector3(x, 2.45, 0.5), 0.05, DARK, false)
		bits.beam(Vector3(x, 0.55, 2.2), Vector3(x, 1.0, 2.2), 0.10, Color(0.50, 0.06, 0.05), false)
	bits.beam(Vector3(-0.98, 0.55, 2.3), Vector3(0.98, 0.55, 2.3), 0.10, Color(0.50, 0.06, 0.05), false)
	bits.tube(Transform3D(flat, Vector3(0, 0.75, 2.30)), 0.04, 0.17, 0.17, 0.03, 14, 1, 2.0, Color(0.50, 0.06, 0.05), {}, false, false)
	for x: float in [-0.22, 0.22]:
		bits.beam(Vector3(x, 0.2, -2.35), Vector3(x, 2.3, -2.25), 0.04, STEEL, false)
	for k in 7:
		bits.beam(Vector3(-0.22, 0.45 + k * 0.28, -2.34), Vector3(0.22, 0.45 + k * 0.28, -2.34), 0.03, STEEL, false)
	for spot: Vector3 in [Vector3(1.65, 0.16, 2.2), Vector3(1.25, 0.16, 2.3), Vector3(-1.7, 0.16, -2.2)]:
		bits.tube(Transform3D(Basis.IDENTITY, spot), 0.85, 0.28, 0.28, 0.0, 16, 1, 2.0, Color(0.13, 0.18, 0.24), {}, true, false)
		for y: float in [0.02, 0.41, 0.80]:
			bits.tube(Transform3D(Basis.IDENTITY, spot + Vector3.UP * y), 0.04, 0.295, 0.295, 0.0, 16, 1, 2.0, STEEL, {}, true, false)
	body.commit(node, _grey)
	bits.commit(node, _plain)
	return _data(50, Vector3(2.1, 1.1, 2.7))
