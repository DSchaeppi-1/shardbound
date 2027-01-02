extends Node
## Static game content (loaded from res://data/*.json) and the world-layout math
## every system shares: which guild district a point is in, and how high the
## ground is there. The height function is analytic, so creatures, scatter and
## streaming terrain all agree without ray casts.

const WORLD_RADIUS := 5600.0   # playable radius in metres (M24: was 1400, owner asked for 4x the width)
const PLAZA_RADIUS := 110.0    # flat neutral hub in the middle
const BORDER_WIDTH := 420.0    # mountains ring the world edge
const DISTRICT_COUNT := 10
# M24 wide world: each guild town is moved straight outward to TOWN_RING (its
# data is translated once at load, see town_shift); the guild's territory is a
# disc round the town, and wilderness fills everything else.
const TOWN_RING := 3000.0
const OLD_TOWN_R := 200.0      # where the towns stood before (the data is still written there)
const TERRITORY_R := 560.0
const TERRITORY_BLEND := 260.0 # terrain eases from guild land into the wilds over this width
const SITE_SCALE := 0.5        # old wedge sites (springs, ruins, altars) -> metres beyond the town
const ARENA_DIST := TOWN_RING + (1050.0 - OLD_TOWN_R) * SITE_SCALE   # boss altars, at the territory's outer edge
const ARENA_RADIUS := 40.0     # flat arena floor around each altar
const ARENA_BLEND := 30.0      # terrain eases back to normal over this width

var guilds: Array = []
var species: Dictionary = {}
var creature_pools: Dictionary = {}    # M21: creatures.json "pools" (wilds, glassfallen)
var bosses: Dictionary = {}
var items: Dictionary = {}
var recipes: Array = []
var armor_sets: Dictionary = {}      # equipment.json "sets": guild armor set -> its bonus
var _recipe_of: Dictionary = {}
var magic_schools: Dictionary = {}
var spells: Dictionary = {}          # data/magic.json: the walker's own magic (guild spells: spells.json)
var building: Dictionary = {}
var riftwalkers: Dictionary = {}
var quests: Array = []
var arenas: Dictionary = {}    # boss id -> hand-authored arena layout
var loot: Dictionary = {}      # boss loot tables
var _arena_sites: Array = []   # [Vector2 centre, float floor height] per district
var _arena_r_min := 0.0
var _arena_r_max := 0.0

var _noise := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _ridge := FastNoiseLite.new()
var world_seed := 1337


var mana_cfg: Dictionary = {}
var combat_cfg: Dictionary = {}       # M23: creature_combat.json (moves, abilities, synergy names)
var bandit_cfg: Dictionary = {}       # M24: bandits.json
var bandits: Dictionary = {}          # M24: bandit role id -> Creature-shaped definition
var artifacts_cfg: Dictionary = {}
var lore_cfg: Dictionary = {}
var notes_cfg: Dictionary = {}      # explorer notes (data/explorer_notes.json)
var civic: Dictionary = {}          # each guild's temple, hall of government and square
var villages: Dictionary = {}       # planned guild towns: plots and footpaths
var rooms: Dictionary = {}          # rooms.json "towns" (shifted to the towns' new places)
var town_shift: Dictionary = {}     # M24: guild id -> Vector2 added to every town coordinate
var town_centres: Array = []        # M24: Vector2 per district index (new place)
var wilds: Dictionary = {}          # M24: data/wilds.json
var architecture: Dictionary = {}   # per-guild city building styles


