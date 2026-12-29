class_name FpvValley
extends FpvFactory

## Free roam: a 900 m wide valley with a lake and island, a river canyon with rock
## arches and a viaduct, a village, wind turbines, an old plant and forest.

const LAKE := Vector2(-30.0, -90.0)
const LAKE_SIZE := Vector2(120.0, 80.0)
const ISLAND := Vector2(-55.0, -100.0)
const VILLAGE := Vector2(-135.0, 72.0)
const TOWN := Vector2(-215.0, 165.0)  # abandoned housing estate
const TOWN_HEIGHT := 6.0
const TOWN_BLOCKS: Array[Dictionary] = [
	{"at": Vector2(-50.0, -42.0), "bays": 8, "floors": 4, "bites": [Vector4(36.0, 13.0, 12.5, 6.5)]},
	{"at": Vector2(8.0, -44.0), "bays": 8, "floors": 3, "stilts": true, "bites": [Vector4(0.0, 10.0, 12.5, 6.0)]},
	{"at": Vector2(-52.0, -18.0), "turned": true, "bays": 8, "floors": 3, "bites": [Vector4(18.0, 10.0, 0.0, 6.0)]},
	{"at": Vector2(38.0, -20.0), "turned": true, "bays": 8, "floors": 5, "bites": [Vector4(36.0, 16.0, 12.5, 7.5)]},
	{"at": Vector2(-44.0, 30.0), "bays": 8, "floors": 3, "bites": [Vector4(36.0, 9.0, 0.0, 6.5)]},
	{"at": Vector2(4.0, 28.0), "bays": 9, "floors": 4, "stilts": true, "bites": [Vector4(20.0, 13.0, 0.0, 6.0)]},
	{"at": Vector2(-22.0, -14.0), "bays": 6, "floors": 2, "bites": [Vector4(27.0, 6.0, 12.5, 5.0)]},
]
const PLANT := Vector2(165.0, -165.0)
const PLANT_HALL := [150.0, -190.0, 4, 6, 4]
const VIADUCT_Z := 150.0
const GRASS_REACH := 4  # cells around the drone

var _heights := PackedFloat32Array()
var _grid_w: int = 0
var _rotors: Array[Node3D] = []
var _tuft: ArrayMesh
var _cells := {}
var _blocks: Array[Dictionary] = []


func _init() -> void:
	super()
	town = false
	_footprints.clear()
	for spec in TOWN_BLOCKS:
		var block := spec.duplicate()
		block["at"] += TOWN
		block["y"] = TOWN_HEIGHT
		block["shaded"] = true
		_blocks.append(block)
		_footprints.append(FpvBlocks.footprint(block))
	free_roam = true
	spawn_position = Vector3(-45.0, 0.0, 34.0)
	spawn_yaw = 0.0
	center = Vector2.ZERO
	flight_radius = 440.0
	map_rect = Rect2(-450.0, -450.0, 900.0, 900.0)
	map_cell = 3.0
	far_rect = Rect2(-1200.0, -1200.0, 2400.0, 2400.0)
	far_cell = 30.0
	water_rect = Rect2(-300.0, -300.0, 660.0, 740.0)
	depth_size = Vector2i(600, 600)
	_noise.seed = 21
	_sample_terrain()
	spawn_position.y = ground_height(spawn_position.x, spawn_position.z) + 0.35


## The height grid is what the terrain mesh shows, so the drone lands on what you see.
func _sample_terrain() -> void:
	_grid_w = int(map_rect.size.x / map_cell) + 1
	_heights.resize(_grid_w * _grid_w)
	for j in _grid_w:
		for i in _grid_w:
			_heights[j * _grid_w + i] = _shape(map_rect.position.x + i * map_cell, map_rect.position.y + j * map_cell)


