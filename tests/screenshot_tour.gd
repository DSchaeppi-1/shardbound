extends Node
## Captures promo screenshots of several districts. Needs a real display:
##   xvfb-run godot --path . --rendering-driver opengl3 -- --shots <out_dir>

var main: Node


func run(m: Node, out_dir: String, only: String = "") -> void:
	main = m
	DirAccess.make_dir_recursive_absolute(out_dir)
	var p: Player = main.player
	main.hud.visible = true
	main.time_of_day = 0.36
	GameState.max_health = 1e9
	GameState.health = 1e9
	var spots := [
		["plaza", Vector3(0, 0, 26), -0.12, 0.25],
		["city_azure", GameData.district_center(0, 300.0), -0.12, PI],
		["jungle_thornwild", GameData.district_center(1, 320.0), -0.25, 0.5],
		["golden_thornwild", GameData.district_center(1, 345.0), -0.12, 5.0],
		["hero_closeup", GameData.district_center(1, 345.0), -0.05, 5.0],
		["canopy_thornwild", GameData.district_center(1, 250.0), 0.0, 2.6],
		["volcanic_cinder", GameData.district_center(5, 300.0), -0.2, 1.0],
		["jungle_stormroot", GameData.district_center(6, 320.0), -0.12, 1.0],
		["jungle_verdant", GameData.district_center(8, 360.0), -0.12, 1.4],
		["city_quickgene", GameData.district_center(9, 280.0), -0.12, 0.0],
		["swamp_rotbloom", GameData.district_center(3, 420.0), -0.12, 1.2],
	]
	for fk in [["lake_jungle", "water"], ["lava_cinder", "lava"]]:
		var shore := _find_shore(fk[1])
		if shore.size() == 2:
			spots.append([fk[0], shore[0], -0.3, shore[1]])
	for s in spots:
		if only != "" and not only.split(",").has(s[0]):
			continue
		var pos: Vector3 = s[1]
		if s[0].begins_with("city"):
			pos.x = floorf(pos.x / 64.0) * 64.0 + 3.0   # streets run along chunk edges
		elif not s[0].begins_with("lake") and not s[0].begins_with("lava"):
			pos = _dry(pos)   # lakes/lava appeared after these spots were chosen
		pos.y = GameData.height(pos.x, pos.z) + 2.0
		main.streamer.ensure_loaded(pos)
		p.global_position = pos
		p._pitch = s[2]
		p._yaw = s[3]
		p.spring.spring_length = 9.0
		main.time_of_day = 0.67 if s[0] in ["golden_thornwild", "hero_closeup"] else 0.36   # late-afternoon backlight
		if s[0] == "hero_closeup":
			p.spring.spring_length = 3.4
			p.model.rotation.y = s[3] + PI * 0.85    # three-quarter view of the face
		if s[0].ends_with("thornwild") or s[0] == "hero_closeup" or s[0].begins_with("jungle") or s[0].begins_with("swamp"):
			await get_tree().create_timer(3.5).timeout   # let the district grade blend in
		if s[0] == "jungle_thornwild":
			for id in ["ridgeback_saurid", "mosshulk", "thornmaw", "glidewing"]:
				var c := Creature.new()
				c.setup(id, 12)
				main.spawner.add_child(c)
				c.global_position = pos + Vector3(randf_range(-8, 8), 2, randf_range(-14, -6)).rotated(Vector3.UP, s[3])
		for i in 45:
			if s[0] == "hero_closeup":
				p.model.rotation.y = s[3] + PI * 0.85   # hold the three-quarter view
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		img.save_png(out_dir.path_join(s[0] + ".png"))
		print("saved ", s[0])
	# Undercroft (voxel build only)
	if main.undercroft and (only == "" or only.split(",").has("undercroft")):
		main.undercroft.enter(p)
		p._pitch = -0.35
		p._yaw = 0.8
		p.spring.spring_length = 8.0
		for i in 120:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("undercroft.png"))
		print("saved undercroft")
		main.undercroft.leave(p)
	# Weather shots.
	for wk in [["weather_storm", "storm", 6, 400.0], ["weather_ash", "ash", 5, 300.0], ["weather_spores", "spores", 3, 300.0]]:
		if only != "" and not only.split(",").has(wk[0]):
			continue
		var wp := _dry(GameData.district_center(wk[2], wk[3]))
		wp.y = GameData.height(wp.x, wp.z) + 2.0
		main.streamer.ensure_loaded(wp)
		p.global_position = wp
		p._yaw = 0.6
		p._pitch = -0.12
		p.spring.spring_length = 8.0
		main.weather.force(wk[1])
		for i in 70:
			await get_tree().process_frame
		if wk[1] == "storm":
			# A strike in view: ~90 m out along the camera's line of sight.
			var cf: Vector3 = -p.camera.global_transform.basis.z
			cf.y = 0.0
			var sat: Vector3 = p.global_position + cf.normalized() * 90.0 + cf.normalized().cross(Vector3.UP) * 20.0
			sat.y = GameData.height(sat.x, sat.z)
			main.weather.strike(sat)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join(wk[0] + ".png"))
		print("saved ", wk[0])
		main.weather.force("clear")
	# River shot: on a bank looking across and downstream.
	if (only == "" or only.split(",").has("river")) and not GameData.rivers.is_empty():
		var rv: Dictionary = GameData.rivers[0]
		var pts: PackedVector2Array = rv["points"]
		var i := pts.size() / 3
		var dirv := (pts[i + 1] - pts[i]).normalized()
		var side := Vector2(-dirv.y, dirv.x)
		var bank := pts[i] + side * float(rv["width"]) * 1.9
		var rpos := Vector3(bank.x, GameData.height(bank.x, bank.y) + 2.0, bank.y)
		main.streamer.ensure_loaded(rpos)
		p.global_position = rpos
		var look := Vector2(pts[i + 2].x, pts[i + 2].y) - bank   # toward the water, a little downstream
		p._yaw = atan2(look.x, look.y) + PI
		p._pitch = -0.32
		p.spring.spring_length = 8.0
		for k in 60:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("river.png"))
		print("saved river")
	# QA shots: creature lineup (silhouette extras), a city at night, the boss intro.
	if only == "" or only.split(",").has("creatures_lineup"):
		var lp := Vector3(0, 0, 70)
		lp.y = GameData.height(lp.x, lp.z) + 2.0
		main.streamer.ensure_loaded(lp)
		p.global_position = lp
		var ids: Array = GameData.species.keys()
		var row: Array = []
		for k in ids.size():
			var c := Creature.new()
			c.setup(ids[k], 8)
			main.spawner.add_child(c)
			var x := (k - ids.size() * 0.5) * 3.6
			c.global_position = Vector3(lp.x + x, GameData.height(lp.x + x, lp.z - 14.0) + 0.3, lp.z - 14.0)
			c.rotation.y = PI * 0.5
			c.set_physics_process(false)
			row.append(c)
		p._yaw = 0.0
		p._pitch = -0.08
		p.spring.spring_length = 14.0
		for i in 45:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("creatures_lineup.png"))
		print("saved creatures_lineup")
		for c in row:
			c.queue_free()
	# Close-up of the four body plans mid-stride (rigs, eyes, skin detail).
	if only == "" or only.split(",").has("creature_closeup"):
		var cp := Vector3(0, 0, 100)
		cp.y = GameData.height(cp.x, cp.z) + 2.0
		main.streamer.ensure_loaded(cp)
		p.global_position = cp
		var crow: Array = []
		var cids := ["ridgeback_saurid", "thunder_strider", "spire_griffon", "cogbeetle"]
		for k in cids.size():
			var c := Creature.new()
			c.setup(cids[k], 8)
			main.spawner.add_child(c)
			var x := (float(k) - 1.5) * 4.2
			c.global_position = Vector3(cp.x + x, GameData.height(cp.x + x, cp.z - 9.0) + 0.2, cp.z - 9.0)
			c.rotation.y = PI * 0.5 + 0.5
			c.set_physics_process(false)
			crow.append(c)
		p._yaw = 0.0
		p._pitch = -0.1
		p.spring.spring_length = 5.0
		p.visible = false
		for i in 40:
			for c in crow:
				if i == 33:
					c.body.bite()
				c.body.animate(1.0 / 60.0, 0.6, false, false)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("creature_closeup.png"))
		print("saved creature_closeup")
		p.visible = true
		for c in crow:
			c.queue_free()
	# Volcanic vent close-up (cinder cone, glowing crater, smoke column).
	if only.split(",").has("vent"):
		var vcen: Vector3 = GameData.district_center(5, 420.0)
		for vt in 16:
			main.streamer.ensure_loaded(vcen + Vector3((vt % 4) * 64.0, 0, (vt / 4) * 64.0))
		var vents := get_tree().get_nodes_in_group("volcanic_vent")
		if not vents.is_empty():
			var vpos: Vector3 = (vents[0] as Node3D).global_position
			var from := vpos + Vector3(10, 0, 10)
			from.y = GameData.height(from.x, from.z) + 2.0
			main.streamer.ensure_loaded(from)
			p.global_position = from
			var tov := vpos - from
			p._yaw = atan2(-tov.x, -tov.z) + 0.35
			p._pitch = -0.02
			p.spring.spring_length = 6.0
			for i in 50:
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png(out_dir.path_join("vent.png"))
			print("saved vent")
	# Ley spring (Verdance) close-up, at dusk so the light pillar reads.
	if only.split(",").has("ley_spring"):
		for lsn in main.ley_springs:
			if lsn.element == "verdance":
				var lpos: Vector3 = lsn.global_position
				var lfrom := lpos + Vector3(7, 0, 7)
				lfrom.y = GameData.height(lfrom.x, lfrom.z) + 2.0
				main.streamer.ensure_loaded(lfrom)
				p.global_position = lfrom
				var tol := lpos - lfrom
				p._yaw = atan2(-tol.x, -tol.z) + 0.3
				p._pitch = 0.05
				p.spring.spring_length = 6.0
				main.time_of_day = 0.76
				for i in 60:
					await get_tree().process_frame
				get_viewport().get_texture().get_image().save_png(out_dir.path_join("ley_spring.png"))
				print("saved ley_spring")
				main.time_of_day = 0.36
				break
	# Summoning: a Verdance spirit answers in the jungle.
	if only.split(",").has("summon"):
		var sp0 := _dry(GameData.district_center(1, 300.0))
		sp0.y = GameData.height(sp0.x, sp0.z) + 1.5
		main.streamer.ensure_loaded(sp0)
		p.global_position = sp0
		p._yaw = 0.0
		p._pitch = -0.15
		p.spring.spring_length = 7.0
		for i in 20:
			await get_tree().physics_frame
		p.cam_pivot.rotation = Vector3(p._pitch, p._yaw, 0)
		GameState.mana = GameState.max_mana()
		var spc: Creature = p.summon()
		if spc:
			spc.set_physics_process(false)
		Engine.time_scale = 0.25
		for i in 10:
			await get_tree().process_frame
		Engine.time_scale = 1.0
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("summon.png"))
		print("saved summon")
		if spc:
			spc.queue_free()
	# Town life: the Azure Concord's residents at three hours of their day.
	if only.split(",").has("town_life") or only.contains("town_"):
		main.weather.force("clear")
		main.hud.visible = false
		for tl in [["morning", 7 * 60 + 53, Vector2(-216, -62), 2.6], ["yard", 15 * 60 + 40, Vector2(-168, -66), 0.9], ["evening", 17 * 60 + 50, Vector2(-196, -58), 2.8], ["door", 9 * 60, Vector2(-168, -88), 0.6]] if only.split(",").has("town_life") else [["tally_shop", 10 * 60, Vector2(257, -73), 0.0], ["tally_noon", 11 * 60 + 55, Vector2(222, -40), 0.0]] if only.split(",").has("town_tally") else [["veil_shop", 10 * 60, Vector2(33, 212), 0.0], ["veil_yard", 16 * 60, Vector2(8, 214), 0.0]] if only.split(",").has("town_veilmind") else [["quick_shop", 9 * 60 + 40, Vector2(-196, 117), 0.0], ["quick_noon", 11 * 60 + 52, Vector2(-212, 104), 0.0]] if only.split(",").has("town_quickgene") else [["sky_dawn", 7 * 60 + 40, Vector2(-11, -203), 0.0], ["sky_yard", 15 * 60 + 40, Vector2(-11, -203), 0.0], ["sky_shift", 12 * 60, Vector2(5, -212), 0.0]]:
			var tp := Vector3(tl[2].x, 0, tl[2].y)
			tp.y = GameData.height(tp.x, tp.z) + 1.0
			main.streamer.ensure_loaded(tp)
			p.global_position = tp
			p._yaw = tl[3]
			p._pitch = -0.15
			p.spring.spring_length = 6.0
			main.time_of_day = float(tl[1]) / 1440.0
			for i in 40:
				main.town_life.tick(0.13)
			# Face the resident with the most company.
			var best: Node3D = null
			var bn := -1
			for c in main.town_life.people.values():
				if not c.out_now or c.global_position.distance_to(tp) > 60.0:
					continue
				var n := 0
				for o in main.town_life.people.values():
					if o.out_now and o.global_position.distance_to(c.global_position) < 9.0:
						n += 1
				if n > bn:
					bn = n
					best = c
			if tl[0] == "tally_shop":        # Casimir at the door of Nine Coats
				best = main.town_life.people.get("casimir_stroud")
			elif tl[0] == "veil_shop":
				best = main.town_life.people.get("vesper_sallow")
			elif tl[0] == "quick_shop":
				best = main.town_life.people.get("dorothea_gault")
			if best:
				var side := Vector3(3.5, 0, -5.0) if tp.z > 150.0 else Vector3(-5.0 if tp.x > 100.0 else 5.0, 0, 3.5)   # fronts face the Plaza
				p.global_position = best.global_position + side
				p.global_position.y = GameData.height(p.global_position.x, p.global_position.z) + 0.5
				p._yaw = atan2(side.x, side.z)
			for i in 25:
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png(out_dir.path_join("town_%s.png" % tl[0]))
			print("saved town_", tl[0], " in the street ", main.town_life.people.values().filter(func(c): return c.out_now).size())
		main.hud.visible = true
		# Talking to the cook at her own door.
		main.time_of_day = 8.5 * 60.0 / 1440.0
		for i in 60:
			main.town_life.tick(0.13)
		var cook: Node3D = main.town_life.people.get("tilda_thwaite")
		if cook:
			p.global_position = cook.global_position + Vector3(2.4, 0.3, 0.6)
			p._yaw = atan2(2.4, 0.6)
			cook.interact(p)
			for i in 25:
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png(out_dir.path_join("town_talk.png"))
			print("saved town_talk")
			main.hud.close_panel()
		main.time_of_day = 0.36
	# City life: citizens along the street and a ward stone flaring its dome.
	if only.split(",").has("citizens"):
		var cpz := GameData.district_center(9, 280.0)
		cpz.x = floorf(cpz.x / 64.0) * 64.0 + 3.0
		cpz.y = GameData.height(cpz.x, cpz.z) + 1.0
		main.streamer.ensure_loaded(cpz)
		p.global_position = cpz
		main.citizens.radius_override = 30.0
		for i in 40:
			main.citizens.tick(0.2)
		# Pull the crowd into view along the street ahead.
		var kk := 0
		for c in main.citizens.citizens:
			var zz: float = cpz.z - 6.0 - kk * 3.0
			c.global_position = Vector3(cpz.x + (kk % 3 - 1) * 1.3, GameData.height(cpz.x, zz), zz)
			kk += 1
		var WBS := preload("res://scripts/player/building_system.gd")
		var wp := cpz + Vector3(6, 0, -14)
		wp.y = GameData.height(wp.x, wp.z)
		var wst: Node = WBS.spawn_piece(main, "ward_stone", "stone", Transform3D(Basis(), wp), Vector2i(9980, 9980), 0, "9980,9980,0,wardshot")
		wst.ward_mana = 200.0
		wst._ward_glow()
		p._yaw = 0.0
		p._pitch = -0.12
		p.spring.spring_length = 7.0
		for i in 20:
			await get_tree().process_frame
		wst.flare(1.0)
		for i in 2:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("citizens.png"))
		print("saved citizens")
		WBS.remove_piece(wst)
	# Ancient ruin with its memory shard (jungle district).
	if only.split(",").has("ruin"):
		var rsite: Node3D = main.ruins[2]
		var rpos: Vector3 = rsite.global_position
		var rfrom := rpos + Vector3(9, 0, 9)
		rfrom.y = GameData.height(rfrom.x, rfrom.z) + 2.0
		main.streamer.ensure_loaded(rfrom)
		main.streamer.ensure_loaded(rpos)
		p.global_position = rfrom
		var tor := rpos - rfrom
		p._yaw = atan2(-tor.x, -tor.z) + 0.25
		p._pitch = -0.05
		p.spring.spring_length = 6.0
		for i in 50:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("ruin.png"))
		print("saved ruin")
	# Explorer notes: one camp in a forest, one in a city, then the page and the journal.
	if only.split(",").has("notes"):
		for spec in [["note_jungle", 3], ["note_city", 6]]:
			var nt: Node3D = main.notes[spec[1]]
			var ntf := nt.global_position + nt.global_transform.basis * Vector3(1.6, 0, 3.6)
			ntf.y = GameData.height(ntf.x, ntf.z) + 1.0
			main.streamer.ensure_loaded(ntf)
			p.global_position = ntf
			var ton2 := nt.global_position - ntf
			p._yaw = atan2(-ton2.x, -ton2.z)
			p._pitch = -0.2
			p.spring.spring_length = 3.0
			for i in 25:
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png(out_dir.path_join(spec[0] + ".png"))
			print("saved ", spec[0])
		# The desk itself, without the hero in the way.
		var ncam := Camera3D.new()
		main.add_child(ncam)
		var nd: Node3D = main.notes[6]
		ncam.global_position = nd.global_position + nd.global_transform.basis * Vector3(1.5, 2.3, 3.4)
		ncam.look_at(nd.global_position + Vector3.UP * 1.25)
		ncam.current = true
		p.global_position += nd.global_transform.basis * Vector3(6, 0, 6)
		main.hud.visible = false
		for i in 15:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("note_desk.png"))
		main.hud.visible = true
		ncam.queue_free()
		p.camera.current = true
		main.notes[25].interact(p)
		for i in 6:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("note_page.png"))
		for nk in [0, 1, 3, 4, 5, 15, 17, 24]:
			GameState.read_note(main.notes[nk].note_id)
		main.hud._open_journal()
		await get_tree().process_frame
		await get_tree().process_frame
		(main.hud.panel_body.get_parent() as ScrollContainer).scroll_vertical = 330
		for i in 4:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("note_journal.png"))
		print("saved note pages")
		main.hud.close_panel()
		p.spring.spring_length = 6.0
	# Spell VFX: Cinder Lance mid-flight (bolt, trail, glyph) at dusk.
	if only.split(",").has("spell"):
		var spp := Vector3(0, 0, 90)
		spp.y = GameData.height(spp.x, spp.z) + 1.5
		main.streamer.ensure_loaded(spp)
		p.global_position = spp
		p._yaw = 0.4
		p._pitch = -0.05
		p.spring.spring_length = 5.0
		main.time_of_day = 0.74
		for i in 10:
			await get_tree().physics_frame
		p.cam_pivot.rotation = Vector3(p._pitch, p._yaw, 0)
		GameState.mana = GameState.max_mana()
		p._q_cd = 0.0
		Engine.time_scale = 0.08
		p.cast_q()
		p._yaw += 1.25                         # swing the camera to the side to see the bolt
		p.cam_pivot.rotation = Vector3(p._pitch, p._yaw, 0)
		for i in 5:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("spell.png"))
		print("saved spell")
		Engine.time_scale = 1.0
		main.time_of_day = 0.36
	# Envoys: "envoy_<guild>@<hour>" looks at them (or at their board, if they are behind a door), "+" opens the panel.
	for ev: String in only.split(","):
		if not ev.begins_with("envoy_"):
			continue
		var en: Node3D = main.npcs.filter(func(q: Node3D) -> bool: return q.guild["id"] == ev.substr(6).get_slice("@", 0))[0]
		main.weather.force("clear")
		main.time_of_day = float(ev.get_slice("@", 1).trim_suffix("+")) / 24.0
		p.visible = false
		for i in 60:
			main.town_life.tick(0.13)
		var look: Node3D = en if en.out_now else en.post
		p.global_position = look.global_position + Vector3.UP
		main.streamer.ensure_loaded(look.global_position)
		for i in 60:
			main.town_life.tick(0.13)
		var ef := Vector3(sin(look.rotation.y), 0, cos(look.rotation.y))
		var ecam := Camera3D.new()
		main.add_child(ecam)
		ecam.global_position = look.global_position + ef * 5.0 + ef.cross(Vector3.UP) * 1.4
		ecam.global_position.y = maxf(look.global_position.y, GameData.height(ecam.global_position.x, ecam.global_position.z)) + 1.9
		ecam.look_at(look.global_position + Vector3.UP * 1.6)
		ecam.current = true
		main._update_sun()
		main.hud.visible = ev.ends_with("+")
		if ev.ends_with("+"):
			look.interact(p)
		for i in 12:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("village_%s.png" % ev))
		print("saved ", ev, " ", main.town_life.describe(en))
		main.hud.close_panel()
		main.hud.visible = true
		p.visible = true
		p.camera.current = true
		ecam.queue_free()
	# Side quests: "side" = offer, followed on the road, journal, and a wait that ends in a tale.
	if only.split(",").has("side"):
		main.weather.force("clear")
		var sq: Node = main.side_quests
		var shot := func(what: String) -> void:
			for i in 12:
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png(out_dir.path_join("village_side_%s.png" % what))
			print("saved side_", what)
		var stand := func(on: Vector3, look: Vector3) -> void:
			p.global_position = on + Vector3.UP * 0.3
			main.streamer.ensure_loaded(on)
			p._yaw = atan2(on.x - look.x, on.z - look.z)
			p._pitch = -0.12
			for i in 60:
				main.town_life.tick(0.13)
		main.time_of_day = 11.0 / 24.0
		var gr: Node3D = main.npcs.filter(func(q: Node3D) -> bool: return q.guild["id"] == "thornwild_pact")[0]
		stand.call(gr.post.global_position, Vector3.ZERO)
		GameState.people_met["grask"] = [4, -1e9]
		var gf := Vector3(sin(gr.rotation.y), 0, cos(gr.rotation.y))
		stand.call(gr.global_position + gf * 3.2, gr.global_position)
		sq.refresh_marks()
		await shot.call("mark")
		GameState.people_met["grask"] = [3, -1e9]
		main.hud.open_npc(gr)
		await shot.call("offer")
		main.hud.close_panel()
		for id in ["dagny", "hesk", "grask"]:
			sq.accept(id)
		sq.meet("hesk", 1)
		await shot.call("card")
		main.hud.toggle_panel("quests")
		await shot.call("journal")
		main.hud.close_panel()
		GameState.side = {}
		sq.accept("ysra")
		main.time_of_day = 23.0 / 24.0
		stand.call(sq.where(sq.target("ysra", 0)), Vector3.ZERO)
		sq.wait(12.0)
		await shot.call("wait")
		sq.wait(12.0)
		await shot.call("tale")
		main.hud.close_panel()
	# Guild quest-giver with its banner.
	if only.split(",").has("npc"):
		var npc: Node3D = main.npcs[1]
		main.time_of_day = 11.0 / 24.0         # his hours at the post
		for i in 45:
			main.town_life.tick(0.1)
		var nfwd: Vector3 = -npc.global_transform.basis.z
		var nfrom: Vector3 = npc.global_position - nfwd * 3.5   # inside E reach so the "Talk to" prompt shows
		nfrom.y = GameData.height(nfrom.x, nfrom.z) + 1.0
		main.streamer.ensure_loaded(nfrom)
		p.global_position = nfrom
		var ton := npc.global_position - nfrom
		p._yaw = atan2(-ton.x, -ton.z) + 0.5
		p._pitch = -0.05
		p.spring.spring_length = 2.5
		for i in 40:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("npc.png"))
		print("saved npc")
		p.spring.spring_length = 6.0
	await _menus(p, only.split(","), out_dir)
	await _spells(p, only.split(","), out_dir)
	await _people(p, only.split(","), out_dir)
	await _company(p, only.split(","), out_dir)
	await _arms(p, only.split(","), out_dir)
	await _food(p, only.split(","), out_dir)
	await _veins(p, only.split(","), out_dir)
	await _quest_texts(p, only.split(","), out_dir)
	# M20 panels: bestiary page and crafting cards.
	if only.split(",").has("bestiary"):
		for sid in GameData.species:
			if not GameState.species_seen.has(sid):
				GameState.species_seen.append(sid)
		for it in ["wood", "stone", "fiber", "thatch", "hide", "flint", "metal_ore", "berries"]:
			GameState.add_item(it, 30, true)
		if only.split(",").has("bestiary"):
			main.hud.bestiary_sel = "crane_spider"
			main.hud.toggle_panel("bestiary")
			for i in 25:
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png(out_dir.path_join("bestiary.png"))
			print("saved bestiary")
			main.hud.close_panel()
	# First-visit fly-over, a third of the way down (Thornwild).
	if only.split(",").has("flyover"):
		var foc: Vector3 = _dry(GameData.district_center(1, 260.0))
		foc.y = GameData.height(foc.x, foc.z) + 1.0
		main.streamer.ensure_loaded(foc)
		p.global_position = foc
		for i in 20:
			await get_tree().process_frame
		GameState.districts_seen.clear()
		main.intro.play(GameData.guilds[1])
		for i in 30:
			main.intro._t = 2.0
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("flyover.png"))
		print("saved flyover")
		main.intro.finish()
	# An approaching storm front over the Quickgene district (held at 60 % of the way in).
	if only.split(",").has("front"):
		var fc: Vector3 = _dry(GameData.district_center(9, 300.0))
		fc.y = GameData.height(fc.x, fc.z) + 1.5
		main.streamer.ensure_loaded(fc)
		p.global_position = fc
		main.weather.force("clear")
		main.weather.begin_front("storm", 1000.0)
		var fd: Vector3 = main.weather.front_dir
		p._yaw = atan2(-fd.x, -fd.z)
		p._pitch = 0.05
		for i in 40:
			main.weather.front_t = 400.0
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("front.png"))
		print("saved front")
		main.weather.force("clear")
	# M27 VFX library: each effect alone, caught partway through its life.
	if only.contains("vfx_"):
		var VF = load("res://scripts/fx/vfx.gd")
		var MF = load("res://scripts/magic/magic_fx.gd")
		var vc: Vector3 = _dry(Vector3(-6, 0, 118))
		vc.y = GameData.height(vc.x, vc.z) + 1.0
		main.streamer.ensure_loaded(vc)
		p.global_position = vc
		p._yaw = 0.25
		p._pitch = -0.1
		p.spring.spring_length = 5.0
		main.time_of_day = 0.36
		for i in 20:
			await get_tree().process_frame
		var tgt: Vector3 = vc + Vector3(-2.5, 0, -7)
		tgt.y = GameData.height(tgt.x, tgt.z) + 1.0
		var shots := {"vfx_burst": func(): VF.burst(tgt, Color(1.0, 0.45, 0.12), 3.0),
			"vfx_ring": func(): VF.ring(tgt, Color(0.4, 0.75, 1.0), 6.0, 0.8),
			"vfx_column": func(): VF.column(tgt, Color(0.61, 0.77, 1.0), 22.0, 0.8),
			"vfx_shell": func(): VF.shell(p, Color(0.55, 1.0, 0.6), 1.1, 2.0),
			"vfx_glyph": func(): VF.glyph(vc + Vector3(0, 1.4, -1.5), Vector3(0, 0, -1), Color(0.75, 0.5, 1.0), 1.4),
			"vfx_lightning": func(): MF.lightning(vc + Vector3(0, 1.6, -1), tgt, Color(0.7, 0.85, 1.0)),
			"vfx_wings": func(): VF.wings(p.model, Color(0.85, 0.92, 1.0)),
			"vfx_cracks": func(): VF.cracks(tgt, Color(0.56, 0.82, 0.35), 8.0, 3.0),
			"vfx_tempest": func():
				var tn := Node3D.new()
				main.add_child(tn)
				tn.global_position = tgt + Vector3(0, -1, -8)
				VF.tempest(tn, Color(0.79, 0.72, 1.0), 6.0)}
		for nm: String in shots:
			if not only.split(",").has(nm):
				continue
			Engine.time_scale = 1.0
			for i in 30:
				await get_tree().process_frame
			Engine.time_scale = 0.08
			shots[nm].call()
			var waited := 0.0
			while waited < {"vfx_lightning": 0.04, "vfx_wings": 0.6, "vfx_cracks": 0.6, "vfx_tempest": 1.4}.get(nm, 0.16):
				await get_tree().process_frame
				waited += get_process_delta_time()
			get_viewport().get_texture().get_image().save_png(out_dir.path_join(nm + ".png"))
			print("saved ", nm)
		Engine.time_scale = 1.0
	# M27 enchantments: the weapon (and the body for Ironbark) up close, one school per shot.
	if only.contains("vfx_enchant"):
		var ec: Vector3 = _dry(Vector3(-6, 0, 118))
		ec.y = GameData.height(ec.x, ec.z) + 1.0
		main.streamer.ensure_loaded(ec)
		p.global_position = ec
		GameState.add_item("iron_sword", 1, true)
		GameState.equipped = "iron_sword"
		p._yaw = 0.0
		p._pitch = -0.05
		p.spring.spring_length = 2.4
		main.time_of_day = 0.7
		for eid in ["burning_edge", "rimed_edge", "storm_edge", "leeching_edge", "ironbark"]:
			GameState.enchants = {("armor" if eid == "ironbark" else "weapon"): {"id": eid, "t": 999.0}}
			p._show_gear()
			for i in 40:
				p.model.rotation.y = PI * 0.15
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png(out_dir.path_join("vfx_enchant_%s.png" % eid))
			print("saved vfx_enchant_", eid)
		GameState.enchants = {}
		p._show_gear()
	# M19 guild spells: Plumbfall's beam, Low Note's ring and Stay of Harm's aura.
	if only.split(",").has("spells"):
		var sc0: Vector3 = Vector3(-6, 0, 118)
		sc0.y = GameData.height(sc0.x, sc0.z) + 1.0
		main.streamer.ensure_loaded(sc0)
		p.global_position = sc0
		p._yaw = 0.0
		p._pitch = -0.2
		p.spring.spring_length = 7.0
		for g in GameData.guilds:
			GameState.reputation[g["id"]] = 40
		for i in 20:
			await get_tree().process_frame
		Engine.time_scale = 0.05
		for sid in ["stay_of_harm", "low_note", "plumbfall"]:
			p.spell_cd.clear()
			GameState.mana = GameState.max_mana()
			p.GuildSpells.cast(p, sid)
		for i in 6:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("spells.png"))
		print("saved spells")
		Engine.time_scale = 1.0
		p.spring.spring_length = 6.0
	# M19 district props: frame the nearest placed prop in three districts.
	if only.split(",").has("props"):
		var pshots: Array = []
		for pg in [5, 3, 4]:     # Cinderhorde, Rotbloom, Gilded Tally
			var pc0: Vector3 = _dry(GameData.district_center(pg, 330.0))
			pc0.y = GameData.height(pc0.x, pc0.z) + 1.0
			main.streamer.ensure_loaded(pc0)
			p.global_position = pc0
			for i in 60:
				await get_tree().process_frame
			var best := Vector3.INF
			for mmi in main.streamer.find_children("Props", "MultiMeshInstance3D", true, false):
				var mm: MultiMesh = (mmi as MultiMeshInstance3D).multimesh
				for j in mm.instance_count:
					var wp: Vector3 = (mmi as Node3D).global_transform * mm.get_instance_transform(j).origin
					if best == Vector3.INF or wp.distance_to(pc0) < best.distance_to(pc0):
						best = wp
			if best == Vector3.INF:
				continue
			var stand := best + Vector3(4.5, 0, 4.5)
			stand.y = GameData.height(stand.x, stand.z) + 1.0
			main.streamer.ensure_loaded(stand)
			p.global_position = stand
			var to := best - stand
			p._yaw = atan2(-to.x, -to.z) + 0.25
			p._pitch = -0.12
			p.spring.spring_length = 3.0
			for i in 40:
				await get_tree().process_frame
			var f := out_dir.path_join("props_%d.png" % pg)
			get_viewport().get_texture().get_image().save_png(f)
			pshots.append(f)
		print("saved props ", pshots.size())
		p.spring.spring_length = 6.0
	# M19 guild outfits: all ten in two rows.
	if only.split(",").has("outfits"):
		var oc: Vector3 = Vector3(-14, 0, 112)
		oc.y = GameData.height(oc.x, oc.z) + 1.0
		main.streamer.ensure_loaded(oc)
		p.global_position = oc
		p._yaw = 0.0
		p._pitch = -0.08
		p.spring.spring_length = 2.5
		var outs: Dictionary = GameData._load("outfits.json")
		var rigs: Array = []
		var k := 0
		for gid in outs:
			if gid.begins_with("_"):
				continue
			var SBt := preload("res://scripts/player/skinned_body.gd")
			var rig: Node3D = SBt.create(SBt.random_look(hash(gid)))
			main.add_child(rig)
			rig.build(Color(0.5, 0.5, 0.5))
			rig.dress(outs[gid])
			var ox: float = oc.x + (float(k % 5) - 2.0) * 1.1
			var oz: float = oc.z - 4.5 - float(k / 5) * 1.8
			rig.global_position = Vector3(ox, GameData.height(ox, oz), oz)
			rig.rotation.y = 0.35
			rigs.append(rig)
			k += 1
		p.visible = false
		for i in 30:
			for rig in rigs:
				rig.animate(1.0 / 30.0, 0.0, true)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("outfits.png"))
		print("saved outfits")
		p.visible = true
		p.spring.spring_length = 6.0
		for rig in rigs:
			rig.queue_free()
	# M19 skins line-up.
	# Art pass: side-on line-ups of the reshaped species (silhouettes read as their animal)
	for mg in [["menagerie", ["ridgeback_saurid", "ash_rhino", "thunderhoof_bull", "quill_lion", "snare_stag", "vault_hound"]],
			["menagerie2", ["mourning_toad", "slag_tortoise", "bell_ewe", "canopy_ram", "patchling", "tuskmaul", "mosshulk"]],
			["menagerie3", ["thunder_strider", "barkrot_troll", "brandhorn_brute", "grove_strider", "puddle_leaper", "sporeback"]],
			["horns", ["tuskmaul", "canopy_ram", "thunderhoof_bull", "ash_rhino", "brandhorn_brute"], 8.0],
			["wilds", ["greycoat_wolf", "ridge_bear", "highland_elk", "bristle_boar", "dire_lynx", "thornback_hog"]],
			["dragons", ["heath_drake", "hill_wyvern", "kite_lizard", "jawback_croc", "thorn_raptor", "rodtail_monitor"]],
			["folk", ["snatchkin", "boulder_troll", "the_faded", "hollow_walker", "glass_hound", "gantry_sloth"], 9.0],
			["plants", ["bloomshroom", "archroot", "glassbloom", "loam_roller", "wax_bee", "shardweaver"], 10.0],
			["elementals", ["shard_golem", "cinderling", "rainwalker", "galeling", "sky_eel", "yolkling"], 10.0],
			["hoofs", ["plumb_ox", "hook_goat", "forkhorn_elk", "shelter_bear", "scarline_boar", "choir_wolf", "tally_badger"]],
			["small", ["stilt_owl", "marble_newt", "gill_otter", "knot_python", "kiln_newt", "bellthroat_vulture", "vote_crow"], 7.0],
			["last", ["halfmask_fox", "gapshell_snail", "market_cat", "bell_hare", "brood_moa", "quilt_pangolin"], 8.0],
			["claws", ["ridge_bear", "boulder_troll", "thorn_raptor", "highland_elk"], 5.5],
			["faces", ["greycoat_wolf", "quill_lion", "thorn_raptor", "boulder_troll", "glass_hound"], 4.5],
			["faces_night", ["greycoat_wolf", "dire_lynx", "the_faded", "glass_hound", "choir_wolf"], 4.5, 0.97],
			["saddles", ["ridgeback_saurid", "mosshulk", "ash_rhino", "quill_lion", "tuskmaul", "thunderhoof_bull", "ridge_bear"], 13.0],
			["saddles2", ["highland_elk", "dire_lynx", "heath_drake", "jawback_croc", "plumb_ox", "hook_goat", "forkhorn_elk"], 13.0],
			["saddles3", ["shelter_bear", "sporeback", "snare_stag", "thorn_raptor", "thunder_strider", "grove_strider", "brood_moa"], 13.0],
			["saddles4", ["spire_griffon", "ember_drake", "hill_wyvern", "sky_eel"], 11.0],
			["guardians", ["the_arbiter", "worldroot_behemoth", "the_colossus_engine", "the_rot_queen", "the_hollow_mind"], 48.0],
			["guardians2", ["the_ledger_wraith", "the_cinder_tyrant", "the_tempest_wyrm", "the_grove_titan", "the_chimera_prime"], 52.0]]:
		if not only.split(",").has(mg[0]):
			continue
		if mg.size() > 3:
			main.time_of_day = float(mg[3])     # night line-ups: eyeshine
		var mc: Vector3 = Vector3(-14, 0, 112)
		mc.y = GameData.height(mc.x, mc.z) + 1.0
		main.streamer.ensure_loaded(mc)
		p.global_position = mc
		p._yaw = 0.0
		p._pitch = -0.1
		p.spring.spring_length = 4.0
		var mcs: Array = []
		var mx := -9.0
		for mid: String in mg[1]:
			var mcr := Creature.new()
			mcr.setup(mid, 1)
			main.spawner.add_child(mcr)
			var msz := float(GameData.species.get(mid, GameData.bosses.get(mid, {})).get("size", 1.0))
			mx += msz * 1.3
			var mz: float = mc.z - (float(mg[2]) if mg.size() > 2 else 13.0)
			mcr.global_position = Vector3(mc.x + mx, GameData.height(mc.x + mx, mz) + 0.2, mz)
			mx += msz * 1.3
			mcr.rotation.y = PI * 0.5 if mg.size() <= 2 else -PI * 0.22   # profile (line-ups) / three-quarter front (horns)
			mcr.set_physics_process(false)
			if mg[0].begins_with("saddles"):
				mcr.saddled = true
				mcr.update_saddle()
				mcr.rotation.y = PI * 0.5
			mcs.append(mcr)
		p.visible = false
		for i in 30:
			for mcr in mcs:
				mcr.body.animate(1.0 / 30.0, 0.0, false, false)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join(mg[0] + ".png"))
		print("saved ", mg[0])
		for mcr in mcs:
			mcr.queue_free()
		p.visible = true
	# M24 waystones: a roadside shrine at dusk, then its travel list.
	if only.split(",").has("waystone"):
		var wsd: Dictionary = GameData.waystone_sites()[3]
		var wsp: Vector3 = wsd["pos"]
		main.streamer.ensure_loaded(wsp)
		for w: Dictionary in GameData.waystone_sites():
			if not GameState.waystones_known.has(w["id"]):
				GameState.waystones_known.append(w["id"])
		for n in main.waystones:
			n._dim(false)
		p.global_position = wsp + Vector3(7.0, 0, 5.0)
		p.global_position.y = GameData.height(p.global_position.x, p.global_position.z) + 1.0
		var wl := wsp - p.global_position
		p._yaw = atan2(-wl.x, -wl.z)
		p._pitch = -0.05
		p.spring.spring_length = 5.0
		main.time_of_day = 0.76
		for i in 80:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("waystone.png"))
		print("saved waystone")
		main.hud.open_travel(wsd["id"])
		for i in 6:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("waystone_list.png"))
		print("saved waystone_list")
		main.hud.close_panel()
	# M26 walker creator: every page, thumbnails rendered.
	if only.split(",").has("creator"):
		var wc = load("res://scripts/ui/walker_creator.gd").new()
		wc.look = load("res://scripts/player/walker_look.gd").random(4242)
		wc.look["tattoo"] = 4
		main.hud.add_child(wc)
		for pg in ["presets", "body", "face", "eyes", "hair", "markings", "food"]:
			wc.show_page(pg)
			for i in 200:
				await get_tree().process_frame
				if wc._thumb_jobs.is_empty() and not wc._thumbing:
					break
			for i in 6:
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png(out_dir.path_join("creator_" + pg + ".png"))
			print("saved creator_", pg)
		wc.framing = "head"
		wc._aim()
		for i in 6:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("creator_face_zoom.png"))
		wc.queue_free()
	if only.split(",").has("walker_ingame"):
		GameState.walker_look = load("res://scripts/player/walker_look.gd").random(4242).merged({"tattoo": 4, "body": 5, "eyes": 2}, true)
		GameState.walker_name = "Ysolde"
		p.wear_outfit("")
		main.hud.layout.refresh_portrait()
		var wpos := _dry(Vector3(0, 0, 26))
		wpos.y = GameData.height(wpos.x, wpos.z) + 1.0
		p.global_position = wpos
		p._pitch = -0.08
		p._yaw = 0.25
		p.spring.spring_length = 3.2
		main.time_of_day = 0.4
		for i in 60:
			p.model.rotation.y = p._yaw + PI * 0.85
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("walker_ingame.png"))
		print("saved walker_ingame")
	if only.split(",").has("walker_sheet"):
		var WPs = load("res://scripts/ui/walker_portrait.gd")
		var sheet := Image.create(256 * 8, 256, false, Image.FORMAT_RGBA8)
		sheet.fill(Color(0.16, 0.42, 0.45))
		for i in 8:
			var lk: Dictionary = load("res://scripts/player/walker_look.gd").random(100 + i)
			lk["eyes"] = 1 + i % 4
			lk["tattoo"] = [0, 1, 2, 3, 5, 8, 9, 10][i]
			lk["head"] = 1 + i
			var t: Texture2D = await WPs.render(main, lk, 256, "head")
			var im := t.get_image()
			im.convert(Image.FORMAT_RGBA8)
			sheet.blend_rect(im, Rect2i(0, 0, 256, 256), Vector2i(i * 256, 0))
		sheet.save_png(out_dir.path_join("walker_sheet.png"))
		print("saved walker_sheet")
	# M24 the Bandit Keep, from the road side (outside the gate) and from above.
	for kshot in ["keep", "keep_air"]:
		if not only.split(",").has(kshot):
			continue
		var bkm: Node = main.bandit_camps
		var ksite: Dictionary = bkm.sites[0]
		var kpos: Vector3 = ksite["pos"]
		main.streamer.ensure_loaded(kpos)
		var kcn = bkm.build_keep(ksite)
		bkm._live["keep"] = kcn
		bkm.spawn_crew(kcn)
		for b in kcn.crew:
			b.set_physics_process(false)
		var out: Vector3 = kcn.global_transform * (Vector3(70.0, 0, 18.0) if kshot == "keep" else Vector3(55.0, 0, 40.0))
		out.y = GameData.height(out.x, out.z) + (1.0 if kshot == "keep" else 30.0)
		p.global_position = out
		var lk2 := kpos - out
		p._yaw = atan2(-lk2.x, -lk2.z)
		p._pitch = -0.08 if kshot == "keep" else -0.45
		p.spring.spring_length = 8.0
		main.time_of_day = 0.36
		for i in 70:
			for b in kcn.crew:
				if is_instance_valid(b) and b.human:
					b.human.animate(1.0 / 30.0, 0.0, true, 0.0)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join(kshot + ".png"))
		print("saved ", kshot, " at ", kpos)
		bkm.drop("keep")
	# M24 bandit camps: one of each size, crew out, seen from outside the wall.
	for csz in ["camp_small", "camp_medium", "camp_large"]:
		if not only.split(",").has(csz):
			continue
		var bcm: Node = main.bandit_camps
		var cs_site: Dictionary = {}
		for st: Dictionary in bcm.sites:
			if "camp_" + str(st["size"]) == csz:
				cs_site = st
				break
		var cpos: Vector3 = cs_site["pos"]
		main.streamer.ensure_loaded(cpos)
		var ccn = bcm.build_camp(cs_site)
		bcm._live[cs_site["id"]] = ccn
		bcm.spawn_crew(ccn)
		for b in ccn.crew:
			b.set_physics_process(false)
		var R: float = float(GameData.bandit_cfg["camps"][cs_site["size"]]["radius"])
		var gate: Vector3 = ccn.global_transform * Vector3(R + 14.0, 0, 0)
		gate.y = GameData.height(gate.x, gate.z) + 1.0
		p.global_position = gate
		var look := cpos - gate
		p._yaw = atan2(-look.x, -look.z)
		p._pitch = -0.2
		p.spring.spring_length = 6.0 + R * 0.3
		main.time_of_day = 0.45 if csz != "camp_large" else 0.8
		for i in 60:
			for b in ccn.crew:
				if is_instance_valid(b) and b.human:
					b.human.animate(1.0 / 30.0, 0.0, true, 0.0)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join(csz + ".png"))
		print("saved ", csz, " at ", cpos)
		bcm.drop(cs_site["id"])
	# M24 roads: stand on the road to a town, looking along it toward the town.
	if only.split(",").has("road"):
		var rt: Vector3 = GameData.town_centre(5)
		var rdir := Vector2(rt.x, rt.z).normalized()
		var rpos := Vector2.ZERO
		for k in 200:
			var t := 1300.0 + float(k) * 4.0
			var bp := rdir * t
			for sx in range(-70, 71, 1):
				var q := bp + Vector2(-rdir.y, rdir.x) * float(sx)
				if GameData.road_dist(q.x, q.y) < 0.6:
					rpos = q
					break
			if rpos != Vector2.ZERO:
				break
		var rp3 := Vector3(rpos.x, GameData.height(rpos.x, rpos.y) + 1.0, rpos.y)
		main.streamer.ensure_loaded(rp3)
		p.global_position = rp3
		p._yaw = atan2(-rdir.x, -rdir.y)
		p._pitch = -0.12
		p.spring.spring_length = 7.0
		main.time_of_day = 0.4
		for i in 90:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("road.png"))
		print("saved road at ", rp3)
	# M24 wild regions: stand in the heart of one of each kind and look out.
	for wr_id in ["wild_forest", "wild_plains", "wild_lakes", "wild_swamp", "wild_mountains"]:
		if not only.split(",").has(wr_id):
			continue
		var best := Vector3.INF
		var best_e := -1.0
		var rng_w := RandomNumberGenerator.new()
		rng_w.seed = 7
		for t in 4000:
			var ra := rng_w.randf() * TAU
			var rr := rng_w.randf_range(900.0, 4600.0)
			var q := Vector3(cos(ra) * rr, 0, sin(ra) * rr)
			var g := GameData.guild_at(q.x, q.z)
			if str(g.get("id", "")) != wr_id:
				continue
			var far_ok := true
			for ti in 10:
				far_ok = far_ok and GameData.territory_dist(ti, q.x, q.z) > 900.0
			if not far_ok:
				continue
			if wr_id == "wild_mountains":
				if GameData.range_at(q.x, q.z) > 0.8:
					best = q
					break
			elif GameData.fluid_at(q.x, q.z).is_empty():
				var e := GameData._edge01(q.x, q.z)
				if best == Vector3.INF or e > best_e:
					best = q
					best_e = e
		if best == Vector3.INF:
			print("no spot for ", wr_id)
			continue
		best.y = GameData.height(best.x, best.z) + 1.0
		main.streamer.ensure_loaded(best)
		p.global_position = best
		p._yaw = 0.6
		p._pitch = -0.22
		p.spring.spring_length = 11.0
		best.y += 3.0
		main.time_of_day = 0.42
		for i in 90:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join(wr_id + ".png"))
		print("saved ", wr_id, " at ", best, " edge ", best_e)
	# M23 saddles: the walker riding (seat follows the fitted saddle).
	for rid in [["ride_bear", "ridge_bear"], ["ride_drake", "heath_drake"], ["ride_raptor", "thorn_raptor"]]:
		if not only.split(",").has(rid[0]):
			continue
		var rc: Vector3 = Vector3(-14, 0, 112)
		rc.y = GameData.height(rc.x, rc.z) + 1.0
		main.streamer.ensure_loaded(rc)
		var rcr := Creature.new()
		rcr.setup(rid[1], 5)
		main.spawner.add_child(rcr)
		rcr.global_position = rc
		rcr._become_tamed()
		rcr.saddled = true
		rcr.update_saddle()
		p.mount(rcr)
		rcr.rotation.y = PI * 0.5
		p._yaw = PI * 0.25
		p._pitch = -0.15
		for i in 40:
			p._drive_mount(Vector3.ZERO, 1.0 / 30.0)
			await get_tree().process_frame
		p.spring.spring_length = 4.0 + float(GameData.species[rid[1]].get("size", 1.0)) * 1.5
		for i in 10:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join(rid[0] + ".png"))
		print("saved ", rid[0])
		p.dismount()
		rcr.queue_free()
	# M23 ability effects: breath cones, storm, spores, veil, ward, ping.
	for ab in [["fx_breath", ["heath_drake", "sparkwyrm", "mire_crawler"]], ["fx_magic", ["thunder_strider", "sporeback", "dire_lynx", "gapshell_snail", "stilt_owl", "mosshulk"]]]:
		if not only.split(",").has(ab[0]):
			continue
		var fc: Vector3 = Vector3(-14, 0, 112)
		fc.y = GameData.height(fc.x, fc.z) + 1.0
		main.streamer.ensure_loaded(fc)
		p.global_position = fc
		p._yaw = 0.0
		p._pitch = -0.12
		p.spring.spring_length = 4.0
		GameState.mana = 9999.0
		var fcs: Array = []
		var fx_x := -10.0
		for fid: String in ab[1]:
			var fcr := Creature.new()
			fcr.setup(fid, 5)
			main.spawner.add_child(fcr)
			var fsz := float(GameData.species[fid].get("size", 1.0))
			fx_x += 2.0 + fsz * 1.4
			var fz: float = fc.z - 14.0
			fcr.global_position = Vector3(fc.x + fx_x, GameData.height(fc.x + fx_x, fz) + 0.2, fz)
			fx_x += fsz * 1.4
			fcr._become_tamed()
			fcr._ability_cd = 0.0
			fcr.rotation.y = -PI * 0.35 if ab[0] == "fx_breath" else 0.0
			fcr.set_physics_process(false)
			fcs.append(fcr)
			var foe := Creature.new()
			foe.setup("greycoat_wolf", 1)
			main.spawner.add_child(foe)
			var fp := fcr.global_position + fcr.global_transform.basis.z * 5.0
			foe.global_position = Vector3(fp.x, GameData.height(fp.x, fp.z) + 0.2, fp.z)
			foe.set_physics_process(false)
			fcs.append(foe)
		p.visible = false
		for i in 15:
			await get_tree().process_frame
		# Software renders draw ~1 frame a second: slow game time down so the
		# particles get real simulation steps before the capture.
		Engine.time_scale = 0.04
		for fcr in fcs:
			if fcr.tamed:
				fcr.use_ability(false, null)
		var sim_t := 0.0
		var sim_want := 0.4 if ab[0] == "fx_breath" else 0.9       # seconds of game time
		var guard := 0
		while sim_t < sim_want and guard < 600:
			for fcr in fcs:
				fcr.body.animate(1.0 / 30.0, 0.0, false, false)
			await get_tree().process_frame
			sim_t += get_process_delta_time()
			guard += 1
		get_viewport().get_texture().get_image().save_png(out_dir.path_join(ab[0] + ".png"))
		Engine.time_scale = 1.0
		print("saved ", ab[0])
		for fcr in fcs:
			if fcr.veiled:
				fcr.set_veil(false)
			GameState.tames.erase(fcr)
			fcr.queue_free()
		p.visible = true
	# M23 attack poses: each creature frozen in its wind-up, then mid-strike.
	if only.split(",").has("attacks"):
		var ac: Vector3 = Vector3(-14, 0, 112)
		ac.y = GameData.height(ac.x, ac.z) + 1.0
		main.streamer.ensure_loaded(ac)
		p.global_position = ac
		p._yaw = 0.0
		p._pitch = -0.12
		p.spring.spring_length = 4.0
		var acs: Array = []
		var ax := -8.5
		var pairs := [["brandhorn_brute", "pound"], ["ridgeback_saurid", "tail_slam"], ["quill_lion", "claw"], ["thorn_raptor", "pounce"], ["ash_rhino", "gore"], ["ember_drake", "breath"]]
		for pr in pairs:
			var acr := Creature.new()
			acr.setup(pr[0], 1)
			main.spawner.add_child(acr)
			var asz := float(GameData.species[pr[0]].get("size", 1.0))
			ax += asz * 1.7
			acr.global_position = Vector3(ac.x + ax, GameData.height(ac.x + ax, ac.z - 12.0) + 0.2, ac.z - 12.0)
			ax += asz * 1.7
			acr.rotation.y = PI * 0.5
			acr.set_physics_process(false)
			acs.append(acr)
		p.visible = false
		for i in 20:
			for acr in acs:
				acr.body.animate(1.0 / 30.0, 0.0, false, false)
			await get_tree().process_frame
		for k in acs.size():
			acs[k].body.windup(0.6, pairs[k][1])
		for i in 16:
			for acr in acs:
				acr.body.animate(1.0 / 30.0, 0.0, false, false)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("attacks_windup.png"))
		print("saved attacks_windup")
		for k in acs.size():
			acs[k].body.strike(pairs[k][1])
		for i in 5:
			for acr in acs:
				acr.body.animate(1.0 / 30.0, 0.0, false, false)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("attacks_strike.png"))
		print("saved attacks_strike")
		for acr in acs:
			acr.queue_free()
		p.visible = true
	if only.split(",").has("skins") or only.split(",").has("roster"):
		var kc: Vector3 = Vector3(-14, 0, 112)
		kc.y = GameData.height(kc.x, kc.z) + 1.0
		main.streamer.ensure_loaded(kc)
		p.global_position = kc
		p._yaw = 0.0
		p._pitch = -0.16
		p.spring.spring_length = 3.0
		var sks: Array = []
		var ids := ["ridgeback_saurid", "ember_drake", "cogbeetle", "vault_hound", "sporeback", "thunder_strider"]
		var shot_name := "skins"
		if only.split(",").has("roster"):
			ids = ["tuskmaul", "brandhorn_brute", "barkrot_troll", "quill_lion", "thunderhoof_bull", "puddle_leaper"]
			shot_name = "roster"
		for k in ids.size():
			var kcr := Creature.new()
			kcr.setup(ids[k], 6)
			main.spawner.add_child(kcr)
			var kx: float = kc.x + (float(k % 3) - 1.0) * 4.2
			var kz: float = kc.z - 6.0 - float(k / 3) * 5.0
			kcr.global_position = Vector3(kx, GameData.height(kx, kz) + 0.2, kz)
			kcr.rotation.y = 0.9
			kcr.set_physics_process(false)
			sks.append(kcr)
		p.visible = false
		for i in 30:
			for kcr in sks:
				kcr.body.animate(1.0 / 30.0, 0.0, false, false)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join(shot_name + ".png"))
		print("saved " + shot_name)
		p.visible = true
		p.spring.spring_length = 6.0
		for kcr in sks:
			kcr.queue_free()
	# Idle life: a grazing Mosshulk, a sniffing hound, a sleeping saurid.
	if only.split(",").has("idle_life"):
		var ic: Vector3 = Vector3(-10, 0, 112)
		ic.y = GameData.height(ic.x, ic.z) + 1.0
		main.streamer.ensure_loaded(ic)
		p.global_position = ic
		p._yaw = 0.0
		p._pitch = -0.15
		p.spring.spring_length = 4.0
		var idl: Array = []
		for ik in [["mosshulk", 3.5, -8.0, "graze", -0.8], ["vault_hound", -2.2, -4.5, "sniff", 1.2], ["ridgeback_saurid", -0.4, -9.5, "sleep", 2.0]]:
			var icr := Creature.new()
			icr.setup(ik[0], 6)
			main.spawner.add_child(icr)
			var ix: float = ic.x + float(ik[1])
			var iz: float = ic.z + float(ik[2])
			icr.global_position = Vector3(ix, GameData.height(ix, iz) + 0.2, iz)
			icr.rotation.y = float(ik[4])
			icr.set_physics_process(false)
			icr.start_idle_action(ik[3])
			idl.append(icr)
		p.visible = false
		for i in 40:
			for icr in idl:
				icr._update_body_pose()
				icr.body.animate(1.0 / 20.0, 0.0, false, false)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("idle_life.png"))
		print("saved idle_life")
		p.visible = true
		p.spring.spring_length = 6.0
		for icr in idl:
			icr.queue_free()
	# Fur shells close up: a Vault Hound and a Mosshulk.
	if only.split(",").has("fur"):
		var fc: Vector3 = Vector3(10, 0, 110)
		fc.y = GameData.height(fc.x, fc.z) + 1.0
		main.streamer.ensure_loaded(fc)
		p.global_position = fc
		p._yaw = 0.0
		p._pitch = -0.12
		p.spring.spring_length = 3.0
		var furs: Array = []
		for fk in [["vault_hound", -1.6, -3.6], ["mosshulk", 2.4, -6.5]]:
			var fcr := Creature.new()
			fcr.setup(fk[0], 6)
			main.spawner.add_child(fcr)
			var fx: float = fc.x + float(fk[1])
			var fz: float = fc.z + float(fk[2])
			fcr.global_position = Vector3(fx, GameData.height(fx, fz) + 0.2, fz)
			fcr.rotation.y = 0.9 if fk[0] == "vault_hound" else -0.6
			fcr.set_physics_process(false)
			furs.append(fcr)
		p.visible = false
		for i in 30:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("fur.png"))
		print("saved fur")
		p.visible = true
		p.spring.spring_length = 6.0
		for fcr in furs:
			fcr.queue_free()
	# Speed feel: full sprint FOV kick + wind streaks (forced on for the shot).
	if only.split(",").has("speed"):
		var spc: Vector3 = _dry(GameData.district_center(1, 300.0))
		spc.y = GameData.height(spc.x, spc.z) + 1.0
		main.streamer.ensure_loaded(spc)
		p.global_position = spc
		p._yaw = 0.8
		p._pitch = -0.1
		for i in 10:
			await get_tree().process_frame
		p.set_physics_process(false)
		p.camera.fov = float(Settings.get_value("fov")) + p.FOV_KICK
		(main.post_rect.material as ShaderMaterial).set_shader_parameter("speed_fx", 1.0)
		for i in 6:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("speed.png"))
		print("saved speed")
		p.set_physics_process(true)
	# Death topple: an Ash Rhino keeling over (slowed time).
	if only.split(",").has("death"):
		var dc: Vector3 = Vector3(-6, 0, 118)
		dc.y = GameData.height(dc.x, dc.z) + 1.0
		main.streamer.ensure_loaded(dc)
		p.global_position = dc
		p._yaw = 0.0
		p._pitch = -0.12
		var dcr := Creature.new()
		dcr.setup("ash_rhino", 8)
		main.spawner.add_child(dcr)
		dcr.global_position = Vector3(dc.x, GameData.height(dc.x, dc.z - 7.0) + 0.2, dc.z - 7.0)
		dcr.rotation.y = PI * 0.5
		dcr.set_physics_process(false)
		for i in 10:
			dcr.body.animate(1.0 / 30.0, 0.0, false, false)
			await get_tree().process_frame
		Engine.time_scale = 0.03
		dcr.take_damage(dcr.max_hp * 2.0, 0.0, p)
		for i in 5:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("death.png"))
		print("saved death")
		Engine.time_scale = 1.0
	# Lock-on: the reticle on a Thornmaw, camera framing it.
	if only.split(",").has("lock_on"):
		var lc: Vector3 = Vector3(-6, 0, 118)
		lc.y = GameData.height(lc.x, lc.z) + 1.0
		main.streamer.ensure_loaded(lc)
		p.global_position = lc
		p._yaw = 0.0
		p._pitch = -0.1
		var lkc := Creature.new()
		lkc.setup("thornmaw", 8)
		main.spawner.add_child(lkc)
		lkc.global_position = Vector3(lc.x + 3.0, GameData.height(lc.x + 3.0, lc.z - 9.0) + 0.2, lc.z - 9.0)
		lkc.rotation.y = 0.6
		lkc.set_physics_process(false)
		await get_tree().process_frame
		p.toggle_lock()
		for i in 40:
			lkc.body.animate(1.0 / 30.0, 0.0, false, false)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("lock_on.png"))
		print("saved lock_on")
		p.lock_target = null
		lkc.queue_free()
	# Build mode: the hologram ghost of a wall on a fresh foundation.
	if only.split(",").has("build_ghost"):
		var bgc: Vector3 = _dry(GameData.district_center(1, 300.0))
		bgc.y = GameData.height(bgc.x, bgc.z) + 1.0
		main.streamer.ensure_loaded(bgc)
		p.global_position = bgc
		p._yaw = 0.3
		p._pitch = -0.45
		GameState.add_item("thatch", 200, true)
		GameState.add_item("fiber", 200, true)
		GameState.add_item("wood", 200, true)
		var bsys: Node = p.builder
		bsys.set_active(true)
		bsys.piece_i = bsys.piece_ids.find("foundation")
		bsys.tier_i = 0
		for i in 10:
			await get_tree().process_frame
		bsys._update_ghost()
		bsys.place()
		bsys.piece_i = bsys.piece_ids.find("wall")
		bsys._refresh_ghost_mesh()
		for i in 40:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("build_ghost.png"))
		print("saved build_ghost")
		bsys.set_active(false)
	# Moon: a waning crescent over the Plaza in the evening.
	if only.split(",").has("moon"):
		var mc: Vector3 = Vector3(20, 0, 60)
		mc.y = GameData.height(mc.x, mc.z) + 1.5
		main.streamer.ensure_loaded(mc)
		p.global_position = mc
		main.time_of_day = 0.82
		main.day_count = 2          # phase 0.5 + 2.82 / 8 = 0.85 -> waning crescent
		main._update_sun()
		var md: Vector3 = main.sun.global_transform.basis.z   # toward the moon (light travels along -z)
		p._yaw = atan2(-md.x, -md.z) + 0.32   # moon off to the side of the walker
		p._pitch = clampf(asin(md.y) * 0.75, -1.2, 1.2)
		for i in 30:
			main.time_of_day = 0.82
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("moon.png"))
		print("saved moon")
	# World map with a few explored routes out of the Plaza.
	if only.split(",").has("world_map") or only.split(",").has("world_map_full"):
		if only.split(",").has("world_map_full"):     # M24: the whole wide world revealed
			var cells := int(GameData.WORLD_RADIUS / GameState.EXPLORE_CELL) + 1
			for ex in range(-cells, cells + 1):
				for ez in range(-cells, cells + 1):
					GameState.explored["%d,%d" % [ex, ez]] = true
		for wi in [0, 1, 4, 7]:
			var wc: Vector3 = GameData.district_center(wi, 700.0)
			for st in 12:
				GameState.mark_explored(wc * (float(st) / 11.0), 2)
		main.hud.toggle_world_map()
		main.hud.world_map.wait_built()
		for i in 6:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("world_map.png"))
		print("saved world_map")
		main.hud.toggle_world_map()
	# Loading card (held with a tiny time scale: it fades once chunks exist).
	if only.split(",").has("loading"):
		Engine.time_scale = 0.01
		main.hud.show_loading(GameData.district_center(1, 320.0))
		for i in 4:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("loading.png"))
		print("saved loading")
		Engine.time_scale = 1.0
		main.hud.loading.visible = false
	# Photo mode: free camera low beside the walker, shallow depth of field.
	if only.split(",").has("photo"):
		var phc: Vector3 = _dry(GameData.district_center(1, 320.0))
		phc.y = GameData.height(phc.x, phc.z) + 1.0
		main.streamer.ensure_loaded(phc)
		p.global_position = phc
		p._yaw = 0.6
		p._pitch = -0.05
		for i in 30:
			await get_tree().process_frame
		main.photo.enter()
		var pfw: Vector3 = -p.global_transform.basis.z
		main.photo.cam.global_position = p.global_position + Vector3(1.6, 0.4, 1.6)
		main.photo.cam.look_at(p.global_position + Vector3.UP * 0.9)
		var pe: Vector3 = main.photo.cam.global_transform.basis.get_euler()
		main.photo._pitch = pe.x
		main.photo._yaw = pe.y
		main.photo._sliders["focus"].value = 3.0
		main.photo._sliders["blur"].value = 0.12
		for i in 20:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("photo.png"))
		print("saved photo")
		main.photo.exit()
	# Harvest feedback: a jungle tree mid-sway shedding leaves, wood flying to the HUD.
	if only.split(",").has("harvest"):
		var hc: Vector3 = _dry(GameData.district_center(1, 380.0))
		hc.y = GameData.height(hc.x, hc.z) + 1.0
		main.streamer.ensure_loaded(hc)
		await get_tree().process_frame
		var tree_n: Node3D = null
		for hn in get_tree().get_nodes_in_group("harvestable"):
			if hn.kind.begins_with("tree") and GameData.fluid_at(hn.global_position.x, hn.global_position.z).is_empty() and (tree_n == null or hn.global_position.distance_to(hc) < tree_n.global_position.distance_to(hc)):
				tree_n = hn
		if tree_n:
			var hdir := Vector3(1, 0, 0.4).normalized()
			var hp := tree_n.global_position - hdir * 2.6
			hp.y = GameData.height(hp.x, hp.z) + 1.0
			p.global_position = hp
			p._yaw = atan2(hdir.x, hdir.z) + PI + 0.35
			p._pitch = -0.02
			p.spring.spring_length = 7.0
			for i in 20:
				await get_tree().process_frame
			tree_n.hp = 1e9
			Engine.time_scale = 0.02   # lavapipe frames are slow: keep the sway / leaves / icon mid-flight
			tree_n.harvest(1.0, "")
			main.hud.fly_pickup("wood", 4, tree_n.global_position + Vector3.UP * 1.2)
			for i in 6:
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png(out_dir.path_join("harvest.png"))
			Engine.time_scale = 1.0
			print("saved harvest")
			p.spring.spring_length = 6.0
	# Footprints: a trail pressed into the volcanic ash.
	if only.split(",").has("footprints"):
		var fpc: Vector3 = _dry(GameData.district_center(5, 300.0))
		fpc.y = GameData.height(fpc.x, fpc.z) + 0.1
		main.streamer.ensure_loaded(fpc)
		for i in 10:
			var fpp := fpc + Vector3(0, 0, -float(i) * 0.55)
			fpp.y = GameData.height(fpp.x, fpp.z) + 0.05
			p.global_position = fpp
			p.model.rotation.y = PI
			p.take_step()
		p._yaw = 0.0
		p._pitch = -0.55
		p.spring.spring_length = 3.5
		for i in 40:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("footprints.png"))
		print("saved footprints")
		p.spring.spring_length = 6.0
	# Rain on the plaza: puddles on the cobbles reflecting the sky.
	if only.split(",").has("rain_plaza"):
		var rp := Vector3(6, 0, 30)
		rp.y = GameData.height(rp.x, rp.z) + 1.5
		main.streamer.ensure_loaded(rp)
		p.global_position = rp
		p._yaw = 0.2
		p._pitch = -0.28
		p.spring.spring_length = 7.0
		main.weather.force("rain")
		main.weather.intensity = 1.0
		for i in 80:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("rain_plaza.png"))
		print("saved rain_plaza")
		main.weather.force("clear")
	# A small base showing the five building tiers, a campfire and a ward stone.
	if only.split(",").has("base"):
		var BSb := preload("res://scripts/player/building_system.gd")
		var bc := _dry(GameData.district_center(1, 260.0))
		bc.y = GameData.height(bc.x, bc.z)
		main.streamer.ensure_loaded(bc)
		var tiers := ["thatch", "wood", "stone", "metal", "aethersteel"]
		var cells := 0
		for k in 5:
			var o := bc + Vector3(k * 4.0 - 8.0, 0, 0)
			var fy := bc.y + 0.25
			BSb.spawn_piece(main, "foundation", tiers[k], Transform3D(Basis(), Vector3(o.x, fy, o.z)), Vector2i(7000 + k, 7000), 0, "base%d,f" % k)
			BSb.spawn_piece(main, "wall", tiers[k], Transform3D(Basis(), Vector3(o.x, fy + 0.25 + 1.5, o.z - 2.0)), Vector2i(7000 + k, 7001), 0, "base%d,w" % k)
			if k % 2 == 0:
				BSb.spawn_piece(main, "pillar", tiers[k], Transform3D(Basis(), Vector3(o.x + 2.0, fy + 0.25 + 1.5, o.z + 2.0)), Vector2i(7000 + k, 7002), 0, "base%d,p" % k)
			cells += 1
		BSb.spawn_piece(main, "campfire", "stone", Transform3D(Basis(), bc + Vector3(-2, 0.7, 4)), Vector2i(7100, 7100), 0, "base,cf")
		var bw: Node = BSb.spawn_piece(main, "ward_stone", "stone", Transform3D(Basis(), bc + Vector3(6, 0.5, 5)), Vector2i(7101, 7101), 0, "base,ws")
		bw.ward_mana = 150.0
		bw._ward_glow()
		var from := bc + Vector3(2, 0, 12)
		from.y = GameData.height(from.x, from.z) + 1.5
		p.global_position = from
		p._yaw = 0.0
		p._pitch = -0.2
		p.spring.spring_length = 6.0
		for i in 40:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("base.png"))
		print("saved base")
	# QA: a creature across a gentle slope (planted feet) and footstep dust puffs.
	if only.split(",").has("slope_qa"):
		var sq := _dry(GameData.district_center(1, 300.0))
		var found := false
		for t in 200:
			var h0 := GameData.height(sq.x, sq.z)
			var gx := GameData.height(sq.x + 3, sq.z) - GameData.height(sq.x - 3, sq.z)
			var gz := GameData.height(sq.x, sq.z + 3) - GameData.height(sq.x, sq.z - 3)
			var sl := Vector2(gx, gz).length() / 6.0              # rise per metre
			var bump := absf(GameData.height(sq.x + 6, sq.z + 6) - h0) + absf(GameData.height(sq.x - 6, sq.z - 6) - h0)
			if sl > 0.12 and sl < 0.3 and bump < 4.0 and GameData.fluid_at(sq.x, sq.z).is_empty():
				found = true
				break
			sq += Vector3(5, 0, 2)
		print("slope_qa found=", found, " at ", sq)
		sq.y = GameData.height(sq.x, sq.z)
		main.streamer.ensure_loaded(sq)
		var sc := Creature.new()
		sc.setup("ridgeback_saurid", 10)
		main.spawner.add_child(sc)
		sc.global_position = sq          # origin at the ground (physics is off for the shot)
		# Walk across the slope (perpendicular to the gradient) so the legs differ in height.
		var grad := Vector3(GameData.height(sq.x + 1, sq.z) - GameData.height(sq.x - 1, sq.z), 0, GameData.height(sq.x, sq.z + 1) - GameData.height(sq.x, sq.z - 1))
		var across := grad.cross(Vector3.UP).normalized() if grad.length() > 0.01 else Vector3.RIGHT
		sc.rotation.y = atan2(across.x, across.z)
		sc.set_physics_process(false)
		var side := across.cross(Vector3.UP).normalized()
		var cam_at := sq + side * 6.5
		cam_at.y = GameData.height(cam_at.x, cam_at.z) + 1.2
		p.global_position = cam_at
		p.visible = false
		var tos := sq - cam_at
		p._yaw = atan2(-tos.x, -tos.z)
		p._pitch = -0.12
		p.spring.spring_length = 1.0
		for i in 50:
			sc._update_body_pose()
			sc.body.plant_feet = true
			sc.body.animate(1.0 / 60.0, 0.5, false, false)
			if i % 10 == 0:
				for lg in sc.body.legs:
					var ft: Node3D = lg.get_meta("foot")
					FX.puff(ft.global_position, Color(0.55, 0.48, 0.36), 1.2)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("slope_qa.png"))
		print("saved slope_qa stretch=", sc.body.leg_stretch)
		p.visible = true
		sc.queue_free()
	# Night hunters closing in (red eyes) in the jungle at night.
	if only.split(",").has("night_hunt"):
		var hp0 := _dry(GameData.district_center(1, 350.0))
		hp0.y = GameData.height(hp0.x, hp0.z) + 1.5
		main.streamer.ensure_loaded(hp0)
		p.global_position = hp0
		main.time_of_day = 0.02
		main.night_level = 1.0
		main.night_hunt._cool = 0.0
		main.night_hunt.tick(0.1)
		var k2 := 0
		for hc in main.night_hunt.pack:
			hc.set_physics_process(false)
			hc.global_position = hp0 + Vector3(-2.0 + k2 * 3.0, -1.0, -5.0 - k2)
			hc.global_position.y = GameData.height(hc.global_position.x, hc.global_position.z) + 0.3
			hc.look_at(Vector3(hp0.x, hc.global_position.y, hp0.z), Vector3.UP)
			hc.rotate_y(PI)
			k2 += 1
		p._yaw = 0.0
		p._pitch = -0.1
		p.spring.spring_length = 4.0
		main._night_t = -10.0
		for i in 60:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("night_hunt.png"))
		print("saved night_hunt")
		main.time_of_day = 0.36
	# Morning sun shafts through the jungle canopy.
	if only.split(",").has("shafts"):
		var sh := _dry(GameData.district_center(1, 330.0))
		sh.y = GameData.height(sh.x, sh.z) + 1.5
		main.streamer.ensure_loaded(sh)
		p.global_position = sh
		main.time_of_day = 0.3
		main.env.volumetric_fog_density = 0.014
		main.env.volumetric_fog_anisotropy = 0.85
		main.env.fog_sun_scatter = 0.4
		main._update_sun()
		var sd: Vector3 = main.sun.global_transform.basis.z      # points back toward the sun
		p._yaw = atan2(-sd.x, -sd.z) + PI + 0.25
		p._pitch = 0.12
		p.spring.spring_length = 5.0
		for i in 50:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("shafts.png"))
		print("saved shafts")
		main.time_of_day = 0.36
	if only == "" or only.split(",").has("city_night"):
		var np := GameData.district_center(0, 300.0)
		np.x = floorf(np.x / 64.0) * 64.0 + 3.0
		np.y = GameData.height(np.x, np.z) + 2.0
		main.streamer.ensure_loaded(np)
		p.global_position = np
		p._yaw = PI
		p._pitch = -0.1
		p.spring.spring_length = 9.0
		main.time_of_day = 0.02
		main._night_t = -10.0
		for i in 60:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("city_night.png"))
		print("saved city_night")
		main.time_of_day = 0.36
	if only == "" or only.split(",").has("boss_intro"):
		var al: Node = main.altars[5]
		main.streamer.ensure_loaded(al.global_position)
		p.global_position = al.global_position + Vector3(0, 2, 30)
		var ib: Node = al.summon()
		p.boss_cam.play_intro(ib)
		# Wait on intro time, not frames: software GL can be slower than the 3.2 s intro.
		var bi_frames := 0
		while p.boss_cam.intro_active and p.boss_cam._intro_t < 2.0 and bi_frames < 600:
			bi_frames += 1
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("boss_intro.png"))
		print("saved boss_intro")
		p.boss_cam.end_intro()
		# Armour break: enough damage at once shatters the guard in a spark spray.
		var to_b: Vector3 = ib.global_position - p.global_position
		p._yaw = atan2(-to_b.x, -to_b.z)
		p._pitch = -0.08
		p.global_position = ib.global_position - to_b.normalized() * 14.0 + to_b.normalized().cross(Vector3.UP) * 5.0 + Vector3.UP * 1.0
		p.spring.spring_length = 4.0
		p.boss_cam.set_physics_process(false)     # hold the shot: no boss framing pull-back
		for i in 4:
			await get_tree().physics_frame
		ib.take_damage(ib.max_hp * 0.07, 0.0, p)
		while FX.hit_stop_active():          # sparks freeze during hit-stop
			await get_tree().process_frame
		# Software GL frames are slow: crawl game time so the 0.9 s spray is still airborne.
		Engine.time_scale = 0.06
		for i in 4:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("armour_break.png"))
		Engine.time_scale = 1.0
		print("saved armour_break")
		p.boss_cam.set_physics_process(true)
		p.spring.spring_length = 6.0
		ib.queue_free()
		al.boss_alive = null
		if al.arena:
			al.arena.seal(false)
	# Guild architecture: a street view, the first public hall and sundial court, a night view.
	if only.contains("arch_azure"):          # or one view: arch_azure_hall, ..._night
		await _arch_shots("arch_azure", 0, out_dir, only)
	if only.contains("village"):
		await _village_shots(out_dir, only)
	if only.contains("room_") or only.contains("sign_") or only.contains("civic_"):
		await _room_shots(out_dir, only)
	if only.contains("arch_skyforge"):
		await _arch_shots("arch_skyforge", 2, out_dir, only)
	for ast in [["arch_gilded", 4], ["arch_veilmind", 7], ["arch_quickgene", 9]]:
		if only.contains(ast[0]):
			await _arch_shots(ast[0], ast[1], out_dir, only)
	# Story: a guardian's last words on screen, then the journal page.
	if only.split(",").has("guardian_truth"):
		var gt_saved := GameState.bosses_defeated.duplicate()
		GameState.bosses_defeated = {"the_arbiter": 1, "the_ledger_wraith": 1}
		p.global_position = Vector3(6, GameData.height(6, 46) + 0.5, 46)
		main.hud.show_guardian_truth("the_ledger_wraith")
		var gt_t := Time.get_ticks_msec()
		while main.hud.truth_card.modulate.a < 0.99 and Time.get_ticks_msec() - gt_t < 60000:
			await get_tree().process_frame
		for i in 3:          # let the fully faded-in frame reach the screen
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("guardian_truth.png"))
		main.hud.truth_card.visible = false
		main.hud.toggle_panel("quests")
		for i in 4:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("guardian_journal.png"))
		main.hud.close_panel()
		GameState.bosses_defeated = gt_saved
		print("saved guardian_truth")
	# Player model close-up: the articulated Riftwalker mid-stride with a spear.
	if only == "" or only.split(",").has("player_model"):
		var pm := Vector3(6, 0, 46)
		pm.y = GameData.height(pm.x, pm.z) + 0.2
		main.streamer.ensure_loaded(pm)
		p.global_position = pm
		await get_tree().physics_frame
		await get_tree().physics_frame
		p.set_physics_process(false)
		GameState.add_item("spear", 1, true)
		GameState.equipped = "spear"
		p.body.set_held("spear")
		p.model.rotation.y = 0.6
		p._yaw = 0.6 + 0.55             # camera in front, off the left shoulder
		p._pitch = -0.12
		p.spring.spring_length = 3.6
		p.cam_pivot.rotation = Vector3(p._pitch, p._yaw, 0)
		for i in 26:
			p.body.animate(1.0 / 60.0, 9.0, true)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("player_model.png"))
		print("saved player_model")
		p.set_physics_process(true)
		GameState.equipped = ""
		p.spring.spring_length = 6.0
	# Menus: the title screen over the orbiting Plaza camera, then the pause menu.
	if only == "" or only.split(",").has("title"):
		p.visible = false
		main.time_of_day = 0.3
		main.start_title_camera()
		main._title_t = 20.0
		main.hud.show_title()
		var tt0 := Time.get_ticks_msec()
		for i in 5:
			await get_tree().process_frame
		while Time.get_ticks_msec() - tt0 < 60000 and (not main.streamer._pending.is_empty() or not main.streamer._stage_queue.is_empty() or main.hud.title_screen.modulate.a < 0.99):
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("title.png"))
		print("saved title")
		main.hud.close_title()
		main.stop_title_camera()
		main.streamer.target = p
		p.camera.current = true
		p.visible = true
		main.time_of_day = 0.36
	if only == "" or only.split(",").has("pause"):
		main.hud.toggle_pause()
		for i in 6:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("pause.png"))
		print("saved pause")
		main.hud.resume()
	# FX check: armour-break sparks in open ground in front of the camera.
	if only.split(",").has("sparks"):
		var spp := Vector3(0, GameData.height(0, 40) + 1.5, 40)
		p.global_position = spp
		p._yaw = 0.0
		p._pitch = -0.1
		await get_tree().physics_frame
		var cam_fwd: Vector3 = -p.camera.global_transform.basis.z
		FX.sparks(p.global_position + Vector3(cam_fwd.x, 0, cam_fwd.z).normalized() * 4.0 + Vector3.UP * 1.0, Vector3.UP, 1.5)
		Engine.time_scale = 0.06
		for i in 4:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("sparks.png"))
		print("saved sparks")
		Engine.time_scale = 1.0
	# Ambient life shots: jungle fireflies at night, birds over a city by day.
	for am in [["ambient_night", 1, 420.0, 0.02, -0.05], ["ambient_birds", 0, 300.0, 0.4, 0.35]]:
		if only != "" and not only.split(",").has(am[0]):
			continue
		var ap2 := _dry(GameData.district_center(am[1], am[2])) if am[0] != "ambient_birds" else Vector3(0, 0, 60)
		ap2.y = GameData.height(ap2.x, ap2.z) + 2.0
		main.streamer.ensure_loaded(ap2)
		p.global_position = ap2
		p._yaw = 2.4
		if am[0] == "ambient_birds":
			main.ambient.set_biome("plaza")
			var to_flock := Vector3(25, 0, -30)   # the flock's offset from the player
			p._yaw = atan2(to_flock.x, to_flock.z) + PI
		p._pitch = am[4]
		p.spring.spring_length = 7.0
		main.time_of_day = am[3]
		for i in 90:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join(am[0] + ".png"))
		print("saved ", am[0])
	main.time_of_day = 0.36
	# UI shot: themed settings panel over the plaza.
	if only == "" or only.split(",").has("ui"):
		var upos := Vector3(0, GameData.height(0, 40) + 2.0, 40)
		p.global_position = upos
		p._yaw = PI
		p._pitch = -0.2
		main.hud.toggle_panel("settings")
		for i in 20:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("ui_settings.png"))
		print("saved ui")
		main.hud.close_panel()
	# Combat feel shot: damage numbers, a dissolving creature, hurt flash.
	if only == "" or only.split(",").has("combat"):
		var cpos := _dry(GameData.district_center(7, 360.0))
		cpos.y = GameData.height(cpos.x, cpos.z) + 2.0
		main.streamer.ensure_loaded(cpos)
		p.global_position = cpos
		p._yaw = 0.0
		p._pitch = -0.25
		p.spring.spring_length = 9.0
		for i in 20:
			await get_tree().process_frame
		var fwd: Vector3 = -p.camera.global_transform.basis.z
		fwd.y = 0
		fwd = fwd.normalized()
		var victims: Array = []
		for k in 2:
			var c := Creature.new()
			c.setup(["mosshulk", "thunder_strider"][k], 12)
			main.spawner.add_child(c)
			c.global_position = cpos + fwd * 7.0 + fwd.cross(Vector3.UP) * (k * 5.0 - 2.5)
			c.set_physics_process(false)
			victims.append(c)
		for i in 10:
			await get_tree().process_frame
		FX.hit_stop_enabled = false
		for i in 4:
			victims[0].take_damage(14.0 + i * 9.0, 0.0, p)
		victims[1].take_damage(1e6, 0.0, p)   # dissolving
		p.take_damage(25.0, 0.0, victims[0])
		GameState.health = GameState.max_health
		for i in 3:   # software rendering is slow: numbers/dissolve last < 1 s
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("combat.png"))
		print("saved combat")
		FX.hit_stop_enabled = true
	# Boss shot
	if only != "" and not only.split(",").has("boss"):
		get_tree().quit(0)
		return
	var altar: Node = main.altars[5]
	var ap: Vector3 = altar.global_position
	main.streamer.ensure_loaded(ap)
	var boss: Node = altar.summon()
	boss.set_physics_process(false)   # lavapipe frames are slow: it walked up and filled the frame
	p.global_position = ap + Vector3(0, 2, 40)
	p._yaw = 0.0
	p._pitch = -0.1
	p.spring.spring_length = 12.0
	for i in 45:
		await get_tree().process_frame
	boss.set_physics_process(false)
	get_viewport().get_texture().get_image().save_png(out_dir.path_join("boss_cinder_tyrant.png"))
	print("saved boss")
	get_tree().quit(0)


