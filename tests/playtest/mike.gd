extends "res://tests/playtest/keeper.gd"
## Mike: beat every guild guardian. Builds a team out of the strongest creatures
## he can knock out, works through each guild's quests for its sigil, and takes
## the team to the altar. A loss sends him off to get stronger first.

const TEAM := 4

var _tries := 0
var _lost_at := 0                  # level at the last defeat
var _best_left := 1.0              # least health a guardian that beat us had left


func _beaten(i: int) -> bool:
	return GameState.bosses_defeated.has(GameData.guilds[i]["boss"])


func _ok(a: String) -> bool:
	return _last != a and frame >= int(_rest.get(a, 0))


func _team() -> Array:
	return my_tames().filter(func(t): return t.state == Creature.State.FOLLOW and t.maturity >= 1.0)


## The easiest unbeaten guild to get to.
func _nearest_guild() -> int:
	var best := -1
	for i in GameData.DISTRICT_COUNT:
		if not _beaten(i) and (best < 0 or _road_left(GameData.town_centres[i]) < _road_left(GameData.town_centres[best]) - 300.0):
			best = i
	return best if best >= 0 else guild_index


func goal_choice() -> String:
	if _beaten(guild_index):
		guild_index = _nearest_guild()
	if GameState.count(_sigil()) > 0 and GameState.level >= maxi(8, _lost_at + 2) and _ok("boss"):
		return "boss"
	if _team().size() < TEAM and _ok("army") and rng.randf() < 0.45:
		return "army"
	if _ok("sigil") and rng.randf() < 0.55:
		return "sigil"
	return ""


func _physics_process(dt: float) -> void:
	super._physics_process(dt)
	if frame % (10 * TPS) != 0 or player() == null:
		return
	for n in get_tree().get_nodes_in_group("harvestable"):
		if n.yields.has("aether_shard") and n.global_position.distance_to(player().global_position) < 100.0:
			knowledge["resources"]["aether_shard"] = [pos_arr(n.global_position)]
			return


func do_army() -> void:
	if GameState.count("wooden_club") <= 0 and not await craft("wooden_club"):
		return
	var known := prospects()
	if known.is_empty():
		await tame("any")
		return
	var s: String = known[-1]                    # the strongest we can manage
	var def: Dictionary = GameData.species[s]
	var team := _team()
	if team.size() >= TEAM:
		var weakest := 1.0e18
		for t: Creature in team:
			weakest = minf(weakest, strength(t))
		if float(def.get("damage", 0)) * float(def.get("hp", 0)) < weakest * 1.3:
			return
	if str(def.get("favorite_food", "")).ends_with("meat") and GameState.count("raw_meat") + GameState.count("prime_meat") < 10:
		await obtain("raw_meat", 12)
	var c := await tame(s)
	if c:
		say("Added a %s (level %d) to the team." % [c.def.get("name", s), c.level], "tip", {"told": "team%d" % my_tames().size(), "species": s, "food": c.def.get("favorite_food", "berries")})


func do_sigil() -> void:
	await do_quests()


func do_boss() -> void:
	var guild: Dictionary = GameData.guilds[guild_index]
	var bdef: Dictionary = GameData.bosses[guild["boss"]]
	var altar: Node3D = main.altars[guild_index]
	await _best_weapon()
	await wear_best()
	await go(altar.global_position, 6.0, 900.0)
	if not await approach(altar, 4.5):
		return
	await secs(5.0)                    # let the team catch up: the arena seals behind us
	var team := _team().filter(func(t): return t.global_position.distance_to(player().global_position) < 30.0)
	await tap("interact")
	await frames(30)
	var boss = altar.boss_alive
	if boss == null or not is_instance_valid(boss):
		bug("high", "Offering the sigil does not summon the guardian", str(bdef["name"]), "nosummonboss")
		return
	_tries += 1
	say("%s has been summoned. I brought %d creature(s), and I am level %d." % [bdef["name"], team.size(), GameState.level], "tip", {"boss": bdef["name"]})
	var died: int = clock.rec["deaths"]
	var order_at := 0
	var ignored := 0.0
	var left := 1.0
	goal_deadline = maxi(goal_deadline, frame + 600 * TPS)
	while not expired() and is_instance_valid(boss) and boss.state != Creature.State.DEAD and int(clock.rec["deaths"]) == died:
		var p := player()
		left = minf(left, boss.hp / boss.max_hp)
		await eat_if_needed()
		var d := flat_dist(p.global_position, boss.global_position)
		if d > 60.0:
			break
		face(boss.global_position, -0.1)
		var near := team.filter(func(t): return is_instance_valid(t) and t.state != Creature.State.DEAD and t.global_position.distance_to(p.global_position) < 35.0)
		if frame >= order_at and not near.is_empty():
			order_at = frame + 6 * TPS
			await frames(2)
			await tap("tame_attack")
			await secs(1.0)
			if is_instance_valid(boss) and not near.any(func(t): return is_instance_valid(t) and t.target == boss):
				ignored += 1.0
				if ignored >= 4.0:
					bug("medium", "Creatures ordered to attack the guardian do not attack it", "%s, %d creatures close by" % [bdef["name"], near.size()], "order-ignored")
			else:
				ignored = 0.0
		if not is_instance_valid(boss):
			break
		if d - float(boss.def.get("size", 2.0)) * 0.6 > 2.5:
			press("move_forward")
			await frames(10)
			release_all()
			continue
		await tap("attack")
		if rng.randf() < 0.3:
			await tap(["ability_q", "ability_f", "dodge", "spell_1"][rng.randi() % 4])
		await secs(0.4)
	if not is_instance_valid(boss) or boss.state == Creature.State.DEAD:
		await secs(4.0)
		say("%s is down. That is %d of %d guardians." % [bdef["name"], GameState.bosses_beaten(), GameData.DISTRICT_COUNT], "tip", {"bossdown": bdef["name"]})
		if not GameState.bosses_defeated.has(guild["boss"]):
			bug("high", "Killing a guardian is not recorded as a win", str(bdef["name"]), "bosswin")
		if eyes:
			await eyes.look("victory")
		_lost_at = 0
	else:
		_lost_at = GameState.level
		_best_left = minf(_best_left, left)
		say("%s beat me with %d%% of its health left. I need to be stronger." % [bdef["name"], int(left * 100.0)], "warn", {"bosslost": "%s %d" % [bdef["name"], _tries]})
		_rest["boss"] = frame + TPS * 1800


func progress() -> Array:
	var names: Array = GameState.bosses_defeated.keys().map(func(id): return str(GameData.bosses.get(id, {}).get("name", id)))
	var team := _team().map(func(t): return "%s lv %d" % [t.def.get("name", t.species_id), t.level])
	var sigils := 0
	for g: Dictionary in GameData.guilds:
		sigils += GameState.count(str(GameData.bosses[g["boss"]]["summon_item"]))
	var out := ["guardians beaten %d of %d%s" % [names.size(), GameData.DISTRICT_COUNT, (" (%s)" % ", ".join(names)) if not names.is_empty() else ""],
		"level %d" % GameState.level, "team: %s" % (", ".join(team) if not team.is_empty() else "nobody yet"),
		"sigils held %d" % sigils, "guardian fights %d" % _tries]
	if _best_left < 1.0:
		out.append("closest loss left the guardian %d%% health" % int(_best_left * 100.0))
	return out
