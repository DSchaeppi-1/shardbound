extends Node
## Mutable player progress: inventory, level, survival stats, reputation and
## quests, plus save/load of the whole world (structures and tames included).

const SAVE_DIR := "user://saves/"

var riftwalker_id := "thessa"
var walker_look: Dictionary = {}     # the created look (walker_creator.json); empty = the Riftwalker's stock look
var walker_name := ""
var inventory: Dictionary = {}          # item_id -> count
var equipped := ""                      # tool item id ("" = fists)
var level := 1
var xp := 0
var health := 100.0
var max_health := 100.0
var stamina := 100.0
var food := 100.0
var mana := 100.0                       # elemental mana (data/mana.json)
var attunement: Dictionary = {}         # element -> 0..1 (ley springs)
var reputation: Dictionary = {}         # guild_id -> int
var sigils: Dictionary = {}             # guild_id -> true
var active_quests: Dictionary = {}      # quest_id -> {progress, giver_guild}
var done_quests: Dictionary = {}        # quest_id -> true
var bosses_defeated: Dictionary = {}

# Registries filled by the world so the save system can serialise them.
var structures: Array = []              # Array[Node3D] (BuildPiece)
var tames: Array = []                   # Array[Node3D] (Creature)
const SLOTS := ["slot1", "slot2", "slot3"]
var current_slot := "slot1"             # F5 / pause-menu save target, picked on the title screen


func walker() -> Dictionary:
	return GameData.riftwalkers.get(riftwalker_id, {})


## The name the world calls you: the created walker's, else the Riftwalker's.
func display_name() -> String:
	return walker_name if walker_name != "" else str(walker().get("name", "Riftwalker"))


func walker_bonus(key: String, default_value: float = 1.0) -> float:
	return float(walker().get("bonus", {}).get(key, default_value)) * artifact_bonus(key) * companion_bonus(key) * gear_bonus(key) * (Settings.rule(key) if key in ["harvest", "carry"] else 1.0)


# ---------------------------------------------------------------- M23 companions

const COMPANION_RANGE := 30.0
var _companion: Dictionary = {}     # synergy key -> best multiplier among active companions
var _companion_src: Dictionary = {} # synergy key -> display name of the tame giving it
var _companion_t := 0.0
var senses: Dictionary = {}         # M23 creature senses: kind -> {"t": seconds left, "range": m}
var buffs: Dictionary = {}          # M23 timed bonuses (Rain Call): key -> {"t": s, "mult": x}
var veil_t := 0.0                   # M23 Shadow Veil active (refreshed by the veiling tame)
var waystones_known: Array = ["plaza"]   # M24: attuned waystone ids (fast travel)
var bandit_camps: Dictionary = {}   # M24: camp id -> {"state": "cleared" | "looted", "day": game day}
var veil_detect := 1.0              # fraction of the usual range wild creatures notice the walker at


## ARK-style companion bonus: tames give their species "synergy" while ridden
## or following within 30 m. The best value of each key applies (values under
## 1 - e.g. food_drain - are better when lower).
func companion_bonus(key: String, default_value: float = 1.0) -> float:
	var b := float(_companion.get(key, default_value))
	if buffs.has(key):
		b *= float(buffs[key]["mult"])
	return b * meal_bonus(key)


func add_buff(key: String, mult: float, t: float) -> void:
	buffs[key] = {"t": t, "mult": mult}


func companions() -> Array:
	var out: Array = []
	var p := get_tree().get_first_node_in_group("player") as Node3D if is_inside_tree() else null
	if p == null:
		return out
	var mount = p.get("riding")
	for t in tames:
		if not is_instance_valid(t) or t.get("state") == 6:   # Creature.State.DEAD
			continue
		if t == mount or (t.get("state") == 4 and (t as Node3D).global_position.distance_to(p.global_position) <= COMPANION_RANGE):
			out.append(t)
	return out


func refresh_companions() -> void:
	_companion.clear()
	_companion_src.clear()
	for t in companions():
		var syn: Dictionary = t.def.get("synergy", {})
		for k in syn:
			var v := float(syn[k])
			var cur := float(_companion.get(k, 1.0))
			if (v < 1.0 and v < cur) or (v > 1.0 and v > cur):
				_companion[k] = v
				_companion_src[k] = t.display_name()


func _process(dt: float) -> void:
	_companion_t -= dt
	if _companion_t <= 0.0:
		_companion_t = 0.5
		refresh_companions()
	veil_t = maxf(0.0, veil_t - dt)
	for k: String in enchants.keys():
		enchants[k]["t"] = float(enchants[k]["t"]) - dt
		if float(enchants[k]["t"]) <= 0.0:
			enchants.erase(k)
			Events.gear_changed.emit()
	_digest(dt)
	for k in buffs.keys():
		buffs[k]["t"] = float(buffs[k]["t"]) - dt
		if float(buffs[k]["t"]) <= 0.0:
			buffs.erase(k)
	for k in senses.keys():
		senses[k]["t"] = float(senses[k]["t"]) - dt
		if float(senses[k]["t"]) <= 0.0:
			senses.erase(k)


# ---------------------------------------------------------------- gear

const GEAR_SLOTS := ["head", "chest", "neck", "legs", "hands", "feet", "offhand"]
const QUALITY := ["Common", "Superior", "Rare", "Epic", "Legendary"]
const QUALITY_COLORS := [Color(0.82, 0.82, 0.8), Color(0.35, 0.85, 0.5), Color(0.35, 0.65, 1.0), Color(0.75, 0.42, 1.0), Color(1.0, 0.72, 0.2)]
const QUALITY_MULT := [1.0, 1.15, 1.3, 1.5, 1.8]
const Smith := preload("res://scripts/items/smithing.gd")
var gear: Dictionary = {}          # slot -> item id worn (weapon = `equipped`; relics = `equipped_artifact`)
var made: Dictionary = {}          # item id -> how this piece turned out: {"q": quality 0..4, "dur": 0..1, "mods": {number: modifier}, "plus": {bonus: share}}
var craft_xp: Dictionary = {}      # crafting skill (smithing.gd SKILLS) -> practice
var known: Dictionary = {}         # engrams learned: recipe or spell id -> true
var engram_points := FIRST_POINTS
var belt: Array = []               # spells on the keys 7 8 9 0, then the rest of the spell wheel (8)
var mastery: Dictionary = {}       # spell id -> times cast
var enchants: Dictionary = {}      # "weapon" / "armor" -> {"id", "t": seconds left}


func _ready() -> void:
	_fresh_gear()


var quick: Array = ["", "", "", ""]      # food on X , . /
var bar: Array = ["", "", "", "", ""]     # weapons and tools put on the keys 2-6 ("" = filled by itself)


func set_bar(i: int, id: String) -> void:
	for k in 5:
		if id != "" and str(bar[k]) == id:
			bar[k] = ""
	bar[i] = id
	Events.inventory_changed.emit()


## The best ammunition carried for a bow or crossbow ("" = none).
func ammo_for(id: String) -> String:
	var kind := str(GameData.items.get(id, {}).get("ammo", ""))
	var best := ""
	for k: String in inventory:
		var it: Dictionary = GameData.items.get(k, {})
		if kind != "" and it.get("type", "") == "ammo" and it["ammo"] == kind and count(k) > 0:
			if best == "" or float(it["damage_mult"]) > float(GameData.items[best]["damage_mult"]):
				best = k
	return best


