extends RefCounted
## Can everything in the data be made, found and finished? Run by the smoke test
## and by `godot --headless --path . -- --audit` (a report, exit code 1 on errors).

const Sources := preload("res://scripts/items/sources.gd")
const Mining := preload("res://scripts/world/mining.gd")
const KINDS := ["collect", "slay", "tame", "breed", "build", "craft", "channel", "summon", "ward", "remember", "defend", "tell", "deliver"]


static func run() -> Array:
	return _items() + _recipes() + _quests() + _spells()


## In words, for reading.
static func report() -> Array:
	print("=== quests as the player reads them ===")
	for q: Dictionary in GameData.quests:
		print("%s: %s. %s" % [q["title"], Sources.goal(q), Sources.hint(q)])
	print("=== materials ===")
	for id: String in GameData.items:
		if GameData.items[id].get("type", "") == "resource":
			print("%s: %s" % [GameData.item_name(id), Sources.text(id)])
	var bad := run()
	for b: String in bad:
		print("WRONG ", b)
	print("=== audit: %d items, %d recipes, %d quests, %d spells, %d wrong ===" % [GameData.items.size(), GameData.recipes.size(), GameData.quests.size(), GameData.spells.size(), bad.size()])
	return bad


## Everything a player can lay hands on, by finding, buying and making.
static func reachable() -> Dictionary:
	var got := {}
	for id: String in Sources.table():
		var e: Dictionary = Sources.table()[id]
		if e.keys().any(func(k: String) -> bool: return k != "gift" and k != "mine"):
			got[id] = true
	var more := true
	while more:
		more = false
		for id: String in Sources.table():         # veins, as soon as a pick for them can be made
			if not got.has(id):
				for kind: String in Sources.table()[id].get("mine", []):
					var need := Mining.hard(kind)
					if need == 0 or got.keys().any(func(t: String) -> bool: return GameData.items.get(t, {}).get("held", "") == "pick" and Mining.power(t) >= need):
						got[id] = true
						more = true
						break
		for r: Dictionary in GameData.recipes:
			if not got.has(r["out"]) and (r["needs"] as Dictionary).keys().all(func(k: String) -> bool: return got.has(k)) and _station_ok(str(r.get("station", "")), got):
				got[r["out"]] = true
				more = true
	return got


static func _station_ok(st: String, got: Dictionary) -> bool:
	if st == "":
		return true
	for pid: String in GameData.building["pieces"]:
		var p: Dictionary = GameData.building["pieces"][pid]
		if str(p.get("station", "")) == st:
			return true if (p.get("cost", {}) as Dictionary).is_empty() else p["cost"].keys().any(func(tier: String) -> bool: return got.has({"metal": "metal_ingot"}.get(tier, tier)))
	return false


static func _items() -> Array:
	var bad: Array = []
	var got := reachable()
	for id: String in GameData.items:
		var it: Dictionary = GameData.items[id]
		if str(it.get("name", "")) == "":
			bad.append("item %s has no name" % id)
		if it.get("type", "") in ["key", "trophy", "book"] or it.get("sigil", false) or id.contains("#") or id.contains("sigil") or Sources.Kitchen.plants().get(id, {}).has("gives"):
			continue
		if not got.has(id) and not Sources.table().get(id, {}).has("gift"):
			bad.append("item %s can not be found, bought or made" % id)
	return bad


static func _recipes() -> Array:
	var bad: Array = []
	var got := reachable()
	var seen := {}
	for r: Dictionary in GameData.recipes:
		var id: String = r["out"]
		if seen.has(id):
			bad.append("recipe %s is there twice" % id)
		seen[id] = true
		if not GameData.items.has(id):
			bad.append("recipe %s makes nothing that exists" % id)
		for k: String in r["needs"]:
			if not GameData.items.has(k):
				bad.append("recipe %s needs unknown %s" % [id, k])
			elif not got.has(k):
				bad.append("recipe %s needs %s, which can not be had" % [id, k])
			if int(r["needs"][k]) <= 0:
				bad.append("recipe %s needs %d %s" % [id, int(r["needs"][k]), k])
		if not _station_ok(str(r.get("station", "")), got):
			bad.append("recipe %s needs a %s, which can not be built" % [id, r["station"]])
		if int(r.get("level", 1)) > 40 or int(r.get("bosses", 0)) > GameData.guilds.size():
			bad.append("recipe %s is out of reach (level %d)" % [id, int(r.get("level", 1))])
		if r.has("rep") and not _guild(str(r.get("guild", ""))):
			bad.append("recipe %s belongs to no guild" % id)
	return bad


