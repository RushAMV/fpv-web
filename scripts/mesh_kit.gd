class_name MeshKit
extends RefCounted

## Collects many simple shapes into one mesh and one static body per material, which
## keeps draw calls low enough for browsers.

const BOX_UVS: PackedVector2Array = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]

var _verts := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _uvs := PackedVector2Array()
var _indices := PackedInt32Array()
var _body := StaticBody3D.new()
var _shapes := {}


func box(center: Vector3, size: Vector3, color := Color.WHITE, basis := Basis.IDENTITY, solid := true) -> void:
	# Written out flat: maps are made of tens of thousands of these.
	var x := basis.x * size.x * 0.5
	var y := basis.y * size.y * 0.5
	var z := basis.z * size.z * 0.5
	var a := center - x - y - z
	var b := center + x - y - z
	var c := center + x + y - z
	var d := center - x + y - z
	var e := center - x - y + z
	var f := center + x - y + z
	var g := center + x + y + z
	var h := center - x + y + z
	var i := _verts.size()
	_verts.append_array(PackedVector3Array([a, d, h, e, b, f, g, c, a, e, f, b, d, c, g, h, a, b, c, d, e, h, g, f]))
	var nx := basis.x
	var ny := basis.y
	var nz := basis.z
	_normals.append_array(PackedVector3Array([-nx, -nx, -nx, -nx, nx, nx, nx, nx, -ny, -ny, -ny, -ny, ny, ny, ny, ny, -nz, -nz, -nz, -nz, nz, nz, nz, nz]))
	_colors.append_array(PackedColorArray([color, color, color, color, color, color, color, color, color, color, color, color, color, color, color, color, color, color, color, color, color, color, color, color]))
	_uvs.append_array(BOX_UVS)
	_indices.append_array(PackedInt32Array([i, i + 1, i + 2, i, i + 2, i + 3, i + 4, i + 5, i + 6, i + 4, i + 6, i + 7, i + 8, i + 9, i + 10, i + 8, i + 10, i + 11, i + 12, i + 13, i + 14, i + 12, i + 14, i + 15, i + 16, i + 17, i + 18, i + 16, i + 18, i + 19, i + 20, i + 21, i + 22, i + 20, i + 22, i + 23]))
	if solid:
		var key := "b%s" % size.snapped(Vector3.ONE * 0.001)
		if not _shapes.has(key):
			var shape := BoxShape3D.new()
			shape.size = size
			_shapes[key] = shape
		_add_shape(_shapes[key], Transform3D(basis, center))


## A bumpy square sheet of n x n points. Parts below the land (relative to base) are left out.
func sheet(points: PackedVector3Array, land: PackedFloat32Array, n: int, base: float, color: Color) -> void:
	var first := _verts.size()
	var tris := PackedVector3Array()
	for j in n:
		for i in n:
			var dx := points[j * n + mini(i + 1, n - 1)] - points[j * n + maxi(i - 1, 0)]
			var dz := points[mini(j + 1, n - 1) * n + i] - points[maxi(j - 1, 0) * n + i]
			_verts.append(points[j * n + i])
			_normals.append(dz.cross(dx).normalized())
			_colors.append(color)
			_uvs.append(Vector2.ZERO)
	for j in n - 1:
		for i in n - 1:
			var a := j * n + i
			var quad: Array[int] = [a, a + 1, a + n, a + 1, a + n + 1, a + n]
			if not quad.any(func(q: int) -> bool: return points[q].y - base > land[q]):
				continue
			for q in quad:
				_indices.append(first + q)
				tris.append(points[q])
	if tris.is_empty():
		return
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(tris)
	_add_shape(shape, Transform3D.IDENTITY)


## A beam between two points.
func beam(a: Vector3, b: Vector3, thickness: float, color := Color.WHITE, solid := true) -> void:
	var dir := b - a
	var up := Vector3.RIGHT if absf(dir.normalized().y) > 0.95 else Vector3.UP
	box((a + b) * 0.5, Vector3(thickness, thickness, dir.length()), color, Basis.looking_at(dir, up), solid)


