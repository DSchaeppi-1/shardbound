extends RefCounted
## Where things come from and where creatures live, read out of the game's own
## data: quest goals and the crafting page say it, tests/audit.gd checks it.

const Kitchen := preload("res://scripts/items/kitchen.gd")
const Mining := preload("res://scripts/world/mining.gd")
const NODES := {"tree": "trees", "bush": "bushes", "berry_bush": "berry bushes", "narco_bush": "sleepberry bushes", "mushroom": "mushrooms in forest and fen", "fallen_log": "fallen logs", "stump": "stumps"}

static var _made := {}             # item -> {"mine": [], "gather": [], "beasts": [], "shops": [], "loot": [], "gift": []}


static func table() -> Dictionary:
	if _made.is_empty():
		_build()
	return _made


static func _put(id: String, way: String, what: String) -> void:
	var e: Dictionary = _made.get_or_add(id, {})
	var l: Array = e.get_or_add(way, [])
	if not l.has(what):
		l.append(what)


static func _build() -> void:
	var defs: Dictionary = load("res://scripts/world/terrain_streamer.gd").RESOURCE_DEFS
	for kind: String in defs:
		if not Mining.is_vein(kind):
			for id: String in defs[kind]["yield"]:
				_put(id, "gather", NODES["tree"] if kind.begins_with("tree") else NODES.get(kind, kind))
	for kind: String in Mining.veins():
		for id: String in Mining.total(kind):
			_put(id, "mine", kind)
	for id: String in Kitchen.plants():
		for got: String in Kitchen.plants()[id].get("gives", {id: 1}):
			_put(got, "gather", str(Kitchen.plants()[id]["name"]))
	for sid: String in GameData.species:
		if not homes(sid).is_empty():
			for id: String in GameData.species[sid].get("harvest", {}):
				_put(id, "beasts", sid)
	var kinds: Dictionary = GameData._load("shops.json").get("kinds", {})
	for k: String in kinds:
		for s: Array in kinds[k].get("always", []):
			_put(str(s[0]), "shops", str(kinds[k].get("title", k)))
	var loot: Dictionary = GameData.loot
	for id: String in loot.get("default", {}).get("guaranteed", {}):
		_put(id, "loot", "guardians")
	var camps: Dictionary = GameData._load("bandits.json").get("camps", {})
	for c: String in camps:
		for id: String in camps[c].get("loot", {}):
			_put(id, "loot", "bandit camps")
	for q: Dictionary in GameData.quests:
		for id: String in q.get("reward", {}).get("items", {}):
			_put(id, "gift", str(q["title"]))
		for id: String in q.get("gives", {}):
			_put(id, "gift", str(q["title"]))


## Where a creature is met: [guild ids and wild regions], "" = everywhere (the
## roaming pools). Empty = nowhere.
static func homes(sid: String) -> Array:
	var out: Array = []
	for g: Dictionary in GameData.guilds:
		if (g.get("creatures", []) as Array).has(sid):
			out.append(g["id"])
	for r: Dictionary in GameData.wilds.get("regions", []):
		if (r.get("creatures", []) as Array).has(sid):
			out.append(r["id"])
	for pool: String in GameData.creature_pools:
		if GameData.creature_pools[pool] is Dictionary and (GameData.creature_pools[pool].get("ids", []) as Array).has(sid):
			out.append("night" if pool == "glassfallen" else "anywhere")
	return out


static func home_text(sid: String) -> String:
	var parts: Array = []
	var lands: Array = []
	for h: String in homes(sid):
		if h == "night":
			parts.append("anywhere after dark")
		elif h == "anywhere":
			parts.append("all over the wilds")
		elif h.begins_with("wild_"):
			for r: Dictionary in GameData.wilds.get("regions", []):
				if r["id"] == h:
					parts.append(str(r.get("name", h)))
		else:
			lands.append("the " + GameData.guild_name(h))
	if not lands.is_empty():
		parts.push_front("the lands of " + _list(lands.slice(0, 2)))
	return ", and in ".join(parts.slice(0, 2)) if not lands.is_empty() else _list(parts.slice(0, 2))


