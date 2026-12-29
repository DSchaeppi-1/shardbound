class_name Creature
extends CharacterBody3D
## Wild or tamed creature. Survival-style taming loop:
##   1. Deal torpor (club, tranq crossbow, Seren's Slumber Wave) until it falls unconscious.
##   2. Feed it (E) - favourite food / kibble tame much faster.
##   3. Keep torpor up with narcoberries; if it wakes before 100 %, it is angry.
## Tamed creatures follow / stay / defend, can be ridden if rideable, and breed:
## pairs of opposite sex with breeding enabled (H) produce a baby whose stats
## inherit from either parent with a chance of mutation.

const CreatureBT := preload("res://scripts/creatures/creature_bt.gd")

enum State { WANDER, FLEE, CHASE, UNCONSCIOUS, FOLLOW, STAY, DEAD }

const STATS := ["hp", "damage", "speed", "carry"]
const MUTATION_CHANCE := 0.073
const GESTATION := 60.0
const MATURATION := 300.0
const MATE_COOLDOWN := 180.0

var species_id := ""
var def: Dictionary = {}
var level := 1
var points: Dictionary = {"hp": 0, "damage": 0, "speed": 0, "carry": 0}
var mutations := 0
var male := true
var color_shift := 0.0
var nickname := ""

var max_hp := 100.0
var hp := 100.0
var torpor := 0.0
var max_torpor := 100.0
var taming := 0.0
var taming_needed := 100.0

var tamed := false
var owner_name := ""
var state := State.WANDER
var maturity := 1.0                  # 0 baby .. 1 adult
var breeding_enabled := false
var mate_cooldown := 0.0
var gestation := -1.0
var pending_baby: Dictionary = {}
var rider: Node3D = null
var saddled := false
var mount_stamina := 100.0
var inventory: Dictionary = {}      # tame saddlebags: item_id -> count (resources only)
var food := 100.0                    # tame hunger meter
var max_food := 100.0
var _eat_check := 0.0
const TROUGH_RANGE := 30.0
const STARVE_DPS := 0.01             # fraction of max hp per second while starving

var target: Node3D = null
var _wander_goal := Vector3.ZERO
var _think := 0.0
var _call_cd := randf_range(5.0, 40.0)
var bt_player: Node = null
# Co-op: on clients, creatures are puppets of the host's (no AI, no hp of their own).
var puppet := false
var owner_peer := 0                 # co-op: peer id that owns this tame (0 = the local/host player)
var owner_node: Node3D = null       # host side: that peer's avatar
var owned_by_me := false            # client side: this puppet is my tame
var rider_avatar: Node3D = null     # host side: a co-op peer's avatar riding this tame
var net_id := 0
var net_goal := Vector3.INF
var net_yaw := 0.0           # LimboAI BTPlayer when the extension is installed
var _attack_cd := 0.0
var _windup_end := 0              # msec when the telegraphed strike lands (0 = none)
var windups := 0                  # tests
var whiffs := 0


## Attack tell: rear back with jaw parting and an eye glint, then strike.
## Bigger creatures wind up longer (0.38 s at size 1 .. ~0.7 s for giants).
func windup_time() -> float:
	return clampf(0.3 + float(def.get("size", 1.0)) * 0.08, 0.3, 0.75)


func start_windup() -> void:
	var wt := windup_time()
	_windup_end = Time.get_ticks_msec() + int(wt * 1000.0)
	windups += 1
	body.windup(wt)
	if body.head:
		FX.glint(body.head.global_position + Vector3.UP * 0.15 * float(def.get("size", 1.0)), Color(1.0, 0.9, 0.7), clampf(float(def.get("size", 1.0)), 0.6, 2.5))
var _hurt_flash := 0.0
var body: CreatureBody
var smooth_skin: Node = null          # smooth_body.gd when a baked skin fits this body
var label: Label3D
var _gravity := 20.0
var _air_speed := 0.0               # last vertical speed while airborne (landing squash)


static func roll_level(at: Vector3) -> int:
	var r := Vector2(at.x, at.z).length() / GameData.WORLD_RADIUS
	return randi_range(1, int(5 + r * 40.0))


func setup(id: String, lvl: int, data: Dictionary = {}) -> void:
	species_id = id
	def = GameData.species.get(id, GameData.bosses.get(id, {}))
	level = lvl
	male = randf() < 0.5
	if data.is_empty():
		for i in level - 1:
			var s: String = STATS[randi() % STATS.size()]
			points[s] += 1
	else:
		_apply_save(data)
	_recalc()
	hp = max_hp if data.is_empty() else float(data.get("hp", max_hp))
	_build()
	if element_touch != "":
		touch_element(element_touch, false)


func _recalc() -> void:
	max_hp = float(def.get("hp", 100)) * (1.0 + 0.05 * points["hp"]) * (1.0 + IMPRINT_BONUS * imprint)
	max_torpor = float(def.get("torpor", 100)) * (1.0 + 0.04 * (level - 1))
	taming_needed = 40.0 + level * 6.0


func stat(s: String) -> float:
	match s:
		"damage": return float(def.get("damage", 10)) * (1.0 + 0.05 * points["damage"]) * maxf(maturity, 0.3) * (1.0 + IMPRINT_BONUS * imprint)
		"speed": return float(def.get("speed", 6)) * (1.0 + 0.02 * points["speed"]) * (load_speed_mult() if not inventory.is_empty() else 1.0)
		"carry": return float(def.get("carry", 100)) * (1.0 + 0.05 * points["carry"])
	return max_hp


func _build() -> void:
	add_to_group("creature")
	collision_layer = 4
	collision_mask = 1 | 2 | 4
	var size := float(def.get("size", 1.0))
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.55 * size
	cap.height = maxf(1.6 * size, cap.radius * 2.0 + 0.1)
	cs.shape = cap
	cs.position.y = cap.height * 0.5
	add_child(cs)
	body = CreatureBody.new()
	var c: Array = def.get("color", [0.5, 0.5, 0.5])
	var a: Array = def.get("accent", [0.8, 0.8, 0.8])
	var col := Color(c[0], c[1], c[2])
	if color_shift != 0.0:
		col.h = fposmod(col.h + color_shift, 1.0)
	body.leg_mult = float(def.get("leg_scale", 1.0))
	body._carnivore = str(def.get("diet", "")) == "carnivore"
	body.fierce = preload("res://scripts/creatures/creature_body.gd").fierceness(def)
	body.night_eyes = str(def.get("active", "any")) == "night" and body.fierce > 0.3
	body.shape = def.get("shape", {})
	body.setup(def.get("body", "quad"), col, Color(a[0], a[1], a[2]), size)
	body.add_extras(def.get("extras", []))
	if color_shift == 0.0:
		body.apply_skin(def.get("skin", {}), size)   # bred colour mutations keep a plain coat
	if Settings.get_value("quality") >= 2:
		body.add_fur(fur_length())
	body.mutation_glow(mutations)
	add_child(body)
	# Art pass: one smooth skinned surface over the primitive body (baked per species).
	if str(Settings.get_value("character_model")) != "classic":
		smooth_skin = preload("res://scripts/creatures/smooth_body.gd").attach(body, species_id)
	label = Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 48
	label.pixel_size = 0.004
	label.visibility_range_end = float(preload("res://scripts/world/terrain_streamer.gd").lod().get("creature_label", 45.0))
	label.outline_size = 12
	label.no_depth_test = true
	label.position.y = 2.6 * size + 0.4
	add_child(label)
	_make_hp_bar(size)
	_apply_maturity_scale()
	_update_label()


