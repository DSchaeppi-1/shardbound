extends RefCounted
## The guilds' temples, halls of government and squares (data/civic.json).
##
## Temples are real walk-in buildings, one shape per guild (docs/GUILDS.md):
## every wall is one curved sheet S(u, v), u along or round the building and v
## up its outline, with stained glass let into it (tools/make_stained_glass.py).
## The glass throws its own colours on the floor by day and shines out at night.
## Halls open like any other door (interiors.gd); squares have benches, beds and
## a monument.
##
## Local space of a plot: origin in the middle at floor level, +z = the front.

const Kit := preload("res://scripts/world/furniture.gd")
const Style := preload("res://scripts/world/guild_style.gd")
const FAR := 260.0               # benches, candles and trim are drawn this close

## nave = long hall with an altar at the end; round = ring with the altar in the middle.
##   line    outline of the wall, [half width or radius, height] from the floor up
##   glass   windows from this height to that; arch = how far their corners drop
##   gap     window share of each bay
const TEMPLES := {
	"azure_concord": {"form": "nave", "line": [[8.4, 0], [8.4, 12.5], [8.9, 12.6], [0, 21]], "bays": 5, "glass": [2.0, 10.8], "arch": 0.0, "gap": 0.4, "wall": "slab"},
	"thornwild_pact": {"form": "nave", "line": [[8.4, 0], [9.0, 2.5], [8.9, 5.2], [8.0, 8.2], [6.1, 10.9], [3.5, 12.9], [0.8, 14.0]], "bays": 5, "glass": [1.5, 10.0], "arch": 0.55, "gap": 0.56, "wall": "bark"},
	"skyforge": {"form": "nave", "line": [[8.6, 0], [8.6, 9.0]], "bays": 5, "glass": [1.6, 8.2], "arch": 0.0, "gap": 0.6, "wall": "plate"},
	"rotbloom_circle": {"form": "round", "line": [[8.2, 0], [8.7, 2.2], [8.3, 5.0], [7.8, 7.4]], "bays": 9, "glass": [1.1, 6.4], "arch": 0.3, "gap": 0.6, "wall": "bark"},
	"gilded_accord": {"form": "round", "line": [[8.8, 0], [8.8, 10.5], [9.2, 10.6], [4.6, 13.2], [4.6, 15.0], [0, 18.5]], "bays": 6, "glass": [1.6, 9.6], "arch": 0.2, "gap": 0.52, "wall": "plaster", "hex": true},
	"cinderhorde": {"form": "round", "line": [[7.9, 0], [7.5, 3.0], [7.4, 6.0], [7.9, 9.0], [9.4, 11.8], [11.6, 13.6]], "bays": 9, "glass": [1.6, 9.6], "arch": -0.25, "gap": 0.55, "wall": "stone"},
	"veilmind": {"form": "nave", "line": [[8.5, 0], [8.5, 11.0], [0, 11.2]], "bays": 5, "glass": [1.6, 9.8], "arch": 0.0, "gap": 0.42, "wall": "shiny", "missing": 1},
	"verdant_wardens": {"form": "nave", "line": [[9.0, 0], [8.8, 3.0], [7.7, 6.2], [5.6, 9.0], [2.8, 11.2], [0, 12.4]], "bays": 5, "glass": [1.3, 8.0], "arch": 0.45, "gap": 0.55, "wall": "cloth"},
	"quickgene_lab": {"form": "round", "line": [[7.4, 0], [8.7, 2.4], [9.1, 5.2], [8.7, 8.2], [7.4, 11.2], [5.2, 13.8], [2.6, 15.5], [0, 16.1]], "bays": 8, "glass": [1.8, 9.0], "arch": 0.75, "gap": 0.62, "wall": "shiny", "low": 0.75},
}
const Z0 := -15.5                # back wall of a nave
const Z1 := 11.0                 # its front wall
const MID := -2.0                # middle of a round temple

static var _plots: Array = []
static var _glass: Dictionary = {}       # "guild_n" -> [window, light on the floor, light in the air]
static var _skins: Dictionary = {}
static var words: Dictionary = {}

var _streamer: Node
var built := 0
var worst_ms := 0.0
var worst_plot: Dictionary = {}      # the plot that took worst_ms (tests time it again)


func _init(s: Node) -> void:
	_streamer = s


static func plots() -> Array:
	if _plots.is_empty():
		for gid: String in GameData.civic:
			for kind: String in GameData.civic[gid]:
				var p: Dictionary = GameData.civic[gid][kind]
				p["guild"] = gid
				p["id"] = kind
				p["type"] = kind
				p["rect"] = Rect2(p["x"] - p["w"] * 0.5, p["z"] - p["d"] * 0.5, p["w"], p["d"])
				_plots.append(p)
	return _plots


## A city lot that has to stay empty for one of these.
static func clears(cx: float, cz: float, w: float, d: float) -> bool:
	var r := Rect2(cx - w * 0.5, cz - d * 0.5, w, d).grow(2.0)
	for p: Dictionary in plots():
		if r.intersects(p["rect"]):
			return true
	return false


static func front(p: Dictionary) -> Vector3:
	return Vector3(0, 0, 1).rotated(Vector3.UP, deg_to_rad(float(p["yaw"]))).snapped(Vector3.ONE * 0.001)


## Where one person sits: {way: points walked from in front of the building (world x, z), the last one the seat; face}.
## Pews fill from the altar back, the square's benches go round. Keep in step with _nave, _round, _open_crown and _square.
static func seat(p: Dictionary, n: int) -> Dictionary:
	var way: Array = []
	var face := Vector2(0, -1)
	var round_at := func(r_in: float, a: float, r_seat: float, mid: float, from: float) -> void:
		var steps := maxi(1, ceili(absf(a - from) / 0.35))
		for i in steps + 1:
			var b := lerpf(from, a, float(i) / steps)
			way.append(Vector2(sin(b) * r_in, mid + cos(b) * r_in))
		way.append(Vector2(sin(a) * r_seat, mid + cos(a) * r_seat))
	if p["id"] == "square":
		var a := PI / 6.0 + TAU * ((n * 5) % 6) / 6.0
		if a > PI:
			a -= TAU
		var side := 1.0 if a > 0.0 else -1.0
		way.assign([Vector2(2.4 * side, 7.9), Vector2(1.0 * side, 6.0), Vector2(0.35 * side, 4.4)])   # round_at adds to this same list
		var off := (0.6 if n % 12 < 6 else -0.6) / 5.2
		round_at.call(4.4, a + off, 5.15, 0.0, 0.08 * side)
		face = Vector2(-sin(a), -cos(a))
	elif TEMPLES.has(p["guild"]) and TEMPLES[p["guild"]]["form"] == "round":
		var left := n
		for row in 3:
			var r := 3.5 + row * 1.5
			var count := 6 + row * 3
			for i in count:
				var a := angle_difference(0.0, TAU * (i + 0.5) / count)
				if absf(a) < 1.35 / r + 0.75 / r * 0.9 or absf(angle_difference(a, PI)) < 1.0 / r:
					continue
				for o: float in ([-0.55, 0.55] if left < 24 else [0.0]):
					if left == 0:
						way.assign([Vector2(0, 13.0), Vector2(0, MID + r - 0.6)])
						round_at.call(r - 0.6, a + o / r, r - 0.02, MID, 0.0)
						face = Vector2(-sin(a), -cos(a))
					left -= 1
	else:
		var open: bool = not TEMPLES.has(p["guild"])
		var side := -1.0 if n % 2 else 1.0
		var row := 5 - int(n / 2.0) % 6
		var z := (6.2 if open else 7.6) - row * 2.1
		var x := side * (4.1 + (-1.1 if n < 12 else 0.9))
		way = [Vector2(0, 13.0), Vector2(0, z - 0.6), Vector2(x, z - 0.6), Vector2(x, z)]
	var turn := deg_to_rad(float(p["yaw"]))
	var out := PackedVector2Array()
	for q: Vector2 in way:
		var w := Vector3(q.x, 0, q.y).rotated(Vector3.UP, turn)
		out.append(Vector2(p["x"] + w.x, p["z"] + w.z))
	var f := Vector3(face.x, 0, face.y).rotated(Vector3.UP, turn)
	return {"way": out, "face": Vector2(f.x, f.z)}


## Height of whatever one stands on at a point of the temple's plot: its floor, the steps, or the ground.
static func stand_y(p: Dictionary, x: float, z: float) -> float:
	var ground := GameData.height(x, z)
	var q := Vector3(x - p["x"], 0, z - p["z"]).rotated(Vector3.UP, -deg_to_rad(float(p["yaw"])))
	if p["id"] != "temple" or absf(q.x) > 10.8 or q.z < -17.0:
		return ground
	var top := floor_of(p)
	if q.z <= 12.0:
		return top
	if not p.has("drop"):
		var w := Vector3(0, 0, 17.0).rotated(Vector3.UP, deg_to_rad(float(p["yaw"])))
		p["drop"] = clampf(top - GameData.height(p["x"] + w.x, p["z"] + w.z), 0.15, 5.0)
	var drop: float = p["drop"]
	var n := maxi(1, ceili(drop / 0.19))
	var run := n * maxf(0.36, 1.7 * drop / n)
	return maxf(ground, top - drop * (q.z - 12.0) / run) if q.z < 12.0 + run else ground


## Builds what stands in this chunk, and keeps the wild and the street dressing
## off every plot that reaches into it (blocked).
func build_chunk(root: Node3D, chunk: float, blocked: Array = []) -> void:
	var area := Rect2(root.position.x, root.position.z, chunk, chunk)
	for p: Dictionary in plots():
		if area.grow(6.0).intersects(p["rect"]):
			blocked.append((p["rect"] as Rect2).grow(3.0 if p["id"] == "temple" else 1.5))
	for p: Dictionary in plots():
		if area.has_point(Vector2(p["x"], p["z"])) and not load("res://scripts/world/village.gd").claimed(p):
			var t0 := Time.get_ticks_usec()
			build(root, p)
			var took := (Time.get_ticks_usec() - t0) / 1000.0
			if took > worst_ms:
				worst_ms = took
				worst_plot = p
			built += 1


## Lowest and highest ground under a plot (the steps hang off the front).
static func _ground(p: Dictionary) -> Vector2:
	if not p.has("ground"):
		var g := Vector2(INF, -INF)
		var deep: float = maxf(p["w"], p["d"])
		var wide: float = minf(p["w"], p["d"])
		for ix in 5:
			for iz in 5:
				var q := Vector3((ix * 0.25 - 0.5) * wide, 0, (iz * 0.25 - 0.5) * (deep - 6.0) - 3.0).rotated(Vector3.UP, deg_to_rad(float(p["yaw"])))
				var y := GameData.height(p["x"] + q.x, p["z"] + q.z)
				g = Vector2(minf(g.x, y), maxf(g.y, y))
		p["ground"] = g
	return p["ground"]


static func floor_of(p: Dictionary) -> float:
	return _ground(p).y + 0.3


var kit: RefCounted
var st: Dictionary
var gid := ""
var seats := 0
var node: Node3D
var t: Dictionary = {}           # the temple's row in TEMPLES
var plot: Dictionary = {}

func build(root: Node3D, p: Dictionary) -> Node3D:
	gid = p["guild"]
	seats = 0
	plot = p
	st = Style.of(gid)
	node = Node3D.new()
	node.name = str(p["id"]).capitalize()
	node.set_meta("civic", p["id"])
	node.set_meta("civic_guild", gid)
	node.rotation.y = deg_to_rad(float(p["yaw"]))
	var span := _ground(p)
	var low := span.x
	var high := span.y
	node.position = Vector3(p["x"], high + 0.3, p["z"]) - root.position
	node.set_meta("floor", high + 0.3)
	kit = Kit.new()
	kit.holder = node
	kit.body = StaticBody3D.new()
	kit.rng.seed = hash(gid + str(p["id"]))
	node.add_child(kit.body)
	root.add_child(node)
	match str(p["id"]):
		"temple": _temple(high + 0.3 - low + 1.0)
		"hall": _hall(high + 0.3 - low + 1.0)
		"square":
			node.position.y = GameData.height(p["x"], p["z"]) - root.position.y
			_square()
	kit.flush(node, FAR)
	node.set_meta("seats", seats)
	return node


# ------------------------------------------------------------------ sheets of wall

## A material for big sheets: seen from both sides, tinted once.
func _skin_mat(kind: String, col: Color) -> StandardMaterial3D:
	var k := kind + col.to_html()
	if not _skins.has(k):
		var m := (Kit.mat(kind) as StandardMaterial3D).duplicate() as StandardMaterial3D
		m.vertex_color_use_as_albedo = false
		m.albedo_color = col
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		if kind == "plaster":
			m.uv1_scale *= 2.6                   # fine grain: these walls are big
		_skins[k] = m
	return _skins[k]


## Temple glass and wall textures cost ~0.5 s to read the first time (40-110 ms a
## temple, all in one frame as its chunk streams in): start reading them on the
## loader's threads when the world opens, so the builds find them cached.
static func prefetch() -> int:
	var n := 0
	var paths := Kit.texture_paths()
	for gid: String in GameData.civic:
		for i in range(1, 4):
			paths.append("res://assets/textures/glass/%s_%d.jpg" % [gid, i])
	var headless := DisplayServer.get_name() == "headless"
	for path in paths:
		if ResourceLoader.exists(path) and not ResourceLoader.has_cached(path):
			if headless:
				# The dummy renderer's stores are not made for threads (S57: meshes
				# made on a loader thread raced): read them here, once, ~0.5 s.
				_held.append(load(path))
				n += 1
			elif ResourceLoader.load_threaded_request(path, "", true) == OK:
				n += 1
	return n


