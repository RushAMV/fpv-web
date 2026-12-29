class_name FpvFactory
extends FpvWorld

## Abandoned factory ("bando"): gutted concrete halls, hollow brick chimneys you can
## dive, silos on stilts, pipes, a rusty gas tank, overgrown yards and mirror-still
## water. Generated in code from the textures in assets/tex; same layout every time.

const WATER := -0.07
const POND := Vector2(6.0, 24.0)
const POND_SIZE := Vector2(15.0, 10.0)
const MIRROR_LAYER := 2  # layer 2 is hidden from the water's mirror camera
const BAY := 6.0
const GRASS_CELL := 12.0

# Buildings: x, z, bays along x, bays along z, floors.
const HALL_A := [-44.0, -40.0, 3, 12, 5]
const HALL_B := [26.0, -10.0, 3, 7, 4]
const RUIN_C := [-4.0, -88.0, 3, 3, 3]
const SHED_D := [-34.0, 62.0, 9, 2, 2]

# Ruined housing around the factory; see blocks.gd. Bites are collapsed parts, in the
# block's own coordinates (x along it, y up, z across), with a radius.
const HOUSING: Array[Dictionary] = [
	{"at": Vector2(-66.5, -30.0), "turned": true, "bays": 8, "floors": 3, "stilts": true, "bites": [Vector4(36.0, 10.0, 0.0, 6.5)]},
	{"at": Vector2(-98.0, 14.0), "bays": 8, "floors": 3, "bites": [Vector4(0.0, 9.0, 12.5, 6.0)]},
	{"at": Vector2(-98.0, -52.0), "bays": 8, "floors": 4, "bites": [Vector4(36.0, 13.0, 12.5, 7.0)]},
	{"at": Vector2(-101.0, -31.0), "turned": true, "bays": 8, "floors": 2, "bites": [Vector4(16.0, 6.0, 0.0, 5.0)]},
	{"at": Vector2(56.0, -4.0), "turned": true, "bays": 8, "floors": 5, "stilts": true, "bites": [Vector4(0.0, 16.0, 12.5, 7.5)]},
	{"at": Vector2(52.0, 40.0), "bays": 8, "floors": 3, "bites": [Vector4(36.0, 9.0, 0.0, 7.0)]},
	{"at": Vector2(80.0, -14.0), "turned": true, "bays": 9, "floors": 3, "bites": [Vector4(20.0, 10.0, 12.5, 6.0)]},
	{"at": Vector2(50.0, -78.0), "bays": 8, "floors": 3, "stilts": true, "bites": [Vector4(0.0, 10.0, 12.5, 6.5)]},
	{"at": Vector2(-68.0, -76.0), "bays": 8, "floors": 4, "bites": [Vector4(18.0, 14.0, 12.5, 6.0)]},
]
# The renderer adds a shadowed sun after tone mapping, which looks much brighter.
const SUN_SHADOWED := 0.70
const SUN_PLAIN := 1.25
const LIGHT_HEIGHT := 32  # metres covered by the baked light, one slice each

# Terrain: a detailed patch (x/z) inside a coarse one, whose sizes must be whole cells.
var map_rect := Rect2(-104.0, -104.0, 208.0, 208.0)
var map_cell: float = 1.0
var far_rect := Rect2(-288.0, -304.0, 576.0, 592.0)
var far_cell: float = 8.0
var water_rect := Rect2(-65.0, -89.0, 130.0, 150.0)
var depth_size := Vector2i(312, 312)
var town: bool = true  # housing, baked light and the bodycam look
var exposure: float = 1.14

var _rng := RandomNumberGenerator.new()
var _noise := FastNoiseLite.new()
var _noise_tex: Texture2D
var _environment: Environment
var _mirror: SubViewport
var _mirror_camera: Camera3D
var _water_mat: ShaderMaterial
var _grass: Array[MultiMeshInstance3D] = []
var _concrete: MeshKit
var _brick: MeshKit
var _rust: MeshKit
var _round_concrete: MeshKit
var _round_brick: MeshKit
var _round_rust: MeshKit
var _glass: MeshKit
var _light: Image  # baked sky light (R) and bounced sunlight (G), slices in a grid
var _light_tex: ImageTexture3D
var _eye: float = 1.0
var _paved_at := Vector2.INF
var _paved_last: float = 0.0
var _lit: Array[ShaderMaterial] = []
var _footprints: Array[Rect2] = []
var _solids: Array[Rect2] = []  # footprints where nothing may grow


func _init() -> void:
	spawn_position = Vector3(5.0, 0.35, 47.0)
	spawn_yaw = 0.05
	center = Vector2(0.0, -10.0)
	flight_radius = 165.0
	water_level = WATER
	_rng.seed = 2026
	_noise.seed = 5
	_noise.frequency = 1.0
	_noise.fractal_octaves = 3
	for spec in HOUSING:
		_footprints.append(FpvBlocks.footprint(spec))


func set_low_quality(enabled: bool) -> void:
	super(enabled)
	if town and _sun != null:
		_sun.light_energy = SUN_PLAIN if enabled else SUN_SHADOWED
	for g in _grass:
		g.visible = not enabled
	if _mirror != null:
		_mirror.render_target_update_mode = SubViewport.UPDATE_DISABLED if enabled else SubViewport.UPDATE_ALWAYS
		_water_mat.set_shader_parameter("use_mirror", not enabled)


func set_goggles(on: bool) -> void:
	super(on)
	if _mirror != null and not low_quality:  # cold water mirrors nothing
		_mirror.render_target_update_mode = SubViewport.UPDATE_DISABLED if on else SubViewport.UPDATE_ALWAYS


func _dim(env: Environment) -> void:
	super(env)
	if _mirror_camera != null:
		super(_mirror_camera.environment)
	for mat in _lit:
		mat.set_shader_parameter("bounce", 0.12 if night else 1.0)


func ground_height(x: float, z: float) -> float:
	var d := Vector2(x - center.x, z - center.y).length()
	var n := _noise.get_noise_2d(x * 0.045, z * 0.045)
	var hills := smoothstep(128.0 if town else 95.0, 215.0 if town else 190.0, d) * (20.0 + 16.0 * _noise.get_noise_2d(x * 0.009 + 40.0, z * 0.009))
	var h := (0.16 + 0.14 * n) * (1.0 - _paved(x, z)) + hills
	if _inside_building(x, z, 1.0):
		return 0.0
	# Shallow puddles in the paved yard, all fed by the same flat sheet of water.
	if d < 90.0:
		var puddle := smoothstep(0.20, 0.36, _noise.get_noise_2d(x * 0.11 + 9.0, z * 0.11))
		h -= 0.22 * puddle * _paved(x, z)
	var e := Vector2((x - POND.x) / POND_SIZE.x, (z - POND.y) / POND_SIZE.y).length() + n * 0.18
	var pond := smoothstep(1.12, 0.6, e)
	return lerpf(h, -1.7, pond) if pond > 0.0 else h


## 1 on the old concrete yard, 0 on grass. Asked several times in a row for each point.
func _paved(x: float, z: float) -> float:
	if x != _paved_at.x or z != _paved_at.y:
		_paved_at = Vector2(x, z)
		_paved_last = _find_paved(x, z)
	return _paved_last


func _find_paved(x: float, z: float) -> float:
	var n := _noise.get_noise_2d(x * 0.05 + 70.0, z * 0.05) * 9.0
	var road := smoothstep(9.0, 6.0, absf(x + 12.0 + n * 0.4) + maxf(absf(z + 2.0) - 58.0, 0.0))
	var pad := smoothstep(9.0, 7.0, Vector2(x - spawn_position.x, z - 49.0).length() + n * 0.15)
	var yard := smoothstep(12.0, 9.0, Vector2((x - 18.0) * 0.7, z + 26.0).length() + n)
	var courts := 0.0
	if town and _by_housing(x, z):
		for r in _footprints:
			var near := Vector2(maxf(r.position.x - x, x - r.end.x), maxf(r.position.y - z, z - r.end.y)).max(Vector2.ZERO).length()
			courts = maxf(courts, smoothstep(8.5, 4.0, near + n * 0.35))
	return maxf(maxf(road, courts), maxf(pad, yard))


