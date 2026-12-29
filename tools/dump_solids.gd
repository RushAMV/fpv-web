extends SceneTree
## Step 1 of the light bake: writes every collider of the factory map to a text file.
## godot --headless --path . -s tools/dump_solids.gd -- out.txt   then   python tools/bake_light.py out.txt

func _initialize() -> void:
	var world := FpvFactory.new()
	root.add_child(world)
	await process_frame
	var out := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	var sun: Vector3 = world._sun.global_basis.z
	out.store_line("sun %f %f %f" % [sun.x, sun.y, sun.z])
	for node: CollisionShape3D in world.find_children("*", "CollisionShape3D", true, false):
		var xf := node.global_transform
		if node.shape is BoxShape3D:
			var s: Vector3 = node.shape.size
			if minf(s.x, minf(s.y, s.z)) < 0.13 and s.x * s.y * s.z < 1.2:
				continue  # window grilles and other see-through things
			var v := [xf.origin, xf.basis.x, xf.basis.y, xf.basis.z, s]
			var line := "box"
			for q: Vector3 in v:
				line += " %.3f %.3f %.3f" % [q.x, q.y, q.z]
			out.store_line(line)
		elif node.shape is ConcavePolygonShape3D:
			var f: PackedVector3Array = node.shape.get_faces()
			for i in range(0, f.size(), 3):
				var line := "tri"
				for k in 3:
					var q: Vector3 = xf * f[i + k]
					line += " %.3f %.3f %.3f" % [q.x, q.y, q.z]
				out.store_line(line)
	out.close()
	quit()
