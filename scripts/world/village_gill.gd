extends "res://scripts/world/village.gd"
## "gill" (Rotbloom Circle): thin blades fanned from one point, and rings within
## rings. A house is either a drowned tree ringed with shelf fungus, or a round
## reed hut under a broad cap. Both glow softly from the gills underneath.
##
## Every mushroom in the town leans the same way: at the fountain in the Plaza.
## Ismay Tull has drawn the lines on a map; nobody has to be told.

const LEAN := 0.32               # radians, toward the Plaza's fountain
const PORCH := 2.3               # width of the way in, from the hut to the lot's edge


## Tilts something upright at (x, z) toward the fountain, in world directions.
static func lean_at(x: float, z: float) -> Basis:
	var to := Vector3(-x, 0, -z).normalized()
	return Basis(Vector3.UP.cross(to).normalized(), LEAN)


func _grow(body: Node3D, cfg: Dictionary, p: Dictionary, size: Vector2, lift: float, rng: RandomNumberGenerator) -> float:
	var trade: Dictionary = cfg.get("trades", {}).get(str(p["id"]), {})
	var tree: bool = str(trade.get("form", "cap")) == "tree"
	var y := _street_y(body, size, lift)
	body.set_meta("arch", "drowned" if tree else "cap")
	var rim := lift + 3.3                                     # the lowest gills, clear of every head
	var top := _tree(body, trade, size, lift, rim, rng) if tree else _hut(body, trade, size, lift, rim, rng)
	_way_in(body, size, y)
	for i in int(trade.get("lamps", 2)):                      # hung under the gills
		var a := PI / 2.0 + (i - (int(trade.get("lamps", 2)) - 1) * 0.5) * 0.62
		var at := Vector3(cos(a) * size.x * 0.38, rim - 0.55, sin(a) * size.y * 0.38)
		_part(body, "cord", "rope", at + Vector3(0, 0.45, 0), Vector3(0.04, 0.8, 0.04))
		_part(body, "ball", "glow", at, Vector3(0.3, 0.42, 0.3))
	# Small ones round the foot of the wall, all leaning one way.
	var turned := body.transform.basis.inverse() * lean_at(p["x"], p["z"])
	for i in 18:
		var a := TAU * (i + rng.randf() * 0.7) / 18.0
		if absf(cos(a)) * size.x * 0.45 < PORCH * 0.5 + 0.5 and sin(a) > 0.0:
			continue                                          # not on the doorstep
		var at := Vector3(cos(a) * size.x * 0.45, 0, sin(a) * size.y * 0.45)
		var w: Vector3 = _origin + body.transform * at
		at.y = GameData.height(w.x, w.z) - _origin.y - body.position.y - 0.05
		_button(body, turned, at, rng.randf_range(0.35, 0.8))
	for i in int(trade.get("crown", 0)):                      # a burial ring on the roof
		var a := TAU * i / int(trade["crown"])
		_button(body, turned, Vector3(cos(a) * size.x * 0.2, top - 0.75, sin(a) * size.y * 0.2), 0.7)
	return top


func _button(body: Node3D, turn: Basis, at: Vector3, s: float) -> void:
	_add(body, "button", "button", Transform3D(turn * Basis.from_scale(Vector3(s, s * 1.15, s)), at), Color.WHITE)


## One cap with its gills. `size` = across, thick and deep; `at` = middle of the rim.
func _cap_part(body: Node3D, at: Vector3, size: Vector3, turn := Basis()) -> void:
	_add(body, "gillcap", "fungus", Transform3D(turn * Basis.from_scale(size), at), Color.WHITE)
	_add(body, "gills", "gill", Transform3D(turn * Basis.from_scale(Vector3(size.x, minf(size.y * 0.6, 0.9), size.z)), at), Color.WHITE)


