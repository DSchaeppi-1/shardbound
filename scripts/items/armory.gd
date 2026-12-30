extends RefCounted
## Everything held in a hand, built in code: 17 kinds of weapon and tool, 13
## things for the off hand, arrows and bolts, each made in the materials of its
## tier or guild (data/makes.json) with that maker's flourishes. One mesh a
## piece, one surface a material, shared by everybody who carries the same.
##
## The fist is at the origin; the thing points along +Z, its edge along +X.
## A model from the art pipeline takes over when there is one:
## res://assets/models/equipment/<item id>.glb, longest side along +Z.

const GLB := "res://assets/models/equipment/%s.glb"
static var _meshes := {}
static var _mats := {}
static var _makes := {}

# While a piece is being built: material name -> SurfaceTool.
var st := {}
var make: Dictionary
var style := ""
var rng := RandomNumberGenerator.new()


static func makes() -> Dictionary:
	if _makes.is_empty():
		_makes = GameData._load("makes.json")
	return _makes


## What an item is made of: its own "make", or the tier its kind belongs to.
static func make_of(id: String) -> String:
	id = id.get_slice("#", 0)
	var it: Dictionary = GameData.items.get(id, {})
	if it.has("make"):
		return str(it["make"])
	return {"stone_pick": "primitive", "stone_hatchet": "primitive", "wooden_club": "primitive", "spear": "hunter", "tranq_bolt": "hunter", "hunting_bow": "hunter",
		"aether_blade": "aethersteel", "walking_staff": "primitive", "storm_staff": "elemental", "wooden_shield": "primitive"}.get(id, "iron")


## Is there a finished model for this item? (else it is built here in code)
static func has_model(id: String) -> bool:
	return ResourceLoader.exists(GLB % id.get_slice("#", 0))


## The model of an item as it was made ("" kinds give null); weapon_moves.gd
## mount() lays it in a fist.
static func node(id: String) -> Node3D:
	id = id.get_slice("#", 0)
	var path := GLB % id
	if ResourceLoader.exists(path):
		var ps = load(path)
		if ps is PackedScene:
			return ps.instantiate()
	var it: Dictionary = GameData.items.get(id, {})
	var kind := str(it.get("class", it.get("held", it.get("ammo", ""))))
	if kind == "":
		return null
	var mi := MeshInstance3D.new()
	mi.mesh = mesh(kind, make_of(id))
	return mi


static func mesh(kind: String, make_: String) -> ArrayMesh:
	var key := kind + "|" + make_
	if not _meshes.has(key):
		var a := new()
		a.make = makes().get(make_, makes()["iron"])
		a.style = str(a.make.get("style", ""))
		a.rng.seed = hash(key)
		_meshes[key] = a._build(kind, make_)
	return _meshes[key]


static func material(make_: String, part: String) -> StandardMaterial3D:
	var key := make_ + "|" + part
	if _mats.has(key):
		return _mats[key]
	var d: Dictionary = makes().get(make_, {})
	var m := StandardMaterial3D.new()
	var c := Color.html(str(d.get(part, d.get("trim", "#888888"))))
	m.albedo_color = c
	match part:
		"head":
			m.metallic = float(d.get("head_metal", 0.0))
			m.roughness = float(d.get("head_rough", 0.6))
			m.rim_enabled = true
			m.rim = 0.25
			if float(d.get("head_metal", 0.0)) < 0.5:
				_grain(m, "stone", 3.0)
		"haft":
			m.roughness = 0.75
			_grain(m, "wood", 2.4)
			m.albedo_color = c.lightened(0.25)
		"wrap":
			m.roughness = 0.9
			_grain(m, "straw", 6.0)
			m.albedo_color = c.lightened(0.15)
		"trim":
			m.metallic = 0.75 if d.get("style", "") in ["rivets", "coins", "wings", "gears", "eyes", "leaves", "shards"] else 0.0
			m.roughness = 0.35 if m.metallic > 0.0 else 0.7
		"glow":
			m.emission_enabled = true
			m.emission = c
			m.emission_energy_multiplier = 1.5
			m.roughness = 0.2
	_mats[key] = m
	return m


static func _grain(m: StandardMaterial3D, tex: String, scale: float) -> void:
	m.albedo_texture = load("res://assets/textures/neutral/%s.jpg" % tex)
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * scale


# ------------------------------------------------------------------ shapes

func _tool(part: String) -> SurfaceTool:
	if part == "glow" and not make.has("glow"):
		part = "trim"
	if not st.has(part):
		var s := SurfaceTool.new()
		s.begin(Mesh.PRIMITIVE_TRIANGLES)
		st[part] = s
	return st[part]


func put(part: String, m: Mesh, at := Vector3.ZERO, rot := Vector3.ZERO, scl := Vector3.ONE) -> void:
	_tool(part).append_from(m, 0, Transform3D(Basis.from_euler(rot).scaled_local(scl), at))


static func rod(r0: float, r1: float, h: float, seg := 8) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.bottom_radius = r0
	c.top_radius = r1
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	return c


