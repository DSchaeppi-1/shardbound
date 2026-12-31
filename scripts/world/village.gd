extends "res://scripts/world/architecture.gd"
## Planned guild towns outside the city districts: named homes, shops and yards
## on fixed plots (data/villages.json) instead of rolled city lots.
##
## "jaw" (Thornwild Pact): nothing cut, everything grown. A pointed shell of
## woven thorn is held between pairs of ribs that curve in and almost meet, with
## a hide flap for a door between two horns. Each trade shows on its own shell.
##
## Other guilds' styles extend this file and replace _grow, _pieces, _mat and
## _mesh: "gill" (Rotbloom Circle) is in village_gill.gd; the camps of the
## Cinderhorde, Stormroot and the Wardens are in village_camp.gd.
##
## Trees and rocks stay off the plots and footpaths (see blocks). A plot where a
## player already had a base stays empty (see claimed).

const Civic := preload("res://scripts/world/civic.gd")
const CELL := 2.0
const PATH_CLEAR := 1.5
const LIP := 0.35                # the front wall sits this far inside the lot

static var _cells: Dictionary = {}      # Vector2i -> 1 plot, 2 footpath
static var _plots: Array = []           # every plot, with its "guild" and "rect"

var _styles: Dictionary = {}            # style -> its builder


static func plots() -> Array:
	if _plots.is_empty():
		_index()
	return _plots


static func _index() -> void:
	for gid: String in GameData.villages:
		var v: Dictionary = GameData.villages[gid]
		for path: Array in v["paths"]:
			for i in path.size() - 1:
				var a := Vector2(path[i][0], path[i][1])
				var b := Vector2(path[i + 1][0], path[i + 1][1])
				var n := maxi(1, int(a.distance_to(b)))
				for k in n + 1:
					_mark(Rect2(a.lerp(b, float(k) / n), Vector2.ZERO).grow(PATH_CLEAR), 2)
		for p: Dictionary in v["plots"]:
			p["guild"] = gid
			p["rect"] = Rect2(p["x"] - p["w"] * 0.5, p["z"] - p["d"] * 0.5, p["w"], p["d"])
			_mark((p["rect"] as Rect2).grow(1.8), 1)
			_plots.append(p)


	for p: Dictionary in Civic.plots():      # temples, halls and squares, the cities' too
		_mark((p["rect"] as Rect2).grow(1.0), 1)


static func _mark(r: Rect2, what: int) -> void:
	for x in range(floori(r.position.x / CELL), floori(r.end.x / CELL) + 1):
		for z in range(floori(r.position.y / CELL), floori(r.end.y / CELL) + 1):
			_cells[Vector2i(x, z)] = what


## True where nothing wild may grow: a plot or a footpath.
static func blocks(x: float, z: float) -> bool:
	if _plots.is_empty():
		_index()
	return _cells.has(Vector2i(floori(x / CELL), floori(z / CELL)))


## A player's own building stands on this plot (not on top of the roof).
static func claimed(p: Dictionary) -> bool:
	for s in GameState.structures:
		if is_instance_valid(s):
			var at: Vector3 = s.global_position
			if (p["rect"] as Rect2).grow(1.0).has_point(Vector2(at.x, at.z)) and at.y < GameData.height(at.x, at.z) + 3.5:
				return true
	return false


## Out of the wall, for somebody saved where a building now stands.
static func step_out(at: Vector3) -> Vector3:
	for p in plots():
		if p["type"] != "yard" and (p["rect"] as Rect2).grow(0.4).has_point(Vector2(at.x, at.z)) and at.y < GameData.height(at.x, at.z) + 3.5 and not claimed(p):
			var out: Vector3 = Vector3(p["x"], 0, p["z"]) + facing(p) * ((p["w"] if p["front"][0] != 0 else p["d"]) * 0.5 + 2.0)
			out.y = GameData.height(out.x, out.z) + 0.6
			return out
	for p: Dictionary in Civic.plots():
		if p["id"] == "hall" and (p["rect"] as Rect2).grow(-2.0).has_point(Vector2(at.x, at.z)) and not claimed(p) and at.y < GameData.height(at.x, at.z) + 4.0:
			var o := Vector3(p["x"], 0, p["z"]) + Civic.front(p) * 11.5
			o.y = GameData.height(o.x, o.z) + 0.6
			return o
	return at


