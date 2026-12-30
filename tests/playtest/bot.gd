extends "res://tests/playtest/driver.gd"
## One playtest bot. main.gd adds it under /root when the game is started with
##   -- --playtest <bot index> <run number> <run dir> <board file>
## It plays from the title screen, works through its guild's quest line and
## guardian, does its own speciality (bots.json), then tries to reproduce what
## others reported on the board.

const BuildingSystem := preload("res://scripts/player/building_system.gd")

var roster: Array = []
var bot_index := 0
var guild_index := 0
var walker_id := "thessa"
var only_goals: Array = []
var skip_goals: Array = []       # done (or crashed twice) before the runner restarted this bot
var results: Array = []          # [{goal, outcome, note}]

const GATHERABLE := ["wood", "thatch", "fiber", "stone", "flint", "metal_ore", "berries", "mushroom",
	"aether_shard", "thorn", "narcoberry", "spores", "glowdust"]


func _ready() -> void:
	super._ready()
	_run.call_deferred()


func _run() -> void:
	read_board()
	var known: int = knowledge["bugs"].size()
	say("%s (%s) reporting in. Run %d: I take %s as %s. The board already holds %d bug(s), %d resource tip(s), %d blocked spot(s)." % [
		bot_name, bot["role"], run_id, GameData.guilds[guild_index]["name"], walker_id.capitalize(), known,
		knowledge["resources"].size(), knowledge["stuck"].size()])
	var plan: Array = ["start_game", "meet_envoy", "questline", "guardian"]
	plan.append_array(bot.get("goals", []))
	var planned := str(knowledge.get("plan", ""))
	if planned != "" and planned not in plan and has_method("goal_" + planned):
		plan.append(planned)
	plan.append("help_others")
	plan.append("save_and_continue")
	if not only_goals.is_empty():
		plan = ["start_game"] + only_goals.filter(func(x): return x != "start_game")
	for g: String in plan:
		if g != "start_game" and g in skip_goals:
			continue
		await run_goal(g)
		if g == "start_game" and results[-1]["outcome"] != "pass":
			break
	_finish()


func run_goal(g: String) -> void:
	if not has_method("goal_" + g):
		results.append({"goal": g, "outcome": "fail", "note": "no such goal"})
		return
	goal_name = g
	goal_gen += 1
	var budget := float(bot.get("budgets", {}).get(g, 240.0))
	goal_deadline = frame + int(budget * 60.0)
	release_all()
	var box := {"done": false, "note": "pass"}
	_guard(g, box)
	while not box["done"] and frame < goal_deadline + 1200:
		await get_tree().physics_frame
	release_all()
	var note: String = box["note"] if box["done"] else "fail: did not finish in %d game seconds (hung, or a script error stopped it)" % int(budget)
	var outcome := note.get_slice(":", 0)
	results.append({"goal": g, "outcome": outcome, "note": note})
	emit_line({"type": "result", "goal": g, "text": "%s -> %s" % [g, note], "data": {"goal": g, "outcome": outcome, "note": note, "frame": frame}})
	print("[goal] %s: %s -> %s" % [bot_name, g, note])
	# Leave no menu open for the next goal.
	if player() and is_instance_valid(main):
		if hud().paused():
			hud().resume()
		if hud().world_map_open():
			hud().toggle_world_map()
		if hud().panel.visible:
			hud().close_panel()
		player().builder.set_active(false) if player().builder.active else null
		player().set_mouse_captured(true)


func _guard(g: String, box: Dictionary) -> void:
	var r = await call("goal_" + g)
	box["note"] = str(r) if str(r) != "" else "pass"
	box["done"] = true


func _finish() -> void:
	var passed := results.filter(func(r): return r["outcome"] == "pass").size()
	var failed := results.filter(func(r): return r["outcome"] == "fail").map(func(r): return r["goal"])
	for sig in _bug_sigs:
		emit_line({"type": "bug_count", "data": {"sig": sig, "count": _bug_sigs[sig]}})
	emit_line({"type": "summary", "text": "Done: %d/%d goals passed, %d distinct bug(s) seen.%s" % [passed, results.size(), _bug_sigs.size(),
		" Couldn't finish: " + ", ".join(failed) if not failed.is_empty() else ""],
		"data": {"results": results, "assists": assists, "clicks": [clicks_real, clicks_forced], "frames": frame, "dropped_errors": _trap.dropped()}})
	get_tree().quit(0)


func guild() -> Dictionary:
	return GameData.guilds[guild_index]


# ------------------------------------------------------------------ title and envoy

func goal_start_game() -> String:
	if not await wait_until(func(): return is_instance_valid(main) and main.get("hud") != null and main.hud.title_screen != null, 60.0):
		bug("high", "Title screen never appeared")
		return "fail: no title screen"
	await secs(1.5)
	var h := hud()
	if not await click(h.title_screen, "New game"):
		bug("high", "Title screen has no usable 'New game' button")
		return "fail: no New game button"
	var wname: String = GameData.riftwalkers[walker_id]["name"]
	if not await click(h.title_screen, wname):
		bug("high", "Cannot pick Riftwalker %s on the new game page" % wname)
		return "fail: no walker button"
	if not await wait_until(func(): return player() != null, 20.0):
		bug("high", "Choosing a Riftwalker did not start the game")
		return "fail: game did not start"
	_grace = 300
	if not await wait_until(func(): return not h.loading_visible(), 30.0):
		bug("medium", "Loading screen never went away")
	await secs(2.0)
	var p := player()
	if absf(p.global_position.y - GameData.height(p.global_position.x, p.global_position.z)) > 4.0:
		bug("high", "Player does not spawn on the ground", str(p.global_position))
	if GameState.riftwalker_id != walker_id:
		bug("high", "Started as %s after choosing %s" % [GameState.riftwalker_id, walker_id])
	return "pass"


## Open the dialog with this bot's envoy (in person, or at their post).
func talk_to_envoy() -> bool:
	var npc: Node3D = main.npcs[guild_index]
	var h := hud()
	if h.panel.visible:
		h.close_panel()
	var targets: Array = [npc, npc.post] if npc.out_now else [npc.post, npc]
	for t: Node3D in targets:
		if t == null or not is_instance_valid(t) or (t.has_method("interact_label") and t.interact_label() == ""):
			continue
		if await approach(t):
			await tap("interact")
			await frames(10)
			if h.panel.visible:
				return true
			bug("high", "Pressing E on %s's %s opens nothing" % [guild()["npc"], "post" if t == npc.post else "self"])
	bug("medium", "Cannot reach or target the envoy of %s" % guild()["name"],
		"envoy at %s (out_now=%s), post at %s, player at %s, E would act on %s" % [npc.global_position, npc.out_now, npc.post.global_position, player().global_position, player().interact_target()],
		"envoy|" + guild()["id"])
	return false


func goal_meet_envoy() -> String:
	if not await talk_to_envoy():
		return "fail: cannot talk to envoy"
	await accept_all()
	if GameState.active_quests.is_empty():
		bug("high", "Envoy of %s offers no quest to a new player" % guild()["name"])
		return "fail: no quests"
	var h := hud()
	await tap("pause")
	if h.panel.visible:
		bug("medium", "Esc does not close the envoy dialog")
		h.close_panel()
	return "pass"


## Press every Accept button in the open envoy dialog. If a button stays behind
## after it was used, say what a second click does, then reopen the dialog.
func accept_all() -> void:
	var h := hud()
	for i in 12:
		var before := GameState.active_quests.size()
		if not await click(h.panel, "Accept"):
			return
		if GameState.active_quests.size() > before:
			continue
		if i > 0:
			var reset := _progressed_quest()
			bug("high", "A used 'Accept' button stays in the envoy dialog after accepting a quest",
				"Clicking Accept did not rebuild the dialog; the old button is still there and clicking it accepts the same quest again.%s" % (
					" That restarted a quest in progress." if reset else " accept_quest() sets progress back to 0, so a second click loses progress."), "stale-accept")
		h.close_panel()
		if not await talk_to_envoy():
			return


## Hand in everything that is ready, noticing stale buttons the same way.
func turn_in_all() -> void:
	var h := hud()
	var clicked_here := false         # already handed something in with this dialog open
	for i in 20:
		var turn := find_button(h.panel, "Turn in")
		if turn == null:
			return
		var label := turn.text
		var before := GameState.done_quests.size()
		await press_button(turn)
		if GameState.done_quests.size() > before:
			clicked_here = true
			continue
		if not clicked_here:
			bug("high", "'%s' button does nothing" % label, "", "turnin-dead")
		else:
			bug("high", "A used 'Turn in' button stays in the envoy dialog", "After handing in '%s' the dialog did not rebuild." % label.trim_prefix("Turn in: "), "stale-turnin")
		h.close_panel()
		clicked_here = false
		if not await talk_to_envoy():
			return


func _progressed_quest() -> bool:
	for k in GameState.active_quests:
		if int(GameState.active_quests[k]["progress"]) > 0:
			return true
	return false


# ------------------------------------------------------------------ the quest line