## A dry spot ~12 m from a fluid of this kind, and the camera yaw that faces it.
func _find_shore(kind: String) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 30000:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * (GameData.WORLD_RADIUS - GameData.BORDER_WIDTH)
		var x := cos(a) * r
		var z := sin(a) * r
		var f := GameData.fluid_at(x, z)
		if f.is_empty() or f["kind"] != kind:
			continue
		for k in 8:
			var d := Vector2.from_angle(k * TAU / 8.0) * 14.0
			if GameData.fluid_at(x + d.x, z + d.y).is_empty():
				var yaw := atan2(d.x, d.y)   # camera looks down -Z: face back toward the fluid
				return [Vector3(x + d.x, 0, z + d.y), yaw]
	return []


## Nearest point (spiral search, 6 m steps) with no water/lava within 10 m.
func _dry(p: Vector3) -> Vector3:
	for ring in 25:
		for k in maxi(1, ring * 6):
			var a := k * TAU / maxf(1.0, ring * 6.0)
			var q := p + Vector3(cos(a), 0, sin(a)) * ring * 6.0
			var ok := true
			for o: Vector2 in [Vector2.ZERO, Vector2(10, 0), Vector2(-10, 0), Vector2(0, 10), Vector2(0, -10)]:
				if not GameData.fluid_at(q.x + o.x, q.z + o.y).is_empty():
					ok = false
					break
			if ok:
				return q
	return p