## A round hut of woven reed under one cap, or several like a tiered cake.
func _hut(body: Node3D, trade: Dictionary, size: Vector2, lift: float, rim: float, rng: RandomNumberGenerator) -> float:
	var wall := Vector3(size.x - 2.9, rim + 0.4, size.y - 2.9)
	_part(body, "drum", "reed", Vector3.ZERO, wall)
	_barrel(body, wall, Vector3.ZERO)
	var y := rim
	var across := Vector2(size.x - 0.25, size.y - 0.25)
	var tiers := int(trade.get("tiers", 1))
	for i in tiers:
		var thick := (2.5 if tiers == 1 else 1.5) + rng.randf_range(0.0, 0.4)
		_cap_part(body, Vector3(0, y, 0), Vector3(across.x, thick, across.y))
		if i == 0:
			_barrel(body, Vector3(across.x, 1.0, across.y), Vector3(0, y, 0))
		if i < tiers - 1:
			_part(body, "drum", "reed", Vector3(0, y, 0), Vector3(across.x * 0.52, thick + 0.7, across.y * 0.52))
		y += thick + (0.45 if i < tiers - 1 else 0.0)
		across *= 0.74
	for i in int(trade.get("scales", 0)):                     # the armorer's: shell on shell round the wall
		var row := i / 13
		var a := TAU * (i + 0.5 * (row % 2)) / 13.0
		if sin(a) > 0.75:
			continue
		var out := Basis(Vector3.UP, PI / 2.0 - a) * Basis(Vector3.RIGHT, 1.32)
		_cap_part(body, Vector3(cos(a) * wall.x * 0.47, lift + 2.7 - row * 0.8, sin(a) * wall.z * 0.47), Vector3(1.9, 0.2, 1.6), out)
	if trade.has("stilts"):
		for i in 10:
			var a := TAU * (i + 0.5) / 10.0
			_part(body, "column", "oak", Vector3(cos(a) * size.x * 0.43, rim * 0.5, sin(a) * size.y * 0.43), Vector3(0.28, rim, 0.28))
	return y


## A drowned tree: one broad terrace of fungus over the door, smaller shelves
## winding up the trunk, bare boughs on top.
func _tree(body: Node3D, trade: Dictionary, size: Vector2, lift: float, rim: float, rng: RandomNumberGenerator) -> float:
	var girth := minf(size.x, size.y) - 1.7
	var h := lift + minf(size.x, size.y) * 0.95 + rng.randf_range(1.5, 3.0)
	_part(body, "snag", "oak", Vector3.ZERO, Vector3(girth, h, girth))
	_barrel(body, Vector3(girth * 0.86, h * 0.9, girth * 0.86), Vector3.ZERO, 0.55)
	_cap_part(body, Vector3(0, rim, 0), Vector3(size.x - 0.25, 1.2, size.y - 0.25))
	_barrel(body, Vector3(size.x - 0.25, 0.7, size.y - 0.25), Vector3(0, rim, 0))
	var a := rng.randf() * TAU
	var y := rim + 1.7
	var broad := girth * 0.62
	while y < h * 0.9:
		var trunk := girth * snag_at(y / h)
		var out := minf(trunk + broad * 0.2, minf(size.x, size.y) * 0.5 - broad * 0.5 - 0.1)
		_cap_part(body, Vector3(cos(a) * out, y, sin(a) * out), Vector3(broad, 0.75, broad))
		a += 2.4
		y += rng.randf_range(0.95, 1.35)
		broad = maxf(broad * 0.88, 1.4)
	for i in 5:                                               # boughs
		var b := TAU * (i + rng.randf() * 0.6) / 5.0
		var foot := Vector3(cos(b), 0, sin(b)) * girth * 0.16 + Vector3(0, h * rng.randf_range(0.84, 0.94), 0)
		var dir := Vector3(cos(b), rng.randf_range(0.5, 1.3), sin(b)).normalized()
		var long := rng.randf_range(1.6, 2.8)
		_add(body, "bough", "oak", Transform3D(Basis(Quaternion(Vector3.UP, dir)) * Basis.from_scale(Vector3(0.45, long, 0.45)), foot + dir * long * 0.45), Color.WHITE)
	for i in int(trade.get("chimneys", 0)):
		var at := Vector3(size.x * 0.3, rim + 1.6, -size.y * 0.26)
		_part(body, "column", "slate", at, Vector3(0.95, 3.4, 0.95))
		_part(body, "cyl", "ember", at + Vector3(0, 1.72, 0), Vector3(0.55, 0.1, 0.55))
	return h