## Accept, do and hand in every quest the envoy has, in order.
func goal_questline() -> String:
	var gid: String = guild()["id"]
	var tried: Dictionary = {}
	var failed: Array = []
	for round_i in 12:
		if expired():
			break
		var todo: Array = []
		for key in GameState.active_quests.keys():
			if GameState.active_quests[key]["guild"] == gid and not tried.has(key):
				todo.append(key)
		if todo.is_empty():
			if GameState.available_quests(gid).is_empty():
				break
		for key: String in todo:
			if expired():
				break
			tried[key] = true
			var a: Dictionary = GameState.active_quests.get(key, {})
			if a.is_empty():
				continue
			var q := GameState.quest_def(a["id"])
			var did: bool = await solve(q, key)
			if GameState.active_quests.has(key) and not GameState.quest_ready(key):
				failed.append(q["title"])
				if not did:
					say("I could not do what '%s' asks (%s %s), so I can't tell whether it counts." % [q["title"], q["kind"], q["target"]], "warn", {"quest_blocked": q["id"]})
					continue
				bug("medium", "Quest '%s' does not progress when its goal is done (%s %s)" % [q["title"], q["kind"], q["target"]],
					"progress %d/%d" % [GameState.quest_progress(key), int(q["count"])], "quest|" + str(q["id"]))
		# Hand in and take the next ones.
		if await talk_to_envoy():
			var h := hud()
			await turn_in_all()
			await accept_all()
			h.close_panel()
	var done := GameState.done_quests.size()
	if done == 0:
		return "fail: no quest completed"
	return "pass" if failed.is_empty() else "fail: stuck on " + ", ".join(failed)


## True when the bot really performed the deed the quest asks for.
func solve(q: Dictionary, key: String) -> bool:
	var target: String = q["target"]
	var n := int(q["count"])
	var did := true
	match str(q["kind"]):
		"collect":
			await gather(target, n)
			ensure_item(target, n)
		"build":
			for i in n:
				did = await build(target, "thatch") and did
		"tame":
			for i in n:
				did = await tame(target) != null and did
		"breed":
			did = await breed(target, n)
		"slay":
			for i in n:
				did = await slay(target) and did
			# A kill can be stolen (a fall, another creature): two spares before calling it a bug.
			for i in 2:
				if GameState.quest_progress(key) < n and not expired():
					await slay(target)
		"craft":
			while GameState.quest_progress(key) < n and not expired():
				var before := GameState.quest_progress(key)
				did = await craft(target)
				if not did or GameState.quest_progress(key) == before:
					break
		"channel":
			for i in n:
				did = await channel(target) and did
		"remember":
			did = await remember(n)
		"summon":
			did = await call_spirit()
		"ward":
			did = await charge_ward()
		"defend":
			did = await defend()
		_:
			bug("medium", "Quest '%s' has a kind nothing in the game handles: %s" % [q["title"], q["kind"]])
			did = false
	return did


func goal_breeding() -> String:
	return "pass" if await breed("any", 1) else "fail: no baby"


# ------------------------------------------------------------------ gathering

func gather(item: String, n: int, max_secs: float = 40.0) -> void:
	if GameState.count(item) >= n or not item in GATHERABLE:
		return
	if player().tools_owned().has("stone_hatchet") and item in ["wood", "thatch", "fiber"]:
		await equip("stone_hatchet")
	elif player().tools_owned().has("stone_pick"):
		await equip("stone_pick")
	var end := frame + int(max_secs * 60.0)
	var skip: Dictionary = {}
	var moved := 0
	while GameState.count(item) < n and frame < end and not expired():
		var node := nearest_harvestable(item, skip)
		if node == null:
			if moved >= 3:
				break
			var spots: Array = knowledge["resources"].get(item, [])
			var spot: Vector3
			if moved == 0 and not spots.is_empty():
				var s: Array = spots[rng.randi() % spots.size()]
				spot = Vector3(s[0], s[1], s[2])
			else:
				spot = GameData.district_center(guild_index, rng.randf_range(200.0, 700.0))
			moved += 1
			await teleport(ground(spot.x, spot.z))
			await secs(2.0)
			continue
		var node_id := node.get_instance_id()
		if not await go(node.global_position, 2.0, 15.0, 8.0):
			skip[node_id] = true
			continue
		var before := GameState.count(item)
		for hit in 14:
			if not is_instance_valid(node) or GameState.count(item) >= n:
				break
			heal_up()
			face(node.global_position)
			await tap("attack")
			await secs(0.6)
		if GameState.count(item) == before and is_instance_valid(node):
			skip[node.get_instance_id()] = true
			if skip.size() >= 3:
				bug("medium", "Hitting a harvestable yields no %s though it lists it" % item,
					"%s yields %s, stood %.1f m away" % [node.kind, node.yields, flat_dist(player().global_position, node.global_position)], "harvest|" + item)
				break
		elif GameState.count(item) > before and player():
			if not knowledge["resources"].has(item):
				knowledge["resources"][item] = [pos_arr(player().global_position)]
				say("Tip: %s grows around (%d, %d) in %s." % [GameData.item_name(item), player().global_position.x, player().global_position.z, guild()["name"]],
					"tip", {"resource": item, "pos": pos_arr(player().global_position)})


func nearest_harvestable(item: String, skip: Dictionary) -> Node3D:
	var best: Node3D = null
	var best_d := 80.0
	for n in get_tree().get_nodes_in_group("harvestable"):
		if not n.yields.has(item) or skip.has(n.get_instance_id()):
			continue
		var d: float = n.global_position.distance_to(player().global_position)
		if d < best_d:
			best = n
			best_d = d
	return best


# ------------------------------------------------------------------ tools

## Equip with the number keys, exactly as a player has to.
func equip(tool_id: String) -> bool:
	if GameState.equipped == tool_id:
		return true
	var tools := player().tools_owned()
	var i := tools.find(tool_id)
	if i < 0:
		return false
	if i + 2 > 6:
		bug("high", "A tool you own cannot be equipped: only 6 hotkeys, slot 1 is fists",
			"Owning %s, '%s' is number %d in the list; keys 2-6 reach only the first five and there is no other way to equip it." % [tools, tool_id, i + 1], "hotbar-overflow")
		GameState.equipped = tool_id
		assist("equipped without a hotkey")
		return false
	await tap("slot_%d" % (i + 2))
	if GameState.equipped != tool_id:
		bug("medium", "Number key does not equip the tool shown for it", "wanted %s on key %d, got '%s'" % [tool_id, i + 2, GameState.equipped])
		return false
	return true


# ------------------------------------------------------------------ building

## A flat, dry, open spot near the district's middle ring for this bot's base.
func base_spot() -> Vector3:
	var c := GameData.district_center(guild_index, 260.0 + bot_index * 6.0)
	for k in 40:
		var p := c + Vector3(rng.randf_range(-30, 30), 0, rng.randf_range(-30, 30))
		var hs := [GameData.height(p.x - 3, p.z - 3), GameData.height(p.x + 3, p.z + 3), GameData.height(p.x - 3, p.z + 3), GameData.height(p.x + 3, p.z - 3)]
		if hs.max() - hs.min() < 0.8 and GameData.fluid_at(p.x, p.z).is_empty():
			return ground(p.x, p.z)
	return ground(c.x, c.z)


func _select_piece(piece_id: String, tier: String) -> bool:
	var b: Node = player().builder
	if not b.active:
		await tap("build_mode")
	if not b.active:
		bug("high", "B does not open build mode")
		return false
	for i in b.piece_ids.size() + 1:
		if b.piece_ids[b.piece_i] == piece_id:
			break
		await tap("build_next")
	for i in b.tier_ids.size() + 1:
		if b.tier() == tier:
			break
		await tap("build_tier")
	return b.piece_ids[b.piece_i] == piece_id and b.tier() == tier


## Place one piece through build mode. Pieces that need a foundation aim at one.
func build(piece_id: String, tier: String) -> bool:
	if player() == null:
		return false
	var b: Node = player().builder
	var def: Dictionary = GameData.building["pieces"].get(piece_id, {})
	if def.is_empty():
		bug("medium", "Quest asks for a building piece that does not exist: " + piece_id)
		return false
	var cost: Dictionary = b.cost_for(piece_id, tier)
	for k in cost:
		ensure_item(k, int(cost[k]))
	ensure_level(int(GameData.building["tiers"][tier].get("unlock_level", 1)))
	var needs_found := piece_id in ["wall", "doorway", "pillar", "ceiling", "door"]
	var founds := GameState.structures.filter(func(s): return is_instance_valid(s) and s.piece_id == "foundation")
	if needs_found:
		founds = founds.filter(func(s): return flat_dist(s.global_position, player().global_position) < 60.0)
		if founds.is_empty():
			await build("foundation", tier)
			founds = GameState.structures.filter(func(s): return is_instance_valid(s) and s.piece_id == "foundation")
		if piece_id == "door":
			await build("doorway", tier)
		if founds.is_empty():
			return false
	for attempt in 24:
		if expired():
			return false
		var aim: Vector3
		if needs_found:
			var f: Node3D = founds[attempt % founds.size()]
			if flat_dist(f.global_position, player().global_position) > 8.0:
				await go(f.global_position + Vector3(6, 0, 0), 2.0, 15.0, 6.0)
			aim = f.global_position + Vector3.UP * 0.3
		else:
			if attempt % 8 == 0:
				var spot := base_spot()
				if flat_dist(spot, player().global_position) > 25.0 or attempt > 0:
					await go(spot, 3.0, 20.0, 10.0)
			var a := (attempt % 8) * TAU / 8.0
			aim = player().global_position + Vector3(sin(a), 0, cos(a)) * (5.0 + attempt % 3 * 2.5)
			aim.y = GameData.height(aim.x, aim.z)
		if not await _select_piece(piece_id, tier):
			return false
		for k in cost:
			ensure_item(k, int(cost[k]))
		var eye := player().global_position + Vector3.UP * 1.6
		var flat := Vector2(aim.x - eye.x, aim.z - eye.z).length()
		face(aim, clampf(atan2(aim.y - eye.y, flat), -1.2, 0.3))
		await frames(4)
		if not b._valid:
			await tap("build_rotate")
			continue
		var before := GameState.structures.size()
		await tap("attack")
		await frames(6)
		if GameState.structures.size() > before:
			b.set_active(false)
			return true
		bug("medium", "Green build ghost but clicking places nothing: " + piece_id)
	b.set_active(false)
	bug("medium", "Cannot place %s (%s) anywhere after 24 tries" % [def["name"], tier],
		"materials and level were sufficient; player at %s" % player().global_position, "place|%s" % piece_id)
	return false


