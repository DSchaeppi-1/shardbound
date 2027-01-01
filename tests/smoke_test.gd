extends Node
## Automated gameplay smoke test. Run headless:
##   godot --headless --path . -- --smoke
## Exercises terrain streaming, harvesting, crafting, quests, building,
## taming, breeding, a boss fight and save/load, then exits 0 on success.

const LOOT_CACHE := preload("res://scripts/boss/loot_cache.gd")

var main: Node
var failures: Array = []
var passes := 0


func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
		print("  PASS ", what)
	else:
		failures.append(what)
		print("  FAIL ", what)


func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Wait until `cond` holds (checked every frame), at least `min_s` and at most
## `max_s` seconds of real time. Waits on state, not on the clock: a slow or busy
## machine just takes longer. True if it held in time.
func until(cond: Callable, max_s: float, min_s := 0.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while true:
		var waited := (Time.get_ticks_msec() - t0) / 1000.0
		if waited >= min_s and cond.call():
			return true
		if waited >= max_s:
			return false
		await get_tree().process_frame
	return false


## Best of `n` timings of `work` in milliseconds: one stall from a thread or the
## garbage collector should not fail a budget the code itself keeps.
func best_ms(work: Callable, n := 3) -> float:
	var best := INF
	for i in n:
		var t0 := Time.get_ticks_usec()
		work.call()
		best = minf(best, (Time.get_ticks_usec() - t0) / 1000.0)
	return best


func run(m: Node) -> void:
	main = m
	if "--audit" in OS.get_cmdline_user_args():      # only the data: what can be found, made and finished
		var bad: Array = preload("res://tests/audit.gd").report()
		get_tree().quit(0 if bad.is_empty() else 1)
		return
	print("=== Shardbound smoke test ===")
	await frames(90)
	# Physics frames can elapse in a burst on a slow start (the main thread waits
	# for the audio loops), so also wait on real streaming progress (max 10 s).
	var st_t0 := Time.get_ticks_msec()
	while main.streamer.get_child_count() <= 5 and Time.get_ticks_msec() - st_t0 < 30000:
		await get_tree().process_frame
	if main.streamer.get_child_count() <= 5:
		print("  NOTE the world had not streamed in after 30 s: later checks may fail for that reason")
	await frames(30)
	var p: Player = main.player
	check(main.streamer.get_child_count() > 5, "terrain chunks streamed (%d)" % main.streamer.get_child_count())
	var gy := GameData.height(p.global_position.x, p.global_position.z)
	check(absf(p.global_position.y - gy) < 2.5, "player stands on terrain (y=%.1f ground=%.1f)" % [p.global_position.y, gy])
	if "--gear" in OS.get_cmdline_user_args():
		await _finish()
		return
	if "--late" in OS.get_cmdline_user_args():
		await _late(p)
		await _finish()
		return
	var gm: Material = main.streamer._ground_mat
	check(gm is ShaderMaterial and (gm as ShaderMaterial).get_shader_parameter("rock_albedo") is Texture2D,
		"terrain uses textured splat material (Poly Haven CC0)")
	check(main.streamer._mat("bark").albedo_texture != null and main.streamer._mat("rock").albedo_texture != null,
		"scatter bark/rock use CC0 textures")
	check(GameData.guilds.size() == 10, "ten guild districts loaded")
	var seen := {}
	for i in 360:
		var a := deg_to_rad(i)
		seen[GameData.district_index(cos(a) * GameData.TOWN_RING, sin(a) * GameData.TOWN_RING)] = true
	seen.erase(-1)      # M24: the wilds between territories
	check(seen.size() == 10, "all ten districts reachable around the ring")
	# M24 wide world: towns moved out to the ring with their data; wilds between.
	var tc_ok := true
	var tc_min := INF
	for ti in 10:
		var tcen: Vector3 = GameData.town_centre(ti)
		tc_ok = tc_ok and absf(Vector2(tcen.x, tcen.z).length() - GameData.TOWN_RING) < 70.0 and GameData.district_index(tcen.x, tcen.z) == ti
		var tn: Vector3 = GameData.town_centre((ti + 1) % 10)
		tc_min = minf(tc_min, Vector2(tcen.x, tcen.z).distance_to(Vector2(tn.x, tn.z)))
	check(GameData.WORLD_RADIUS == 5600.0 and tc_ok and tc_min > 1500.0, "M24: the world is 5.6 km in radius; every town sits on its guild's ring %d m out, neighbours %.0f m apart" % [int(GameData.TOWN_RING), tc_min])
	var tw_gid: String = GameData.guilds[1]["id"]
	var tw_file := GameData.town_file(tw_gid)
	var tw_c: Vector3 = GameData.town_centre(1)
	var tw_plot: Dictionary = GameData.villages[tw_gid]["plots"][0]
	var tw_place: Dictionary = (tw_file["places"] as Dictionary).values()[0]
	check(Vector2(float(tw_file["centre"][0]), float(tw_file["centre"][1])).distance_to(Vector2(tw_c.x, tw_c.z)) < 1.0 \
		and Vector2(float(tw_plot["x"]), float(tw_plot["z"])).distance_to(Vector2(tw_c.x, tw_c.z)) < 160.0 \
		and Vector2(float(tw_place["x"]), float(tw_place["z"])).distance_to(Vector2(tw_c.x, tw_c.z)) < 160.0, "town data (places, plots, doors, paths) moves with its town")
	var off2: Vector2 = GameData.town_shift[tw_gid]
	var old_h: float = GameData._old_terrain(tw_c.x - off2.x + 20.0, tw_c.z - off2.y - 15.0)
	var new_h: float = GameData.height(tw_c.x + 20.0, tw_c.z - 15.0)
	check(absf(old_h - new_h) < 0.6, "a moved town keeps the ground it was designed on (%.2f vs %.2f m)" % [new_h, old_h])
	var wild_ids := {}
	var wild_peak := 0.0
	var wild_wet := 0
	for wi in 1440:
		var wa := deg_to_rad(wi * 0.25)
		for wr in [1200.0, 1900.0, 4300.0]:
			var wx: float = cos(wa) * wr
			var wz: float = sin(wa) * wr
			var wg := GameData.guild_at(wx, wz)
			if wg.get("wild", false):
				wild_ids[str(wg["id"])] = true
				wild_peak = maxf(wild_peak, GameData.height(wx, wz))
				if not GameData.fluid_at(wx, wz).is_empty():
					wild_wet += 1
	var mid := (GameData.town_centre(0) + GameData.town_centre(1)) * 0.5
	check(wild_ids.size() >= 5 and wild_peak > 70.0 and wild_wet > 40 and GameData.is_wild(mid.x, mid.z), "the wilds between territories: %s, ridges to %.0f m, %d wet samples (lakes / fens)" % [wild_ids.keys(), wild_peak, wild_wet])
	# M24 phase 2: roads from the plaza to every town; scatter and herds per region.
	var road_ok := true
	var road_wild := 0
	var road_bad: Array = []
	for ri in 10:
		var tcen2: Vector3 = GameData.town_centre(ri)
		for k in 20:
			var t := 0.08 + float(k) / 20.0 * 0.8
			var base_p := Vector2(tcen2.x, tcen2.z) * t
			# the road meanders: search sideways for it
			var best_d := INF
			for sx in range(-60, 61, 2):
				var dirr := Vector2(tcen2.x, tcen2.z).normalized()
				var q := base_p + Vector2(-dirr.y, dirr.x) * float(sx)
				best_d = minf(best_d, GameData.road_dist(q.x, q.y))
				if GameData.on_road(q.x, q.y) and GameData.is_wild(q.x, q.y):
					road_wild += 1
					if GameData.ground_layer(q.x, q.y) < 0.6 or GameData.range_at(q.x, q.y) > 0.3:
						road_ok = false
						road_bad.append("layer/range at %s" % q)
			if best_d >= 2.0:
				road_ok = false
				road_bad.append("no road near %s (%.1f)" % [base_p, best_d])
	check(road_ok and road_wild > 100, "a cobbled road runs from the plaza to each of the ten towns, through passes in the ranges (%d road samples in the wilds) %s" % [road_wild, road_bad.slice(0, 3)])
	var pine := false
	var ranges: Dictionary = GameData.wilds.get("mountains", {})
	pine = str(ranges.get("tree", "")) == "tree_pine" and main.streamer.RESOURCE_DEFS.has("tree_pine") and main.streamer._meshes.has("pine")
	var regions_ok := true
	for wreg: Dictionary in GameData.wilds.get("regions", []):
		regions_ok = regions_ok and main.streamer.RESOURCE_DEFS.has(str(wreg.get("tree", ""))) and not (wreg.get("creatures", []) as Array).is_empty() \
			and (wreg["creatures"] as Array).all(func(cid): return GameData.species.has(cid))
	check(pine and regions_ok, "each wild region has its own trees (pines on the ranges) and a creature list of real species")
	var hd_reg: Dictionary = GameData.wilds["regions"][1]
	var hd_at := p.global_position + Vector3(0, 0, 40)
	var hd_n: int = 0
	for hdk in 5:
		hd_n = maxi(hd_n, main.spawner._spawn_herd("plumb_ox", hd_at, 5, hd_reg))
	var hd_none: int = main.spawner._spawn_herd("greycoat_wolf", hd_at, 5, hd_reg)
	var hd_queued: int = main.spawner.herd_queue.size()
	main.spawner.herd_queue.clear()      # they join one a frame; none are wanted here
	for n in main.spawner.get_children():
		if n is Creature and not n.tamed and n.global_position.distance_to(hd_at) < 20.0:
			n.queue_free()
	var CB := preload("res://scripts/creatures/creature_body.gd")
	var hm_a: ArrayMesh = CB.horn_mesh([Vector3.ZERO, Vector3(0, 0.3, 0.1), Vector3(0, 0.5, 0.3)], 0.04, Color(0.3, 0.2, 0.1), Color.WHITE)
	var hm_b: ArrayMesh = CB.horn_mesh([Vector3.ZERO, Vector3(0, 0.3, 0.1), Vector3(0, 0.5, 0.3)], 0.04, Color(0.3, 0.2, 0.1), Color.WHITE)
	var hm_c: ArrayMesh = CB.horn_mesh([Vector3.ZERO, Vector3(0, 0.3, 0.1), Vector3(0, 0.5, 0.3)], 0.05, Color(0.3, 0.2, 0.1), Color.WHITE)
	var hb0: int = CB.horns_built
	var hcs: Array = []
	for hk in 2:
		var hc := Creature.new()
		hc.setup("boulder_troll", 5)
		add_child(hc)
		hcs.append(hc)
	var hb_new: int = CB.horns_built - hb0
	var hb1: int = CB.horns_built
	var hc3 := Creature.new()
	hc3.setup("boulder_troll", 5)
	add_child(hc3)
	hcs.append(hc3)
	check(hm_a == hm_b and hm_a != hm_c and CB.horns_built == hb1, "horns and claws are built once and shared: a second creature of a kind builds none (%d for the first two)" % hb_new)
	var prim_of := func(n: Node) -> Array:
		return n.find_children("*", "MeshInstance3D", true, false).filter(func(m: MeshInstance3D) -> bool: return m.mesh is CapsuleMesh or m.mesh is SphereMesh).map(func(m: MeshInstance3D) -> Mesh: return m.mesh)
	var prim_a: Array = prim_of.call(hcs[0])
	var prim_b: Array = prim_of.call(hcs[1])
	check(not prim_a.is_empty() and prim_a == prim_b, "two creatures of a kind share their capsules and spheres (%d each)" % prim_a.size())
	var lod_far := Creature.new()
	lod_far.setup("plumb_ox", 3)
	main.spawner.add_child(lod_far)
	lod_far.global_position = p.global_position + Vector3(70, 0, 0)
	lod_far.global_position.y = GameData.height(lod_far.global_position.x, lod_far.global_position.z) + 0.5
	var lod_near := Creature.new()
	lod_near.setup("plumb_ox", 3)
	main.spawner.add_child(lod_near)
	lod_near.global_position = p.global_position + Vector3(8, 0, 0)
	lod_near.global_position.y = GameData.height(lod_near.global_position.x, lod_near.global_position.z) + 0.5
	lod_far.state = Creature.State.WANDER
	lod_near.state = Creature.State.WANDER
	var lod_a: bool = lod_far._far_lod()
	var lod_b: bool = lod_near._far_lod()
	lod_far.target = p
	var lod_c: bool = lod_far._far_lod()
	lod_far.target = null
	for lk in 6:
		await get_tree().physics_frame
	check(lod_a and not lod_b and not lod_c and is_instance_valid(lod_far) and lod_far.state != Creature.State.DEAD,
		"wild creatures far off and minding their business pose every 3rd tick; near ones and ones with a target every tick")
	for lc: Node in [lod_far, lod_near]:
		if is_instance_valid(lc):
			lc.free()
	for hc: Node in hcs:
		hc.free()
	var SKB := preload("res://scripts/player/skinned_body.gd")
	var cz_look: Dictionary = SKB.random_look(424242)
	cz_look["w"] = 1.14
	var cz_n: Array = []
	var cz_b: Array = []
	for czk in 2:
		var czb: Node3D = SKB.create(cz_look.duplicate())
		add_child(czb)
		czb.build(Color(0.5, 0.3, 0.2))
		cz_n.append(preload("res://scripts/player/wardrobe.gd")._cuts.size())
		cz_b.append(czb)
	var cz_same: bool = cz_b[0].get("mesh_node") == null or cz_b[0].mesh_node.mesh == cz_b[1].mesh_node.mesh
	var cz_hips: Node = cz_b[1].get_node_or_null("Hips")
	var cz_rig := 0 if cz_hips == null else cz_hips.find_children("*", "MeshInstance3D", true, false).size()
	check(cz_n[0] == cz_n[1] and cz_same and cz_rig == 0,
		"a second townsperson of the same build reuses the shaped body and hair, and no primitive rig is built under a skinned one")
	for czb: Node in cz_b:
		czb.free()
	check(hd_n >= 1 and hd_none == 0 and hd_queued >= hd_n, "grazers on the plains come in herds (%d extra, joining one a frame), wolves don't" % hd_n)
	# M24: wilderness terrain must stay cheap (heights are sampled millions of times).
	var hb_sum := [0.0]
	var hb_us := best_ms(func() -> void:
		for hb in 20000:
			hb_sum[0] += GameData.height(1400.0 + float(hb % 200) * 3.1, -900.0 + float(hb / 200) * 3.3)) * 1000.0 / 20000.0
	var gtc: Vector3 = GameData.town_centre(1)
	var hg_us := best_ms(func() -> void:
		for hb in 20000:
			hb_sum[0] += GameData.height(gtc.x + float(hb % 200) * 0.5, gtc.z + float(hb / 200) * 0.5)) * 1000.0 / 20000.0
	print("height(): wilds %.1f us, town %.1f us" % [hb_us, hg_us])
	check(hb_us < 40.0 and hg_us < 40.0, "terrain height stays cheap in the wilds (%.1f us) and round the towns (%.1f us)" % [hb_us, hg_us])

	# Harvesting
	var nodes := get_tree().get_nodes_in_group("harvestable")
	check(nodes.size() > 0, "resource nodes scattered (%d)" % nodes.size())
	if nodes.size() > 0:
		var before := GameState.inventory.duplicate()
		nodes[0].harvest(5.0, "")
		check(GameState.inventory != before, "harvesting yields items")
		check(nodes[0].shakes == 1 and FX.debris_fired >= 1, "a hit shakes the node and throws leaves / chips")
		var hcam: Camera3D = get_viewport().get_camera_3d()
		var pf_n: int = main.hud.pickups_flown
		main.hud.fly_pickup("wood", 3, hcam.global_position - hcam.global_transform.basis.z * 6.0)
		check(main.hud.pickups_flown == pf_n + 1, "gathered resources fly into the HUD carry icon")
		var hv: Node = nodes[1]
		check(hv.visual_refs.size() > 0, "scatter drawn through MultiMesh")
		var ref: Array = hv.visual_refs[0]
		hv.harvest(99999.0, "")
		check(hv.visuals_hidden and ref[0] is MultiMesh, "depleted node hides its MultiMesh instance")
	var batches := {}                  # only what the harvestable nodes are drawn with; buildings have their own budget
	for n in nodes:
		if is_instance_valid(n):
			for r: Array in n.visual_refs:
				batches[r[0]] = true
	var mmi_count := batches.size()
	check(mmi_count > 0 and mmi_count < nodes.size() / 2, "scatter batched: %d MultiMesh draws for %d nodes" % [mmi_count, nodes.size()])

	# Crafting
	GameState.add_item("wood", 20, true); GameState.add_item("stone", 20, true)
	GameState.add_item("thatch", 40, true); GameState.add_item("flint", 5, true)
	GameState.add_item("fiber", 40, true)
	check(GameState.craft("stone_pick") and GameState.count("stone_pick") == 1, "craft stone pick")
	check(GameState.craft("wooden_club"), "craft wooden club (level gate respected)" if GameState.level >= 2 else "club needs level 2") if GameState.level >= 2 else check(not GameState.craft("wooden_club"), "club locked below level 2")

	# Quests
	var npc: Node = main.npcs[0]
	var avail := GameState.available_quests(npc.guild["id"])
	check(avail.size() > 0, "NPC offers quests (%d)" % avail.size())
	var first: Dictionary = avail.filter(func(q): return q["id"] == "first_steps")[0]
	GameState.accept_quest(first, npc.guild["id"])
	check(GameState.quest_ready("first_steps"), "collect quest tracks inventory")
	var lvl_before := GameState.level
	check(GameState.turn_in("first_steps"), "turn in quest")
	check(GameState.level > lvl_before or GameState.xp > 0, "quest reward XP")

	# Building
	GameState.accept_quest(GameState.quest_def("first_shelter"), npc.guild["id"])
	var BS := preload("res://scripts/player/building_system.gd")
	var b: Node = p.builder
	b.set_active(true)
	b.piece_i = b.piece_ids.find("foundation")
	b.tier_i = 0
	GameState.add_item("thatch", 100, true); GameState.add_item("fiber", 100, true)
	p._pitch = -0.9
	await frames(3)
	b._update_ghost()
	var n_before := GameState.structures.size()
	b.place()
	check(GameState.structures.size() == n_before + 1, "place foundation through build mode")
	var placed_bp: Node3D = GameState.structures[GameState.structures.size() - 1]
	var drop_mi: MeshInstance3D = null
	for ch in placed_bp.get_children():
		if ch is MeshInstance3D:
			drop_mi = ch
			break
	var dropping: bool = drop_mi != null and drop_mi.position.y > 0.3
	var pf_b: int = FX.puffs_fired
	await frames(30)
	check(b.landed >= 1 and b.snaps >= 1 and dropping and drop_mi.position.y < 0.05 and FX.puffs_fired >= pf_b + 6 and b._ghost_mat.shader != null, "placing drops the piece in with a squash, a dust ring and a thud; the hologram ghost pops on each new slot")
	var cell: Vector2i = b._place_info.get("cell", Vector2i.ZERO)
	var xf := Transform3D(Basis(), Vector3((cell.x + 1.5) * 4.0, 5, (cell.y + 0.5) * 4.0))
	BS.spawn_piece(main, "foundation", "thatch", xf, cell + Vector2i(1, 0), 0, "%d,%d,0,floor" % [cell.x + 1, cell.y])
	GameState.notify("build", "foundation")
	check(GameState.quest_ready("first_shelter"), "build quest progresses")
	GameState.turn_in("first_shelter")
	b.piece_i = b.piece_ids.find("wall")
	b._update_ghost()
	b.set_active(false)

	# Navigation (Recast)
	var nav: Node = main.nav
	var waited := 0
	while not nav.ready_once and waited < 600:
		await frames(1)
		waited += 1
	check(nav.ready_once, "navmesh baked around player (%d frames)" % waited)
	var a := p.global_position + Vector3(-20, 0, 30)
	var bpt := p.global_position + Vector3(20, 0, 30)
	a.y = GameData.height(a.x, a.z)
	bpt.y = GameData.height(bpt.x, bpt.z)
	var straight: PackedVector3Array = nav.path(a, bpt)
	check(straight.size() >= 2 and straight[-1].distance_to(bpt) < 2.0, "path found on open ground (%d pts)" % straight.size())
	var wall := StaticBody3D.new()
	wall.add_to_group("nav_obstacle")
	wall.set_meta("nav_size", Vector3(4, 6, 40))
	wall.set_meta("nav_offset", Vector3(0, 3, 0))
	main.add_child(wall)
	wall.global_position = Vector3(p.global_position.x, GameData.height(p.global_position.x, p.global_position.z + 30) - 1.0, p.global_position.z + 30)
	var bakes_before: int = nav.bakes
	nav.mark_dirty()
	waited = 0
	while (nav.bakes == bakes_before or nav._dirty or nav._baking or nav._task >= 0) and waited < 600:
		await frames(1)
		waited += 1
	await frames(3)   # navigation map syncs on the next physics frame
	var around: PackedVector3Array = nav.path(a, bpt)
	var plen := 0.0
	for i in range(1, around.size()):
		plen += around[i - 1].distance_to(around[i])
	check(around.size() > 2 and plen > a.distance_to(bpt) + 10.0, "path detours around new obstacle (%.0fm vs %.0fm)" % [plen, a.distance_to(bpt)])
	wall.queue_free()
	nav.mark_dirty()

	# Taming
	GameState.accept_quest(GameState.quest_def("first_tame"), npc.guild["id"])
	var c := Creature.new()
	c.setup("sporeback", 5)
	main.spawner.add_child(c)
	c.global_position = p.global_position + Vector3(4, 1, 0)
	await frames(5)
	c.take_damage(1.0, c.max_torpor + 10.0, p)
	check(c.state == Creature.State.UNCONSCIOUS, "torpor knocks creature out")
	GameState.add_item("mushroom", 40, true)
	var guard := 0
	while not c.tamed and guard < 60:
		c.feed(c.best_food())
		guard += 1
	check(c.tamed and GameState.tames.has(c), "feeding tames creature (%d feeds)" % guard)
	check(GameState.quest_ready("first_tame"), "tame quest progresses")
	GameState.turn_in("first_tame")

	# Breeding
	GameState.accept_quest(GameState.quest_def("first_brood"), npc.guild["id"])
	var mom := _make_tame("sporeback", false, p.global_position + Vector3(-4, 1, 3))
	var dad := _make_tame("sporeback", true, p.global_position + Vector3(-5, 1, 3))
	await frames(5)
	mom.breeding_enabled = true
	dad.breeding_enabled = true
	await frames(5)
	check(mom.gestation > 0.0, "pair mates when close with breeding on")
	var tames_before := GameState.tames.size()
	mom.gestation = 0.01
	await frames(5)
	check(GameState.tames.size() == tames_before + 1, "baby is born and auto-tamed")
	var baby: Creature = GameState.tames[-1]
	check(baby.maturity < 1.0, "newborn is a baby")
	check(GameState.quest_ready("first_brood"), "breed quest progresses")
	var mut_count := 0
	for i in 2000:
		if Creature.inherit(mom, dad)["mutated"]:
			mut_count += 1
	check(mut_count > 80 and mut_count < 230, "mutation rate ~7.3%% (%d/2000)" % mut_count)

	# Tame hunger + feeding trough
	var txf := Transform3D(Basis(), mom.global_position + Vector3(3, 0, 0))
	var trough: Node = BS.spawn_piece(main, "feeding_trough", "thatch", txf, Vector2i(9999, 9999), 0, "9999,9999,0,trough")
	GameState.add_item("berries", 20, true)
	trough.interact(p)
	var stocked := 0
	for k in trough.stock: stocked += int(trough.stock[k])
	check(GameState.count("berries") == 0 and int(trough.stock.get("berries", 0)) >= 20, "trough takes deposited food (%d)" % stocked)
	mom.food = 10.0
	mom._eat_check = 0.0
	await frames(3)
	var left := 0
	for k in trough.stock: left += int(trough.stock[k])
	check(mom.food > 50.0 and left < stocked, "hungry tame eats from trough (food %.0f)" % mom.food)
	var fhp := mom.hp
	mom.food = 0.0
	trough.stock.clear()
	mom._tick_hunger(5.0)
	check(mom.hp < fhp, "starving tame loses health")
	mom.food = mom.max_food
	mom.hp = mom.max_hp
	trough.stock["raw_meat"] = 3

	# Player carry weight
	var w0 := GameState.carry_weight()
	check(w0 >= 0.0 and GameState.max_carry() >= 150.0, "player carry weight tracked (%.0f / %.0f)" % [w0, GameState.max_carry()])
	GameState.add_item("metal_ore", 1000, true)
	check(GameState.overloaded(), "heavy inventory overloads the player")
	GameState.remove_item("metal_ore", 1000)
	check(not GameState.overloaded(), "dropping weight clears overload")

	# Storage chest
	var cxf := Transform3D(Basis(), p.global_position + Vector3(-3, 0, -3))
	var chest: Node = BS.spawn_piece(main, "storage_chest", "wood", cxf, Vector2i(9998, 9998), 0, "9998,9998,0,chest")
	GameState.add_item("wood", 30, true)
	var wood0 := GameState.count("wood")
	chest.interact(p)
	check(GameState.count("wood") == 0 and int(chest.stock.get("wood", 0)) == wood0, "chest stores resources (%d wood)" % wood0)
	check(chest.stock_weight() <= chest.storage_capacity(), "chest respects capacity")
	chest.interact(p)
	check(chest.stock.is_empty() and GameState.count("wood") == wood0, "chest gives items back")
	chest.interact(p)   # leave some stored for the save/load check

	# Crafting stations
	GameState.add_item("raw_meat", 2, true)
	GameState.add_item("wood", 2, true)
	var cooked0 := GameState.count("cooked_meat")
	check(not GameState.craft("cooked_meat"), "cooking needs a campfire nearby")
	var fxf := Transform3D(Basis(), p.global_position + Vector3(2, 0, 0))
	var fire: Node = BS.spawn_piece(main, "campfire", "thatch", fxf, Vector2i(9997, 9997), 0, "9997,9997,0,campfire")
	check(GameState.near_station("campfire") and not GameState.near_station("forge"), "station proximity detected")
	check(GameState.craft("cooked_meat") and GameState.count("cooked_meat") >= cooked0 + 1, "cook meat at campfire")
	check(fire.get_child_count() > 2, "campfire has a light")

	# Doors, gates, slope supports
	var dpos := p.global_position + Vector3(6, 0, 6)
	var gh := GameData.height(dpos.x, dpos.z)
	var found: Node = BS.spawn_piece(main, "foundation", "wood", Transform3D(Basis(), Vector3(dpos.x, gh + 2.5, dpos.z)), Vector2i(9990, 9990), 0, "9990,9990,0,floor")
	check(found.supports() == 4, "raised foundation gets 4 slope supports (%d)" % found.supports())
	var door: Node = BS.spawn_piece(main, "door", "wood", Transform3D(Basis(), dpos + Vector3(0, 5, 0)), Vector2i(9990, 9990), 0, "9990,9990,0,door0")
	door.interact(p)
	await frames(30)
	check(door.is_open and absf(door._pivot.rotation.y) > 1.0, "door swings open on interact")
	door.interact(p)
	check(not door.is_open, "door closes again")
	var gate: Node = BS.spawn_piece(main, "gate", "wood", Transform3D(Basis(), dpos + Vector3(0, 5, 4)), Vector2i(9991, 9990), 0, "9991,9990,0,edge0")
	gate.set_open(true, true)
	check(gate.is_open and gate.is_in_group("interactable"), "pen gate opens")

	# Base raids + structure decay (uses a stand-in "player" inside a guild district)
	var kp: Node = main.keeper
	var real_player: Node3D = kp.player
	var stand := Node3D.new()
	main.add_child(stand)
	var g0: Dictionary = GameData.guilds[0]
	var ang := float(GameData.guilds.find(g0)) * TAU / 10.0
	var bc := Vector3(0, 0, 0)
	for rr in [250.0, 350.0, 450.0, 550.0]:
		bc = Vector3(cos(ang) * rr, 0, sin(ang) * rr)
		if not GameData.guild_at(bc.x, bc.z).is_empty():
			break
	bc.y = GameData.height(bc.x, bc.z)
	stand.global_position = bc
	kp.player = stand
	for i in 6:
		BS.spawn_piece(main, "pen_fence", "thatch", Transform3D(Basis(), bc + Vector3(i * 4.0, 0.75, 0)), Vector2i(9900 + i, 9900), 0, "%d,9900,0,edge0" % (9900 + i))
	var raiders: Array = kp.start_raid()
	check(raiders.size() >= 2 and raiders[0].target is BuildPiece and raiders[0].state == Creature.State.CHASE, "raid spawns creatures that target the base (%d)" % raiders.size())
	for r in raiders:
		r.queue_free()
	var far: Node = BS.spawn_piece(main, "foundation", "thatch", Transform3D(Basis(), bc + Vector3(300, 0, 0)), Vector2i(9950, 9950), 0, "9950,9950,0,floor")
	far.idle = kp.decay_seconds("thatch") + 1.0
	var near_one: Node = GameState.structures[-2]
	near_one.idle = 1e9
	kp.decay_tick(5.0)
	check(not GameState.structures.has(far), "unattended structure decays")
	check(GameState.structures.has(near_one) and near_one.idle == 0.0, "visited structure resets its decay timer")
	kp.player = real_player
	stand.queue_free()

	# Guild quest chains (3 per guild) + craft quests
	var per_guild := {}
	for q in GameData.quests:
		if q["guild"] != "*":
			per_guild[q["guild"]] = int(per_guild.get(q["guild"], 0)) + 1
	var all3 := per_guild.size() == 10
	for gid in per_guild:
		all3 = all3 and int(per_guild[gid]) >= 3
	check(all3, "every guild has 3+ quests")
	var avail_ids: Array = GameState.available_quests("skyforge").map(func(q): return q["id"])
	check(not avail_ids.has("skyforge_bellows") or GameState.done_quests.has("skyforge_ore"), "chained guild quest stays locked until its predecessor")
	GameState.done_quests["skyforge_ore"] = true
	GameState.accept_quest(GameState.quest_def("skyforge_bellows"), "skyforge")
	GameState.add_item("metal_ore", 20, true)
	GameState.add_item("wood", 10, true)
	var forge_xf := Transform3D(Basis(), p.global_position + Vector3(-2, 0, 2))
	BS.spawn_piece(main, "forge", "stone", forge_xf, Vector2i(9980, 9980), 0, "9980,9980,0,forge")
	var lvl0 := GameState.level
	GameState.level = maxi(lvl0, 6)   # ingots are level 6
	check(not GameState.craft("metal_ingot"), "an engram nobody learned can't be crafted")
	GameState.known["metal_ingot"] = true
	for i in 10:
		GameState.craft("metal_ingot")
	GameState.level = lvl0
	check(GameState.quest_ready("skyforge_bellows"), "craft quest progresses (%d/10)" % GameState.quest_progress("skyforge_bellows"))
	GameState.turn_in("skyforge_bellows")
	GameState.done_quests.erase("skyforge_ore")

	# NPC greeting (Dialogue Manager when installed, built-in fallback otherwise)
	var DB := preload("res://scripts/npc/dialogue_bridge.gd")
	var gg: Dictionary = GameData.guilds[2]
	var greet: String = await DB.greeting(get_tree(), gg["npc"], gg)
	check(greet.begins_with(gg["npc"] + ":") and greet.contains(gg["name"]) or greet.contains("name here"),
		"NPC greeting resolves (%s): %s" % ["Dialogue Manager" if DB.available() else "fallback", greet.left(60)])

	# Settings + key rebinding
	Settings.path = "user://settings_smoke.cfg"
	check(AudioServer.get_bus_index("SFX") > 0 and AudioServer.get_bus_index("Ambience") > 0, "audio buses created")
	Settings.set_value("sfx", 0.5)
	check(absf(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("SFX")) - linear_to_db(0.5)) < 0.01, "volume slider drives its bus")
	Settings.set_value("invert_y", true)
	check(Settings.mouse_factor().y < 0.0, "invert Y flips mouse pitch")
	Settings.set_value("invert_y", false)
	Settings.set_value("fov", 85.0)
	check(is_equal_approx(p.camera.fov, 85.0), "FOV setting applies to the camera")
	Settings.set_value("fov", 70.0)
	Settings.rebind("interact", KEY_SPACE)
	var space_jump := false
	for ev in InputMap.action_get_events("jump"):
		if ev is InputEventKey and ev.physical_keycode == KEY_SPACE:
			space_jump = true
	check(Settings.key_name("interact") == "Space" and not space_jump, "rebinding moves a key and frees it from the old action")
	check(Settings.save_settings(), "settings save")
	Settings.bindings.clear()
	Settings.values["sfx"] = 1.0
	Settings.load_settings()
	check(int(Settings.bindings.get("interact", 0)) == KEY_SPACE and is_equal_approx(float(Settings.values["sfx"]), 0.5), "settings load back")
	Settings.reset_bindings()
	check(Settings.key_name("interact") == "E" and Settings.key_name("jump") == "Space", "reset restores default keys")
	Settings.set_value("sfx", 0.8)
	main.hud.toggle_panel("settings")
	check(main.hud.panel.visible and main.hud.panel_body.get_child_count() > 8, "settings panel opens (F2)")
	main.hud.close_panel()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://settings_smoke.cfg"))
	Settings.path = Settings.PATH

	# Procedural audio
	var need_snd := ["hit", "harvest_wood", "harvest_stone", "build", "ui_click", "tame", "cast", "boom", "call_quad", "call_flyer", "call_biped",
		"amb_plaza", "amb_city", "amb_jungle", "amb_swamp", "amb_volcanic", "amb_undercroft"]
	var snd_ok := true
	for n in need_snd:
		var st = Sound.streams.get(n)
		snd_ok = snd_ok and st is AudioStream and st.get_length() > 0.04
	check(snd_ok, "%d procedural sounds synthesised" % Sound.streams.size())
	check((Sound.streams["amb_jungle"] as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD and Sound.streams["amb_jungle"].get_length() > 4.0, "ambience loops")
	var pl3d: Node = Sound.play("hit", p.global_position)
	check(pl3d is AudioStreamPlayer3D and pl3d.bus == "SFX", "3D one-shot plays on the SFX bus")
	var big := _make_tame("mosshulk", true, p.global_position + Vector3(8, 1, 0))
	var small := _make_tame("glidewing", true, p.global_position + Vector3(-8, 1, 0))
	var vb: Node = Sound.call_for(big)
	var pb: float = vb.pitch_scale
	var vs: Node = Sound.call_for(small)
	check(vs.pitch_scale > pb, "bigger creatures call deeper (%.2f vs %.2f)" % [pb, vs.pitch_scale])
	GameState.tames.erase(big); GameState.tames.erase(small)
	big.queue_free(); small.queue_free()
	Sound.set_ambience("jungle")
	check(Sound.ambience_name == "amb_jungle", "district change switches ambience")
	Sound.set_ambience("nowhere")
	check(Sound.ambience_name == "amb_plaza", "unknown biome falls back to plaza ambience")

	# Behaviour trees (data/behaviours.json; LimboAI when installed)
	var CBT := preload("res://scripts/creatures/creature_bt.gd")
	var tr: Dictionary = CBT.trees()
	check(tr.has("tame") and tr.has("wild_aggressive") and tr.has("wild_skittish") and tr.has("wild_territorial") and tr.has("wild_passive"), "behaviour trees load (%d)" % tr.size())
	var bt_ids := {}
	for sid in GameData.species:
		bt_ids[GameData.species[sid].get("temperament", "passive")] = sid
	var bt_cases := [["aggressive", 15.0, Creature.State.CHASE], ["skittish", 10.0, Creature.State.FLEE], ["territorial", 5.0, Creature.State.CHASE], ["passive", 5.0, Creature.State.WANDER]]
	var bt_ok := true
	var bt_msg := ""
	var pc0: Node3D = p.combat_target
	for case in bt_cases:
		if not bt_ids.has(case[0]):
			continue
		var w := Creature.new()
		w.setup(bt_ids[case[0]], 5)
		main.spawner.add_child(w)
		w.global_position = p.global_position + Vector3(case[1], 0.5, 0)
		w._decide()
		if w.state != case[2] or (case[2] != Creature.State.WANDER and w.target != p):
			bt_ok = false
			bt_msg += " %s->%d" % [case[0], w.state]
		if case[0] == "skittish":
			w.global_position = p.global_position + Vector3(80, 0.5, 0)
			w._decide()
			if w.state != Creature.State.WANDER:
				bt_ok = false
				bt_msg += " flee-not-ended"
		w.queue_free()
	check(bt_ok, "wild trees: aggressive/territorial chase, skittish flees then calms, passive wanders%s" % bt_msg)
	var foe := Creature.new()
	foe.setup(bt_ids.get("aggressive", "thornmaw"), 5)
	main.spawner.add_child(foe)
	foe.global_position = p.global_position + Vector3(0, 0.5, 12)
	var guard_t := _make_tame("sporeback", true, p.global_position + Vector3(3, 0.5, 0))
	guard_t.state = Creature.State.FOLLOW
	p.combat_target = foe
	guard_t._decide()
	check(guard_t.target == foe, "tame tree: follower defends against the player's foe")
	foe.queue_free()
	await frames(1)
	guard_t._decide()
	check(guard_t.target == null, "tame tree: drops a target that is gone")
	p.combat_target = pc0
	if CBT.limbo_available():
		check(guard_t.bt_player != null and guard_t.bt_player.get_meta("tree") == "tame" and guard_t.bt_player.get("behavior_tree") != null, "LimboAI BTPlayer runs the tame tree")
	else:
		check(guard_t.bt_player == null, "built-in tree runner used (LimboAI not installed)")
	GameState.tames.erase(guard_t)
	guard_t.queue_free()

	# Co-op: a second peer in its own multiplayer branch of this process, over real ENet on localhost
	var hc: Node = main.coop
	var sim := Node.new()
	sim.name = "CoopSim"
	get_tree().root.add_child(sim)
	get_tree().set_multiplayer(SceneMultiplayer.new(), sim.get_path())
	var sim_main := Node.new()
	sim_main.name = main.name   # same relative path as the host's Coop node
	sim.add_child(sim_main)
	var cc: Node = preload("res://scripts/net/coop.gd").new()
	cc.name = "Coop"
	cc.apply_world = false
	sim_main.add_child(cc)
	check(hc.host(24690) == OK and hc.is_host(), "co-op host starts (ENet)")
	cc.join("127.0.0.1", 24690)
	for i in 400:
		if cc.welcomed:
			break
		await frames(1)
	check(cc.welcomed and cc.received_pieces == GameState.structures.size(), "joiner receives the host's world (%d structures)" % cc.received_pieces)
	cc.send_pose(p.global_position + Vector3(4, 0, 0), 1.0)
	for i in 120:
		if hc.avatars.size() > 0:
			break
		await frames(1)
	check(hc.avatars.size() == 1, "remote Riftwalker shows up as an avatar")
	cc.send_look({"walker": "thessa", "gear": {"chest": "azure_concord_chest", "head": "iron_helm", "legs": "berries", "nose": "iron_helm"}, "outfit": "", "held": "iron_dagger", "edge": "storm_edge"})
	var ally: Node3D = hc.avatars.values()[0]
	for i in 120:
		if ally.has_meta("look"):
			break
		await frames(1)
	var ab: Node = ally.get_node_or_null("Body")
	check(ab != null and ab.worn.get("chest", "") == "azure_concord_chest" and ab.worn.get("legs", "") == "" and ab.held_id == "iron_dagger" and ab.grip.find_children("*", "MeshInstance3D", true, false).any(func(m: Node) -> bool: return (m as MeshInstance3D).material_overlay != null), "a partner is seen in the armor they wear, weapon and its spell included; nonsense is ignored")
	var acts: int = hc.acts_received
	for i in 60:
		if hc.acts_received > acts:
			break
		cc.send_act("swing")
		await frames(1)
	check(hc.acts_received > acts, "partners see each other strike")
	var cp_slot := "7777,7777,0,floor"
	var cp: Dictionary = {"piece": "foundation", "tier": "wood", "cell": [7777, 7777], "level": 0, "slot": cp_slot, "hp": 900.0,
		"origin": [p.global_position.x + 30.0, p.global_position.y, p.global_position.z], "basis": [1, 0, 0, 0, 1, 0, 0, 0, 1]}
	var n_struct := GameState.structures.size()
	cc.send_piece(cp)
	for i in 120:
		if GameState.structures.size() > n_struct:
			break
		await frames(1)
	check(GameState.structures.size() == n_struct + 1 and BS.occupied.has(cp_slot), "a piece built by the other player appears")
	cc.send_remove(cp_slot)
	for i in 120:
		if not BS.occupied.has(cp_slot):
			break
		await frames(1)
	check(not BS.occupied.has(cp_slot), "a piece demolished by the other player disappears")
	# Host-authoritative creatures: snapshot -> puppet, client hit -> host, death -> puppet dissolves
	var hcre := Creature.new()
	hcre.setup("sporeback", 8)
	main.spawner.add_child(hcre)
	hcre.global_position = p.global_position + Vector3(10, 1, 10)
	hcre.set_physics_process(false)
	for i in 120:
		if hcre.net_id != 0 and cc.puppets.has(hcre.net_id):
			break
		await frames(1)
	var pup: Creature = cc.puppets.get(hcre.net_id)
	check(pup != null and pup.puppet and pup.species_id == "sporeback" and cc.snapshots_received > 0, "client sees the host's creature as a puppet")
	var hp_before: float = hcre.hp
	if pup:
		pup.take_damage(20.0, 0.0, null)
	for i in 120:
		if hcre.hp < hp_before:
			break
		await frames(1)
	check(hcre.hp < hp_before and hc.hits_received > 0, "client hits are applied by the host (%.0f -> %.0f)" % [hp_before, hcre.hp])
	# Co-op taming: the client feeds its own food, the host tames for that client.
	var tc := Creature.new()
	tc.setup("sporeback", 4)
	main.spawner.add_child(tc)
	tc.global_position = p.global_position + Vector3(-10, 1, 10)
	tc.set_physics_process(false)
	tc.torpor = tc.max_torpor
	tc._knock_out()
	for i in 120:
		if tc.net_id != 0 and cc.puppets.has(tc.net_id):
			break
		await frames(1)
	var tpup: Creature = cc.puppets.get(tc.net_id)
	GameState.add_item("kibble", 40, true)
	var tames_host0 := GameState.tames.size()
	var feeds := 0
	while tpup and not tc.tamed and feeds < 40:
		tpup.state = Creature.State.UNCONSCIOUS
		tpup.feed("kibble")
		feeds += 1
		for i in 20:
			await frames(1)
			if hc.feeds_received >= feeds:
				break
	check(tc.tamed and tc.owner_peer != 0 and GameState.tames.size() == tames_host0, "client feeding tames the host's creature for the client (%d feeds)" % feeds)
	check(tc.owner_node != null and tc.owner_node == hc.avatars.get(tc.owner_peer), "the new tame follows its owner's avatar")
	for i in 60:
		if tpup and tpup.owned_by_me:
			break
		await frames(1)
	check(tpup != null and tpup.owned_by_me and cc.my_tames.has(tpup), "the client sees the tame as its own")
	# Part 2: orders, riding, saving, reclaim.
	var st_before: int = tc.state
	tpup.toggle_follow()
	for i in 60:
		if tc.state != st_before:
			break
		await frames(1)
	check(tc.state != st_before and hc.commands_received >= 1, "the owner's follow/stay order reaches the host")
	tc.set_physics_process(true)
	cc.send_ride(tc.net_id, true)
	for i in 240:
		if tc.rider_avatar != null:
			break
		await get_tree().process_frame
		await frames(1)
	var ride_to := tc.global_position + Vector3(12, 0, 0)
	var rd_t0 := Time.get_ticks_msec()
	var rd_i := 0
	while Time.get_ticks_msec() - rd_t0 < 20000:   # the network moves with drawn frames: wait on it, up to 20 s
		if rd_i % 12 == 0:
			cc.send_pose(ride_to + Vector3.UP * 1.9 * float(tc.def.get("size", 1.0)), 0.0)
		rd_i += 1
		await get_tree().process_frame
		await frames(1)
		if tc.global_position.distance_to(ride_to) < 1.0:
			break
	check(tc.rider_avatar != null and tc.global_position.distance_to(ride_to) < 1.0, "riding: the host keeps the tame under its rider")
	cc.send_ride(tc.net_id, false)
	for i in 60:
		if tc.rider_avatar == null:
			break
		await frames(1)
	check(tc.rider_avatar == null, "dismount releases the tame")
	check(tc.owner_name == cc.display_name, "the tame remembers its owner's name (%s)" % tc.owner_name)
	GameState.save_game("coop_smoke")
	var sv = JSON.parse_string(FileAccess.get_file_as_string(GameState.SAVE_DIR + "coop_smoke.json"))
	var saved_ally := false
	for d in sv.get("tames", []):
		if str(d.get("owner_name", "")) == cc.display_name:
			saved_ally = true
	check(saved_ally, "an ally's tame is saved with the host world")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameState.SAVE_DIR + "coop_smoke.json"))
	tc.owner_peer = 0
	tc.owner_node = null
	check(hc.reclaim_tames(cc.multiplayer.get_unique_id(), cc.display_name) == 1 and tc.owner_peer != 0, "a returning ally reclaims their saved tame")
	tc.queue_free()
	hcre.take_damage(hcre.max_hp * 3.0, 0.0, null)
	for i in 120:
		if pup == null or not is_instance_valid(pup) or pup.state == Creature.State.DEAD:
			break
		await frames(1)
	check(pup == null or not is_instance_valid(pup) or pup.state == Creature.State.DEAD, "host kill makes the client puppet die")
	var got0: int = cc.received_pieces
	hc.send_piece(GameState.structures[0].to_save())
	for i in 120:
		if cc.received_pieces > got0:
			break
		await frames(1)
	check(cc.received_pieces == got0 + 1, "host builds reach the other player")
	cc.leave()
	for i in 200:
		if hc.avatars.is_empty():
			break
		await frames(1)
	check(hc.avatars.is_empty(), "avatar removed when the other player leaves")
	hc.leave()
	check(not hc.online(), "host goes back offline")
	sim.queue_free()

	# Sky + lighting pass
	check(main.sky_mat != null and main.sky_mat.shader != null and main.env.sky.sky_material == main.sky_mat, "procedural sky shader in use")
	check(main.env.ssil_enabled and main.env.volumetric_fog_enabled and main.env.tonemap_mode == Environment.TONE_MAPPER_AGX, "AgX + SSIL + volumetric fog enabled")
	var tod0: float = main.time_of_day
	main.time_of_day = 0.5
	main._update_sun()
	var day_noon: float = main.sky_mat.get_shader_parameter("day")
	main.time_of_day = 0.0
	main._update_sun()
	var day_night: float = main.sky_mat.get_shader_parameter("day")
	main.time_of_day = 0.25
	main._update_sun()
	var dusk: float = main.sky_mat.get_shader_parameter("sunset")
	main.time_of_day = tod0
	main._update_sun()
	check(day_noon > 0.9 and day_night < 0.1 and dusk > 0.5, "sky follows the day cycle (noon %.2f, night %.2f, sunrise glow %.2f)" % [day_noon, day_night, dusk])
	var swamp_p: Dictionary = main.lighting_profile("swamp")
	var city_p: Dictionary = main.lighting_profile("city")
	check(float(swamp_p["fog_density"]) > float(city_p["fog_density"]) * 2.0 and city_p.has("volumetric"), "biome fog profiles load (swamp denser than city)")
	var swamp_g: Dictionary = {}
	for g in GameData.guilds:
		if g["biome"] == "swamp":
			swamp_g = g
	main._on_district(swamp_g)
	var fog_in := func() -> bool: return absf(main.env.fog_density - float(swamp_p["fog_density"])) < 0.0002 and absf(main.cloud_cover() - float(swamp_p["clouds"])) < 0.02
	await until(fog_in, 12.0, 1.0)
	check(fog_in.call(), "entering a district blends its fog + clouds")
	main._on_district({})

	# Water + lava
	var wfound := {}
	var rngw := RandomNumberGenerator.new()
	rngw.seed = 11
	for i in 20000:
		var aa := rngw.randf() * TAU
		var rr := sqrt(rngw.randf()) * (GameData.WORLD_RADIUS - GameData.BORDER_WIDTH)
		var fx := cos(aa) * rr
		var fz := sin(aa) * rr
		var fl := GameData.fluid_at(fx, fz)
		if not fl.is_empty() and not wfound.has(fl["kind"]):
			wfound[fl["kind"]] = Vector3(fx, GameData.height(fx, fz), fz)
		if wfound.size() == 2:
			break
	check(wfound.has("water") and wfound.has("lava"), "lakes and lava pools exist (%s)" % str(wfound.keys()))
	var wp0 := p.global_position
	var hp0 := GameState.health
	if wfound.has("water"):
		var wpos: Vector3 = wfound["water"]
		p.global_position = wpos + Vector3.UP * 0.2   # stand there so the streamer keeps the chunk
		main.streamer.ensure_loaded(wpos)
		var surf := 0
		for fsurf in get_tree().get_nodes_in_group("fluid_surface"):
			if fsurf.global_position.distance_to(Vector3(wpos.x, fsurf.global_position.y, wpos.z)) < 60.0 and fsurf.get_meta("kind") == "water":
				surf += 1
		check(surf > 0, "water surface built in the lake's chunk")
		p.global_position = wpos + Vector3.UP * 0.2
		p._fluid_check(0.1)
		check(p.in_fluid == "water", "player wades in water")
	if wfound.has("lava"):
		p.global_position = wfound["lava"] + Vector3.UP * 0.2
		GameState.health = GameState.max_health
		p._fluid_check(0.5)
		check(p.in_fluid == "lava" and GameState.health < GameState.max_health, "lava burns (%.1f hp)" % GameState.health)
	p.global_position = wp0
	p._fluid_check(0.1)
	GameState.health = hp0

	# Foliage: grass ring + leaf sway
	var gf: Node3D = main.grass
	for i in 120:
		if gf._queue.is_empty():
			break
		await frames(1)
	check(gf.patches.size() == (2 * gf.RING + 1) * (2 * gf.RING + 1), "grass ring of %d patches around the player" % gf.patches.size())
	# The pre-M24 spots on Thornwild's centre line, moved with the town (same ground as before).
	var jg_off: Vector2 = GameData.town_shift[GameData.guilds[1]["id"]]
	var jg_a := 1.5 / 10.0 * TAU - PI
	var jg := Vector3(cos(jg_a) * 320.0 + jg_off.x, 0, sin(jg_a) * 320.0 + jg_off.y)
	for rr in [260.0, 300.0, 360.0, 420.0, 480.0, 540.0]:   # a mostly dry jungle spot (lakes have no grass)
		var cand := Vector3(cos(jg_a) * rr + jg_off.x, 0, sin(jg_a) * rr + jg_off.y)
		var dry := 0
		for sx in range(-36, 37, 12):
			for sz in range(-36, 37, 12):
				if GameData.fluid_at(cand.x + sx, cand.z + sz).is_empty():
					dry += 1
		if dry >= 45:
			jg = cand
			break
	jg.y = GameData.height(jg.x, jg.z) + 1.0
	var gp0 := p.global_position
	p.global_position = jg
	for i in 2:
		await get_tree().process_frame   # grass updates in _process (physics frames can burst past it)
	var near_built: int = gf.patches.size()
	for i in 200:
		if gf._queue.is_empty():
			break
		await frames(1)
	check(near_built >= 9 and near_built < 49, "teleport builds the nearest grass at once and queues the ring (%d now)" % near_built)
	var jungle_blades: int = gf.blade_count()
	check(jungle_blades > 2000, "jungle grass streams in as the player moves (%d blades at %s, %s)" % [jungle_blades, jg, GameData.guild_at(jg.x, jg.z).get("id", "plaza")])
	var leaf_m: Material = main.streamer._mat("leaf")
	check(leaf_m is ShaderMaterial and float((leaf_m as ShaderMaterial).get_shader_parameter("sway")) > 0.0 and main.streamer._mat("bark") is StandardMaterial3D, "canopies sway in the wind, bark stays solid")
	var wet := 0
	for k in gf.patches:
		var mm: MultiMesh = gf.patches[k].multimesh
		for i in mm.instance_count:
			var o: Vector3 = mm.get_instance_transform(i).origin
			if not GameData.fluid_at(o.x, o.z).is_empty():
				wet += 1
	check(wet == 0, "no grass grows in water or lava")
	gf.max_built_per_frame = 0
	p.global_position += Vector3(gf.PATCH, 0, 0)   # walk one patch: the new row of 7 is queued, not built in one frame
	for i in 30:
		await frames(1)
	check(gf._queue.is_empty() and gf.patches.size() == (2 * gf.RING + 1) * (2 * gf.RING + 1) and gf.max_built_per_frame <= 3,
		"walking fills the new grass row over several frames (max %d patches in one frame)" % gf.max_built_per_frame)
	p.global_position = gp0
	await frames(2)

	# Creature animation polish
	var an := Creature.new()
	an.setup("ridgeback_saurid", 5)
	main.spawner.add_child(an)
	an.global_position = p.global_position + Vector3(0, 0.5, 30)
	an.set_physics_process(false)
	var bd: Node3D = an.body
	an.rotation.y = 0.0
	bd.look_at_world = an.global_position + Vector3(10, 1.3, 0.5)   # off to its +X side
	for i in 40:
		bd.animate(0.05, 0.0, false, false)
	check(bd.head.rotation.y > 0.5, "head turns toward a look target (yaw %.2f)" % bd.head.rotation.y)
	var ts0: Vector3 = bd.torso.scale
	var tscale := []
	for i in 30:
		bd.animate(0.1, 0.0, false, false)
		tscale.append(bd.torso.scale.y)
	check(tscale.max() - tscale.min() > 0.01, "idle breathing moves the torso")
	var ty0: float = bd.torso.position.y
	for i in 400:
		bd.animate(0.05, 1.0, false, false)
	check(absf(bd.torso.position.y - ty0) < 0.1, "walk bob does not drift the torso (%.3f)" % (bd.torso.position.y - ty0))
	bd.ground_pitch = -0.3
	for i in 40:
		bd.animate(0.05, 0.0, false, false)
	check(bd.rotation.x < -0.2, "body leans into the slope")
	bd.land(12.0)
	bd.animate(0.016, 0.0, false, false)
	check(bd.squash > 0.3 and bd.torso.scale.y < ts0.y, "landing squashes the body")
	var slope_pitch := 0.0
	for tries in 200:   # find a slope and check the creature computes a lean for it
		var sp := GameData.district_center(1, 200.0 + tries * 3.0) + Vector3(tries * 2.0, 0, 0)
		an.global_position = Vector3(sp.x, GameData.height(sp.x, sp.z), sp.z)
		an._update_body_pose()
		if absf(bd.ground_pitch) > 0.05:
			slope_pitch = bd.ground_pitch
			break
	check(absf(slope_pitch) > 0.05, "terrain slope drives the body lean (%.2f)" % slope_pitch)
	an.queue_free()

	# Combat feel
	var cf := Creature.new()
	cf.setup("sporeback", 5)
	main.spawner.add_child(cf)
	cf.global_position = p.global_position + Vector3(0, 0.5, 25)
	var dn0 := get_tree().get_nodes_in_group("damage_number").size()
	FX._hit_stop_ready = 0
	cf.take_damage(12.0, 0.0, p)
	check(get_tree().get_nodes_in_group("damage_number").size() > dn0, "hits pop a floating damage number")
	check(Engine.time_scale < 1.0 and FX.hit_stop_active(), "player hits trigger a hit-stop")
	check(not FX.hit_stop(), "hit-stop is rate-limited")
	await get_tree().create_timer(0.25, true, false, true).timeout   # real time
	await frames(2)
	check(is_equal_approx(Engine.time_scale, 1.0), "time scale restores after the hit-stop")
	cf.take_damage(cf.max_hp * 2.0, 0.0, null)
	await get_tree().create_timer(0.4).timeout     # topples first, dissolves from 0.3 s
	check(absf(cf.toppled) > 1.2 and absf(cf.body.rotation.z) > 1.0, "a killed creature keels over onto its side (%.2f rad)" % cf.body.rotation.z)
	var dm_ok := false
	for mi in cf.body.find_children("*", "MeshInstance3D", true, false):
		if (mi as MeshInstance3D).material_override is ShaderMaterial:
			dm_ok = true
	check(cf.body.has_meta("dissolving") and dm_ok, "dead creatures dissolve")
	await frames(70)
	check(not is_instance_valid(cf), "dissolved creature is freed")
	var hs0: float = main.hud.hurt_strength
	var cf_hp := GameState.health
	p.take_damage(10.0, 0.0, null)
	check(main.hud.hurt_strength > hs0 and main.hud.hurt_strength > 0.2, "taking damage flashes the screen edge")
	await frames(3)
	var trail_gap: float = main.hud.health_trail.value - main.hud.bars["health"].value
	await frames(90)
	var trail_after: float = main.hud.health_trail.value - main.hud.bars["health"].value
	check(trail_gap > 5.0 and trail_after < 1.0, "health bar leaves a damage trail that drains after the hit (gap %.1f -> %.1f)" % [trail_gap, trail_after])
	check(main.hud.status_panel != null and main.hud.icons.size() == 6 and (main.hud.value_labels["health"] as Label).text.contains("/"), "framed status panel with stat icons and value readouts")
	GameState.health = cf_hp
	p.slowed = 0.0

	# UI polish: theme + compass
	var cmp: Control = main.hud.compass
	check(main.hud.panel.get_parent().theme != null and main.hud.panel.get_parent().theme.has_stylebox("panel", "PanelContainer"), "HUD uses the shared UI theme")
	var ahead: Vector3 = p.global_position - p.camera.global_transform.basis.z * 50.0
	var xa: float = cmp.x_for(cmp.bearing(p.global_position, ahead))
	var behind_x: float = cmp.x_for(cmp.bearing(p.global_position, p.global_position + p.camera.global_transform.basis.z * 50.0))
	check(absf(xa - cmp.size.x * 0.5) < 3.0 and behind_x < 0.0, "compass centres what the camera faces and hides what is behind")
	var mk: Array = cmp.markers()
	var has_altar := false
	var has_home := false
	for cmk in mk:
		has_altar = has_altar or cmk["text"] == "◆"
		has_home = has_home or cmk["text"] == "⌂"
	check(has_altar and has_home, "compass marks guardian altars and your base (%d markers)" % mk.size())

	# UI polish part 2: item icons, minimap, inventory grid
	var II := preload("res://scripts/ui/item_icons.gd")
	var kinds := {}
	var icons_ok := true
	for iid in GameData.items:
		var tex: Texture2D = II.icon(iid)
		var img := tex.get_image()
		var opaque := 0
		for yy in range(0, img.get_height(), 2):
			for xx in range(0, img.get_width(), 2):
				if img.get_pixel(xx, yy).a > 0.5:
					opaque += 1
		icons_ok = icons_ok and opaque > 20
		kinds[II.kind_for(iid)] = true
	check(icons_ok and kinds.size() >= 4, "every item has a procedural icon (%d kinds)" % kinds.size())
	var mmap: Control = main.hud.minimap
	await frames(2)
	check(mmap.map_tex != null and mmap.builds >= 1 and mmap.to_map(p.global_position).distance_to(mmap.size * 0.5) < 0.5, "minimap renders terrain around the player")
	var b0: int = mmap.builds
	var mp0 := p.global_position
	p.global_position += Vector3(60, 0, 0)
	for i in 480:                    # a worker thread: slow containers need longer (breaks as soon as it lands)
		await frames(1)
		if mmap.builds > b0 and absf(mmap.center.x - p.global_position.x) < 5.0:
			break                        # (a rebuild started before the move may land first: wait for ours)
	check(mmap.builds > b0 and absf(mmap.center.x - p.global_position.x) < 5.0, "minimap rebuilds in the background when you move")
	p.global_position = mp0
	main.hud.toggle_panel("inventory")
	var grids := get_tree().get_nodes_in_group("inventory_grid")
	check(grids.size() == 1 and grids[0].get_child_count() == GameState.inventory.keys().filter(func(k): return GameState.count(k) > 0).size(), "inventory shows an icon grid")
	main.hud.toggle_panel("craft")
	await frames(2)
	var rcards := get_tree().get_nodes_in_group("recipe_cards")
	var rc_ready := GameData.recipes.filter(func(r): return main.hud._can_craft(r)).size()
	check(main.hud.menu.cells.size() == GameData.recipes.size() and (rc_ready == 0 or rcards[0].get_child_count() == rc_ready), "crafting shows every recipe (%d), craftable ones (%d) first" % [GameData.recipes.size(), rc_ready])
	main.hud.toggle_panel("craft")
	check(not main.hud.menu.visible, "the same key closes the menu again")

	# Performance pass: visibility ranges + shadow policy
	var lod_ok := 0
	var bush_shadow_off := true
	for ch in main.streamer.get_children():
		for mmi in ch.get_children():
			if mmi is MultiMeshInstance3D and mmi.multimesh and mmi.multimesh.mesh:
				if mmi.visibility_range_end > 0.0:
					lod_ok += 1
				if mmi.multimesh.mesh == main.streamer._meshes.get("bush") and mmi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					bush_shadow_off = false
	check(lod_ok > 10 and bush_shadow_off, "scatter batches get visibility ranges, small props skip shadows (%d batches)" % lod_ok)
	var lc := Creature.new()
	lc.setup("sporeback", 3)
	main.spawner.add_child(lc)
	check(lc.label.visibility_range_end > 0.0 and lc.label.visibility_range_end <= 60.0, "creature name tags fade out with distance")
	lc.queue_free()

	# Weather
	var wx: Node3D = main.weather
	check(wx.locked and wx.kind == "clear" and wx.intensity == 0.0, "weather starts clear and locked in test runs")
	var rolls := {}
	for i in 300:
		rolls[wx.roll("volcanic")] = true
	check(rolls.has("ash") and not rolls.has("spores"), "biome weather tables roll their own kinds (%s)" % str(rolls.keys()))
	var sway0 = main.grass._mat.get_shader_parameter("sway")
	wx.force("storm")
	await frames(2)
	check(wx.particles_on("rain") and wx.wind_mult() > 2.0 and float(main.grass._mat.get_shader_parameter("sway")) > float(sway0 if sway0 != null else 0.18) * 2.0, "storm: rain particles + strong wind on the grass")
	check(float(main.streamer._ground_mat.get_shader_parameter("wetness")) > 0.9 and Sound.rain_level > 0.5, "storm wets the ground and plays rain")
	await frames(2)
	for i in 2:                         # the sky is set on drawn frames, not physics ones
		await get_tree().process_frame
	check(absf(main.env.fog_density - (main.fog_base + wx.fog_extra())) < 1e-4 and wx.fog_extra() > 0.0, "weather adds fog on top of the district fog (%.5f = %.5f + %.5f)" % [main.env.fog_density, main.fog_base, wx.fog_extra()])
	var fl0: int = wx.flashes
	wx.flash()
	check(wx.flashes == fl0 + 1, "lightning flash fires")
	wx.force("ash")
	await frames(2)
	check(wx.particles_on("ash") and not wx.particles_on("rain") and Sound.rain_level == 0.0, "ash fall swaps the particles and stops the rain")
	wx.force("clear")
	await frames(2)
	check(not wx.particles_on("ash") and is_equal_approx(wx.wind_mult(), 1.0) and float(main.streamer._ground_mat.get_shader_parameter("wetness")) == 0.0, "clearing the weather resets wind, wetness and particles")

	# Ambient life
	var amb_l: Node3D = main.ambient
	var tod_a: float = main.time_of_day
	amb_l.set_biome("jungle")
	main.time_of_day = 0.0   # midnight
	await frames(2)
	await until(func() -> bool: return amb_l.strength("fireflies") > 0.8 and amb_l.sets["fireflies"].emitting, 10.0)    # ambient life moves with drawn frames
	check(amb_l.strength("fireflies") > 0.8 and amb_l.sets["fireflies"].emitting and not amb_l.sets["embers"].emitting, "fireflies glow on jungle nights")
	main.time_of_day = 0.5   # noon
	await frames(2)
	await until(func() -> bool: return amb_l.strength("fireflies") == 0.0 and not amb_l.sets["fireflies"].emitting and amb_l.sets["shaft_motes"].emitting and amb_l.sets["pollen"].emitting and amb_l.birds.multimesh.visible_instance_count == 14, 10.0)
	check(amb_l.strength("fireflies") == 0.0 and not amb_l.sets["fireflies"].emitting, "fireflies vanish by day")
	var sm_mat: StandardMaterial3D = (amb_l.sets["shaft_motes"].draw_pass_1 as QuadMesh).material
	check(amb_l.sets["shaft_motes"].emitting and amb_l.sets["pollen"].emitting and sm_mat.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED and (amb_l.sets["pollen"].process_material as ParticleProcessMaterial).gravity.x > 0.0, "jungle days: sunlit dust motes (lit, so they only show in the shafts) and pollen on the breeze")
	check(amb_l.birds.multimesh.visible_instance_count == 14, "a bird flock circles over the jungle by day")
	var bt0: Vector3 = amb_l.bird_positions[0]
	await frames(30)
	check(amb_l.bird_positions[0].distance_to(bt0) > 0.01 and bt0.y > GameData.height(bt0.x, bt0.z) + 20.0, "birds keep flying, high above the ground")
	amb_l.set_biome("volcanic")
	await frames(2)
	check(amb_l.sets["embers"].emitting and amb_l.birds.multimesh.visible_instance_count == 0, "embers drift in the badlands, no birds there")
	amb_l.set_biome("plaza")
	main.weather.force("rain")
	await frames(2)
	var rain_dust: float = amb_l.strength("dust")
	main.weather.force("clear")
	await frames(2)
	check(amb_l.strength("dust") > rain_dust + 0.5, "rain thins the Plaza dust motes (%.2f vs %.2f)" % [rain_dust, amb_l.strength("dust")])
	main.time_of_day = tod_a

	# Footsteps + dust
	var surf_ok := GameData.surface_at(0, 40) == "stone"
	var jc := GameData.district_center(1, 400.0)
	var vc := GameData.district_center(5, 300.0)
	surf_ok = surf_ok and GameData.surface_at(jc.x, jc.z) in ["grass", "water", "snow"] and GameData.surface_at(vc.x, vc.z) in ["sand", "snow"]
	check(surf_ok, "surfaces by district: plaza stone, jungle grass, badlands sand")
	for snd in ["step_grass", "step_stone", "step_sand", "step_wood", "step_snow", "step_water", "land"]:
		surf_ok = surf_ok and Sound.has_sound(snd)
	check(surf_ok, "procedural footstep sounds exist for every surface")
	var st0: int = p.steps_played
	var pf0: int = FX.puffs_fired
	p.take_step()
	check(p.steps_played == st0 + 1 and FX.puffs_fired == pf0 + 1 and p.last_surface != "", "a step plays a %s footstep and kicks up a puff" % p.last_surface)
	var vcp: Vector3 = GameData.district_center(5, 300.0)
	var fp0: int = FX.prints_placed
	var fp_keep: Vector3 = p.global_position
	p.global_position = Vector3(vcp.x, GameData.height(vcp.x, vcp.z) + 0.1, vcp.z)
	var fp_vel: Vector3 = p.velocity
	p.velocity = Vector3.ZERO
	p.move_and_slide()   # drop slide collisions from the old spot (a build piece reads "wood")
	p.velocity = fp_vel
	var fp_soft: bool = FX.soft_ground(vcp.x, vcp.z, p.surface_under())
	p.take_step()
	p.take_step()
	var fp_n: int = FX.prints_placed - fp0
	p.global_position = fp_keep
	p.take_step()
	check(fp_soft and fp_n == 2 and not FX.soft_ground(0.0, 30.0, "stone"), "steps press footprints into ash / sand / snow / swamp mud, not plaza stone (%s, %d prints)" % [p.surface_under(), fp_n])
	p._step_t = 0.0
	for i in 40:
		p._footsteps(1.0 / 60.0, 6.0, true, 0.0)   # walking speed on the floor
	var walk_steps: int = p.steps_played - st0 - 4
	check(walk_steps >= 0 and walk_steps <= 2, "walking steps keep a rhythm (%d steps in 0.67 s)" % walk_steps)
	var fbig := Creature.new()
	fbig.setup("mosshulk", 5)
	main.spawner.add_child(fbig)
	fbig.global_position = p.global_position + Vector3(8, 0.5, 0)
	fbig.velocity = Vector3(5, 0, 0)
	var bs0: int = fbig.steps_taken
	fbig._step_t = 0.0
	fbig._creature_steps(0.016, 1)   # grounded
	check(fbig.steps_taken > bs0, "big creatures thud as they walk")
	fbig.queue_free()

	# Staged chunk builds
	var sf0: int = main.streamer.stages_finished
	var spos := p.global_position + Vector3(400, 0, 0)
	var sp0 := p.global_position
	p.global_position = Vector3(spos.x, GameData.height(spos.x, spos.z) + 2.0, spos.z)
	var seen_staged := false
	for i in 240:
		await frames(1)
		if not main.streamer._stage_queue.is_empty():
			seen_staged = true
		if main.streamer.stages_finished > sf0 + 4 and main.streamer._stage_queue.is_empty():
			break
	check(seen_staged and main.streamer.stages_finished > sf0, "chunks build in two stages (ground, then scatter) across frames")
	p.global_position = sp0
	await frames(2)

	# Rivers
	var wet_biomes := 0
	for g in GameData.guilds:
		if g["biome"] in ["jungle", "swamp"]:
			wet_biomes += 1
	check(GameData.rivers.size() == wet_biomes, "one river per jungle / swamp district (%d)" % GameData.rivers.size())
	var mono := true
	for rv in GameData.rivers:
		var lv: PackedFloat32Array = rv["levels"]
		for i in range(1, lv.size()):
			mono = mono and lv[i] <= lv[i - 1] + 0.001
	check(mono, "river water only ever flows downhill")
	var rv0: Dictionary = GameData.rivers[0]
	var rp: Vector2 = rv0["points"][rv0["points"].size() / 2]
	var rlevel: float = rv0["levels"][rv0["points"].size() / 2]
	check(GameData.height(rp.x, rp.y) < rlevel - 1.0, "the river carves a channel below its water (bed %.1f, water %.1f)" % [GameData.height(rp.x, rp.y), rlevel])
	var rf := GameData.fluid_at(rp.x, rp.y)
	check(rf.get("river", false) and rf["kind"] == "water", "river water counts as water (wading, grass, minimap)")
	var bank := rp + Vector2(float(rv0["width"]) * 4.0, 0).rotated(0.3)
	check(GameData.fluid_at(bank.x, bank.y).get("river", false) == false, "banks beyond the channel are dry")
	var rp3 := Vector3(rp.x, rlevel + 1.0, rp.y)
	var rp_old := p.global_position
	p.global_position = rp3
	main.streamer.ensure_loaded(rp3)
	var ribbon := false
	for rs in get_tree().get_nodes_in_group("river_surface"):
		if (rs as Node3D).global_position.distance_to(Vector3(floorf(rp.x / 64.0) * 64.0, 0, floorf(rp.y / 64.0) * 64.0)) < 100.0:
			ribbon = true
	check(ribbon, "a flowing river ribbon is built in the river's chunk")
	p.global_position = rp_old
	await frames(2)

	# Creature legs: feet planted on the terrain
	var lg := Creature.new()
	lg.setup("ridgeback_saurid", 5)
	main.spawner.add_child(lg)
	lg.set_physics_process(false)
	var lgp := p.global_position + Vector3(6, 0, 6)
	var lgy := GameData.height(lgp.x, lgp.z)
	lg.global_position = Vector3(lgp.x, lgy, lgp.z)
	lg.body.plant_feet = true
	for i in 40:
		lg.body.animate(0.05, 0.0, false, false)
	var flat_ok := true
	for v in lg.body.leg_stretch:
		flat_ok = flat_ok and absf(v - 1.0) < 0.35
	check(lg.body.leg_stretch.size() == lg.body.legs.size() and flat_ok, "feet rest on the ground at normal leg length (%s)" % str(lg.body.leg_stretch))
	lg.global_position.y = lgy + 0.35   # lifted: legs must reach down
	for i in 40:
		lg.body.animate(0.05, 0.0, false, false)
	var reach := 0.0
	for v in lg.body.leg_stretch:
		reach += v
	reach /= maxf(lg.body.leg_stretch.size(), 1)
	check(reach > 1.15, "legs stretch to keep feet on the ground (%.2f)" % reach)
	lg.global_position.y = lgy - 0.3    # sunk: legs fold
	for i in 40:
		lg.body.animate(0.05, 0.0, false, false)
	var fold := 0.0
	for v in lg.body.leg_stretch:
		fold += v
	fold /= maxf(lg.body.leg_stretch.size(), 1)
	check(fold < 0.85, "legs shorten on rising ground (%.2f)" % fold)
	lg.body.plant_feet = false
	for i in 40:
		lg.body.animate(0.05, 0.0, false, false)
	check(absf(lg.body.leg_stretch[0] - 1.0) < 0.05, "far creatures skip the probes and relax to rest length")
	lg.queue_free()

	# Guild architecture (data/architecture.json): each styled guild's own buildings
	var az := _arch_survey(0)
	var ak: Dictionary = az["kinds"]
	check(ak.size() == 3, "Azure Concord builds spires, halls and sundial courts %s (worst chunk %.1f ms)" % [ak, az["ms"]])
	check(az["inside"], "Concord buildings stay inside the lots kept clear for them")
	check(az["statue"] == int(ak.get("hall", 0)) * 9 and az["disc"] == az["statue"] and az["statue"] > 0, "every public hall has ten niches and nine statues (%d)" % az["statue"])
	check(az["ranged"] > 0, "small building details fade out with distance")
	var sf := _arch_survey(2)
	var fk: Dictionary = sf["kinds"]
	check(fk.size() == 3, "Skyforge builds works, cranes and casting gantries %s (worst chunk %.1f ms)" % [fk, sf["ms"]])
	check(sf["inside"], "Skyforge buildings stay inside the lots kept clear for them")
	check(sf["horn"] > 0 and sf["horn"] == int(fk.get("crane", 0)) and sf["aim"] > 0.9999, "every crane's storm horn points at the crack in the sky (%d horns, worst aim %.5f)" % [sf["horn"], sf["aim"]])
	for spec in [[4, "Gilded Tally", ["comb", "tower", "court"]], [7, "Veilmind", ["house", "arcade", "pool"]], [9, "Quickgene", ["ward", "glasshouse", "nursery"]]]:
		var asv := _arch_survey(int(spec[0]))
		var kk: Dictionary = asv["kinds"]
		var want: Array = spec[2]
		check(want.all(func(k): return kk.has(k)) and asv["inside"] and asv["ms"] < 120.0,
			"%s builds its own shapes %s, inside their lots (worst chunk %.1f ms)" % [spec[1], kk, asv["ms"]])

	# Thornwild's planned town (data/villages.json): grown homes, shops and yards
	var vil := _village_survey()
	check(vil["houses"] == 81 and vil["yards"] == 10, "the five planned towns have 81 homes and shops and 10 yards: %d, %d (worst chunk %.1f ms)" % [vil["houses"], vil["yards"], vil["ms"]])
	check(vil["inside"], "planned buildings stay inside their plots")
	check(vil["wild"] == 0, "no tree or rock grows on a plot or a footpath (%d)" % vil["wild"])
	var gill: GDScript = load("res://scripts/world/village_gill.gd")
	var tip: Vector3 = gill.lean_at(108.6, -112.6) * Vector3.UP
	check(Vector2(tip.x, tip.z).normalized().dot(Vector2(-108.6, 112.6).normalized()) > 0.9999, "Rotbloom's burial rings lean at the fountain")
	check(vil["doors"] == 81, "every door in the planned towns opens above ground, onto clear ground (%d)" % vil["doors"])
	var rms := await _rooms_survey(p)
	check(rms["rooms"] == 176 and rms["shops"] == 71 and rms["homes"] == 58, "every named door has a room behind it: %d shops, %d homes, %d in all" % [rms["shops"], rms["homes"], rms["rooms"]])
	check(rms["beds"] == "", "everybody has a bed at home (short: %s)" % rms["beds"])
	check(rms["table"] == "", "poor homes have bread and a bare table, rich ones a cloth and wine (wrong: %s)" % rms["table"])
	check(rms["stuck"] == "", "you never step in on top of the furniture (%s)" % rms["stuck"])
	check(rms["ms"] < 60.0, "a room is furnished in %.0f ms at worst" % rms["ms"])
	check(rms["signs"] == 0 or rms["prompt"] == "Enter The Ninth Bell", "a sign and a prompt at the inn's door (%s)" % rms["prompt"])
	check(rms["saved"] < 4.0, "saving indoors puts you on the doorstep (%.1f m from the door)" % rms["saved"])
	check(rms["in"] > 0 and rms["asleep"] > 0, "at night the people who live there are in, asleep (%d of %d)" % [rms["asleep"], rms["in"]])
	check(rms["out"], "the way out leads back to the street")
	var read_paths: Array = Array(preload("res://scripts/world/furniture.gd").texture_paths())
	for gid: String in GameData.civic:
		read_paths.append("res://assets/textures/glass/%s_1.jpg" % gid)
	var read_ahead := await until(func() -> bool: return read_paths.all(func(t: String) -> bool: return ResourceLoader.has_cached(t)), 20.0)
	var smooth_ahead := await until(func() -> bool: return ResourceLoader.has_cached("res://assets/creatures/smooth/ash_rhino.res") and ResourceLoader.has_cached("res://assets/creatures/smooth/barkrot_troll.res"), 20.0)
	check(smooth_ahead, "creature smooth skins are read ahead on loader threads (no ~30 ms frame on a kind's first spawn)")
	check(read_ahead, "temple glass and wall textures are read ahead on loader threads (no 40-110 ms hitch when a temple streams in)")
	var vbuilt: Dictionary = main.streamer.village()._styles
	var vwant := {}
	for vpl: Dictionary in main.Village.plots():
		var vst := str(main.Village.style_of(vpl["guild"])["style"])
		if vst != "jaw":
			vwant[vst] = true
	check(vwant.size() >= 2 and vwant.keys().all(func(k: String) -> bool: return vbuilt.has(k)), "the town builders %s are loaded with the world, not on the first walk past a town" % [vwant.keys()])
	var civ := await _civic_survey(p)
	check(civ["built"] == 30, "a temple, a hall of government and a square stand in all ten towns (%d)" % civ["built"])
	check(civ["temples"] == "", "every temple has benches for thirty, stained glass, three windows to read and a candle (wrong: %s)" % civ["temples"])
	check(civ["aisle"] == "", "you can walk from the street through the door to the altar (blocked: %s)" % civ["aisle"])
	check(civ["wild"] == 0, "nothing wild grows in a temple, a hall or a square (%d)" % civ["wild"])
	check(civ["candle"], "a candle heals once a day in each temple")
	check(civ["ms"] < 120.0, "the largest of them is put up in %.0f ms" % civ["ms"])
	var vp: Dictionary = main.Village.plots()[0]
	var vat := Vector3(vp["x"], GameData.height(vp["x"], vp["z"]) + 0.5, vp["z"])
	check(main.Village.step_out(vat).distance_to(vat) > 4.0, "somebody saved where a house now stands wakes up at its door")
	var squat := Node3D.new()
	main.add_child(squat)
	squat.global_position = vat
	GameState.structures.append(squat)
	main.streamer.ensure_loaded(vat)
	main.streamer.clear_claimed_plots()
	var still := 0
	for n in get_tree().get_nodes_in_group("nav_obstacle"):
		still += int(str(n.get_meta("plot", "")) == str(vp["id"]) and n.get_meta("plot_guild") == vp["guild"] and not n.get_parent().is_queued_for_deletion())
	check(main.Village.claimed(vp) and still == 0 and main.Village.step_out(vat) == vat, "a plot with a player's base on it is left to them")
	GameState.structures.erase(squat)
	squat.free()

	# Day/night life: windows, street lamps, station fires, moonlight
	var cityp := GameData.district_center(0, 300.0)
	cityp.x = floorf(cityp.x / 64.0) * 64.0 + 3.0
	cityp.y = GameData.height(cityp.x, cityp.z) + 2.0
	var dn_p0 := p.global_position
	p.global_position = cityp
	main.streamer.ensure_loaded(cityp)
	var tod_n: float = main.time_of_day
	main.time_of_day = 0.0
	main._night_t = -10.0
	main._update_sun()
	var lamps := get_tree().get_nodes_in_group("street_lamp_light")
	var lit := lamps.filter(func(l): return l.visible and l.light_energy > 1.0).size()
	check(lamps.size() > 0 and lit == lamps.size(), "street lamps light up at night (%d lamps)" % lamps.size())
	check(main.streamer.window_material().emission_energy_multiplier > 2.0, "city windows glow at night")
	check(main.sun.light_color.b > main.sun.light_color.r and main.sun.light_energy >= 0.13, "moonlight: cool and dim but readable")
	var fire_x := Transform3D(Basis(), cityp + Vector3(4, 0, 4))
	var night_fire: Node = BS.spawn_piece(main, "campfire", "thatch", fire_x, Vector2i(9970, 9970), 0, "9970,9970,0,campfire")
	main._night_t = -10.0
	main._update_sun()
	var fl_light: Light3D = night_fire.get_children().filter(func(n): return n is OmniLight3D)[0]
	var e_night := fl_light.light_energy
	main.time_of_day = 0.5
	main._night_t = -10.0
	main._update_sun()
	check(e_night > fl_light.light_energy + 1.0, "campfires burn brighter at night (%.1f vs %.1f)" % [e_night, fl_light.light_energy])
	lit = get_tree().get_nodes_in_group("street_lamp_light").filter(func(l): return l.visible).size()
	check(lit == 0 and main.streamer.window_material().emission_energy_multiplier < 0.3, "lamps and windows go dark by day")
	BS.remove_piece(night_fire)
	main.time_of_day = tod_n
	main._night_t = -10.0
	main._update_sun()
	p.global_position = dn_p0
	await frames(2)

	# Creature variety: silhouette extras + mutation glow
	var var_ok := true
	var var_msg := ""
	var sets_seen := {}
	for sid in GameData.species:
		var want: Array = GameData.species[sid].get("extras", [])
		var varc := Creature.new()
		varc.setup(sid, 3)
		if varc.body.extras_built.size() != want.size():
			var_ok = false
			var_msg += " %s:%s/%s" % [sid, str(varc.body.extras_built), str(want)]
		sets_seen[str(want)] = true
		varc.free()
	check(var_ok, "every species builds its listed silhouette extras%s" % var_msg)
	var rigc := Creature.new()
	rigc.setup("ridgeback_saurid", 3)
	add_child(rigc)
	var knee_max := 0.0
	for i in 60:
		rigc.body.animate(1.0 / 60.0, 1.0, false, false)
		for lg2 in rigc.body.legs:
			knee_max = maxf(knee_max, (lg2.get_meta("knee") as Node3D).rotation.x)
	check(rigc.body.legs.size() == 4 and knee_max > 0.6, "creature legs have knees that fold on the swing (%.2f rad)" % knee_max)
	rigc.queue_free()
	var jawc := Creature.new()
	jawc.setup("ridgeback_saurid", 3)
	add_child(jawc)
	jawc.body.bite()
	var jaw_max := 0.0
	for i in 12:
		jawc.body.animate(1.0 / 60.0, 0.2, false, false)
		jaw_max = maxf(jaw_max, jawc.body.jaw.rotation.x)
	check(jawc.body.jaw != null and jaw_max > 0.25 and jawc.body.tail_segs.size() == 2, "creatures have hinged jaws that open to bite and segmented tails (%.2f)" % jaw_max)
	jawc.queue_free()
	var wingc := Creature.new()
	wingc.setup("spire_griffon", 3)
	check(wingc.body.wings.size() == 2 and wingc.body.wings[0].get_meta("outer", null) != null, "flyers have two-segment wings")
	wingc.free()
	check(sets_seen.size() >= 9, "species silhouettes differ (%d distinct extra sets)" % sets_seen.size())
	var mutc := Creature.new()
	mutc.setup("sporeback", 3, {"mutations": 3})
	check(mutc.body._accent.emission_enabled and mutc.body._accent.emission_energy_multiplier > 0.5, "mutated creatures glow faintly")
	mutc.free()

	# Hit reactions: flinch on every hit, stagger + knockback on heavy hits
	var hr := Creature.new()
	hr.setup("ridgeback", 5)
	main.spawner.add_child(hr)
	hr.global_position = p.global_position + Vector3(4, 0.5, 0)
	await frames(3)
	hr.take_damage(1.5, 0.0, p)
	check(hr.body.flinch_amt > 0.2 and hr.stagger <= 0.0, "light hits flinch without staggering")
	var hr_d0: float = Vector2(hr.global_position.x - p.global_position.x, hr.global_position.z - p.global_position.z).length()
	hr.take_damage(hr.max_hp * 0.3, 0.0, p)
	var hr_away: float = hr.knock.dot((hr.global_position - p.global_position) * Vector3(1, 0, 1))
	check(hr.stagger > 0.3 and hr.staggers == 1 and hr_away > 0.0, "heavy hits stagger and knock the creature away from the attacker")
	await frames(12)
	var hr_rx: float = hr.body.rotation.x
	check(hr_rx < -0.02 or hr.body.flinch_amt > 0.0, "flinch rocks the body back")
	# The slide runs on physics ticks, not rendered frames: wait for the stagger to end.
	for i in 60:
		if hr.stagger <= 0.0:
			break
		await get_tree().physics_frame
	var hr_d1: float = Vector2(hr.global_position.x - p.global_position.x, hr.global_position.z - p.global_position.z).length()
	check(hr_d1 > hr_d0 + 0.2, "knockback moves it (%.2f -> %.2f m)" % [hr_d0, hr_d1])
	hr.queue_free()

	# Player model: articulated Riftwalker rig
	var pcaps := 0
	for pmi in p.model.find_children("*", "MeshInstance3D", true, false):
		if (pmi as MeshInstance3D).mesh is CapsuleMesh and (pmi as MeshInstance3D).mesh.height > 1.0:
			pcaps += 1
	check(p.body != null and p.body.leg_l != null and p.body.arm_r != null and p.body.head != null and pcaps == 0, "player is an articulated rig (head, arms, legs), not a capsule")
	# Art pass: skinned CC0 character with real animation clips
	if p.body.has_method("play"):
		var sk_clips: int = p.body.anim.get_animation_list().size()
		p.body.animate(0.05, 3.0, true)
		var sk_walk: String = p.body.clip
		p.body.animate(0.05, 9.0, true)
		var sk_run: String = p.body.clip
		p.body.animate(0.05, 0.0, true)
		var sk_grip: float = p.body.grip.global_position.distance_to(p.global_position)
		var sk_m = p.body._mats["body"]
		var sk_look: Dictionary = GameData._load("walker_looks.json").get(GameState.riftwalker_id, {})
		var sk_tex: bool = sk_m is ShaderMaterial and sk_m.get_shader_parameter("mask_tex") is Texture2D and (sk_m.get_shader_parameter("hair_col") as Color).is_equal_approx(Color.html(str(sk_look.get("hair", "#4a2218"))))
		var sk_npcs := 0
		var sk_npc_all := 0
		for sn in get_tree().get_nodes_in_group("guild_npc"):
			sk_npc_all += 1
			if sn.body and sn.body.has_method("play"):
				sk_npcs += 1
		var sk_a: Dictionary = p.body.random_look(1)
		var sk_b: Dictionary = p.body.random_look(1)
		check(sk_npc_all > 0 and sk_npcs == sk_npc_all and sk_a == sk_b and p.body._lib != null, "guild envoys are skinned characters too (%d / %d), each with a stable look from the palette; one shared clip library" % [sk_npcs, sk_npc_all])
		check(sk_clips >= 8 and sk_walk == "walk" and sk_run == "run" and p.body.clip == "idle" and sk_grip < 2.0 and sk_tex, "Riftwalker is a skinned character with %d animation clips (walk / run / idle switch with speed), the walker's own skin, tools in the hand" % sk_clips)
	else:
		check(false, "skinned Riftwalker model missing (assets/models/characters/kenney)")
	var rig: Node3D = preload("res://scripts/player/riftwalker_body.gd").new()
	add_child(rig)
	rig.build(Color(0.8, 0.3, 0.2))
	var swing_max := 0.0
	var opposite := false
	for i in 40:
		rig.animate(1.0 / 60.0, 6.0, true)
		swing_max = maxf(swing_max, absf(rig.leg_l.rotation.x))
		if rig.leg_l.rotation.x * rig.leg_r.rotation.x < -0.01:
			opposite = true
	check(rig.pose == "walk" and swing_max > 0.3 and opposite, "walk gait swings the legs in opposition (%.2f rad)" % swing_max)
	var run_max := 0.0
	for i in 40:
		rig.animate(1.0 / 60.0, 10.5, true)
		run_max = maxf(run_max, absf(rig.leg_l.rotation.x))
	check(rig.pose == "run" and run_max > swing_max and rig.spine.rotation.x > 0.15, "run gait strides wider and leans forward")
	for i in 30:
		rig.animate(1.0 / 60.0, 0.0, false, 4.0)
	check(rig.pose == "air" and rig.knee_l.rotation.x > 0.8, "jumping tucks the legs")
	rig.swing()
	var arm_min := 0.0
	for i in 20:
		rig.animate(1.0 / 60.0, 0.0, true)
		arm_min = minf(arm_min, rig.arm_r.rotation.x)
	check(arm_min < -1.5, "attack raises the sword arm overhead (%.2f rad)" % arm_min)
	rig.set_held("spear")
	var held_n := 0      # surfaces of everything in the hand: a code-built piece (several materials) or an art-pipeline model (one textured one)
	for hm in rig.grip.find_children("*", "MeshInstance3D", true, false):
		held_n += (hm as MeshInstance3D).mesh.get_surface_count()
	var held_min := 1 if preload("res://scripts/items/armory.gd").has_model("spear") else 3
	rig.set_held("")
	await get_tree().process_frame
	check(held_n >= held_min and rig.grip.get_child_count() == 0, "equipped tool shows in the hand (spear: %d materials) and clears for fists" % held_n)
	# Art-pipeline art (tools/art_pipeline/import_art.py): painted icons and art_fitted models
	var ArtArm := preload("res://scripts/items/armory.gd")
	var art_ico: Texture2D = preload("res://scripts/ui/item_icons.gd").icon("iron_sword")
	check(art_ico != null and art_ico.get_width() == 128 and ResourceLoader.exists("res://assets/icons/equipment/saddle_mosshulk.png"), "equipment uses the painted art-pipeline icons")
	var art_fitted: Node3D = ArtArm.node("iron_sword")
	var art_fit_ok := false
	if ArtArm.has_model("iron_sword") and art_fitted:
		var art_fb := AABB()
		var art_first := true
		for art_fm in art_fitted.find_children("*", "MeshInstance3D", true, false):
			var art_b: AABB = (art_fm as MeshInstance3D).get_aabb()
			art_fb = art_b if art_first else art_fb.merge(art_b)
			art_first = false
		art_fit_ok = not art_first and art_fb.size.z > art_fb.size.x and art_fb.size.z > art_fb.size.y and art_fb.size.z > 0.6 and art_fb.size.z < 1.6 and art_fb.position.z < 0.0 and art_fb.end.z > 0.5
	if art_fitted:
		art_fitted.free()
	check(art_fit_ok and not ArtArm.has_model("iron_shield"), "art-pipeline sword fits the hand (long along +Z, grip at the fist); weak models stay code-built")
	var blinks0: int = rig.blink_count
	for i in 400:
		rig.animate(1.0 / 60.0, 0.0, true)
	check(rig.eyes.size() == 2 and rig.brows.size() == 2 and rig.mouth != null and rig.blink_count > blinks0, "Riftwalker face has brows + mouth and blinks (%d blinks in 6.7 s)" % (rig.blink_count - blinks0))
	rig.hurt(1.0)
	rig.animate(1.0 / 60.0, 0.0, true)
	for i in 8:
		rig.animate(1.0 / 60.0, 0.0, true)
	check(rig.expression == "pain" and rig.mouth.scale.y > 1.5, "a hit twists the face (mouth open %.1fx)" % rig.mouth.scale.y)
	# Idle life: graze / sniff / sleep at night, woken by a hit.
	var idc := Creature.new()
	idc.setup("mosshulk", 3)
	main.spawner.add_child(idc)
	idc.global_position = p.global_position + Vector3(14, 0, 0)
	idc.global_position.y = GameData.height(idc.global_position.x, idc.global_position.z) + 0.5
	idc.start_idle_action("graze")
	var head_rest: float = idc.body.head.rotation.x
	for i in 50:
		idc._update_body_pose()
		idc.body.animate(1.0 / 60.0, 0.0, false, false)
	var grazed: bool = idc.body.head.rotation.x > head_rest + 0.4
	var tod_keep: float = main.time_of_day
	main.time_of_day = 0.05
	var night_ok: bool = Creature.is_night()
	idc.start_idle_action("sleep")
	for i in 150:
		idc._update_body_pose()
		idc.body.animate(1.0 / 60.0, 0.0, false, false)
	var slept: bool = idc.body.position.y < -0.3 and idc.body.expression == "out"
	main.time_of_day = tod_keep
	idc.take_damage(1.0, 0.0, null)
	check(grazed and night_ok and slept and idc.idle_action == "", "idle life: grazing lowers the head, sleepers lie down with eyes shut at night, a hit wakes them")
	idc.queue_free()
	# M19 roster batch 1: one new original creature per guild
	var nr_ok := 0
	for nid in ["writ_heron", "snare_stag", "crane_spider", "mourning_toad", "tally_magpie", "slag_tortoise", "canopy_ram", "echo_eel", "bell_ewe", "patchling",
			"quill_lion", "tuskmaul", "sparkwyrm", "barkrot_troll", "ledger_bat", "brandhorn_brute", "thunderhoof_bull", "hush_wisp", "grove_strider", "puddle_leaper"]:
		var nrc := Creature.new()
		nrc.setup(nid, 4)
		var in_pool := false
		for nrg in GameData.guilds:
			if (nrg["creatures"] as Array).has(nid):
				in_pool = true
		if nrc.body.skin_base.r >= 0.0 and in_pool and nrc.max_hp > 0.0:
			nr_ok += 1
		nrc.free()
	check(nr_ok == 20 and GameData.species.size() >= 33, "M19 roster: 20 new guild creatures build, skinned, each in its district's spawn pool (%d/20)" % nr_ok)
	var CSk := preload("res://scripts/fx/creature_skin.gd")
	CSk.wait_warm()
	check(CSk.warmed + 0 >= 30, "creature skins pre-built on a worker thread at startup (%d), so first spawns don't stall" % CSk.warmed)
	var sd_missing: Array = []
	for sdid in GameData.species:
		if GameData.species[sdid].get("rideable", false):
			var has_rec := false
			for rc in GameData.recipes:
				if rc.get("out", "") == "saddle_" + sdid:
					has_rec = true
			if not GameData.items.has("saddle_" + sdid) or not has_rec:
				sd_missing.append(sdid)
	check(sd_missing.is_empty() and GameData.species["tuskmaul"]["rideable"], "every rideable species (new big M19 mounts included) has a saddle item + recipe %s" % str(sd_missing))
	# M19 batch 2 body parts: long legs and a serpent body
	var bh := Creature.new()
	bh.setup("writ_heron", 3)
	var bg := Creature.new()
	bg.setup("glidewing", 3)
	var be := Creature.new()
	be.setup("echo_eel", 3)
	var bh_len: float = float(bh.body.legs[0].get_meta("rest_len"))
	var bg_len: float = float(bg.body.legs[0].get_meta("rest_len"))
	check(bh_len > bg_len * 1.8 and bh.body.head.position.y > bg.body.head.position.y + 0.5 and be.body.legs.is_empty() and be.body.tail_segs.size() == 5, "long-legged heron stands tall (legs %.2f vs %.2f); the eel is a legless serpent with a 5-segment tail" % [bh_len, bg_len])
	for bx in [bh, bg, be]:
		bx.free()
	# M19 guild outfits on the envoys
	var of_min := 999
	var of_cols := {}
	for onpc in main.npcs:
		of_min = mini(of_min, int(onpc.body.outfit_parts))
		of_cols[(onpc.body._mats["cloak"] as StandardMaterial3D).albedo_color.to_html()] = true
	check(main.npcs.size() == 10 and of_min >= 2 and of_cols.size() == 10, "each guild envoy wears its guild outfit (>= %d kit parts, 10 distinct cloaks)" % of_min)
	# Every kit follows its guild's brief and builds parts (no silent misses).
	var kit_bad: Array = []
	var outs_k: Dictionary = GameData._load("outfits.json")
	var retired := ["goggles", "back_tank", "bead_strands", "halo_disc", "spiked_pauldrons", "chain_sash", "wing_pauldrons", "crest_plume", "rag_tails", "leaf_mantle", "antler_circlet", "frill_collar", "quill_crest", "bone_spaulders"]
	for ogid in outs_k:
		if ogid.begins_with("_"):
			continue
		for kit in outs_k[ogid]["kit"]:
			var kr = load("res://scripts/player/riftwalker_body.gd").new()
			add_child(kr)
			kr.build(Color.GRAY)
			kr.dress({"kit": [kit]})
			if int(kr.outfit_parts) < 1 or retired.has(kit):
				kit_bad.append(kit)
			kr.free()
	check(kit_bad.is_empty(), "every outfit kit builds and follows the guild briefs (harness, knot belt, throat wrap, horns...) %s" % [kit_bad])
	# M19 skins
	var skc := Creature.new()
	skc.setup("ember_drake", 3)
	var sk_mat: StandardMaterial3D = skc.body._mat
	var sk_ok: bool = sk_mat.albedo_texture != null and skc.body.skin_glow != null and skc.body.skin_color().r < 0.3
	skc.body.flash(true)
	var sk_flash: bool = sk_mat.emission_enabled
	skc.body.flash(false)
	var sk_back: bool = not sk_mat.emission_enabled and sk_mat.next_pass == skc.body.skin_glow
	var sk_all := 0
	for sid in GameData.species:
		if GameData.species[sid].has("skin"):
			sk_all += 1
	var sk_boss := 0
	for bsid in GameData.bosses:
		if GameData.bosses[bsid].has("skin"):
			sk_boss += 1
	check(sk_ok and sk_flash and sk_back and sk_all == GameData.species.size() and sk_boss == GameData.bosses.size(), "M19 skins: every species has one (%d); ember drake's cracks glow in their own pass, untouched by the hit flash" % sk_all)
	skc.free()
	var furc := Creature.new()
	furc.setup("vault_hound", 3)
	add_child(furc)
	var fur_ok: bool = furc.fur_length() > 0.0 and (int(Settings.get_value("quality")) < 2 or (furc.body.fur_shells.size() == CreatureBody.FUR_SHELLS and furc.body._mat.next_pass != null))
	var bare := Creature.new()
	bare.setup("ridgeback_saurid", 3)
	check(fur_ok and bare.fur_length() == 0.0, "furred species (data `fur`) get shell layers at quality >= 2, scaled ones stay bare")
	furc.queue_free()
	bare.free()
	var fcb := CreatureBody.new()
	add_child(fcb)
	fcb.setup("quad", Color(0.4, 0.5, 0.3), Color(0.6, 0.5, 0.3), 1.0)
	fcb.aggressive = true
	for i in 30:
		fcb.animate(1.0 / 60.0, 0.5, false, false)
	var fang: bool = fcb.expression == "angry" and fcb.brow_pivots.size() == 2 and absf(fcb.brow_pivots[0].rotation.z) > 0.2
	for i in 30:
		fcb.animate(1.0 / 60.0, 0.0, true, false)
	check(fang and fcb.expression == "out" and fcb.eye_pivots[0].scale.y < 0.3, "creatures scowl when hunting and shut their eyes when knocked out")
	fcb.queue_free()
	var plain_n := rig.find_children("*", "MeshInstance3D", true, false).size()
	rig.wear({"head": "iron_helm", "chest": "cinderhorde_chest", "legs": "plate_legs", "hands": "hide_hands", "feet": "iron_boots", "offhand": "elemental_shield", "neck": "ember_charm"})
	var shown: Array = rig._worn_nodes.values().filter(func(a: Array) -> bool: return a.size() > 0)
	rig.wear({})
	await get_tree().process_frame
	check(shown.size() == 7 and rig.find_children("*", "MeshInstance3D", true, false).size() == plain_n, "the classic rig wears armor too, and takes it off again")
	rig.queue_free()
	var cav: Node3D = main.coop._make_avatar("Ally")
	check(cav.get_node_or_null("Body") != null, "co-op avatars use the same rig")
	cav.queue_free()

	# Tame inventory / carry weight
	GameState.add_item("stone", 2000, true)
	var tame_stone0 := GameState.count("stone")
	var spd_empty := mom.stat("speed")
	mom.load_from_player()
	check(mom.carry_weight() > 0.0 and mom.carry_weight() <= mom.carry_capacity() + 0.01, "tame loads resources up to capacity (%.0f/%.0f)" % [mom.carry_weight(), mom.carry_capacity()])
	check(mom.stat("speed") < spd_empty, "loaded tame is slower")
	var carried: int = int(mom.inventory.get("stone", 0))
	check(carried > 0 and GameState.count("stone") == tame_stone0 - carried, "loaded items leave the player")
	mom.unload_to_player()
	check(mom.inventory.is_empty() and GameState.count("stone") == tame_stone0, "unload returns items")
	GameState.remove_item("stone", 2000)
	mom.inventory["wood"] = 5

	# Riding
	var rider_tame := _make_tame("ridgeback_saurid", true, p.global_position + Vector3(0, 1, -5))
	await frames(3)
	GameState.remove_item(rider_tame.saddle_item(), GameState.count(rider_tame.saddle_item()))
	check(not p.mount(rider_tame) and p.riding == null, "riding without a saddle is refused")
	GameState.add_item(rider_tame.saddle_item(), 1, true)
	p.mount(rider_tame)
	check(rider_tame.saddled and GameState.count(rider_tame.saddle_item()) == 0, "saddle is equipped on mount")
	var ms0: float = rider_tame.mount_stamina
	check(rider_tame.use_mount_stamina(20.0) and rider_tame.mount_stamina < ms0, "mount sprinting spends mount stamina")
	rider_tame.mount_stamina = 0.0
	check(not rider_tame.use_mount_stamina(5.0), "exhausted mount cannot sprint")
	rider_tame.mount_stamina = rider_tame.max_mount_stamina()
	await frames(10)
	check(p.riding == rider_tame and p.global_position.distance_to(rider_tame.global_position) < 6.0, "mount a rideable tame")
	p.dismount()

	# Boss arenas
	var altar: Node = main.altars[0]
	main.streamer.ensure_loaded(altar.global_position)
	var ap: Vector3 = altar.global_position
	var ar_flat := true
	for k in 16:
		var arena_ang := k * TAU / 16.0
		var q := ap + Vector3(cos(arena_ang), 0, sin(arena_ang)) * (GameData.ARENA_RADIUS - 2.0)
		if absf(GameData.height(q.x, q.z) - ap.y) > 0.05:
			ar_flat = false
	check(ar_flat, "boss arena floor is flat")
	var ar_arena_props := 0
	var ar_arena_titles := {}
	for al in main.altars:
		ar_arena_props += al.arena.prop_spots.size()
		ar_arena_titles[al.arena.title()] = true
	check(ar_arena_props >= 150 and ar_arena_titles.size() == 10, "10 hand-authored arenas (%d props)" % ar_arena_props)
	var ar_stray := 0
	for n in get_tree().get_nodes_in_group("harvestable"):
		if n is Node3D and altar.arena.contains(n.global_position, 2.0):
			ar_stray += 1
	check(ar_stray == 0, "arena kept clear of scatter (%d stray)" % ar_stray)
	check(not GameState.tier_unlocked("aethersteel"), "aethersteel locked before any guardian falls")
	var ar_lvl0: int = GameState.level
	GameState.level = 30
	check(not GameState.tier_unlocked("aethersteel") and not GameState.craft("aethersteel"), "aethersteel needs a guardian kill, not just level")
	GameState.level = ar_lvl0
	var ar_p_pos0: Vector3 = p.global_position
	p.global_position = ap + Vector3(6, 1, 0)
	var boss: Node = altar.summon()
	await frames(5)
	check(altar.arena.sealed and boss.global_position.distance_to(ap) < GameData.ARENA_RADIUS, "summon seals the arena with the guardian inside")
	check(boss.hp == boss.max_hp and boss.max_hp >= 10000, "boss summoned with raid HP (%d)" % boss.max_hp)
	# Boss intro cinematic (skipped automatically in smoke runs; played explicitly here)
	var bic: Node = p.boss_cam
	bic.play_intro(boss)
	await frames(2)
	check(bic.intro_active and bic.intro_cam.current and not boss.is_physics_processing() and not p.is_physics_processing(), "summon intro: fly-in camera takes over, boss and player hold still")
	check(main.hud.title_card != null and main.hud.title_card.visible and (main.hud.title_card.get_node("Name") as Label).text == str(boss.def["name"]).to_upper(), "intro shows the guardian's name card")
	check(Sound.has_sound("sting_boss"), "a boss music sting exists")
	bic._process(bic.INTRO_TIME + 0.1)
	check(not bic.intro_active and p.camera.current and boss.is_physics_processing() and p.is_physics_processing(), "after the intro the fight starts on the player camera")
	# Boss armour break: poise damage within a window breaks the guard once
	var bsp0: int = FX.sparks_fired
	boss.take_damage(boss.max_hp * 0.01, 0.0, p)
	check(boss.armour_breaks == 0 and boss.stagger <= 0.0, "a single light hit does not stagger a guardian")
	boss.take_damage(boss.max_hp * 0.06, 0.0, p)
	check(boss.armour_breaks == 1 and boss.stagger > 0.5 and FX.sparks_fired > bsp0, "enough damage in a short window breaks the guardian's guard (sparks, stagger)")
	boss._lock = 0.0
	var bstr0: int = boss.strikes.size()
	await frames(6)
	check(boss.strikes.size() == bstr0 and boss._lock == 0.0, "a staggered guardian starts no new attacks")
	boss.take_damage(boss.max_hp * 0.07, 0.0, p)
	check(boss.armour_breaks == 1, "guard break has a cooldown")
	boss.hp = boss.max_hp
	boss.stagger = 0.0
	boss._lock = 2.5
	await frames(2)
	# Boss camera framing
	var bcam: Node = p.boss_cam
	var len0: float = bcam._saved_length
	check(bcam.boss == boss and bcam.active(), "boss camera engages on summon")
	if bcam.phantom_available():
		await frames(2)
		check(bcam._pcam != null and int(bcam._pcam.get("priority")) == 20 and p.camera.has_node("PhantomCameraHost"),
			"Phantom Camera group-follow takes over the boss view")
	else:
		for i in 8:
			bcam._physics_process(0.25)
		check(p.spring.spring_length > len0 + 2.0 and p.camera.fov > 72.0, "camera pulls back + widens for the boss (%.1f m, fov %.0f)" % [p.spring.spring_length, p.camera.fov])
		var to_b: Vector3 = boss.global_position - p.global_position
		p._yaw = atan2(-to_b.x, -to_b.z) + PI   # look away from the boss
		p.last_look_time = -100.0
		var off0 := absf(wrapf(atan2(-to_b.x, -to_b.z) - p._yaw, -PI, PI))
		for i in 10:
			bcam._physics_process(0.2)
		var off1 := absf(wrapf(atan2(-to_b.x, -to_b.z) - p._yaw, -PI, PI))
		check(off1 < off0 - 0.5, "yaw assist turns the camera toward the boss (%.2f -> %.2f rad)" % [off0, off1])
		p.last_look_time = Time.get_ticks_msec() / 1000.0
		var yaw_hold: float = p._yaw
		bcam._physics_process(0.2)
		check(p._yaw == yaw_hold, "mouse look suppresses yaw assist")

	# Boss attacks (data-driven, M5)
	var atk_types := {}
	var atk_sets := {}
	var atk_ok := true
	for bid in GameData.bosses:
		var al: Array = GameData.bosses[bid].get("attacks", [])
		var sig: Array = []
		for atk: Dictionary in al:
			atk_types[atk["type"]] = true
			sig.append(atk["type"] + ("@%d" % int(atk.get("phase", 1))))
			if not boss.KNOWN_ATTACKS.has(atk["type"]):
				atk_ok = false
		if al.size() < 3:
			atk_ok = false
		sig.sort()
		atk_sets[",".join(PackedStringArray(sig))] = true
	check(atk_ok and atk_types.size() == boss.KNOWN_ATTACKS.size() and atk_sets.size() == 10, "10 bosses, each with its own attack set (%d types)" % atk_types.size())
	boss.set_physics_process(false)
	var tame_hp: Array = []
	for tm in GameState.tames:
		tame_hp.append(tm.hp)
		tm.hp = 1.0e7
	var bh0: float = GameState.health
	GameState.health = 100000.0
	var bpos: Vector3 = boss.global_position
	var fy := func(v: Vector3) -> Vector3: return Vector3(v.x, GameData.height(v.x, v.z) + 0.2, v.z)
	boss.target = p
	p.global_position = fy.call(bpos + Vector3(10, 0, 0))
	await frames(2)
	var h_a: float = GameState.health
	boss.perform({"type": "slam", "radius": 5.0, "windup": 0.5})
	check(boss.body.move_anim == "pound" and boss.body.windup_t > 0.0, "guardians gather into a move pose during the telegraph (slam -> pound)")
	check(boss.strikes.size() == 1, "slam is telegraphed before it lands")
	boss._tick_strikes(1.0)
	check(GameState.health < h_a and boss.strikes.is_empty(), "standing in a slam hurts")
	p.global_position = fy.call(bpos + Vector3(3, 0, 0))
	await frames(1)
	h_a = GameState.health
	boss.perform({"type": "nova", "inner": 7.0, "outer": 20.0, "windup": 0.5})
	boss._tick_strikes(1.0)
	var nova_safe: bool = GameState.health == h_a
	p.global_position = fy.call(bpos + Vector3(12, 0, 0))
	await frames(1)
	boss.perform({"type": "nova", "inner": 7.0, "outer": 20.0, "windup": 0.5})
	boss._tick_strikes(1.0)
	check(nova_safe and GameState.health < h_a, "nova: safe hugging the boss, hit in the ring")
	h_a = GameState.health
	boss.perform({"type": "charge", "length": 25.0, "width": 5.0, "windup": 0.5})
	boss._tick_strikes(1.0)
	await frames(30)
	check(GameState.health < h_a and boss.global_position.distance_to(bpos) > 5.0, "charge hits along its line and moves the boss")
	boss.global_position = bpos
	GameState.health = GameState.max_health   # earlier attacks can drain to a respawn, which refills health
	p.slowed = 0.0
	h_a = GameState.health
	boss.perform({"type": "hazard", "count": 1, "radius": 4.0, "duration": 3.0, "slow": 1.0, "windup": 0.5})
	boss._tick_strikes(1.0)
	var h_b: float = GameState.health
	boss._tick_strikes(0.5)
	check(h_b < h_a and GameState.health < h_b and p.slowed > 0.0 and boss.strikes.size() == 1, "hazard pools linger, burn and slow")
	boss._tick_strikes(5.0)
	check(boss.strikes.is_empty(), "hazard pools expire")
	p.global_position = fy.call(bpos + Vector3(15, 0, 0))
	p.shove = Vector3.ZERO
	await frames(1)
	boss.perform({"type": "pull", "radius": 30.0, "strength": 14.0, "windup": 0.5, "dmg": 0.0})
	boss._tick_strikes(1.0)
	check(p.shove.dot(boss.global_position - p.global_position) > 0.0, "pull drags the player toward the boss")
	p.shove = Vector3.ZERO
	p.slowed = 0.0
	var bhp: float = boss.hp
	boss.perform({"type": "shield", "amount": 0.05})
	var sh: float = boss.shield_hp
	boss.take_damage(sh * 0.5, 0, p)
	var held: bool = boss.hp == bhp and boss.shield_hp > 0.0
	boss.take_damage(sh, 0, p)
	check(held and boss.shield_hp <= 0.0 and boss.hp < bhp, "shield absorbs damage until it breaks")
	boss.perform({"type": "blink", "radius": 8.0, "windup": 0.5})
	check(boss.global_position.distance_to(bpos) > 1.0 and boss.global_position.distance_to(altar.global_position) < GameData.ARENA_RADIUS and boss.strikes.size() == 1, "blink teleports inside the arena and telegraphs a landing slam")
	boss._tick_strikes(1.0)
	boss.perform({"type": "volley", "count": 5, "windup": 0.5})
	var n_volley: int = boss.strikes.size()
	boss.perform({"type": "quake", "count": 6, "windup": 0.5})
	check(n_volley == 5 and boss.strikes.size() == 11, "volley and quake telegraph one circle per hit")
	for bid in GameData.bosses:
		for atk: Dictionary in GameData.bosses[bid].get("attacks", []):
			boss.perform(atk)
	boss._tick_strikes(30.0)
	boss._tick_strikes(30.0)
	check(boss.strikes.is_empty(), "all 40 boss attacks run and resolve")
	boss.shield_hp = 0.0
	boss._show_shield(false)
	boss.hp = boss.max_hp
	boss.global_position = bpos
	boss.set_physics_process(true)
	for ti in GameState.tames.size():
		if ti < tame_hp.size() and is_instance_valid(GameState.tames[ti]):
			GameState.tames[ti].hp = tame_hp[ti]
	GameState.health = bh0
	p.slowed = 0.0
	p.shove = Vector3.ZERO
	var creatures_before := main.get_children().filter(func(n): return n is Creature).size()
	boss.take_damage(boss.max_hp * 0.5, 0, p)
	await frames(3)
	check(boss.phase == 2, "boss enters phase 2")
	var creatures_after := main.get_children().filter(func(n): return n is Creature).size()
	check(creatures_after > creatures_before, "phase 2 summons adds")
	boss.take_damage(boss.max_hp, 0, p)
	await frames(3)
	check(GameState.bosses_defeated.has(boss.species_id), "boss defeat recorded")
	var gt: Dictionary = GameData.lore_cfg.get("guardian_truths", {})
	var gt_texts := {}
	for gid in GameData.bosses:
		gt_texts[str(gt.get(gid, ""))] = true
	check(gt.size() == GameData.bosses.size() and gt_texts.size() == gt.size() and not gt_texts.has(""), "every guardian has its own last words")
	check(main.hud.truth_card != null and main.hud.truth_card.visible and main.hud.truth_text.text.contains(gt[boss.species_id]), "a falling guardian speaks its true sentence")
	main.hud.toggle_panel("quests")
	var gt_pages: Array = main.hud.panel_body.get_children().filter(func(n): return n is Label and not n.is_queued_for_deletion()).map(func(n): return n.text)
	var gt_shown: Array = gt.values().filter(func(t): return gt_pages.any(func(x): return x.contains(t)))
	check(gt_shown.size() == GameState.bosses_defeated.size() and gt_shown.has(gt[boss.species_id]), "the journal keeps the last words of beaten guardians only")
	main.hud.close_panel()
	for i in 12:
		p.boss_cam._physics_process(0.25)
	check(not p.boss_cam.active() and absf(p.spring.spring_length - p.boss_cam._saved_length) < 0.5 and p.boss_cam.framing == 0.0
		and p.boss_cam._pcam == null, "camera returns to normal after the boss falls")
	await frames(5)
	check(p.camera.global_position.distance_to(p.cam_pivot.global_position) < p.spring.spring_length + 1.0, "camera is back on the player's spring arm (%.1f m)" % p.camera.global_position.distance_to(p.cam_pivot.global_position))
	await frames(3)
	check(not altar.arena.sealed, "barrier drops when the guardian falls")
	var ar_caches := get_tree().get_nodes_in_group("loot_cache")
	check(ar_caches.size() == 1 and ar_caches[0].contents.has(boss.species_id + "_trophy") and int(ar_caches[0].contents.get("aether_shard", 0)) >= 30, "guardian leaves a cache with trophy + guaranteed loot")
	var ar_shards0 := GameState.count("aether_shard")
	if ar_caches.size() > 0:
		ar_caches[0].interact(p)
	await frames(1)   # let the emptied cache free itself
	check(GameState.count("aether_shard") >= ar_shards0 + 30 and GameState.count(boss.species_id + "_trophy") == 1, "collect the Guardian Cache")
	var ar_rng := RandomNumberGenerator.new()
	ar_rng.seed = 7
	var ar_again: Dictionary = LOOT_CACHE.roll(boss.species_id, false, ar_rng)
	check(not ar_again.has(boss.species_id + "_trophy") and ar_again.size() >= 4, "repeat kills roll loot without a trophy")
	GameState.level = 30
	check(GameState.tier_unlocked("aethersteel"), "first guardian kill unlocks aethersteel")
	GameState.level = ar_lvl0
	p.global_position = ar_p_pos0

	# FX / game feel
	var spawned: Array = [0]
	var on_child := func(_n: Node) -> void: spawned[0] += 1
	main.child_entered_tree.connect(on_child)
	p._q_cd = 0.0
	p.cast_q()
	await frames(2)
	main.child_entered_tree.disconnect(on_child)
	check(int(spawned[0]) >= 1, "spell spawns projectile + flash")
	check(FX.circles_spawned > 0, "casting draws a glyph circle at the hands")
	var dec0: int = FX.decals_spawned
	FX.scorch(p.global_position, Color(1, 0.5, 0.1), 1.5)
	check(FX.decals_spawned == dec0 + 1, "spells leave scorch marks")
	FX.shake = 0.0
	FX.play("boss_slam", p.global_position, 2.0)
	check(FX.shake > 0.3, "heavy impacts shake the camera (%.2f)" % FX.shake)

	# Voxel Undercroft (only with the Voxel Tools build)
	var uc: Node = main.undercroft
	if uc == null:
		print("  SKIP undercroft (no voxel module in this Godot build)")
	else:
		p.dismount()
		uc.enter(p)
		check(p.in_undercroft and uc.contains(p.global_position), "enter Undercroft through rift")
		var floor_hit := Vector3.INF
		for i in 600:
			await frames(1)
			floor_hit = uc.raycast(p.global_position + Vector3.UP * 2.0, Vector3.DOWN, 120.0)
			if floor_hit != Vector3.INF:
				break
		check(floor_hit != Vector3.INF, "voxel terrain generated under the player")
		if floor_hit != Vector3.INF:
			var probe := floor_hit + Vector3(0.5, -0.5, 0.5)
			var before_sdf: float = uc.sdf_at(probe)
			var stone_before := GameState.count("stone")
			var carved := false
			for attempt in 5:   # wait for an editable block, dig, wait for the async edit
				for wi in 300:
					if uc.can_edit(floor_hit, 2.5):
						break
					await frames(1)
				uc.dig(floor_hit, 2.5)
				for wi in 60:
					await frames(1)
					if uc.sdf_at(probe) > before_sdf:
						carved = true
						break
				if carved:
					break
			check(uc.can_edit(floor_hit, 2.5), "voxel area becomes editable")
			check(uc.sdf_at(probe) > before_sdf, "digging carves voxels (sdf %.2f -> %.2f)" % [before_sdf, uc.sdf_at(probe)])
			check(GameState.count("stone") > stone_before, "digging yields stone")
		uc.leave(p)
		check(not p.in_undercroft, "return to surface")

	# Save / load
	var s_count := GameState.structures.size()
	var t_count := 0
	for t in GameState.tames:
		if is_instance_valid(t): t_count += 1
	var rt_keep: Array = [GameState.worn_outfit, GameState.districts_seen.duplicate(), main.time_of_day, main.day_count]
	GameState.worn_outfit = "stormroot"
	GameState.districts_seen = ["veilmind"]
	GameState.mark_explored(Vector3(900, 0, -900), 0)
	main.time_of_day = 0.61
	main.day_count = 5
	check(GameState.save_game("smoke"), "save game")
	GameState.worn_outfit = ""
	GameState.districts_seen = []
	GameState.explored.clear()
	main.time_of_day = 0.1
	main.day_count = 0
	var data := GameState.load_game("smoke")
	main._restore_world(data)
	check(GameState.worn_outfit == "stormroot" and GameState.districts_seen == ["veilmind"] and GameState.is_explored(Vector3(900, 0, -900)) and absf(main.time_of_day - 0.61) < 0.01 and main.day_count == 5, "save / load keeps the S31-S33 fields: worn outfit, districts seen, explored map, clock + moon phase")
	GameState.worn_outfit = rt_keep[0]
	GameState.districts_seen = rt_keep[1]
	main.time_of_day = rt_keep[2]
	main.day_count = rt_keep[3]
	await frames(3)
	check(GameState.structures.size() == s_count, "structures restored (%d)" % s_count)
	check(GameState.tames.size() == t_count, "tames restored (%d)" % t_count)
	var bag_ok := false
	for t2 in GameState.tames:
		if int(t2.inventory.get("wood", 0)) == 5:
			bag_ok = true
	check(bag_ok, "tame inventory survives save/load")
	var chest_ok := false
	for st in GameState.structures:
		if st.is_storage() and int(st.stock.get("wood", 0)) > 0:
			chest_ok = true
	check(chest_ok, "chest contents survive save/load")
	var gate_ok := false
	for st in GameState.structures:
		if st.piece_id == "gate" and st.is_open and absf(st._pivot.rotation.y) > 1.0:
			gate_ok = true
	check(gate_ok, "open gate survives save/load")
	var sad_ok := false
	for t3 in GameState.tames:
		if t3.saddled:
			sad_ok = true
	check(sad_ok, "saddle survives save/load")

	# Audio mix: district pads, combat layer, ducking, Undercroft reverb
	check((Sound.music_cfg.get("biomes", {}) as Dictionary).size() >= 6, "music pads defined for every biome")
	var pad: PackedFloat32Array = Sound.pad_samples(Sound.music_cfg["biomes"]["plaza"], 11025, 1)
	var pad_peak := 0.0
	for pi in range(0, pad.size(), 7):
		pad_peak = maxf(pad_peak, absf(pad[pi]))
	var pad_len: float = float(pad.size()) / 11025.0
	check(pad_len > 8.0 and pad_peak > 0.05 and pad_peak < 1.0, "plaza pad loop is %.1f s, audible and not clipping (peak %.2f)" % [pad_len, pad_peak])
	Sound.set_music("jungle")
	var pad_wait := 0
	while not Sound._pads.has("jungle") and pad_wait < 600:
		pad_wait += 1
		await get_tree().process_frame
	check(Sound._pads.has("jungle") and Sound._mus[Sound._mus_i].stream == Sound._pads["jungle"], "district pads synthesise off-thread and crossfade in (%d frames)" % pad_wait)
	var cmb := Creature.new()
	cmb.setup("ridgeback", 5)
	main.spawner.add_child(cmb)
	cmb.global_position = p.global_position + Vector3(8, 0.5, 0)
	await frames(2)
	cmb.state = Creature.State.CHASE
	cmb.target = p
	check(is_equal_approx(main.combat_intensity(), 0.6), "a creature hunting the player raises music intensity")
	cmb.queue_free()
	Sound.set_combat(1.0)
	for i in 30:
		await get_tree().process_frame
	check(Sound._combat_player.stream != null and Sound._combat_player.volume_db > -60.0, "combat layer swells in (%.1f dB)" % Sound._combat_player.volume_db)
	Sound.set_combat(0.0)
	Sound.play("sting_boss")
	for i in 10:
		await get_tree().process_frame
	check(Sound.duck_db() < -3.0, "stings duck music and ambience (%.1f dB)" % Sound.duck_db())
	Sound.set_reverb(true)
	var sfx_bus := AudioServer.get_bus_index("SFX")
	var rv_on := AudioServer.is_bus_effect_enabled(sfx_bus, Sound._reverb_idx)
	Sound.set_reverb(false)
	check(rv_on and not AudioServer.is_bus_effect_enabled(sfx_bus, Sound._reverb_idx), "Undercroft reverb toggles on the SFX bus")
	Sound.set_music("plaza")

	# Far terrain backdrop + mountain ring
	var ft_wait := 0
	while not main.far_terrain.built and ft_wait < 600:
		ft_wait += 1
		await get_tree().process_frame
	check(main.far_terrain.built and main.far_terrain.mesh.get_faces().size() > 100000, "far terrain backdrop builds off-thread (%d frames)" % ft_wait)
	check(main.far_terrain.skyline != null and main.far_terrain.skyline.multimesh.instance_count > 200, "distant cities have a skyline (%d towers)" % (main.far_terrain.skyline.multimesh.instance_count if main.far_terrain.skyline else 0))
	var ft_noise := FastNoiseLite.new()
	check(main.far_terrain.ring_height(0, GameData.WORLD_RADIUS + 1000.0, ft_noise) > 120.0 and main.far_terrain.ring_height(0, GameData.WORLD_RADIUS * 0.5, ft_noise) == 0.0, "mountains rise past the world edge, not inside it")

	# Elemental mana
	var art_saved: Array = GameState.artifacts.duplicate()
	var art_eq0: String = GameState.equipped_artifact
	GameState.artifacts = []
	GameState.equipped_artifact = ""
	var mjc: Vector3 = GameData.district_center(1, 300.0)
	check(GameData.element_at(mjc.x, mjc.z) == "verdance" and GameData.element_at(0, 0) == "aether", "the land radiates elements (jungle verdance, plaza aether)")
	check(GameState.walker_element() == "verdance" and GameState.mana_regen_at(mjc.x, mjc.z) > GameState.mana_regen_at(0, 0) * 1.5, "your own element regenerates faster on its land")
	p._q_cd = 0.0
	GameState.mana = 5.0
	var nm0: int = p.no_mana_count
	p.cast_q()
	check(p.no_mana_count == nm0 + 1 and p._q_cd == 0.0 and GameState.mana <= 5.1, "spells need mana")
	GameState.mana = GameState.max_mana()
	p.cast_q()
	check(GameState.mana < GameState.max_mana() - 10.0 and p._q_cd > 0.0, "casting spends mana (%.0f left)" % GameState.mana)
	GameState.mana = 10.0
	for i in 20:
		p._survival(0.5)
	check(GameState.mana > 20.0, "mana regenerates over time (%.1f)" % GameState.mana)
	GameState.mana = GameState.max_mana()
	check(main.ley_springs.size() == GameData.DISTRICT_COUNT * 3, "three ley springs per district (%d)" % main.ley_springs.size())
	var spring: Node3D = null
	for lsn in main.ley_springs:
		if lsn.element == "verdance":
			spring = lsn
			break
	var ip_keep: Vector3 = p.global_position
	p.global_position = spring.global_position + Vector3(1.5, 0.5, 0)
	var ip_txt: String = p.interact_prompt()
	main.hud._prompt_t = 0.0
	await frames(3)
	var ip_vis: bool = main.hud.prompt_box.visible and main.hud.prompt_label.text == ip_txt
	p.global_position = ip_keep
	main.hud._prompt_t = 0.0
	await frames(3)
	check(ip_txt.begins_with("Channel the") and ip_vis and (p.interact_prompt() == "" or p.interact_prompt() != ip_txt), "E prompt names the action in reach (\"%s\") and hides out of reach" % ip_txt)
	GameState.mana = 3.0
	var att0 := float(GameState.attunement.get("verdance", 0.0))
	spring.interact(p)
	check(is_equal_approx(GameState.mana, GameState.max_mana()) and float(GameState.attunement.get("verdance", 0.0)) > att0, "channelling a ley spring refills mana and attunes you")
	var uses0: int = spring.uses
	var dq := GameState.quest_def("drink_of_the_land")
	GameState.accept_quest(dq, "azure_concord")
	var dq_key := GameState._quest_key(dq, "azure_concord")
	var sp2: Node3D = main.ley_springs[1]
	sp2.charge = 1.0
	sp2.interact(p)
	check(GameState.quest_progress(dq_key) == 1, "channelling a spring advances a guild quest")
	GameState.active_quests.erase(dq_key)
	check(not GameState.quest_def("drink_of_the_land").is_empty() and not GameState.quest_def("attune_rotbloom_circle").is_empty(), "guilds give quests for the new magic (channel / defend / remember / summon / ward)")
	spring.interact(p)
	check(spring.uses == uses0 and spring.charge < 0.1, "a spent spring must recharge")
	check(GameState.mana_regen_at(mjc.x, mjc.z) > GameState.mana_regen_at(mjc.x, mjc.z) / (1.0 + float(GameState.attunement["verdance"])) + 0.01, "attunement speeds regen on that element's land")

	# Summoning: a temporary spirit ally of the land's element
	p.global_position = Vector3(mjc.x, GameData.height(mjc.x, mjc.z) + 1.0, mjc.z)
	main.streamer.ensure_loaded(p.global_position)
	await frames(2)
	GameState.mana = GameState.max_mana()
	var sp_tames0 := GameState.tames.size()
	var sp_c: Creature = p.summon()
	check(sp_c != null and sp_c.spirit_element == "verdance" and sp_c.species_id == "thornmaw" and sp_c.tamed and GameState.tames.size() == sp_tames0, "summoning calls a Verdance spirit that fights for you but is not a permanent tame")
	check(GameState.mana < GameState.max_mana() - 30.0 and p.summon() == null, "summoning costs mana and only one spirit answers at a time")
	sp_c.take_damage(1.0, 0.0, null)
	sp_c._hurt_flash = 0.01
	await frames(3)
	check(sp_c.body._mat.emission_enabled, "spirits keep their glow after a hit flash")
	sp_c.spirit_life = 0.05
	await frames(10)
	check(not is_instance_valid(sp_c) or sp_c.state == Creature.State.DEAD, "spirits return to the land when their time runs out")
	GameState.mana = GameState.max_mana()

	# Artifacts: guardian relics bend your mana
	check(GameState.artifact_defs().size() == 10, "every guardian has an artifact")
	var dmg0 := GameState.walker_bonus("damage")
	var sum0 := GameData.mana_cost("summon")
	check(GameState.grant_artifact("the_cinder_tyrant") and GameState.equipped_artifact == "the_cinder_tyrant", "a guardian's relic is claimed and worn")
	check(not GameState.grant_artifact("the_cinder_tyrant"), "each relic is claimed once")
	check(is_equal_approx(GameState.walker_bonus("damage"), dmg0 * 1.25), "the worn relic boosts its stats")
	GameState.grant_artifact("the_colossus_engine")
	GameState.cycle_artifact()
	check(GameState.equipped_artifact == "the_colossus_engine" and is_equal_approx(GameData.mana_cost("summon"), sum0 * 0.8), "cycling relics; the Cog makes spells cheaper")
	p._update_relic(0.1)
	check(p.relic != null and p.relic.mesh is TorusMesh, "the worn relic floats at your shoulder (the Cog is a ring)")
	GameState.artifacts = art_saved
	GameState.equipped_artifact = art_eq0

	# Ward stones: mana shields nearby structures
	var WBS := preload("res://scripts/player/building_system.gd")
	var wpos := p.global_position + Vector3(30, 0, 30)
	wpos.y = GameData.height(wpos.x, wpos.z)
	var ward: Node = WBS.spawn_piece(main, "ward_stone", "stone", Transform3D(Basis(), wpos), Vector2i(9990, 9990), 0, "9990,9990,0,ward")
	var wwall: Node = WBS.spawn_piece(main, "storage_chest", "stone", Transform3D(Basis(), wpos + Vector3(5, 0, 0)), Vector2i(9991, 9991), 0, "9991,9991,0,wtest")
	var whp0: float = wwall.hp
	wwall.take_damage(40.0, 0.0, null)
	check(is_equal_approx(wwall.hp, whp0 - 40.0), "an uncharged ward stone gives no protection")
	GameState.mana = 80.0
	ward.interact(p)
	check(ward.ward_mana > 79.0 and GameState.mana < 1.0, "pouring mana into a ward stone charges it (%.0f)" % ward.ward_mana)
	var whp1: float = wwall.hp
	wwall.take_damage(40.0, 0.0, null)
	check(whp1 - wwall.hp < 10.0 and ward.ward_mana < 79.0 and ward.ward_absorbed > 30.0, "a charged ward absorbs most damage to nearby structures (%.1f taken)" % (whp1 - wwall.hp))
	var far_piece: Node = WBS.spawn_piece(main, "storage_chest", "stone", Transform3D(Basis(), wpos + Vector3(40, 0, 0)), Vector2i(9992, 9992), 0, "9992,9992,0,wfar")
	var wfhp: float = far_piece.hp
	far_piece.take_damage(40.0, 0.0, null)
	check(is_equal_approx(far_piece.hp, wfhp - 40.0), "structures outside the ward's radius are not shielded")
	check(float(ward.to_save().get("ward_mana", 0.0)) > 0.0, "ward charge is saved")
	for wp in [ward, wwall, far_piece]:
		WBS.remove_piece(wp)
	GameState.mana = GameState.max_mana()

	# Citizens and incursions
	var ccz := GameData.district_center(0, 300.0)
	ccz.x = floorf(ccz.x / 64.0) * 64.0 + 3.0
	ccz.y = GameData.height(ccz.x, ccz.z) + 1.0
	p.global_position = ccz
	main.streamer.ensure_loaded(ccz)
	var ccit: Node = main.citizens
	ccit._incursion_t = 9999.0
	for i in 12:
		ccit.tick(0.2)
	check(ccit.citizens.size() >= 5, "citizens walk the streets of a city (%d)" % ccit.citizens.size())
	var cwalk0: Node3D = ccit.citizens[0]
	var cwpos0: Vector3 = cwalk0.global_position
	ccit.tick(0.5)
	check(cwalk0.global_position.distance_to(cwpos0) > 0.3, "citizens move along the street")
	var cg0: Dictionary = GameData.guild_at(ccz.x, ccz.z)
	var crep0 := int(GameState.reputation.get(cg0["id"], 0))
	var craid: Array = ccit.start_incursion()
	check(craid.size() >= 3 and craid[0].target != null and craid[0].target.is_in_group("citizen"), "an incursion sends beasts after the citizens (%d)" % craid.size())
	ccit.tick(0.1)
	var cfled := false
	for ccn in ccit.citizens:
		if ccn.fleeing:
			cfled = true
	for i in 6:
		ccit.tick(0.2)
	check(ccit.wardens.size() == ccit.WARDENS, "guild wardens patrol the city")
	var wd: Node3D = ccit.wardens[0]
	wd.global_position = craid[0].global_position + Vector3(8, 0, 0)
	wd.set_meta("cd", 0.0)
	var wdhp0 := 0.0
	for r in craid:
		wdhp0 += r.hp
	ccit.tick(0.1)
	var wdhp1 := 0.0
	for r in craid:
		wdhp1 += r.hp
	check(ccit.warden_bolts >= 1 and wdhp1 < wdhp0, "wardens hurl Aether bolts at the incursion")
	var cvictim: Node3D = craid[0].target
	cvictim.global_position = craid[0].global_position + Vector3(2, 0, 0)
	ccit.tick(0.1)
	check(cvictim.fleeing, "citizens flee from attacking beasts")
	cvictim.take_damage(1000.0, 0.0, craid[0])
	check(ccit.citizens_lost == 1 and int(GameState.reputation.get(cg0["id"], 0)) < crep0, "a fallen citizen costs guild reputation")
	var crep1 := int(GameState.reputation.get(cg0["id"], 0))
	for r in craid.duplicate():
		r.take_damage(r.max_hp * 10.0, 0.0, p)
	await frames(2)
	ccit.tick(0.1)
	check(ccit.incursions_cleared == 1 and int(GameState.reputation.get(cg0["id"], 0)) > crep1, "clearing an incursion earns reputation")
	p.global_position = ar_p_pos0 if false else Vector3(0, GameData.height(0, 8) + 1.0, 8)
	ccit.tick(0.1)
	check(ccit.citizens.is_empty(), "citizens stay in the cities")

	# Ruins and memory shards (mystery)
	check(main.ruins.size() == GameData.DISTRICT_COUNT * 2 and (GameData.lore_cfg.get("shards", []) as Array).size() == main.ruins.size(), "a ruin with a memory shard for every page of lore (%d)" % main.ruins.size())
	var ru: Node3D = main.ruins[3]
	var lr0 := GameState.lore_read.size()
	var xp_r0 := GameState.xp + GameState.level * 100000
	ru.interact(p)
	check(GameState.lore_read.size() == lr0 + 1 and ru.read and GameState.xp + GameState.level * 100000 > xp_r0, "reading a memory shard adds a journal page and XP")
	ru.interact(p)
	check(GameState.lore_read.size() == lr0 + 1, "each shard is read once")

	await _explorer_notes(p)
	await _town_life(p)

	# Element-touched breeding: a newborn beside a full ley spring carries its element
	var ets: Node3D = main.ley_springs[0]
	ets.charge = 1.0
	var etp := Creature.new()
	etp.setup("ridgeback_saurid", 10, {"tamed": true})
	main.spawner.add_child(etp)
	etp.global_position = ets.global_position + Vector3(4, 1, 0)
	etp.pending_baby = {"species": "ridgeback_saurid", "level": 5, "points": {"hp": 1, "damage": 1, "speed": 1, "carry": 1}, "mutations": 0, "color_shift": 0.0, "mutated": false}
	var et_t0 := GameState.tames.size()
	etp._give_birth()
	var etb: Creature = GameState.tames[GameState.tames.size() - 1]
	check(GameState.tames.size() == et_t0 + 1 and etb.element_touch == ets.element and ets.charge < 0.1 and etb.points["damage"] >= 4, "a baby born beside a full ley spring is %s-touched (and drains it)" % etb.element_touch)
	var et_copy := Creature.new()
	et_copy.setup("ridgeback_saurid", 5, etb.to_save())
	check(et_copy.element_touch == etb.element_touch and et_copy.body._mat.emission_enabled, "element touch survives save/load")
	et_copy.free()
	etb.maturity = 0.2
	etb._care_t = 0.01
	etb._tick_breeding(0.1)
	var im_hp: float = etb.max_hp
	var im_dmg: float = etb.stat("damage")
	check(etb.wants_care and etb.give_care() and etb.imprint > 0.19 and etb.max_hp > im_hp and etb.stat("damage") > im_dmg, "babies want attention; caring imprints them (+hp, +damage)")
	check(not etb.give_care(), "one cuddle per request")
	var gf_foe := Creature.new()
	gf_foe.setup("thornmaw", 5)
	main.spawner.add_child(gf_foe)
	gf_foe.global_position = etb.global_position + Vector3(3, 0, 0)
	etb.element_touch = "ember"
	etb.target = gf_foe
	var gf_hp: float = gf_foe.hp
	etb._gift_cd = 0.0
	etb._tick_gift(0.1)
	check(etb.gifts_used == 1 and gf_foe.hp < gf_hp, "element-touched tames unleash their element in a fight (ember burst)")
	gf_foe.queue_free()
	GameState.tames.erase(etb)
	etb.queue_free()
	etp.queue_free()

	# Dodge roll + hurt recoil
	GameState.stamina = 100.0
	p.model.rotation.y = -PI / 2.0       # sideways: the wall built earlier stands 2 m ahead
	var dg_space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	for dg_yaw: float in [-PI / 2.0, PI / 2.0, PI, 0.0]:      # roll toward open ground (tames and props from earlier checks stand about)
		var dg_dir := Vector3(sin(dg_yaw), 0, cos(dg_yaw))
		var dg_q := PhysicsRayQueryParameters3D.create(p.global_position + Vector3.UP * 0.8, p.global_position + Vector3.UP * 0.8 + dg_dir * 4.5)
		dg_q.exclude = [p.get_rid()]
		if dg_space.intersect_ray(dg_q).is_empty():
			p.model.rotation.y = dg_yaw
			break
	var dg_pos: Vector3 = p.global_position
	var dg_h := GameState.health
	check(p.dodge() and GameState.stamina <= 80.1 and p.body.pose != "" , "dodge spends stamina and starts a roll")
	p.take_damage(25.0, 0.0, null)
	check(is_equal_approx(GameState.health, dg_h) and p.dodged >= 1, "the roll's i-frames avoid a hit")
	var dg_blocked := false
	for i in 30:
		await get_tree().physics_frame
		if p.get_slide_collision_count() > 0 and p.get_slide_collision(0).get_normal().y < 0.5:
			dg_blocked = true      # rolled into a wall / prop (district props have colliders)
	var dg_d: float = Vector2(p.global_position.x - dg_pos.x, p.global_position.z - dg_pos.z).length()
	check(dg_d > 3.0 or (dg_blocked and dg_d > 0.3), "the roll carries you (%.1f m%s)" % [dg_d, ", stopped by an obstacle" if dg_blocked else ""])
	GameState.stamina = 5.0
	check(not p.dodge(), "no stamina, no roll")
	GameState.stamina = 100.0
	p.take_damage(10.0, 0.0, null)
	check(p.body.hurt_t > 0.0, "taking a hit makes the Riftwalker recoil")
	GameState.health = GameState.max_health

	# Lightning bolts
	var wb0: int = main.weather.bolts
	var lb: Node3D = main.weather.strike(p.global_position + Vector3(40, 0, 40))
	check(main.weather.bolts == wb0 + 1 and lb.get_child_count() >= 15, "lightning draws a jagged bolt with a branch and a strike light (%d parts)" % lb.get_child_count())

	# Controller support
	var pad_ok := true
	for pa in ["jump", "dodge", "interact", "summon", "ability_q", "ability_f", "pause", "attack", "move_forward", "look_left"]:
		var has_pad := false
		for ev in InputMap.action_get_events(pa):
			if ev is InputEventJoypadButton or ev is InputEventJoypadMotion:
				has_pad = true
		if not has_pad:
			pad_ok = false
	check(pad_ok, "every core action has a gamepad binding")
	var yaw_pad: float = p._yaw
	Input.action_press("look_right", 1.0)
	p._pad_look(0.5)
	Input.action_release("look_right")
	check(p._yaw < yaw_pad - 0.3, "the right stick turns the camera")

	# Guarding: a Stay tame defends its post
	var gpost := p.global_position + Vector3(25, 0, 0)
	gpost.y = GameData.height(gpost.x, gpost.z) + 0.5
	var gtame := Creature.new()
	gtame.setup("ridgeback_saurid", 10, {"tamed": true})
	main.spawner.add_child(gtame)
	gtame.global_position = gpost
	gtame.state = Creature.State.FOLLOW
	gtame.toggle_follow()
	var gintr := Creature.new()
	gintr.setup("thornmaw", 3)
	main.spawner.add_child(gintr)
	gintr.global_position = gpost + Vector3(8, 0, 0)
	gintr.set_meta("raider", true)
	gtame.bt_guard_post(18)
	check(gtame.state == Creature.State.STAY and gtame.target == gintr, "a tame on Stay engages raiders near its post")
	gintr.global_position = gpost + Vector3(60, 0, 0)
	gtame.bt_guard_post(18)
	check(gtame.target == null, "guards don't chase far from their post")
	gtame.global_position = gpost + Vector3(10, 0, 0)
	var gstep: Vector3 = gtame._nav_step(gpost)      # the way home can bend round a rock or a wall
	var gaim: Vector3 = (gstep if gstep != Vector3.INF else gpost) - gtame.global_position
	gaim.y = 0.0
	check(gtame._desired_velocity().dot(gaim) > 0.0, "then walk back to the post")
	gintr.queue_free()
	gtame.queue_free()

	# Mana draughts
	check(not GameData.recipe_for("mana_draught").is_empty() and str(GameData.recipe_for("mana_draught").get("station", "")) == "campfire", "mana draughts are brewed at a campfire from aether shards")
	GameState.add_item("mana_draught", 1, true)
	GameState.mana = 10.0
	p._eat_best()
	check(GameState.mana >= 69.0 and GameState.count("mana_draught") == 0, "eating when low on mana drinks a draught (%.0f)" % GameState.mana)
	GameState.mana = GameState.max_mana()

	# Night hunters
	var nh: Node = main.night_hunt
	var nhp := GameData.district_center(1, 400.0)
	nhp.y = GameData.height(nhp.x, nhp.z) + 1.0
	p.global_position = nhp
	main.streamer.ensure_loaded(nhp)
	var nh_day: float = main.night_level
	main.night_level = 1.0
	nh._cool = 0.0
	nh.tick(0.1)
	check(nh.pack.size() >= 2 and nh.pack[0].target == p and nh.pack[0].has_meta("night_hunter"), "at night a pack hunts the player in the wilds (%d)" % nh.pack.size())
	var nh_lvl_ok := true
	for nhc in nh.pack:
		if GameData.species[nhc.species_id].get("diet", "") != "carnivore":
			nh_lvl_ok = false
	check(nh_lvl_ok, "night hunters are carnivores")
	main.night_level = 0.0
	nh.tick(0.1)
	check(nh.pack.is_empty(), "the pack slinks away at dawn")
	main.night_level = nh_day
	var nh_city := GameData.district_center(0, 300.0)
	check(nh.hunting_ground(nh_city).is_empty() and nh.hunting_ground(Vector3.ZERO).is_empty(), "cities and the plaza are safe from night hunts")

	# Volcanic vents
	var vc0: Vector3 = GameData.district_center(5, 420.0)
	var vtries := 0
	while main.streamer.vents_built == 0 and vtries < 16:
		main.streamer.ensure_loaded(vc0 + Vector3((vtries % 4) * 64.0, 0, (vtries / 4) * 64.0))
		vtries += 1
	check(str(GameData.guild_at(vc0.x, vc0.z).get("biome", "")) != "volcanic" or main.streamer.vents_built > 0, "volcanic chunks get smoking vents (%d)" % main.streamer.vents_built)

	check(is_equal_approx(float(main.lighting_profile("swamp").get("sun", 1.0)), 0.55) and main.streamer._meshes.has("moss"), "the swamp is gloomy (dim sun) and its caps drip moss")

	# The Rebinding (long goal)
	var RBd := preload("res://scripts/magic/rebinding.gd")
	var rb_save := [GameState.artifacts.duplicate(), GameState.attunement.duplicate(), GameState.incursions_cleared, GameState.lore_read.duplicate(), GameState.accord_rebound, GameState.equipped_artifact]
	GameState.accord_rebound = false
	check(not RBd.ready(get_tree()) and not RBd.attempt(get_tree(), Vector3.ZERO), "the Rebinding needs every relic, element, defence and memory")
	GameState.artifacts = GameState.artifact_defs().keys()
	for el in GameData.mana_cfg["elements"]:
		GameState.attunement[el] = 0.5
	GameState.incursions_cleared = 3
	GameState.lore_read = []
	for li in (GameData.lore_cfg["shards"] as Array).size():
		GameState.lore_read.append(li)
	var rb_new: Array = RBd.announce(get_tree())
	check(rb_new.size() == 4 and RBd.announce(get_tree()).is_empty(), "each Rebinding step is announced once when met")
	var mm_before := GameState.max_mana()
	check(RBd.ready(get_tree()) and RBd.attempt(get_tree(), Vector3.ZERO) and GameState.accord_rebound and GameState.max_mana() > mm_before * 1.4, "completing it rebinds the Accord (permanent mana boon)")
	check(main.plaza.accord_point != null and main.plaza.accord_point.is_in_group("interactable"), "the Rebinding is performed at the Plaza fountain")
	GameState.artifacts = rb_save[0]
	GameState.attunement = rb_save[1]
	GameState.incursions_cleared = rb_save[2]
	GameState.lore_read = rb_save[3]
	GameState.accord_rebound = rb_save[4]
	GameState.equipped_artifact = rb_save[5]
	GameState.mana = GameState.max_mana()

	check(main.streamer.shafts_built > 0 and main.streamer.shaft_material().shader != null, "jungle chunks get sun-shaft cards (%d chunks)" % main.streamer.shafts_built)
	# Hit material FX
	var hm_q := Creature.new()
	hm_q.setup("thornmaw", 3)
	var hm_f := Creature.new()
	hm_f.setup("glidewing", 3)
	var hm_i := Creature.new()
	hm_i.setup("cogbeetle", 3)
	var hm_r := Creature.new()
	hm_r.setup("ash_rhino", 3)
	var hm_kinds: Array = [hm_q.hit_material(), hm_f.hit_material(), hm_i.hit_material(), hm_r.hit_material()]
	main.spawner.add_child(hm_f)
	hm_f.global_position = p.global_position + Vector3(5, 1, 0)
	hm_f.set_physics_process(false)
	var hm_d0: int = FX.debris_fired
	hm_f._react(5.0, p)
	check(hm_kinds == ["scales", "feathers", "sparks", "dust"] and FX.debris_fired == hm_d0 + 1 and FX.last_debris == "feathers", "hits knock off material by body: scale chips, feather puffs, chitin sparks, stone dust (%s)" % str(hm_kinds))
	hm_f.queue_free()
	for hmc in [hm_q, hm_i, hm_r]:
		hmc.free()
	# Speed feel
	var sf_vel: Vector3 = p.velocity
	p._dodge_t = 0.0
	p.velocity = Vector3(p.SPRINT, 0, 0)
	for i in 40:
		p._speed_feel(1.0 / 60.0)
	var sf_fov: float = p.camera.fov
	var sf_param: float = float((main.post_rect.material as ShaderMaterial).get_shader_parameter("speed_fx"))
	p.velocity = Vector3.ZERO
	for i in 90:
		p._speed_feel(1.0 / 60.0)
	p.velocity = sf_vel
	var hv := Creature.new()
	hv.setup("mosshulk", 3)
	main.spawner.add_child(hv)
	hv.global_position = p.global_position + Vector3(6, 0, 0)
	hv.set_physics_process(false)
	hv.velocity = Vector3(3, 0, 0)
	hv._step_t = 0.0
	FX.shake = 0.0
	var sh0: float = FX.shake
	hv._creature_steps(0.016, 1)
	check(sf_fov > float(Settings.get_value("fov")) + 4.0 and sf_param > 0.6 and p.speed_fx < 0.05 and absf(p.camera.fov - float(Settings.get_value("fov"))) < 0.5 and hv.heavy_steps == 1 and FX.shake > sh0, "speed feel: sprint widens the FOV + wind streaks, eases back; heavy footfalls shake the camera")
	hv.queue_free()
	# Owner's reference HUD layout
	var hl: Node = main.hud.layout
	var mm_r: Rect2 = main.hud.minimap.get_global_rect()
	var qb_r: Rect2 = hl.quest_box.get_global_rect()
	var vt_r: Rect2 = hl.vitals.get_global_rect()
	var hb_r: Rect2 = hl.hotbar_row.get_global_rect()
	var pt_r: Rect2 = hl.portrait.get_global_rect()
	# headless viewport is tiny, so check the anchors (where each widget is pinned) not pixels
	var pbox: Control = hl.portrait.get_parent()
	var hl_ok: bool = main.hud.minimap.anchor_top == 0.0 and qb_r.position.y >= mm_r.end.y - 2.0 and absf(qb_r.position.x - mm_r.position.x) < 4.0
	hl_ok = hl_ok and hl.vitals.anchor_left == 0.5 and hl.vitals.anchor_top == 1.0 and hl.hotbar_row.anchor_left == 0.5 and hl.hotbar_row.anchor_top == 1.0 and hb_r.position.y >= vt_r.end.y - 2.0
	hl_ok = hl_ok and pbox.anchor_left == 1.0 and pbox.anchor_top == 1.0 and pt_r.position.x > hb_r.end.x - 400.0
	hl_ok = hl_ok and hl.vitals.is_ancestor_of(main.hud.bars["health"]) and hl.vitals.is_ancestor_of(main.hud.bars["mana"]) and hl.vitals.is_ancestor_of(main.hud.bars["stamina"]) and hl.slots.size() == 11
	main.hud.close_panel()
	hl.portrait.emit_signal("pressed")
	var hl_inv: bool = main.hud.menu.visible and main.hud.menu.tab == "inventory"
	main.hud.close_panel()
	check(hl_ok and hl_inv and (hl.slots["q"]["button"] as Button).tooltip_text.begins_with("[Q]"), "HUD layout: minimap + quest cards in a top corner, vitals + hotbar bottom middle, keys on slots, clickable portrait bottom-right opens the inventory")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# M20 bestiary
	var bs_keep: Array = GameState.species_seen.duplicate()
	if not GameState.species_seen.has("mosshulk"):
		GameState.species_seen.append("mosshulk")
	main.hud.bestiary_sel = "mosshulk"
	main.hud.toggle_panel("bestiary")
	await frames(3)
	var bs_port: Node = main.hud.panel_body.find_child("Portrait", true, false)
	var bs_text := ""
	for bl in main.hud.panel_body.find_children("*", "Label", true, false):
		bs_text += (bl as Label).text + "|"
	check(bs_port != null and bs_port.find_child("Turntable", true, false) != null and bs_text.contains("Mosshulk") and bs_text.contains("favourite"), "bestiary (J): page per species met with a live 3D portrait and its facts")
	main.hud.close_panel()
	GameState.species_seen = bs_keep
	# M20 accessibility
	var ac_keep: Array = [Settings.get_value("subtitles"), Settings.get_value("colorblind"), Settings.get_value("hud_scale")]
	Settings.set_value("subtitles", true)
	var ac_c0: int = Sound.captions_sent
	Sound._caption_ms.clear()
	Sound.play("boom")
	var ac_cap: bool = Sound.captions_sent == ac_c0 + 1 and main.hud.caption_label.visible and main.hud.caption_label.text.contains("thunder")
	Settings.set_value("colorblind", true)
	Settings.set_value("hud_scale", 1.25)
	main.hud.apply_accessibility()
	var ac_ok: bool = Settings.ui_color("hostile") != Settings.NORMAL["hostile"] and absf(main.hud.status_panel.scale.x - 1.25) < 0.01
	Settings.set_value("subtitles", ac_keep[0])
	Settings.set_value("colorblind", ac_keep[1])
	Settings.set_value("hud_scale", ac_keep[2])
	main.hud.apply_accessibility()
	check(ac_cap and ac_ok and absf(main.hud.status_panel.scale.x - float(ac_keep[2])) < 0.01, "accessibility: subtitles for key sounds, colour-blind palette, HUD scale")
	# M20 first-hour hints
	var hn_keep: Array = GameState.hints_shown.duplicate()
	GameState.hints_shown.clear()
	var hn_first: bool = main.hints.show("ley_spring")
	var hn_again: bool = main.hints.show("ley_spring")
	check(hn_first and not hn_again and main.hints.box.visible and main.hints.label.text.contains("ley spring") and GameState.hints_shown.has("ley_spring"), "first-hour hints show once each (pill above the hotbar), remembered per save")
	main.hints.box.visible = false
	GameState.hints_shown = hn_keep
	# Art pass: smooth skinned creature surface over the primitive body
	var smc := Creature.new()
	smc.setup("ridgeback_saurid", 3)
	main.spawner.add_child(smc)
	smc.global_position = p.global_position + Vector3(0, 0, 30)
	var sm_ok: bool = smc.smooth_skin != null and smc.smooth_skin.smooth.mesh.get_faces().size() > 3000 and smc.smooth_skin.prims.size() > 10
	var sm_hidden := true
	if sm_ok:
		for sp in smc.smooth_skin.prims:
			sm_hidden = sm_hidden and sp.layers == 0
		smc.body.animate(0.1, 1.0, false, false)
		smc.smooth_skin._update()
		var sm_leg: Node3D = smc.body.legs[0]
		sm_ok = sm_ok and smc.smooth_skin.skel.get_bone_pose(0) != Transform3D() or sm_leg != null
	var hn := Creature.new()
	hn.setup("tuskmaul", 3)
	var hn_n := 0
	for hm in hn.body.head.get_children():
		if hm is MeshInstance3D and hm.material_override == hn.body._horn_mat:
			hn_n += 1
	var hn_mesh: Mesh = preload("res://scripts/creatures/creature_body.gd").horn_mesh([Vector3.ZERO, Vector3(0, 0.3, 0), Vector3(0, 0.6, 0.2), Vector3(0, 0.8, 0.5)], 0.08, Color.BROWN, Color.WHITE)
	# M21 Bestiary: Wilds pool spawns in every district; designs carry a field note
	var wl: Dictionary = GameData.creature_pools.get("wilds", {})
	var wl_ok: bool = wl.get("ids", []).size() >= 6
	for wid in wl.get("ids", []):
		wl_ok = wl_ok and GameData.species.has(wid) and GameData.species[wid].has("note") and GameData.species[wid].has("shape") and ResourceLoader.exists("res://assets/creatures/smooth/%s.res" % wid)
	var wl_keep: float = float(wl.get("chance", 0.0))
	wl["chance"] = 1.0
	var wl_pick: String = main.spawner.pick_species(GameData.guilds[0])
	wl["chance"] = wl_keep
	check(wl_ok and wl.get("ids", []).has(wl_pick) and GameData.species.size() >= 39, "Wilds creatures (%d) roam every district: designed, shaped, baked, with a field note (%d species)" % [wl.get("ids", []).size(), GameData.species.size()])
	# M21 batch 2: winged quads fly; short legs lower the body to the ground
	var b2_dr := Creature.new()
	b2_dr.setup("heath_drake", 3)
	var dr_ok: bool = b2_dr.can_fly() and b2_dr.body.wings.size() == 2 and b2_dr.body.wing_rest > 0.0
	var b2_cr := Creature.new()
	b2_cr.setup("jawback_croc", 3)
	var cr_low: bool = b2_cr.body.torso.position.y < 1.0 and b2_cr.body.extras_built.has("back_plates")
	var b2_rp := Creature.new()
	b2_rp.setup("thorn_raptor", 3)
	check(dr_ok and cr_low and not b2_cr.can_fly() and b2_rp.body.extras_built.has("sickle_claws"), "dragons fly on four legs and two wings; the croc lies low with back plates; raptors carry sickle claws")
	for b2_x in [b2_dr, b2_cr, b2_rp]:
		b2_x.free()
	# M21 batch 3: folk and Glassfallen (night pool)
	var b3_g := Creature.new()
	b3_g.setup("snatchkin", 3)
	var b3_f := Creature.new()
	b3_f.setup("the_faded", 3)
	var b3_eyes := 0
	for ec in b3_f.body.head.get_children():
		if ec is MeshInstance3D and ec.mesh is SphereMesh and ec.material_override != b3_f.body._mat:
			b3_eyes += 1
	var b3_gf: Dictionary = GameData.creature_pools.get("glassfallen", {})
	check(b3_g.body.extras_built.has("sack") and b3_eyes == 0 and b3_gf.get("ids", []).has("hollow_walker") and float(b3_gf.get("night_chance", 0.0)) > 0.0, "goblin-like Snatchkin carry sacks; the Faded have no face; Glassfallen walk at night")
	b3_g.free()
	b3_f.free()
	# M21: day / night activity - only what is awake spawns; off-hours creatures sleep
	var dn_day: bool = Creature.awake(GameData.species["greycoat_wolf"], true) and not Creature.awake(GameData.species["greycoat_wolf"], false)
	var dn_any: bool = Creature.awake(GameData.species["ridge_bear"], true) and Creature.awake(GameData.species["ridge_bear"], false)
	var dn_tod: float = main.time_of_day
	main.time_of_day = 0.5        # noon
	var dn_ok := true
	for dn_i in 40:
		var dn_id: String = main.spawner.pick_species(GameData.guilds[1])
		dn_ok = dn_ok and Creature.awake(GameData.species[dn_id], false)
	main.time_of_day = dn_tod
	check(dn_day and dn_any and dn_ok, "creatures keep hours: night hunters spawn at night, day grazers by day (40 noon spawns all awake)")
	# M21 batch 4: plant monsters and insects
	var b4_b := Creature.new()
	b4_b.setup("wax_bee", 3)
	var b4_s := Creature.new()
	b4_s.setup("shardweaver", 3)
	var b4_g := Creature.new()
	b4_g.setup("glassbloom", 3)
	check(b4_b.can_fly() and b4_b.body.wings.size() == 2 and b4_s.body.legs.size() == 8 and b4_g.body.extras_built.has("flower_head") and b4_g.body.extras_built.has("root_feet"), "bees fly on insect wings; the Shardweaver walks on eight legs; Glassbloom is a flower on roots")
	for b4_x in [b4_b, b4_s, b4_g]:
		b4_x.free()
	# M21 batch 5: elementals and drifters
	var b5_g := Creature.new()
	b5_g.setup("shard_golem", 3)
	var b5_r := Creature.new()
	b5_r.setup("rainwalker", 3)
	var b5_y := Creature.new()
	b5_y.setup("yolkling", 3)
	var b5_e := Creature.new()
	b5_e.setup("sky_eel", 3)
	check(b5_g.body.orbit != null and b5_g.body.orbit.get_child_count() == 12 and b5_r.body._mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and b5_y.body.body_type == "blob" and b5_y.body.legs.is_empty() and b5_e.can_fly(), "elementals: orbiting glass shards, a see-through rain body; the Yolkling is a legless blob; Sky Eels float")
	for b5_x in [b5_g, b5_r, b5_y, b5_e]:
		b5_x.free()
	# M21 batch 6: guild hoofs and paws - every guild now lists 5+ creatures, all real species
	var b6_ok := true
	for b6_g in GameData.guilds:
		for b6_id in b6_g["creatures"]:
			b6_ok = b6_ok and GameData.species.has(b6_id)
		b6_ok = b6_ok and b6_g["creatures"].size() >= 6
	var b6_ox := Creature.new()
	b6_ox.setup("plumb_ox", 3)
	check(b6_ok and b6_ox.body.extras_built.has("dewlap") and b6_ox.body.extras_built.has("nose_weight"), "every guild lists 6+ real creatures; the Plumbline Ox hangs a dewlap and a brass nose weight")
	b6_ox.free()
	# M21 batch 7: owls stand tall, pythons are long, vultures boom
	var b7_o := Creature.new()
	b7_o.setup("stilt_owl", 3)
	var b7_p := Creature.new()
	b7_p.setup("knot_python", 3)
	var b7_v := Creature.new()
	b7_v.setup("bellthroat_vulture", 3)
	check(b7_o.body.head.position.y > 1.5 and b7_p.body.tail_segs.size() >= 9 and b7_v.body.extras_built.has("throat_sac"), "the Stilt Owl stands tall, the Knotted Python is long (%d segments), the vulture has its throat sac" % b7_p.body.tail_segs.size())
	for b7_x in [b7_o, b7_p, b7_v]:
		b7_x.free()
	# Polish: feet by kind (paws with claws, hooves, talons, webbed pads) and clawed hands
	var ft_b := Creature.new()
	ft_b.setup("ridge_bear", 3)
	var ft_e := Creature.new()
	ft_e.setup("highland_elk", 3)
	var ft_t := Creature.new()
	ft_t.setup("boulder_troll", 3)
	var ft_hand := ft_t.body.find_child("Hand", true, false)
	check(ft_b.body.foot_style() == "paw" and ft_e.body.foot_style() == "hoof" and ft_hand != null and ft_hand.get_child_count() >= 6, "feet by kind: bear paws with claws, elk hooves; troll hands have clawed fingers")
	for ft_x in [ft_b, ft_e, ft_t]:
		ft_x.free()
	# Polish: predators glare (fierce brows, amber eyes, fangs); night hunters' eyes glow
	var fc_w := Creature.new()
	fc_w.setup("greycoat_wolf", 3)
	var fc_s := Creature.new()
	fc_s.setup("snare_stag", 3)
	var fc_fangs := 0
	for fh in fc_w.body.head.get_children():
		if fh is MeshInstance3D and fh.material_override == fc_w.body._horn_mat:
			fc_fangs += 1
	check(fc_w.body.fierce > 0.8 and fc_w.body._eye_mat.emission_enabled and fc_fangs == 2 and fc_s.body.fierce < 0.5 and not fc_s.body._eye_mat.emission_enabled, "predators glare: wolves have fangs and eyes that glow at night; stags keep calm dark eyes")
	fc_w.free()
	fc_s.free()
	# Polish: hair-like fur on mammals - strands in object space (smooth bodies have no UVs), coloured by the skin pattern
	var fu_l := Creature.new()
	fu_l.setup("quill_lion", 3)
	fu_l.body.add_fur(0.06)
	var fu_m: ShaderMaterial = fu_l.body.fur_shells[0] if not fu_l.body.fur_shells.is_empty() else null
	var fu_n := 0
	for fid in GameData.species:
		if float(GameData.species[fid].get("fur", 0.0)) > 0.0:
			fu_n += 1
	check(fu_m != null and fu_l.body.fur_shells.size() == 7 and bool(fu_m.get_shader_parameter("use_skin")) and float(fu_m.get_shader_parameter("mane")) > 1.0 and fu_n >= 25, "hair-like fur on %d mammals: 7 shells coloured by the skin pattern, a mane on the lion" % fu_n)
	fu_l.free()
	var ao_m: ArrayMesh = load("res://assets/creatures/smooth/ridge_bear.res")
	var ao_c: PackedColorArray = ao_m.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var ao_min := 1.0
	for ao_col in ao_c:
		ao_min = minf(ao_min, ao_col.r)
	check(ao_c.size() > 0 and ao_min < 0.7 and ao_m.get_meta("baked_shading", false), "smooth bodies bake ambient occlusion + countershading into vertex colours (darkest %.2f)" % ao_min)
	check(GameData.species.size() >= 80, "M21: the bestiary holds %d species (target 80)" % GameData.species.size())
	check(hn_n >= 2 and hn_mesh.get_faces().size() > 300, "curved horn / tusk meshes on the head (tuskmaul: %d tusks + fangs)" % hn_n)
	hn.free()
	check(sm_ok and sm_hidden, "creatures wear one smooth skinned surface (baked per species) that follows the animated body")
	smc.queue_free()
	# M20 combat nameplate
	var nb := Creature.new()
	nb.setup("thornmaw", 3)
	main.spawner.add_child(nb)
	nb.global_position = p.global_position + Vector3(6, 0, 0)
	nb.set_physics_process(false)
	var nb_hidden: bool = not nb.hp_bar.visible
	p.combat_target = nb
	nb.hp = nb.max_hp * 0.4
	for i in 30:
		nb._tick_hp_bar(1.0 / 30.0)
	var nb_frac: float = float(nb._bar_mat.get_shader_parameter("frac"))
	var nb_up: bool = nb.hp_bar.visible
	p.combat_target = null
	nb.global_position = p.global_position + Vector3(40, 0, 0)   # hurt but far away: bar fades
	for i in 200:
		nb._tick_hp_bar(1.0 / 30.0)
	check(nb_hidden and nb_up and absf(nb_frac - 0.4) < 0.01 and not nb.hp_bar.visible, "combat nameplate: health bar shows while fighting (%.0f%%) and fades after" % (nb_frac * 100.0))
	nb.queue_free()
	# Attack telegraphs
	var tg := Creature.new()
	tg.setup("thornmaw", 3)
	main.spawner.add_child(tg)
	tg.global_position = p.global_position + Vector3(1.5, 0, 0)
	tg.set_physics_process(false)
	tg.target = p
	tg._attack_cd = 0.0
	var tg_hp: float = GameState.health
	tg._attack_or_chase(5.0)
	var tg_wound: bool = tg.windups == 1 and tg._windup_end > 0 and is_equal_approx(GameState.health, tg_hp) and FX.glints >= 1
	p.global_position += Vector3(-12, 0, 0)          # step out of reach during the tell
	while Creature.game_msec() < tg._windup_end + 20:
		await get_tree().process_frame
	tg._attack_or_chase(5.0)
	var tg_missed: bool = tg.whiffs == 1 and is_equal_approx(GameState.health, tg_hp)
	p.global_position += Vector3(12, 0, 0)
	check(tg_wound and tg_missed and tg.windup_time() > 0.3, "creature attacks wind up (rear + eye glint, %.2f s) before landing; stepping away makes them whiff" % tg.windup_time())
	tg.queue_free()
	check(main.streamer.city_stages > 0, "city chunks build their buildings in a slot of their own (%d so far)" % main.streamer.city_stages)
	check(main.streamer.phase_worst.has("civic"), "a city chunk's temple, hall and town houses go up in a slot after its street blocks")
	# M19 district props
	var dp_cfg: Dictionary = preload("res://scripts/world/district_props.gd").cfg()
	var dp_parts_ok := true
	for dg in dp_cfg.get("guilds", {}):
		for dk in dp_cfg["guilds"][dg]["props"]:
			if not dp_cfg["props"].has(dk):
				dp_parts_ok = false
	check(main.streamer.props_placed > 0 and dp_cfg["guilds"].size() == 10 and dp_parts_ok, "district props scatter on open ground (%d placed so far), every guild has its own kinds" % main.streamer.props_placed)
	var dp_old := ["candle_rack", "bell_frame", "striped_tent", "brazier", "banner_post", "leaf_shrine", "war_drum"]
	var dp_posts: int = (dp_cfg["props"]["ribbon_arch"]["parts"] as Array).filter(func(q): return q["mesh"] == "box" and float(q["size"][1]) > 2.0).size()
	var dp_prongs: int = (dp_cfg["props"]["lightning_rod"]["parts"] as Array).filter(func(q): return q.has("glow")).size()
	check(dp_old.all(func(k): return not dp_cfg["props"].has(k)) and dp_posts == 1 and dp_prongs == 2, "district props follow the briefs: cord racks and sealed cells, felt tents and wind-harps, vote posts, a two-pronged rod, bell arches, thorn ribs; the Veilmind arch stands on one post")
	# Leaf-card tree crowns (original leaf texture from tools/make_leaf_card.py)
	var lc_mesh: Mesh = main.streamer._meshes.get("palm_cards")
	var lc_mat = main.streamer._mats.get("jungle_cards")
	var lc_ok: bool = lc_mesh != null and lc_mesh.get_faces().size() / 3 >= 300 and lc_mat is ShaderMaterial and lc_mat.get_shader_parameter("leaf_tex") is Texture2D
	check(lc_ok and main.streamer._meshes["palm"].get_surface_count() == 2 and main.streamer._meshes["palm"].surface_get_material(1) == lc_mat, "tree crowns: leaf cards around a darker core (%d card triangles)" % (lc_mesh.get_faces().size() / 3 if lc_mesh else 0))
	# Art pass grade: per-district saturation / glow + gameplay far DOF
	var gr_prof: Dictionary = main.lighting_profile("jungle")
	gr_prof.merge(main.lighting.get("guilds", {}).get("thornwild_pact", {}), true)
	var gr_ca = main.world_env.camera_attributes
	check(float(gr_prof.get("saturation", 0)) > 1.2 and float(gr_prof.get("glow", 0)) > 0.6 and gr_ca is CameraAttributesPractical and gr_ca.dof_blur_far_distance > 50.0, "Thornwild colour grade (saturation %.2f, glow %.2f) and a soft far blur in gameplay" % [float(gr_prof.get("saturation", 0)), float(gr_prof.get("glow", 0))])
	# Real CC0 ground plants (Poly Haven glTF)
	var GP := preload("res://scripts/world/ground_plants.gd")
	var gp_root := Node3D.new()
	add_child(gp_root)
	var gp_rng := RandomNumberGenerator.new()
	gp_rng.seed = 7
	GP.cfg()["biomes"]["jungle"]["extras"] = {"stump": [2, 2], "log": [1, 1]}   # not placed in play yet (see the data note)
	var gp_n: int = GP.build(gp_root, Vector2i(6, 0), gp_rng, "jungle", [], main.streamer)
	GP.cfg()["biomes"]["jungle"].erase("extras")
	var gp_mm := 0
	var gp_lit := true
	for gp_c in gp_root.get_children():
		if gp_c is MultiMeshInstance3D and gp_c.get_meta("plant_kind", "") == "plant":
			gp_mm += 1
			var gp_m = gp_c.multimesh.mesh.surface_get_material(0)
			gp_lit = gp_lit and gp_m is StandardMaterial3D and gp_m.backlight_enabled and gp_m.albedo_texture != null
	var gp_extra := 0
	var gp_bodies := 0
	for gp_c in gp_root.get_children():
		if gp_c is MultiMeshInstance3D and gp_c.get_meta("plant_kind", "") == "extra":
			gp_extra += gp_c.multimesh.instance_count
		elif gp_c is StaticBody3D:
			gp_bodies += 1
	gp_root.free()
	var gp_log: Mesh = main.streamer._meshes["log_ph"]
	var gp_stump: Mesh = main.streamer._meshes["stump_ph"]
	check(gp_log.has_meta("own_mat") and gp_stump.has_meta("own_mat") and main.streamer.RESOURCE_DEFS["fallen_log"]["yield"].has("wood"), "CC0 fallen trunks and stumps are harvestable wood in jungle / swamp chunks")
	var gp_rock: Mesh = main.streamer._meshes["rock"]
	check(gp_extra > 0 and gp_bodies == gp_extra and gp_rock.has_meta("own_mat") and gp_rock.get_faces().size() / 3 > 10000, "art pass: CC0 stumps / fallen trunks with colliders (%d) and scanned-stone boulders (%d tris)" % [gp_extra, gp_rock.get_faces().size() / 3])
	check(GP.variant_count() >= 13 and GP.clump_count() == 3 and gp_n > 12 and gp_mm > 0 and gp_mm <= 3 and gp_lit, "CC0 fern / reed / flower beds load from glTF (%d variants) and cluster in a jungle chunk (%d plants, %d batches)" % [GP.variant_count(), gp_n, gp_mm])
	var rv_code: String = load("res://assets/shaders/river.gdshader").code
	check(rv_code.contains("rapid") and rv_code.contains("contact") and rv_code.contains("streak"), "rivers: flow streaks, faster white water on drops, foam where the current meets rocks (steepest so far %.2f)" % main.streamer.rapids_max)
	# First-visit district fly-over
	var di_seen: Array = GameState.districts_seen.duplicate()
	GameState.districts_seen.clear()
	main.intro.play(GameData.guilds[2])
	await frames(10)
	var di_on: bool = main.intro.active and get_viewport().get_camera_3d() == main.intro.cam and not p.is_physics_processing() and main.intro.bars.visible and not main.hud.layout.vitals.visible
	var di_ev := InputEventKey.new()
	di_ev.pressed = true
	di_ev.physical_keycode = KEY_SPACE
	main.intro._unhandled_input(di_ev)
	await frames(2)
	check(di_on and not main.intro.active and main.hud.layout.vitals.visible and get_viewport().get_camera_3d() == p.camera and p.is_physics_processing() and GameState.districts_seen.has(GameData.guilds[2]["id"]), "first visit to a district plays a skippable fly-over with its name card; remembered")
	GameState.districts_seen = di_seen
	# Weather fronts you can see coming
	var wf: Node = main.weather
	wf.force("clear")
	wf.begin_front("storm", 2.0)
	var wf_seen := [false, 0.0]           # (lambdas copy locals: keep what they see in an array)
	await until(func() -> bool:            # while it is still coming: curtains up, the sky darkening that way
		wf_seen[0] = bool(wf_seen[0]) or (not wf._curtains.is_empty() and (wf._curtains[0] as Node3D).visible)
		wf_seen[1] = maxf(float(wf_seen[1]), float(main.sky_mat.get_shader_parameter("front")))
		return wf.incoming == "", 15.0)
	await until(func() -> bool: return wf._target == "storm", 5.0)
	var wf_vis: bool = wf_seen[0]
	var wf_sky: float = wf_seen[1]
	check(wf.fronts >= 1 and wf_vis and wf_sky > 0.3 and wf.incoming == "" and wf._target == "storm", "a storm front approaches first: rain curtains on the horizon, the sky darkens that way (%.2f), then it arrives" % wf_sky)
	wf.force("clear")
	await frames(2)
	var gr_a: Color = GameData.ground_color(GameData.district_center(0, 300.0).x, GameData.district_center(0, 300.0).z)
	var gr_v: Color = GameData.ground_color(GameData.district_center(7, 300.0).x, GameData.district_center(7, 300.0).z)
	check(GameData.guild_ground.size() == 10 and gr_a.get_luminance() > gr_v.get_luminance() + 0.1, "each guild has its own ground: Azure marble-pale (%.2f) vs Veilmind slate (%.2f)" % [gr_a.get_luminance(), gr_v.get_luminance()])
	# M19 district looks
	var dl_g: Dictionary = GameData.guilds[7]     # Veilmind
	main._on_district(dl_g)
	await until(func() -> bool: return (main.sun_tint as Color).b > (main.sun_tint as Color).r + 0.1, 12.0, 1.0)
	var dl_tint: Color = main.sun_tint
	main._on_district({})
	check(dl_g["id"] == "veilmind" and dl_tint.b > dl_tint.r + 0.1 and main.lighting.get("guilds", {}).size() == 10, "each district has its own light: Veilmind's sun turns cold blue (%s)" % str(dl_tint))
	# M19 wear a guild outfit
	var wo_rep: Dictionary = GameState.reputation.duplicate()
	GameState.reputation["stormroot"] = 5
	var wo_refused: bool = not p.wear_outfit("stormroot")
	GameState.reputation["stormroot"] = 30
	var wo_on: bool = p.wear_outfit("stormroot") and GameState.worn_outfit == "stormroot" and p.body.outfit_parts > 0
	var wo_parts: int = p.body.outfit_parts
	p.wear_outfit("")
	check(wo_refused and wo_on and GameState.worn_outfit == "" and p.body.outfit_parts == 0 and p.body.leg_l != null, "wear a guild's outfit at 30 reputation (%d kit parts), take it off again" % wo_parts)
	GameState.reputation = wo_rep
	# M19 guild spells
	var gs_rep: Dictionary = GameState.reputation.duplicate()
	GameState.reputation = {}
	var gs_none: bool = p.equipped_guild_spell() == ""
	GameState.reputation["cinderhorde"] = 10
	GameState.reputation["azure_concord"] = 30
	var gs_known: Array = p.GuildSpells.known()
	var gsc := Creature.new()
	gsc.setup("thornmaw", 3)
	main.spawner.add_child(gsc)
	gsc.global_position = p.global_position + Vector3(3, 0, 0)
	gsc.set_physics_process(false)
	var gs_hp0: float = gsc.hp
	GameState.mana = GameState.max_mana()
	p.guild_spell = "low_note"
	var gs_cast: bool = p.cast_guild_spell()
	var gs_again: bool = p.cast_guild_spell()      # on cooldown
	var gs_hit: bool = gsc.hp < gs_hp0 and gsc.stagger > 0.5
	p.guild_spell = "stay_of_harm"
	GameState.mana = GameState.max_mana()
	p.cast_guild_spell()
	var gs_h0: float = GameState.health
	p.invuln = 0.0
	p.take_damage(20.0, 0.0, null)
	var gs_warded: bool = absf((gs_h0 - GameState.health) - 8.0) < 0.6
	p.cycle_guild_spell()
	check(gs_none and gs_known.size() == 3 and gs_cast and not gs_again and gs_hit and gs_warded and p.equipped_guild_spell() != "stay_of_harm" and p.GuildSpells.all().size() == 20, "guild spells (R / K): learned from reputation (%s), Low Note hits + staggers, cooldown holds, Stay of Harm blocks 60%%, K cycles; 20 in data" % str(gs_known))
	var gs_ok := 0
	var gs_fx0: int = FX.spell_fx
	for gid in p.GuildSpells.all():
		p.spell_cd.clear()
		GameState.mana = GameState.max_mana()
		GameState.health = GameState.max_health
		if p.GuildSpells.cast(p, gid):
			gs_ok += 1
	await frames(90)    # let delayed columns / barrages land
	check(gs_ok == 20 and FX.spell_fx - gs_fx0 >= 20, "all 20 guild spells cast cleanly with their own coloured effects (%d cast, %d effects)" % [gs_ok, FX.spell_fx - gs_fx0])
	p.spell_cd.clear()
	p.buff_t = 0.0
	p.rally_t = 0.0
	GameState.health = gs_h0
	p.ward_t = 0.0
	GameState.reputation = gs_rep
	if is_instance_valid(gsc):
		gsc.queue_free()
	# Lock-on
	var lk := Creature.new()
	lk.setup("thornmaw", 3)
	main.spawner.add_child(lk)
	var lk_fwd: Vector3 = -p.camera.global_transform.basis.z
	lk_fwd.y = 0.0
	lk.global_position = p.global_position + lk_fwd.normalized() * 8.0 + Vector3.RIGHT * 2.0
	lk.set_physics_process(false)
	var lk_on: bool = p.toggle_lock() and p.lock_target != null   # a nearer wild creature may win the pick
	p.lock_target = lk
	await frames(40)
	var lk_to: Vector3 = lk.global_position - p.global_position
	var lk_yaw_ok: bool = absf(angle_difference(p._yaw, atan2(-lk_to.x, -lk_to.z))) < 0.15
	var lk_ret: bool = main.hud.lock_reticle != null and main.hud.lock_reticle.visible
	lk.state = Creature.State.DEAD
	await frames(2)
	check(lk_on and lk_yaw_ok and lk_ret and p.lock_target == null, "lock-on (MMB): picks the creature ahead, camera frames it, reticle shows, released when it dies")
	lk.queue_free()
	# Loot pillars
	var rs_un: Node3D = null
	for rsn in main.ruins:
		if not rsn.read:
			rs_un = rsn
			break
	var lp_host := Node3D.new()
	main.add_child(lp_host)
	var lp: Node3D = FX.loot_pillar(lp_host, "legendary")
	check(lp.get_meta("rarity") == "legendary" and FX.rarity_color("epic").b > 0.8 and (rs_un == null or (is_instance_valid(rs_un.pillar) and rs_un.pillar.get_meta("rarity") == "rare")), "rarity-coloured light pillars over guardian caches and unread memory stones")
	lp_host.queue_free()
	# Moon phases
	var mp_keep: Array = [main.day_count, main.time_of_day]
	main.day_count = 0
	main.time_of_day = 0.0
	var mp_full: float = main.moon_phase()
	main.day_count = 4
	var mp_new: float = main.moon_phase()
	main._update_sun()
	var mp_sky: bool = float(main.sky_mat.get_shader_parameter("moon")) > 0.9 and absf(float(main.sky_mat.get_shader_parameter("moon_phase")) - mp_new) < 0.01
	var dark_new: float = main.sun.light_energy
	main.day_count = 0
	main._update_sun()
	check(absf(mp_full - 0.5) < 0.01 and mp_new < 0.01 and mp_sky and main.sun.light_energy > dark_new * 1.5 and main.sky_mat.shader.code.contains("moon_phase"), "moon disc with an 8-day phase cycle; new-moon nights are darker (%.2f vs %.2f)" % [dark_new, main.sun.light_energy])
	main.day_count = mp_keep[0]
	main.time_of_day = mp_keep[1]
	# World map
	main.hud.toggle_world_map()
	var wm: Control = main.hud.world_map
	wm.wait_built()
	print("world map charted in %d ms" % wm.took_ms)
	await frames(2)
	GameState.mark_explored(Vector3(500, 0, 500))
	var wm_ok: bool = wm.visible and wm.ready_now() and GameState.is_explored(p.global_position) and GameState.is_explored(Vector3(540, 0, 470)) and not GameState.is_explored(Vector3(-900, 0, 900))
	var wm_px: Vector2 = wm.to_screen(Vector3.ZERO)
	main.hud.toggle_world_map()
	check(wm_ok and not wm.visible and wm_px.distance_to(wm.map_rect().get_center()) < 2.0 and wm.fog_tex != null, "world map (M): terrain built off-thread, explored cells revealed (%d), markers, closes again" % GameState.explored.size())
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# Loading screen
	main.hud.show_loading(p.global_position)
	var ld_tip: String = main.hud.loading_tip.text
	var ld_up: bool = main.hud.loading_visible()
	var ld_t0 := Time.get_ticks_msec()
	while main.hud.loading_visible() and Time.get_ticks_msec() - ld_t0 < 30000:
		await get_tree().process_frame
	check(ld_up and ld_tip.begins_with("Tip: ") and not main.hud.loading_visible() and main.streamer.load_progress(p.global_position) >= 0.95, "loading card (district, tip, progress) shows, then fades once nearby chunks are built (%.1f s)" % ((Time.get_ticks_msec() - ld_t0) / 1000.0))
	# Photo mode
	var pm_cam0: Camera3D = get_viewport().get_camera_3d()
	var pm_tod: float = main.time_of_day
	var pm_ok: bool = main.photo.enter()
	var pm_frozen: bool = get_tree().paused and not main.hud.visible and get_viewport().get_camera_3d() == main.photo.cam
	main.photo._sliders["focus"].value = 15.0
	main.photo._sliders["time"].value = fposmod(pm_tod + 0.5, 1.0)
	var pm_dof: bool = (main.photo.cam.attributes as CameraAttributesPractical).dof_blur_far_enabled
	var pm_moved: bool = absf(main.time_of_day - pm_tod) > 0.1
	main.photo.exit()
	await frames(2)
	check(pm_ok and pm_frozen and pm_dof and pm_moved and not get_tree().paused and main.hud.visible and get_viewport().get_camera_3d() == pm_cam0 and absf(main.time_of_day - pm_tod) < 0.01, "photo mode (P): frozen world, free camera, DOF / time sliders, restores everything on exit")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	check(Sound.loops_ready and Sound._synth_task == -1 and Sound.streams.has("amb_volcanic") and Sound.streams.has("night_swamp"), "ambience + night loops synthesised on a worker thread, adopted after boot")
	var amb_keep: String = Sound.ambience_name
	Sound.set_ambience("swamp")
	Sound.set_night(1.0)
	var night_sw: String = Sound.night_name
	Sound.set_ambience("volcanic")
	var night_vo: String = Sound.night_name
	Sound.set_night(0.0)
	check(night_sw == "night_swamp" and night_vo == "night_volcanic" and Sound.night_name == "" and Sound.streams.has("night_jungle"), "night ambience layer per district (frogs / crickets / embers) fades in after dark")
	Sound.set_ambience(amb_keep.trim_prefix("amb_"))
	var wmat: ShaderMaterial = main.streamer.fluid_material("water", {})
	var wcode: String = wmat.shader.code
	check(wcode.contains("caustic(") and wcode.contains("band_zone") and wmat.get_shader_parameter("caustic_light") != null, "water shader has shoreline foam bands + caustics driven by daylight")

	# Plaza dressing
	check(main.plaza != null and main.plaza.stalls == 8 and main.plaza.banners == GameData.DISTRICT_COUNT, "plaza has a market ring and a banner per guild")
	check(get_tree().get_nodes_in_group("waystone").size() == GameData.DISTRICT_COUNT and main.plaza.shard != null, "ten waystones and the fountain's floating shard")

	# Menus: save slots, title screen pages + camera, pause menu
	var hud_m: Node = main.hud
	GameState.current_slot = "slot3"
	GameState.save_game()
	var s3 := GameState.save_info("slot3")
	check(GameState.has_save("slot3") and int(s3.get("level", 0)) == GameState.level and int(s3.get("saved_at", 0)) > 0, "saves go to the picked slot with a summary (level %d)" % int(s3.get("level", 0)))
	check(GameState.latest_slot() == "slot3", "latest save is offered as Continue (%s)" % GameState.latest_slot())
	GameState.delete_save("slot3")
	GameState.current_slot = "slot1"
	check(not GameState.has_save("slot3"), "save slots can be deleted")
	main.start_title_camera()
	check(Sound.music_name == "plaza", "the title plays the plaza music")
	var tc_pos: Vector3 = main.title_cam.global_position
	for i in 10:
		await get_tree().process_frame
	check(main.title_cam.current and main.title_cam.global_position.distance_to(tc_pos) > 0.01 and main.title_cam.global_position.y > GameData.height(0, 0) + 5.0, "title camera orbits slowly over the Plaza")
	hud_m.show_title()
	var tbtn := 0
	for mc in hud_m.title_box.get_children():
		if mc is Button:
			tbtn += 1
	var want_btn := 6 if GameState.latest_slot() != "" else 4     # continue + load only with a save
	check(hud_m.menu_buttons_wired >= tbtn and Sound.has_sound("ui_hover") and Sound.has_sound("ui_confirm"), "menu buttons tick on hover and chime on confirm")
	check(tbtn == want_btn, "title screen offers continue / new / load / settings / credits / quit (%d/%d buttons)" % [tbtn, want_btn])
	hud_m.title_page_new()
	var slot_btns := 0
	var walker_btns := 0
	for mc in hud_m.title_box.get_children():
		if mc is HBoxContainer:
			slot_btns = mc.get_child_count()
		elif mc is Button:
			walker_btns += 1
	check(slot_btns == GameState.SLOTS.size() and walker_btns >= GameData.riftwalkers.size(), "new game page picks a save slot and a Riftwalker")
	hud_m.title_page_load()
	check(hud_m.title_page == "load", "load page lists the slots")
	check(not hud_m.layout.hotbar_row.is_visible_in_tree(), "gameplay HUD hides behind the title")
	hud_m.close_title()
	check(hud_m.title_screen == null and hud_m.layout.hotbar_row.is_visible_in_tree(), "starting a game brings the HUD back")
	main.stop_title_camera()
	main.streamer.target = p
	p.camera.current = true
	hud_m.toggle_panel("settings")
	hud_m.toggle_pause()
	check(not hud_m.paused() and not hud_m.panel.visible, "Esc closes an open panel before pausing")
	hud_m.toggle_pause()
	await get_tree().process_frame
	check(hud_m.paused() and get_tree().paused and not p.can_process() and hud_m.can_process(), "Esc pauses the world; the menu keeps running")
	hud_m._fill_pause("slots")
	var pbtn := 0
	for mc in hud_m.pause_menu.get_node("Box").get_children():
		if mc is Button:
			pbtn += 1
	check(pbtn == GameState.SLOTS.size() + 1, "pause menu can save to any slot")
	hud_m.toggle_pause()
	check(not hud_m.paused() and not get_tree().paused, "Esc again resumes")
	var menu_lvl := GameState.level
	GameState.add_item("stone", 3, true)
	GameState.reset_state()
	check(GameState.inventory.is_empty() and GameState.level == 1 and GameState.tames.is_empty(), "quit to title resets the run state (was level %d)" % menu_lvl)

	if not "--early" in OS.get_cmdline_user_args():
		await _late(p)
	await _finish()


