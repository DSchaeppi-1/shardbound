extends RefCounted
## Making things: the equipment roster (data/equipment.json) as items and
## recipes, the four crafting skills, and what a skill does to a piece.
##
## Every piece of gear is rolled when it is made. Its quality (Common to
## Legendary) comes first, then each of its numbers gets its own modifier out of
## a range that the maker's skill sets: a novice's hammer lands anywhere from
## 80% to 102% of the plan, a master's from 104% to 132%. Harder plans ask for
## more skill. Rare and finer pieces also carry one to three bonuses that were
## not on the plan at all.

const SKILLS := {
	"smith": ["Weaponsmith", "Blades, bows, hammers and what they shoot", "skill_smith"],
	"armor": ["Armorer", "Everything you wear, and shields", "skill_armor"],
	"tool": ["Toolwright", "Tools, saddles and smelting", "skill_tool"],
	"cook": ["Cook", "Meals, drinks and feed: more from a pot, and they last longer", "skill_cook"],
	"arcane": ["Enchanter", "Staffs, charms, robes and draughts", "skill_arcane"]}
const TOP := 100
const TITLES := [[0, "Novice"], [15, "Apprentice"], [35, "Journeyman"], [55, "Adept"], [75, "Expert"], [95, "Master"]]
## What can turn up on a Rare or finer piece, and how much of it at most.
const EXTRAS := {
	"weapon": {"damage": 0.08, "lifesteal": 0.03, "spell_power": 0.08, "harvest": 0.12, "taming": 0.12, "stamina": 0.1},
	"armor": {"health": 0.06, "mana": 0.08, "mana_regen": 0.12, "carry": 0.1, "stamina": 0.1, "harvest": 0.08, "damage": 0.04, "spell_power": 0.05}}
const SLOT_MAP := {"helm": "head", "gloves": "hands", "boots": "feet"}
## What the strongest modifier calls the piece.
const WORDS := {"damage": "Keen", "speed": "Swift", "torpor": "Heavy-handed", "harvest": "Biting", "armor": "Stout", "power": "Resonant", "wear": "Lasting", "weight": "Light", "block": "Steadfast"}


# ------------------------------------------------------------------ roster -> items, recipes

## Adds the roster to GameData.items / recipes. Ids that exist already stay as
## they are ("existing", "same_as").
static func merge(items: Dictionary, recipes: Array) -> Dictionary:
	var doc: Dictionary = GameData._load("equipment.json")
	var list: Dictionary = doc.get("items", {})
	for id: String in list:
		var e: Dictionary = list[id]
		if items.has(id) or e.has("same_as") or e.get("existing", false):
			continue
		items[id] = _item(e)
		recipes.append(_recipe(id, e, items[id]))
	for id: String in items:                       # pieces of the older sets know their tier's look too
		if items[id].get("type", "") == "tool" and not items[id].has("class"):
			items[id]["class"] = {"blade": "sword"}.get(items[id].get("held", ""), items[id].get("held", "club"))
	return doc.get("sets", {})