## The way in: a low reed passage to the edge of the lot, a hood of fungus over
## it, and a door of reeds fanned from one point.
func _way_in(body: Node3D, size: Vector2, y: float) -> void:
	var front := size.y * 0.5 - LIP
	var deep := front - size.y * 0.16
	_part(body, "arch", "reed", Vector3(0, y - 1.0, front - deep * 0.5), Vector3(PORCH, 3.75, deep))
	_barrel(body, Vector3(PORCH, y + 2.6, deep), Vector3(0, 0, front - deep * 0.5), 1.0)
	_part(body, "arch", "oak", Vector3(0, y - 1.0, front), Vector3(1.6, 3.3, 0.1))
	for i in 7:
		var a := lerpf(-0.62, 0.62, i / 6.0)
		var long := 2.15 - absf(a) * 0.8
		_add(body, "box", "gill", Transform3D(Basis(Vector3.BACK, a) * Basis.from_scale(Vector3(0.05, long, 0.07)), Vector3(-sin(a) * long * 0.5, y + cos(a) * long * 0.5, front + 0.07)), Color.WHITE)
	_part(body, "ball", "glow", Vector3(0, y + 2.45, front + 0.1), Vector3(0.22, 0.22, 0.16))


## Collision: an upright oval prism, narrowed to `tip` at the top.
func _barrel(body: Node3D, size: Vector3, at: Vector3, tip: float = 0.92) -> void:
	var pts := PackedVector3Array()
	for k in 10:
		var a := TAU * k / 10.0
		var r := Vector3(cos(a) * size.x * 0.5, 0, sin(a) * size.z * 0.5)
		pts.append(at + r)
		pts.append(at + r * tip + Vector3(0, size.y, 0))
	var cs := CollisionShape3D.new()
	var hull := ConvexPolygonShape3D.new()
	hull.points = pts
	cs.shape = hull
	body.add_child(cs)


func _pieces(holder: Node3D, p: Dictionary, set_down: Callable, rng: RandomNumberGenerator) -> void:
	var lean := lean_at(p["x"], p["z"])
	match str(p["id"]):
		"first":                         # the oldest: rings within rings round one bare stone
			for ring in 4:
				_ring(holder, p, set_down, lean, Vector2.ZERO, 1.2 + ring * 1.0, 6 + ring * 4, 0.9 - ring * 0.13, rng)
			_part(holder, "ball", "slate", set_down.call(0, 0), Vector3(1.0, 0.5, 0.8))
		"rings":                         # many small ones, no two alike
			for c: Array in [[-2.7, -2.1, 1.35, 9], [0.4, -2.4, 0.9, 6], [2.9, -1.6, 1.2, 11], [-3.1, 1.3, 1.0, 7], [-0.5, 0.8, 1.5, 13], [2.4, 1.9, 1.3, 8]]:
				_ring(holder, p, set_down, lean, Vector2(c[0], c[1]), c[2], c[3], rng.randf_range(0.45, 0.8), rng)
				_part(holder, "ball", "slate", set_down.call(c[0], c[1]), Vector3(0.45, 0.2, 0.35))
		"stones":                        # flat wet slates, and shrouds on the line
			for i in 7:
				var at: Vector3 = set_down.call(-3.3 + i * 1.1, rng.randf_range(-0.8, 0.8))
				_part(holder, "drum", "slate", at + Vector3.DOWN * 0.12, Vector3(rng.randf_range(0.9, 1.3), 0.3, rng.randf_range(0.7, 1.0)))
			for s in [-1.0, 1.0]:
				var ends: Array = []
				for x in [-3.7, 3.7]:
					var at: Vector3 = set_down.call(x, s * 3.5)
					_part(holder, "column", "oak", at + Vector3(0, 1.25, 0), Vector3(0.2, 2.9, 0.2))
					ends.append(at + Vector3(0, 2.6, 0))
				_strut(holder, "rope", ends[0], ends[1], 0.05)
				for i in 4:
					_part(holder, "box", "cloth", (ends[0] as Vector3).lerp(ends[1], 0.2 + i * 0.2) + Vector3(0, -0.85, 0), Vector3(0.95, 1.65, 0.04))


