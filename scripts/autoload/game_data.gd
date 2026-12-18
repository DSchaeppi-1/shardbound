extends Node
## Static game content (loaded from res://data/*.json) and the world-layout math
## every system shares: which guild district a point is in, and how high the
## ground is there. The height function is analytic, so creatures, scatter and
## streaming terrain all agree without ray casts.

const WORLD_RADIUS := 1400.0   # playable radius in metres
const PLAZA_RADIUS := 110.0    # flat neutral hub in the middle
const BORDER_WIDTH := 160.0    # mountains ring the world edge
const DISTRICT_COUNT := 10

var guilds: Array = []
var species: Dictionary = {}
var bosses: Dictionary = {}
var items: Dictionary = {}
var recipes: Array = []
var building: Dictionary = {}
var riftwalkers: Dictionary = {}
var quests: Array = []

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
	# Each guild's boss-summoning sigil is a key item.
	for g in guilds:
		var sig: String = bosses[g["boss"]]["summon_item"]
		items[sig] = {"name": g["name"] + " Sigil", "type": "key", "weight": 0.0}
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

func height(x: float, z: float) -> float:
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
