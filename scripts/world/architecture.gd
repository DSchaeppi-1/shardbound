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
## "counterweight" (Skyforge Collective): everything hangs, and something heavy
## hangs opposite.
##   works   - riveted foundry: saw-tooth or canvas roof, chimneys, weighted door
##   crane   - low works under a mast whose beam carries a workshop on ropes and
##             an iron weight on the other end; its storm horn points at the one
##             place in the sky where the Sundering began
##   gantry  - open casting yard with a crucible slung between two frames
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
	var flat := lift - 1.0 < FLAT
	var kind := ""
	var top := 0.0
	match str(cfg["style"]):
		"plumb":
			kind = "spire"
			if size.x >= HALL_MIN_WIDTH and rng.randf() < float(cfg["hall_chance"]):
				kind = "hall"
			elif flat and rng.randf() < float(cfg["sundial_chance"]):
				kind = "sundial"
			match kind:
				"hall": top = _hall(body, cfg, size, lift, rng)
				"sundial": top = _sundial(body, size, lift)
				_: top = _spire(body, cfg, size, lift, tower_height(cfg, floors), rng)
		"counterweight":
			kind = "works"
			if rng.randf() < float(cfg["crane_chance"]):
				kind = "crane"
			elif flat and size.x >= 9.0 and rng.randf() < float(cfg["gantry_chance"]):
				kind = "gantry"
			match kind:
				"crane": top = _crane(body, cfg, size, lift, tower_height(cfg, floors), rng)
				"gantry": top = _gantry(body, size, lift, rng)
				_: top = _works(body, cfg, size, lift, lift + rng.randf_range(5.5, 9.5), rng)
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
		var far := float(cfg.get("detail_range", {}).get(id[0], DETAIL_RANGE.get(id[0], 0.0)))
		if far > 0.0:
			_streamer.set_range(mmi, far)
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
	var y := _street_y(body, size, lift)
	_part(body, "box", "slate", Vector3(0, y + 1.6, size.y * 0.5), Vector3(1.5, 3.2, 0.16))
	_part(body, "box", "brass", Vector3(0, y + 3.3, size.y * 0.5 + 0.05), Vector3(1.9, 0.18, 0.3))


## Local height of the ground just outside the front wall.
func _street_y(body: Node3D, size: Vector2, lift: float) -> float:
	var c: Vector3 = _origin + body.transform * Vector3(0, 0, size.y * 0.5 + 0.5)
	return clampf(GameData.height(c.x, c.z) - _origin.y - body.position.y, 0.0, lift)


# ------------------------------------------------------------------ counterweight

func _works(body: Node3D, cfg: Dictionary, size: Vector2, lift: float, hgt: float, rng: RandomNumberGenerator) -> float:
	_wall(body, cfg, Vector3(size.x, hgt, size.y), Vector3.ZERO, rng)
	_part(body, "box", "steel", Vector3(0, hgt + 0.12, 0), Vector3(size.x + 0.3, 0.25, size.y + 0.3))
	_weighted_door(body, size, lift, hgt)
	var top := hgt
	if rng.randf() < 0.6:
		var n := maxi(2, roundi(size.x / 3.2))
		var pitch := size.x / n
		for i in n:
			_part(body, "saw", "steel", Vector3(-size.x * 0.5 + (i + 0.5) * pitch, hgt + 1.15, 0), Vector3(pitch, 1.9, size.y))
		top += 2.1
	else:
		# Sailcloth pitched on a pole and roped to the parapet.
		_part(body, "needle", "canvas", Vector3(0, hgt + 0.9, 0), Vector3(size.x * 0.92, 2.6, size.y * 0.92))
		_part(body, "rope", "steel", Vector3(0, hgt + 2.2, 0), Vector3(0.16, 4.4, 0.16))
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				_part(body, "rope", "steel", Vector3(sx * size.x * 0.45, hgt + 0.5, sz * size.y * 0.45), Vector3(0.12, 0.9, 0.12))
		top += 3.6
	for i in rng.randi_range(1, 2):
		var h := rng.randf_range(6.0, 11.0)
		var at := Vector3((0.32 if i == 0 else -0.3) * size.x, hgt, -size.y * 0.3)
		_part(body, "column", "steel", at + Vector3(0, h * 0.5, 0), Vector3(1.3, h, 1.3))
		_part(body, "cyl", "iron", at + Vector3(0, h - 0.4, 0), Vector3(1.4, 0.5, 1.4))
		_part(body, "cyl", "ember", at + Vector3(0, h + 0.02, 0), Vector3(0.95, 0.06, 0.95))
		top = maxf(top, hgt + h)
	return top


