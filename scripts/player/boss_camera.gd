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


func disengage() -> void:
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