# ------------------------------------------------------------------ creatures

func nearest_wild(species: String, radius: float = 60.0) -> Creature:
	var best: Creature = null
	var best_d := radius
	for n in get_tree().get_nodes_in_group("creature"):
		var c := n as Creature
		if c == null or c.tamed or c.is_boss() or c.state == Creature.State.DEAD or (species != "any" and c.species_id != species):
			continue
		var d := c.global_position.distance_to(player().global_position)
		if d < best_d:
			best = c
			best_d = d
	return best


func spawn_wild(species: String, lvl: int = 5) -> Creature:
	var p := player()
	if GameData.district_index(p.global_position.x, p.global_position.z) < 0:
		var home := GameData.district_center(guild_index, 300.0)
		await teleport(ground(home.x, home.z))
		p = player()
	var a := rng.randf() * TAU
	var at := p.global_position + Vector3(sin(a), 0, cos(a)) * 8.0
	var c := Creature.new()
	c.setup(species, lvl)
	main.spawner.add_child(c)
	c.global_position = ground(at.x, at.z, 1.0)
	assist("spawned a creature")
	await frames(20)
	return c if is_instance_valid(c) else null


func _any_species() -> String:
	var mild: Array = guild()["creatures"].filter(func(id): return GameData.species.has(id) and GameData.species[id].get("temperament", "") != "aggressive")
	return mild[rng.randi() % mild.size()] if not mild.is_empty() else "sporeback"


## Chase and hit until `done` says so. Returns false on timeout.
func fight(c, done: Callable, max_secs: float) -> bool:   # c may be freed mid-fight
	var end := frame + int(max_secs * 60.0)
	while frame < end and not expired():
		if not is_instance_valid(c) or done.call():
			release_all()
			return true
		var p := player()
		heal_up()
		var d := flat_dist(p.global_position, c.global_position) - float(c.def.get("size", 1.0)) * 0.6
		face(c.global_position, -0.2)
		if d > 2.2:
			press("move_forward")
			press("sprint")
			await frames(8)
			if d > 30.0:
				release_all()
				await teleport(c.global_position + Vector3(4, 0, 0))
		else:
			release_all()
			await tap("attack")
			await secs(0.6)
	release_all()
	return not is_instance_valid(c) or done.call()


func slay(species: String) -> bool:
	var c := nearest_wild(species)
	if c == null:
		c = await spawn_wild(species if species != "any" else _any_species())
	if c == null:
		return false
	var id := c.species_id
	if player().tools_owned().has("spear"):
		await equip("spear")
	var dead := func(): return not is_instance_valid(c) or c.state == Creature.State.DEAD
	if not await fight(c, dead, 30.0) and is_instance_valid(c):
		c.take_damage(c.hp + 1.0, 0.0, player())
		assist("finished off a creature")
	await secs(1.5)
	if is_instance_valid(c) and c.state == Creature.State.DEAD:
		await secs(1.5)
		if is_instance_valid(c):
			bug("medium", "Dead %s never disappears" % id)
	return true


## A mild species that a club can knock out without killing.
func _sturdy_species() -> String:
	var ok: Array = guild()["creatures"].filter(func(id): return GameData.species.has(id) and GameData.species[id].get("temperament", "") != "aggressive" and _can_club(id))
	return ok[rng.randi() % ok.size()] if not ok.is_empty() else "sporeback"


## Would a level 5 specimen survive being clubbed until it passes out?
func _can_club(id: String) -> bool:
	var probe := Creature.new()
	probe.setup(id, 5)
	var club: Dictionary = GameData.items["wooden_club"]
	var dmg := float(club.get("damage", 5)) * GameState.walker_bonus("damage") * (1.0 + GameState.level * 0.02)
	var torp := float(club.get("torpor", 0))
	var ok := torp > 0.0 and ceilf(probe.max_torpor / torp) < ceilf(probe.max_hp / dmg)
	probe.free()
	return ok


var _why := ""                  # why the last tame() gave up


func tame(species: String) -> Creature:
	_why = ""
	var id := species if species != "any" else _sturdy_species()
	if not _can_club(id):
		say("%s usually dies before a wooden club can knock it out." % GameData.species[id].get("name", id), "warn", {"fragile": id})
		if GameData.quests.any(func(q): return q["kind"] == "tame" and q["target"] == id):
			bug("medium", "A quest asks you to tame %s, but a wooden club kills it before it passes out" % GameData.species[id].get("name", id),
				"Level 5, %s: hits to kill <= hits to knock out. Only spells or bolts (level 10+) could work." % walker_id, "fragile-quest|" + id)
	var c := nearest_wild(id, 40.0)
	if c == null:
		c = await spawn_wild(id)
	if c == null:
		_why = "no wild %s to be found" % id
		return null
	ensure_item("wooden_club", 1)
	await equip("wooden_club")
	var out := func(): return not is_instance_valid(c) or c.state == Creature.State.UNCONSCIOUS or c.state == Creature.State.DEAD
	if not await fight(c, out, 25.0) and is_instance_valid(c):
		c.take_damage(0.0, c.max_torpor + 10.0, player())
		assist("forced a knockout")
	if not is_instance_valid(c) or c.state != Creature.State.UNCONSCIOUS:
		_why = "the wild %s died before it could be knocked out" % id
		return null
	var food: String = c.def.get("favorite_food", "berries")
	if not GameData.items.has(food):
		bug("medium", "%s's favourite food is not an item: %s" % [id, food])
		food = "berries"
	ensure_item("kibble", 0)
	ensure_item(food, 20)
	var feeds := 0
	while is_instance_valid(c) and not c.tamed and feeds < 40 and not expired():
		if c.state != Creature.State.UNCONSCIOUS:
			c.take_damage(0.0, c.max_torpor + 10.0, player())
			assist("forced a knockout")
		if player().interact_target() != c and not await approach(c, 1.8 + float(c.def.get("size", 1.0))):
			bug("medium", "Cannot target an unconscious %s to feed it" % id,
				"E would act on %s" % player().interact_target(), "feedtarget|" + id)
			return null
		ensure_item(food, 2)
		var t0: float = c.taming
		await tap("interact")
		await frames(10)
		feeds += 1
		if is_instance_valid(c) and not c.tamed and c.taming <= t0 and c.state == Creature.State.UNCONSCIOUS:
			bug("medium", "Feeding %s does not raise taming" % id, "food offered: %s" % c.best_food(), "nofeed|" + id)
			return null
	if not is_instance_valid(c) or not c.tamed:
		_why = "the %s was not tamed after %d feeds" % [id, feeds]
		return null
	if not GameState.tames.has(c):
		bug("high", "Tamed %s is not added to your tames" % id)
	if not knowledge["food"].has(id):
		knowledge["food"][id] = food
		say("Tip: %s tames on %s, took %d feeds at level %d." % [c.def.get("name", id), GameData.item_name(food), feeds, c.level], "tip", {"species": id, "food": food})
	return c


func breed(species: String, n: int) -> bool:
	var id := species if species != "any" else _sturdy_species()
	var mine := GameState.tames.filter(func(t): return is_instance_valid(t) and t.species_id == id and t.maturity >= 1.0)
	while mine.size() < 2 and not expired():
		var t := await tame(id)
		if t == null:
			say("I could not tame a %s for breeding (%s), so I was handed one." % [id, _why if _why != "" else "taming failed"], "warn")
			t = await spawn_wild(id)
			if t == null:
				return false
			t._become_tamed()
			assist("granted a tame")
		mine.append(t)
		mine = mine.filter(func(x): return is_instance_valid(x))   # the first can die while we tame the second
	if mine.size() < 2:
		return false
	var mom: Creature = mine[0]
	var dad: Creature = mine[1]
	if mom.male == dad.male:
		mom.male = false
		dad.male = true
		assist("set creature sexes")
	elif mom.male:
		mom = mine[1]
		dad = mine[0]
	for i in n:
		if expired():
			return false
		mom.mate_cooldown = 0.0
		dad.mate_cooldown = 0.0
		if i > 0:
			assist("skipped mating cooldown")
		var at := player().global_position
		mom.global_position = ground(at.x + 2.5, at.z, 0.5)
		dad.global_position = ground(at.x - 2.5, at.z, 0.5)
		assist("moved tames together")
		await frames(20)
		for t in [mom, dad]:
			if not t.breeding_enabled:
				var o: Vector3 = t.global_position
				await go(o + (o - at).normalized() * 1.5, 1.0, 8.0)
				if player()._nearest_tame(15.0) == t:
					await tap("tame_breed")
				if not t.breeding_enabled:
					t.breeding_enabled = true
					assist("toggled breeding directly")
		var before := GameState.tames.size()
		var pair := [mom, dad]      # a tame can die while we wait; never capture it directly
		var lost := func():
			for t in pair:      # keep wild creatures from ending the test
				if is_instance_valid(t) and t.state != Creature.State.DEAD:
					t.hp = t.max_hp
			return pair.any(func(t): return not is_instance_valid(t) or t.state == Creature.State.DEAD)
		assist("kept the breeding pair healthy")
		if not await wait_until(func(): return lost.call() or pair[0].gestation > 0.0 or pair[1].gestation > 0.0 or GameState.tames.size() > before, 15.0):
			bug("medium", "A male and female %s with breeding on, side by side, never mate" % id,
				"distance %.1f m, cooldowns %.0f / %.0f" % [mom.global_position.distance_to(dad.global_position), mom.mate_cooldown, dad.mate_cooldown], "nomate|" + id)
			return false
		if not lost.call():
			await wait_until(func(): return lost.call() or GameState.tames.size() > before, 90.0)
		if GameState.tames.size() > before:
			continue
		if lost.call():
			say("One of my %s pair died while I was breeding them." % id, "warn")
			return false
		bug("medium", "Pregnancy never produces a baby (%s)" % id,
			"mother gestation %.1f s left, state %d, stagger %.2f" % [mom.gestation, mom.state, mom.stagger], "nobaby|" + id)
		return false
	return true