static var _held: Array = []


static func glass_mats(guild: String, n: int) -> Array:
	var k := "%s_%d" % [guild, n]
	if not _glass.has(k):
		var tex: Texture2D = load("res://assets/textures/glass/%s.jpg" % k)
		var out: Array = []
		for i in 3:
			var m := ShaderMaterial.new()
			m.shader = load("res://assets/shaders/stained_glass.gdshader" if i == 0 else "res://assets/shaders/glass_light.gdshader")
			m.set_shader_parameter("pic", tex)
			if i > 0:
				m.set_shader_parameter("strength", [0.0, 0.85, 0.14][i])
				m.set_shader_parameter("blur", [0.0, 2.6, 4.5][i])
			out.append(m)
		_glass[k] = out
	return _glass[k]


## By day the sun is in the windows, by night the candles are (main.gd).
static func set_day(day: float) -> void:
	for k: String in _glass:
		for m: ShaderMaterial in _glass[k]:
			m.set_shader_parameter("day", day)


class Sheet:
	var n := 0
	var at := PackedVector3Array()
	var uv := PackedVector2Array()
	## Corners go round; the side they turn clockwise on is the front.
	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, ua := Vector2.ZERO, ub := Vector2.ZERO, uc := Vector2.ZERO, ud := Vector2.ZERO) -> void:
		n += 1
		at.append_array([a, b, c, d])
		uv.append_array([ua, ub, uc, ud])
	func mesh() -> ArrayMesh:
		var normals := PackedVector3Array()
		normals.resize(at.size())
		var index := PackedInt32Array()
		index.resize(n * 6)
		for i in n:
			var k := i * 4
			var up := (at[k + 2] - at[k]).cross(at[k + 1] - at[k + 3]).normalized()
			for j in 4:
				normals[k + j] = up
			var e := i * 6
			index[e] = k
			index[e + 1] = k + 1
			index[e + 2] = k + 2
			index[e + 3] = k
			index[e + 4] = k + 2
			index[e + 5] = k + 3
		var all: Array = []
		all.resize(Mesh.ARRAY_MAX)
		all[Mesh.ARRAY_VERTEX] = at
		all[Mesh.ARRAY_NORMAL] = normals
		all[Mesh.ARRAY_TEX_UV] = uv
		all[Mesh.ARRAY_INDEX] = index
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, all)
		return m


func _hang(s: Sheet, m: Material, solid := true, shadow := true) -> void:
	if s.n == 0:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = s.mesh()
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(mi)
	if solid:
		var cs := CollisionShape3D.new()
		var c := ConcavePolygonShape3D.new()
		c.backface_collision = true
		c.set_faces(mi.mesh.get_faces())
		cs.shape = c
		kit.body.add_child(cs)


var _line: Array = []            # outline as Vector2
var _long := 0.0
var _marks := PackedFloat32Array()      # length of the outline up to each corner

func _outline(v: float) -> Vector2:
	var want := v * _long
	for i in range(1, _marks.size()):
		if want <= _marks[i] or i == _marks.size() - 1:
			return (_line[i - 1] as Vector2).lerp(_line[i], clampf((want - _marks[i - 1]) / (_marks[i] - _marks[i - 1]), 0.0, 1.0))
	return _line[0]


func _v_at(y: float) -> float:
	var gone := 0.0
	for i in _line.size() - 1:
		var a: Vector2 = _line[i]
		var b: Vector2 = _line[i + 1]
		if y <= b.y:
			return (gone + a.distance_to(b) * clampf((y - a.y) / maxf(b.y - a.y, 0.001), 0.0, 1.0)) / _long
		gone += a.distance_to(b)
	return 1.0


## A point of the wall. Nave: u runs front to back, side = +1 / -1.
## Round: u is the share of the full turn, 0 at the front.
func _at(u: float, v: float, side: float) -> Vector3:
	var o := _outline(v)
	if t["form"] == "nave":
		return Vector3(o.x * side, o.y, lerpf(Z1, Z0, u))
	var a := u * TAU
	var r := o.x
	if t.get("hex", false):                      # flat faces, corners at the bay edges
		var part := TAU / 6.0
		r *= cos(part * 0.5) / cos(fposmod(a + part * 0.5, part) - part * 0.5) * 1.12
	return Vector3(sin(a) * r, o.y, MID + cos(a) * r)


## One bay with a window (glass 1-3), or a doorway with a window over it.
func _bay(wall: Sheet, panes: Sheet, u0: float, u1: float, side: float, glass: bool, door := false) -> void:
	var share: float = t["gap"]
	var m := (u0 + u1) * 0.5
	var h := (u1 - u0) * 0.5
	var lo := _v_at(4.9 if door else float(t["glass"][0]))
	var hi := _v_at(float(t["glass"][1]) + (0.8 if door else 0.0))
	var arch: float = t["arch"]
	var cols: Array = [-1.0]
	if glass or door:
		for i in 9:
			cols.append((i / 4.0 - 1.0) * share)
	cols.append(1.0)
	for c in cols.size() - 1:
		var a: float = cols[c]
		var b: float = cols[c + 1]
		var in_glass: bool = (glass or door) and c > 0 and c < cols.size() - 2
		if not in_glass:
			_strip(wall, m + a * h, m + b * h, 0.0, 0.0, 1.0, 1.0, side)
			continue
		var ends: Array = []
		for e: float in [a, b]:
			var k := absf(e) / share
			var bottom := lo + (hi - lo) * float(t.get("low", 0.0)) * 0.5 * (1.0 - sqrt(maxf(0.0, 1.0 - k * k)))
			var top := hi
			if arch > 0.0:
				top = hi - (hi - lo) * arch * 0.5 * (1.0 - sqrt(maxf(0.0, 1.0 - k * k)) if arch < 0.5 or t.has("low") else pow(k, 1.5))
			ends.append([bottom, top])
		if door:
			var lintel := _v_at(4.0)
			_strip(wall, m + a * h, m + b * h, lintel, lintel, ends[0][0], ends[1][0], side)
		else:
			_strip(wall, m + a * h, m + b * h, 0.0, 0.0, ends[0][0], ends[1][0], side)
		_strip(panes, m + a * h, m + b * h, ends[0][0], ends[1][0], ends[0][1], ends[1][1], side, [lo, hi, m, h * share])
		_strip(wall, m + a * h, m + b * h, ends[0][1], ends[1][1], 1.0, 1.0, side)
		var col: Color = st["metal"]
		for z in [[0, 0.09], [1, 0.09]]:         # lead and frame round the opening
			kit.between("metal", col, _at(m + a * h, ends[0][z[0]], side), _at(m + b * h, ends[1][z[0]], side), z[1])
	if glass or door:
		for e: float in [-share, share]:
			var pts: Array = []
			var top_e := hi
			if arch > 0.0:
				top_e = hi - (hi - lo) * arch * 0.5
			var low_e := lo + (hi - lo) * float(t.get("low", 0.0)) * 0.5
			for i in 7:
				pts.append(_at(m + e * h, lerpf(low_e, top_e, i / 6.0), side))
			for i in 6:
				kit.between("metal", st["metal"], pts[i], pts[i + 1], 0.09)
		for i in 3:                              # saddle bars
			var v := lerpf(lo, hi, 0.25 * (i + 1))
			kit.between("metal", Kit.IRON, _at(m - share * h * 0.96, v, side), _at(m + share * h * 0.96, v, side), 0.022)


func _strip(s: Sheet, ua: float, ub: float, a0: float, b0: float, a1: float, b1: float, side: float, pic: Array = []) -> void:
	if a1 - a0 < 0.0005 and b1 - b0 < 0.0005:
		return
	var turn: bool = side > 0.0 or t["form"] == "round"
	var xa := 0.0
	var xb := 0.0
	if not pic.is_empty():
		xa = (ua - pic[2]) / pic[3] * 0.5 + 0.5
		xb = (ub - pic[2]) / pic[3] * 0.5 + 0.5
		if turn:
			xa = 1.0 - xa
			xb = 1.0 - xb
	var pa := _at(ua, a0, side)
	var pb := _at(ub, b0, side)
	var wa := Vector2.ZERO
	var wb := Vector2.ZERO
	if not pic.is_empty():
		wa = Vector2(xa, 1.0 - (a0 - pic[0]) / (pic[1] - pic[0]))
		wb = Vector2(xb, 1.0 - (b0 - pic[0]) / (pic[1] - pic[0]))
	# The outline is straight between its corners, so a row at each corner is enough.
	var rows: Array = []
	for m: float in _marks:
		var v := m / _long
		if v > maxf(a0, b0) + 0.002 and v < minf(a1, b1) - 0.002:
			rows.append(Vector2(v, v))
	rows.append(Vector2(a1, b1))
	for row: Vector2 in rows:
		var va := row.x
		var vb := row.y
		var qa := _at(ua, va, side)
		var qb := _at(ub, vb, side)
		var ya := wa
		var yb := wb
		if not pic.is_empty():
			ya = Vector2(xa, 1.0 - (va - pic[0]) / (pic[1] - pic[0]))
			yb = Vector2(xb, 1.0 - (vb - pic[0]) / (pic[1] - pic[0]))
		if turn:
			s.quad(pa, pb, qb, qa, wa, wb, yb, ya)
		else:
			s.quad(qa, qb, pb, pa, ya, yb, wb, wa)
		pa = qa
		pb = qb
		wa = ya
		wb = yb


## Coloured light under a window: a patch on the floor and two faint sheets of air.
func _light_from(u0: float, u1: float, side: float, n: int, reach := 4.2) -> void:
	var share: float = t["gap"]
	var m := (u0 + u1) * 0.5
	var h := (u1 - u0) * 0.5 * share
	var lo := _v_at(t["glass"][0])
	var hi := _v_at(t["glass"][1])
	var a := _at(m - h, lo, side)
	var b := _at(m + h, lo, side)
	var ta := _at(m - h, hi, side)
	var tb := _at(m + h, hi, side)
	var mid := (a + b) * 0.5
	var inn := Vector3(-signf(mid.x), 0, 0) if t["form"] == "nave" else Vector3(-mid.x, 0, MID - mid.z).normalized()
	_beam(a, b, ta, tb, inn, n, reach, side)


func _beam(a: Vector3, b: Vector3, ta: Vector3, tb: Vector3, inn: Vector3, n: int, reach: float, side: float) -> void:
	var flat := Vector3(1, 0, 1)
	var fa := a * flat + inn * 0.9 + Vector3.UP * 0.045
	var fb := b * flat + inn * 0.9 + Vector3.UP * 0.045
	var ga := fa + inn * reach
	var gb := fb + inn * reach
	var ux := [0.0, 1.0] if side < 0.0 else [1.0, 0.0]
	var pool := Sheet.new()
	pool.quad(fa, fb, gb, ga, Vector2(ux[0], 1), Vector2(ux[1], 1), Vector2(ux[1], 0), Vector2(ux[0], 0))
	_hang(pool, glass_mats(gid, n)[1], false, false)
	var air := Sheet.new()
	air.quad(ta, tb, gb, ga, Vector2(ux[0], 0.02), Vector2(ux[1], 0.02), Vector2(ux[1], 0.98), Vector2(ux[0], 0.98))
	air.quad((a + ta) * 0.5, (b + tb) * 0.5, (fb + gb) * 0.5, (fa + ga) * 0.5, Vector2(ux[0], 0.02), Vector2(ux[1], 0.02), Vector2(ux[1], 0.98), Vector2(ux[0], 0.98))
	_hang(air, glass_mats(gid, n)[2], false, false)


## The flat end of a nave. holes: [x0, x1, y0, y1, glass n or 0 for a doorway].
func _gable(wall: Sheet, z: float, holes: Array, toward: float) -> void:
	var half: float = 0.0
	for p: Vector2 in _line:
		half = maxf(half, p.x)
	var cuts: Array = [-half, half]
	for h: Array in holes:
		cuts.append(h[0])
		cuts.append(h[1])
	for i in 24:
		cuts.append(lerpf(-half, half, i / 24.0))
	cuts.sort()
	var tops: Dictionary = {}
	for x: float in cuts:
		tops[x] = _top(absf(x))
	for i in cuts.size() - 1:
		var x0: float = cuts[i]
		var x1: float = cuts[i + 1]
		if x1 - x0 < 0.01:
			continue
		var mid := (x0 + x1) * 0.5
		var y := 0.0
		for h: Array in holes:
			if mid > h[0] and mid < h[1]:
				if h[2] > y:
					_wallq(wall, x0, x1, y, y, h[2], h[2], z, toward)
				y = h[3]
		if y < maxf(tops[x0], tops[x1]):
			_wallq(wall, x0, x1, minf(y, tops[x0]), minf(y, tops[x1]), tops[x0], tops[x1], z, toward)
	for h: Array in holes:
		if h[4] > 0:
			var g := Sheet.new()
			var q := [Vector3(h[0], h[2], z), Vector3(h[1], h[2], z), Vector3(h[1], h[3], z), Vector3(h[0], h[3], z)]
			var w := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
			if toward > 0.0:                     # seen from +z
				g.quad(q[3], q[2], q[1], q[0], w[3], w[2], w[1], w[0])
			else:
				for j in 4:
					w[j].x = 1.0 - w[j].x
				g.quad(q[0], q[1], q[2], q[3], w[0], w[1], w[2], w[3])
			_hang(g, glass_mats(gid, h[4])[0], true, false)
		var c: Color = st["metal"]
		for e: Array in [[h[0], h[2], h[0], h[3]], [h[1], h[2], h[1], h[3]], [h[0], h[3], h[1], h[3]], [h[0], h[2], h[1], h[2]]]:
			if h[4] == 0 and e[1] == h[2] and e[3] == h[2]:
				continue                         # no bar across a doorway
			kit.between("metal", c, Vector3(e[0], e[1], z), Vector3(e[2], e[3], z), 0.13)


