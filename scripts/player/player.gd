class_name Player
extends CharacterBody3D
## Third-person Riftwalker. WASD move, Shift sprint, Space jump, mouse look,
## LMB attack/harvest, E interact (talk / feed / ride), Q spell, F ultimate,
## 1-6 equip tool, X eat, G follow/stay nearest tame, H breeding toggle,
## B build mode, C crafting, J quest log, F5 save, F9 load.

const WALK := 6.0
const OVERLOAD_SPEED := 0.3   # walk-speed fraction when over max carry weight
const SPRINT := 10.5
const MOUNT_SPRINT_COST := 12.0   # mount stamina per second
const MOUNT_FLY_COST := 3.0
const MOUNT_JUMP_COST := 10.0
const JUMP := 8.0
const GRAVITY := 22.0
const RIDE_HIP := 0.5        # hips above the player origin in the riding crouch

var cam_pivot: Node3D
var spring: SpringArm3D
var camera: Camera3D
var model: Node3D
var body: Node3D                    # riftwalker_body.gd rig inside model
const RIFTWALKER_BODY := preload("res://scripts/player/riftwalker_body.gd")
const SKINNED_BODY := preload("res://scripts/player/skinned_body.gd")


## The Riftwalker's body: the skinned CC0 character (art pass) unless Settings
## "character_model" is "classic" or the model files are missing.
func _new_body() -> Node3D:
	if str(Settings.get_value("character_model")) != "classic" and SKINNED_BODY.available():
		var sb = SKINNED_BODY.new()
		sb.walker_id = GameState.riftwalker_id
		if not GameState.walker_look.is_empty():
			sb.look = GameState.walker_look.duplicate()
			sb.scale = Vector3.ONE * preload("res://scripts/player/walker_look.gd").height(sb.look)
		return sb
	return RIFTWALKER_BODY.new()
var builder: Node
var combat_target: Node3D = null:
	get:
		return combat_target if is_instance_valid(combat_target) else null   # it may have been freed
var riding: Creature = null
var in_undercroft := false
var in_room := false              # behind a town door (interiors.gd); also counts as underground
var in_fluid := ""                  # "", "water" or "lava" (data/water.json)
const WADE_SPEED := 0.55
const WEDGED_AFTER := 0.3      # s without falling while airborne
var _wedged_t := 0.0

var _yaw := 0.0
var _pitch := -0.25
var last_look_time := -10.0         # seconds; boss camera pauses its yaw assist after mouse look
var boss_cam: Node
var _attack_cd := 0.0
var _q_cd := 0.0
var _f_cd := 0.0
var _starve_tick := 0.0
const BookReader := preload("res://scripts/ui/book_reader.gd")
var mouse_captured := true
var last_district := -2
var slowed := 0.0              # seconds of boss-hazard slow left
var shove := Vector3.ZERO      # knockback / pull from boss attacks (decays)


func _ready() -> void:
	add_to_group("player")
	collision_layer = 2
	collision_mask = 1 | 4 | 8
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	add_child(cs)
	_build_model()
	cam_pivot = Node3D.new()
	cam_pivot.position.y = 1.6
	add_child(cam_pivot)
	spring = SpringArm3D.new()
	spring.spring_length = 6.0
	spring.collision_mask = 1
	spring.margin = 0.3
	cam_pivot.add_child(spring)
	camera = Camera3D.new()
	camera.far = 4500.0
	camera.fov = float(Settings.get_value("fov"))
	spring.add_child(camera)
	camera.current = true
	boss_cam = preload("res://scripts/player/boss_camera.gd").new()
	boss_cam.name = "BossCamera"
	boss_cam.player = self
	add_child(boss_cam)
	builder = preload("res://scripts/player/building_system.gd").new()
	builder.player = self
	add_child(builder)
	GameState.max_health = (100.0 + GameState.level * 10.0) * GameState.walker_bonus("health")
	GameState.mana = minf(GameState.mana, GameState.max_mana())
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _build_model() -> void:
	model = Node3D.new()
	add_child(model)
	var w := GameState.walker()
	var c: Array = w.get("color", [0.8, 0.8, 0.8])
	body = _new_body()
	body.name = "Body"
	model.add_child(body)
	body.build(Color(c[0], c[1], c[2]))
	if GameState.worn_outfit != "":
		body.dress(GameData._load("outfits.json").get(GameState.worn_outfit, {}))
	_show_gear()
	Events.gear_changed.connect(_show_gear)
	magic = preload("res://scripts/magic/spellcraft.gd").new()
	magic.name = "Magic"
	magic.p = self
	add_child(magic)
	# A glowing spark marks every Riftwalker.
	var spark := OmniLight3D.new()
	spark.light_color = Color(c[0], c[1], c[2])
	spark.light_energy = 0.45 if not body.has_method("play") else 0.2   # the skinned body has its own colours
	spark.omni_range = 3.0
	spark.omni_attenuation = 2.0
	spark.position = Vector3(0, 1.3, 0.7)
	model.add_child(spark)


var magic: Node = null              # scripts/magic/spellcraft.gd


## The body wears what you wear; a guild's outfit goes over all of it.
func _show_gear() -> void:
	if body == null:
		return
	if GameState.worn_outfit == "":
		body.wear(GameState.gear)
	body.set_held(GameState.equipped)
	_edge_glow()


## An enchanted weapon shines in the color of the spell on it.
func _edge_glow() -> void:
	shine(body, str(GameState.enchants.get("weapon", {}).get("id", "")))
	ward_shine(body, str(GameState.enchants.get("armor", {}).get("id", "")))


## The spell's color over whatever a body holds ("" = none); co-op partners too.
static func shine(on: Node3D, id: String) -> void:
	const VFX := preload("res://scripts/fx/vfx.gd")
	var school := str(GameData.spells.get(id, {}).get("school", "")) if id != "" else ""
	var over: Material = VFX.enchant_material(school, 0.012, 5.0, true) if school != "" else null
	if on and on.get("grip"):
		var grip: Node3D = on.grip
		for m in grip.find_children("*", "MeshInstance3D", true, false):
			if not m.is_queued_for_deletion():
				(m as MeshInstance3D).material_overlay = over
		for old in grip.find_children("EnchantMotes*", "", true, false):
			old.free()
		if school != "" and grip.get_child_count() > 0:
			VFX.enchant_motes(grip, school)


## A warding enchantment on the body (Ironbark): the walker's own skin carries it.
static func ward_shine(on: Node3D, id: String) -> void:
	const VFX := preload("res://scripts/fx/vfx.gd")
	var school := str(GameData.spells.get(id, {}).get("school", "")) if id != "" else ""
	var mesh_node = on.get("mesh_node") if on else null
	if mesh_node is MeshInstance3D:
		(mesh_node as MeshInstance3D).material_overlay = VFX.enchant_material(school, 0.02) if school != "" else null


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and mouse_captured:
		var mf: Vector2 = Settings.mouse_factor()
		_yaw -= event.relative.x * 0.003 * mf.x
		last_look_time = Time.get_ticks_msec() / 1000.0
		_pitch = clampf(_pitch - event.relative.y * 0.003 * mf.y, -1.2, 0.6)
	if event.is_action_pressed("toggle_mouse"):
		set_mouse_captured(not mouse_captured)
	if event.is_action_pressed("lock_on"):
		toggle_lock()
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and not builder.active:
			spring.spring_length = maxf(2.5, spring.spring_length - 0.5)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and not builder.active:
			spring.spring_length = minf(18.0, spring.spring_length + 0.5)


func set_mouse_captured(on: bool) -> void:
	mouse_captured = on
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE


const PAD_LOOK_SPEED := 2.6      # rad/s at full stick

# ------------------------------------------------------------------ lock-on

const LOCK_RANGE := 30.0
const LOCK_BREAK := 40.0
var lock_target: Creature = null


