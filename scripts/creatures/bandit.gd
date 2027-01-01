extends Creature
## M24 bandit: a humanoid fighter of the wilds. It is a Creature (so lock-on,
## tames, spells, damage numbers and the health bar all just work), with the
## procedural body kept hidden as the pose driver and a skinned human (the
## townsfolk's model, in bandit colours, weapon in hand) as what you see.
## Never knocked out or fed into friendship; but one who is beaten may give up and
## can be taken on for pay (parley), and Subdue wins them over outright. Then they
## are a companion like any tame: follow, guard, carry, fight. Stays near its camp (home) unless chasing, and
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
	look_seed = int(data.get("look_seed", randi() % 1000000))      # before the body is built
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
	rng.seed = look_seed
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
	if tamed and nickname != "":
		return "%s  Lv %d" % [nickname, level]
	return "%s  Lv %d" % [def.get("name", "Bandit"), level]


func _update_label() -> void:
	if tamed:
		super._update_label()
		return
	if label:
		label.text = display_name()
		label.modulate = Color(1.0, 0.45, 0.35)


# ------------------------------------------------------------------ giving up, changing sides

const NAMES := ["Bram", "Odda", "Wick", "Tamsel", "Corrie", "Hob", "Merrin", "Dask", "Ysolt", "Pell", "Garrick", "Nettie", "Rusk", "Jory", "Sable", "Fenn", "Orla", "Tuck", "Maud", "Brannic"]
const MOST := 3                    # sworn blades who will share one walker
const YIELD_AT := 0.22
var look_seed := 0
var resolve := 1.0                 # what Subdue wears down
var yielded := false               # on their knees, open to an offer
var _yield_t := 0.0
var _asked := false                # nobody gives up twice


func price() -> int:
	return 30 + level * 9


func parley() -> String:
	if not yielded:
		return ""
	return "Take on the %s for %d tallies" % [str(def.get("name", "bandit")).to_lower(), price()]


## E beside one who gave up.
func answer_parley() -> void:
	if not yielded:
		return
	if sworn_count() >= MOST:
		Events.say("\"You've swords enough already.\" Three will follow you, no more.")
	elif GameState.pay_coins(price()):
		Sound.play("coin", global_position)
		recruit()
	else:
		Events.say("They want %d tallies to change sides" % price())


static func sworn_count() -> int:
	return GameState.tames.filter(func(t: Variant) -> bool: return is_instance_valid(t) and (t as Node).is_in_group("bandit")).size()


func _give_up() -> void:
	_asked = true
	yielded = true
	_yield_t = 25.0
	state = State.WANDER
	target = null
	calm_t = 25.0
	root_t = 25.0
	if human and human.has_method("play"):
		human.play("crouch", 1.0, 0.15)
		human.set_process(false)
	Events.say("%s: \"Enough! Pay me and I'm yours. Or let me go.\" (E)" % def.get("name", "Bandit"))


func _get_up() -> void:
	yielded = false
	root_t = 0.0
	if human:
		human.set_process(true)
	state = State.FLEE
	target = _player()


## Changes sides: from now on a companion. True when they did.
func recruit() -> bool:
	if tamed or state == State.DEAD or role.get("king", false) or sworn_count() >= MOST:
		return false
	yielded = false
	root_t = 0.0
	if human:
		human.set_process(true)
	tamed = true
	state = State.FOLLOW
	target = null
	var taken: Array = GameState.tames.filter(func(t: Variant) -> bool: return is_instance_valid(t)).map(func(t: Creature) -> String: return t.nickname)
	for i in NAMES.size():                  # no two of the same name
		nickname = NAMES[(look_seed + i) % NAMES.size()]
		if not taken.has(nickname):
			break
	hp = max_hp
	var old := camp
	camp = null
	if old and is_instance_valid(old):
		old.crew.erase(self)
		old.member_died(self)              # one fewer to beat
	var main := get_tree().current_scene
	if main and main.get("spawner") and get_parent() != main.spawner:
		reparent(main.spawner)              # the camp may be put away; they are not part of it now
	if not GameState.tames.has(self):
		GameState.tames.append(self)
	FX.play("tame", global_position + Vector3.UP * 1.5, 1.0)
	Events.say("%s swears to you. G: stay or follow." % nickname)
	Events.creature_tamed.emit(self)
	GameState.gain_xp(50 + level * 10)
	_update_label()
	return true