func defend() -> bool:
	var home := GameData.district_center(guild_index, 300.0)
	await teleport(ground(home.x, home.z))
	await secs(2.0)
	var raiders: Array = main.citizens.start_incursion() if main.citizens.incursion.is_empty() else main.citizens.incursion
	assist("triggered an incursion")
	if raiders.is_empty():
		bug("medium", "No incursion can start in %s although its envoy asks you to defend it" % guild()["name"],
			"city_here() at %s returns %s" % [player().global_position, main.citizens.city_here()], "noincursion|" + guild()["id"])
		return false
	for c in raiders.duplicate():
		if expired():
			return false
		if is_instance_valid(c):
			var dead := func(): return not is_instance_valid(c) or c.state == Creature.State.DEAD
			if not await fight(c, dead, 20.0) and is_instance_valid(c):
				c.take_damage(c.hp + 1.0, 0.0, player())
				assist("finished off a creature")
	await secs(3.0)
	return true


# ------------------------------------------------------------------ magic and places

func channel(element: String) -> bool:
	var springs: Array = main.ley_springs.filter(func(s): return (element == "any" or s.element == element) and s.charge >= 1.0)
	if springs.is_empty():
		bug("medium", "No charged ley spring of element %s exists anywhere" % element)
		return false
	springs.sort_custom(func(a, b): return a.global_position.distance_to(player().global_position) < b.global_position.distance_to(player().global_position))
	for s: Node3D in springs.slice(0, 3):
		if await approach(s, 3.5):
			var uses: int = s.uses
			await tap("interact")
			await frames(10)
			if s.uses == uses:
				bug("medium", "Pressing E on a charged ley spring does nothing")
			return s.uses > uses
	bug("medium", "Cannot reach a ley spring", "tried %d" % mini(3, springs.size()), "spring-reach")
	return false


func remember(n: int) -> bool:
	var list: Array = main.ruins.filter(func(r): return not r.read)
	list.sort_custom(func(a, b): return a.global_position.distance_to(player().global_position) < b.global_position.distance_to(player().global_position))
	var got := 0
	for r: Node3D in list:
		if got >= n or expired():
			break
		if await approach(r, 3.0):
			var before := GameState.lore_read.size()
			await tap("interact")
			await frames(10)
			if GameState.lore_read.size() > before:
				got += 1
			else:
				bug("medium", "Touching a memory stone gives no memory", "ruin at %s" % r.global_position, "ruin-e")
		else:
			bug("low", "Cannot walk up to a memory stone at (%d, %d)" % [r.global_position.x, r.global_position.z],
				"E would act on %s" % player().interact_target(), "ruin-reach|%d" % r.shard_index)
	return got >= n


func call_spirit() -> bool:
	if preload("res://scripts/magic/summoning.gd").active_spirit(get_tree()):
		return true
	GameState.mana = GameState.max_mana()
	assist("refilled mana")
	var el := GameData.element_at(player().global_position.x, player().global_position.z)
	await tap("summon")
	await frames(20)
	if preload("res://scripts/magic/summoning.gd").active_spirit(get_tree()) == null:
		bug("medium", "Z with full mana summons nothing (%s land)" % el, "at %s" % player().global_position, "nosummon|" + el)
		return false
	return true


func charge_ward() -> bool:
	if not await build("ward_stone", "thatch"):
		return false
	var wards := get_tree().get_nodes_in_group("ward_stone")
	var w: Node3D = wards[-1]
	GameState.mana = GameState.max_mana()
	assist("refilled mana")
	if await approach(w, 2.0):
		await tap("interact")
		await frames(10)
		if w.ward_mana <= 0.0:
			bug("medium", "E on a Ward Stone with mana does not charge it")
		return w.ward_mana > 0.0
	bug("medium", "Cannot target a Ward Stone you just placed", "E would act on %s" % player().interact_target(), "wardtarget")
	return false


# ------------------------------------------------------------------ crafting

func craft(item: String) -> bool:
	var r := GameData.recipe_for(item)
	if r.is_empty():
		bug("medium", "No recipe for " + item)
		return false
	ensure_level(int(r.get("level", 1)))
	while GameState.bosses_beaten() < int(r.get("bosses", 0)):
		GameState.bosses_defeated["the_arbiter"] = true
		assist("marked a guardian beaten")
	var st: String = r.get("station", "")
	if st != "" and not GameState.near_station(st):
		if GameState.station_node(st) == null:
			if not await build(st, "thatch"):
				return false
		var s := GameState.station_node(st)
		if s != null and not GameState.near_station(st):
			if await approach(s, 2.0):
				ensure_item("wood", 10)
				await tap("interact")
	for k in r["needs"]:
		ensure_item(k, int(r["needs"][k]))
	if _craft_click_is_too_risky():
		var had := GameState.count(item)
		GameState.craft(item)
		assist("crafted without pressing the button (it crashes the game)")
		return GameState.count(item) > had
	var h := hud()
	await tap("craft_menu")
	if not h.panel.visible:
		bug("high", "C does not open the crafting menu")
		return false
	if st != "" and not GameState.near_station(st):
		say("I could not get a lit %s in reach to make %s." % [st, GameData.item_name(item)], "warn")
		h.close_panel()
		return false
	var btn := _craft_button(GameData.item_name(item))
	if btn == null or btn.disabled:
		bug("medium", "Craft button for %s is %s with materials, level and station satisfied" % [GameData.item_name(item), "missing" if btn == null else "disabled"],
			"near station '%s': %s" % [st, GameState.near_station(st)], "craftbtn|" + item)
		h.close_panel()
		return false
	var before := GameState.count(item)
	await press_button(btn)
	await frames(5)
	h.close_panel()
	if GameState.count(item) <= before:
		bug("high", "Crafting %s uses the button but adds nothing" % GameData.item_name(item))
		return false
	return true


var _warned_craft := false


## Learned from the board: the Craft button can take the game down. Bramble, the
## crafter, keeps pressing it (until restarted) so a fix gets noticed.
func _craft_click_is_too_risky() -> bool:
	var known: bool = knowledge["bugs"].keys().any(func(k): return str(k).begins_with("crash-scripts/ui/hud.gd-_clear_panel"))
	var restarted := not skip_goals.is_empty()      # it has just crashed on us
	if not restarted and (not known or bot_name == "Bramble"):
		return false
	if not _warned_craft:
		_warned_craft = true
		say("The board says pressing Craft can crash the game, so I am crafting without the button.", "warn")
	return true


func _craft_button(item_name: String) -> Button:
	for grid in hud().panel_body.find_children("*", "GridContainer", true, false):
		if not grid.is_in_group("recipe_cards"):
			continue
		for card in grid.get_children():
			for l in card.find_children("*", "Label", true, false):
				if l.text == item_name or l.text.begins_with(item_name + "  x"):
					return find_button(card, "Craft")
	return null


# ------------------------------------------------------------------ guardian

