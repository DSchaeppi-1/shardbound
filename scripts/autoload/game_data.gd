extends Node
## Static game content (loaded from res://data/*.json) and the world-layout math
## every system shares: which guild district a point is in, and how high the
## ground is there. The height function is analytic, so creatures, scatter and
## streaming terrain all agree without ray casts.

const WORLD_RADIUS := 1400.0   # playable radius in metres
const PLAZA_RADIUS := 110.0    # flat neutral hub in the middle
const BORDER_WIDTH := 160.0    # mountains ring the world edge
const DISTRICT_COUNT := 10
const ARENA_DIST := 1050.0     # boss altars sit this far from the centre
const ARENA_RADIUS := 40.0     # flat arena floor around each altar
const ARENA_BLEND := 30.0      # terrain eases back to normal over this width

var guilds: Array = []
var species: Dictionary = {}
var creature_pools: Dictionary = {}    # M21: creatures.json "pools" (wilds, glassfallen)
var bosses: Dictionary = {}
var items: Dictionary = {}
var recipes: Array = []
var building: Dictionary = {}
var riftwalkers: Dictionary = {}
var quests: Array = []
var arenas: Dictionary = {}    # boss id -> hand-authored arena layout
var loot: Dictionary = {}      # boss loot tables
var _arena_sites: Array = []   # [Vector2 centre, float floor height] per district

var _noise := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _ridge := FastNoiseLite.new()
var world_seed := 1337


var mana_cfg: Dictionary = {}
var combat_cfg: Dictionary = {}       # M23: creature_combat.json (moves, abilities, synergy names)
var artifacts_cfg: Dictionary = {}
var lore_cfg: Dictionary = {}
var notes_cfg: Dictionary = {}      # explorer notes (data/explorer_notes.json)
var civic: Dictionary = {}          # each guild's temple, hall of government and square
var villages: Dictionary = {}       # planned guild towns: plots and footpaths
var architecture: Dictionary = {}   # per-guild city building styles


func _ready() -> void:
	mana_cfg = _load("mana.json")
	combat_cfg = _load("creature_combat.json")
	artifacts_cfg = _load("artifacts.json")
	lore_cfg = _load("lore.json")
	var dprops := _load("district_props.json")
	for gid in dprops.get("guilds", {}):
		if dprops["guilds"][gid].has("ground"):
			guild_ground[gid] = dprops["guilds"][gid]["ground"]
	notes_cfg = _load("explorer_notes.json")
	guilds = _load("guilds.json").get("guilds", [])
	var c := _load("creatures.json")
	species = c.get("species", {})
	bosses = c.get("bosses", {})
	creature_pools = c.get("pools", {})
	items = _load("items.json").get("items", {})
	recipes = _load("recipes.json").get("recipes", [])
	building = _load("building.json")
	architecture = _load("architecture.json")
	villages = _load("villages.json").get("villages", {})
	civic = _load("civic.json").get("towns", {})
	riftwalkers = _load("riftwalkers.json").get("riftwalkers", {})
	quests = _load("quests.json").get("quests", [])
	arenas = _load("arenas.json").get("arenas", {})
	loot = _load("loot.json")
	# Each guild's boss-summoning sigil is a key item.
	for g in guilds:
		var sig: String = bosses[g["boss"]]["summon_item"]
		items[sig] = {"name": g["name"] + " Sigil", "type": "key", "weight": 0.0}
		# First-kill trophy for every guardian.
		items[g["boss"] + "_trophy"] = {"name": "Trophy: " + bosses[g["boss"]]["name"], "type": "trophy", "weight": 1.0}
	set_seed(world_seed)


func set_seed(s: int) -> void:
	world_seed = s
	_noise.seed = s
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.0022
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = 5
	_detail.seed = s + 11
	_detail.frequency = 0.02
	_ridge.seed = s + 23
	_ridge.frequency = 0.004
	_ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_ridge.fractal_octaves = 4
	# Arena floors: sample the raw terrain once per altar site.
	_arena_sites.clear()
	for i in DISTRICT_COUNT:
		var a := (float(i) + 0.5) / DISTRICT_COUNT * TAU - PI
		var c := Vector2(cos(a), sin(a)) * ARENA_DIST
		_arena_sites.append([c, _terrain_height(c.x, c.y)])
	_build_rivers()


func _load(file: String) -> Dictionary:
	var f := FileAccess.open("res://data/" + file, FileAccess.READ)
	if f == null:
		push_error("Missing data file " + file)
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


## One explorer note by id; "closing" is the page earned by finding them all.
func explorer_note(id: String) -> Dictionary:
	if id == "closing":
		return notes_cfg.get("closing", {})
	for n: Dictionary in notes_cfg.get("notes", []):
		if n["id"] == id:
			return n
	return {}