## Thornwild's planned town: one view of each plot named, or "village" for a chosen few.
## "room_<guild>-<place>": inside, from the door corner. "sign_<guild>-<place>": the street front.
func _civic_cam(cam: Camera3D, guild: String, view: String) -> void:
	var hour := view.get_slice("@", 1) if view.contains("@") else ""
	view = view.get_slice("@", 0)
	var p: Dictionary = GameData.civic[guild]["temple" if not view in ["hall", "square"] else view]
	var o := Vector3(p["x"], main.Civic.floor_of(p), p["z"])
	var turn := deg_to_rad(float(p["yaw"]))
	main.time_of_day = 0.02 if view == "night" else 0.36
	main.player.global_position = o + Vector3(0, 0.5, 24).rotated(Vector3.UP, turn)
	for x in [-60, 0, 60]:
		for z in [-60, 0, 60]:
			main.streamer.ensure_loaded(o + Vector3(x, 0, z))
	main.player.set_physics_process(false)
	main.player.visible = false
	if hour != "":                           # civic_<guild>-in@18.2: with whoever sits there at that hour
		main.time_of_day = float(hour) / 24.0
		main.player.global_position = Vector3(p["x"], main.Civic.floor_of(p) + 6.0, p["z"])
		for i in 80:
			main.town_life.tick(0.13)
		print("seated: ", main.town_life.people.values().filter(func(c: Node3D) -> bool: return c.sitting).map(func(c: Node3D) -> String: return "%s %s" % [c.name, c.position]))
	main._update_sun()
	var v: Array = {"out": [Vector3(10, 2.5, 25), Vector3(0, 6.0, 0)], "night": [Vector3(-9, 2.5, 25), Vector3(0, 6.0, 0)], "in": [Vector3(0.5, 3.0, 10.2), Vector3(0, 4.6, -12)],
		"altar": [Vector3(3.0, 2.0, 1.5), Vector3(-1.0, 2.8, -14)], "back": [Vector3(-3.0, 2.2, -11.0), Vector3(1.5, 4.2, 9)], "hall": [Vector3(9, 3.0, 19), Vector3(0, 4.4, 0)], "square": [Vector3(6, 5.0, 11), Vector3(0, 0.8, 0)]}[view]
	if view in ["in", "back", "altar"] and main.Civic.TEMPLES.get(guild, {}).get("form", "") == "round":
		v = {"in": [Vector3(1.2, 2.6, 5.0), Vector3(-0.4, 3.6, -7)], "back": [Vector3(-2.6, 2.4, -6.2), Vector3(1.6, 4.0, 5)], "altar": [Vector3(2.8, 2.2, 1.4), Vector3(0, 1.6, -2)]}[view]
	cam.global_position = o + (v[0] as Vector3).rotated(Vector3.UP, turn)
	cam.global_position.y = maxf(cam.global_position.y, GameData.height(cam.global_position.x, cam.global_position.z) + 1.7)
	cam.look_at(o + (v[1] as Vector3).rotated(Vector3.UP, turn))


