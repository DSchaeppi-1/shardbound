extends Node
## Boss framing. While a boss fight is on (Events.boss_spawned until
## boss_defeated / the boss is gone or > DISENGAGE m away) the third-person
## camera pulls back to keep player and boss in frame, widens the FOV and,
## when the player isn't steering the mouse, eases the yaw toward the boss.
## With the optional Phantom Camera addon (ramokz/phantom-camera, MIT) the
## same framing is handed to a PhantomCamera3D group-follow camera instead.

const DISENGAGE := 90.0
const FOV_BOSS := 78.0
const ASSIST_RATE := 1.6        # rad/s yaw assist
const ASSIST_DEADZONE := 0.6    # rad: only assist when the boss is this far off-centre
const MOUSE_GRACE := 0.8        # s after the last mouse look before assist resumes
const PCAM_SCRIPT := "res://addons/phantom_camera/scripts/phantom_camera/phantom_camera_3d.gd"
const PCAM_HOST := "res://addons/phantom_camera/scripts/phantom_camera_host/phantom_camera_host.gd"
const PCAM_MANAGER := "res://addons/phantom_camera/scripts/managers/phantom_camera_manager.gd"

var player: Node3D
var boss: Node3D = null
var framing := 0.0               # 0 = normal, 1 = full boss framing (eased)
var _saved_length := 6.0
var _saved_fov := 70.0
var _pcam: Node3D = null


func _ready() -> void:
	Events.boss_spawned.connect(engage)
	Events.boss_defeated.connect(func(_id): disengage())


static func phantom_available() -> bool:
	return ResourceLoader.exists(PCAM_SCRIPT) and ResourceLoader.exists(PCAM_HOST) and ResourceLoader.exists(PCAM_MANAGER)


func engage(b: Node3D) -> void:
	if boss == null:
		_saved_length = player.spring.spring_length
		_saved_fov = player.camera.fov
	boss = b
	if phantom_available() and _pcam == null:
		_setup_phantom()
	var scene := get_tree().current_scene
	if scene == null or not bool(scene.get("smoke")):
		play_intro(b)


func disengage() -> void:
	end_intro()
	boss = null
	_teardown_phantom()


## Remove the Phantom Camera pieces so the SpringArm3D owns the camera again.
func _teardown_phantom() -> void:
	if _pcam and is_instance_valid(_pcam):
		_pcam.queue_free()
	_pcam = null
	if player and player.camera.has_node("PhantomCameraHost"):
		player.camera.get_node("PhantomCameraHost").queue_free()


func active() -> bool:
	return boss != null and is_instance_valid(boss) and boss.get("state") != Creature.State.DEAD \
		and boss.global_position.distance_to(player.global_position) < DISENGAGE


## Spring length that keeps both in view: grows with distance and boss size.
func target_length() -> float:
	var d := boss.global_position.distance_to(player.global_position)
	var size := float(boss.get("def").get("size", 4.0)) if boss.get("def") is Dictionary else 4.0
	return clampf(6.0 + d * 0.45 + size * 1.2, 9.0, 28.0)


func _physics_process(dt: float) -> void:
	if player == null:
		return
	var on := active()
	if boss != null and not on and (not is_instance_valid(boss) or boss.get("state") == Creature.State.DEAD):
		disengage()
	var was := framing
	framing = move_toward(framing, 1.0 if on else 0.0, dt * 1.5)
	if was > 0.0 and framing <= 0.0 and not on:
		player.spring.spring_length = _saved_length   # finish the ease-out exactly
		player.camera.fov = _saved_fov
		return
	if _pcam and is_instance_valid(_pcam):
		var want := 20 if on else 0
		if int(_pcam.get("priority")) != want:
			_pcam.set("priority", want)
		if on:
			return   # Phantom Camera drives the view
	if framing <= 0.0:
		return
	var want_len := target_length() if on else _saved_length
	var want_fov := FOV_BOSS if on else _saved_fov
	player.spring.spring_length = lerpf(player.spring.spring_length, want_len, clampf(dt * 2.5, 0.0, 1.0))
	player.camera.fov = lerpf(player.camera.fov, want_fov, clampf(dt * 2.5, 0.0, 1.0))
	if on and player.get("riding") == null and Time.get_ticks_msec() / 1000.0 - float(player.get("last_look_time")) > MOUSE_GRACE:
		var to := boss.global_position - player.global_position
		var bearing := atan2(-to.x, -to.z)   # camera looks down -Z of the pivot
		var diff := wrapf(bearing - float(player.get("_yaw")), -PI, PI)
		if absf(diff) > ASSIST_DEADZONE:
			player.set("_yaw", float(player.get("_yaw")) + clampf(diff, -1.0, 1.0) * ASSIST_RATE * dt * framing)


