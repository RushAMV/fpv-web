class_name FpvPeople
extends Node3D

## Soldiers in and between the ruined blocks. They stand or patrol until they hear a drone:
## then they stop, search the sky, shade their eyes or point, and warn each other. Once it is
## near they fire a few bursts or sprint to the next cover, go down on one knee, reload and
## sneak on. They keep their eyes on it, even over the shoulder. Unarmed they only hide.
## The drone passes through them and blasts only frighten them: they are never targets.

const JOINTS := 14
const SEE := 45.0  # metres at which a visible drone is noticed
const HEAR := 11.0  # closer than this it is heard through walls
const TOO_CLOSE := 5.0  # nobody stands and shoots at a drone in their face
const MOST_FIRING := 4
const NEAR := 24.0  # the detailed model is used up to here
const EARSHOT := 75.0  # they stop and search the sky
const CALL := 16.0  # a warning carries this far
const RUN := 5.4
const WALK := 1.3
const SNEAK := 1.9
const GROUND := 260
const COVERS := 110  # places to hide behind something outdoors
const DASH := 18.0  # longest straight line over open ground
const MASK := 1

# The pose the model was sculpted in, see tools/make_soldier.py.
const HIP := Vector3(0.10, 0.96, 0.0)
const KNEE := Vector3(0.115, 0.51, -0.005)
const ANKLE := Vector3(0.125, 0.08, 0.01)
const SHOULDER := Vector3(0.19, 1.45, 0.0)
const ELBOW := Vector3(0.356, 1.212, 0.0)
const WRIST := Vector3(0.511, 0.991, 0.0)
const WAIST := Vector3(0.0, 1.10, 0.0)
const NECK := Vector3(0.0, 1.55, 0.0)
const PALM := 0.075  # from the wrist to the middle of the fist

var strike: FpvStrike  # fires their bullets
var armed: bool = true
var homes: Array[Dictionary] = []  # from FpvBlocks.home
var inside: int = 44
var outside: int = 18  # in pairs between the blocks
var most: int = 62
var people: Array[Dictionary] = []
var ready_to_run: bool = false

var _paths := AStar3D.new()
var _hides := {}  # storey -> ids of hiding places
var _members := {}  # storey -> all ids
var _open: Array[int] = []  # the "storeys" that are really areas of open ground
var _covers: Array[int] = []
var _ground: Array[int] = []  # the covers and the open spots that join them
var _wide := SphereShape3D.new()
var _todo: Array[Array] = []
var _wait: int = 3
var _rng := RandomNumberGenerator.new()
var _body := CapsuleShape3D.new()
var _tick: int = 0
var _rest: Array[Transform3D] = []  # undoes the sculpted pose, per joint
var _pose := PackedFloat32Array()
var _image: Image
var _texture: ImageTexture
var _near: MultiMesh
var _far: MultiMesh
var _firing: int = 0


func _ready() -> void:
	_rng.seed = 404
	_body.radius = 0.2
	_body.height = 1.35
	_wide.radius = 1.05
	_pose.resize(most * JOINTS * 12)
	_image = Image.create_empty(JOINTS * 3, most, false, Image.FORMAT_RGBAF)
	_texture = ImageTexture.create_from_image(_image)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/soldier.gdshader")
	mat.set_shader_parameter("poses", _texture)
	mat.set_shader_parameter("noise_tex", load("res://assets/tex/noise.png"))
	_near = _crowd("res://assets/soldier.res", mat)
	_far = _crowd("res://assets/soldier_far.res", mat)
	_rest = [Transform3D(Basis.IDENTITY, Vector3(0, HIP.y, 0)), Transform3D(Basis.IDENTITY, WAIST), Transform3D(Basis.IDENTITY, NECK)]
	for part: Array in [[HIP, KNEE], [KNEE, ANKLE], [ANKLE], [SHOULDER, ELBOW], [ELBOW, WRIST]]:
		for side: float in [-1.0, 1.0]:
			var mirror := Vector3(side, 1, 1)
			_rest.append(Transform3D(Basis.IDENTITY, part[0] * mirror) if part.size() == 1 else _bone(part[0] * mirror, part[1] * mirror, Vector3.BACK))
	_rest.append(Transform3D.IDENTITY)
	for k in _rest.size():
		_rest[k] = _rest[k].affine_inverse()
	for home in homes:
		for f: int in home["floors"]:
			if not (f == 0 and home["stilts"]):
				_todo.append([home, f])
	for i in 150:
		_todo.append([])  # look around outdoors