## A lifting door: plate, pulley beam, and the iron block that balances it.
func _weighted_door(body: Node3D, size: Vector2, lift: float, hgt: float) -> void:
	var y := _street_y(body, size, lift)
	var z := size.y * 0.5
	var beam := minf(y + 5.0, hgt - 0.3)
	_part(body, "box", "steel", Vector3(0, y + 1.7, z), Vector3(2.6, 3.4, 0.18))
	_part(body, "box", "iron", Vector3(0.6, beam, z + 0.35), Vector3(4.4, 0.25, 0.3))
	_part(body, "rope", "rope", Vector3(0, (beam + y + 3.4) * 0.5, z + 0.35), Vector3(0.08, maxf(beam - y - 3.4, 0.1), 0.08))
	_weight(body, Vector3(2.4, beam, z + 0.35), maxf(beam - y - 3.0, 0.5), Vector3(0.7, 1.0, 0.45))


## An iron block on a rope, hung `length` below `at`.
func _weight(body: Node3D, at: Vector3, length: float, size: Vector3) -> void:
	_part(body, "rope", "rope", at + Vector3(0, -length * 0.5, 0), Vector3(0.09, length, 0.09))
	_part(body, "box", "iron", at + Vector3(0, -length - size.y * 0.5, 0), size)
	_part(body, "box", "copper", at + Vector3(0, -length - size.y * 0.3, 0), Vector3(size.x * 1.04, size.y * 0.12, size.z * 1.04))


func _crane(body: Node3D, cfg: Dictionary, size: Vector2, lift: float, hgt: float, rng: RandomNumberGenerator) -> float:
	var base := lift + rng.randf_range(3.8, 6.0)
	_wall(body, cfg, Vector3(size.x, base, size.y), Vector3.ZERO, rng)
	_part(body, "box", "steel", Vector3(0, base + 0.12, 0), Vector3(size.x + 0.3, 0.25, size.y + 0.3))
	_weighted_door(body, size, lift, base)
	# The beam runs along the longer side and never leaves the lot.
	var along := size.x >= size.y
	var turn := Basis() if along else Basis(Vector3.UP, PI / 2.0)
	var reach := maxf(size.x, size.y) - 0.4
	var segs := maxi(3, roundi((hgt - base * 0.4) / 3.0))
	var mast_x := -reach * 0.14
	for i in segs:
		_turned(body, "lattice", "steel", turn, Vector3(mast_x, base + 0.25 + (i + 0.5) * 3.0, 0), Vector3(1.5, 3.0, 1.5))
	var beam := base + 0.25 + segs * 3.0
	_solid(body, Vector3(1.5, segs * 3.0, 1.5), turn * Vector3(mast_x, 0, 0) + Vector3(0, base, 0))
	var lay := turn * Basis(Vector3.BACK, PI / 2.0)          # lattice on its side
	var n := maxi(3, roundi(reach / 2.6))
	for i in n:
		_add(body, "lattice", "copper", Transform3D(lay * Basis.from_scale(Vector3(1.1, reach / n, 1.1)), turn * Vector3(-reach * 0.5 + (i + 0.5) * reach / n, beam + 0.55, 0)), Color.WHITE)
	_turned(body, "box", "copper", turn, Vector3(mast_x, beam + 0.6, 0), Vector3(2.0, 1.9, 2.0))
	# The load: a whole workshop on four ropes. When it hangs low the weight rides high.
	var cw := reach * 0.3
	var ch := cw * 0.95
	var room := beam - base - ch - 3.0
	var low := rng.randf_range(0.15, 0.85)
	var drop := 1.2 + maxf(room, 0.0) * low
	var lx := reach * 0.5 - cw * 0.5
	var floor_at := beam - drop - ch
	_wall(body, cfg, Vector3(cw, ch, cw), turn * Vector3(lx, 0, 0) + Vector3(0, floor_at, 0), rng)
	_turned(body, "box", "iron", turn, Vector3(lx, floor_at - 0.15, 0), Vector3(cw + 0.2, 0.3, cw + 0.2))
	_turned(body, "needle", "canvas", turn, Vector3(lx, floor_at + ch, 0), Vector3(cw + 0.3, minf(drop * 0.6, cw * 0.45), cw + 0.3))
	for sx in [-0.5, 0.5]:
		for sz in [-0.5, 0.5]:
			_strut(body, "rope", turn * Vector3(lx + sx * cw, 0, sz * cw) + Vector3(0, floor_at + ch, 0), turn * Vector3(lx + sx * cw * 0.3, 0, sz * 0.9) + Vector3(0, beam, 0), 0.09)
	var ws := reach * 0.16
	_weight(body, turn * Vector3(-reach * 0.5 + ws * 0.55, 0, 0) + Vector3(0, beam, 0), 1.0 + maxf(room, 0.0) * (1.0 - low), Vector3(ws, ws * 1.5, ws))
	_horn(body, cfg, turn * Vector3(mast_x, 0, 0) + Vector3(0, beam + 1.7, 0))
	return beam + 4.5