## Loose one: what the best arrow or bolt you carry adds. One in three that hits
## can be used again; with none left you whittle plain ones as you go.
func shoot(id: String, hit: bool) -> float:
	var a := ammo_for(id)
	if a == "":
		return 1.0
	if not hit or randf() > 0.34:
		remove_item(a, 1)
		if count(a) == 0:
			Events.say("That was the last of your %s" % GameData.item_name(a))
	return float(GameData.items[a]["damage_mult"])


func set_quick(i: int, id: String) -> void:
	for k in 4:
		if id != "" and str(quick[k]) == id:
			quick[k] = ""
	quick[i] = id
	Events.inventory_changed.emit()


# ---------------------------------------------------------------- what you ate (scripts/items/kitchen.gd)

const Kitchen := preload("res://scripts/items/kitchen.gd")
var meals: Dictionary = {}         # course -> {"id", "t": seconds left, "total", "over": {what: [a second, seconds left]}}
var pantry: Dictionary = {}        # every ingredient ever held: item id -> true


## A bonus of all the dishes at work (1 = none).
func meal_bonus(key: String) -> float:
	var b := 1.0
	for c: String in meals:
		if float(meals[c]["t"]) > 0.0:
			var v: Dictionary = GameData.items.get(meals[c]["id"], {}).get("buffs", {})
			if v.has(key) and key not in Kitchen.FLAT:
				b *= float(v[key])
	return b


## Seconds until the last of a dish's effects ends.
func meal_left(course: String) -> float:
	var m: Dictionary = meals[course]
	var left := float(m["t"])
	for o: Array in m["over"].values():
		left = maxf(left, float(o[1]))
	return left


## Armor points and life steal: added up.
func meal_plus(key: String) -> float:
	var b := 0.0
	for c: String in meals:
		if float(meals[c]["t"]) > 0.0:
			b += float((GameData.items.get(meals[c]["id"], {}).get("buffs", {}) as Dictionary).get(key, 0.0))
	return b


## The share of an element's harm that gets through.
func resist_mult(element: String) -> float:
	var b := 1.0
	for c: String in meals:
		if float(meals[c]["t"]) > 0.0:
			b *= 1.0 - float((GameData.items.get(meals[c]["id"], {}).get("resist", {}) as Dictionary).get(element, 0.0))
	return b


func _serve(id: String) -> void:
	var it: Dictionary = GameData.items[id]
	var now: Dictionary = it.get("now", {})
	health = minf(max_health, health + float(now.get("health", 0.0)))
	mana = minf(max_mana(), mana + float(now.get("mana", 0.0)))
	stamina = minf(100.0, stamina + float(now.get("stamina", 0.0)))
	if now.has("cure"):
		var p := get_tree().get_first_node_in_group("player")
		if p and p.get("dots") is Array:
			p.dots.clear()
	var last := float(it.get("minutes", 0.0)) * 60.0 * (1.0 + 0.005 * craft_skill("cook"))
	var over := {}
	for k: String in it.get("over", {}):
		over[k] = [float(it["over"][k][0]), float(it["over"][k][1])]
	if last > 0.0 or not over.is_empty():
		meals[it["course"]] = {"id": id, "t": last, "total": maxf(last, 1.0), "over": over}
		_gear_moved()                       # most health, mana and what the stats page shows


func _digest(dt: float) -> void:
	for c: String in meals.keys():
		var m: Dictionary = meals[c]
		var had := float(m["t"]) > 0.0
		m["t"] = maxf(0.0, float(m["t"]) - dt)
		var over: Dictionary = m["over"]
		for k: String in over.keys():
			var part := minf(dt, float(over[k][1]))
			match k:
				"health": health = minf(max_health, health + float(over[k][0]) * part)
				"mana": mana = minf(max_mana(), mana + float(over[k][0]) * part)
				"stamina": stamina = minf(100.0, stamina + float(over[k][0]) * part)
			over[k][1] = float(over[k][1]) - dt
			if float(over[k][1]) <= 0.0:
				over.erase(k)
		if float(m["t"]) <= 0.0 and over.is_empty():
			meals.erase(c)
		if had and float(m["t"]) <= 0.0:
			_gear_moved()


## Something new in the pack: does it complete a dish? You know how to cook
## what you have once held every part of.
func _taste(id: String) -> void:
	if pantry.has(id) or GameData.items.get(id, {}).get("type", "") != "food":
		return
	pantry[id] = true
	for d: String in Kitchen.dishes():
		var needs: Dictionary = Kitchen.dishes()[d]["needs"]
		if needs.has(id) and not known.has(d) and needs.keys().all(func(k: String) -> bool: return pantry.has(k)):
			known[d] = true
			Events.say("You could make %s of that (C)" % GameData.item_name(d))
			Sound.play("chime", null, 1.2, -6.0)


func eat_quick(i: int) -> bool:
	var id := str(quick[i])
	if id == "" or not eat(id):
		return false
	Events.say("%s %s" % ["Drank" if id.ends_with("draught") or id == "nectar" else "Ate", GameData.item_name(id)])
	return true


func is_gear(id: String) -> bool:
	return str(GameData.items.get(id, {}).get("type", "")) in ["armor", "tool"]


func quality(id: String) -> int:
	return int(made.get(id, {}).get("q", 0))


func durability(id: String) -> float:
	return float(made.get(id, {}).get("dur", 1.0))


## What a piece is worth right now: its quality, and half of that once it is broken.
func worth(id: String) -> float:
	return QUALITY_MULT[quality(id)] * (1.0 if durability(id) > 0.0 else 0.5)


## The modifier a number of this piece was made with.
func mod(id: String, key: String) -> float:
	return float((made.get(id, {}).get("mods", {}) as Dictionary).get(key, 1.0))


## What a number of the plan (items.json) comes to in this very piece.
func piece(id: String, key: String) -> float:
	var it: Dictionary = GameData.items.get(id, {})
	match key:
		"speed": return float(it.get("speed", 1.0)) * mod(id, "speed")
		"weight": return float(it.get("weight", 0.5)) / mod(id, "weight")
		"block": return minf(0.6, float(it.get("block", 0.0)) * mod(id, "block") * (1.0 + 0.06 * quality(id)) * (1.0 if durability(id) > 0.0 else 0.4))
	return float(it.get(key, 0.0)) * worth(id) * mod(id, key)


## A piece's name with its strongest side: "Keen Iron Sword".
func piece_name(id: String) -> String:
	var w := Smith.word(made.get(id, {}))
	return (w + " " if w != "" else "") + GameData.item_name(id)


func base_of(id: String) -> String:
	return id.get_slice("#", 0)


func slot_of(id: String) -> String:
	var it: Dictionary = GameData.items.get(id, {})
	return "weapon" if it.get("type", "") == "tool" else str(it.get("slot", ""))


func worn(slot: String) -> String:
	return equipped if slot == "weapon" else str(gear.get(slot, ""))


## Wear or wield something you carry; the same again takes it off.
func equip(id: String) -> bool:
	var slot := slot_of(id)
	if slot == "" or count(id) < 1:
		return false
	if worn(slot) == id:
		unequip(slot)
		return true
	if slot == "weapon":
		equipped = id
	else:
		gear[slot] = id
		if slot == "neck":
			equipped_artifact = ""       # one thing round your neck at a time
	_gear_moved()
	return true


