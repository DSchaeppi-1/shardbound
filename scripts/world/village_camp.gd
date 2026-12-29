extends "res://scripts/world/village.gd"
## The three camp towns, put together from the furniture kit (furniture.gd):
##
## "mouth" (Cinderhorde): round felt tents in striped rings, drawn in and then
## opened again at the top like the mouth of a bell; Tower One is one great horn.
## "fork" (Stormroot): one pale trunk that splits in two, then in two again, with
## a deck and a white sail up in it. There are no walls: hanging rope and canvas.
## "bow" (Verdant Wardens): undyed wool over bent bows, low as a sleeping animal,
## with a bell on every line; two shops are inside living trees.
##
## What a place is for (data/rooms.json) shows in front of it.

const Kit := preload("res://scripts/world/furniture.gd")
const Style := preload("res://scripts/world/guild_style.gd")
const STEP := 1.5                # the front keeps this much of the lot for the doorstep

var kit: RefCounted = null       # the buildings themselves
var fine: RefCounted = null      # small things, drawn from near by only
var st: Dictionary = {}
static var _kinds: Dictionary = {}


func _begin(at: Transform3D, guild: String) -> void:
	if kit == null:
		kit = Kit.new()
		fine = Kit.new()
	kit.base = at
	fine.base = at
	st = Style.of(guild)


func flush(root: Node3D, _cfg: Dictionary) -> void:
	if kit == null:
		return
	var camp := Node3D.new()
	camp.name = "Camp"
	root.add_child(camp)
	kit.flush(camp)
	fine.flush(camp, 95.0)
	kit = null
	fine = null


static func kind_of(guild: String, id: String) -> String:
	if _kinds.is_empty():
		_kinds = GameData._load("rooms.json").get("towns", {})
	return str(_kinds.get(guild, {}).get(id, {}).get("kind", "home"))


func _grow(body: Node3D, cfg: Dictionary, p: Dictionary, size: Vector2, lift: float, rng: RandomNumberGenerator) -> float:
	_begin(body.transform, p["guild"])
	fine.rng.seed = rng.seed
	var y := _street_y(body, size, lift)
	var kind := kind_of(p["guild"], p["id"])
	var trade: Dictionary = cfg.get("trades", {}).get(str(p["id"]), {})
	body.set_meta("arch", cfg["style"])
	var top := 0.0
	match str(cfg["style"]):
		"mouth": top = _horn_tower(size, lift, y) if trade.has("tower") else _tent(p, trade, kind, size, lift, y, rng)
		"fork": top = _tree_house(trade, kind, size, lift, y, rng)
		_: top = _in_a_tree(trade, size, lift, y, rng) if trade.has("tree") else _bow_tent(trade, kind, size, lift, y, rng)
	if cfg["style"] == "fork":
		_bridges(body, p)
	var tall := lift + (3.6 if cfg["style"] == "fork" else top - lift)
	if cfg["style"] == "fork":              # you can walk about under the deck
		var r := minf(size.x, size.y) * 0.17
		_drum_hull(body, Vector3(r * 2.6, tall, r * 2.6), size.y * 0.5 - STEP - r - 0.1)
	else:
		_drum_hull(body, Vector3(size.x - 0.9, tall, size.y - STEP), -STEP * 0.5 + 0.3)
	_doorstep(body, kind, size, y)
	return top


## Round-cornered collision, a little inside the lot.
func _drum_hull(body: Node3D, size: Vector3, z: float) -> void:
	var pts := PackedVector3Array()
	for i in 12:
		var a := TAU * i / 12.0
		var q := Vector2(cos(a), sin(a))
		q = Vector2(signf(q.x) * pow(absf(q.x), 0.6), signf(q.y) * pow(absf(q.y), 0.6)) * 0.5
		pts.append(Vector3(q.x * size.x, 0, q.y * size.z + z))
		pts.append(Vector3(q.x * size.x * 0.8, size.y, q.y * size.z * 0.8 + z))
	var cs := CollisionShape3D.new()
	var hull := ConvexPolygonShape3D.new()
	hull.points = pts
	cs.shape = hull
	body.add_child(cs)


func _ground_at(body: Node3D, x: float, z: float) -> float:
	var c: Vector3 = _origin + body.transform * Vector3(x, 0, z)
	return GameData.height(c.x, c.z) - _origin.y - body.position.y