static func _list(parts: Array, word := "or") -> String:
	if parts.size() < 2:
		return "" if parts.is_empty() else str(parts[0])
	return ", ".join(parts.slice(0, -1)) + " %s " % word + str(parts[-1])


## One or two sentences: "Mined from a Moonsilver Vein (takes an Elemental Pick)."
static func text(id: String) -> String:
	var e: Dictionary = table().get(id, {})
	var out: Array = []
	if e.has("mine"):
		var kinds: Array = (e["mine"] as Array).duplicate()
		kinds.sort_custom(func(a: String, b: String) -> bool: return float(Mining.total(a)[id]) > float(Mining.total(b)[id]))
		kinds.sort_custom(func(a: String, b: String) -> bool: return Mining.hard(a) < Mining.hard(b))
		var k: String = kinds[0]
		var line := "Break %ss%s" % [Mining.title(k), " with %s" % Mining.needs(k) if Mining.hard(k) > 0 else ""]
		for more: String in kinds:
			if float(Mining.total(more)[id]) > 2.0 * float(Mining.total(k)[id]):
				line += "; %ss hold much more, but take %s" % [Mining.title(more), Mining.needs(more)]
				break
		out.append(line + ("." if not e.has("beasts") or Mining.hard(k) == 0 else ", or hunt %s." % _beasts(e["beasts"], 2)))
	if e.has("gather"):
		out.append(Kitchen.where(id) if Kitchen.plants().has(id) or id in ["berries", "mushroom", "nectar"] else "From %s." % _list((e["gather"] as Array).slice(0, 3)))
	if e.has("beasts") and out.is_empty():
		var n: int = e["beasts"].size()
		out.append("From most beasts." if n > GameData.species.size() / 3 else ("From many beasts, such as the %s." if n > 5 else "From the %s.") % _beasts(e["beasts"], 3))
	var r := GameData.recipe_for(id)
	if not r.is_empty() and out.is_empty():
		out.append("Made%s from %s (C)." % [" at a %s" % str(GameData.building["pieces"].get(r["station"], {}).get("name", r["station"])).to_lower() if str(r.get("station", "")) != "" else " by hand",
			_list((r["needs"] as Dictionary).keys().map(func(k: String) -> String: return "%d %s" % [int(r["needs"][k]), GameData.item_name(k)]), "and")])
	if out.is_empty() and e.has("shops"):
		out.append("Sold in the guild cities.")
	if out.is_empty() and e.has("loot"):
		out.append("In the chests of %s." % _list(e["loot"]))
	return " ".join(out)


# ------------------------------------------------------------------ quests

static func _beasts(ids: Array, n: int) -> String:
	return _list(ids.slice(0, n).map(func(s: String) -> String: return str(GameData.species[s]["name"])))


static func plural(name_: String) -> String:
	for end: String in ["s", "x", "ch", "sh"]:
		if name_.ends_with(end):
			return name_ + "es"
	if name_.ends_with("y") and not name_.substr(name_.length() - 2, 1) in ["a", "e", "o", "u"]:
		return name_.left(-1) + "ies"
	return name_ + "s"


static func _many(n: int, name_: String) -> String:
	return "a " + name_ if n == 1 and not name_.substr(0, 1) in ["A", "E", "I", "O", "U"] else ("an " + name_ if n == 1 else "%d %s" % [n, plural(name_)])