func _ready() -> void:
	mana_cfg = _load("mana.json")
	combat_cfg = _load("creature_combat.json")
	bandit_cfg = _load("bandits.json")
	for rid in bandit_cfg.get("roles", {}):
		var r: Dictionary = bandit_cfg["roles"][rid]
		# A Creature-shaped definition: humanoid, aggressive, never tamed.
		bandits[rid] = {"name": r["name"], "body": "biped", "size": float(r.get("size", 1.0)), "hp": r["hp"], "damage": r["damage"],
			"speed": r["speed"], "torpor": 1000000, "temperament": "aggressive", "diet": "carnivore", "active": "any",
			"moves": r.get("moves", ["slash"]), "ability": r.get("ability", ""), "bandit": true, "role": rid, "carry": 110, "synergy": {"carry": 1.1},
			"harvest": {"hide": 1, "fiber": 2, "flint": 1}, "color": [0.5, 0.4, 0.32], "accent": [0.3, 0.2, 0.15],
			"shape": {"pitch": 0.05, "girth": 0.8, "chest": 1.0, "head": 0.8, "snout": 0.2, "tail": 0.0, "legs": 1.0, "arm_len": 1.0}}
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
	armor_sets = load("res://scripts/items/smithing.gd").merge(items, recipes)
	load("res://scripts/items/kitchen.gd").merge(items, recipes)
	for r: Dictionary in recipes:
		_recipe_of[r["out"]] = r
	spells = _load("magic.json").get("spells", {})
	magic_schools = _load("magic.json").get("schools", {})
	for sid: String in spells:
		spells[sid]["id"] = sid
	building = _load("building.json")
	architecture = _load("architecture.json")
	_compute_town_shifts()
	villages = _load("villages.json").get("villages", {})
	for gid in villages:
		shift_town_data(gid, villages[gid])
	civic = _load("civic.json").get("towns", {})
	for gid in civic:
		shift_town_data(gid, civic[gid])
	rooms = _load("rooms.json").get("towns", {})
	for gid in rooms:
		shift_town_data(gid, rooms[gid])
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
	_arena_r_min = INF
	_arena_r_max = -INF
	_setup_wild_noise(s)
	for i in DISTRICT_COUNT:
		var c3 := altar_site(i)
		var c := Vector2(c3.x, c3.z)
		_arena_sites.append([c, _terrain_height(c.x, c.y)])
		_arena_r_min = minf(_arena_r_min, c.length())
		_arena_r_max = maxf(_arena_r_max, c.length())
	_build_rivers()
	_plan_keep()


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


## Guild district at (x, z): -1 on the plaza and (M24) in the wilds between territories.
func district_index(x: float, z: float) -> int:
	if Vector2(x, z).length() < PLAZA_RADIUS:
		return -1
	var i := int(district_coord(x, z)) % DISTRICT_COUNT
	if not town_centres.is_empty() and territory_dist(i, x, z) > TERRITORY_R:
		return -1
	return i


## The guild dictionary at (x, z); in the wilds a wild-region dictionary
## (same keys, "wild": true); {} on the central plaza.
func guild_at(x: float, z: float) -> Dictionary:
	if x * x + z * z < PLAZA_RADIUS * PLAZA_RADIUS:
		return {}
	var i := int(district_coord(x, z)) % DISTRICT_COUNT
	if town_centres.is_empty() or territory_dist(i, x, z) <= TERRITORY_R:
		return guilds[i]
	var w := wild_at(x, z)
	return w if not w.is_empty() else guilds[i]


## True in the wilds (not plaza, not a guild's territory).
func is_wild(x: float, z: float) -> bool:
	return guild_at(x, z).get("wild", false)


## Centre of a district at a given distance from the world origin.
## Point of district i: its town centre, or (M24) where a site that stood
## `dist` metres out along the old wedge now belongs (see site()).
func district_center(i: int, dist: float = 650.0) -> Vector3:
	if town_centres.is_empty():
		var a := (float(i) + 0.5) / DISTRICT_COUNT * TAU - PI
		var p := Vector3(cos(a) * dist, 0.0, sin(a) * dist)
		p.y = height(p.x, p.z)
		return p
	return site(i, maxf(dist, OLD_TOWN_R))


## Blend of a numeric guild property, smoothed across wedge borders so the
## landscape never has a cliff where two districts meet.
func blended(x: float, z: float, key: String) -> float:
	var g: Dictionary = guilds[int(district_coord(x, z)) % DISTRICT_COUNT]
	if town_centres.is_empty():
		return float(g[key])
	# M24: guild land eases into the wilds; wild regions ease into the
	# mountain value along their edges (so neighbouring cells always meet).
	return _blend_ws(g, _wild_sample(x, z), key)


func is_city(x: float, z: float) -> bool:
	var g := guild_at(x, z)
	return not g.is_empty() and g["biome"] == "city"


# ---------------------------------------------------------------- terrain

## Ground height, with each boss arena flattened to one level.
func height(x: float, z: float) -> float:
	var h := _terrain_height(x, z)
	if keep_r > 0.0:
		var kd := Vector2(x, z).distance_to(keep_xz)
		if kd < keep_r + KEEP_BLEND:
			h = lerpf(keep_floor, h, smoothstep(keep_r, keep_r + KEEP_BLEND, kd))
	var r := Vector2(x, z).length()
	if r < _arena_r_min - ARENA_RADIUS - ARENA_BLEND or r > _arena_r_max + ARENA_RADIUS + ARENA_BLEND:
		return h
	for site: Array in _arena_sites:
		var d := Vector2(x, z).distance_to(site[0])
		if d < ARENA_RADIUS + ARENA_BLEND:
			return lerpf(float(site[1]), h, smoothstep(ARENA_RADIUS, ARENA_RADIUS + ARENA_BLEND, d))
	return h