## What the place is for, set out either side of the door.
func _doorstep(body: Node3D, kind: String, size: Vector2, y: float) -> void:
	var z := size.y * 0.5 - 0.7
	var x := size.x * 0.5 - 1.1
	var k := fine
	var yr := minf(_ground_at(body, x - 0.2, z), _ground_at(body, x - 1.1, z))       # the ground may fall away to one side
	var yl := minf(_ground_at(body, -x + 0.2, z), _ground_at(body, -x + 1.1, z))
	var m: Color = st["metal"]
	k.box("slab", (st["floor"] as Color) * 1.1, Vector3(2.0, 0.3, 1.5), Vector3(0, y - 0.1, z))
	match kind:
		"smith":
			k.box("wood", Kit.WOOD * 0.8, Vector3(0.6, 0.6, 0.6), Vector3(x, yr + 0.3, z))
			k.box("metal", Kit.IRON * 1.5, Vector3(1.0, 0.28, 0.4), Vector3(x, yr + 0.78, z))
			k.put("cone", "metal", Kit.IRON * 1.5, Vector3(0.28, 0.5, 0.3), Vector3(x - 0.72, yr + 0.8, z), Vector3(0, 0, PI * 0.5))
			for i in 4:
				k.box("glow", Color(2.4, 0.8, 0.2), Vector3(0.09, 0.05, 0.7), Vector3(-x + i * 0.2, yl + 0.55, z))
			k.box("metal", Kit.IRON, Vector3(1.1, 0.5, 0.8), Vector3(-x + 0.3, yl + 0.25, z))
		"cook":
			k.box("wood", Kit.WOOD, Vector3(1.8, 0.08, 0.7), Vector3(x - 0.4, yr + 0.8, z))
			for s: float in [-0.7, 0.7]:
				k.box("wood", Kit.WOOD, Vector3(0.1, 0.8, 0.6), Vector3(x - 0.4 + s, yr + 0.4, z))
			k.loaf(Vector3(x - 0.9, yr + 0.84, z))
			k.loaf(Vector3(x - 0.5, yr + 0.84, z + 0.1), 0.9, 0.5)
			k.fruit(Vector3(x, yr + 0.84, z), m)
			k.place(Vector3(-x + 0.2, yl, z), 0.0, k.barrel)
			k.turned("pot", "metal", Kit.IRON, 0.7, 0.5, Vector3(-x + 1.1, yl, z + 0.1))
		"inn":
			for i in 3:
				k.place(Vector3(x - (i % 2) * 0.85, yr + 0.88 * int(i / 2.0), z - 0.05), 0.0, k.barrel)
			k.place(Vector3(-x + 0.4, yl, z + 0.1), PI, k.bench.bind(st, 1.8, true))
			k.mug(Vector3(-x + 0.7, yl + 0.46, z))
		"tailor":
			for i in 5:
				k.rod("cloth", [st["cloth"], st["accent"], st["linen"], (st["cloth"] as Color) * 1.3, st["trim"]][i], 0.13, 1.4, Vector3(x - 0.3, yr + 0.16 + 0.24 * int(i / 2.0), z - 0.2 + 0.3 * (i % 2)), Vector3(0, 0, PI * 0.5))
			k.turned("dress", "cloth", st["accent"], 0.8, 1.6, Vector3(-x + 0.2, yl, z))
		"armor":
			for s: float in [-x, x]:
				k.rod("wood", Kit.WOOD, 0.05, 1.3, Vector3(s, (yl if s < 0.0 else yr) + 0.65, z))
				k.ball("metal", m * 0.9, Vector3(0.66, 0.8, 0.4), Vector3(s, (yl if s < 0.0 else yr) + 1.25, z))
				k.ball("metal", m * 0.9, Vector3(0.34, 0.36, 0.34), Vector3(s, (yl if s < 0.0 else yr) + 1.85, z))
				k.box("cloth", st["accent"], Vector3(0.2, 0.7, 0.42), Vector3(s, (yl if s < 0.0 else yr) + 1.2, z))
		"cards":
			k.box("wood", Kit.WOOD, Vector3(1.5, 0.9, 0.5), Vector3(x - 0.2, yr + 0.45, z))
			for i in 8:
				k.box("plain", [Kit.PALE, st["accent"], st["cloth"], st["glow"]][i % 4], Vector3(0.22, 0.02, 0.32), Vector3(x - 0.8 + i * 0.17, yr + 0.92 + 0.012 * i, z), Vector3(0, 0.3 * sin(i * 2.0), 0))
			k.place(Vector3(-x + 0.2, yl, z), PI, k.stool.bind(st))
		"magic":
			for i in 5:
				var h := 0.5 + 0.3 * (i % 3)
				k.put("cone", "glow", (st["glow"] as Color) * (0.8 + 0.2 * (i % 2)), Vector3(0.26, h, 0.26), Vector3(x - 0.7 + i * 0.32, yr + h * 0.5, z + 0.12 * sin(i * 3.0)))
			k.turned("pot", "metal", m, 0.9, 0.7, Vector3(-x + 0.3, yl, z))
			k.ball("glow", (st["glow"] as Color) * 1.4, Vector3(0.6, 0.2, 0.6), Vector3(-x + 0.3, yl + 0.62, z))
		"stable":
			k.place(Vector3(x - 0.3, yr, z), 0.0, k.sacks)
			k.box("straw", Color(0.95, 0.82, 0.45), Vector3(1.4, 0.7, 0.9), Vector3(-x + 0.4, yl + 0.35, z))
			k.box("straw", Color(0.95, 0.82, 0.45), Vector3(0.9, 0.5, 0.7), Vector3(-x + 0.3, yl + 0.95, z), Vector3(0, 0.3, 0))
		"laundry":
			k.wash_line(Vector3(-size.x * 0.46, yl + 2.1, z + 0.4), Vector3(-1.4, yl + 2.1, z + 0.4))
			k.turned("barrel", "wood", Kit.WOOD, 1.0, 0.5, Vector3(x - 0.2, yr, z))
		"infirmary":
			k.place(Vector3(x - 0.3, yr, z + 0.1), PI, k.bench.bind(st, 1.8))
			for i in 3:
				k.box("cloth", Kit.PALE, Vector3(0.5, 0.12, 0.36), Vector3(x - 0.4, yr + 0.52 + 0.13 * i, z + 0.1))
			k.place(Vector3(-x + 0.3, yl, z), 0.0, k.plant.bind(Color(0.45, 0.6, 0.3)))
		"school":
			for i in 3:
				k.box("wood", Kit.WOOD * 1.2, Vector3(0.6, 0.25, 0.3), Vector3(x - i * 0.75, yr + 0.13, z + 0.1 * i))
			k.box("wood", st["trim"], Vector3(1.1, 0.8, 0.06), Vector3(-x + 0.4, yl + 1.1, z - 0.2), Vector3(-0.2, 0, 0))
			k.box("plain", Color(0.12, 0.15, 0.14), Vector3(0.98, 0.68, 0.07), Vector3(-x + 0.4, yl + 1.1, z - 0.195), Vector3(-0.2, 0, 0))
			k.ball("plain", st["accent"], Vector3.ONE * 0.3, Vector3(-x + 1.2, yl + 0.15, z + 0.2))
		"council", "lookout", "archive":
			for s: float in [-1.0, 1.0]:
				k.rod("wood", st["wood"], 0.06, 3.6, Vector3(s * x, (yl if s < 0.0 else yr) + 1.8, z))
				k.box("cloth", st["cloth"], Vector3(0.7, 1.9, 0.04), Vector3(s * x, (yl if s < 0.0 else yr) + 2.5, z + 0.08))
				k.box("cloth", st["accent"], Vector3(0.24, 1.92, 0.05), Vector3(s * x, (yl if s < 0.0 else yr) + 2.5, z + 0.08))
			k.place(Vector3(x - 1.3, yr, z), PI, k.bench.bind(st, 1.4, true))
		_:                               # a home: whatever they were doing this morning
			var pick: int = int(abs(k.rng.seed) % 4)
			if pick == 0:
				k.place(Vector3(x, yr, z), 0.3, k.crate)
				k.place(Vector3(-x + 0.2, yl, z), PI, k.stool.bind(st))
			elif pick == 1:
				k.place(Vector3(x - 0.2, yr, z), PI, k.bench.bind(st, 1.5))
				k.place(Vector3(-x + 0.2, yl, z), 0.0, k.plant)
			elif pick == 2:
				k.place(Vector3(x - 0.2, yr, z), 0.0, k.sacks.bind(2))
				k.place(Vector3(-x + 0.3, yl, z), 0.0, k.broom)
			else:
				k.wash_line(Vector3(1.3, yr + 2.0, z + 0.4), Vector3(size.x * 0.46, yr + 2.0, z + 0.4))
				k.place(Vector3(-x + 0.2, yl, z), 0.0, k.barrel)


# ------------------------------------------------------------------ mouth (Cinderhorde)

const FELT := [Color(0.55, 0.2, 0.13), Color(0.36, 0.33, 0.32), Color(0.78, 0.7, 0.6), Color(0.66, 0.34, 0.14), Color(0.24, 0.19, 0.19)]

