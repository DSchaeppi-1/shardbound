extends RefCounted
## Buying and selling with the shopkeepers of the ten towns (data/shops.json).
## Money is tallies. Every trade has its own shelf, new each day, made by smiths
## of its own; a purse that empties; and better prices for what it deals in and
## for people the guild likes.

const Smith := preload("res://scripts/items/smithing.gd")
const Kitchen := preload("res://scripts/items/kitchen.gd")
static var _cfg := {}
static var _worth := {}


static func cfg() -> Dictionary:
	if _cfg.is_empty():
		_cfg = GameData._load("shops.json")
	return _cfg


## The shop somebody keeps ({} = they keep none).
static func shop_of(person: String) -> Dictionary:
	return cfg()["keepers"].get(person, {})


static func kind(shop: Dictionary) -> Dictionary:
	return cfg()["kinds"][shop["kind"]]


# ------------------------------------------------------------------ what a thing is worth

## In tallies, new and of plain make. 0 = nobody would buy it.
static func plain_worth(id: String, depth := 0) -> float:
	id = id.get_slice("#", 0)
	if _worth.has(id):
		return _worth[id]
	var it: Dictionary = GameData.items.get(id, {})
	var v := 0.0
	if cfg()["worth"].has(id):
		v = float(cfg()["worth"][id])
	elif it.has("worth"):
		v = float(it["worth"])
	elif it.get("type", "") not in ["key", "trophy"] and depth < 6:
		var r := GameData.recipe_for(id)
		if not r.is_empty():
			for k: String in r["needs"]:
				v += plain_worth(k, depth + 1) * float(r["needs"][k])
			v = (v * 1.2 + float(r.get("level", 1)) * (2.0 if GameState.is_gear(id) else 0.15)) / float(r.get("count", 1))
	_worth[id] = v
	return v


## This very piece: how well it is made and how worn it is count.
static func worth(id: String) -> float:
	var v := plain_worth(id)
	if GameState.is_gear(id) and GameState.made.has(id):
		v *= pow(Smith.score(GameState.made[id]), 1.8) * lerpf(0.35, 1.0, GameState.durability(id))
	return v


static func group(id: String) -> Array:
	var it: Dictionary = GameData.items.get(id, {})
	var out: Array = [id.get_slice("#", 0), "any"]
	match str(it.get("type", "")):
		"food":
			out.append("food")
			if it.get("ingredient", false):
				out.append("spice")
			elif it.get("dish", false):
				out.append("dish")
		"saddle": out.append("saddle")
		"ammo": out.append("ammo")
		"tool": out.append("arcane" if Smith.skill_of(id) == "arcane" else "weapon")
		"armor":
			if Smith.skill_of(id) == "arcane":
				out.append("arcane")
			elif it.get("slot", "") == "offhand":
				out.append("shield")
			else:
				out.append("worn")
			if str(it.get("set", "")) in ["fiber", "hide", "spellweave", "veilmind", "gilded_accord"]:
				out.append("cloth")
	return out


static func deals_in(shop: Dictionary, id: String) -> bool:
	return group(id).any(func(g: String) -> bool: return kind(shop)["buys"].has(g))


## 0 (strangers) .. 1 (the guild's best friends).
static func favor(shop: Dictionary) -> float:
	return clampf(float(GameState.reputation.get(shop["town"], 0)) / 2000.0, 0.0, 1.0)


static func price(shop: Dictionary, id: String) -> int:
	return maxi(1, ceili(worth(id) * lerpf(1.7, 1.25, favor(shop)) * Settings.rule("prices")))


static func offer(shop: Dictionary, id: String) -> int:
	if GameState.is_keepsake(id):
		return 0
	var v := worth(id) * lerpf(0.5, 0.7, favor(shop)) * (1.0 if deals_in(shop, id) else 0.5)
	v = minf(v, price(shop, id) * 0.8)         # never more than they ask for it, however low prices are set
	return int(v) if v >= 1.0 else 0


# ------------------------------------------------------------------ shelves

static func today() -> int:
	var scene := (Engine.get_main_loop() as SceneTree).current_scene
	return int(scene.get("day_count")) if scene and scene.get("day_count") != null else 0


## The state of a shop today: {"day", "purse", "stock": {item: n}, "pieces": {item: how it is made}, "taught"}.
static func shelf(who: String) -> Dictionary:
	var shop := shop_of(who)
	var k := kind(shop)
	var s: Dictionary = GameState.shops.get(who, {})
	if int(s.get("day", -1)) == today():
		return s
	s = {"day": today(), "purse": int(float(k["purse"]) * (1.0 + 0.05 * GameState.level)), "stock": {}, "pieces": {}, "taught": false}
	for a: Array in k["always"]:
		s["stock"][a[0]] = int(a[1])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s|%d" % [who, today()])
	if str(k["some"]) != "":
		var pool: Array = []
		for id: String in GameData.items:
			if id.contains("#") or not group(id).has(k["some"]) or GameData.recipe_for(id).is_empty():
				continue
			var r := GameData.recipe_for(id)
			var g := str(r.get("guild", ""))
			if int(r.get("level", 1)) > GameState.level + 4 or int(r.get("level", 1)) < GameState.level - 22 or (g != "" and g != shop["town"]):
				continue
			pool.append(id)
		pool.sort()
		for i in int(k["count"]):
			if pool.is_empty():
				break
			var id: String = pool.pop_at(rng.randi() % pool.size())
			s["stock"][id] = 1
			if GameState.is_gear(id):
				seed(rng.randi())                     # the roll uses the common dice
				var lv := Smith.difficulty(id) + rng.randf_range(-5.0, 45.0)
				s["pieces"][id] = Smith.roll(id, Smith.roll_quality(id, lv), lv)
		randomize()
	for a: Array in k.get("fresh", []):               # what came in today: [group, how many kinds, how many of each]
		var pool: Array = GameData.items.keys().filter(func(id: String) -> bool:
			return group(id).has(a[0]) and not s["stock"].has(id) and int(GameData.items[id].get("tier_no", 9)) <= 4 and float(Kitchen.tier(int(GameData.items[id]["tier_no"]))["level"]) <= GameState.level + 6.0)
		pool.sort()
		for i in mini(int(a[1]), pool.size()):
			var id: String = pool.pop_at(rng.randi() % pool.size())
			s["stock"][id] = maxi(1, floori(float(a[2]) / float([1, 1, 2, 3, 6][int(GameData.items[id]["tier_no"])])))
	GameState.shops[who] = s
	return s


