extends RefCounted
## The plants of data/foods.json in the world: small patches in every chunk, by
## the kind of country and how hard it is. Picked by hand (E), eaten by the
## herbivores that pass, and grown back after a while where they stood.
## A plant is no node: one MultiMesh a kind and chunk, and a line in `beds`.

const Kitchen := preload("res://scripts/items/kitchen.gd")
const REACH := 2.4
const SEEN := 95.0
const STEEP := 0.75               # rise over run: about 37 degrees
const PATCHES := {"plains": 4, "forest": 4, "fen": 4, "lakes": 3, "jungle": 4, "city": 2, "ash": 2}
const OFTEN := [1.0, 0.45, 0.2, 0.1, 0.06]       # a plant in its own tier's country, one tier harder, two ...
const RARE := [1.0, 1.0, 0.9, 0.45, 0.2]         # by the plant's own tier


class Plant:
	var id := ""                   # plant of foods.json, or a bush's kind
	var place := ""                # name in streamer.harvested
	var pos := Vector3.ZERO
	var mm: MultiMesh
	var i := 0
	var xf: Transform3D
	var back_at := 0.0             # unix time it is ripe again; 0 = ripe
	var bush := false              # drawn and kept by `node`
	var node: Node3D               # an old-style bush (harvestable.gd) that can be picked as well

	func ripe() -> bool:
		if bush:
			return is_instance_valid(node) and not node.spent and not node.is_queued_for_deletion()
		return back_at <= 0.0

	func show_() -> void:
		if mm != null:
			mm.set_instance_transform(i, xf if ripe() else Transform3D(xf.basis.scaled(Vector3.ONE * 0.4), xf.origin))


var streamer: Node
var beds := {}                     # chunk -> [Plant]
var growing: Array = []            # picked ones, waiting
var placed := 0                    # tests
var worst_usec := 0
var chunks := 0
var total_usec := 0
static var _lists := {}
static var _meshes := {}
static var _mat: ShaderMaterial = null


func _init(s: Node) -> void:
	streamer = s


# ------------------------------------------------------------------ how hard the country is

## 1 round the Plaza .. 5 at the edge of the world: the steps of the creatures'
## level curve (creature.gd roll_level: up to 8, 16, 26, 36). High ground and
## ash count a step more.
static func tier_at(x: float, z: float, y := INF, biome := "") -> int:
	var r := lerpf(Vector2(x, z).length(), 0.0, GameData.home_ease(x, z))
	var t := 1
	for edge: float in [850.0, 2050.0, 3340.0, 4500.0]:
		t += int(r > edge)
	if (y if y != INF else GameData.height(x, z)) > 60.0:
		t += 1
	if biome == "volcanic":
		t += 1
	return mini(t, 5)


static func country(g: Dictionary) -> String:
	match str(g.get("id", "")):
		"wild_plains": return "plains"
		"wild_forest": return "forest"
		"wild_swamp": return "fen"
		"wild_lakes": return "lakes"
	return {"jungle": "jungle", "swamp": "fen", "city": "city", "volcanic": "ash"}.get(str(g.get("biome", "")), "forest")


## What can grow at a place: [[id, how often], ...].
static func choices(kind: String, tier: int, high: bool) -> Array:
	var key := "%s%d%s" % [kind, tier, high]
	if _lists.has(key):
		return _lists[key]
	var out: Array = []
	for id: String in Kitchen.plants():
		var p: Dictionary = Kitchen.plants()[id]
		var d := tier - int(p["tier"])
		var here: bool = p["grows"].has(kind) or (high and p["grows"].has("heights"))
		if d < 0 or not here:
			continue
		var w: float = OFTEN[d] * RARE[int(p["tier"]) - 1]
		if high and p["grows"].has("heights"):
			w *= 2.5
		out.append([id, w])
	_lists[key] = out
	return out


# ------------------------------------------------------------------ planting