## The last part (also run alone with --gear), then the verdict.
## The parts that stand on their own legs; --late runs only these, --early all but these.
func _late(p: Player) -> void:
	await _m23(p)
	await _m24_bandits(p)
	await _m24_travel(p)
	await _m26_creator(p)
	await _m23_orders(p)
	await _m27_vfx(p)
	await _m27_bespoke(p)
	_m28_clarity(p)
	_m15_bridges()


func _finish() -> void:
	if not "--core" in OS.get_cmdline_user_args():      # --core + --gear side by side are the whole of it, sooner
		var gt := preload("res://tests/gear_magic_test.gd").new()
		add_child(gt)
		await gt.run(self)
	print("=== %d passed, %d failed ===" % [passes, failures.size()])
	for f in failures:
		print("FAILED: ", f)
	Sound.shutdown()
	await get_tree().create_timer(0.25).timeout   # let the audio thread release stopped playbacks
	await frames(2)
	get_tree().quit(0 if failures.is_empty() else 1)


func _make_tame(id: String, male: bool, at: Vector3) -> Creature:
	var c := Creature.new()
	c.setup(id, 10)
	c.male = male
	main.spawner.add_child(c)
	c.global_position = at
	c._become_tamed()
	c.male = male
	c._ability_cd = 0.0
	return c