## The front is on the side the footpaths come to (toward the middle of the town).
static func facing(p: Dictionary) -> Vector3:
	var f: Array = p.get("front", [0, 1])      # a yard has no front
	return Vector3(f[0], 0, f[1])


## Everything planned whose middle lies in this chunk.
func build_chunk(root: Node3D, chunk: float) -> void:
	var area := Rect2(root.position.x, root.position.z, chunk, chunk)
	var busy: Dictionary = {}               # guild -> the builder that has parts to flush
	for p in plots():
		if not area.has_point(Vector2(p["x"], p["z"])) or claimed(p) or GameData.arena_at(p["x"], p["z"], 9.0) >= 0:
			continue
		var cfg := style_of(p["guild"])
		var b := _builder(str(cfg["style"]))
		b._origin = root.position
		busy[p["guild"]] = b
		if p["type"] == "yard":
			b._yard(root, p)
		else:
			b._house(root, cfg, p)
	for gid: String in busy:
		busy[gid].flush(root, style_of(gid))


## Make every builder the planned towns use now (each style script costs ~100 ms
## to load), so the first camp or gill town met on a walk does not stall a frame.
func warm() -> int:
	for p in plots():
		_builder(str(style_of(p["guild"])["style"]))
	return _styles.size()


func _builder(style: String) -> RefCounted:
	if style == "jaw":
		return self
	if not _styles.has(style):
		_styles[style] = load("res://scripts/world/village_%s.gd" % ("camp" if style in ["mouth", "fork", "bow"] else style)).new(_streamer)
	return _styles[style]


func _house(root: Node3D, cfg: Dictionary, p: Dictionary) -> void:
	var side: bool = p["front"][0] != 0
	var size := Vector2(p["d"], p["w"]) if side else Vector2(p["w"], p["d"])
	var f := facing(p)
	var low := INF
	var high := -INF
	for sx in [-0.5, 0.0, 0.5]:
		for sz in [-0.5, 0.0, 0.5]:
			var y := GameData.height(p["x"] + p["w"] * sx, p["z"] + p["d"] * sz)
			low = minf(low, y)
			high = maxf(high, y)
	low -= 1.0
	var lift := high - low
	var body := StaticBody3D.new()
	body.name = "House_" + str(p["id"])
	body.transform = Transform3D(Basis(Vector3.UP, atan2(f.x, f.z)), Vector3(p["x"], low, p["z"]) - root.position)
	body.add_to_group("nav_obstacle")
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(p["guild"]) + str(p["id"]))
	var top := _grow(body, cfg, p, size, lift, rng)
	body.set_meta("plot", p["id"])
	body.set_meta("plot_guild", p["guild"])
	body.set_meta("nav_size", Vector3(size.x, top, size.y))
	body.set_meta("nav_offset", Vector3(0, top * 0.5, 0))
	root.add_child(body)


## The building itself, in the style's own shape. Returns its height.
func _grow(body: Node3D, cfg: Dictionary, p: Dictionary, size: Vector2, lift: float, rng: RandomNumberGenerator) -> float:
	var stump: bool = p["id"] == "stump"
	body.set_meta("arch", "stump" if stump else "shell")
	return _stump(body, size, lift, rng) if stump else _shell(body, cfg, p, size, lift, rng)


# ------------------------------------------------------------------ jaw
# Local space as in architecture.gd: foundation at y 0, +z = the front.

