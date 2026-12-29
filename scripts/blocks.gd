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
var _pieces: Array[Array] = []  # kit, centre, size, colour, basis, solid
var _ground := Callable()  # height of the land around the block
var _top: float = 0.0
var _shaded: bool = false
var home := {}  # where the rooms and doors of the last block are, for its people


func _init(materials: Dictionary, ground: Callable) -> void:
	_materials = materials
	_ground = ground


## Footprint of a block on the ground.
static func footprint(spec: Dictionary) -> Rect2:
	var long: float = spec["bays"] * BAY
	return Rect2(spec["at"], Vector2(WIDTH, long) if spec.get("turned", false) else Vector2(long, WIDTH))


## spec: at (corner), y, turned (long side along z), bays, floors, stilts, bites, and
## shaded where no baked light darkens the rooms.
func build(parent: Node3D, spec: Dictionary) -> void:
	for name: String in _materials:
		_kits[name] = MeshKit.new()
	var corner: Vector2 = spec["at"]
	_rng.seed = hash(corner)
	_pieces.clear()
	_at = Vector3(corner.x, spec.get("y", 0.0), corner.y)
	_turn = Basis.IDENTITY
	if spec.get("turned", false):  # local x runs along world z
		_turn = Basis(Vector3.UP, -PI * 0.5)
		_at.x += WIDTH
	var bays: int = spec["bays"]
	var floors: int = spec["floors"]
	var stilts: bool = spec.get("stilts", false)
	_top = floors * STOREY
	_shaded = spec.get("shaded", false)
	home = {"at": _at, "turn": _turn, "bays": bays, "floors": floors, "stilts": stilts, "doors": []}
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
				home["doors"].append([f, i, side, _corridor_wall(i, side, y)])
			_litter(i, y, f == 0 and stilts)
		for end in 2:
			_end_wall(end, bays, y, f == 0 and stilts)
	_roof(bays, floors * STOREY)
	_drop_unsupported()
	for b in _bites:
		_rubble_heap(Vector2(b.x, b.z), b.w, bays * BAY)
	for name: String in _kits:
		_kits[name].commit(parent, _materials[name], name != "glass")
	_kits.clear()


func _put(kit: String, center: Vector3, size: Vector3, solid := true, tilt := Basis.IDENTITY, tone := 1.0) -> bool:
	for b in _bites:
		if center.distance_to(Vector3(b.x, b.y, b.z)) < b.w * _rng.randf_range(0.86, 1.06):
			return false
	var v := _rng.randf_range(0.90, 1.05) * tone
	var shade := 1.0
	if _shaded and center.y < _top - SLAB:
		shade = lerpf(1.0, 0.34, clampf((minf(center.z, WIDTH - center.z) - 0.4) / 2.2, 0.0, 1.0))
	_pieces.append([kit, center, size, Color(v, v, v, shade), tilt, solid])
	return true


## Keeps only what is joined to the ground through its neighbours, then builds it.
func _drop_unsupported() -> void:
	var count := _pieces.size()
	var half: Array[Vector3] = []
	var tilted: Array[bool] = []
	var cells := {}
	var held := PackedByteArray()
	held.resize(count)
	var queue: Array[int] = []
	for i in count:
		var p := _pieces[i]
		var b: Basis = p[4]
		var s: Vector3 = p[2] * 0.5
		var h := ((b.x * s.x).abs() + (b.y * s.y).abs() + (b.z * s.z).abs()) + Vector3.ONE * 0.025
		half.append(h)
		tilted.append(b != Basis.IDENTITY)
		if p[1].y - h.y < 0.1:
			held[i] = 1
			queue.append(i)
			continue
		for cell in _cells(p[1], h):
			if not cells.has(cell):
				cells[cell] = []
			cells[cell].append(i)
	while not queue.is_empty():
		var i: int = queue.pop_back()
		var at: Vector3 = _pieces[i][1]
		for cell in _cells(at, half[i]):
			if not cells.has(cell):
				continue
			var rest: Array = []
			for j: int in cells[cell]:
				if held[j]:
					continue
				var gap: Vector3 = (_pieces[j][1] - at).abs() - half[i] - half[j]
				if maxf(gap.x, maxf(gap.y, gap.z)) < 0.0 and (not (tilted[i] or tilted[j]) or _touch(_pieces[i], _pieces[j])):
					held[j] = 1
					queue.append(j)
				else:
					rest.append(j)
			cells[cell] = rest
	for i in count:
		if held[i]:
			_build_piece(_pieces[i])