## Middle mouse / right-stick click: lock onto the best hostile in front of
## the camera (angle first, then distance), or release the lock.
func toggle_lock() -> bool:
	if lock_target:
		lock_target = null
		return false
	lock_target = find_lock_target()
	if lock_target:
		Sound.play("ui_click", null, 0.7, -8.0)
	return lock_target != null


func find_lock_target() -> Creature:
	var fwd := -camera.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var best: Creature = null
	var best_s := -INF
	for n in get_tree().get_nodes_in_group("creature"):
		var c := n as Creature
		if c == null or not lockable(c):
			continue
		var to := c.global_position - global_position
		to.y = 0.0
		var d := to.length()
		if d > LOCK_RANGE or d < 0.5:
			continue
		var facing := fwd.dot(to / d)
		if facing < 0.35:
			continue
		var sc := facing * 2.0 - d / LOCK_RANGE
		if sc > best_s:
			best_s = sc
			best = c
	return best


func lockable(c: Creature) -> bool:
	return is_instance_valid(c) and not c.tamed and c.state != Creature.State.DEAD and c.state != Creature.State.UNCONSCIOUS


## While locked: ease the camera to frame the target; drop the lock when it
## dies, is knocked out, tamed, or gets too far.
func _lock_camera(dt: float) -> void:
	if lock_target == null:
		return
	if not is_instance_valid(lock_target):
		lock_target = null
		return
	if not lockable(lock_target) or lock_target.global_position.distance_to(global_position) > LOCK_BREAK:
		lock_target = null
		return
	var aim := lock_target.global_position + Vector3.UP * float(lock_target.def.get("size", 1.0)) * 0.6
	var to := aim - (global_position + Vector3.UP * 1.4)
	var want_yaw := atan2(-to.x, -to.z)
	var flat := Vector2(to.x, to.z).length()
	var want_pitch := clampf(atan2(to.y, flat) - 0.22, -0.9, 0.35)
	var k := clampf(dt * 8.0, 0.0, 1.0)
	_yaw = lerp_angle(_yaw, want_yaw, k)
	_pitch = lerpf(_pitch, want_pitch, k * 0.6)


func _pad_look(dt: float) -> void:
	if not InputMap.has_action("look_left"):
		return
	var look := Input.get_vector("look_left", "look_right", "look_up", "look_down")
	if look.length() > 0.01:
		var mf: Vector2 = Settings.mouse_factor()
		_yaw -= look.x * PAD_LOOK_SPEED * dt * mf.x
		_pitch = clampf(_pitch - look.y * PAD_LOOK_SPEED * 0.7 * dt * mf.y, -1.2, 0.6)
		last_look_time = Time.get_ticks_msec() / 1000.0


## Speed feel: 0..1 from sprinting (WALK -> SPRINT) or a fast mount; widens
## the FOV a few degrees and draws faint wind streaks at the frame edges.
var speed_fx := 0.0
const FOV_KICK := 7.0


func _speed_feel(dt: float) -> void:
	var v := Vector2(velocity.x, velocity.z).length()
	if riding and is_instance_valid(riding):
		v = Vector2(riding.velocity.x, riding.velocity.z).length()
	var want := smoothstep(WALK + 1.0, SPRINT, v) if not riding else smoothstep(8.0, 20.0, v)
	if _dodge_t > 0.0:
		want = maxf(want, 0.6)
	speed_fx = move_toward(speed_fx, want, dt * (2.5 if want > speed_fx else 1.5))
	if boss_cam == null or float(boss_cam.get("framing")) <= 0.0:
		camera.fov = float(Settings.get_value("fov")) + speed_fx * FOV_KICK
	var main := get_tree().current_scene
	if main and main.get("post_rect") != null and main.post_rect:
		(main.post_rect.material as ShaderMaterial).set_shader_parameter("speed_fx", speed_fx)


func _physics_process(dt: float) -> void:
	_pad_look(dt)
	_lock_camera(dt)
	_speed_feel(dt)
	cam_pivot.rotation = Vector3(_pitch, _yaw, 0)
	if FX.shake > 0.0:
		camera.h_offset = randf_range(-1, 1) * FX.shake * 0.25
		camera.v_offset = randf_range(-1, 1) * FX.shake * 0.25
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0
	if riding:
		spring.spring_length = maxf(spring.spring_length, 8.0 + float(riding.def.get("size", 1)) * 2.0)
	_attack_cd = maxf(0.0, _attack_cd - dt)
	_tick_blow(dt)
	_q_cd = maxf(0.0, _q_cd - dt)
	_f_cd = maxf(0.0, _f_cd - dt)
	_tick_guild_spells(dt)
	_survival(dt)
	_district_check()
	var input := Vector2.ZERO if BookReader.reading else Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := (Basis(Vector3.UP, _yaw) * Vector3(input.x, 0, input.y)).normalized()
	if riding:
		_drive_mount(dir, dt)
		return
	_fluid_check(dt)
	var heavy := GameState.overloaded() or in_fluid == "water"
	var sprinting: bool = not heavy and Input.is_action_pressed("sprint") and GameState.stamina > 1.0 and dir != Vector3.ZERO and magic.casting.is_empty()
	var speed := SPRINT if sprinting else WALK
	if heavy:
		speed = WALK * (OVERLOAD_SPEED if GameState.overloaded() else WADE_SPEED)
	speed *= GameState.companion_bonus("swift") * magic.pace() * (1.0 + GameState.set_bonus("move_speed"))
	if sprinting:
		GameState.stamina = maxf(0.0, GameState.stamina - dt * 15.0)
	else:
		GameState.stamina = minf(100.0, GameState.stamina + dt * 10.0 * GameState.companion_bonus("stamina_regen"))
	if slowed > 0.0:
		slowed -= dt
		speed *= 0.45
	velocity.x = dir.x * speed + shove.x + leap_v.x
	velocity.z = dir.z * speed + shove.z + leap_v.z
	if leap_v != Vector3.ZERO and is_on_floor() and velocity.y <= 0.0:
		leap_v = Vector3.ZERO
	invuln = maxf(0.0, invuln - dt)
	if _dodge_t > 0.0:
		_dodge_t -= dt
		velocity.x = _dodge_dir.x * DODGE_SPEED
		velocity.z = _dodge_dir.z * DODGE_SPEED
	shove = shove.move_toward(Vector3.ZERO, 28.0 * dt)
	if magic.flying:
		var rise := float(Input.is_action_pressed("jump")) - float(Input.is_action_pressed("descend"))
		velocity.y = lerpf(velocity.y, rise * 8.0, clampf(dt * 5.0, 0.0, 1.0))
		velocity.x *= 1.35
		velocity.z *= 1.35
	elif is_on_floor() or _wedged_t > WEDGED_AFTER:
		if _wedged_t > WEDGED_AFTER:
			velocity.y = 0.0       # pinned: stop piling up fall speed
		if _leap_up > 0.0:
			velocity.y = _leap_up
			_leap_up = 0.0
		elif Input.is_action_just_pressed("jump") and not heavy:
			velocity.y = JUMP * (1.45 if magic.feather_t > 0.0 else 1.0)
	else:
		velocity.y -= GRAVITY * dt
		if magic.feather_t > 0.0:
			velocity.y = maxf(velocity.y, -3.2)
	if lock_target != null and is_instance_valid(lock_target) and _dodge_t <= 0.0:
		var tl := lock_target.global_position - global_position
		model.rotation.y = lerp_angle(model.rotation.y, atan2(tl.x, tl.z), dt * 12.0)   # strafe, facing it
	elif body and body.attack_t > 0.0 and _dodge_t <= 0.0:      # a blow goes where you look
		var to := _forward()
		model.rotation.y = lerp_angle(model.rotation.y, atan2(to.x, to.z), minf(1.0, dt * 20.0))
	elif dir != Vector3.ZERO and _dodge_t <= 0.0:
		model.rotation.y = lerp_angle(model.rotation.y, atan2(dir.x, dir.z), dt * 12.0)
	var fall_speed := -velocity.y
	var was_floor := is_on_floor()
	var from := global_position
	move_and_slide()
	# Pinned between two steep things (a tree against a bank) with nothing flat
	# underfoot: falling on paper, going nowhere. After a moment it counts as
	# standing, so a jump gets out. Sliding free ends it, and gravity returns.
	if not is_on_floor() and not magic.flying and velocity.y <= 0.0 and absf(global_position.y - from.y) < 0.005 and global_position.distance_to(from) < dt:
		_wedged_t += dt
	else:
		_wedged_t = 0.0
	var ground_speed := Vector2(velocity.x, velocity.z).length()
	_footsteps(dt, ground_speed, was_floor, fall_speed)
	_animate_body(dt, ground_speed, was_floor, fall_speed)
	if in_undercroft:
		var uc := get_tree().get_first_node_in_group("undercroft")
		if uc and global_position.y < uc.base.y - 100.0:
			global_position = uc.exit_portal.global_position + Vector3(3, 1, 0)
			velocity = Vector3.ZERO
		return
	var gy := GameData.height(global_position.x, global_position.z)
	if global_position.y < gy - 3.0:
		global_position.y = gy + 1.0
		velocity.y = 0.0