func _wallq(s: Sheet, x0: float, x1: float, a0: float, b0: float, a1: float, b1: float, z: float, toward: float) -> void:
	var q := [Vector3(x0, a0, z), Vector3(x1, b0, z), Vector3(x1, b1, z), Vector3(x0, a1, z)]
	if toward > 0.0:
		s.quad(q[3], q[2], q[1], q[0])
	else:
		s.quad(q[0], q[1], q[2], q[3])


## Height of a nave's roof over x.
func _top(x: float) -> float:
	var y := 0.0
	for i in _line.size() - 1:
		var a: Vector2 = _line[i]
		var b: Vector2 = _line[i + 1]
		if (x <= a.x and x >= b.x) or (x >= a.x and x <= b.x):
			y = maxf(y, lerpf(a.y, b.y, 0.0 if is_equal_approx(a.x, b.x) else (x - a.x) / (b.x - a.x)))
			if is_equal_approx(a.x, b.x):
				y = maxf(y, b.y)
	if y == 0.0:
		y = (_line[-1] as Vector2).y
	return y


# ------------------------------------------------------------------ temples

func _temple(plinth: float) -> void:
	if words.is_empty():
		words = GameData._load("temples.json").get("temples", {})
	t = TEMPLES.get(gid, {})
	_base(plinth)
	if t.is_empty():
		_open_crown()
	else:
		_line = []
		for q: Array in t["line"]:
			_line.append(Vector2(q[0], q[1]))
		_long = 0.0
		_marks = PackedFloat32Array([0.0])
		for i in _line.size() - 1:
			_long += (_line[i] as Vector2).distance_to(_line[i + 1])
			_marks.append(_long)
		if t["form"] == "nave":
			_nave()
		else:
			_round()
		call("_look_" + gid)
	_readings()


## Plinth, floor and the steps up to the door.
func _base(plinth: float) -> void:
	var stone: Color = (st["floor"] as Color).lerp(st["wall"], 0.35)
	kit.box("slab", stone, Vector3(21.6, plinth, 29.0), Vector3(0, -plinth * 0.5, -2.5))
	kit.solid(Vector3(21.6, plinth, 29.0), Vector3(0, -plinth * 0.5, -2.5))
	kit.box("slab", stone * 1.12, Vector3(22.0, 0.22, 29.4), Vector3(0, -0.13, -2.5))
	_steps(12.0, 9.0, stone)


## Steps down to the ground in front, with a ramp to walk on.
func _steps(z: float, wide: float, stone: Color) -> void:
	var where := Vector3(0, 0, z + 5.0).rotated(Vector3.UP, node.rotation.y)
	var drop: float = clampf(float(node.get_meta("floor")) - GameData.height(plot["x"] + where.x, plot["z"] + where.z), 0.15, 5.0)
	var n := maxi(1, ceili(drop / 0.19))
	var run := maxf(0.36, 1.7 * drop / n)
	for i in n:
		var h := drop - (i + 1) * drop / n + 1.5
		kit.box("slab", stone * (1.05 if i % 2 else 0.96), Vector3(wide, h, run + 0.02), Vector3(0, -(i + 1) * drop / n - h * 0.5 + 0.0, z + (i + 0.5) * run))
	var l := Vector2(n * run, drop).length()
	var a := atan2(drop, n * run)
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(wide, 0.4, l + 0.5)
	cs.shape = b
	cs.transform = Transform3D(Basis(Vector3.RIGHT, a), Vector3(0, -drop * 0.5 - 0.2 / cos(a), z + n * run * 0.5))
	kit.body.add_child(cs)
	for s: float in [-1.0, 1.0]:                 # a lamp on each cheek of the steps
		var p := Vector3(s * (wide * 0.5 + 0.5), 0, z + 0.4)
		kit.box("slab", stone, Vector3(0.9, 2.0, 1.4), p - Vector3(0, 0.6, 0))
		_lamp(p + Vector3(0, 0.4, 0), 2.6)


func _lamp(p: Vector3, h: float, real := false) -> void:
	kit.rod("metal", (st["metal"] as Color) * 0.7, 0.06, h, p + Vector3(0, h * 0.5, 0))
	kit.turned("bowl", "metal", st["metal"], 0.6, 0.3, p + Vector3(0, h, 0))
	kit.ball("glow", (st["glow"] as Color).lerp(Color(1, 0.8, 0.5), 0.35) * 2.0, Vector3(0.34, 0.42, 0.34), p + Vector3(0, h + 0.34, 0))
	if real:
		_real_light((st["glow"] as Color).lerp(Color(1, 0.8, 0.5), 0.5), 1.8, 9.0, p + Vector3(0, h + 0.5, 0))


func _real_light(col: Color, energy: float, reach: float, at: Vector3) -> void:
	var l: OmniLight3D = kit.light(col, energy, reach, at)
	l.distance_fade_enabled = true
	l.distance_fade_begin = 70.0
	l.distance_fade_length = 25.0


func _nave() -> void:
	var bays: int = t["bays"]
	var wall := Sheet.new()
	var panes: Array = [Sheet.new(), Sheet.new(), Sheet.new()]
	for i in bays:
		for side: float in [-1.0, 1.0]:
			if int(t.get("missing", -1)) == i and side > 0.0:
				continue                         # Veilmind: a whole bay is simply not there
			var n := (i + (0 if side < 0.0 else 1)) % 3
			_bay(wall, panes[n], float(i) / bays, float(i + 1) / bays, side, true)
			_light_from(float(i) / bays, float(i + 1) / bays, side, n + 1)
	var top := _top(0.0)
	var high := minf(top - 2.6, 9.4)
	_gable(wall, Z0, [[-1.95, 1.95, 1.9, minf(1.9 + 7.8, top - 0.9), 2], [-6.0, -3.2, 1.9, minf(7.5, _top(6.0) - 0.7), 1], [3.2, 6.0, 1.9, minf(7.5, _top(6.0) - 0.7), 3]], 1.0)
	var low := minf(7.5, _top(6.0) - 0.7)
	_gable(wall, Z1, [[-6.0, -3.3, 1.6, low, 1], [3.3, 6.0, 1.6, low, 2], [-1.7, 1.7, 0.0, 4.4, 0], [-minf(1.7, (high - 5.0) * 0.5), minf(1.7, (high - 5.0) * 0.5), 5.2, 5.2 + minf(6.8, (top - 6.2)), 3]], -1.0)
	_hang(wall, _skin_mat(t["wall"], st["wall"]))
	for n in 3:
		_hang(panes[n], glass_mats(gid, n + 1)[0], true, false)
	for x: float in [-4.6, 0.0, 4.6]:            # light from the great window over the altar
		var n := 2 if x == 0.0 else (1 if x < 0.0 else 3)
		var w := 1.9 if x == 0.0 else 1.35
		_beam(Vector3(x - w, 1.9, Z0), Vector3(x + w, 1.9, Z0), Vector3(x - w, 8.2, Z0), Vector3(x + w, 8.2, Z0), Vector3.BACK, n, 5.0, -1.0)
	_doors(Z1)
	# benches either side of the aisle, all looking at the altar
	for i in 6:
		for side: float in [-1.0, 1.0]:
			kit.place(Vector3(side * 4.15, 0, 7.6 - i * 2.1), 0.0, _pew.bind(4.7))
	_runner(Vector3(0, 0, (Z1 - 8.0) * 0.5 + 0.6), 2.0, Z1 + 8.0)
	for z: float in [6.0, -1.5, -9.0]:
		_crown(Vector3(0, 6.2, z), minf(_top(0.0) - 0.3, 20.0), 2.5)
		_real_light((st["glow"] as Color).lerp(Color(1.0, 0.78, 0.5), 0.8), 2.8, 14.0, Vector3(0, 5.4, z))
	kit.box("slab", (st["floor"] as Color) * 1.2, Vector3(12.0, 0.36, 5.6), Vector3(0, 0.18, -12.4))
	kit.box("slab", (st["floor"] as Color) * 1.05, Vector3(13.2, 0.18, 6.8), Vector3(0, 0.09, -12.2))
	kit.solid(Vector3(12.0, 0.36, 5.6), Vector3(0, 0.18, -12.4))
	kit.solid(Vector3(13.2, 0.18, 6.8), Vector3(0, 0.09, -12.2))
	_altar(Vector3(0, 0.36, -12.6))


func _round() -> void:
	var bays: int = t["bays"]
	var wall := Sheet.new()
	var panes: Array = [Sheet.new(), Sheet.new(), Sheet.new()]
	for i in bays:
		var c := float(i) / bays
		var u0 := c - 0.5 / bays
		var u1 := c + 0.5 / bays
		var n := 1 if i == 0 else i % 3
		_bay(wall, panes[n], u0, u1, 1.0, true, i == 0)
		if i > 0:
			_light_from(u0, u1, 1.0, n + 1, 3.6)
	_hang(wall, _skin_mat(t["wall"], st["wall"]))
	for n in 3:
		_hang(panes[n], glass_mats(gid, n + 1)[0], true, false)
	_doors(_at(0.0, 0.0, 1.0).z)
	for row in 3:                                # rings of benches round the middle
		var r := 3.5 + row * 1.5
		var count := 6 + row * 3
		for i in count:
			var a := TAU * (i + 0.5) / count
			if absf(angle_difference(a, 0.0)) < 1.35 / r + 0.75 / r * 0.9 or absf(angle_difference(a, PI)) < 1.0 / r:
				continue
			kit.place(Vector3(sin(a) * r, 0, MID + cos(a) * r), a, _pew.bind(TAU * r / count - 0.35))
	_runner(Vector3(0, 0, 3.6), 1.9, 7.0)
	for i in 4:
		var a := TAU * (i + 0.5) / 4.0
		var p := Vector3(sin(a) * 4.8, 5.0, MID + cos(a) * 4.8)
		_crown(p, 7.6 if gid != "cinderhorde" else 6.9, 1.1)
		_real_light((st["glow"] as Color).lerp(Color(1.0, 0.78, 0.5), 0.8), 2.4, 11.0, p - Vector3(0, 0.6, 0))
	kit.put("rod", "slab", (st["floor"] as Color) * 1.15, Vector3(4.6, 0.3, 4.6), Vector3(0, 0.15, MID))
	kit.solid(Vector3(3.6, 0.3, 3.6), Vector3(0, 0.15, MID))
	_altar(Vector3(0, 0.3, MID))


## A ring of candles on a cord.
func _crown(at: Vector3, from: float, w: float) -> void:
	var m: Color = st["metal"]
	kit.put("ring", "metal", m, Vector3(w, 0.5, w), at)
	kit.between("metal", m, Vector3(at.x, from, at.z), at + Vector3(0, w * 0.55, 0), 0.025)
	var n := 12 if w > 2.0 else 6
	for i in n:
		var a := TAU * i / n
		var p := at + Vector3(sin(a), 0, cos(a)) * w * 0.45
		kit.candle(p, 0.2)
		if i % 3 == 0:
			kit.between("metal", m, p, at + Vector3(0, w * 0.55, 0), 0.014)


func _pew(long: float) -> void:
	seats += int(long / 0.65)
	kit.bench(st, long, true)
	kit.box("cloth", st["cloth"], Vector3(long - 0.16, 0.05, 0.34), Vector3(0, 0.5, 0))
	kit.box("wood", (st["wood"] as Color) * 1.25, Vector3(long + 0.06, 0.06, 0.12), Vector3(0, 0.98, 0.21))
	for s: float in [-1.0, 1.0]:
		kit.box("wood", (st["wood"] as Color) * 0.9, Vector3(0.09, 1.02, 0.5), Vector3(s * long * 0.5, 0.51, 0.02))


func _runner(at: Vector3, w: float, l: float) -> void:
	for i in 4:
		var k := i * 0.24
		kit.box("cloth", [st["accent"], st["cloth"], st["accent"], (st["cloth"] as Color) * 0.8][i], Vector3(w - k, 0.012, l - k), at + Vector3(0, 0.01 + i * 0.004, 0))


func _doors(z: float) -> void:                   # both leaves stand open
	for s: float in [-1.0, 1.0]:
		var hinge := Vector3(s * 1.75, 0, z + 0.1)
		kit.place(hinge, s * 0.35, func() -> void:
			kit.box("wood", st["wood"], Vector3(0.14, 4.1, 1.6), Vector3(0, 2.05, 0.85))
			for y: float in [0.7, 2.0, 3.4]:
				kit.box("metal", st["metal"], Vector3(0.18, 0.12, 1.5), Vector3(0, y, 0.85))
			kit.put("ring", "metal", st["metal"], Vector3(0.36, 0.5, 0.36), Vector3(-s * 0.1, 1.5, 1.35), Vector3(0, 0, PI * 0.5))
			kit.solid(Vector3(0.2, 4.0, 1.6), Vector3(0, 2.0, 0.85)))