func _tent(p: Dictionary, trade: Dictionary, kind: String, size: Vector2, lift: float, y: float, rng: RandomNumberGenerator) -> float:
	var w := size.x - 1.0
	var d := size.y - STEP - 0.2
	var c := Vector3(0, 0, -STEP * 0.5 + 0.2)
	var wall := lift + 2.5
	var h := minf(w, d) * 0.42
	var tone := int(p["no"]) if p.has("no") else rng.randi() % 5
	# stepped rings of slag stone at the foot, whatever the ground does
	kit.put("round", "stone", Color(0.3, 0.26, 0.26), Vector3(w + 0.5, lift + 0.5, d + 0.4), c + Vector3(0, (lift + 0.5) * 0.5 - 0.1, 0))
	kit.put("round", "slab", Color(0.26, 0.22, 0.22), Vector3(w + 0.9, lift * 0.5 + 0.35, d + 0.5), c + Vector3(0, lift * 0.25 + 0.1, 0))
	# felt in rings, drawn in to a neck, then the mouth opens
	var rows: Array = [[1.0, lift + 0.3], [1.02, lift + 1.1], [1.0, lift + 1.9], [0.93, wall], [0.72, wall + h * 0.42], [0.46, wall + h * 0.8], [0.24, wall + h * 1.12], [0.2, wall + h * 1.25], [0.27, wall + h * 1.42], [0.42, wall + h * 1.56]]
	for i in rows.size() - 1:
		var a: Array = rows[i]
		var b: Array = rows[i + 1]
		var col: Color = FELT[(i * (2 if tone % 2 else 1) + tone) % 5] if i < 7 else Color(0.2, 0.15, 0.15)
		_band(col, w, d, a[0], b[0], a[1], b[1], c, "cloth" if i < 7 else "metal")
	var top: float = rows[-1][1]
	kit.put("round", "glow", (st["glow"] as Color) * 1.3, Vector3(w * 0.3, 0.1, d * 0.3), c + Vector3(0, top - h * 0.08, 0))
	for i in 9:                              # horn poles, tips turned out over the mouth
		var a := TAU * (i + 0.5) / 9.0
		var q := Vector3(cos(a) * w, 0, sin(a) * d)
		var was := c + q * 0.52 + Vector3(0, lift + 0.2, 0)
		for r: Array in [[0.505, wall], [0.37, wall + h * 0.44], [0.24, wall + h * 0.82], [0.13, wall + h * 1.2], [0.24, top + 0.25], [0.32, top + 0.35]]:
			var to: Vector3 = c + q * r[0] + Vector3(0, r[1], 0)
			kit.between("shiny", Color(0.13, 0.11, 0.12), was, to, 0.09)
			was = to
	for i in 26:                             # pegs of slag along the eaves
		var a := TAU * i / 26.0
		fine.put("cone", "metal", Color(0.42, 0.3, 0.26), Vector3(0.12, 0.34, 0.12), c + Vector3(cos(a) * w * 0.475, wall - 0.12, sin(a) * d * 0.475), Vector3(PI, 0, 0))
	# a door like a throat: rings, each inside the next, with a felt flap
	var z := size.y * 0.5 - STEP + 0.28
	for i in 3:
		kit.put("round", "metal" if i % 2 else "plain", [Color(0.2, 0.16, 0.16), st["trim"], Color(0.13, 0.1, 0.1)][i], Vector3(2.5 - i * 0.4, 0.9 - i * 0.2 + i * 0.36, 3.4 - i * 0.5), Vector3(0, y + 1.0, z - 0.3), Vector3(PI * 0.5, 0, 0))
	kit.box("cloth", FELT[(tone + 3) % 5], Vector3(0.72, 2.2, 0.06), Vector3(-0.42, y + 1.15, z + 0.36), Vector3(0, 0.25, 0.05))
	kit.ball("glow", (st["glow"] as Color) * 1.5, Vector3(0.24, 0.34, 0.24), Vector3(1.5, y + 2.4, z + 0.35))
	if kind in ["smith", "cook", "armor"] or trade.has("stack"):
		for s: float in [-1.0, 1.0] if kind == "smith" else [1.0]:
			kit.turned("horn", "metal", Color(0.24, 0.19, 0.18), 1.7, 3.4 + h, c + Vector3(s * w * 0.3, wall + 0.4, -d * 0.2))
			kit.ball("glow", Color(2.6, 0.85, 0.2), Vector3(1.0, 0.3, 1.0), c + Vector3(s * w * 0.3, wall + 3.75 + h, -d * 0.2))
	if trade.has("bells"):
		for i in 7:
			var a := PI * (0.12 + 0.76 * i / 6.0)
			fine.turned("bell", "metal", [st["metal"], Color(0.75, 0.45, 0.25)][i % 2], 0.6 + 0.12 * (i % 3), 0.7, c + Vector3(cos(a) * w * 0.53, wall - 1.0, sin(a) * d * 0.53))
	if trade.has("drum"):
		for s: float in [-1.0, 1.0]:
			kit.turned("barrel", "metal", st["trim"], 1.5, 1.3, Vector3(s * (size.x * 0.5 - 1.2), y, size.y * 0.5 - 1.5))
			kit.put("round", "cloth", Color(0.9, 0.82, 0.68), Vector3(1.3, 0.08, 1.3), Vector3(s * (size.x * 0.5 - 1.2), y + 1.32, size.y * 0.5 - 1.5))
	if trade.has("harp"):
		_harp(c + Vector3(0, top + 0.2, 0))
	return top + 0.4


## Cloth from one ring to a higher one, as twelve flat panels.
func _band(col: Color, w: float, d: float, r0: float, r1: float, y0: float, y1: float, c: Vector3, kind: String) -> void:
	for i in 14:
		var a := TAU * (i + 0.5) / 14.0
		var o := Vector3(cos(a) * w * 0.5, 0, sin(a) * d * 0.5)
		var lo := c + o * r0 + Vector3(0, y0, 0)
		var hi := c + o * r1 + Vector3(0, y1, 0)
		var side := Vector3(-sin(a) * w * 0.5, 0, cos(a) * d * 0.5)
		var wide := side.length() * TAU / 14.0 * maxf(r0, r1) * 1.03
		var up := hi - lo
		var x := side.normalized()
		x = (x - up.normalized() * x.dot(up.normalized())).normalized()
		_panel(kind, col * (0.94 + 0.1 * (i % 2)), Transform3D(Basis(x * wide, up * 1.02, x.cross(up).normalized() * 0.1), (lo + hi) * 0.5))


func _panel(kind: String, col: Color, at: Transform3D) -> void:
	var k := "box|" + kind
	if not kit._parts.has(k):
		kit._parts[k] = []
	kit._parts[k].append([kit.base * at, col])


func _harp(at: Vector3) -> void:
	for i in 9:
		var x := (i - 4) * 0.2
		kit.between("shiny", Color(0.16, 0.13, 0.2), at + Vector3(x, 0, 0), at + Vector3(x * 1.3, 1.6 + 0.8 * sin(i * 0.4), 0), 0.035)
	kit.between("shiny", Color(0.1, 0.08, 0.1), at + Vector3(-1.05, 1.5, 0), at + Vector3(1.05, 1.9, 0), 0.06)