# ---------------------------------------------------------------- districts

## Continuous district coordinate: integer part = district, fraction = position
## across the wedge (0..1).
func district_coord(x: float, z: float) -> float:
	var a := atan2(z, x) + PI           # 0..TAU
	return a / TAU * DISTRICT_COUNT


func district_index(x: float, z: float) -> int:
	if Vector2(x, z).length() < PLAZA_RADIUS:
		return -1
	return int(district_coord(x, z)) % DISTRICT_COUNT


func guild_at(x: float, z: float) -> Dictionary:
	var i := district_index(x, z)
	return {} if i < 0 else guilds[i]


## Centre of a district at a given distance from the world origin.
func district_center(i: int, dist: float = 650.0) -> Vector3:
	var a := (float(i) + 0.5) / DISTRICT_COUNT * TAU - PI
	var p := Vector3(cos(a) * dist, 0.0, sin(a) * dist)
	p.y = height(p.x, p.z)
	return p


## Blend of a numeric guild property, smoothed across wedge borders so the
## landscape never has a cliff where two districts meet.
func blended(x: float, z: float, key: String) -> float:
	var dc := district_coord(x, z)
	var i := int(dc) % DISTRICT_COUNT
	var frac := dc - floorf(dc)
	var here := float(guilds[i][key])
	var other_i := (i + 1) % DISTRICT_COUNT if frac > 0.5 else (i + DISTRICT_COUNT - 1) % DISTRICT_COUNT
	var other := float(guilds[other_i][key])
	var edge := 1.0 - absf(frac - 0.5) * 2.0          # 0 at centre, 1 at border
	var w := smoothstep(0.6, 1.0, edge) * 0.5
	return lerpf(here, other, w)


func is_city(x: float, z: float) -> bool:
	var g := guild_at(x, z)
	return not g.is_empty() and g["biome"] == "city"


# ---------------------------------------------------------------- terrain

## Ground height, with each boss arena flattened to one level.
func height(x: float, z: float) -> float:
	var h := _terrain_height(x, z)
	var r := Vector2(x, z).length()
	if absf(r - ARENA_DIST) > ARENA_RADIUS + ARENA_BLEND:
		return h
	for site: Array in _arena_sites:
		var d := Vector2(x, z).distance_to(site[0])
		if d < ARENA_RADIUS + ARENA_BLEND:
			return lerpf(float(site[1]), h, smoothstep(ARENA_RADIUS, ARENA_RADIUS + ARENA_BLEND, d))
	return h


## Index of the boss arena containing (x, z) (with extra margin), or -1.
func arena_at(x: float, z: float, margin: float = 0.0) -> int:
	if absf(Vector2(x, z).length() - ARENA_DIST) > ARENA_RADIUS + margin:
		return -1
	for i in _arena_sites.size():
		if Vector2(x, z).distance_to(_arena_sites[i][0]) < ARENA_RADIUS + margin:
			return i
	return -1


func _terrain_height(x: float, z: float) -> float:
	var r := Vector2(x, z).length()
	var amp := blended(x, z, "height_amp")
	var base := _noise.get_noise_2d(x, z) * amp
	base += _ridge.get_noise_2d(x, z) * amp * 0.35
	base += _detail.get_noise_2d(x, z) * 0.6
	# Cities sit on terraces.
	var cityness := 1.0 - clampf(blended(x, z, "tree_density") * 3.0, 0.0, 1.0)
	cityness *= clampf(blended(x, z, "building_density") * 1.5, 0.0, 1.0)
	base = lerpf(base, snappedf(base, 4.0), cityness * 0.85)
	# Flat plaza in the centre, blended outwards.
	var plaza := smoothstep(PLAZA_RADIUS, PLAZA_RADIUS * 1.8, r)
	base = lerpf(2.0, base, plaza)
	# Mountain wall at the edge of the world.
	var edge := smoothstep(WORLD_RADIUS - BORDER_WIDTH, WORLD_RADIUS, r)
	base += edge * edge * 180.0
	if not _rivers.is_empty():
		base = _carve_river(x, z, base)
	return base


func normal_at(x: float, z: float) -> Vector3:
	var e := 0.75
	var hx := height(x + e, z) - height(x - e, z)
	var hz := height(x, z + e) - height(x, z - e)
	return Vector3(-hx, 2.0 * e, -hz).normalized()


## The element the land radiates at (x, z): "verdance", "gloom", "ember" or "aether".
func element_at(x: float, z: float) -> String:
	var g := guild_at(x, z)
	var biome := "plaza" if g.is_empty() else str(g["biome"])
	var els: Dictionary = mana_cfg.get("elements", {})
	for e in els:
		if (els[e].get("biomes", []) as Array).has(biome):
			return e
	return "aether"