func _by_housing(x: float, z: float) -> bool:
	return (absf(x) > 38.0 or z < -48.0) and map_rect.has_point(Vector2(x, z))


func _halls() -> Array:
	return [HALL_A, HALL_B, RUIN_C, SHED_D]


## Vertex colour of the ground: concrete, dirt, unused, light.
func _ground_color(x: float, z: float, h: float, detailed: bool) -> Color:
	var indoors := _inside_building(x, z, 0.0)
	var dirt := clampf(0.42 + _noise.get_noise_2d(x * 0.08 - 30.0, z * 0.08) * 0.9, 0.0, 1.0) if detailed else 0.0
	if h < 0.0 or _inside_building(x, z, 2.5):
		dirt = 1.0
	return Color(0.75 if indoors else _paved(x, z), dirt, 0.0, 0.35 if indoors else 1.0)


func _inside_building(x: float, z: float, margin: float) -> bool:
	for b: Array in _halls():
		if x > b[0] - margin and x < b[0] + b[2] * BAY + margin and z > b[1] - margin and z < b[1] + b[3] * BAY + margin:
			return true
	for r in _footprints:
		if x > r.position.x - margin and x < r.end.x + margin and z > r.position.y - margin and z < r.end.y + margin:
			return true
	return false


## Baked light at a point: x = sky, y = bounced sun.
func light_at(p: Vector3) -> Vector2:
	if _light == null:
		return Vector2(1.0, 0.0)
	var x := clampi(int(p.x - map_rect.position.x), 0, 207)
	var z := clampi(int(p.z - map_rect.position.y), 0, 207)
	var y := clampi(int(p.y), 0, LIGHT_HEIGHT - 1)
	var c := _light.get_pixel(x + (y % 8) * 208, z + (y / 8) * 208)
	return Vector2(c.r, c.g)