## Tower One: a horn as tall as a mast, stepped in rings, listening to the vents.
func _horn_tower(size: Vector2, lift: float, y: float) -> float:
	var c := Vector3(0, 0, -STEP * 0.5)
	var rings := 11
	for i in rings:
		var r := lerpf(6.0, 2.3, pow(i / float(rings - 1), 0.6))
		var h := (lift + 2.6) if i == 0 else 1.35
		var at := (lift + 2.6) * 0.5 if i == 0 else lift + 2.6 + (i - 0.5) * 1.35
		kit.put("round", "stone" if i % 2 == 0 else "metal", Color(0.27, 0.23, 0.23) if i % 2 == 0 else st["trim"], Vector3(r, h, r), c + Vector3(0, at, 0))
		if i % 3 == 2:
			for q in 4:
				var a := q * PI * 0.5 + 0.4
				kit.box("glow", (st["glow"] as Color) * 1.2, Vector3(0.3, 0.8, 0.1), c + Vector3(sin(a), 0, cos(a)) * (r * 0.5) + Vector3(0, at, 0), Vector3(0, a, 0))
	var top := lift + 2.6 + 10 * 1.35
	kit.turned("horn", "metal", Color(0.2, 0.16, 0.16), 6.4, 4.6, c + Vector3(0, top - 0.6, 0))
	kit.ball("glow", (st["glow"] as Color) * 1.5, Vector3(3.4, 0.5, 3.4), c + Vector3(0, top + 3.2, 0))
	for i in 4:
		var a := i * PI * 0.5 + 0.8
		kit.turned("horn", "metal", Color(0.3, 0.22, 0.2), 1.6, 2.4, c + Vector3(sin(a) * 1.1, top - 1.2, cos(a) * 1.1), Vector3(cos(a), 0, -sin(a)) * 1.25)
	_dark_door(Vector3(0, y, size.y * 0.5 - STEP - 0.05), 1.5)
	return top + 4.0


func _dark_door(at: Vector3, w: float) -> void:
	kit.box("wood", st["wood"], Vector3(w, 2.7, 0.5), at + Vector3(0, 1.3, 0))
	kit.box("metal", st["metal"], Vector3(w + 0.4, 0.2, 0.6), at + Vector3(0, 2.7, 0))
	for s: float in [-1.0, 1.0]:
		kit.box("metal", st["metal"], Vector3(0.18, 2.7, 0.6), at + Vector3(s * (w * 0.5 + 0.1), 1.3, 0))
	kit.ball("glow", (st["glow"] as Color) * 1.5, Vector3(0.26, 0.36, 0.26), at + Vector3(w * 0.5 + 0.35, 2.3, 0.4))


# ------------------------------------------------------------------ fork (Stormroot)

const PALEWOOD := Color(0.86, 0.75, 0.58)