static func _item(e: Dictionary) -> Dictionary:
	var it := {"name": e["name"], "weight": e["weight"], "tier": e["tier"], "make": e.get("guild", e["tier"]), "roster": true}
	if e.has("guild"):
		it["guild"] = e["guild"]
	match str(e["type"]):
		"weapon", "tool":
			if str(e.get("class", "")) == "shield":       # carried on the arm, not swung
				it.merge({"type": "armor", "slot": "offhand", "held": "shield_round", "class": "shield_round", "armor": float(e["damage"]) * 1.5, "block": e["block"]})
			else:
				it.merge({"type": "tool", "held": e["class"], "class": e["class"], "damage": e["damage"], "torpor": e.get("torpor", 0), "speed": e.get("speed", 1.0)})
				if e.get("ranged", false):
					it["ranged"] = true
					it["ammo"] = "bolts" if e["class"] == "crossbow" else "arrows"
				if e.has("spell"):
					it["bonus"] = {"spell_power": 1.0 + float(e["spell"]) * (1.0 + 0.35 * tier_no(str(e["tier"]))), "spell_cost": 1.0 - 0.03 * (1 + tier_no(str(e["tier"])))}
				var m := 2.0 + 0.55 * tier_no(str(e["tier"]))
				match str(e.get("gather", "")):
					"stone": it["harvest"] = {"stone": m, "flint": m, "metal_ore": m * 0.85}
					"wood": it["harvest"] = {"wood": m * 1.05, "thatch": 0.5 + 0.2 * m, "hide": 1.0 + 0.1 * m}
				if e["class"] in ["axe", "greataxe"]:
					it["harvest"] = {"wood": m * 0.7}
		"armor":
			it.merge({"type": "armor", "slot": SLOT_MAP.get(e["slot"], e["slot"]), "set": it["make"], "armor": e["armor"]})
			if e.has("set"):
				it["guild_set"] = e["set"]
		"offhand":
			it.merge({"type": "armor", "slot": "offhand", "held": e["class"], "class": e["class"], "armor": 14.0 + 6.0 * tier_no(str(e["tier"])) if e.has("block") else 0.0})
			if e.has("block"):
				it["block"] = e["block"]
			else:
				it["bonus"] = {"spell_power": 1.0 + float(e["spell"]) + 0.03 * tier_no(str(e["tier"])), "mana": 1.12}
		"ammo":
			it.merge({"type": "ammo", "ammo": "bolts" if str(e["name"]).ends_with("Bolts") else "arrows", "damage_mult": e["damage_mult"]})
	return it


static func tier_no(t: String) -> int:
	return maxi(0, ["primitive", "hunter", "iron", "elemental", "aethersteel"].find(t))


static func _recipe(id: String, e: Dictionary, it: Dictionary) -> Dictionary:
	var lv := int(e["level"])
	var arms: bool = str(it["type"]) != "armor" or it["slot"] == "offhand"
	var pts := roundi(lv * (0.5 if arms else 0.75) + 3.0)
	if it["type"] == "ammo":
		pts = roundi(lv * 0.25 + 2.0)
	var r := {"out": id, "count": int(e.get("count", 1)), "needs": e["cost"], "level": lv, "points": pts if lv > 1 else 2, "branch": "arms" if arms else "armor"}
	# a set of armor, or arrows and bolts of a kind, are one engram
	if it["type"] == "ammo" or not arms:
		r["group"] = "%s_%s" % [it["make"], "armor" if not arms else "ammo"]
	for k: String in ["station", "guild", "rep"]:
		if e.has(k):
			r[k] = e[k]
	if int(e.get("bosses", 0)) > 0:
		r["bosses"] = int(e["bosses"])
	return r


# ------------------------------------------------------------------ skills

## Which of the four skills a thing is made with.
static func skill_of(id: String) -> String:
	var it: Dictionary = GameData.items.get(id, {})
	var cl := str(it.get("class", it.get("held", "")))
	if it.get("type", "") == "food" and id != "mana_draught":
		return "cook"
	if str(it.get("set", "")) == "spellweave" or cl in ["staff", "orb", "totem", "lantern", "tome", "stormorb", "eye", "talisman", "censer"] or it.get("slot", "") == "neck" or id == "mana_draught":
		return "arcane"
	if it.get("type", "") == "armor" and id != "torch":
		return "armor"
	if it.get("type", "") == "ammo" or (it.get("type", "") == "tool" and cl not in ["pick", "hatchet"]):
		return "smith"
	return "tool"


static func xp_for(lv: int) -> float:
	return 8.0 * pow(float(lv), 1.6)


static func level_at(xp: float) -> int:
	return clampi(int(pow(maxf(xp, 0.0) / 8.0, 1.0 / 1.6) + 0.0001), 0, TOP)


static func title(lv: int) -> String:
	var out := ""
	for t: Array in TITLES:
		if lv >= int(t[0]):
			out = t[1]
	return out