func unequip(slot: String) -> void:
	if slot == "weapon":
		equipped = ""
	else:
		gear.erase(slot)
	_gear_moved()


func wear_relic(id: String) -> void:
	equipped_artifact = "" if equipped_artifact == id else id
	if equipped_artifact != "":
		gear.erase("neck")
	_gear_moved()


func _gear_moved() -> void:
	max_health = (100.0 + level * 10.0) * walker_bonus("health")
	health = minf(health, max_health)
	mana = minf(mana, max_mana())
	Events.gear_changed.emit()
	Events.inventory_changed.emit()


## Bonuses of everything worn and wielded; a finer piece gives more of them.
func gear_bonus(key: String) -> float:
	var b := 1.0
	for id: String in gear.values() + [equipped]:
		var v := float(GameData.items.get(id, {}).get("bonus", {}).get(key, 1.0)) if id != "" else 1.0
		if v != 1.0:
			b *= 1.0 + (v - 1.0) * worth(id) * mod(id, "power")
		if id != "" and durability(id) > 0.0:
			b *= 1.0 + float((made.get(id, {}).get("plus", {}) as Dictionary).get(key, 0.0))
	return b


## Bonuses that start from nothing (life steal): the shares of all pieces together.
func gear_plus(key: String) -> float:
	var b := 0.0
	for id: String in gear.values() + [equipped]:
		if id != "" and durability(id) > 0.0:
			b += float((made.get(id, {}).get("plus", {}) as Dictionary).get(key, 0.0))
	return b + meal_plus(key)


## Pieces of a guild's armor set worn now.
func set_pieces(set_id: String) -> int:
	var n := 0
	for id: String in gear.values():
		if str(GameData.items.get(id, {}).get("guild_set", "")) == set_id:
			n += 1
	return n


## A guild set gives half its bonus with three pieces on, all of it with five.
func set_bonus(stat: String) -> float:
	for s: String in GameData.armor_sets:
		var b: Dictionary = GameData.armor_sets[s]["bonus"]
		if b["stat"] == stat:
			var n := set_pieces(s)
			return float(b["value"]) * (1.0 if n >= 5 else (0.5 if n >= 3 else 0.0))
	return 0.0


## The share of a blow from the front that what you carry on your arm takes.
func block() -> float:
	var id := str(gear.get("offhand", ""))
	return piece(id, "block") if id != "" else 0.0


func armor() -> float:
	var a := meal_plus("armor")
	for id: String in gear.values():
		a += piece(id, "armor")
	if enchants.has("armor"):
		a += float(GameData.spells.get(enchants["armor"]["id"], {}).get("armor", 0.0))
	return a


## The share of a blow that gets through: 100 armor halves it.
func armor_mult() -> float:
	return 100.0 / (100.0 + armor())


func weapon_damage() -> float:
	return (piece(equipped, "damage") if equipped != "" else 5.0) * walker_bonus("damage") * (1.0 + level * 0.02)


func attack_speed() -> float:
	return piece(equipped, "speed") * companion_bonus("haste") / 0.55


func spell_power() -> float:
	return (1.0 + level * 0.04) * walker_bonus("spell_power")


func wear_down(id: String, amount: float) -> void:
	if id == "" or not is_gear(id):
		return
	var m: Dictionary = made.get_or_add(id, {"q": 0, "dur": 1.0})
	var was := float(m["dur"])
	m["dur"] = maxf(0.0, was - Settings.rule("wear") * amount / (1.0 + 0.35 * int(m["q"])) / mod(id, "wear"))
	if was > 0.0 and float(m["dur"]) <= 0.0:
		Events.say("Your %s is worn out - repair it in your inventory (I)" % GameData.item_name(id))
		Events.gear_changed.emit()


## Repairs take a share of what the piece was made of.
func repair_cost(id: String) -> Dictionary:
	var out := {}
	var needs: Dictionary = GameData.recipe_for(id).get("needs", {})
	for k: String in needs:
		out[k] = ceili(float(needs[k]) * 0.5 * (1.0 - durability(id)))
	return out


func repair(id: String) -> bool:
	if durability(id) >= 1.0 or not pay(repair_cost(id)):
		return false
	made[id]["dur"] = 1.0
	Sound.play("harvest_stone", null, 1.5, -6.0)
	_gear_moved()
	return true


## A new piece of gear, rolled with this skill (found gear: with a skill that
## suits it). Another of the same kind is kept beside the first, under
## "<item>#2" and so on. Returns the id of the new piece.
func gain_gear(id: String, q: int, skill := -1.0) -> String:
	id = base_of(id)
	var lv := skill if skill >= 0.0 else Smith.difficulty(id)
	var as_id := id
	if made.has(id) or count(id) > 0:
		var n := 2
		while made.has("%s#%d" % [id, n]):
			n += 1
		as_id = "%s#%d" % [id, n]
		_name_piece(as_id)
	made[as_id] = Smith.roll(id, q, lv)
	add_item(as_id, 1, true)
	Events.say("+1 %s (%s)" % [piece_name(as_id), QUALITY[q]])
	Events.gear_changed.emit()
	return as_id


## Hand over something found or earned; gear is rolled like any other piece, a
## little better than plain work.
func give(id: String, n := 1, luck := 20.0) -> void:
	if not is_gear(id):
		add_item(id, n, true)
		return
	for i in n:
		var lv := Smith.difficulty(id) + luck
		gain_gear(id, Smith.roll_quality(id, lv), lv)


## A second piece of a kind is an item of its own; the rest of the game looks it
## up like any other.
func _name_piece(id: String) -> void:
	if not GameData.items.has(id) and GameData.items.has(base_of(id)):
		GameData.items[id] = (GameData.items[base_of(id)] as Dictionary).duplicate()


## Forget the second pieces of the last game (new game, load).
func _forget_pieces() -> void:
	for id: String in GameData.items.keys():
		if id.contains("#"):
			GameData.items.erase(id)


## Take a piece apart: 40% of what went into it, more from a fine one.
## Starmetal folded into a finished piece: one step finer, every number a little
## better and one bonus more. Needs a forge.
func temper_cost(id: String) -> int:
	return 2 + quality(id)


func temper_block(id: String) -> String:
	if not is_gear(id) or not made.has(id):
		return "Only gear can be tempered"
	if quality(id) >= 4:
		return "%s is as fine as it can be" % piece_name(id)
	if count("starmetal") < temper_cost(id):
		return "Tempering it takes %d Starmetal" % temper_cost(id)
	return "" if near_station("forge") else "Tempering needs a burning forge"


func temper(id: String) -> bool:
	var why := temper_block(id)
	if why != "":
		Events.say(why)
		return false
	remove_item("starmetal", temper_cost(id))
	var m: Dictionary = made[id]
	var fresh := Smith.roll(id, quality(id) + 1, maxf(craft_skill(Smith.skill_of(id)), Smith.difficulty(id)))
	m["q"] = quality(id) + 1
	m["dur"] = 1.0
	for k: String in m.get("mods", {}):
		m["mods"][k] = snappedf(maxf(float(m["mods"][k]) + 0.02, float(fresh["mods"].get(k, 0.0))), 0.01) if k != "weight" else m["mods"][k]
	var plus: Dictionary = m.get_or_add("plus", {})
	for k: String in fresh["plus"]:
		if plus.size() < clampi(int(m["q"]) - 1, 0, 3) and not plus.has(k):
			plus[k] = fresh["plus"][k]
	Events.say("%s is %s now" % [GameData.item_name(id), QUALITY[int(m["q"])]])
	Sound.play("harvest_stone", null, 0.8)
	Sound.play("chime", null, 0.7, -4.0)
	practise(Smith.skill_of(id), Smith.lesson(id, craft_skill(Smith.skill_of(id))))
	_gear_moved()
	return true


