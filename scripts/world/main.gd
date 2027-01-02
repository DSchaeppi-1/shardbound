extends Node3D
## Root of the game scene. Builds the world: sky + day/night, streamed terrain,
## the central Plaza, one quest giver and one boss altar per guild, creature
## spawner, HUD and player. Handles save / load and autosave.
##
## Run with `-- --smoke` to execute the automated gameplay smoke test headless.

const DAY_LENGTH := 2880.0   # real seconds per full day (48 min: one game hour = 2 min; NPC routines are timed to this)

const Civic := preload("res://scripts/world/civic.gd")
const Village := preload("res://scripts/world/village.gd")
var env: Environment
var sky_mat: ShaderMaterial
var lighting: Dictionary = {}
var sun: DirectionalLight3D
var streamer: Node3D
var spawner: Node3D
var bandit_camps: Node3D = null
var keeper: Node
var weather: Node3D
var ambient: Node3D
var fog_base := 0.0009             # district fog; weather adds weather.fog_extra() on top
var grass: Node3D
var coop: Node
var nav: Node3D
var undercroft: Node3D = null
var hud: CanvasLayer
var photo: CanvasLayer          # photo mode (P)
var intro: Node                 # first-visit district fly-over
var hints: Node                 # first-hour guidance (M20)
var player: Player
var npcs: Array = []
var altars: Array = []
var time_of_day := 0.3        # 0..1, 0.25 = sunrise
var _autosave := 300.0
var smoke := false


func _ready() -> void:
	InputSetup.register()
	smoke = "--smoke" in OS.get_cmdline_user_args() or "--gear" in OS.get_cmdline_user_args() or "--audit" in OS.get_cmdline_user_args()   # --gear: only tests/gear_magic_test.gd
	_build_environment()
	preload("res://scripts/fx/vfx.gd").warm(self)      # compile spell shaders now, not on the first cast
	preload("res://scripts/world/civic.gd").prefetch()   # temple glass + wall textures on loader threads, not mid-walk
	streamer = preload("res://scripts/world/terrain_streamer.gd").new()
	streamer.name = "Terrain"
	add_child(streamer)
	streamer.village().warm()                 # town builder scripts load now, not on the first walk past one
	_setup_terrain_addons()
	far_terrain = preload("res://scripts/world/far_terrain.gd").new()
	add_child(far_terrain)
	far_terrain.start()
	_build_plaza()
	_place_guild_sites()
	nav = preload("res://scripts/world/nav_manager.gd").new()
	nav.name = "Navigation"
	nav.add_to_group("nav_manager")
	add_child(nav)
	spawner = preload("res://scripts/creatures/creature_spawner.gd").new()
	spawner.name = "Creatures"
	spawner.streamer = streamer
	add_child(spawner)
	bandit_camps = preload("res://scripts/world/bandit_camps.gd").new()   # M24
	bandit_camps.main = self
	add_child(bandit_camps)
	keeper = preload("res://scripts/world/base_keeper.gd").new()
	keeper.name = "BaseKeeper"
	keeper.spawner = spawner
	add_child(keeper)
	weather = preload("res://scripts/world/weather.gd").new()
	weather.name = "Weather"
	weather.main = self
	add_child(weather)
	ambient = preload("res://scripts/world/ambient_life.gd").new()
	ambient.name = "AmbientLife"
	ambient.main = self
	add_child(ambient)
	if smoke or "--shots" in OS.get_cmdline_user_args() or "--bench" in OS.get_cmdline_user_args():
		weather.locked = true   # deterministic runs start (and stay) clear
	grass = preload("res://scripts/world/grass_field.gd").new()
	grass.name = "Grass"
	add_child(grass)
	citizens = preload("res://scripts/world/citizens.gd").new()
	add_child(citizens)
	add_child(preload("res://scripts/world/frame_keeper.gd").new())
	side_quests = preload("res://scripts/npc/side_quests.gd").new()
	side_quests.main = self
	add_child(side_quests)
	town_life = preload("res://scripts/world/town_life.gd").new()
	town_life.main = self
	add_child(town_life)
	interiors = preload("res://scripts/world/interiors.gd").new()
	interiors.name = "Interiors"
	interiors.main = self
	add_child(interiors)
	night_hunt = preload("res://scripts/creatures/night_hunt.gd").new()
	night_hunt.name = "NightHunt"
	night_hunt.main = self
	add_child(night_hunt)
	coop = preload("res://scripts/net/coop.gd").new()
	coop.name = "Coop"
	coop.world = self
	add_child(coop)
	hud = preload("res://scripts/ui/hud.gd").new()
	add_child(hud)
	hints = preload("res://scripts/ui/hints.gd").new()
	hints.name = "Hints"
	hints.hud = hud
	add_child(hints)
	intro = preload("res://scripts/world/district_intro.gd").new()
	intro.name = "DistrictIntro"
	intro.main = self
	add_child(intro)
	photo = preload("res://scripts/ui/photo_mode.gd").new()
	photo.name = "PhotoMode"
	add_child(photo)
	hud.start_game.connect(_start)
	Events.district_entered.connect(_on_district)
	var args := OS.get_cmdline_user_args()
	var skin_defs: Dictionary = GameData.species.duplicate()
	skin_defs.merge(GameData.bosses)
	preload("res://scripts/fx/creature_skin.gd").warm_all(skin_defs)   # skins off-thread (species + guardians)
	if "--shots" in args or "--bench" in args or smoke:
		Sound.wait_loops()   # tests check / record the ambience loops straight away
	if "--shots" in args:
		smoke = true
		_start("kaelis", false)
		var shots := preload("res://tests/screenshot_tour.gd").new()
		add_child(shots)
		var out: String = args[args.find("--shots") + 1] if args.size() > args.find("--shots") + 1 else "user://shots"
		var only: String = args[args.find("--shots") + 2] if args.size() > args.find("--shots") + 2 else ""
		shots.run(self, out, only)
	elif "--bench" in args:
		smoke = true
		_start("kaelis", false)
		var bench := preload("res://tests/bench.gd").new()
		add_child(bench)
		var bout: String = args[args.find("--bench") + 1] if args.size() > args.find("--bench") + 1 else "user://bench.json"
		bench.run(self, bout)
	elif smoke:
		# Watchdog: a broken test must never hang CI or a scheduled run.
		get_tree().create_timer(240.0).timeout.connect(func(): print("SMOKE TIMEOUT"); get_tree().quit(2))
		_start("thessa", false)
		var t := preload("res://tests/smoke_test.gd").new()
		add_child(t)
		t.run(self)
	else:
		start_title_camera()
		hud.show_title()
		if "--play" in args:       # tests/play_test.gd: plays the first minutes through the real screens
			if not "--slow" in args:
				get_tree().create_timer(240.0).timeout.connect(func(): print("PLAY TIMEOUT"); get_tree().quit(2))
			var pt := preload("res://tests/play_test.gd").new()
			get_tree().root.add_child.call_deferred(pt)
			pt.run.call_deferred(self)