func _drive_mount(dir: Vector3, dt: float) -> void:
	if not is_instance_valid(riding) or riding.state == Creature.State.DEAD:
		dismount()
		return
	var flyer: bool = riding.can_fly()
	var gy0 := GameData.height(riding.global_position.x, riding.global_position.z)
	var airborne := flyer and riding.global_position.y > gy0 + 1.5
	var sprint := Input.is_action_pressed("sprint") and dir != Vector3.ZERO and riding.use_mount_stamina(MOUNT_SPRINT_COST * dt)
	var spent := sprint
	if airborne:
		spent = riding.use_mount_stamina(MOUNT_FLY_COST * dt) or spent
	if not spent:
		riding.regen_mount_stamina(dt)
	var spd := riding.stat("speed") * (1.5 if sprint else 1.0)
	var tired := riding.mount_stamina <= 1.0
	if riding.leap_t > 0.0:
		# Mid-leap (Updraft Leap): the bound carries the mount; steering waits for the landing.
		riding.leap_t -= dt
		riding.velocity.x = riding.leap_v.x
		riding.velocity.z = riding.leap_v.z
	else:
		riding.velocity.x = lerpf(riding.velocity.x, dir.x * spd, dt * 5.0)
		riding.velocity.z = lerpf(riding.velocity.z, dir.z * spd, dt * 5.0)
	if flyer:
		var up := 0.0
		if tired: up = -spd * 0.4   # exhausted flyers glide down
		elif Input.is_action_pressed("jump"): up = spd * 0.6
		elif Input.is_action_pressed("descend"): up = -spd * 0.6
		riding.velocity.y = lerpf(riding.velocity.y, up, dt * 4.0)
	else:
		if riding.leap_up > 0.0:
			riding.velocity.y = riding.leap_up
			riding.leap_up = 0.0
		elif riding.is_on_floor() and riding.leap_t <= 0.0:
			riding.velocity.y = JUMP if Input.is_action_just_pressed("jump") and riding.use_mount_stamina(MOUNT_JUMP_COST) else -1.0
		else:
			riding.velocity.y -= GRAVITY * dt
			if riding.leap_t > 0.0 and riding.is_on_floor() and riding.velocity.y <= 0.0:
				riding.leap_t = 0.0
	if dir != Vector3.ZERO:
		riding.rotation.y = lerp_angle(riding.rotation.y, atan2(dir.x, dir.z), dt * 6.0)
	riding.move_and_slide()
	var gy := GameData.height(riding.global_position.x, riding.global_position.z)
	if riding.global_position.y < gy - 2.0:
		riding.global_position.y = gy + 0.5
	riding.body.animate(dt, clampf(Vector2(riding.velocity.x, riding.velocity.z).length() / spd, 0, 1), false, flyer and riding.global_position.y > gy + 1.5)
	global_position = riding.saddle_seat() - Vector3.UP * RIDE_HIP
	model.rotation.y = riding.rotation.y
	_animate_body(dt, 0.0, true, 0.0)
	velocity = Vector3.ZERO


## Riding needs a species saddle: equipped from the inventory on first mount.
func mount(c: Creature) -> bool:
	if not c.saddled:
		if GameState.count(c.saddle_item()) > 0 and GameState.remove_item(c.saddle_item()):
			c.saddled = true
			c.update_saddle()
			Events.say("Equipped %s" % GameData.item_name(c.saddle_item()))
			c._update_label()
		else:
			Events.say("Needs a %s (craft it, C)" % GameData.item_name(c.saddle_item()))
			return false
	riding = c
	c.rider = self
	if c.puppet and c.has_meta("coop"):
		c.get_meta("coop").send_ride(c.net_id, true)
	collision_layer = 0
	collision_mask = 0
	Events.say("Riding %s (E to dismount)" % c.display_name())
	return true


func dismount() -> void:
	if is_instance_valid(riding):
		riding.rider = null
		if riding.puppet and riding.has_meta("coop"):
			riding.get_meta("coop").send_ride(riding.net_id, false)
		global_position = riding.global_position + riding.global_transform.basis.x * 2.5 + Vector3.UP
	riding = null
	collision_layer = 2
	collision_mask = 1 | 4 | 8


var _step_t := 0.0
var _print_side := 1.0
var steps_played := 0
var last_surface := ""


## What the player is standing on: own structures are wood, else GameData.surface_at.
func surface_under() -> String:
	if in_fluid == "water":
		return "water"
	for i in get_slide_collision_count():
		if get_slide_collision(i).get_collider() is BuildPiece:
			return "wood"
	return GameData.surface_at(global_position.x, global_position.z, global_position.y)


## Step sounds + dust in rhythm with ground speed; a thud + bigger puff on landing.
func _footsteps(dt: float, ground_speed: float, was_floor: bool, fall_speed: float) -> void:
	if not is_on_floor() or in_undercroft:
		_step_t = 0.0
		return
	if not was_floor and fall_speed > 6.0:
		Sound.play("land", global_position, 1.0, -4.0)
		FX.puff(global_position, GameData.ground_color(global_position.x, global_position.z), 2.0, in_fluid == "water")
	if ground_speed < 0.8:
		_step_t = 0.0
		return
	_step_t -= dt
	if _step_t <= 0.0:
		_step_t = clampf(3.4 / ground_speed, 0.28, 0.7)   # ~0.55 s walking, ~0.32 s sprinting
		take_step()


func take_step() -> void:
	var surf := surface_under()
	last_surface = surf
	steps_played += 1
	Sound.play("step_" + surf, global_position, randf_range(0.88, 1.12), -9.0 if surf != "water" else -5.0)
	FX.puff(global_position, GameData.ground_color(global_position.x, global_position.z), 0.8, surf == "water")
	if FX.soft_ground(global_position.x, global_position.z, surf):
		_print_side = -_print_side
		FX.footprint(global_position, model.rotation.y, _print_side)


## Wading through water slows you (no sprint / jump); lava burns.
func _fluid_check(dt: float) -> void:
	var was := in_fluid
	in_fluid = ""
	if not in_undercroft:
		var f := GameData.fluid_at(global_position.x, global_position.z)
		if not f.is_empty() and global_position.y < float(f["level"]) + 0.3:
			in_fluid = str(f["kind"])
			if in_fluid == "lava":
				GameState.health -= float(f.get("dps", 15.0)) * GameState.resist_mult("ember") * dt   # direct: no per-frame camera shake
				Events.stats_changed.emit()
				if GameState.health <= 0.0:
					_respawn()
	if in_fluid != was and in_fluid != "":
		Events.say("You wade into the water" if in_fluid == "water" else "The lava burns!")
		Sound.play("hit" if in_fluid == "lava" else "harvest_wood", global_position, 0.6, -6.0)


