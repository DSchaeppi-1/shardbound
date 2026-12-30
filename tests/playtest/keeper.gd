extends "res://tests/playtest/tester.gd"
## A tester with a goal. On top of playing (tester.gd) they can keep a home with
## a feeding trough, look for a mate of the right sex and breed, checking that
## every baby inherits the way the game says it should, and they tell the board
## once a game day how the goal is going.
##
## mike.gd, lauren.gd and jared.gd say what each one is after.

var home := Vector3.ZERO           # where the trough is and the breeding stock stays
var births := 0
var mutants := 0
var starved := 0
var lost := 0                      # tames that died, however
var _babies: Array = []            # born since the last look
var _seen: Dictionary = {}         # species -> where one was last seen
var _day := ""
var _gave_up: Dictionary = {}      # species -> frame before which it is not tried again


func _ready() -> void:
	super._ready()
	Events.creature_born.connect(func(c): _babies.append(c))
	Events.message.connect(_hear)


func _hear(text: String) -> void:
	if text.ends_with(" starved!"):
		starved += 1
		say("%s Tames only eat from a feeding trough, and it was not near one." % text, "warn", {"told": "starve%d" % starved})


func _run() -> void:
	say("The goal I was given: %s" % bot["goal"], "chat", {"told": "goal"})
	super._run()


func _physics_process(dt: float) -> void:
	super._physics_process(dt)
	if frame % (5 * TPS) != 0 or player() == null:
		return
	for n in get_tree().get_nodes_in_group("creature"):
		var c := n as Creature
		if c and not c.tamed and not c.is_boss() and c.state != Creature.State.DEAD and c.global_position.distance_to(player().global_position) < 90.0:
			_seen[c.species_id] = c.global_position


## Somewhere we have seen one before is a better place to look than anywhere.
func find_wild(species: String) -> Creature:
	if species != "any" and nearest_wild(species) == null and _seen.has(species) and player() != null:
		await go(ground(_seen[species].x, _seen[species].z), 20.0, 200.0)
		await secs(2.0)
	return await super.find_wild(species)


func my_tames() -> Array:
	return GameState.tames.filter(func(t): return is_instance_valid(t) and t.state != Creature.State.DEAD)


func strength(c: Creature) -> float:
	return float(c.def.get("damage", 10)) * (1.0 + 0.05 * c.points["damage"]) * c.max_hp * maxf(c.maturity, 0.3)


func tame(species: String) -> Creature:
	var c := await super.tame(species)
	if c == null and species != "any" and not expired():
		_gave_up[species] = frame + 900 * TPS      # not this one again for a while
	return c


## Kinds we know of that someone of our level could knock out and feed without
## being killed first, gentlest first.
func prospects() -> Array:
	var out: Array = []
	for s: String in _seen.keys() + my_tames().map(func(t): return t.species_id):
		var def: Dictionary = GameData.species.get(s, {})
		if def.is_empty() or s in out or frame < int(_gave_up.get(s, 0)) or GameState.count("wooden_club") <= 0:
			continue
		if float(def.get("damage", 0)) > GameState.max_health * 0.18 or float(def.get("hp", 0)) > 120.0 + 60.0 * GameState.level:
			continue
		if _can_club(s, GameState.level + 1):
			out.append(s)
	out.sort_custom(func(a, b): return float(GameData.species[a]["hp"]) < float(GameData.species[b]["hp"]))
	return out


func tame_sex(species: String, male: int) -> Creature:
	_want_male = male
	var c := await tame(species)
	_want_male = -1
	return c


# ------------------------------------------------------------------ setting out with a plan (chad.gd, beth.gd)

const FIRST_THINGS := ["wooden_club", "stone_pick", "stone_hatchet"]


func lacks_tools() -> bool:
	return FIRST_THINGS.any(func(id: String) -> bool: return GameState.count(id) < 1 and frame >= int(_gave_up.get("tool_" + id, 0)))


## The tools everything else needs, before anything else.
func do_ready() -> void:
	for id: String in FIRST_THINGS:
		if expired():
			return
		await defend()
		if GameState.count(id) < 1 and not await craft(id):
			_gave_up["tool_" + id] = frame + 600 * TPS
	for id: String in ["fiber_chest", "fiber_legs", "fiber_head", "fiber_feet", "fiber_hands"]:      # better than nothing
		if expired():
			break
		await defend()
		if GameData.items.has(id) and GameState.count(id) < 1 and GameState.worn(GameState.slot_of(id)) == "":
			await craft(id)
	await wear_best()


