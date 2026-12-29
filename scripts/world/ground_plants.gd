extends RefCounted
## Real CC0 ground plants (data/ground_plants.json, Poly Haven glTF in
## assets/models/plants): ferns, reeds and flowers clustered on open ground
## in each chunk - the layered undergrowth the procedural bushes can't give.
## Decoration only (no colliders). One MultiMesh per (variant mesh, biome).

static var _cfg: Dictionary = {}
static var _variants: Dictionary = {}   # plant id -> Array[Mesh] (the glTF's mesh nodes)
static var _clumps: Dictionary = {}     # plant id -> one Mesh holding every variant as a clump
static var _tinted: Dictionary = {}     # "biome|mesh id" -> Mesh with tinted materials
static var placed := 0                  # plants placed (tests)
static var worst_usec := 0              # slowest chunk build (bench)
static var loaded := false


static func cfg() -> Dictionary:
	if _cfg.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/ground_plants.json"))
		_cfg = d if d is Dictionary else {}
	return _cfg


## Load every glTF once (main thread, at start). Plants whose files are
## missing or not imported are skipped; the world just has fewer plants.
static func warm() -> void:
	if loaded:
		return
	loaded = true
	var plants: Dictionary = cfg().get("plants", {})
	for pid in plants:
		var path: String = plants[pid].get("scene", "")
		if not ResourceLoader.exists(path):
			continue
		var ps = load(path)
		if not ps is PackedScene:
			continue
		var inst: Node = ps.instantiate()
		var meshes: Array = []
		_collect(inst, meshes)
		inst.free()
		if not meshes.is_empty():
			_variants[pid] = meshes
			_clumps[pid] = _bake_clump(meshes, float(plants[pid].get("spread", 0.5)))
	for eid: String in cfg().get("extras", {}):
		if not eid.begins_with("_"):
			_single(eid)
	# Tinted copies per biome now, not in the first chunk's build slot.
	var biomes: Dictionary = cfg().get("biomes", {})
	for b in biomes:
		var tc: Array = biomes[b].get("tint", [1, 1, 1])
		for pid in biomes[b].get("mix", {}):
			if _clumps.has(pid):
				_mesh_for(_clumps[pid], b, Color(float(tc[0]), float(tc[1]), float(tc[2])))


## All variants of a plant in one mesh, set around a centre - a natural clump,
## and one draw call per plant kind per chunk instead of one per variant.
static func _bake_clump(meshes: Array, spread: float) -> Mesh:
	var st := SurfaceTool.new()
	var mat: Material = null
	var n := meshes.size()
	for i in n:
		var m: Mesh = meshes[i]
		var a := TAU * float(i) / float(n) + 0.7 * float(i)
		var off := Vector3(cos(a), 0.0, sin(a)) * (spread * (0.4 + 0.6 * float(i % 2)) if i > 0 else 0.0)
		var xf := Transform3D(Basis(Vector3.UP, a * 1.9), off)
		for sfc in m.get_surface_count():
			st.append_from(m, sfc, xf)
			if mat == null:
				mat = m.surface_get_material(sfc)
	# Rebuild LODs (the glTF's are lost by the merge) so far clumps cost little.
	var arrays := st.commit_to_arrays()
	var im := ImporterMesh.new()
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, mat)
	im.generate_lods(25.0, 60.0, [])
	return im.get_mesh()


## Every mesh in a glTF scene (one per mesh node), or [] if missing / not imported.
static func model_meshes(path: String) -> Array:
	var meshes: Array = []
	if not ResourceLoader.exists(path):
		return meshes
	var ps = load(path)
	if ps is PackedScene:
		var inst: Node = ps.instantiate()
		_collect(inst, meshes)
		inst.free()
	return meshes


## Bake [mesh, Transform3D] parts that share one material into a single mesh
## with runtime LODs. Returns null if there are no parts.
static func bake_parts(parts: Array) -> Mesh:
	if parts.is_empty():
		return null
	var st := SurfaceTool.new()
	var mat: Material = null
	for pt in parts:
		var m: Mesh = pt[0]
		for sfc in m.get_surface_count():
			st.append_from(m, sfc, pt[1])
			if mat == null:
				mat = m.surface_get_material(sfc)
	var im := ImporterMesh.new()
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays(), [], {}, mat)
	im.generate_lods(25.0, 60.0, [])
	return im.get_mesh()


static func _collect(n: Node, out: Array) -> void:
	if n is MeshInstance3D and n.mesh:
		out.append(n.mesh)
	for c in n.get_children():
		_collect(c, out)


static func variant_count() -> int:
	var n := 0
	for pid in _variants:
		n += _variants[pid].size()
	return n


static func clump_count() -> int:
	return _clumps.size()


## A copy of the mesh with leaf-friendly, biome-tinted materials: two-sided,
## light shining through from behind (backlit fern fronds at golden hour).
static func _mesh_for(m: Mesh, biome: String, tint: Color) -> Mesh:
	var key := "%s|%d" % [biome, m.get_instance_id()]
	if _tinted.has(key):
		return _tinted[key]
	var dup: Mesh = m.duplicate()
	for s in dup.get_surface_count():
		var src := dup.surface_get_material(s)
		if src is StandardMaterial3D:
			var mat: StandardMaterial3D = src.duplicate()
			mat.albedo_color = mat.albedo_color * tint
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mat.backlight_enabled = true
			mat.backlight = Color(0.32, 0.4, 0.12) * tint
			mat.roughness = maxf(mat.roughness, 0.7)
			dup.surface_set_material(s, mat)
	_tinted[key] = dup
	return dup


static var _singles: Dictionary = {}