func element_color(e: String) -> Color:
	var c: Array = mana_cfg.get("elements", {}).get(e, {}).get("color", [0.6, 0.8, 1.0])
	return Color(c[0], c[1], c[2])


func mana_cost(action: String) -> float:
	return float(mana_cfg.get("costs", {}).get(action, 10.0)) * GameState.walker_bonus("spell_cost")


## Terrain texture layer for the splat shader (vertex alpha): 0 volcanic
## stony ash, 1/3 grass, 2/3 cobbled city / central plaza, 1 swamp mud.
func ground_layer(x: float, z: float) -> float:
	var g := guild_at(x, z)
	if g.is_empty():
		return 2.0 / 3.0 if x * x + z * z < 70.0 * 70.0 else 1.0 / 3.0
	match g["biome"]:
		"city": return 2.0 / 3.0
		"swamp": return 1.0
		"volcanic": return 0.0
	return 1.0 / 3.0


var guild_ground: Dictionary = {}   # guild id -> {tint, mix} (M19, data/district_props.json); loaded at start, read on workers


func ground_color(x: float, z: float) -> Color:
	var g := guild_at(x, z)
	if g.is_empty():
		return Color(0.42, 0.40, 0.37) if x * x + z * z < 70.0 * 70.0 else Color(0.28, 0.42, 0.18)
	var t: Array = g["tint"]
	var base := Color(t[0], t[1], t[2])
	var c := base
	match g["biome"]:
		"city": c = base.darkened(0.35).lerp(Color(0.5, 0.5, 0.5), 0.5)
		"jungle": c = Color(0.18, 0.42, 0.14).lerp(base, 0.25)
		"swamp": c = Color(0.22, 0.26, 0.16).lerp(base, 0.25)
		"volcanic": c = Color(0.25, 0.18, 0.15).lerp(base, 0.2)
	var gg: Dictionary = guild_ground.get(g["id"], {})
	if not gg.is_empty():
		var gt: Array = gg["tint"]
		c = c.lerp(Color(gt[0], gt[1], gt[2]), float(gg.get("mix", 0.3)))
	return c


# ---------------------------------------------------------------- items

func guild_name(id: String) -> String:
	for g in guilds:
		if g["id"] == id:
			return str(g["name"])
	return id


func item_name(id: String) -> String:
	return items.get(id, {}).get("name", id.capitalize())


func recipe_for(id: String) -> Dictionary:
	for r in recipes:
		if r["out"] == id:
			return r
	return {}


func xp_for_level(level: int) -> int:
	return int(100.0 * pow(level, 1.6))


# ------------------------------------------------------------------ water / lava

var _water: Dictionary = {}


func water_def(biome: String) -> Dictionary:
	if _water.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/water.json"))
		_water = d if d is Dictionary else {"_": {}}
	return _water.get(biome, {})


## Surface fluid at (x, z): {} when none, else {kind, level, ...} (by the district's biome).
func fluid_at(x: float, z: float) -> Dictionary:
	if not _rivers.is_empty():
		var rv := river_at(x, z)
		if not rv.is_empty() and float(rv["dist"]) < float(rv["width"]) * 0.5 and height(x, z) < float(rv["level"]):
			return {"kind": "water", "level": rv["level"], "river": true, "color": rv["color"]}
	var g := guild_at(x, z)
	if g.is_empty():
		return {}
	var w := water_def(str(g["biome"]))
	if w.is_empty() or height(x, z) >= float(w["level"]):
		return {}
	return w


# ------------------------------------------------------------------ surfaces (footsteps)

const SURFACE_BY_BIOME := {"jungle": "grass", "swamp": "grass", "plaza": "stone", "city": "stone", "volcanic": "sand"}


## What a foot at (x, y, z) stands on: water | snow | grass | stone | sand.
## (Structures report "wood" from the caller, which knows its floor collider.)
func surface_at(x: float, z: float, y: float = INF) -> String:
	var f := fluid_at(x, z)
	if not f.is_empty() and (y == INF or y < float(f["level"]) + 0.4):
		return "water" if f["kind"] == "water" else "sand"
	if height(x, z) > 118.0:
		return "snow"
	var g := guild_at(x, z)
	return SURFACE_BY_BIOME.get("plaza" if g.is_empty() else str(g["biome"]), "grass")


# ------------------------------------------------------------------ rivers

const RIVER_CELL := 40.0
var rivers: Array = []            # [{points: PackedVector2Array, levels: PackedFloat32Array, width, depth, color}]
var _rivers: Array = []           # non-empty once built (carving switch)
var _river_grid: Dictionary = {}  # Vector2i -> Array of [river index, segment index]