## What it costs to buy something off the shelf (its own make counts).
static func shelf_price(who: String, id: String) -> int:
	var shop := shop_of(who)
	var v := plain_worth(id)
	var m: Dictionary = shelf(who)["pieces"].get(id, {})
	if not m.is_empty():
		v *= pow(Smith.score(m), 1.8)
	return maxi(1, ceili(v * lerpf(1.7, 1.25, favor(shop)) * Settings.rule("prices")))


## Why you can't buy it ("" = you can).
static func no_sale(who: String, id: String) -> String:
	var r := GameData.recipe_for(id)
	if r.has("rep") and int(GameState.reputation.get(r["guild"], 0)) < int(r["rep"]):
		return "For friends of the guild: %d reputation" % int(r["rep"])
	if GameState.coins < shelf_price(who, id):
		return "%d tallies" % shelf_price(who, id)
	return ""


static func buy(who: String, id: String, n := 1) -> bool:
	var s := shelf(who)
	n = mini(n, int(s["stock"].get(id, 0)))
	if n < 1 or no_sale(who, id) != "":
		return false
	n = mini(n, GameState.coins / shelf_price(who, id))
	var cost := shelf_price(who, id) * n
	GameState.pay_coins(cost)
	s["purse"] = int(s["purse"]) + cost
	s["stock"][id] = int(s["stock"][id]) - n
	if int(s["stock"][id]) <= 0:
		s["stock"].erase(id)
	if s["pieces"].has(id):
		var got := GameState.gain_gear(id, 0)
		GameState.made[got] = (s["pieces"][id] as Dictionary).duplicate(true)
		s["pieces"].erase(id)
		Events.gear_changed.emit()
	else:
		GameState.add_item(id, n)
	Sound.play("coin", null, 1.0, -4.0)
	return true


static func sell(who: String, id: String, n := 1) -> int:
	var shop := shop_of(who)
	var s := shelf(who)
	var each := offer(shop, id)
	n = mini(n, GameState.count(id))
	if each > 0:
		n = mini(n, int(s["purse"]) / each)
	if each <= 0 or n < 1 or (GameState.is_gear(id) and GameState.worn(GameState.slot_of(id)) == id):
		return 0
	var was: Dictionary = GameState.made.get(id, {})
	GameState.remove_item(id, n)
	s["purse"] = int(s["purse"]) - each * n
	var as_id := id.get_slice("#", 0)
	if GameState.is_gear(id):
		GameState.made.erase(id)
		if not s["stock"].has(as_id):              # it goes on the shelf: changed your mind?
			s["stock"][as_id] = 1
			s["pieces"][as_id] = was if not was.is_empty() else Smith.roll(as_id, 0, 0)
	else:
		s["stock"][as_id] = int(s["stock"].get(as_id, 0)) + n
	GameState.gain_coins(each * n, "")
	Sound.play("coin", null, 1.0, -4.0)
	return each * n


# ------------------------------------------------------------------ services

## A bed for the night: up at seven, rested, fed and whole.
static func bed_price(who: String) -> int:
	return ceili(float(kind(shop_of(who)).get("bed", 0)) * Settings.rule("prices"))


static func rest(who: String) -> bool:
	var cost := bed_price(who)
	if cost <= 0 or not GameState.pay_coins(cost):
		return false
	GameState.health = GameState.max_health
	GameState.mana = GameState.max_mana()
	GameState.stamina = 100.0
	GameState.food = 100.0
	var tree := Engine.get_main_loop() as SceneTree
	var scene := tree.current_scene
	var coop: Node = tree.get_first_node_in_group("coop")
	if scene and scene.get("time_of_day") != null and (coop == null or not coop.online()):      # one clock for everybody
		if float(scene.time_of_day) > 7.0 / 24.0:
			scene.day_count += 1
		scene.time_of_day = 7.0 / 24.0
	Events.stats_changed.emit()
	return true


## The card seller's study cards: three engram points, once a day, dearer each time.
static func lesson_price(who: String) -> int:
	return int(float(kind(shop_of(who)).get("lesson", 0)) * (1.0 + 0.35 * GameState.lessons) * Settings.rule("prices"))


static func lesson(who: String) -> bool:
	var s := shelf(who)
	if s["taught"] or lesson_price(who) <= 0 or not GameState.pay_coins(lesson_price(who)):
		return false
	s["taught"] = true
	GameState.lessons += 1
	GameState.engram_points += 3
	Events.say("+3 engram points")
	Sound.play("chime")
	Events.inventory_changed.emit()
	return true
