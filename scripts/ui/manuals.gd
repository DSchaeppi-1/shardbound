extends RefCounted
## The two books a new walker carries: the Walker's Handbook (how to live out
## here) and the handbook of their own guild (where things are in their town).
## Words: data/manuals.json. {key:action} becomes the key bound to it now,
## {guild} {npc} {hall} {square} {temple} {beasts} {work} {theme} come from the data.

const KEY := "{key:"


static func pages(id: String) -> Dictionary:
	var m: Dictionary = GameData._load("manuals.json")
	var b: Dictionary = m.get(id, {})
	var gid := GameState.home_guild if GameState.home_guild != "" else str(GameData.guilds[0]["id"])
	var say := "\n\n".join(PackedStringArray(b.get("text", [])))
	if id == "guild":
		say += "\n\n" + str(m.get("advice", {}).get(gid, ""))
	return {"title": fill(str(b.get("title", "?")), gid), "text": fill(say, gid)}


static func fill(s: String, gid: String) -> String:
	var g: Dictionary = {}
	for x: Dictionary in GameData.guilds:
		if x["id"] == gid:
			g = x
	var c: Dictionary = GameData.civic.get(gid, {})
	var near: Array = GameData.fit_for(g.get("creatures", []), GameData.home_spot(gid).x, GameData.home_spot(gid).z)
	var work: Array = GameData.quests.filter(func(q: Dictionary) -> bool: return q["guild"] == gid and not q.has("requires")).map(func(q: Dictionary) -> String: return "\"%s\"" % q["title"])
	s = s.format({"guild": g.get("name", ""), "npc": g.get("npc", ""), "theme": str(g.get("theme", "")).to_lower(),
		"hall": c.get("hall", {}).get("name", "the hall"), "square": c.get("square", {}).get("name", "the square"), "temple": c.get("temple", {}).get("name", "the temple"),
		"beasts": ", ".join(near.map(func(k: String) -> String: return str(GameData.species[k]["name"]))), "first": GameState.quest_def("first_steps").get("title", ""), "work": " and ".join(work.slice(0, 2))})
	while s.contains(KEY):
		var a := s.get_slice(KEY, 1).get_slice("}", 0)
		s = s.replace(KEY + a + "}", Settings.key_name(a))
	return s