func _room_shots(out_dir: String, only: String) -> void:
	var cam := Camera3D.new()
	cam.fov = 78.0
	main.add_child(cam)
	main.hud.visible = false
	RenderingServer.render_loop_enabled = false
	if only.contains("room_night"):
		main.time_of_day = 0.02
	for k: String in only.split(","):
		var bits := k.split("_", true, 1)
		if bits.size() < 2 or not bits[0] in ["room", "sign", "close", "civic"] or not bits[1].contains("-"):
			continue
		if bits[0] == "civic":               # civic_<guild>-<out|in|altar|back|night|hall|square>
			_civic_cam(cam, bits[1].split("-")[0], bits[1].split("-")[1])
			cam.current = true
			RenderingServer.render_loop_enabled = true
			for i in 4:
				await RenderingServer.frame_post_draw
			RenderingServer.render_loop_enabled = false
			get_viewport().get_texture().get_image().save_png(out_dir.path_join("village_%s.png" % k))
			print("saved " + k)
			main.player.visible = false
			continue
		var r: Dictionary = main.interiors.towns[bits[1].split("-")[0]][bits[1].split("-")[1]]
		if bits[0] == "sign":
			var f := Vector3(r["front"][0], 0, r["front"][1])
			var at: Vector3 = main.interiors.door_at(r)
			main.streamer.ensure_loaded(at)
			main.player.global_position = at + f * 9.0 + Vector3.UP
			for i in 40:
				main.interiors._t = 0.0
				main.interiors._process(0.0)
			cam.global_position = at + f * 6.5 + f.cross(Vector3.UP) * 2.6 + Vector3.UP * 2.2
			cam.look_at(at + f.cross(Vector3.UP) * 0.7 + Vector3.UP * 2.0)
		else:
			main.interiors._t = 0.0
			main.interiors._go_in(r)
			main.interiors._t = 0.0
			main.interiors._live(0.0)
			main._update_sun()
			var o: Vector3 = main.interiors.room.global_position
			var e: Vector3 = main.interiors._exit.position
			cam.global_position = o + Vector3(minf(2.6, e.z * 0.45), 2.75, e.z - 0.5)
			cam.look_at(o + Vector3(-0.6, 0.7, -e.z * 0.35))
			if bits[0] == "close":            # over the shoulder of whoever sits nearest the door
				cam.global_position = o + Vector3(1.9, 1.75, 2.5)
				cam.look_at(o + Vector3(0.2, 0.75, 0.6))
			main.player.visible = false
			print("in the room: ", main.interiors.people.map(func(c: Node) -> String: return "%s (%s)" % [c.info["name"], c.get_meta("act")]))
		cam.current = true
		RenderingServer.render_loop_enabled = true
		for i in 3:
			await RenderingServer.frame_post_draw
		RenderingServer.render_loop_enabled = false
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("village_%s.png" % k))
		print("saved " + k)
		if bits[0] != "sign":
			main.interiors._go_out()
	RenderingServer.render_loop_enabled = true
	main.player.visible = true
	main.hud.visible = true
	cam.queue_free()
	main.player.camera.current = true