func goal_guardian() -> String:
	var bid: String = guild()["boss"]
	var bdef: Dictionary = GameData.bosses[bid]
	var sigil: String = bdef["summon_item"]
	if GameState.count(sigil) == 0:
		ensure_level(12)
		ensure_item(sigil, 1)
		say("The quest line did not hand me the %s, so I granted it to reach %s." % [GameData.item_name(sigil), bdef["name"]])
	ensure_level(30)
	GameState.health = GameState.max_health
	GameState.food = 100.0
	var altar: Node3D = main.altars[guild_index]
	if not await approach(altar, 4.5):
		bug("high", "Cannot reach the guardian altar of %s" % guild()["name"],
			"altar at %s, player at %s, E would act on %s" % [altar.global_position, player().global_position, player().interact_target()], "altar|" + guild()["id"])
		return "fail: cannot reach altar"
	await tap("interact")
	await frames(20)
	var boss: Node3D = altar.boss_alive
	if boss == null or not is_instance_valid(boss):
		bug("high", "Offering the sigil does not summon " + bdef["name"])
		return "fail: no boss"
	if GameState.count(sigil) > 0:
		bug("low", "Sigil is not used up by the altar", GameData.item_name(sigil))
	for t in ["aether_blade", "spear"]:
		ensure_item(t, 1)
		break
	await equip("aether_blade")
	# Fight for a while in each phase so every attack gets to happen.
	var seen_phase := {}
	for phase_floor: float in [0.66, 0.33, 0.0]:
		var end := frame + 60 * 25
		while frame < end and not expired() and is_instance_valid(boss) and boss.state != Creature.State.DEAD:
			await _boss_round(boss)
			if is_instance_valid(boss):
				seen_phase[boss.phase] = true
		if not is_instance_valid(boss) or boss.state == Creature.State.DEAD:
			break
		if boss.hp / boss.max_hp > phase_floor:
			boss.shield_hp = 0.0
			var cut: float = boss.hp - boss.max_hp * phase_floor + (1.0 if phase_floor > 0.0 else 10.0)
			boss.take_damage(cut, 0.0, player())
			assist("chunked boss health")
			await secs(1.0)
	release_all()
	if is_instance_valid(boss) and boss.state != Creature.State.DEAD:
		bug("high", "%s cannot be killed: still alive after all its health was removed" % bdef["name"], "hp %.0f / %.0f" % [boss.hp, boss.max_hp])
		return "fail: boss alive"
	await secs(4.0)
	if not GameState.bosses_defeated.has(bid):
		bug("high", "Killing %s is not recorded as a win" % bdef["name"])
	if seen_phase.size() < 3 and player():
		say("%s: I only saw phases %s before it went down." % [bdef["name"], seen_phase.keys()])
	if altar.arena and altar.arena.get("sealed") == true:
		bug("high", "Arena stays sealed after %s dies" % bdef["name"])
	var caches := get_tree().get_nodes_in_group("interactable").filter(func(n): return n.get_script() and str(n.get_script().resource_path).ends_with("loot_cache.gd"))
	if caches.is_empty():
		bug("medium", "No loot cache appears after %s dies" % bdef["name"])
	else:
		var cache: Node3D = caches[-1]
		if await approach(cache, 2.5):
			var before := GameState.inventory.duplicate()
			await tap("interact")
			await secs(2.0)
			if GameState.inventory == before:
				bug("medium", "Opening %s's loot cache gives nothing" % bdef["name"])
		else:
			bug("medium", "Cannot reach %s's loot cache" % bdef["name"], "cache at %s" % cache.global_position, "cache|" + bid)
	say("%s is down." % bdef["name"])
	return "pass"


## One beat of a boss fight: step out of telegraphs, hit, cast.
func _boss_round(boss: Node3D) -> void:
	var p := player()
	if p == null:
		return
	heal_up()
	var danger: Variant = null
	for s: Dictionary in boss.strikes:
		var at: Vector3 = s["at"]
		if s["shape"] == "circle" and flat_dist(at, p.global_position) < float(s["radius"]) + 0.5:
			danger = at
	var d := flat_dist(p.global_position, boss.global_position)
	if d > 40.0:
		release_all()
		await teleport(boss.global_position + Vector3(6, 0, 0))
		return
	if danger != null and rng.randf() < 0.6:
		var away: Vector3 = p.global_position - danger
		away.y = 0.0
		if away.length() < 0.2:
			away = Vector3.RIGHT
		face(p.global_position + away.normalized() * 10.0)
		press("move_forward")
		await tap("dodge")
		await secs(0.5)
		release("move_forward")
		return
	face(boss.global_position, -0.15)
	if d - float(boss.def.get("size", 2.0)) * 0.6 > 2.5:
		press("move_forward")
		press("sprint")
		await frames(10)
		release_all()
		return
	await tap("attack")
	if rng.randf() < 0.15:
		await tap("ability_q")
	if rng.randf() < 0.03:
		GameState.mana = GameState.max_mana()
		await tap("ability_f")
	await secs(0.4)


# ------------------------------------------------------------------ explorer

func goal_explore_districts() -> String:
	var seen := 0
	for i in GameData.DISTRICT_COUNT:
		if expired():
			break
		var di := (i + run_id) % GameData.DISTRICT_COUNT
		var r := rng.randf_range(250.0, 900.0)
		var c := GameData.district_center(di, r)
		await teleport(ground(c.x, c.z))
		await secs(2.5)
		var p := player()
		if GameData.district_index(p.global_position.x, p.global_position.z) != di:
			bug("low", "district_center(%d) lands in another district" % di, str(c))
		# Walk a loop of real steps.
		for leg in 4:
			var a := leg * TAU / 4.0 + rng.randf()
			var from := player().global_position
			face(from + Vector3(sin(a), 0, cos(a)) * 20.0)
			press("move_forward")
			press("sprint")
			await secs(1.5)
			await tap("jump")
			await secs(1.0)
			release_all()
			if flat_dist(from, player().global_position) < 0.5 and await is_trapped():
				bug("high", "Player is trapped and cannot move in any direction", "at %s in %s" % [player().global_position, GameData.guilds[di]["name"]],
					"trapped|%d|%d" % [int(from.x / 8), int(from.z / 8)])
		if main.streamer.get_child_count() == 0:
			bug("high", "No terrain streamed in %s" % GameData.guilds[di]["name"])
		seen += 1
	return "pass" if seen >= 8 else "fail: only %d districts" % seen


func goal_world_map() -> String:
	for i in 3:
		await tap("world_map")
		if not hud().world_map_open():
			bug("medium", "M does not open the world map")
			return "fail"
		await secs(1.0)
		await tap("world_map")
		if hud().world_map_open():
			bug("medium", "M does not close the world map")
			return "fail"
	await tap("world_map")
	await tap("pause")
	if hud().world_map_open():
		bug("medium", "Esc does not close the world map")
	if not player().mouse_captured:
		bug("medium", "Mouse stays released after closing the world map")
	return "pass"


func goal_landmarks() -> String:
	for note in main.notes.slice(run_id % 3, main.notes.size(), 3).slice(0, 8):
		if expired():
			break
		if await approach(note, 2.0):
			await tap("interact")
			await frames(10)
			if not hud().panel.visible:
				bug("medium", "Reading an explorer note opens no page", "at %s" % note.global_position, "note-e")
			else:
				await tap("pause")
				if hud().panel.visible:
					bug("medium", "Esc does not close an explorer note")
					hud().close_panel()
		else:
			bug("low", "Cannot walk up to an explorer note at (%d, %d)" % [note.global_position.x, note.global_position.z],
				"E would act on %s" % player().interact_target(), "note-reach|%d|%d" % [int(note.global_position.x), int(note.global_position.z)])
	await channel("any")
	await remember(2)
	return "pass"


func goal_town_doors() -> String:
	var inter: Node = main.interiors
	var rooms: Array = []
	for gid in inter.towns:
		for id in inter.towns[gid]:
			rooms.append(inter.towns[gid][id])
	var entered := 0
	var k: int = (run_id * 7 + bot_index * 11) % maxi(rooms.size(), 1)
	for i in mini(12, rooms.size()):
		if expired():
			break
		var r: Dictionary = rooms[(k + i * 5) % rooms.size()]
		var label := "%s/%s" % [r["guild"], r.get("name", "?")]
		var door: Vector3 = inter.door_at(r)
		var front := Vector3(r["front"][0], 0, r["front"][1])
		await teleport(door + front * 2.0)
		await secs(1.0)
		face(door)
		await frames(20)
		if not inter.open_to(r):
			continue
		if player().interact_target() == null or player().interact_target() != inter._door:
			await go(door + front * 1.0, 0.8, 8.0)
			face(door)
			await frames(20)
		if player().interact_target() != inter._door:
			var other := player().interact_target()
			if other != null:
				bug("low", "Someone standing by a door takes the E key instead of the door",
					"%s: door at %s, E would act on %s" % [label, door, other.name], "door-blocked")
			else:
				bug("low", "No door prompt at %s" % label, "door at %s, nothing to use" % door, "door|" + label)
			continue
		await tap("interact")
		await secs(1.0)
		if not player().in_room:
			bug("medium", "Door of %s does not let you in" % label, str(door), "enter|" + label)
			continue
		entered += 1
		_grace = 60
		var inside := player().global_position
		for a in 4:
			face(inside + Vector3(sin(a * PI / 2), 0, cos(a * PI / 2)) * 4.0)
			press("move_forward")
			await secs(0.8)
			release_all()
		if player().global_position.y < inside.y - 3.0:
			bug("high", "Fell through the floor inside %s" % label, "from %s to %s" % [inside, player().global_position], "floor|" + label)
		if inter._exit != null and is_instance_valid(inter._exit) and await approach(inter._exit, 1.2):
			await tap("interact")
			await secs(1.0)
		if player().in_room:
			bug("medium", "Cannot walk out of %s" % label, "player at %s" % player().global_position, "exit|" + label)
			inter.leave()
			await secs(1.0)
	return "pass" if entered > 0 else "fail: entered no building"


# ------------------------------------------------------------------ gatherer

func goal_harvest_all() -> String:
	var missing: Array = []
	for item: String in GATHERABLE:
		if expired():
			break
		var before := GameState.count(item)
		await gather(item, before + 3, 20.0)
		if GameState.count(item) <= before:
			missing.append(item)
	if not missing.is_empty():
		say("I found no way to gather %s near %s." % [", ".join(missing), guild()["name"]], "warn", {"ungathered": missing})
	return "pass"


func goal_craft_everything() -> String:
	var failed: Array = []
	for r: Dictionary in GameData.recipes:
		if expired():
			return "fail: ran out of time"
		if not await craft(r["out"]):
			failed.append(r["out"])
	return "pass" if failed.is_empty() else "fail: could not craft " + ", ".join(failed)


# ------------------------------------------------------------------ builder

func goal_build_everything() -> String:
	var failed: Array = []
	var pieces: Array = GameData.building["pieces"].keys()
	for tier: String in ["thatch", "wood", "stone", "metal", "aethersteel"]:
		ensure_level(int(GameData.building["tiers"][tier].get("unlock_level", 1)))
		while GameState.bosses_beaten() < int(GameData.building["tiers"][tier].get("unlock_bosses", 0)):
			GameState.bosses_defeated["the_arbiter"] = true
			assist("marked a guardian beaten")
		var list: Array = pieces if tier == "thatch" else ["foundation", "wall", "doorway"]
		for pid: String in list:
			if expired():
				return "fail: ran out of time"
			if not await build(pid, tier):
				failed.append("%s/%s" % [pid, tier])
	return "pass" if failed.is_empty() else "fail: could not place " + ", ".join(failed)


