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
		["plaza", Vector3(0, 0, 40), -0.25, PI],
		["city_azure", GameData.district_center(0, 300.0), -0.12, PI],
		["jungle_thornwild", GameData.district_center(1, 320.0), -0.25, 0.5],
		["volcanic_cinder", GameData.district_center(5, 300.0), -0.2, 1.0],
		["jungle_stormroot", GameData.district_center(6, 400.0), -0.15, 2.0],
		["city_quickgene", GameData.district_center(9, 280.0), -0.12, 0.0],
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
		pos.y = GameData.height(pos.x, pos.z) + 2.0
		main.streamer.ensure_loaded(pos)
		p.global_position = pos
		p._pitch = s[2]
		p._yaw = s[3]
		p.spring.spring_length = 9.0
		if s[0] == "jungle_thornwild":
			for id in ["ridgeback_saurid", "mosshulk", "thornmaw", "glidewing"]:
				var c := Creature.new()
				c.setup(id, 12)
				main.spawner.add_child(c)
				c.global_position = pos + Vector3(randf_range(-8, 8), 2, randf_range(-14, -6)).rotated(Vector3.UP, s[3])
		for i in 45:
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
	# Boss shot
	if only != "" and not only.split(",").has("boss"):
		get_tree().quit(0)
		return
	var altar: Node = main.altars[5]
	var ap: Vector3 = altar.global_position
	main.streamer.ensure_loaded(ap)
	var boss: Node = altar.summon()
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