func _village_shots(out_dir: String, only: String) -> void:
	var cam := Camera3D.new()
	cam.fov = 65.0
	cam.far = 4500.0
	main.add_child(cam)
	main.hud.visible = false
	# "village_<guild id>" picks the town; Thornwild if none is named.
	var town := "thornwild_pact"
	for gid: String in GameData.villages:
		if only.contains("village_" + gid):
			town = gid
	var all: Array = main.Village.plots().filter(func(q: Dictionary) -> bool: return q["guild"] == town)
	var mid := Vector3.ZERO
	for p: Dictionary in all:
		mid += Vector3(p["x"], 0, p["z"]) / all.size()
	main.player.global_position = mid + Vector3.UP * (GameData.height(mid.x, mid.z) + 1.0)
	for p: Dictionary in all:
		main.streamer.ensure_loaded(Vector3(p["x"], 0, p["z"]))
	RenderingServer.render_loop_enabled = false
	cam.current = true
	var want: Array = only.split(",")
	if want.has("village_night"):
		main.time_of_day = 0.0
		main._night_t = -10.0
		main._update_sun()
	for p: Dictionary in all:
		var behind: bool = want.has("village_behind") and p["id"] in ["den", "turf"]
		var over: bool = want.has("village_over") and p["type"] == "yard" and p["id"] != "ford"
		if not behind and not over and not want.has("village_" + p["id"]) and not (want.has("village") and p["id"] in ["hall", "den", "anvil", "vat", "stump", "ring", "story", "ford"]):
			continue
		var f: Vector3 = main.Village.facing(p)
		var side := Vector3(f.z, 0, -f.x)
		if behind:
			f = (side - f * 0.7).normalized()
		var c := Vector3(p["x"], 0, p["z"])
		var eye := c + f * 13.5 + side * 6.0
		eye.y = maxf(GameData.height(eye.x, eye.z), GameData.height(c.x, c.z)) + 2.8
		c.y = GameData.height(c.x, c.z) + 2.6
		if over:
			eye = mid * 0.62 + Vector3(0, 34, 0)
			c = mid * 1.15
		if want.has("village_people"):          # its residents too: shops at ten, yards at a quarter to five
			main.time_of_day = (16.75 if p["type"] == "yard" else 10.1) / 24.0
			main.player.visible = false
			main.player.global_position = Vector3(c.x, c.y + 6.0, c.z)
			for i in 70:
				main.town_life.tick(0.13)
			var near: Array = main.town_life.people.values().filter(func(q: Node3D) -> bool: return q.out_now and q.global_position.distance_to(c) < 13.0)
			eye = c.lerp(eye, 0.7)
			c.y -= 1.2
			print("near ", p["id"], ": ", near.map(func(q: Node3D) -> String: return str(q.name)))
		cam.global_position = eye
		cam.look_at(c)
		# Draw only the frames that count: software rendering takes about a second each.
		RenderingServer.render_loop_enabled = true
		for i in 3:
			await RenderingServer.frame_post_draw
		RenderingServer.render_loop_enabled = false
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("village_%s.png" % p["id"]))
		print("saved village_%s" % p["id"])
	RenderingServer.render_loop_enabled = true
	main.hud.visible = true
	cam.queue_free()
	main.player.camera.current = true