## Index of the boss arena containing (x, z) (with extra margin), or -1.
func arena_at(x: float, z: float, margin: float = 0.0) -> int:
	var r := Vector2(x, z).length()
	if r < _arena_r_min - ARENA_RADIUS - margin or r > _arena_r_max + ARENA_RADIUS + margin:
		return -1
	for i in _arena_sites.size():
		if Vector2(x, z).distance_to(_arena_sites[i][0]) < ARENA_RADIUS + margin:
			return i
	return -1


## M24: ground round a moved town is the pre-M24 ground of its old place, so
## every planned town stands exactly as designed; it eases into the new land
## between TOWN_KEEP_R and TOWN_KEEP_R + TOWN_KEEP_BLEND.
const TOWN_KEEP_R := 330.0
const TOWN_KEEP_BLEND := 200.0


func _terrain_height(x: float, z: float) -> float:
	var h := _terrain_height_new(x, z)
	if town_centres.is_empty():
		return h
	var i := int(district_coord(x, z)) % DISTRICT_COUNT
	var d := territory_dist(i, x, z)
	if d >= TOWN_KEEP_R + TOWN_KEEP_BLEND:
		return h
	var off: Vector2 = town_shift.get(str(guilds[i]["id"]), Vector2.ZERO)
	var old := _old_terrain(x - off.x, z - off.y)
	if not _rivers.is_empty():
		old = _carve_river(x, z, old)
	return lerpf(old, h, smoothstep(TOWN_KEEP_R, TOWN_KEEP_R + TOWN_KEEP_BLEND, d))


## The pre-M24 terrain formula (wedge-blended guild values, city terraces, the
## plaza flattening) at old coordinates.
func _old_terrain(x: float, z: float) -> float:
	var r := Vector2(x, z).length()
	var amp := _old_blended(x, z, "height_amp")
	var base := _noise.get_noise_2d(x, z) * amp
	base += _ridge.get_noise_2d(x, z) * amp * 0.35
	base += _detail.get_noise_2d(x, z) * 0.6
	var cityness := 1.0 - clampf(_old_blended(x, z, "tree_density") * 3.0, 0.0, 1.0)
	cityness *= clampf(_old_blended(x, z, "building_density") * 1.5, 0.0, 1.0)
	base = lerpf(base, snappedf(base, 4.0), cityness * 0.85)
	var plaza := smoothstep(PLAZA_RADIUS, PLAZA_RADIUS * 1.8, r)
	return lerpf(2.0, base, plaza)


func _old_blended(x: float, z: float, key: String) -> float:
	var dc := district_coord(x, z)
	var i := int(dc) % DISTRICT_COUNT
	var frac := dc - floorf(dc)
	var here := float(guilds[i][key])
	var other_i := (i + 1) % DISTRICT_COUNT if frac > 0.5 else (i + DISTRICT_COUNT - 1) % DISTRICT_COUNT
	var edge := 1.0 - absf(frac - 0.5) * 2.0
	return lerpf(here, float(guilds[other_i][key]), smoothstep(0.6, 1.0, edge) * 0.5)


func _terrain_height_new(x: float, z: float) -> float:
	var r := Vector2(x, z).length()
	var gi := int(district_coord(x, z)) % DISTRICT_COUNT
	var g: Dictionary = guilds[gi]
	var ws := _wild_sample(x, z) if r > PLAZA_RADIUS * 1.8 else WS_NONE
	var amp := _blend_ws(g, ws, "height_amp")
	var base := _noise.get_noise_2d(x, z) * amp
	base += _ridge.get_noise_2d(x, z) * amp * 0.35
	base += _detail.get_noise_2d(x, z) * 0.6
	# Cities sit on terraces.
	var cityness := 1.0 - clampf(_blend_ws(g, ws, "tree_density") * 3.0, 0.0, 1.0)
	cityness *= clampf(_blend_ws(g, ws, "building_density") * 1.5, 0.0, 1.0)
	base = lerpf(base, snappedf(base, 4.0), cityness * 0.85)
	# Flat plaza in the centre, blended outwards.
	var plaza := smoothstep(PLAZA_RADIUS, PLAZA_RADIUS * 1.8, r)
	base = lerpf(2.0, base, plaza)
	# M24 wilds: lakes and fens sink (islands rise back out), mountain ranges
	# stand along the region edges.
	var tw: float = ws[0]
	if tw < 1.0:
		var wr: Dictionary = ws[1]
		var rdd := road_dist(x, z)
		var road_w := 1.0 - smoothstep(_road_pass * 0.35, _road_pass, rdd) if rdd < _road_pass else 0.0
		base += _blend_ws(g, ws, "lift") if g.has("lift") else float(wr.get("lift", 0.0)) * (1.0 - tw)
		var sink := float(wr.get("sink", 0.0))
		if sink > 0.0:
			var inner := smoothstep(0.08, 0.35, float(ws[2]))     # shores ease up to the region edge
			var dip := sink * inner
			if wr.has("islands"):
				var isle := _isle.get_noise_2d(x, z)
				dip -= smoothstep(float(wr["islands"]) * 0.2, float(wr["islands"]) + 0.25, isle) * (sink + 7.0) * inner
			base -= dip * (1.0 - tw) * (1.0 - road_w * 0.92)     # a causeway carries the road over lakes
		var rg: float = ws[3]
		if rg > 0.0:
			var peaks := 0.55 + 0.45 * absf(_ridge.get_noise_2d(x * 2.3, z * 2.3))
			base += rg * rg * _range_h * peaks
	# Mountain wall at the edge of the world.
	var edge := smoothstep(WORLD_RADIUS - BORDER_WIDTH, WORLD_RADIUS, r)
	base += edge * edge * 260.0
	if not _rivers.is_empty():
		base = _carve_river(x, z, base)
	return base