## The storm horn: a funnel on the mast head aimed at the crack in the sky.
func _horn(body: Node3D, cfg: Dictionary, at: Vector3) -> void:
	var dir := (body.transform.basis.inverse() * (sky_crack(cfg) - _origin - body.transform * at)).normalized()
	var b := Basis(Quaternion(Vector3.UP, dir))
	var xf := Transform3D(b * Basis.from_scale(Vector3(2.2, 2.8, 2.2)), at + dir * 1.5)
	_add(body, "horn", "copper", xf, Color.WHITE)
	body.set_meta("horn", xf)          # headless MultiMeshes cannot be read back (tests)
	_part(body, "ball", "iron", at, Vector3.ONE * 0.8)


## World point every storm horn of this style's guild is aimed at.
static func sky_crack(cfg: Dictionary) -> Vector3:
	for i in GameData.guilds.size():
		if is_same(style_of(GameData.guilds[i]["id"]), cfg):
			var c := GameData.district_center(i, GameData.ARENA_DIST)
			return Vector3(c.x, float(cfg["sky_crack_height"]), c.z)
	return Vector3(0, 1000, 0)


func _gantry(body: Node3D, size: Vector2, lift: float, rng: RandomNumberGenerator) -> float:
	var segs := rng.randi_range(3, 4)
	var hgt := lift + segs * 3.0
	var fx := size.x * 0.5 - 0.7
	var fz := size.y * 0.5 - 0.7
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			for i in segs:
				_part(body, "lattice", "steel", Vector3(sx * fx, lift + (i + 0.5) * 3.0, sz * fz), Vector3(1.0, 3.0, 1.0))
			_part(body, "box", "iron", Vector3(sx * fx, lift * 0.5, sz * fz), Vector3(1.4, lift + 0.5, 1.4))
			_solid(body, Vector3(1.2, hgt, 1.2), Vector3(sx * fx, 0, sz * fz))
		_part(body, "box", "steel", Vector3(sx * fx, hgt + 0.3, 0), Vector3(0.6, 0.6, size.y - 0.4))
	_part(body, "box", "copper", Vector3(0, hgt + 0.9, 0), Vector3(size.x - 0.2, 0.7, 0.9))
	# The crucible, brim-full, and the block that carries it.
	var cs := minf(size.x, size.y) * 0.3
	var cy := lift + rng.randf_range(2.6, 4.0)
	_part(body, "bucket", "iron", Vector3(cs * 0.2, cy + cs * 0.5, 0), Vector3(cs, cs, cs))
	_part(body, "cyl", "ember", Vector3(cs * 0.2, cy + cs * 0.94, 0), Vector3(cs * 0.86, 0.06, cs * 0.86))
	_solid(body, Vector3(cs * 0.8, cs, cs * 0.8), Vector3(cs * 0.2, cy, 0))
	for sx in [-0.45, 0.45]:
		_strut(body, "rope", Vector3(cs * (0.2 + sx), cy + cs, 0), Vector3(cs * 0.2 + sx * 0.6, hgt + 0.6, 0), 0.1)
	_weight(body, Vector3(-fx + 1.6, hgt + 0.6, 0), 1.4, Vector3(1.1, 1.7, 1.1))
	# Casting moulds cooling on the ground, one still bright.
	for i in 3:
		var m := Vector3(-size.x * 0.2 + i * size.x * 0.2, _street_y(body, size, lift) + 0.2, fz - 0.2)
		_part(body, "box", "iron", m, Vector3(1.3, 0.5, 0.8))
		if i == 1:
			_part(body, "box", "ember", m + Vector3(0, 0.24, 0), Vector3(1.0, 0.06, 0.5))
	return hgt + 1.3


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
	mi.set_instance_shader_parameter("mode", float(cfg["facade"]))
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


