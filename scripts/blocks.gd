class_name FpvBlocks
extends RefCounted

## Ruined post-war housing blocks: rooms on both sides of a corridor, wooden windows,
## stucco bands, balconies and collapsed corners. Every room can be flown through.

const BAY := 4.5
const ROOM := 5.0
const HALLWAY := 2.5
const WIDTH := ROOM * 2.0 + HALLWAY
const STOREY := 3.3
const SLAB := 0.28
const SILL := 0.85
const HEAD := 2.75  # top of the windows; the stucco band starts here

var _rng := RandomNumberGenerator.new()
var _kits := {}
var _at: Vector3
var _turn: Basis
var _bites: Array[Vector4] = []  # collapsed parts: centre and radius
var _materials := {}


func _init(materials: Dictionary, seed_value: int) -> void:
	_materials = materials
	_rng.seed = seed_value


## Footprint of a block on the ground.
static func footprint(spec: Dictionary) -> Rect2:
	var long: float = spec["bays"] * BAY
	return Rect2(spec["at"], Vector2(WIDTH, long) if spec.get("turned", false) else Vector2(long, WIDTH))


## spec: at (corner), turned (long side along z), bays, floors, stilts, bites.
func build(parent: Node3D, spec: Dictionary) -> void:
	for name: String in _materials:
		_kits[name] = MeshKit.new()
	var corner: Vector2 = spec["at"]
	_at = Vector3(corner.x, 0.0, corner.y)
	_turn = Basis.IDENTITY
	if spec.get("turned", false):  # local x runs along world z
		_turn = Basis(Vector3.UP, -PI * 0.5)
		_at.x += WIDTH
	var bays: int = spec["bays"]
	var floors: int = spec["floors"]
	var stilts: bool = spec.get("stilts", false)
	_bites.clear()
	for b: Vector4 in spec.get("bites", []):
		_bites.append(b)
	var stairs := bays / 2
	for f in floors:
		var y := f * STOREY
		_storey_slab(bays, y + STOREY, f == floors - 1, stairs)
		for i in bays + 1:
			_partition(i, bays, y, f == 0 and stilts)
		for i in bays:
			if i == stairs:
				_stair_flight(i, y, f == floors - 1)
			for side in 2:
				if f == 0 and stilts and (i + side) % 5 != 0:
					continue
				_facade(i, side, y, f, floors)
				_corridor_wall(i, side, y)
			_litter(i, y, f == 0 and stilts)
		for end in 2:
			_end_wall(end, bays, y, f == 0 and stilts)
	_roof(bays, floors * STOREY)
	for b in _bites:
		_rubble_heap(Vector3(b.x, 0.0, b.z), b.w)
	for name: String in _kits:
		_kits[name].commit(parent, _materials[name], name != "glass")
	_kits.clear()


func _put(kit: String, center: Vector3, size: Vector3, solid := true, tilt := Basis.IDENTITY, tone := 1.0) -> bool:
	for b in _bites:
		if center.distance_to(Vector3(b.x, b.y, b.z)) < b.w * _rng.randf_range(0.86, 1.06):
			return false
	var v := _rng.randf_range(0.90, 1.05) * tone
	_kits[kit].box(_at + _turn * center, size, Color(v, v, v, 1.0), _turn * tilt, solid)
	return true


func _storey_slab(bays: int, top: float, is_roof: bool, stairs: int) -> void:
	for i in bays:
		for strip in 3:
			var depth: float = [ROOM, HALLWAY, ROOM][strip]
			var z: float = [ROOM * 0.5, ROOM + HALLWAY * 0.5, ROOM * 1.5 + HALLWAY][strip]
			if i == stairs and strip == 0 and not is_roof:
				continue
			var hole := _rng.randf() < (0.13 if is_roof else 0.09) and strip != 1
			var x := (i + 0.5) * BAY
			if not hole:
				if not _put("cast", Vector3(x, top - SLAB * 0.5, z), Vector3(BAY, SLAB, depth)):
					_bars(Vector3(x, top - 0.15, z), depth)
				continue
			# A ragged hole: a rim is left standing, with bars reaching across.
			var w := _rng.randf_range(0.7, 1.3)
			_put("cast", Vector3(x - BAY * 0.5 + w * 0.5, top - SLAB * 0.5, z), Vector3(w, SLAB, depth))
			_put("cast", Vector3(x + BAY * 0.5 - w * 0.35, top - SLAB * 0.5, z), Vector3(w * 0.7, SLAB, depth))
			_put("cast", Vector3(x, top - SLAB * 0.5, z - depth * 0.5 + 0.35), Vector3(BAY - w * 1.7, SLAB, 0.7))
			_bars(Vector3(x, top - 0.15, z), depth)
			# The missing piece hangs into the room below.
			if _rng.randf() < 0.6:
				_put("cast", Vector3(x + 0.6, top - 1.5, z), Vector3(1.9, 0.22, 2.0), true, Basis(Vector3.BACK, _rng.randf_range(0.8, 1.2)))