const WS_NONE := [1.0, {}, 1.0, 0.0]
var _range_h := 150.0
var _range_w := 0.11
var _range_cov := 0.62


## One wilderness sample per point (the noise is the costly part): [territory
## weight, wild region, edge 0..1, mountain range 0..1].
func _wild_sample(x: float, z: float) -> Array:
	if town_centres.is_empty() or _wild_regions.is_empty():
		return WS_NONE
	var tw := territory_weight(x, z)
	if tw >= 1.0:
		return WS_NONE
	var p := _warped(x, z)
	var e := clampf(_cell_edge.get_noise_2d(p.x, p.y) + 1.0, 0.0, 2.0) * 0.5
	var rg := 0.0
	var ridge := 1.0 - smoothstep(0.0, _range_w, e)
	if ridge > 0.0:
		var lo := 1.0 - _range_cov * 2.0
		rg = ridge * smoothstep(lo, lo + 0.35, _range.get_noise_2d(x, z)) * (1.0 - tw) \
			* smoothstep(PLAZA_RADIUS * 3.0, PLAZA_RADIUS * 7.0, Vector2(x, z).length())
		var rdd := road_dist(x, z)
		if rdd < _road_pass:
			rg *= smoothstep(_road_pass * 0.35, _road_pass, rdd)    # ranges open a pass for the road
	var region: Dictionary
	if rg > 0.45 and not _wild_mountain.is_empty():
		region = _wild_mountain
	else:
		var v := (_cells.get_noise_2d(p.x, p.y) + 1.0) * 0.5 * _wild_total
		region = _wild_regions[_wild_regions.size() - 1]
		for wr: Dictionary in _wild_regions:
			v -= float(wr.get("weight", 1.0))
			if v <= 0.0:
				region = wr
				break
	return [tw, region, e, rg]


func _blend_ws(g: Dictionary, ws: Array, key: String) -> float:
	var here := float(g[key])
	var tw: float = ws[0]
	if tw >= 1.0:
		return here
	var wr: Dictionary = ws[1]
	var wv := float(wr.get(key, here))
	if not _wild_mountain.is_empty():
		wv = lerpf(wv, float(_wild_mountain.get(key, wv)), 1.0 - smoothstep(0.0, 0.3, float(ws[2])))
	return lerpf(wv, here, tw)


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
	if g.get("wild", false) and on_road(x, z):
		return 2.0 / 3.0                       # M24: cobbled road
	if g.has("ground_layer"):
		return float(g["ground_layer"])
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
	if g.get("wild", false):
		return Color(0.18, 0.42, 0.14).lerp(base, 0.75) if g["biome"] == "jungle" else Color(0.22, 0.26, 0.16).lerp(base, 0.5)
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
	return _recipe_of.get(id.get_slice("#", 0), {})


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
				p += town_shift.get(str(guilds[gi]["id"]), Vector2.ZERO)    # M24: rivers move with their town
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
	var m: Dictionary = combat_cfg.get("moves", {}).get(id, {})
	return m if not m.is_empty() else bandit_cfg.get("moves", {}).get(id, {})


func ability_def(id: String) -> Dictionary:
	return combat_cfg.get("abilities", {}).get(id, {})


# ---------------------------------------------------------------- M24 wide world