## Table, candles, flowers, the tenth chair, and whatever this guild keeps there.
func _altar(at: Vector3) -> void:
	var round_one: bool = t.get("form", "") == "round" or t.is_empty()
	kit.place(at, 0.0, func() -> void:
		if not round_one:
			kit.box("slab", (st["wall"] as Color), Vector3(3.6, 0.95, 1.1), Vector3(0, 0.475, 0))
			kit.solid(Vector3(3.6, 1.0, 1.1), Vector3(0, 0.5, 0))
			kit.box("cloth", st["linen"], Vector3(3.75, 0.03, 1.25), Vector3(0, 0.965, 0))
			kit.box("cloth", st["cloth"], Vector3(1.5, 0.035, 1.3), Vector3(0, 0.97, 0))
			kit.box("cloth", st["cloth"], Vector3(1.5, 0.75, 0.02), Vector3(0, 0.6, 0.64))
			for i in 9:
				kit.rod("metal", st["metal"], 0.014, 0.12, Vector3(-0.68 + i * 0.17, 0.17, 0.645))
			for s: float in [-1.0, 1.0]:
				kit.candlestick(Vector3(s * 1.5, 0.98, 0), st["metal"])
				kit.flowers(Vector3(s * 1.05, 0.98, 0.2), st["accent"])
		for s: float in [-1.0, 1.0]:                 # banks of small candles, one for everybody who asked
			kit.place(Vector3(s * (3.6 if not round_one else 1.9), 0, 1.0 if not round_one else 0.0), 0.0 if not round_one else s * PI * 0.5, func() -> void:
				for row in 3:
					kit.box("metal", (st["metal"] as Color) * 0.7, Vector3(1.5, 0.05, 0.16), Vector3(0, 0.55 + row * 0.2, -row * 0.2))
					for i in 8:
						kit.candle(Vector3(-0.63 + i * 0.18, 0.575 + row * 0.2, -row * 0.2), 0.08 + 0.05 * ((i * 7 + row * 3) % 4), (i * 5 + row) % 7 != 0)
				for q: float in [-0.7, 0.7]:
					kit.rod("metal", (st["metal"] as Color) * 0.7, 0.03, 0.95, Vector3(q, 0.48, -0.2)))
		var bare := st.duplicate()
		bare["wood"] = Color(0.8, 0.78, 0.74)
		kit.place(Vector3(2.55, 0, -0.9) if not round_one else Vector3(0, 0, -1.9), PI if not round_one else 0.0, kit.chair.bind(bare, 1)))


# ------------------------------------------------------------------ what makes each one theirs

func _look_azure_concord() -> void:
	# everything dead vertical: needle towers, brass lines, and one great plumb bob over the aisle
	for s: float in [-1.0, 1.0]:
		_needle(Vector3(s * 8.6, 0, Z1), 2.6, 17.0, 12.0)
		_needle(Vector3(s * 8.6, 0, Z0), 1.8, 14.5, 7.0)
		for i in 6:
			var z := lerpf(Z1, Z0, i / 5.0)
			kit.box("plaster", st["wall"], Vector3(0.9, 13.4, 0.9), Vector3(s * 8.75, 6.7, z))
			kit.put("cone", "slab", st["trim"], Vector3(1.0, 2.6, 1.0), Vector3(s * 8.75, 14.7, z))
			if i > 0 and i < 5:
				kit.between("metal", st["metal"], Vector3(s * 9.35, 12.0, z), Vector3(s * 9.35, 5.0, z), 0.03)
				kit.put("cone", "metal", st["metal"], Vector3(0.36, 0.7, 0.36), Vector3(s * 9.35, 4.7, z), Vector3(PI, 0, 0))
			kit.rod("slab", (st["wall"] as Color) * 1.05, 0.34, 12.4, Vector3(s * 6.95, 6.2, z))
			kit.put("rod", "metal", st["metal"], Vector3(0.95, 0.24, 0.95), Vector3(s * 6.95, 11.9, z))
			kit.put("rod", "slab", st["wall"], Vector3(1.0, 0.4, 1.0), Vector3(s * 6.95, 0.2, z))
			kit.solid(Vector3(0.7, 8.0, 0.7), Vector3(s * 6.95, 4.0, z))
			kit.between("wood", st["trim"], Vector3(s * 8.3, 12.6, z), Vector3(0, 20.6, z), 0.14)
	var bob := Vector3(0, 0, -7.6)
	kit.between("metal", st["metal"], bob + Vector3(0, 20.4, 0), bob + Vector3(0, 2.6, 0), 0.025)
	kit.ball("metal", st["metal"], Vector3(0.8, 0.8, 0.8), bob + Vector3(0, 2.5, 0))
	kit.put("cone", "metal", st["metal"], Vector3(1.0, 1.7, 1.0), bob + Vector3(0, 1.55, 0), Vector3(PI, 0, 0))
	for i in 3:                                  # the level it has never left
		kit.put("ring", "metal", st["metal"], Vector3(3.2 - i, 0.25, 3.2 - i), bob + Vector3(0, 0.03, 0))
	for i in 10:                                 # ten marks, and the last left blank
		var a := TAU * i / 10.0
		if i < 9:
			kit.box("metal", st["metal"], Vector3(0.1, 0.02, 0.4), bob + Vector3(sin(a) * 1.35, 0.03, cos(a) * 1.35), Vector3(0, a, 0))


func _needle(at: Vector3, w: float, h: float, tip: float) -> void:
	kit.box("plaster", st["wall"], Vector3(w, h, w), at + Vector3(0, h * 0.5, 0))
	kit.solid(Vector3(w, h, w), at + Vector3(0, h * 0.5, 0))
	kit.box("slab", st["trim"], Vector3(w + 0.4, 0.4, w + 0.4), at + Vector3(0, h, 0))
	kit.put("cone", "slab", st["trim"], Vector3(w * 1.25, tip, w * 1.25), at + Vector3(0, h + tip * 0.5, 0))
	kit.rod("metal", st["metal"], 0.05, 2.0, at + Vector3(0, h + tip + 0.7, 0))
	kit.ball("metal", st["metal"], Vector3.ONE * 0.5, at + Vector3(0, h + tip + 0.2, 0))
	for y in 3:
		for a in 4:
			var d := Vector3(sin(a * PI * 0.5), 0, cos(a * PI * 0.5))
			kit.box("glow", (st["glow"] as Color) * 0.8, Vector3(0.24 if absf(d.z) > 0.5 else 0.05, 2.4, 0.05 if absf(d.z) > 0.5 else 0.24), at + d * (w * 0.5 + 0.01) + Vector3(0, h * 0.35 + y * 3.4, 0))


func _look_thornwild_pact() -> void:
	# pairs of ribs that nearly meet, thorns outside, and a living tree for an altar
	for i in 6:
		var z := lerpf(Z1 - 0.1, Z0 + 0.1, i / 5.0)
		for s: float in [-1.0, 1.0]:
			var was := _outline(0.0) * Vector2(s * 1.0, 1)
			for k in 12:
				var o := _outline((k + 1) / 12.0) * Vector2(s, 1)
				var r := 0.46 * (1.0 - k / 15.0)
				kit.between("plain", (st["metal"] as Color) * (0.82 + 0.015 * k), Vector3(was.x, was.y, z), Vector3(o.x, o.y, z), r)
				kit.ball("plain", (st["metal"] as Color) * 0.85, Vector3.ONE * r * 2.05, Vector3(o.x, o.y, z))
				if k % 3 == 1:
					var dir := Vector3(o.x, o.y - 5.0, 0).normalized()
					kit.between("plain", Color(0.2, 0.14, 0.12), Vector3(o.x, o.y, z), Vector3(o.x, o.y, z) + dir * 1.0 + Vector3(0, 0.3, 0), 0.12)
				was = o
			kit.between("plain", (st["metal"] as Color) * 1.05, Vector3(was.x, was.y, z), Vector3(s * 0.12, was.y + 0.55, z - s * 0.3), 0.13)
	for s: float in [-1.0, 1.0]:                 # two great horns at the door
		var was := Vector3(s * 2.4, 0, Z1 + 0.8)
		for k in 9:
			var a := (k + 1) / 9.0
			var to := Vector3(s * (2.4 + sin(a * PI) * 1.9 - a * 1.5), a * 7.4, Z1 + 0.8 + a * 0.6)
			kit.between("shiny", (st["metal"] as Color) * (0.7 + 0.04 * k), was, to, 0.34 * (1.0 - a * 0.85))
			was = to
	var tree := Vector3(0, 0.36, -13.9)
	_grow_tree(tree, Vector3.UP, 2.4, 0.42, 4)
	for i in 9:
		var a := TAU * i / 9.0
		kit.between("bark", Color(0.42, 0.3, 0.2), tree + Vector3(0, 0.5, 0), tree + Vector3(sin(a) * 2.2, -0.05, cos(a) * 1.5), 0.13)
	kit.ball("glow", Color(2.4, 1.3, 0.4), Vector3(0.6, 0.8, 0.6), Vector3(0, 1.75, -12.6))      # the Heartwood Seed's likeness
	kit.turned("bowl", "bark", Color(0.42, 0.3, 0.2), 1.1, 0.4, Vector3(0, 1.32, -12.6))


func _grow_tree(at: Vector3, dir: Vector3, l: float, r: float, more: int) -> void:
	var to := at + dir.normalized() * l
	kit.between("bark", Color(0.42, 0.3, 0.2), at, to, r)
	if more == 0:
		for i in 3:
			kit.ball("plain", Color(0.36, 0.52, 0.2).lerp(Color(0.8, 0.86, 0.36), kit.rng.randf() * 0.7), Vector3(1.7, 1.1, 1.5) * kit.rng.randf_range(0.6, 1.0), to + Vector3(kit.rng.randf_range(-0.5, 0.5), 0.2, kit.rng.randf_range(-0.4, 0.4)))
		return
	for i in 2 + int(more == 4):
		var a: float = kit.rng.randf() * TAU
		_grow_tree(to, dir + Vector3(cos(a), 0.1, sin(a) * 0.6) * 0.75, l * 0.72, r * 0.66, more - 1)


func _look_skyforge() -> void:
	# the roof hangs from four cranes, and four iron weights hang opposite
	kit.box("plate", st["trim"], Vector3(19.6, 0.5, 28.6), Vector3(0, 10.9, (Z0 + Z1) * 0.5))
	kit.solid(Vector3(19.6, 0.5, 28.6), Vector3(0, 10.9, (Z0 + Z1) * 0.5))
	for i in 5:                                  # saw-tooth glass along the top
		var z := lerpf(Z1 - 2.6, Z0 + 2.6, i / 4.0)
		kit.box("plate", st["wall"], Vector3(19.0, 0.25, 5.4), Vector3(0, 12.35, z), Vector3(0.45, 0, 0))
		kit.box("glow", (st["glow"] as Color) * 0.9, Vector3(18.4, 2.0, 0.12), Vector3(0, 12.1, z - 2.4))
	for sx: float in [-1.0, 1.0]:
		for z: float in [Z1 - 1.0, Z0 + 1.0]:
			var foot := Vector3(sx * 9.6, 0, z)
			for q: float in [-0.55, 0.55]:
				kit.box("plate", st["wall"], Vector3(0.28, 19.0, 0.28), foot + Vector3(0, 9.5, q))
			for k in 9:
				kit.between("metal", st["metal"], foot + Vector3(0, k * 2.05, -0.55 if k % 2 else 0.55), foot + Vector3(0, (k + 1) * 2.05, 0.55 if k % 2 else -0.55), 0.06)
			kit.solid(Vector3(0.5, 9.0, 1.4), foot + Vector3(0, 4.5, 0))
			kit.box("plate", st["wall"], Vector3(9.0, 0.6, 0.7), foot + Vector3(-sx * 1.6, 19.2, 0))
			for q: float in [0.0, 3.6]:
				kit.between("plain", Color(0.2, 0.15, 0.1), foot + Vector3(-sx * (2.0 + q), 19.0, 0), foot + Vector3(-sx * (2.0 + q), 11.1, 0), 0.05)
			kit.between("plain", Color(0.2, 0.15, 0.1), foot + Vector3(sx * 2.4, 19.0, 0), foot + Vector3(sx * 2.4, 12.6, 0), 0.05)
			kit.box("metal", (st["trim"] as Color) * 0.8, Vector3(1.6, 2.4, 1.6), foot + Vector3(sx * 2.4, 11.4, 0))
			for y: float in [10.5, 12.3]:
				kit.box("metal", st["metal"], Vector3(1.7, 0.16, 1.7), foot + Vector3(sx * 2.4, y, 0))
	for i in 6:
		for s: float in [-1.0, 1.0]:
			var z := lerpf(Z1, Z0, i / 5.0)
			kit.box("plate", (st["wall"] as Color) * 0.8, Vector3(0.5, 9.2, 0.5), Vector3(s * 8.6, 4.6, z))
			for k in 8:
				kit.ball("metal", st["metal"], Vector3.ONE * 0.13, Vector3(s * 8.33, 0.7 + k * 1.1, z))
			if i < 5:
				kit.between("plain", Color(0.2, 0.15, 0.1), Vector3(s * 6.7, 10.7, z - 2.6), Vector3(s * 6.7, 5.4, z - 2.6), 0.03)
				kit.turned("bell", "metal", st["metal"], 0.9, 0.6, Vector3(s * 6.7, 4.8, z - 2.6))
				kit.ball("glow", Color(2.2, 1.4, 0.6), Vector3.ONE * 0.3, Vector3(s * 6.7, 4.8, z - 2.6))
	# over the altar: the gear out of the engine that cracked the sky, hung where all can see it
	var g := Vector3(0, 6.0, -11.6)
	for s: float in [-1.0, 1.0]:
		kit.between("plain", Color(0.2, 0.15, 0.1), Vector3(s * 1.0, 10.7, g.z), g + Vector3(s * 1.0, 1.0, 0), 0.05)
	for i in 14:
		var a := TAU * i / 14.0
		kit.box("metal", st["metal"], Vector3(0.42, 0.5, 0.36), g + Vector3(cos(a), sin(a), 0) * 1.72, Vector3(0, 0, a + PI * 0.5))
		if i % 2 == 0 and i != 6:                 # one spoke is gone
			kit.between("metal", st["metal"], g, g + Vector3(cos(a), sin(a), 0) * 1.4, 0.09)
	kit.put("ring", "metal", st["metal"], Vector3(3.6, 2.4, 3.6), g, Vector3(PI * 0.5, 0, 0))
	kit.rod("metal", st["trim"], 0.4, 0.5, g, Vector3(PI * 0.5, 0, 0))