func _apply_maturity_scale() -> void:
	var s := lerpf(0.35, 1.0, maturity)
	body.scale = Vector3.ONE * float(def.get("size", 1.0)) * s


## Fur shell length (m at size 1): `fur` in creatures.json (0 / absent = bare).
## M21: "active" in creatures.json - "day", "night" or "any" (default).
func active_now() -> bool:
	return Creature.awake(def, is_night())


static func awake(d: Dictionary, night: bool) -> bool:
	match str(d.get("active", "any")):
		"day": return not night
		"night": return night
	return true


## Flyer body plan, or any body with wings in its shape (dragons, wyverns).
func can_fly() -> bool:
	var shp: Dictionary = def.get("shape", {})
	return def.get("body", "") == "flyer" or float(shp.get("wings", 0.0)) > 0.0 or float(shp.get("wing_arms", 0.0)) > 0.0 or float(shp.get("insect_wings", 0.0)) > 0.0 or float(shp.get("hover", 0.0)) > 0.0


func fur_length() -> float:
	return float(def.get("fur", 0.0))


func display_name() -> String:
	var n: String = nickname if nickname != "" else str(def.get("name", species_id))
	if spirit_element != "":
		return "%s %s spirit Lv%d" % [GameData.mana_cfg.get("elements", {}).get(spirit_element, {}).get("name", spirit_element), n, level]
	if element_touch != "":
		n = "%s-touched %s" % [GameData.mana_cfg.get("elements", {}).get(element_touch, {}).get("name", element_touch), n]
	return "%s %s Lv%d" % [n, "M" if male else "F", level]


# ------------------------------------------------------------------ combat nameplate (M20)

var hp_bar: MeshInstance3D
var _bar_mat: ShaderMaterial
var _bar_t := 0.0                  # seconds the bar stays up after the last combat moment
var _bar_alpha := 0.0


func _make_hp_bar(size: float) -> void:
	hp_bar = MeshInstance3D.new()
	hp_bar.name = "HpBar"
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 0.13)
	hp_bar.mesh = q
	_bar_mat = ShaderMaterial.new()
	_bar_mat.shader = preload("res://assets/shaders/hp_bar.gdshader")
	if has_method("perform"):
		_bar_mat.set_shader_parameter("fill", Color(1.0, 0.72, 0.2))
	elif bool(Settings.get_value("colorblind")):
		_bar_mat.set_shader_parameter("fill", Settings.ui_color("health"))
	hp_bar.material_override = _bar_mat
	hp_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hp_bar.position.y = 2.6 * size + 0.15
	hp_bar.scale = Vector3.ONE * clampf(0.7 + size * 0.25, 0.8, 2.4)
	hp_bar.visible = false
	add_child(hp_bar)


## In combat with the player (their lock / combat target, or chasing them):
## show the bar; it fades 4 s after the fighting stops.
func _tick_hp_bar(dt: float) -> void:
	if hp_bar == null or tamed:
		if hp_bar:
			hp_bar.visible = false
		return
	var p := _player()
	var fighting := false
	if p:
		fighting = p.get("lock_target") == self or p.get("combat_target") == self or (state == State.CHASE and target == p)
		# Owner's layout: a small bar over nearby enemies, and over any hurt creature close by.
		var dist := p.global_position.distance_to(global_position)
		if not fighting and dist < 18.0 and state != State.UNCONSCIOUS:
			fighting = str(def.get("temperament", "")) == "aggressive" or hp < max_hp - 0.5
	if fighting:
		_bar_t = 4.0
	_bar_t = maxf(0.0, _bar_t - dt)
	_bar_alpha = move_toward(_bar_alpha, 1.0 if _bar_t > 0.0 else 0.0, dt * 3.0)
	hp_bar.visible = _bar_alpha > 0.01 and state != State.DEAD
	if hp_bar.visible:
		_bar_mat.set_shader_parameter("frac", clampf(hp / maxf(max_hp, 1.0), 0.0, 1.0))
		_bar_mat.set_shader_parameter("alpha", _bar_alpha)


func _update_label() -> void:
	var t := display_name()
	if state == State.UNCONSCIOUS:
		t += "\nUnconscious  Taming %d%%" % int(taming / taming_needed * 100.0)
	elif tamed:
		var tags: Array = []
		tags.append("Following" if state == State.FOLLOW else "Staying")
		if breeding_enabled: tags.append("Breeding")
		if maturity < 1.0: tags.append("Baby %d%%" % int(maturity * 100))
		if imprint > 0.0: tags.append("Imprint %d%%" % int(imprint * 100))
		if wants_care: tags.append("WANTS ATTENTION (E)")
		if gestation >= 0.0: tags.append("Pregnant")
		if saddled: tags.append("Saddled")
		if owned_by_me: tags.append("Yours")
		elif owner_peer != 0 and not puppet: tags.append("Ally's")
		if not inventory.is_empty(): tags.append("Load %.0f/%.0f" % [carry_weight(), carry_capacity()])
		if food <= 0.0: tags.append("STARVING")
		elif food < max_food * 0.25: tags.append("Hungry")
		t += "\n" + ", ".join(tags)
	label.text = t
	label.modulate = Settings.ui_color("friendly") if tamed else (Settings.ui_color("hostile") if def.get("temperament", "") == "aggressive" else Color.WHITE)


# ------------------------------------------------------------------ physics

func _physics_process(dt: float) -> void:
	if state == State.DEAD:
		return
	if puppet:
		if rider == null:
			_puppet_tick(dt)
		return
	if rider_avatar and is_instance_valid(rider_avatar):
		# A co-op peer rides this tame: they steer, we follow their avatar.
		global_position = rider_avatar.global_position - Vector3.UP * 1.9 * float(def.get("size", 1.0))
		rotation.y = rider_avatar.rotation.y
		return
	_attack_cd = maxf(0.0, _attack_cd - dt)
	_tick_spirit(dt)
	_tick_gift(dt)
	if state == State.DEAD:
		return
	if _hurt_flash > 0.0:
		_hurt_flash -= dt
		if _hurt_flash <= 0.0:
			body.flash(false)
	# Torpor decays; unconscious creatures wake when it hits zero.
	if torpor > 0.0:
		torpor = maxf(0.0, torpor - dt * max_torpor * 0.008)
	if state == State.UNCONSCIOUS:
		if torpor <= 0.0:
			_wake()
		_move(Vector3.ZERO, dt)
		body.animate(dt, 0.0, true, false)
		return
	if rider == null and _tick_reactions(dt):
		return
	_tick_breeding(dt)
	_tick_hunger(dt)
	if rider == null:
		regen_mount_stamina(dt)
	if state == State.DEAD:
		return
	if rider != null:
		return  # the rider drives movement (see player.gd)
	_think -= dt
	if _think <= 0.0:
		_think = randf_range(0.25, 0.5)
		_decide()
	var desired := _desired_velocity()
	_move(desired, dt)
	var flying: bool = can_fly() and desired.length() > stat("speed") * 0.6
	_update_body_pose()
	_tick_hp_bar(dt)
	_creature_steps(dt)
	body.animate(dt, clampf(Vector2(velocity.x, velocity.z).length() / maxf(stat("speed"), 0.1), 0.0, 1.0), false, flying)