## Each town moves out onto its district's centre line at TOWN_RING. The
## shift is snapped to the 64 m chunk grid so city blocks and the towns' clear
## lots still line up.
func _compute_town_shifts() -> void:
	town_shift.clear()
	town_centres.clear()
	for i in guilds.size():
		var gid: String = guilds[i]["id"]
		var c := Vector2.ZERO
		var f := FileAccess.open("res://data/towns/%s.json" % gid, FileAccess.READ)
		if f:
			var d = JSON.parse_string(f.get_as_text())
			if d is Dictionary and d.has("centre"):
				c = Vector2(float(d["centre"][0]), float(d["centre"][1]))
		if c == Vector2.ZERO:
			var a := (float(i) + 0.5) / DISTRICT_COUNT * TAU - PI
			c = Vector2(cos(a), sin(a)) * OLD_TOWN_R
		# Onto the district's centre line, TOWN_RING out (a pure translation: the
		# town keeps its layout and facing, only its place changes).
		var a := (float(i) + 0.5) / DISTRICT_COUNT * TAU - PI
		var off := Vector2(cos(a), sin(a)) * TOWN_RING - c
		off = Vector2(snappedf(off.x, 64.0), snappedf(off.y, 64.0))
		town_shift[gid] = off
		town_centres.append(c + off)


## Translate one town's data (dicts with x / z, door / centre pairs, path
## polylines) to the town's new place. Directions ("front") and times ("at") stay.
func shift_town_data(gid: String, d) -> void:
	var off: Vector2 = town_shift.get(gid, Vector2.ZERO)
	if off == Vector2.ZERO:
		return
	_shift(d, off, false)


func _shift(o, off: Vector2, path: bool) -> void:
	if o is Dictionary:
		if o.has("x") and o.has("z") and (o["x"] is float or o["x"] is int) and not o.has("_shifted"):
			o["x"] = float(o["x"]) + off.x
			o["z"] = float(o["z"]) + off.y
		for k in o.keys():
			if k in ["door", "centre"] and o[k] is Array and o[k].size() >= 2 and (o[k][0] is float or o[k][0] is int):
				o[k][0] = float(o[k][0]) + off.x
				o[k][1] = float(o[k][1]) + off.y
			elif k in ["paths", "points", "plots", "places", "people_paths"] or o[k] is Dictionary:
				_shift(o[k], off, path or k == "paths" or k == "points")
			elif o[k] is Array and k not in ["front", "door", "centre", "day", "lines", "look", "size", "live"]:
				_shift(o[k], off, path)
	elif o is Array:
		if path and o.size() >= 2 and (o[0] is float or o[0] is int) and (o[1] is float or o[1] is int):
			o[0] = float(o[0]) + off.x
			o[1] = float(o[1]) + off.y
			return
		for v in o:
			_shift(v, off, path)


## A town's data file (data/towns/<guild>.json), translated to its new place.
func town_file(gid: String) -> Dictionary:
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/towns/%s.json" % gid))
	if not (d is Dictionary):
		return {}
	shift_town_data(gid, d)
	return d


func town_centre(i: int) -> Vector3:
	var c: Vector2 = town_centres[i] if i >= 0 and i < town_centres.size() else Vector2.ZERO
	return Vector3(c.x, height(c.x, c.y), c.y)


## Where a site that stood `old_r` metres out along district i's wedge (and
## `ang` radians round from its centre line) belongs now: beyond the town,
## SITE_SCALE metres per old metre, the side offset kept as an arc length.
func site(i: int, old_r: float, ang: float = 0.0) -> Vector3:
	var c: Vector2 = town_centres[i] if i < town_centres.size() else Vector2.ZERO
	var radial := c.normalized()
	var tangent := Vector2(-radial.y, radial.x)
	var p := c + radial * (old_r - OLD_TOWN_R) * SITE_SCALE + tangent * (ang * old_r * SITE_SCALE * 1.2)
	return Vector3(p.x, height(p.x, p.y), p.y)


## Distance from (x, z) to district i's town (its territory centre).
func territory_dist(i: int, x: float, z: float) -> float:
	if i < 0 or i >= town_centres.size():
		return INF
	return Vector2(x, z).distance_to(town_centres[i])


# ---------------------------------------------------------------- M24 wilderness

var _cells := FastNoiseLite.new()      # region cell id
var _cell_edge := FastNoiseLite.new()  # distance to the nearest cell edge
var _warp := FastNoiseLite.new()
var _range := FastNoiseLite.new()      # where along an edge a mountain range stands
var _isle := FastNoiseLite.new()
var _wild_regions: Array = []
var _wild_mountain: Dictionary = {}
var _wild_total := 0.0