## The camera opens up in dark rooms, so the windows burn out as on real footage.
func _adapt(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if not town or cam == null or goggles:
		return
	var l := light_at(cam.global_position - cam.global_basis.z * 1.5)
	var want := clampf(1.0 / (0.52 + 0.55 * l.x + 0.25 * l.y), 0.92, 1.95)
	_eye = lerpf(_eye, want, 1.0 - exp(-delta * (5.0 if want < _eye else 2.4)))
	_environment.tonemap_exposure = exposure * _eye


func _process(delta: float) -> void:
	_adapt(delta)
	if low_quality or goggles or _mirror == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	# Mirror the camera below the water. Flipping its x axis keeps the basis right-handed;
	# the water shader flips the picture back.
	var view := get_viewport().get_visible_rect().size
	var size := Vector2i(int(960.0 * view.x / maxf(view.y, 1.0) * 0.75), 720)
	if _mirror.size != size:
		_mirror.size = size
	var xf := cam.global_transform
	var flip := func(v: Vector3) -> Vector3: return Vector3(v.x, -v.y, v.z)
	var origin := Vector3(xf.origin.x, 2.0 * WATER - xf.origin.y, xf.origin.z)
	_mirror_camera.global_transform = Transform3D(Basis(-flip.call(xf.basis.x), flip.call(xf.basis.y), flip.call(xf.basis.z)), origin)
	_mirror_camera.fov = cam.fov


# --- Building the map ---------------------------------------------------------

func _build_environment() -> void:
	_noise_tex = load("res://assets/tex/noise.png")
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/cloud_sky.gdshader")
	sky_mat.set_shader_parameter("noise_tex", _noise_tex)
	if town:  # thin overcast, nearly burnt out
		sky_mat.set_shader_parameter("zenith", Color(0.70, 0.76, 0.83))
		sky_mat.set_shader_parameter("horizon", Color(0.95, 0.95, 0.94))
		_load_light()
		grade = 1.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128

	_environment = Environment.new()
	_environment.background_mode = Environment.BG_SKY
	_environment.sky = sky
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_environment.ambient_light_energy = 0.85
	_environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_environment.tonemap_exposure = exposure
	_environment.tonemap_white = 2.2
	_environment.fog_enabled = true
	_environment.fog_light_color = Color(0.72, 0.77, 0.82)
	_environment.fog_density = 0.0022
	_environment.fog_sky_affect = 0.0
	var env_node := WorldEnvironment.new()
	env_node.environment = _environment
	add_child(env_node)

	_sun = DirectionalLight3D.new()
	_sun.rotation_degrees = Vector3(-44.0, 38.0, 0.0)
	_sun.light_color = Color(1.0, 0.95, 0.86)
	_sun.light_energy = 1.55
	if town:
		_environment.fog_light_color = Color(0.84, 0.85, 0.85)
		_environment.fog_density = 0.0016
		_environment.ambient_light_energy = 0.88
		_sun.light_energy = SUN_PLAIN if low_quality else SUN_SHADOWED
	_sun.shadow_enabled = not low_quality
	_sun.shadow_bias = 0.06
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_sun.directional_shadow_max_distance = 130.0
	_sun.directional_shadow_blend_splits = true
	add_child(_sun)


func _build_ground() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/terrain.gdshader")
	for pair: Array in [["grass_tex", "grass_ground.jpg"], ["dirt_tex", "dirt.jpg"], ["concrete_tex", "concrete.jpg"], ["concrete_n", "concrete_n.jpg"], ["dirt_n", "dirt_n.jpg"], ["noise_tex", "noise.png"]]:
		mat.set_shader_parameter(pair[0], load("res://assets/tex/" + pair[1]))
	mat.set_shader_parameter("water_level", WATER)
	_use_light(mat)
	_terrain_patch(map_rect, map_cell, Rect2(), mat)
	_terrain_patch(far_rect, far_cell, map_rect, mat)
	_build_water()


func _terrain_patch(rect: Rect2, cell: float, hole: Rect2, mat: Material) -> void:
	var nx := int(rect.size.x / cell)
	var nz := int(rect.size.y / cell)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for j in nz + 1:
		for i in nx + 1:
			var x := rect.position.x + i * cell
			var z := rect.position.y + j * cell
			var h := ground_height(x, z)
			verts.append(Vector3(x, h, z))
			colors.append(_ground_color(x, z, h, hole == Rect2()))
	for j in nz + 1:
		for i in nx + 1:
			var row := j * (nx + 1)
			var dx := verts[row + mini(i + 1, nx)].y - verts[row + maxi(i - 1, 0)].y
			var dz := verts[mini(j + 1, nz) * (nx + 1) + i].y - verts[maxi(j - 1, 0) * (nx + 1) + i].y
			normals.append(Vector3(-dx, 2.0 * cell, -dz).normalized())
	for j in nz:
		for i in nx:
			var mid := rect.position + Vector2(i + 0.5, j + 0.5) * cell
			if hole.has_area() and hole.has_point(mid):
				continue
			var a := j * (nx + 1) + i
			indices.append_array([a, a + 1, a + nx + 1, a + 1, a + nx + 2, a + nx + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.layers = MIRROR_LAYER
	add_child(node)


func _build_water() -> void:
	var depth := Image.create(depth_size.x, depth_size.y, false, Image.FORMAT_RF)
	for j in depth_size.y:
		for i in depth_size.x:
			var x := map_rect.position.x + (i + 0.5) * map_rect.size.x / depth_size.x
			var z := map_rect.position.y + (j + 0.5) * map_rect.size.y / depth_size.y
			var dry := town and not water_rect.has_point(Vector2(x, z))
			depth.set_pixel(i, j, Color(-0.1 if dry else WATER - ground_height(x, z), 0, 0))
	_mirror = SubViewport.new()
	_mirror.size = Vector2i(960, 540)
	_mirror.msaa_3d = Viewport.MSAA_DISABLED
	_mirror.positional_shadow_atlas_size = 0
	_mirror.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_mirror)
	_mirror_camera = Camera3D.new()
	_mirror_camera.cull_mask = 1
	_mirror_camera.far = 1200.0
	# The picture is tonemapped once more on the main screen, so keep it linear here.
	var env := _environment.duplicate() as Environment
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.0
	_mirror_camera.environment = env
	_mirror.add_child(_mirror_camera)
	_mirror_camera.make_current()

	_water_mat = ShaderMaterial.new()
	_water_mat.shader = load("res://shaders/water.gdshader")
	_water_mat.set_shader_parameter("mirror_tex", _mirror.get_texture())
	_water_mat.set_shader_parameter("noise_tex", _noise_tex)
	_water_mat.set_shader_parameter("depth_map", ImageTexture.create_from_image(depth))
	_water_mat.set_shader_parameter("map_rect", Vector4(map_rect.position.x, map_rect.position.y, map_rect.size.x, map_rect.size.y))
	var plane := PlaneMesh.new()
	plane.size = water_rect.size
	var water := MeshInstance3D.new()
	water.mesh = plane
	water.material_override = _water_mat
	water.position = Vector3(water_rect.get_center().x, WATER, water_rect.get_center().y)
	water.layers = MIRROR_LAYER
	add_child(water)


func _surface(tex: String, tile: float, params := {}) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/surface.gdshader")
	mat.set_shader_parameter("albedo_tex", load("res://assets/tex/%s.jpg" % tex))
	mat.set_shader_parameter("normal_tex", load("res://assets/tex/%s_n.jpg" % tex))
	mat.set_shader_parameter("noise_tex", _noise_tex)
	mat.set_shader_parameter("tile", tile)
	for key: String in params:
		mat.set_shader_parameter(key, params[key])
	_use_light(mat)
	return mat


## Reads the light baked by tools/bake_light.py.
func _load_light() -> void:
	if not ResourceLoader.exists("res://assets/tex/light.png"):
		return
	_light = (load("res://assets/tex/light.png") as Texture2D).get_image()
	if _light.is_compressed():
		_light.decompress()
	_light.convert(Image.FORMAT_RG8)
	var slices: Array[Image] = []
	for y in LIGHT_HEIGHT:
		slices.append(_light.get_region(Rect2i((y % 8) * 208, (y / 8) * 208, 208, 208)))
	_light_tex = ImageTexture3D.new()
	_light_tex.create(Image.FORMAT_RG8, 208, 208, LIGHT_HEIGHT, false, slices)


func _use_light(mat: ShaderMaterial) -> void:
	if _light_tex != null:
		_lit.append(mat)
		mat.set_shader_parameter("light_vol", _light_tex)
		mat.set_shader_parameter("vol_on", true)
		mat.set_shader_parameter("vol_origin", Vector3(map_rect.position.x, 0.0, map_rect.position.y))
		mat.set_shader_parameter("vol_size", Vector3(208.0, LIGHT_HEIGHT, 208.0))


func _make_kits() -> void:
	_concrete = MeshKit.new()
	_brick = MeshKit.new()
	_rust = MeshKit.new()
	_round_concrete = MeshKit.new()
	_round_brick = MeshKit.new()
	_round_rust = MeshKit.new()
	_glass = MeshKit.new()


func _commit_kits() -> void:
	_concrete.commit(self, _surface("cast", 5.0) if town else _surface("concrete", 4.2))
	_brick.commit(self, _surface("brick", 2.2, {"tint": Color(0.86, 0.80, 0.76)}))
	_rust.commit(self, _surface("rust", 2.4, {"metal": 0.25, "base_roughness": 0.7}))
	_round_concrete.commit(self, _surface("concrete", 4.0, {"use_uv": true, "tint": Color(1.05, 1.0, 0.92)}))
	_round_brick.commit(self, _surface("brick", 2.2, {"use_uv": true, "grime": 0.7, "tint": Color(1.05, 0.98, 0.92)}))
	_round_rust.commit(self, _surface("rust", 2.4, {"use_uv": true, "metal": 0.25, "base_roughness": 0.7}))
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.10, 0.13, 0.14, 0.62)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.metallic = 0.5
	glass.roughness = 0.06
	_glass.commit(self, glass, false)


func _build_course() -> void:
	_make_kits()
	# "side:floor:bay" -> what must be there. Sides: n(-z) s(+z) w(-x) e(+x).
	_hall(HALL_A, {"n:0:1": "open", "e:0:8": "open", "e:0:9": "wall", "e:0:4": "open", "e:1:6": "wall", "s:0:1": "open", "e:2:3": "open", "w:2:3": "open"}, 0.10)
	_hall(HALL_B, {"w:0:2": "wall", "w:1:4": "wall", "w:0:5": "open", "e:0:5": "open", "w:2:1": "open", "e:2:1": "open", "s:0:1": "wall"}, 0.12)
	_hall(RUIN_C, {"s:0:1": "open", "n:0:1": "open"}, 0.45)
	_hall(SHED_D, {"n:0:5": "open"}, 0.25)

	_chimney(Vector3(0.0, 0.0, -31.0), 48.0, 3.7, 2.5)
	_chimney(Vector3(-20.0, 0.0, -80.0), 40.0, 3.0, 2.1)
	_chimney(Vector3(66.0, 0.0, -44.0), 44.0, 3.2, 2.2)
	_silos()
	_gas_tank(Vector3(50.0, 0.0, -32.0))
	_housing(HOUSING)
	_yard_walls()
	_pipes()
	_mast(Vector3(-17.5, 0.0, -20.0), 27.0)
	_small_props()

	_commit_kits()
	_graffiti()
	_race_gates()
	_plants()


func _housing(list: Array[Dictionary]) -> void:
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.16, 0.18, 0.18, 0.55)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.metallic = 0.4
	glass.roughness = 0.12
	var blocks := FpvBlocks.new({
		"plaster": _surface("plaster", 4.6, {"moss": 0.7}),
		"stucco": _surface("stucco", 3.4, {"moss": 0.8}),
		"cast": _surface("cast", 4.4, {"moss": 0.5}),
		"wood": _surface("wood", 1.3, {"moss": 0.2, "tint": Color(0.92, 0.88, 0.80)}),
		"brick": _surface("brick", 2.2, {"tint": Color(0.80, 0.76, 0.72)}),
		"rust": _surface("rust", 2.0, {"tint": Color(0.80, 0.78, 0.76), "base_roughness": 0.75}),
		"glass": glass,
	}, ground_height)
	people = FpvPeople.new()
	for spec in list:
		_solids.append(FpvBlocks.footprint(spec).grow(1.5))
		blocks.build(self, spec)
		people.homes.append(blocks.home)
	add_child(people)