func _look_rotbloom_circle() -> void:
	# one great cap over a ring of posts, all of it leaning at the fountain
	var lean := Basis(Vector3.RIGHT, 0.055)
	var was: Transform3D = kit.base
	kit.base = was * Transform3D(lean, Vector3(0, 0, MID))
	kit.turned("cap", "plaster", (st["cloth"] as Color).lerp(Color(0.62, 0.48, 0.7), 0.4), 27.0, 6.4, Vector3(0, 7.6, 0))
	kit.put("rod", "plain", (st["linen"] as Color) * 0.95, Vector3(26.4, 0.16, 26.4), Vector3(0, 7.55, 0))
	for i in 72:
		var a := TAU * i / 72.0
		var d := Vector3(sin(a), 0, cos(a))
		kit.box("plain", (st["linen"] as Color) * (0.7 + 0.12 * (i % 2)), Vector3(0.06, 0.75, 10.2), d * 8.0 + Vector3(0, 7.15, 0), Vector3(0, a, 0))
	for i in 17:
		var a := i * 2.4
		var r := 2.5 + i * 0.55
		var h := 6.4 * sqrt(maxf(0.0, 1.0 - pow(r / 13.8, 2.0)))
		kit.ball("plain", Color(0.88, 0.8, 0.68), Vector3(1.5, 0.4, 1.4) * (0.5 + 0.1 * (i % 5)), Vector3(sin(a) * r, 7.6 + h * 0.98, cos(a) * r), Vector3(cos(a), 0, -sin(a)) * r * 0.05)
	kit.base = was
	for i in 9:
		var u := (i + 0.5) / 9.0
		for k in 5:
			kit.between("bark", (st["wood"] as Color) * 1.1, _at(u, k / 5.0, 1.0), _at(u, (k + 1) / 5.0, 1.0), 0.5 - 0.04 * k)
		var foot := _at(u, 0.0, 1.0)
		for j in 4:                              # shelves of fungus up the posts
			var p := foot * 1.02 + Vector3(0, 1.4 + j * 1.3, 0)
			kit.turned("cap", "plain", (st["linen"] as Color).lerp(st["cloth"], 0.25 * j), 1.1 - 0.12 * j, 0.28, p)
		for j in 5:
			var a := u * TAU + (j - 2) * 0.09
			var q := Vector3(sin(a) * (7.0 - 0.3 * (j % 2)), 0, MID + cos(a) * (7.0 - 0.3 * (j % 2)))
			kit.rod("plain", Kit.PALE, 0.045, 0.35 + 0.12 * (j % 3), q + Vector3(0, 0.18 + 0.06 * (j % 3), 0))
			kit.turned("cap", "glow", (st["glow"] as Color) * (0.9 + 0.3 * (j % 2)), 0.36, 0.2, q + Vector3(0, 0.33 + 0.12 * (j % 3), 0))
	# in the middle, the names: rings of small stones, and a stem nobody planted
	var c := Vector3(0, 0.3, MID)
	kit.turned("pot", "bark", st["wood"], 1.3, 0.9, c)
	kit.rod("plain", Kit.PALE, 0.24, 2.6, c + Vector3(0, 1.9, 0))
	kit.turned("cap", "glow", (st["glow"] as Color) * 1.3, 2.4, 0.9, c + Vector3(0, 3.0, 0))
	_real_light(st["glow"], 2.4, 8.0, c + Vector3(0, 2.6, 0.8))
	for r in 3:
		for i in 14 + r * 5:
			var a := TAU * i / (14.0 + r * 5)
			kit.ball("plain", Color(0.72, 0.7, 0.64), Vector3(0.18, 0.13, 0.15), c + Vector3(sin(a) * (1.0 + r * 0.36), 0.04, cos(a) * (1.0 + r * 0.36)))


func _look_gilded_accord() -> void:
	# a counting hall, not a church: black lacquer posts, gold wire, comb cells full of kept promises
	for i in 6:
		var u := (i + 0.5) / 6.0
		var a := _at(u, 0.0, 1.0)
		var top := _at(u, _v_at(10.5), 1.0)
		kit.box("shiny", st["trim"], Vector3(0.9, 11.0, 0.9), (a + top) * 0.5, Vector3(0, u * TAU, 0))
		for y: float in [0.4, 5.4, 10.6]:
			kit.box("metal", st["metal"], Vector3(1.06, 0.2, 1.06), a + Vector3(0, y, 0), Vector3(0, u * TAU, 0))
		kit.put("hex", "metal", st["metal"], Vector3(1.0, 1.6, 1.0), a + Vector3(0, 11.8, 0))
		kit.put("hex", "glow", (st["glow"] as Color) * 1.5, Vector3(0.6, 1.0, 0.6), a + Vector3(0, 13.1, 0))
		var w := _at(float(i) / 6.0, 0.02, 1.0)
		if i > 0:                                # cells along the foot of each wall, some still empty
			var face := atan2(w.x, w.z - MID)
			for k in 14:
				var x := (k % 7 - 3) * 0.62 + (0.31 if k >= 7 else 0.0)
				var p := Vector3(w.x * 0.955, 0.5 + (0.54 if k >= 7 else 0.0), MID + (w.z - MID) * 0.955) + Vector3(cos(face), 0, -sin(face)) * x
				kit.put("hex", "metal", st["metal"], Vector3(0.68, 0.3, 0.68), p, Vector3(PI * 0.5, face, 0))
				if (k + i) % 5:
					kit.put("hex", "glow", Color(1.5, 0.95, 0.3) * (0.7 + 0.1 * (k % 3)), Vector3(0.54, 0.34, 0.54), p, Vector3(PI * 0.5, face, 0))
	for r in 3:                                  # gold wire drawn across the crown, every end tied
		for i in 6:
			var a := _at((i + 0.5) / 6.0, _v_at(10.2), 1.0)
			var b := _at((i + 2.5) / 6.0, _v_at(10.2), 1.0)
			kit.between("metal", st["metal"], a - Vector3(0, r * 0.35, 0), b - Vector3(0, r * 0.35, 0), 0.02)
	var c := Vector3(0, 0.3, MID)
	kit.put("hex", "shiny", st["trim"], Vector3(2.0, 1.0, 2.0), c + Vector3(0, 0.5, 0))
	kit.put("hex", "metal", st["metal"], Vector3(2.2, 0.1, 2.2), c + Vector3(0, 1.02, 0))
	for s: float in [-1.0, 1.0]:                 # the great ledger, open at its one blank page of gold
		kit.box("plain", Kit.PALE if s < 0.0 else Color(1.0, 0.8, 0.35), Vector3(0.62, 0.07, 0.86), c + Vector3(s * 0.32, 1.13, 0), Vector3(0.12, 0, s * 0.12))
	for i in 7:
		kit.box("plain", Color(0.15, 0.13, 0.15), Vector3(0.44, 0.008, 0.02), c + Vector3(-0.33, 1.17, -0.3 + i * 0.1), Vector3(0.12, 0, -0.12))
	for i in 5:                                  # and over it a knot as big as a cart
		var a := TAU * i / 5.0
		kit.put("ring", "cloth" if i % 2 else "metal", Color(0.75, 0.12, 0.16) if i % 2 else st["metal"], Vector3(2.4, 2.6, 2.4), c + Vector3(sin(a) * 0.65, 5.6 + cos(a) * 0.65, 0), Vector3(PI * 0.5 + 0.35 * sin(a), 0.5 * cos(a), 0))
	kit.between("metal", st["metal"], c + Vector3(0, 7.0, 0), c + Vector3(0, 17.8, 0), 0.04)


func _look_cinderhorde() -> void:
	# a great bell mouth open to the sky: black glass ribs, rings of felt seats, one coal kept asleep
	for i in 9:
		var u := (i + 0.5) / 9.0
		for k in 10:
			kit.between("shiny", Color(0.1, 0.085, 0.1), _at(u, k / 10.0, 1.0) * 1.0, _at(u, (k + 1) / 10.0, 1.0), 0.34 - 0.015 * k)
		var tip := _at(u, 1.0, 1.0)
		var out := Vector3(tip.x, 0, tip.z - MID).normalized()
		kit.turned("horn", "metal", Color(0.16, 0.13, 0.13), 1.5, 2.4, tip + out * 0.2, Vector3(0.7 * out.z, 0, -0.7 * out.x))
		kit.ball("glow", (st["glow"] as Color) * 1.8, Vector3(0.8, 0.4, 0.8), tip + out * 1.5 + Vector3(0, 1.75, 0))
	for k in 48:                                 # stepped hem where the wall flares
		var u := k / 48.0
		var p := _at(u, 0.99, 1.0)
		kit.box("metal", st["trim"], Vector3(1.6, 0.4, 0.4), p + Vector3(0, 0.2, 0), Vector3(0, u * TAU, 0))
	var c := Vector3(0, 0.3, MID)
	kit.turned("bowl", "shiny", Color(0.1, 0.085, 0.1), 3.0, 0.8, c)
	for i in 26:
		var a := i * 2.4
		var r := 0.22 * sqrt(float(i))
		kit.ball("glow", Color(2.8, 0.7 + 0.12 * (i % 5), 0.15) * (0.6 + 0.15 * (i % 3)), Vector3(0.36, 0.24, 0.32), c + Vector3(sin(a) * r, 0.62 + 0.05 * (i % 3), cos(a) * r))
	_real_light(Color(1.0, 0.42, 0.14), 3.0, 10.0, c + Vector3(0, 1.8, 0))
	for i in 5:                                  # wind-harps of black glass, hung so they never quite ring
		var a := TAU * i / 5.0 + 0.3
		var p := Vector3(sin(a) * 5.4, 0, MID + cos(a) * 5.4)
		for s: float in [-0.5, 0.5]:
			kit.between("metal", st["metal"], p + Vector3(cos(a) * s, 4.4, -sin(a) * s), p + Vector3(cos(a) * s, 7.4, -sin(a) * s), 0.05)
		kit.between("metal", st["metal"], p + Vector3(-cos(a) * 0.6, 7.4, sin(a) * 0.6), p + Vector3(cos(a) * 0.6, 7.4, -sin(a) * 0.6), 0.05)
		for k in 7:
			kit.between("shiny", Color(0.12, 0.1, 0.14), p + Vector3(cos(a), 0, -sin(a)) * (k - 3) * 0.14 + Vector3(0, 7.3, 0), p + Vector3(cos(a), 0, -sin(a)) * (k - 3) * 0.14 + Vector3(0, 5.0 + 0.2 * k, 0), 0.04)


func _look_veilmind() -> void:
	# a dark box with a piece gone, standing in its own reflection
	kit.box("shiny", Color(0.012, 0.014, 0.035), Vector3(16.4, 0.02, 9.6), Vector3(0, 0.012, 5.6))
	for z in 13:                                 # stepping stones: you cross water to sit down
		kit.box("slab", st["trim"], Vector3(2.4, 0.07, 1.2), Vector3(0.12 * sin(z * 2.0), 0.03, Z1 - 0.9 - z * 1.45))
	var gap := lerpf(Z1, Z0, 1.5 / 5.0)          # the bay that isn't there: the frame ends in mid-air
	for q: Array in [[Vector3(8.5, 9.6, gap + 2.65), Vector3(0.6, 2.4, 0.5)], [Vector3(8.5, 1.0, gap - 2.65), Vector3(0.6, 2.0, 0.5)]]:
		kit.box("metal", st["metal"], q[1], q[0])
	for i in 5:                                  # and its cubes are drifting off
		var s := 1.5 - i * 0.24
		kit.box("plaster", st["wall"], Vector3(s, s, s), Vector3(10.2 + i * 0.9, 5.2 + i * 1.7, gap + 0.5 - i * 0.5), Vector3(0.3 * i, 0.5 * i, 0.2 * i))
	for i in 6:
		var z := lerpf(Z1, Z0, i / 5.0)
		for s: float in [-1.0, 1.0]:
			kit.box("metal", st["metal"], Vector3(0.34, 11.2, 0.34), Vector3(s * 8.5, 5.6, z))
			kit.box("shiny", Color(0.2, 0.22, 0.4), Vector3(0.06, 6.0, 0.8), Vector3(s * 8.22, 5.0, z))
			if i > 0 and i < 5:
				for k in 6:                      # indigo cloth, one length on every line but one
					if not (i == 3 and s > 0.0):
						kit.box("cloth", (st["cloth"] as Color) * (0.9 + 0.2 * (k % 2)), Vector3(0.05, 6.2, 0.2), Vector3(s * (6.6 + 0.05 * (k % 2)), 7.9, z - 0.5 + k * 0.2))
	kit.box("plaster", (st["wall"] as Color) * 0.8, Vector3(17.6, 0.5, 27.2), Vector3(0, 11.4, (Z0 + Z1) * 0.5))
	var c := Vector3(0, 0.36, -12.6)             # half a face, looking at the other half in the water
	kit.ball("shiny", Color(0.86, 0.88, 0.95), Vector3(1.5, 2.0, 0.7), c + Vector3(-0.1, 2.5, 0.0))
	kit.box("plain", Color(0.02, 0.02, 0.04), Vector3(0.9, 2.2, 0.9), c + Vector3(0.52, 2.5, 0.02))
	kit.ball("plain", Color(0.03, 0.03, 0.06), Vector3(0.36, 0.17, 0.2), c + Vector3(-0.4, 2.65, 0.3))
	kit.ball("plain", Color(0.3, 0.2, 0.4), Vector3(0.34, 0.08, 0.16), c + Vector3(-0.28, 1.95, 0.31))
	for i in 9:                                  # moth lamps
		var a := i * 1.9
		kit.ball("glow", (st["glow"] as Color) * 1.6, Vector3(0.16, 0.22, 0.16), Vector3(sin(a) * 5.2, 4.6 + 0.6 * sin(i * 2.3), 6.0 - i * 2.0))
		kit.between("metal", Kit.IRON, Vector3(sin(a) * 5.2, 4.8 + 0.6 * sin(i * 2.3), 6.0 - i * 2.0), Vector3(sin(a) * 5.2, 11.0, 6.0 - i * 2.0), 0.01)