func salvage_yield(id: String) -> Dictionary:
	var out := {}
	var r := GameData.recipe_for(id)
	for k: String in r.get("needs", {}):
		var n := int(float(r["needs"][k]) * (0.4 + 0.08 * quality(id)) * lerpf(0.5, 1.0, durability(id)))
		if n > 0:
			out[k] = n
	return out


func salvage(id: String) -> bool:
	if not is_gear(id) or count(id) < 1 or worn(slot_of(id)) == id:
		return false
	var got := salvage_yield(id)
	remove_item(id, 1)
	made.erase(id)
	for k: String in got:
		add_item(k, got[k], true)
	Events.say("Took apart %s: %s" % [GameData.item_name(id), ", ".join(got.keys().map(func(k: String) -> String: return "%d %s" % [got[k], GameData.item_name(k)])) if not got.is_empty() else "nothing worth keeping"])
	practise(Smith.skill_of(id), Smith.lesson(id, craft_skill(Smith.skill_of(id))) * 0.2)
	Sound.play("harvest_stone", null, 1.3, -6.0)
	return true


# ---------------------------------------------------------------- money

var coins := 0                     # tallies
var shops: Dictionary = {}         # shopkeeper id -> today's shelf and purse (scripts/npc/trade.gd)
var lessons := 0                   # study cards bought


func gain_coins(n: int, why := "") -> void:
	if n <= 0:
		return
	coins += n
	if why != "":
		Events.say("+%d tallies%s" % [n, " " + why])
	Events.inventory_changed.emit()


func pay_coins(n: int) -> bool:
	if coins < n:
		return false
	coins -= n
	Events.inventory_changed.emit()
	return true


# ---------------------------------------------------------------- crafting skills

## The skill itself, 0..100.
func skill_level(k: String) -> int:
	return Smith.level_at(float(craft_xp.get(k, 0.0)))


## The skill with everything that helps it.
func craft_skill(k: String) -> int:
	return skill_level(k) + int(set_bonus("craft_skill"))


func practise(k: String, xp_: float) -> void:
	var was := skill_level(k)
	craft_xp[k] = float(craft_xp.get(k, 0.0)) + xp_
	var now := skill_level(k)
	if now > was:
		var t := Smith.title(now)
		Events.say("%s %d%s" % [Smith.SKILLS[k][0], now, " - you are now %s %s" % ["an" if t[0] in ["A", "E"] else "a", t] if t != Smith.title(was) else ""])
		if t != Smith.title(was):
			Sound.play("chime")


# ---------------------------------------------------------------- engrams

const FIRST_POINTS := 10


static func points_for(lv: int) -> int:
	return 10 + lv / 2


func engram(id: String) -> Dictionary:
	return GameData.spells[id] if GameData.spells.has(id) else GameData.recipe_for(id)


func knows(id: String) -> bool:
	return known.has(id) or (int(engram(id).get("points", 0)) == 0 and not engram(id).get("found", false) and not engram(id).has("earned"))


## Why you can't learn this yet ("" = you can).
func engram_block(id: String) -> String:
	var e := engram(id)
	if e.is_empty() or knows(id):
		return "Known"
	if e.has("earned"):
		return earned_by(id)
	if level < int(e.get("level", 1)):
		return "Level %d" % int(e["level"])
	if e.has("rep") and int(reputation.get(e["guild"], 0)) < int(e["rep"]):
		return "%d reputation with %s" % [int(e["rep"]), GameData.guild_name(e["guild"])]
	if e.get("found", false):
		return "Find what goes into it"
	if bosses_beaten() < int(e.get("bosses", 0)):
		return "Defeat a guardian"
	for k: String in e.get("after", []):
		if not knows(k):
			return "Learn %s first" % engram(k).get("name", GameData.item_name(k))
	return "" if engram_points >= int(e["points"]) else "%d points" % int(e["points"])


## Magic that is not for points (data/magic.json "earned"): what teaches it.
func earned_by(id: String) -> String:
	var e: Dictionary = engram(id).get("earned", {})
	if e.has("quest"):
		var q := quest_def(e["quest"])
		return "Quest: %s" % q.get("title", "?") + (" (%s)" % GameData.guild_name(q["guild"]) if str(q.get("guild", "*")) != "*" else " (any guild)")
	if e.has("guardian"):
		return "Defeat %s" % GameData.bosses.get(e["guardian"], {}).get("name", "a guardian")
	return "Find every note one explorer left"


## The spell a quest teaches ("" = none).
func spell_of_quest(quest_id: String) -> String:
	for id: String in GameData.spells:
		if GameData.spells[id].get("earned", {}).get("quest", "") == quest_id:
			return id
	return ""


## Something was done that may teach a spell: kind = quest | guardian | notes.
func earn_spell(kind: String, what: String) -> void:
	for id: String in GameData.spells:
		if str(GameData.spells[id].get("earned", {}).get(kind, "")) != what or known.has(id):
			continue
		known[id] = true
		if belt.size() < 8:
			belt.append(id)
		Events.say("You have learned %s (L)" % GameData.spells[id]["name"])
		Sound.play("chime", null, 0.8)
		Events.gear_changed.emit()


## Saves from before spells were earned: what was done then counts too.
func _earn_what_was_done() -> void:
	for id: String in GameData.spells:
		var e: Dictionary = GameData.spells[id].get("earned", {})
		if e.has("quest") and done_quests.has(e["quest"]) or e.has("guardian") and bosses_defeated.has(e["guardian"]) or e.has("notes") and _a_whole_set():
			known[id] = true


func _a_whole_set() -> bool:
	return GameData.guilds.any(func(g: Dictionary) -> bool:
		var of: Array = GameData.notes_cfg.get("notes", []).filter(func(n: Dictionary) -> bool: return n["guild"] == g["id"])
		return not of.is_empty() and of.all(func(n: Dictionary) -> bool: return notes_read.has(n["id"])))


func learn(id: String) -> bool:
	if engram_block(id) != "":
		return false
	engram_points -= int(engram(id)["points"])
	known[id] = true
	var group := str(engram(id).get("group", ""))
	if group != "":                           # a whole set of armor at once
		for r: Dictionary in GameData.recipes:
			if r.get("group", "") == group:
				known[r["out"]] = true
	if GameData.spells.has(id) and belt.size() < 8:
		belt.append(id)
	Events.say("Learned: %s" % engram(id).get("name", GameData.item_name(id)))
	Sound.play("chime")
	Events.gear_changed.emit()
	Events.inventory_changed.emit()
	return true