## Precast fence panels, sheet-iron lean-tos and pallets between the blocks.
func _yard_walls() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var iron := MeshKit.new()
	var panels := MeshKit.new()
	var timber := MeshKit.new()
	for line: Array in [[Vector2(-84.0, -8.0), Vector2(-68.0, -8.0)], [Vector2(-60.0, 12.0), Vector2(-60.0, 40.0)], [Vector2(-98.0, 32.0), Vector2(-66.0, 32.0)],
			[Vector2(72.0, 2.0), Vector2(72.0, 34.0)], [Vector2(50.0, -10.0), Vector2(74.0, -10.0)], [Vector2(48.0, -60.0), Vector2(84.0, -60.0)], [Vector2(-66.0, -57.0), Vector2(-48.0, -57.0)]]:
		var a: Vector2 = line[0]
		var b: Vector2 = line[1]
		var dir := (b - a).normalized()
		var yaw := Basis(Vector3.UP, -dir.angle())
		for k in int(a.distance_to(b) / 2.5):
			if rng.randf() < 0.17:
				continue
			var p := a + dir * (k + 0.5) * 2.5
			var lean := yaw * Basis(Vector3.RIGHT, rng.randfn(0.0, 0.05) if rng.randf() < 0.9 else 0.5)
			var v := rng.randf_range(0.8, 1.0)
			panels.box(Vector3(p.x, 1.05, p.y), Vector3(2.4, 2.1, 0.10), Color(v, v, v * 0.96), lean)
			for r in 3:
				panels.box(Vector3(p.x, 0.45 + r * 0.65, p.y), Vector3(2.44, 0.09, 0.16), Color(v, v, v), lean, false)
			panels.box(Vector3(p.x, 1.1, p.y) + yaw * Vector3(1.25, 0.0, 0.0), Vector3(0.18, 2.3, 0.2), Color(v, v, v), yaw)
	# Lean-tos: posts under a sagging corrugated roof.
	for spec: Array in [[Vector3(-70.5, 0.0, -20.0), 9.0, 0.0], [Vector3(-80.0, 0.0, 9.5), 10.0, PI * 0.5], [Vector3(75.0, 0.0, 14.0), 9.0, 0.0], [Vector3(68.0, 0.0, 36.5), 10.0, PI * 0.5], [Vector3(-52.0, 0.0, -58.5), 8.0, PI * 0.5]]:
		var yaw := Basis(Vector3.UP, spec[2])
		var at: Vector3 = spec[0]
		var long: float = spec[1]
		for z: float in [-0.5, 0.0, 0.5]:
			for x: float in [-1.7, 1.7]:
				timber.box(at + yaw * Vector3(x, 1.3, z * long), Vector3(0.14, 2.6, 0.14), Color(0.8, 0.8, 0.8), yaw)
		for k in int(long / 0.95):
			if rng.randf() < 0.12:
				continue
			var tilt := yaw * Basis(Vector3.BACK, 0.14 + rng.randfn(0.0, 0.03))
			var c := at + yaw * Vector3(0.0, 2.7, (k + 0.5) * 0.95 - long * 0.5)
			var tone := rng.randf_range(0.7, 1.15)
			iron.box(c, Vector3(4.2, 0.03, 0.97), Color(tone, tone, tone), tilt)
			for r in 6:
				iron.box(c + tilt * Vector3(0.0, 0.03, -0.42 + r * 0.17), Vector3(4.2, 0.04, 0.06), Color(tone, tone, tone), tilt, false)
	# Pallets, crates and loose timber.
	for i in 70:
		var r: Rect2 = _footprints[i % _footprints.size()].grow(rng.randf_range(2.0, 5.0))
		var p := r.position + Vector2(rng.randf(), 0.0) * r.size if i % 2 == 0 else r.position + Vector2(0.0, rng.randf()) * r.size
		if _inside_building(p.x, p.y, 1.0) or not _off_solid(p):
			continue
		var g := ground_height(p.x, p.y)
		var yaw := Basis(Vector3.UP, rng.randf() * TAU)
		if i % 3 == 0:
			var s := rng.randf_range(0.7, 1.2)
			timber.box(Vector3(p.x, g + s * 0.5, p.y), Vector3(s * 1.3, s, s), Color(0.9, 0.85, 0.8), yaw)
		else:
			for k in 6:
				timber.box(Vector3(p.x, g + 0.05 + 0.04 * k, p.y) + yaw * Vector3(rng.randf_range(-0.6, 0.6) * (1.0 - k * 0.15), 0.0, 0.0), Vector3(0.16, 0.05, rng.randf_range(1.2, 2.8)), Color(0.85, 0.8, 0.75), yaw * Basis(Vector3.UP, rng.randfn(0.0, 0.5)), false)
	panels.commit(self, _surface("stucco", 3.0, {"tint": Color(0.80, 0.84, 0.76)}))
	iron.commit(self, _surface("rust", 2.4, {"tint": Color(0.86, 0.86, 0.86), "metal": 0.2, "base_roughness": 0.6}))
	timber.commit(self, _surface("wood", 1.3))


func _off_solid(p: Vector2) -> bool:
	for r in _solids:
		if r.grow(-1.4).has_point(p):
			return false
	return true


## A gutted concrete-frame hall: columns, floor slabs with holes, window bands.
func _hall(spec: Array, forced: Dictionary, decay: float) -> void:
	var o := Vector3(spec[0], 0.0, spec[1])
	var bx: int = spec[2]
	var bz: int = spec[3]
	var floors: int = spec[4]
	_solids.append(Rect2(o.x - 1.5, o.z - 1.5, bx * BAY + 3.0, bz * BAY + 3.0))
	var y0 := 0.0
	for k in floors:
		var h := 5.4 if k == 0 else 4.2
		var top := y0 + h
		var gone := decay * (0.4 + 1.6 * k / floors)  # the top floors rot first
		for i in bx + 1:
			for j in bz + 1:
				var outer := i == 0 or j == 0 or i == bx or j == bz
				if outer and _rng.randf() < gone * 0.35 and k == floors - 1:
					continue
				var at := o + Vector3(i * BAY, y0 + h * 0.5, j * BAY)
				_concrete.box(at, Vector3(0.55, h, 0.55), _shade(1.0 if outer else 0.45))
		for i in bx:
			for j in bz:
				if _rng.randf() < gone * 1.5:
					if _rng.randf() < 0.6:
						_rebar(o + Vector3((i + 0.5) * BAY, top - 0.15, (j + 0.5) * BAY))
					continue
				var edge := i == 0 or j == 0 or i == bx - 1 or j == bz - 1
				_concrete.box(o + Vector3((i + 0.5) * BAY, top - 0.15, (j + 0.5) * BAY), Vector3(BAY, 0.3, BAY), _shade(0.8 if edge or k == floors - 1 else 0.5))
		for i in range(1, bx):
			_concrete.box(o + Vector3(i * BAY, top - 0.5, bz * BAY * 0.5), Vector3(0.35, 0.5, bz * BAY), _shade(0.4))
		for side: String in ["n", "s", "w", "e"]:
			var along_x := side == "n" or side == "s"
			for b in (bx if along_x else bz):
				var at := o
				if along_x:
					at += Vector3((b + 0.5) * BAY, 0.0, 0.0 if side == "n" else bz * BAY)
				else:
					at += Vector3(0.0 if side == "w" else bx * BAY, 0.0, (b + 0.5) * BAY)
				var kind: String = forced.get("%s:%d:%d" % [side, k, b], "")
				if kind == "":
					var roll := _rng.randf()
					if roll < 0.16 + gone:
						kind = "open"
					elif roll < 0.26 + gone:
						kind = "wall"
					elif roll < 0.50 + gone * 0.5:
						kind = "half"
					else:
						kind = "window"
				if k == floors - 1 and _rng.randf() < decay * 0.9:
					continue
				_bay(at, along_x, y0, h, kind)
		y0 = top
	# Broken parapet along the roof.
	for b in bz:
		for x: float in [0.0, bx * BAY]:
			if _rng.randf() > decay * 2.0 + 0.1:
				_concrete.box(o + Vector3(x, y0 + 0.4, (b + 0.5) * BAY), Vector3(0.25, 0.8, BAY), _shade(1.0))