func _crowd(mesh: String, mat: Material) -> MultiMesh:
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_custom_data = true
	many.use_colors = true  # or the paint of the model is lost
	many.mesh = load(mesh)
	many.instance_count = most
	many.visible_instance_count = 0
	for i in most:
		many.set_instance_transform(i, Transform3D.IDENTITY)
		many.set_instance_color(i, Color.WHITE)
	var node := MultiMeshInstance3D.new()
	node.multimesh = many
	node.material_override = mat
	node.custom_aabb = AABB(Vector3.ONE * -2000.0, Vector3.ONE * 4000.0)
	node.layers = 2  # not worth drawing twice for the pond
	add_child(node)
	return many


## Runs a storey per tick, so nobody notices the map being explored.
func _physics_process(delta: float) -> void:
	if _wait > 0:
		_wait -= 1
		return
	if not _todo.is_empty():
		var next: Array = _todo.pop_front()
		if next.is_empty():
			_find_cover()
		else:
			_explore(next[0], next[1])
		if _todo.is_empty():
			_join_covers()
			_move_in()
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	_tick += 1
	# Half of them each tick: 60 steps a second is plenty.
	var view := cam.global_transform
	for i in range(_tick % 2, people.size(), 2):
		_think(people[i], i, view, delta * 2.0)
	_show(view)


# --- Finding the way ----------------------------------------------------------

func _explore(home: Dictionary, f: int) -> void:
	var key := _hides.size()
	var hides: Array[int] = []
	_hides[key] = hides
	var first := _paths.get_available_point_id()
	var y: float = f * FpvBlocks.STOREY
	var at := func(x: float, z: float) -> Vector3: return home["at"] + home["turn"] * Vector3(x, y, z)
	var middle := FpvBlocks.WIDTH * 0.5
	var hall: Array = []
	for door: Array in home["doors"]:
		if door[0] != f:
			continue
		var x: float = door[3]
		var side: float = -1.0 if door[2] == 0 else 1.0
		var step := _node(at.call(x, middle))
		if step < 0:
			continue
		hall.append([x, step])
		var inside := _node(at.call(x, middle + side * 2.1))
		if inside < 0 or not _link(step, inside):
			continue
		for spot: Vector2 in [Vector2(door[1] * FpvBlocks.BAY + 0.65, 2.0), Vector2((door[1] + 1) * FpvBlocks.BAY - 0.65, 2.0), Vector2((door[1] + 0.5) * FpvBlocks.BAY, 4.6)]:
			var id := _node(at.call(spot.x, middle + side * spot.y))
			if id >= 0 and _link(inside, id):
				hides.append(id)
	hall.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for i in range(1, hall.size()):
		_link(hall[i - 1][1], hall[i][1])
	_members[key] = Array(_paths.get_point_ids()).filter(func(id: int) -> bool: return id >= first)


## Tries a few random places around the blocks. Those next to something solid are cover, the
## others join them up.
func _find_cover() -> void:
	if homes.is_empty() or _ground.size() >= GROUND:
		return
	var world := get_parent() as FpvWorld
	var space := get_world_3d().direct_space_state
	for k in 5:
		var home := homes[_rng.randi() % homes.size()]
		var p: Vector3 = home["at"] + home["turn"] * Vector3(_rng.randf_range(-20.0, 20.0 + home["bays"] * FpvBlocks.BAY), 0.0, _rng.randf_range(-20.0, 20.0 + FpvBlocks.WIDTH))
		p.y = _floor_at(p, world.ground_height(p.x, p.z) + 1.0)
		if not _is_open(p, world) or _ground.any(func(id: int) -> bool: return _paths.get_point_position(id).distance_to(p) < 2.6):
			continue
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = _wide
		query.collision_mask = MASK
		query.transform.origin = p + Vector3.UP * 1.4
		var is_cover := not space.intersect_shape(query, 1).is_empty()
		if is_cover and _covers.size() >= COVERS:
			continue
		var id := _paths.get_available_point_id()
		_paths.add_point(id, p)
		for other in _ground:
			var q := _paths.get_point_position(other)
			if p.distance_to(q) < DASH and _paths.get_point_connections(other).size() < 9 and _paths.get_point_connections(id).size() < 9 and _is_way(p, q, world):
				_paths.connect_points(id, other)
		_ground.append(id)
		if is_cover:
			_covers.append(id)