func _setup_wild_noise(s: int) -> void:
	if wilds.is_empty():
		wilds = _load("wilds.json")
	_wild_regions = wilds.get("regions", [])
	_wild_mountain = wilds.get("mountains", {})
	for r: Dictionary in _wild_regions + ([_wild_mountain] if not _wild_mountain.is_empty() else []):
		r["wild"] = true
		if not r.has("colors"):
			r["colors"] = ["green", "brown"]
	_wild_total = 0.0
	for r: Dictionary in _wild_regions:
		_wild_total += float(r.get("weight", 1.0))
	var freq := 1.0 / float(wilds.get("cell_size", 1050.0))
	for n: FastNoiseLite in [_cells, _cell_edge]:
		n.seed = s + 101
		n.noise_type = FastNoiseLite.TYPE_CELLULAR
		n.frequency = freq
		n.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
		n.cellular_jitter = 0.9
		n.fractal_type = FastNoiseLite.FRACTAL_NONE
	_cells.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
	_cell_edge.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	_warp.seed = s + 131
	_warp.frequency = freq * 2.5
	_warp.fractal_octaves = 3
	_range.seed = s + 151
	_range.frequency = freq * 1.6
	var rd: Dictionary = wilds.get("roads", {})
	_road_w = float(rd.get("width", 7.0))
	_road_meander = float(rd.get("meander", 40.0))
	_road_pass = float(rd.get("pass_width", 60.0))
	var rc: Dictionary = wilds.get("range", {})
	_range_h = float(rc.get("height", 150.0))
	_range_w = float(rc.get("width", 0.11))
	_range_cov = float(rc.get("coverage", 0.62))
	_isle.seed = s + 171
	_isle.frequency = 0.012
	_isle.fractal_octaves = 3


func _warped(x: float, z: float) -> Vector2:
	var w := float(wilds.get("warp", 260.0))
	return Vector2(x + _warp.get_noise_2d(x, z) * w, z + _warp.get_noise_2d(x + 977.0, z - 433.0) * w)


## 0 on a region edge .. 1 well inside a cell.
func _edge01(x: float, z: float) -> float:
	var p := _warped(x, z)
	return clampf(_cell_edge.get_noise_2d(p.x, p.y) + 1.0, 0.0, 2.0) * 0.5


## How much of a mountain range stands at (x, z): 0..1 (ranges follow the
## region edges, broken by passes; none inside guild land or near the plaza).
func range_at(x: float, z: float) -> float:
	return float(_wild_sample(x, z)[3])


## The wild region (a guild-like dictionary) at (x, z).
func wild_at(x: float, z: float) -> Dictionary:
	var ws := _wild_sample(x, z)
	if (ws[1] as Dictionary).is_empty() and not _wild_regions.is_empty():
		# Inside a territory's full-weight disc: the region the wilds would have here.
		var p := _warped(x, z)
		var v := (_cells.get_noise_2d(p.x, p.y) + 1.0) * 0.5 * _wild_total
		for wr: Dictionary in _wild_regions:
			v -= float(wr.get("weight", 1.0))
			if v <= 0.0:
				return wr
		return _wild_regions[_wild_regions.size() - 1]
	return ws[1]


## 1 inside a guild's territory, easing to 0 over TERRITORY_BLEND outside it.
func territory_weight(x: float, z: float) -> float:
	if town_centres.is_empty():
		return 1.0
	var i := int(district_coord(x, z)) % DISTRICT_COUNT
	var d := territory_dist(i, x, z)
	return 1.0 - smoothstep(TERRITORY_R, TERRITORY_R + TERRITORY_BLEND, d)



## M24: a fixed slot round district i's town: `dist` metres from its centre,
## `bearing` degrees from the outward direction (+ = anticlockwise seen from above).
func slot(i: int, dist: float, bearing: float) -> Vector3:
	var c: Vector2 = town_centres[i] if i < town_centres.size() else Vector2.ZERO
	var radial := c.normalized()
	var p := c + radial.rotated(deg_to_rad(bearing)) * dist
	return Vector3(p.x, height(p.x, p.y), p.y)


## Site slots round each town (spaced >= 120 m apart, inside the territory).
const SLOTS := {"altar": [[440.0, 0.0]], "spring": [[230.0, 120.0], [340.0, -125.0], [420.0, 75.0]],
	"ruin": [[300.0, -55.0], [385.0, 160.0]], "note": [[300.0, 175.0], [395.0, -80.0], [470.0, -30.0]],
	"undercroft": [[250.0, 30.0]]}


func site_slot(i: int, kind: String, k: int = 0) -> Vector3:
	var s: Array = SLOTS[kind][clampi(k, 0, SLOTS[kind].size() - 1)]
	return slot(i, float(s[0]), float(s[1]))


func altar_site(i: int) -> Vector3:
	return site_slot(i, "altar")