func _bay(at: Vector3, along_x: bool, y0: float, h: float, kind: String) -> void:
	var put := func(kit: MeshKit, u: float, y: float, su: float, sy: float, depth: float, color: Color, solid: bool) -> void:
		var c := at + (Vector3(u, y0 + y, 0.0) if along_x else Vector3(0.0, y0 + y, u))
		kit.box(c, Vector3(su, sy, depth) if along_x else Vector3(depth, sy, su), color, Basis.IDENTITY, solid)
	# Beam above every bay.
	put.call(_concrete, 0.0, h - 0.4, BAY - 0.5, 0.8, 0.42, _shade(1.0), true)
	if kind == "open":
		return
	if kind == "wall":
		put.call(_brick, 0.0, (h - 0.8) * 0.5, BAY - 0.5, h - 0.8, 0.28, _shade(0.95), true)
		return
	var sill := 1.0
	put.call(_concrete, 0.0, sill * 0.5, BAY - 0.5, sill, 0.30, _shade(1.0), true)
	var width := BAY - 0.55
	var wh := h - 0.8 - sill
	var cols := 6
	var first := -width * 0.5
	if kind == "half":
		cols = 3
		if _rng.randf() < 0.5:
			first = 0.0
	var pane := width / 6.0
	var span := pane * cols
	var mid := first + span * 0.5
	var steel := Color(0.42, 0.36, 0.32, 0.9)
	for c in cols + 1:
		put.call(_rust, first + c * pane, sill + wh * 0.5, 0.07, wh, 0.09, steel, false)
	for r in 5:
		put.call(_rust, mid, sill + wh * r / 4.0, span, 0.07, 0.09, steel, false)
		if r == 4:
			break
		for c in cols:
			if _rng.randf() < 0.38:
				put.call(_glass, first + (c + 0.5) * pane, sill + wh * (r + 0.5) / 4.0, pane - 0.06, wh / 4.0 - 0.06, 0.02, Color.WHITE, false)
	# One invisible-cost collider for the whole grille.
	var c := at + (Vector3(mid, y0 + sill + wh * 0.5, 0.0) if along_x else Vector3(0.0, y0 + sill + wh * 0.5, mid))
	var size := Vector3(span, wh, 0.1) if along_x else Vector3(0.1, wh, span)
	var shape := BoxShape3D.new()
	shape.size = size
	_rust._add_shape(shape, Transform3D(Basis.IDENTITY, c))


func _shade(ao: float) -> Color:
	var v := _rng.randf_range(0.86, 1.08)
	return Color(v, v * 0.99, v * 0.97, ao)


func _rebar(at: Vector3) -> void:
	for i in 5:
		var side := -1.0 if _rng.randf() < 0.5 else 1.0
		var a := at + Vector3(side * BAY * 0.5, 0.0, _rng.randf_range(-2.6, 2.6))
		_rust.beam(a, a + Vector3(-side * _rng.randf_range(0.6, 1.8), _rng.randf_range(-0.9, 0.0), _rng.randf_range(-0.3, 0.3)), 0.035, Color(0.6, 0.5, 0.45), false)


## Hollow brick chimney: dive in at the top, leave through the arch at the bottom.
func _chimney(at: Vector3, height: float, r0: float, r1: float) -> void:
	var door := {"angle": PI * 0.5, "width": 3.6, "height": 4.6}
	_solids.append(Rect2(at.x - r0 - 1.0, at.z - r0 - 1.0, r0 * 2.0 + 2.0, r0 * 2.0 + 6.0))
	_round_brick.tube(Transform3D(Basis.IDENTITY, at + Vector3.DOWN * 0.3), height, r0, r1, 0.45, 44, int(height / 1.2), 2.2, Color.WHITE, door)
	var y := 6.5
	while y < height - 0.5:
		var r := lerpf(r0, r1, y / height)
		_round_rust.tube(Transform3D(Basis.IDENTITY, at + Vector3.UP * y), 0.22, r + 0.07, r + 0.06, 0.12, 44, 1, 2.0, Color(0.72, 0.66, 0.62), {}, false, false)
		y += 2.1
	_round_brick.tube(Transform3D(Basis.IDENTITY, at + Vector3.UP * (height - 1.5)), 1.1, r1 + 0.28, r1 + 0.34, 0.30, 44, 1, 2.2, Color(0.8, 0.76, 0.74))
	# Concrete frame around the arch.
	var z := at.z + r0 - 0.15
	for x: float in [-1.95, 1.95]:
		_concrete.box(Vector3(at.x + x, 2.4, z), Vector3(0.5, 4.8, 1.3), _shade(1.0))
	_concrete.box(Vector3(at.x, 5.0, z), Vector3(4.6, 0.6, 1.3), _shade(1.0))


func _silos() -> void:
	# Two silos on a stilted frame; the ground floor is open to fly through.
	_solids.append(Rect2(11.0, -50.5, 23.0, 13.0))
	for x: float in [12.5, 22.5, 32.5]:
		for z: float in [-49.0, -39.0]:
			_concrete.box(Vector3(x, 3.1, z), Vector3(0.7, 6.2, 0.7), _shade(0.9))
	for z: float in [-49.0, -39.0]:
		_concrete.box(Vector3(22.5, 6.2, z), Vector3(20.7, 0.8, 0.6), _shade(1.0))
	_concrete.box(Vector3(22.5, 6.6, -44.0), Vector3(21.4, 0.35, 11.4), _shade(0.9))
	for x: float in [17.4, 27.6]:
		_round_concrete.tube(Transform3D(Basis.IDENTITY, Vector3(x, 6.7, -44.0)), 15.0, 4.7, 4.7, 0.0, 40, 5, 4.0, Color(1.08, 1.05, 1.0))
		_round_concrete.dome(Vector3(x, 21.7, -44.0), 4.7, 2.6, Color(1.08, 1.05, 1.0))
		for y: float in [9.5, 13.5, 17.5, 21.2]:
			_round_rust.tube(Transform3D(Basis.IDENTITY, Vector3(x, y, -44.0)), 0.16, 4.76, 4.76, 0.1, 40, 1, 2.0, Color(0.7, 0.65, 0.6), {}, false, false)
	_concrete.box(Vector3(22.5, 25.2, -44.0), Vector3(14.0, 0.25, 1.8), _shade(1.0))
	for x: float in [16.5, 22.5, 28.5]:
		_rust.beam(Vector3(x, 21.0, -44.0), Vector3(x, 25.2, -44.0), 0.25)
	for s: float in [-0.9, 0.9]:
		for i in 8:
			_rust.beam(Vector3(15.5 + i * 2.0, 25.3, -44.0 + s), Vector3(15.5 + i * 2.0, 26.4, -44.0 + s), 0.06, Color.WHITE, false)
		_rust.beam(Vector3(15.5, 26.4, -44.0 + s), Vector3(29.5, 26.4, -44.0 + s), 0.06)


func _gas_tank(at: Vector3) -> void:
	_solids.append(Rect2(at.x - 10.0, at.z - 10.0, 20.0, 20.0))
	_round_rust.tube(Transform3D(Basis.IDENTITY, at), 13.0, 7.0, 7.0, 0.0, 44, 5, 2.4, Color(0.80, 0.80, 0.80))
	_round_rust.dome(at + Vector3.UP * 13.0, 7.0, 1.8, Color(0.75, 0.75, 0.75))
	var n := 14
	for i in n:
		var a := TAU * i / n
		var b := TAU * (i + 1) / n
		var p := at + Vector3(cos(a), 0.0, sin(a)) * 9.0
		var q := at + Vector3(cos(b), 0.0, sin(b)) * 9.0
		_rust.beam(p, p + Vector3.UP * 17.0, 0.28)
		for y: float in [4.2, 8.5, 12.8, 17.0]:
			_rust.beam(p + Vector3.UP * y, q + Vector3.UP * y, 0.2)
		if i % 2 == 0:
			_rust.beam(p + Vector3.UP * 8.5, q + Vector3.UP * 12.8, 0.09, Color.WHITE, false)
			_rust.beam(p + Vector3.UP * 12.8, q + Vector3.UP * 8.5, 0.09, Color.WHITE, false)