func _floor_at(p: Vector3, from: float) -> float:
	var ground := (get_parent() as FpvWorld).ground_height(p.x, p.z)
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p.x, from, p.z), Vector3(p.x, from - 1.6, p.z), MASK))
	return ground if hit.is_empty() else maxf(ground, hit["position"].y)


## Dry ground with room for a person.
func _is_open(p: Vector3, world: FpvWorld) -> bool:
	if p.y < world.water_level + 0.06 or p.y > world.ground_height(p.x, p.z) + 0.5:
		return false
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _body
	query.collision_mask = MASK
	query.transform.origin = p + Vector3.UP * 1.12
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _is_way(a: Vector3, b: Vector3, world: FpvWorld) -> bool:
	var steps := ceili(a.distance_to(b) / 0.7)
	var last := a.y
	for i in range(1, steps + 1):
		var p := a.lerp(b, float(i) / steps)
		p.y = _floor_at(p, last + 0.8)
		if absf(p.y - last) > 0.45 or not _is_open(p, world):
			return false
		last = p.y
	return true


## Every group of places that can reach each other becomes an area of its own.
func _join_covers() -> void:
	var left := _ground.duplicate()
	while not left.is_empty():
		var group: Array[int] = [left.pop_back()]
		var k := 0
		while k < group.size():
			for id in _paths.get_point_connections(group[k]):
				if left.has(id):
					left.erase(id)
					group.append(id)
			k += 1
		var hides := group.filter(func(id: int) -> bool: return _covers.has(id))
		if hides.size() >= 5:
			var key := _hides.size()
			_open.append(key)
			_hides[key] = hides
			_members[key] = group


## The place on the same storey, or outdoors, that is closest to somebody.
func _nearest(person: Dictionary) -> int:
	var best: int = person["node"]
	var gap := INF
	for id: int in _members[person["storey"]]:
		var d := _paths.get_point_position(id).distance_squared_to(person["at"])
		if d < gap:
			gap = d
			best = id
	return best


func _node(p: Vector3) -> int:
	if not _can_stand(p):
		return -1
	var id := _paths.get_available_point_id()
	_paths.add_point(id, p)
	return id


func _link(a: int, b: int) -> bool:
	var from := _paths.get_point_position(a)
	var to := _paths.get_point_position(b)
	var steps := ceili(from.distance_to(to) / 0.4)
	for i in range(1, steps):
		if not _can_stand(from.lerp(to, float(i) / steps)):
			return false
	_paths.connect_points(a, b)
	return true


## There is a floor here and room for a person above it.
func _can_stand(p: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	if space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.3, p + Vector3.DOWN * 0.25, MASK)).is_empty():
		return false
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _body
	query.collision_mask = MASK
	query.transform.origin = p + Vector3.UP * 1.05
	return space.intersect_shape(query, 1).is_empty()


func _move_in() -> void:
	var storeys: Array = _hides.keys().filter(func(k: int) -> bool: return _hides[k].size() >= 3 and not _open.has(k))
	var mate := -1
	for i in most:
		if i < inside and storeys.is_empty() or i >= inside and _open.is_empty():
			continue
		var key: int = storeys[i % storeys.size()] if i < inside else _open[(i - inside) / 2 % _open.size()]
		var id: int = _hides[key][_rng.randi() % _hides[key].size()]
		if i >= inside:
			# Every second one starts next to the one before.
			if mate >= 0 and not _paths.get_point_connections(mate).is_empty():
				id = _paths.get_point_connections(mate)[0]
				mate = -1
			else:
				mate = id
		var person := {
			"at": _paths.get_point_position(id), "node": id, "storey": key, "yaw": _rng.randf() * TAU, "path": PackedVector3Array(),
			"state": "calm", "fear": 0.0, "wait": _rng.randf_range(0.5, 9.0), "phase": _rng.randf() * TAU, "low": 0.0, "speed": 0.0,
			"size": _rng.randf_range(0.95, 1.04), "pace": _rng.randf_range(0.88, 1.12), "light": 1.0, "dye": _rng.randf(),
			"stoop": 0.0, "scan": 0.0, "points": _rng.randf() < 0.35, "turn": 0.0, "nod": 0.0,
			"aim": 0.0, "rise": 0.0, "rounds": 0, "bursts": 0, "kick": 0.0, "lost": 0.0,
		}
		people.append(person)
	for i in people.size():
		_draw_person(people[i], i)
	ready_to_run = true