func _arch_shots(name: String, district: int, out_dir: String, only: String) -> void:
	var at := GameData.district_center(district, 330.0)
	var ck: Vector2i = main.streamer.chunk_of(at)
	at = Vector3(ck.x * 64.0 + 3.0, 0, ck.y * 64.0 + 32.0)
	at.y = GameData.height(at.x, at.z)
	main.player.global_position = at + Vector3.UP * 2.0
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			main.streamer.ensure_loaded(at + Vector3(dx, 0, dz) * 64.0)
	var cam := Camera3D.new()
	cam.fov = 65.0
	cam.far = 4500.0
	main.add_child(cam)
	cam.current = true
	main.hud.visible = false
	for i in 2:
		await get_tree().physics_frame
	var views := {}
	var space: PhysicsDirectSpaceState3D = main.player.get_world_3d().direct_space_state
	for b: Node in get_tree().get_nodes_in_group("nav_obstacle"):
		var kind := str(b.get_meta("arch", ""))
		if kind == "" or views.has(kind):
			continue
		var sz: Vector3 = b.get_meta("nav_size")
		var f: Transform3D = b.global_transform
		var eye := f * Vector3(sz.x * 0.2, 0, sz.z * 0.5 + (22.0 if sz.y > 20.0 else 8.5))
		if kind == "crane":          # three-quarter view: beam, load and weight all show
			eye = f * Vector3(sz.x * 0.5 + 15.0, 0, sz.z * 0.5 + 17.0)
		eye.y = GameData.height(eye.x, eye.z) + 3.0
		var look := f * Vector3(0, 0, sz.z * 0.5)
		look.y = GameData.height(look.x, look.z) + (14.0 if sz.y > 20.0 else 3.4)
		# Only from open ground with a clear view (nothing overhead, nothing between).
		var up := PhysicsRayQueryParameters3D.create(eye + Vector3.UP * 80.0, eye)
		var ahead := PhysicsRayQueryParameters3D.create(eye, look.lerp(eye, 0.1))
		var level := absf(GameData.height(eye.x, eye.z) - GameData.height(look.x, look.z)) < 1.5
		if level and space.intersect_ray(up).is_empty() and space.intersect_ray(ahead).is_empty():
			views[kind] = [eye, look]
	views["street"] = [at + Vector3(0, 3.0, 24), at + Vector3(0, 11.0, -40)]
	views["over"] = [at + Vector3(-60, 70, 100), at + Vector3(30, 10, -30)]
	views["night"] = views["street"]
	for v: String in views:
		if not only.split(",").has(name) and not only.split(",").has("%s_%s" % [name, v]):
			continue
		if v == "night":
			main.time_of_day = 0.0
		cam.global_position = views[v][0]
		cam.look_at(views[v][1])
		for i in 10:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("%s_%s.png" % [name, v]))
		print("saved %s_%s" % [name, v])
	main.time_of_day = 0.36
	main.hud.visible = true
	cam.queue_free()
	main.player.camera.current = true