## Half-width (0..0.5) of the pointed profile at height t (0..1).
static func half_at(t: float) -> float:
	return 0.5 * (1.0 - pow(clampf(t, 0.0, 1.0), 2.4))


func _shell(body: Node3D, cfg: Dictionary, p: Dictionary, size: Vector2, lift: float, rng: RandomNumberGenerator) -> float:
	var id := str(p["id"])
	var trade: Dictionary = cfg.get("trades", {}).get(id, {})
	var h := lift + minf(size.x, size.y) * 0.62 + float(trade.get("taller", 0.0)) + rng.randf_range(0.3, 0.9)
	var wide := size.x - 1.3
	var deep := size.y - LIP * 2.0
	_part(body, "vault", str(trade.get("shell", "thorn")), Vector3.ZERO, Vector3(wide, h, deep))
	_hull(body, Vector3(wide, h, deep))
	# Rib pairs, tallest over the door. Their tips almost meet above the ridge.
	var n := int(trade.get("ribs", maxi(3, roundi(size.y / 2.6))))
	for i in n:
		var z := lerpf(size.y * 0.5 - 0.3, -size.y * 0.5 + 0.35, float(i) / (n - 1))
		var up := h * (1.13 if i == 0 else rng.randf_range(1.03, 1.09))
		_part(body, "jaw", "horn" if id in ["hall", "gate"] else "branch", Vector3(0, 0, z), Vector3(size.x - 0.5, up, 6.5))
	# Thorns stand out of the weave.
	for i in int(trade.get("thorns", 26)):
		var t := rng.randf_range(0.25, 0.92)
		var s := 1.0 if rng.randf() < 0.5 else -1.0
		var at := Vector3(s * half_at(t) * wide, t * h, rng.randf_range(-0.45, 0.4) * deep)
		var out := Vector3(s, 0.25 + t * 0.9, rng.randf_range(-0.4, 0.4)).normalized()
		var long := rng.randf_range(0.5, 1.0)
		_add(body, "spike", "branch", Transform3D(Basis(Quaternion(Vector3.UP, out)) * Basis.from_scale(Vector3(0.16, long, 0.16)), at), Color.WHITE)
	var y := _street_y(body, size, lift)
	# Creepers bent over the front in smaller and smaller jaws, and leaves where they took.
	for i in 3:
		var k := 0.86 - i * 0.17
		_part(body, "jaw", "branch", Vector3(0, 0, size.y * 0.5 - LIP + 0.02), Vector3(wide * k, h * (k + 0.02), 2.6))
	for i in int(trade.get("leaves", 16)):
		var t := rng.randf_range(0.3, 0.97)
		var s := 1.0 if rng.randf() < 0.5 else -1.0
		var z := rng.randf_range(-0.42, 0.44) * deep
		var x := s * half_at(t) * wide
		if i % 4 == 0:                   # some hang on the front instead
			z = size.y * 0.5 - LIP
			x = s * half_at(t) * wide * rng.randf_range(0.7, 0.95)
			t = maxf(t, (y + 3.4) / h)
			x = signf(x) * minf(absf(x), half_at(t) * wide)
		_add(body, "leaves", "leaves", Transform3D(Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3.ONE * rng.randf_range(0.16, 0.3)), Vector3(x, t * h - 0.1, z)), Color.WHITE)
	_jaw_door(body, size, y)
	# A slit window each side of the door, like two half-shut eyes.
	for s in [-1.0, 1.0]:
		var x := 0.0                     # midway between the two inner creepers
		for k: float in [0.69, 0.52]:
			x += s * (0.46 + (half_at((y + 1.9) / (h * (k + 0.02))) - 0.5) * 0.92) * wide * k * 0.5
		var tilt := Basis(Vector3.BACK, s * 0.35)
		_add(body, "ball", "glow", Transform3D(tilt * Basis.from_scale(Vector3(0.3, 1.0, 0.16)), Vector3(x, y + 1.9, size.y * 0.5 - LIP)), Color.WHITE)
	_trade(body, id, trade, size, wide, h, lift, rng)
	return h