## Feed the body its look target and the terrain slope under it.
func _update_body_pose() -> void:
	var p := _player()
	var look := Vector3.INF
	if target and is_instance_valid(target) and target.global_position.distance_to(global_position) < 25.0:
		look = target.global_position + Vector3.UP * 1.2
	elif p and p.global_position.distance_to(global_position) < 12.0 and not tamed:
		look = p.global_position + Vector3.UP * 1.4
	body.look_at_world = look
	body.aggressive = state == State.CHASE
	if idle_action != "" and not (state == State.WANDER or state == State.STAY):
		stop_idle_action()
	if idle_action == "sleep" and p and p.global_position.distance_to(global_position) < 3.0 and p.get("sprinting"):
		stop_idle_action()   # a running walker startles sleepers
	if tamed and state == State.STAY and not puppet:
		if idle_action == "":
			if randf() < (0.004 if is_night() else 0.0015):
				start_idle_action()
		else:
			_idle_left -= get_physics_process_delta_time()
			if _idle_left <= 0.0 or (idle_action == "sleep" and not is_night()):
				stop_idle_action()
	body.idle_pose = idle_action
	body.plant_feet = p != null and p.global_position.distance_to(global_position) < 50.0
	var size := float(def.get("size", 1.0))
	var reach := 0.9 * size
	var fwd := global_transform.basis.z.normalized() * reach
	var side := global_transform.basis.x.normalized() * reach * 0.6
	var x := global_position.x
	var z := global_position.z
	var hf := GameData.height(x + fwd.x, z + fwd.z) - GameData.height(x - fwd.x, z - fwd.z)
	var hs := GameData.height(x + side.x, z + side.z) - GameData.height(x - side.x, z - side.z)
	body.ground_pitch = clampf(-atan2(hf, reach * 2.0), -0.45, 0.45)
	body.ground_roll = clampf(atan2(hs, reach * 1.2), -0.3, 0.3)


func _move(desired: Vector3, dt: float) -> void:
	velocity.x = lerpf(velocity.x, desired.x, dt * 4.0)
	velocity.z = lerpf(velocity.z, desired.z, dt * 4.0)
	if is_on_floor() and _air_speed < -4.0:
		body.land(-_air_speed)
	_air_speed = 0.0 if is_on_floor() else velocity.y
	if is_on_floor():
		velocity.y = -1.0
	else:
		velocity.y -= _gravity * dt
	var flat := Vector3(velocity.x, 0, velocity.z)
	if flat.length() > 0.3:
		var yaw := atan2(flat.x, flat.z)
		rotation.y = lerp_angle(rotation.y, yaw, dt * 6.0)
	move_and_slide()
	# Safety net: never fall through unloaded terrain.
	var gy := GameData.height(global_position.x, global_position.z)
	if global_position.y < gy - 2.0:
		global_position.y = gy + 0.5
		velocity.y = 0.0


func _player() -> Node3D:
	# Tames owned by a co-op peer treat that peer's avatar as "their" player.
	if owner_node and is_instance_valid(owner_node):
		return owner_node
	return get_tree().get_first_node_in_group("player") as Node3D


## One think step: run this creature's behaviour tree (data/behaviours.json).
func _decide() -> void:
	if CreatureBT.limbo_available():
		var want := CreatureBT.tree_for(self)
		if bt_player == null or bt_player.get_meta("tree") != want:
			if bt_player:
				bt_player.queue_free()
			bt_player = CreatureBT.make_player(want)
			bt_player.call("set_scene_root_hint", get_tree().current_scene if get_tree().current_scene else self)
			add_child(bt_player)
		bt_player.call("update", 0.4)
	else:
		CreatureBT.tick(self)


var _step_t := 0.0
var _print_side := 1.0
var heavy_steps := 0              # footfalls that shook the camera (tests)
var steps_taken := 0


## Heavy footfalls for size >= 1.4 creatures moving within 35 m of the player.
func _creature_steps(dt: float, on_floor: int = -1) -> void:
	var size := float(def.get("size", 1.0))
	var grounded: bool = is_on_floor() if on_floor < 0 else on_floor == 1
	if size < 1.4 or not grounded or can_fly():
		return
	var spd := Vector2(velocity.x, velocity.z).length()
	if spd < 1.0:
		return
	var p := _player()
	if p == null or p.global_position.distance_to(global_position) > 35.0:
		return
	_step_t -= dt
	if _step_t <= 0.0:
		_step_t = clampf(4.0 * size / spd, 0.3, 1.2)
		steps_taken += 1
		var surf := GameData.surface_at(global_position.x, global_position.z, global_position.y)
		Sound.play("step_" + surf, global_position, clampf(1.2 / sqrt(size), 0.4, 1.0), -6.0 + size * 1.5)
		if size >= 2.0:
			# Heavy footfalls shake the camera of a nearby walker.
			var pd: float = p.global_position.distance_to(global_position)
			if pd < 25.0:
				FX.add_shake(clampf((size - 1.5) * 0.035 * (1.0 - pd / 25.0), 0.0, 0.2))
				heavy_steps += 1
		FX.puff(global_position, GameData.ground_color(global_position.x, global_position.z), size * 0.8, surf == "water")
		if FX.soft_ground(global_position.x, global_position.z, surf):
			_print_side = -_print_side
			FX.footprint(global_position, rotation.y, _print_side, size * 0.9)


## Puppet: glide toward the host's pose and animate; nothing else.
func _puppet_tick(dt: float) -> void:
	if _hurt_flash > 0.0:
		_hurt_flash -= dt
		if _hurt_flash <= 0.0:
			body.flash(false)
	if net_goal == Vector3.INF:
		return
	var before := global_position
	global_position = global_position.lerp(net_goal, clampf(dt * 10.0, 0.0, 1.0))
	rotation.y = lerp_angle(rotation.y, net_yaw, clampf(dt * 8.0, 0.0, 1.0))
	var spd := (global_position - before).length() / maxf(dt, 0.001)
	body.animate(dt, clampf(spd / maxf(stat("speed"), 0.1), 0.0, 1.0), state == State.UNCONSCIOUS, false)


## Puppet death (host said so): dissolve and go.
func puppet_die() -> void:
	state = State.DEAD
	body.dissolve(0.9)
	var tw := create_tween()
	tw.tween_interval(0.95)
	tw.tween_callback(queue_free)


# ------------------------------------------------------------------ behaviour-tree leaves
# Conditions and actions used by data/behaviours.json. All return bool.

func bt_in_state(s) -> bool:
	return state == State.get(str(s), -1)


func bt_set_state(s) -> bool:
	state = State.get(str(s), State.WANDER)
	return true


func bt_no_target(_a = null) -> bool:
	return target == null


func bt_target_invalid(r) -> bool:
	return target == null or not is_instance_valid(target) or target.get("state") == State.DEAD \
		or global_position.distance_to(target.global_position) > float(r)


func bt_drop_target(_a = null) -> bool:
	target = null
	return true


func _player_dist() -> float:
	var p := _player()
	return global_position.distance_to(p.global_position) if p else 9999.0