func _pipes() -> void:
	# High pipe bridge between the halls.
	var lay := Basis(Vector3.BACK, PI * 0.5)  # +Y becomes -X
	for spec: Array in [[9.6, -8.0, 0.75], [9.3, -6.2, 0.42], [9.3, -9.5, 0.32]]:
		_round_rust.tube(Transform3D(lay, Vector3(26.5, spec[0], spec[1])), 53.0, spec[2], spec[2], 0.0, 20, 10, 2.4)
	for x: float in [-13.0, 2.0, 19.5]:
		for z: float in [-10.2, -5.4]:
			_rust.beam(Vector3(x, 0.0, z), Vector3(x, 10.6, z), 0.3)
		_rust.beam(Vector3(x, 8.6, -10.2), Vector3(x, 8.6, -5.4), 0.28)
		_rust.beam(Vector3(x, 0.3, -10.2), Vector3(x, 8.4, -5.4), 0.1, Color.WHITE, false)
		_solids.append(Rect2(x - 1.0, -11.0, 2.0, 6.4))
	# Big drain pipes on the ground: fly straight through.
	var flat := Basis(Vector3.RIGHT, PI * 0.5)  # +Y becomes +Z
	for spec: Array in [[-10.5, -4.0, 9.0, 1.9], [-10.9, 8.5, 5.0, 1.9], [39.0, -66.0, 14.0, 2.1]]:
		_round_concrete.tube(Transform3D(flat, Vector3(spec[0], spec[3] - 0.15, spec[1])), spec[2], spec[3], spec[3], 0.2, 32, int(spec[2]), 4.0)
		_solids.append(Rect2(spec[0] - 2.8, spec[1] - 2.0, 5.6, spec[2] + 4.0))


## Lattice mast with a crane arm.
func _mast(at: Vector3, height: float) -> void:
	_solids.append(Rect2(at.x - 1.6, at.z - 1.6, 3.2, 3.2))
	var c := [Vector3(-0.8, 0, -0.8), Vector3(0.8, 0, -0.8), Vector3(0.8, 0, 0.8), Vector3(-0.8, 0, 0.8)]
	var steps := int(height / 1.8)
	for i in 4:
		_rust.beam(at + c[i], at + c[i] + Vector3.UP * height, 0.13)
		for s in steps:
			var a: Vector3 = at + c[i] + Vector3.UP * s * 1.8
			var b: Vector3 = at + c[(i + 1) % 4] + Vector3.UP * (s + 1) * 1.8
			_rust.beam(a, b, 0.06, Color.WHITE, false)
	var arm := at + Vector3.UP * (height - 1.5)
	for z: float in [-0.5, 0.5]:
		_rust.beam(arm + Vector3(-5.0, 0, z), arm + Vector3(13.0, 0, z), 0.14)
	for i in 12:
		_rust.beam(arm + Vector3(-5.0 + i * 1.5, 0, -0.5), arm + Vector3(-3.5 + i * 1.5, 0, 0.5), 0.05, Color.WHITE, false)
	_rust.beam(arm + Vector3.UP * 3.5, arm + Vector3(12.5, 0, 0), 0.05, Color.WHITE, false)
	_rust.beam(arm + Vector3.UP * 3.5, arm + Vector3(-5.0, 0, 0), 0.05, Color.WHITE, false)
	_rust.beam(arm, arm + Vector3.UP * 3.5, 0.13)
	_rust.beam(arm + Vector3(11.0, 0, 0), arm + Vector3(11.0, -9.0, 0), 0.04, Color.WHITE, false)
	_rust.box(arm + Vector3(-4.6, -0.7, 0), Vector3(1.4, 1.4, 1.4))


func _small_props() -> void:
	# Shipping containers.
	for spec: Array in [[17.0, 2.0, 0.35, 0.0, Color(0.75, 0.95, 1.05)], [-19.5, 36.0, 1.5, 0.0, Color(1.1, 0.8, 0.7)], [-19.2, 35.6, 1.35, 2.62, Color(0.9, 1.0, 0.8)], [38.0, 42.0, 0.2, 0.0, Color(1.0, 0.9, 0.8)]]:
		var basis := Basis(Vector3.UP, spec[2])
		var at := Vector3(spec[0], 1.3 + spec[3], spec[1])
		_rust.box(at, Vector3(2.45, 2.6, 6.1), spec[4], basis)
		for i in 14:
			for s: float in [-1.0, 1.0]:
				_rust.box(at + basis * Vector3(1.25 * s, 0.0, -2.8 + i * 0.43), Vector3(0.07, 2.4, 0.16), spec[4], basis, false)
		_solids.append(Rect2(spec[0] - 3.4, spec[1] - 3.4, 6.8, 6.8))
	# Slabs, blocks and gravel-sized rubble.
	for i in 150:
		var p := Vector2(_rng.randf_range(-24.0, 25.0), _rng.randf_range(-60.0, 56.0))
		if i % 3 == 0:  # pile it up against the halls
			p.x = [-25.0, 25.0][_rng.randi() % 2] + _rng.randf_range(-1.4, 1.4)
			p.y = _rng.randf_range(-8.0, 30.0)
		if not _is_free(p, 1.2) or ground_height(p.x, p.y) < WATER + 0.03:
			continue
		var big := _rng.randf() < 0.22
		var s := Vector3(_rng.randf_range(0.7, 2.0), _rng.randf_range(0.18, 0.4), _rng.randf_range(0.5, 1.3)) if big else Vector3(_rng.randf_range(0.12, 0.5), _rng.randf_range(0.1, 0.35), _rng.randf_range(0.12, 0.45))
		var lean := 0.12 if big else 0.4
		var basis := Basis.from_euler(Vector3(_rng.randf_range(-lean, lean), _rng.randf() * TAU, _rng.randf_range(-lean, lean)))
		var kit := _brick if _rng.randf() < 0.25 else _concrete
		kit.box(Vector3(p.x, ground_height(p.x, p.y) + s.y * 0.25, p.y), s, _shade(1.0), basis, big)
	# Oil drums, a few tipped over.
	for i in 22:
		var p := Vector2(_rng.randf_range(-23.0, 24.0), _rng.randf_range(-24.0, 52.0))
		if not _is_free(p, 1.0) or ground_height(p.x, p.y) < WATER + 0.05:
			continue
		var tipped := _rng.randf() < 0.35
		var basis := Basis(Vector3.UP, _rng.randf() * TAU) * (Basis(Vector3.RIGHT, PI * 0.5) if tipped else Basis.IDENTITY)
		var tint: Color = [Color(0.6, 0.8, 1.1), Color(1.1, 0.7, 0.6), Color(1, 1, 1)][_rng.randi() % 3]
		_round_rust.tube(Transform3D(basis, Vector3(p.x, ground_height(p.x, p.y) + (0.3 if tipped else 0.0), p.y)), 0.9, 0.3, 0.3, 0.0, 14, 1, 1.9, tint, {}, true)
	# Leaning fence along the south-east side.
	for i in 16:
		var a := Vector3(24.0 + i * 2.6, 0.0, 56.0 + sin(i * 1.3) * 0.2)
		_rust.beam(a, a + Vector3(_rng.randf_range(-0.15, 0.15), 2.0, _rng.randf_range(-0.2, 0.2)), 0.08)
		for y: float in [0.7, 1.7]:
			_rust.beam(a + Vector3.UP * y, a + Vector3(2.6, y, 0.0), 0.05)
		for k in 8:
			_rust.beam(a + Vector3(k * 0.33, 0.3, 0.0), a + Vector3(k * 0.33, 1.95, 0.0), 0.03, Color.WHITE, false)