func goal_use_structures() -> String:
	var by_piece: Dictionary = {}
	for s in GameState.structures:
		if is_instance_valid(s):
			by_piece[s.piece_id] = s
	for pid: String in ["door", "gate", "storage_chest", "feeding_trough", "campfire", "forge", "kibble_mill", "ward_stone"]:
		if not by_piece.has(pid) or expired():
			continue
		var s: Node3D = by_piece[pid]
		ensure_item("wood", 12)
		ensure_item("berries", 8)
		if not is_instance_valid(s) or s.interact_label() == "":
			continue
		if await approach(s, 2.2):
			for i in 2:
				await tap("interact")
				await secs(0.6)
				if hud().panel.visible:
					hud().close_panel()
		else:
			say("Could not target my own %s; E acted on something else." % pid, "warn", {"untargetable": pid})
	return "pass"


func goal_demolish() -> String:
	var removed := 0
	var mine := GameState.structures.duplicate()
	mine.reverse()
	for s in mine:
		if removed >= 6 or expired():
			break
		if not is_instance_valid(s):
			continue
		await go(s.global_position + Vector3(5, 0, 0), 2.0, 12.0, 6.0)
		if not is_instance_valid(s):
			continue
		if not player().builder.active:
			await tap("build_mode")
		var eye := player().global_position + Vector3.UP * 1.6
		var aim: Vector3 = s.global_position + Vector3.UP * 0.2
		face(aim, clampf(atan2(aim.y - eye.y, flat_dist(aim, eye)), -1.2, 0.4))
		await frames(4)
		var before := GameState.structures.size()
		await tap("eat")
		await frames(5)
		if GameState.structures.size() < before:
			removed += 1
	if player().builder.active:
		await tap("build_mode")
	return "pass" if removed > 0 else "fail: demolished nothing"


# ------------------------------------------------------------------ fighter

func goal_weapons() -> String:
	ensure_level(30)
	var weapons: Array = GameData.items.keys().filter(func(k): return GameData.items[k].get("type", "") == "tool")
	for w: String in weapons:
		ensure_item(w, 1)
	ensure_item("tranq_bolt", 1)
	weapons.sort()
	for w: String in weapons:
		if expired():
			break
		await equip(w)
		var c := await spawn_wild(_any_species(), 3)
		if c == null:
			continue
		var hp0 := c.hp
		var tq0 := c.torpor
		var changed := func(): return not is_instance_valid(c) or c.hp < hp0 or c.torpor > tq0 or c.state == Creature.State.DEAD
		if not await fight(c, changed, 15.0) and is_instance_valid(c):
			# A rock or tree may have taken the swings: try once on a clear, still target.
			c.set_physics_process(false)
			var fwd: Vector3 = player()._forward()
			fwd.y = 0.0
			c.global_position = player().global_position + fwd.normalized() * 2.0
			await secs(0.8)
			player().attack()
			await secs(0.6)
			if is_instance_valid(c) and not changed.call():
				bug("medium", "Weapon %s never damages a creature in reach" % w, "", "noweapon|" + w)
		if is_instance_valid(c):
			if is_instance_valid(c):
				c.queue_free()
	return "pass"


func goal_combat_variety() -> String:
	var ids: Array = guild()["creatures"].duplicate()
	for pool in GameData.creature_pools.values():
		if pool is Dictionary:
			var extra: Array = pool.get("ids", [])
			if not extra.is_empty():
				ids.append(extra[rng.randi() % extra.size()])
	for id: String in ids:
		if expired():
			break
		if not GameData.species.has(id):
			bug("medium", "District or pool lists a creature that does not exist: " + id)
			continue
		var c := await spawn_wild(id, rng.randi_range(1, 15))
		if c == null:
			continue
		await tap("lock_on")
		# Let it act for a moment, then fight.
		for i in 3:
			await secs(1.0)
			await tap("dodge")
		var dead := func(): return not is_instance_valid(c) or c.state == Creature.State.DEAD
		if not await fight(c, dead, 12.0) and is_instance_valid(c):
			c.take_damage(c.hp + 1.0, 0.0, player())
			assist("finished off a creature")
		if player().lock_target != null:
			await secs(0.5)
			if player().lock_target != null and is_instance_valid(player().lock_target) and player().lock_target.state == Creature.State.DEAD:
				bug("low", "Lock-on stays on a dead creature")
	return "pass"


func goal_die_and_respawn() -> String:
	var p := player()
	var home := GameData.district_center(guild_index, 300.0)
	await teleport(ground(home.x, home.z))
	GameState.health = 5.0
	p.invuln = 0.0
	p.ward_hp = 0.0
	p.ward_t = 0.0
	_grace = 120
	var inv := GameState.inventory.duplicate()
	p.take_damage(1000.0, 0.0, null)
	await secs(3.0)
	p = player()
	if GameState.health <= 0.0:
		bug("high", "Dying leaves you at 0 health")
		return "fail"
	if flat_dist(p.global_position, Vector3(0, 0, 8)) > 10.0:
		bug("high", "Respawn does not bring you to the Plaza", str(p.global_position))
	if inv != GameState.inventory:
		say("Note: dying changed my inventory.")
	face(p.global_position + Vector3(0, 0, -10))
	var from := p.global_position
	press("move_forward")
	await secs(1.0)
	release_all()
	if flat_dist(from, player().global_position) < 1.0:
		bug("high", "Cannot move after respawning")
	return "pass"


func goal_night_hunt() -> String:
	var home := GameData.district_center(guild_index, 500.0)
	await teleport(ground(home.x, home.z))
	var was: float = main.time_of_day
	main.time_of_day = 0.0
	assist("skipped to midnight")
	var end := frame + 60 * 60
	while frame < end and not expired():
		heal_up()
		var c := nearest_wild("any", 25.0)
		if c and c.state == Creature.State.CHASE:
			var dead := func(): return not is_instance_valid(c) or c.state == Creature.State.DEAD
			await fight(c, dead, 10.0)
		else:
			face(player().global_position + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * 10.0)
			press("move_forward")
			await secs(2.0)
			release_all()
	main.time_of_day = was
	return "pass"


# ------------------------------------------------------------------ tamer and rider

func goal_tame_variety() -> String:
	var pool: Array = guild()["creatures"].filter(func(id): return GameData.species.has(id))
	var got := 0
	var failed: Array = []
	var extra: Array = GameData.species.keys()
	extra.sort()
	for i in 4:
		pool.append(extra[(run_id * 9 + i * 13) % extra.size()])
	for id: String in pool:
		if expired():
			break
		var t := await tame(id)
		if t:
			got += 1
		else:
			failed.append(id)
	if not failed.is_empty():
		say("Could not tame: %s." % ", ".join(failed), "warn", {"untamed": failed})
	return "pass" if got >= 3 else "fail: tamed only %d" % got


func goal_tame_commands() -> String:
	var t: Creature = null
	for c in GameState.tames:
		if is_instance_valid(c) and not c.def.get("rideable", false):
			t = c
	if t == null:
		t = await tame(_any_species())
	if t == null:
		return "skip: no tame"
	var p := player()
	await go(t.global_position + Vector3(2, 0, 0), 2.0, 10.0)
	var nearest := player()._nearest_tame(15.0)
	if nearest:
		var s0 := nearest.state
		await tap("tame_follow")
		if nearest.state == s0:
			bug("medium", "G does not switch a tame between follow and stay")
		if nearest.state == Creature.State.STAY:
			var at := nearest.global_position
			face(player().global_position + Vector3(0, 0, 20))
			press("move_forward")
			await secs(3.0)
			release_all()
			if is_instance_valid(nearest) and nearest.global_position.distance_to(at) > 6.0:
				bug("medium", "A tame told to stay wanders off (%s)" % nearest.species_id, "moved %.1f m" % nearest.global_position.distance_to(at), "stay")
			await tap("tame_follow")
		await tap("creature_ability")
		await tap("tame_load")
		await tap("tame_unload")
	# A follower should catch up.
	if is_instance_valid(t) and t.state == Creature.State.FOLLOW:
		p = player()
		await teleport(p.global_position + Vector3(40, 0, 0))
		await secs(15.0)
		if is_instance_valid(t) and t.global_position.distance_to(player().global_position) > 30.0:
			bug("medium", "A following tame never catches up after you travel 40 m", "%s is %.0f m behind" % [t.species_id, t.global_position.distance_to(player().global_position)], "follow-lost")
	return "pass"


