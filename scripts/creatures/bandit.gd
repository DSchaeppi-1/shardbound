extends Creature
## M24 bandit: a humanoid fighter of the wilds. It is a Creature (so lock-on,
## tames, spells, damage numbers and the health bar all just work), with the
## procedural body kept hidden as the pose driver and a skinned human (the
## townsfolk's model, in bandit colours, weapon in hand) as what you see.
## Never tamed or knocked out. Stays near its camp (home) unless chasing, and
## gives up the chase past the leash. Archers shoot telegraphed bolts.

var human: Node3D = null
var home := Vector3.ZERO
var camp: Node = null                 # bandit_camps.gd site record holder (alerts the crew)
var role: Dictionary = {}
var bolts_shot := 0                   # tests
var _shot_cd := 1.5
var _aim_at := Vector3.INF
var _aim_end := 0
var _wander_t := 0.0


func setup(id: String, lvl: int, data: Dictionary = {}) -> void:
	super.setup(id, lvl, data)
	role = GameData.bandit_cfg.get("roles", {}).get(id, {})
	add_to_group("bandit")
	max_torpor = INF


func _build() -> void:
	super._build()
	body.visible = false                  # pose driver only
	if smooth_skin and is_instance_valid(smooth_skin):
		smooth_skin.visible = false
	var looks: Dictionary = GameData.bandit_cfg.get("looks", {}).get(str(GameData.bandit_cfg.get("roles", {}).get(species_id, {}).get("look", "rough")), {})
	var rng := RandomNumberGenerator.new()
	rng.seed = get_instance_id()
	var SB := preload("res://scripts/player/skinned_body.gd")
	var lk: Dictionary = SB.random_look(rng.randi())
	var tun: Array = looks.get("tunic", ["#5a3a24"])
	var pan: Array = looks.get("pants", ["#2a2420"])
	lk["tunic"] = str(tun[rng.randi() % tun.size()])
	lk["pants"] = str(pan[rng.randi() % pan.size()])
	human = SB.create(lk)
	add_child(human)
	human.build(Color.html(lk["tunic"]))
	human.scale = Vector3.ONE * float(def.get("size", 1.0)) * float(lk.get("h", 1.0))
	var held := str(GameData.bandit_cfg.get("roles", {}).get(species_id, {}).get("held", ""))
	if held != "" and human.has_method("set_held"):
		human.set_held(held)
	label.position.y = 2.15 * float(def.get("size", 1.0)) + 0.3


func display_name() -> String:
	return "%s  Lv %d" % [def.get("name", "Bandit"), level]


func _update_label() -> void:
	if label:
		label.text = display_name()
		label.modulate = Color(1.0, 0.45, 0.35)


# ------------------------------------------------------------------ never tamed

func take_damage(amount: float, _torpor_amount: float, attacker: Node) -> void:
	super.take_damage(amount, 0.0, attacker)
	if role.get("king", false) and state != State.DEAD:
		_announce()
		_king_check()
	if state != State.DEAD and human and human.has_method("hurt") and amount >= 1.0:
		human.hurt(clampf(amount / maxf(max_hp, 1.0) * 4.0, 0.3, 1.0))
	if camp and is_instance_valid(camp) and attacker and attacker is Node3D:
		camp.alert(attacker)


func best_food() -> String:
	return ""


func feed(_item_id: String) -> bool:
	return false


func _knock_out() -> void:
	pass


# ------------------------------------------------------------------ behaviour

func _physics_process(dt: float) -> void:
	super._physics_process(dt)
	if state == State.DEAD:
		return
	_shot_cd = maxf(0.0, _shot_cd - dt)
	if _aim_end > 0 and Time.get_ticks_msec() >= _aim_end:
		_aim_end = 0
		_loose_bolt()
	if human:
		var sp := Vector2(velocity.x, velocity.z).length()
		human.animate(dt, sp, is_on_floor(), velocity.y)


func _decide() -> void:
	if state == State.DEAD:
		return
	var p := _player()
	var leash := float(GameData.bandit_cfg.get("leash", 46.0))
	var aggro := float(GameData.bandit_cfg.get("aggro", 22.0))
	if state == State.CHASE:
		var lost: bool = target == null or not is_instance_valid(target) or target.get("state") == State.DEAD
		if lost or (global_position.distance_to(home) > leash and global_position.distance_to(target.global_position) > 10.0):
			state = State.WANDER
			target = null
			_wander_goal = home
		return
	if p and _player_dist() < aggro and calm_t <= 0.0:
		state = State.CHASE
		target = p
		if role.get("king", false):
			_announce()
		if camp and is_instance_valid(camp):
			camp.alert(p)
		return
	# Loiter round the camp.
	state = State.WANDER
	_wander_t -= 0.4
	if _wander_t <= 0.0 or _wander_goal == Vector3.ZERO:
		_wander_t = randf_range(4.0, 9.0)
		_wander_goal = home + Vector3(randf_range(-7.0, 7.0), 0, randf_range(-7.0, 7.0))