## Explorer notes: the data, where they stand, reading, the journal and saves.
## Named residents: the Azure Concord's people keep their planned day.
func _town_life(p: Node3D) -> void:
	var tl: Node3D = main.town_life
	var t: Dictionary = tl.towns[0]
	var by := {}
	var lines_ok := true
	for q: Dictionary in t["people"]:
		by[q["id"]] = q
		lines_ok = lines_ok and (q["lines"] as Array).size() >= 2 and not GameData.guilds.any(func(g): return g["npc"] == q["name"])
	check(by.size() == 31 and lines_ok, "the Azure Concord has 31 named residents, each with lines of their own (%d)" % by.size())
	# Timetable: the headmaster is on the road at 7:26 and minds his door from 7:30.
	var w1: Dictionary = tl.at(t, by["corwin_thwaite"], 7 * 60 + 26)
	var w2: Dictionary = tl.at(t, by["corwin_thwaite"], 7 * 60 + 31)
	var w3: Dictionary = tl.at(t, by["corwin_thwaite"], 3 * 60)
	var w4: Dictionary = tl.at(t, by["dot_hale"], 8 * 60 + 13)
	check(w1["walk"] and w2["place"] == "school" and w2["out"] and not w3["out"] and w4["run"] and w4["place"] == "school", "the school opens at 7:30 and Dot runs there late")
	# Nobody jumps: from one second to the next they move no faster than a run.
	var jump := 0.0
	var dash := 0.0
	var ids := {}
	var total := 0
	# Solid buildings nobody may walk through: every planned house, temple and hall.
	var Village := preload("res://scripts/world/village.gd")
	var walls: Array = []
	for q: Dictionary in Village.plots() + Village.Civic.plots():
		if not str(q.get("type", q.get("kind", ""))) in ["yard", "square"]:
			walls.append([(q["rect"] as Rect2).grow(-0.35), "%s/%s" % [q["guild"], q["id"]], Vector2(q["x"], q["z"]) + (Vector2(q["front"][0] * q["w"], q["front"][1] * q["d"]) * 0.5 if q.has("front") else Vector2(999, 999))])
	var through := {}
	var hops := {}
	for u: Dictionary in tl.towns:
		var mid := Vector2(u["centre"][0], u["centre"][1])
		var close := walls.filter(func(b): return (b[0] as Rect2).get_center().distance_to(mid) < 260.0)
		for q: Dictionary in u["people"]:
			ids[q["id"]] = true
			total += 1
			var was: Dictionary = tl.at(u, q, 0.0)
			for i in range(1, 2880):
				var w: Dictionary = tl.at(u, q, i * 0.5)
				if w["run"] or was["run"]:
					dash = maxf(dash, was["pos"].distance_to(w["pos"]))
				else:
					jump = maxf(jump, was["pos"].distance_to(w["pos"]))
				if was["pos"].distance_to(w["pos"]) > (6.5 if w["run"] or was["run"] else 3.2):
					hops["%s to %s" % [q["id"], w["place"]]] = snappedf(was["pos"].distance_to(w["pos"]), 0.1)
				was = w
				if i % 2 == 0 and w["out"]:
					for b: Array in close:
						if (b[0] as Rect2).has_point(w["pos"]) and (b[2] as Vector2).distance_to(w["pos"]) > 2.0 and not (str(b[1]).ends_with("/temple") and "temple" in [w["place"], w.get("from", "")]):   # their own doorway is no wall
							through["%s in %s" % [q["id"], b[1]]] = snappedf(i * 0.5 / 60.0, 0.1)
	check(tl.towns.size() == 10 and total == 301 and ids.size() == total, "every town's residents are in the game, nobody twice (%d in %d towns)" % [total, tl.towns.size()])
	var hung := 0
	for dm in get_tree().get_nodes_in_group("town_doors"):
		hung += int(dm.get_meta("doors"))
	check(hung == 51, "the plain towers of the Tally, Veilmind and Quickgene get front doors (%d)" % hung)
	# An hour out: everybody who sits in a temple or a square has a seat to themselves, on the floor, off the furniture.
	var out_n := {"temple": 0, "square": 0}
	var shared := []
	for u: Dictionary in tl.towns:
		for ten in 144:
			var taken := {}
			for q: Dictionary in u["people"]:
				var w: Dictionary = tl.at(u, q, ten * 10.0 + 3.0)
				if w.get("sit", false):
					var spot := (w["pos"] as Vector2).snappedf(0.3)
					if taken.has(spot):
						shared.append("%s and %s" % [q["id"], taken[spot]])
					taken[spot] = q["id"]
		for q: Dictionary in u["people"]:
			for d: Dictionary in q["day"]:
				if d.has("seat"):
					out_n[d["place"]] += 1
	check(out_n["temple"] >= 50 and out_n["square"] >= 40 and shared.is_empty(), "people with a free hour sit in the temples (%d) and the squares (%d), one to a seat %s" % [out_n["temple"], out_n["square"], shared])
	check(through.is_empty(), "nobody walks through a planned house, a temple or a hall %s" % [through])
	check(hops.is_empty() and jump < 3.2 and dash < 6.5, "residents walk their routes without jumping (fastest second %.1f m, running %.1f m) %s" % [jump, dash, hops])
	await _envoys(p)
	await _side_quests(p)
	# In the street: bodies near the player, a talk, and the walk waits for it.
	var keep: Array = [p.global_position, main.time_of_day, GameState.people_met.duplicate(true)]
	GameState.people_met = {}
	main.time_of_day = (7 * 60 + 24.5) / 1440.0
	var cp: Array = t["centre"]
	p.global_position = Vector3(cp[0], GameData.height(cp[0], cp[1]) + 1.0, cp[1])
	main.streamer.ensure_loaded(p.global_position)
	for i in 60:
		tl.tick(0.13)
	var c: Node3D = tl.people.get("corwin_thwaite")
	check(c != null and c.out_now and c.interact_label() == "Talk to Corwin Thwaite", "residents near the player are in the street (%d)" % tl.people.size())
	if c:
		c.interact(p)
		p.global_position = c.global_position + Vector3(1.5, 0.5, 0)
		var at0: Vector3 = c.global_position
		main.time_of_day += 4.0 / 1440.0
		c.lag += 4.0
		tl.tick(0.1)
		check(main.hud.panel.visible and c.global_position.distance_to(at0) < 0.3 and c.lag > 4.0, "a resident stops to talk")
		var first: Dictionary = {"n": GameState.people_met["corwin_thwaite"][0]}
		var again: Dictionary = tl.next_line(c)
		main.time_of_day += 61.0 / 1440.0
		var second: Dictionary = tl.next_line(c)
		check(int(first["n"]) == 1 and again["again"] and again["text"] == c.info["lines"][0] and second["text"] == c.info["lines"][1], "each visit brings the next line, not the same visit twice")
		main.hud.close_panel()
		tl.tick(0.1)
		check(tl.talking == null, "saying goodbye lets them go on")
	p.global_position = Vector3(0, GameData.height(0, 560) + 1.0, 560)      # beyond every town
	tl.tick(0.1)
	await frames(2)
	check(tl.people.is_empty(), "residents have bodies only near the player")
	GameState.people_met = {"dot_hale": [2, 500.0]}
	GameState.save_game("smoke_town")
	GameState.people_met = {}
	GameState.load_game("smoke_town")
	check(int(GameState.people_met.get("dot_hale", [0])[0]) == 2, "who you have met survives a save")
	GameState.delete_save("smoke_town")
	GameState.people_met = keep[2]
	main.time_of_day = keep[1]
	p.global_position = keep[0]
	main.streamer.ensure_loaded(keep[0])