func _snap(out_dir: String, name_: String) -> void:
	for i in 3:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(out_dir.path_join(name_ + ".png"))
	print("saved ", name_)


## The full-screen menu, with somebody well equipped in it.
func _menus(p: Player, only: PackedStringArray, out_dir: String) -> void:
	if not (only.has("menus") or only.has("craft")):
		return
	GameState.level = 24
	GameState.xp = 900
	GameState.engram_points = 31
	for it: String in ["wood", "stone", "fiber", "thatch", "hide", "flint", "metal_ore", "metal_ingot", "berries", "cooked_meat", "mushroom", "aether_shard", "mana_draught", "feather", "saddle_quill_lion", "skyforge_sigil"]:
		GameState.add_item(it, 14 if not it.contains("saddle") and not it.contains("sigil") else 1, true)
	for g: Array in [["plate_head", 1], ["plate_chest", 3], ["plate_legs", 0], ["hide_hands", 2], ["plate_feet", 1], ["iron_sword", 4], ["iron_shield", 2], ["shard_pendant", 1], ["fiber_chest", 0], ["war_hammer", 1], ["hide_chest", 1], ["spellweave_chest", 2], ["storm_staff", 0], ["stone_pick", 0], ["cinderhorde_weapon", 3], ["azure_concord_offhand", 2], ["iron_dagger", 2], ["iron_dagger", 1]]:
		GameState.gain_gear(g[0], g[1], 45.0)
	for r: Dictionary in GameData.recipes:
		if int(r.get("level", 1)) < 17:
			GameState.known[r["out"]] = true
	for g: String in ["plate_head", "plate_chest", "plate_legs", "hide_hands", "plate_feet", "iron_sword", "iron_shield", "shard_pendant"]:
		if GameState.worn(GameState.slot_of(g)) != g:
			GameState.equip(g)
	GameState.made["plate_chest"]["dur"] = 0.62
	for s: String in ["bolt", "fireball", "ice_lance", "fly", "rime", "scorch_ray", "featherfall", "gust", "mend", "drowse", "sip", "gather", "rootcage", "stone_wall"]:
		GameState.known[s] = true
	GameState.belt = ["bolt", "fireball", "ice_lance", "mend", "fly", "stone_wall", "kindle", "conjure_water"]
	GameState.mastery = {"bolt": 57, "fireball": 14}
	GameState.set_quick(0, "cooked_meat")
	GameState.set_quick(1, "mana_draught")
	GameState.health = GameState.max_health * 0.8
	GameState.mana = GameState.max_mana()
	GameState.craft_xp = {"smith": 2100.0, "armor": 900.0, "tool": 300.0, "arcane": 90.0}
	GameState.coins = 1240
	GameState.add_item("iron_arrows", 40, true)
	var menu: Control = main.hud.menu
	menu.open_shop({"id": "ivo_hale", "name": "Ivo Hale", "job": "Weaponsmith"})
	for i in 6:
		await get_tree().process_frame
	await _snap(out_dir, "menu_trade")
	menu.open("inventory")
	for i in 20:
		await get_tree().process_frame
	menu.show_tip(menu.cells["iron_dagger"], "iron_dagger")
	await _snap(out_dir, "menu_inventory")
	menu.picked["craft"] = "iron_sword"
	menu.open("craft")
	await _snap(out_dir, "menu_craft")
	menu.picked["engrams"] = "storm_staff"
	menu.open("engrams")
	await _snap(out_dir, "menu_engrams")
	menu.picked["spells"] = "falling_star"
	menu.open("spells")
	await _snap(out_dir, "menu_spells")
	menu.open("quests")
	await _snap(out_dir, "menu_quests")
	menu.open("map")
	await _snap(out_dir, "menu_map")
	menu.close()
	Input.action_press("spell_wheel")
	for i in 2:
		await get_tree().process_frame
	main.hud.spells._aim = Vector2(0, -60)
	await _snap(out_dir, "hud_wheel")
	Input.action_release("spell_wheel")


## Spells in the open, on something that can take it.
func _spells(p: Player, only: PackedStringArray, out_dir: String) -> void:
	if not ",".join(only).contains("cast_"):
		return
	GameState.level = 36
	GameState.gain_gear("spellweave_chest", 2)
	for g: String in ["spellweave_chest", "spellweave_legs", "spellweave_head", "spellweave_hands", "spellweave_feet", "storm_staff"]:
		GameState.gain_gear(g, 2)
		if GameState.worn(GameState.slot_of(g)) != g:
			GameState.equip(g)
	var spot := Vector3(70, 0, -40)
	spot.y = GameData.height(spot.x, spot.z) + 1.0
	main.streamer.ensure_loaded(spot)
	p.global_position = spot
	p._pitch = -0.2
	p.spring.spring_length = 6.5
	for i in 25:
		await get_tree().physics_frame
	var herd: Array = []
	for i in 4:
		var c := Creature.new()
		c.setup("sporeback", 20)
		main.add_child(c)
		c.max_hp = 90000.0
		c.hp = 90000.0
		c.calm_t = 999.0
		herd.append(c)
	var m: Node = p.magic
	# render_loop_enabled is off while waiting: without a GPU, frames nobody saves cost most of the run.
	# Needs --fixed-fps 60 (waits are counted in frames); effects need the drawn ones before each shot.
	var all_: Array = [["kindle", 25, 0], ["fireball", 24, 4], ["bolt", 1, 4], ["chain_storm", 1, 4], ["ice_lance", 6, 4], ["winters_ring", 16, 4], ["rootcage", 20, 4], ["stone_wall", 34, 0],
		["great_wave", 32, 4], ["tempest", 60, 4], ["falling_star", 80, 4], ["worldshake", 6, 4], ["drain_life", 14, 4], ["slow_time", 30, 4], ["fly", 40, 4]]
	var list: Array = all_.filter(func(x: Array) -> bool: return only.has("cast_" + str(x[0])))      # without a GPU, a few at a time
	for spec: Array in list:
		RenderingServer.render_loop_enabled = false
		var id := str(spec[0])
		var f: Vector3 = p._forward()
		f.y = 0.0
		f = f.normalized()
		for i in 4:
			var at: Vector3 = p.global_position + f * (8.0 + 1.5 * (i % 2) if int(spec[2]) > 0 else 70.0) + f.rotated(Vector3.UP, PI / 2) * (i - 1.5) * 3.2
			herd[i].global_position = Vector3(at.x, GameData.height(at.x, at.z) + 0.1, at.z)
			herd[i].root_t = 99.0
		GameState.known[id] = true
		GameState.mana = 9999.0
		GameState.health = GameState.max_health * 0.5
		for r: String in ["aether_shard", "ember_scale", "storm_crystal", "glowdust"]:
			GameState.inventory[r] = 50
		m.cds.clear()
		m.channel = {}
		for i in 4:
			await get_tree().physics_frame
		m.start(id)
		if id == "falling_star":
			m.casting["t"] = float(m.casting["total"]) * 0.72
			RenderingServer.render_loop_enabled = true
			for i in 4:
				await get_tree().physics_frame
			await _snap(out_dir, "spell_casting")
		m.casting["t"] = m.casting["total"]
		for i in int(spec[1]):
			RenderingServer.render_loop_enabled = i > int(spec[1]) - 6
			await get_tree().physics_frame
		RenderingServer.render_loop_enabled = true
		await _snap(out_dir, "spell_" + id)
		RenderingServer.render_loop_enabled = false
		for i in 90:
			await get_tree().physics_frame
	RenderingServer.render_loop_enabled = true
	m.land()
	for c in herd:
		c.queue_free()