func _bars(at: Vector3, depth: float) -> void:
	for i in 6:
		var z := at.z + _rng.randf_range(-0.45, 0.45) * depth
		var s := -1.0 if i % 2 == 0 else 1.0
		var length := _rng.randf_range(0.7, 1.9)
		var tilt := Basis(Vector3.BACK, s * _rng.randf_range(0.0, 0.7)) * Basis(Vector3.UP, _rng.randf_range(-0.2, 0.2))
		_kits["rust"].box(_at + _turn * Vector3(at.x + s * (BAY * 0.5 - length * 0.45), at.y - _rng.randf_range(0.0, 0.35), z), Vector3(length, 0.03, 0.03), Color(0.62, 0.5, 0.44), _turn * tilt, false)


## Cross walls between rooms, columns at the facade.
func _partition(i: int, bays: int, y: float, open_floor: bool) -> void:
	var x := i * BAY
	for z: float in [0.2, WIDTH - 0.2]:
		_put("cast" if open_floor else "plaster", Vector3(clampf(x, 0.2, bays * BAY - 0.2), y + (STOREY - SLAB) * 0.5, z), Vector3(0.42, STOREY - SLAB, 0.42))
	if i == 0 or i == bays or open_floor:
		return
	for side in 2:
		var z0 := 0.4 if side == 0 else ROOM + HALLWAY
		var roll := _rng.randf()
		var h := STOREY - SLAB
		if roll < 0.52:
			_put("plaster", Vector3(x, y + h * 0.5, z0 + (ROOM - 0.4) * 0.5), Vector3(0.16, h, ROOM - 0.4))
		elif roll < 0.80:
			# Knocked through: jagged stubs around a hole big enough to fly.
			var gap := _rng.randf_range(1.5, 2.2)
			var a := _rng.randf_range(0.6, ROOM - 0.8 - gap)
			_put("plaster", Vector3(x, y + h * 0.5, z0 + a * 0.5), Vector3(0.16, h, a))
			var rest := ROOM - 0.4 - a - gap
			if rest > 0.2:
				_put("plaster", Vector3(x, y + h * 0.5, z0 + a + gap + rest * 0.5), Vector3(0.16, h, rest))
			_put("brick", Vector3(x, y + 0.22, z0 + a + gap * 0.5), Vector3(0.18, 0.44, gap * 0.7), true)
			_put("plaster", Vector3(x, y + h - 0.2, z0 + a + gap * 0.5), Vector3(0.16, 0.4, gap))


func _corridor_wall(i: int, side: int, y: float) -> void:
	if _rng.randf() < 0.16:
		return
	var z := ROOM if side == 0 else ROOM + HALLWAY
	var x := i * BAY
	var h := STOREY - SLAB
	var door := 1.15 if _rng.randf() < 0.7 else 2.0
	var a := _rng.randf_range(0.5, BAY - door - 0.5)
	_put("plaster", Vector3(x + a * 0.5, y + h * 0.5, z), Vector3(a, h, 0.16))
	_put("plaster", Vector3(x + (a + door + BAY) * 0.5, y + h * 0.5, z), Vector3(BAY - a - door, h, 0.16))
	_put("plaster", Vector3(x + a + door * 0.5, y + (2.3 + h) * 0.5, z), Vector3(door, h - 2.3, 0.16))
	for s: float in [0.0, door]:
		_put("wood", Vector3(x + a + s, y + 1.15, z), Vector3(0.09, 2.3, 0.22), false)
	if door < 1.5 and _rng.randf() < 0.3:  # a door still hangs, half open
		var swing := Basis(Vector3.UP, _rng.randf_range(0.9, 1.6))
		_put("wood", Vector3(x + a, y + 1.12, z) + swing * Vector3(0.5, 0.0, 0.0), Vector3(1.0, 2.2, 0.05), true, swing)