## A save from before engrams: what that level could make then stays known, and
## the points of every level are there for the new things.
func _old_save_engrams() -> void:
	known = {}
	for r: Dictionary in GameData.recipes:
		if int(r.get("level", 1)) <= level and not str(GameData.items.get(r["out"], {}).get("type", "")) == "armor" and not GameData.items.get(r["out"], {}).get("roster", false):
			known[r["out"]] = true
	engram_points = FIRST_POINTS
	for lv in range(2, level + 1):
		engram_points += points_for(lv)


func _fresh_gear() -> void:
	gear = {}
	made = {}
	craft_xp = {}
	meals = {}
	pantry = {}
	coins = 0
	shops = {}
	lessons = 0
	_forget_pieces()
	known = {}
	engram_points = FIRST_POINTS
	mastery = {}
	enchants = {}
	quick = ["", "", "", ""]
	bar = ["", "", "", "", ""]
	belt = GameData.spells.keys().filter(func(k: String) -> bool: return int(GameData.spells[k].get("points", 0)) == 0 and not GameData.spells[k].has("earned"))


# ---------------------------------------------------------------- artifacts

var artifacts: Array = []          # guardian relics owned (boss species ids)
var candles: Dictionary = {}       # guild -> the last day a candle was lit in its temple
var notes_read: Array = []         # explorer note ids read (data/explorer_notes.json)
var lore_read: Array = []          # memory shard indices read (data/lore.json)
const EXPLORE_CELL := 80.0
var people_met: Dictionary = {}    # townsfolk: id -> [conversations had, game minute of the last new one]
var side: Dictionary = {}          # side quests under way: id -> {step, got, n, picks} (scripts/npc/side_quests.gd)
var side_done: Dictionary = {}     # finished ones: id -> {picks, told}
var side_track := ""               # the one the compass points at
var species_seen: Array = []      # M20 bestiary: species ids met
var hints_shown: Array = []       # M20 first-hour hints already shown
var districts_seen: Array = []    # guild ids whose first-visit fly-over has played
var worn_outfit := ""             # guild id whose outfit the walker wears ("" = own colours)
var explored: Dictionary = {}      # "cx,cz" -> true: world-map cells the walker has seen
var incursions_cleared := 0        # city incursions repelled (all time)
var accord_rebound := false        # the Rebinding is complete (permanent mana boon)
var equipped_artifact := ""


static func artifact_defs() -> Dictionary:
	return GameData.artifacts_cfg.get("artifacts", {})


func artifact_bonus(key: String) -> float:
	var boon := 1.5 if accord_rebound and key in ["mana", "mana_regen"] else 1.0
	if equipped_artifact == "":
		return boon
	return boon * float(artifact_defs().get(equipped_artifact, {}).get("bonus", {}).get(key, 1.0))


func artifact_name(id: String) -> String:
	return str(artifact_defs().get(id, {}).get("name", id))


## A guardian's first defeat yields its relic; worn at once if nothing is.
func grant_artifact(id: String) -> bool:
	if not artifact_defs().has(id) or artifacts.has(id):
		return false
	artifacts.append(id)
	if equipped_artifact == "":
		equipped_artifact = id
	Events.say("Artifact claimed: %s - %s" % [artifact_name(id), artifact_defs()[id].get("lore", "")])
	return true


## Y: wear the next owned artifact.
func cycle_artifact() -> String:
	if artifacts.is_empty():
		Events.say("You carry no artifacts - guardians guard them")
		return ""
	var i := artifacts.find(equipped_artifact)
	equipped_artifact = artifacts[(i + 1) % artifacts.size()]
	gear.erase("neck")
	Events.gear_changed.emit()
	mana = minf(mana, max_mana())
	max_health = (100.0 + level * 10.0) * walker_bonus("health")
	health = minf(health, max_health)
	Events.say("Wearing %s" % artifact_name(equipped_artifact))
	return equipped_artifact


# ---------------------------------------------------------------- inventory

## Total weight of everything carried (items.json "weight", default 0.5).
## The Riftwalker's own element (mana affinity).
func walker_element() -> String:
	return str(GameData.mana_cfg.get("affinity", {}).get(str(walker().get("element", "")), "aether"))


func max_mana() -> float:
	var c := GameData.mana_cfg
	return (float(c.get("base_max", 100.0)) + float(c.get("max_per_level", 4.0)) * (level - 1)) * walker_bonus("mana")


## Mana regen per second at a position: the land answers its own element.
func mana_regen_at(x: float, z: float) -> float:
	var c := GameData.mana_cfg
	var r := float(c.get("regen", 1.6)) * walker_bonus("mana_regen")
	var el := GameData.element_at(x, z)
	if el == walker_element():
		r *= float(c.get("affinity_mult", 2.2))
	return r * (1.0 + float(attunement.get(el, 0.0)))


func spend_mana(cost: float) -> bool:
	if mana < cost:
		return false
	mana -= cost
	return true


func carry_weight() -> float:
	var w := 0.0
	for id in inventory:
		w += (piece(id, "weight") if made.has(id) else float(GameData.items.get(id, {}).get("weight", 0.5))) * int(inventory[id])
	return w


func max_carry() -> float:
	return (150.0 + level * 5.0) * walker_bonus("carry")


func overloaded() -> bool:
	return carry_weight() > max_carry()


func count(id: String) -> int:
	return int(inventory.get(id, 0))


func add_item(id: String, n: int = 1, quiet: bool = false) -> void:
	if n <= 0:
		return
	inventory[id] = count(id) + n
	if not quiet:
		Events.say("+%d %s" % [n, GameData.item_name(id)])
	Events.inventory_changed.emit()
	_taste(id)
	_progress_quests("collect", base_of(id), 0)


func remove_item(id: String, n: int = 1) -> bool:
	if count(id) < n or is_keepsake(id):
		return false
	inventory[id] = count(id) - n
	if inventory[id] <= 0:
		inventory.erase(id)
		if equipped == id:
			equipped = ""
		if gear.values().has(id):
			gear.erase(slot_of(id))
		if is_gear(id):
			Events.gear_changed.emit()
	Events.inventory_changed.emit()
	return true


## The starter books are yours for good: nothing drops, sells or uses them up.
func is_keepsake(id: String) -> bool:
	return str(GameData.items.get(id, {}).get("type", "")) == "book"


## Every Riftwalker carries the two starter books (also given to older saves).
func give_books() -> void:
	for id: String in GameData.items:
		if is_keepsake(id) and count(id) == 0:
			add_item(id, 1, true)


func has_all(cost: Dictionary) -> bool:
	for k in cost:
		if count(k) < int(cost[k]):
			return false
	return true


func pay(cost: Dictionary) -> bool:
	if not has_all(cost):
		return false
	for k in cost:
		remove_item(k, int(cost[k]))
	return true


