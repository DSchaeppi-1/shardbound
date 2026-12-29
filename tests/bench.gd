extends Node
## CPU frame-cost benchmark:  godot --headless --path . -- --bench [out.json]
## For each spot: teleport, let streaming settle, then sample N frames of
## process + physics time, node / object counts and visible scatter batches.
## Headless uses the dummy renderer, so this measures script + physics +
## streaming cost (the part we control), not GPU time.

const SETTLE := 420
const SAMPLE := 240

var main: Node


func run(m: Node, out_path: String) -> void:
	main = m
	var p: Node3D = main.player
	GameState.max_health = 1e9
	GameState.health = 1e9
	var spots := [["plaza", Vector3(0, 0, 40)], ["city_azure", GameData.district_center(0, 300.0)], ["city_skyforge", GameData.district_center(2, 300.0)],
		["jungle_thornwild", GameData.district_center(1, 420.0)], ["volcanic_cinder", GameData.district_center(5, 300.0)]]
	var results := {}
	for s in spots:
		var pos: Vector3 = s[1]
		pos.y = GameData.height(pos.x, pos.z) + 2.0
		main.streamer.ensure_loaded(pos)
		p.global_position = pos
		# The first spot also absorbs start-up streaming: settle it longer.
		for i in (SETTLE * 4 if s == spots[0] else SETTLE):   # S33: x2 still caught start-up streaming
			await get_tree().process_frame
		var proc := 0.0
		var phys := 0.0
		var worst := 0.0
		var sys := {"streamer": 0.0, "grass": 0.0, "citizens": 0.0, "spawner": 0.0, "nav": 0.0}
		for i in SAMPLE:
			await get_tree().process_frame
			sys["streamer"] += main.streamer.last_usec / 1000.0
			sys["grass"] += main.grass.last_usec / 1000.0
			sys["citizens"] += main.citizens.last_usec / 1000.0
			sys["spawner"] += main.spawner.last_usec / 1000.0
			sys["nav"] += main.nav.last_usec / 1000.0
			var f := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
			proc += f
			phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
			worst = maxf(worst, f)
		var creatures := get_tree().get_nodes_in_group("creature").size()
		results[s[0]] = {
			"process_ms_avg": snappedf(proc / SAMPLE, 0.01), "process_ms_worst": snappedf(worst, 0.01),
			"physics_ms_avg": snappedf(phys / SAMPLE, 0.01),
			"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
			"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
			"chunks": main.streamer.get_child_count(), "creatures": creatures,
			"grass_blades": main.grass.blade_count(),
		}
		for k in sys:
			results[s[0]]["ms_" + k] = snappedf(sys[k] / SAMPLE, 0.01)
		print("BENCH ", s[0], " ", JSON.stringify(results[s[0]]))
	# Walk benchmark: sprint 300 m through a city at 10 m/s of game time (fixed
	# 1/60 steps) and count frames over the 16.7 ms budget.
	var wpos := GameData.district_center(0, 260.0)
	wpos.y = GameData.height(wpos.x, wpos.z) + 2.0
	main.streamer.ensure_loaded(wpos)
	p.global_position = wpos
	for i in SETTLE:
		await get_tree().process_frame
	var over := 0
	var wworst := 0.0
	var wsum := 0.0
	var frames_n := 1800
	var dir := Vector3(1, 0, 0.3).normalized()
	for i in frames_n:
		var np := p.global_position + dir * (10.0 / 60.0)
		np.y = GameData.height(np.x, np.z) + 1.0
		p.global_position = np
		var t0 := Time.get_ticks_usec()
		await get_tree().process_frame
		var ft := (Time.get_ticks_usec() - t0) / 1000.0
		wsum += ft
		wworst = maxf(wworst, ft)
		if ft > 16.7:
			over += 1
			print("BENCH spike %.1f ms: streamer %.1f grass %.1f citizens %.1f spawner %.1f nav %.1f process %.1f physics %.1f creatures %d" % [ft, main.streamer.last_usec / 1000.0,
				main.grass.last_usec / 1000.0, main.citizens.last_usec / 1000.0, main.spawner.last_usec / 1000.0, main.nav.last_usec / 1000.0,
				Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
				get_tree().get_nodes_in_group("creature").size()])
	results["walk_city"] = {"frames": frames_n, "frame_ms_avg": snappedf(wsum / frames_n, 0.01), "frame_ms_worst": snappedf(wworst, 0.01), "frames_over_16ms": over}
	print("BENCH walk_city ", JSON.stringify(results["walk_city"]))
	print("BENCH chunk phases worst ms ", JSON.stringify(main.streamer.phase_worst))
	print("BENCH ground plants worst ms ", float(preload("res://scripts/world/ground_plants.gd").worst_usec) / 1000.0)
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(results, "  "))
		f.close()
	Sound.shutdown()
	await get_tree().create_timer(0.25).timeout
	get_tree().quit(0)