# --- Behaviour ----------------------------------------------------------------

func _sees(eye: Vector3, p: Vector3, height := 0.9) -> bool:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(eye, p + Vector3.UP * height, MASK)).is_empty()


## There is a drone in the air and they are allowed to shoot at it.
func _hostile() -> bool:
	return armed and strike != null and strike.can_be_shot()


## A blast nearby sends everybody running.
func scare(at: Vector3) -> void:
	for person in people:
		if person["at"].distance_to(at) < 60.0:
			if person["state"] == "fight":
				_firing = maxi(_firing - 1, 0)
				person["node"] = _nearest(person)
			person["fear"] = 9.0
			_flee(person, at)


func _think(person: Dictionary, i: int, view: Transform3D, delta: float) -> void:
	var eye := view.origin
	var here: Vector3 = person["at"]
	var far := here.distance_to(eye)
	if far > 130.0 and person["state"] == "calm":
		return
	person["fear"] = maxf(person["fear"] - delta, 0.0)
	if _tick / 2 % 12 == i % 12:
		var seen := far < SEE and _sees(eye, here)
		if seen or far < HEAR:
			person["fear"] = 7.0
		var hostile := _hostile()
		var may_fight := hostile and far < SEE and far > TOO_CLOSE and _firing < MOST_FIRING
		match person["state"]:
			"calm", "walk":
				if seen or far < HEAR:
					_spot(person, _rng.randf_range(0.25, 0.7))
					_warn(person)
				elif far < EARSHOT and person["fear"] <= 0.0 and _rng.randf() < 0.10:
					_spot(person, _rng.randf_range(1.6, 3.6))
			"spot":
				if seen and person["wait"] > 0.7:
					person["wait"] = _rng.randf_range(0.2, 0.6)
			"hide":
				if may_fight and person["wait"] <= 0.0 and _sees(eye, here, 1.45):
					_fight(person)
				elif seen and (not hostile or far < TOO_CLOSE):
					_flee(person, eye)
				elif seen and person["wait"] > 0.8:
					if _rng.randf() < 0.5:
						_flee(person, eye)  # find a better place to reload
					else:
						person["wait"] = 0.8
				elif hostile and person["wait"] <= 0.0 and far < SEE:
					_hunt(person, eye)
			"sneak":
				if may_fight and seen and _sees(eye, here, 1.45):
					_fight(person)
				elif seen and far < SEE * 0.6:
					person["state"] = "run"  # no point in being quiet now
			"fight":
				person["lost"] = 0.0 if _sees(eye, here, 1.45) else person["lost"] + 0.2
				if not hostile or far < TOO_CLOSE or person["lost"] > 1.0:
					_leave_fight(person, eye)
	match person["state"]:
		"run", "walk", "sneak":
			_step(person, delta)
		"spot":
			_search_sky(person, eye, delta)
		"fight":
			_shoot(person, eye, delta)
		"hide":
			person["wait"] -= delta
			if person["fear"] <= 0.0:
				person["state"] = "calm"
				person["wait"] = _rng.randf_range(1.5, 6.0)
		"calm":
			person["wait"] -= delta
			if person["wait"] <= 0.0:
				var spots: Array = _hides[person["storey"]]
				# Outdoors the next stop is one of the nearer ones.
				var to: int = spots[_rng.randi() % spots.size()]
				for k in (5 if _open.has(person["storey"]) else 0):
					var other: int = spots[_rng.randi() % spots.size()]
					if other != person["node"] and _paths.get_point_position(other).distance_to(here) < _paths.get_point_position(to).distance_to(here):
						to = other
				_go(person, to, "walk")
	person["speed"] = move_toward(person["speed"], {"run": RUN, "walk": WALK, "sneak": SNEAK}.get(person["state"], 0.0) * person["pace"], delta * 14.0)
	person["aim"] = move_toward(person["aim"], 1.0 if person["state"] == "fight" else 0.0, delta * 4.0)
	person["kick"] = move_toward(person["kick"], 0.0, delta * 9.0)
	var down: bool = person["state"] == "hide"
	person["low"] = move_toward(person["low"], 1.0 if down else 0.0, delta * (4.2 if down else 2.2))  # drops fast, gets up slower
	person["stoop"] = move_toward(person["stoop"], {"sneak": 1.0, "run": 0.22}.get(person["state"], 0.0), delta * 3.0)
	person["scan"] = move_toward(person["scan"], 1.0 if person["state"] == "spot" and person["wait"] > 0.0 else 0.0, delta * 3.2)
	# Eyes on the drone, over the shoulder if need be.
	var aware: bool = person["fear"] > 0.0 or person["state"] == "spot"
	var gaze := eye - here - Vector3.UP * 1.6
	var side := angle_difference(person["yaw"], atan2(-gaze.x, -gaze.z)) if aware else sin(person["phase"] * 0.21 + i) * 0.5
	var glance: bool = not aware or person["state"] != "run" or sin(person["phase"] * 0.33 + i) > 0.2
	person["turn"] = lerpf(person["turn"], clampf(side, -1.2, 1.2) if glance and absf(side) < 2.5 else 0.0, 1.0 - exp(-delta * 6.0))
	person["nod"] = lerpf(person["nod"], clampf(atan2(gaze.y, Vector2(gaze.x, gaze.z).length()), -0.35, 0.8) if aware and glance else 0.0, 1.0 - exp(-delta * 6.0))
	person["phase"] += delta * (3.4 + person["speed"] * 1.75) if person["speed"] > 0.05 else delta * 1.6
	# Poses are the costly part, so skip those nobody can see change.
	var ahead := (here - eye).dot(-view.basis.z) > -2.0
	var still: bool = person["speed"] < 0.05 and (person["low"] == 0.0 or person["low"] == 1.0) and person["state"] not in ["fight", "spot"] and person["aim"] == 0.0 and person["scan"] == 0.0
	var every := 1 if not still and ahead and far < 40.0 else (3 if not still and ahead else 12)
	if (_tick / 2 + i) % every == 0:
		_draw_person(person, i)