func bt_player_within(r) -> bool:
	return _player_dist() < float(r)


func bt_player_beyond(r) -> bool:
	return _player_dist() > float(r)


func bt_flee_player(_a = null) -> bool:
	state = State.FLEE
	target = _player()
	return true


func bt_chase_player(_a = null) -> bool:
	state = State.CHASE
	target = _player()
	Sound.call_for(self, "aggro")
	return true


func bt_adopt_owner_foe(r) -> bool:
	var p := _player()
	if p == null:
		return false
	var pt = p.get("combat_target")
	if pt and is_instance_valid(pt) and pt != self and pt.global_position.distance_to(global_position) < float(r):
		target = pt
		return true
	return false


func bt_wander(r) -> bool:
	if _idle_left > 0.0:
		_idle_left -= 0.4                      # think ticks are ~0.4 s
		if idle_action == "sleep" and not is_night():
			_idle_left = 0.0                   # dawn wakes them
		if _idle_left > 0.0:
			_wander_goal = global_position     # stand (or lie) still
			return true
		idle_action = ""
	if _wander_goal == Vector3.ZERO or global_position.distance_to(_wander_goal) < 2.0 or randf() < 0.03:
		if _wander_goal != Vector3.ZERO and randf() < 0.55 and start_idle_action():
			return true
		var rr := float(r)
		_wander_goal = global_position + Vector3(randf_range(-rr, rr), 0, randf_range(-rr, rr))
	return true


# ------------------------------------------------------------------ idle life

var idle_action := ""        # graze / sniff / sleep while wandering or staying
var _idle_left := 0.0


static func is_night() -> bool:
	var ml := Engine.get_main_loop() as SceneTree
	var main: Node = ml.current_scene if ml else null
	if main == null or main.get("time_of_day") == null:
		return false
	var t: float = main.time_of_day
	return t < 0.2 or t > 0.8


## Pick something to do while standing: herbivores graze, everyone sniffs
## the ground; at night the calmer creatures lie down until dawn.
func start_idle_action(force: String = "") -> bool:
	if can_fly() and not is_on_floor():
		return false
	var a := force
	if a == "":
		var calm: bool = str(def.get("temperament", "")) != "aggressive" or tamed
		var off_hours := not tamed and not active_now()      # nocturnal by day, diurnal by night
		if off_hours and randf() < 0.85 or is_night() and calm and str(def.get("active", "any")) != "night" and randf() < 0.7:
			a = "sleep"
		elif str(def.get("diet", "")) == "herbivore" and randf() < 0.65:
			a = "graze"
		else:
			a = "sniff"
	idle_action = a
	_idle_left = randf_range(60.0, 140.0) if a == "sleep" else randf_range(3.0, 8.0)
	_wander_goal = global_position
	return true


## Woken by a hit, a chase, a command: back on its feet.
func stop_idle_action() -> void:
	idle_action = ""
	_idle_left = 0.0


## Wild creatures within earshot vocalise every 8-20 s.
func bt_idle_call(r) -> bool:
	_call_cd -= 0.4
	if _call_cd <= 0.0 and _player_dist() < float(r):
		_call_cd = randf_range(20.0, 50.0)   # in think ticks (~0.4 s)
		Sound.call_for(self)
	return true


func _desired_velocity() -> Vector3:
	var spd := stat("speed")
	var p := _player()
	match state:
		State.WANDER:
			return _toward(_wander_goal, spd * 0.3, 1.5)
		State.FLEE:
			if target and is_instance_valid(target):
				var away := (global_position - target.global_position)
				away.y = 0
				return away.normalized() * spd
		State.CHASE:
			return _attack_or_chase(spd)
		State.FOLLOW:
			if target:
				return _attack_or_chase(spd)
			if p:
				var dist := global_position.distance_to(p.global_position)
				var keep := 3.0 + float(def.get("size", 1.0)) * 2.0
				if dist > 60.0:
					global_position = p.global_position + Vector3(randf_range(-3, 3), 1.0, randf_range(-3, 3))
				return _toward(p.global_position, spd * (1.0 if dist > keep * 3.0 else 0.6), keep)
		State.STAY:
			if target:
				return _attack_or_chase(spd)
			if guard_post != Vector3.INF and global_position.distance_to(guard_post) > 2.0:
				return _toward(guard_post, spd * 0.6, 1.0)
	return Vector3.ZERO


func _toward(goal: Vector3, spd: float, stop: float) -> Vector3:
	var dir := goal - global_position
	dir.y = 0
	if dir.length() < stop:
		return Vector3.ZERO
	var step := _nav_step(goal)
	if step != Vector3.INF:
		dir = step - global_position
		dir.y = 0
		if dir.length() < 0.05:
			return Vector3.ZERO
	return dir.normalized() * spd


## Next navmesh waypoint toward goal (Recast via NavigationServer3D), or INF to
## steer straight. Flyers ignore the navmesh while airborne.
var nav_path := PackedVector3Array()
var _nav_i := 0
var _nav_goal := Vector3.INF
var _repath := 0.0

func _nav_step(goal: Vector3) -> Vector3:
	var nav := get_tree().get_first_node_in_group("nav_manager")
	if nav == null or can_fly() and not is_on_floor():
		return Vector3.INF
	_repath -= get_physics_process_delta_time()
	if _repath <= 0.0 or _nav_goal.distance_to(goal) > 3.0:
		_repath = randf_range(0.6, 1.0)
		_nav_goal = goal
		nav_path = nav.path(global_position, goal)
		_nav_i = 1
	if nav_path.size() < 2:
		return Vector3.INF
	while _nav_i < nav_path.size() - 1 and Vector2(nav_path[_nav_i].x - global_position.x, nav_path[_nav_i].z - global_position.z).length() < 1.2:
		_nav_i += 1
	return nav_path[mini(_nav_i, nav_path.size() - 1)]


func _attack_or_chase(spd: float) -> Vector3:
	if target == null or not is_instance_valid(target):
		return Vector3.ZERO
	var reach := 1.8 + float(def.get("size", 1.0)) * 1.2
	var d := global_position.distance_to(target.global_position)
	if _windup_end > 0:
		# Mid wind-up: hold still, then strike - it only lands if the target is
		# still in reach, so stepping back or a timed roll avoids it.
		if Time.get_ticks_msec() >= _windup_end:
			_windup_end = 0
			_attack_cd = 1.4
			if d <= reach * 1.2 and target.has_method("take_damage"):
				body.bite()
				var dmg := stat("damage")
				var rp := _player()
				if tamed and rp and float(rp.get("rally_t")) > 0.0:
					dmg *= float(rp.rally_boost)   # Scent of the Pack
				target.take_damage(dmg, 0.0, self)
			else:
				body.bite()
				whiffs += 1
		return Vector3.ZERO
	if d <= reach:
		if _attack_cd <= 0.0 and target.has_method("take_damage"):
			start_windup()
		return Vector3.ZERO
	return _toward(target.global_position, spd, reach * 0.8)


# ------------------------------------------------------------------ combat

# ------------------------------------------------------------------ hit reactions

static var _hit_cfg: Dictionary = {}
var stagger := 0.0                 # seconds left of a heavy-hit stagger (no AI, no attacks)
var knock := Vector3.ZERO          # knockback velocity, decays during the stagger
var staggers := 0                  # counters (tests)
var armour_breaks := 0
var _poise := 0.0                  # boss: damage taken in the current poise window
var _poise_t := 0.0
var _break_cd := 0.0