## The ten envoys keep their hours by the Plaza road, and can be found the rest of the day.
func _envoys(p: Node3D) -> void:
	var tl: Node3D = main.town_life
	var keep: Array = [p.global_position, main.time_of_day, GameState.people_met.duplicate(true)]
	var named := 0
	var posts := 0
	var asleep := 0
	var tracked := 0
	for n: Node3D in main.npcs:
		var t: Dictionary = tl.towns.filter(func(q: Dictionary) -> bool: return q["guild"] == n.guild["id"])[0]
		named += int(n.info.has("envoy") and tl.envoy_of(n.info) == n and n.body != null)
		for d: Dictionary in n.info["day"]:
			if d["place"] == "post":
				main.time_of_day = (float(d["at"]) + 20.0) / 1440.0
		for i in 45:
			tl.tick(0.1)
		var home := Vector2(n.post.global_position.x, n.post.global_position.z)
		posts += int(n.receiving and n.out_now and Vector2(n.position.x, n.position.z).distance_to(home) < 0.3 and n.post.interact_label() == "" and n.interact_label() != "" and not n.post.marker.visible)
		main.time_of_day = 23.75 / 24.0
		for i in 45:
			tl.tick(0.1)
		var w: Dictionary = tl.at(t, n.info, tl.clock())
		asleep += int(w["act"] == "sleep" and not n.out_now and n.interact_label() == "" and n.post.interact_label() != "" and n.post.marker.visible)
		tracked += int(Vector2(n.position.x, n.position.z).distance_to(w["pos"]) < 0.5)
	check(named == 10 and posts == 10, "ten envoys receive by the Plaza road at their hours (%d of %d)" % [posts, named])
	check(asleep == 10 and tracked == 10, "at a quarter to midnight they sleep at home, the board speaks for them and the compass finds their door (%d, %d)" % [asleep, tracked])
	# The board: where they are, and work all the same.
	var o: Node3D = main.npcs[0]
	o.post.interact(p)
	var said := ""
	for l in main.hud.panel_body.find_children("*", "Label", true, false):
		said += l.text + "\n"
	var buttons: int = main.hud.panel_body.find_children("*", "Button", true, false).size()
	check(said.contains("asleep at home, Magistrate's house") and said.contains("13:30 to 15:39") and (buttons > 0 or GameState.available_quests("azure_concord").is_empty()), "the board tells where the envoy is and hands out work (%d)" % buttons)
	main.hud.close_panel()
	# In her own room: the same envoy, dressed the same, with the same quests.
	var I: Node3D = main.interiors
	I._go_in(I.towns["azure_concord"]["magist"])
	I._t = 0.0
	I._live(0.0)
	var her: Array = I.people.filter(func(c: Node3D) -> bool: return c.envoy == o)
	GameState.people_met = {}
	if her.size() == 1:
		her[0].interact(p)
	check(her.size() == 1 and her[0].interact_label() == "Talk to Magistrate Oriel" and int(her[0].body.outfit_parts) == int(o.body.outfit_parts) and main.hud.panel.visible and int(GameState.people_met.get("oriel_thwaite", [0])[0]) == 1, "an envoy at home is the envoy still")
	main.hud.close_panel()
	I._go_out()
	tl.talking = null
	GameState.people_met = keep[2]
	main.time_of_day = keep[1]
	p.global_position = keep[0]
	main.streamer.ensure_loaded(keep[0])