func _cells(at: Vector3, half: Vector3) -> Array[Vector3i]:
	var list: Array[Vector3i] = []
	var a := Vector3i(((at - half) / 2.0).floor())
	var b := Vector3i(((at + half) / 2.0).floor())
	for x in range(a.x, b.x + 1):
		for y in range(a.y, b.y + 1):
			for z in range(a.z, b.z + 1):
				list.append(Vector3i(x, y, z))
	return list


## Do two turned boxes meet? Looks for a direction that separates them.
func _touch(p: Array, q: Array) -> bool:
	var a: Basis = p[4]
	var b: Basis = q[4]
	var s: Vector3 = p[2] * 0.5 + Vector3.ONE * 0.025
	var t: Vector3 = q[2] * 0.5 + Vector3.ONE * 0.025
	var d: Vector3 = q[1] - p[1]
	var axes: Array[Vector3] = [a.x, a.y, a.z, b.x, b.y, b.z]
	for i in 3:
		for j in 3:
			axes.append(a[i].cross(b[j]))
	for n in axes:
		if n.length_squared() < 0.0001:
			continue
		var reach := absf(n.dot(a.x)) * s.x + absf(n.dot(a.y)) * s.y + absf(n.dot(a.z)) * s.z + absf(n.dot(b.x)) * t.x + absf(n.dot(b.y)) * t.y + absf(n.dot(b.z)) * t.z
		if absf(n.dot(d)) > reach:
			return false
	return true


func _build_piece(p: Array) -> void:
	if p[0] == "":  # collider only
		var shape := BoxShape3D.new()
		shape.size = p[2]
		_kits["wood"]._add_shape(shape, Transform3D(_turn, _at + _turn * p[1]))
	else:
		_kits[p[0]].box(_at + _turn * p[1], p[2], p[3], _turn * p[4], p[5])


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
		# Set in the edge of the slab next door.
		var root := Vector3(at.x + s * (BAY * 0.5 + 0.1), at.y + 0.02, z)
		_pieces.append(["rust", root - tilt * Vector3(s * length * 0.5, 0.0, 0.0), Vector3(length, 0.03, 0.03), Color(0.62, 0.5, 0.44), tilt, false])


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


## Returns where along the block one can walk through.
func _corridor_wall(i: int, side: int, y: float) -> float:
	if _rng.randf() < 0.16:
		return (i + 0.5) * BAY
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
	return x + a + door * 0.5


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
	_pieces.append(["", center, size, Color.WHITE, Basis.IDENTITY, true])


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