# ------------------------------------------------------------------ music intensity

var _combat_t := 0.0
var _rebind_t := 5.0


## 1 during a guardian fight, 0.6 while a wild creature hunts the player
## nearby, else 0. Drives the music's combat layer.
func combat_intensity() -> float:
	if player == null:
		return 0.0
	if player.boss_cam and player.boss_cam.active():
		return 1.0
	for n in get_tree().get_nodes_in_group("creature"):
		var c := n as Creature
		if c and not c.tamed and c.state == Creature.State.CHASE and c.target == player \
				and c.global_position.distance_to(player.global_position) < 40.0:
			return 0.6
	return 0.0


# ------------------------------------------------------------------ title camera

const TITLE_ORBIT := 95.0      # seconds per lap over the Plaza
var title_cam: Camera3D = null
var _title_t := 0.0


## Slow orbit over the Tenth Plaza behind the title screen.
func start_title_camera() -> void:
	streamer.ensure_loaded(Vector3.ZERO)
	title_cam = Camera3D.new()
	title_cam.name = "TitleCam"
	title_cam.far = 3000.0
	title_cam.fov = 62.0
	add_child(title_cam)
	title_cam.current = true
	Sound.set_music("plaza")
	_title_t = 0.0
	_place_title_cam()
	streamer.target = title_cam     # stream chunks around the orbit until a game starts


func _place_title_cam() -> void:
	var a := _title_t / TITLE_ORBIT * TAU
	var r := 38.0 + sin(a * 2.0) * 6.0
	var pos := Vector3(sin(a) * r, 0, cos(a) * r - 6.0)
	pos.y = maxf(GameData.height(pos.x, pos.z), GameData.height(0, 0)) + 9.0 + sin(a * 3.0) * 2.0
	title_cam.global_position = pos
	title_cam.look_at(Vector3(0, GameData.height(0, 0) + 4.5, -6.0), Vector3.UP)