## Stops and looks for the drone for a moment.
func _spot(person: Dictionary, time: float) -> void:
	person["path"] = PackedVector3Array()
	person["node"] = _nearest(person)
	person["state"] = "spot"
	person["wait"] = time


## Calls out to the others, who react a little later.
func _warn(person: Dictionary) -> void:
	for other in people:
		if other != person and other["state"] in ["calm", "walk"] and other["at"].distance_to(person["at"]) < CALL:
			_spot(other, _rng.randf_range(0.6, 1.5))
			other["fear"] = 6.0


func _search_sky(person: Dictionary, eye: Vector3, delta: float) -> void:
	var to := eye - person["at"] - Vector3.UP * 1.5 as Vector3
	person["yaw"] = lerp_angle(person["yaw"], atan2(-to.x, -to.z), 1.0 - exp(-delta * 4.5))
	person["rise"] = lerpf(person["rise"], clampf(atan2(to.y, Vector2(to.x, to.z).length()), -0.5, 1.1), 1.0 - exp(-delta * 5.0))
	person["wait"] -= delta
	if person["wait"] > 0.0:
		return
	var far := to.length()
	if person["fear"] <= 0.0:
		# Only heard it: move on to somewhere safer, quietly.
		person["fear"] = 3.0
		_flee(person, eye, "sneak")
	elif _hostile() and far < SEE and far > TOO_CLOSE and _firing < MOST_FIRING and _rng.randf() < 0.75 and _sees(eye, person["at"], 1.45):
		_fight(person)
	else:
		_flee(person, eye)


func _fight(person: Dictionary) -> void:
	# Stop at a safe place: the next corner of the way, not somewhere between two.
	person["path"] = PackedVector3Array()
	person["state"] = "fight"
	person["wait"] = _rng.randf_range(0.45, 1.1)  # time to react
	person["rounds"] = _rng.randi_range(3, 5)
	person["bursts"] = _rng.randi_range(2, 3)
	person["lost"] = 0.0
	_firing += 1