func _survival(dt: float) -> void:
	GameState.mana = minf(GameState.max_mana(), GameState.mana + dt * GameState.mana_regen_at(global_position.x, global_position.z))
	GameState.food = maxf(0.0, GameState.food - dt * 0.12 * GameState.companion_bonus("food_drain") * Settings.rule("hunger"))
	if GameState.food <= 0.0:
		_starve_tick += dt
		if _starve_tick > 1.0:
			_starve_tick = 0.0
			take_damage(2.0, 0.0, null)
	elif GameState.health < GameState.max_health and GameState.food > 30.0:
		GameState.health = minf(GameState.max_health, GameState.health + dt * 0.8 * (1.0 + GameState.set_bonus("health_regen")) * Settings.rule("regen"))


func _district_check() -> void:
	# M24: a region is a guild district, a wild region (forest, plains ...) or the plaza.
	var g: Dictionary = GameData.guild_at(global_position.x, global_position.z)
	var key: String = str(g.get("id", "plaza"))
	if key != last_region:
		last_region = key
		last_district = GameData.district_index(global_position.x, global_position.z)
		Events.district_entered.emit(g)


var last_region := ""


var relic: MeshInstance3D = null
var _relic_id := ""
var _relic_t := 0.0


## The worn artifact floats and circles at the shoulder (shape / colour from artifacts.json).
func _update_relic(dt: float) -> void:
	if GameState.equipped_artifact != _relic_id:
		_relic_id = GameState.equipped_artifact
		if relic:
			relic.queue_free()
			relic = null
		if _relic_id != "":
			var d: Dictionary = GameState.artifact_defs().get(_relic_id, {})
			var c: Array = d.get("color", [1.0, 0.9, 0.6])
			var col := Color(c[0], c[1], c[2])
			var mesh: Mesh
			match str(d.get("shape", "prism")):
				"sphere":
					var sm := SphereMesh.new()
					sm.radius = 0.09
					sm.height = 0.18
					mesh = sm
				"torus":
					var tm := TorusMesh.new()
					tm.inner_radius = 0.06
					tm.outer_radius = 0.11
					mesh = tm
				"box":
					var bm := BoxMesh.new()
					bm.size = Vector3(0.13, 0.13, 0.13)
					mesh = bm
				_:
					var pm := PrismMesh.new()
					pm.size = Vector3(0.12, 0.2, 0.12)
					mesh = pm
			var m := StandardMaterial3D.new()
			m.albedo_color = col
			m.emission_enabled = true
			m.emission = col
			m.emission_energy_multiplier = 2.5
			m.metallic = 0.6
			m.roughness = 0.2
			relic = MeshInstance3D.new()
			relic.name = "Relic"
			relic.mesh = mesh
			relic.material_override = m
			relic.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var gl := OmniLight3D.new()
			gl.light_color = col
			gl.light_energy = 0.5
			gl.omni_range = 2.0
			relic.add_child(gl)
			add_child(relic)
	if relic:
		_relic_t += dt
		relic.position = Vector3(cos(_relic_t * 1.3) * 0.55, 1.75 + sin(_relic_t * 2.1) * 0.08, sin(_relic_t * 1.3) * 0.55)
		relic.rotation = Vector3(_relic_t * 0.7, _relic_t * 1.6, 0)


func _process(_dt: float) -> void:
	_update_relic(_dt)
	if builder.active:
		return
	if Input.is_action_just_pressed("attack") and mouse_captured:
		attack()
	magic.keys()
	if Input.is_action_just_pressed("interact"):
		interact()
	if Input.is_action_just_pressed("ability_q"):
		cast_q()
	if Input.is_action_just_pressed("ability_f"):
		cast_f()
	if Input.is_action_just_pressed("guild_spell"):
		cast_guild_spell()
	if Input.is_action_just_pressed("spell_cycle"):
		cycle_guild_spell()
	if Input.is_action_just_pressed("artifact_cycle"):
		GameState.cycle_artifact()
	if Input.is_action_just_pressed("dodge"):
		dodge()
	if Input.is_action_just_pressed("summon"):
		summon()
	if Input.is_action_just_pressed("creature_ability"):
		creature_ability()
	if Input.is_action_just_pressed("eat"):
		_eat_best()
	for qi in [1, 2, 3]:
		if Input.is_action_just_pressed("quick_%d" % (qi + 1)):
			GameState.eat_quick(qi)
	if Input.is_action_just_pressed("tame_follow"):
		var t := _nearest_tame(15.0)
		if t: t.toggle_follow()
	if Input.is_action_just_pressed("tame_breed"):
		var t := _nearest_tame(15.0)
		if t: t.toggle_breeding()
	if Input.is_action_just_pressed("tame_attack"):
		order_tames_attack()
	if Input.is_action_just_pressed("tame_stance"):
		var t := _nearest_tame(15.0)
		if t: Events.say("%s is now %s" % [t.display_name(), t.cycle_stance()])
	if Input.is_action_just_pressed("tame_abilities"):
		var t := _nearest_tame(15.0)
		if t: Events.say("%s: %s" % [t.display_name(), "holds its ability" if t.toggle_abilities() else "uses its ability in fights"])
	if Input.is_action_just_pressed("tame_load"):
		var t := _nearest_tame(8.0)
		if t: t.load_from_player()
	if Input.is_action_just_pressed("tame_unload"):
		var t := _nearest_tame(8.0)
		if t: t.unload_to_player()
	for i in 6:
		if Input.is_action_just_pressed("slot_%d" % (i + 1)):
			_equip_slot(i)


func tools_owned() -> Array:
	var out: Array = []
	for id in GameState.inventory:
		if GameData.items.get(id, {}).get("type", "") == "tool":
			out.append(id)
	out.sort()
	var pinned: Array = GameState.bar.map(func(x: Variant) -> String: return str(x) if out.has(str(x)) else "")
	var rest: Array = out.filter(func(x: String) -> bool: return not pinned.has(x))
	var bar: Array = []                     # keys 2-6: what was put there, the gaps filled with the rest
	for x: String in pinned:
		bar.append(x if x != "" else (rest.pop_front() if not rest.is_empty() else ""))
	bar = bar.filter(func(x: String) -> bool: return x != "")
	return bar + rest


func _equip_slot(i: int) -> void:
	var t := tools_owned()
	if i == 0 and GameState.equipped != "":
		GameState.equipped = ""
		Events.say("Fists")
	elif i < t.size() + 1 and i > 0:
		GameState.equipped = t[i - 1]
		Events.say("Equipped " + GameState.piece_name(GameState.equipped))
	Events.gear_changed.emit()             # partners see it too
	Events.inventory_changed.emit()


func _eat_best() -> void:
	if GameState.eat_quick(0):
		return
	if GameState.mana < GameState.max_mana() * 0.35 and GameState.count("mana_draught") > 0:
		GameState.eat("mana_draught")
		Events.say("Drank a Mana Draught")
		return
	for f in ["cooked_meat", "prime_meat", "berries", "mushroom", "raw_meat", "nectar"]:
		if GameState.count(f) > 0:
			GameState.eat(f)
			Events.say("Ate " + GameData.item_name(f))
			return
	Events.say("Nothing to eat")


# ------------------------------------------------------------------ actions

func _forward() -> Vector3:
	return -camera.global_transform.basis.z


func _ray(dist: float) -> Dictionary:
	var from := camera.global_position
	var to := from + _forward() * dist
	var q := PhysicsRayQueryParameters3D.create(from, to, 1 | 4 | 8)
	q.exclude = [get_rid()]
	if riding:
		q.exclude.append(riding.get_rid())
	return get_world_3d().direct_space_state.intersect_ray(q)