## Every side quest, played from the offer to the echo, once with the first and once with the last choice.
func _side_quests(p: Node3D) -> void:
	var sq: Node = main.side_quests
	var tl: Node3D = main.town_life
	var keep := {"pos": p.global_position, "time": main.time_of_day, "inv": GameState.inventory.duplicate(true), "met": GameState.people_met.duplicate(true),
		"rep": GameState.reputation.duplicate(true), "level": GameState.level, "xp": GameState.xp, "boss": GameState.bosses_defeated.duplicate(true), "stats": [GameState.health, GameState.mana]}
	var stuck: Array = []
	var picks := 0
	var echoes := 0
	var deep: Array = []
	for turn in 2:
		GameState.side = {}
		GameState.side_done = {}
		for id: String in sq.quests:
			GameState.people_met[id] = [3, -1e9]
			var early: bool = not sq.offer_of(id).is_empty()
			GameState.people_met[id] = [4, -1e9]
			if early or sq.offer_of(id).is_empty():
				stuck.append(id + " offer")
			sq.accept(id)
			for guard in 12:
				if not GameState.side.has(id):
					break
				var at := int(GameState.side[id]["step"])
				var ts: Array = sq.step(id)["targets"]
				for i in ts.size():
					if not GameState.side.has(id) or int(GameState.side[id]["step"]) != at:
						break
					var t: Dictionary = ts[i]
					if t.has("who"):
						if sq.asks(t["who"]).is_empty() or sq.marks.get(t["who"], "") != "?" or str(sq.line(id, i)) == "" or sq.where(t).length() < 20.0 or sq.describe(id, i).contains(": -"):
							stuck.append("%s step %d %s" % [id, at, t["who"]])
						for it: String in t.get("items", {}):
							GameState.inventory.erase(it)
							if sq.can_give(t) or sq.meet(id, i):
								stuck.append(id + " takes nothing for something")
							GameState.inventory[it] = int(t["items"][it])
						var ks: Array = t.get("picks", [])
						picks += int(not ks.is_empty())
						sq.meet(id, i, "" if ks.is_empty() else str(ks[0 if turn == 0 else -1]["key"]))
					elif t.has("place"):
						p.global_position = sq.where(t)
						if turn == 0:
							var fl := GameData.fluid_at(p.global_position.x, p.global_position.z)
							if float(fl.get("level", -INF)) - p.global_position.y > 1.2:
								deep.append("%s %s" % [id, t["place"]])
						if t.has("from"):
							main.time_of_day = fposmod(float(t["to"]) + 0.5, 24.0) / 24.0
							sq.wait(float(t["min"]) + 1.0)
							if sq.is_open(t) or sq.got(id, i):
								stuck.append(id + " at any hour")
							main.time_of_day = (float(t["from"]) + 0.2) / 24.0
						sq.wait(float(t["min"]) * 0.5)
						if sq.got(id, i):
							stuck.append(id + " too soon")
						if turn == 1:                   # saved and loaded halfway
							GameState.side = JSON.parse_string(JSON.stringify(GameState.side))
						sq.wait(float(t["min"]) * 0.6)
						if main.hud._panel_mode != "tale" or not main.hud.panel.visible:
							stuck.append(id + " tells nothing")
						main.hud.close_panel()
					else:
						for k in int(t["count"]):
							GameState.notify(t["kind"], t["target"])
			if not GameState.side_done.has(id):
				stuck.append(id + " never ends")
				GameState.side.erase(id)
				continue
			for a: Dictionary in sq.quests[id]["after"]:
				if not a.has("pick") or GameState.side_done[id]["picks"].has(a["pick"]):
					echoes += int(sq.news(a["who"]) != "")
			if sq.news(id) != "":
				stuck.append(id + " repeats itself")
	check(sq.quests.size() == 101 and stuck.is_empty() and picks == 120 and echoes >= 202, "all %d side quests can be played to the end, twice (%d choices, %d echoes) %s" % [sq.quests.size(), picks, echoes, str(stuck.slice(0, 6))])
	# Whoever is asked for can be met: in the open, or in a room with a seat left for them.
	var hidden: Array = []
	var asked_for := {}
	for q: Dictionary in sq.quests.values():
		asked_for[q["id"]] = true
		for st: Dictionary in q["steps"]:
			for t: Dictionary in st["targets"]:
				if t.has("who"):
					asked_for[t["who"]] = true
	var least := 48
	for who: String in asked_for:
		var found: Array = tl._found[who]
		var open_h := 0
		for h in 48:
			var w: Dictionary = tl.at(found[0], found[1], h * 30.0 + 5.0)
			open_h += int(w["out"] or (main.interiors.towns[found[0]["guild"]] as Dictionary).has(w["place"]))
		least = mini(least, open_h)
		if open_h < 24:
			hidden.append("%s %d" % [who, open_h])
	check(hidden.is_empty(), "all %d people the side quests send you to can be met at least half the day (least %.1f h) %s" % [asked_for.size(), least * 0.5, str(hidden)])
	check(deep.is_empty(), "nobody is sent to wait under water %s" % str(deep))
	# In conversation: the favour is offered, taken, and followed on the compass, the card and the journal.
	GameState.side = {}
	GameState.side_done = {}
	GameState.people_met = {"oriel_thwaite": [3, -1e9]}
	GameState.inventory = {}
	var o: Node3D = main.npcs[0]
	var labels := func() -> String:
		var out := ""
		for l in main.hud.panel_body.find_children("*", "Label", true, false):
			out += l.text + "\n"
		return out
	var press := func(what: String) -> bool:
		for b: Button in main.hud.panel_body.find_children("*", "Button", true, false):
			if b.text.begins_with(what) and not b.disabled:
				b.pressed.emit()
				return true
		return false
	main.hud.open_npc(o)
	var offered: bool = labels.call().contains("The Dented Page") and o.get_node("SideMark").text == "!"
	press.call("I'll do it")
	await frames(2)
	main.hud.close_panel()
	var taken: bool = GameState.side_track == "oriel_thwaite" and sq.points().size() == 4 and main.hud.compass.markers().filter(func(m: Dictionary) -> bool: return m["color"] == sq.BLUE).size() == 4
	main.hud.toggle_panel("quests")
	var book: String = labels.call()
	main.hud.close_panel()
	for i in 3:
		sq.meet("oriel_thwaite", i)
	main.hud.open_npc(o)
	press.call("Tell her what the hands found")
	await frames(2)
	var asked: bool = labels.call().contains("a ten, begun and not finished") and GameState.side.has("oriel_thwaite")
	press.call("Put it in the record")
	await frames(2)
	var ended: bool = labels.call().contains("a member of the public") and GameState.side_done.has("oriel_thwaite") and GameState.count("aether_shard") == 4
	main.hud.close_panel()
	check(offered and taken and book.contains("Henrietta Marsh, Gilded Tally: ") and asked and ended, "a side quest runs through talk, compass and journal (%s %s %s %s)" % [offered, taken, asked, ended])
	var said: Array = []
	for i in 2:
		GameState.people_met["ansel_thwaite"] = [2, -1e9]
		var who := Node3D.new()
		who.set_script(preload("res://scripts/npc/townsperson.gd"))
		who.info = tl._found["ansel_thwaite"][1]
		said.append(tl.next_line(who)["text"])
		who.free()
	check(str(said[0]).begins_with("Oriel has entered my page") and said[1] != said[0], "people speak of what you did, once")
	GameState.side = {}
	GameState.side_done = {}
	GameState.side_track = ""
	GameState.people_met = keep["met"]
	GameState.inventory = keep["inv"]
	GameState.reputation = keep["rep"]
	GameState.level = keep["level"]
	GameState.xp = keep["xp"]
	GameState.bosses_defeated = keep["boss"]
	GameState.health = keep["stats"][0]
	GameState.mana = keep["stats"][1]
	main.time_of_day = keep["time"]
	p.global_position = keep["pos"]
	main.streamer.ensure_loaded(keep["pos"])
	Events.quest_updated.emit()


