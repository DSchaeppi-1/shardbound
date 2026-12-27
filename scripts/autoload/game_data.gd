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


func _ready() -> void:
	guilds = _load("guilds.json").get("guilds", [])
	var c := _load("creatures.json")
	species = c.get("species", {})
	bosses = c.get("bosses", {})
	items = _load("items.json").get("items", {})
	recipes = _load("recipes.json").get("recipes", [])
	building = _load("building.json")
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


func _load(file: String) -> Dictionary:
	var f := FileAccess.open("res://data/" + file, FileAccess.READ)
	if f == null:
		push_error("Missing data file " + file)
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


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
	return base


func normal_at(x: float, z: float) -> Vector3:
	var e := 0.75
	var hx := height(x + e, z) - height(x - e, z)
	var hz := height(x, z + e) - height(x, z - e)
	return Vector3(-hx, 2.0 * e, -hz).normalized()


func ground_color(x: float, z: float) -> Color:
	var g := guild_at(x, z)
	if g.is_empty():
		return Color(0.42, 0.40, 0.37)
	var t: Array = g["tint"]
	var base := Color(t[0], t[1], t[2])
	match g["biome"]:
		"city": return base.darkened(0.35).lerp(Color(0.5, 0.5, 0.5), 0.5)
		"jungle": return Color(0.18, 0.42, 0.14).lerp(base, 0.25)
		"swamp": return Color(0.22, 0.26, 0.16).lerp(base, 0.25)
		"volcanic": return Color(0.25, 0.18, 0.15).lerp(base, 0.2)
	return base


# ---------------------------------------------------------------- items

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