func _build_rivers() -> void:
	rivers.clear()
	_rivers.clear()
	_river_grid.clear()
	var cfg := _load("rivers.json")
	if cfg.is_empty() or guilds.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed * 7 + 3
	var half := PI / DISTRICT_COUNT
	for gi in guilds.size():
		var b: Dictionary = cfg.get("biomes", {}).get(str(guilds[gi]["biome"]), {})
		for k in int(b.get("count", 0)):
			var a0 := (float(gi) + 0.5) / DISTRICT_COUNT * TAU - PI + half * float(cfg.get("offset", 0.38)) * (1.0 if k % 2 == 0 else -1.0)
			var radial := Vector2(cos(a0), sin(a0))
			var side := Vector2(-radial.y, radial.x)
			var phase := rng.randf() * TAU
			var amp := float(b.get("meander", 40.0))
			var pts := PackedVector2Array()
			var lv := PackedFloat32Array()
			var level := INF
			var r := float(cfg.get("r0", 240.0))
			while r <= float(cfg.get("r1", 880.0)):
				var p := radial * r + side * (sin(r * 0.011 + phase) * amp + sin(r * 0.029 + phase * 2.0) * amp * 0.25)
				# Water falls monotonically downstream, kept below the raw banks.
				level = minf(level, _terrain_height(p.x, p.y) - 0.9)
				pts.append(p)
				lv.append(level)
				r += float(cfg.get("step", 18.0))
			var c: Array = b.get("color", [0.12, 0.34, 0.32])
			rivers.append({"points": pts, "levels": lv, "width": float(b.get("width", 10.0)), "depth": float(b.get("depth", 2.5)), "color": c})
	for ri in rivers.size():
		var rv: Dictionary = rivers[ri]
		var pts: PackedVector2Array = rv["points"]
		var reach := float(rv["width"]) * 1.7
		for si in pts.size() - 1:
			var lo := Vector2(minf(pts[si].x, pts[si + 1].x), minf(pts[si].y, pts[si + 1].y)) - Vector2.ONE * reach
			var hi := Vector2(maxf(pts[si].x, pts[si + 1].x), maxf(pts[si].y, pts[si + 1].y)) + Vector2.ONE * reach
			for cx in range(floori(lo.x / RIVER_CELL), floori(hi.x / RIVER_CELL) + 1):
				for cz in range(floori(lo.y / RIVER_CELL), floori(hi.y / RIVER_CELL) + 1):
					var key := Vector2i(cx, cz)
					if not _river_grid.has(key):
						_river_grid[key] = []
					_river_grid[key].append([ri, si])
	_rivers = rivers


## Nearest river at (x, z) within its bank reach: {dist, level, width, depth, river, t} or {}.
func river_at(x: float, z: float) -> Dictionary:
	var cell: Array = _river_grid.get(Vector2i(floori(x / RIVER_CELL), floori(z / RIVER_CELL)), [])
	if cell.is_empty():
		return {}
	var p := Vector2(x, z)
	var best := {}
	var best_d := INF
	for e: Array in cell:
		var rv: Dictionary = rivers[e[0]]
		var pts: PackedVector2Array = rv["points"]
		var a := pts[e[1]]
		var b := pts[e[1] + 1]
		var ab := b - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		var d := p.distance_to(a + ab * t)
		if d < best_d and d < float(rv["width"]) * 1.7:
			best_d = d
			var lv: PackedFloat32Array = rv["levels"]
			best = {"dist": d, "level": lerpf(lv[e[1]], lv[e[1] + 1], t), "width": rv["width"], "depth": rv["depth"], "river": e[0], "seg": e[1], "color": rv["color"]}
	return best


## Lower the terrain into a river channel: parabolic bed under the water,
## banks easing back to the raw terrain. Never raises terrain.
func _carve_river(x: float, z: float, raw: float) -> float:
	var rv := river_at(x, z)
	if rv.is_empty():
		return raw
	var half := float(rv["width"]) * 0.5
	var d := float(rv["dist"])
	var level := float(rv["level"])
	var bed := level - float(rv["depth"])
	var channel := bed + float(rv["depth"]) * pow(clampf(d / half, 0.0, 1.0), 2.0) + 0.4 * smoothstep(half, half * 1.2, d)
	var carved := lerpf(channel, raw, smoothstep(half, half * 3.4, d))
	return minf(raw, carved)


## M23: a creature move / ability definition (data/creature_combat.json).
func move_def(id: String) -> Dictionary:
	return combat_cfg.get("moves", {}).get(id, {})


func ability_def(id: String) -> Dictionary:
	return combat_cfg.get("abilities", {}).get(id, {})
