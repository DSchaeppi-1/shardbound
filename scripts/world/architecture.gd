extends RefCounted
## Guild architecture: city buildings shaped by a guild's own rule instead of
## the generic blocks (data/architecture.json, docs/GUILDS.md).
##
## "plumb" (Azure Concord): everything tall, thin and dead vertical, with a
## brass weight hanging from it.
##   spire   - low base block, slim shaft, needle roof, plumb line down the front
##   hall    - public hall: ten niches, nine statues, a plumb tower behind
##   sundial - round court with a tall gnomon and ten hour marks, one left blank
##
## Large walls are MeshInstance3Ds on the shared facade material; every other
## part goes into one MultiMesh per mesh + material per chunk (see flush).

const PROPS_TEX := "res://assets/textures/props/"
const NICHES := 10
const HALL_MIN_WIDTH := 10.5
const FLAT := 0.6                # max ground step under a sundial court (m)
const DETAIL_RANGE := {"cord": 200.0, "statue": 220.0, "column": 260.0, "disc": 160.0}

var _streamer: Node              # owner: facade material + visibility ranges
var _meshes: Dictionary = {}
var _mats: Dictionary = {}
var _parts: Dictionary = {}      # "mesh|mat" -> Array of [Transform3D, Color]
var _counts: Dictionary = {}
var _origin := Vector3.ZERO     # of the chunk being built


func _init(streamer: Node) -> void:
	_streamer = streamer


static func style_of(guild_id: String) -> Dictionary:
	return GameData.architecture.get("styles", {}).get(guild_id, {})


static func tower_height(cfg: Dictionary, floors: int) -> float:
	return minf(floors * 3.5 * float(cfg["height_scale"]) + float(cfg["height_add"]), float(cfg["max_height"]))


static func color(cfg: Dictionary, key: String) -> Color:
	var c: Array = cfg[key]
	return Color(c[0], c[1], c[2])


## One building centred on (cx, cz) inside a w x d lot. gy = foundation level,
## below the lowest corner. `lot` seeds the look without touching the chunk rng.
func build(root: Node3D, cfg: Dictionary, cx: float, cz: float, w: float, d: float, floors: int, gy: float, lot: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = lot
	# The front faces the Plaza, so its details meet arriving players.
	var yaw := 0.0
	if absf(cx) > absf(cz):
		yaw = -PI / 2.0 if cx > 0.0 else PI / 2.0
	elif cz > 0.0:
		yaw = PI
	var side := absf(cx) > absf(cz)
	var size := Vector2(d, w) if side else Vector2(w, d)      # x along the front, y deep
	var xf := Transform3D(Basis(Vector3.UP, yaw), Vector3(cx, gy, cz))
	var lift := 0.0                                           # highest ground under the lot
	for sx in [-0.5, 0.0, 0.5]:
		for sz in [-0.5, 0.0, 0.5]:
			lift = maxf(lift, GameData.height(cx + w * sx, cz + d * sz) - gy)

	_origin = root.position
	var body := StaticBody3D.new()
	body.transform = Transform3D(xf.basis, xf.origin - root.position)
	body.add_to_group("nav_obstacle")
	var kind := "spire"
	if size.x >= HALL_MIN_WIDTH and rng.randf() < float(cfg["hall_chance"]):
		kind = "hall"
	elif lift - 1.0 < FLAT and rng.randf() < float(cfg["sundial_chance"]):
		kind = "sundial"
	var top := 0.0
	match kind:
		"hall": top = _hall(body, cfg, size, lift, rng)
		"sundial": top = _sundial(body, size, lift)
		_: top = _spire(body, cfg, size, lift, tower_height(cfg, floors), rng)
	body.set_meta("arch", kind)
	body.set_meta("nav_size", Vector3(size.x, top, size.y))
	body.set_meta("nav_offset", Vector3(0, top * 0.5, 0))
	_counts[kind] = int(_counts.get(kind, 0)) + 1
	root.add_child(body)


## Turn the collected parts into MultiMeshes under the chunk.
func flush(root: Node3D, cfg: Dictionary) -> void:
	for k: String in _parts:
		var id := k.split("|")
		var list: Array = _parts[k]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = id[1] == "guild"
		mm.mesh = _mesh(id[0])
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i][0])
			if mm.use_colors:
				mm.set_instance_color(i, list[i][1])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = _mat(id[1], cfg)
		mmi.set_meta("arch_part", id[0])
		if DETAIL_RANGE.has(id[0]):
			_streamer.set_range(mmi, DETAIL_RANGE[id[0]])
		if id[0] in ["cord", "disc"]:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mmi)
	if not _counts.is_empty():
		root.set_meta("arch_counts", _counts)
	_parts = {}
	_counts = {}