static func hit_cfg() -> Dictionary:
	if _hit_cfg.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/hit_reactions.json"))
		_hit_cfg = d if d is Dictionary else {"heavy_frac": 0.12, "heavy_min": 25.0, "stagger_time": 0.45, "knockback": 7.0,
			"boss_poise_frac": 0.06, "boss_poise_window": 4.0, "boss_stagger_time": 1.1, "boss_break_cooldown": 8.0}
	return _hit_cfg


func is_boss() -> bool:
	return has_method("perform")


## Flinch on every hit; stagger + knockback on heavy hits. Bosses shrug off
## single hits but their armour breaks (sparks, long stagger) once enough
## damage lands in a short window.
func _react(amount: float, attacker: Node) -> void:
	if amount < 1.0 or state == State.DEAD:
		return
	var cfg := hit_cfg()
	body.flinch(clampf(amount / maxf(max_hp, 1.0) * 5.0, 0.25, 1.0))
	var away := Vector3.ZERO
	if attacker is Node3D:
		away = global_position - (attacker as Node3D).global_position
		away.y = 0.0
		away = away.normalized() if away.length() > 0.01 else Vector3.ZERO
	var size := float(def.get("size", 1.0))
	_impact_fx(away, size)
	if is_boss():
		if _poise_t <= 0.0:
			_poise = 0.0
		_poise_t = float(cfg["boss_poise_window"])
		_poise += amount
		if _poise >= max_hp * float(cfg["boss_poise_frac"]) and _break_cd <= 0.0:
			_poise = 0.0
			_break_cd = float(cfg["boss_break_cooldown"])
			stagger = float(cfg["boss_stagger_time"])
			knock = Vector3.ZERO
			armour_breaks += 1
			staggers += 1
			var at := global_position + Vector3.UP * size * 1.4 - away * size * 0.6
			FX.sparks(at, -away if away != Vector3.ZERO else Vector3.UP, size * 0.8)
			FX.add_shake(0.35)
			Sound.play("land", at, 0.6, 2.0)
			Events.say("%s's guard breaks!" % def.get("name", "The guardian"))
		return
	if amount >= max_hp * float(cfg["heavy_frac"]) or amount >= float(cfg["heavy_min"]):
		stagger = float(cfg["stagger_time"])
		_windup_end = 0          # a heavy hit interrupts the wind-up
		body.windup_t = 0.0
		knock = away * float(cfg["knockback"]) / sqrt(maxf(size, 0.5))
		staggers += 1


## What a hit knocks off this creature: chitin sparks (insects), feather
## puffs (flyers), scale chips in its own colour (the rest); `hit_fx` in
## creatures.json overrides. No gore. Rate-limited to ~6 a second.
func hit_material() -> String:
	if def.has("hit_fx"):
		return str(def["hit_fx"])
	match str(def.get("body", "quad")):
		"insect": return "sparks"
		"flyer": return "feathers"
	return "scales"


var _impact_ms := 0


func _impact_fx(away: Vector3, size: float) -> void:
	var now := Time.get_ticks_msec()
	if now - _impact_ms < 160:
		return
	_impact_ms = now
	var at := global_position + Vector3.UP * size * 0.8 - away * size * 0.4
	var col: Color = body.skin_color() if body else Color(0.5, 0.5, 0.5)
	match hit_material():
		"sparks":
			FX.sparks(at, -away if away != Vector3.ZERO else Vector3.UP, clampf(size * 0.35, 0.3, 1.0))
		"feathers":
			FX.debris(at, "feathers", clampf(size * 0.6, 0.4, 2.0), 0.0, col.lightened(0.25))
		"dust":
			FX.debris(at, "chips", clampf(size * 0.5, 0.4, 2.0), 0.0, Color(0.6, 0.58, 0.54))
		_:
			FX.debris(at, "chips", clampf(size * 0.45, 0.4, 2.0), 0.0, col)


# ------------------------------------------------------------------ spirits

var spirit_element := ""            # non-empty: a summoned elemental spirit
var element_touch := ""             # bred beside a full ley spring: carries that element
var spirit_life := 0.0


## Turn this creature into a summoned spirit ally: tamed to the player, glowing
## in its element's colour, never saved, fades after `life` seconds.
func make_spirit(el: String, life: float) -> void:
	spirit_element = el
	spirit_life = life
	tamed = true
	state = State.FOLLOW
	add_to_group("spirit")
	var col := GameData.element_color(el)
	body.glow_color = col
	for m in [body._mat, body._accent]:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = 0.9
		m.albedo_color = m.albedo_color.lerp(col, 0.45)
	var aura := OmniLight3D.new()
	aura.light_color = col
	aura.light_energy = 1.2
	aura.omni_range = 5.0 * float(def.get("size", 1.0))
	aura.position.y = 1.2
	add_child(aura)
	_update_label()


## Element-touched: a faint glow of its element and extra strength.
func touch_element(el: String, from_birth: bool = true) -> void:
	element_touch = el
	if from_birth:
		for k in ["damage", "hp"]:
			if points.has(k):
				points[k] += 3
		_recalc()
		hp = max_hp
	var col := GameData.element_color(el)
	body.glow_color = col * 0.5
	body._mat.emission_enabled = true
	body._mat.emission = col * 0.5
	body._mat.emission_energy_multiplier = 0.35
	_update_label()


# ------------------------------------------------------------------ elemental gifts

const GIFT_COOLDOWN := 8.0
var _gift_cd := 3.0
var gifts_used := 0


## Element-touched tames (and summoned spirits) unleash their element in a fight:
## Verdance heals the pack, Gloom drains its foe, Ember bursts in flame around
## it, Aether pulses a stunning shock. Fires every GIFT_COOLDOWN seconds.
func _tick_gift(dt: float) -> void:
	var el := element_touch if element_touch != "" else spirit_element
	if el == "" or not tamed or state == State.DEAD:
		return
	_gift_cd -= dt
	if _gift_cd > 0.0 or target == null or not is_instance_valid(target) or not (target is Creature):
		return
	if global_position.distance_to(target.global_position) > 10.0:
		return
	use_gift(el)


func use_gift(el: String) -> void:
	_gift_cd = GIFT_COOLDOWN
	gifts_used += 1
	var gpow := stat("damage")
	match el:
		"verdance":
			for t in GameState.tames + [self]:
				if is_instance_valid(t) and t.global_position.distance_to(global_position) < 12.0:
					t.hp = minf(t.max_hp, t.hp + t.max_hp * 0.15)
			FX.play("nature_nova", global_position + Vector3.UP, 1.5)
		"gloom":
			if target is Creature:
				target.take_damage(gpow * 1.5, 0.0, self)
				hp = minf(max_hp, hp + gpow)
			FX.play("shadow_bolt", target.global_position + Vector3.UP, 1.2)
		"ember":
			for n in get_tree().get_nodes_in_group("creature"):
				if n != self and not n.tamed and n.global_position.distance_to(global_position) < 6.0:
					n.take_damage(gpow * 2.0, 0.0, self)
			FX.play("meteor", global_position + Vector3.UP * 0.5, 1.2)
			FX.scorch(global_position, Color(1, 0.45, 0.15), 3.0)
		_:
			for n in get_tree().get_nodes_in_group("creature"):
				if n != self and not n.tamed and n.global_position.distance_to(global_position) < 8.0:
					n.take_damage(gpow, 0.0, self)
					n.stagger = maxf(n.stagger, 1.0)
			FX.play("mind_nova", global_position + Vector3.UP, 1.4)
	body.bite()