func _tree_house(trade: Dictionary, kind: String, size: Vector2, lift: float, y: float, rng: RandomNumberGenerator) -> float:
	var w := size.x - 1.2
	var d := size.y - STEP - 0.2
	var c := Vector3(0, 0, -STEP * 0.5 + 0.1)
	var deck := lift + 3.3
	var r := minf(size.x, size.y) * 0.17
	# the hollow foot of the tree is the way in; the rest of the ground floor is open air under a deck
	var trunk := Vector3(0, 0, size.y * 0.5 - STEP - r - 0.1)
	kit.turned("bell", "bark", PALEWOOD * 1.2, r * 3.3, deck * 1.5, trunk)
	kit.put("round", "bark", PALEWOOD * 1.2, Vector3(r * 1.75, deck + 0.6, r * 1.75), trunk + Vector3(0, (deck + 0.6) * 0.5, 0))
	for i in 7:                              # roots
		var a := TAU * i / 7.0 + 0.4
		if absf(angle_difference(a, PI * 0.5)) > 0.7:
			kit.between("bark", PALEWOOD * 0.95, trunk + Vector3(cos(a) * r, lift + 0.6, sin(a) * r), trunk + Vector3(cos(a) * r * 2.0, lift - 0.8, sin(a) * r * 2.0), 0.24)
	var z1 := trunk.z + r * 1.3
	kit.put("round", "plain", Color(0.13, 0.09, 0.07), Vector3(1.45, 0.6, 4.6), Vector3(0, y, z1 - 0.1), Vector3(PI * 0.5, 0, 0))
	for k in 10:
		var a := PI * k / 10.0
		var b := PI * (k + 1) / 10.0
		kit.between("bark", PALEWOOD * 1.1, Vector3(cos(a) * 0.82, y + sin(a) * 2.42, z1 + 0.22), Vector3(cos(b) * 0.82, y + sin(b) * 2.42, z1 + 0.22), 0.12)
	for i in 9:                              # a curtain of knotted white rope, never a door
		var x := (i - 4) * 0.17
		if absf(x) > 0.1:
			var l := 2.3 * sqrt(maxf(0.05, 1.0 - pow(x / 0.82, 2.0)))
			fine.rod("plain", Kit.PALE, 0.035, l * 0.85, Vector3(x, y + l * 0.57, z1 + 0.24))
			fine.ball("plain", [st["cloth"], st["accent"], st["metal"]][i % 3], Vector3.ONE * 0.12, Vector3(x, y + l * (0.35 + 0.1 * (i % 3)), z1 + 0.25))
	# the deck, on posts that fork to hold it
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var foot := c + Vector3(sx * w * 0.46, 0, sz * d * 0.46)
			kit.between("bark", PALEWOOD, foot, foot + Vector3(0, deck - 1.1, 0), 0.17)
			for q: float in [-1.0, 1.0]:
				kit.between("bark", PALEWOOD, foot + Vector3(0, deck - 1.15, 0), foot + Vector3(q * 0.7, deck, 0), 0.1)
			kit.ball("metal", st["metal"], Vector3(0.4, 0.5, 0.4), foot + Vector3(0, lift + 1.2, 0))
	for i in 9:
		kit.box("wood", PALEWOOD * (0.95 + 0.08 * (i % 3)), Vector3(w + 0.4, 0.16, d / 9.0 - 0.05), c + Vector3(0, deck, ((i + 0.5) / 9.0 - 0.5) * (d + 0.2)))
	kit.place(c + Vector3(-w * 0.28, lift + 0.05, -d * 0.3), 0.4, kit.barrel)          # what is kept under it
	kit.place(c + Vector3(w * 0.27, lift + 0.05, -d * 0.32), 0.2, kit.crate)
	kit.place(c + Vector3(w * 0.36, lift + 0.05, -d * 0.18), 0.9, kit.crate.bind(Kit.WOOD, 0.5))
	fine.between("cloth", st["accent"], c + Vector3(-w * 0.44, lift + 1.7, d * 0.4), c + Vector3(-w * 0.44, lift + 1.2, 0), 0.22)
	fine.between("cloth", st["accent"], c + Vector3(-w * 0.44, lift + 1.2, 0), c + Vector3(-w * 0.44, lift + 1.7, -d * 0.4), 0.22)
	# rails: two ropes, never a wall
	for q: float in [0.55, 1.0]:
		for e: Array in [[-1, -1, 1, -1], [1, -1, 1, 1], [1, 1, -1, 1], [-1, 1, -1, -1]]:
			fine.between("plain", Kit.PALE, c + Vector3(e[0] * w * 0.51, deck + q, e[1] * d * 0.51), c + Vector3(e[2] * w * 0.51, deck + q, e[3] * d * 0.51), 0.03)
	for i in 8:
		var e: Array = [[-1, -1], [0, -1], [1, -1], [1, 0], [1, 1], [0, 1], [-1, 1], [-1, 0]][i]
		kit.rod("wood", PALEWOOD, 0.06, 1.1, c + Vector3(e[0] * w * 0.51, deck + 0.55, e[1] * d * 0.51))
	# the tree itself: two, then two again, with copper leaf where the bark was struck
	var tall := float(trade.get("tall", 0.0)) + rng.randf_range(5.6, 6.6)
	var crown := _forks(trunk, Vector3(0, 1, -0.12), deck + 1.3, r * 0.72, 0, tall)
	var peak := 0.0
	for tip: Vector3 in crown:
		peak = maxf(peak, tip.y)
		kit.put("leaves", "leaf_copper", Color.WHITE, Vector3(2.7, 1.9, 2.7) * rng.randf_range(0.85, 1.15), tip + Vector3(0, 0.3, 0), Vector3(0, rng.randf() * TAU, 0))
	# a sail between the tips, one curve from ridge to eaves
	var sail: Color = [st["linen"], st["cloth"], (st["linen"] as Color).lerp(st["metal"], 0.35)][rng.randi() % 3]
	for s: float in [-1.0, 1.0]:
		var was := Vector2(0.0, deck + 3.7)
		for i in 5:
			var k := (i + 1) / 5.0
			var to := Vector2(k * w * 0.62, deck + 3.7 - 1.9 * sqrt(k) + 0.35 * k * k)
			var run := to - was
			_panel("cloth", sail * (1.0 - 0.02 * i), Transform3D(Basis(Vector3(s * run.x, run.y, 0) * 1.03, Vector3(0, 0.05, 0), Vector3(0, 0, d * (1.06 - 0.22 * sin(k * PI)))), c + Vector3(s * (was.x + to.x) * 0.5, (was.y + to.y) * 0.5, 0)))
			was = to
		for q: float in [-1.0, 1.0]:
			fine.between("plain", Kit.PALE, c + Vector3(s * was.x, was.y, q * d * 0.5), c + Vector3(s * w * 0.51, deck + 1.05, q * d * 0.51), 0.025)
	# ladder up the side, and lamps of caught lightning
	for i in 9:
		fine.between("plain", PALEWOOD, c + Vector3(w * 0.5 + 0.35, lift + 0.4 + i * 0.36, 0.3), c + Vector3(w * 0.5 + 0.35, lift + 0.4 + i * 0.36, 0.9), 0.03)
	for z: float in [0.3, 0.9]:
		fine.between("plain", Kit.PALE, c + Vector3(w * 0.5 + 0.35, lift, z), c + Vector3(w * 0.5 + 0.35, deck + 1.0, z), 0.03)
	for i in 3 + int(trade.get("lamps", 0)):
		var tip: Vector3 = crown[i % crown.size()]
		var hang := 1.2 + 0.5 * (i % 3)
		fine.between("plain", Kit.PALE, tip, tip - Vector3(0, hang, 0), 0.02)
		kit.ball("glow", (st["glow"] as Color) * 1.5, Vector3(0.3, 0.42, 0.3), tip - Vector3(0, hang + 0.2, 0))
	for s: float in [-1.0, 1.0]:
		kit.ball("glow", (st["glow"] as Color) * 1.4, Vector3(0.24, 0.34, 0.24), Vector3(s * 1.1, y + 2.35, size.y * 0.5 - STEP + 0.4))
	if trade.has("rod"):                     # the Grounding Post keeps one up for everybody
		kit.rod("metal", st["metal"], 0.09, 7.0, c + Vector3(w * 0.3, deck + 5.0, 0))
		_forks(c + Vector3(w * 0.3, deck + 8.4, 0), Vector3.UP, 0.8, 0.07, 1, 0.8, "metal", st["metal"])
	if trade.has("wheel"):
		kit.put("ring", "wood", PALEWOOD * 0.8, Vector3(3.6, 2.0, 3.6), Vector3(-size.x * 0.5 + 0.55, y + 1.9, c.z), Vector3(0, 0, PI * 0.5))
		for i in 6:
			var a := PI * i / 6.0
			kit.between("wood", PALEWOOD * 0.8, Vector3(-size.x * 0.5 + 0.55, y + 1.9 + cos(a) * 1.7, c.z + sin(a) * 1.7), Vector3(-size.x * 0.5 + 0.55, y + 1.9 - cos(a) * 1.7, c.z - sin(a) * 1.7), 0.06)
	if kind in ["smith", "cook", "armor"]:
		kit.turned("pot", "metal", Kit.IRON * 1.3, 1.2, 0.8, c + Vector3(w * 0.28, deck + 0.1, d * 0.2))
		kit.ball("glow", Color(2.4, 0.9, 0.25), Vector3(0.9, 0.3, 0.9), c + Vector3(w * 0.28, deck + 0.85, d * 0.2))
	return peak + 0.3


## Where this plot's deck is, in the world.
static func _deck(p: Dictionary) -> Vector3:
	var high := -INF
	for sx in [-0.5, 0.0, 0.5]:
		for sz in [-0.5, 0.0, 0.5]:
			high = maxf(high, GameData.height(p["x"] + p["w"] * sx, p["z"] + p["d"] * sz))
	return Vector3(p["x"], high + 3.3, p["z"])