func _graffiti() -> void:
	# [sheet cell, centre, yaw, size]
	var sign_z := -22.6
	_concrete_sign(Vector3(3.3, 0.0, sign_z - 0.12))
	for spec: Array in [
		[1, Vector3(3.3, 1.75, sign_z), 0.0, 3.1],
		[0, Vector3(25.84, 2.4, 5.0), -PI * 0.5, 5.4],
		[2, Vector3(25.84, 7.3, 17.0), -PI * 0.5, 4.6],
		[3, Vector3(-25.84, 2.4, 17.0), PI * 0.5, 5.4],
		[1, Vector3(-25.84, 7.3, -1.0), PI * 0.5, 4.4],
		[2, Vector3(35.0, 2.4, 32.16), 0.0, 5.0],
	]:
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE * float(spec[3])
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = load("res://assets/tex/graffiti.png")
		mat.albedo_color = Color(0.82, 0.82, 0.82)
		mat.uv1_scale = Vector3(0.5, 0.5, 1.0)
		mat.uv1_offset = Vector3((spec[0] % 2) * 0.5, (spec[0] / 2) * 0.5, 0.0)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.roughness = 0.8
		var node := MeshInstance3D.new()
		node.mesh = quad
		node.material_override = mat
		node.position = spec[1]
		node.rotation.y = spec[2]
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)


func _concrete_sign(at: Vector3) -> void:
	var kit := MeshKit.new()
	kit.box(at + Vector3.UP * 1.6, Vector3(3.3, 3.2, 0.22), Color(1.0, 1.0, 1.0))
	kit.commit(self, _surface("concrete", 4.0))


func _race_gates() -> void:
	# [position, ring radius]
	var spots := [
		[Vector3(5.0, 3.6, 24.0), 2.8],  # low over the pond
		[Vector3(11.5, 4.3, -8.0), 2.8],  # under the pipe bridge
		[Vector3(17.5, 3.1, -44.0), 2.2],  # below the silos
		[Vector3(1.0, 8.0, -58.0), 2.8],  # around the big chimney
		[Vector3(-28.0, 5.0, -53.0), 2.6],
		[Vector3(-35.0, 2.7, -37.0), 2.0],  # into hall A
		[Vector3(-35.0, 2.7, 11.0), 2.0],  # down its whole length, then right
		[Vector3(-25.0, 2.7, 11.0), 2.0],  # and out into the yard
	]
	gates.clear()
	var before := spawn_position
	for i in spots.size():
		var p: Vector3 = spots[i][0]
		var r: float = spots[i][1]
		var after: Vector3 = spots[i + 1][0] if i + 1 < spots.size() else p + (p - before)
		var a := p - before
		var b := after - p
		a.y = 0.0
		b.y = 0.0
		var forward := (a.normalized() + b.normalized()).normalized()
		before = p
		gates.append({"position": p, "radius": r, "forward": forward, "ring_radius": r + 0.07, "tube_radius": 0.07})
		_add_ring(p, forward, r, r + 0.14)
	set_active_gate(0)


# --- Plants -------------------------------------------------------------------

func _is_free(p: Vector2, margin: float) -> bool:
	if _inside_building(p.x, p.y, margin):
		return false
	for r in _solids:
		if r.grow(margin - 1.0).has_point(p):
			return false
	if p.distance_to(Vector2(spawn_position.x, spawn_position.z)) < 4.0 + margin:
		return false
	return true


func _off_route(p: Vector2, margin: float) -> bool:
	var a := Vector2(spawn_position.x, spawn_position.z)
	for g in gates:
		var b := Vector2(g["position"].x, g["position"].z)
		if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) < margin:
			return false
		a = b
	return true


func _foliage_material(tex: String, wind: float, tint := Color.WHITE) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.set_shader_parameter("heat", 0.66 if tex.begins_with("leaves") else 0.40)
	mat.shader = load("res://shaders/foliage.gdshader")
	mat.set_shader_parameter("tex", load("res://assets/tex/%s.png" % tex))
	mat.set_shader_parameter("wind", wind)
	mat.set_shader_parameter("tint", tint)
	return mat


func _plants() -> void:
	var bark := _surface("dirt", 1.2, {"use_uv": true, "heat": 0.80, "tint": Color(0.62, 0.52, 0.45), "moss": 0.4})
	var tree_a := _tree_mesh(7.5, 2.7, 6, 34, bark, _foliage_material("leaves", 0.10))
	var tree_b := _tree_mesh(10.5, 3.3, 8, 34, bark, _foliage_material("leaves_b", 0.12))
	var bush := _bush_mesh(_foliage_material("leaves", 0.05))
	var bush_b := _bush_mesh(_foliage_material("leaves_b", 0.05))

	var spots_a: Array[Transform3D] = []
	var spots_b: Array[Transform3D] = []
	var trunks := StaticBody3D.new()
	add_child(trunks)
	# Hand-placed trees frame the view across the pond.
	var near: Array[Vector2] = [Vector2(-9.5, 24.0), Vector2(20.5, 30.0), Vector2(22.5, 17.0), Vector2(-20.0, 27.0), Vector2(-7.0, -44.0), Vector2(-21.0, -10.0), Vector2(22.0, -22.0), Vector2(33.0, -58.0), Vector2(-14.0, -66.0)]
	for i in 60:
		near.append(Vector2(_rng.randf_range(-68.0, 70.0), _rng.randf_range(-92.0, 84.0)))
	for i in near.size():
		var p := near[i]
		if i >= 9 and (absf(p.x) < 25.0 and p.y > -62.0 and p.y < 60.0):
			continue
		if not _is_free(p, 2.8) or not _off_route(p, 5.0):
			continue
		var s := _rng.randf_range(0.75, 1.2)
		var xf := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * s), Vector3(p.x, ground_height(p.x, p.y) - 0.1, p.y))
		(spots_a if _rng.randf() < 0.55 else spots_b).append(xf)
		var shape := CylinderShape3D.new()
		shape.radius = 0.22 * s
		shape.height = 5.0 * s
		var node := CollisionShape3D.new()
		node.shape = shape
		node.position = xf.origin + Vector3.UP * 2.5 * s
		trunks.add_child(node)
	_scatter(tree_a, spots_a)
	_scatter(tree_b, spots_b)
	spots_a.clear()
	spots_b.clear()
	# Forest belt on the hills, scenery only: no shadows, no mirror image.
	for i in 330:
		var a := _rng.randf() * TAU
		var d := _rng.randf_range(136.0, 205.0) if town else _rng.randf_range(100.0, 185.0)
		var p := center + Vector2(cos(a), sin(a)) * d
		if map_rect.grow(-2.0).has_point(p):
			continue
		var s := _rng.randf_range(0.9, 1.6)
		var xf := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s * 1.2, s, s * 1.2)), Vector3(p.x, ground_height(p.x, p.y) - 0.3, p.y))
		(spots_a if i % 2 == 0 else spots_b).append(xf)
	_scatter(tree_a, spots_a, false)
	_scatter(tree_b, spots_b, false)

	var bushes: Array[Transform3D] = []
	var bushes_b: Array[Transform3D] = []
	for i in 520:
		var p := Vector2(_rng.randf_range(-60.0, 62.0), _rng.randf_range(-90.0, 70.0))
		if i < 60:  # around the pond, apart from the flight line
			var a := TAU * i / 60.0 + _rng.randf_range(-0.05, 0.05)
			p = POND + Vector2(cos(a), sin(a)) * POND_SIZE * _rng.randf_range(1.12, 1.4)
		elif i < 200:  # along the hall walls
			p = Vector2([-24.2, 24.2][i % 2] + _rng.randf_range(-1.0, 1.0), _rng.randf_range(-40.0, 34.0))
		if not _is_free(p, 0.4) or not _off_route(p, 3.4) or _paved(p.x, p.y) > 0.6 and i >= 200:
			continue
		var h := ground_height(p.x, p.y)
		if h < WATER:
			continue
		var s := _rng.randf_range(0.5, 1.35)
		var xf := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.8, 1.2), s)), Vector3(p.x, h - 0.05, p.y))
		(bushes if _rng.randf() < 0.6 else bushes_b).append(xf)
	# Nature takes back the roofs.
	for i in 46:
		var b: Array = [HALL_A, HALL_B][i % 2]
		var top: float = 5.4 + 4.2 * (b[4] - 1)
		var x: float = b[0] + ([0.5, b[2] * BAY - 0.5][_rng.randi() % 2])
		var xf := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.4, 0.8)), Vector3(x, top, b[1] + _rng.randf_range(0.0, b[3] * BAY)))
		bushes.append(xf)
	_scatter(bush, bushes)
	_scatter(bush_b, bushes_b)
	_grass_field()