func _look_verdant_wardens() -> void:
	# bent bows under wool, bells on every line, and one great silver bell with no rope
	for i in 6:
		var z := lerpf(Z1, Z0, i / 5.0)
		for s: float in [-1.0, 1.0]:
			for k in 14:
				var a := _outline(k / 14.0)
				var b := _outline((k + 1) / 14.0)
				kit.between("wood", (st["wood"] as Color) * 1.15, Vector3(a.x * s, a.y, z), Vector3(b.x * s, b.y, z), 0.2)
			kit.between("plain", Kit.PALE, Vector3(s * 8.6, 4.5, z), Vector3(s * 12.4, -1.2, z), 0.03)     # guy lines
			for k in 4:
				kit.turned("bell", "metal", st["metal"], 0.22, 0.26, Vector3(s * lerpf(8.9, 11.8, k / 3.0), lerpf(3.7, -0.6, k / 3.0), z))
			if i < 5:
				for k in 7:
					var x := s * (1.2 + k * 0.9)
					var y := _top(absf(x)) - 0.6 - 0.25 * sin(k / 6.0 * PI)
					kit.turned("bell", "metal", st["metal"], 0.24, 0.28, Vector3(x, y - 0.3, z - 2.6))
					if k > 0:
						kit.between("plain", Kit.PALE, Vector3(x - s * 0.9, _top(absf(x) - 0.9) - 0.6 - 0.25 * sin((k - 1) / 6.0 * PI), z - 2.6), Vector3(x, y, z - 2.6), 0.012)
	kit.between("wood", (st["wood"] as Color) * 1.15, Vector3(0, 12.4, Z1 + 0.8), Vector3(0, 12.4, Z0 - 0.8), 0.22)
	for i in 40:                                 # braided grass along the floor
		kit.ball("plain", Color(0.5, 0.62, 0.32), Vector3(0.5, 0.1, 0.24), Vector3(-1.15 + 2.3 * (i % 2), 0.04, Z1 - 0.6 - int(i / 2.0) * 0.92), Vector3(0, 0.6 if int(i / 2.0) % 2 else -0.6, 0))
	kit.turned("bell", "metal", st["metal"], 2.3, 2.3, Vector3(0, 4.2, -12.4))
	kit.ball("metal", (st["metal"] as Color) * 0.8, Vector3.ONE * 0.42, Vector3(0, 4.15, -12.4))
	kit.between("plain", Kit.PALE, Vector3(0, 6.5, -12.4), Vector3(0, 12.2, -12.4), 0.05)
	for i in 5:                                  # a flock carved of pale wood, coming in out of the weather
		var p := Vector3(-5.6 + (i % 2) * 0.9, 0.36, -10.9 - i * 0.75)
		kit.ball("cloth", Color(0.96, 0.94, 0.88), Vector3(0.62, 0.52, 0.9), p + Vector3(0, 0.55, 0))
		kit.ball("plain", Color(0.35, 0.28, 0.24), Vector3(0.24, 0.26, 0.34), p + Vector3(0, 0.72, 0.52))
		for q in 4:
			kit.rod("plain", Color(0.35, 0.28, 0.24), 0.035, 0.34, p + Vector3(0.17 if q % 2 else -0.17, 0.17, 0.25 if q > 1 else -0.25))


func _look_quickgene_lab() -> void:
	# an egg with its windows let into the shell, and one still warm in the middle
	for i in 8:
		var u := (i + 0.5) / 8.0
		for k in 14:
			kit.between("shiny", st["trim"], _at(u, k / 14.0, 1.0), _at(u, (k + 1) / 14.0, 1.0), 0.17 - 0.006 * k)
	kit.turned("egg", "shiny", st["cloth"], 1.2, 1.9, Vector3(0, 15.9, MID))
	for i in 46:                                 # moss, wherever the shell holds the wet
		var u := i * 0.0927
		var v := 0.02 + 0.1 * float((i * 7) % 5) / 5.0
		kit.ball("plain", Color(0.32, 0.52, 0.28).lerp(Color(0.55, 0.7, 0.34), (i % 4) * 0.25), Vector3(1.3, 0.55, 0.8), _at(u, v, 1.0) * Vector3(1.015, 1, 1.015), Vector3(0, u * TAU, 0))
	var c := Vector3(0, 0.3, MID)
	for i in 30:
		var a := i * 2.4
		kit.between("straw", Color(1.0, 0.9, 0.62), c + Vector3(sin(a) * 1.2, 0.15 + 0.02 * (i % 9), cos(a) * 1.2), c + Vector3(sin(a + 1.3) * 1.25, 0.3 + 0.03 * (i % 7), cos(a + 1.3) * 1.25), 0.05)
	kit.turned("egg", "clear", Color(0.8, 1.0, 0.95, 0.35), 2.3, 2.9, c + Vector3(0, 0.25, 0))
	kit.turned("egg", "glow", Color(1.9, 0.95, 1.35), 1.0, 1.35, c + Vector3(0, 0.6, 0))
	_real_light(st["glow"], 2.6, 9.0, c + Vector3(0, 1.8, 0.4))
	for i in 10:                                 # ten small eggs round it, and one of them has never been warm
		var a := TAU * i / 10.0
		var p := c + Vector3(sin(a) * 1.75, 0, cos(a) * 1.75)
		kit.turned("bowl", "shiny", st["trim"], 0.4, 0.18, p)
		kit.turned("egg", "shiny" if i != 5 else "plain", Color.from_hsv(i / 10.0, 0.35, 0.95) if i != 5 else Color(0.75, 0.75, 0.75), 0.36, 0.48, p + Vector3(0, 0.1, 0))


## Stormroot has no walls: four trunks that fork, fork again, and hold their
## windows up in the wind.
func _open_crown() -> void:
	var wood: Color = Color(0.86, 0.74, 0.56)
	kit.box("wood", wood * 0.95, Vector3(18.0, 0.12, 24.0), Vector3(0, 0.02, -2.0))
	for sx: float in [-1.0, 1.0]:
		for z: float in [7.5, -11.5]:
			_fork_up(Vector3(sx * 8.0, 0, z), Vector3(-sx * 0.12, 1, -signf(z) * 0.08), 7.0, 0.62, 3, wood)
			kit.solid(Vector3(1.1, 8.0, 1.1), Vector3(sx * 8.0, 4.0, z))
			for k in 8:                          # copper leaf in the scars
				kit.ball("metal", st["metal"], Vector3(0.3, 0.6, 0.3), Vector3(sx * (8.0 - k * 0.1), 0.8 + k * 0.8, z) + Vector3(sin(k * 2.2), 0, cos(k * 2.2)) * 0.5)
		for i in 4:                              # windows hung on white rope between the trunks
			_hung_glass(Vector3(sx * 8.0, 5.0, 4.6 - i * 4.4), sx * -PI * 0.5, 2.3, 4.6, i % 3 + 1)
	for i in 3:
		_hung_glass(Vector3((i - 1) * 4.3, 5.6 + (0.9 if i == 1 else 0.0), -12.6), 0.0, 3.2 if i == 1 else 2.6, 6.4 if i == 1 else 5.2, [1, 2, 3][i])
	for s: float in [-1.0, 1.0]:                 # white sails overhead, open between
		var sail := Sheet.new()
		for i in 8:
			for j in 6:
				var q: Array = []
				for e: Array in [[i, j], [i + 1, j], [i + 1, j + 1], [i, j + 1]]:
					var a: float = e[0] / 8.0
					var b: float = e[1] / 6.0
					q.append(Vector3(s * lerpf(1.6, 9.6, b), 13.5 - 3.0 * b - 1.5 * sin(b * PI) + 1.3 * pow(absf(a - 0.5) * 2.0, 2.0), lerpf(9.0, -13.0, a)))
				sail.quad(q[0], q[1], q[2], q[3])
		_hang(sail, _skin_mat("cloth", st["linen"]), false)
		for z: float in [9.0, 3.5, -2.0, -7.5, -13.0]:
			kit.between("plain", Kit.PALE, Vector3(s * 9.6, 10.6, z), Vector3(s * 10.6, 0, z), 0.03)
			kit.box("cloth", st["cloth"], Vector3(0.05, 0.5, 1.1), Vector3(s * 9.7, 9.6, z - 0.6))
		for i in 6:
			kit.place(Vector3(s * 4.1, 0.08, 6.2 - i * 2.1), 0.0, _pew.bind(4.4))
		for z: float in [9.2, -13.2]:            # rope rails where there would be a wall
			kit.rod("wood", wood, 0.09, 1.2, Vector3(s * 9.4, 0.6, z))
		for y: float in [0.6, 1.05]:
			kit.between("plain", Kit.PALE, Vector3(s * 9.4, y, 9.2), Vector3(s * 9.4, y, -13.2), 0.035)
		kit.solid(Vector3(0.2, 1.2, 22.4), Vector3(s * 9.4, 0.6, -2.0))
	_runner(Vector3(0, 0.08, 1.4), 2.0, 17.0)
	kit.put("rod", "wood", wood * 1.05, Vector3(6.4, 0.3, 4.6), Vector3(0, 0.23, -10.0))
	kit.solid(Vector3(5.0, 0.38, 3.8), Vector3(0, 0.19, -10.0))
	_altar(Vector3(0, 0.38, -10.0))
	_fork_up(Vector3(0, 0.38, -10.0), Vector3.UP, 1.5, 0.16, 2, Color(0.8, 0.95, 1.0), "glow")            # lightning, caught standing
	_real_light(st["glow"], 2.4, 9.0, Vector3(0, 3.0, -9.4))
	for z: float in [5.0, -2.5]:
		_real_light((st["glow"] as Color).lerp(Color(1, 0.85, 0.6), 0.6), 1.8, 12.0, Vector3(0, 6.0, z))


func _fork_up(at: Vector3, dir: Vector3, l: float, r: float, more: int, col: Color, kind := "bark") -> void:
	var to := at + dir.normalized() * l
	kit.between(kind, col * (1.0 if kind == "bark" else 1.6), at, to, r)
	if more > 0:
		var side := Vector3(1, 0, 0) if more % 2 else Vector3(0, 0, 1)
		for s: float in [-1.0, 1.0]:
			_fork_up(to, dir.normalized() + side * 0.62 * s + Vector3(0, 0.1, 0), l * 0.6, r * 0.66, more - 1, col, kind)


func _hung_glass(at: Vector3, yaw: float, w: float, h: float, n: int) -> void:
	kit.place(at, yaw, func() -> void:
		var hw := w * 0.5
		var hh := h * 0.5
		for e: Array in [[-hw, -hh, -hw, hh], [hw, -hh, hw, hh], [-hw, hh, hw, hh], [-hw, -hh, hw, -hh]]:
			kit.between("wood", Color(0.86, 0.74, 0.56), Vector3(e[0], e[1], 0), Vector3(e[2], e[3], 0), 0.1)
		for s: float in [-1.0, 1.0]:
			kit.between("plain", Kit.PALE, Vector3(s * hw, hh, 0), Vector3(s * hw * 0.8, hh + 4.0, 0), 0.03)
			kit.between("plain", Kit.PALE, Vector3(s * hw, -hh, 0), Vector3(s * hw, -hh - at.y + hh, 0), 0.02))
	var q := MeshInstance3D.new()
	var s := Sheet.new()
	s.quad(Vector3(-w * 0.5, h * 0.5, 0), Vector3(w * 0.5, h * 0.5, 0), Vector3(w * 0.5, -h * 0.5, 0), Vector3(-w * 0.5, -h * 0.5, 0), Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1))
	q.mesh = s.mesh()
	q.material_override = glass_mats(gid, n)[0]
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	q.position = at
	q.rotation.y = yaw
	node.add_child(q)
	var side := Vector3(cos(yaw), 0, -sin(yaw)) * w * 0.5
	var inn := Vector3(sin(yaw), 0, cos(yaw))
	_beam(at - side - Vector3(0, h * 0.5, 0), at + side - Vector3(0, h * 0.5, 0), at - side + Vector3(0, h * 0.5, 0), at + side + Vector3(0, h * 0.5, 0), inn, n, 4.0, -1.0)