## Rope bridges to the neighbours whose decks are near enough and level enough.
func _bridges(body: Node3D, p: Dictionary) -> void:
	var a := _deck(p)
	var back: Transform3D = body.transform.affine_inverse()
	for q: Dictionary in plots():
		if q["guild"] != p["guild"] or q["type"] == "yard" or str(q["id"]) <= str(p["id"]) or claimed(q):
			continue
		var b := _deck(q)
		var flat := Vector3(b.x - a.x, 0, b.z - a.z)
		if flat.length() > 24.0 or absf(a.y - b.y) > 4.0:
			continue
		var way := flat.normalized()
		var from := a + way * minf(p["w"] * 0.5 / maxf(absf(way.x), 0.01), p["d"] * 0.5 / maxf(absf(way.z), 0.01))
		var to := b - way * minf(q["w"] * 0.5 / maxf(absf(way.x), 0.01), q["d"] * 0.5 / maxf(absf(way.z), 0.01))
		var long := from.distance_to(to)
		if long < 2.0:
			continue
		var n := int(long / 0.42)
		var side := way.cross(Vector3.UP) * 0.55
		var spots: Array = []
		var clear := true
		for i in n + 1:
			var k := float(i) / n
			var at := from.lerp(to, k) - Vector3(0, sin(k * PI) * long * 0.07, 0)
			spots.append(at)
			if k > 0.15 and k < 0.85 and at.y - GameData.height(at.x, at.z) < 2.4:
				clear = false                    # it would hang across somebody's path
		if not clear:
			continue
		for i in n + 1:
			var at: Vector3 = back * (spots[i] - _origin)
			fine.put("box", "wood", PALEWOOD * (0.9 + 0.1 * (i % 2)), Vector3(1.1, 0.06, 0.3), at, Vector3(0, atan2(way.x, way.z) - body.rotation.y, 0))
			if i > 0:
				for s: float in [-1.0, 1.0]:
					for up: float in [0.0, 0.9]:
						fine.between("plain", Kit.PALE, back * (spots[i - 1] - _origin + side * s + Vector3(0, up, 0)), back * (spots[i] - _origin + side * s + Vector3(0, up, 0)), 0.03)
			if i % 3 == 0:
				for s: float in [-1.0, 1.0]:
					fine.between("plain", Kit.PALE, back * (spots[i] - _origin + side * s), back * (spots[i] - _origin + side * s + Vector3(0, 0.9, 0)), 0.015)


func _forks(at: Vector3, dir: Vector3, l: float, r: float, gen: int, tall: float, kind := "bark", col := PALEWOOD) -> Array:
	var to := at + dir.normalized() * l
	kit.between(kind, col * (1.0 - 0.05 * gen), at, to, r)
	kit.ball(kind, col * (1.0 - 0.05 * gen), Vector3.ONE * r * 2.0, to)
	if gen > 0:
		fine.ball("metal", st["metal"], Vector3(r * 1.4, r * 2.6, r * 1.4), to - dir.normalized() * r + Vector3(r * 0.5, 0, r * 0.4))
	if gen == 3:
		return [to]
	var out: Array = []
	var side := Vector3(1, 0, 0) if gen % 2 == 0 else Vector3(0, 0, 1)
	for s: float in [-1.0, 1.0]:
		out += _forks(to, dir.normalized() + side * s * 0.52, tall * [0.55, 0.42, 0.3][gen], r * 0.66, gen + 1, tall, kind, col)
	return out


# ------------------------------------------------------------------ bow (Verdant Wardens)

func _bow_tent(trade: Dictionary, kind: String, size: Vector2, lift: float, y: float, rng: RandomNumberGenerator) -> float:
	var w := size.x - 1.0
	var d := size.y - STEP - 0.3
	var c := Vector3(0, 0, -STEP * 0.5 + 0.15)
	var h := lift + (4.7 if size.x > 11.0 else 4.0 if size.x > 7.0 else 3.4) + float(trade.get("taller", 0.0))
	var wool: Color = Color(0.93, 0.9, 0.81).lerp([Color(0.75, 0.8, 0.62), Color(0.85, 0.74, 0.6), Color(0.72, 0.72, 0.7), Color(0.95, 0.93, 0.86)][rng.randi() % 4], 0.4)
	var bows := maxi(4, int(d / 1.5))
	# wool over the bows, sagging a little between them
	for i in bows - 1:
		for s: float in [-1.0, 1.0]:
			for k in 7:
				var a := PI * 0.5 * k / 7.0
				var b := PI * 0.5 * (k + 1) / 7.0
				var lo := Vector3(s * cos(a) * w * 0.49, sin(a) * h * 0.985, 0)
				var hi := Vector3(s * cos(b) * w * 0.49, sin(b) * h * 0.985, 0)
				var up := hi - lo
				var z := lerpf(d * 0.5, -d * 0.5, (i + 0.5) / (bows - 1))
				_panel("cloth", wool * (0.93 + 0.035 * ((i + k) % 3)), Transform3D(Basis(up * 1.04, Vector3(0, 0, 1).cross(up).normalized() * 0.09, Vector3(0, 0, d / (bows - 1) * 1.01)), c + (lo + hi) * 0.5 + Vector3(0, 0, z)))
	for i in bows:
		var z := lerpf(d * 0.5, -d * 0.5, float(i) / (bows - 1))
		var was := c + Vector3(-w * 0.5, 0, z)
		for k in 14:
			var a := PI * (k + 1) / 14.0
			var to := c + Vector3(-cos(a) * w * 0.5, sin(a) * h, z)
			kit.between("wood", (st["wood"] as Color) * 1.15, was, to, 0.1)
			was = to
		for s: float in [-1.0, 1.0]:             # guy lines, each with its bell
			fine.between("plain", Kit.PALE, c + Vector3(s * w * 0.44, h * 0.62, z), c + Vector3(s * (size.x * 0.5 - 0.02), lift * 0.3, z), 0.02)
			fine.turned("bell", "metal", st["metal"], 0.16, 0.2, c + Vector3(s * w * 0.485, h * 0.3 + 0.1, z))
	# ends: wool again, a braided hem, and a round-headed way in
	for e: float in [-1.0, 1.0]:
		kit.put("round", "cloth", wool * 0.95, Vector3(w * 0.97, 0.12, h * 1.94), c + Vector3(0, 0.0, e * d * 0.49), Vector3(PI * 0.5, 0, 0))
		for k in 22:
			var a := PI * (k + 0.5) / 22.0
			fine.ball("straw", Color(0.62, 0.74, 0.4) * (0.85 + 0.2 * (k % 2)), Vector3(0.5, 0.26, 0.22), c + Vector3(-cos(a) * w * 0.485, sin(a) * h * 0.97, e * d * 0.5), Vector3(0, 0, PI * 0.5 - a + 0.3 * (1 if k % 2 else -1)))
	var z1 := c.z + d * 0.5 + 0.06
	for r: float in [0.84, 0.74]:            # rows of stitching that follow the bow
		for k in 26:
			var a := PI * (k + 0.5) / 26.0
			fine.box("cloth", (st["accent"] if r > 0.8 else st["cloth"]), Vector3(0.34 if r > 0.8 else 0.16, 0.1, 0.03), c + Vector3(-cos(a) * w * 0.485 * r, sin(a) * h * 0.97 * r, d * 0.49 + 0.07), Vector3(0, 0, PI * 0.5 - a))
	kit.put("round", "plain", Color(0.1, 0.09, 0.07), Vector3(1.7, 0.1, 5.0), Vector3(0, y, z1 - 0.01), Vector3(PI * 0.5, 0, 0))
	for k in 10:
		var a := PI * k / 10.0
		var b := PI * (k + 1) / 10.0
		kit.between("wood", (st["wood"] as Color) * 1.25, Vector3(cos(a) * 0.9, y + sin(a) * 2.6, z1 + 0.05), Vector3(cos(b) * 0.9, y + sin(b) * 2.6, z1 + 0.05), 0.08)
	for i in 11:                             # a curtain of braided grass, parted
		var x := (i - 5) * 0.16
		var l := 2.5 * sqrt(maxf(0.05, 1.0 - pow(x / 0.92, 2.0)))
		if absf(x) > 0.2:
			fine.rod("straw", Color(0.55, 0.7, 0.35) * (0.9 + 0.2 * (i % 2)), 0.06, l * 0.86, Vector3(x * 1.04, y + l * 0.57, z1 + 0.06))
	for i in 5:
		fine.turned("bell", "metal", st["metal"], 0.17, 0.2, Vector3((i - 2) * 0.42, y + 2.75 + 0.18 * (2 - absf(i - 2.0)), z1 + 0.2))
	kit.ball("glow", (st["glow"] as Color).lerp(Color(1.0, 0.8, 0.5), 0.5) * 1.5, Vector3(0.26, 0.36, 0.26), Vector3(1.35, y + 2.1, z1 + 0.25))
	# moss and flowers along the ridge, where the wool holds the dew
	for i in 14:
		var a := PI * (0.5 + 0.3 * sin(i * 2.4))
		var q := c + Vector3(cos(a) * w * 0.49, sin(a) * h, (fmod(i * 0.37, 1.0) - 0.5) * d * 0.94)
		fine.ball("plain", Color(0.42, 0.58, 0.28).lerp(Color(0.62, 0.72, 0.4), (i % 3) * 0.4), Vector3(0.9, 0.24, 0.7), q)
		if i % 2 == 0:
			fine.ball("plain", [Color(0.98, 0.95, 0.85), Color(0.95, 0.8, 0.4), Color(0.85, 0.65, 0.85)][i % 3], Vector3(0.16, 0.12, 0.16), q + Vector3(0.15, 0.16, 0.1))
	if trade.has("bell"):                    # the Bell Tent carries the town's great bell in front
		for s: float in [-1.0, 1.0]:
			kit.between("wood", st["wood"], Vector3(s * 2.2, y, z1 + 0.9), Vector3(s * 0.25, y + 5.6, z1 + 0.6), 0.14)
		kit.turned("bell", "metal", st["metal"], 1.4, 1.5, Vector3(0, y + 3.5, z1 + 0.65))
	if kind in ["cook", "smith", "armor", "infirmary"]:
		kit.rod("stone", Color(0.6, 0.58, 0.54), 0.4, h * 0.6, c + Vector3(w * 0.22, h * 0.95, -d * 0.2))
		kit.put("round", "glow", Color(2.2, 0.9, 0.3), Vector3(0.5, 0.08, 0.5), c + Vector3(w * 0.22, h * 1.26, -d * 0.2))
	return h + 0.2