# ---------------------------------------------------------------- M24 roads

var _road_w := 7.0
var _road_meander := 40.0
var _road_pass := 60.0


## Distance from (x, z) to the nearest road centreline (INF off the roads'
## span). One road per town: from the plaza edge out along the district's
## centre line, meandering gently, into the town.
## Of these creatures the ones that may live here: near the Plaza only gentle
## ones (data/wilds.json "easy"), so that a new walker can learn the ropes.
func fit_for(ids: Array, x: float, z: float) -> Array:
	var r := Vector2(x, z).length()
	if r < 1200.0 or home_dist(x, z) < HOME_EDGE:       # no dragons where people begin
		ids = ids.filter(func(id: String) -> bool: return not id in DRAGONS)
	if home_dist(x, z) < HOME_QUIET:                    # and nothing that comes for you unasked
		var mild := ids.filter(func(id: String) -> bool: return str(species.get(id, {}).get("temperament", "")) in ["passive", "skittish"])
		var fair := ids.filter(func(id: String) -> bool: return str(species.get(id, {}).get("temperament", "")) != "aggressive" and float(species.get(id, {}).get("damage", 0.0)) <= 20.0)
		return fair if fair.size() > mild.size() else mild
	for step: Array in wilds.get("easy", []):
		if r < float(step[0]):
			return ids.filter(func(id: String) -> bool: return float(species.get(id, {}).get("damage", 0.0)) <= float(step[1]))
	return ids


# ------------------------------------------------------------------ the home guild's land

var home_guild := ""               # the walker's own guild (GameState.home_guild keeps it in step)
const HOME_SAFE := 130.0           # nothing wild comes to be inside this of the town's middle
const HOME_QUIET := 450.0          # as gentle as round the Plaza
const HOME_EDGE := 1000.0          # from here on the country is as hard as it always was
const DRAGONS := ["heath_drake", "hill_wyvern", "ember_drake", "sparkwyrm"]


## Where a walker of this guild arrives, and wakes: the edge of its town square.
func home_spot(gid: String) -> Vector3:
	var p: Dictionary = civic.get(gid, {}).get("square", {})
	if p.is_empty():
		return Vector3(0, height(0, 8) + 2.0, 8)
	var out := Vector3(0, 0, 1).rotated(Vector3.UP, deg_to_rad(float(p["yaw"]))) * 9.6
	return Vector3(float(p["x"]) + out.x, height(float(p["x"]) + out.x, float(p["z"]) + out.z) + 1.5, float(p["z"]) + out.z)


func home_dist(x: float, z: float) -> float:
	var p: Dictionary = civic.get(home_guild, {}).get("square", {})
	return INF if p.is_empty() else Vector2(x - float(p["x"]), z - float(p["z"])).length()


## 1 round the walker's own town .. 0 out in the country: towns lie 3 km out,
## where beasts are level 7 to 24, and a new walker starts at one.
func home_ease(x: float, z: float) -> float:
	return 1.0 - smoothstep(HOME_QUIET, HOME_EDGE, home_dist(x, z))


func road_dist(x: float, z: float) -> float:
	if town_centres.is_empty():
		return INF
	var r := Vector2(x, z).length()
	if r < PLAZA_RADIUS * 0.8 or r > TOWN_RING:
		return INF
	var i := int(district_coord(x, z)) % DISTRICT_COUNT
	var dir: Vector2 = (town_centres[i] as Vector2).normalized()      # straight at the town (it is snapped to the chunk grid)
	var side := Vector2(-dir.y, dir.x)
	var along := Vector2(x, z).dot(dir)
	var ends := smoothstep(PLAZA_RADIUS, PLAZA_RADIUS + 300.0, along) * (1.0 - smoothstep(TOWN_RING - 500.0, TOWN_RING - 150.0, along))
	var off := (sin(along * 0.0042 + float(i) * 1.7) + 0.45 * sin(along * 0.011 + float(i))) * _road_meander * ends
	return absf(Vector2(x, z).dot(side) - off)


func on_road(x: float, z: float) -> bool:
	return road_dist(x, z) < _road_w * 0.5



# ---------------------------------------------------------------- M24 the Bandit Keep

const KEEP_BLEND := 40.0
var camp_clear: Array = []         # [Vector2 centre, radius]: bandit camp / keep grounds (no scatter)


func in_camp_ground(x: float, z: float) -> bool:
	for c: Array in camp_clear:
		if Vector2(x, z).distance_squared_to(c[0]) < float(c[1]) * float(c[1]):
			return true
	return false
var keep_xz := Vector2.ZERO
var keep_floor := 0.0
var keep_r := 0.0                 # 0 = no keep (yet)
var keep_yaw := 0.0