## Engram points go to what is on this list first, not to whatever comes up.
func wishes() -> Array:
	return []


func learn_something(action: String) -> void:
	if wishes().has("wooden_club") and not GameState.knows("wooden_club"):      # nothing else before the club
		if action == "engrams" and GameState.engram_block("wooden_club") == "":
			await learn_something_exact("wooden_club")
		return
	if action == "engrams":
		for id: String in wishes():
			if not GameState.knows(id) and GameState.engram_block(id) == "":
				await learn_something_exact(id)
				if GameState.knows(id):
					say("Learned %s." % GameData.item_name(id), "tip", {"learned": id})
				return
			if not GameState.knows(id) and GameState.level >= int(GameState.engram(id).get("level", 1)) and GameState.engram_block(id).contains("points"):
				return                     # save up for it
	await super.learn_something(action)


# ------------------------------------------------------------------ home and food

func _trough() -> Node3D:
	var best: Node3D = null
	for t in get_tree().get_nodes_in_group("feeding_trough"):
		if player() and (best == null or t.global_position.distance_to(player().global_position) < best.global_position.distance_to(player().global_position)):
			best = t
	return best


func _stocked(t: Node3D) -> int:
	var total := 0
	for k in t.stock:
		total += int(t.stock[k])
	return total


## A trough within reach of here (building one if need be), with food in it.
func stock_trough(want: int = 40) -> bool:
	var t := _trough()
	if t == null or flat_dist(t.global_position, player().global_position) > 500.0:
		if not await build("feeding_trough", "thatch"):
			return false
		t = _trough()
		if t == null:
			return false
	if home == Vector3.ZERO:
		home = t.global_position
	if _stocked(t) >= want:
		return true
	if GameState.count("berries") < want:
		await gather("berries", want, 150.0)
	if not is_instance_valid(t) or GameState.count("berries") == 0:
		return false
	await go(t.global_position, 2.5, 120.0)
	if not is_instance_valid(t) or not await approach(t, 2.0) or player().interact_target() != t:
		return false
	var before := _stocked(t)
	var carried := GameState.count("berries")
	await tap("interact")
	await frames(10)
	if _stocked(t) <= before and GameState.count("berries") >= carried:
		bug("medium", "E on a feeding trough takes no food", "carrying %d berries, trough holds %d" % [carried, before], "trough-dead")
		return false
	return true


func hungry() -> bool:
	return my_tames().any(func(t): return t.food < t.max_food * 0.5 and flat_dist(t.global_position, player().global_position) < 1500.0)


## Fill a trough near the hungry ones and stand by while they eat.
func feed_tames() -> void:
	goal_deadline = maxi(goal_deadline, frame + 360 * TPS)
	var worst: Array = my_tames().filter(func(t): return t.state == Creature.State.STAY and t.food < t.max_food * 0.5 and flat_dist(t.global_position, player().global_position) < 1500.0)
	if not worst.is_empty():
		await go(worst[0].global_position, 6.0, 120.0)     # the ones left behind cannot come to us
	if await stock_trough(60):
		await secs(8.0)


## E on babies that want attention: it raises their imprint.
func care_for_babies() -> void:
	for t: Creature in my_tames():
		if expired() or not is_instance_valid(t) or not t.wants_care or flat_dist(t.global_position, player().global_position) > 60.0:
			continue
		var before := t.imprint
		if await approach(t, 1.2 + float(t.def.get("size", 1.0)) * t.maturity) and player().interact_target() == t:
			await tap("interact")
			await frames(10)
			if is_instance_valid(t) and t.imprint <= before and t.wants_care:
				bug("medium", "A baby that wants attention ignores E", t.species_id, "care-dead")
			return


func goal_upkeep() -> void:
	if player() == null or player().in_room:
		return
	await settle_births()
	if not my_tames().is_empty() and _due("feed", 100.0) and hungry():
		await feed_tames()
	var day: String = clock.stamp().get_slice(",", 0)
	if day != _day:
		_day = day
		say("%s: %s" % [day, "; ".join(progress())], "chat", {"status": bot_name + day})


