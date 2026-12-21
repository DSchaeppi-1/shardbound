extends Creature
## Late-game guild guardian. Three phases:
##   100-66 %  telegraphed ground slams (a red ring warns you - get out!)
##    66-33 %  slams + summons waves of the guild's creatures
##    <33 %    enraged: faster, slams twice as often, shockwave rings
## Cannot be knocked out. Tamed creatures fight alongside you.

var arena_center := Vector3.ZERO
var phase := 1
var _slam_cd := 6.0
var _summoned_waves := 0
var _telegraph: MeshInstance3D
var _slam_pos := Vector3.ZERO
var _slam_timer := -1.0


func setup(id: String, lvl: int, data: Dictionary = {}) -> void:
	super.setup(id, lvl, data)
	add_to_group("boss")
	max_hp = float(def.get("hp", 10000))
	hp = max_hp
	max_torpor = INF
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1, 0.15, 0.1, 0.35)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var ring := CylinderMesh.new()
	ring.top_radius = 1.0; ring.bottom_radius = 1.0; ring.height = 0.1
	_telegraph = MeshInstance3D.new()
	_telegraph.mesh = ring
	_telegraph.material_override = mat
	_telegraph.visible = false
	_telegraph.top_level = true
	add_child(_telegraph)
	label.font_size = 64


func display_name() -> String:
	return "%s  [Phase %d]" % [def.get("name", species_id), phase]


func stat(s: String) -> float:
	var v := super.stat(s)
	if s == "speed" and phase == 3:
		v *= 1.4
	if s == "damage":
		v = float(def.get("damage", 100)) * (1.3 if phase == 3 else 1.0)
	return v


func _decide() -> void:
	var p := _player()
	if p == null:
		return
	if global_position.distance_to(arena_center) > 70.0:
		target = null
		_wander_goal = arena_center
		state = State.WANDER
		return
	state = State.CHASE
	# Pick the closest of player and tames as target.
	target = p
	var best := global_position.distance_to(p.global_position)
	for t in GameState.tames:
		if is_instance_valid(t) and t.global_position.distance_to(global_position) < best:
			best = t.global_position.distance_to(global_position)
			target = t


func _physics_process(dt: float) -> void:
	super._physics_process(dt)
	if state == State.DEAD:
		_telegraph.visible = false
		return
	var frac := hp / max_hp
	var new_phase := 1 if frac > 0.66 else (2 if frac > 0.33 else 3)
	if new_phase != phase:
		phase = new_phase
		Events.say("%s enters phase %d!" % [def["name"], phase])
		_update_label()
	if phase >= 2 and _summoned_waves < phase - 1:
		_summoned_waves += 1
		_summon_adds(2 + phase)
	_slam_cd -= dt
	if _slam_cd <= 0.0 and target and is_instance_valid(target) and _slam_timer < 0.0:
		_slam_cd = 3.5 if phase == 3 else 6.0
		_slam_pos = target.global_position
		_slam_timer = 1.4
		_telegraph.visible = true
	if _slam_timer >= 0.0:
		_slam_timer -= dt
		var r := 6.0 + (4.0 if phase == 3 else 0.0)
		var grow := 1.0 - clampf(_slam_timer / 1.4, 0.0, 1.0)
		_telegraph.global_position = _slam_pos + Vector3.UP * 0.15
		_telegraph.scale = Vector3(r * grow, 1, r * grow)
		if _slam_timer < 0.0:
			_telegraph.visible = false
			_do_slam(_slam_pos, r)


func _do_slam(at: Vector3, r: float) -> void:
	FX.play("boss_slam", at, 3.0)
	var p := _player()
	if p and Vector2(p.global_position.x - at.x, p.global_position.z - at.z).length() < r:
		p.take_damage(stat("damage"), 0.0, self)
	for t in GameState.tames:
		if is_instance_valid(t) and t.global_position.distance_to(at) < r:
			t.take_damage(stat("damage") * 0.8, 0.0, self)


func _summon_adds(n: int) -> void:
	var add_id: String = def.get("adds", "")
	if add_id == "" or not GameData.species.has(add_id):
		return
	Events.say("%s calls for aid!" % def["name"])
	for i in n:
		var c := Creature.new()
		c.setup(add_id, 30)
		get_parent().add_child(c)
		var a := randf() * TAU
		c.global_position = global_position + Vector3(cos(a) * 10, 2, sin(a) * 10)
		c.state = State.CHASE
		c.target = _player()


func take_damage(amount: float, _torpor_amount: float, attacker: Node) -> void:
	super.take_damage(amount, 0.0, attacker)


func _die(attacker: Node) -> void:
	state = State.DEAD
	_telegraph.visible = false
	_drop_loot()
	GameState.notify("boss", species_id)
	Events.boss_defeated.emit(species_id)
	Events.say("%s has been defeated!" % def["name"])
	FX.play("light_nova", global_position + Vector3.UP * 3.0, 6.0)
	var tw := create_tween()
	tw.tween_property(body, "scale", Vector3.ONE * 0.01, 2.0)
	tw.tween_callback(queue_free)


## Leaves a Guardian Cache rolled from data/loot.json; first kills drop the trophy.
func _drop_loot() -> void:
	var first := not GameState.bosses_defeated.has(species_id)
	GameState.bosses_defeated[species_id] = int(GameState.bosses_defeated.get(species_id, 0)) + 1
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var LootCache := preload("res://scripts/boss/loot_cache.gd")
	var cache: StaticBody3D = LootCache.new()
	var acc: Array = def.get("accent", [1.0, 0.85, 0.4])
	cache.setup(species_id, LootCache.roll(species_id, first, rng), Color(acc[0], acc[1], acc[2]))
	get_parent().add_child(cache)
	var at := global_position
	at.y = GameData.height(at.x, at.z)
	cache.global_position = at
	GameState.gain_xp(int(GameData.loot.get("first_kill_xp" if first else "repeat_xp", 2500)))
	if first and GameState.bosses_defeated.size() == 1:
		Events.say("Aethersteel unlocked: forge it and build with it!")