func stop_title_camera() -> void:
	if title_cam:
		title_cam.queue_free()
		title_cam = null


## Pause menu "Quit to title": save, wipe the run state and rebuild the world.
func quit_to_title(save_first: bool = true) -> void:
	if save_first and player:
		GameState.save_game()
	get_tree().paused = false
	if coop and coop.online():
		coop.leave()
	preload("res://scripts/player/building_system.gd").clear_all()
	GameState.reset_state()
	Sound.reclaim_pool()
	get_tree().reload_current_scene()


func _start(walker_id: String, cont: bool, slot: String = "slot1") -> void:
	stop_title_camera()
	GameState.current_slot = slot
	GameState.riftwalker_id = walker_id
	var save := {}
	if cont:
		save = GameState.load_game(slot)
	elif smoke:
		GameState.home_guild = ""      # tests begin in the Plaza
	elif GameState.home_guild == "":
		GameState.home_guild = str(GameState.walker().get("home", ""))
	player = Player.new()
	player.name = "Player"
	add_child(player)
	var start := Vector3(0, GameData.height(0, 8) + 2.0, 8)
	if GameState.home_guild != "" and not cont:
		start = GameData.home_spot(GameState.home_guild)
	if save.has("player_pos"):
		var pp: Array = save["player_pos"]
		start = Vector3(pp[0], pp[1] + 1.0, pp[2])
	streamer.ensure_loaded(start)
	player.global_position = start
	if not smoke:
		hud.show_loading(start)
		get_tree().create_timer(15.0).timeout.connect(hud.chart_world)      # when the first chunks stand
	streamer.target = player
	spawner.target = player
	keeper.player = player
	citizens.player = player
	town_life.player = player
	side_quests.player = player
	interiors.player = player
	citizens.spawner = spawner
	grass.player = player
	grass.streamer = streamer
	hud.compass.player = player
	hud.minimap.player = player
	Settings.apply()
	Sound.set_ambience("plaza")
	Sound.set_music("plaza")
	coop.local_player = player
	coop.display_name = GameState.display_name()
	if hud.layout:
		hud.layout.refresh_portrait()
	var args := OS.get_cmdline_user_args()
	if "--host" in args:
		var i := args.find("--host")
		coop.host(int(args[i + 1]) if args.size() > i + 1 and args[i + 1].is_valid_int() else coop.PORT)
	elif "--join" in args and args.size() > args.find("--join") + 1:
		var j := args.find("--join")
		coop.join(args[j + 1], int(args[j + 2]) if args.size() > j + 2 and args[j + 2].is_valid_int() else coop.PORT)
	nav.target = player
	if cont:
		_restore_world(save)
	else:
		GameState.max_health = (100.0 + GameState.level * 10.0) * GameState.walker_bonus("health")
		GameState.health = GameState.max_health
		GameState.add_item("berries", 10, true)
		for book: String in ["walker_handbook", "guild_handbook"]:
			GameState.add_item(book, 1, true)
		Events.say("Welcome, %s. Speak to a guild quest giver (yellow !) to begin." % GameState.display_name())
		if GameState.home_guild != "":
			Events.say("Two handbooks are in your pack: click one to read it (%s), or find them in your journal (%s)." % [Settings.key_name("inventory"), Settings.key_name("quest_log")])


func _restore_world(save: Dictionary) -> void:
	if save.has("time_of_day"):
		time_of_day = float(save["time_of_day"])   # S33: the clock and the moon phase survive a save
		day_count = int(save.get("day_count", 0))
	var BS := preload("res://scripts/player/building_system.gd")
	BS.clear_all()
	for s in save.get("structures", []):
		spawn_saved_piece(s)
	streamer.clear_claimed_plots()
	for t in GameState.tames:
		if is_instance_valid(t):
			t.queue_free()
	GameState.tames.clear()
	for d in save.get("tames", []):
		var cr := Creature.of(str(d["species"]))
		cr.setup(d["species"], int(d["level"]), d)
		spawner.add_child(cr)
		var p: Array = d["pos"]
		streamer.ensure_loaded(Vector3(p[0], p[1], p[2]))
		cr.global_position = Village.step_out(Vector3(p[0], p[1] + 0.5, p[2]))
		if cr.owner_name != "":
			cr.state = Creature.State.STAY   # an ally's tame: waits for its owner to rejoin
			cr._update_label()
			continue
		GameState.tames.append(cr)