## What to tell the board and the report about the goal.
func progress() -> Array:
	return ["level %d" % GameState.level, "%d tames" % my_tames().size()]


func goal_report() -> Dictionary:
	var out := progress()
	out.append("%d babies born (%d mutated), %d tames starved" % [births, mutants, starved])
	return {"goal": bot["goal"], "progress": out}


# ------------------------------------------------------------------ breeding

## The best grown female and male of one species we keep, or [] without a pair.
func mates(species: String = "") -> Array:
	var by: Dictionary = {}
	for t: Creature in my_tames():
		if t.maturity < 1.0 or (species != "" and t.species_id != species):
			continue
		if not by.has(t.species_id):
			by[t.species_id] = [[], []]
		by[t.species_id][int(t.male)].append(t)
	var best: Array = []
	var score := -1.0
	var worth := func(t: Creature) -> float:
		var sum := 0.0
		for s in t.points:
			sum += float(t.points[s])
		return t.mutations * 100.0 + sum
	for s in by:
		if by[s][0].is_empty() or by[s][1].is_empty():
			continue
		by[s][0].sort_custom(func(a, b): return worth.call(a) > worth.call(b))
		by[s][1].sort_custom(func(a, b): return worth.call(a) > worth.call(b))
		var w: float = worth.call(by[s][0][0]) + worth.call(by[s][1][0])
		if w > score:
			score = w
			best = [by[s][0][0], by[s][1][0]]
	return best


## Get a female and a male of one kind: the second is found to match the first.
func find_pair(species: String = "any") -> bool:
	if not mates("" if species == "any" else species).is_empty():
		return true
	for t: Creature in my_tames():
		if species != "any" and t.species_id != species:
			continue
		if expired():
			return false
		var other := await tame_sex(t.species_id, 0 if t.male else 1)
		return other != null
	return await tame(species) != null and not expired() and await find_pair(species)


## Walk up to this tame and press its key while it is the nearest one.
func press_on(t: Creature, action: String) -> bool:
	for i in 3:
		if not is_instance_valid(t) or player() == null or expired():
			return false
		await go(t.global_position, 0.8 + float(t.def.get("size", 1.0)) * 0.6, 40.0)
		if not is_instance_valid(t):
			return false
		if player()._nearest_tame(15.0) == t:
			await tap(action)
			await frames(6)
			return true
		face(t.global_position)
		press("move_forward")
		await frames(12)
		release_all()
	return false


func breed_any() -> bool:
	if not await find_pair():
		return false
	var pair := mates()
	return not pair.is_empty() and await breed(pair[0], pair[1])


## Bring the two home, switch breeding on, and wait for the baby.
func breed(mother: Creature, father: Creature) -> bool:
	goal_deadline = maxi(goal_deadline, frame + 600 * TPS)
	if not await stock_trough(40):
		return false
	var pair := [mother, father]
	for t: Creature in pair:
		if not is_instance_valid(t):
			return false
		if t.state == Creature.State.STAY and flat_dist(t.global_position, home) > 8.0:
			await press_on(t, "tame_follow")           # fetch it
	if player() == null or not is_instance_valid(mother) or not is_instance_valid(father):
		return false
	await go(home, 5.0, 300.0)
	await secs(8.0)
	for i in 3:
		for t: Creature in pair:
			if is_instance_valid(t) and not t.breeding_enabled:
				await press_on(t, "tame_breed")
	for t: Creature in pair:
		if is_instance_valid(t) and t.state == Creature.State.FOLLOW:
			await press_on(t, "tame_follow")           # stay here, together
	if not is_instance_valid(mother) or not is_instance_valid(father):
		return false
	if not mother.breeding_enabled or not father.breeding_enabled:
		bug("medium", "The breeding key does not switch breeding on for a tame", "%s %s" % [mother.species_id, [mother.breeding_enabled, father.breeding_enabled]], "breedkey")
		return false
	if mother.global_position.distance_to(father.global_position) > 11.0:
		for t: Creature in pair:
			if is_instance_valid(t):
				await press_on(t, "tame_follow")
		await go(home, 4.0, 120.0)
		await secs(8.0)
		for t: Creature in pair:
			if is_instance_valid(t) and t.state == Creature.State.FOLLOW:
				await press_on(t, "tame_follow")
	await settle_births()                  # any litter that arrived while we were busy
	if not is_instance_valid(mother) or not is_instance_valid(father):
		return false
	var parents := [_snap(mother), _snap(father)]
	var fresh: bool = mother.gestation < 0.0        # conceived from these two, here and now
	var born := births
	var ready_for := 0.0
	var pregnant := false
	var end := frame + 300 * TPS
	while frame < end and not expired() and is_instance_valid(mother) and is_instance_valid(father):
		if not _babies.is_empty():
			var baby = _babies.pop_front()
			if is_instance_valid(baby):
				var theirs: bool = fresh and pregnant and baby.species_id == parents[0]["species"]
				await record_birth(baby, parents if theirs else [])
			break
		pregnant = pregnant or mother.gestation >= 0.0
		var ready: bool = not pregnant and mother.breeding_enabled and father.breeding_enabled and mother.mate_cooldown <= 0.0 \
			and father.mate_cooldown <= 0.0 and mother.global_position.distance_to(father.global_position) < 10.0
		ready_for = ready_for + 2.0 if ready else 0.0
		if ready_for > 20.0:
			bug("medium", "A ready pair side by side does not breed", "%s, %.1f m apart" % [mother.species_id, mother.global_position.distance_to(father.global_position)], "nobreed")
			break
		await care_for_babies()
		await eat_if_needed()
		await secs(2.0)
	for t: Creature in pair:
		if is_instance_valid(t) and t.breeding_enabled:
			await press_on(t, "tame_breed")          # off again, so they can travel
	return births > born