func ground_height(x: float, z: float) -> float:
	var u := (x - map_rect.position.x) / map_cell
	var v := (z - map_rect.position.y) / map_cell
	if u < 0.0 or v < 0.0 or u > _grid_w - 1 or v > _grid_w - 1:
		return _shape(x, z)
	var i := mini(int(u), _grid_w - 2)
	var j := mini(int(v), _grid_w - 2)
	u -= i
	v -= j
	var a := _heights[j * _grid_w + i]
	var b := _heights[j * _grid_w + i + 1]
	var c := _heights[(j + 1) * _grid_w + i]
	var d := _heights[(j + 1) * _grid_w + i + 1]
	# Same two triangles as the mesh.
	if u + v <= 1.0:
		return a + (b - a) * u + (c - a) * v
	return d + (c - d) * (1.0 - u) + (b - d) * (1.0 - v)


func _river_x(z: float) -> float:
	return 40.0 + 55.0 * sin(z / 70.0)


func _shape(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var broad := _noise.get_noise_2d(x * 0.006, z * 0.006)
	var fine := _noise.get_noise_2d(x * 0.03 + 60.0, z * 0.03)
	var h := 8.0 + 11.0 * broad + 1.8 * fine
	var d := p.length()
	h += smoothstep(290.0, 520.0, d) * (85.0 + 70.0 * _noise.get_noise_2d(x * 0.011 - 80.0, z * 0.011))
	# Canyon: high banks, then the cut for the river.
	var along := smoothstep(5.0, 70.0, z)
	var off := absf(x - _river_x(z)) / sqrt(1.0 + pow(55.0 / 70.0 * cos(z / 70.0), 2.0))
	h += smoothstep(80.0, 32.0, off) * 15.0 * along
	h = maxf(h, 1.2)
	var cut := smoothstep(22.0, 13.0, off + fine * 7.0) * smoothstep(-40.0, -10.0, z)
	h = lerpf(h, -3.0, cut)
	# Lake with a small island.
	var e := ((p - LAKE) / LAKE_SIZE).length() + broad * 0.2 + fine * 0.06
	h = lerpf(h, -5.0, smoothstep(1.30, 0.86, e))
	h = lerpf(h, 3.4 + fine, smoothstep(27.0, 11.0, p.distance_to(ISLAND) + fine * 4.0))
	# Level ground for the start, the village, the old plant.
	h = lerpf(h, 2.2, smoothstep(26.0, 10.0, p.distance_to(Vector2(-45.0, 34.0))))
	# Open meadow from the start down to the water.
	var meadow := p.distance_to(Geometry2D.get_closest_point_to_segment(p, Vector2(-45.0, 34.0), Vector2(-45.0, 0.0)))
	h = lerpf(h, minf(h, 1.6), smoothstep(45.0, 22.0, meadow))
	h = lerpf(h, 5.0, smoothstep(100.0, 66.0, p.distance_to(VILLAGE)))
	h = lerpf(h, 0.0, smoothstep(75.0, 48.0, p.distance_to(PLANT)))
	h = lerpf(h, TOWN_HEIGHT, smoothstep(96.0, 72.0, p.distance_to(TOWN)))
	return h


func _halls() -> Array:
	return [PLANT_HALL]


func _paved(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var road := INF
	var way := [Vector2(-45, 34), Vector2(-75, 70), Vector2(-200, 74), Vector2(-250, 110)]
	for i in 3:
		road = minf(road, p.distance_to(Geometry2D.get_closest_point_to_segment(p, way[i], way[i + 1])))
	road = minf(road, p.distance_to(Geometry2D.get_closest_point_to_segment(p, Vector2(-203, 76), TOWN + Vector2(-4, 10))))
	var courts := 0.0
	if p.distance_to(TOWN) < 90.0:
		for r in _footprints:
			courts = maxf(courts, smoothstep(6.5, 3.0, p.distance_to(p.clamp(r.position, r.end))))
	return maxf(courts, maxf(smoothstep(4.2, 2.8, road), smoothstep(9.0, 7.0, p.distance_to(way[0]))))


func _build_ground() -> void:
	super()
	for node in get_children():
		if node is MeshInstance3D and node.material_override is ShaderMaterial and node.material_override != _water_mat:
			node.material_override.set_shader_parameter("brightness", 0.66)


func _ground_color(x: float, z: float, h: float, detailed: bool) -> Color:
	var color := super(x, z, h, detailed)
	color.g *= 0.72
	if h < 0.9:  # beach
		color.g = 1.0
	return color


## No baked light here, so rooms are simply taken to be half dark.
func people_light(_p: Vector3) -> float:
	return 0.6


func set_low_quality(enabled: bool) -> void:
	super(enabled)
	if enabled:
		for cell: Vector2i in _cells:
			if _cells[cell] != null:
				_cells[cell].queue_free()
		_cells.clear()


func _process(delta: float) -> void:
	super(delta)
	for i in _rotors.size():
		_rotors[i].rotate_object_local(Vector3.BACK, delta * (0.9 + 0.12 * i))
	if not low_quality and _tuft != null:
		_stream_grass()


## Keeps grass around the drone only, building at most two cells per frame.
func _stream_grass() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var here := Vector2i(floori(cam.global_position.x / GRASS_CELL), floori(cam.global_position.z / GRASS_CELL))
	for cell: Vector2i in _cells.keys():
		if maxi(absi(cell.x - here.x), absi(cell.y - here.y)) > GRASS_REACH + 1:
			if _cells[cell] != null:
				_cells[cell].queue_free()
			_cells.erase(cell)
	if cam.global_position.y - ground_height(cam.global_position.x, cam.global_position.z) > 45.0:
		return
	var built := 0
	for ring in GRASS_REACH + 1:
		for i in range(-ring, ring + 1):
			for j in range(-ring, ring + 1):
				if maxi(absi(i), absi(j)) != ring:
					continue
				var cell := here + Vector2i(i, j)
				if _cells.has(cell):
					continue
				_cells[cell] = _grass_cell(_tuft, cell.x * GRASS_CELL, cell.y * GRASS_CELL, 170)
				built += 1
				if built >= 2:
					return


func _build_environment() -> void:
	super()
	_environment.fog_density = 0.0010
	_environment.fog_light_color = Color(0.56, 0.63, 0.71)
	_environment.tonemap_exposure = 1.0
	_sun.light_energy = 1.4


func _build_course() -> void:
	gates.clear()
	_make_kits()
	_village()
	_housing(_blocks)
	_viaduct()
	_rock_arches()
	_island_tower()
	_hall(PLANT_HALL, {"n:0:1": "open", "s:0:1": "open", "w:0:3": "open", "e:0:3": "open", "w:2:2": "open", "e:2:2": "open"}, 0.18)
	_chimney(Vector3(136.0, 0.0, -160.0), 46.0, 3.6, 2.5)
	_gas_tank(Vector3(190.0, 0.0, -135.0))
	_power_line()
	_jetty()
	_commit_kits()
	_turbines()
	_balloons()
	_forest()
	_tuft = _grass_mesh()


# --- Places -------------------------------------------------------------------

func _village() -> void:
	for i in 8:
		for side: float in [-1.0, 1.0]:
			if i == 4 and side > 0.0:
				continue  # church square
			var at := Vector2(-192.0 + i * 15.5 + _rng.randf_range(-1.5, 1.5), 72.5 + side * _rng.randf_range(12.0, 15.0))
			_house(Vector3(at.x, ground_height(at.x, at.y), at.y), (0.0 if side < 0.0 else PI) + _rng.randf_range(-0.08, 0.08))
	_church(Vector3(-130.0, ground_height(-130.0, 92.0), 92.0))
	# Back rows, staggered behind the houses on the street.
	for i in 6:
		for side: float in [-1.0, 1.0]:
			var at := Vector2(-176.0 + i * 16.0 + _rng.randf_range(-2.0, 2.0), 72.5 + side * _rng.randf_range(33.0, 37.0))
			if side > 0.0 and absf(at.x + 130.0) < 15.0:
				continue  # behind the church
			_house(Vector3(at.x, ground_height(at.x, at.y), at.y), (0.0 if side < 0.0 else PI) + _rng.randf_range(-0.2, 0.2))


func _house(at: Vector3, yaw: float) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var w := _rng.randf_range(8.0, 10.5)
	var d := _rng.randf_range(6.5, 8.0)
	var h := 3.0 if _rng.randf() < 0.45 else 5.6
	var rise := d * 0.42
	var plaster := _rng.randf() < 0.6
	var kit := _concrete if plaster else _brick
	var wall: Color = [Color(1.25, 1.2, 1.08), Color(1.2, 1.05, 0.85), Color(1.1, 1.15, 1.15), Color(1.25, 1.0, 0.88)][_rng.randi() % 4] if plaster else Color(1.05, 1.0, 0.95)
	kit.box(at + Vector3.UP * (h * 0.5 - 0.4), Vector3(w, h + 0.8, d), wall, basis)
	var turn := basis * Basis(Vector3.UP, PI * 0.5)
	kit.prism(at + Vector3.UP * h, d, rise, w, wall, turn)
	var slope := atan2(rise, d * 0.5)
	var length := Vector2(rise, d * 0.5).length() + 0.7
	for s: float in [-1.0, 1.0]:
		var tilt := basis * Basis(Vector3.RIGHT, slope * s)
		var c := at + basis * Vector3(0.0, h + rise * 0.5 - 0.02, s * d * 0.25) + tilt * Vector3(0.0, 0.12, s * 0.28)
		_brick.box(c, Vector3(w + 0.9, 0.18, length), Color(1.0, 0.62, 0.5), tilt)
	_brick.box(at + basis * Vector3(w * 0.28, h + rise + 0.2, d * 0.12), Vector3(0.7, 1.9, 0.7), Color(0.9, 0.8, 0.75), basis)
	var floors := 1 if h < 4.0 else 2
	for f in floors:
		for s: float in [-1.0, 1.0]:
			for k in 3:
				var pos := Vector3((k - 1) * w * 0.31, 1.6 + f * 2.6, s * (d * 0.5 + 0.02))
				if f == 0 and k == 1 and s > 0.0:
					_rust.box(at + basis * Vector3(0.0, 1.05, d * 0.5 + 0.03), Vector3(1.1, 2.1, 0.08), Color(0.7, 0.6, 0.5), basis, false)
					continue
				_concrete.box(at + basis * pos, Vector3(1.35, 1.45, 0.06), Color(1.5, 1.5, 1.45), basis, false)
				_glass.box(at + basis * (pos + Vector3(0, 0, s * 0.04)), Vector3(1.1, 1.2, 0.04), Color.WHITE, basis, false)
	_solids.append(Rect2(at.x - 6.5, at.z - 5.5, 13.0, 11.0))


## The belfry is open on all four sides: fly through it.
func _church(at: Vector3) -> void:
	var stone := Color(1.12, 1.06, 0.95)
	_brick.box(at + Vector3(0, 4.0, 11.0), Vector3(9.0, 9.0, 16.0), Color(1.0, 0.95, 0.9))
	_brick.prism(at + Vector3(0, 8.5, 11.0), 10.0, 5.0, 16.6, Color(0.85, 0.6, 0.52))
	_concrete.box(at + Vector3(0, 9.0, 0), Vector3(7.0, 19.0, 7.0), stone)
	for x: float in [-3.0, 3.0]:
		for z: float in [-3.0, 3.0]:
			_concrete.box(at + Vector3(x, 21.0, z), Vector3(1.0, 5.0, 1.0), stone)
	_concrete.box(at + Vector3(0, 23.9, 0), Vector3(7.6, 0.8, 7.6), stone)
	_round_rust.tube(Transform3D(Basis(Vector3.UP, PI * 0.25), at + Vector3.UP * 24.3), 11.0, 5.0, 0.12, 0.0, 4, 6, 2.4, Color(0.6, 0.75, 0.7), {}, true)
	for y: float in [6.0, 12.0]:
		_glass.box(at + Vector3(0, y, -3.52), Vector3(1.3, 2.6, 0.06), Color.WHITE, Basis.IDENTITY, false)
	_solids.append(Rect2(at.x - 7.0, at.z - 6.0, 14.0, 28.0))


## Brick railway viaduct across the canyon; every arch is wide enough to fly.
func _viaduct() -> void:
	var span := 17.0
	var deck := 25.0
	var first := _river_x(VIADUCT_Z) - span * 4.5
	for i in 10:
		var x := first + i * span
		var ground := minf(ground_height(x, VIADUCT_Z), 0.0) - 4.0 if ground_height(x, VIADUCT_Z) < 1.0 else ground_height(x, VIADUCT_Z) - 2.0
		var top := deck - 6.5
		if ground < top:
			_brick.box(Vector3(x, (ground + top) * 0.5, VIADUCT_Z), Vector3(3.0, top - ground, 5.4), _shade(1.0))
			_brick.box(Vector3(x, top, VIADUCT_Z), Vector3(3.6, 0.6, 6.0), _shade(1.0))
		if i == 9:
			break
		# Arch ring and the wall above it.
		var r := (span - 3.0) * 0.5
		var mid := x + span * 0.5
		var steps := 14
		for k in steps:
			var a := PI * (k + 0.5) / steps
			var u := cos(a) * r
			var v := sin(a) * r * 0.8
			var width := PI * r / steps * maxf(absf(sin(a)), 0.25) * 1.15
			var low := top + v
			_brick.box(Vector3(mid + u, (low + deck) * 0.5, VIADUCT_Z), Vector3(width, deck - low, 5.0), _shade(1.0))
		_brick.box(Vector3(x, (top + deck) * 0.5, VIADUCT_Z), Vector3(3.0, deck - top, 5.0), _shade(1.0))
	var length := span * 9.0 + 8.0
	var c := Vector3(first + span * 4.5, deck + 0.3, VIADUCT_Z)
	_concrete.box(c, Vector3(length, 0.6, 6.4), _shade(1.0))
	for s: float in [-1.0, 1.0]:
		_brick.box(c + Vector3(0, 0.8, s * 2.95), Vector3(length, 1.0, 0.4), _shade(1.0))
		_rust.box(c + Vector3(0, 0.42, s * 0.72), Vector3(length, 0.16, 0.12), Color(0.8, 0.7, 0.65), Basis.IDENTITY, false)
	for i in int(length / 1.4):
		_concrete.box(c + Vector3(-length * 0.5 + 0.7 + i * 1.4, 0.34, 0), Vector3(0.3, 0.12, 2.4), Color(0.45, 0.38, 0.32), Basis.IDENTITY, false)
	_solids.append(Rect2(first - 4.0, VIADUCT_Z - 6.0, length + 4.0, 12.0))


func _rock_arches() -> void:
	for z: float in [72.0, 232.0, 300.0]:
		var c := Vector3(_river_x(z), 0.0, z)
		var turn := Basis(Vector3.UP, atan2(55.0 / 70.0 * cos(z / 70.0), 1.0))
		var r := 19.0
		for i in 15:
			var a := PI * i / 14.0
			var size := Vector3(_rng.randf_range(4.5, 6.5), _rng.randf_range(4.0, 6.0), _rng.randf_range(5.0, 7.5))
			var jitter := Vector3(_rng.randf_range(-0.7, 0.7), _rng.randf_range(-0.6, 0.6), _rng.randf_range(-0.8, 0.8))
			var tilt := turn * Basis(Vector3.BACK, a + _rng.randf_range(-0.25, 0.25)) * Basis(Vector3.RIGHT, _rng.randf_range(-0.3, 0.3))
			_concrete.box(c + turn * (Vector3(cos(a) * r, 1.0 + sin(a) * 18.0, 0.0) + jitter), size, Color(0.92, 0.84, 0.72, 0.95), tilt)


func _island_tower() -> void:
	var at := Vector3(ISLAND.x, ground_height(ISLAND.x, ISLAND.y), ISLAND.y)
	_chimney(at, 24.0, 4.2, 3.4)
	for i in 14:
		var a := TAU * i / 14.0
		if i % 5 != 4:
			_concrete.box(at + Vector3(cos(a) * 3.8, 24.4, sin(a) * 3.8), Vector3(1.1, 1.4, 0.7), _shade(1.0), Basis(Vector3.UP, -a + PI * 0.5))


func _power_line() -> void:
	var last: Vector3
	for i in 6:
		var x := -300.0 + i * 118.0
		var z := 238.0 + i * 5.0
		var at := Vector3(x, ground_height(x, z) - 0.5, z)
		var top := 34.0
		_solids.append(Rect2(x - 5.0, z - 5.0, 10.0, 10.0))
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				_rust.beam(at + Vector3(sx * 3.0, 0, sz * 3.0), at + Vector3(sx * 0.5, top, sz * 0.5), 0.26, Color(0.75, 0.75, 0.75))
			for k in 7:
				var w0 := lerpf(3.0, 0.5, k / 7.0)
				var w1 := lerpf(3.0, 0.5, (k + 1) / 7.0)
				_rust.beam(at + Vector3(sx * w0, top * k / 7.0, -w0), at + Vector3(sx * w1, top * (k + 1) / 7.0, w1), 0.12, Color(0.75, 0.75, 0.75), false)
				_rust.beam(at + Vector3(-w0, top * k / 7.0, sx * w0), at + Vector3(w1, top * (k + 1) / 7.0, sx * w1), 0.12, Color(0.75, 0.75, 0.75), false)
		for y: float in [23.0, 30.0]:
			_rust.beam(at + Vector3(0, y, -6.5), at + Vector3(0, y, 6.5), 0.3, Color(0.75, 0.75, 0.75))
		if i > 0:
			for y: float in [22.5, 29.5]:
				for s: float in [-6.2, 6.2]:
					var a := last + Vector3(0, y, s)
					var b := at + Vector3(0, y, s)
					var before := a
					for k in range(1, 11):
						var f := k / 10.0
						var q := a.lerp(b, f) + Vector3.DOWN * 7.0 * 4.0 * f * (1.0 - f)
						_rust.beam(before, q, 0.06, Color(0.25, 0.25, 0.27), false)
						before = q
		last = at


func _jetty() -> void:
	var z := 30.0
	while z > -60.0 and ground_height(-30.0, z) > 0.5:
		z -= 1.0
	for i in 26:
		_concrete.box(Vector3(-30.0, 0.75, z + 2.0 - i * 0.8), Vector3(2.6, 0.12, 0.7), Color(0.62, 0.5, 0.4) * _rng.randf_range(0.85, 1.1), Basis.IDENTITY, i % 13 == 6)
		if i % 5 == 0:
			for s: float in [-1.2, 1.2]:
				_concrete.box(Vector3(-30.0 + s, -0.6, z + 2.0 - i * 0.8), Vector3(0.2, 3.4, 0.2), Color(0.5, 0.4, 0.32))


func _turbines() -> void:
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.86, 0.87, 0.88)
	white.roughness = 0.5
	white.vertex_color_use_as_albedo = false
	var towers := MeshKit.new()
	for p: Vector2 in [Vector2(-235, -175), Vector2(-175, -245), Vector2(-290, -95), Vector2(235, 45), Vector2(275, 130)]:
		var at := Vector3(p.x, ground_height(p.x, p.y) - 1.0, p.y)
		_solids.append(Rect2(p.x - 4.0, p.y - 4.0, 8.0, 8.0))
		towers.tube(Transform3D(Basis.IDENTITY, at), 58.0, 1.9, 1.1, 0.0, 24, 4, 4.0)
		towers.box(at + Vector3(0, 58.8, 0.6), Vector3(2.4, 2.4, 6.0))
		# Blades are real obstacles and keep turning.
		var rotor := AnimatableBody3D.new()
		rotor.sync_to_physics = false
		rotor.position = at + Vector3(0, 58.8, 4.4)
		add_child(rotor)
		for k in 3:
			var turn := Basis(Vector3.BACK, TAU * k / 3.0)
			var box := BoxMesh.new()
			box.size = Vector3(1.5, 25.0, 0.3)
			var blade := MeshInstance3D.new()
			blade.mesh = box
			blade.material_override = white
			blade.transform = Transform3D(turn, turn * Vector3(0, 13.0, 0))
			rotor.add_child(blade)
			var shape := BoxShape3D.new()
			shape.size = box.size
			var node := CollisionShape3D.new()
			node.shape = shape
			node.transform = blade.transform
			rotor.add_child(node)
		rotor.rotate_object_local(Vector3.BACK, _rng.randf() * TAU)
		_rotors.append(rotor)
	towers.commit(self, white)


func _balloons() -> void:
	for spec: Array in [[Vector3(-95, 62, -20), Color(0.78, 0.22, 0.20)], [Vector3(70, 85, -120), Color(0.20, 0.42, 0.70)], [Vector3(-20, 75, 190), Color(0.24, 0.55, 0.36)]]:
		var body := StaticBody3D.new()
		body.position = spec[0]
		add_child(body)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = spec[1]
		mat.roughness = 0.7
		var ball := SphereMesh.new()
		ball.radius = 8.0
		ball.height = 18.0
		var basket := BoxMesh.new()
		basket.size = Vector3(1.8, 1.4, 1.8)
		for part: Array in [[ball, Vector3.ZERO], [basket, Vector3(0, -13.0, 0)]]:
			var node := MeshInstance3D.new()
			node.mesh = part[0]
			node.position = part[1]
			node.material_override = mat
			body.add_child(node)
		for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			var rope := MeshInstance3D.new()
			var line := BoxMesh.new()
			line.size = Vector3(0.06, 5.5, 0.06)
			rope.mesh = line
			rope.position = Vector3(c.x * 0.85, -10.0, c.y * 0.85)
			body.add_child(rope)
		var sphere := SphereShape3D.new()
		sphere.radius = 8.3
		var shape := CollisionShape3D.new()
		shape.shape = sphere
		body.add_child(shape)
		var box := BoxShape3D.new()
		box.size = basket.size
		var shape2 := CollisionShape3D.new()
		shape2.shape = box
		shape2.position = Vector3(0, -13.0, 0)
		body.add_child(shape2)


# --- Plants -------------------------------------------------------------------

func _forest() -> void:
	var bark := _surface("dirt", 1.2, {"use_uv": true, "heat": 0.80, "tint": Color(0.62, 0.52, 0.45), "moss": 0.4})
	var trees := [
		_tree_mesh(7.5, 2.7, 6, 30, bark, _foliage_material("leaves", 0.10)),
		_tree_mesh(10.5, 3.3, 7, 30, bark, _foliage_material("leaves_b", 0.12)),
	]
	var bushes := [_bush_mesh(_foliage_material("leaves", 0.05)), _bush_mesh(_foliage_material("leaves_b", 0.05))]
	var trunks := StaticBody3D.new()
	add_child(trunks)
	# Groups of 150 m keep culling effective.
	var groups := {}
	var add := func(mesh: Mesh, xf: Transform3D) -> void:
		var key := [mesh, floori(xf.origin.x / 150.0), floori(xf.origin.z / 150.0)]
		if not groups.has(key):
			var list: Array[Transform3D] = []
			groups[key] = list
		groups[key].append(xf)
	for i in 5200:
		var p := Vector2(_rng.randf_range(-440.0, 440.0), _rng.randf_range(-440.0, 440.0))
		var tree := i % 3 != 0
		var woods := _noise.get_noise_2d(p.x * 0.012 + 200.0, p.y * 0.012)
		if tree and woods < 0.06 and _rng.randf() > 0.07 or not tree and woods < -0.1:
			continue
		var h := ground_height(p.x, p.y)
		if h < 0.8 or _paved(p.x, p.y) > 0.1 or not _is_free(p, 3.0 if tree else 1.0):
			continue
		if p.distance_to(Vector2(spawn_position.x, spawn_position.z - 20.0)) < 24.0 or tree and p.distance_to(VILLAGE) < 60.0 and _rng.randf() > 0.2:
			continue
		var steep := maxf(absf(ground_height(p.x + 2.0, p.y) - h), absf(ground_height(p.x, p.y + 2.0) - h))
		if steep > 1.7:
			continue
		var s := _rng.randf_range(0.8, 1.45) if tree else _rng.randf_range(0.6, 1.5)
		var xf := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * s), Vector3(p.x, h - 0.15, p.y))
		add.call((trees if tree else bushes)[_rng.randi() % 2], xf)
		if tree:
			var shape := CylinderShape3D.new()
			shape.radius = 0.24 * s
			shape.height = 5.0 * s
			var node := CollisionShape3D.new()
			node.shape = shape
			node.position = xf.origin + Vector3.UP * 2.5 * s
			trunks.add_child(node)
	for key: Array in groups:
		_scatter(key[0], groups[key])