func craft(item_id: String) -> bool:
	var r := GameData.recipe_for(item_id)
	if r.is_empty():
		return false
	if level < int(r.get("level", 1)):
		Events.say("Requires level %d" % int(r["level"]))
		return false
	if r.get("found", false) and not knows(item_id):
		Events.say("Find everything that goes into %s first" % GameData.item_name(item_id))
		return false
	if not knows(item_id):
		Events.say("Learn how to make %s first (engrams, O)" % GameData.item_name(item_id))
		return false
	if bosses_beaten() < int(r.get("bosses", 0)):
		Events.say("Defeat a guild guardian to learn how to make " + GameData.item_name(item_id))
		return false
	var st: String = r.get("station", "")
	if st != "" and not near_station(st):
		if station_node(st) != null:
			Events.say("The %s is out - relight it (E) or have a fire-breathing tame light it" % GameData.building["pieces"].get(st, {}).get("name", st))
		else:
			Events.say("Needs a %s nearby" % GameData.building["pieces"].get(st, {}).get("name", st))
		return false
	if not pay(r["needs"]):
		Events.say("Missing materials for " + GameData.item_name(item_id))
		return false
	var n := int(r.get("count", 1))
	if st in ["campfire", "forge", "cook_pot"]:
		# M23: a fire-breathing companion's cooking / smelting bonus, and a
		# blazing hearth (stoked by fire breath / Kindle), add extra output.
		var y := companion_bonus("smelt_yield" if st == "forge" else "cook_yield") * station_blaze(st)
		var extra := float(n) * (y - 1.0)
		n += int(extra) + (1 if randf() < extra - int(extra) else 0)
	if Smith.skill_of(item_id) == "cook" and randf() < 0.6 * Smith.command_of(item_id, craft_skill("cook")):
		n += 1                                # a good cook gets more out of a pot
	if is_gear(item_id):
		var k := Smith.skill_of(item_id)
		gain_gear(item_id, Smith.roll_quality(item_id, craft_skill(k)), craft_skill(k))
	else:
		add_item(item_id, n)
	_progress_quests("craft", item_id, n)
	var sk := Smith.skill_of(item_id)
	practise(sk, Smith.lesson(item_id, skill_level(sk)))
	Sound.play("ui_click")
	gain_xp(10)
	return true


const STATION_RANGE := 6.0


## Number of different guild guardians defeated (gates aethersteel).
func bosses_beaten() -> int:
	return bosses_defeated.size()


## Building tier unlocked by level and (for aethersteel) guardian kills.
func tier_unlocked(tier_id: String) -> bool:
	var t: Dictionary = GameData.building["tiers"].get(tier_id, {})
	return level >= int(t.get("unlock_level", 1)) and bosses_beaten() >= int(t.get("unlock_bosses", 0))

## True when a placed crafting station of this kind is within reach of the player.
func near_station(kind: String) -> bool:
	var s := station_node(kind)
	return s != null and (not s.get("fire") or s.get("lit"))


## The nearest placed station of this kind within reach (lit or not), or null.
func station_node(kind: String) -> Node3D:
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if p == null:
		return null
	var best: Node3D = null
	for s in get_tree().get_nodes_in_group("station"):
		if (s.get_meta("station", "") == kind or (kind == "campfire" and s.get_meta("station", "") == "cook_pot")) and (s as Node3D).global_position.distance_to(p.global_position) <= STATION_RANGE:
			if best == null or s.get("lit"):
				best = s
	return best


## 1.5 while the nearby hearth of this kind is blazing (stoked by fire breath).
func station_blaze(kind: String) -> float:
	var s := station_node(kind)
	return 1.5 if s != null and float(s.get("blaze_t") if s.get("blaze_t") != null else 0.0) > 0.0 else 1.0


func eat(item_id: String) -> bool:
	var it: Dictionary = GameData.items.get(item_id, {})
	if it.get("type", "") != "food" or not remove_item(item_id):
		return false
	var fav: Dictionary = GameData._load("walker_creator.json").get("favourite", {})
	var loved := str(walker_look.get("food", "")) == item_id
	food = minf(100.0, food + float(it.get("food", 0)) * (float(fav.get("food_mult", 1.5)) if loved else 1.0))
	if loved:
		add_buff(str(fav.get("buff", "stamina_regen")), float(fav.get("buff_mult", 1.25)), float(fav.get("buff_time", 300)))
		Events.say("Your favourite! %s is extra filling and puts a spring in your step." % str(it.get("name", item_id)))
	if it.has("mana"):
		mana = minf(max_mana(), mana + float(it["mana"]))
	if it.get("dish", false):
		_serve(item_id)
	Events.stats_changed.emit()
	return true


# ---------------------------------------------------------------- progression

func gain_xp(amount: int) -> void:
	amount = int(round(amount * companion_bonus("xp") * Settings.rule("xp")))
	xp += amount
	while xp >= GameData.xp_for_level(level):
		xp -= GameData.xp_for_level(level)
		level += 1
		max_health = (100.0 + level * 10.0) * walker_bonus("health")
		health = max_health
		engram_points += points_for(level)
		Events.level_up.emit(level)
		Sound.play("level_up")
		Events.say("Level up! You are now level %d. +%d engram points (O)" % [level, points_for(level)])
	Events.stats_changed.emit()


func add_rep(guild_id: String, amount: int) -> void:
	reputation[guild_id] = int(reputation.get(guild_id, 0)) + amount


# ---------------------------------------------------------------- quests

func quest_def(id: String) -> Dictionary:
	for q in GameData.quests:
		if q["id"] == id:
			return q
	return {}


func available_quests(guild_id: String) -> Array:
	var out: Array = []
	for q in GameData.quests:
		if q["guild"] != "*" and q["guild"] != guild_id:
			continue
		var key := _quest_key(q, guild_id)
		if done_quests.has(key) or active_quests.has(key):
			continue
		if q.has("requires") and not _quest_done_any(q["requires"]):
			continue
		out.append(q)
	return out


func _quest_key(q: Dictionary, guild_id: String) -> String:
	# Generic sigil quests are repeatable once per guild; other generic quests once overall.
	return q["id"] + "@" + guild_id if q.get("reward", {}).get("sigil", false) else q["id"]


func _quest_done_any(id: String) -> bool:
	for k in done_quests:
		if k == id or k.begins_with(id + "@"):
			return true
	return false


func accept_quest(q: Dictionary, guild_id: String) -> void:
	var key := _quest_key(q, guild_id)
	active_quests[key] = {"id": q["id"], "progress": 0, "guild": guild_id}
	if q["kind"] == "tell":
		active_quests[key]["told"] = []
	for it in q.get("gives", {}):          # bridging quests: what you carry to the other guild
		add_item(it, int(q["gives"][it]), true)
	Events.say("Quest accepted: " + q["title"])
	Events.quest_updated.emit()


func quest_progress(key: String) -> int:
	var a: Dictionary = active_quests.get(key, {})
	if a.is_empty():
		return 0
	var q := quest_def(a["id"])
	if q["kind"] in ["collect", "deliver"]:
		return mini(count(q["target"]), int(q["count"]))
	return int(a["progress"])


## The guild that takes a quest in: its own giver, or another guild for a
## bridging quest ("turn_in" in quests.json).
func quest_turn_in_guild(key: String) -> String:
	var a: Dictionary = active_quests.get(key, {})
	if a.is_empty():
		return ""
	return str(quest_def(a["id"]).get("turn_in", a["guild"]))


## Bridging quest "tell": reading the list to a townsperson. Each person counts
## once. Returns what they say back, "" if no such quest is running or they
## already heard it.
func tell(person_id: String) -> String:
	for key in active_quests:
		var a: Dictionary = active_quests[key]
		var q := quest_def(a["id"])
		if q.get("kind", "") != "tell" or int(a["progress"]) >= int(q["count"]):
			continue
		var told: Array = a.get("told", [])
		if told.has(person_id):
			continue
		told.append(person_id)
		a["told"] = told
		a["progress"] = int(a["progress"]) + 1
		Events.quest_updated.emit()
		var lines: Array = GameData._load("quests.json").get("tell_lines", {}).get(q["id"], [])
		return str(lines[(int(a["progress"]) - 1) % lines.size()]) if not lines.is_empty() else "They listen to the names."
	return ""


