extends RefCounted
## Everything that grows and is cooked: data/foods.json as items and recipes,
## what a dish does to whoever eats it, and which hands (or jaws) take what.

const COURSES := {"meal": "Meal", "drink": "Drink", "snack": "Snack", "feed": "Feed"}
const PLACES := {"plains": "the open grassland", "forest": "the old forests", "fen": "the fens", "lakes": "the lake country", "jungle": "the guild jungles", "city": "the gardens of the guild cities",
	"ash": "the ash lands", "heights": "the high ground"}
const COUNTRY := ["", "easy country, near the Plaza", "country for level 6 and up", "wild country, level 14 and up", "hard country, level 22 and up", "the edge of the world, level 30 and up"]
const NAMES := {"damage": "Damage", "spell_power": "Spell power", "mana": "Most mana", "mana_regen": "Mana regeneration", "health": "Most health", "stamina_regen": "Stamina regeneration", "swift": "Speed on foot",
	"haste": "Attack speed", "harvest": "Harvest", "carry": "Carry weight", "xp": "Experience", "loot": "Spoils", "food_drain": "Hunger", "veil_detect": "Noticed by creatures", "lifesteal": "Life steal", "armor": "Armor"}
const FLAT := ["armor", "lifesteal"]             # added up, not multiplied
const ELEMENTS := {"ember": "Ember", "gloom": "Gloom", "aether": "Aether", "verdance": "Verdance"}

static var _doc := {}


static func doc() -> Dictionary:
	if _doc.is_empty():
		_doc = GameData._load("foods.json")
	return _doc


static func plants() -> Dictionary:
	return doc()["plants"]


static func dishes() -> Dictionary:
	return doc()["dishes"]


static func tier(t: int) -> Dictionary:
	return doc()["tiers"][clampi(t, 1, 5) - 1]


static func merge(items: Dictionary, recipes: Array) -> void:
	for id: String in plants():
		var p: Dictionary = plants()[id]
		if items.has(id):
			continue
		var c := Color.html(str(p["fruit"]))
		items[id] = {"name": p["name"], "type": "food", "ingredient": true, "food": p["food"], "weight": 0.1, "tier_no": int(p["tier"]), "worth": p["worth"], "text": p["text"],
			"icon_color": [c.r, c.g, c.b] if c.v > 0.35 else [c.r + 0.3, c.g + 0.3, c.b + 0.3]}
	for id: String in dishes():
		var d: Dictionary = dishes()[id]
		var c := Color.html(str(d["color"]))
		var it := {"name": d["name"], "type": "food", "dish": true, "course": d["course"], "food": d["food"], "weight": 0.3, "tier_no": int(d["tier"]), "text": d["text"], "icon_color": [c.r, c.g, c.b]}
		for k: String in ["now", "over", "buffs", "resist", "minutes", "feeds", "taming_mult"]:
			if d.has(k):
				it[k] = d[k]
		items[id] = it
		recipes.append({"out": id, "count": 1, "needs": d["needs"], "level": int(tier(int(d["tier"]))["level"]), "station": d["station"], "points": 0, "found": true, "branch": "food"})


# ------------------------------------------------------------------ who eats what

## "plant", "meat" or "any" (kibble and mixed dishes).
static func diet_of(id: String) -> String:
	var it: Dictionary = GameData.items.get(id, {})
	if it.has("feeds"):
		return "plant" if it["feeds"] == "herbivore" else "meat"
	if id == "kibble":
		return "any"
	if it.get("dish", false):
		return "any"
	return "meat" if id.contains("meat") else "plant"


static func suits(id: String, diet: String) -> bool:
	var d := diet_of(id)
	return d == "any" or (d == "meat") == (diet == "carnivore")


## Foods of `have` a creature would be given, best first: its feed, its
## favorite, then plain fodder. Nobody's rare spices are fed away by itself.
static func fodder(have: Array, diet: String, favorite: String) -> Array:
	var rank := func(id: String) -> float:
		var it: Dictionary = GameData.items.get(id, {})
		if it.get("type", "") != "food" or it.has("torpor") or (it.get("dish", false) and not it.has("feeds")):
			return -1.0
		if id == "kibble" or it.has("feeds") and suits(id, diet):
			return 1000.0 * float(it.get("taming_mult", 1.0))
		if id == favorite:
			return 900.0
		if it.has("feeds") or not suits(id, diet) or int(it.get("tier_no", 1)) > 2 or it.has("mana"):
			return -1.0
		return float(it.get("food", 1.0))
	var out: Array = have.filter(func(id: String) -> bool: return rank.call(id) >= 0.0)
	out.sort_custom(func(a: String, b: String) -> bool:
		var ra: float = rank.call(a)
		var rb: float = rank.call(b)
		return ra > rb if ra != rb else a < b)
	return out


# ------------------------------------------------------------------ in words

## ["+40 health", ...] for tooltips and the cook's page.
static func effects(id: String) -> Array:
	var it: Dictionary = GameData.items.get(id, {})
	var out: Array = []
	var now: Dictionary = it.get("now", {})
	for k: String in now:
		if k == "cure":
			out.append("Ends poison, bleeding and burning")
		else:
			out.append("+%d %s at once" % [int(now[k]), k])
	var over: Dictionary = it.get("over", {})
	for k: String in over:
		out.append("+%s %s a second for %s" % [String.num(float(over[k][0]), 1).trim_suffix(".0"), k, _span(float(over[k][1]))])
	var buffs: Dictionary = it.get("buffs", {})
	for k: String in buffs:
		var v := float(buffs[k])
		match k:
			"armor": out.append("+%d armor" % int(v))
			"lifesteal": out.append("%d%% of the damage you deal heals you" % roundi(v * 100.0))
			_: out.append("%s %+d%%" % [NAMES.get(k, k.capitalize()), roundi((v - 1.0) * 100.0)])
	var res: Dictionary = it.get("resist", {})
	for k: String in res:
		out.append("%s harm -%d%%" % [ELEMENTS.get(k, k), roundi(float(res[k]) * 100.0)])
	if it.has("minutes"):
		out.append("Lasts %d minutes" % int(it["minutes"]))
	if it.has("feeds"):
		out.append("Taming %ss: %sx" % [it["feeds"], String.num(float(it["taming_mult"]), 1).trim_suffix(".0")])
	return out


static func _span(s: float) -> String:
	return "%d s" % int(s) if s < 90.0 else "%d min" % roundi(s / 60.0)


## "Grows in the fens. Wild country, level 14 and up."
static func where(id: String) -> String:
	var p: Dictionary = plants().get(id, {})
	if p.is_empty():
		return {"berries": "Berry bushes, everywhere.", "mushroom": "Forests and fens, everywhere.", "nectar": "Tip a Nectar Bell. They grow in jungle, forest and lake country.", "raw_meat": "Any beast.",
			"prime_meat": "The larger beasts.", "cooked_meat": "Raw meat over a fire."}.get(id, "")
	var names: Array = (p["grows"] as Array).map(func(g: String) -> String: return PLACES[g])
	var text := str(names[0])
	for i in range(1, names.size()):
		text += (" and " if i == names.size() - 1 else ", ") + str(names[i])
	return "Grows in %s: %s." % [text, COUNTRY[int(p["tier"])]]
