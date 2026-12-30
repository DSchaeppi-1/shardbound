extends "res://tests/playtest/keeper.gd"
## Beth: a base, a farm, and an army. Settles in easy country beside the Plaza,
## puts up walls, workshops and troughs, keeps them full from the wild plants
## around, and tames and breeds everything she can win over.

const HOUSE := ["foundation", "foundation", "foundation", "foundation", "campfire", "feeding_trough", "wall", "wall", "doorway", "door", "wall",
	"storage_chest", "ceiling", "feeding_trough", "forge", "ward_stone", "cook_pot", "feeding_trough", "wall", "ceiling", "pillar", "foundation", "foundation", "wall", "wall"]
const FODDER := ["oats", "clover", "carrot", "potato", "dandelion", "corn", "cabbage", "wheat", "berries"]
const LITTERS := 12                # young at home at a time: more than that and the troughs run dry

var most := 0                      # creatures kept at one time
var kinds_ever := {}
var fed := 0                       # pieces of food put into troughs
var _built_n := 0
var _asked_farm := false


func _ok(a: String) -> bool:
	return _last != a and frame >= int(_rest.get(a, 0))


## Beside the road out of the Plaza: close to safety, and the beasts are small.
func site() -> Vector3:
	if home != Vector3.ZERO:
		return home
	var best := Vector3.ZERO
	var flat := 1.0e9
	for i in 60:
		var a := TAU * i / 60.0
		for r: float in [250.0, 300.0, 360.0]:
			var p := Vector3(sin(a) * r, 0, cos(a) * r)
			if GameData.guild_at(p.x, p.z).is_empty() or not GameData.fluid_at(p.x, p.z).is_empty() or GameData.road_dist(p.x, p.z) < 25.0:
				continue
			var hs: Array = []
			for o: Vector2 in [Vector2(-9, -9), Vector2(9, -9), Vector2(-9, 9), Vector2(9, 9), Vector2.ZERO]:
				hs.append(GameData.height(p.x + o.x, p.z + o.y))
			var rough: float = hs.max() - hs.min()
			if rough < flat:
				flat = rough
				best = p
	home = ground(best.x, best.z)
	print("[home] Beth settles at %s, %.1f m of slope" % [home.round(), flat])
	return home


func base_spot() -> Vector3:
	return site()


func wishes() -> Array:
	return ["wooden_club", "hide_chest", "hide_legs", "hide_head", "tranq_bolt", "kibble"]


## Tools, a first few walls and a trough, then the herd; the house grows between.
func choose() -> String:
	if player() == null:
		return "explore"
	if lacks_tools() and _last != "ready":
		return "ready"
	if _built_n < 6 and _ok("settle"):
		return "settle"
	if not my_tames().is_empty() and _ok("farm") and _food_left() < 25 + 10 * my_tames().size():
		return "farm"
	if my_tames().any(func(t: Creature) -> bool: return t.state == Creature.State.FOLLOW and flat_dist(t.global_position, site()) > 60.0) and _ok("herd"):
		return "herd"
	var pair := mates()
	if not pair.is_empty() and _ok("breed") and pair[0].mate_cooldown <= 0.0 and pair[1].mate_cooldown <= 0.0 and _young() < LITTERS:
		return "breed"
	if _last != "army" and frame >= int(_rest.get("army", 0)):
		return "army"
	if pair.is_empty() and not my_tames().is_empty() and _ok("pairs"):
		return "pairs"
	if _built_n < HOUSE.size() and _ok("settle"):
		return "settle"
	return super.choose()


func goal_choice() -> String:
	return ""


## Bring the ones that follow home.
func do_herd() -> void:
	await bring_home()


# ------------------------------------------------------------------ whom to win over

var _clubbable := {}               # "species level" -> can a club put it out before it dies