## Collision that follows the pointed profile, so the eaves are not an air wall.
func _hull(body: Node3D, size: Vector3) -> void:
	var pts := PackedVector3Array()
	for t in [0.0, 0.35, 0.6, 0.8, 1.0]:
		for x in [-half_at(t), half_at(t)]:
			for z in [-0.5, 0.5]:
				pts.append(Vector3(x, t, z) * size)
	var cs := CollisionShape3D.new()
	var hull := ConvexPolygonShape3D.new()
	hull.points = pts
	cs.shape = hull
	body.add_child(cs)


## A hide flap between two horns that almost meet.
func _jaw_door(body: Node3D, size: Vector2, y: float) -> void:
	var z := size.y * 0.5 - LIP
	_part(body, "vault", "hide", Vector3(0, y - 0.3, z), Vector3(1.7, 3.0, 0.16))
	_part(body, "jaw", "horn", Vector3(0, y - 0.3, z + 0.12), Vector3(2.5, 3.7, 2.6))
	_part(body, "ball", "glow", Vector3(0, y + 3.05, z + 0.2), Vector3(0.24, 0.36, 0.24))


## What each trade hangs on its shell.
func _trade(body: Node3D, id: String, trade: Dictionary, size: Vector2, wide: float, h: float, lift: float, rng: RandomNumberGenerator) -> void:
	for i in int(trade.get("chimneys", 0)):
		var at := Vector3((0.22 if i % 2 == 0 else -0.22) * wide, h * 0.62, -size.y * (0.12 + 0.16 * i))
		_part(body, "column", "clay", at + Vector3(0, h * 0.2, 0), Vector3(1.05, h * 0.44, 1.05))
		_part(body, "cyl", "ember", at + Vector3(0, h * 0.42 + 0.02, 0), Vector3(0.6, 0.12, 0.6))
	if trade.has("cloth"):               # hides or dyed cloth, laced to the ribs down both flanks
		for s in [-1.0, 1.0]:
			for i in 3:
				var t := (lift + 1.9) / h
				var x: float = s * (half_at(t) * wide + 0.12)
				var lean := Basis(Vector3.BACK, s * 0.28)
				var z := lerpf(-0.28, 0.28, i / 2.0) * size.y
				_add(body, "box", str(trade["cloth"]), Transform3D(lean * Basis.from_scale(Vector3(0.08, rng.randf_range(1.9, 2.5), size.y * 0.2)), Vector3(x, lift + 1.9, z)), Color.WHITE)
	if trade.has("antlers"):             # a second, wider jaw high over the door
		_part(body, "jaw", "horn", Vector3(0, h * 0.62, size.y * 0.5 - LIP - 0.3), Vector3(half_at(0.62) * wide * 1.75, h * 0.62, 4.0))
	for i in int(trade.get("pods", 0)):  # seed lamps along the ridge
		var t := rng.randf_range(0.45, 0.85)
		var s := 1.0 if i % 2 == 0 else -1.0
		_part(body, "ball", "glow", Vector3(s * (half_at(t) * wide + 0.15), t * h, rng.randf_range(-0.42, 0.42) * size.y), Vector3(0.26, 0.4, 0.26))


