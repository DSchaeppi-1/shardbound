extends RefCounted
## What there is to say about an item or an engram, for the tooltips and the
## detail panels: numbers (with quality and wear in them) and plain words.

const NAMES := {"health": "Health", "mana": "Mana", "mana_regen": "Mana regeneration", "harvest": "Harvest", "damage": "Damage dealt", "spell_power": "Spell power",
	"spell_cost": "Spell cost", "taming": "Taming", "stamina": "Stamina", "weight": "Carry weight", "carry": "Carry weight", "xp": "Experience", "speed": "Speed", "lifesteal": "Life steal"}
const SLOTS := {"head": "Head armor", "chest": "Chest armor", "neck": "Necklace", "legs": "Trousers", "hands": "Gloves", "feet": "Boots", "weapon": "Weapon", "offhand": "Off hand"}


static func kind(id: String) -> String:
	var it: Dictionary = GameData.items.get(id, {})
	if GameState.is_gear(id):
		return "%s %s" % [GameState.QUALITY[GameState.quality(id)], str(SLOTS[GameState.slot_of(id)]).to_lower()]
	if id.ends_with("sigil") or id.ends_with("trophy"):
		return "Keepsake"
	if it.get("dish", false):
		return GameState.Kitchen.COURSES[it["course"]]
	if it.get("ingredient", false):
		return "Ingredient"
	return {"food": "Food", "saddle": "Saddle", "ammo": "Ammunition"}.get(str(it.get("type", "")), "Material")


static func color(id: String) -> Color:
	return GameState.QUALITY_COLORS[GameState.quality(id)] if GameState.is_gear(id) else Color(0.82, 0.82, 0.8)


## key -> [label, value, format, lower is better, lowest and highest the value could have been (only what was rolled)]
## plan = the item as its engram describes it, with the range you would make it in now.
static func numbers(id: String, plan := false) -> Dictionary:
	var it: Dictionary = GameData.items.get(id, {})
	var out := {}
	var gear := GameState.is_gear(id)
	var w := GameState.worth(id) if gear and not plan else 1.0
	var Smith := GameState.Smith
	var s := Vector2.ONE
	if gear:
		s = Smith.span(id, GameState.craft_skill(Smith.skill_of(id)))
	# value, how far the modifier moves it, and the modifier's name
	var put := func(k: String, label: String, base: float, fmt: String, m: String, less := false, zero := 0.0, how := 1.0) -> void:
		var v := base * (GameState.mod(id, m) if gear and not plan else 1.0) - zero
		var r := []
		if gear and plan:
			r = [base * (1.0 + (s.x - 1.0) * how) - zero, base * (1.0 + (s.y - 1.0) * how) - zero]
		out[k] = [label, v, fmt, less, r]
	if it.has("damage"):
		put.call("damage", "Damage", float(it["damage"]) * w, "%.0f", "damage")
		put.call("speed", "Attack speed", float(it.get("speed", 1.0)) / 0.55, "%.2f", "speed", false, 0.0, 0.5)
		if float(it.get("torpor", 0)) > 0.0:
			put.call("torpor", "Torpor", float(it["torpor"]) * w, "%.0f", "torpor")
		var h: Dictionary = it.get("harvest", {})
		for k: String in h:
			put.call("h_" + k, GameData.item_name(k) + " gathered", float(h[k]) * w * 100.0, "%+.0f%%", "harvest", false, 100.0)
	if float(it.get("armor", 0)) > 0.0:
		put.call("armor", "Armor", float(it["armor"]) * w, "%.0f", "armor")
	if it.has("block"):
		if plan:
			put.call("block", "Blocked from the front", float(it["block"]) * 100.0, "%.0f%%", "block")
		else:
			out["block"] = ["Blocked from the front", GameState.piece(id, "block") * 100.0, "%.0f%%", false, []]
	var b: Dictionary = it.get("bonus", {})
	for k: String in b:
		put.call("b_" + k, NAMES.get(k, k.capitalize()), (float(b[k]) - 1.0) * w * 100.0, "%+.0f%%", "power", k == "spell_cost")
	if not plan:
		var plus: Dictionary = GameState.made.get(id, {}).get("plus", {})
		for k: String in plus:
			out["p_" + k] = [NAMES.get(k, k.capitalize()), float(plus[k]) * 100.0, "%+.1f%%", false, []]
	if it.has("damage_mult"):
		out["ammo"] = ["Damage of the shot", (float(it["damage_mult"]) - 1.0) * 100.0, "%+.0f%%", false, []]
	if it.has("food"):
		out["food"] = ["Food", float(it["food"]), "%+.0f", false, []]
	if it.has("mana") and not it.has("bonus"):
		out["mana"] = ["Mana", float(it["mana"]), "%+.0f", false, []]
	return out


## "2 of 5 Stormroot pieces: +10% movement speed", or "" for anything else.
static func set_line(id: String) -> String:
	var s := str(GameData.items.get(id, {}).get("guild_set", ""))
	if s == "":
		return ""
	return "%s set, %d of 5 worn: %s (half of it with three)" % [GameData.guild_name(GameData.items[id]["guild"]), GameState.set_pieces(s), GameData.armor_sets[s]["bonus"]["text"]]


static func about(id: String) -> String:
	var it: Dictionary = GameData.items.get(id, {})
	if it.has("text"):
		return str(it["text"]) + (" " + GameState.Kitchen.where(id) if it.get("ingredient", false) else "")
	if id.ends_with("sigil"):
		return "Proof that a guild trusts you."
	if id.ends_with("trophy"):
		return "Taken from a guardian. Nobody will ask to buy it."
	if id == "torch":
		return "Light in the off hand, for as long as you hold it."
	if it.get("type", "") == "ammo":
		return "For any %s. The best you carry is used first; one in three that hits can be used again." % ("crossbow" if it["ammo"] == "bolts" else "bow")
	if it.get("type", "") == "saddle":
		return "For a %s of yours." % str(GameData.species.get(it.get("species", ""), {}).get("name", "tame"))
	var used: Array = []
	for r: Dictionary in GameData.recipes:
		if r["needs"].has(id) and used.size() < 4:
			used.append(GameData.item_name(str(r["out"])))
	return "Goes into %s." % ", ".join(used) if not used.is_empty() else ""