func _facade(i: int, side: int, y: float, f: int, floors: int) -> void:
	var z := 0.15 if side == 0 else WIDTH - 0.15
	var out := -1.0 if side == 0 else 1.0
	var x := (i + 0.5) * BAY
	# Stucco band over the slab, proud of the wall.
	_put("stucco", Vector3(x, y + 3.2, z + out * 0.12), Vector3(BAY, 0.9, 0.36))
	if f == 0:
		_put("stucco", Vector3(x, y + 0.2, z + out * 0.08), Vector3(BAY, 0.4, 0.34))
	var roll := _rng.randf()
	if roll < 0.10:  # blown out completely
		_put("brick", Vector3(x - 1.4, y + 0.6, z), Vector3(1.3, 0.8, 0.26))
		return
	if roll < 0.20:
		_put("plaster", Vector3(x, y + HEAD * 0.5, z), Vector3(BAY - 0.4, HEAD, 0.28))
		return
	var balcony := f > 0 and roll > 0.82
	var width := 3.2 if roll > 0.42 else 1.75
	var sill := 0.12 if balcony else SILL
	var pier := (BAY - 0.4 - width) * 0.5
	for s: float in [-1.0, 1.0]:
		_put("plaster", Vector3(x + s * (width + pier) * 0.5, y + HEAD * 0.5, z), Vector3(pier, HEAD, 0.28))
	if not balcony:
		_put("plaster", Vector3(x, y + sill * 0.5, z), Vector3(width, sill, 0.26))
		_put("cast", Vector3(x, y + sill + 0.03, z + out * 0.16), Vector3(width + 0.16, 0.07, 0.2), false)
		if _rng.randf() < 0.45:  # radiator under the window
			for k in 9:
				_put("rust", Vector3(x - 0.5 + k * 0.12, y + 0.42, z - out * 0.24), Vector3(0.07, 0.6, 0.12), false, Basis.IDENTITY, 1.25)
	_window(x, y, z, width, sill, out)
	if balcony:
		_balcony(x, y, z, out)
	elif _rng.randf() < 0.07 and f < floors:
		_put("rust", Vector3(x + 1.0, y + 0.3, z + out * 0.45), Vector3(0.85, 0.6, 0.4), true, Basis.IDENTITY, 1.7)


## A wooden casement window; every leaf is glazed, boarded up, hanging or gone.
func _window(x: float, y: float, z: float, width: float, sill: float, out: float) -> void:
	if _rng.randf() < 0.14:
		return
	var h := HEAD - sill
	var leaves := 3 if width > 2.0 else 2
	var leaf := width / leaves
	var mid := y + sill + h * 0.5
	_put("wood", Vector3(x, y + sill + 0.06, z), Vector3(width, 0.12, 0.2), false)
	_put("wood", Vector3(x, y + HEAD - 0.06, z), Vector3(width, 0.12, 0.2), false)
	for k in leaves + 1:
		_put("wood", Vector3(x - width * 0.5 + k * leaf, mid, z), Vector3(0.11, h, 0.18), false)
	for k in leaves:
		var cx := x - width * 0.5 + (k + 0.5) * leaf
		var roll := _rng.randf()
		if roll < 0.44:
			continue  # empty: fly through
		if roll < 0.55:  # boarded up
			for b in 5:
				if _rng.randf() < 0.8:
					_put("wood", Vector3(cx, y + sill + 0.25 + b * h / 5.0, z + out * 0.1), Vector3(leaf * 1.05, 0.24, 0.04), false, Basis(Vector3.BACK, _rng.randf_range(-0.09, 0.09)))
			_block(Vector3(cx, mid, z), Vector3(leaf, h, 0.12))
			continue
		var open := roll > 0.86
		var hinge := cx - leaf * 0.5
		var swing := Basis(Vector3.UP, -out * _rng.randf_range(0.7, 1.7)) if open else Basis.IDENTITY
		var place := func(lx: float, ly: float, size: Vector3, kit: String) -> void:
			_put(kit, Vector3(hinge, mid + ly, z) + swing * Vector3(lx, 0.0, 0.0), size, false, swing)
		for e: float in [0.08, leaf - 0.08]:
			place.call(e, 0.0, Vector3(0.07, h - 0.24, 0.06), "wood")
		for e: float in [-h * 0.5 + 0.15, h * 0.16, h * 0.5 - 0.15]:
			place.call(leaf * 0.5, e, Vector3(leaf - 0.14, 0.07, 0.06), "wood")
		if _rng.randf() < 0.55:
			place.call(leaf * 0.5, -h * 0.16, Vector3(leaf - 0.2, h * 0.58, 0.015), "glass")
		if not open:
			_block(Vector3(cx, mid, z), Vector3(leaf, h, 0.1))