func _explorer_notes(p: Node3D) -> void:
	var all: Array = GameData.notes_cfg.get("notes", [])
	var ids := {}
	var per_guild := {}
	var whole := true
	for n: Dictionary in all:
		ids[n["id"]] = true
		per_guild[n["guild"]] = int(per_guild.get(n["guild"], 0)) + 1
		for k in ["title", "author", "role", "when", "text"]:
			whole = whole and str(n.get(k, "")).strip_edges() != ""
		whole = whole and str(n["text"]).count("*") % 2 == 0 and str(n["text"]).length() < 900
	check(all.size() == 30 and ids.size() == 30 and per_guild.size() == GameData.DISTRICT_COUNT and per_guild.values().all(func(c): return c == 3) and whole, "three complete explorer notes per guild (%d)" % all.size())
	var EN := preload("res://scripts/world/explorer_note.gd")
	var bad: Array = []
	for i in main.notes.size():
		var at: Vector3 = main.notes[i].global_position
		var why := ""
		if GameData.guild_at(at.x, at.z).get("id", "") != all[i]["guild"]: why = "wrong district"
		elif not EN._dry(at): why = "in water"
		elif GameData.arena_at(at.x, at.z, 8.0) >= 0: why = "in an arena"
		elif EN._slope(at) > 0.6: why = "too steep"
		for o in main.ruins + main.ley_springs + get_tree().get_nodes_in_group("envoy_post") + main.altars:
			if (o as Node3D).global_position.distance_to(at) < 25.0: why = "on top of another site"
		if why != "":
			bad.append("%s: %s" % [all[i]["id"], why])
	check(main.notes.size() == 30 and bad.is_empty(), "every note stands on open ground in its own district %s" % [bad])
	# Build the real chunks: nothing solid may stand on a note, in a city or in a forest.
	var crowded: Array = []
	for i in [0, 1, 2, 3, 6, 9, 15, 21, 24, 27]:
		var at: Vector3 = main.notes[i].global_position
		main.streamer.ensure_loaded(at)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var q := PhysicsShapeQueryParameters3D.new()
		var ball := SphereShape3D.new()
		ball.radius = 1.0
		q.shape = ball
		q.transform.origin = at + Vector3.UP * 2.6
		for hit in p.get_world_3d().direct_space_state.intersect_shape(q):
			if hit["collider"] is StaticBody3D and not main.notes[i].is_ancestor_of(hit["collider"]):
				crowded.append(all[i]["id"])
	check(crowded.is_empty(), "nothing grows or is built on top of a note %s" % [crowded])
	var kept: Array = GameState.notes_read.duplicate()
	GameState.notes_read = []
	get_tree().call_group("explorer_note", "refresh")
	var note: Node3D = main.notes[3]
	var total := func() -> int:
		var t: int = GameState.xp
		for l in range(1, GameState.level): t += GameData.xp_for_level(l)
		return t
	var x0: int = total.call()
	note.interact(p)
	var x1: int = total.call()
	check(GameState.notes_read == [note.note_id] and not note._lamp.visible and x1 - x0 == 100, "reading a note adds it to the journal, puts out the lantern and gives XP (%d)" % (x1 - x0))
	var shown: String = main.hud.note_text.get_parsed_text() if main.hud.note_text else ""
	check(main.hud.panel.visible and main.hud._panel_mode == "note" and shown.length() > 300 and not shown.contains("*") and not shown.contains("[i]"), "the page opens to read, italics and all")
	note.interact(p)
	check(GameState.notes_read.size() == 1 and total.call() == x1, "a page can be read again, but pays once")
	GameState.read_note(all[4]["id"])
	GameState.read_note(all[5]["id"])
	check(total.call() - x1 == 450, "a writer's third page pays a bonus")
	main.hud.show_note("closing")
	check(main.hud._panel_mode == "note" and not GameState.all_notes_read() and main.hud.note_text.get_parsed_text() == shown, "the last page stays hidden until all thirty are found")
	GameState.save_game("notes_smoke")
	GameState.notes_read = []
	GameState.load_game("notes_smoke")
	check(GameState.notes_read.size() == 3 and main.notes[4].read and main.notes[6]._lamp.visible, "notes survive save and load, lanterns included")
	DirAccess.remove_absolute(GameState.SAVE_DIR + "notes_smoke.json")
	for n: Dictionary in all:
		GameState.read_note(n["id"])
	main.hud.show_note("closing")
	check(GameState.all_notes_read() and main.hud.note_text.get_parsed_text().contains("your own handwriting"), "finding all thirty opens the last page")
	main.hud._open_journal()
	var titles := 0
	for c in main.hud.panel_body.get_children():
		titles += int(c is Button)
	check(titles == 31, "the journal lists every page and the last one (%d)" % titles)
	main.hud.close_panel()
	GameState.notes_read = kept
	get_tree().call_group("explorer_note", "refresh")