var day_count := 0                 # whole days passed (moon phase)


## How fast the clock runs now against the usual 48 minutes a day: day and
## night have a slider each (settings, world rules). Night as creatures know it.
func clock_rate() -> float:
	return 1.0 / maxf(Settings.rule("night_length" if time_of_day < 0.2 or time_of_day > 0.8 else "day_length"), 0.05)


## 0 new .. 0.5 full .. 1, an 8-day cycle that starts at full moon.
func moon_phase() -> float:
	return fposmod(0.5 + (float(day_count) + time_of_day) / 8.0, 1.0)


func _process(dt: float) -> void:
	var tod_prev := time_of_day
	time_of_day = fposmod(time_of_day + dt * Creature.time_rate * clock_rate() / DAY_LENGTH, 1.0)
	if time_of_day < tod_prev:
		day_count += 1
	if title_cam:
		_title_t += dt
		_place_title_cam()
	_combat_t -= dt
	if player and _combat_t <= 0.0:
		_combat_t = 0.5
		Sound.set_combat(combat_intensity())
		_rebind_t -= 0.5
		if _rebind_t <= 0.0:
			_rebind_t = 5.0
			preload("res://scripts/magic/rebinding.gd").announce(get_tree())
	_update_sun()
	if player and not player.in_undercroft:
		env.fog_density = fog_base + (weather.fog_extra() if weather else 0.0)
	if player and Input.is_action_just_pressed("save"):
		GameState.save_game()
	if player and Input.is_action_just_pressed("load") and GameState.has_save():
		var save := GameState.load_game()
		var pp: Array = save.get("player_pos", [0, 5, 0])
		player.global_position = Village.step_out(Vector3(pp[0], pp[1] + 1.0, pp[2]))
		_restore_world(save)
		Events.say("Game loaded")
	if player and not smoke:
		_autosave -= dt
		if _autosave <= 0.0:
			_autosave = 300.0
			GameState.save_game("autosave")


# ------------------------------------------------------------------ environment

func _build_environment() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	var sky := Sky.new()
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://assets/shaders/sky.gdshader")
	sky_mat.set_shader_parameter("cloud_cover", 0.4)
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.85
	env.ambient_light_energy = 0.8
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.15
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_density = 0.0009
	env.fog_light_color = Color(0.68, 0.76, 0.9)
	env.fog_sun_scatter = 0.25                 # warm glow in the haze toward the sun
	env.fog_aerial_perspective = 0.55          # distant terrain takes the sky's colour
	env.fog_sky_affect = 0.2                   # keep the sky gradient + clouds readable through fog
	env.ssao_enabled = true
	env.ssao_radius = 1.6
	env.ssao_intensity = 2.2
	env.ssao_power = 1.6
	env.ssao_detail = 0.6
	env.ssao_light_affect = 0.15
	env.ssil_enabled = true            # Forward+ only; ignored by Compatibility
	env.ssil_radius = 6.0
	env.ssil_intensity = 0.9
	env.ssr_enabled = true             # water and wet stone
	env.ssr_max_steps = 48
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.0
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_strength = 0.9
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.05
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.set_glow_level(1, 0.6)
	env.set_glow_level(3, 1.0)
	env.set_glow_level(5, 0.8)
	env.volumetric_fog_enabled = true  # Forward+ only
	env.volumetric_fog_density = 0.0025
	env.volumetric_fog_albedo = Color(0.85, 0.88, 0.95)
	env.volumetric_fog_anisotropy = 0.7
	env.volumetric_fog_length = 160.0
	env.volumetric_fog_sky_affect = 0.0
	env.volumetric_fog_ambient_inject = 0.3
	env.sdfgi_use_occlusion = true
	env.sdfgi_cascades = 4
	env.sdfgi_min_cell_size = 0.4
	env.sdfgi_energy = 1.0
	env.sdfgi_bounce_feedback = 0.4
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.16
	env.adjustment_contrast = 1.1
	env.adjustment_brightness = 1.0
	we.environment = env
	# Gameplay depth of field: a soft far blur (the reference's painterly
	# background); photo mode uses its own camera attributes.
	var ca := CameraAttributesPractical.new()
	ca.dof_blur_far_enabled = true
	ca.dof_blur_far_distance = 85.0
	ca.dof_blur_far_transition = 70.0
	ca.dof_blur_amount = 0.045
	we.camera_attributes = ca
	world_env = we
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.add_to_group("sun")
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_max_distance = 220.0
	sun.directional_shadow_split_1 = 0.06
	sun.directional_shadow_split_2 = 0.18
	sun.directional_shadow_split_3 = 0.45
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.light_angular_distance = 0.7          # soft PCSS penumbrae
	sun.shadow_blur = 1.2
	add_child(sun)
	_update_sun()
	_build_post()
	apply_quality(int(Settings.get_value("quality")))