## The Hollow Tree and the Notice Tree: somebody asked, and moved in.
func _in_a_tree(trade: Dictionary, size: Vector2, lift: float, y: float, rng: RandomNumberGenerator) -> float:
	var w := minf(size.x, size.y - STEP) - 0.4
	var c := Vector3(0, 0, -STEP * 0.5)
	var h := lift + 5.4
	var bark := Color(0.7, 0.62, 0.5)
	kit.put("bell", "bark", bark, Vector3(w, h * 1.25, w), c)
	kit.put("round", "bark", bark, Vector3(w * 0.62, h, w * 0.62), c + Vector3(0, h * 0.5, 0))
	for i in 7:
		var a := TAU * i / 7.0
		kit.between("bark", bark * 0.95, c + Vector3(cos(a) * w * 0.36, lift + 0.7, sin(a) * w * 0.36), c + Vector3(cos(a) * w * 0.55, lift - 0.6, sin(a) * w * 0.55), 0.3)
		var out := c + Vector3(cos(a) * w * 0.55, h + 0.9 + 0.5 * (i % 2), sin(a) * w * 0.55)
		kit.between("bark", bark, c + Vector3(0, h - 1.4, 0), out, 0.2)
		kit.ball("plain", Color(0.42, 0.56, 0.3).lerp(Color(0.68, 0.76, 0.42), rng.randf()), Vector3(1, 0.62, 1) * rng.randf_range(2.0, 2.6) * (w / 6.5), out + Vector3(0, 0.4, 0))
		kit.put("leaves", "leaf_wool", Color.WHITE, Vector3(1, 0.72, 1) * rng.randf_range(3.4, 4.3) * (w / 6.5), out + Vector3(0, 0.5, 0), Vector3(0, a * 3.0, 0))
	kit.ball("plain", Color(0.5, 0.64, 0.34), Vector3(w * 0.7, w * 0.36, w * 0.7), c + Vector3(0, h + 1.7, 0))
	kit.put("leaves", "leaf_wool", Color.WHITE, Vector3(w * 1.05, w * 0.62, w * 1.05), c + Vector3(0, h + 1.9, 0))
	var z1 := c.z + w * 0.46
	kit.put("round", "plain", Color(0.1, 0.08, 0.06), Vector3(1.5, 0.5, 4.8), Vector3(0, y, z1), Vector3(PI * 0.5, 0, 0))
	for k in 10:
		var a := PI * k / 10.0
		var b := PI * (k + 1) / 10.0
		kit.between("bark", bark * 1.15, Vector3(cos(a) * 0.85, y + sin(a) * 2.5, z1 + 0.25), Vector3(cos(b) * 0.85, y + sin(b) * 2.5, z1 + 0.25), 0.13)
	for i in 9:
		var a := i * 2.4
		var q := c + Vector3(cos(a) * w * 0.52, h + 0.2 - 0.3 * (i % 3), sin(a) * w * 0.52)
		fine.between("plain", Kit.PALE, q, q + Vector3(0, 0.8, 0), 0.012)
		fine.turned("bell", "metal", st["metal"], 0.2, 0.24, q - Vector3(0, 0.22, 0))
	for i in 3:                              # little round windows, wherever a branch used to be
		var a: float = [0.45, 2.25, 1.35][i]
		var q := c + Vector3(cos(a) * w * 0.31, lift + [3.0, 3.7, 4.5][i], sin(a) * w * 0.31)
		kit.put("round", "bark", bark * 1.2, Vector3(0.75, 0.3, 0.75), q, Vector3(PI * 0.5, PI * 0.5 - a, 0))
		kit.put("round", "glow", Color(1.5, 1.1, 0.55), Vector3(0.5, 0.36, 0.5), q, Vector3(PI * 0.5, PI * 0.5 - a, 0))
	if trade.has("notes"):
		for i in 22:
			var a := PI * 0.5 + (i % 11 - 5) * 0.2
			if absf(a - PI * 0.5) < 0.35:
				continue
			fine.box("plain", Kit.PALE * fine.rng.randf_range(0.85, 1.0), Vector3(0.24, 0.32, 0.02), c + Vector3(cos(a) * w * 0.44, y + 1.3 + 0.5 * int(i / 11.0), sin(a) * w * 0.44), Vector3(0, PI * 0.5 - a, 0.1 * sin(i * 3.0)))
	return h + 2.6