## Collider without a mesh, for grilles and glass.
func _block(center: Vector3, size: Vector3) -> void:
	for b in _bites:
		if center.distance_to(Vector3(b.x, b.y, b.z)) < b.w:
			return
	var shape := BoxShape3D.new()
	shape.size = size
	_kits["wood"]._add_shape(shape, Transform3D(_turn, _at + _turn * center))


func _balcony(x: float, y: float, z: float, out: float) -> void:
	var deep := 1.3
	if not _put("cast", Vector3(x, y - 0.1, z + out * (deep * 0.5 + 0.1)), Vector3(3.5, 0.18, deep)):
		return
	var edge := z + out * (deep + 0.05)
	if _rng.randf() < 0.4:
		_put("stucco", Vector3(x, y + 0.5, edge), Vector3(3.5, 1.0, 0.1))
		return
	for h: float in [0.5, 1.02]:
		_put("rust", Vector3(x, y + h, edge), Vector3(3.5, 0.05, 0.05), false)
	for k in 12:
		if _rng.randf() < 0.85:
			_put("rust", Vector3(x - 1.7 + k * 0.31, y + 0.5, edge), Vector3(0.03, 1.02, 0.03), false, Basis(Vector3.BACK, _rng.randfn(0.0, 0.05)))
	_block(Vector3(x, y + 0.5, edge), Vector3(3.5, 1.0, 0.08))


## Gable ends are blank, with the corridor window knocked out.
func _end_wall(end: int, bays: int, y: float, open_floor: bool) -> void:
	var x := 0.14 if end == 0 else bays * BAY - 0.14
	var out := -1.0 if end == 0 else 1.0
	_put("stucco", Vector3(x + out * 0.1, y + 3.2, WIDTH * 0.5), Vector3(0.36, 0.9, WIDTH + 0.5))
	if open_floor:
		return
	for part in 2:
		for half in 2:  # in pieces, so a collapse can eat into them
			var z := (ROOM + 0.2) * (0.25 + half * 0.5)
			_put("plaster", Vector3(x, y + HEAD * 0.5, z if part == 0 else WIDTH - z), Vector3(0.28, HEAD, (ROOM + 0.2) * 0.5))
	if _rng.randf() < 0.4:
		_put("brick", Vector3(x, y + 0.45, WIDTH * 0.5), Vector3(0.24, 0.9, HALLWAY - 0.4))


func _stair_flight(i: int, y: float, last: bool) -> void:
	if last:
		return
	var x := i * BAY + 0.9
	var slope := atan2(STOREY * 0.5, 3.0)
	var run := sqrt(9.0 + STOREY * STOREY * 0.25)
	_put("cast", Vector3(x, y + STOREY * 0.25, 2.5), Vector3(1.4, 0.2, run), true, Basis(Vector3.RIGHT, slope))
	_put("cast", Vector3(x + 1.6, y + STOREY * 0.75, 2.5), Vector3(1.4, 0.2, run), true, Basis(Vector3.RIGHT, -slope))
	_put("cast", Vector3(x + 0.8, y + STOREY * 0.5, 0.75), Vector3(3.1, 0.2, 0.9))
	for k in 10:
		var t := (k + 0.5) / 10.0
		_put("cast", Vector3(x, y + STOREY * 0.5 * t + 0.09, 4.0 - 3.0 * t), Vector3(1.4, 0.17, 0.3), false)
		_put("cast", Vector3(x + 1.6, y + STOREY * (0.5 + 0.5 * t) + 0.09, 1.0 + 3.0 * t), Vector3(1.4, 0.17, 0.3), false)