## Pose the rig: gait from ground speed, landing squash, held tool.
func _animate_body(dt: float, ground_speed: float, was_floor: bool, fall_speed: float) -> void:
	if body == null:
		return
	body.riding = riding != null
	if body.held_id != GameState.equipped:
		body.set_held(GameState.equipped)
		_edge_glow()
	var on_floor := is_on_floor() or riding != null
	if on_floor and not was_floor and fall_speed > 4.0:
		body.land(fall_speed / 20.0)
	body.animate(dt, ground_speed, on_floor, velocity.y)


func attack() -> void:
	if _attack_cd > 0.0:
		return
	_attack_cd = 1.0 / GameState.attack_speed()
	magic.cancel()
	if body:
		body.swing(_attack_cd)
		_tell("swing", _attack_cd, body.moves.swing_no)
	drop_blow(false)
	if riding or body == null:             # a mount bites at once; its moves have their own wind-up
		_land_blow()
		return
	blow = {"t": body.until_hit(), "with": GameState.equipped}


# ------------------------------------------------------------------ a blow lands when the weapon does

var blow := {}                     # the blow under way: {"t": seconds until it lands, "with": weapon}
var blows_landed := 0              # tests


## What the blow meets is decided when it lands: where you look and who is in
## reach at that moment, not when the button was pressed.
func _tick_blow(dt: float) -> void:
	if blow.is_empty():
		return
	if str(blow["with"]) != GameState.equipped or riding:
		drop_blow()
		return
	blow["t"] = float(blow["t"]) - dt
	if float(blow["t"]) <= 0.0:
		blow = {}
		_land_blow()


## A roll, a spell, another weapon or a fall breaks the blow off.
func drop_blow(stop := true) -> void:
	if not blow.is_empty() and stop and body:
		body.stop_swing()
	blow = {}


func _land_blow() -> void:
	blows_landed += 1
	var tool: Dictionary = GameData.items.get(GameState.equipped, {})
	var dmg := GameState.weapon_damage()
	var torp := float(tool.get("torpor", 8 if GameState.equipped == "" else 0)) * GameState.worth(GameState.equipped) * GameState.mod(GameState.equipped, "torpor")
	if tool.get("ranged", false):
		var hit := _ray(80.0)
		dmg *= GameState.shoot(GameState.equipped, hit and hit.collider is Creature)
		FX.arrow(global_position + Vector3.UP * 1.35 + _forward() * 0.6, hit.get("position", camera.global_position + _forward() * 60.0))
		if hit and hit.collider is Creature:
			_hit_creature(hit.collider, dmg, torp)
			_struck(hit.collider, dmg)
		FX.play("hit", hit.get("position", global_position + _forward() * 20.0), 0.5)
		return
	var reach := 3.2 + (2.0 * float(riding.def.get("size", 1)) if riding else 0.0)
	var origin := global_position + Vector3.UP
	var rider_move := {}
	if riding:
		dmg = maxf(dmg, riding.stat("damage"))
		origin = riding.global_position + Vector3.UP
	var best: Node3D = null
	var best_d := reach
	var fwd := _forward()
	fwd.y = 0
	fwd = fwd.normalized()
	for group in ["creature", "harvestable"]:
		if best != null:
			break                      # a bush never takes the blow meant for a foe
		for n in get_tree().get_nodes_in_group(group):
			var node := n as Node3D
			if node == riding or node == self:
				continue
			if node is Creature and (node.tamed or node.state == Creature.State.DEAD):
				continue   # a tame in the way doesn't take the blow meant for the foe behind it
			var to := node.global_position - origin
			to.y = 0
			var d := to.length() - (float(node.def.get("size", 1.0)) * 0.6 if node is Creature else 0.4)
			if d < best_d and (d < 0.8 or fwd.dot(to.normalized()) > 0.35):
				best = node
				best_d = d
	if best == null and in_undercroft:
		_dig()
		return
	if riding:
		# M23: the mount fights with its own moves (bite, claw, tail slam ...).
		rider_move = riding.rider_attack(best if best is Creature else null)
		_attack_cd = float(rider_move.get("cd", 0.55))
		last_mount_move = str(rider_move.get("id", ""))
		if best is Creature:
			if not rider_move.get("hit", false):
				_hit_creature(best, maxf(dmg, float(rider_move.get("dmg", dmg))), torp)
			return
	if best is Creature:
		_hit_creature(best, dmg, torp)
		_struck(best, dmg)
	elif best and best.has_method("harvest"):
		var hp0: float = best.hp
		show_haul(best.harvest(dmg, GameState.equipped, GameState.worth(GameState.equipped) * GameState.mod(GameState.equipped, "harvest")), best.global_position)
		GameState.wear_down(GameState.equipped, 0.003 if best.hp < hp0 else 0.008)      # blunting it on what is too hard


## What was gathered: a line of text, and the things flying to the pack.
func show_haul(got: Dictionary, from: Vector3) -> void:
	if got.is_empty():
		return
	var parts: Array = []
	var hud := get_tree().get_first_node_in_group("hud")
	var fly_i := 0
	for k in got:
		parts.append("+%d %s" % [got[k], GameData.item_name(k)])
		if hud and hud.has_method("fly_pickup"):
			hud.fly_pickup(k, int(got[k]), from + Vector3.UP * 1.2, fly_i * 0.08)
		fly_i += 1
	Events.say("  ".join(parts))


## After a blow with the weapon in hand: it wears, and its enchantment acts.
func _struck(c: Creature, dmg: float) -> void:
	GameState.wear_down(GameState.equipped, 0.004)
	if is_instance_valid(c):
		magic.edge(c, dmg)


func _dig() -> void:
	var uc := get_tree().get_first_node_in_group("undercroft")
	if uc == null:
		return
	var hit: Vector3 = uc.raycast(camera.global_position, _forward(), spring.spring_length + 5.0)
	if hit == Vector3.INF:
		return
	var got: Dictionary = uc.dig(hit, 1.8 if GameState.equipped == "" else 2.6)
	if got.is_empty():
		return   # block not streamed in yet
	var parts: Array = []
	for k in got:
		parts.append("+%d %s" % [got[k], GameData.item_name(k)])
	Events.say("  ".join(parts))


func _hit_creature(c: Creature, dmg: float, torp: float) -> void:
	if c.tamed:
		return
	dmg *= Settings.rule("damage")
	if buff_t > 0.0:
		dmg *= buff_mult
	combat_target = c
	if not c.dots.is_empty() and c.dots.any(func(d: Dictionary) -> bool: return d["kind"] == "burn"):
		dmg *= 1.0 + GameState.set_bonus("fire_damage")
	c.take_damage(dmg, torp, self)
	FX.play("hit", c.global_position + Vector3.UP, 0.8)
	var steal := GameState.walker_bonus("lifesteal", 0.0) + GameState.gear_plus("lifesteal")
	if steal > 0.0:
		GameState.health = minf(GameState.max_health, GameState.health + dmg * steal)


## What E would act on right now (null = nothing), shared by interact()
## and the HUD prompt.
func interact_target() -> Node3D:
	# Priority: NPC / altar, unconscious creature, own tame.
	var best: Node3D = null
	var best_score := INF
	for group in ["interactable", "creature"]:
		for n in get_tree().get_nodes_in_group(group):
			var node := n as Node3D
			var d := node.global_position.distance_to(global_position)
			if node is Creature:
				d -= float(node.def.get("size", 1.0)) * 0.8
				if not node.tamed and node.state != Creature.State.UNCONSCIOUS and node.parley() == "":
					continue
				if node.tamed and ((node.puppet and not node.owned_by_me) or (not node.puppet and node.owner_peer != 0) or (not node.puppet and node.owner_name != "" and not GameState.tames.has(node))):
					continue   # someone else's tame
			if d >= 4.5:
				continue
			# Nearest is not enough: a tame trailing behind must not take E from
			# the stone, door or person you are looking at, and in a crowd by the
			# trough the trough is meant - or the baby that calls for you.
			var score := d + (0.0 if _faces(node, 0.3) else 3.0)
			if node is Creature and node.tamed:
				score += -1.5 if node.wants_care else 2.0
			if score < best_score:
				if not (node is Creature) and node.has_method("interact_label") and node.interact_label() == "":
					continue   # e.g. a plain wall
				best = node
				best_score = score
	return best