static func _guild(id: String) -> bool:
	return GameData.guilds.any(func(g: Dictionary) -> bool: return g["id"] == id)


static func _quests() -> Array:
	var bad: Array = []
	var got := reachable()
	var ids := {}
	for q: Dictionary in GameData.quests:
		if ids.has(q["id"]):
			bad.append("quest %s is there twice" % q["id"])
		ids[q["id"]] = q
	for q: Dictionary in GameData.quests:
		var id: String = q["id"]
		var to := str(q.get("target", ""))
		var kind := str(q.get("kind", ""))
		if str(q.get("title", "")) == "" or str(q.get("text", "")) == "" or int(q.get("count", 0)) < 1 or not kind in KINDS:
			bad.append("quest %s lacks a title, text, count or known kind" % id)
		if q["guild"] != "*" and not _guild(q["guild"]):
			bad.append("quest %s has no giver" % id)
		if Sources.goal(q) == "" or Sources.hint(q) == "":
			bad.append("quest %s does not say what to do or where" % id)
		match kind:
			"collect":
				if not got.has(to): bad.append("quest %s wants %s, which can not be had" % [id, to])
			"craft":
				if GameData.recipe_for(to).is_empty(): bad.append("quest %s wants %s made, which has no recipe" % [id, to])
			"deliver":
				if not (q.get("gives", {}) as Dictionary).has(to) or not _guild(str(q.get("turn_in", ""))): bad.append("quest %s gives nothing to deliver, or to nobody" % id)
			"slay", "tame", "breed":
				if to != "any" and (not GameData.species.has(to) or Sources.homes(to).is_empty()): bad.append("quest %s wants %s, which lives nowhere" % [id, to])
			"build":
				if not GameData.building["pieces"].has(to): bad.append("quest %s wants %s built, which is no piece" % [id, to])
			"channel":
				if to != "any" and not GameData.mana_cfg["elements"].has(to): bad.append("quest %s wants springs of %s" % [id, to])
		var step: Dictionary = q
		var chain := {}
		while step.has("requires"):
			if chain.has(step["id"]):
				bad.append("quest %s waits for itself" % id)
				break
			chain[step["id"]] = true
			if not ids.has(step["requires"]):
				bad.append("quest %s waits for unknown %s" % [id, step["requires"]])
				break
			step = ids[step["requires"]]
		for k: String in q.get("reward", {}).get("items", {}):
			if not GameData.items.has(k): bad.append("quest %s rewards unknown %s" % [id, k])
		for k: String in q.get("reward", {}).get("rep_to", {}):
			if not _guild(k): bad.append("quest %s rewards friendship with unknown %s" % [id, k])
	return bad


static func _spells() -> Array:
	var bad: Array = []
	for id: String in GameData.spells:
		var d: Dictionary = GameData.spells[id]
		for k: String in d.get("reagents", {}):
			if not reachable().has(k):
				bad.append("spell %s eats %s, which can not be had" % [id, k])
		var e: Dictionary = d.get("earned", {})
		if e.has("quest") and GameState.quest_def(e["quest"]).is_empty() or e.has("guardian") and not GameData.bosses.has(e["guardian"]):
			bad.append("spell %s is taught by nobody" % id)
		for k: String in d.get("after", []):
			if not GameData.spells.has(k):
				bad.append("spell %s comes after unknown %s" % [id, k])
	return bad