func _leave_fight(person: Dictionary, eye: Vector3) -> void:
	_firing = maxi(_firing - 1, 0)
	person["state"] = "calm"
	person["node"] = _nearest(person)
	_flee(person, eye)


## Keeps the rifle on the drone and fires short bursts.
func _shoot(person: Dictionary, eye: Vector3, delta: float) -> void:
	var chest: Vector3 = person["at"] + Vector3.UP * 1.45
	var to := strike.lead(chest) - chest if strike != null else eye - chest
	person["yaw"] = lerp_angle(person["yaw"], atan2(-to.x, -to.z), 1.0 - exp(-delta * 9.0))
	person["rise"] = lerpf(person["rise"], clampf(atan2(to.y, Vector2(to.x, to.z).length()), -1.0, 1.15), 1.0 - exp(-delta * 9.0))
	person["wait"] -= delta
	if person["wait"] > 0.0 or person["aim"] < 1.0 or not _hostile():
		return
	if absf(angle_difference(person["yaw"], atan2(-to.x, -to.z))) > 0.15:
		return
	var forward := Vector3(-sin(person["yaw"]) * cos(person["rise"]), sin(person["rise"]), -cos(person["yaw"]) * cos(person["rise"]))
	var right := Vector3(cos(person["yaw"]), 0.0, -sin(person["yaw"]))
	strike.rifle_shot(chest + right * 0.09 + forward * 0.85, chest + to)
	person["kick"] = 1.0
	person["rounds"] -= 1
	person["wait"] = 0.1
	if person["rounds"] <= 0:
		person["bursts"] -= 1
		person["rounds"] = _rng.randi_range(3, 5)
		person["wait"] = _rng.randf_range(0.7, 1.5)
		if person["bursts"] <= 0:
			_leave_fight(person, eye)
			person["wait"] = _rng.randf_range(2.0, 4.5)  # reloading


## Looks for a place on this storey with a view of the drone.
func _hunt(person: Dictionary, eye: Vector3) -> void:
	var spots: Array = _hides[person["storey"]]
	person["wait"] = _rng.randf_range(0.8, 2.0)
	for k in 5:
		var id: int = spots[_rng.randi() % spots.size()]
		if id != person["node"] and _sees(eye, _paths.get_point_position(id), 1.45):
			_go(person, id, "sneak")
			return


## Picks the hiding place that is out of sight, far from the drone and quick to reach.
func _flee(person: Dictionary, eye: Vector3, how := "run") -> void:
	var spots: Array = _hides[person["storey"]]
	var taken := {}
	for other in people:
		if other != person:
			taken[other.get("goal", other["node"])] = true
	var best := -1
	var best_score := -INF
	for k in (40 if _open.has(person["storey"]) else 14):
		var id: int = spots[_rng.randi() % spots.size()]
		if id == person["node"] or taken.has(id):
			continue
		var p := _paths.get_point_position(id)
		var score := minf(p.distance_to(eye), 16.0) - 0.9 * p.distance_to(person["at"])
		if not _sees(eye, p):
			score += 16.0
		if score > best_score:
			best_score = score
			best = id
	if best < 0 or not _go(person, best, how):
		person["state"] = "hide"
		person["wait"] = _rng.randf_range(0.5, 2.0)


func _go(person: Dictionary, id: int, how: String) -> bool:
	# Half way along a path the next stop is the safe place to turn around.
	var from: int = person["node"]
	var route := _paths.get_point_path(from, id)
	if route.is_empty():
		person["wait"] = _rng.randf_range(2.0, 6.0)
		return false
	if person["path"].is_empty():
		route.remove_at(0)
	person["path"] = route
	person["goal"] = id
	person["state"] = how
	return true


func _step(person: Dictionary, delta: float) -> void:
	var path: PackedVector3Array = person["path"]
	var left: float = person["speed"] * delta
	while left > 0.0 and not path.is_empty():
		var to := path[0] - person["at"] as Vector3
		var d := to.length()
		if d > 0.01:
			person["yaw"] = lerp_angle(person["yaw"], atan2(-to.x, -to.z), 1.0 - exp(-delta * 11.0))
		if d > left:
			person["at"] += to / d * left
			break
		person["at"] = path[0]
		person["node"] = _nearest(person)
		path.remove_at(0)
		left -= d
	person["path"] = path
	if _open.has(person["storey"]):
		person["at"].y = lerpf(person["at"].y, _floor_at(person["at"], person["at"].y + 0.8), 1.0 - exp(-delta * 14.0))
	if path.is_empty():
		person["state"] = "hide" if person["fear"] > 0.0 else "calm"
		person["wait"] = _rng.randf_range(0.4, 1.6) if person["fear"] > 0.0 else _rng.randf_range(3.0, 12.0)