## What fell out of the building: a mound of fines with slabs and blocks bedded in it.
## Every piece is lowered until it rests on the ground or on what fell before it.
func _rubble_heap(at: Vector2, radius: float, length: float) -> void:
	var step := 0.4
	var reach := radius * 1.3
	var n := ceili(reach * 2.0 / step) + 1
	var corner := at - Vector2.ONE * (n - 1) * step * 0.5
	var land := PackedFloat32Array()
	var pile := PackedFloat32Array()
	var points := PackedVector3Array()
	var bumps := FastNoiseLite.new()
	bumps.seed = _rng.randi()
	bumps.frequency = 0.35
	for j in n:
		for i in n:
			var p := corner + Vector2(i, j) * step
			var g := 0.0
			if p.x < 0.0 or p.y < 0.0 or p.x > length or p.y > WIDTH:
				var w := _at + _turn * Vector3(p.x, 0.0, p.y)
				g = _ground.call(w.x, w.z) - _at.y
			var d := p.distance_to(at) / (radius * 1.1)
			var lump := bumps.get_noise_2d(p.x, p.y)
			var h := g + radius * 0.17 * (pow(maxf(1.0 - d + lump * 0.25, 0.0), 1.3)) + lump * 0.10 - 0.09
			land.append(g)
			pile.append(maxf(h, g))
			points.append(_at + _turn * Vector3(p.x, h, p.y))
	_kits["plaster"].sheet(points, land, n, _at.y, Color(0.66, 0.63, 0.59))

	var height := func(p: Vector2) -> float:
		var q := ((p - corner) / step).clamp(Vector2.ZERO, Vector2.ONE * (n - 1.001))
		var i := int(q.x)
		var j := int(q.y)
		var a := lerpf(pile[j * n + i], pile[j * n + i + 1], q.x - i)
		return lerpf(a, lerpf(pile[(j + 1) * n + i], pile[(j + 1) * n + i + 1], q.x - i), q.y - j)
	var kinds := ["cast", "brick", "plaster"]
	for i in int(radius * 4.5):  # slabs lie along the slope
		var p := at + Vector2.from_angle(_rng.randf() * TAU) * radius * 1.05 * sqrt(_rng.randf())
		var size := Vector3(_rng.randf_range(0.8, 2.2), _rng.randf_range(0.16, 0.3), _rng.randf_range(0.6, 1.6))
		var up := Vector3(height.call(p - Vector2(0.6, 0)) - height.call(p + Vector2(0.6, 0)), 1.2, height.call(p - Vector2(0, 0.6)) - height.call(p + Vector2(0, 0.6))).normalized()
		var tilt := Basis(Quaternion(Vector3.UP, up)) * Basis.from_euler(Vector3(_rng.randf_range(-0.12, 0.12), _rng.randf() * TAU, _rng.randf_range(-0.12, 0.12)))
		var total := 0.0
		var lowest := INF
		var under: Array[Vector3] = []
		for u: float in [-0.5, 0.0, 0.5]:
			for v: float in [-0.5, 0.0, 0.5]:
				var o := tilt * (Vector3(u, -0.5, v) * size)
				var gap: float = height.call(p + Vector2(o.x, o.z)) - o.y
				total += gap / 9.0
				lowest = minf(lowest, gap)
				under.append(o)
		var y := minf(total, lowest + 0.07)
		_fallen(kinds[i % 3] if i % 3 != 1 else "cast", Vector3(p.x, y, p.y), size, tilt, true)
		for j in n:
			for k in n:
				var q := corner + Vector2(k, j) * step - p
				var local := tilt.inverse() * Vector3(q.x, 0.0, q.y)
				if absf(local.x) < size.x * 0.5 and absf(local.z) < size.z * 0.5:
					pile[j * n + k] = maxf(pile[j * n + k], y + size.y * 0.5 - (up.x * q.x + up.z * q.y) / up.y)
	for i in int(radius * 24.0):  # broken blocks, a third of each buried
		var p := at + Vector2.from_angle(_rng.randf() * TAU) * radius * 1.15 * sqrt(_rng.randf())
		var s := _rng.randf_range(0.12, 0.55)
		var size := Vector3(s, s * _rng.randf_range(0.55, 1.0), s * _rng.randf_range(0.7, 1.2))
		var tilt := Basis.from_euler(Vector3(_rng.randf_range(-0.45, 0.45), _rng.randf() * TAU, _rng.randf_range(-0.45, 0.45)))
		_fallen(kinds[i % 3], Vector3(p.x, height.call(p) + size.y * 0.16, p.y), size, tilt, false)
	for i in int(radius * 3.0):  # bent bars sticking out
		var p := at + Vector2.from_angle(_rng.randf() * TAU) * radius * 0.85 * sqrt(_rng.randf())
		var long := _rng.randf_range(0.8, 2.0)
		var tilt := Basis(Vector3.UP, _rng.randf() * TAU) * Basis(Vector3.RIGHT, _rng.randf_range(0.3, 1.1))
		var out := tilt * Vector3.FORWARD * long * 0.5
		_fallen("rust", Vector3(p.x, height.call(p) - 0.15, p.y) + out, Vector3(0.035, 0.035, long), tilt, false)


func _fallen(kit: String, at: Vector3, size: Vector3, tilt: Basis, solid: bool) -> void:
	var v := _rng.randf_range(0.76, 0.9)
	_build_piece([kit, at, size, Color(v, v, v), tilt, solid])