## One Bandit Keep, far out in the wilds on a levelled plateau: the gentlest,
## driest wild spot on a ring ~4.3 km out, away from roads, towns and ranges.
func _plan_keep() -> void:
	keep_r = 0.0
	var cfg: Dictionary = bandit_cfg.get("keep", {})
	if cfg.is_empty() or town_centres.is_empty():
		return
	var R := float(cfg.get("radius", 40.0))
	var best_score := INF
	for k in 180:
		var a := TAU * float(k) / 180.0 + 0.017
		for rr in [4000.0, 4250.0, 4500.0]:
			var p: Vector2 = Vector2(cos(a), sin(a)) * float(rr)
			if not is_wild(p.x, p.y) or range_at(p.x, p.y) > 0.05 or road_dist(p.x, p.y) < R + 60.0:
				continue
			var hs: Array = []
			var wet := false
			for o: Vector2 in [Vector2.ZERO, Vector2(R, 0), Vector2(-R, 0), Vector2(0, R), Vector2(0, -R), Vector2(R, R) * 0.7, Vector2(-R, R) * 0.7, Vector2(R, -R) * 0.7, Vector2(-R, -R) * 0.7]:
				hs.append(_terrain_height(p.x + o.x, p.y + o.y))
				if not fluid_at(p.x + o.x, p.y + o.y).is_empty():
					wet = true
			if wet:
				continue
			var lo: float = hs.min()
			var hi: float = hs.max()
			if lo < -3.0:
				continue
			var score: float = hi - lo
			if score < best_score:
				best_score = score
				keep_xz = p
				keep_floor = (lo + hi) * 0.5
				keep_yaw = a + PI          # the gate faces back toward the plaza
	if best_score < INF:
		keep_r = R


func keep_pos() -> Vector3:
	return Vector3(keep_xz.x, keep_floor, keep_xz.y)


# ---------------------------------------------------------------- M24 waystones

## Centre of road i at `along` metres out from the plaza.
func road_point(i: int, along: float) -> Vector2:
	var dir: Vector2 = (town_centres[i] as Vector2).normalized()
	var side := Vector2(-dir.y, dir.x)
	var ends := smoothstep(PLAZA_RADIUS, PLAZA_RADIUS + 300.0, along) * (1.0 - smoothstep(TOWN_RING - 500.0, TOWN_RING - 150.0, along))
	var off := (sin(along * 0.0042 + float(i) * 1.7) + 0.45 * sin(along * 0.011 + float(i))) * _road_meander * ends
	return dir * along + side * off


var _waystones: Array = []


## Every waystone: the plaza, each town's road gate, two shrines along each
## road and one on the road to the Bandit Keep. {id, name, pos, kind}.
func waystone_sites() -> Array:
	if not _waystones.is_empty() or town_centres.is_empty():
		return _waystones
	var put := func(id: String, nm: String, p2: Vector2, kind: String) -> void:
		_waystones.append({"id": id, "name": nm, "pos": Vector3(p2.x, height(p2.x, p2.y), p2.y), "kind": kind})
	put.call("plaza", "The Tenth Plaza", Vector2(0.0, 64.0), "plaza")
	for i in guilds.size():
		var dir: Vector2 = (town_centres[i] as Vector2).normalized()
		var side := Vector2(-dir.y, dir.x)
		put.call("gate_" + str(guilds[i]["id"]), "%s Gate" % guilds[i]["name"], road_point(i, TOWN_RING - 230.0) + side * 8.0, "town")
		for k in 2:
			var along := 1050.0 + 1000.0 * k
			var rp := road_point(i, along) + side * 8.0
			for tries in 24:     # beside the road on dry ground (not by a causeway)
				var cand := road_point(i, along + float(tries / 2) * 30.0) + side * (8.0 if tries % 2 == 0 else -8.0)
				if fluid_at(cand.x, cand.y).is_empty() and fluid_at(cand.x + 3.0, cand.y + 3.0).is_empty():
					rp = cand
					break
			var reg := guild_at(rp.x, rp.y)
			put.call("road_%d_%d" % [i, k], "%s Waystone, %s road" % [str(reg.get("name", "Road")).trim_prefix("The "), str(guilds[i]["name"]).split(" ")[0]], rp, "road")
	if keep_r > 0.0:
		var kd := -keep_xz.normalized()
		put.call("keep", "Blackmantle Road", keep_xz + kd * (keep_r + 60.0), "keep")
	return _waystones


func waystone(id: String) -> Dictionary:
	for w: Dictionary in waystone_sites():
		if w["id"] == id:
			return w
	return {}