## Graphics preset: 0 low, 1 medium, 2 high, 3 ultra (SDFGI global illumination).
var quality := 3
var post_rect: ColorRect = null


## Lens post-process on its own canvas layer under the HUD (layer 10).
func _build_post() -> void:
	var layer := CanvasLayer.new()
	layer.name = "PostFX"
	layer.layer = 1
	add_child(layer)
	post_rect = ColorRect.new()
	post_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	post_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/post_lens.gdshader")
	post_rect.material = m
	layer.add_child(post_rect)


func apply_quality(q: int) -> void:
	quality = clampi(q, 0, 3)
	if env == null:
		return
	env.ssao_enabled = quality >= 1
	env.volumetric_fog_enabled = quality >= 1
	env.ssil_enabled = quality >= 2
	if world_env and world_env.camera_attributes is CameraAttributesPractical:
		(world_env.camera_attributes as CameraAttributesPractical).dof_blur_far_enabled = quality >= 2
	env.ssr_enabled = quality >= 2
	env.sdfgi_enabled = quality >= 3
	env.glow_enabled = true
	if sun:
		sun.light_angular_distance = 0.7 if quality >= 2 else 0.0
		sun.directional_shadow_max_distance = [90.0, 140.0, 220.0, 260.0][quality]
	if post_rect:
		post_rect.visible = quality >= 1
	var vp := get_viewport()
	vp.use_taa = quality >= 2
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if quality == 1 else Viewport.SCREEN_SPACE_AA_DISABLED
	# No 3D MSAA: with it the depth texture the water reads (shore foam,
	# depth colour, caustics) comes back empty. TAA covers anti-aliasing.
	vp.msaa_3d = Viewport.MSAA_DISABLED
	RenderingServer.directional_soft_shadow_filter_set_quality(
		[RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_HIGH][quality])


var _night_t := 0.0
var night_level := 0.0


## Windows, street lamps and station fires follow the night (0 day .. 1 night).
## Group updates run at most twice a second.
func _night_lights(night: float) -> void:
	night_level = night
	if streamer:
		streamer.window_material().emission_energy_multiplier = lerpf(0.12, 2.4, night)
		streamer.facade_material().set_shader_parameter("night", smoothstep(0.35, 0.85, night))
	if far_terrain and far_terrain.city_mat:
		far_terrain.city_mat.set_shader_parameter("night", smoothstep(0.35, 0.85, night))
		streamer.lamp_material().emission_energy_multiplier = lerpf(0.0, 3.2, night)
	var now := Time.get_ticks_msec() / 1000.0
	if now - _night_t < 0.5:
		return
	_night_t = now
	for l in get_tree().get_nodes_in_group("street_lamp_light"):
		(l as Light3D).light_energy = night * 1.8
		(l as Light3D).visible = night > 0.05
	for l in get_tree().get_nodes_in_group("station_light"):
		(l as Light3D).light_energy = lerpf(1.2, 3.2, night)


## 0 at night .. 1 at noon (same curve as the sun energy).
func daylight() -> float:
	var angle := (time_of_day - 0.25) * TAU
	return clampf(sin(angle) * 1.5 + 0.2, 0.0, 1.0)


