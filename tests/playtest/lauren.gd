extends "res://tests/playtest/keeper.gd"
## Lauren: capture, breed, chase mutations. Keeps the best mutant line going and
## writes each mutation into the mutations log (playtest/mutations_log.md, which
## the runner builds from these board posts).

const HERD := 14                   # there is no way to let a tame go, so stop here

var _herd_said := false


func _ok(a: String) -> bool:
	return _last != a and frame >= int(_rest.get(a, 0))


func goal_choice() -> String:
	var pair := mates()
	if pair.is_empty():
		return "pairs" if _ok("pairs") and rng.randf() < 0.75 else ""
	if my_tames().size() >= HERD:
		if not _herd_said:
			_herd_said = true
			say("I have %d creatures and cannot find a way to release any, so I am stopping new litters until some are gone." % my_tames().size(), "warn", {"told": "herd"})
		return ""
	if _ok("breed") and pair[0].mate_cooldown <= 0.0 and pair[1].mate_cooldown <= 0.0 and rng.randf() < 0.8:
		return "breed"
	if my_tames().size() < 6 and _ok("pairs") and rng.randf() < 0.1:
		return "pairs"                 # a second line
	return ""


func goal_upkeep() -> void:
	await super.goal_upkeep()
	if player() and _due("care", 45.0):
		goal_deadline = maxi(goal_deadline, frame + 90 * TPS)
		await care_for_babies()


## Start small: the gentlest berry eater we know, a female and a male of it.
func do_pairs() -> void:
	if GameState.count("wooden_club") <= 0 and not await craft("wooden_club"):
		return
	var easy: Array = prospects().filter(func(s): return str(GameData.species[s].get("favorite_food", "berries")) in ["berries", "mushroom"])
	if not mates().is_empty():             # one line going: start a second kind
		easy = easy.filter(func(s): return not my_tames().any(func(t): return t.species_id == s))
	if not easy.is_empty():
		await find_pair(easy[0])
	elif my_tames().is_empty():
		await tame("any")
	else:
		await find_pair()


func do_breed() -> void:
	var pair := mates()
	if not pair.is_empty():
		await breed(pair[0], pair[1])


func note_birth(baby: Creature, parents: Array, gained: int, odd: Array) -> void:
	var kind := str(baby.def.get("name", baby.species_id))
	if gained <= 0:
		say("%s %s born, no mutation (%d of %d births mutated so far)." % [kind, "son" if baby.male else "daughter", mutants, births], "chat", {"told": "birth%d" % births})
		return
	var changes: Array = []
	for s in odd:
		changes.append("%s %d (parents %d and %d)" % [s, baby.points[s], parents[0]["points"][s], parents[1]["points"][s]])
	var line := "mother %s, father %s" % [parents[0]["name"], parents[1]["name"]] if not parents.is_empty() else "parents not seen: born while I was busy"
	var entry := "%s | %s %s, level %d | mutation #%d in its line | %s | colour shift %+.2f | %s | birth %d, mutant %d" % [
		clock.stamp(), kind, "male" if baby.male else "female", baby.level, baby.mutations,
		", ".join(changes) if not changes.is_empty() else ("which stat rose is unknown" if parents.is_empty() else "the raised stat matches a parent's value"),
		baby.color_shift, line, births, mutants]
	say("MUTATION! %s" % entry, "tip", {"mutation": "%d-%d" % [run_id, births], "entry": entry})


func progress() -> Array:
	var best := 0
	var kinds: Dictionary = {}
	for t: Creature in my_tames():
		best = maxi(best, t.mutations)
		var n := str(t.def.get("name", t.species_id))
		kinds[n] = int(kinds.get(n, 0)) + 1
	var herd: Array = []
	for n in kinds:
		herd.append("%s x%d" % [n, kinds[n]])
	return ["%d births, %d with a mutation%s" % [births, mutants, (" (%.0f%%)" % (100.0 * mutants / births)) if births > 0 else ""],
		"most mutations in one creature: %d" % best, "herd: %s" % (", ".join(herd) if not herd.is_empty() else "none yet"),
		"level %d" % GameState.level]