static func _single(eid: String) -> Mesh:
	if _singles.has(eid):
		return _singles[eid]
	var ed: Dictionary = cfg().get("extras", {}).get(eid, {})
	var ms := model_meshes(str(ed.get("scene", "")))
	var m: Mesh = null
	if not ms.is_empty():
		m = bake_parts([[ms[0], Transform3D.IDENTITY]])
	_singles[eid] = m
	return m


static func _pick(mix: Dictionary, rng: RandomNumberGenerator) -> String:
	var r := rng.randf()
	var acc := 0.0
	for pid in mix:
		acc += float(mix[pid])
		if r <= acc:
			return pid
	return mix.keys().back() if not mix.is_empty() else ""


## Scatter this chunk's undergrowth; returns how many plants were placed.
static func build(root: Node3D, key: Vector2i, rng: RandomNumberGenerator, biome: String, blocked: Array, streamer: Node, h := PackedFloat32Array()) -> int:
	if _variants.is_empty():
		return 0
	var t0 := Time.get_ticks_usec()
	var bc: Dictionary = cfg().get("biomes", {}).get(biome, {})
	if bc.is_empty():
		return 0
	var plants: Dictionary = cfg().get("plants", {})
	var mix: Dictionary = bc.get("mix", {})
	var tc: Array = bc.get("tint", [1, 1, 1])
	var tint := Color(float(tc[0]), float(tc[1]), float(tc[2]))
	var cl: Array = bc.get("clusters", [0, 0])
	var pc: Array = bc.get("per_cluster", [1, 1])
	var rad := float(bc.get("radius", 3.0))
	var by_mesh := {}    # Mesh -> [Transform3D]
	var count := 0
	for c in rng.randi_range(int(cl[0]), int(cl[1])):
		var centre: Vector3 = streamer._rand_point(rng, key.x * streamer.CHUNK, key.y * streamer.CHUNK)
		if streamer._is_blocked(centre, blocked) or not GameData.fluid_at(centre.x, centre.z).is_empty():
			continue
		if absf(streamer.grid_height(h, key, centre.x + 1.5, centre.z) - streamer.grid_height(h, key, centre.x - 1.5, centre.z)) > 2.2:
			continue   # cliff faces stay bare (checked once per bed: height samples cost)
		for i in rng.randi_range(int(pc[0]), int(pc[1])):
			var pid := _pick(mix, rng)
			if not _clumps.has(pid):
				continue
			var a := rng.randf() * TAU
			var d := sqrt(rng.randf()) * rad
			var x := centre.x + cos(a) * d
			var z := centre.z + sin(a) * d
			var y: float = streamer.grid_height(h, key, x, z)
			var sr: Array = plants[pid].get("scale", [1, 1])
			# Bigger towards the middle of a clump, like a real fern bed.
			var s := lerpf(float(sr[0]), float(sr[1]), clampf(rng.randf() * (1.2 - d / rad), 0.0, 1.0))
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s)
			var m: Mesh = _mesh_for(_clumps[pid], biome, tint)
			if not by_mesh.has(m):
				by_mesh[m] = []
			by_mesh[m].append(Transform3D(b, Vector3(x, y - 0.04, z) - root.position))
			count += 1
	# Singles with a collider (stumps, fallen trunks): "extras" {id: [min, max]}.
	var extras: Dictionary = bc.get("extras", {})
	var ex_cfg: Dictionary = cfg().get("extras", {})
	for eid in extras:
		var em: Mesh = _single(eid)
		if em == null:
			continue
		var er: Array = extras[eid]
		var ed: Dictionary = ex_cfg.get(eid, {})
		for i in rng.randi_range(int(er[0]), int(er[1])):
			var ep: Vector3 = streamer._rand_point(rng, key.x * streamer.CHUNK, key.y * streamer.CHUNK)
			if streamer._is_blocked(ep, blocked) or not GameData.fluid_at(ep.x, ep.z).is_empty():
				continue
			var es := rng.randf_range(float(ed.get("scale", [1, 1])[0]), float(ed.get("scale", [1, 1])[1]))
			var eb := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * es)
			var ey: float = streamer.grid_height(h, key, ep.x, ep.z) - float(ed.get("sink", 0.1)) * es
			var ext := Transform3D(eb, Vector3(ep.x, ey, ep.z) - root.position)
			if not by_mesh.has(em):
				by_mesh[em] = []
			by_mesh[em].append(ext)
			var body := StaticBody3D.new()
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			var bs: Array = ed.get("box", [1, 1, 1])
			box.size = Vector3(float(bs[0]), float(bs[1]), float(bs[2])) * es
			cs.shape = box
			cs.position.y = box.size.y * 0.5
			body.add_child(cs)
			body.transform = Transform3D(Basis(Vector3.UP, eb.get_euler().y), ext.origin)
			root.add_child(body)
			blocked.append(Rect2(ep.x - 1.5 * es, ep.z - 1.5 * es, 3.0 * es, 3.0 * es))
			count += 1
	var reach := float(cfg().get("range", 85.0))
	for m in by_mesh:
		var xfs: Array = by_mesh[m]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = m
		mm.instance_count = xfs.size()
		for j in xfs.size():
			mm.set_instance_transform(j, xfs[j])
		var mmi := MultiMeshInstance3D.new()
		var is_extra := _singles.values().has(m)
		mmi.name = "Extras" if is_extra else "Plants"
		mmi.set_meta("plant_kind", "extra" if is_extra else "plant")
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # small and many: SSAO grounds them
		root.add_child(mmi)
		streamer.set_range(mmi, reach)
	placed += count
	worst_usec = maxi(worst_usec, Time.get_ticks_usec() - t0)
	return count