## What to do, in one sentence.
static func goal(q: Dictionary) -> String:
	var n := int(q.get("count", 1))
	var to := str(q.get("target", ""))
	var it: String = GameData.item_name(to) if not GameData.species.has(to) else str(GameData.species[to]["name"])
	match str(q.get("kind", "")):
		"collect": return "Bring %d %s" % [n, it]
		"slay": return "Defeat %s" % _many(n, it)
		"tame": return "Tame %s" % ("any creature" if to == "any" else _many(n, it))
		"breed": return "Raise %s" % ("%d young of any kind" % n if to == "any" else _many(n, "young " + it))
		"build": return "Build %s" % _many(n, str(GameData.building["pieces"].get(to, {}).get("name", it)))
		"craft": return "Make %d %s" % [n, it]
		"channel": return "Drink from %d %sley springs" % [n, "" if to == "any" else to.capitalize() + " "]
		"summon": return "Call a spirit of the land"
		"ward": return "Charge a Ward Stone at your home"
		"remember": return "Read %d memory shards" % n
		"defend": return "Help drive beasts out of the city of the %s" % GameData.guild_name(str(q.get("guild", "")))
		"tell": return "Read the names to %d different townsfolk" % n
		"deliver":
			for g: Dictionary in GameData.guilds:
				if g["id"] == q.get("turn_in", ""):
					return "Take the %s to %s of the %s" % [it.trim_prefix("The "), g["npc"], g["name"]]
	return "%s %d %s" % [str(q.get("kind", "")).capitalize(), n, it]


## Where, or how.
static func hint(q: Dictionary) -> String:
	var to := str(q.get("target", ""))
	match str(q.get("kind", "")):
		"collect", "craft": return text(to)
		"slay": return "Lives in %s." % home_text(to)
		"tame":
			var club := ""
			if GameState.count("wooden_club") == 0 and GameState.equipped != "wooden_club":
				club = " No club yet? Learn the Wooden Club in Engrams (O) from level 2, then make it (C): 4 wood, 15 fiber." if not GameState.knows("wooden_club") else " Make a Wooden Club (C): 4 wood, 15 fiber."
			return "Hit a calm creature with a club until it falls asleep, then press E beside it to feed it." + club + ("" if to == "any" else " Lives in %s." % home_text(to))
		"breed": return "Tame a male and a female of one kind, press H on both and keep them close together."
		"build":
			var pc: Dictionary = GameData.building["pieces"].get(to, {})
			var cost := int((pc.get("cost", {}) as Dictionary).get("thatch", 0))
			return "Press B to build, pick the %s with [ ], left click to place it%s." % [str(pc.get("name", to)), (" (%d thatch each)" % cost) if cost > 0 else ""]
		"channel": return "Pillars of light mark the springs; press E there." + ("" if to == "any" else " Look in the lands of the %s." % _list(GameData.guilds.filter(func(g: Dictionary) -> bool: return (GameData.mana_cfg["elements"][to].get("biomes", []) as Array).has(g["biome"])).map(func(g: Dictionary) -> String: return g["name"]).slice(0, 3)))
		"summon": return "Press Z. It costs mana."
		"ward": return "Build a Ward Stone (B), then press E beside it."
		"remember": return "They stand in the ruins of every guild's land; a ? on the compass when you are near."
		"defend": return "Be in the city when an attack is called out, and stay until it is over."
		"tell": return "Talk to people in any town."
		"deliver": return "The compass shows the way to their town."
	return ""


## The town to go to for this quest: index of a guild, -1 = no one place.
static func guild_for(q: Dictionary, ready := false) -> int:
	var want: Array = []
	if ready or q.get("kind", "") == "deliver":
		want = [str(q.get("turn_in", q.get("guild", "")))]
	elif q.get("kind", "") in ["slay", "tame"] and GameData.species.has(str(q["target"])):
		want = homes(str(q["target"]))
		if want.has(str(q.get("guild", ""))):
			want = [q["guild"]]
	elif q.get("kind", "") == "defend":
		want = [str(q.get("guild", ""))]
	for i in GameData.guilds.size():
		if want.has(GameData.guilds[i]["id"]):
			return i
	return -1