## The patches of one chunk. Uses dice of its own, so nothing else in the chunk
## stands anywhere else than it did before there were plants.
func plant(root: Node3D, key: Vector2i, h: PackedFloat32Array, g: Dictionary, blocked: Array) -> void:
	var t0 := Time.get_ticks_usec()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("forage|%d|%d|%d" % [key.x, key.y, GameData.world_seed])
	var size: float = streamer.CHUNK
	var ox := key.x * size
	var oz := key.y * size
	var kind := country(g)
	var batch := {}                # plant -> [Transform3D]
	var bed: Array = beds.get(key, [])
	var now := Time.get_unix_time_from_system()
	for patch in int(PATCHES[kind]):
		var cx := 0.0
		var cz := 0.0
		for attempt in 6:             # nothing on a wall nobody can stand on
			cx = ox + rng.randf_range(4.0, size - 4.0)
			cz = oz + rng.randf_range(4.0, size - 4.0)
			if slope(h, key, cx, cz) < STEEP:
				break
			cx = INF
		if cx == INF:
			continue                  # all cliff: nothing here
		var y: float = streamer.grid_height(h, key, cx, cz)
		var list := choices(kind, tier_at(cx, cz, y, str(g.get("biome", ""))), y > 60.0)
		var all_ := 0.0
		for c: Array in list:
			all_ += float(c[1])
		var roll := rng.randf() * all_
		var id := ""
		for c: Array in list:
			roll -= float(c[1])
			if roll <= 0.0:
				id = c[0]
				break
		var many := 1
		if id != "":
			var t := int(Kitchen.plants()[id]["tier"])
			many = rng.randi_range(3, 5) if t <= 2 else (rng.randi_range(2, 4) if t == 3 else (rng.randi_range(1, 2) if t == 4 else 1))
		for n in many:
			var a := rng.randf() * TAU
			var far := rng.randf_range(0.6, 3.2) * float(n > 0)
			var x := cx + cos(a) * far
			var z := cz + sin(a) * far
			var turn := rng.randf() * TAU
			var big := rng.randf_range(0.85, 1.2)
			if id == "" or streamer._is_blocked(Vector3(x, y, z), blocked) or not GameData.fluid_at(x, z).is_empty() or slope(h, key, x, z) > STEEP:
				continue
			var p := Plant.new()
			p.id = id
			p.pos = Vector3(x, streamer.grid_height(h, key, x, z), z)
			p.place = "f%d,%d,%d,%d" % [key.x, key.y, patch, n]
			p.xf = Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * big * stature(id)), p.pos - root.position)
			var back: float = float(streamer.harvested.get(p.place, 0.0)) + minutes_back(id) * 60.0
			if streamer.harvested.has(p.place) and back > now:
				p.back_at = back
				growing.append(p)
			batch.get_or_add(id, []).append(p)
			bed.append(p)
	for id: String in batch:
		var ps: Array = batch[id]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh(id)
		mm.instance_count = ps.size()
		for i in ps.size():
			ps[i].mm = mm
			ps[i].i = i
			ps[i].show_()
		var mi := MultiMeshInstance3D.new()
		mi.name = "Forage_" + id
		mi.multimesh = mm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		streamer.set_range(mi, SEEN)
		root.add_child(mi)
		placed += ps.size()
	beds[key] = bed
	if not root.tree_exiting.is_connected(_gone):
		root.tree_exiting.connect(_gone.bind(key, bed))
	worst_usec = maxi(worst_usec, Time.get_ticks_usec() - t0)
	total_usec += Time.get_ticks_usec() - t0
	chunks += 1


func slope(h: PackedFloat32Array, key: Vector2i, x: float, z: float) -> float:
	var y: float = streamer.grid_height(h, key, x, z)
	var worst := 0.0
	for d: Vector2 in [Vector2(1.2, 0), Vector2(-1.2, 0), Vector2(0, 1.2), Vector2(0, -1.2)]:
		worst = maxf(worst, absf(float(streamer.grid_height(h, key, x + d.x, z + d.y)) - y) / 1.2)
	return worst


func _gone(key: Vector2i, bed: Array) -> void:
	if beds.get(key) == bed:
		beds.erase(key)
	growing = growing.filter(func(p: Plant) -> bool: return not bed.has(p))


## Berry bushes, sleepberry bushes and mushrooms can be picked by hand too.
func add_bush(key: Vector2i, node: Node3D, at: Vector3) -> void:
	var p := Plant.new()
	p.id = str(node.kind)
	p.pos = at
	p.node = node
	p.bush = true
	beds.get_or_add(key, []).append(p)