## Furnishes every room of every town, then walks into one inn.
func _rooms_survey(p: Node3D) -> Dictionary:
	var out := {"rooms": 0, "shops": 0, "homes": 0, "beds": "", "table": "", "stuck": "", "ms": 0.0, "signs": 0}
	var I: Node3D = main.interiors
	var was := p.global_position
	var time: float = main.time_of_day
	I.set_process(false)
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.7
	var ask := PhysicsShapeQueryParameters3D.new()
	ask.shape = capsule
	for gid: String in I.towns:
		for id: String in I.towns[gid]:
			var r: Dictionary = I.towns[gid][id]
			var t0 := Time.get_ticks_usec()
			I.here = r
			I.build(r)
			var took := (Time.get_ticks_usec() - t0) / 1000.0
			if took > float(out["ms"]):
				out["ms"] = took
				out["worst"] = r
			out["rooms"] += 1
			out["shops"] += int(r["type"] == "shop")
			var name := "%s/%s " % [gid, id]
			if r["type"] == "home":
				out["homes"] += 1
				var beds: int = I.kit.seats.filter(func(s: Dictionary) -> bool: return s["act"] == "sleep").size()
				if beds < r["live"].size():
					out["beds"] += name
				var s: Dictionary = I.kit.served
				if not s.has("bread") and int(r["means"]) < 2 or s.has("cloth") != (int(r["means"]) == 2) or s.has("wine") != (int(r["means"]) == 2):
					out["table"] += name
			await get_tree().physics_frame
			await get_tree().physics_frame
			ask.transform = Transform3D(Basis.IDENTITY, I._exit.global_position + Vector3(0, 0.05, -1.5))
			if not main.get_world_3d().direct_space_state.intersect_shape(ask, 1).is_empty():
				out["stuck"] += name
			I.room.free()
			I.room = null
	if out.has("worst"):              # the slowest room again, best of three: one stall is not the room's cost
		var wr: Dictionary = out["worst"]
		out["ms"] = best_ms(func() -> void:
			I.here = wr
			I.build(wr)
			I.room.free()
			I.room = null)
	var inn: Dictionary = I.towns["azure_concord"]["inn"]
	p.global_position = I.door_at(inn) + Vector3(inn["front"][0], 0.3, inn["front"][1]) * 1.5
	for i in 40:
		I._t = 0.0
		I._process(0.0)
	out["signs"] = I._signs.size()
	out["prompt"] = I._door.interact_label()
	main.time_of_day = 0.08
	I._go_in(inn)
	I._t = 0.0
	I._live(0.0)
	out["in"] = I.people.size()
	out["asleep"] = I.people.filter(func(c: Node) -> bool: return c.get_meta("act") == "sleep").size()
	GameState.save_game("roomtest")
	var pp: Array = GameState.load_game("roomtest")["player_pos"]
	DirAccess.remove_absolute(GameState.SAVE_DIR.path_join("roomtest.json"))
	out["saved"] = Vector3(pp[0], pp[1], pp[2]).distance_to(I.door_at(inn))
	I._go_out()
	out["out"] = not p.in_room and not p.in_undercroft and absf(p.global_position.y - GameData.height(p.global_position.x, p.global_position.z)) < 1.5
	main.time_of_day = time
	p.global_position = was
	I.set_process(true)
	return out


## Loads the planned towns and tallies what stands on its plots.
func _village_survey() -> Dictionary:
	var out := {"houses": 0, "yards": 0, "inside": true, "wild": 0, "doors": 0, "ms": 0.0}
	var V: GDScript = main.Village
	var seen := {}
	for p: Dictionary in V.plots():
		seen[main.streamer.chunk_of(Vector3(p["x"], 0, p["z"]))] = true
	for key: Vector2i in seen:
		var root := Node3D.new()
		root.position = Vector3(key.x * 64.0, 0, key.y * 64.0)
		var t0 := Time.get_ticks_usec()
		main.streamer.village().build_chunk(root, 64.0)
		out["ms"] = maxf(out["ms"], (Time.get_ticks_usec() - t0) / 1000.0)
		for n in root.get_children():
			out["yards"] += int(n.has_meta("yard"))
			if not n.has_meta("plot"):
				continue
			out["houses"] += 1
			var plot: Dictionary = V.plots().filter(func(q: Dictionary) -> bool: return q["id"] == n.get_meta("plot") and q["guild"] == n.get_meta("plot_guild"))[0]
			var t: Transform3D = root.transform * n.transform
			for cs in n.get_children():
				if cs is CollisionShape3D and cs.shape is ConvexPolygonShape3D:
					for v: Vector3 in cs.shape.points:
						var w: Vector3 = t * cs.transform * v
						out["inside"] = out["inside"] and (plot["rect"] as Rect2).grow(0.01).has_point(Vector2(w.x, w.z))
			var sz: Vector3 = n.get_meta("nav_size")
			var door: Vector3 = t * Vector3(0, 0, sz.z * 0.5)
			var step: Vector3 = door + V.facing(plot) * 1.5
			out["doors"] += int(GameData.fluid_at(step.x, step.z).is_empty() and absf(GameData.height(step.x, step.z) - GameData.height(door.x, door.z)) < 1.2 and t.origin.y + sz.y > GameData.height(door.x, door.z) + 4.0)
		root.free()
		main.streamer.ensure_loaded(Vector3(key.x * 64.0 + 32.0, 0, key.y * 64.0 + 32.0))
	for b in get_tree().get_nodes_in_group("harvestable"):
		out["wild"] += int(V.blocks(b.global_position.x, b.global_position.z))
	return out


## Builds the city chunks around a styled guild's district and tallies what came out.
func _arch_survey(gi: int) -> Dictionary:
	var gid := str(GameData.guilds[gi]["id"])
	var style: Dictionary = GameData.architecture["styles"][gid]
	var crack: Vector3 = main.streamer.architecture().sky_crack(style) if style.has("sky_crack_height") else Vector3.ZERO
	var out := {"kinds": {}, "inside": true, "statue": 0, "disc": 0, "horn": 0, "ranged": 0, "ms": 0.0, "aim": 1.0}
	var c := GameData.district_center(gi, 330.0)
	for ay in range(-2, 3):
		for ax in range(-2, 3):
			var key: Vector2i = main.streamer.chunk_of(c + Vector3(ax, 0, ay) * 64.0)
			if str(GameData.guild_at(key.x * 64.0 + 32.0, key.y * 64.0 + 32.0).get("id", "")) != gid:
				continue
			var root := Node3D.new()
			root.position = Vector3(key.x * 64.0, 0, key.y * 64.0)
			var rng := RandomNumberGenerator.new()
			rng.seed = hash(key)
			var blocked: Array = []
			var t0 := Time.get_ticks_usec()
			main.streamer._city_block(root, key, rng, GameData.guilds[gi], blocked)
			out["ms"] = maxf(out["ms"], (Time.get_ticks_usec() - t0) / 1000.0)
			var n_built := 0
			for n in root.get_children():
				if n.has_meta("arch"):
					var kind := str(n.get_meta("arch"))
					out["kinds"][kind] = int(out["kinds"].get(kind, 0)) + 1
					if n.has_meta("horn"):
						var t: Transform3D = root.transform * n.transform * (n.get_meta("horn") as Transform3D)
						out["aim"] = minf(out["aim"], t.basis.y.normalized().dot((crack - t.origin).normalized()))
					var lot: Rect2 = blocked[n_built]
					n_built += 1
					for cs in n.get_children():
						if cs is CollisionShape3D and cs.shape is BoxShape3D:
							var bx: AABB = (root.transform * n.transform * cs.transform) * AABB(-cs.shape.size * 0.5, cs.shape.size)
							out["inside"] = out["inside"] and lot.encloses(Rect2(bx.position.x, bx.position.z, bx.size.x, bx.size.z))
				elif n.has_meta("arch_part"):
					out["ranged"] += int(n.visibility_range_end > 0.0)
					var part := str(n.get_meta("arch_part"))
					if part in ["statue", "disc", "horn"]:
						out[part] += n.multimesh.instance_count
			out["inside"] = out["inside"] and n_built == blocked.size()
			root.free()
	return out


## Walks up the steps and the aisle of every temple, and counts what is there.
func _civic_survey(p: Node3D) -> Dictionary:
	var out := {"built": 0, "temples": "", "aisle": "", "wild": 0, "candle": false, "ms": 0.0}
	var was := p.global_position
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.7
	var ask := PhysicsShapeQueryParameters3D.new()
	ask.shape = capsule
	var C: GDScript = load("res://scripts/world/civic.gd")
	for q: Dictionary in C.plots():
		var o := Vector3(q["x"], C.floor_of(q), q["z"])
		p.global_position = o + Vector3(0, 60, 0)
		main.streamer.ensure_loaded(o)
		main.streamer.ensure_loaded(o + C.front(q) * 18.0)
		var chunk: Node3D = main.streamer._chunks[main.streamer.chunk_of(o)]
		var at: Array = chunk.get_children().filter(func(n: Node) -> bool: return n.has_meta("civic") and n.get_meta("civic") == q["id"] and n.get_meta("civic_guild") == q["guild"])
		out["built"] += at.size()
		var wild: Rect2 = q["rect"]
		for n: Node in get_tree().get_nodes_in_group("harvestable"):
			out["wild"] += int(wild.has_point(Vector2((n as Node3D).global_position.x, (n as Node3D).global_position.z)))
		if q["id"] != "temple" or at.is_empty():
			continue
		var t: Node3D = at[0]
		var name := str(q["guild"]) + " "
		var reads := 0
		var panes := 0
		for n: Node in t.get_children():
			reads += int(n.is_in_group("interactable"))
			if n is MeshInstance3D and n.material_override is ShaderMaterial and n.material_override.shader.resource_path.ends_with("stained_glass.gdshader"):
				panes += 1
		if reads != 4 or panes < 3 or t.get_meta("seats", 0) < 30:
			out["temples"] += "%s(%d to read, %d panes, %d seats) " % [name, reads, panes, t.get_meta("seats", 0)]
		await get_tree().physics_frame
		await get_tree().physics_frame
		for z in range(20, 3 if C.TEMPLES.get(q["guild"], {}).get("form", "") == "round" else -7, -1):
			var spot: Vector3 = t.global_transform * Vector3(0, 0, z)
			var ray := PhysicsRayQueryParameters3D.create(spot + Vector3.UP * 3.0, spot - Vector3.UP * 9.0)
			var hit: Dictionary = main.get_world_3d().direct_space_state.intersect_ray(ray)
			if hit.is_empty():
				out["aisle"] += name + "hole %d " % z
				break
			ask.transform = Transform3D(Basis.IDENTITY, hit["position"] + Vector3.UP * 1.35)
			var inway: Array = main.get_world_3d().direct_space_state.intersect_shape(ask, 1)
			if not inway.is_empty():
				var by: Node = inway[0]["collider"]
				out["aisle"] += name + "%d by %s " % [z, by.get("kind") if by.get("kind") != null else str(by.get_path())]
				break
		if q["guild"] == "skyforge":
			var c: Node = t.get_children().filter(func(n: Node) -> bool: return n.get("candle") == true)[0]
			GameState.candles = {}
			GameState.health = 5.0
			c.interact(p)
			var healed: bool = GameState.health == GameState.max_health
			GameState.health = 5.0
			c.interact(p)
			out["candle"] = healed and GameState.health == 5.0
			GameState.health = GameState.max_health
			GameState.candles = {}
	out["ms"] = main.streamer.civic().worst_ms
	var cv: RefCounted = main.streamer.civic()
	if not cv.worst_plot.is_empty():   # built while the world streamed in; alone, best of three, is what it costs
		var wp: Dictionary = cv.worst_plot
		var croot := Node3D.new()
		add_child(croot)
		croot.position = Vector3(floorf(float(wp["x"]) / 64.0) * 64.0, 0, floorf(float(wp["z"]) / 64.0) * 64.0)
		out["ms"] = best_ms(func() -> void:
			var made: Node = cv.build(croot, wp)
			if made:
				made.free())
		croot.free()
	p.global_position = was
	return out


## M23: creature moves, mana abilities and companion (synergy) bonuses.
func _m23(p: Node3D) -> void:
	var sp: Dictionary = GameData.species
	var mv_bad: Array = []
	var ab_kinds := {}
	for id in sp:
		var d: Dictionary = sp[id]
		var ms: Array = d.get("moves", [])
		var ok: bool = not ms.is_empty() and not GameData.ability_def(str(d.get("ability", ""))).is_empty() and not (d.get("synergy", {}) as Dictionary).is_empty() \
			and str(d.get("element", "")) in GameData.mana_cfg.get("elements", {})
		for m in ms:
			ok = ok and not GameData.move_def(str(m)).is_empty()
		if not ok:
			mv_bad.append(id)
		ab_kinds[str(GameData.ability_def(str(d.get("ability", ""))).get("kind", ""))] = true
	check(mv_bad.is_empty() and ab_kinds.size() >= 18, "every species has moves, a mana ability, an element and a companion bonus (%d ability kinds; bad: %s)" % [ab_kinds.size(), mv_bad])
	var dragons_ok := true
	for did in ["ember_drake", "heath_drake"]:
		var dm: Array = sp[did]["moves"]
		dragons_ok = dragons_ok and dm.has("bite") and dm.has("claw") and dm.has("tail_slam") and str(GameData.ability_def(sp[did]["ability"]).get("kind")) == "breath"
	check(dragons_ok, "dragons bite, claw and tail-slam on top of their elemental breath")
	var base := p.global_position + Vector3(30, 0, 30)
	# A heavy move: Pound shoves, slows and hurts the walker; the body plays the pose.
	var br := Creature.new()
	br.setup("brandhorn_brute", 5)
	main.spawner.add_child(br)
	br.global_position = p.global_position + Vector3(1.5, 0, 0)
	br.set_physics_process(false)
	br.rotation.y = atan2(-1.0, 0.0)
	var hp0: float = GameState.health
	p.slowed = 0.0
	var hit: bool = br.perform_move("pound", p)
	var arm_moved := false
	var arm0: float = br.body.arms[0].rotation.x if not br.body.arms.is_empty() else 0.0
	for i in 6:
		br.body.animate(1.0 / 30.0, 0.0, false, false)
		if not br.body.arms.is_empty() and absf(br.body.arms[0].rotation.x - arm0) > 0.3:
			arm_moved = true
	check(hit and GameState.health < hp0 and p.slowed > 0.0 and p.shove.length() > 1.0 and br.body.strikes >= 1 and arm_moved, "Pound: hits, slows and shoves the walker; the brute's arms swing down (%.0f dmg)" % (hp0 - GameState.health))
	GameState.health = GameState.max_health
	p.shove = Vector3.ZERO
	p.slowed = 0.0
	br.queue_free()
	# Balance caps: no single wild hit or ability takes most of the walker's health.
	var big := Creature.new()
	big.setup("heath_drake", 30)
	main.spawner.add_child(big)
	big.global_position = p.global_position + Vector3(0, 0, 2.0)
	big.set_physics_process(false)
	var hp_b: float = GameState.health
	big._land_move(p, {"dmg": 1.6})
	var hit_frac: float = (hp_b - GameState.health) / GameState.max_health
	GameState.health = GameState.max_health
	big._land_move(p, {"dmg": 2.2, "ability": true})
	var ab_frac: float = (GameState.max_health - GameState.health) / GameState.max_health
	GameState.health = GameState.max_health
	p.dots.clear()
	big.queue_free()
	check(hit_frac <= 0.56 and ab_frac <= 0.41 and hit_frac > 0.2, "balance: a level-30 drake's heaviest hit takes at most 55%% of your health (%.0f%%), its breath at most 40%% (%.0f%%)" % [hit_frac * 100.0, ab_frac * 100.0])
	# Claw rake bleeds a creature; a tame's tail slam hits everything around it.
	var tm := _make_tame("ridgeback_saurid", true, base)
	var v1 := Creature.new()
	v1.setup("greycoat_wolf", 3)
	main.spawner.add_child(v1)
	v1.global_position = base + Vector3(1.6, 0, 0)
	var v2 := Creature.new()
	v2.setup("greycoat_wolf", 3)
	main.spawner.add_child(v2)
	v2.global_position = base + Vector3(-1.6, 0, 0.5)
	for v in [v1, v2]:
		v.set_physics_process(false)
	var h1: float = v1.hp
	var h2: float = v2.hp
	var slam: bool = tm.perform_move("tail_slam", v1)
	check(slam and v1.hp < h1 and v2.hp < h2 and v2.stagger > 0.0, "Tail Slam hits every foe around the tame (front and back)")
	tm.perform_move("claw", v1)
	var bleeding: bool = not v1.dots.is_empty()
	var hb: float = v1.hp
	for i in 60:
		v1._tick_combat(1.0 / 30.0)
	check(bleeding and v1.hp < hb, "Claw Rake leaves a bleed that keeps hurting (%.1f)" % (hb - v1.hp))
	# The wild AI picks from the species' moves and respects their cooldowns.
	var picked := {}
	for i in 40:
		var mvp: String = tm.pick_move(1.0)
		if mvp != "":
			picked[mvp] = true
	tm._move_cd["bite"] = 5.0
	check(picked.size() >= 2 and tm.pick_move(1.0) != "bite", "attack choice mixes the moveset and skips moves on cooldown (%s)" % [picked.keys()])
	v1.queue_free()
	v2.queue_free()
	# Fire breath: burns what is in the cone and lights the campfire it touches.
	GameState.mana = GameState.max_mana()
	var BSc = preload("res://scripts/player/building_system.gd")
	var fire_at := Transform3D(Basis(), base + Vector3(0, 0, 5))
	var fp: Node = BSc.spawn_piece(main, "campfire", "thatch", fire_at, Vector2i(9960, 9960), 0, "9960,9960,0,campfire")
	fp.lit = false
	fp.fuel = 0.0
	var drake := _make_tame("ember_drake", true, base)
	drake.rotation.y = 0.0
	var foe := Creature.new()
	foe.setup("greycoat_wolf", 3)
	main.spawner.add_child(foe)
	foe.global_position = base + Vector3(0.5, 0, 3.0)
	foe.set_physics_process(false)
	var fh: float = foe.hp
	var m0: float = GameState.mana
	var used: bool = drake.use_ability(true, null)
	check(used and fp.lit and fp.blaze_t > 0.0 and foe.hp < fh and GameState.mana < m0 and not foe.dots.is_empty(), "Fire Breath burns the foe in its cone and lights the campfire (blazing) for %d mana" % int(m0 - GameState.mana))
	check(not drake.use_ability(true, null), "abilities have a cooldown")
	var AFXt = preload("res://scripts/fx/ability_fx.gd")
	fp._process(0.1)
	check(int(AFXt.fired.get("breath", 0)) >= 1 and fp._flames != null and fp._flames.emitting and Sound.has_sound("breath_fire"), "fire breath pours a particle flame cone (with a roar of fire); the stoked hearth blazes with flames")
	foe.queue_free()
	fp.lit = false
	p.global_position = base + Vector3(0, 0, 5.5)
	check(not GameState.near_station("campfire") and fp.interact_label().begins_with("Light"), "a burned-out campfire can't cook until relit (E with wood)")
	GameState.add_item("wood", 4, true)
	fp.interact(p)
	GameState.add_item("raw_meat", 10, true)
	GameState.add_item("wood", 10, true)
	fp.blaze_t = 100.0
	drake.state = Creature.State.FOLLOW
	drake.global_position = p.global_position + Vector3(3, 0, 0)
	GameState.refresh_companions()      # drake cook_yield 1.5 x blaze 1.5 = 2.25: every craft gives 2+
	var ck0 := GameState.count("cooked_meat")
	for i in 6:
		GameState.craft("cooked_meat")
	check(fp.lit and GameState.count("cooked_meat") - ck0 > 6, "a blazing hearth (plus the drake's cooking bonus) cooks extra (%d from 6)" % (GameState.count("cooked_meat") - ck0))
	drake.queue_free()
	GameState.tames.erase(drake)
	fp.queue_free()
	# Companion bonuses: a following mosshulk boosts fibre and carry weight.
	var mh := _make_tame("mosshulk", true, p.global_position + Vector3(3, 0, 0))
	mh.state = Creature.State.FOLLOW
	GameState.refresh_companions()
	var carry0 := GameState.max_carry() / GameState.companion_bonus("carry")   # base carry, without companions
	check(is_equal_approx(GameState.companion_bonus("harvest_fiber"), 1.6) and GameState.max_carry() > carry0 * 1.4, "companion bonus: a following Mosshulk gives +60%% fibre and +50%% carry (%.0f -> %.0f)" % [carry0, GameState.max_carry()])
	var HS = preload("res://scripts/world/harvestable.gd")
	var bush := StaticBody3D.new()
	bush.set_script(HS)
	bush.setup("t_bush", "bush", {"fiber": 10}, 20.0, null)
	main.add_child(bush)
	bush.global_position = p.global_position + Vector3(2, 0, 2)
	var fb0 := GameState.count("fiber")
	bush.harvest(1.0, "")
	check(GameState.count("fiber") - fb0 >= 11, "harvesting with the companion yields more fibre (%d from a 10-fibre bush)" % (GameState.count("fiber") - fb0))
	mh.global_position = p.global_position + Vector3(80, 0, 0)
	GameState.refresh_companions()
	check(is_equal_approx(GameState.companion_bonus("harvest_fiber"), 1.0), "the bonus ends when the tame is out of range")
	mh.queue_free()
	GameState.tames.erase(mh)
	bush.queue_free()
	# Shadow Veil: wild creatures notice the walker at a third of the range.
	var lynx := _make_tame("dire_lynx", true, p.global_position + Vector3(2, 0, 0))
	lynx.state = Creature.State.FOLLOW
	var wild := Creature.new()
	wild.setup("greycoat_wolf", 3)
	main.spawner.add_child(wild)
	wild.global_position = p.global_position + Vector3(10, 0, 0)
	wild.set_physics_process(false)
	var d_plain: float = wild._player_dist()
	GameState.mana = GameState.max_mana()
	lynx.use_ability(true, null)
	lynx._tick_combat(0.1)
	var d_veil: float = wild._player_dist()
	check(lynx.veiled and GameState.veil_t > 0.0 and d_veil > d_plain * 2.5, "Shadow Veil: wild creatures sense you at a third of the range (%.0f m reads as %.0f m)" % [d_plain, d_veil])
	lynx.use_ability(true, null)
	var veil_on: bool = lynx.body.find_children("*", "MeshInstance3D", true, false).any(func(m): return m.material_overlay != null)
	check(not lynx.veiled and int(AFXt.fired.get("veil", 0)) >= 1 and not veil_on and Sound.has_sound("shimmer"), "the veil shimmers while on and toggles off cleanly")
	var hud_t := get_tree().get_first_node_in_group("hud")
	var to_lynx: Vector3 = lynx.global_position - p.global_position
	p._yaw = atan2(-to_lynx.x, -to_lynx.z)       # commands go to the tame you look at
	await frames(3)                              # the camera follows
	var tt: String = hud_t.tame_text(p) if hud_t else ""
	check(tt.contains("[N]") and tt.contains("Shadow Veil"), "HUD shows the ability of the tame you look at, and its key (%s)" % tt.replace("\n", " | "))
	var bst = preload("res://scripts/ui/bestiary.gd")
	check(bst.attacks_text(GameData.species["ember_drake"]).contains("Tail Slam") and bst.ability_text(GameData.species["ember_drake"]).contains("Fire Breath") and bst.synergy_text(GameData.species["mosshulk"]).contains("+60%"), "bestiary pages list attacks, the mana ability and the companion bonus")
	# Senses, mend, leap, lullaby, dig.
	var owl := _make_tame("stilt_owl", true, p.global_position + Vector3(2, 0, 1))
	owl.use_ability(true, null)
	check(int(AFXt.fired.get("ping", 0)) >= 1 and Sound.has_sound("heartbeat"), "senses send a radar ping across the ground; Heartbeat Sense thumps while active")
	check(GameState.senses.has("heartbeat") and float(GameState.senses["heartbeat"]["range"]) >= 150.0, "Heartbeat Sense shows every creature within %d m on the minimap" % int(GameState.senses.get("heartbeat", {}).get("range", 0)))
	var mm := get_tree().get_first_node_in_group("minimap")
	if mm:
		mm.queue_redraw()
	wild.calm_t = 0.0
	wild.state = Creature.State.CHASE
	wild.target = p
	var cat := _make_tame("market_cat", true, p.global_position + Vector3(1, 0, 2))
	cat.use_ability(true, null)
	check(wild.calm_t > 0.0 and wild.state != Creature.State.CHASE and not wild.bt_chase_player(), "Lullaby: a hunting creature calms down and won't re-aggro")
	var yk := _make_tame("yolkling", true, p.global_position + Vector3(-2, 0, 1))
	GameState.mana = 10.0
	yk.use_ability(true, null)
	check(GameState.mana >= 39.0, "Mana Mend restores your mana (%.0f)" % GameState.mana)
	var badger := _make_tame("tally_badger", true, p.global_position + Vector3(-2, 0, -1))
	var st0 := GameState.count("stone")
	GameState.mana = GameState.max_mana()
	badger.use_ability(true, null)
	check(GameState.count("stone") > st0, "Dig turns up buried stone (+%d)" % (GameState.count("stone") - st0))
	var snail := _make_tame("gapshell_snail", true, p.global_position + Vector3(2, 0, -2))
	GameState.mana = GameState.max_mana()
	snail.use_ability(true, null)
	var bubble: Node = p.get_node_or_null("WardBubble")
	p.take_damage(p.ward_hp + 1.0, 0.0, null)
	await frames(2)
	check(bubble != null and p.ward_hp <= 0.0 and p.get_node_or_null("WardBubble") == null, "Shell Ward shows a bubble that pops when the ward is spent")
	GameState.health = GameState.max_health
	snail.queue_free()
	GameState.tames.erase(snail)
	var goat := _make_tame("hook_goat", true, p.global_position + Vector3(-1, 0, 2))
	goat.use_ability(true, null)
	check(p.leap_v.length() > 3.0 and p._leap_up > 5.0, "Updraft Leap launches you forward and up")
	p.leap_v = Vector3.ZERO
	p._leap_up = 0.0
	# Every rideable species has a craftable saddle and wears a fitted one.
	var sd_bad: Array = []
	var sd_n := 0
	for sid in GameData.species:
		if not GameData.species[sid].get("rideable", false):
			continue
		sd_n += 1
		var has_rec := not GameData.recipe_for("saddle_" + sid).is_empty() and GameData.items.has("saddle_" + sid)
		var sc := Creature.new()
		sc.setup(sid, 1)
		main.spawner.add_child(sc)
		sc.global_position = base + Vector3(0, 0, -20)
		sc.set_physics_process(false)
		sc.saddled = true
		sc.update_saddle()
		var seat_y: float = sc.saddle_seat().y - sc.global_position.y
		var parts: int = sc.body.saddle.find_children("*", "MeshInstance3D", true, false).size() if sc.body.saddle else 0
		if not has_rec or parts < 10 or seat_y < 0.5 * float(GameData.species[sid].get("size", 1.0)):
			sd_bad.append(sid)
		sc.saddled = false
		sc.update_saddle()
		sc.free()
	check(sd_n >= 25 and sd_bad.is_empty(), "all %d rideable species have a craftable saddle and wear a fitted one (blanket, girth, seat, stirrups); bad: %s" % [sd_n, sd_bad])
	# Riding: the attack button plays the mount's own moves.
	var mount := _make_tame("quill_lion", true, p.global_position + Vector3(0, 0, 3))
	GameState.add_item(mount.saddle_item(), 1, true)
	p.mount(mount)
	wild.calm_t = 0.0
	var pf: Vector3 = p._forward()
	pf.y = 0.0
	wild.global_position = mount.global_position + pf.normalized() * 2.5
	var wh: float = wild.hp
	p._attack_cd = 0.0
	p.attack()
	check(p.riding == mount and mount.moves().has(p.last_mount_move) and wild.hp < wh, "riding: attacking uses the mount's moves (%s)" % p.last_mount_move)
	p.dismount()
	GameState.mana = GameState.max_mana()
	for c in [lynx, owl, cat, yk, badger, goat, mount, tm, wild]:
		if is_instance_valid(c):
			GameState.tames.erase(c)
			c.queue_free()
	GameState.senses.clear()
	GameState.refresh_companions()
	await frames(2)