## Tapered tube around +Y. With inner radii it is hollow; door cuts an opening in the
## side: {"angle": radians, "width": metres, "height": metres}.
func tube(xf: Transform3D, height: float, r0: float, r1: float, wall: float, sides: int, rows: int, uv_tile: float, color := Color.WHITE, door := {}, capped := false, solid := true) -> void:
	var tris := PackedVector3Array()
	var turns := maxf(roundf(TAU * maxf(r0, r1) / uv_tile), 1.0)
	var layers := [1.0] if wall <= 0.0 else [1.0, -1.0]
	for side: float in layers:
		var inset := 0.0 if side > 0.0 else wall
		var shade := color if side > 0.0 else Color(color.r * 0.5, color.g * 0.46, color.b * 0.42, 0.45)
		for row in rows:
			var y0 := height * row / rows
			var y1 := height * (row + 1) / rows
			var ra := lerpf(r0, r1, y0 / height) - inset
			var rb := lerpf(r0, r1, y1 / height) - inset
			for i in sides:
				if _in_door(door, (i + 0.5) / sides, (y0 + y1) * 0.5, r0):
					continue
				var a0 := TAU * i / sides
				var a1 := TAU * (i + 1) / sides
				var d0 := Vector3(cos(a0), 0, sin(a0))
				var d1 := Vector3(cos(a1), 0, sin(a1))
				var p := [xf * (d0 * ra + Vector3.UP * y0), xf * (d0 * rb + Vector3.UP * y1), xf * (d1 * rb + Vector3.UP * y1), xf * (d1 * ra + Vector3.UP * y0)]
				var n := [xf.basis * d0 * side, xf.basis * d0 * side, xf.basis * d1 * side, xf.basis * d1 * side]
				var uv := [Vector2(turns * i / sides, -y0 / uv_tile), Vector2(turns * i / sides, -y1 / uv_tile), Vector2(turns * (i + 1) / sides, -y1 / uv_tile), Vector2(turns * (i + 1) / sides, -y0 / uv_tile)]
				_patch(p, n, uv, shade)
				tris.append_array([p[0], p[1], p[2], p[0], p[2], p[3]])
	# Rims, or lids when capped.
	for end in 2:
		var y := height * end
		var ro := r1 if end == 1 else r0
		var ri := 0.0 if capped or wall <= 0.0 else ro - wall
		if wall <= 0.0 and not capped:
			continue
		var n := xf.basis * (Vector3.UP if end == 1 else Vector3.DOWN)
		for i in sides:
			if _in_door(door, (i + 0.5) / sides, y, r0):
				continue
			var d0 := Vector3(cos(TAU * i / sides), 0, sin(TAU * i / sides))
			var d1 := Vector3(cos(TAU * (i + 1) / sides), 0, sin(TAU * (i + 1) / sides))
			var h := Vector3.UP * y
			var p := [xf * (d0 * ri + h), xf * (d0 * ro + h), xf * (d1 * ro + h), xf * (d1 * ri + h)]
			var uv := [Vector2(d0.x, d0.z) * ri / uv_tile, Vector2(d0.x, d0.z) * ro / uv_tile, Vector2(d1.x, d1.z) * ro / uv_tile, Vector2(d1.x, d1.z) * ri / uv_tile]
			_patch(p, [n, n, n, n], uv, color)
			tris.append_array([p[0], p[1], p[2], p[0], p[2], p[3]])
	if solid:
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(tris)
		_add_shape(shape, Transform3D.IDENTITY)


## Gable roof end: a triangular prism standing on base, ridge along local Z.
func prism(base: Vector3, width: float, height: float, depth: float, color := Color.WHITE, basis := Basis.IDENTITY) -> void:
	var points := PackedVector3Array()
	for z: float in [-depth * 0.5, depth * 0.5]:
		for q: Vector2 in [Vector2(-width * 0.5, 0), Vector2(width * 0.5, 0), Vector2(0, height)]:
			points.append(base + basis * Vector3(q.x, q.y, z))
	_quad([points[0], points[1], points[2], points[2]], basis * Vector3.FORWARD, color)
	_quad([points[3], points[4], points[5], points[5]], basis * Vector3.BACK, color)
	_quad([points[0], points[2], points[5], points[3]], basis * Vector3(-height, width * 0.5, 0).normalized(), color)
	_quad([points[1], points[2], points[5], points[4]], basis * Vector3(height, width * 0.5, 0).normalized(), color)
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	_add_shape(shape, Transform3D.IDENTITY)


func dome(center: Vector3, radius: float, height: float, color := Color.WHITE) -> void:
	var rows := 6
	var sides := 32
	for row in rows:
		var t0 := PI * 0.5 * row / rows
		var t1 := PI * 0.5 * (row + 1) / rows
		for i in sides:
			var p := []
			var n := []
			var uv := []
			for c: Array in [[i, t0], [i, t1], [i + 1, t1], [i + 1, t0]]:
				var a: float = TAU * float(c[0]) / sides
				var d := Vector3(cos(a) * cos(c[1]), sin(c[1]), sin(a) * cos(c[1]))
				p.append(center + d * Vector3(radius, height, radius))
				n.append((d / Vector3(radius, height, radius)).normalized())
				uv.append(Vector2(d.x, d.z) * radius / 4.0)
			_patch(p, n, uv, color)
	var shape := CylinderShape3D.new()
	shape.radius = radius * 0.75
	shape.height = height * 0.9
	_add_shape(shape, Transform3D(Basis.IDENTITY, center + Vector3.UP * height * 0.45))


func commit(parent: Node3D, material: Material, shadows := true) -> MeshInstance3D:
	if _verts.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	arrays[Mesh.ARRAY_INDEX] = _indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	if not shadows:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	if _body.get_child_count() > 0:
		parent.add_child(_body)
	else:
		_body.free()
	return node


func _in_door(door: Dictionary, turn: float, y: float, radius: float) -> bool:
	if door.is_empty() or y > float(door["height"]):
		return false
	return absf(angle_difference(turn * TAU, door["angle"])) * radius < float(door["width"]) * 0.5


func _add_shape(shape: Shape3D, xf: Transform3D) -> void:
	var node := CollisionShape3D.new()
	node.shape = shape
	node.transform = xf
	_body.add_child(node)


func _quad(p: Array, n: Vector3, color: Color) -> void:
	_patch(p, [n, n, n, n], [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN], color)


## Adds a quad and winds it so the front face looks along its normal (Godot: clockwise).
func _patch(p: Array, n: Array, uv: Array, color: Color) -> void:
	var base := _verts.size()
	for i in 4:
		_verts.append(p[i])
		_normals.append(n[i])
		_uvs.append(uv[i])
		_colors.append(color)
	var face: Vector3 = (p[2] - p[0]).cross(p[3] - p[1])
	if face.dot(n[0]) < 0.0:
		_indices.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	else:
		_indices.append_array([base, base + 2, base + 1, base, base + 3, base + 2])