func _tick_spirit(dt: float) -> void:
	if spirit_element == "" or state == State.DEAD:
		return
	spirit_life -= dt
	if spirit_life <= 0.0:
		Events.say("Your %s returns to the land" % display_name())
		state = State.DEAD
		var tw := create_tween()
		body.dissolve(1.2)
		tw.tween_interval(1.25)
		tw.tween_callback(queue_free)


func _tick_reactions(dt: float) -> bool:
	_poise_t = maxf(0.0, _poise_t - dt)
	_break_cd = maxf(0.0, _break_cd - dt)
	if stagger <= 0.0:
		return false
	stagger -= dt
	knock = knock.move_toward(Vector3.ZERO, dt * 14.0)
	_move(knock, dt)
	body.animate(dt, 0.0, false, false)
	return true


func take_damage(amount: float, torpor_amount: float, attacker: Node) -> void:
	if state == State.DEAD:
		return
	stop_idle_action()
	if puppet:
		# The host owns this creature: forward the hit, show the number locally.
		var coop: Node = get_meta("coop") if has_meta("coop") else get_tree().get_first_node_in_group("coop")
		if coop and is_instance_valid(coop):
			coop.send_hit(net_id, amount, torpor_amount)
		body.flash(true)
		_hurt_flash = 0.12
		if amount >= 1.0:
			body.flinch(clampf(amount / maxf(max_hp, 1.0) * 5.0, 0.25, 1.0))   # visual only; the host staggers
		FX.damage_number(global_position + Vector3.UP * (2.0 * float(def.get("size", 1.0)) + 0.6), amount if amount >= 0.5 else torpor_amount, "deal" if amount >= 0.5 else "torpor")
		return
	var dealt := minf(amount, maxf(hp, 0.0))   # numbers show real damage, not overkill
	hp -= amount
	torpor += torpor_amount
	body.flash(true)
	_hurt_flash = 0.12
	var top := global_position + Vector3.UP * (2.0 * float(def.get("size", 1.0)) + 0.6)
	if amount >= 0.5:
		FX.damage_number(top, dealt, "crit" if amount >= max_hp * 0.2 else "deal")
	elif torpor_amount >= 0.5:
		FX.damage_number(top, torpor_amount, "torpor")
	if attacker and attacker.is_in_group("player") and amount >= 1.0:
		FX.hit_stop(40 + int(clampf(amount, 0.0, 60.0)))
	if hp <= 0.0:
		_die(attacker)
		return
	_react(amount, attacker)
	if torpor >= max_torpor and state != State.UNCONSCIOUS and not tamed:
		_knock_out()
		return
	if state == State.UNCONSCIOUS:
		return
	if tamed:
		if attacker and attacker != _player() and attacker != self:
			target = attacker
		return
	var temper: String = def.get("temperament", "passive")
	if temper in ["passive", "skittish"] and float(def.get("damage", 0)) < 15.0:
		state = State.FLEE
	else:
		state = State.CHASE
	target = attacker as Node3D
	_update_label()


func _knock_out() -> void:
	state = State.UNCONSCIOUS
	velocity = Vector3.ZERO
	Events.say("%s is unconscious - feed it to tame (E)" % display_name())
	_update_label()


func _wake() -> void:
	state = State.CHASE if def.get("temperament", "") != "passive" else State.FLEE
	target = _player()
	taming = 0.0
	Events.say("%s woke up!" % display_name())
	_update_label()


func _die(attacker: Node) -> void:
	state = State.DEAD
	var coop := get_tree().get_first_node_in_group("coop") if is_inside_tree() else null
	if coop and net_id != 0 and not puppet:
		coop.send_died(net_id)
	var by_player: bool = attacker != null and (attacker.is_in_group("player") or (attacker is Creature and attacker.tamed))
	if by_player and not tamed:
		for item in def.get("harvest", {}):
			GameState.add_item(item, int(def["harvest"][item]) + level / 10, true)
		GameState.gain_xp(10 + level * 4)
		GameState.notify("slay", species_id)
		Events.say("Defeated %s" % display_name())
	Events.creature_killed.emit(species_id, by_player)
	if tamed:
		GameState.tames.erase(self)
		Events.say("Your %s has died." % display_name())
	FX.play("hit", global_position + Vector3.UP, 1.5)
	_topple(attacker)
	var tw := create_tween()
	tw.tween_interval(0.3)
	tw.tween_callback(func() -> void: body.dissolve(0.6))
	tw.tween_interval(0.65)
	tw.tween_callback(queue_free)


var toppled := 0.0                 # roll the body fell with (tests)


## Death: keel over onto the side away from the killer, sliding a little with
## the blow and settling with a small bounce; flyers drop to the ground.
func _topple(attacker: Node) -> void:
	var away := Vector3.ZERO
	if attacker is Node3D and is_instance_valid(attacker):
		away = global_position - (attacker as Node3D).global_position
		away.y = 0.0
	if away.length() < 0.01:
		away = global_transform.basis.x
	away = away.normalized()
	var right := global_transform.basis.x.normalized()
	var side := -1.0 if away.dot(right) >= 0.0 else 1.0   # +x hit side -> roll that way
	toppled = side * PI * 0.47
	var size := float(def.get("size", 1.0))
	var tw := body.create_tween()
	tw.tween_property(body, "rotation:z", toppled, 0.28).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.parallel().tween_property(body, "position", body.position + to_local(global_position + away * 0.5 * size) + Vector3.DOWN * 0.15 * size, 0.28)
	tw.tween_property(body, "rotation:z", toppled * 0.93, 0.08).set_ease(Tween.EASE_OUT)
	tw.tween_property(body, "rotation:z", toppled, 0.1).set_ease(Tween.EASE_IN)
	var ground := GameData.height(global_position.x, global_position.z)
	if global_position.y > ground + 1.0:
		var fall := create_tween()
		fall.tween_property(self, "global_position:y", ground, 0.3).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	Sound.play("land", global_position, clampf(1.0 / sqrt(size), 0.4, 1.2), -2.0 + size)


# ------------------------------------------------------------------ taming

## Player interacts: feed while unconscious, otherwise command a tame.
## Taming points one food item is worth for this creature (favourite x2,
## kibble x3, wrong diet x0.25, Riftwalker taming bonus).
func taming_value(item_id: String) -> float:
	var it: Dictionary = GameData.items.get(item_id, {})
	var mult := 1.0
	if item_id == def.get("favorite_food", ""):
		mult = 2.0
	mult *= float(it.get("taming_mult", 1.0))
	mult *= GameState.walker_bonus("taming")
	var diet: String = def.get("diet", "herbivore")
	var meat := item_id.contains("meat")
	if (diet == "carnivore") != meat and item_id != "kibble" and item_id != def.get("favorite_food", ""):
		mult *= 0.25
	return float(it.get("food", 5)) * mult