# ------------------------------------------------------------------ things to stop at

class Reading extends Node3D:
	var label := ""
	var title := ""
	var text := ""
	var pic := ""
	var guild := ""
	var candle := false
	func _ready() -> void:
		add_to_group("interactable")
	func interact_label() -> String:
		return label
	func interact(_p: Node) -> void:
		var hud := get_tree().get_first_node_in_group("hud")
		if candle:
			var day := int(get_tree().current_scene.get("day_count")) if get_tree().current_scene.get("day_count") != null else 0
			var fresh: bool = GameState.candles.get(guild, -1) != day
			if fresh:                            # once a day in each temple
				GameState.candles[guild] = day
				GameState.health = GameState.max_health
				Events.stats_changed.emit()
			Events.say(text if fresh else "Your candle is still burning.")
			return
		if hud:
			hud.open_reading(title, text, pic)


## The three windows can be read from the floor, and a candle lit at the altar.
func _readings() -> void:
	var w: Dictionary = words.get(gid, {})
	if w.is_empty():
		return
	var spots := [Vector3(-4.6, 1.0, -8.2), Vector3(-1.2, 1.0, -9.4), Vector3(4.6, 1.0, -8.2)]
	var candle := Vector3(3.6, 1.2, -10.8)
	if t.get("form", "") == "round":
		spots = [Vector3(-5.6, 1.0, MID - 2.2), Vector3(0, 1.0, MID - 5.6), Vector3(5.6, 1.0, MID - 2.2)]
		candle = Vector3(1.9, 1.2, MID + 0.6)
	for i in 3:
		var r := Reading.new()
		r.position = spots[i]
		r.label = "Read the window: " + str(w["windows"][i][0])
		r.title = w["windows"][i][0]
		r.text = w["windows"][i][1]
		r.pic = "res://assets/textures/glass/%s_%d.jpg" % [gid, i + 1]
		node.add_child(r)
	var c := Reading.new()
	c.position = candle
	c.candle = true
	c.guild = gid
	c.label = str(w["candle_label"])
	c.text = str(w["candle"])
	node.add_child(c)


# ------------------------------------------------------------------ halls of government

## Fourteen by eleven, steps and a porch; the desks are inside (interiors.gd).
func _hall(plinth: float) -> void:
	t = {}
	var stone: Color = (st["floor"] as Color).lerp(st["wall"], 0.35)
	var w := 14.0
	var d := 10.0
	var h := 7.4
	var z := -2.6                                # middle of the building
	kit.box("slab", stone, Vector3(17.0, plinth, 15.0), Vector3(0, -plinth * 0.5, -1.4))
	kit.solid(Vector3(17.0, plinth, 15.0), Vector3(0, -plinth * 0.5, -1.4))
	_steps(6.1, 7.0, stone)
	var kind: String = st["wall_kind"]
	kit.box(kind, st["wall"], Vector3(w, h, d), Vector3(0, h * 0.5, z))
	kit.solid(Vector3(w, h, d), Vector3(0, h * 0.5, z))
	kit.body.add_to_group("nav_obstacle")
	kit.body.set_meta("nav_size", Vector3(w, h, d))
	kit.body.set_meta("nav_offset", Vector3(0, h * 0.5, z))
	kit.box("slab", stone * 0.95, Vector3(w + 0.3, 0.8, d + 0.3), Vector3(0, 0.4, z))
	kit.box("wood", st["trim"], Vector3(w + 0.5, 0.45, d + 0.5), Vector3(0, h, z))
	kit.box("wood", st["trim"], Vector3(w + 0.16, 0.24, d + 0.16), Vector3(0, 4.4, z))
	var f := z + d * 0.5
	# door, and the guild's own window over it
	kit.box("wood", st["wood"], Vector3(2.0, 3.2, 0.16), Vector3(0, 1.6, f + 0.05))
	for s: float in [-1.0, 1.0]:
		kit.box("metal", st["metal"], Vector3(0.2, 3.4, 0.3), Vector3(s * 1.1, 1.7, f + 0.08))
		kit.ball("metal", st["metal"], Vector3.ONE * 0.16, Vector3(s * 0.2, 1.5, f + 0.18))
	kit.box("metal", st["metal"], Vector3(2.6, 0.25, 0.4), Vector3(0, 3.45, f + 0.08))
	var g := Sheet.new()
	g.quad(Vector3(-0.85, 7.0, f + 0.04), Vector3(0.85, 7.0, f + 0.04), Vector3(0.85, 3.7, f + 0.04), Vector3(-0.85, 3.7, f + 0.04), Vector2(1, 0), Vector2(0, 0), Vector2(0, 1), Vector2(1, 1))
	_hang(g, glass_mats(gid, 1)[0], false, false)
	for x: float in [-5.2, -2.9, 2.9, 5.2]:      # tall windows both sides, and round the back
		for face in 2:
			var q := Vector3(x, 0, f + 0.03 if face == 0 else z - d * 0.5 - 0.03)
			for y: float in [2.4, 5.8]:
				kit.box("wood", st["trim"], Vector3(1.3, 2.3, 0.1), q + Vector3(0, y, 0))
				kit.box("shiny", Color(0.12, 0.16, 0.24).lerp(st["glow"], 0.12), Vector3(1.05, 2.05, 0.14), q + Vector3(0, y, 0))
				kit.box("wood", st["trim"], Vector3(0.07, 2.1, 0.17), q + Vector3(0, y, 0))
	for s: float in [-1.0, 1.0]:
		kit.box("cloth", st["cloth"], Vector3(1.0, 4.6, 0.05), Vector3(s * 4.05, 4.4, f + 0.5))
		kit.box("cloth", st["accent"], Vector3(0.36, 4.62, 0.06), Vector3(s * 4.05, 4.4, f + 0.5))
		kit.between("metal", st["metal"], Vector3(s * 4.05, 6.8, f), Vector3(s * 4.05, 6.8, f + 0.9), 0.05)
		kit.place(Vector3(s * 5.4, 0, f + 1.5), PI, kit.bench.bind(st, 2.4, true))
	# porch: four posts of the guild's own kind
	for x: float in [-6.4, -2.4, 2.4, 6.4]:
		_post(Vector3(x, 0, f + 2.9), h - 0.2)
		kit.solid(Vector3(0.7, h, 0.7), Vector3(x, h * 0.5, f + 2.9))
	kit.box("slab", stone, Vector3(w + 1.4, 0.7, 3.9), Vector3(0, h + 0.2, f + 1.6))
	kit.box("metal", st["metal"], Vector3(w + 1.5, 0.12, 4.0), Vector3(0, h + 0.55, f + 1.6))
	_hall_roof(w, d, h, z)
	_name_over(str(plot["name"]), Vector3(0, h + 0.2, f + 3.58))
	_real_light((st["glow"] as Color).lerp(Color(1, 0.8, 0.5), 0.5), 1.8, 9.0, Vector3(0, 5.6, f + 1.6))


func _name_over(text: String, at: Vector3) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 96
	l.pixel_size = 0.0055
	l.modulate = (st["trim"] as Color).darkened(0.5) if (st["wall"] as Color).get_luminance() > 0.4 else st["linen"]
	l.outline_size = 0
	l.double_sided = false
	l.position = at
	l.visibility_range_end = 90.0
	node.add_child(l)


func _post(at: Vector3, h: float) -> void:
	var m: Color = st["metal"]
	match gid:
		"azure_concord":
			kit.box("slab", st["wall"], Vector3(0.5, h, 0.5), at + Vector3(0, h * 0.5, 0))
			kit.between("metal", m, at + Vector3(0, h, 0.34), at + Vector3(0, 1.6, 0.34), 0.025)
			kit.put("cone", "metal", m, Vector3(0.26, 0.5, 0.26), at + Vector3(0, 1.4, 0.34), Vector3(PI, 0, 0))
		"thornwild_pact":
			for k in 6:
				var a := k / 6.0
				var b := (k + 1) / 6.0
				kit.between("plain", m * (0.8 + 0.03 * k), at + Vector3(0, a * h, sin(a * PI) * 0.7), at + Vector3(0, b * h, sin(b * PI) * 0.7), 0.34 * (1.0 - b * 0.4))
		"skyforge":
			kit.between("plain", Color(0.2, 0.15, 0.1), at + Vector3(0, h, 0), at + Vector3(0, 1.4, 0), 0.09)
			kit.box("metal", st["trim"], Vector3(0.8, 1.3, 0.8), at + Vector3(0, 0.95, 0))
			kit.box("metal", m, Vector3(0.9, 0.14, 0.9), at + Vector3(0, 1.65, 0))
		"rotbloom_circle":
			kit.rod("plain", Kit.PALE, 0.26, h - 0.9, at + Vector3(0, (h - 0.9) * 0.5, 0), Vector3(0.03, 0, 0))
			kit.turned("cap", "plain", st["cloth"], 2.2, 0.9, at + Vector3(0, h - 1.0, 0.1))
		"gilded_accord":
			kit.put("hex", "shiny", st["trim"], Vector3(0.7, h, 0.7), at + Vector3(0, h * 0.5, 0))
			for y: float in [1.2, 1.5, 1.8]:
				kit.put("ring", "metal", m, Vector3(0.95, 1.0, 0.95), at + Vector3(0, y, 0), Vector3(0.2, 0, 0.1 * y))
		"cinderhorde":
			kit.turned("horn", "shiny", Color(0.14, 0.12, 0.13), 1.9, h, at)
			kit.ball("glow", (st["glow"] as Color) * 1.6, Vector3(0.9, 0.3, 0.9), at + Vector3(0, h - 0.1, 0))
		"stormroot":
			_fork_up(at, Vector3.UP, h * 0.55, 0.24, 2, Color(0.86, 0.74, 0.56))
		"veilmind":
			kit.box("shiny", Color(0.18, 0.2, 0.36), Vector3(0.6, h, 0.18), at + Vector3(0, h * 0.5, 0))
			kit.box("metal", m, Vector3(0.7, h * (0.62 if at.x < -5.0 else 1.0), 0.1), at + Vector3(0, h * 0.5, -0.06))
		"verdant_wardens":
			kit.between("wood", (st["wood"] as Color) * 1.15, at, at + Vector3(0, h, 0), 0.17)
			for y: float in [h - 1.2, h - 1.7]:
				kit.turned("bell", "metal", m, 0.3, 0.34, at + Vector3(0.0, y, 0.34))
		_:
			for y in 4:
				kit.turned("egg", "shiny", [st["linen"], st["trim"], st["cloth"], st["accent"]][y], 0.95, h / 3.6, at + Vector3(0, y * h / 4.2, 0))