## Every recipe made once, and what comes out worn or used. Returns what failed.
static func craft_all(t: Node, p: Node3D) -> Array:
	var bad: Array = []
	var stations: Array = []
	for st: String in ["campfire", "forge", "kibble_mill", "cook_pot"]:
		var s := Node3D.new()
		s.set_meta("station", st)
		s.add_to_group("station")
		t.main.add_child(s)
		s.global_position = p.global_position + Vector3(1, 0, 0)
		stations.append(s)
	for r: Dictionary in GameData.recipes:
		var id: String = r["out"]
		GameState.reset_state()
		GameState.level = 1
		GameState.known = {id: true}
		for k: String in r["needs"]:
			GameState.add_item(k, int(r["needs"][k]), true)
		if int(r.get("level", 1)) > 1 and GameState.craft(id):
			bad.append("%s: made too early" % id)
		GameState.level = 40
		if r.has("guild"):
			GameState.reputation[r["guild"]] = 1000
		for i in int(r.get("bosses", 0)):
			GameState.bosses_defeated["b%d" % i] = 1
		if GameState.count(id) == 0 and not GameState.craft(id) or GameState.count(id) < 1:
			bad.append("%s: not made" % id)
			continue
		var it: Dictionary = GameData.items[id]
		var slot := GameState.slot_of(id)
		if GameState.is_gear(id):
			GameState.equip(id)
			if GameState.worn(slot) != id:
				bad.append("%s: can not be worn (%s)" % [id, slot])
			elif slot == "weapon" and GameState.weapon_damage() <= 0.0 and float(it.get("torpor", 0)) <= 0.0:
				bad.append("%s: does no harm" % id)
			elif float(it.get("armor", 0.0)) > 0.0 and slot != "offhand" and GameState.armor() <= 0.0:
				bad.append("%s: does not protect" % id)
		elif it.get("type", "") == "food":
			GameState.food = 10.0
			if not GameState.eat(id) or GameState.food <= 10.0:
				bad.append("%s: does not feed" % id)
	for s: Node in stations:
		s.queue_free()
	GameState.reset_state()
	return bad


## Every guild quest from the giver's words to the reward, in order.
static func finish_all() -> Array:
	var bad: Array = []
	GameState.reset_state()
	GameState.level = 30
	var left: Array = GameData.quests.duplicate()
	var guard := 0
	while not left.is_empty() and guard < 200:
		guard += 1
		var q: Dictionary = {}
		var by := ""
		for c: Dictionary in left:
			by = c["guild"] if c["guild"] != "*" else "skyforge"
			if GameState.available_quests(by).has(c):
				q = c
				break
		if q.is_empty():
			bad.append("never offered: %s" % ", ".join(left.map(func(x: Dictionary) -> String: return x["id"])))
			break
		left.erase(q)
		GameState.accept_quest(q, by)
		var key := GameState._quest_key(q, by)
		var to := str(q["target"])
		if q["kind"] != "deliver" and GameState.quest_ready(key):
			bad.append("%s: ready before anything was done" % q["id"])
		for i in int(q["count"]):
			match str(q["kind"]):
				"collect": GameState.add_item(to, 1, true)
				"deliver": pass
				"tell": GameState.tell("person %d" % i)
				_: GameState.notify(str(q["kind"]), {"any": "bell_hare", "stone": "stone"}.get(to, to))
		if not GameState.quest_ready(key):
			bad.append("%s: done, and it does not notice" % q["id"])
			continue
		var before := GameState.inventory.duplicate()
		var rep := int(GameState.reputation.get(by, 0))
		if not GameState.turn_in(key) or not GameState.done_quests.has(key):
			bad.append("%s: can not be handed in" % q["id"])
			continue
		for k: String in q["reward"].get("items", {}):
			if not GameState.is_gear(k) and GameState.count(k) < int(before.get(k, 0)) + int(q["reward"]["items"][k]) - (int(q["count"]) if k == to else 0) or GameState.is_gear(k) and GameState.count(k) < 1:
				bad.append("%s: the %s never came" % [q["id"], k])
		if int(q["reward"].get("rep", 0)) > 0 and int(GameState.reputation.get(by, 0)) <= rep:
			bad.append("%s: nobody thanks you" % q["id"])
		var spell := GameState.spell_of_quest(q["id"])
		if spell != "" and not GameState.knows(spell):
			bad.append("%s: %s was not taught" % [q["id"], spell])
	GameState.reset_state()
	return bad