## One burial ring: mushrooms in a circle, off the footpaths, all leaning at the fountain.
func _ring(holder: Node3D, p: Dictionary, set_down: Callable, lean: Basis, c: Vector2, r: float, n: int, s: float, rng: RandomNumberGenerator) -> void:
	var first := rng.randf() * TAU
	for i in n:
		var a := first + TAU * i / n
		var at: Vector3 = set_down.call(c.x + cos(a) * r, c.y + sin(a) * r)
		_button(holder, lean, at + Vector3.DOWN * 0.05, s * rng.randf_range(0.8, 1.2))


# ------------------------------------------------------------------ materials + meshes

func _mat(id: String, cfg: Dictionary) -> Material:
	var key := "%s|%s" % [cfg["style"], id]
	if _mats.has(key):
		return _mats[key]
	var m := super._mat(id, cfg) as StandardMaterial3D
	var relief: String = {"oak": "bark_brown_02_nor_gl_1k.jpg", "reed": "weathered_brown_planks_nor_gl_1k.jpg", "slate": "roof_tiles_14_nor_gl_1k.jpg"}.get(id, "")
	if relief != "" and ResourceLoader.exists(PROPS_TEX + relief):
		m.normal_enabled = true
		m.normal_texture = load(PROPS_TEX + relief)
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * 0.4
	match id:
		"fungus", "button", "reed", "oak":
			m.vertex_color_use_as_albedo = true
			m.vertex_color_is_srgb = true
			m.roughness = 0.75
		"slate":
			m.roughness = 0.35            # always wet
		"gill":                           # soft light from below
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.emission_enabled = true
			m.emission = color(cfg, "glow")
			m.emission_energy_multiplier = 0.45
	return m


func _mesh(id: String) -> Mesh:
	if _meshes.has(id):
		return _meshes[id]
	var m: Mesh = null
	match id:
		"gillcap": m = _lathe(_cap_profile(), 32, 0.02, _cap_color)
		"gills": m = _gills(72)
		"drum": m = _lathe([[0.47, 0.0], [0.5, 0.35], [0.48, 0.7], [0.46, 1.0], [0.0, 1.0]], 36, 0.018, func(_r: float, y: float) -> Color: return Color(0.7, 0.72, 0.6).lerp(Color.WHITE, smoothstep(0.1, 0.6, y)), 18)
		"snag": m = _lathe(_snag_profile(), 30, 0.05, func(_r: float, y: float) -> Color: return Color(0.75, 0.95, 0.6).lerp(Color.WHITE, smoothstep(0.1, 0.5, y)), 5)
		"bough": m = _cylinder(0.08, 0.5, 6)
		"arch": m = _arch()
		"button": m = _lathe([[0.1, 0.0], [0.075, 0.35], [0.08, 0.6], [0.3, 0.55], [0.27, 0.72], [0.16, 0.86], [0.0, 0.92]], 10, 0.0, func(r: float, y: float) -> Color: return Color(0.86, 0.82, 0.74) if y < 0.6 and r < 0.2 else Color(0.45, 0.32, 0.55).lerp(Color(0.72, 0.58, 0.74), smoothstep(0.55, 0.9, y)))
		_: return super._mesh(id)
	_meshes[id] = m
	return m


static func _cap_profile() -> Array:
	var out: Array = [[0.43, -0.02], [0.485, -0.03], [0.5, 0.05]]
	for i in range(1, 27):               # fine enough for the rings on it
		var r := 0.5 * (1.0 - i / 26.0)
		out.append([r, 0.05 + 0.95 * (1.0 - pow(r * 2.0, 2.3))])
	return out


## Rings within rings on the cap, a dark boss in the middle.
static func _cap_color(r: float, _y: float) -> Color:
	var band := 0.5 + 0.5 * sin(r * 74.0)
	return Color(0.60, 0.51, 0.46).lerp(Color.WHITE, clampf(band * 1.1 - 0.05, 0.0, 1.0)).lerp(Color(0.40, 0.30, 0.34), 1.0 - smoothstep(0.03, 0.1, r))