func goal_ride_all() -> String:
	var ids: Array = GameData.species.keys().filter(func(id): return GameData.species[id].get("rideable", false))
	ids.sort()
	var start: int = ((run_id - 1) * 12) % maxi(ids.size(), 1)
	var rode := 0
	var failed: Array = []
	for i in ids.size():
		if expired():
			break
		var id: String = ids[(start + i) % ids.size()]
		var home := GameData.district_center(guild_index, 320.0)
		if flat_dist(player().global_position, home) > 40.0:
			await teleport(ground(home.x, home.z))
		var c := await spawn_wild(id, 5)
		if c == null:
			continue
		c.take_damage(0.0, c.max_torpor + 10.0, player())
		c._become_tamed()
		assist("tamed directly")
		ensure_item(c.saddle_item(), 1)
		if not GameData.items.has(c.saddle_item()) or GameData.recipe_for(c.saddle_item()).is_empty():
			bug("medium", "No saddle item or recipe for rideable %s" % id)
		c.global_position = player().global_position + Vector3(2.5, 0.5, 0)
		await frames(20)
		if not await approach(c, 1.0 + float(c.def.get("size", 1.0))):
			failed.append(id)
			bug("low", "Cannot target your own %s to mount it" % id, "E would act on %s" % player().interact_target(), "mounttarget|" + id)
			if is_instance_valid(c):
				c.queue_free()
			continue
		await tap("interact")
		await frames(10)
		if player().riding != c:
			failed.append(id)
			bug("medium", "E does not mount a saddled %s" % id, "prompt: " + player().interact_prompt(), "mount|" + id)
			if is_instance_valid(c):
				c.queue_free()
			continue
		rode += 1
		_grace = 60
		var from := c.global_position
		face(from + Vector3(1, 0, 1) * 20.0)
		press("move_forward")
		press("sprint")
		await secs(2.0)
		if c.can_fly():
			press("jump")
			await secs(2.0)
			release("jump")
			if c.global_position.y < GameData.height(c.global_position.x, c.global_position.z) + 2.0:
				bug("medium", "Flying mount %s does not take off" % id, "", "nofly|" + id)
			press("descend")
			await secs(3.0)
			release("descend")
		else:
			await tap("jump")
			await secs(1.0)
		release_all()
		if is_instance_valid(c) and flat_dist(from, c.global_position) < 2.0:
			bug("medium", "Mounted %s does not move when you hold forward" % id, "at %s" % c.global_position, "nomove|" + id)
		await tap("attack")
		await tap("creature_ability")
		await secs(1.5)
		await tap("interact")
		await frames(20)
		if player().riding != null:
			bug("high", "Cannot dismount from %s" % id, "", "nodismount|" + id)
			player().dismount()
		await secs(1.0)
		var p := player()
		if p.global_position.y < GameData.height(p.global_position.x, p.global_position.z) - 2.0:
			bug("high", "Dismounting %s drops you under the terrain" % id, "", "dismountfall|" + id)
		GameState.tames.erase(c)
		if is_instance_valid(c):
			c.queue_free()
		await frames(5)
	if not failed.is_empty():
		say("These mounts gave me trouble: %s." % ", ".join(failed), "warn", {"mounts": failed})
	return "pass" if rode > 0 else "fail: rode nothing"


# ------------------------------------------------------------------ caster

func goal_walker_spells() -> String:
	var home := GameData.district_center(guild_index, 300.0)
	await teleport(ground(home.x, home.z))
	for action in ["ability_q", "ability_f"]:
		var c := await spawn_wild(_any_species(), 3)
		if c == null:
			continue
		GameState.mana = GameState.max_mana()
		player()._q_cd = 0.0
		player()._f_cd = 0.0
		assist("reset spell cooldowns")
		face(c.global_position + Vector3.UP, atan2(c.global_position.y - player().global_position.y - 1.0, flat_dist(c.global_position, player().global_position)))
		var mana0 := GameState.mana
		await tap(action)
		await secs(1.0)
		if GameState.mana >= mana0 - 0.5:
			bug("medium", "%s spell %s costs no mana / does not fire" % [walker_id, "Q" if action == "ability_q" else "F"], "", "spell|%s|%s" % [walker_id, action])
		GameState.mana = 0.0
		var n: int = player().no_mana_count
		await secs(1.0)
		await tap(action)
		if player().no_mana_count == n and action == "ability_q":
			await secs(10.0)
			await tap(action)
		if is_instance_valid(c):
			if is_instance_valid(c):
				c.queue_free()
	GameState.mana = GameState.max_mana()
	return "pass"


func goal_summon_everywhere() -> String:
	var done := {}
	for i in GameData.DISTRICT_COUNT:
		if expired() or done.size() >= 4:
			break
		var c := GameData.district_center((i + guild_index) % GameData.DISTRICT_COUNT, 450.0)
		var el := GameData.element_at(c.x, c.z)
		if done.has(el):
			continue
		await teleport(ground(c.x, c.z))
		var old := preload("res://scripts/magic/summoning.gd").active_spirit(get_tree())
		if old:
			old.queue_free()
			await frames(5)
		if await call_spirit():
			done[el] = true
			await secs(4.0)
	return "pass" if not done.is_empty() else "fail: summoned nothing"


func goal_guild_spells() -> String:
	var GS := preload("res://scripts/magic/guild_spells.gd")
	for g in GameData.guilds:
		GameState.reputation[g["id"]] = 100
	assist("granted reputation with every guild")
	var home := GameData.district_center(guild_index, 300.0)
	await teleport(ground(home.x, home.z))
	var known: Array = GS.known()
	if known.size() < GS.all().size():
		bug("medium", "Only %d of %d guild spells unlock at reputation 100" % [known.size(), GS.all().size()])
	var cast := 0
	for i in known.size():
		if expired():
			break
		await tap("spell_cycle")
		var id: String = player().equipped_guild_spell()
		GameState.mana = GameState.max_mana()
		GameState.health = GameState.max_health
		var c := await spawn_wild(_any_species(), 3)
		if c:
			face(c.global_position + Vector3.UP)
		var n: int = player().spells_cast
		player().spell_cd.clear()
		await tap("guild_spell")
		await secs(1.2)
		if player().spells_cast > n:
			cast += 1
		else:
			say("Guild spell %s would not cast here (it may need a target or a tame)." % GS.all()[id]["name"], "warn", {"nocast": id})
		if is_instance_valid(c):
			if is_instance_valid(c):
				c.queue_free()
	return "pass" if cast > 0 else "fail: cast none"


func goal_artifacts() -> String:
	var ids: Array = GameState.artifact_defs().keys()
	for id: String in ids:
		GameState.grant_artifact(id)
	assist("granted every relic")
	for i in ids.size() + 1:
		if expired():
			break
		await tap("artifact_cycle")
		await secs(0.3)
		if GameState.equipped_artifact != "" and not GameState.artifacts.has(GameState.equipped_artifact):
			bug("medium", "Y equips a relic you do not own")
		GameState.mana = GameState.max_mana()
		await tap("ability_q")
		await secs(0.5)
	return "pass"


# ------------------------------------------------------------------ completionist

## Play a second guild's line too.
func goal_second_guild() -> String:
	var mine := guild_index
	guild_index = (guild_index + 5) % GameData.DISTRICT_COUNT
	var r := await goal_meet_envoy()
	if r == "pass":
		r = await goal_questline()
	guild_index = mine
	return r


# ------------------------------------------------------------------ chaos

func goal_chaos() -> String:
	var actions := ["move_forward", "move_back", "move_left", "move_right", "jump", "sprint", "descend", "interact",
		"ability_q", "ability_f", "eat", "tame_follow", "tame_breed", "tame_load", "tame_unload", "build_mode", "build_next",
		"build_prev", "build_rotate", "build_tier", "craft_menu", "quest_log", "help", "settings_menu", "coop_menu", "summon",
		"creature_ability", "dodge", "artifact_cycle", "toggle_mouse", "pause", "world_map", "guild_spell", "spell_cycle",
		"slot_1", "slot_2", "slot_3", "slot_4", "slot_5", "slot_6", "attack", "lock_on", "save"]
	for k in ["wood", "thatch", "fiber", "stone", "berries"]:
		ensure_item(k, 200)
	var home := GameData.district_center(guild_index, 200.0)
	await teleport(ground(home.x, home.z))
	var history: Array = []
	var end := frame + 60 * 150
	while frame < end and not expired():
		var p := player()
		if p == null:
			break
		var a: String = actions[rng.randi() % actions.size()]
		history.append(a)
		if history.size() > 12:
			history.pop_front()
		p._yaw += rng.randf_range(-1.0, 1.0)
		p._pitch = clampf(p._pitch + rng.randf_range(-0.4, 0.4), -1.2, 0.6)
		if rng.randf() < 0.35:
			press(a)
			await frames(rng.randi_range(2, 40))
			release(a)
		else:
			await tap(a)
		# Click something in whatever menu is up, avoiding the ones that leave the game.
		var h := hud()
		var root: Control = h.pause_menu if h.paused() else (h.panel if h.panel.visible else null)
		if root and rng.randf() < 0.4:
			var bs := buttons(root).filter(func(b): return not b.disabled and not (b.text.begins_with("Quit") or b.text in ["Host", "Join"]))
			if not bs.is_empty():
				var b: Button = bs[rng.randi() % bs.size()]
				history.append("click:" + b.text)
				await press_button(b)
		h.rebinding = ""
		if frame % 4 == 0:
			heal_up()
		if h.paused() and rng.randf() < 0.3:
			h.resume()
		if get_tree().paused and not h.paused():
			bug("high", "Random play left the game paused with no menu", "last inputs: %s" % [history], "softlock")
			get_tree().paused = false
	# After all that the game must still respond.
	release_all()
	var h := hud()
	if h.paused():
		h.resume()
	if h.world_map_open():
		h.toggle_world_map()
	h.close_panel()
	if main.photo.get("active") == true:
		main.photo.exit()
	if player().builder.active:
		player().builder.set_active(false)
	if player().riding:
		player().dismount()
	player().set_mouse_captured(true)
	Settings.reset_bindings()
	await teleport(ground(home.x, home.z))
	await secs(1.0)
	var from := player().global_position
	face(from + Vector3(10, 0, 0))
	press("move_forward")
	await secs(1.5)
	release_all()
	if flat_dist(from, player().global_position) < 1.0:
		bug("high", "Player cannot move after a burst of random input", "last inputs: %s" % [history], "chaos-nomove")
	return "pass"