# ------------------------------------------------------------------ buildings
# Local space: origin at the foundation, y up, +z = the front.

func _spire(body: Node3D, cfg: Dictionary, size: Vector2, lift: float, hgt: float, rng: RandomNumberGenerator) -> float:
	var base_h := lift + rng.randf_range(3.6, 7.0)
	_wall(body, cfg, Vector3(size.x, base_h, size.y), Vector3.ZERO, rng)
	_part(body, "box", "slate", Vector3(0, base_h + 0.15, 0), Vector3(size.x + 0.3, 0.3, size.y + 0.3))
	_door(body, size, lift)
	var sw := clampf(minf(size.x, size.y) * 0.5, 3.8, 6.0)
	var twin := size.x >= 11.0 and rng.randf() < 0.55
	var x := -(size.x * 0.5 - sw * 0.5 - 0.6) if twin else rng.randf_range(-1.0, 1.0) * (size.x - sw) * 0.35
	var z := (size.y - sw) * 0.5 - 0.5
	var top := _shaft(body, cfg, Vector3(x, base_h, z), sw, hgt, rng)
	if twin:
		var h2 := hgt * rng.randf_range(0.5, 0.72)
		_shaft(body, cfg, Vector3(-x, base_h, -z * 0.4), sw * 0.8, h2, rng)
		# A level footbridge between the two.
		_part(body, "box", "marble", Vector3(0, base_h + h2 * 0.55, z * 0.3), Vector3(size.x - sw * 1.4, 0.5, 1.6))
	return top


## A slim tower with a set-back top, needle roof and a plumb line down its front.
func _shaft(body: Node3D, cfg: Dictionary, at: Vector3, sw: float, hgt: float, rng: RandomNumberGenerator) -> float:
	var low := hgt * 0.74
	var high := hgt - low
	var hw := sw * 0.72
	_wall(body, cfg, Vector3(sw, low, sw), at, rng)
	_part(body, "box", "slate", at + Vector3(0, low + 0.12, 0), Vector3(sw + 0.35, 0.25, sw + 0.35))
	_wall(body, cfg, Vector3(hw, high, hw), at + Vector3(0, low, 0), rng)
	var needle := sw * 1.9
	_part(body, "needle", "slate", at + Vector3(0, hgt, 0), Vector3(hw + 0.4, needle, hw + 0.4))
	_part(body, "cyl", "brass", at + Vector3(0, hgt + needle + 0.6, 0), Vector3(0.1, 2.4, 0.1))
	_part(body, "ball", "brass", at + Vector3(0, hgt + needle + 0.1, 0), Vector3.ONE * 0.55)
	_plumb(body, at + Vector3(0, low - 0.6, sw * 0.5), low * rng.randf_range(0.45, 0.7), 1.0)
	return at.y + hgt + needle


## Bracket, cord and brass weight. `at` is where the bracket leaves the wall.
func _plumb(body: Node3D, at: Vector3, length: float, bob: float) -> void:
	var out := 1.1
	_part(body, "box", "brass", at + Vector3(0, 0, out * 0.5), Vector3(0.22, 0.22, out + 0.3))
	_part(body, "cord", "brass", at + Vector3(0, -length * 0.5, out), Vector3(0.07, length, 0.07))
	_part(body, "ball", "brass", at + Vector3(0, -length, out), Vector3.ONE * 0.42 * bob)
	_part(body, "bob", "brass", at + Vector3(0, -length - 0.7 * bob, out), Vector3(0.8, 1.4, 0.8) * bob)