## The nearest one she can manage, not simply the nearest one.
func nearest_wild(species: String, radius: float = 90.0) -> Creature:
	if species != "any" or goal_name not in ["army", "pairs"]:
		return super.nearest_wild(species, radius)
	var best: Creature = null
	var best_score := 1.0e9
	for n in get_tree().get_nodes_in_group("creature"):
		var c := n as Creature
		if c == null or c.tamed or c.is_boss() or c.state == Creature.State.DEAD or c.species_id.begins_with("bandit") or not GameData.species.has(c.species_id):
			continue
		if c.level > GameState.level + 5 or (_want_male >= 0 and int(c.male) != _want_male) or not str(c.def.get("temperament", "")) in (["passive", "skittish"] if GameState.level < 8 else ["passive", "skittish", "territorial"]):
			continue
		if float(c.def.get("damage", 0)) > GameState.max_health * 0.12 or frame < int(_gave_up.get(c.species_id, 0)):
			continue
		var d := c.global_position.distance_to(player().global_position)
		if d > 140.0:
			continue
		var key := "%s %d" % [c.species_id, c.level]
		if not _clubbable.has(key):
			_clubbable[key] = _can_club(c.species_id, c.level)
		if not _clubbable[key]:
			continue
		var score := d + float(c.def.get("damage", 0)) * 4.0 + float(c.level) * 6.0 + (25.0 if c.def.get("temperament", "") == "skittish" else 0.0)
		if score < best_score:
			best = c
			best_score = score
	return best


## Round and round the homestead, not off into somebody's district.
func find_wild(species: String) -> Creature:
	if goal_name not in ["army", "pairs"]:
		return await super.find_wild(species)
	var turn := rng.randf() * TAU
	for i in 7:
		var c := nearest_wild(species)
		if c or expired() or player() == null:
			return c
		turn += TAU / 6.0
		var r := 200.0 + 40.0 * i
		var at := site() + Vector3(sin(turn), 0, cos(turn)) * r
		if GameData.guild_at(at.x, at.z).is_empty():      # nothing lives in the Plaza
			continue
		await go(ground(at.x, at.z), 10.0, 60.0)
	return nearest_wild(species)


func _young() -> int:
	return my_tames().filter(func(t: Creature) -> bool: return t.maturity < 1.0).size()


func _food_left() -> int:
	var n := 0
	for t in get_tree().get_nodes_in_group("feeding_trough"):
		if flat_dist(t.global_position, site()) < 120.0:
			n += _stocked(t)
	return n


func goal_upkeep() -> void:
	await super.goal_upkeep()
	if player() == null:
		return
	most = maxi(most, my_tames().size())
	for t: Creature in my_tames():
		kinds_ever[t.species_id] = true
	if _due("care", 60.0):
		await care_for_babies()


# ------------------------------------------------------------------ the base

func do_settle() -> void:
	await go(site(), 6.0, 400.0)
	if player() == null or flat_dist(player().global_position, site()) > 60.0:
		return
	if _built_n == 0:                      # back after a crash: the house still stands
		_built_n = mini(HOUSE.size(), GameState.structures.filter(func(s) -> bool: return is_instance_valid(s) and flat_dist(s.global_position, site()) < 120.0).size())
	if not _asked_farm:
		_asked_farm = true
		var beds: Array = GameData.building["pieces"].keys().filter(func(k: String) -> bool: return k.contains("plot") or k.contains("garden") or k.contains("planter") or k.contains("field"))
		if beds.is_empty():
			say("I looked for a field or a planter among the building pieces and there is none, so my farm will be troughs, a kitchen and whatever I can pick nearby. I would love to plant things.", "warn", {"told": "nofield"})
	for i in 3:
		if expired() or _built_n >= HOUSE.size():
			return
		await defend()
		if await build(HOUSE[_built_n], "thatch"):
			_built_n += 1
		else:
			_built_n += int(rng.randf() < 0.4)       # leave it and go on after a try or two
			return


## Pick what grows around and fill the troughs with it.
func do_farm() -> void:
	goal_deadline = maxi(goal_deadline, frame + 420 * TPS)
	await go(site(), 12.0, 400.0)
	var F = main.streamer.forage
	var end := frame + 200 * TPS
	var skip := {}
	while frame < end and not expired() and player() and GameState.carry_weight() < GameState.max_carry() * 0.7:
		await defend()
		var near: Array = F.near(player().global_position, 90.0, func(q: RefCounted) -> bool:
			return not skip.has(q.get_instance_id()) and (q.id in FODDER or q.id == "berry_bush"))
		if near.is_empty():
			break
		skip[near[0].get_instance_id()] = true
		await pick_plant(near[0])
	if _food_in_pack() < 25:
		await gather("berries", GameState.count("berries") + 40, 120.0)
	await fill_troughs()