# --- Drawing ------------------------------------------------------------------

## A joint at a whose limb points to b. back is the side the elbow or heel is on.
func _bone(a: Vector3, b: Vector3, back: Vector3) -> Transform3D:
	var y := (a - b).normalized()
	var z := (back - y * back.dot(y)).normalized()
	return Transform3D(Basis(y.cross(z), y, z), a)


func _put(i: int, joint: int, xf: Transform3D) -> void:
	var m := xf * _rest[joint]
	var k := (i * JOINTS + joint) * 12
	var x := m.basis.x
	var y := m.basis.y
	var z := m.basis.z
	var o := m.origin
	_pose[k] = x.x
	_pose[k + 1] = y.x
	_pose[k + 2] = z.x
	_pose[k + 3] = o.x
	_pose[k + 4] = x.y
	_pose[k + 5] = y.y
	_pose[k + 6] = z.y
	_pose[k + 7] = o.y
	_pose[k + 8] = x.z
	_pose[k + 9] = y.z
	_pose[k + 10] = z.z
	_pose[k + 11] = o.z


## Hands the poses to the shader and picks a model for everybody in range.
func _show(view: Transform3D) -> void:
	_image.set_data(JOINTS * 3, most, false, Image.FORMAT_RGBAF, _pose.to_byte_array())
	_texture.update(_image)
	var near := 0
	var far := 0
	for i in people.size():
		var person := people[i]
		var to: Vector3 = person["at"] - view.origin
		var distance := to.length()
		if distance > 170.0 or distance > 14.0 and to.dot(-view.basis.z) < 0.0:
			continue
		var data := Color(i, person["light"], person["dye"], 0.0)
		if distance < NEAR:
			_near.set_instance_custom_data(near, data)
			near += 1
		else:
			_far.set_instance_custom_data(far, data)
			far += 1
	_near.visible_instance_count = near
	_far.visible_instance_count = far