func _update_sun() -> void:
	var angle := (time_of_day - 0.25) * TAU          # 0 at sunrise
	# By night the same light is the moon: mirrored above the horizon (abs) so it
	# lights the ground from the sky instead of from below it.
	sun.rotation = Vector3(-absf(sin(angle)) * PI * 0.5 * 0.9 - 0.06, 0.6, 0)
	var day := clampf(sin(angle) * 1.5 + 0.2, 0.0, 1.0)
	sun.light_energy = lerpf(0.05, 2.1, day)
	sun.light_color = Color(1.0, 0.62, 0.38).lerp(Color(1.0, 0.94, 0.84), day) * sun_tint
	# Golden hour: lift the fill so the shadow side stays warm and readable
	# instead of crushing to black (the low sun is mostly behind the camera's subject).
	var golden := clampf(1.0 - absf(sin(angle)) * 2.5, 0.0, 1.0) * float(sin(angle) > -0.05)
	env.ambient_light_energy = lerpf(0.3, 0.55, day) + 0.35 * golden
	env.background_energy_multiplier = lerpf(0.35, 1.0, day)
	if sky_mat:
		sky_mat.set_shader_parameter("day", day)
		# Sunset peaks while the sun is near the horizon (sin(angle) ~ 0, either side).
		sky_mat.set_shader_parameter("sunset", clampf(1.0 - absf(sin(angle)) * 4.0, 0.0, 1.0))
	env.volumetric_fog_albedo = vol_tint.lerp(Color(0.25, 0.28, 0.4), 1.0 - day)
	# Moonlight: a cool, dim key light at night instead of a near-black sun.
	var moon := clampf(1.0 - day * 4.0, 0.0, 1.0)
	var moon_lum := 0.5 - 0.5 * cos(moon_phase() * TAU)
	sun.light_color = sun.light_color.lerp(Color(0.5, 0.62, 1.0), moon)
	sun.light_energy = maxf(sun.light_energy, 0.32 * moon * (0.45 + 0.55 * moon_lum))   # dark nights at new moon
	if sky_mat:
		sky_mat.set_shader_parameter("moon", moon)
		sky_mat.set_shader_parameter("moon_phase", moon_phase())
	_night_lights(1.0 - day)
	Civic.set_day(day)
	if streamer and streamer.get("_shaft_mat"):
		var sm: ShaderMaterial = streamer._shaft_mat
		sm.set_shader_parameter("sun_dir", -sun.global_transform.basis.z)
		var oc0: float = weather.overcast() if weather else 0.0
		sm.set_shader_parameter("strength", smoothstep(0.1, 0.5, day) * (1.0 - oc0) * (0.0 if player and player.in_undercroft else 1.0))
	Sound.set_night(smoothstep(0.35, 0.0, day) * (1.0 - 0.6 * (weather.overcast() if weather else 0.0)))
	if streamer and streamer.get("_fluid_mats") != null:
		var cl: float = smoothstep(0.08, 0.45, day) * (1.0 - 0.7 * (weather.overcast() if weather else 0.0))
		for fm in streamer._fluid_mats.values():
			(fm as ShaderMaterial).set_shader_parameter("caustic_light", cl)
	var oc: float = weather.overcast() if weather else 0.0
	if sky_mat:
		sky_mat.set_shader_parameter("overcast", oc)
	sun.light_energy *= (1.0 - oc * 0.65) * sun_scale
	env.ambient_light_energy *= 1.0 - oc * 0.3
	if player and player.in_undercroft:
		# Underground: only the glowing fungus lights the Undercroft.
		sun.light_energy = 0.02
		env.ambient_light_energy = 0.14
	var indoors: bool = player != null and player.in_room
	env.ambient_light_sky_contribution = 0.0 if indoors else 0.85
	env.ambient_light_color = Color(0.95, 0.88, 0.8) if indoors else Color.BLACK
	if indoors:
		# Indoors: lamps, the fire and what comes in at the windows.
		sun.light_energy = 0.0
		env.ambient_light_energy = 0.5
		env.background_energy_multiplier = 1.0
		env.fog_density = 0.0
		env.background_energy_multiplier = 0.02


func cloud_cover() -> float:
	var v = sky_mat.get_shader_parameter("cloud_cover") if sky_mat else null
	return float(v) if v != null else 0.4


func lighting_profile(biome: String) -> Dictionary:
	if lighting.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/lighting.json"))
		lighting = d if d is Dictionary else {}
	var base: Dictionary = lighting.get("default", {}).duplicate()
	base.merge(lighting.get(biome, {}), true)
	return base