## Subdue: the will goes before the body does.
func bend(by: float) -> void:
	resolve -= by
	if resolve <= 0.0:
		resolve = 1.0
		if not recruit() and sworn_count() >= MOST:
			_give_up()


func toggle_breeding() -> void:
	if tamed:
		Events.say("%s suggests you mind your own business." % nickname)


func to_save() -> Dictionary:
	var d := super.to_save()
	d["look_seed"] = look_seed
	return d


# ------------------------------------------------------------------ never tamed

func take_damage(amount: float, _torpor_amount: float, attacker: Node) -> void:
	super.take_damage(amount, 0.0, attacker)
	if not _asked and not tamed and not puppet and state != State.DEAD and hp < max_hp * YIELD_AT and not role.get("king", false):
		_asked = true
		if randf() < 0.45:
			_give_up()
	if role.get("king", false) and state != State.DEAD:
		_announce()
		_king_check()
	if state != State.DEAD and human and human.has_method("hurt") and amount >= 1.0:
		human.hurt(clampf(amount / maxf(max_hp, 1.0) * 4.0, 0.3, 1.0))
	if camp and is_instance_valid(camp) and attacker and attacker is Node3D:
		camp.alert(attacker)


func best_food() -> String:
	return super.best_food() if tamed else ""


func feed(item_id: String) -> bool:
	return super.feed(item_id) if tamed else false


func _knock_out() -> void:
	pass


# ------------------------------------------------------------------ behaviour

func _physics_process(dt: float) -> void:
	super._physics_process(dt)
	if state == State.DEAD:
		return
	_shot_cd = maxf(0.0, _shot_cd - dt)
	if yielded:
		_yield_t -= dt
		if _yield_t <= 0.0:
			_get_up()
		return
	if _aim_end > 0 and game_msec() >= _aim_end:
		_aim_end = 0
		_swung = false
		_loose_bolt()
	_time_swing()
	if human:
		var sp := Vector2(velocity.x, velocity.z).length()
		human.animate(dt, sp, is_on_floor(), velocity.y)


func _decide() -> void:
	if state == State.DEAD:
		return
	if tamed:
		super._decide()
		return
	if yielded:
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
			_aim_end = game_msec() + int(float(rg.get("windup", 0.9)) * 1000.0)
			_shot_cd = float(rg.get("cd", 2.6))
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
	var wv: WeakRef = weakref(target)      # held weakly: the target may be gone before the bolt lands
	get_tree().create_timer(t).timeout.connect(func() -> void:
		var victim: Node3D = wv.get_ref()
		if is_instance_valid(victim) and victim.global_position.distance_to(aimed) < 1.6:
			_land_move(victim, {"dmg": float(rg.get("dmg", 1.0))}))


func perform_move(id: String, victim: Node3D) -> bool:
	if human and human.has_method("swing") and not _swung:
		human.swing()
	_swung = false
	return super.perform_move(id, victim)


var _swung := false                # the swing for the wind-up under way has begun


## Start the swing so that the weapon lands just when the wind-up (or the aiming)
## is over: what you see is what you dodge.
func _time_swing() -> void:
	var end := _aim_end if _aim_end > 0 else _windup_end
	if human == null or not human.has_method("swing_to_land"):
		return
	if end <= 0:
		if _swung:                     # a heavy hit broke it off
			_swung = false
			human.stop_swing()
		return
	var left := (end - game_msec()) / 1000.0
	if not _swung and left <= maxf(human.moves.next_hit(), 0.16):
		_swung = true
		human.swing_to_land(maxf(left, 0.05))
	elif _swung:                       # uneven frames: stay in step with the blow
		human.moves.keep_time(left)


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
	if attacker is Player or (attacker is Creature and (attacker as Creature).tamed):
		GameState.gain_coins(400 if role.get("king", false) else randi_range(3, 7) + int(level * 0.7), "from %s" % def.get("name", "a bandit").to_lower())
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
	max_hp = float(def.get("hp", 100)) * (1.0 + k * float(level - 1)) * wild_rule("wild_health")


func stat(s: String) -> float:
	var v := super.stat(s)
	if s == "damage":
		var sc: Dictionary = GameData.bandit_cfg.get("scaling", {})
		v = float(def.get("damage", 10)) * (1.0 + float(sc.get("damage", 0.05)) * float(level - 1)) * wild_rule("wild_damage") * (Settings.rule("tame_damage") if tamed else 1.0)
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