func _draw_person(person: Dictionary, i: int) -> void:
	var speed: float = person["speed"]
	var hurry := clampf(speed / RUN, 0.0, 1.0)
	var low: float = person["low"]
	var aim: float = smoothstep(0.0, 1.0, person["aim"])
	var rise: float = person["rise"]
	var swing := sin(person["phase"])
	var stride := lerpf(0.42, 0.95, hurry) * clampf(speed, 0.0, 1.0)
	var stoop: float = person["stoop"]
	var scan: float = smoothstep(0.0, 1.0, person["scan"])
	var lean := lerpf(0.03, 0.26, hurry) + low * 0.22 + aim * 0.10 + stoop * 0.55
	# Legs, measured from the hips: running, or down on the right knee.
	var legs := []
	var bottom := 0.0
	for s: float in [-1.0, 1.0]:
		var thigh := 0.04 + 0.14 * hurry + stride * swing * s - 0.16 * aim * s
		var fold := 0.10 + stride * 1.45 * maxf(0.0, cos(person["phase"]) * s) + 0.25 * hurry + 1.05 * stoop
		thigh += 0.62 * stoop
		thigh = lerpf(thigh, 1.42 if s < 0.0 else 0.10, low)
		fold = lerpf(fold, 1.42 if s < 0.0 else 1.62, low)
		var shin := thigh - fold
		var hip := Vector3(HIP.x * s, 0.0, 0.0)
		var knee := hip + Vector3(0.015 * s, -cos(thigh) * 0.45, -sin(thigh) * 0.45)
		var ankle := knee + Vector3(0.010 * s, -cos(shin) * 0.43, -sin(shin) * 0.43)
		legs.append([hip, knee, ankle, minf(shin, 0.0) * 0.8, thigh, shin])
		bottom = minf(bottom, minf(ankle.y - ANKLE.y, knee.y - 0.075))
	var root := Transform3D(Basis(Vector3.UP, person["yaw"]).scaled(Vector3.ONE * person["size"]), person["at"])
	root = root * Transform3D(Basis.IDENTITY, Vector3(0.0, -bottom, 0.0))
	var hips := root * Transform3D(Basis(Vector3.RIGHT, -lean * 0.4), Vector3.ZERO)
	_put(i, 0, hips)
	var twist := -0.42 * aim + 0.22 * swing * stride
	var body := Transform3D(Basis(Vector3.RIGHT, -lean * 0.4), Vector3.ZERO) * Transform3D(Basis(Vector3.RIGHT, -lean * 0.6 + aim * rise * 0.45) * Basis(Vector3.UP, twist), Vector3(0, WAIST.y - HIP.y, 0))
	_put(i, 1, root * body)
	var neck := body * (NECK - WAIST)
	var gaze := Basis(Vector3.UP, lerpf(person["turn"], -0.10, aim)) * Basis(Vector3.RIGHT, lerpf(-lean * 0.35 + float(person["nod"]), rise * 0.8 - 0.10, aim)) * Basis(Vector3.BACK, -0.16 * aim)
	_put(i, 2, root * Transform3D(gaze, neck + Vector3(0.025, 0.0, -0.03) * aim))
	for k in 2:
		var leg: Array = legs[k]
		_put(i, 3 + k, root * _bone(leg[0], leg[1], Vector3(0.0, -sin(leg[4]), cos(leg[4]))))
		_put(i, 5 + k, root * _bone(leg[1], leg[2], Vector3(0.0, -sin(leg[5]), cos(leg[5]))))
		_put(i, 7 + k, root * Transform3D(Basis(Vector3.RIGHT, leg[3]), leg[2]))
	# The rifle: across the chest, or in the shoulder and on the drone.
	var across := body * Transform3D(Basis.looking_at(Vector3(-0.66, -0.36 + 0.05 * swing * stride, -0.66), Vector3(-0.15, 1.0, -0.1)), Vector3(0.14, 0.10 + 0.015 * swing * stride, -0.23))
	var gun := across
	if aim > 0.0:
		var along := Basis(Vector3.RIGHT, rise)
		var butt := body * Vector3(0.115, 0.405, -0.075)
		var shouldered := Transform3D(along, butt + along * Vector3(0.0, -0.036, -0.32 + 0.022 * float(person["kick"])))
		gun = across.interpolate_with(shouldered, aim)
	_put(i, 13, root * gun)
	var left := gun * Vector3(-0.012, 0.022, -0.235)
	if scan > 0.0:
		# The free hand shades the eyes, or shows the others where it is.
		var brow := neck + gaze * Vector3(-0.045, 0.185, -0.135)
		if person["points"]:
			brow = body * (SHOULDER * Vector3(-1, 1, 1) - WAIST) + Vector3(0.10, sin(rise), -cos(rise)) * 0.62
		left = left.lerp(brow, scan)
	_arm(i, 0, -1.0, root, body, left, Vector3(-0.75, -0.9 + 0.7 * scan, 0.1))
	_arm(i, 1, 1.0, root, body, gun * Vector3(0.012, -0.012, 0.018), Vector3(0.75, -0.75, 0.35))
	person["light"] = (get_parent() as FpvWorld).people_light(person["at"] + Vector3.UP)


## Bends an arm so that the fist ends up at grip.
func _arm(i: int, k: int, s: float, root: Transform3D, body: Transform3D, grip: Vector3, out: Vector3) -> void:
	var shoulder := body * (SHOULDER * Vector3(s, 1, 1) - WAIST)
	var upper := SHOULDER.distance_to(ELBOW)
	var fore := ELBOW.distance_to(WRIST) + PALM
	var to := grip - shoulder
	var reach := clampf(to.length(), 0.12, upper + fore - 0.004)
	var line := to.normalized()
	var pole := (out - line * out.dot(line)).normalized()
	var along := (upper * upper - fore * fore + reach * reach) / (2.0 * reach)
	var elbow := shoulder + line * along + pole * sqrt(maxf(upper * upper - along * along, 0.0))
	_put(i, 9 + k, root * _bone(shoulder, elbow, pole))
	_put(i, 11 + k, root * _bone(elbow, shoulder + line * reach, pole))