func _snap(t: Creature) -> Dictionary:
	return {"species": t.species_id, "points": t.points.duplicate(), "mutations": t.mutations, "level": t.level,
		"name": "%s %s Lv%d" % [t.def.get("name", t.species_id), "M" if t.male else "F", t.level]}


func settle_births() -> void:
	while not _babies.is_empty():
		var baby = _babies.pop_front()
		if is_instance_valid(baby):
			await record_birth(baby, [])


## Check the baby against its parents (when we saw them), then leave it at home.
func record_birth(baby: Creature, parents: Array) -> void:
	births += 1
	if parents.is_empty():
		if baby.mutations > 0:
			mutants += 1
		note_birth(baby, parents, 1 if baby.mutations > 0 else 0, [])
		await _leave_at_home(baby)
		return
	var m: Dictionary = parents[0]
	var f: Dictionary = parents[1]
	var gained: int = baby.mutations - int(m["mutations"]) - int(f["mutations"])
	var odd: Array = []
	var sum := 0
	for s in baby.points:
		sum += int(baby.points[s])
		if baby.points[s] != m["points"][s] and baby.points[s] != f["points"][s]:
			odd.append(s)
	var what := "%s from %s x %s" % [baby.species_id, m["name"], f["name"]]
	if baby.species_id != m["species"]:
		bug("high", "A baby is not the species of its parents", what, "breed-species")
	if gained < 0 or gained > 1:
		bug("high", "A baby's mutation count does not add up from its parents", "%s: %d, parents %d + %d" % [what, baby.mutations, m["mutations"], f["mutations"]], "breed-count")
	if (gained == 0 and not odd.is_empty()) or odd.size() > 1:
		bug("high", "A baby has a stat that neither parent has and no mutation explains", "%s: %s; parents %s %s; baby %s" % [what, odd, m["points"], f["points"], baby.points], "breed-stat")
	if baby.level != 1 + sum:
		bug("medium", "A baby's level does not match its stats", "%s: level %d, stats %s" % [what, baby.level, baby.points], "breed-level")
	if gained >= 1:
		mutants += 1
		if eyes and mutants <= 4:
			await eyes.look("mutant")
	note_birth(baby, parents, gained, odd)
	await _leave_at_home(baby)


func _leave_at_home(baby: Creature) -> void:
	await secs(1.0)
	if is_instance_valid(baby) and baby.state == Creature.State.FOLLOW:
		await press_on(baby, "tame_follow")


func note_birth(baby: Creature, _parents: Array, gained: int, _odd: Array) -> void:
	say("A baby %s was born%s." % [baby.def.get("name", baby.species_id), " - and it is a mutant" if gained > 0 else ""], "tip", {"told": "birth%d" % births})


func solve(q: Dictionary, key: String) -> bool:
	if str(q["kind"]) == "breed":
		return await breed_any()
	return await super.solve(q, key)