## Are we looking at it (or standing on it)?
func _faces(node: Node3D, how := 0.5) -> bool:
	var to := (node.global_position - global_position) * Vector3(1, 0, 1)
	return to.length() < 0.8 or to.normalized().dot((_forward() * Vector3(1, 0, 1)).normalized()) >= how


## The ripe plant within reach, unless something better is: people, a sleeping
## beast, a tame that is nearer.
func plant_target(best: Node3D) -> RefCounted:
	if best != null and not (best is Creature and (best as Creature).tamed and not (best as Creature).wants_care):
		return null
	var main := get_tree().current_scene
	if main == null or main.get("streamer") == null or in_undercroft:
		return null
	var here: Array = main.streamer.forage.near(global_position, main.streamer.forage.REACH)
	if here.is_empty() or (best != null and _faces(best, 0.7) and best.global_position.distance_to(global_position) < here[0].pos.distance_to(global_position)):
		return null
	return here[0]


## Prompt text for the current interact target ("" = no prompt).
func interact_prompt() -> String:
	if builder.active:
		return ""          # E does nothing while building, so offer nothing
	if riding:
		return "Dismount"
	var best := interact_target()
	var plant := plant_target(best)
	if plant != null:
		return "Pick %s" % get_tree().current_scene.streamer.forage.name_of(plant)
	if best == null:
		return ""
	if best is Creature:
		var c := best as Creature
		var cn: String = c.nickname if c.nickname != "" else str(c.def.get("name", c.species_id))
		if c.parley() != "":
			return c.parley()
		if c.state == Creature.State.UNCONSCIOUS:
			return ("Feed the " + cn) if c.best_food() != "" else ("No food the %s will eat" % cn)
		if c.wants_care:
			return "Tend to " + cn
		if c.def.get("rideable", false) and c.maturity >= 1.0:
			return "Ride " + cn
		return (cn + ": stay here") if c.state == Creature.State.FOLLOW else (cn + ": follow me")
	if best.has_method("interact_label"):
		return best.interact_label()
	return "Use"


func interact() -> void:
	if riding:
		dismount()
		return
	var best := interact_target()
	var plant := plant_target(best)
	if plant != null:
		show_haul(get_tree().current_scene.streamer.forage.pick(plant), plant.pos)
		return
	if best == null:
		return
	if best is Creature:
		var c := best as Creature
		if c.parley() != "":
			c.answer_parley()
		elif c.state == Creature.State.UNCONSCIOUS:
			var food := c.best_food()
			if food == "":
				Events.say("You have no food it will eat")
			else:
				c.feed(food)
		elif c.tamed and c.wants_care:
			c.give_care()
		elif c.tamed and c.def.get("rideable", false) and c.maturity >= 1.0:
			mount(c)
		elif c.tamed:
			c.toggle_follow()
	elif best.has_method("interact"):
		best.interact(self)


## The tame a command key is meant for: the near one you look at, else the
## nearest.
func _nearest_tame(r: float) -> Creature:
	var best: Creature = null
	var least := INF
	var look := (_forward() * Vector3(1, 0, 1)).normalized()
	var mine: Array = GameState.tames.duplicate()
	var coop := get_tree().get_first_node_in_group("coop")
	if coop:
		mine.append_array(coop.my_tames)
	for t in mine:
		if not is_instance_valid(t):
			continue
		var to: Vector3 = (t.global_position - global_position) * Vector3(1, 0, 1)
		var d: float = t.global_position.distance_to(global_position)
		if d >= r:
			continue
		var score := d + (0.0 if to.length() < 0.8 else (1.0 - to.normalized().dot(look)) * 5.0)     # right on top of us: no direction to look in
		if score < least:
			least = score
			best = t
	return best


var no_mana_count := 0
const DODGE_COST := 20.0
const DODGE_SPEED := 13.0
var invuln := 0.0          # dodge i-frames left
var dodged := 0            # hits avoided (tests)
var _dodge_t := 0.0
var _dodge_dir := Vector3.ZERO


## Alt: a quick forward roll with brief invulnerability (costs stamina).
func dodge() -> bool:
	if riding or _dodge_t > 0.0 or GameState.stamina < DODGE_COST:
		return false
	GameState.stamina -= DODGE_COST
	var input := Vector2.ZERO if BookReader.reading else Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := (Basis(Vector3.UP, _yaw) * Vector3(input.x, 0, input.y)).normalized()
	if dir == Vector3.ZERO:
		dir = Vector3(sin(model.rotation.y), 0, cos(model.rotation.y))
	drop_blow()
	_dodge_dir = dir
	model.rotation.y = atan2(dir.x, dir.z)
	_dodge_t = 0.42
	invuln = 0.3
	if body:
		body.roll()
	Sound.play("step_grass", global_position, 0.8, -4.0)
	return true


## Z: call a spirit of the land's element (scripts/magic/summoning.gd).
func summon() -> Creature:
	if body:
		body.cast()
		_tell("cast")
	return preload("res://scripts/magic/summoning.gd").summon(self)


func _no_mana() -> void:
	no_mana_count += 1
	Events.say("Not enough mana - the land's power must gather (stand where your element is strong, or drink from a ley spring)")
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("flash_mana"):
		hud.flash_mana()


# ------------------------------------------------------------------ guild spells (M19)

const GuildSpells := preload("res://scripts/magic/guild_spells.gd")
var guild_spell := ""              # equipped guild spell id ("" = first known)
var spell_cd: Dictionary = {}      # id -> seconds left
var spells_cast := 0
var spell_stack := 0               # Compound Interest stacks
var spell_stack_ms := 0
var ward_t := 0.0                  # Stay of Harm / Vigil Light: damage taken x (1 - ward_reduce)
var ward_reduce := 0.0
var buff_t := 0.0                  # Borrowed Trait: damage dealt x buff_mult
var buff_mult := 1.0
var rally_t := 0.0                 # Scent of the Pack: tames hit harder
var rally_boost := 1.0


const OUTFIT_REP := 30


## Wear a guild's outfit (needs OUTFIT_REP reputation with it); "" = back to
## your Riftwalker colours. Rebuilds the rig so kits never stack.
func wear_outfit(gid: String) -> bool:
	if gid != "" and int(GameState.reputation.get(gid, 0)) < OUTFIT_REP:
		return false
	GameState.worn_outfit = gid
	var old := body
	var w := GameState.walker()
	var c: Array = w.get("color", [0.8, 0.8, 0.8])
	body = _new_body()
	body.name = "Body"
	old.name = "OldBody"
	model.add_child(body)
	body.build(Color(c[0], c[1], c[2]))
	if gid != "":
		body.dress(GameData._load("outfits.json").get(gid, {}))
	_show_gear()
	old.queue_free()
	FX.spell_aura(self, Color.html(str(GameData._load("outfits.json").get(gid, {}).get("glow", "#ffffff"))), 1.0)
	return true


func equipped_guild_spell() -> String:
	var k: Array = GuildSpells.known()
	if k.is_empty():
		return ""
	return guild_spell if k.has(guild_spell) else str(k[0])


func cast_guild_spell() -> bool:
	var id := equipped_guild_spell()
	if id == "":
		Events.say("No guild spell yet - earn a guild's trust to learn one")
		return false
	return GuildSpells.cast(self, id)


func cycle_guild_spell() -> void:
	var k: Array = GuildSpells.known()
	if k.is_empty():
		return
	var i := k.find(equipped_guild_spell())
	guild_spell = str(k[(i + 1) % k.size()])
	Events.say("Guild spell: %s" % GuildSpells.all()[guild_spell]["name"])
	Sound.play("ui_click")