## Half-width of the trunk (as a share of its girth) at height t.
static func snag_at(t: float) -> float:
	return 0.5 * lerpf(1.0, 0.36, 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), 2.2))


static func _snag_profile() -> Array:
	var out: Array = []
	for i in 11:
		out.append([snag_at(i / 10.0), i / 10.0])
	out.append([0.1, 0.96])               # hollow at the break
	out.append([0.0, 0.93])
	return out


## Turns a profile of [radius, y] round the upright axis; `bump` in `waves`
## makes staves, buttresses or a wavy rim. Colour by radius and height.
static func _lathe(profile: Array, sides: int, bump: float, tint: Callable, waves: int = 5) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	var at := func(i: int, k: int) -> Vector3:
		var a := TAU * (k % sides) / sides
		var r: float = profile[i][0] * (1.0 - bump * (0.5 + 0.5 * cos(a * waves)) * 2.0)
		return Vector3(cos(a) * r, profile[i][1], sin(a) * r)
	for i in profile.size() - 1:
		for k in sides:
			var q := [at.call(i, k), at.call(i + 1, k), at.call(i + 1, k + 1), at.call(i, k + 1)]
			var c := [i, i + 1, i + 1, i]
			for tri: Array in [[0, 2, 1], [0, 3, 2]]:
				if (q[tri[1]] - q[tri[0]]).cross(q[tri[2]] - q[tri[0]]).length_squared() < 1e-12:
					continue              # the tip of the fan
				for v: int in tri:
					st.set_color(tint.call(profile[c[v]][0], profile[c[v]][1]))
					st.add_vertex(q[v])
	st.generate_normals()
	return st.commit()


## Blades fanned from one point under the cap: rim at radius 0.5, y 0, hanging to y -0.6.
static func _gills(n: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in n:
		var a := TAU * k / n
		var d := Vector3(cos(a), 0, sin(a))
		var e := Vector3(cos(a + TAU / n), 0, sin(a + TAU / n))
		st.set_normal(Vector3.DOWN)       # the closed underside
		for v: Vector3 in [Vector3.ZERO, d * 0.44, e * 0.44]:
			st.add_vertex(v)
		st.set_normal(Vector3(-d.z, -0.6, d.x).normalized())
		var q := [d * 0.1, d * 0.475, d * 0.44 + Vector3.DOWN * 0.3, d * 0.3 + Vector3.DOWN * 0.55, d * 0.1 + Vector3.DOWN * 0.6]
		for v in [0, 1, 2, 0, 2, 3, 0, 3, 4]:
			st.add_vertex(q[v])
	return st.commit()


## A round-topped passage in a 1 x 1 x 1 box standing on y 0, closed at the front.
static func _arch() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rim: Array = [Vector2(0.5, 0.0)]
	for i in 13:
		var a := PI * i / 12.0
		rim.append(Vector2(cos(a) * 0.5, 0.68 + sin(a) * 0.32))
	rim.append(Vector2(-0.5, 0.0))
	st.set_color(Color(0.85, 0.85, 0.8))
	for i in rim.size() - 1:
		var a: Vector2 = rim[i]
		var b: Vector2 = rim[i + 1]
		var side := Vector3(b.y - a.y, a.x - b.x, 0).normalized()
		for v: Vector3 in [Vector3(a.x, a.y, 0.5), Vector3(b.x, b.y, -0.5), Vector3(b.x, b.y, 0.5), Vector3(a.x, a.y, 0.5), Vector3(a.x, a.y, -0.5), Vector3(b.x, b.y, -0.5)]:
			st.set_normal(side)
			st.add_vertex(v)
		for v: Vector3 in [Vector3(0, 0, 0.5), Vector3(b.x, b.y, 0.5), Vector3(a.x, a.y, 0.5)]:
			st.set_normal(Vector3.BACK)
			st.add_vertex(v)
	return st.commit()