static func minutes_back(id: String) -> float:
	return float(Kitchen.tier(int(Kitchen.plants().get(id, {}).get("tier", 1)))["back"]) * Settings.rule("regrow")


## Once a second: what was picked long enough ago stands there again.
func tick() -> void:
	if growing.is_empty():
		return
	var now := Time.get_unix_time_from_system()
	for p: Plant in growing.duplicate():
		if p.back_at <= now:
			p.back_at = 0.0
			p.show_()
			growing.erase(p)
			streamer.harvested.erase(p.place)


# ------------------------------------------------------------------ finding and picking

## Ripe plants near a place, nearest first. `want` filters (Plant -> bool).
func near(at: Vector3, r: float, want := Callable()) -> Array:
	var out: Array = []
	var a: Vector2i = streamer.chunk_of(at - Vector3(r, 0, r))
	var b: Vector2i = streamer.chunk_of(at + Vector3(r, 0, r))
	for x in range(a.x, b.x + 1):
		for z in range(a.y, b.y + 1):
			for p: Plant in beds.get(Vector2i(x, z), []):
				if p.ripe() and Vector2(p.pos.x - at.x, p.pos.z - at.z).length() <= r and (not want.is_valid() or want.call(p)):
					out.append(p)
	out.sort_custom(func(p: Plant, q: Plant) -> bool: return p.pos.distance_squared_to(at) < q.pos.distance_squared_to(at))
	return out


static func name_of(p: Plant) -> String:
	return str({"berry_bush": "Berries", "narco_bush": "Narcoberries", "mushroom": "Mushrooms"}.get(p.id, Kitchen.plants().get(p.id, {}).get("name", p.id)))


## Take what is ripe. Returns {item: how many}.
func pick(p: Plant, bonus := 1.0) -> Dictionary:
	if not p.ripe():
		return {}
	if p.bush:
		var all_: Dictionary = p.node.pick()
		Sound.play("harvest_wood", p.pos, 1.5, -8.0)
		FX.debris(p.pos + Vector3.UP * 0.5, "leaves", 0.4, 0.5)
		return all_
	var d: Dictionary = Kitchen.plants()[p.id]
	var span: Array = d.get("pick", [1, 3])
	var n := int(roundf(randi_range(int(span[0]), int(span[1])) * bonus * GameState.walker_bonus("harvest") + randf_range(-0.2, 0.3)))
	var got := {}
	if d.has("gives"):
		for k: String in d["gives"]:
			got[k] = maxi(1, roundi(int(d["gives"][k]) * bonus))
	else:
		got[p.id] = maxi(1, n)
	for k: String in got:
		GameState.add_item(k, got[k], true)
	take(p)
	GameState.gain_xp(int(d.get("tier", 1)) * 2)
	Sound.play("harvest_wood", p.pos, 1.5, -8.0)
	FX.debris(p.pos + Vector3.UP * 0.4, "leaves", 0.35, 0.4)
	return got


## Gone for now, whoever had it.
func take(p: Plant) -> void:
	if p.bush:
		if p.ripe():
			p.node.wither()
		return
	streamer.harvested[p.place] = Time.get_unix_time_from_system()
	p.back_at = Time.get_unix_time_from_system() + minutes_back(p.id) * 60.0
	p.show_()
	growing.append(p)


## All the shapes, drawn while the world loads (some 50 ms), not on the way.
static func prepare() -> void:
	for id: String in Kitchen.plants():
		mesh(id)


## Would a plant-eater stop for this?
static func tempts(p: Plant, favorite: String) -> bool:
	match p.id:
		"berry_bush": return true
		"narco_bush": return false
		"mushroom": return true
	return p.id == favorite or int(Kitchen.plants()[p.id]["tier"]) <= 3 or (favorite == "nectar" and p.id == "nectar_bell")


# ------------------------------------------------------------------ how they look

## What is low is drawn larger, to be seen over the grass.
static func stature(id: String) -> float:
	var high := mesh(id).get_aabb().end.y
	return clampf(0.72 / high, 1.0, 1.9)


static func material() -> ShaderMaterial:
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = load("res://assets/shaders/forage.gdshader")
	return _mat