## Ten niches, nine statues. The tenth plinth is swept clean and always the last
## on the viewer's right; nobody in the district will say who it was for.
func _hall(body: Node3D, cfg: Dictionary, size: Vector2, lift: float, rng: RandomNumberGenerator) -> float:
	var porch := 1.9
	var floor_y := lift + 1.2                 # above the highest ground, so slopes never bury a statue
	var niche_h := 3.6
	var hall_h := floor_y + niche_h + 4.6
	var deep := size.y - porch
	var front := size.y * 0.5 - porch         # z of the wall behind the niches
	_wall(body, cfg, Vector3(size.x, hall_h, deep), Vector3(0, 0, -porch * 0.5), rng)
	_part(body, "box", "slate", Vector3(0, hall_h + 0.15, -porch * 0.5), Vector3(size.x + 0.4, 0.3, deep + 0.4))
	_solid(body, Vector3(size.x, floor_y, porch), Vector3(0, 0, front + porch * 0.5))
	_part(body, "box", "marble", Vector3(0, floor_y * 0.5, front + porch * 0.5), Vector3(size.x, floor_y, porch))
	_part(body, "box", "slate", Vector3(0, floor_y + niche_h * 0.5, front + 0.04), Vector3(size.x - 0.1, niche_h, 0.1))
	_part(body, "box", "marble", Vector3(0, floor_y + niche_h + 0.35, front + porch * 0.5), Vector3(size.x + 0.2, 0.7, porch + 0.2))
	var pitch := (size.x - 0.3) / NICHES
	for i in NICHES + 1:
		_part(body, "column", "marble", Vector3(-size.x * 0.5 + 0.15 + i * pitch, floor_y + niche_h * 0.5, front + porch - 0.25), Vector3(0.2, niche_h, 0.2))
	var seated := seated_guilds(cfg)
	for i in NICHES:
		var x := -size.x * 0.5 + 0.15 + (i + 0.5) * pitch
		var z := front + porch * 0.5
		_part(body, "box", "marble", Vector3(x, floor_y + 0.3, z), Vector3(pitch * 0.7, 0.6, 0.8))
		if i < seated.size():
			_part(body, "statue", "marble", Vector3(x, floor_y + 0.6, z), Vector3.ONE * 1.25)
			_part(body, "disc", "guild", Vector3(x, floor_y + 0.32, z + 0.41), Vector3(0.36, 0.36, 0.06), seated[i])
	var tower := minf(size.x, deep) * 0.38
	return _shaft(body, cfg, Vector3(0, hall_h, front - tower * 0.5 - 0.2), tower, hall_h * 1.7, rng)


## Banner colours of the nine guilds with a statue, in district order.
static func seated_guilds(cfg: Dictionary) -> Array:
	var out: Array = []
	for g: Dictionary in GameData.guilds:
		if g["id"] != cfg["absent_guild"]:
			var t: Array = g["tint"]
			var c := Color(t[0], t[1], t[2])
			out.append(Color.from_hsv(c.h, clampf(c.s * 1.6, 0.0, 0.85), c.v * 0.85))
	return out


## A round court: gnomon in the middle, ten hours round the rim, the last unmarked.
func _sundial(body: Node3D, size: Vector2, lift: float) -> float:
	var r := minf(size.x, size.y) * 0.5
	var top := lift + 0.18
	_part(body, "dial", "marble", Vector3(0, top * 0.5, 0), Vector3(r * 2.0, top, r * 2.0))
	_part(body, "dial", "slate", Vector3(0, top + 0.01, 0), Vector3(r * 1.5, 0.04, r * 1.5))
	_part(body, "dial", "marble", Vector3(0, top + 0.03, 0), Vector3(r * 1.38, 0.04, r * 1.38))
	var cs := CollisionShape3D.new()
	var disc := CylinderShape3D.new()
	disc.radius = r
	disc.height = top
	cs.shape = disc
	cs.position.y = top * 0.5
	body.add_child(cs)
	for i in NICHES - 1:
		var a := TAU * i / NICHES
		var m := Transform3D(Basis(Vector3.UP, a), Vector3.ZERO) * Transform3D(Basis.from_scale(Vector3(0.22, 0.1, r * 0.2)), Vector3(0, top + 0.05, r * 0.86))
		_add(body, "box", "brass", m, Color.WHITE)
	var h := r * 2.2
	_part(body, "box", "marble", Vector3(0, top + 0.3, 0), Vector3(1.3, 0.6, 1.3))
	_part(body, "needle", "brass", Vector3(0, top + 0.6, 0), Vector3(0.7, h, 0.7))
	_solid(body, Vector3(1.0, h * 0.6, 1.0), Vector3(0, top, 0))
	return top + h


func _door(body: Node3D, size: Vector2, lift: float) -> void:
	var c: Vector3 = _origin + body.transform * Vector3(0, 0, size.y * 0.5 + 0.5)
	var y := clampf(GameData.height(c.x, c.z) - _origin.y - body.position.y, 0.0, lift)
	_part(body, "box", "slate", Vector3(0, y + 1.6, size.y * 0.5), Vector3(1.5, 3.2, 0.16))
	_part(body, "box", "brass", Vector3(0, y + 3.3, size.y * 0.5 + 0.05), Vector3(1.9, 0.18, 0.3))


# ------------------------------------------------------------------ parts

## A windowed wall block standing on `at` (its bottom centre), with collision.
func _wall(body: Node3D, cfg: Dictionary, size: Vector3, at: Vector3, rng: RandomNumberGenerator) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _streamer.facade_material()
	var c := color(cfg, "wall").darkened(rng.randf() * 0.07)
	mi.set_instance_shader_parameter("size", size)
	mi.set_instance_shader_parameter("tint", Vector3(c.r, c.g, c.b))
	mi.set_instance_shader_parameter("seed", rng.randf() * 100.0)
	mi.set_instance_shader_parameter("slits", 1.0)
	mi.position = at + Vector3(0, size.y * 0.5, 0)
	body.add_child(mi)
	_solid(body, size, at)