## A part turned about the building's upright axis (offset turned too).
func _turned(body: Node3D, mesh: String, mat: String, turn: Basis, at: Vector3, size: Vector3) -> void:
	_add(body, mesh, mat, Transform3D(turn * Basis.from_scale(size), turn * at), Color.WHITE)


## A thin round bar from a to b.
func _strut(body: Node3D, mat: String, a: Vector3, b: Vector3, thick: float) -> void:
	var b3 := Basis(Quaternion(Vector3.UP, (b - a).normalized()))
	_add(body, "rope", mat, Transform3D(b3 * Basis.from_scale(Vector3(thick, a.distance_to(b), thick)), (a + b) * 0.5), Color.WHITE)


func _add(body: Node3D, mesh: String, mat: String, local: Transform3D, c: Color) -> void:
	var k := mesh + "|" + mat
	if not _parts.has(k):
		_parts[k] = []
	_parts[k].append([body.transform * local, c])


func _mat(id: String, cfg: Dictionary) -> Material:
	var key := "%s|%s" % [cfg["style"], id]
	if _mats.has(key):
		return _mats[key]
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
		"copper", "steel":
			m.albedo_color = color(cfg, "wall" if id == "copper" else "steel")
			m.metallic = 0.5
			m.roughness = 0.5
		"iron":
			m.albedo_color = color(cfg, "iron")
			m.metallic = 0.4
			m.roughness = 0.65
		"rope", "canvas":
			m.albedo_color = color(cfg, id)
			m.roughness = 0.95
		"ember":
			m.albedo_color = Color(0.2, 0.05, 0.02)
			m.emission_enabled = true
			m.emission = Color(1.0, 0.42, 0.1)
			m.emission_energy_multiplier = 2.2
		"guild":
			m.vertex_color_use_as_albedo = true
			m.vertex_color_is_srgb = true
			m.roughness = 0.5
	_mats[key] = m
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
		"cord", "rope": m = _cylinder(0.5, 0.5, 6)
		"cyl": m = _cylinder(0.5, 0.5, 12)
		"bucket": m = _cylinder(0.5, 0.36, 16)
		"horn": m = _horn_mesh()
		"lattice": m = _lattice()
		"saw":
			var pm := PrismMesh.new()
			pm.left_to_right = 0.0
			m = pm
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


## One 1 x 1 x 1 bay of an open girder: four posts, a ring at the foot, one brace a side.
static func _lattice() -> ArrayMesh:
	var st := SurfaceTool.new()
	var bar := BoxMesh.new()
	var put := func(a: Vector3, b: Vector3, t: float) -> void:
		var basis := Basis(Quaternion(Vector3.UP, (b - a).normalized()))
		st.append_from(bar, 0, Transform3D(basis * Basis.from_scale(Vector3(t, a.distance_to(b), t)), (a + b) * 0.5))
	var c := [Vector3(-0.45, 0, -0.45), Vector3(0.45, 0, -0.45), Vector3(0.45, 0, 0.45), Vector3(-0.45, 0, 0.45)]
	for i in 4:
		var a: Vector3 = c[i]
		var b: Vector3 = c[(i + 1) % 4]
		put.call(a + Vector3.DOWN * 0.5, a + Vector3.UP * 0.5, 0.1)
		put.call(a + Vector3.DOWN * 0.47, b + Vector3.DOWN * 0.47, 0.06)
		put.call(a + Vector3.DOWN * 0.47, b + Vector3.UP * 0.47, 0.05)
	return st.commit()


## An open funnel along +y, wide at the top, visible from inside and out.
static func _horn_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring := [[0.10, -0.5], [0.14, 0.0], [0.26, 0.3], [0.5, 0.5]]
	var sides := 16
	for k in ring.size() - 1:
		for i in sides:
			var q: Array = []
			for e in [[k, i], [k, i + 1], [k + 1, i + 1], [k + 1, i]]:
				var a: float = TAU * e[1] / sides
				q.append(Vector3(cos(a) * ring[e[0]][0], ring[e[0]][1], sin(a) * ring[e[0]][0]))
			var nrm: Vector3 = (q[3] - q[0]).cross(q[1] - q[0]).normalized()
			for t in [0, 1, 2, 0, 2, 3]:
				st.set_normal(nrm)
				st.add_vertex(q[t])
			for t in [0, 2, 1, 0, 3, 2]:
				st.set_normal(-nrm)
				st.add_vertex(q[t])
	return st.commit()
