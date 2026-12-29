extends SceneTree
## Bake the smooth creature skins (scripts/creatures/smooth_body.gd) for every
## species and guardian in data/creatures.json -> assets/creatures/smooth/<id>.res.
## Re-run after changing a body plan: godot --headless --path . --script tools/bake_creature_meshes.gd
## Optional: -- <id> [<id> ...] to bake only those.

func _init() -> void:
	await process_frame
	var SB = load("res://scripts/creatures/smooth_body.gd")
	var CB = load("res://scripts/creatures/creature_body.gd")
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/creatures.json"))
	var only := OS.get_cmdline_user_args()
	var all := {}
	all.merge(d.get("species", {}))
	all.merge(d.get("bosses", {}))
	DirAccess.make_dir_recursive_absolute("res://assets/creatures/smooth")
	for id in all:
		if not only.is_empty() and not only.has(id):
			continue
		var def: Dictionary = all[id]
		var t0 := Time.get_ticks_msec()
		var b = CB.new()
		var c: Array = def.get("color", [0.5, 0.5, 0.5])
		var a: Array = def.get("accent", [0.8, 0.8, 0.8])
		b.leg_mult = float(def.get("leg_scale", 1.0))
		b._carnivore = str(def.get("diet", "")) == "carnivore"
		b.fierce = CB.fierceness(def)
		b.night_eyes = str(def.get("active", "any")) == "night" and b.fierce > 0.3
		b.shape = def.get("shape", {})
		b.setup(def.get("body", "quad"), Color(c[0], c[1], c[2]), Color(a[0], a[1], a[2]), float(def.get("size", 1.0)))
		b.add_extras(def.get("extras", []))
		var mesh: ArrayMesh = SB.bake(b)
		if mesh:
			ResourceSaver.save(mesh, "res://assets/creatures/smooth/%s.res" % id, ResourceSaver.FLAG_COMPRESS)
			print("baked %s: %d verts, %d tris, %d bones, %d ms" % [id, mesh.surface_get_array_len(0), mesh.surface_get_array_index_len(0) / 3, SB.collect(b).size(), Time.get_ticks_msec() - t0])
		b.free()
	quit()