## Skill a plan asks for before a maker is at home with it.
static func difficulty(id: String) -> float:
	return clampf(float(GameData.recipe_for(id).get("level", 1)) * 1.9 - 2.0, 0.0, 70.0)


## 0 = out of your depth, 1 = you could do it asleep.
static func command_of(id: String, lv: float) -> float:
	return clampf((lv - difficulty(id) + 18.0) / 58.0, 0.0, 1.0)


## Practice from making one: harder plans teach more, easy ones little.
static func lesson(id: String, lv: int) -> float:
	var it: Dictionary = GameData.items.get(id, {})
	var d := difficulty(id)
	var gain := 9.0 + d * 1.1
	if not it.get("type", "") in ["armor", "tool", "saddle"]:
		gain *= 0.35
	return gain * clampf(1.25 - maxf(0.0, lv - d - 12.0) * 0.025, 0.12, 1.25)


# ------------------------------------------------------------------ rolling a piece

## The lowest and highest modifier a maker of this skill can get.
static func span(id: String, lv: float) -> Vector2:
	var e := command_of(id, lv)
	return Vector2(0.80 + 0.24 * e, 1.02 + 0.30 * e)


## Odds (%) of each quality, 0..4.
static func odds(id: String, lv: float) -> Array:
	var e := command_of(id, lv)
	var up := [24.0 + 6.0 * e, 7.0 + 19.0 * e, 1.6 + 11.0 * e, 0.2 + 4.6 * e]
	return [100.0 - up[0] - up[1] - up[2] - up[3]] + up


static func roll_quality(id: String, lv: float) -> int:
	var o := odds(id, lv)
	var r := randf() * 100.0
	for q in range(4, 0, -1):
		if r < float(o[q]):
			return q
		r -= float(o[q])
	return 0


## The numbers of this item that get a modifier of their own.
static func rolled(id: String) -> Array:
	var it: Dictionary = GameData.items.get(id, {})
	var out: Array = []
	for k: String in ["damage", "torpor", "armor", "block"]:
		if float(it.get(k, 0.0)) > 0.0:
			out.append(k)
	if it.has("damage"):
		out.append("speed")
	if it.has("harvest"):
		out.append("harvest")
	if it.has("bonus"):
		out.append("power")
	return out + ["weight", "wear"]


static func roll(id: String, q: int, lv: float) -> Dictionary:
	var s := span(id, lv)
	var mods := {}
	for k: String in rolled(id):
		mods[k] = snappedf(randf_range(s.x, s.y), 0.01)
		if k == "speed":                            # a little speed is a lot
			mods[k] = snappedf(1.0 + (float(mods[k]) - 1.0) * 0.5, 0.01)
	var plus := {}
	var kind: Dictionary = EXTRAS["weapon" if GameData.items.get(id, {}).get("type", "") == "tool" else "armor"]
	var keys := kind.keys()
	keys.shuffle()
	for i in clampi(q - 1, 0, 3):
		plus[keys[i]] = snappedf(float(kind[keys[i]]) * randf_range(0.35, 0.6 + 0.4 * command_of(id, lv)), 0.005)
	return {"q": q, "dur": 1.0, "mods": mods, "plus": plus}


## One number for how a piece turned out, to compare two of a kind.
static func score(m: Dictionary) -> float:
	var sum := 0.0
	var mods: Dictionary = m.get("mods", {})
	for k: String in mods:
		sum += (float(mods[k]) - 1.0) * (0.3 if k in ["weight", "wear"] else 1.0)
	return GameState.QUALITY_MULT[int(m.get("q", 0))] * (1.0 + sum / maxf(1.0, mods.size())) + 0.25 * (m.get("plus", {}) as Dictionary).size() * 0.2


static func word(m: Dictionary) -> String:
	var best := ""
	var v := 1.045
	var mods: Dictionary = m.get("mods", {})
	for k: String in mods:
		var x := 1.0 + (float(mods[k]) - 1.0) * (2.0 if k == "speed" else (0.5 if k in ["weight", "wear"] else 1.0))
		if x > v:
			v = x
			best = k
	return str(WORDS.get(best, "")) 