func _solid(body: Node3D, size: Vector3, at: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.position = at + Vector3(0, size.y * 0.5, 0)
	body.add_child(cs)


func _part(body: Node3D, mesh: String, mat: String, at: Vector3, size: Vector3, c := Color.WHITE) -> void:
	_add(body, mesh, mat, Transform3D(Basis.from_scale(size), at), c)


func _add(body: Node3D, mesh: String, mat: String, local: Transform3D, c: Color) -> void:
	var k := mesh + "|" + mat
	if not _parts.has(k):
		_parts[k] = []
	_parts[k].append([body.transform * local, c])


func _mat(id: String, cfg: Dictionary) -> Material:
	if _mats.has(id):
		return _mats[id]
	var m := StandardMaterial3D.new()
	match id:
		"marble":
			m.albedo_color = color(cfg, "wall").darkened(0.08)
			m.roughness = 0.7
		"slate":
			m.albedo_color = color(cfg, "roof")
			m.roughness = 0.6
			# Tile relief only: the texture's own brown would swamp the guild's blue.
			var relief := PROPS_TEX + "roof_tiles_14_nor_gl_1k.jpg"
			if ResourceLoader.exists(relief):
				m.normal_enabled = true
				m.normal_texture = load(relief)
				m.uv1_triplanar = true
				m.uv1_world_triplanar = true
				m.uv1_scale = Vector3.ONE * 0.4
		"brass":
			m.albedo_color = color(cfg, "metal")
			m.metallic = 0.6
			m.roughness = 0.38
		"guild":
			m.vertex_color_use_as_albedo = true
			m.vertex_color_is_srgb = true
			m.roughness = 0.5
	_mats[id] = m
	return m


## Shared unit meshes, scaled per part.
func _mesh(id: String) -> Mesh:
	if _meshes.has(id):
		return _meshes[id]
	var m: Mesh = null
	match id:
		"box": m = BoxMesh.new()
		"needle": m = _pyramid()
		"ball": m = _round_mesh(SphereMesh.new(), 0.5, 1.0, 12)
		"cyl", "cord": m = _cylinder(0.5, 0.5, 6)
		"column": m = _cylinder(0.42, 0.5, 10)
		"dial": m = _cylinder(0.5, 0.5, 40)
		"bob": m = _cylinder(0.5, 0.0, 12)
		"disc":
			var st := SurfaceTool.new()
			st.append_from(_cylinder(0.5, 0.5, 16), 0, Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3.ZERO))
			m = st.commit()
		"statue": m = _statue()
	_meshes[id] = m
	return m


static func _cylinder(top: float, bottom: float, sides: int) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = 1.0
	c.radial_segments = sides
	c.rings = 1
	return c


static func _round_mesh(s: SphereMesh, r: float, h: float, sides: int) -> SphereMesh:
	s.radius = r
	s.height = h
	s.radial_segments = sides
	s.rings = 6
	return s


## Four flat faces on a 1 x 1 base at y 0, tip at y 1.
static func _pyramid() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c := [Vector3(-0.5, 0, 0.5), Vector3(0.5, 0, 0.5), Vector3(0.5, 0, -0.5), Vector3(-0.5, 0, -0.5)]
	for i in 4:
		var a: Vector3 = c[i]
		var b: Vector3 = c[(i + 1) % 4]
		st.set_normal((b - a).cross(Vector3.UP - a).normalized())
		for v: Vector3 in [Vector3.UP, b, a]:
			st.add_vertex(v)
	return st.commit()


## A robed, hooded figure holding a plumb line, 1.75 m tall, feet at y 0.
static func _statue() -> ArrayMesh:
	var st := SurfaceTool.new()
	var add := func(m: Mesh, size: Vector3, at: Vector3) -> void:
		st.append_from(m, 0, Transform3D(Basis.from_scale(size), at))
	add.call(_cylinder(0.32, 0.5, 10), Vector3(0.62, 1.2, 0.5), Vector3(0, 0.6, 0))
	add.call(_round_mesh(SphereMesh.new(), 0.5, 1.0, 10), Vector3(0.58, 0.42, 0.36), Vector3(0, 1.2, 0))
	add.call(_round_mesh(SphereMesh.new(), 0.5, 1.0, 10), Vector3(0.27, 0.36, 0.3), Vector3(0, 1.55, 0.02))
	add.call(BoxMesh.new(), Vector3(0.12, 0.12, 0.4), Vector3(0.2, 1.08, 0.2))
	add.call(BoxMesh.new(), Vector3(0.025, 0.5, 0.025), Vector3(0.2, 0.82, 0.38))
	add.call(_cylinder(0.5, 0.0, 8), Vector3(0.12, 0.18, 0.12), Vector3(0.2, 0.5, 0.38))
	return st.commit()