func quest_ready(key: String) -> bool:
	var a: Dictionary = active_quests.get(key, {})
	return not a.is_empty() and quest_progress(key) >= int(quest_def(a["id"])["count"])


func turn_in(key: String) -> bool:
	if not quest_ready(key):
		return false
	var a: Dictionary = active_quests[key]
	var q := quest_def(a["id"])
	if q["kind"] in ["collect", "deliver"] and not remove_item(q["target"], int(q["count"])):
		return false
	var rw: Dictionary = q.get("reward", {})
	for gid in rw.get("rep_to", {}):
		add_rep(gid, int(rw["rep_to"][gid]))
	if q.has("done_text"):
		Events.say(str(q["done_text"]))
	for it in rw.get("items", {}):
		if is_gear(it):
			give(it, int(rw["items"][it]))
		else:
			add_item(it, int(rw["items"][it]))
	if rw.get("sigil", false):
		var sigil_item := _sigil_item_for(a["guild"])
		add_item(sigil_item, 1)
		sigils[a["guild"]] = true
	add_rep(a["guild"], int(rw.get("rep", 0)))
	gain_coins(int(rw.get("coins", 10 + int(rw.get("xp", 0)) / 12)), "for your trouble")
	gain_xp(int(rw.get("xp", 0)))
	active_quests.erase(key)
	done_quests[key] = true
	Events.say("Quest complete: " + q["title"])
	earn_spell("quest", q["id"])
	Events.quest_updated.emit()
	return true


func _sigil_item_for(guild_id: String) -> String:
	for g in GameData.guilds:
		if g["id"] == guild_id:
			return GameData.bosses[g["boss"]]["summon_item"]
	return ""


## Called by gameplay systems; kind = tame | slay | build | breed.
func _progress_quests(kind: String, target: String, amount: int) -> void:
	var changed := false
	for key in active_quests:
		var a: Dictionary = active_quests[key]
		var q := quest_def(a["id"])
		if q["kind"] != kind:
			continue
		if q["target"] != "any" and q["target"] != target:
			continue
		if amount > 0:
			a["progress"] = mini(int(a["progress"]) + amount, int(q["count"]))
		changed = true
	if changed:
		Events.quest_updated.emit()


## Add an explorer note to the journal. False if it was already there.
func read_note(id: String) -> bool:
	var n := GameData.explorer_note(id)
	if n.is_empty() or id == "closing" or notes_read.has(id):
		return false
	notes_read.append(id)
	var cfg := GameData.notes_cfg
	var mates: Array = cfg["notes"].filter(func(o): return o["guild"] == n["guild"])
	var set_done: bool = mates.all(func(o): return notes_read.has(o["id"]))
	notify("read_note", n["guild"])
	gain_xp(int(cfg["xp_per_note"]) + (int(cfg["xp_per_set"]) if set_done else 0))
	if all_notes_read():
		Events.say("Every page is found. There is something folded at the bottom of your pack - open the journal (J)")
	elif set_done:
		earn_spell("notes", "set")
		Events.say("You have every page %s left behind" % n["author"])
	return true


func all_notes_read() -> bool:
	var total: int = GameData.notes_cfg.get("notes", []).size()
	return total > 0 and notes_read.size() >= total


func notify(kind: String, target: String) -> void:
	_progress_quests(kind, target, 1)
	get_tree().call_group("side_quests", "on_deed", kind, target)


# ---------------------------------------------------------------- save / load

## Reveal the world-map cells within `radius` cells of a point.
func mark_explored(p: Vector3, radius: int = 1) -> void:
	var cx := floori(p.x / EXPLORE_CELL)
	var cz := floori(p.z / EXPLORE_CELL)
	for dz in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			explored["%d,%d" % [cx + dx, cz + dz]] = true


func is_explored(p: Vector3) -> bool:
	return explored.has("%d,%d" % [floori(p.x / EXPLORE_CELL), floori(p.z / EXPLORE_CELL)])


func save_game(slot: String = "") -> bool:
	if slot == "":
		slot = current_slot
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var player := get_tree().get_first_node_in_group("player") as Node3D
	var stands := player.global_position if player else Vector3(0, 5, 0)
	if player and player.get("in_room"):          # saved on the doorstep: rooms are only built on entering
		stands = get_tree().get_first_node_in_group("interiors").out_at
	var data := {
		"version": 1,
		"saved_at": int(Time.get_unix_time_from_system()),
		"seed": GameData.world_seed,
		"riftwalker": riftwalker_id, "walker_look": walker_look, "walker_name": walker_name,
		"inventory": inventory, "equipped": equipped,
		"level": level, "xp": xp, "health": health, "food": food, "mana": mana, "attunement": attunement, "artifacts": artifacts, "equipped_artifact": equipped_artifact, "lore_read": lore_read, "notes_read": notes_read, "candles": candles, "explored": explored.keys(), "worn_outfit": worn_outfit, "districts_seen": districts_seen, "hints_shown": hints_shown, "species_seen": species_seen, "people_met": people_met,
		"side": side, "side_done": side_done, "side_track": side_track, "bandit_camps": bandit_camps, "waystones": waystones_known,
		"gear": gear, "made": made, "craft_xp": craft_xp, "meals": meals, "pantry": pantry, "bar": bar, "coins": coins, "shops": shops, "lessons": lessons, "known": known, "engram_points": engram_points, "belt": belt, "mastery": mastery, "enchants": enchants, "quick": quick,
		"time_of_day": float(get_tree().current_scene.get("time_of_day")) if get_tree().current_scene and get_tree().current_scene.get("time_of_day") != null else 0.3,
		"day_count": int(get_tree().current_scene.get("day_count")) if get_tree().current_scene and get_tree().current_scene.get("day_count") != null else 0, "incursions_cleared": incursions_cleared, "accord_rebound": accord_rebound,
		"reputation": reputation, "sigils": sigils,
		"active_quests": active_quests, "done_quests": done_quests,
		"bosses_defeated": bosses_defeated,
		"player_pos": _v3(stands),
		"structures": [], "tames": [],
	}
	for s in structures:
		if is_instance_valid(s):
			data["structures"].append(s.to_save())
	for t in tames:
		if is_instance_valid(t):
			data["tames"].append(t.to_save())
	# Co-op: tames owned by other Riftwalkers stay in the host's world (by owner name).
	for n in get_tree().get_nodes_in_group("creature"):
		if n is Creature and n.tamed and not n.puppet and not tames.has(n) and n.owner_name != "":
			data["tames"].append(n.to_save())
	var f := FileAccess.open(SAVE_DIR + slot + ".json", FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "\t"))
	Events.say("Game saved")
	return true


func has_save(slot: String = "") -> bool:
	return FileAccess.file_exists(SAVE_DIR + (slot if slot != "" else current_slot) + ".json")