func _food_in_pack() -> int:
	var n := 0
	for id: String in GameState.inventory:
		if (id in FODDER or id == "raw_meat") and GameState.count(id) > 0:
			n += GameState.count(id)
	return n


## Walk to a plant and press E on it, as the prompt says.
func pick_plant(q: RefCounted) -> bool:
	if not await go(q.pos, 1.6, 40.0) or player() == null or not q.ripe():
		return false
	face(q.pos)
	await frames(3)
	var says: String = player().interact_prompt()
	if not says.begins_with("Pick "):
		return false
	var before := GameState.inventory.duplicate()
	await tap("interact")
	await frames(6)
	if GameState.inventory == before and GameState.carry_weight() < GameState.max_carry() * 0.95:
		bug("medium", "E on a ripe plant picks nothing", "%s, prompt '%s'" % [q.id, says], "pick-dead")
		return false
	return true


func fill_troughs() -> void:
	for t in get_tree().get_nodes_in_group("feeding_trough"):
		if expired() or player() == null or not is_instance_valid(t) or flat_dist(t.global_position, site()) > 120.0:
			continue
		if _food_in_pack() < 5:
			return
		await go(t.global_position, 2.5, 60.0)
		if not is_instance_valid(t) or not await approach(t, 2.0) or player().interact_target() != t:
			continue
		var held := _stocked(t)
		var pack := _food_in_pack()
		await tap("interact")
		await frames(10)
		fed += maxi(0, _stocked(t) - held)
		if _stocked(t) <= held and _food_in_pack() >= pack and pack > 10:
			bug("medium", "E on a feeding trough takes no food", "carrying %d, trough holds %d" % [pack, held], "trough-dead")


# ------------------------------------------------------------------ the army

## Win over the next one, bring it home and leave it by the trough.
func do_army() -> void:
	if GameState.count("wooden_club") <= 0 and not await craft("wooden_club"):
		return
	if flat_dist(player().global_position, site()) > 700.0:
		await go(site(), 20.0, 400.0)
	var c: Creature = null
	var known := prospects()
	if known.is_empty() or GameState.level < 8 or rng.randf() < 0.3:
		c = await tame("any")
	else:
		c = await tame(known[rng.randi() % mini(4, known.size())])
	if c == null or not is_instance_valid(c):
		return
	most = maxi(most, my_tames().size())
	say("The army has %d now: a %s (level %d) joined." % [my_tames().size(), c.def.get("name", c.species_id), c.level], "tip", {"told": "army%d" % my_tames().size()})
	await bring_home()


## Whoever follows is led to the troughs and told to stay.
func bring_home() -> void:
	goal_deadline = maxi(goal_deadline, frame + 240 * TPS)
	await go(site(), 6.0, 300.0)
	await secs(4.0)
	for t: Creature in my_tames():
		if expired() or player() == null:
			return
		if is_instance_valid(t) and t.state == Creature.State.FOLLOW and flat_dist(t.global_position, site()) < 40.0:
			await press_on(t, "tame_follow")


func do_pairs() -> void:
	if GameState.count("wooden_club") <= 0 and not await craft("wooden_club"):
		return
	if await find_pair():
		await bring_home()


func do_breed() -> void:
	var pair := mates()
	if not pair.is_empty() and await breed(pair[0], pair[1]):
		most = maxi(most, my_tames().size())


func progress() -> Array:
	var army := my_tames()
	var kinds := {}
	var levels := 0
	for t: Creature in army:
		var n := str(t.def.get("name", t.species_id))
		kinds[n] = int(kinds.get(n, 0)) + 1
		levels += t.level
	var list: Array = kinds.keys().map(func(k: String) -> String: return "%s x%d" % [k, kinds[k]])
	var pieces := GameState.structures.filter(func(s) -> bool: return is_instance_valid(s) and flat_dist(s.global_position, site()) < 120.0).size()
	return ["army of %d (most at once %d), %d levels together" % [army.size(), most, levels], "in it: %s" % (", ".join(list) if not list.is_empty() else "nobody yet"),
		"base of %d pieces, %d troughs' worth of food left: %d" % [pieces, get_tree().get_nodes_in_group("feeding_trough").size(), _food_left()],
		"%d pieces of food put out" % fed, "%d babies born, %d mutated" % [births, mutants], "%d starved" % starved, "level %d" % GameState.level]