## Plaster lumps, planks and furniture left on the floors.
func _litter(i: int, y: float, open_floor: bool) -> void:
	for k in 9:
		var s := _rng.randf_range(0.08, 0.42)
		var p := Vector3((i + _rng.randf()) * BAY, y + s * 0.2, _rng.randf_range(0.5, WIDTH - 0.5))
		_put("plaster" if k % 3 else "brick", p, Vector3(s, s * 0.45, s * _rng.randf_range(0.6, 1.4)), false, Basis.from_euler(Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf() * TAU, _rng.randf_range(-0.3, 0.3))), 0.82)
	for k in 2:
		var p := Vector3((i + _rng.randf()) * BAY, y + 0.05, _rng.randf_range(1.0, WIDTH - 1.0))
		_put("wood", p, Vector3(0.18, 0.05, _rng.randf_range(1.0, 2.4)), false, Basis(Vector3.UP, _rng.randf() * TAU))
	if open_floor:
		return
	if _rng.randf() < 0.35:  # wardrobe or cabinet, some toppled
		var fallen := _rng.randf() < 0.4
		var tilt := Basis(Vector3.UP, _rng.randf_range(-0.4, 0.4)) * (Basis(Vector3.RIGHT, PI * 0.5) if fallen else Basis.IDENTITY)
		_put("wood", Vector3((i + 0.4) * BAY, y + (0.3 if fallen else 0.9), 1.6 if _rng.randf() < 0.5 else WIDTH - 1.6), Vector3(1.0, 1.8, 0.55), true, tilt, 0.8)


func _roof(bays: int, top: float) -> void:
	var length := bays * BAY
	for i in bays:
		for z: float in [0.02, WIDTH - 0.02]:
			if _rng.randf() < 0.86:
				_put("stucco", Vector3((i + 0.5) * BAY, top + 0.55, z), Vector3(BAY, 0.45, 0.4))
	for x: float in [0.02, length - 0.02]:
		_put("stucco", Vector3(x, top + 0.55, WIDTH * 0.5), Vector3(0.4, 0.45, WIDTH))
	# Stair head, vents and aerials.
	var sx := (bays / 2 + 0.5) * BAY
	for s: float in [-1.0, 1.0]:
		_put("plaster", Vector3(sx + s * 1.9, top + 1.25, 2.6), Vector3(0.2, 2.5, 4.0))
	_put("plaster", Vector3(sx, top + 1.25, 0.7), Vector3(3.6, 2.5, 0.2))
	_put("cast", Vector3(sx, top + 2.6, 2.6), Vector3(4.4, 0.22, 4.6))
	for i in bays / 2:
		var p := Vector3(_rng.randf_range(1.5, length - 1.5), top + 0.7, _rng.randf_range(6.0, WIDTH - 1.5))
		_put("brick", p, Vector3(0.7, 1.4, 1.1))
		_put("cast", p + Vector3.UP * 0.75, Vector3(0.95, 0.12, 1.35), false)
	for i in 3:
		var p := Vector3(_rng.randf_range(1.0, length - 1.0), top + 1.6, _rng.randf_range(1.0, WIDTH - 1.0))
		_put("rust", p, Vector3(0.05, 3.2, 0.05), false)
		for k in 4:
			_put("rust", p + Vector3.UP * (0.6 + k * 0.28), Vector3(1.1 - k * 0.16, 0.025, 0.025), false)


## What fell out of the building, piled up under the hole.
func _rubble_heap(at: Vector3, radius: float) -> void:
	var saved := _bites
	_bites = []
	for i in int(radius * 26.0):
		var a := _rng.randf() * TAU
		var d := radius * 1.15 * sqrt(_rng.randf())
		var lift := maxf(0.0, 1.0 - d / (radius * 1.15)) * radius * 0.36
		var big := i % 6 == 0
		var size := Vector3(_rng.randf_range(0.8, 2.2), _rng.randf_range(0.16, 0.3), _rng.randf_range(0.6, 1.6)) if big else Vector3.ONE * _rng.randf_range(0.12, 0.55)
		var tilt := Basis.from_euler(Vector3(_rng.randf_range(-0.6, 0.6), _rng.randf() * TAU, _rng.randf_range(-0.6, 0.6)))
		_put(["cast", "brick", "plaster"][i % 3], at + Vector3(cos(a) * d, lift * _rng.randf_range(0.4, 1.0) + 0.05, sin(a) * d), size, big, tilt, 0.85)
	for i in int(radius * 4.0):
		var a := _rng.randf() * TAU
		_put("rust", at + Vector3(cos(a), 0.0, sin(a)) * _rng.randf() * radius + Vector3.UP * _rng.randf_range(0.3, 1.4), Vector3(0.035, 0.035, _rng.randf_range(1.0, 2.6)), false, Basis.from_euler(Vector3(_rng.randf_range(-0.9, 0.9), _rng.randf() * TAU, 0.0)))
	_bites = saved