func feed(item_id: String) -> bool:
	if state != State.UNCONSCIOUS:
		return false
	var it: Dictionary = GameData.items.get(item_id, {})
	if it.get("type", "") != "food":
		return false
	if not GameState.remove_item(item_id):
		return false
	if puppet:
		# Co-op client: our food, the host's creature. The host tames it for us.
		var coop: Node = get_meta("coop") if has_meta("coop") else get_tree().get_first_node_in_group("coop")
		if coop and is_instance_valid(coop):
			coop.send_feed(net_id, float(it["torpor"]) if it.has("torpor") else 0.0, 0.0 if it.has("torpor") else taming_value(item_id))
		FX.play("tame", global_position + Vector3.UP * 2.0, 0.6)
		return true
	if it.has("torpor"):
		torpor = minf(max_torpor, torpor + float(it["torpor"]))
		Events.say("Torpor restored")
		_update_label()
		return true
	taming += taming_value(item_id)
	FX.play("tame", global_position + Vector3.UP * 2.0, 0.6)
	if taming >= taming_needed:
		_become_tamed()
	_update_label()
	return true


func best_food() -> String:
	var fav: String = def.get("favorite_food", "")
	for c in ["kibble", fav, "prime_meat", "raw_meat", "cooked_meat", "berries", "mushroom", "nectar"]:
		if c != "" and GameState.count(c) > 0:
			return c
	return ""


func _become_tamed() -> void:
	tamed = true
	state = State.FOLLOW
	torpor = 0.0
	target = null
	# Taming bonus levels, survival-genre style.
	var bonus := int(level * 0.3)
	for i in bonus:
		points[STATS[randi() % STATS.size()]] += 1
	level += bonus
	_recalc()
	hp = max_hp
	if not GameState.tames.has(self):
		GameState.tames.append(self)
	Events.say("Tamed %s!" % display_name())
	Events.creature_tamed.emit(self)
	GameState.gain_xp(50 + level * 10)
	GameState.notify("tame", species_id)
	_update_label()


## Host side: a co-op peer finished taming this creature.
func become_tamed_by_peer(peer: int, avatar: Node3D) -> void:
	tamed = true
	state = State.FOLLOW
	torpor = 0.0
	target = null
	owner_peer = peer
	owner_node = avatar
	var cp := _coop()
	owner_name = str(cp.peer_names.get(peer, "")) if cp else ""
	var bonus := int(level * 0.3)
	for i in bonus:
		points[STATS[randi() % STATS.size()]] += 1
	level += bonus
	_recalc()
	hp = max_hp
	Events.say("A fellow Riftwalker tamed %s" % display_name())
	_update_label()


func _coop() -> Node:
	return get_meta("coop") if has_meta("coop") else get_tree().get_first_node_in_group("coop")


func toggle_follow() -> void:
	if not tamed:
		return
	if puppet:
		if owned_by_me and _coop():
			_coop().send_command(net_id, "follow")
		return
	state = State.STAY if state == State.FOLLOW else State.FOLLOW
	if state == State.STAY:
		guard_post = global_position
	_update_label()


# ------------------------------------------------------------------ guarding

const GUARD_RADIUS := 18.0
var guard_post := Vector3.INF      # where a Stay tame stands watch


func _is_hostile(c: Node) -> bool:
	var cr := c as Creature
	if cr == null or cr == self or cr.tamed or cr.state == State.DEAD or cr.state == State.UNCONSCIOUS:
		return false
	return cr.state == State.CHASE or cr.has_meta("raider") or cr.has_meta("incursion") or cr.has_meta("night_hunter")


## Stay tames guard their post: engage hostiles that come within GUARD_RADIUS
## of it, never chase further than 1.6x that, then walk back.
func bt_guard_post(r) -> bool:
	if state != State.STAY:
		return false
	if guard_post == Vector3.INF:
		guard_post = global_position
	var radius := float(r) if r != null else GUARD_RADIUS
	if target and is_instance_valid(target) and target.global_position.distance_to(guard_post) > radius * 1.6:
		target = null
	if target == null:
		var best: Node3D = null
		var bd := radius
		for n in get_tree().get_nodes_in_group("creature"):
			if _is_hostile(n):
				var d: float = (n as Node3D).global_position.distance_to(guard_post)
				if d < bd:
					bd = d
					best = n
		target = best
	return target != null


func toggle_breeding() -> void:
	if not tamed:
		return
	breeding_enabled = not breeding_enabled
	Events.say("%s breeding %s" % [display_name(), "ON" if breeding_enabled else "OFF"])
	_update_label()


# ------------------------------------------------------------------ hunger

## Tames get hungry (bigger = faster), eat from a feeding trough in range when
## below 60 %, and lose health while starving.
func _tick_hunger(dt: float) -> void:
	if not tamed:
		return
	var drain := float(def.get("food_drain", 0.12)) * float(def.get("size", 1.0))
	if maturity < 1.0:
		drain *= 1.5   # growing babies eat more
	var was := food
	food = maxf(0.0, food - drain * dt)
	if (was >= max_food * 0.25) != (food >= max_food * 0.25) or (was > 0.0) != (food > 0.0):
		_update_label()
	_eat_check -= dt
	if _eat_check <= 0.0:
		_eat_check = 2.0
		while food < max_food * 0.6 and eat_from_trough():
			pass
	if food <= 0.0:
		hp -= max_hp * STARVE_DPS * dt
		if hp <= 0.0:
			Events.say("%s starved!" % display_name())
			_die(null)


func eat_from_trough() -> bool:
	for t in get_tree().get_nodes_in_group("feeding_trough"):
		if not is_instance_valid(t) or t.global_position.distance_to(global_position) > TROUGH_RANGE:
			continue
		var v: float = t.take_food_for(def.get("diet", "herbivore"), def.get("favorite_food", ""))
		if v > 0.0:
			food = minf(max_food, food + v)
			_update_label()
			return true
	return false


# ------------------------------------------------------------------ riding

func saddle_item() -> String:
	return "saddle_" + species_id


func max_mount_stamina() -> float:
	return float(def.get("stamina", 80.0 + float(def.get("size", 1.0)) * 40.0)) * (1.0 + 0.02 * points["speed"])


## Rider input: returns false (and nothing is spent) when the mount is too tired.
func use_mount_stamina(amount: float) -> bool:
	if mount_stamina < amount:
		return false
	mount_stamina -= amount
	return true


func regen_mount_stamina(dt: float) -> void:
	mount_stamina = minf(max_mount_stamina(), mount_stamina + dt * 10.0)


# ------------------------------------------------------------------ inventory

static func item_weight(id: String) -> float:
	return float(GameData.items.get(id, {}).get("weight", 0.5))


func carry_weight() -> float:
	var w := 0.0
	for id in inventory:
		w += item_weight(id) * int(inventory[id])
	return w


func carry_capacity() -> float:
	return stat("carry") * maxf(maturity, 0.25)


## V: move the player's resources into the tame until its carry weight is full.
func load_from_player() -> int:
	if not tamed:
		return 0
	var moved := 0
	for id: String in GameState.inventory.keys():
		if GameData.items.get(id, {}).get("type", "") != "resource":
			continue
		var w := item_weight(id)
		var room := int(floor((carry_capacity() - carry_weight()) / maxf(w, 0.001)))
		var n := mini(GameState.count(id), room)
		if n > 0 and GameState.remove_item(id, n):
			inventory[id] = int(inventory.get(id, 0)) + n
			moved += n
	Events.say("%s carries %.0f / %.0f" % [display_name(), carry_weight(), carry_capacity()] + ("" if moved > 0 else " - nothing loaded"))
	_update_label()
	return moved