func _scatter(mesh: Mesh, spots: Array[Transform3D], shadows := true) -> MultiMeshInstance3D:
	if spots.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = spots.size()
	for i in spots.size():
		mm.set_instance_transform(i, spots[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	if not shadows:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


func _grass_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 3:
		var dir := Vector3(cos(PI * i / 3.0), 0.0, sin(PI * i / 3.0)) * 0.42
		_card(st, Vector3.UP * 0.25, dir, Vector3.UP * 0.27, Vector3.UP, 0.75, 0.3, true)
	st.set_material(_foliage_material("grass", 0.10, Color(1.05, 1.0, 0.85)))
	return st.commit()


func _grass_field() -> void:
	var mesh := _grass_mesh()
	for i in 10:
		for j in 12:
			var node := _grass_cell(mesh, -60.0 + i * GRASS_CELL, -72.0 + j * GRASS_CELL, 300)
			if node != null:
				_grass.append(node)


func _grass_cell(mesh: Mesh, x: float, z: float, count: int) -> MultiMeshInstance3D:
	var spots: Array[Transform3D] = []
	for i in count:
		var p := Vector2(x + _rng.randf() * GRASS_CELL, z + _rng.randf() * GRASS_CELL)
		if _inside_building(p.x, p.y, 0.3) or _paved(p.x, p.y) > 0.45 and _rng.randf() > 0.05:
			continue
		if p.distance_to(Vector2(spawn_position.x, spawn_position.z - 4.0)) < 6.5:
			continue
		var h := ground_height(p.x, p.y)
		if h < WATER - 0.12:
			continue
		var patch := 0.75 + 0.6 * _noise.get_noise_2d(p.x * 0.12, p.y * 0.12 + 50.0)
		var s := _rng.randf_range(0.6, 1.25) * patch
		spots.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s * 1.1, s, s * 1.1)), Vector3(p.x, h - 0.03, p.y)))
	if spots.is_empty():
		return null
	var node := _scatter(mesh, spots, false)
	node.layers = MIRROR_LAYER
	node.visibility_range_end = 62.0
	node.visible = not low_quality
	return node


## One textured card; right/up are half extents.
func _card(st: SurfaceTool, c: Vector3, right: Vector3, up: Vector3, normal: Vector3, shade: float, hue: float, rooted := false) -> void:
	var p := [c - right + up, c + right + up, c + right - up, c - right - up]
	var uv := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	for i: int in [0, 1, 2, 0, 2, 3]:
		var low := i >= 2
		st.set_uv(uv[i])
		st.set_normal(normal)
		st.set_color(Color(0.0 if rooted and low else 1.0, shade * (0.45 if rooted and low else 1.0), hue))
		st.add_vertex(p[i])


func _leaf_blob(st: SurfaceTool, c: Vector3, radius: Vector3, count: int, card: float, crown: Vector3, low_y: float, high_y: float) -> void:
	for i in count:
		var d := Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized()
		var at := c + d * radius * pow(_rng.randf(), 0.4)
		var axis := Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized()
		var right := axis.cross(d).normalized()
		var up := right.cross((d + axis * 0.6).normalized()).normalized()
		var s := card * _rng.randf_range(0.7, 1.2)
		var shade := clampf(inverse_lerp(low_y, high_y, at.y), 0.0, 1.0) * 0.6 + 0.4 * clampf((at - c).length() / radius.length() * 1.6, 0.0, 1.0)
		_card(st, at, right * s, up * s, (at - crown).normalized().lerp(Vector3.UP, 0.25).normalized(), shade, _rng.randf())


func _tree_mesh(height: float, spread: float, blobs: int, cards: int, bark: Material, leaves: Material) -> ArrayMesh:
	var wood := SurfaceTool.new()
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	wood.set_color(Color.WHITE)
	var top := Vector3(_rng.randf_range(-0.5, 0.5), height * 0.72, _rng.randf_range(-0.5, 0.5))
	var fork := top * 0.55
	_limb(wood, Vector3.ZERO, fork, 0.24, 0.17)
	_limb(wood, fork, top, 0.17, 0.06)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var crown := Vector3(0.0, height * 0.62, 0.0)
	_leaf_blob(st, top + Vector3.UP * 0.3, Vector3(spread * 0.6, spread * 0.5, spread * 0.6), cards, 0.75, crown, height * 0.35, height)
	for i in blobs:
		var a := TAU * i / blobs + _rng.randf_range(-0.3, 0.3)
		var tip := Vector3(cos(a) * spread * _rng.randf_range(0.55, 0.9), height * _rng.randf_range(0.48, 0.82), sin(a) * spread * _rng.randf_range(0.55, 0.9))
		_limb(wood, fork.lerp(top, _rng.randf_range(0.0, 0.7)), tip, 0.08, 0.03)
		_leaf_blob(st, tip, Vector3(1.0, 0.7, 1.0) * spread * 0.45, cards, 0.68, crown, height * 0.35, height)
	wood.set_material(bark)
	var mesh := wood.commit()
	st.set_material(leaves)
	return st.commit(mesh)


func _limb(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float) -> void:
	var dir := (b - a).normalized()
	var u := dir.cross(Vector3.RIGHT if absf(dir.x) < 0.8 else Vector3.BACK).normalized()
	var v := dir.cross(u)
	for i in 7:
		var d0 := u * cos(TAU * i / 7.0) + v * sin(TAU * i / 7.0)
		var d1 := u * cos(TAU * (i + 1) / 7.0) + v * sin(TAU * (i + 1) / 7.0)
		var p := [a + d0 * ra, b + d0 * rb, b + d1 * rb, a + d1 * ra]
		var n := [d0, d0, d1, d1]
		var order: Array = [0, 1, 2, 0, 2, 3]
		if (p[1] - p[0]).cross(p[2] - p[0]).dot(d0) > 0.0:
			order = [0, 2, 1, 0, 3, 2]
		for k: int in order:
			st.set_normal(n[k])
			st.set_uv(Vector2(i / 7.0, p[k].y * 0.5))
			st.add_vertex(p[k])


func _bush_mesh(leaves: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 4:
		var a := TAU * i / 4.0 + _rng.randf()
		_leaf_blob(st, Vector3(cos(a) * 0.55, _rng.randf_range(0.5, 1.0), sin(a) * 0.55), Vector3(0.75, 0.6, 0.75), 17, 0.52, Vector3(0, -0.2, 0), 0.0, 1.5)
	st.set_material(leaves)
	return st.commit()