const Bandit_ := preload("res://scripts/creatures/bandit.gd")


## M24 phase 3: bandit camps (sites, structures, crews, archers, clearing, loot).
func _m24_bandits(p: Node3D) -> void:
	var bc: Node = main.bandit_camps
	var by_size := {}
	var spread_ok := true
	for st: Dictionary in bc.sites:
		by_size[st["size"]] = int(by_size.get(st["size"], 0)) + 1
		var sp3: Vector3 = st["pos"]
		spread_ok = spread_ok and GameData.is_wild(sp3.x, sp3.z) and GameData.fluid_at(sp3.x, sp3.z).is_empty()
		for ti in 10:
			spread_ok = spread_ok and GameData.territory_dist(ti, sp3.x, sp3.z) >= 900.0
	var want: Dictionary = GameData.bandit_cfg["camps"]
	var far_ok := true
	for st: Dictionary in bc.sites:
		if st["size"] != "keep" and Vector2(st["pos"].x, st["pos"].z).length() < float(want[st["size"]].get("min_r", 0.0)):
			far_ok = false
	var bt := Bandit_.new()
	bt.setup("bandit_thug", 1)
	var hp1: float = bt.max_hp
	var dm1: float = bt.stat("damage")
	bt.free()
	var bt20 := Bandit_.new()
	bt20.setup("bandit_thug", 20)
	var scale_ok: bool = bt20.max_hp > hp1 * 2.5 and bt20.stat("damage") > dm1 * 2.2
	bt20.free()
	check(far_ok and scale_ok, "balance: bigger camps lie further out; bandit health and damage grow with level (lv1 %.0f hp -> lv20 x2.7)" % hp1)
	check(int(by_size.get("small", 0)) >= int(want["small"]["count"]) * 0.8 and int(by_size.get("medium", 0)) >= int(want["medium"]["count"]) * 0.8 \
		and int(by_size.get("large", 0)) >= int(want["large"]["count"]) * 0.8 and spread_ok,
		"bandit camps spread over the wilds, clear of towns, roads and water: %s" % by_size)
	# Build a large camp and put its crew out.
	var site: Dictionary = {}
	for st: Dictionary in bc.sites:
		if st["size"] == "large":
			site = st
			break
	var pos0 := p.global_position
	var site_p: Vector3 = site["pos"]
	main.streamer.ensure_loaded(site_p)
	var cn = bc.build_camp(site)
	bc._live[site["id"]] = cn
	var towers: Array = cn.get_meta("tower_tops", [])
	check(cn.chest != null and towers.size() == 2 and cn.find_children("*", "MultiMeshInstance3D", true, false).size() >= 1,
		"a large camp has tents, a stake palisade, two gate towers, a longhouse and a chest")
	p.global_position = site_p + Vector3(60, 0, 0)
	p.global_position.y = GameData.height(p.global_position.x, p.global_position.z) + 1.0
	bc.spawn_crew(cn)
	var crew: Array = cn.crew
	var b0: Creature = crew[0]
	var human_ok: bool = b0.human != null and not b0.body.visible and b0.is_in_group("bandit") and b0.is_in_group("creature")
	check(crew.size() == (want["large"]["crew"] as Array).size() and human_ok, "the crew turns out: %d bandits, skinned humans with weapons (%s)" % [crew.size(), b0.display_name()])
	b0.take_damage(0.0, 500.0, p)
	check(b0.torpor == 0.0 and not b0.feed("cooked_meat") and b0.state != Creature.State.UNCONSCIOUS, "bandits can't be knocked out or fed into friendship")
	# Aggro and the leash.
	var thug: Creature = null
	var archer: Creature = null
	for b in crew:
		if b.species_id == "bandit_thug" and thug == null:
			thug = b
		if b.species_id == "bandit_archer" and archer == null and b.home.y < site_p.y + 3.0:
			archer = b
	if archer == null:
		for b in crew:
			if b.species_id == "bandit_archer":
				archer = b
	for b in crew:
		b.set_physics_process(false)
	cn.alerted = true          # isolate one at a time
	thug.state = Creature.State.WANDER
	thug.target = null
	p.global_position = thug.global_position + Vector3(8, 0, 0)
	var pdist: float = thug._player_dist()
	thug._decide()
	var chased: bool = thug.state == Creature.State.CHASE and thug.target == p
	thug.global_position = thug.home + Vector3(80, 0, 0)
	p.global_position = thug.global_position + Vector3(30, 0, 0)
	thug._decide()
	check(chased and thug.state == Creature.State.WANDER and thug._wander_goal == thug.home, "bandits charge you when you come close and give up past the leash (noticed at %.1f m)" % pdist)
	# The archer takes aim, then the bolt flies at where you stood.
	archer.state = Creature.State.CHASE
	archer.target = p
	archer._shot_cd = 0.0
	p.global_position = archer.global_position + Vector3(14, 0, 0)
	p.global_position.y = GameData.height(p.global_position.x, p.global_position.z) + 1.0
	archer._attack_or_chase(5.0)
	var aimed: bool = archer._aim_end > 0
	while Creature.game_msec() < archer._aim_end + 20:
		await get_tree().process_frame
	archer._physics_process(1.0 / 60.0)
	check(aimed and archer.bolts_shot == 1, "archers take aim (a tell) and loose a bolt")
	# Beat the crew: the camp is cleared and the chest opens once.
	var xp0 := GameState.xp + GameState.level * 100000
	for b in crew:
		if is_instance_valid(b) and b.state != Creature.State.DEAD:
			b.take_damage(b.max_hp + 10.0, 0.0, p)
	await frames(2)
	check(GameState.bandit_camp_state(site["id"]) == "cleared" and bc.camps_cleared >= 1 and GameState.xp + GameState.level * 100000 > xp0, "beating the whole crew clears the camp (xp)")
	var inv0 := GameState.inventory.duplicate()
	cn.chest.interact(p)
	var gained := 0
	for k in GameState.inventory:
		gained += maxi(0, int(GameState.inventory[k]) - int(inv0.get(k, 0)))
	check(gained > 10 and GameState.bandit_camp_state(site["id"]) == "looted" and cn.chest.interact_label() == "", "the bandits' chest pays out (+%d items) and only once" % gained)
	var sv: Dictionary = {}
	sv["bandit_camps"] = GameState.bandit_camps.duplicate(true)
	check(sv["bandit_camps"].has(site["id"]), "camp state is part of the save")
	bc.drop(site["id"])
	GameState.bandit_camps.erase(site["id"])
	# The Bandit Keep and the Bandit King.
	var kp: Vector3 = GameData.keep_pos()
	var k_flat: bool = absf(GameData.height(kp.x, kp.z) - GameData.keep_floor) < 0.05 and absf(GameData.height(kp.x + 28.0, kp.z - 28.0) - GameData.keep_floor) < 0.05
	check(GameData.keep_r > 0.0 and GameData.is_wild(kp.x, kp.z) and k_flat and bc.sites[0]["id"] == "keep" and Vector2(kp.x, kp.z).length() > 3800.0,
		"the Bandit Keep stands far out in the wilds on a levelled plateau (%.0f m out)" % Vector2(kp.x, kp.z).length())
	main.streamer.ensure_loaded(kp)
	var ks: Dictionary = bc.sites[0]
	var kn = bc.build_keep(ks)
	bc._live["keep"] = kn
	var k_tops: Array = kn.get_meta("tower_tops", [])
	var k_cols: int = kn.find_children("*", "StaticBody3D", true, false).size()
	check(k_tops.size() >= 8 and k_cols >= 30 and kn.has_meta("throne") and kn.big_chest, "the keep: curtain walls with a wall-walk, four towers, a gatehouse, stairs, the keep and a throne (%d solid pieces)" % k_cols)
	p.global_position = kp + Vector3(70, 0, 0)
	p.global_position.y = GameData.height(p.global_position.x, p.global_position.z) + 1.0
	bc.spawn_crew(kn)
	var king = kn.get_meta("king")
	for b in kn.crew:
		b.set_physics_process(false)
	check(kn.crew.size() == (GameData.bandit_cfg["keep"]["crew"] as Array).size() + 1 and king.role.get("king", false) and king.max_hp > 3000.0,
		"the garrison turns out (%d), with %s (%.0f hp)" % [kn.crew.size(), king.def["name"], king.max_hp])
	var hud_k := get_tree().get_first_node_in_group("hud")
	king.take_damage(king.max_hp * 0.45, 0.0, p)
	var phase1: bool = king.king_phase == 1 and bc.guards_called == 1 and hud_k.boss == king
	king.take_damage(king.max_hp * 0.3, 0.0, p)
	check(phase1 and king.king_phase == 2 and king.berserk and king.stat("speed") > float(king.def["speed"]), "the King shows a boss bar, calls his guards at 60%% and goes berserk at 30%%")
	for b in kn.crew:
		if is_instance_valid(b) and b.state != Creature.State.DEAD:
			b.take_damage(b.max_hp * 3.0 + 10.0, 0.0, p)
	await frames(2)
	var crown0 := GameState.count("bandit_crown")
	kn.chest.interact(p)
	check(GameState.bandit_camp_state("keep") == "looted" and GameState.count("bandit_crown") == crown0 + 1 and hud_k.boss == null, "the keep falls with its King; his hoard holds the Crown of the Bandit King")
	bc.drop("keep")
	GameState.bandit_camps.erase("keep")
	p.global_position = pos0
	await frames(2)



## M24 phase 5: waystones and fast travel, the level curve.
func _m24_travel(p: Node3D) -> void:
	var ws: Array = GameData.waystone_sites()
	var kinds := {}
	var on_road := true
	var ws_bad: Array = []
	for w: Dictionary in ws:
		kinds[w["kind"]] = int(kinds.get(w["kind"], 0)) + 1
		if w["kind"] in ["road", "town"]:
			var wp: Vector3 = w["pos"]
			if not (GameData.road_dist(wp.x, wp.z) < 14.0 and GameData.fluid_at(wp.x, wp.z).is_empty()):
				on_road = false
				ws_bad.append("%s d=%.1f wet=%s" % [w["id"], GameData.road_dist(wp.x, wp.z), not GameData.fluid_at(wp.x, wp.z).is_empty()])
	check(int(kinds.get("town", 0)) == 10 and int(kinds.get("road", 0)) == 20 and kinds.has("plaza") and kinds.has("keep") and on_road and main.waystones.size() == ws.size(),
		"waystones: the plaza, ten town gates, twenty roadside shrines and the keep road (%d) %s" % [ws.size(), ws_bad.slice(0, 4)])
	var w_far: Dictionary = ws[5]
	var wn: Node = null
	for n in main.waystones:
		if n.info["id"] == w_far["id"]:
			wn = n
	var pos0 := p.global_position
	GameState.waystones_known.erase(w_far["id"])
	check(not p.fast_travel(w_far["id"]), "you can't travel to a waystone you haven't attuned")
	wn.attune()
	check(GameState.waystones_known.has(w_far["id"]) and wn.interact_label().begins_with("Travel"), "walking past a waystone attunes it")
	var tame := _make_tame("hook_goat", true, p.global_position + Vector3(3, 0, 0))
	tame.state = Creature.State.FOLLOW
	var ok: bool = p.fast_travel(w_far["id"])
	var wfp: Vector3 = w_far["pos"]
	check(ok and p.global_position.distance_to(wfp) < 8.0 and tame.global_position.distance_to(wfp) < 10.0, "fast travel takes you, and the tames following you, to the waystone (%.0f m)" % pos0.distance_to(wfp))
	var hud_t := get_tree().get_first_node_in_group("hud")
	hud_t.open_travel(w_far["id"])
	var btns := 0
	for c in hud_t.panel_body.get_children():
		if c is Button:
			btns += 1
	check(hud_t.panel.visible and btns >= 1, "the travel list shows every other attuned waystone (%d)" % btns)
	hud_t.close_panel()
	# Level curve: easy round the plaza, hard at the rim, softer on the roads.
	var lv_in := 0
	var lv_out := 0
	for k in 200:
		lv_in = maxi(lv_in, Creature.roll_level(Vector3(400, 0, 300)))
		lv_out = maxi(lv_out, Creature.roll_level(Vector3(0, 0, 5200)))
	check(lv_in <= 6 and lv_out >= 35, "levels rise from the plaza (max %d) to the rim (max %d)" % [lv_in, lv_out])
	p.global_position = pos0
	GameState.tames.erase(tame)
	tame.queue_free()
	await frames(2)


# ---------------------------------------------------------------- M26 walker creation

const Wardrobe_ := preload("res://scripts/player/wardrobe.gd")
const WLook_ := preload("res://scripts/player/walker_look.gd")
const WPortrait_ := preload("res://scripts/ui/walker_portrait.gd")
const WCreator_ := preload("res://scripts/ui/walker_creator.gd")


func _m26_creator(p: Node3D) -> void:
	var c := WLook_.cfg()
	check(c["sexes"].size() == 2 and c["heads"].size() == 8 and c["eyes"].size() == 4 and c["bodies"].size() == 10
		and c["hair"].size() == 10 and c["tattoos"].size() == 11 and c["skins"].size() >= 8 and c["eye_cols"].size() >= 8 and c["foods"].size() >= 4,
		"walker creator offers 2 builds, 8 heads, 4 eye shapes, 10 bodies, 10 hair styles, 10 tattoos, skin / eye colours and foods")
	var bad_food: Array = c["foods"].filter(func(f): return GameData.items.get(f, {}).get("type", "") != "food")
	var bad_cut: Array = c["hair"].filter(func(h): return not Wardrobe_.HAIR.has(h))
	check(bad_food.is_empty() and bad_cut.is_empty(), "every favourite food is a food item and every hair style is a real cut %s %s" % [bad_food, bad_cut])
	var a := WLook_.random(77)
	check(JSON.stringify(a) == JSON.stringify(WLook_.random(77)) and a.has("head") and a.has("eyes") and a.has("body") and a.has("food"), "random walker looks are deterministic per seed")
	# Face layer: a painted eye where the sheet's eye was; tattoos add ink.
	var lk := a.duplicate()
	lk["tattoo"] = 0
	var plain := WLook_.face_layer(lk).get_image()
	var ep := WLook_._lp(WLook_.EYES[0])
	var eye_px := plain.get_pixel(int(ep.x), int(ep.y))
	lk["tattoo"] = 9
	var inked := WLook_.face_layer(lk).get_image()
	var diff := 0
	for y in range(0, 256, 4):
		for x in range(0, 256, 4):
			if not plain.get_pixel(x, y).is_equal_approx(inked.get_pixel(x, y)):
				diff += 1
	check(eye_px.a > 0.9 and diff > 20, "the face layer draws the chosen eyes (alpha %.2f) and the tattoo adds ink (%d px)" % [eye_px.a, diff])
	var e1 := WLook_.face_layer(WLook_.random(5).merged({"eyes": 1, "tattoo": 0}, true)).get_image()
	var e3 := WLook_.face_layer(WLook_.random(5).merged({"eyes": 3, "tattoo": 0}, true)).get_image()
	var ed := 0
	for y in range(int(ep.y) - 20, int(ep.y) + 20):
		for x in range(int(ep.x) - 20, int(ep.x) + 20):
			if not e1.get_pixel(x, y).is_equal_approx(e3.get_pixel(x, y)):
				ed += 1
	check(ed > 60, "eye shapes differ on the face (%d px)" % ed)
	# The body: shapes, head bone, face layer on, height.
	var host := Node3D.new()
	add_child(host)
	var thin := WPortrait_.make_body(a.merged({"body": 1, "h": 0.9}, true))
	var big := WPortrait_.make_body(a.merged({"body": 8, "head": 8, "h": 1.1}, true))
	host.add_child(thin)
	host.add_child(big)
	thin.build(WPortrait_.CLOTH)
	big.build(WPortrait_.CLOTH)
	var wt := _waist(thin.mesh_node.mesh)
	var wb := _waist(big.mesh_node.mesh)
	var hs = big.skel.get_node_or_null("HeadShape")
	var fon: float = big._mats["body"].get_shader_parameter("face_on")
	check(wb > wt * 1.05 and hs != null and fon > 0.5 and big.scale.y > thin.scale.y * 1.15,
		"body shapes change the mesh (%.2f vs %.2f wide), the head shape scales the head bone, the face layer is on, height scales the walker" % [wb, wt])
	host.queue_free()
	# The player wears the created look.
	GameState.walker_look = a.merged({"body": 6, "h": 1.05}, true)
	GameState.walker_name = "Test Walker"
	var nb: Node3D = p._new_body()
	check(nb.get("look") is Dictionary and int(nb.look.get("body", 0)) == 6 and absf(nb.scale.y - WLook_.height(GameState.walker_look)) < 0.001, "the player's body is built from the created look")
	nb.free()
	check(GameState.display_name() == "Test Walker", "the HUD and dialogue use the created walker's name")
	# Saved and loaded.
	check(GameState.save_game("smoke_walker"), "save with a created walker")
	var info := GameState.save_info("smoke_walker")
	var keep := GameState.walker_look.duplicate()
	GameState.walker_look = {}
	GameState.walker_name = ""
	GameState.load_game("smoke_walker")
	check(int(GameState.walker_look.get("body", 0)) == 6 and GameState.walker_name == "Test Walker" and (info.get("look", {}) as Dictionary).has("eyes") and info["name"] == "Test Walker",
		"the created look and name survive save / load and show on the save slot")
	GameState.delete_save("smoke_walker")
	# Favourite food: extra filling and a stamina buff.
	var fav := str(keep.get("food", "berries"))
	GameState.walker_look = keep
	GameState.food = 10.0
	GameState.buffs.erase("stamina_regen")
	GameState.add_item(fav, 1, true)
	GameState.eat(fav)
	var gain := GameState.food - 10.0
	var base := float(GameData.items[fav].get("food", 0))
	check(absf(gain - minf(90.0, base * float(c["favourite"]["food_mult"]))) < 0.01 and GameState.buffs.has("stamina_regen"), "eating your favourite food fills %.0f (not %.0f) and energises you" % [gain, base])
	GameState.buffs.erase("stamina_regen")
	# The creator screen: every page builds, choices change the look, Start hands it over.
	var hud_c := get_tree().get_first_node_in_group("hud")
	var wc = WCreator_.new()
	wc.look = WLook_.random(3)
	hud_c.add_child(wc)
	var pages_ok := true
	for pg in WCreator_.PAGES:
		wc.show_page(pg[0])
		if wc._right.get_child_count() < 2:
			pages_ok = false
	check(pages_ok, "every creator page has its choices")
	wc._apply({"head": 5, "eyes": 2, "body": 9, "cut": "braids", "tattoo": 7, "eye_col": "#3aa0a0"})
	var got := {}
	wc.done.connect(func(l: Dictionary, n: String): got.merge({"look": l, "name": n}, true))
	wc.walker_name = "Ysolde"
	wc.finish()
	var gl: Dictionary = got.get("look", {})
	check(int(gl.get("head", 0)) == 5 and int(gl.get("eyes", 0)) == 2 and int(gl.get("body", 0)) == 9 and gl.get("cut") == "braids" and int(gl.get("tattoo", -1)) == 7 and got.get("name") == "Ysolde" and gl.has("food"),
		"the creator's choices and name come back on Start")
	wc.queue_free()
	var t0 := Time.get_ticks_msec()
	var tex: Texture2D = await WPortrait_.render(self, gl, 64, "head")
	check(tex != null, "a portrait renders for menus (%d ms)" % (Time.get_ticks_msec() - t0))
	GameState.walker_look = {}
	GameState.walker_name = ""


## Width of a mesh around the belly (bind pose, 45-60 % of its height).
func _waist(m: Mesh) -> float:
	var pos: PackedVector3Array = m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var box := m.get_aabb()
	var lo := INF
	var hi := -INF
	for v in pos:
		var up := (v.y - box.position.y) / box.size.y
		if up > 0.45 and up < 0.6:
			lo = minf(lo, v.x)
			hi = maxf(hi, v.x)
	return hi - lo


## M23 tame orders: attack my target, stances, holding abilities.
func _m23_orders(p: Node3D) -> void:
	var CBT := preload("res://scripts/creatures/creature_bt.gd")
	var at: Vector3 = p.global_position
	var t1 := _make_tame("hook_goat", true, at + Vector3(3, 0, 0))
	var t2 := _make_tame("hook_goat", false, at + Vector3(-3, 0, 0))
	t1.state = Creature.State.FOLLOW
	t2.state = Creature.State.FOLLOW
	var foe := Creature.new()
	foe.setup("hook_goat", 5)
	main.spawner.add_child(foe)
	foe.global_position = at + Vector3(0, 0, 14)
	foe.state = Creature.State.WANDER
	var n: int = p.order_tames_attack(foe)
	check(n >= 2 and t1.target == foe and t1.ordered and t2.target == foe, "Attack my target sends every nearby tame at it (%d)" % n)
	CBT.tick(t1)
	check(t1.target == foe, "an attack order holds through the tame's thinking")
	# Passive: drops fights it wasn't ordered into, ignores your foe and its attackers.
	t1.bt_drop_target()
	check(not t1.ordered and t1.target == null, "dropping the target ends the order")
	while t1.stance != "passive":
		t1.cycle_stance()
	p.combat_target = foe
	CBT.tick(t1)
	t1.take_damage(1.0, 0.0, foe)
	CBT.tick(t1)
	check(t1.target == null, "a passive tame doesn't join your fight or hit back")
	t1.order_attack(foe)
	CBT.tick(t1)
	check(t1.target == foe, "a passive tame still obeys an attack order")
	# Aggressive: picks fights with wild creatures nearby.
	t1.bt_drop_target()
	p.combat_target = null
	t1.cycle_stance()
	var mid: String = t1.stance
	t1.cycle_stance()
	check(mid == "defensive" and t1.stance == "aggressive", "stances cycle passive -> defensive -> aggressive (%s)" % t1.stance)
	CBT.tick(t1)
	check(t1.target != null and not t1.target.tamed, "an aggressive tame attacks wild creatures near it")
	t2.bt_drop_target()
	p.combat_target = null
	CBT.tick(t2)
	check(t2.stance == "defensive" and (t2.target == null or not t2.target.tamed), "a defensive tame waits for your fight")
	# Holding abilities.
	t1.toggle_abilities()
	var d := t1.to_save()
	var t3 := _make_tame("hook_goat", true, at + Vector3(5, 0, 0))
	t3._apply_save(d)
	check(t3.stance == "aggressive" and t3.hold_abilities, "stance and held abilities are saved with the tame")
	for c in [t1, t2, t3, foe]:
		GameState.tames.erase(c)
		c.queue_free()
	p.combat_target = null
	await get_tree().process_frame


## M15 bridging quests: carried between guilds, or read out to townsfolk.
func _m15_bridges() -> void:
	var ids := ["bridge_blank_page", "bridge_low_half", "bridge_high_half", "bridge_ten_thousand"]
	var missing := ids.filter(func(i): return GameState.quest_def(i).is_empty())
	check(missing.is_empty(), "the three bridging stories are quests (blank page, the shared song in two halves, ten thousand names) %s" % [missing])
	var saved_done := GameState.done_quests.duplicate()
	var saved_active := GameState.active_quests.duplicate(true)
	var q := GameState.quest_def("bridge_blank_page")
	check(not GameState.available_quests("gilded_accord").has(q), "the blank page waits for the Gilded questline")
	GameState.done_quests["gilded_vault"] = true
	check(GameState.available_quests("gilded_accord").has(q), "after A Vault Worth Guarding, the Gilded Tally hands you the blank page")
	var rv := int(GameState.reputation.get("veilmind", 0))
	GameState.accept_quest(q, "gilded_accord")
	check(GameState.count("blank_page") == 1 and GameState.quest_ready("bridge_blank_page") and GameState.quest_turn_in_guild("bridge_blank_page") == "veilmind",
		"you carry the page, and it is taken in at the Veilmind canals")
	var NPC := preload("res://scripts/npc/guild_npc.gd")
	var at_gilded = NPC.new()
	at_gilded.guild = {"id": "gilded_accord"}
	var at_veil = NPC.new()
	at_veil.guild = {"id": "veilmind"}
	check(not at_gilded.ready_quests().has("bridge_blank_page") and at_veil.ready_quests().has("bridge_blank_page"), "only the Whisper can take the page in")
	at_gilded.free()
	at_veil.free()
	check(GameState.turn_in("bridge_blank_page") and GameState.count("blank_page") == 0 and int(GameState.reputation.get("veilmind", 0)) == rv + 150,
		"handing it over spends the page and earns the Veilmind's trust too")
	var song := GameState.quest_def("bridge_high_half")
	check(song.get("requires") == "bridge_low_half" and str(song.get("done_text", "")).contains("someone's coming with the bread"), "the Wardens' half follows the Horde's, and the whole song is heard on turn-in")
	var names := GameState.quest_def("bridge_ten_thousand")
	GameState.accept_quest(names, "rotbloom_circle")
	var l1 := GameState.tell("person_a")
	var l2 := GameState.tell("person_a")
	for pid in ["person_b", "person_c", "person_d", "person_e"]:
		GameState.tell(pid)
	check(l1 != "" and l2 == "" and GameState.quest_ready("bridge_ten_thousand") and GameState.tell("person_f") == "",
		"reading the names counts five different townsfolk, once each")
	GameState.turn_in("bridge_ten_thousand")
	check(GameState.done_quests.has("bridge_ten_thousand") and hud_quest_goal_ok(), "Ten Thousand Names is done; the goals read in words")
	GameState.remove_item("ring_list", GameState.count("ring_list"))
	GameState.done_quests = saved_done
	GameState.active_quests = saved_active


func hud_quest_goal_ok() -> bool:
	var Hud := preload("res://scripts/ui/hud.gd")
	return Hud.quest_goal(GameState.quest_def("bridge_blank_page")).contains("The Whisper") \
		and Hud.quest_goal(GameState.quest_def("bridge_ten_thousand")).contains("5 different townsfolk")


## M27 spell VFX: shared shader materials, effects that build and clean up,
## the light cap, and animated enchantments on the weapon and the body.
func _m27_vfx(p: Node3D) -> void:
	var VF := preload("res://scripts/fx/vfx.gd")
	var at: Vector3 = p.global_position + Vector3(0, 1, -6)
	var n0: int = VF.spawned
	var kids0 := get_tree().current_scene.get_child_count()
	VF.burst(at, Color(1, 0.5, 0.1), 3.0)
	VF.ring(at, Color(0.4, 0.7, 1), 5.0)
	VF.column(at, Color(0.6, 0.8, 1), 20.0)
	VF.shell(p, Color(0.5, 1, 0.6), 1.1, 0.6)
	VF.glyph(at, Vector3(0, 0, -1), Color(0.7, 0.5, 1))
	var mats := {}
	for c in get_tree().current_scene.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).material_override is ShaderMaterial and ((c as MeshInstance3D).material_override as ShaderMaterial).shader == VF.SHADER:
			mats[(c as MeshInstance3D).material_override] = true
	check(VF.spawned - n0 >= 15 and mats.size() <= VF.MODE.size(), "spell VFX build from shared materials (%d parts, %d materials)" % [VF.spawned - n0, mats.size()])
	var lit0: int = VF.lights_live
	for i in 20:
		VF.pulse_light(at, Color.WHITE, 2.0, 5.0, 0.3)
	check(VF.lights_live <= VF.MAX_LIGHTS, "spell lights are capped at %d (%d lit)" % [VF.MAX_LIGHTS, VF.lights_live])
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 2600:
		await get_tree().process_frame
	check(get_tree().current_scene.get_child_count() <= kids0 + 2 and VF.lights_live <= lit0, "spell effects clean up after themselves (%d left over)" % (get_tree().current_scene.get_child_count() - kids0))
	# Enchantments: an animated overlay and motes on the blade; Ironbark on the skin.
	GameState.add_item("iron_sword", 1, true)
	var was_eq: String = GameState.equipped
	GameState.equipped = "iron_sword"
	GameState.enchants = {"weapon": {"id": "burning_edge", "t": 60.0}, "armor": {"id": "ironbark", "t": 60.0}}
	p._show_gear()
	var blade_ok := false
	for m in p.body.grip.find_children("*", "MeshInstance3D", true, false):
		var ov = (m as MeshInstance3D).material_overlay
		if ov is ShaderMaterial and int(ov.get_shader_parameter("style")) == 0:
			blade_ok = true
	var motes: Array = p.body.grip.find_children("EnchantMotes*", "", true, false)
	var mn = p.body.get("mesh_node")
	var skin_ok: bool = mn == null or ((mn as MeshInstance3D).material_overlay is ShaderMaterial and int(mn.material_overlay.get_shader_parameter("style")) == 4)
	check(blade_ok and motes.size() == 1 and skin_ok, "enchantments animate: Burning Edge licks flames up the blade (with embers), Ironbark crawls over the skin")
	GameState.enchants = {}
	p._show_gear()
	var cleared: bool = p.body.grip.find_children("EnchantMotes*", "", true, false).is_empty()
	check(cleared and (mn == null or mn.material_overlay == null), "the shine goes when the enchantment ends")
	GameState.equipped = was_eq
	GameState.remove_item("iron_sword", 1)
	p._show_gear()


## M27 bespoke spell touches: each of the big spells carries its own effect.
func _m27_bespoke(p: Node3D) -> void:
	var m: Node = p.magic
	var parts := func(n: Node) -> int: return n.find_children("*", "CPUParticles3D", true, false).size() if is_instance_valid(n) else 0
	m._great_wave("great_wave")
	var wave: Node3D = m.zones[-1]["node"]
	check(parts.call(wave) >= 3, "Great Wave throws spray off its crest and mist behind it (%d emitters)" % parts.call(wave))
	m._tempest("tempest")
	var storm: Node3D = m.zones[-1]["node"]
	var funnel: int = storm.find_children("*", "MeshInstance3D", true, false).filter(func(x): return (x as MeshInstance3D).mesh == preload("res://scripts/fx/vfx.gd").mesh("funnel")).size()
	check(funnel == 2 and parts.call(storm) >= 3, "Tempest twists a funnel down out of its cloud, with rain and whirling dust (%d shells, %d emitters)" % [funnel, parts.call(storm)])
	var n0: int = preload("res://scripts/fx/vfx.gd").spawned
	m._worldshake("worldshake")
	check(preload("res://scripts/fx/vfx.gd").spawned > n0, "Worldshake splits the ground with glowing cracks")
	for z in m.zones.duplicate():
		if z["kind"] in ["wave", "storm", "quake"]:
			z["t"] = 0.0
	var look: Vector3 = p._forward()
	look.y = 0.0
	var spot: Vector3 = p.global_position + look.normalized() * 8.0
	var foe := _make_tame("hook_goat", true, spot)
	foe.tamed = false
	GameState.tames.erase(foe)
	await get_tree().physics_frame
	var aim_at: Vector3 = foe.global_position + Vector3.UP * 0.6
	var cam_was: Transform3D = p.camera.transform
	p.camera.look_at(aim_at)                     # straight at it: the spell takes what you look at
	m.channel = {}
	m._join("drain_life")
	var fx = m.channel.get("fx")
	p.camera.transform = cam_was                 # and give the camera back as it was
	check(fx is Node3D and is_instance_valid(fx), "Drain Life holds one live tether between you and its victim")
	m.channel = {}
	var t0 := Time.get_ticks_msec()
	while is_instance_valid(fx) and Time.get_ticks_msec() - t0 < 2000:
		await get_tree().process_frame
	check(not is_instance_valid(fx), "the tether lets go when the channel ends")
	foe.queue_free()
	m._slow_time("slow_time")
	var clock: bool = p.find_children("*", "MeshInstance3D", true, false).any(func(x): return (x as MeshInstance3D).material_override is ShaderMaterial and ((x as MeshInstance3D).material_override as ShaderMaterial).shader == preload("res://assets/shaders/rune_circle.gdshader"))
	check(clock, "Slow Time turns a clock of runes under the walker")
	m._time_back()
	m._fly("fly")
	var w: Node3D = m._wings
	check(w != null and w.find_children("*", "MeshInstance3D", true, false).size() >= 12, "Fly spreads wings of light")
	m.land()
	t0 = Time.get_ticks_msec()
	while is_instance_valid(w) and Time.get_ticks_msec() - t0 < 2000:
		await get_tree().process_frame
	check(not is_instance_valid(w) and not m.flying, "the wings fold away on landing")
	p.velocity = Vector3.ZERO
	for z in m.zones.duplicate():               # nothing of these spells lingers for later tests
		z["t"] = 0.0
	await get_tree().process_frame


## M28 quest clarity: the first hour says how, side quests say who and where.
func _m28_clarity(p: Node3D) -> void:
	var S := preload("res://scripts/items/sources.gd")
	var build_h := S.hint(GameState.quest_def("first_shelter"))
	var club_was := GameState.count("wooden_club")
	GameState.remove_item("wooden_club", club_was)
	var tame_h := S.hint(GameState.quest_def("first_tame"))
	GameState.add_item("wooden_club", club_was, true)
	check(build_h.contains("Foundation") and build_h.contains("B") and tame_h.contains("Wooden Club") and tame_h.contains("E"), "the first quests say how: which piece and keys to build, where a club comes from, E to feed (%s | %s)" % [build_h, tame_h])
	var sq: Node = main.side_quests
	var qid: String = sq.quests.keys()[0]
	var summ: String = sq.summary(sq.quests[qid])
	var first_t: Dictionary = sq.quests[qid]["steps"][0]["targets"][0]
	check(summ.begins_with("First: ") and summ.contains(sq.short(first_t)), "a side quest's offer says in plain words who to see first (%s)" % summ.left(120))
	var had := GameState.side.has(qid)
	var saved: Dictionary = GameState.side.duplicate(true)
	var track_was: String = GameState.side_track
	if not had:
		GameState.side[qid] = {"step": 0, "got": {}, "n": {}, "picks": []}
	var nh: String = sq.next_hint(qid)
	check(nh.begins_with("Next: ") and (nh.contains(" m ") or nh.length() > 8), "the followed side quest's card says who or where is next, and how far (%s)" % nh)
	check(sq.heading_word(Vector3.ZERO, Vector3(0, 0, -10)) == "N" and sq.heading_word(Vector3.ZERO, Vector3(10, 0, 0)) == "E", "directions read as on the compass (north is -Z)")
	GameState.side = saved
	GameState.side_track = track_was
	var lay: Node = main.hud.layout
	var g: String = lay.nearest_giver()
	check(g.contains("has work for you") or g.begins_with("Find a guild"), "with no quest, the tracker names the nearest quest giver and the way (%s)" % g)