## U: take everything back.
func unload_to_player() -> int:
	var moved := 0
	for id: String in inventory.keys():
		GameState.add_item(id, int(inventory[id]), true)
		moved += int(inventory[id])
	inventory.clear()
	Events.say("Unloaded %d items from %s" % [moved, display_name()])
	_update_label()
	return moved


## Overloaded tames slow down (half speed when full).
func load_speed_mult() -> float:
	var cap := carry_capacity()
	return 1.0 if cap <= 0.0 else lerpf(1.0, 0.5, clampf(carry_weight() / cap, 0.0, 1.0))


# ------------------------------------------------------------------ breeding

# ------------------------------------------------------------------ imprinting

const IMPRINT_BONUS := 0.3          # +30 % hp and damage at full imprint
const IMPRINT_STEP := 0.2
const CARE_INTERVAL := 90.0         # seconds between a baby's requests for attention
var imprint := 0.0                  # 0..1, raised by caring for the baby
var wants_care := false
var _care_t := CARE_INTERVAL


## E on a baby that wants attention: cuddle it - imprint +20 %.
func give_care() -> bool:
	if not wants_care or maturity >= 1.0:
		return false
	wants_care = false
	_care_t = CARE_INTERVAL
	imprint = minf(1.0, imprint + IMPRINT_STEP)
	var old := max_hp
	_recalc()
	hp = minf(max_hp, hp + (max_hp - old))
	FX.play("heart", global_position + Vector3.UP * 1.5, 0.8)
	Events.say("You care for %s - imprint %d%%" % [display_name(), int(imprint * 100.0)])
	_update_label()
	return true


func _tick_breeding(dt: float) -> void:
	if not tamed:
		return
	if maturity < 1.0 and not wants_care and imprint < 1.0:
		_care_t -= dt
		if _care_t <= 0.0:
			wants_care = true
			_update_label()
	if maturity < 1.0:
		maturity = minf(1.0, maturity + dt / MATURATION * GameState.walker_bonus("breeding_speed"))
		_apply_maturity_scale()
		if int(maturity * 100.0) % 5 == 0:
			_update_label()
	mate_cooldown = maxf(0.0, mate_cooldown - dt)
	if gestation >= 0.0:
		gestation -= dt * GameState.walker_bonus("breeding_speed")
		if gestation <= 0.0:
			gestation = -1.0
			_give_birth()
		return
	if male or not breeding_enabled or mate_cooldown > 0.0 or maturity < 1.0:
		return
	for other in GameState.tames:
		if not is_instance_valid(other) or other == self:
			continue
		var o := other as Creature
		if o.species_id == species_id and o.male and o.breeding_enabled and o.maturity >= 1.0 \
				and o.mate_cooldown <= 0.0 and o.global_position.distance_to(global_position) < 12.0:
			pending_baby = Creature.inherit(self, o)
			gestation = GESTATION
			mate_cooldown = MATE_COOLDOWN
			o.mate_cooldown = MATE_COOLDOWN
			FX.play("heart", global_position + Vector3.UP * 2.5, 0.8)
			Events.say("%s is expecting!" % display_name())
			_update_label()
			return


static func inherit(mother: Creature, father: Creature) -> Dictionary:
	var pts := {}
	for s in STATS:
		var hi: int = maxi(mother.points[s], father.points[s])
		var lo: int = mini(mother.points[s], father.points[s])
		pts[s] = hi if randf() < 0.55 else lo
	var muts := mother.mutations + father.mutations
	var shift := mother.color_shift if randf() < 0.5 else father.color_shift
	var mutated := false
	if randf() < MUTATION_CHANCE:
		pts[STATS[randi() % STATS.size()]] += 2
		muts += 1
		shift += randf_range(-0.15, 0.15)
		mutated = true
	var lvl := 1
	for s in STATS:
		lvl += int(pts[s])
	return {"species": mother.species_id, "points": pts, "mutations": muts, "color_shift": shift,
		"level": lvl, "mutated": mutated}


func _give_birth() -> void:
	var data := pending_baby
	pending_baby = {}
	var baby := Creature.new()
	baby.setup(data["species"], int(data["level"]), {"points": data["points"], "mutations": data["mutations"],
		"color_shift": data["color_shift"], "tamed": true, "maturity": 0.0, "male": randf() < 0.5})
	get_parent().add_child(baby)
	baby.global_position = global_position + Vector3(1.5, 0.5, 0)
	GameState.tames.append(baby)
	for ls in get_tree().get_nodes_in_group("ley_spring"):
		if ls.charge >= 1.0 and ls.global_position.distance_to(global_position) < 30.0:
			ls.charge = 0.0
			baby.touch_element(ls.element)
			Events.say("The %s pours into the newborn: it is %s-touched!" % [ls.display_name(), GameData.mana_cfg.get("elements", {}).get(ls.element, {}).get("name", ls.element)])
			break
	FX.play("heart", baby.global_position + Vector3.UP, 1.0)
	Events.say("A baby %s was born%s!" % [baby.display_name(), " - MUTATION!" if data["mutated"] else ""])
	Events.creature_born.emit(baby)
	GameState.notify("breed", species_id)
	GameState.gain_xp(100)
	_update_label()


# ------------------------------------------------------------------ save

func to_save() -> Dictionary:
	return {"species": species_id, "level": level, "points": points, "mutations": mutations,
		"color_shift": color_shift, "male": male, "nickname": nickname, "hp": hp, "tamed": tamed,
		"maturity": maturity, "owner_name": owner_name, "food": food, "saddled": saddled, "mount_stamina": mount_stamina, "inventory": inventory, "state": state, "breeding": breeding_enabled,
		"element_touch": element_touch, "imprint": imprint, "guard_post": [guard_post.x, guard_post.y, guard_post.z] if guard_post != Vector3.INF else [], "pos": [global_position.x, global_position.y, global_position.z]}


func _apply_save(d: Dictionary) -> void:
	for s in STATS:
		points[s] = int(d.get("points", {}).get(s, 0))
	mutations = int(d.get("mutations", 0))
	color_shift = float(d.get("color_shift", 0.0))
	male = bool(d.get("male", male))
	nickname = d.get("nickname", "")
	tamed = bool(d.get("tamed", false))
	maturity = float(d.get("maturity", 1.0))
	food = float(d.get("food", max_food))
	owner_name = str(d.get("owner_name", ""))
	saddled = bool(d.get("saddled", false))
	mount_stamina = float(d.get("mount_stamina", max_mount_stamina()))
	for k in d.get("inventory", {}):
		inventory[k] = int(d["inventory"][k])
	breeding_enabled = bool(d.get("breeding", false))
	element_touch = str(d.get("element_touch", ""))
	imprint = float(d.get("imprint", 0.0))
	var gp: Array = d.get("guard_post", [])
	if gp.size() == 3:
		guard_post = Vector3(gp[0], gp[1], gp[2])
	if tamed:
		state = State.STAY if int(d.get("state", State.FOLLOW)) == State.STAY else State.FOLLOW