## Thirty residents side by side: builds, haircuts, beards.
func _people(p: Player, only: PackedStringArray, out_dir: String) -> void:
	if not only.has("people"):
		return
	var folk: Array = []
	for f in DirAccess.get_files_at("res://data/towns"):
		if f.ends_with(".json"):
			var l: Array = GameData._load("towns/" + f)["people"]
			for i in 3:
				folk.append(l[3 + i * 7])
	var spot := Vector3(70, 0, -40)
	main.streamer.ensure_loaded(spot)
	p.global_position = Vector3(70, GameData.height(70, 20) + 1.0, 20)
	for i in folk.size():
		var q: Dictionary = folk[i]
		var b: Node3D = preload("res://scripts/player/skinned_body.gd").create((q["look"] as Dictionary).duplicate())
		main.add_child(b)
		b.build(Color.html(str(q["look"]["tunic"])))
		b.scale = Vector3.ONE * float(q["size"])
		var x := spot.x + (i % 10 - 4.5) * 1.15 + 0.3 * (i / 10)
		var z := spot.z - (i / 10) * 1.9
		b.global_position = Vector3(x, GameData.height(x, z) + 0.45 * (i / 10), z)
		b.animate(0.0, 0.0, true)
	var cam := Camera3D.new()
	cam.fov = 42
	main.add_child(cam)
	cam.global_position = Vector3(spot.x, GameData.height(spot.x, spot.z) + 2.6, spot.z + 8.6)
	cam.look_at(Vector3(spot.x, GameData.height(spot.x, spot.z) + 1.35, spot.z))
	cam.make_current()
	main.hud.visible = false
	for i in 10:
		await get_tree().process_frame
	await _snap(out_dir, "people")
	main.hud.visible = true
	p.camera.make_current()


## A walker in guild armor among sworn blades, a co-op partner and the classic model.
func _company(p: Player, only: PackedStringArray, out_dir: String) -> void:
	if not only.has("company"):
		return
	RenderingServer.render_loop_enabled = false        # nothing to see until everybody stands (needs --fixed-fps)
	var at := Vector3(60, 0, 60)
	at.y = GameData.height(at.x, at.z) + 0.5
	main.streamer.ensure_loaded(at)
	p.global_position = at
	GameState.level = 25
	for id: String in ["cinderhorde_helm", "cinderhorde_chest", "cinderhorde_legs", "cinderhorde_gloves", "cinderhorde_boots", "cinderhorde_weapon", "cinderhorde_offhand"]:
		GameState.equip(GameState.gain_gear(id, 2))
	var side := func(x: float, z: float) -> Vector3:
		var q := at + Vector3(x, 0, z)
		q.y = GameData.height(q.x, q.z) + 0.1
		return q
	var band: Array = []
	for i in 3:
		var kind: String = ["bandit_brute", "bandit_archer", "bandit_cutthroat"][i]
		var b := Creature.of(kind)
		b.setup(kind, 18)
		main.spawner.add_child(b)
		b.global_position = side.call(-1.9 - i * 1.3, 0.4 + i * 0.5)
		b.rotation.y = 0.2
		b.recruit()
		b.toggle_follow()
		band.append(b)
	var looks: Array = [{"walker": "thessa", "gear": {"head": "azure_concord_helm", "chest": "azure_concord_chest", "legs": "azure_concord_legs", "hands": "azure_concord_gloves", "feet": "azure_concord_boots", "offhand": "azure_concord_offhand"}, "held": "azure_concord_weapon", "edge": "storm_edge", "outfit": ""}]
	var ally: Node3D = main.coop._make_avatar("Partner")
	main.coop._dress(ally, looks[0])
	ally.global_position = side.call(1.7, 0.4)
	var rig: Node3D = preload("res://scripts/player/riftwalker_body.gd").new()
	main.add_child(rig)
	rig.build(Color(0.4, 0.6, 1.0))
	rig.wear({"head": "elemental_helm", "chest": "elemental_chest", "legs": "elemental_legs", "hands": "elemental_gloves", "feet": "elemental_boots", "offhand": "elemental_shield"})
	rig.set_held("elemental_sword")
	rig.global_position = side.call(3.2, 0.8)
	for i in 60:
		rig.animate(1.0 / 60.0, 0.0, true)
		await get_tree().physics_frame
	p.model.rotation.y = 0.0
	var cam := Camera3D.new()
	cam.fov = 48
	main.add_child(cam)
	cam.global_position = side.call(-0.4, 7.2) + Vector3.UP * 1.7
	cam.look_at(side.call(-0.4, 0.4) + Vector3.UP * 1.05)
	cam.make_current()
	main.hud.visible = false
	RenderingServer.render_loop_enabled = true
	for i in 6:
		await get_tree().process_frame
	await _snap(out_dir, "company")
	cam.queue_free()
	p.camera.make_current()
	main.hud.visible = true
	main.hud.toggle_panel("settings")
	await _snap(out_dir, "settings")
	main.hud.toggle_panel("credits")
	await _snap(out_dir, "credits")
	main.hud.close_panel()
	ally.queue_free()
	rig.queue_free()
	for b: Creature in band:
		GameState.tames.erase(b)
		b.queue_free()


## All the veins in a row, then one where it lies, and a spell that has to be earned.
func _veins(p: Player, only: PackedStringArray, out_dir: String) -> void:
	if not only.has("veins"):
		return
	var S: Node = main.streamer
	RenderingServer.render_loop_enabled = false           # needs --fixed-fps: waits are counted in frames
	main.time_of_day = 10.5
	var at := Vector3(60, 0, 60)
	at.y = GameData.height(at.x, at.z)
	p.global_position = at + Vector3(0, 0.5, 30)
	S.ensure_loaded(at)
	var batch := {}
	var root := Node3D.new()
	main.add_child(root)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var i := 0
	for kind: String in S.Mining.veins():
		var q := at + Vector3((i % 5) * 4.6 - 9.0, 0, float(i / 5) * -5.0)
		q.y = GameData.height(q.x, q.z)
		S._place_resource(root, Vector2i(900, 900), i, kind, q, rng, batch)
		var l := Label3D.new()
		l.text = "%s\n%s" % [S.Mining.title(kind), S.Mining.needs(kind)]
		l.position = q + Vector3.UP * 2.7
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.pixel_size = 0.006
		root.add_child(l)
		i += 1
	S._flush_batch(root, batch)
	main.hud.visible = false
	var cam := Camera3D.new()
	cam.fov = 48.0
	add_child(cam)
	cam.global_position = at + Vector3(0, 6.5, 15.0)
	cam.look_at(at + Vector3(0, 0.8, -1.5))
	cam.make_current()
	for f in 40:
		await get_tree().process_frame
	RenderingServer.render_loop_enabled = true
	await _snap(out_dir, "veins")
	cam.queue_free()
	root.queue_free()
	p.camera.make_current()
	main.hud.visible = true
	RenderingServer.render_loop_enabled = false
	GameState.level = 12
	GameState.equip(GameState.gain_gear("iron_pick", 2))
	for v: Variant in S.veins:
		if is_instance_valid(v) and v.is_inside_tree() and S.Mining.hard(v.kind) >= 1:
			p.global_position = v.global_position + Vector3(1.4, 0.6, 3.4)
			p.global_position.y = GameData.height(p.global_position.x, p.global_position.z) + 0.3
			break
	p._yaw = 0.3
	p._pitch = -0.2
	for f in 60:
		await get_tree().process_frame
	RenderingServer.render_loop_enabled = true
	await _snap(out_dir, "vein_near")
	var menu: Control = main.hud.menu
	menu.picked["spells"] = "fly"
	menu.open("spells")
	await _snap(out_dir, "spell_earned")
	menu.close()


## What quests say: the box beside the map, the log, and a giver's offer.
func _quest_texts(p: Player, only: PackedStringArray, out_dir: String) -> void:
	if not only.has("quests"):
		return
	p.global_position = Vector3(60, GameData.height(60, 60) + 0.6, 60)
	for q: Array in [["skyforge_deep", "skyforge"], ["concord_hunt", "azure_concord"], ["bridge_low_half", "cinderhorde"], ["first_steps", "skyforge"]]:
		GameState.accept_quest(GameState.quest_def(q[0]), q[1])
	GameState.add_item("thatch", 20, true)
	for f in 30:
		await get_tree().process_frame
	await _snap(out_dir, "quest_box")
	main.hud.toggle_panel("quests")
	await _snap(out_dir, "quest_log")
	main.hud.close_panel()
	main.hud.settings_tab = "world"
	Settings.values["rule_tame_time"] = 0.5
	Settings.values["rule_xp"] = 2.0
	main.hud.toggle_panel("settings")
	await _snap(out_dir, "world_rules")
	Settings.reset_rules()
	main.hud.settings_tab = "game"
	main.hud.close_panel()
	main.hud.chart_world()
	main.hud.world_map.wait_built()
	main.hud.menu.open("map")
	await get_tree().process_frame
	await _snap(out_dir, "quest_map")
	main.hud.menu.close()


## Plants where they grow, the cook's page and what you ate.
func _food(p: Player, only: PackedStringArray, out_dir: String) -> void:
	if not only.has("food"):
		return
	GameState.level = 26
	main.time_of_day = 10.5
	var S: Node = main.streamer
	var K: GDScript = GameState.Kitchen
	RenderingServer.render_loop_enabled = false
	var cam := Camera3D.new()
	cam.fov = 50.0
	add_child(cam)
	for stop: Array in [["meadow", "plains", 1], ["lakes", "lakes", 2], ["fen", "fen", 3], ["heights", "", 4], ["edge", "", 5]]:
		var best := Vector3.INF
		var most := -1.0
		var tried := 0
		for n in 700:
			if tried >= 9:
				break
			var c := Vector3.RIGHT.rotated(Vector3.UP, n * 2.399) * (300.0 + n * 7.4)
			var g: Dictionary = GameData.guild_at(c.x, c.z)
			var y := GameData.height(c.x, c.z)
			if not g.get("wild", false) or S.forage.tier_at(c.x, c.z, y) != stop[2] or (stop[1] != "" and S.forage.country(g) != stop[1]) or (stop[0] == "heights" and y < 62.0):
				continue
			tried += 1
			S.ensure_loaded(c)
			for q: RefCounted in S.forage.near(c, 50.0):
				if q.node == null:
					var trees: int = get_tree().get_nodes_in_group("harvestable").filter(func(h: Node3D) -> bool: return h.global_position.distance_to(q.pos) < 7.0).size()
					var v: float = S.forage.near(q.pos, 5.0).size() + int(K.plants()[q.id]["tier"]) * 3.0 - trees * 2.0
					if v > most:
						most = v
						best = q.pos
		if best == Vector3.INF:
			print("no place for ", stop[0])
			continue
		p.global_position = best + Vector3(7, 1.0, 7)
		p.velocity = Vector3.ZERO
		main.hud.visible = false
		var from := best + Vector3(2.6, 0, 2.9)
		from.y = maxf(GameData.height(from.x, from.z), best.y) + 1.5
		cam.global_position = from
		cam.look_at(best + Vector3.UP * 0.25)
		cam.make_current()
		if stop[0] == "meadow":
			var pot: Node3D = preload("res://scripts/player/build_piece.gd").new()
			pot.init("cook_pot", "wood", Vector2i.ZERO, 0, "cook_pot")
			main.add_child(pot)
			pot.global_position = best + Vector3(-1.2, 0, 1.0)
			pot.global_position.y = GameData.height(pot.global_position.x, pot.global_position.z)
		for f in 60:
			await get_tree().process_frame
		var names: Array = S.forage.near(best, 6.0).map(func(x: RefCounted) -> String: return S.forage.name_of(x))
		print("food_", stop[0], " ", names)
		RenderingServer.render_loop_enabled = true
		await _snap(out_dir, "food_" + str(stop[0]))
		RenderingServer.render_loop_enabled = false
	cam.queue_free()
	p.camera.make_current()
	main.hud.visible = true
	for id: String in K.plants():
		if int(K.plants()[id]["tier"]) <= 3 or id in ["saffron", "frostcap"]:
			GameState.add_item(id, 6, true)
	for id: String in ["prime_meat", "raw_meat", "nectar", "mushroom", "berries"]:
		GameState.add_item(id, 6, true)
	for id: String in ["sage_tea", "frostcap_soup", "nut_mix"]:
		GameState.add_item(id, 1, true)
		GameState.eat(id)
	RenderingServer.render_loop_enabled = true
	var menu: Control = main.hud.menu
	menu.branch = "food"
	for id: String in ["saffron_rice", "phoenix_stew"]:
		menu.picked["craft"] = id
		menu.open("craft")
		await _snap(out_dir, "food_page_" + id)
	menu.close()
	menu.branch = "all"


## The walker with weapons in hand, by the game's own controls: standing, running, striking.
func _arms(p: Player, only: PackedStringArray, out_dir: String) -> void:
	if not only.has("arms"):
		return
	GameState.level = 25
	for id: String in ["iron_helm", "iron_chest", "iron_legs", "iron_gloves", "iron_boots"]:
		GameState.equip(GameState.gain_gear(id, 1))
	main.hud.visible = false
	for w: Array in [["iron_sword", "stand"], ["iron_sword", "run"], ["iron_sword", "strike"], ["azure_concord_weapon", "stand"], ["azure_concord_weapon", "run"], ["azure_concord_weapon", "strike"]]:
		RenderingServer.render_loop_enabled = false        # needs --fixed-fps: waits are counted in frames
		if GameState.count(w[0]) == 0:
			GameState.gain_gear(w[0], 1)
		GameState.equipped = w[0]
		var at := Vector3(60, 0, 40)
		at.y = GameData.height(at.x, at.z) + 0.6
		main.streamer.ensure_loaded(at)
		p.global_position = at
		p.velocity = Vector3.ZERO
		p._yaw = 0.0
		p._pitch = -0.12
		if w[1] == "run":
			Input.action_press("move_forward")
			Input.action_press("sprint")
		for i in 70:
			await get_tree().physics_frame
		if w[1] == "strike":
			p._attack_cd = 0.0
			p.attack()
			while p.body.moves.until_hit() > 0.02:
				await get_tree().physics_frame
		var cam := Camera3D.new()
		cam.fov = 40
		main.add_child(cam)
		var mid: Vector3 = p.global_position + Vector3(0, 1.0, -0.4)
		cam.global_position = mid + Vector3(3.6, 0.5, -1.7)
		cam.look_at(mid)
		cam.make_current()
		RenderingServer.render_loop_enabled = true
		await RenderingServer.frame_post_draw
		await _snap(out_dir, "arms_%s_%s" % [w[0], w[1]])
		Input.action_release("move_forward")
		Input.action_release("sprint")
		cam.queue_free()
		p.camera.make_current()
	main.hud.visible = true