func _tick_guild_spells(dt: float) -> void:
	for id in spell_cd.keys():
		spell_cd[id] = maxf(0.0, float(spell_cd[id]) - dt)
	ward_t = maxf(0.0, ward_t - dt)
	buff_t = maxf(0.0, buff_t - dt)
	rally_t = maxf(0.0, rally_t - dt)
	_tick_m23(dt)


func cast_q() -> void:
	var q: Dictionary = GameState.walker().get("q", {})
	if q.is_empty() or _q_cd > 0.0:
		return
	if not GameState.spend_mana(float(q.get("mana", GameData.mana_cost("q") / GameState.walker_bonus("spell_cost"))) * GameState.walker_bonus("spell_cost")):
		_no_mana()
		return
	_q_cd = float(q.get("cooldown", 3.0)) * (1.0 + GameState.set_bonus("ability_cooldown"))
	if body:
		body.cast()
		_tell("cast")
	var hit := _ray(60.0)
	var pos: Vector3 = hit.get("position", camera.global_position + _forward() * 40.0)
	FX.cast_circle(global_position + Vector3.UP * 1.15 + _forward() * 1.0, _forward(), FX._color(q.get("fx", "hit")), 0.9)
	FX.projectile(q.get("fx", "hit"), global_position + Vector3.UP * 1.4 + _forward() * 0.8, pos)
	var scale := 1.0 + GameState.level * 0.04
	for n in get_tree().get_nodes_in_group("creature"):
		var c := n as Creature
		if not c.tamed and c.global_position.distance_to(pos) < 3.5:
			_hit_creature(c, float(q.get("damage", 0)) * scale, float(q.get("torpor", 0)) * scale)


func cast_f() -> void:
	var f: Dictionary = GameState.walker().get("f", {})
	if f.is_empty() or _f_cd > 0.0:
		return
	if not GameState.spend_mana(float(f.get("mana", GameData.mana_cost("f") / GameState.walker_bonus("spell_cost"))) * GameState.walker_bonus("spell_cost")):
		_no_mana()
		return
	_f_cd = float(f.get("cooldown", 60.0)) * (1.0 + GameState.set_bonus("ability_cooldown"))
	if body:
		body.cast()
		_tell("cast")
	FX.play(f.get("fx", "hit"), global_position + Vector3.UP, 4.0)
	FX.cast_circle(global_position + Vector3.UP * 0.08, Vector3.ZERO, FX._color(f.get("fx", "hit")), 4.0)
	FX.scorch(global_position, FX._color(f.get("fx", "hit")), 5.0)
	Events.say(f.get("name", "Ultimate") + "!")
	if f.has("heal"):
		GameState.health = minf(GameState.max_health, GameState.health + float(f["heal"]))
	if f.has("buff_tames"):
		for t in GameState.tames:
			if is_instance_valid(t):
				t.hp = minf(t.max_hp, t.hp + t.max_hp * 0.5)
	var scale := 1.0 + GameState.level * 0.04
	for n in get_tree().get_nodes_in_group("creature"):
		var c := n as Creature
		if not c.tamed and c.global_position.distance_to(global_position) < 14.0:
			_hit_creature(c, float(f.get("damage", 0)) * scale, float(f.get("torpor", 0)) * scale)


func take_damage(amount: float, _torpor: float, attacker: Node) -> void:
	if riding and is_instance_valid(riding):
		riding.take_damage(amount, 0.0, attacker)
		return
	if invuln > 0.0:
		dodged += 1
		return    # rolled clear
	amount *= GameState.armor_mult()
	if attacker is Creature:
		var el: String = (attacker as Creature).hit_element
		if el == "" and (attacker as Creature).is_boss():
			el = GameData.element_at((attacker as Creature).global_position.x, (attacker as Creature).global_position.z)
		if el != "":
			amount *= GameState.resist_mult(el)
	if attacker is Creature and (attacker as Creature).is_boss():
		amount *= 1.0 + GameState.set_bonus("boss_damage_taken")
	var guard := GameState.block()
	if guard > 0.0 and attacker is Node3D and magic.casting.is_empty():
		var to: Vector3 = (attacker as Node3D).global_position - global_position
		if Vector2(to.x, to.z).normalized().dot(Vector2(_forward().x, _forward().z).normalized()) > 0.2:
			amount *= 1.0 - guard           # the shield is between you
			blocked += 1
			GameState.wear_down(GameState.gear["offhand"], 0.006)
			FX.sparks(global_position + Vector3.UP * 1.2 + to.normalized() * 0.5, to.normalized(), 0.6)
	for g: String in GameState.gear.values():
		GameState.wear_down(g, 0.004)
	magic.jolted(amount)
	if ward_t > 0.0:
		amount *= 1.0 - ward_reduce
	if ward_hp > 0.0:
		var soak := minf(ward_hp, amount)
		ward_hp -= soak
		amount -= soak
		FX.glint(global_position + Vector3.UP * 1.4, Color(0.7, 0.9, 1.0), 1.0)
		var wb := get_node_or_null("WardBubble") as MeshInstance3D
		if wb:
			if ward_hp <= 0.0:
				var tw := wb.create_tween()
				tw.tween_property(wb, "scale", Vector3.ONE * 1.4, 0.2)
				tw.tween_callback(wb.queue_free)
				wb.name = "WardBubbleGone"
				Sound.play("harvest_stone", global_position, 1.6)
			else:
				wb.scale = Vector3.ONE * 1.12
				wb.create_tween().tween_property(wb, "scale", Vector3.ONE, 0.15)
		if amount <= 0.0:
			return
	if body:
		body.hurt(clampf(amount / 30.0, 0.3, 1.0))
	GameState.health -= amount
	FX.add_shake(clampf(amount / 40.0, 0.1, 1.0))
	FX.damage_number(global_position + Vector3.UP * 2.3, amount, "hurt")
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("hurt_flash"):
		var from: Vector3 = (attacker as Node3D).global_position if attacker is Node3D else global_position - _forward()
		hud.hurt_flash(_screen_dir(from), clampf(amount / 30.0, 0.25, 1.0))
	Events.stats_changed.emit()
	if attacker is Node3D:
		combat_target = attacker
	if GameState.health <= 0.0:
		_respawn()


## Direction to a world point in screen space (x right, y down), for the hurt flash.
func _screen_dir(world: Vector3) -> Vector2:
	var to := world - global_position
	var right := camera.global_transform.basis.x
	var fwd := -camera.global_transform.basis.z
	var v := Vector2(to.dot(right), -to.dot(Vector3(fwd.x, 0, fwd.z).normalized()))
	return v.normalized() if v.length() > 0.01 else Vector2(0, 1)


## Boss attacks: slow for `secs` seconds and/or push by `push` (m/s, decays).
func apply_status(secs: float, push: Vector3 = Vector3.ZERO) -> void:
	slowed = maxf(slowed, secs)
	shove += Vector3(push.x, 0, push.z)


func cooldowns() -> Vector2:
	return Vector2(_q_cd, _f_cd)


func _respawn() -> void:
	if magic.refuse_death():
		return
	drop_blow()
	Events.say("You fell... the Plaza waystone pulls you back.")
	GameState.health = GameState.max_health * 0.8
	GameState.food = maxf(GameState.food, 40.0)
	global_position = Vector3(0, GameData.height(0, 0) + 2.0, 8)
	velocity = Vector3.ZERO
	_clear_plaza()


## The plaza is a safe zone: an animal that hunted you into it would be waiting
## where you wake, and kill you again and again. Send those off, and have
## everything else let go of you.
func _clear_plaza() -> void:
	for n in get_tree().get_nodes_in_group("creature"):
		var c := n as Creature
		if c == null or c.tamed or c.puppet or c.state == Creature.State.DEAD or c.state == Creature.State.UNCONSCIOUS:
			continue
		if c.target == self:
			c.target = null
			c.state = Creature.State.WANDER
		if GameData.species.has(c.species_id) and Vector2(c.global_position.x, c.global_position.z).length() < GameData.PLAZA_RADIUS:
			c.queue_free()