func _on_district(g: Dictionary) -> void:
	var col := Color(0.7, 0.75, 0.85)
	var prof := lighting_profile("plaza" if g.is_empty() else str(g.get("biome", "default")))
	if not g.is_empty():
		prof.merge(lighting.get("guilds", {}).get(str(g.get("id", "")), {}), true)   # M19 district look
	if not g.is_empty():
		var t: Array = g["tint"]
		col = col.lerp(Color(t[0], t[1], t[2]), 0.5)
	if prof.has("fog_color"):
		var fc: Array = prof["fog_color"]
		col = col.lerp(Color(fc[0], fc[1], fc[2]), 0.6)
	if player and player.in_undercroft:
		return   # the Undercroft sets its own fog
	var tw := create_tween().set_parallel(true)
	tw.tween_property(env, "fog_light_color", col, 3.0)
	tw.tween_property(self, "fog_base", float(prof.get("fog_density", 0.0009)), 3.0)
	tw.tween_property(env, "volumetric_fog_density", float(prof.get("volumetric", 0.004)), 3.0)
	tw.tween_property(self, "sun_scale", float(prof.get("sun", 1.0)), 3.0)
	tw.tween_property(env, "volumetric_fog_anisotropy", float(prof.get("anisotropy", 0.7)), 3.0)
	tw.tween_property(env, "fog_sun_scatter", float(prof.get("sun_scatter", 0.25)), 3.0)
	var st: Array = prof.get("sun_tint", [1.0, 1.0, 1.0])
	tw.tween_property(self, "sun_tint", Color(st[0], st[1], st[2]), 3.0)
	# Colour grade per district (art pass): saturation / contrast / glow / bloom.
	tw.tween_property(env, "adjustment_saturation", float(prof.get("saturation", 1.16)), 3.0)
	tw.tween_property(env, "adjustment_contrast", float(prof.get("contrast", 1.1)), 3.0)
	tw.tween_property(env, "glow_intensity", float(prof.get("glow", 0.55)), 3.0)
	tw.tween_property(env, "glow_bloom", float(prof.get("bloom", 0.06)), 3.0)
	var vc: Array = prof.get("volumetric_color", [0.85, 0.88, 0.95])
	tw.tween_property(self, "vol_tint", Color(vc[0], vc[1], vc[2]), 3.0)
	if sky_mat:
		tw.tween_method(func(v: float): sky_mat.set_shader_parameter("cloud_cover", v),
			cloud_cover(), float(prof.get("clouds", 0.4)), 3.0)


# ------------------------------------------------------------------ terrain addons

## Terrain3D / Voxel Tools hooks. Both are optional: without them the built-in
## streamed heightmap is used. See docs/TECH_STACK.md for installation.
func _setup_terrain_addons() -> void:
	preload("res://scripts/world/terrain3d_bridge.gd").try_attach(self, streamer)
	var UC := preload("res://scripts/world/undercroft.gd")
	if UC.available():
		undercroft = UC.new()
		undercroft.name = "Undercroft"
		add_child(undercroft)
		var idx := 0
		for i in GameData.guilds.size():
			if GameData.guilds[i]["id"] == "rotbloom_circle":
				idx = i
		undercroft.setup(self, idx)


# ------------------------------------------------------------------ plaza + guild sites

var plaza: Node3D = null
var sun_scale := 1.0                 # per-biome sun strength (lighting.json "sun"; the swamp is gloomy)
var vol_tint := Color(0.85, 0.88, 0.95)
var sun_tint := Color.WHITE           # per-district sun colour (lighting.json guilds.*.sun_tint)
var world_env: WorldEnvironment = null
var citizens: Node3D = null
var interiors: Node3D = null        # the rooms behind town doors, and the signs outside
var side_quests: Node = null          # what the residents ask of you
var town_life: Node3D = null        # named residents and their daily routines
var night_hunt: Node = null
var far_terrain: MeshInstance3D = null


func _build_plaza() -> void:
	plaza = preload("res://scripts/world/plaza_dressing.gd").new()
	add_child(plaza)
	plaza.build(streamer)


var ley_springs: Array = []


## Three ley springs per district (inner / middle / outer), on dry ground.
func _place_ley_springs() -> void:
	var LS := preload("res://scripts/magic/ley_spring.gd")
	for i in GameData.DISTRICT_COUNT:
		for k in 3:
			var pos := GameData.site_slot(i, "spring", k)    # M24: slots round the moved town
			var side := GameData.slot(i, 300.0, 90.0) - GameData.slot(i, 300.0, 0.0)
			side.y = 0.0
			side = side.normalized()
			for tries in 12:
				if GameData.fluid_at(pos.x, pos.z).is_empty() and GameData.arena_at(pos.x, pos.z, 12.0) < 0:
					break
				pos += side * 14.0
			pos.y = GameData.height(pos.x, pos.z)
			var s: Node3D = LS.new()
			add_child(s)
			s.setup(GameData.element_at(pos.x, pos.z))
			s.global_position = pos
			ley_springs.append(s)