## Archers hold range and shoot; everyone else fights with their moves.
func _attack_or_chase(spd: float) -> Vector3:
	var rg: Dictionary = role.get("ranged", {})
	if rg.is_empty() or target == null or not is_instance_valid(target):
		return super._attack_or_chase(spd)
	var d := global_position.distance_to(target.global_position)
	_face(target.global_position)
	if _aim_end > 0:
		return Vector3.ZERO
	if d < 5.0:
		return super._attack_or_chase(spd)          # too close: kick
	if d <= float(rg.get("range", 24.0)):
		if _shot_cd <= 0.0:
			_aim_at = target.global_position
			_aim_end = Time.get_ticks_msec() + int(float(rg.get("windup", 0.9)) * 1000.0)
			_shot_cd = float(rg.get("cd", 2.6))
			if human and human.has_method("cast"):
				human.cast()
			FX.glint(global_position + Vector3.UP * 1.6, Color(1.0, 0.8, 0.5), 0.8)
		return Vector3.ZERO
	return _toward(target.global_position, spd, float(rg.get("range", 24.0)) * 0.8)


## The bolt flies at where the target stood when the archer took aim: step
## aside during the tell and it misses.
func _loose_bolt() -> void:
	if target == null or not is_instance_valid(target) or _aim_at == Vector3.INF:
		return
	var rg: Dictionary = role.get("ranged", {})
	var from := global_position + Vector3.UP * 1.5
	var to := _aim_at + Vector3.UP * 1.2
	bolts_shot += 1
	FX.projectile("light_bolt", from, to, float(rg.get("speed", 38.0)))
	Sound.play("hit", from, 1.6, -6.0)
	var t := from.distance_to(to) / float(rg.get("speed", 38.0))
	var aimed := _aim_at
	var mark: WeakRef = weakref(target)     # either of us may be gone when the bolt lands
	get_tree().create_timer(t).timeout.connect(func() -> void:
		var victim = mark.get_ref()
		if victim and victim.global_position.distance_to(aimed) < 1.6:
			_land_move(victim, {"dmg": float(rg.get("dmg", 1.0))}))


func perform_move(id: String, victim: Node3D) -> bool:
	if human and human.has_method("swing"):
		human.swing()
	return super.perform_move(id, victim)


func _die(attacker: Node) -> void:
	if role.get("king", false):
		var hud := get_tree().get_first_node_in_group("hud")
		if hud:
			hud.boss = null
			if hud.get("boss_box"):
				hud.boss_box.visible = false
			if hud.has_method("boss_title_hide"):
				hud.boss_title_hide()
		Events.say("The Bandit King has fallen! His hoard is unguarded.")
		Sound.play("sting_boss", global_position, 1.3)
		FX.add_shake(0.6)
	if human and human.has_method("play"):
		human.set_process(false)
		human.play("death", 1.0, 0.1)
	super._die(attacker)
	if camp and is_instance_valid(camp):
		camp.member_died(self)



# ------------------------------------------------------------------ the Bandit King

var king_phase := 0            # 0, 1 = called the guards (60 %), 2 = berserk (30 %)
var berserk := false
var announced := false


## M24 balance: bandits are levelled foes - health and damage grow with level
## (bandits.json "scaling", tuned with tools/bandit_balance.py), not with
## randomly rolled points.
func _recalc() -> void:
	super._recalc()
	var sc: Dictionary = GameData.bandit_cfg.get("scaling", {})
	var r: Dictionary = GameData.bandit_cfg.get("roles", {}).get(species_id, {})
	var k := float(r.get("scale_hp", sc.get("hp", 0.05)))
	max_hp = float(def.get("hp", 100)) * (1.0 + k * float(level - 1))


func stat(s: String) -> float:
	var v := super.stat(s)
	if s == "damage":
		var sc: Dictionary = GameData.bandit_cfg.get("scaling", {})
		v = float(def.get("damage", 10)) * (1.0 + float(sc.get("damage", 0.05)) * float(level - 1))
	if berserk:
		if s == "speed":
			v *= 1.35
		elif s == "damage":
			v *= 1.25
	return v


## The fight begins: the boss bar and title card.
func _announce() -> void:
	if announced:
		return
	announced = true
	Events.boss_spawned.emit(self)
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("boss_title"):
		hud.boss_title(str(def.get("name", "The Bandit King")), "Lord of the wild roads")
	Sound.play("sting_boss", global_position, 1.1, -2.0)


func _king_check() -> void:
	var f := hp / maxf(max_hp, 1.0)
	if king_phase == 0 and f < 0.6:
		king_phase = 1
		_ability_cd = 0.0
		use_ability(false, target)            # War Cry
		if camp and is_instance_valid(camp) and camp.mgr.has_method("call_guards"):
			camp.mgr.call_guards(camp)
		Events.say("%s: \"To me! Guards!\"" % def.get("name", "The King"))
	elif king_phase == 1 and f < 0.3:
		king_phase = 2
		berserk = true
		FX.spell_aura(self, Color(1.0, 0.2, 0.1), 2.5, 1.6)
		FX.add_shake(0.4)
		Events.say("%s flies into a rage!" % def.get("name", "The King"))
