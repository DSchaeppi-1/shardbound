extends RefCounted
## M19 district dressing (data/district_props.json): small guild props on open
## ground between buildings and trees - court pools and orreries, bone totems,
## scrap heaps, fungal shelves, bell frames, striped tents, lightning rods,
## hooded lanterns, leaf shrines, brew vats. Each prop is a list of primitive
## parts; a chunk draws them as one MultiMesh per (mesh type, material).

static var _cfg: Dictionary = {}
static var _unit: Dictionary = {}       # mesh type -> unit Mesh
static var _mats: Dictionary = {}       # "#hex|glow" -> material
static var placed := 0                  # props placed (tests)


static func cfg() -> Dictionary:
	if _cfg.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/district_props.json"))
		_cfg = d if d is Dictionary else {}
	return _cfg


static func _mesh(kind: String) -> Mesh:
	if _unit.has(kind):
		return _unit[kind]
	var m: Mesh
	match kind:
		"box":
			m = BoxMesh.new()
		"cyl":
			var c := CylinderMesh.new()
			c.top_radius = 0.5
			c.bottom_radius = 0.5
			c.height = 1.0
			c.radial_segments = 12
			m = c
		"cone":
			var k := CylinderMesh.new()
			k.top_radius = 0.0
			k.bottom_radius = 0.5
			k.height = 1.0
			k.radial_segments = 12
			m = k
		"torus":
			var t := TorusMesh.new()
			t.inner_radius = 0.42
			t.outer_radius = 0.5
			t.rings = 16
			t.ring_segments = 6
			m = t
		_:
			var s := SphereMesh.new()
			s.radius = 0.5
			s.height = 1.0
			s.radial_segments = 12
			s.rings = 6
			m = s
	_unit[kind] = m
	return m


static func _mat(hex: String, glow: float) -> StandardMaterial3D:
	var key := hex + "|" + str(glow)
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.html(hex)
	m.roughness = 0.8
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = m.albedo_color
		m.emission_energy_multiplier = glow
	_mats[key] = m
	return m


static var _baked: Dictionary = {}       # prop id -> ArrayMesh (surface 0 plain, 1 glow)
static var _plain_mat: StandardMaterial3D
static var _glow_mat: StandardMaterial3D


## Bake a prop's parts into one ArrayMesh with vertex colours: one draw per
## prop kind per chunk (plain parts lit, glowing parts unshaded and bright).
static func baked(pid: String) -> ArrayMesh:
	if _baked.has(pid):
		return _baked[pid]
	var pd: Dictionary = cfg().get("props", {}).get(pid, {})
	var plain := SurfaceTool.new()
	var glow := SurfaceTool.new()
	plain.begin(Mesh.PRIMITIVE_TRIANGLES)
	glow.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has := [false, false]
	for part: Dictionary in pd.get("parts", []):
		var sz: Array = part.get("size", [1, 1, 1])
		var ps: Array = part.get("pos", [0, 0, 0])
		var rt: Array = part.get("rot", [0, 0, 0])
		var b := Basis.from_euler(Vector3(deg_to_rad(rt[0]), deg_to_rad(rt[1]), deg_to_rad(rt[2]))).scaled(Vector3(sz[0], sz[1], sz[2]))
		var xf := Transform3D(b, Vector3(ps[0], ps[1], ps[2]))
		var g := float(part.get("glow", 0.0))
		var st: SurfaceTool = glow if g > 0.0 else plain
		has[1 if g > 0.0 else 0] = true
		var col := Color.html(str(part.get("color", "#888888")))
		if g > 0.0:
			col = col * (1.0 + g * 0.6)     # brighter than 1 -> blooms (unshaded)
		var arr: Array = (_mesh(str(part.get("mesh", "box"))) as PrimitiveMesh).get_mesh_arrays()
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var nb := b.inverse().transposed()
		for k in idx:
			st.set_color(col)
			st.set_normal((nb * n[k]).normalized())
			st.add_vertex(xf * v[k])
	var am := ArrayMesh.new()
	if _plain_mat == null:
		_plain_mat = StandardMaterial3D.new()
		_plain_mat.vertex_color_use_as_albedo = true
		_plain_mat.roughness = 0.8
		_glow_mat = StandardMaterial3D.new()
		_glow_mat.vertex_color_use_as_albedo = true
		_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if has[0]:
		plain.commit(am)
		am.surface_set_material(am.get_surface_count() - 1, _plain_mat)
	if has[1]:
		glow.commit(am)
		am.surface_set_material(am.get_surface_count() - 1, _glow_mat)
	_baked[pid] = am
	return am


## Scatter this district's props into a chunk; returns how many were placed.
static func build(root: Node3D, key: Vector2i, rng: RandomNumberGenerator, g: Dictionary, blocked: Array, streamer: Node) -> int:
	var gc: Dictionary = cfg().get("guilds", {}).get(str(g.get("id", "")), {})
	if gc.is_empty():
		return 0
	var props: Dictionary = cfg().get("props", {})
	var kinds: Array = gc.get("props", [])
	var pc: Array = gc.get("per_chunk", [1, 2])
	var n := rng.randi_range(int(pc[0]), int(pc[1]))
	var by_kind := {}       # prop id -> [Transform3D]
	var count := 0
	for i in n:
		var pid: String = kinds[rng.randi() % kinds.size()]
		var pd: Dictionary = props.get(pid, {})
		if pd.is_empty():
			continue
		var p: Vector3 = streamer._rand_point(rng, key.x * streamer.CHUNK, key.y * streamer.CHUNK)
		if streamer._is_blocked(p, blocked) or not GameData.fluid_at(p.x, p.z).is_empty():
			continue
		var rad := float(pd.get("radius", 1.0))
		if absf(GameData.height(p.x + rad, p.z) - GameData.height(p.x - rad, p.z)) > rad * 0.9:
			continue   # too steep
		blocked.append(Rect2(p.x - rad, p.z - rad, rad * 2.0, rad * 2.0))
		var base := Transform3D(Basis(Vector3.UP, rng.randf() * TAU), p - root.position)
		if not by_kind.has(pid):
			by_kind[pid] = []
		by_kind[pid].append(base)
		# One simple collider so you can't walk through a tent or a vat.
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = rad * 0.7
		shape.height = 2.0
		cs.shape = shape
		cs.position.y = 1.0
		body.add_child(cs)
		body.transform = base
		root.add_child(body)
		count += 1
	for pid in by_kind:
		var xfs: Array = by_kind[pid]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = baked(pid)
		mm.instance_count = xfs.size()
		for j in xfs.size():
			mm.set_instance_transform(j, xfs[j])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Props"
		mmi.multimesh = mm
		root.add_child(mmi)
		if streamer.has_method("set_range"):
			streamer.set_range(mmi, 170.0)
	placed += count
	return count