## Porter's Stump: one enormous old bole with a thorn cap.
func _stump(body: Node3D, size: Vector2, lift: float, rng: RandomNumberGenerator) -> float:
	var w := minf(size.x, size.y)
	var h := lift + 3.9
	_part(body, "bole", "thorn", Vector3(0, h * 0.5, 0), Vector3(w - 0.4, h, w - 0.4))
	_part(body, "cap", "branch", Vector3(0, h + 1.05, 0), Vector3(w - 0.3, 2.3, w - 0.3))
	for i in 8:
		var a := TAU * (i + 0.5) / 8.0
		var out := Vector3(cos(a), 0.7, sin(a)).normalized()
		_add(body, "spike", "horn", Transform3D(Basis(Quaternion(Vector3.UP, out)) * Basis.from_scale(Vector3(0.24, rng.randf_range(0.9, 1.5), 0.24)), Vector3(cos(a) * w * 0.34, h + 0.5, sin(a) * w * 0.34)), Color.WHITE)
	_solid(body, Vector3(w - 1.0, h, w - 1.0), Vector3.ZERO)
	var y := _street_y(body, size, lift)
	_jaw_door(body, Vector2(w, w), y)
	return h + 1.4


## An open yard: its pieces stand on the ground they find, off the footpaths.
func _yard(root: Node3D, p: Dictionary) -> void:
	var holder := StaticBody3D.new()
	holder.name = "Yard_" + str(p["id"])
	holder.position = Vector3(p["x"], 0, p["z"]) - root.position
	holder.set_meta("yard", p["id"])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(p["guild"]) + str(p["id"]))
	var set_down := func(x: float, z: float) -> Vector3:
		return Vector3(x, GameData.height(p["x"] + x, p["z"] + z), z)
	_pieces(holder, p, set_down, rng)
	root.add_child(holder)


## What stands in the yard. set_down(x, z) = that spot on the ground.
func _pieces(holder: Node3D, p: Dictionary, set_down: Callable, rng: RandomNumberGenerator) -> void:
	match str(p["id"]):
		"ring":                          # snare stakes leaning in, each with its loop
			for i in 12:
				var a := TAU * i / 12.0
				var at: Vector3 = set_down.call(cos(a) * 4.3, sin(a) * 4.3)
				if _on_path(p, at):
					continue
				var turn := Basis(Vector3.UP, -a - PI / 2.0)
				_add(holder, "fang", "horn", Transform3D(turn * Basis.from_scale(Vector3(2.4, 2.9, 3.0)), at + Vector3.DOWN * 0.2), Color.WHITE)
				_add(holder, "loop", "rope", Transform3D(turn * Basis.from_scale(Vector3.ONE * 0.75), at + Vector3(-cos(a) * 0.95, 1.5, -sin(a) * 0.95)), Color.WHITE)
		"story":                         # seven stones, tallest first, and a low one to sit on
			for i in 8:
				var a := TAU * i / 8.0 + 0.3
				var at: Vector3 = set_down.call(cos(a) * 4.2, sin(a) * 3.7)
				if _on_path(p, at):
					continue
				var tall := 0.9 if i == 7 else 3.2 - i * 0.25
				var s := Vector3(1.1, tall + 0.6, 0.6)
				var turn := Basis(Vector3.UP, PI / 2.0 - a) * Basis(Vector3.BACK, rng.randf_range(-0.09, 0.09))
				_add(holder, "stone", "stone", Transform3D(turn * Basis.from_scale(s), at + Vector3(0, tall * 0.5 - 0.3, 0)), Color.WHITE)
				for k in 0 if i == 7 else 3:    # the scars they count by
					_add(holder, "box", "clay", Transform3D(turn * Basis.from_scale(Vector3(0.5, 0.06, 0.06)), at + turn * Vector3(0, tall * 0.5 + k * 0.2, -0.29)), Color.WHITE)
				var cs := CollisionShape3D.new()
				var box := BoxShape3D.new()
				box.size = s
				cs.shape = box
				cs.transform = Transform3D(turn, at + Vector3(0, tall * 0.5 - 0.3, 0))
				holder.add_child(cs)
		"ford":                          # drying lines between horns, and flat washing stones
			for s in [-1.0, 1.0]:
				var a3: Vector3 = set_down.call(-3.6, s * 3.6)
				var b3: Vector3 = set_down.call(3.6, s * 3.6)
				for at: Vector3 in [a3, b3]:
					_add(holder, "fang", "horn", Transform3D(Basis(Vector3.UP, 0.0 if at.x > 0.0 else PI) * Basis.from_scale(Vector3(1.6, 3.0, 3.0)), at + Vector3.DOWN * 0.2), Color.WHITE)
				var ta := a3 + Vector3(0.75, 2.55, 0)
				var tb := b3 + Vector3(-0.75, 2.55, 0)
				_strut(holder, "rope", ta, tb, 0.05)
				for i in 4:
					var at := ta.lerp(tb, 0.2 + i * 0.2)
					_part(holder, "box", "dye" if i % 2 == 0 else "hide", at + Vector3(0, -0.65, 0), Vector3(0.9, 1.25, 0.05))
			for i in 5:
				var at: Vector3 = set_down.call(-3.2 + i * 1.6, rng.randf_range(-0.5, 0.5))
				_part(holder, "ball", "stone", at, Vector3(1.2, 0.4, 0.9))