func _hall_roof(w: float, d: float, h: float, z: float) -> void:
	var roof: Color = st["trim"]
	match str(st["top"]):
		"flat":
			if gid == "azure_concord":           # clock tower, dead centre
				_needle(Vector3(0, h, z), 3.4, 6.5, 7.0)
				kit.rod("plain", Color(0.98, 0.98, 1.0), 1.15, 0.1, Vector3(0, h + 5.0, z + 1.74), Vector3(PI * 0.5, 0, 0))
				kit.put("ring", "metal", st["metal"], Vector3(2.6, 1.0, 2.6), Vector3(0, h + 5.0, z + 1.78), Vector3(PI * 0.5, 0, 0))
				kit.box("metal", Kit.IRON, Vector3(0.09, 0.9, 0.05), Vector3(0, h + 5.4, z + 1.82))
				kit.box("metal", Kit.IRON, Vector3(0.6, 0.09, 0.05), Vector3(0.28, h + 5.0, z + 1.82))
			elif gid == "gilded_accord":         # stacked comb
				for i in 7:
					var a := TAU * i / 6.0
					var p := Vector3(sin(a) * 2.1, 0, cos(a) * 2.1) if i < 6 else Vector3(0, 1.6, 0)
					kit.put("hex", "shiny", st["trim"], Vector3(2.35, 2.6, 2.35), Vector3(0, h + 1.4, z) + p)
					kit.put("hex", "metal", st["metal"], Vector3(2.5, 0.2, 2.5), Vector3(0, h + 2.7, z) + p)
					kit.put("hex", "glow", (st["glow"] as Color) * 1.2, Vector3(1.6, 0.3, 1.6), Vector3(0, h + 2.75, z) + p)
			elif gid == "skyforge":              # a beam, a cabin and its weight
				for s: float in [-1.0, 1.0]:
					kit.between("plate", st["wall"], Vector3(s * 1.4, h, z), Vector3(0, h + 7.0, z), 0.22)
				kit.box("plate", st["wall"], Vector3(13.0, 0.5, 0.6), Vector3(0, h + 7.0, z))
				for s: float in [-1.0, 1.0]:
					kit.between("plain", Color(0.2, 0.15, 0.1), Vector3(s * 5.8, h + 7.0, z), Vector3(s * 5.8, h + 4.0, z), 0.06)
				kit.box("plate", st["trim"], Vector3(2.6, 2.2, 2.6), Vector3(-5.8, h + 3.0, z))
				kit.box("glow", (st["glow"] as Color) * 1.1, Vector3(1.8, 0.8, 2.64), Vector3(-5.8, h + 3.2, z))
				kit.box("metal", Kit.IRON, Vector3(1.6, 1.6, 1.6), Vector3(5.8, h + 3.2, z))
			else:                                # Veilmind: a lantern box, with one side left out
				kit.box("plaster", (st["wall"] as Color) * 0.85, Vector3(5.0, 3.4, 5.0), Vector3(-1.4, h + 1.9, z))
				kit.box("shiny", Color(0.03, 0.03, 0.06), Vector3(3.6, 2.4, 0.1), Vector3(-1.4, h + 2.0, z + 2.5))
				for i in 4:
					var s := 1.0 - i * 0.18
					kit.box("plaster", st["wall"], Vector3(s, s, s), Vector3(2.2 + i * 1.1, h + 2.0 + i * 0.9, z), Vector3(0.3 * i, 0.4 * i, 0))
				kit.ball("glow", (st["glow"] as Color) * 1.6, Vector3(0.7, 0.9, 0.7), Vector3(-1.4, h + 2.0, z + 2.8))
		"dome":
			if gid == "rotbloom_circle":
				kit.turned("cap", "plaster", st["cloth"], w * 1.35, 5.0, Vector3(0, h, z))
				for i in 40:
					var a := TAU * i / 40.0
					kit.box("plain", (st["linen"] as Color) * 0.8, Vector3(0.05, 0.5, 2.4), Vector3(sin(a) * w * 0.55, h - 0.1, z + cos(a) * w * 0.55), Vector3(0, a, 0))
			elif gid == "quickgene_lab":
				kit.ball("shiny", st["linen"], Vector3(w * 0.8, 9.0, d * 0.95), Vector3(0, h, z))
				kit.put("ring", "shiny", st["trim"], Vector3(3.4, 2.0, 3.4), Vector3(0, h + 2.4, z + d * 0.42), Vector3(PI * 0.5 - 0.35, 0, 0))
				kit.put("rod", "glow", Color(0.8, 1.2, 1.1), Vector3(2.9, 0.1, 2.9), Vector3(0, h + 2.4, z + d * 0.42), Vector3(PI * 0.5 - 0.35, 0, 0))
			else:                                # Thornwild: ribs closing over a hide roof
				kit.ball("bark", st["wall"], Vector3(w * 1.02, 6.4, d * 1.02), Vector3(0, h, z))
				for i in 6:
					var x := -w * 0.42 + i * w * 0.168
					for s: float in [-1.0, 1.0]:
						var was := Vector3(x, h - 0.4, z + s * d * 0.54)
						for k in 6:
							var a := (k + 1) / 6.0
							var to := Vector3(x, h - 0.4 + 5.2 * sin(a * PI * 0.5), z + s * (d * 0.54 * cos(a * PI * 0.46)))
							kit.between("plain", st["metal"], was, to, 0.24 * (1.0 - a * 0.6))
							was = to
		_:
			var s := Sheet.new()                 # tent: four slopes to a short ridge, flared at the eaves
			var ring: Array = [[w * 0.62, d * 0.68, h + 0.1], [w * 0.4, d * 0.4, h + 1.8], [w * 0.2, d * 0.14, h + 4.0], [w * 0.1, 0.05, h + 6.2]]
			for i in 3:
				var a: Array = ring[i]
				var b: Array = ring[i + 1]
				var ca := [Vector3(-a[0], a[2], z - a[1]), Vector3(a[0], a[2], z - a[1]), Vector3(a[0], a[2], z + a[1]), Vector3(-a[0], a[2], z + a[1])]
				var cb := [Vector3(-b[0], b[2], z - b[1]), Vector3(b[0], b[2], z - b[1]), Vector3(b[0], b[2], z + b[1]), Vector3(-b[0], b[2], z + b[1])]
				for k in 4:
					s.quad(ca[k], ca[(k + 1) % 4], cb[(k + 1) % 4], cb[k])
			_hang(s, _skin_mat("cloth", (st["cloth"] as Color).lerp(st["linen"], 0.25)), false)
			for q: float in [-1.0, 1.0]:
				var tip := Vector3(q * w * 0.1, h + 6.2, z)
				kit.between("wood", st["wood"], tip - Vector3(0, 1.0, 0), tip + Vector3(0, 1.8, 0), 0.09)
				kit.box("cloth", st["accent"], Vector3(1.2, 0.5, 0.04), tip + Vector3(0.6, 1.5, 0))
				for k in 7:
					kit.turned("bell" if gid == "verdant_wardens" else "horn", "metal", st["metal"], 0.26, 0.3, Vector3(-w * 0.6 + k * w * 0.2, h - 0.3, z + q * d * 0.68))
	kit.box("slab", roof, Vector3(w + 0.1, 0.2, d + 0.1), Vector3(0, h + 0.2, z))


# ------------------------------------------------------------------ squares

## Benches round a monument, flower beds, lamps and a notice board, each set on
## the ground where it stands.
func _square() -> void:
	t = {}
	var put := func(x: float, z: float, yaw: float, f: Callable) -> void:
		var q := Vector3(x, 0, z).rotated(Vector3.UP, node.rotation.y)
		var y: float = GameData.height(plot["x"] + q.x, plot["z"] + q.z) - GameData.height(plot["x"], plot["z"])
		kit.place(Vector3(x, y, z), yaw, f)
	put.call(0.0, 0.0, 0.0, _monument)
	for i in 6:
		var a := TAU * (i + 0.5) / 6.0
		put.call(sin(a) * 5.2, cos(a) * 5.2, a, _pew.bind(2.6))
	for i in 4:
		var a := TAU * (i + 0.5) / 4.0
		put.call(sin(a) * 9.0, cos(a) * 9.0, a, _bed)
		put.call(sin(a + 0.38) * 7.6, cos(a + 0.38) * 7.6, 0.0, _lamp.bind(Vector3.ZERO, 2.9, i % 2 == 0))
	for i in 26:                                 # a ring of paving, stone by stone, over whatever slope there is
		var a := TAU * i / 26.0
		for r: float in [2.7, 3.5]:
			put.call(sin(a + r) * r, cos(a + r) * r, a + r, func() -> void: kit.box("slab", (st["floor"] as Color) * kit.rng.randf_range(0.95, 1.25), Vector3(0.78, 0.5, 0.7), Vector3(0, -0.2, 0)))
	put.call(0.0, 6.9, PI, _notice)


func _bed() -> void:
	kit.box("slab", st["floor"], Vector3(3.0, 0.9, 1.4), Vector3(0, 0.0, 0))
	kit.box("plain", Color(0.24, 0.17, 0.12), Vector3(2.7, 0.06, 1.1), Vector3(0, 0.46, 0))
	kit.solid(Vector3(3.0, 0.9, 1.4), Vector3.ZERO)
	for i in 34:
		var p := Vector3(kit.rng.randf_range(-1.25, 1.25), 0.46, kit.rng.randf_range(-0.48, 0.48))
		var h: float = kit.rng.randf_range(0.18, 0.5)
		kit.ball("plain", Color(0.28, 0.45, 0.2), Vector3(0.26, 0.2, 0.26), p + Vector3(0, 0.06, 0))
		kit.rod("plain", Color(0.3, 0.5, 0.22), 0.012, h, p + Vector3(0, h * 0.5, 0))
		kit.ball("plain", [st["accent"], st["cloth"], st["glow"], st["linen"]][i % 4], Vector3(0.17, 0.11, 0.17), p + Vector3(0, h, 0))


func _notice() -> void:
	for x: float in [-0.9, 0.9]:
		kit.box("wood", st["wood"], Vector3(0.14, 2.3, 0.14), Vector3(x, 1.0, 0))
	kit.box("wood", (st["wood"] as Color) * 1.2, Vector3(2.0, 1.2, 0.08), Vector3(0, 1.45, 0))
	kit.box("wood", st["trim"], Vector3(2.4, 0.12, 0.5), Vector3(0, 2.2, 0), Vector3(0.15, 0, 0))
	for i in 7:
		kit.box("plain", Kit.PALE * kit.rng.randf_range(0.85, 1.0), Vector3(0.34, 0.42, 0.012), Vector3(-0.72 + (i % 4) * 0.48, 1.68 - 0.5 * int(i / 4.0), 0.05), Vector3(0, 0, kit.rng.randf_range(-0.1, 0.1)))
	kit.solid(Vector3(2.0, 2.2, 0.2), Vector3(0, 1.1, 0))
	var w: Dictionary = GameData._load("temples.json").get("temples", {}).get(gid, {})
	if w.has("notice"):
		var r := Reading.new()
		r.position = kit.base * Vector3(0, 1.4, 0.4)
		r.label = "Read the notices"
		r.title = str(plot["name"])
		r.text = str(w["notice"])
		node.add_child(r)


func _monument() -> void:
	kit.put("rod", "slab", st["floor"], Vector3(3.8, 1.4, 3.8), Vector3(0, -0.2, 0))
	kit.put("rod", "slab", (st["floor"] as Color) * 1.2, Vector3(2.6, 0.6, 2.6), Vector3(0, 0.8, 0))
	kit.solid(Vector3(3.2, 2.2, 3.2), Vector3(0, 0.2, 0))
	var y := 1.1
	var m: Color = st["metal"]
	match gid:
		"azure_concord":                         # a level balance, both pans empty
			kit.rod("metal", m, 0.12, 4.0, Vector3(0, y + 2.0, 0))
			kit.between("metal", m, Vector3(-1.7, y + 3.8, 0), Vector3(1.7, y + 3.8, 0), 0.08)
			for s: float in [-1.0, 1.0]:
				kit.between("metal", m, Vector3(s * 1.7, y + 3.8, 0), Vector3(s * 1.7, y + 2.0, 0), 0.03)
				kit.turned("bowl", "metal", m, 1.2, 0.35, Vector3(s * 1.7, y + 1.7, 0))
		"thornwild_pact":                        # antlers round a seed
			_fork_up(Vector3(0, y, 0), Vector3.UP, 1.3, 0.22, 3, Color(0.95, 0.88, 0.72), "plain")
			kit.ball("glow", Color(2.0, 1.1, 0.35), Vector3(0.5, 0.7, 0.5), Vector3(0, y + 1.7, 0))
		"skyforge":
			kit.box("metal", Kit.IRON * 1.4, Vector3(2.0, 0.6, 0.8), Vector3(0, y + 1.6, 0))
			kit.box("metal", Kit.IRON * 1.4, Vector3(0.8, 1.0, 0.6), Vector3(0, y + 0.9, 0))
			kit.box("metal", Kit.IRON * 1.4, Vector3(1.4, 0.4, 0.9), Vector3(0, y + 0.2, 0))
			kit.put("cone", "metal", Kit.IRON * 1.4, Vector3(0.6, 1.0, 0.7), Vector3(1.45, y + 1.65, 0), Vector3(0, 0, -PI * 0.5))
		"rotbloom_circle":
			for i in 7:
				var a := i * 0.9
				var h := 0.9 + 0.4 * (i % 4)
				kit.rod("plain", Kit.PALE, 0.09, h, Vector3(sin(a) * 0.6, y + h * 0.5, cos(a) * 0.6))
				kit.turned("cap", "glow" if i % 3 == 0 else "plain", (st["glow"] as Color) * (1.1 if i % 3 == 0 else 0.8), 0.9 - 0.05 * i, 0.4, Vector3(sin(a) * 0.6, y + h - 0.05, cos(a) * 0.6))
		"gilded_accord":
			for i in 5:
				var a := TAU * i / 5.0
				kit.put("ring", "metal", m, Vector3(1.7, 2.0, 1.7), Vector3(sin(a) * 0.5, y + 1.5 + cos(a) * 0.5, 0), Vector3(PI * 0.5 + 0.35 * sin(a), 0.5 * cos(a), 0))
		"cinderhorde":
			kit.turned("horn", "shiny", Color(0.12, 0.1, 0.12), 2.2, 3.4, Vector3(0, y, 0))
			kit.ball("glow", (st["glow"] as Color) * 2.0, Vector3(1.4, 0.5, 1.4), Vector3(0, y + 3.3, 0))
			_real_light(st["glow"], 2.0, 9.0, Vector3(0, y + 4.0, 0))
		"stormroot":
			_fork_up(Vector3(0, y, 0), Vector3.UP, 2.0, 0.2, 3, m, "metal")
		"veilmind":                              # a ring for looking through; nobody agrees at what
			kit.put("ring", "metal", m, Vector3(3.4, 3.0, 3.4), Vector3(0, y + 1.7, 0), Vector3(PI * 0.5, 0, 0))
			kit.box("slab", st["floor"], Vector3(1.0, 1.2, 0.8), Vector3(1.2, y + 2.8, 0), Vector3(0, 0, 0.6))
			kit.ball("glow", (st["glow"] as Color) * 1.6, Vector3.ONE * 0.4, Vector3(0, y + 1.7, 0))
		"verdant_wardens":
			for k in 10:
				var a := PI * k / 10.0
				var b := PI * (k + 1) / 10.0
				kit.between("wood", (st["wood"] as Color) * 1.15, Vector3(cos(a) * 1.6, y + sin(a) * 2.8, 0), Vector3(cos(b) * 1.6, y + sin(b) * 2.8, 0), 0.12)
			kit.turned("bell", "metal", m, 1.2, 1.3, Vector3(0, y + 1.3, 0))
		_:
			kit.turned("egg", "clear", Color(0.75, 1.0, 0.9, 0.4), 2.0, 2.8, Vector3(0, y, 0))
			kit.turned("egg", "glow", Color(1.7, 0.9, 1.25), 1.0, 1.4, Vector3(0, y + 0.4, 0))