# ------------------------------------------------------------------ M23 creature abilities

var last_mount_move := ""          # tests / HUD
var ward_hp := 0.0                 # Shell Ward: damage soaked before health
var leap_v := Vector3.ZERO         # Updraft Leap: horizontal carry until landing
var _leap_up := 0.0
var _lantern: OmniLight3D = null
var _lantern_t := 0.0
var _wisp: MeshInstance3D = null
var _hb_t := 0.0
var dots: Array = []               # bleed / poison / burn from creature moves
var _dot_acc := 0.0


## N: the mount's ability while riding, else the nearest tame's (within 15 m).
## "Attack my target" (P): every tame following you (or standing guard) within
## 40 m goes for your lock-on / combat target, else the wild creature nearest
## the crosshair. Returns how many answered.
func order_tames_attack(t: Node3D = null) -> int:
	if t == null:
		t = lock_target if lock_target and is_instance_valid(lock_target) else combat_target as Node3D
	if t == null or not is_instance_valid(t) or (t is Creature and t.tamed):
		t = _aimed_creature(40.0)
	if t == null:
		Events.say("No target for your tames - lock on (middle mouse) or aim at a creature")
		return 0
	var n := 0
	for c in GameState.tames:
		if is_instance_valid(c) and c != riding and c.state in [Creature.State.FOLLOW, Creature.State.STAY] \
				and c.global_position.distance_to(global_position) < 40.0 and c.order_attack(t):
			n += 1
	var tn: String = t.display_name() if t.has_method("display_name") else str(t.name)
	Events.say(("%d tame%s attack %s" % [n, "" if n == 1 else "s", tn]) if n > 0 else "No tames close enough to attack")
	return n


## The wild creature closest to the middle of the screen within `r` metres.
func _aimed_creature(r: float) -> Creature:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return null
	var fwd := -cam.global_transform.basis.z
	var best: Creature = null
	var bs := 0.9
	for n in get_tree().get_nodes_in_group("creature"):
		var c := n as Creature
		if c == null or c.tamed or c.state == Creature.State.DEAD or c.global_position.distance_to(global_position) > r:
			continue
		var s := fwd.dot((c.global_position + Vector3.UP - cam.global_position).normalized())
		if s > bs:
			bs = s
			best = c
	return best


func creature_ability() -> bool:
	var c: Creature = riding if riding else _nearest_tame(15.0)
	if c == null:
		Events.say("No tame close enough to use an ability")
		return false
	var aim: Node3D = lock_target if lock_target and is_instance_valid(lock_target) else combat_target as Node3D
	if aim and (not is_instance_valid(aim) or not (aim is Creature) or aim.tamed or aim.global_position.distance_to(c.global_position) > 30.0):
		aim = null
	return c.use_ability(true, aim)


func leap(dir: Vector3, up: float, forward: float) -> void:
	dir.y = 0.0
	var t := 2.0 * up / GRAVITY
	leap_v = dir.normalized() * forward / maxf(t, 0.1)
	_leap_up = up


func lantern(t: float, col: Color) -> void:
	if _lantern == null:
		_lantern = OmniLight3D.new()
		_lantern.omni_range = 18.0
		_lantern.light_energy = 2.2
		_lantern.shadow_enabled = false
		_lantern.position = Vector3(0, 2.6, 0)
		add_child(_lantern)
	_lantern.light_color = col.lerp(Color(1.0, 0.9, 0.7), 0.5)
	_lantern.visible = true
	_lantern_t = t
	if _wisp == null or not is_instance_valid(_wisp):
		_wisp = preload("res://scripts/fx/ability_fx.gd").wisp(col)
		add_child(_wisp)
	_wisp.visible = true
	Sound.play("shimmer", global_position, 1.3, -6.0)


func add_dot(dps: float, t: float, kind: String, src: Node) -> void:
	dots.append({"dps": dps, "t": t, "kind": kind, "src": src})


var blocked := 0          # blows a shield took a share of (tests)


func _tick_m23(dt: float) -> void:
	if _lantern and _lantern.visible:
		_lantern_t -= dt
		var wt := Time.get_ticks_msec() * 0.001
		if _wisp and is_instance_valid(_wisp):
			_wisp.position = Vector3(0.7 + sin(wt * 1.3) * 0.15, 2.4 + sin(wt * 2.1) * 0.12, -0.3 + cos(wt * 1.1) * 0.15)
		if _lantern_t <= 0.0:
			_lantern.visible = false
			if _wisp and is_instance_valid(_wisp):
				_wisp.visible = false
	if GameState.senses.has("heartbeat"):
		_hb_t -= dt
		if _hb_t <= 0.0:
			_hb_t = 1.15
			Sound.play("heartbeat", null, 1.0, -9.0)
	if dots.is_empty():
		return
	var total := 0.0
	for i in range(dots.size() - 1, -1, -1):
		var dd: Dictionary = dots[i]
		total += float(dd["dps"]) * minf(dt, float(dd["t"])) * GameState.resist_mult({"burn": "ember", "poison": "gloom"}.get(str(dd["kind"]), "none"))
		dd["t"] = float(dd["t"]) - dt
		if float(dd["t"]) <= 0.0:
			dots.remove_at(i)
	_dot_acc += total
	if _dot_acc >= 1.0:
		var n := floorf(_dot_acc)
		_dot_acc -= n
		GameState.health -= n
		FX.damage_number(global_position + Vector3.UP * 2.3, n, "hurt")
		Events.stats_changed.emit()
		if GameState.health <= 0.0:
			dots.clear()
			_respawn()



# ------------------------------------------------------------------ M24 fast travel

var travels := 0          # tests


## Step through a waystone to another attuned one. Your mount and the tames
## following you come along. Not while a fight is on.
func fast_travel(id: String) -> bool:
	var w := GameData.waystone(id)
	if w.is_empty() or not GameState.waystones_known.has(id):
		return false
	var main := get_tree().current_scene
	if main and main.has_method("combat_intensity") and float(main.combat_intensity()) > 0.3:
		Events.say("You can't travel in the middle of a fight")
		return false
	var dest: Vector3 = w["pos"] + Vector3(3.0, 0, 3.0)
	dest.y = GameData.height(dest.x, dest.z) + 1.0
	var from := global_position
	var party: Array = []
	for t in GameState.tames:
		if is_instance_valid(t) and t != riding and t.state == Creature.State.FOLLOW and t.global_position.distance_to(from) < 40.0:
			party.append(t)
	FX.play("light_nova", from + Vector3.UP, 1.2)
	if main and main.get("streamer"):
		main.streamer.ensure_loaded(dest)
	if riding:
		riding.global_position = dest
		riding.velocity = Vector3.ZERO
	global_position = dest + (Vector3.UP * 1.9 * float(riding.def.get("size", 1.0)) if riding else Vector3.ZERO)
	velocity = Vector3.ZERO
	for k in party.size():
		var a := TAU * k / maxf(party.size(), 1.0)
		var tp := dest + Vector3(cos(a) * 4.0, 0, sin(a) * 4.0)
		tp.y = GameData.height(tp.x, tp.z) + 1.0
		party[k].global_position = tp
		party[k].velocity = Vector3.ZERO
	FX.play("light_nova", dest + Vector3.UP, 1.4)
	Sound.play("nova", dest, 1.2)
	Events.say("You step through the waystone to %s" % w["name"])
	travels += 1
	return true


## Co-op partners see the blow or the cast.
func _tell(what: String, within := 0.0, which := -1) -> void:
	var co := get_tree().get_first_node_in_group("coop")
	if co:
		co.send_act(what, within, which)