func _on_path(p: Dictionary, at: Vector3) -> bool:
	for path: Array in GameData.villages[p["guild"]]["paths"]:
		for i in path.size() - 1:
			var here := Vector2(p["x"] + at.x, p["z"] + at.z)
			if here.distance_to(Geometry2D.get_closest_point_to_segment(here, Vector2(path[i][0], path[i][1]), Vector2(path[i + 1][0], path[i + 1][1]))) < 1.5:
				return true
	return false


# ------------------------------------------------------------------ materials + meshes

func _mat(id: String, cfg: Dictionary) -> Material:
	var key := "%s|%s" % [cfg["style"], id]
	if _mats.has(key):
		return _mats[key]
	if id == "leaves":
		return null                      # the crown brings its own
	var m := StandardMaterial3D.new()
	m.roughness = 0.9
	m.albedo_color = color(cfg, id)
	if id in ["thorn", "char", "branch", "clay", "stone"]:
		var bark := PROPS_TEX + "bark_brown_02_nor_gl_1k.jpg"
		if ResourceLoader.exists(bark):
			m.normal_enabled = true
			m.normal_scale = 1.6
			m.normal_texture = load(bark)
			m.uv1_triplanar = true
			m.uv1_world_triplanar = true
			m.uv1_scale = Vector3.ONE * 0.35
	match id:
		"thorn", "char":
			m.vertex_color_use_as_albedo = true      # clay at the foot, moss on the ridge
			m.vertex_color_is_srgb = true
		"horn":
			m.roughness = 0.45
		"glow", "ember":
			m.emission_enabled = true
			m.emission = m.albedo_color
			m.emission_energy_multiplier = 1.8
	_mats[key] = m
	return m


func _mesh(id: String) -> Mesh:
	if _meshes.has(id):
		return _meshes[id]
	var m: Mesh = null
	match id:
		"leaves": m = _streamer._meshes["palm"]      # the jungle's own crowns, small
		"vault": m = _vault()
		"jaw": m = _ribs([1.0, -1.0])
		"fang": m = _ribs([1.0], 0.0)
		"spike": m = _spike()
		"bole": m = _bole()
		"cap": m = _cap()
		"stone": m = _cylinder(0.36, 0.5, 7)
		"loop":
			var t := TorusMesh.new()
			t.inner_radius = 0.42
			t.outer_radius = 0.5
			t.rings = 14
			t.ring_segments = 5
			var st := SurfaceTool.new()
			st.append_from(t, 0, Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3.ZERO))
			m = st.commit()
		_: return super._mesh(id)
	_meshes[id] = m
	return m