static func mesh(id: String) -> ArrayMesh:
	if not _meshes.has(id):
		var p: Dictionary = Kitchen.plants()[id]
		var b := Bed.new()
		b.rng.seed = hash(id)
		b.leaf = Color.html(str(p["leaf"]))
		b.fruit = Color.html(str(p["fruit"]))
		var form := str(p["form"])
		b.glow = 0.85 if form.contains("glow") else 0.0
		b.build("blossom" if form == "glow_flower" else form.trim_suffix("_glow"))
		_meshes[id] = b.done()
	return _meshes[id]


## Draws one plant out of leaves, stems and fruit.
class Bed:
	var st := SurfaceTool.new()
	var rng := RandomNumberGenerator.new()
	var leaf := Color.GREEN
	var fruit := Color.RED
	var glow := 0.0

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	func done() -> ArrayMesh:
		st.generate_normals()
		st.index()
		var m := st.commit()
		m.surface_set_material(0, load("res://scripts/world/forage.gd").material())
		return m

	## COLOR.a: how much of it shines.
	func tri(a: Vector3, b: Vector3, c: Vector3, ca: Color, cb: Color, cc: Color, g := 0.0) -> void:
		for v: Array in [[a, ca], [b, cb], [c, cc]]:
			var k: Color = v[1]
			st.set_color(Color(k.r, k.g, k.b, g))
			st.add_vertex(v[0])

	## A leaf from `at`, bending over: `up` how steeply it starts, 0..1.
	func blade(at: Vector3, yaw: float, l: float, w: float, up: float, c: Color, bend := 0.6, g := 0.0) -> void:
		var out := Vector3(cos(yaw), 0, sin(yaw))
		var side := Vector3(-out.z, 0, out.x) * w * 0.5
		var mid := at + out * l * 0.5 * (1.0 - up * 0.7) + Vector3.UP * l * 0.55 * up
		var tip := at + out * l * (1.0 - up * 0.55) + Vector3.UP * l * up * (1.0 - bend * 0.55)
		var d := c.darkened(0.3)
		var e := c.lightened(0.12)
		tri(at - side * 0.35, mid - side, mid + side, d, c, c, g)
		tri(at - side * 0.35, mid + side, at + side * 0.35, d, c, d, g)
		tri(mid - side, tip, mid + side, c, e, c, g)

	func stem(a: Vector3, b: Vector3, r: float, c: Color) -> void:
		var d := (b - a).normalized()
		var x := d.cross(Vector3.RIGHT if absf(d.x) < 0.9 else Vector3.UP).normalized()
		var y := d.cross(x)
		for i in 3:
			var p := (x * cos(TAU * i / 3.0) + y * sin(TAU * i / 3.0)) * r
			var q := (x * cos(TAU * (i + 1) / 3.0) + y * sin(TAU * (i + 1) / 3.0)) * r
			tri(a + p, b + p * 0.7, b + q * 0.7, c.darkened(0.2), c, c)
			tri(a + p, b + q * 0.7, a + q, c.darkened(0.2), c, c.darkened(0.2))

	func ball(at: Vector3, r: float, c: Color, tall := 1.0, g := 0.0, seg := 6) -> void:
		var rows := 4
		for i in rows:
			for j in seg:
				var p := func(a: int, b: int) -> Vector3:
					var v := PI * a / rows
					var u := TAU * b / seg
					return at + Vector3(sin(v) * cos(u), cos(v) * tall, sin(v) * sin(u)) * r
				var top := c.lightened(0.2).lerp(c.darkened(0.28), float(i) / rows)
				var low := c.lightened(0.2).lerp(c.darkened(0.28), float(i + 1) / rows)
				if i > 0:
					tri(p.call(i, j), p.call(i, j + 1), p.call(i + 1, j + 1), top, top, low, g)
				if i < rows - 1 or i == 0:
					tri(p.call(i, j), p.call(i + 1, j + 1), p.call(i + 1, j), top, low, low, g)

	## Petals round a heart.
	func bloom(at: Vector3, r: float, n: int, c: Color, heart: Color, cup := 0.25, g := 0.0) -> void:
		for i in n:
			var a := TAU * i / n
			var o := Vector3(cos(a), cup, sin(a))
			var s := Vector3(-sin(a), 0, cos(a)) * r * 1.9 / n
			tri(at, at + o * r * 0.6 - s, at + o * r, c.darkened(0.15), c, c.lightened(0.15), g)
			tri(at, at + o * r, at + o * r * 0.6 + s, c.darkened(0.15), c.lightened(0.15), c, g)
		ball(at + Vector3.UP * r * 0.08, r * 0.26, heart, 0.6, g, 5)

	func cap(at: Vector3, r: float, h: float, c: Color, g := 0.0) -> void:
		stem(at, at + Vector3.UP * h, r * 0.3, Color(0.9, 0.86, 0.78))
		var seg := 8
		for j in seg:
			var a := TAU * j / seg
			var b := TAU * (j + 1) / seg
			var e1 := at + Vector3(cos(a) * r, h * 0.8, sin(a) * r)
			var e2 := at + Vector3(cos(b) * r, h * 0.8, sin(b) * r)
			var m1 := at + Vector3(cos(a) * r * 0.7, h * 0.8 + r * 0.45, sin(a) * r * 0.7)
			var m2 := at + Vector3(cos(b) * r * 0.7, h * 0.8 + r * 0.45, sin(b) * r * 0.7)
			var top := at + Vector3.UP * (h * 0.8 + r * 0.65)
			tri(e1, m1, m2, c.darkened(0.2), c, c, g)
			tri(e1, m2, e2, c.darkened(0.2), c, c.darkened(0.2), g)
			tri(m1, top, m2, c, c.lightened(0.2), c, g)
			tri(e1, e2, at + Vector3.UP * h * 0.72, c.darkened(0.45), c.darkened(0.45), c.darkened(0.6), g * 0.6)

	func ring(n: int, r: float, f: Callable) -> void:
		for i in n:
			var a := TAU * i / n + rng.randf_range(-0.25, 0.25)
			f.call(a, Vector3(cos(a), 0, sin(a)) * r * rng.randf_range(0.6, 1.1), i)

	func leafy(r: float, h: float, n: int, c: Color) -> void:       # a dome of leaves
		for i in n:
			var a := rng.randf() * TAU
			var v := rng.randf()
			blade(Vector3(cos(a) * r * 0.5 * sqrt(v), h * (0.15 + 0.6 * (1.0 - v)), sin(a) * r * 0.5 * sqrt(v)), a, r * 0.85, r * 0.42, 0.25 + 0.5 * (1.0 - v), c.lerp(c.lightened(0.2), rng.randf()), 0.7)

	func build(form: String) -> void:
		match form:
			"tuft", "tuft_tall":
				var tall := 0.95 if form == "tuft_tall" else 0.42
				ring(11 if tall > 0.5 else 8, 0.05, func(a: float, at: Vector3, _i: int) -> void: blade(at, a, tall * rng.randf_range(0.8, 1.15), 0.035 if tall < 0.5 else 0.045, 0.86, leaf, 0.7))
				if tall < 0.5:
					ring(3, 0.09, func(_a: float, at: Vector3, _i: int) -> void:
						ball(at + Vector3.UP * 0.03, 0.055, fruit, 1.1)
						stem(at, at * 1.4 + Vector3.UP * 0.45, 0.008, leaf)
						ball(at * 1.4 + Vector3.UP * 0.47, 0.035, fruit.lightened(0.1), 0.8, 0.0, 5))
			"root":
				ring(9, 0.04, func(a: float, at: Vector3, _i: int) -> void:
					blade(at + Vector3.UP * 0.08, a, rng.randf_range(0.34, 0.5), 0.09, 0.75, leaf, 0.8))
				ring(3, 0.1, func(_a: float, at: Vector3, _i: int) -> void: ball(at + Vector3.UP * 0.03, 0.085, fruit, 0.9))
			"bigroot":
				ball(Vector3(0, 0.22, 0), 0.42, fruit, 0.8, 0.0, 8)
				ring(5, 0.42, func(a: float, at: Vector3, _i: int) -> void:
					stem(at * 0.6 + Vector3.UP * 0.25, at * 2.0 - Vector3.UP * 0.05, 0.11, fruit.darkened(0.15)))
				ring(9, 0.12, func(a: float, at: Vector3, _i: int) -> void: blade(at + Vector3.UP * 0.5, a, 0.75, 0.24, 0.7, leaf, 0.8))
			"grain":
				ring(13, 0.2, func(a: float, at: Vector3, _i: int) -> void:
					var top := at * 1.35 + Vector3.UP * rng.randf_range(0.7, 0.95)
					stem(at, top, 0.008, leaf)
					ball(top, 0.028, fruit, 3.2, 0.0, 5)
					blade(at + Vector3.UP * 0.15, a, 0.35, 0.03, 0.7, leaf, 0.9))
			"herb", "herb_tall":
				var tall := 1.7 if form == "herb_tall" else 1.0
				ring(9, 0.1, func(a: float, at: Vector3, _i: int) -> void:
					var top := at * 1.8 + Vector3.UP * rng.randf_range(0.26, 0.4) * tall
					stem(at * 0.4, top, 0.007, leaf.darkened(0.2))
					for k in 4:
						blade((at * 0.4).lerp(top, 0.3 + 0.2 * k), a + k * 2.1, 0.12, 0.06, 0.45, leaf, 0.6)
					ball(top, 0.024, fruit, 1.5, 0.0, 4))
			"flower":
				ring(6, 0.1, func(a: float, at: Vector3, _i: int) -> void: blade(at * 0.5, a, 0.26, 0.07, 0.35, leaf, 0.7))
				ring(5, 0.13, func(_a: float, at: Vector3, _i: int) -> void:
					var top := at * 1.5 + Vector3.UP * rng.randf_range(0.25, 0.42)
					stem(at * 0.4, top, 0.008, leaf)
					bloom(top, 0.075, 9, fruit, Color(0.95, 0.75, 0.2)))
			"crocus":
				ring(8, 0.06, func(a: float, at: Vector3, _i: int) -> void: blade(at, a, 0.26, 0.02, 0.7, leaf, 0.7))
				ring(4, 0.11, func(a: float, at: Vector3, _i: int) -> void:
					var top := at * 1.2 + Vector3.UP * 0.2
					stem(at, top, 0.01, Color(0.85, 0.82, 0.9))
					for k in 6:
						blade(top, TAU * k / 6.0, 0.16, 0.08, 0.9, fruit.lightened(0.1 * (k % 2)), 0.1)
					for k in 3:
						stem(top + Vector3.UP * 0.05, top + Vector3(cos(TAU * k / 3.0) * 0.03, 0.19, sin(TAU * k / 3.0) * 0.03), 0.006, Color(1.0, 0.35, 0.05)))
			"rosette":
				ring(9, 0.05, func(a: float, at: Vector3, i: int) -> void: blade(at, a, rng.randf_range(0.36, 0.46), 0.22, 0.3 + 0.12 * (i % 2), leaf.lerp(fruit, 0.25 * (i % 2)), 0.6))
				ring(7, 0.03, func(a: float, at: Vector3, _i: int) -> void: blade(at + Vector3.UP * 0.05, a, 0.26, 0.19, 0.7, leaf.lerp(fruit, 0.6), 0.9))
				ball(Vector3(0, 0.13, 0), 0.12, fruit, 0.9)
			"bush", "shrub", "tree":
				var h: float = {"bush": 0.6, "shrub": 1.15, "tree": 2.1}[form]
				var r: float = {"bush": 0.5, "shrub": 0.6, "tree": 0.95}[form]
				if form == "bush":
					ring(5, 0.06, func(_a: float, at: Vector3, _i: int) -> void: stem(at, at * 4.0 + Vector3.UP * h * 0.6, 0.016, Color(0.36, 0.26, 0.18)))
				else:
					stem(Vector3.ZERO, Vector3(0.04, h * 0.7, 0.0), 0.05 * h, Color(0.4, 0.28, 0.18))
					stem(Vector3(0.02, h * 0.4, 0), Vector3(0.3 * r, h * 0.8, 0.15), 0.025 * h, Color(0.4, 0.28, 0.18))
				var lift := 0.0 if form == "bush" else h * 0.55
				for i in (34 if form == "bush" else 62):
					var a := rng.randf() * TAU
					var v := rng.randf_range(0.0, 1.0)
					var at := Vector3(cos(a) * r * 0.6 * v, lift + h * (0.12 + 0.5 * (1.0 - v * v) * rng.randf_range(0.25 if form != "bush" else 0.6, 1.0)), sin(a) * r * 0.6 * v)
					blade(at, a, r * 0.66, r * 0.42, 0.3 + 0.4 * (1.0 - v), leaf.lerp(leaf.lightened(0.25), rng.randf()), 0.7)
				for i in (14 if form == "bush" else 11):
					var a := rng.randf() * TAU
					var v := rng.randf_range(0.35, 1.0)
					ball(Vector3(cos(a) * r * 0.95 * v, lift + h * (0.2 + 0.52 * (1.0 - v * v)), sin(a) * r * 0.95 * v), {"bush": 0.045, "shrub": 0.05, "tree": 0.11}[form], fruit, 1.1, glow, 5)
			"creeper":
				ring(12, 0.28, func(a: float, at: Vector3, _i: int) -> void:
					for k in 3:
						blade(at + Vector3.UP * 0.05, a + (k - 1) * 0.7, 0.15, 0.1, 0.3, leaf, 0.5))
				ring(8, 0.32, func(_a: float, at: Vector3, _i: int) -> void: ball(at + Vector3.UP * 0.07, 0.045, fruit, 1.25))
			"stalk":
				ring(4, 0.16, func(a: float, at: Vector3, _i: int) -> void:
					var top := at * 1.1 + Vector3.UP * rng.randf_range(1.5, 1.85)
					stem(at, top, 0.022, leaf)
					for k in 5:
						blade(at.lerp(top, 0.15 + 0.16 * k), a + k * 2.4, 0.6, 0.075, 0.55, leaf, 1.1)
					ball(at.lerp(top, 0.55) + Vector3(cos(a), 0.4, sin(a)) * 0.08, 0.055, fruit, 2.4)
					ball(top, 0.03, fruit.darkened(0.2), 3.0, 0.0, 4))
			"stalk_flower":
				ring(3, 0.18, func(a: float, at: Vector3, _i: int) -> void:
					var top := at * 1.3 + Vector3.UP * rng.randf_range(1.2, 1.6)
					stem(at, top, 0.02, leaf)
					for k in 4:
						blade(at.lerp(top, 0.2 + 0.18 * k), a + k * 2.4, 0.32, 0.17, 0.3, leaf, 0.7)
					bloom(top, 0.24, 13, fruit, Color(0.3, 0.18, 0.08), 0.35))
			"bell", "vine_bell":
				if form == "vine_bell":
					stem(Vector3.ZERO, Vector3(0.05, 1.3, 0), 0.03, Color(0.42, 0.32, 0.22))
				ring(6 if form == "bell" else 9, 0.1, func(a: float, at: Vector3, i: int) -> void:
					var top := at * 1.2 + Vector3.UP * (rng.randf_range(0.55, 0.8) if form == "bell" else 0.25 + 0.12 * i)
					var hang := top + Vector3(cos(a), -0.12, sin(a)) * 0.13
					if form == "bell":
						stem(at * 0.4, top, 0.01, leaf)
					stem(top, hang, 0.008, leaf)
					for k in 6:
						blade(hang, TAU * k / 6.0, 0.1, 0.075, -0.75, fruit.lightened(0.08 * (k % 2)), 0.0, 0.25)
					blade(at, a, 0.36, 0.13, 0.5, leaf, 0.7))
			"vine", "vine_small":
				var h := 1.45 if form == "vine" else 0.7
				stem(Vector3.ZERO, Vector3(0, h, 0), 0.02, Color(0.42, 0.3, 0.2) if form == "vine" else leaf.darkened(0.2))
				for i in 20:
					var u := i / 20.0
					var a := u * 15.0
					var at := Vector3(cos(a) * 0.08, 0.12 + u * h * 0.88, sin(a) * 0.08)
					blade(at, a, 0.3 if form == "vine" else 0.2, 0.17 if form == "vine" else 0.09, 0.3, leaf.lerp(leaf.lightened(0.2), rng.randf()), 0.8)
					if i % 2 == 0:
						var b := at + Vector3(cos(a + 1.2), -0.35, sin(a + 1.2)) * 0.15
						if form == "vine":
							ball(b, 0.062, fruit, 1.0, glow, 6)
						else:
							ball(b, 0.024, fruit, 3.0, glow, 5)
			"gourd":
				ring(7, 0.45, func(a: float, at: Vector3, _i: int) -> void:
					blade(at * 0.6 + Vector3.UP * 0.06, a, 0.45, 0.36, 0.45, leaf, 0.8)
					stem(Vector3(0, 0.05, 0), at + Vector3.UP * 0.05, 0.015, leaf.darkened(0.2)))
				ball(Vector3(0.12, 0.2, 0.05), 0.3, fruit, 0.78, glow, 9)
				stem(Vector3(0.12, 0.4, 0.05), Vector3(0.16, 0.52, 0.08), 0.03, leaf.darkened(0.3))
			"lotus":
				ring(5, 0.3, func(a: float, at: Vector3, _i: int) -> void:
					stem(at * 0.5, at + Vector3.UP * 0.22, 0.012, leaf)
					bloom(at + Vector3.UP * 0.22, 0.24, 10, leaf, leaf.lightened(0.2), 0.08))
				stem(Vector3.ZERO, Vector3(0, 0.5, 0), 0.014, leaf)
				bloom(Vector3(0, 0.5, 0), 0.2, 8, fruit, Color(0.98, 0.85, 0.4), 0.9)
				bloom(Vector3(0, 0.5, 0), 0.15, 6, fruit.lightened(0.2), Color(0.98, 0.85, 0.4), 1.5)
			"shroom":
				ring(6, 0.17, func(_a: float, at: Vector3, i: int) -> void: cap(at, rng.randf_range(0.07, 0.15), rng.randf_range(0.14, 0.34), fruit.lerp(leaf, 0.25 * (i % 2)), glow))
			"truffle":
				ring(7, 0.2, func(a: float, at: Vector3, _i: int) -> void: blade(at, a, 0.24, 0.12, 0.12, leaf, 0.3))
				ring(3, 0.09, func(_a: float, at: Vector3, _i: int) -> void: ball(at + Vector3.UP * 0.04, 0.09, fruit, 0.8))
			"fern":
				ring(9, 0.05, func(a: float, at: Vector3, _i: int) -> void:
					var l := rng.randf_range(0.6, 0.85)
					for k in 6:
						var q := at + Vector3(cos(a), 0, sin(a)) * l * 0.09 * k + Vector3.UP * (0.12 * k)
						for s: float in [-1.0, 1.0]:
							blade(q, a + s * 1.1, 0.16 - 0.015 * k, 0.03, 0.4, leaf, 0.5))
				for i in 5:
					var a := TAU * i / 5.0
					bloom(Vector3(cos(a) * 0.16, 0.85, sin(a) * 0.16), 0.07, 8, fruit, fruit, 0.2, glow)
					stem(Vector3.ZERO, Vector3(cos(a) * 0.16, 0.85, sin(a) * 0.16), 0.008, leaf)
			"cactus":
				ring(6, 0.1, func(a: float, at: Vector3, _i: int) -> void:
					var top := at * 4.2 + Vector3.UP * rng.randf_range(0.7, 1.1)
					var mid := at * 1.4 + Vector3.UP * 0.65
					stem(at * 0.5, mid, 0.05, leaf)
					stem(mid, top, 0.045, leaf.lightened(0.1))
					ball(top, 0.1, fruit, 1.25, 0.25, 6)
					for k in 5:
						blade(top + Vector3.UP * 0.02 * k, a + k * 1.3, 0.13, 0.05, 0.6, leaf.lightened(0.3), 0.2))
			_:                                 # a big blossom
				ring(7, 0.08, func(a: float, at: Vector3, _i: int) -> void: blade(at, a, 0.36, 0.11, 0.45, leaf, 0.7))
				ring(3, 0.12, func(_a: float, at: Vector3, i: int) -> void:
					var top := at * 1.6 + Vector3.UP * (0.4 + 0.14 * i)
					stem(at * 0.4, top, 0.014, leaf)
					bloom(top, 0.19, 9, fruit, Color(1.0, 0.97, 0.85), 0.55, glow)
					bloom(top + Vector3.UP * 0.02, 0.12, 7, fruit.lightened(0.25), Color(1.0, 0.97, 0.85), 1.1, glow))
