extends SceneTree
## Turns the output of make_soldier.py into Godot meshes:
##   godot --headless --path . -s tools/soldier_mesh.gd -- out.bin

func _initialize() -> void:
	var file := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.READ)
	for path: String in ["res://assets/soldier.res", "res://assets/soldier_far.res"]:
		var points := file.get_32()
		var tris := file.get_32()
		var v := file.get_buffer(points * 12).to_float32_array()
		var n := file.get_buffer(points * 12).to_float32_array()
		var c := file.get_buffer(points * 12).to_float32_array()
		var bones := file.get_buffer(points * 16).to_float32_array()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var colors := PackedColorArray()
		for i in points:
			verts.append(Vector3(v[i * 3], v[i * 3 + 1], v[i * 3 + 2]))
			normals.append(Vector3(n[i * 3], n[i * 3 + 1], n[i * 3 + 2]))
			colors.append(Color(c[i * 3], c[i * 3 + 1], c[i * 3 + 2]))
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_CUSTOM0] = bones
		arrays[Mesh.ARRAY_INDEX] = file.get_buffer(tris * 12).to_int32_array()
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		print(path, " ", error_string(ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS)))
	quit()
