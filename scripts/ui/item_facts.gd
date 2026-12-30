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
	return {"food": "Food", "saddle": "Saddle"}.get(str(it.get("type", "")), "Material")


static func color(id: String) -> Color:
	return GameState.QUALITY_COLORS[GameState.quality(id)] if GameState.is_gear(id) else Color(0.82, 0.82, 0.8)


## key -> [label, value, format, lower is better]
static func numbers(id: String) -> Dictionary:
	var it: Dictionary = GameData.items.get(id, {})
	var out := {}
	var w := GameState.worth(id) if GameState.is_gear(id) else 1.0
	if it.has("damage"):
		out["damage"] = ["Damage", float(it["damage"]) * w, "%.0f", false]
		out["speed"] = ["Attack speed", float(it.get("speed", 1.0)) / 0.55, "%.2f", false]
		if float(it.get("torpor", 0)) > 0.0:
			out["torpor"] = ["Torpor", float(it["torpor"]) * w, "%.0f", false]
		var h: Dictionary = it.get("harvest", {})
		for k: String in h:
			out["h_" + k] = [GameData.item_name(k) + " gathered", (float(h[k]) * w - 1.0) * 100.0, "%+.0f%%", false]
	if float(it.get("armor", 0)) > 0.0:
		out["armor"] = ["Armor", float(it["armor"]) * w, "%.0f", false]
	var b: Dictionary = it.get("bonus", {})
	for k: String in b:
		out["b_" + k] = [NAMES.get(k, k.capitalize()), (float(b[k]) - 1.0) * w * 100.0, "%+.0f%%", k == "spell_cost"]
	if it.has("food"):
		out["food"] = ["Food", float(it["food"]), "%+.0f", false]
	if it.has("mana") and not it.has("bonus"):
		out["mana"] = ["Mana", float(it["mana"]), "%+.0f", false]
	return out


static func about(id: String) -> String:
	var it: Dictionary = GameData.items.get(id, {})
	if it.has("text"):
		return str(it["text"])
	if id.ends_with("sigil"):
		return "Proof that a guild trusts you."
	if id.ends_with("trophy"):
		return "Taken from a guardian. Nobody will ask to buy it."
	if id == "torch":
		return "Light in the off hand, for as long as you hold it."
	var used: Array = []
	for r: Dictionary in GameData.recipes:
		if r["needs"].has(id) and used.size() < 4:
			used.append(GameData.item_name(str(r["out"])))
	return "Goes into %s." % ", ".join(used) if not used.is_empty() else ""