## Pointed shell in a 1 x 1 x 1 box standing on y 0: woven strands run up and
## over it, and both ends are closed.
static func _vault() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := 12
	var cols := 18
	var at := func(s: float, i: int, k: int) -> Vector3:
		var t := float(i) / rows
		var weave := (sin(k * 2.1 + i * 1.3) + sin(k * 1.1 - i * 1.9)) * 0.011 * (1.0 - t * 0.6)
		return Vector3(s * (half_at(t) - 0.02 + weave), t, float(k) / cols - 0.5)
	for s: float in [1.0, -1.0]:
		for i in rows:
			for k in cols:
				var q := [at.call(s, i, k), at.call(s, i + 1, k), at.call(s, i + 1, k + 1), at.call(s, i, k + 1)]
				_quad(st, q, s > 0.0)
		for z: float in [-0.5, 0.5]:
			for i in rows:
				var a: Vector3 = at.call(s, i, 0 if z < 0.0 else cols)
				var b: Vector3 = at.call(s, i + 1, 0 if z < 0.0 else cols)
				_quad(st, [Vector3(0, a.y, z), Vector3(0, b.y, z), b, a], (s > 0.0) != (z > 0.0))
	st.generate_normals()
	return st.commit()


static func _quad(st: SurfaceTool, q: Array, flip: bool) -> void:
	for n in ([0, 2, 1, 0, 3, 2] if flip else [0, 1, 2, 0, 2, 3]):
		var v: Vector3 = q[n]
		var clay := Color(1.0, 0.62, 0.45)
		st.set_smooth_group(0 if absf(v.z) < 0.499 else 1)
		st.set_color(clay.lerp(Color(1, 1, 1), smoothstep(0.1, 0.4, v.y)).lerp(Color(0.85, 1.15, 0.7).clamp(), smoothstep(0.6, 1.0, v.y)))
		st.add_vertex(v)


## Tapered ribs that follow the shell's profile just outside it; the pair stops
## short of touching. `foot` = where the root stands on x.
static func _ribs(sides: Array, foot: float = 0.46) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := 12
	var round_n := 7
	for s: float in sides:
		var ring := func(i: int) -> Array:
			var t := float(i) / steps
			var c := Vector3(s * (foot + (half_at(t * 0.97) - 0.5) * 0.92), t, 0)
			var r := lerpf(0.042, 0.008, t * t)
			var out: Array = []
			for k in round_n:
				var a := TAU * k / round_n
				out.append(c + Vector3(cos(a) * r, 0, sin(a) * r))
			return out
		for i in steps:
			var a: Array = ring.call(i)
			var b: Array = ring.call(i + 1)
			for k in round_n:
				var j := (k + 1) % round_n
				for v: Vector3 in [a[k], b[j], b[k], a[k], a[j], b[j]]:
					st.set_smooth_group(0)
					st.add_vertex(v)
	st.generate_normals()
	return st.commit()


static func _spike() -> CylinderMesh:
	var c := _cylinder(0.0, 0.5, 5)
	return c


## A bole with buttress roots, 1 x 1 x 1 about its middle.
static func _bole() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 28
	var rows := 8
	var at := func(i: int, k: int) -> Vector3:
		var t := float(i) / rows
		var a := TAU * (k % n) / n
		var r := lerpf(0.5, 0.4, smoothstep(0.0, 0.6, t)) * (1.0 - 0.09 * (0.5 + 0.5 * cos(a * 7.0)))
		return Vector3(cos(a) * r, t - 0.5, sin(a) * r)
	for i in rows:
		for k in n:
			var q := [at.call(i, k), at.call(i + 1, k), at.call(i + 1, k + 1), at.call(i, k + 1)]
			for v in [0, 2, 1, 0, 3, 2]:
				var p: Vector3 = q[v]
				st.set_smooth_group(0)
				st.set_color(Color(1.0, 0.62, 0.45).lerp(Color.WHITE, smoothstep(-0.3, 0.1, p.y)))
				st.add_vertex(p)
	st.generate_normals()
	return st.commit()


static func _cap() -> CylinderMesh:
	return _cylinder(0.06, 0.5, 14)