static func block(s: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = s
	return b


static func ball(r: float, seg := 10) -> SphereMesh:
	var b := SphereMesh.new()
	b.radius = r
	b.height = r * 2.0
	b.radial_segments = seg
	b.rings = seg / 2
	return b


static func ring(a: float, b: float) -> TorusMesh:
	var t := TorusMesh.new()
	t.inner_radius = a
	t.outer_radius = b
	t.rings = 22
	t.ring_segments = 7
	return t


## A shaft along Z from z0 to z1.
func shaft(part: String, z0: float, z1: float, r0: float, r1 := -1.0, seg := 8) -> void:
	put(part, rod(r0, r1 if r1 >= 0.0 else r0, z1 - z0, seg), Vector3(0, 0, (z0 + z1) * 0.5), Vector3(PI * 0.5, 0, 0))


## A ground blade: stations [z, left x, right x] with a ridge down the middle.
## `tf` turns and moves the lot.
func blade(part: String, stations: Array, thick: float, tf := Transform3D.IDENTITY) -> void:
	# its own mesh first: SurfaceTool loses loose vertices once an indexed mesh is appended
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	var row := func(k: Array) -> Array:
		var mid := (float(k[1]) + float(k[2])) * 0.5
		var w: float = absf(float(k[2]) - float(k[1]))
		var t := thick * clampf(w / 0.03, 0.08, 1.0)
		return [tf * Vector3(k[1], 0, k[0]), tf * Vector3(mid, t, k[0]), tf * Vector3(k[2], 0, k[0]), tf * Vector3(mid, -t, k[0])]
	for i in stations.size() - 1:
		var a: Array = row.call(stations[i])
		var b: Array = row.call(stations[i + 1])
		for j in 4:
			var n := (j + 1) % 4
			_quad(s, a[j], a[n], b[n], b[j])
	var f: Array = row.call(stations[0])
	_quad(s, f[3], f[2], f[1], f[0])
	var e: Array = row.call(stations[-1])
	_quad(s, e[0], e[1], e[2], e[3])
	s.index()
	_tool(part).append_from(s.commit(), 0, Transform3D.IDENTITY)


func _quad(s: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for t: Array in [[a, b, c], [a, c, d]]:
		var n: Vector3 = (t[2] - t[0]).cross(t[1] - t[0])
		if n.length() < 1e-9:
			continue
		n = n.normalized()
		for v: Vector3 in t:
			s.set_normal(n)
			s.set_uv(Vector2(v.x + v.y, v.z))
			s.add_vertex(v)


## A bent bar through points (bows, scythes, hooks).
func bend(part: String, pts: Array, r0: float, r1: float, flat := 1.0) -> void:
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var d := b - a
		var r := lerpf(r0, r1, float(i) / maxf(1.0, pts.size() - 2.0))
		var q := Quaternion(Vector3.UP, d.normalized()) if absf(d.normalized().y) < 0.999 else Quaternion.IDENTITY
		_tool(part).append_from(rod(r, lerpf(r, r1, 0.5 / pts.size()), d.length() + r * 0.5, 7), 0, Transform3D(Basis(q).scaled_local(Vector3(1, 1, flat)), (a + b) * 0.5))


func wraps(z0: float, z1: float, r: float, n := 5) -> void:
	for i in n:
		put("wrap", rod(r, r, (z1 - z0) / n * 0.8, 8), Vector3(0, 0, lerpf(z0, z1, (i + 0.5) / n)), Vector3(PI * 0.5 + 0.12, 0, 0))


func gem(at: Vector3, r: float, part := "glow") -> void:
	put(part, rod(r * 0.8, 0.0, r * 1.6, 6), at + Vector3(0, 0, r * 0.8), Vector3(PI * 0.5, 0, 0))
	put(part, rod(r * 0.8, 0.0, r * 1.1, 6), at - Vector3(0, 0, r * 0.55), Vector3(-PI * 0.5, 0, 0))


## The maker's mark on a head: around `at`, about `r` wide.
func flourish(at: Vector3, r: float) -> void:
	match style:
		"twine":
			for i in 3:
				put("wrap", ring(r * 0.55, r * 0.75), at + Vector3(0, 0, (i - 1) * r * 0.3), Vector3(PI * 0.5, 0, 0.25 * (i - 1)))
		"barbs", "thorns":
			for i in 5:
				var a := TAU * i / 5.0 + 0.4
				put("trim", rod(r * 0.16, 0.0, r * 0.95, 6), at + Vector3(cos(a), sin(a), 0) * r * 0.75, Vector3(0, 0, a - PI * 0.5) + Vector3(0.3, 0, 0))
		"rivets":
			for i in 4:
				var a := TAU * i / 4.0 + PI * 0.25
				put("trim", ball(r * 0.17, 6), at + Vector3(cos(a), sin(a), 0) * r * 0.62)
		"crystals":
			gem(at + Vector3(0, r * 0.62, 0), r * 0.42)
			gem(at - Vector3(0, r * 0.62, 0), r * 0.42)
			put("trim", rod(r * 0.2, 0.0, r * 0.8, 5), at + Vector3(r * 0.6, r * 0.3, 0), Vector3(0.4, 0, -0.9))
		"shards":
			for i in 3:
				var a := TAU * i / 3.0
				gem(at + Vector3(cos(a), sin(a), 0.3) * r * 1.15, r * 0.24)
			put("glow", ring(r * 0.62, r * 0.7), at, Vector3(PI * 0.5, 0, 0))
		"wings":
			for sx: float in [-1.0, 1.0]:
				for i in 3:
					blade("trim", [[0.0, 0.0, r * 0.3], [r * (1.5 - i * 0.35), r * 0.1, r * 0.12]], r * 0.07, Transform3D(Basis.from_euler(Vector3(0, sx * (1.0 + i * 0.28), 0)), at + Vector3(sx * r * 0.35, 0, -i * r * 0.2)))
			put("haft", ball(r * 0.3), at + Vector3(0, r * 0.35, 0), Vector3.ZERO, Vector3(1, 0.6, 1))
			put("haft", ball(r * 0.3), at - Vector3(0, r * 0.35, 0), Vector3.ZERO, Vector3(1, 0.6, 1))
		"gears":
			for sy: float in [-1.0, 1.0]:
				put("trim", rod(r * 0.6, r * 0.6, r * 0.16, 14), at + Vector3(0, sy * r * 0.6, 0))
				for i in 8:
					var a := TAU * i / 8.0
					put("trim", block(Vector3(r * 0.2, r * 0.16, r * 0.24)), at + Vector3(cos(a) * r * 0.68, sy * r * 0.6, sin(a) * r * 0.68), Vector3(0, -a + PI * 0.5, 0))
				put("glow", ball(r * 0.18, 6), at + Vector3(0, sy * r * 0.7, 0))
		"caps":
			for i in 4:
				var a := TAU * i / 4.0 + 0.5
				var q := at + Vector3(cos(a), sin(a), 0) * r * 0.85 + Vector3(0, 0, (i - 1.5) * r * 0.3)
				put("trim", ball(r * (0.3 - 0.03 * i), 8), q, Vector3(0, 0, a - PI * 0.5), Vector3(1, 0.5, 1))
			put("glow", ball(r * 0.24, 7), at + Vector3(r * 0.4, r * 0.55, 0))
		"coins":
			for sy: float in [-1.0, 1.0]:
				put("trim", rod(r * 0.42, r * 0.42, r * 0.12, 16), at + Vector3(0, sy * r * 0.55, 0))
			for i in 3:
				put("trim", ring(r * 0.62, r * 0.76), at + Vector3(0, 0, (i - 1) * r * 0.5), Vector3(PI * 0.5, 0, 0))
		"embers":
			for i in 4:
				var a := TAU * i / 4.0
				put("glow", block(Vector3(r * 0.09, r * 0.09, r * 1.5)), at + Vector3(cos(a), sin(a), 0) * r * 0.55, Vector3(0.2 * sin(a), 0.2 * cos(a), 0.3))
				put("head", rod(r * 0.2, 0.0, r * 0.9, 5), at + Vector3(cos(a + 0.7), sin(a + 0.7), 0) * r * 0.8, Vector3(0, 0, a + 0.7 - PI * 0.5))
		"vines":
			for i in 12:
				var a := i * 0.9
				put("wrap", ball(r * 0.17, 6), at + Vector3(cos(a) * r * 0.6, sin(a) * r * 0.6, (i - 6) * r * 0.2))
			gem(at + Vector3(0, r * 0.6, 0), r * 0.36)
			gem(at - Vector3(0, r * 0.6, 0), r * 0.36)
		"eyes":
			for sy: float in [-1.0, 1.0]:
				put("trim", ring(r * 0.3, r * 0.42), at + Vector3(0, sy * r * 0.5, 0), Vector3.ZERO, Vector3(1.3, 1, 0.8))
				put("glow", ball(r * 0.24, 8), at + Vector3(0, sy * r * 0.5, 0))
		"leaves":
			for i in 5:
				var a := TAU * i / 5.0
				blade("head", [[0.0, -0.002, 0.002], [r * 0.6, -r * 0.24, r * 0.24], [r * 1.3, -0.001, 0.001]], r * 0.05, Transform3D(Basis.from_euler(Vector3(-0.7, 0, a)), at + Vector3(0, 0, -r * 0.2)))
			put("trim", ball(r * 0.26, 8), at + Vector3(0, r * 0.45, 0))
			put("trim", ball(r * 0.26, 8), at - Vector3(0, r * 0.45, 0))
		"tubes":
			for sx: float in [-1.0, 1.0]:
				put("glow", rod(r * 0.15, r * 0.15, r * 2.0, 8), at + Vector3(sx * r * 0.62, 0, 0), Vector3(PI * 0.5, 0, 0))
				put("trim", ring(r * 0.12, r * 0.24), at + Vector3(sx * r * 0.62, 0, r * 0.8), Vector3(PI * 0.5, 0, 0))
				put("trim", ring(r * 0.12, r * 0.24), at + Vector3(sx * r * 0.62, 0, -r * 0.8), Vector3(PI * 0.5, 0, 0))


# ------------------------------------------------------------------ kinds

func _build(kind: String, make_: String) -> ArrayMesh:
	if has_method("_" + kind):
		call("_" + kind)
	else:
		_club()
	var out := ArrayMesh.new()
	for part: String in st:
		(st[part] as SurfaceTool).commit(out)
		out.surface_set_material(out.get_surface_count() - 1, material(make_, part))
	return out


## Rough edges for knapped stone and obsidian: the outline jitters.
func _edge(list: Array) -> Array:
	if style not in ["twine", "embers", "barbs"]:
		return list
	var out: Array = []
	for i in list.size():
		var k: Array = list[i]
		out.append(k)
		if i < list.size() - 1:
			var n: Array = list[i + 1]
			for u: float in [0.33, 0.66]:
				var w := absf(float(k[2]) - float(k[1])) * 0.14
				out.append([lerpf(k[0], n[0], u), lerpf(k[1], n[1], u) + rng.randf_range(-w, w), lerpf(k[2], n[2], u) + rng.randf_range(-w, w)])
	return out


func _hilt(guard: float, z: float, r := 0.017) -> void:
	shaft("haft", -0.09, z, r)
	wraps(-0.07, z - 0.02, r * 1.25, 5)
	put("trim", ball(r * 1.7, 8), Vector3(0, 0, -0.105))
	put("trim", block(Vector3(guard, 0.032, 0.03)), Vector3(0, 0, z))
	for sx: float in [-1.0, 1.0]:
		put("trim", ball(0.021, 7), Vector3(sx * guard * 0.5, 0, z))
	flourish(Vector3(0, 0, z), 0.05)


func _dagger() -> void:
	_hilt(0.12, 0.075, 0.014)
	blade("head", _edge([[0.08, -0.026, 0.026], [0.2, -0.03, 0.03], [0.32, -0.02, 0.022], [0.4, 0.0, 0.002]]), 0.009)
	if make.has("glow"):
		put("glow", block(Vector3(0.007, 0.021, 0.2)), Vector3(0, 0, 0.2))


func _sword() -> void:
	_hilt(0.22, 0.1)
	blade("head", _edge([[0.105, -0.034, 0.034], [0.2, -0.031, 0.031], [0.62, -0.029, 0.029], [0.78, -0.022, 0.022], [0.9, 0.0, 0.001]]), 0.011)
	if make.has("glow"):
		put("glow", block(Vector3(0.009, 0.025, 0.5)), Vector3(0, 0, 0.38))


func _rapier() -> void:
	_hilt(0.17, 0.09, 0.014)
	blade("head", [[0.09, -0.014, 0.014], [0.7, -0.01, 0.01], [1.02, 0.0, 0.001]], 0.009)
	for i in 5:                                    # the basket
		var a := -0.5 + i * 0.5
		bend("trim", [Vector3(cos(a) * 0.03, sin(a) * 0.03, 0.09), Vector3(cos(a) * 0.075, sin(a) * 0.075, 0.03), Vector3(cos(a) * 0.05, sin(a) * 0.05, -0.05), Vector3(0, 0, -0.09)], 0.005, 0.005)
	put("trim", rod(0.055, 0.03, 0.02, 16), Vector3(0, 0, 0.1), Vector3(PI * 0.5, 0, 0))


func _cleaver() -> void:
	_hilt(0.13, 0.12, 0.021)
	blade("head", _edge([[0.13, -0.03, 0.05], [0.24, -0.04, 0.15], [0.55, -0.045, 0.19], [0.82, -0.05, 0.21], [0.93, -0.055, 0.06]]), 0.02)
	for i in 4:
		put("glow", block(Vector3(0.012, 0.043, 0.13)), Vector3(0.04 + 0.03 * (i % 2), 0, 0.28 + i * 0.15), Vector3(0, 0.5 - i * 0.35, 0))


func _claw() -> void:
	put("head", rod(0.07, 0.055, 0.2, 10), Vector3(0, 0.02, -0.06), Vector3(PI * 0.5, 0, 0), Vector3(1, 1, 0.7))
	put("trim", block(Vector3(0.15, 0.05, 0.05)), Vector3(0, 0.04, 0.05))
	flourish(Vector3(0, 0.05, -0.06), 0.06)
	for i in 3:
		var x := (i - 1) * 0.05
		blade("head", [[0.06, x - 0.012, x + 0.012], [0.28, x * 1.25 - 0.014, x * 1.25 + 0.012], [0.5, x * 1.1, x * 1.1 + 0.001]], 0.008, Transform3D(Basis.from_euler(Vector3(-0.12, 0, 0)), Vector3(0, 0.05, 0)))
		put("glow", rod(0.006, 0.006, 0.2, 6), Vector3(x, 0.068, 0.15), Vector3(PI * 0.5 - 0.05, 0, 0))


func _haft(z0: float, z1: float, r := 0.019) -> void:
	shaft("haft", z0, z1, r * 1.05, r * 0.95)
	wraps(-0.07, 0.09, r * 1.22, 6)
	put("trim", ball(r * 1.35, 8), Vector3(0, 0, z0))


## A bearded axe head at z, reaching `w` out and `h` along the edge.
func _axe_head(z: float, w: float, h: float, side := 1.0, thick := 0.016) -> void:
	var tf := Transform3D(Basis(Vector3(0, 0, -side), Vector3(0, 1, 0), Vector3(side, 0, 0)), Vector3(0, 0, z))
	blade("head", _edge([[0.0, -0.045, 0.045], [w * 0.4, -h * 0.34, h * 0.3], [w * 0.8, -h * 0.6, h * 0.46], [w, -h * 0.68, h * 0.44]]) if style != "wings" else [[0.0, -0.045, 0.045], [w * 0.5, -h * 0.3, h * 0.3], [w, -h * 0.55, h * 0.55]], thick, tf)
	if make.has("glow"):
		put("glow", block(Vector3(0.012, thick * 2.3, h * 0.5)), Vector3(side * w * 0.55, 0, z))


func _axe() -> void:
	_haft(-0.18, 0.66)
	_axe_head(0.56, 0.21, 0.24)
	put("trim", rod(0.032, 0.032, 0.12, 8), Vector3(0, 0, 0.56), Vector3(PI * 0.5, 0, 0))
	put("head", rod(0.02, 0.0, 0.1, 6), Vector3(-0.07, 0, 0.56), Vector3(0, 0, PI * 0.5))
	flourish(Vector3(0, 0, 0.45), 0.05)


func _hatchet() -> void:
	_haft(-0.15, 0.5, 0.017)
	_axe_head(0.43, 0.15, 0.15)
	put("wrap" if style == "twine" else "trim", rod(0.028, 0.028, 0.08, 8), Vector3(0, 0, 0.43), Vector3(PI * 0.5, 0, 0))
	flourish(Vector3(0, 0, 0.35), 0.036)


func _greataxe() -> void:
	_haft(-0.4, 0.95, 0.023)
	_axe_head(0.8, 0.29, 0.36, 1.0, 0.022)
	_axe_head(0.8, 0.22, 0.28, -1.0, 0.022)
	for i in 6:                                    # teeth along the edge
		put("trim", rod(0.016, 0.0, 0.07, 6), Vector3(0.29, 0, 0.62 + i * 0.066), Vector3(0, 0, -PI * 0.5))
	flourish(Vector3(0, 0, 0.6), 0.065)


func _pick() -> void:
	_haft(-0.18, 0.6)
	bend("head", [Vector3(-0.24, 0, 0.44), Vector3(-0.12, 0, 0.53), Vector3(0, 0, 0.56), Vector3(0.12, 0, 0.53), Vector3(0.24, 0, 0.44)], 0.026, 0.02, 0.8)
	blade("head", [[0.0, -0.02, 0.02], [0.12, -0.001, 0.001]], 0.018, Transform3D(Basis.from_euler(Vector3(0, PI - 0.86, 0)), Vector3(0.23, 0, 0.45)))
	blade("head", [[0.0, -0.02, 0.02], [0.08, -0.035, 0.035]], 0.012, Transform3D(Basis.from_euler(Vector3(0, PI + 0.86, 0)), Vector3(-0.23, 0, 0.45)))
	put("wrap" if style == "twine" else "trim", rod(0.034, 0.034, 0.07, 8), Vector3(0, 0, 0.555), Vector3(PI * 0.5, 0, 0))
	flourish(Vector3(0, 0, 0.46), 0.042)


func _club() -> void:
	shaft("haft", -0.14, 0.62, 0.02, 0.06, 9)
	put("haft", ball(0.062, 9), Vector3(0, 0, 0.62))
	wraps(-0.1, 0.08, 0.027, 6)
	for i in 9:
		var a := i * 2.4
		put("head", rod(0.014, 0.0, 0.06, 5), Vector3(cos(a) * 0.06, sin(a) * 0.06, 0.36 + i * 0.032), Vector3(0, 0, a - PI * 0.5))


func _mace() -> void:
	_haft(-0.17, 0.52)
	put("head", ball(0.06, 10), Vector3(0, 0, 0.58))
	for i in 7:
		var a := TAU * i / 7.0
		blade("head", [[-0.09, 0.0, 0.05], [-0.02, 0.0, 0.1], [0.06, 0.0, 0.085], [0.11, 0.0, 0.03]], 0.012, Transform3D(Basis.from_euler(Vector3(0, 0, a)), Vector3(0, 0, 0.58)))
	put("trim", rod(0.022, 0.0, 0.08, 7), Vector3(0, 0, 0.7), Vector3(PI * 0.5, 0, 0))
	put("glow", ring(0.055, 0.07), Vector3(0, 0, 0.58), Vector3(PI * 0.5, 0, 0))
	flourish(Vector3(0, 0, 0.44), 0.04)


func _hammer() -> void:
	_haft(-0.32, 0.86, 0.022)
	if style in ["twine", "barbs"]:
		put("head", ball(0.13, 8), Vector3(0, 0, 0.82), Vector3(0.2, 0.3, 0), Vector3(1.5, 0.8, 0.85))
		for i in 3:
			put("wrap", ring(0.1, 0.13), Vector3((i - 1) * 0.05, 0, 0.82), Vector3(0, 0, PI * 0.5), Vector3(1, 1, 1))
	else:
		put("head", block(Vector3(0.32, 0.14, 0.15)), Vector3(0, 0, 0.82))
		for sx: float in [-1.0, 1.0]:
			put("head", block(Vector3(0.05, 0.17, 0.18)), Vector3(sx * 0.17, 0, 0.82))
			put("glow", block(Vector3(0.012, 0.155, 0.165)), Vector3(sx * 0.12, 0, 0.82))
	put("trim", rod(0.034, 0.02, 0.09, 8), Vector3(0, 0, 0.93), Vector3(PI * 0.5, 0, 0))
	flourish(Vector3(0, 0, 0.68), 0.06)


func _maul() -> void:
	_haft(-0.35, 0.8, 0.024)
	put("head", rod(0.105, 0.105, 0.34, 16), Vector3(0, 0, 0.84), Vector3(0, 0, PI * 0.5))
	for x: float in [-0.17, -0.06, 0.06, 0.17]:
		put("trim", ring(0.095, 0.122), Vector3(x, 0, 0.84), Vector3(0, 0, PI * 0.5))
	put("trim", rod(0.05, 0.05, 0.1, 12), Vector3(0.22, 0, 0.84), Vector3(0, 0, PI * 0.5))      # the piston
	put("head", rod(0.09, 0.09, 0.05, 16), Vector3(0.29, 0, 0.84), Vector3(0, 0, PI * 0.5))
	for i in 3:
		put("trim", rod(0.014, 0.014, 0.1, 7), Vector3(-0.08 + i * 0.06, 0.12, 0.88), Vector3(0.3, 0, 0))
	put("glow", rod(0.07, 0.07, 0.02, 14), Vector3(-0.18, 0, 0.84), Vector3(0, 0, PI * 0.5))
	flourish(Vector3(0, 0, 0.64), 0.06)


func _pole(z0: float, z1: float) -> void:
	shaft("haft", z0, z1, 0.019, 0.017)
	wraps(-0.1, 0.12, 0.024, 6)
	put("trim", rod(0.0, 0.021, 0.07, 7), Vector3(0, 0, z0 - 0.03), Vector3(PI * 0.5, 0, 0))


func _spear() -> void:
	_pole(-0.5, 1.12)
	blade("head", _edge([[1.1, -0.018, 0.018], [1.19, -0.05, 0.05], [1.3, -0.032, 0.032], [1.44, 0.0, 0.001]]), 0.014)
	put("trim", rod(0.026, 0.02, 0.1, 8), Vector3(0, 0, 1.09), Vector3(PI * 0.5, 0, 0))
	if make.has("glow"):
		put("glow", block(Vector3(0.01, 0.03, 0.14)), Vector3(0, 0, 1.22))
	flourish(Vector3(0, 0, 1.02), 0.042)


func _javelin() -> void:
	_pole(-0.45, 0.95)
	for i in 3:
		gem(Vector3(0, 0, 1.0 + i * 0.09), 0.05 - i * 0.013, "head")
	gem(Vector3(0, 0, 1.12), 0.03)
	flourish(Vector3(0, 0, 0.88), 0.05)


func _halberd() -> void:
	_pole(-0.55, 1.15)
	_axe_head(1.02, 0.23, 0.34)
	blade("head", [[1.14, -0.02, 0.02], [1.24, -0.034, 0.034], [1.46, 0.0, 0.001]], 0.013)
	blade("head", [[0.0, -0.03, 0.03], [0.16, -0.001, 0.001]], 0.013, Transform3D(Basis.from_euler(Vector3(0, -PI * 0.5 - 0.25, 0)), Vector3(0, 0, 1.04)))
	put("trim", rod(0.03, 0.03, 0.2, 8), Vector3(0, 0, 1.03), Vector3(PI * 0.5, 0, 0))
	flourish(Vector3(0, 0, 0.86), 0.06)


func _glaive() -> void:
	_pole(-0.5, 0.95)
	blade("head", [[0.94, -0.022, 0.022], [1.06, -0.03, 0.055], [1.26, -0.012, 0.075], [1.44, 0.025, 0.07], [1.56, 0.075, 0.076]], 0.012)
	put("glow", block(Vector3(0.008, 0.026, 0.3)), Vector3(0.022, 0, 1.2), Vector3(0, 0.08, 0))
	put("trim", ring(0.03, 0.045), Vector3(0, 0, 0.93), Vector3(PI * 0.5, 0, 0))
	flourish(Vector3(0, 0, 0.84), 0.05)


func _scythe() -> void:
	bend("haft", [Vector3(0.03, 0, -0.55), Vector3(0, 0, -0.1), Vector3(0, 0, 0.4), Vector3(0.03, 0, 0.8), Vector3(0.0, 0, 1.12)], 0.021, 0.019)
	wraps(-0.1, 0.12, 0.027, 6)
	put("trim", rod(0.014, 0.014, 0.12, 7), Vector3(0.06, 0, 0.42), Vector3(0, 0, PI * 0.5))
	var pts: Array = []
	for i in 8:
		var u := i / 7.0
		pts.append([u * 0.78, -0.055 * (1.0 - u) - 0.34 * u * u, 0.05 * (1.0 - u) - 0.335 * u * u + 0.02 * (1.0 - u)])
	blade("head", pts, 0.014, Transform3D(Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(1, 0, 0)), Vector3(0, 0, 1.08)))
	flourish(Vector3(0, 0, 1.02), 0.07)


func _staff() -> void:
	shaft("haft", -0.62, 0.92, 0.021, 0.024)
	wraps(-0.1, 0.1, 0.028, 6)
	put("trim", rod(0.016, 0.024, 0.08, 8), Vector3(0, 0, -0.63), Vector3(PI * 0.5, 0, 0))
	for sx: float in [-1.0, 1.0]:                  # a crook on both sides of the stone
		bend("haft" if style in ["twine", "barbs", "thorns", "vines"] else "trim", [Vector3(0, 0, 0.88), Vector3(sx * 0.075, 0, 0.98), Vector3(sx * 0.085, 0, 1.1), Vector3(sx * 0.03, 0, 1.2)], 0.017, 0.009)
	gem(Vector3(0, 0, 1.07), 0.055, "glow" if make.has("glow") else "head")
	if style == "twine":
		put("wrap", ring(0.02, 0.04), Vector3(0, 0, 0.98), Vector3(PI * 0.5, 0, 0))
	flourish(Vector3(0, 0, 0.84), 0.05)


## The bow stands up in the fist: its limbs run along Y, the string behind.
func _bow_of(h: float, r: float, curl: float) -> void:
	for sy: float in [-1.0, 1.0]:
		bend("haft", [Vector3(0, 0, 0.03), Vector3(0, sy * h * 0.3, 0.075), Vector3(0, sy * h * 0.62, 0.05), Vector3(0, sy * h * 0.88, -0.05), Vector3(0, sy * h, -0.05 + curl)], r, r * 0.45)
		put("trim", ring(r * 0.7, r * 1.15), Vector3(0, sy * h * 0.62, 0.05))
		put("head", rod(r * 0.6, 0.0, 0.06, 6), Vector3(0, sy * (h + 0.02), -0.04 + curl), Vector3(0.0 if sy > 0.0 else PI, 0, 0))
	put("wrap", rod(r * 1.25, r * 1.25, 0.13, 8), Vector3(0, 0, 0.03))
	put("wrap", rod(0.0035, 0.0035, h * 1.9, 4), Vector3(0, 0, -0.065))
	for sy: float in [-1.0, 1.0]:
		if make.has("glow"):
			gem(Vector3(0, sy * h * 0.3, 0.1), 0.022)
	flourish(Vector3(0, h * 0.18, 0.05), 0.04)


func _bow() -> void:
	_bow_of(0.62, 0.019, 0.05)


func _longbow() -> void:
	_bow_of(0.86, 0.022, 0.09)
	for i in 8:
		var y := -0.7 + i * 0.2
		blade("head", [[0.0, -0.002, 0.002], [0.05, -0.022, 0.022], [0.11, 0.0, 0.001]], 0.004, Transform3D(Basis.from_euler(Vector3(-0.6 + 0.3 * (i % 3), 0.8 * (1 if i % 2 else -1), 0)), Vector3(0, y, 0.06)))
	for i in 4:
		put("trim", ball(0.02, 7), Vector3(0.015, -0.5 + i * 0.33, 0.085))


func _crossbow() -> void:
	put("haft", block(Vector3(0.05, 0.06, 0.62)), Vector3(0, 0.02, 0.18))
	put("haft", block(Vector3(0.045, 0.1, 0.16)), Vector3(0, -0.02, -0.16), Vector3(0.25, 0, 0))
	bend("head", [Vector3(-0.32, 0.05, 0.27), Vector3(-0.2, 0.05, 0.4), Vector3(0, 0.05, 0.45), Vector3(0.2, 0.05, 0.4), Vector3(0.32, 0.05, 0.27)], 0.02, 0.013)
	for sx: float in [-1.0, 1.0]:
		bend("wrap", [Vector3(sx * 0.32, 0.055, 0.27), Vector3(0, 0.06, 0.1)], 0.003, 0.003)
	put("trim", block(Vector3(0.062, 0.03, 0.09)), Vector3(0, 0.06, 0.1))
	put("trim", ring(0.03, 0.042), Vector3(0, 0.02, 0.52), Vector3(PI * 0.5, 0, 0))
	put("haft", rod(0.008, 0.008, 0.36, 6), Vector3(0, 0.065, 0.3), Vector3(PI * 0.5, 0, 0))
	put("glow", rod(0.016, 0.0, 0.07, 6), Vector3(0, 0.065, 0.51), Vector3(PI * 0.5, 0, 0))
	flourish(Vector3(0, 0.02, 0.36), 0.045)


# ------------------------------------------------------------------ off hand
# Shields face +Y with their long side along Z; the arm is behind them.

func _shield_round() -> void:
	put("haft", rod(0.29, 0.27, 0.03, 26))
	put("trim", ring(0.262, 0.302), Vector3(0, 0.004, 0))
	for i in 5:
		put("wrap", block(Vector3(0.004, 0.034, sqrt(maxf(0.0, 0.0729 - pow((i - 2) * 0.095, 2.0))) * 2.0)), Vector3((i - 2) * 0.095, 0.0, 0))
	put("head", ball(0.09, 14), Vector3(0, 0.005, 0), Vector3.ZERO, Vector3(1, 0.6, 1))
	for i in 8:
		var a := TAU * i / 8.0
		put("head", ball(0.014, 6), Vector3(cos(a) * 0.28, 0.022, sin(a) * 0.28))
	_boss(0.11, 0.045)


## The maker's mark laid flat on a shield.
func _boss(r: float, y: float) -> void:
	match style:
		"barbs", "thorns", "embers":
			for i in 8:
				var a := TAU * i / 8.0 + 0.2
				put("trim" if style != "embers" else "head", rod(0.018, 0.0, 0.1, 6), Vector3(cos(a) * r * 1.6, y * 0.8, sin(a) * r * 1.6), Vector3(sin(a) * 0.7, 0, -cos(a) * 0.7))
			if style == "embers":
				put("glow", ball(0.05, 9), Vector3(0, y + 0.015, 0), Vector3.ZERO, Vector3(1, 0.6, 1))
		"crystals", "shards", "vines":
			for i in 4:
				var a := TAU * i / 4.0
				put("glow", rod(0.018, 0.0, 0.08, 6), Vector3(cos(a) * r * 1.5, y * 0.6, sin(a) * r * 1.5), Vector3(sin(a) * 1.35, 0, -cos(a) * 1.35))
			put("glow", ball(0.035, 9), Vector3(0, y + 0.02, 0))
		"coins", "rivets", "gears":
			put("trim", ring(r * 1.3, r * 1.45), Vector3(0, y * 0.5, 0))
		"tubes", "eyes":
			put("glow", ring(r * 1.3, r * 1.4), Vector3(0, y * 0.5, 0))


func _shield_tall() -> void:
	blade("haft", [[-0.42, -0.03, 0.03], [-0.3, -0.19, 0.19], [0.0, -0.24, 0.24], [0.36, -0.24, 0.24], [0.42, -0.2, 0.2]], 0.03)
	for e: Array in [[Vector3(-0.235, 0.005, 0.2), 0.42], [Vector3(0.235, 0.005, 0.2), 0.42]]:
		put("trim", block(Vector3(0.025, 0.03, e[1])), e[0])
	put("trim", block(Vector3(0.44, 0.03, 0.025)), Vector3(0, 0.005, 0.41))
	put("head", block(Vector3(0.05, 0.03, 0.72)), Vector3(0, 0.026, 0.02))
	put("head", block(Vector3(0.36, 0.03, 0.05)), Vector3(0, 0.026, 0.16))
	put("head", ball(0.07, 12), Vector3(0, 0.03, 0.16), Vector3.ZERO, Vector3(1, 0.6, 1))
	if style == "wings":
		for sx: float in [-1.0, 1.0]:
			for i in 4:
				blade("trim", [[0.0, -0.02, 0.02], [0.13, -0.024, 0.024], [0.2 - i * 0.02, 0.0, 0.001]], 0.007, Transform3D(Basis.from_euler(Vector3(0, sx * (0.5 + i * 0.36), 0)), Vector3(sx * 0.03, 0.055, 0.17 - i * 0.012)))
	_boss(0.1, 0.05)


func _cogshield() -> void:
	put("head", rod(0.24, 0.24, 0.04, 24))
	for i in 12:
		var a := TAU * i / 12.0
		put("head", block(Vector3(0.075, 0.04, 0.07)), Vector3(cos(a) * 0.265, 0, sin(a) * 0.265), Vector3(0, -a, 0))
	put("trim", ring(0.17, 0.205), Vector3(0, 0.022, 0))
	for i in 6:
		put("trim", block(Vector3(0.16, 0.02, 0.028)), Vector3(cos(TAU * i / 6.0) * 0.1, 0.028, sin(TAU * i / 6.0) * 0.1), Vector3(0, -TAU * i / 6.0, 0))
	put("trim", rod(0.06, 0.05, 0.05, 14), Vector3(0, 0.035, 0))
	put("glow", ball(0.03, 9), Vector3(0, 0.062, 0))


func _buckler() -> void:
	put("head", ball(0.19, 14), Vector3.ZERO, Vector3.ZERO, Vector3(1, 0.35, 1))
	put("trim", ring(0.165, 0.2))
	for i in 9:
		var a := TAU * i / 9.0
		put("head", rod(0.022, 0.0, 0.11, 6), Vector3(cos(a) * 0.17, 0.045, sin(a) * 0.17), Vector3(sin(a) * 0.9, 0, -cos(a) * 0.9))
		put("glow", block(Vector3(0.1, 0.012, 0.01)), Vector3(cos(a + 0.35) * 0.1, 0.058, sin(a + 0.35) * 0.1), Vector3(0, -a - 0.35, 0.28))
	put("glow", ball(0.045, 10), Vector3(0, 0.066, 0))


## Things held up in the left hand, standing along +Z.
func _totem() -> void:
	shaft("haft", -0.16, 0.2, 0.02, 0.026)
	wraps(-0.05, 0.05, 0.027, 4)
	put("trim", ball(0.065, 10), Vector3(0, 0, 0.26), Vector3.ZERO, Vector3(0.95, 0.9, 1.15))        # a carved skull
	put("trim", block(Vector3(0.06, 0.045, 0.06)), Vector3(0, 0.05, 0.215))
	for sx: float in [-1.0, 1.0]:
		put("haft", ball(0.017, 7), Vector3(sx * 0.025, 0.052, 0.27))
		bend("trim", [Vector3(sx * 0.045, 0, 0.3), Vector3(sx * 0.12, 0, 0.34), Vector3(sx * 0.14, 0, 0.43)], 0.014, 0.004)
	for i in 3:
		put("wrap", rod(0.005, 0.005, 0.12, 5), Vector3((i - 1) * 0.03, 0.03, 0.12), Vector3(PI * 0.5 + 0.3, 0, (i - 1) * 0.2))
	flourish(Vector3(0, 0, 0.17), 0.045)


func _hang(z: float) -> void:                      # a ring to hold and a chain
	put("trim", ring(0.028, 0.038), Vector3(0, 0, 0))
	for i in 4:
		put("trim", ring(0.008, 0.014), Vector3(0, 0, -0.05 - i * absf(z + 0.05) / 4.0), Vector3(0, 0, (i % 2) * PI * 0.5))


func _lantern() -> void:
	_hang(-0.16)
	put("haft", rod(0.0, 0.075, 0.06, 8), Vector3(0, 0, -0.2), Vector3(-PI * 0.5, 0, 0))
	put("glow", ball(0.052, 10), Vector3(0, 0, -0.29))
	for i in 6:
		var a := TAU * i / 6.0
		bend("head", [Vector3(cos(a) * 0.05, sin(a) * 0.05, -0.22), Vector3(cos(a) * 0.075, sin(a) * 0.075, -0.29), Vector3(cos(a) * 0.05, sin(a) * 0.05, -0.36)], 0.007, 0.007)
	put("haft", rod(0.06, 0.06, 0.025, 8), Vector3(0, 0, -0.37), Vector3(PI * 0.5, 0, 0))
	put("trim", ball(0.03, 8), Vector3(0.05, 0.03, -0.19), Vector3.ZERO, Vector3(1.2, 0.6, 1.2))


func _censer() -> void:
	_hang(-0.2)
	put("glow", ball(0.065, 12), Vector3(0, 0, -0.3))
	put("head", rod(0.05, 0.075, 0.05, 12), Vector3(0, 0, -0.235), Vector3(-PI * 0.5, 0, 0))
	put("head", rod(0.075, 0.03, 0.06, 12), Vector3(0, 0, -0.365), Vector3(-PI * 0.5, 0, 0))
	put("trim", ring(0.062, 0.078), Vector3(0, 0, -0.3), Vector3(PI * 0.5, 0, 0))
	for sx: float in [-1.0, 1.0]:
		put("trim", rod(0.01, 0.01, 0.09, 7), Vector3(sx * 0.072, 0, -0.3), Vector3(PI * 0.5, 0, 0))


func _tome() -> void:
	put("head", block(Vector3(0.2, 0.07, 0.27)), Vector3(0.05, 0, 0.06))
	var pages := block(Vector3(0.19, 0.05, 0.25))
	put("haft", pages, Vector3(0.062, 0, 0.06))
	for sx: float in [-0.045, 0.145]:
		for sz: float in [-0.07, 0.19]:
			for sy: float in [-0.036, 0.036]:
				put("trim", block(Vector3(0.04, 0.012, 0.04)), Vector3(sx, sy, sz))
	put("trim", rod(0.035, 0.035, 0.016, 18), Vector3(0.05, 0.04, 0.06))
	put("trim", block(Vector3(0.03, 0.082, 0.05)), Vector3(0.15, 0, 0.06))
	put("trim", ring(0.05, 0.058), Vector3(0.05, 0.038, 0.06))


func _stormorb() -> void:
	put("glow", ball(0.07, 12), Vector3(0, 0, 0.13))
	for i in 5:
		var a := TAU * i / 5.0
		bend("haft", [Vector3(0, 0, -0.02), Vector3(cos(a) * 0.07, sin(a) * 0.07, 0.05), Vector3(cos(a + 0.4) * 0.095, sin(a + 0.4) * 0.095, 0.14), Vector3(cos(a + 0.8) * 0.045, sin(a + 0.8) * 0.045, 0.23)], 0.011, 0.005)
	shaft("haft", -0.12, 0.0, 0.016, 0.022)
	wraps(-0.08, 0.0, 0.024, 3)


func _eye() -> void:
	put("head", ball(0.075, 14), Vector3(0, 0, 0.12))
	put("glow", ball(0.034, 10), Vector3(0, 0.055, 0.12))
	put("trim", ring(0.083, 0.098), Vector3(0, 0, 0.12), Vector3.ZERO, Vector3(1.35, 1, 0.95))
	for sx: float in [-1.0, 1.0]:
		bend("trim", [Vector3(0, 0, -0.02), Vector3(sx * 0.07, 0, 0.02), Vector3(sx * 0.12, 0, 0.1)], 0.009, 0.006)
	for i in 5:
		put("trim", rod(0.007, 0.0, 0.05, 5), Vector3((i - 2) * 0.045, 0, 0.225 - absf(i - 2.0) * 0.018), Vector3(PI * 0.5, 0, (i - 2) * -0.0))
	shaft("trim", -0.11, 0.0, 0.013)


func _talisman() -> void:
	put("haft", ball(0.075, 12), Vector3(0, 0, 0.12), Vector3.ZERO, Vector3(0.85, 0.6, 1.35))
	put("trim", ball(0.03, 9), Vector3(0, 0.04, 0.12))
	for i in 6:
		blade("trim", [[0.0, -0.002, 0.002], [0.06, -0.02, 0.02], [0.12, 0.0, 0.001]], 0.004, Transform3D(Basis.from_euler(Vector3(0, -1.2 + i * 0.48, 0)), Vector3(0, 0.032, 0.13)))
	for sx: float in [-1.0, 1.0]:
		blade("head", [[0.0, -0.004, 0.004], [0.08, -0.03, 0.03], [0.16, 0.0, 0.001]], 0.006, Transform3D(Basis.from_euler(Vector3(0, sx * 0.55, 0)), Vector3(sx * 0.02, 0, 0.18)))
	shaft("wrap", -0.1, 0.04, 0.012)


# ------------------------------------------------------------------ ammunition

func _bundle(n: int, len_: float, fat: float) -> void:
	for i in n:
		var a := TAU * i / float(n - 1)
		var o := Vector3(cos(a), sin(a), 0) * fat * 2.6 if i < n - 1 else Vector3.ZERO
		shaft_at("haft", o, len_, fat)
		put("head", rod(fat * 2.2, 0.0, fat * 9.0, 4), o + Vector3(0, 0, len_ * 0.5 + fat * 4.0), Vector3(PI * 0.5, 0, 0), Vector3(1, 1, 0.4))
		for k in 3:
			put("glow" if make.has("glow") else "trim", block(Vector3(fat * 3.4, fat * 0.3, len_ * 0.17)), o + Vector3(0, 0, -len_ * 0.4), Vector3(0, 0, k * PI / 3.0))
	put("wrap", rod(fat * 4.0, fat * 4.0, len_ * 0.1, 10), Vector3(0, 0, -len_ * 0.05), Vector3(PI * 0.5, 0, 0))


func shaft_at(part: String, o: Vector3, len_: float, r: float) -> void:
	put(part, rod(r, r, len_, 6), o, Vector3(PI * 0.5, 0, 0))


func _arrows() -> void:
	_bundle(6, 0.72, 0.009)


func _bolts() -> void:
	_bundle(6, 0.42, 0.012)