## Slot summary for the save picker: {riftwalker, level, saved_at, bosses} or {} if empty.
func save_info(slot: String) -> Dictionary:
	if not FileAccess.file_exists(SAVE_DIR + slot + ".json"):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(SAVE_DIR + slot + ".json"))
	if not d is Dictionary:
		return {}
	return {"riftwalker": str(d.get("riftwalker", "")), "level": int(d.get("level", 1)),
		"saved_at": int(d.get("saved_at", 0)), "bosses": (d.get("bosses_defeated", {}) as Dictionary).size(),
		"look": d.get("walker_look", {}) if d.get("walker_look", {}) is Dictionary else {}, "name": str(d.get("walker_name", ""))}


## The most recently written slot (autosave included), "" if there are none.
func latest_slot() -> String:
	var best := ""
	var best_t := -1
	for s in SLOTS + ["autosave"]:
		var info := save_info(s)
		if not info.is_empty() and int(info["saved_at"]) > best_t:
			best_t = int(info["saved_at"])
			best = s
	return best


func delete_save(slot: String) -> void:
	if has_save(slot):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_DIR + slot + ".json"))


## Fresh-run state (quit to title): the world scene is reloaded afterwards.
func reset_state() -> void:
	walker_look = {}
	walker_name = ""
	bandit_camps = {}
	waystones_known = ["plaza"]
	senses = {}
	buffs = {}
	_companion = {}
	veil_t = 0.0
	inventory = {}
	equipped = ""
	level = 1
	xp = 0
	max_health = 100.0
	health = 100.0
	stamina = 100.0
	food = 100.0
	mana = 100.0
	attunement = {}
	artifacts = []
	lore_read = []
	notes_read = []
	candles = {}
	people_met = {}
	side = {}
	side_done = {}
	side_track = ""
	_fresh_gear()
	get_tree().call_group("explorer_note", "refresh")
	explored = {}
	incursions_cleared = 0
	accord_rebound = false
	equipped_artifact = ""
	reputation = {}
	sigils = {}
	active_quests = {}
	done_quests = {}
	bosses_defeated = {}
	structures = []
	tames = []


## Returns the parsed save so the world can rebuild structures / tames.
func load_game(slot: String = "") -> Dictionary:
	if slot == "":
		slot = current_slot
	var f := FileAccess.open(SAVE_DIR + slot + ".json", FileAccess.READ)
	if f == null:
		return {}
	var d = JSON.parse_string(f.get_as_text())
	if not d is Dictionary:
		return {}
	riftwalker_id = d.get("riftwalker", riftwalker_id)
	walker_look = d.get("walker_look", {}) if d.get("walker_look", {}) is Dictionary else {}
	walker_name = str(d.get("walker_name", ""))
	inventory = {}
	for k in d.get("inventory", {}):
		inventory[k] = int(d["inventory"][k])
	equipped = d.get("equipped", "")
	level = int(d.get("level", 1))
	_fresh_gear()
	if d.has("engram_points"):
		gear = (d["gear"] as Dictionary).duplicate()
		for k: String in d["made"]:
			made[k] = (d["made"][k] as Dictionary).duplicate(true)
			made[k]["q"] = int(made[k]["q"])
			_name_piece(k)
		craft_xp = (d.get("craft_xp", {}) as Dictionary).duplicate()
		meals = (d.get("meals", {}) as Dictionary).duplicate(true)
		for c: String in meals.keys():
			if not GameData.items.has(meals[c]["id"]):
				meals.erase(c)
		pantry = (d.get("pantry", {}) as Dictionary).duplicate()
		for k: String in inventory:
			_taste(k)
		bar = (d.get("bar", bar) as Array).duplicate()
		coins = int(d.get("coins", 0))
		shops = (d.get("shops", {}) as Dictionary).duplicate(true)
		lessons = int(d.get("lessons", 0))
		known = (d["known"] as Dictionary).duplicate()
		engram_points = int(d["engram_points"])
		belt = (d["belt"] as Array).filter(func(k: Variant) -> bool: return GameData.spells.has(k))
		mastery = (d["mastery"] as Dictionary).duplicate()
		quick = (d.get("quick", quick) as Array).duplicate()
		enchants = (d["enchants"] as Dictionary).duplicate(true)
	else:
		_old_save_engrams()
	Events.gear_changed.emit.call_deferred()
	xp = int(d.get("xp", 0))
	max_health = (100.0 + level * 10.0) * walker_bonus("health")
	health = float(d.get("health", max_health))
	artifacts = d.get("artifacts", [])
	incursions_cleared = int(d.get("incursions_cleared", 0))
	accord_rebound = bool(d.get("accord_rebound", false))
	lore_read = []
	for li in d.get("lore_read", []):
		lore_read.append(int(li))
	candles = {}
	for cg: String in d.get("candles", {}):
		candles[cg] = int(d["candles"][cg])
	notes_read = []
	for ni in d.get("notes_read", []):
		if not GameData.explorer_note(str(ni)).is_empty() and not notes_read.has(str(ni)):
			notes_read.append(str(ni))
	get_tree().call_group("explorer_note", "refresh")
	worn_outfit = str(d.get("worn_outfit", ""))
	districts_seen = (d.get("districts_seen", []) as Array).duplicate()
	hints_shown = (d.get("hints_shown", []) as Array).duplicate()
	species_seen = (d.get("species_seen", []) as Array).duplicate()
	people_met = (d.get("people_met", {}) as Dictionary).duplicate(true)
	side = (d.get("side", {}) as Dictionary).duplicate(true)
	side_done = (d.get("side_done", {}) as Dictionary).duplicate(true)
	side_track = str(d.get("side_track", ""))
	bandit_camps = (d.get("bandit_camps", {}) as Dictionary).duplicate(true)
	waystones_known = (d.get("waystones", ["plaza"]) as Array).duplicate()
	explored = {}
	for ek in d.get("explored", []):
		explored[str(ek)] = true
	equipped_artifact = str(d.get("equipped_artifact", ""))
	mana = float(d.get("mana", max_mana()))
	attunement = d.get("attunement", {})
	food = float(d.get("food", 100))
	reputation = d.get("reputation", {})
	sigils = d.get("sigils", {})
	active_quests = d.get("active_quests", {})
	done_quests = d.get("done_quests", {})
	bosses_defeated = d.get("bosses_defeated", {})
	_earn_what_was_done()
	Events.inventory_changed.emit()
	Events.stats_changed.emit()
	Events.quest_updated.emit()
	return d


func _v3(v: Vector3) -> Array:
	return [snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)]



## M24: "" (occupied), "cleared" (crew beaten, chest shut) or "looted". A camp
## is re-taken bandits.json respawn_days game days after it was cleared.
func bandit_camp_state(id: String) -> String:
	var e: Dictionary = bandit_camps.get(id, {})
	if e.is_empty():
		return ""
	var main := get_tree().current_scene if is_inside_tree() else null
	var today := int(main.get("day_count")) if main and main.get("day_count") != null else 0
	if today - int(e.get("day", 0)) >= int(GameData.bandit_cfg.get("respawn_days", 2)):
		bandit_camps.erase(id)
		return ""
	return str(e.get("state", ""))


func set_bandit_camp(id: String, st: String) -> void:
	var main := get_tree().current_scene if is_inside_tree() else null
	var today := int(main.get("day_count")) if main and main.get("day_count") != null else 0
	var e: Dictionary = bandit_camps.get(id, {"day": today})
	e["state"] = st
	if st == "cleared":
		e["day"] = today
	bandit_camps[id] = e