# ------------------------------------------------------------------ yards

func _pieces(holder: Node3D, p: Dictionary, set_down: Callable, rng: RandomNumberGenerator) -> void:
	_begin(Transform3D(Basis(), holder.position), p["guild"])
	var m: Color = st["metal"]
	var ring := func(n: int, r: float, f: Callable) -> void:
		for i in n:
			var a := TAU * (i + 0.5) / n
			var at: Vector3 = set_down.call(cos(a) * r, sin(a) * r * 0.88)
			if not _on_path(p, at):
				f.call(i, a, at)
	match str(p["id"]):
		"vent":                              # a crack in the ground, and somewhere warm to sit
			var c: Vector3 = set_down.call(0, 0)
			kit.put("round", "stone", Color(0.24, 0.2, 0.2), Vector3(2.6, 0.7, 2.6), c)
			kit.put("round", "glow", Color(2.6, 0.8, 0.18), Vector3(1.7, 0.1, 1.7), c + Vector3(0, 0.33, 0))
			for i in 9:
				var a := TAU * i / 9.0
				kit.put("cone", "shiny", Color(0.1, 0.085, 0.1), Vector3(0.4, 0.9 + 0.5 * (i % 3), 0.4), c + Vector3(cos(a) * 1.25, 0.4, sin(a) * 1.25), Vector3(sin(a) * 0.3, 0, -cos(a) * 0.3))
			ring.call(8, 3.3, func(i: int, a: float, at: Vector3) -> void:
				kit.box("slab", Color(0.32, 0.27, 0.26), Vector3(1.5, 0.75, 0.7), at, Vector3(0, PI * 0.5 - a, 0))
				fine.box("cloth", FELT[i % 5], Vector3(1.2, 0.06, 0.6), at + Vector3(0, 0.39, 0), Vector3(0, PI * 0.5 - a, 0)))
			_harp(set_down.call(-3.4, -2.8))
		"pools":                             # three warm pools, stepped, with towels on the line
			for i in 3:
				var at: Vector3 = set_down.call([-2.4, 1.9, 0.6][i], [-1.2, -1.7, 1.9][i])
				if _on_path(p, at):
					continue
				var w: float = [3.2, 2.8, 2.4][i]
				kit.put("round", "slab", Color(0.34, 0.29, 0.28), Vector3(w + 0.7, 0.8, w + 0.7), at)
				kit.put("round", "shiny", Color(0.16, 0.42, 0.45), Vector3(w, 0.06, w), at + Vector3(0, 0.4, 0))
				for k in 14:
					var a := TAU * k / 14.0
					fine.ball("stone", Color(0.42, 0.36, 0.34) * (0.85 + 0.1 * (k % 3)), Vector3(0.55, 0.3, 0.42), at + Vector3(cos(a), 0, sin(a)) * (w * 0.5 + 0.12) + Vector3(0, 0.45, 0))
			ring.call(6, 4.0, func(i: int, a: float, at: Vector3) -> void:
				fine.place(at, PI * 0.5 - a, fine.bench.bind(st, 1.4)))
		"basins":                            # rain caught in copper, held up in forks
			for i in 6:
				var at: Vector3 = set_down.call([-3, 0, 3, -2.6, 0.6, 3.2][i], [-2.2, -2.8, -1.8, 1.6, 2.2, 2.0][i])
				if _on_path(p, at):
					continue
				var h := 1.0 + 0.55 * (i % 3)
				kit.between("bark", PALEWOOD, at - Vector3(0, 0.3, 0), at + Vector3(0, h, 0), 0.13)
				for q in 4:
					var a := q * PI * 0.5 + 0.4
					kit.between("bark", PALEWOOD, at + Vector3(0, h, 0), at + Vector3(cos(a) * 0.6, h + 0.5, sin(a) * 0.6), 0.07)
				kit.turned("bowl", "metal", m, 1.9, 0.55, at + Vector3(0, h + 0.35, 0))
				kit.put("round", "shiny", Color(0.35, 0.55, 0.68), Vector3(1.6, 0.04, 1.6), at + Vector3(0, h + 0.78, 0))
				if i < 5:                        # a spout to the next one down
					fine.between("metal", m, at + Vector3(0.6, h + 0.7, 0), at + Vector3(1.6, h + 0.45, 0.1), 0.06)
		_:                                   # brook: wool on the stones, and on every line
			for s: float in [-1.0, 1.0]:
				var a: Vector3 = set_down.call(-3.8, s * 3.0)
				var b: Vector3 = set_down.call(3.8, s * 3.0)
				for q: Vector3 in [a, b]:
					kit.between("wood", st["wood"], q - Vector3(0, 0.3, 0), q + Vector3(0, 2.4, 0), 0.09)
				fine.between("plain", Kit.PALE, a + Vector3(0, 2.3, 0), b + Vector3(0, 2.3, 0), 0.02)
				for i in 7:
					var at := a.lerp(b, (i + 0.8) / 8.0)
					if not _on_path(p, at):
						kit.box("cloth", Color(0.95, 0.93, 0.86) * (0.9 + 0.05 * (i % 3)), Vector3(0.8, 1.2, 0.08), at + Vector3(0, 1.66, 0), Vector3(0.05 * sin(i * 2.0), 0, 0))
					fine.turned("bell", "metal", m, 0.13, 0.16, a.lerp(b, i / 7.0) + Vector3(0, 2.12, 0))
			for i in 9:
				var at: Vector3 = set_down.call(-3.4 + i * 0.85, sin(i * 1.3) * 0.7)
				if not _on_path(p, at):
					kit.ball("stone", Color(0.66, 0.65, 0.6) * (0.9 + 0.08 * (i % 3)), Vector3(0.95, 0.5, 0.8), at)
					if i % 3 == 0:
						fine.ball("cloth", Color(0.97, 0.95, 0.9), Vector3(0.7, 0.3, 0.6), at + Vector3(0, 0.3, 0))
			for x: float in [-2.6, 2.4]:
				var at: Vector3 = set_down.call(x, 1.6)
				if not _on_path(p, at):
					fine.turned("barrel", "straw", Color(0.75, 0.66, 0.4), 0.8, 0.5, at)
					fine.ball("cloth", Color(0.97, 0.95, 0.9), Vector3(0.75, 0.4, 0.75), at + Vector3(0, 0.5, 0))
