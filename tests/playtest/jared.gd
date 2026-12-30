extends "res://tests/playtest/keeper.gd"
## Jared: the best equipment and the most skill. Learns the engrams that lead to
## better gear first, keeps making the best piece not yet worn (gathering and
## hunting what it takes), and practises crafts so later pieces roll better.

const Smith := preload("res://scripts/items/smithing.gd")

var _cant: Dictionary = {}         # item -> frame before which it is not tried again
var _made := 0


func _ok(a: String) -> bool:
	return _last != a and frame >= int(_rest.get(a, 0))


func goal_choice() -> String:
	if _ok("outfit") and rng.randf() < 0.4:
		return "outfit"
	if _ok("practice") and rng.randf() < 0.15:
		return "practice"
	return ""


## What a plan is worth before it has been made.
func _plan(id: String) -> float:
	var it: Dictionary = GameData.items.get(id, {})
	return float(it.get("damage", 0)) + float(it.get("armor", 0)) * 4.0 + float(it.get("value", 0)) * 0.01


## The best of what is already worn or carried in this place.
func _have(id: String) -> float:
	var it: Dictionary = GameData.items.get(id, {})
	var best := 0.0
	for other: String in GameState.inventory:
		if not GameState.is_gear(other):
			continue
		var o: Dictionary = GameData.items.get(other, {})
		var same: bool = GameState.slot_of(other) == GameState.slot_of(id) if GameState.slot_of(id) != "" else str(o.get("held", "")) == str(it.get("held", "?"))
		if same:
			best = maxf(best, _score(other))
	return best


func _makeable(r: Dictionary) -> bool:
	var id := str(r["out"])
	return GameState.is_gear(id) and int(r.get("level", 1)) <= GameState.level and GameState.bosses_beaten() >= int(r.get("bosses", 0)) \
		and (GameState.knows(id) or GameState.engram_block(id) == "")


## Engrams: the one whose piece is the biggest step up.
func learn_something(action: String) -> void:
	if action != "engrams":
		await super.learn_something(action)
		return
	for turn in 4:
		var best := ""
		var gain := 0.0
		for r: Dictionary in GameData.recipes:
			var id := str(r["out"])
			if GameState.knows(id) or GameState.engram_block(id) != "" or not GameState.is_gear(id):
				continue
			if _plan(id) - _have(id) > gain:
				gain = _plan(id) - _have(id)
				best = id
		if best == "":
			if turn == 0:
				await super.learn_something(action)
			return
		await learn_something_exact(best)
		if not GameState.knows(best):
			return


func do_outfit() -> void:
	var want: Array = []
	for r: Dictionary in GameData.recipes:
		var id := str(r["out"])
		if _makeable(r) and frame >= int(_cant.get(id, 0)) and _plan(id) > _have(id) * 1.05:
			want.append([_plan(id) - _have(id), id])
	want.sort_custom(func(a, b): return a[0] > b[0])
	for pick: Array in want.slice(0, 3):
		if expired():
			return
		await defend()
		var id: String = pick[1]
		if await craft(id):
			_made += 1
			say("Made a %s. Better than what I had." % GameData.item_name(id), "tip", {"made": id})
			_next.erase("gear")
			await wear_best()
		else:
			_cant[id] = frame + 1500 * TPS


## Make something cheap, several times over, to get better at the craft.
func do_practice() -> void:
	var cheap: Array = GameData.recipes.filter(func(r):
		return _makeable(r) and (r["needs"] as Dictionary).keys().all(func(k): return k in GATHERABLE))
	if cheap.is_empty():
		return
	cheap.sort_custom(func(a, b):
		var cost := func(r: Dictionary) -> int:
			var n := 0
			for k in r["needs"]:
				n += int(r["needs"][k])
			return n
		return cost.call(a) < cost.call(b))
	var id := str(cheap[rng.randi() % mini(4, cheap.size())]["out"])
	for i in 3:
		if expired() or not await craft(id):
			return
		_made += 1


func progress() -> Array:
	var worn: Array = []
	for slot in ["head", "chest", "hands", "legs", "feet", "offhand"]:
		var id := str(GameState.worn(slot))
		if id != "":
			worn.append(GameState.piece_name(id))
	var best := ""
	for id: String in player().tools_owned() if player() else []:
		if best == "" or _score(id) > _score(best):
			best = id
	var skills: Array = []
	for k: String in Smith.SKILLS:
		skills.append("%s %d" % [Smith.SKILLS[k][0], int(GameState.craft_skill(k))])
	var engrams := 0
	for id in GameState.known:
		if int(GameState.engram(id).get("points", 0)) > 0:
			engrams += 1
	return ["level %d" % GameState.level, "best weapon or tool: %s" % (GameState.piece_name(best) if best != "" else "bare hands"),
		"wearing: %s" % (", ".join(worn) if not worn.is_empty() else "nothing"), "%d engrams learned" % engrams,
		"crafting skills: %s" % ", ".join(skills), "%d pieces made" % _made]