## Phantom Camera path: a host on the player's camera and a group-follow
## PhantomCamera3D (player + boss) that wins on priority during the fight.
func _setup_phantom() -> void:
	# The plugin normally registers this autoload; add it ourselves when it is not enabled.
	if not get_tree().root.has_node("PhantomCameraManager"):
		var mgr: Node = load(PCAM_MANAGER).new()
		mgr.name = "PhantomCameraManager"
		get_tree().root.add_child(mgr)
	if not player.camera.has_node("PhantomCameraHost"):
		var host: Node = load(PCAM_HOST).new()
		host.name = "PhantomCameraHost"
		player.camera.add_child(host)
	_pcam = load(PCAM_SCRIPT).new()
	_pcam.name = "BossPhantomCamera"
	get_tree().current_scene.add_child(_pcam)
	_pcam.set("follow_mode", 3)          # GROUP
	_pcam.set("follow_targets", [player, boss])
	_pcam.set("auto_follow_distance", true)
	_pcam.set("auto_follow_distance_min", 9.0)
	_pcam.set("auto_follow_distance_max", 28.0)
	_pcam.set("look_at_mode", 3)         # GROUP
	_pcam.set("look_at_targets", [player, boss])
	_pcam.set("priority", 20)


# ------------------------------------------------------------------ intro

const INTRO_TIME := 3.2
var intro_cam: Camera3D = null
var intro_active := false
var _intro_t := 0.0
var _intro_boss: Node3D = null


## Summon cinematic: a fly-in shot circling down onto the guardian, its name
## card on the HUD and a brass sting. The boss holds still; Jump skips.
func play_intro(b: Node3D) -> void:
	if b == null or not is_instance_valid(b):
		return
	_intro_boss = b
	intro_active = true
	_intro_t = 0.0
	b.set_physics_process(false)
	player.set_physics_process(false)
	if intro_cam == null:
		intro_cam = Camera3D.new()
		intro_cam.name = "BossIntroCam"
		intro_cam.fov = 60.0
		intro_cam.far = 3000.0
		get_tree().current_scene.add_child(intro_cam)
	intro_cam.current = true
	_place_intro_cam(0.0)
	var def: Dictionary = b.get("def") if b.get("def") is Dictionary else {}
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("boss_title"):
		hud.boss_title(str(def.get("name", "Guardian")), _guild_title(b))
	Sound.play("sting_boss", null, 1.0, -2.0)


func _guild_title(b: Node3D) -> String:
	var g := GameData.guild_at(b.global_position.x, b.global_position.z)
	return "Guardian of the %s" % g["name"] if not g.is_empty() else "Guardian"


func _place_intro_cam(t: float) -> void:
	var b := _intro_boss
	if b == null or not is_instance_valid(b):
		return
	var size := float(b.get("def").get("size", 4.0)) if b.get("def") is Dictionary else 4.0
	var k := clampf(t / INTRO_TIME, 0.0, 1.0)
	var e := k * k * (3.0 - 2.0 * k)                       # smoothstep
	var ang := lerpf(1.2, -0.35, e) + b.rotation.y
	var dist := lerpf(size * 9.0, size * 3.6, e)
	var height := lerpf(size * 5.0, size * 1.1, e)
	var pos := b.global_position + Vector3(sin(ang) * dist, height, cos(ang) * dist)
	intro_cam.global_position = pos
	intro_cam.look_at(b.global_position + Vector3.UP * size * 1.2, Vector3.UP)


func end_intro() -> void:
	if not intro_active:
		return
	intro_active = false
	if _intro_boss and is_instance_valid(_intro_boss):
		_intro_boss.set_physics_process(true)
	if intro_cam:
		intro_cam.current = false
	player.set_physics_process(true)
	player.camera.current = true
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("boss_title_hide"):
		hud.boss_title_hide()


func _process(dt: float) -> void:
	if not intro_active:
		return
	_intro_t += dt
	_place_intro_cam(_intro_t)
	if _intro_t >= INTRO_TIME or Input.is_action_just_pressed("jump"):
		end_intro()