# ------------------------------------------------------------------ archivist

func goal_menus() -> String:
	var h := hud()
	for spec: Array in [["craft_menu", "Crafting"], ["quest_log", "Quest Log"], ["settings_menu", "Settings"], ["coop_menu", "Co-op"]]:
		await tap(spec[0])
		if not h.panel.visible:
			bug("medium", "The %s panel does not open with its key" % spec[1])
			continue
		await _check_fits(h.panel, spec[1])
		await tap(spec[0])
		if h.panel.visible:
			bug("medium", "The %s panel does not close with its own key" % spec[1])
			h.close_panel()
		if not player().mouse_captured:
			bug("medium", "Mouse stays released after closing the %s panel" % spec[1])
	await tap("quest_log")
	if await click(h.panel, "Open the Bestiary"):
		await _check_fits(h.panel, "Bestiary")
	else:
		bug("medium", "No Bestiary button in the quest log")
	h.close_panel()
	await tap("help")
	await tap("help")
	# Settings: every checkbox twice, every slider to both ends, rebinding a key.
	await tap("settings_menu")
	for cb in h.panel.find_children("*", "CheckBox", true, false):
		cb.button_pressed = not cb.button_pressed
		await frames(2)
		cb.button_pressed = not cb.button_pressed
		await frames(2)
	for s in h.panel.find_children("*", "HSlider", true, false):
		var v: float = s.value
		for x: float in [s.min_value, s.max_value, v]:
			s.value = x
			await frames(3)
	var rows := buttons(h.panel).filter(func(b): return b.text == "E")
	if not rows.is_empty():
		await press_button(rows[0])
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_F12
		ev.pressed = true
		Input.parse_input_event(ev)
		await frames(3)
		if not Settings.key_name("interact").to_upper().contains("F12"):
			bug("medium", "Rebinding a key in Settings does not take", "interact now shows " + Settings.key_name("interact"), "rebind")
		if not await click(h.panel, "Reset keys to defaults"):
			bug("medium", "No 'Reset keys' button in Settings")
		elif Settings.key_name("interact") != "E":
			bug("medium", "Reset keys does not restore E for interact", Settings.key_name("interact"), "rebind-reset")
	h.close_panel()
	# Photo mode.
	var pe := InputEventKey.new()
	pe.physical_keycode = KEY_P
	pe.pressed = true
	Input.parse_input_event(pe)
	await secs(1.0)
	if main.photo.get("active") == true:
		await tap("pause")
		if main.photo.get("active") == true:
			bug("medium", "Esc does not leave photo mode")
			main.photo.exit()
	else:
		say("Pressing P did not start photo mode for me.", "warn", {})
	# Pause menu and save slots.
	await tap("pause")
	if not h.paused():
		bug("high", "Esc does not open the pause menu")
		return "fail"
	if await click(h.pause_menu, "Save to slot"):
		if not await click(h.pause_menu, "Slot 2"):
			bug("medium", "Cannot save to slot 2 from the pause menu")
		elif not GameState.has_save("slot2"):
			bug("high", "Saving to slot 2 writes no file")
		GameState.current_slot = "slot1"
	await click(h.pause_menu, "Back")
	await click(h.pause_menu, "Settings")
	await tap("pause")
	await tap("pause")
	if h.paused() or get_tree().paused:
		bug("medium", "Esc twice from the pause menu's Settings does not return to the game")
		h.resume()
	return "pass"


func _check_fits(panel: Control, name_: String) -> void:
	await frames(3)
	var screen := get_viewport().get_visible_rect()
	if screen.size.x < 800:
		return
	var r := panel.get_global_rect()
	if r.position.x < -2 or r.position.y < -2 or r.end.x > screen.end.x + 2 or r.end.y > screen.end.y + 2:
		bug("low", "%s panel reaches off screen at %dx%d" % [name_, screen.size.x, screen.size.y], str(r), "offscreen|" + name_)


# ------------------------------------------------------------------ saving

func _snapshot() -> Dictionary:
	var tames: Array = []
	for t in GameState.tames:
		if is_instance_valid(t):
			tames.append("%s L%d" % [t.species_id, t.level])
	tames.sort()
	var builds: Array = []
	for s in GameState.structures:
		if is_instance_valid(s):
			builds.append("%s/%s %s" % [s.piece_id, s.tier_id, s.slot])
	builds.sort()
	var inv: Dictionary = {}
	for k in GameState.inventory:
		if int(GameState.inventory[k]) > 0:
			inv[k] = int(GameState.inventory[k])
	var rep: Dictionary = {}
	for k in GameState.reputation:
		rep[k] = int(GameState.reputation[k])
	var active: Dictionary = {}
	for k in GameState.active_quests:
		active[k] = int(GameState.active_quests[k]["progress"])
	var done: Array = GameState.done_quests.keys()
	done.sort()
	return {"walker": GameState.riftwalker_id, "level": GameState.level, "xp": GameState.xp, "equipped": GameState.equipped,
		"inventory": inv, "tames": tames, "structures": builds, "reputation": rep, "active quests": active, "done quests": done,
		"sigils": GameState.sigils.size(), "guardians beaten": GameState.bosses_defeated.size(),
		"relics": GameState.artifacts.size(), "worn relic": GameState.equipped_artifact,
		"memories": GameState.lore_read.size(), "notes": GameState.notes_read.size(), "guild outfit": GameState.worn_outfit,
		"day": int(main.day_count)}


func _compare(before: Dictionary, after: Dictionary, how: String) -> int:
	var n := 0
	for k in before:
		if before[k] != after[k]:
			n += 1
			bug("high", "%s does not restore your %s" % [how, k], "before: %s\nafter:  %s" % [str(before[k]).substr(0, 600), str(after[k]).substr(0, 600)], "save|%s|%s" % [how, k])
	return n


func goal_save_and_continue() -> String:
	if player().riding:
		player().dismount()
	if player().in_room:
		main.interiors.leave()
		await secs(1.0)
	var spirit := preload("res://scripts/magic/summoning.gd").active_spirit(get_tree())
	if spirit:
		spirit.queue_free()
	var home := GameData.district_center(guild_index, 270.0)
	await teleport(ground(home.x, home.z))
	await secs(3.0)
	var before := _snapshot()
	var pos := player().global_position
	await tap("save")
	await frames(10)
	if not GameState.has_save():
		bug("high", "F5 writes no save file")
		return "fail"
	GameState.add_item("wood", 77, true)
	GameState.level += 1
	await teleport(pos + Vector3(30, 0, 30))
	await tap("load")
	_grace = 300
	await secs(3.0)
	var bad := _compare(before, _snapshot(), "Loading (F9)")
	if flat_dist(player().global_position, pos) > 6.0:
		bug("high", "Loading (F9) puts you somewhere else", "saved at %s, loaded at %s" % [pos, player().global_position], "save|pos")
	# Quit to the title screen and Continue.
	before = _snapshot()
	pos = player().global_position
	await tap("pause")
	_grace = 100000
	var old := main.get_instance_id()
	if not await click(hud().pause_menu, "Quit to title"):
		bug("high", "Pause menu has no usable 'Quit to title'")
		_grace = 60
		return "fail"
	if not await wait_until(func(): return get_tree().current_scene != null and get_tree().current_scene.get_instance_id() != old and get_tree().current_scene.get("hud") != null and get_tree().current_scene.hud.title_screen != null, 40.0):
		bug("high", "Quit to title never reaches the title screen")
		return "fail"
	await secs(1.5)
	if not await click(hud().title_screen, "Continue"):
		bug("high", "No 'Continue' on the title screen after saving")
		return "fail"
	if not await wait_until(func(): return player() != null and not hud().loading_visible(), 40.0):
		bug("high", "Continue never loads the game")
		return "fail"
	_grace = 300
	await secs(5.0)
	bad += _compare(before, _snapshot(), "Quit to title + Continue")
	if flat_dist(player().global_position, pos) > 6.0:
		bug("high", "Continue puts you somewhere else", "saved at %s, loaded at %s" % [pos, player().global_position], "continue|pos")
	return "pass" if bad == 0 else "fail: %d things were not restored" % bad


# ------------------------------------------------------------------ teamwork

## Replay the goal where another bot found a bug, to confirm it independently.
func goal_help_others() -> String:
	read_board()
	var mine: Array = ["start_game", "meet_envoy", "questline", "guardian", "save_and_continue", "help_others"] + bot.get("goals", [])
	var wanted: Array = []
	var f := board_path.get_base_dir().path_join("bugs.json")
	var checked = JSON.parse_string(FileAccess.get_file_as_string(f)) if FileAccess.file_exists(f) else null
	for sig in knowledge["bugs"]:
		if checked is Dictionary and checked.get(sig, {}).get("verdict", "") == "false alarm":
			continue          # already looked into: don't spend time on it
		var g := str(knowledge["bugs"][sig].get("goal", ""))
		if not _bug_sigs.has(sig) and not g in mine and g != "" and not wanted.has(g) and has_method("goal_" + g):
			wanted.append(g)
	if wanted.is_empty():
		return "skip: nothing on the board to double-check"
	wanted.sort()
	var pick: String = wanted[(bot_index + run_id) % wanted.size()]
	say("Checking what others reported while doing '%s'." % pick)
	var was := goal_name
	goal_name = pick
	var r: String = str(await call("goal_" + pick))
	goal_name = was
	return "pass" if r in ["", "pass"] else r