var ruins: Array = []


## Two ancient ruins per district (one memory shard each), between the springs.
func _place_ruins() -> void:
	var RS := preload("res://scripts/world/ruin_site.gd")
	var idx := 0
	for i in GameData.DISTRICT_COUNT:
		for k in 2:
			var pos := GameData.site_slot(i, "ruin", k)
			var ang: float = atan2(pos.x, pos.z)
			var side := GameData.slot(i, 300.0, -90.0) - GameData.slot(i, 300.0, 0.0)
			side.y = 0.0
			side = side.normalized()
			for tries in 12:
				if GameData.fluid_at(pos.x, pos.z).is_empty() and GameData.arena_at(pos.x, pos.z, 14.0) < 0:
					break
				pos += side * 16.0
			pos.y = minf(GameData.height(pos.x - 4, pos.z), GameData.height(pos.x + 4, pos.z)) - 0.1
			var site: Node3D = RS.new()
			add_child(site)
			site.global_position = pos
			site.rotation.y = ang
			site.setup(idx, streamer)
			ruins.append(site)
			idx += 1


var notes: Array = []


## Explorer notes: three camps per district, each with one page to read.
func _place_notes() -> void:
	var EN := preload("res://scripts/world/explorer_note.gd")
	var at: Array = EN.sites()
	for i in at.size():
		var n: Node3D = EN.new()
		add_child(n)
		n.global_position = at[i]
		# The open book faces travelers coming out from the Plaza.
		n.rotation.y = atan2(-at[i].x, -at[i].z)
		n.setup(GameData.notes_cfg["notes"][i], streamer)
		notes.append(n)


var waystones: Array = []


## M24: the waystones of the wide world (GameData.waystone_sites).
func _place_waystones() -> void:
	for w: Dictionary in GameData.waystone_sites():
		var n: StaticBody3D = preload("res://scripts/world/waystone.gd").new()
		add_child(n)
		n.global_position = w["pos"]
		n.setup(w)
		waystones.append(n)


func _place_guild_sites() -> void:
	_place_waystones()
	_place_ley_springs()
	_place_ruins()
	_place_notes()
	for i in GameData.DISTRICT_COUNT:
		var g: Dictionary = GameData.guilds[i]
		# Quest giver close to the plaza edge so new players find them quickly.
		var np := GameData.district_center(i, 150.0)
		var npc := preload("res://scripts/npc/guild_npc.gd").new()
		add_child(npc)
		npc.setup(g)
		npc.global_position = np
		npc.rotation.y = atan2(-np.x, -np.z)       # toward the Plaza
		npcs.append(npc)
		var post := preload("res://scripts/npc/envoy_post.gd").new()
		add_child(post)
		post.setup(g, npc)
		post.global_position = np
		post.rotation.y = npc.rotation.y
		post.settle()
		npc.post = post
		# Boss altar deep in the district.
		var ap := GameData.altar_site(i)
		var altar := preload("res://scripts/boss/altar.gd").new()
		add_child(altar)
		altar.setup(g)
		altar.global_position = ap
		altars.append(altar)


## Rebuild one structure from its to_save() dictionary (save/load and co-op sync).
func spawn_saved_piece(s: Dictionary) -> Node:
	var BS := preload("res://scripts/player/building_system.gd")
	var o: Array = s["origin"]
	var b: Array = s["basis"]
	var xf := Transform3D(Basis(Vector3(b[0], b[1], b[2]), Vector3(b[3], b[4], b[5]), Vector3(b[6], b[7], b[8])), Vector3(o[0], o[1], o[2]))
	var c: Array = s["cell"]
	var bp: Node = BS.spawn_piece(self, s["piece"], s["tier"], xf, Vector2i(int(c[0]), int(c[1])), int(s["level"]), s["slot"])
	bp.hp = float(s.get("hp", bp.max_hp))
	bp.idle = float(s.get("idle", 0.0))
	if s.get("open", false):
		bp.set_open(true, true)
	for k in s.get("stock", {}):
		bp.stock[k] = int(s["stock"][k])
	bp.ward_mana = float(s.get("ward_mana", 0.0))
	if bp.is_ward():
		bp._ward_glow()
	return bp


func _exit_tree() -> void:
	preload("res://scripts/fx/creature_skin.gd").wait_warm()   # never leave the skin worker running
