extends Creature
## Late-game guild guardian. Each boss has its own data-driven attack list
## (data/creatures.json -> bosses.<id>.attacks). Every attack is telegraphed on
## the ground (red shapes) before it lands, so reading the floor and moving is
## the core skill. Attack types:
##   slam     circle under the target            charge   dash along a line
##   volley   projectiles onto several circles   nova     donut around the boss
##   hazard   lingering pools (damage + slow)    quake    chain of circles to target
##   pull     drag (or blast away) everyone      shield   absorb damage until broken
##   blink    teleport, then slam on landing
## Phases: 100-66 % phase 1, 66-33 % phase 2 (summons adds), <33 % enraged
## (faster, shorter cooldowns). An attack only unlocks at its "phase".
## Cannot be knocked out. Tamed creatures fight alongside you.

const KNOWN_ATTACKS := ["slam", "charge", "volley", "nova", "hazard", "quake", "pull", "shield", "blink"]
const DEFAULT_ATTACKS := [{"type": "slam", "cd": 6.0, "radius": 6.0}]

var arena_center := Vector3.ZERO
var phase := 1
var attacks: Array = []
var strikes: Array = []          # pending / lingering telegraphed hits
var shield_hp := 0.0
var _cds: Array = []             # per-attack cooldown left
var _next := 0                   # round-robin start, so every attack gets used
var _lock := 2.5                 # global pause between attacks
var _summoned_waves := 0
var _shield_mesh: MeshInstance3D
var _warn_mat: StandardMaterial3D


func setup(id: String, lvl: int, data: Dictionary = {}) -> void:
	super.setup(id, lvl, data)
	add_to_group("boss")
	max_hp = float(def.get("hp", 10000))
	hp = max_hp
	max_torpor = INF
	attacks = def.get("attacks", DEFAULT_ATTACKS)
	for a: Dictionary in attacks:
		_cds.append(float(a.get("cd", 8.0)) * randf_range(0.3, 0.7))
	_warn_mat = StandardMaterial3D.new()
	_warn_mat.albedo_color = Color(1, 0.15, 0.1, 0.35)
	_warn_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_warn_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_warn_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	label.font_size = 64


func display_name() -> String:
	var s := "%s  [Phase %d]" % [def.get("name", species_id), phase]
	return s + ("  (shielded)" if shield_hp > 0.0 else "")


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
	dt *= time_mult()
	if state == State.DEAD:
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
	_tick_strikes(dt)
	if stagger > 0.0:
		return       # guard broken: no new attacks (strikes already in the air still land)
	for i in _cds.size():
		_cds[i] -= dt * (1.5 if phase == 3 else 1.0)
	_lock -= dt
	if _lock <= 0.0 and target and is_instance_valid(target):
		for k in attacks.size():
			var i := (_next + k) % attacks.size()
			var a: Dictionary = attacks[i]
			if _cds[i] <= 0.0 and phase >= int(a.get("phase", 1)):
				perform(a)
				_cds[i] = float(a.get("cd", 8.0))
				_next = i + 1
				_lock = float(a.get("windup", 1.2)) + 0.9
				break


# ------------------------------------------------------------------ attacks

## Starts one attack (public so tests can drive each type).
const BOSS_ANIM := {"slam": "pound", "charge": "gore", "nova": "roar", "quake": "stomp", "volley": "breath",
	"hazard": "breath", "pull": "roar", "blink": "roar", "summon": "roar"}
var _pending_anim := ""


func perform(a: Dictionary) -> void:
	var tp := _target_pos()
	var me := Vector3(global_position.x, _floor_y(global_position), global_position.z)
	var w := float(a.get("windup", 1.2))
	var dmg := float(a.get("dmg", 1.0))
	var fx: String = a.get("fx", "boss_slam")
	# M23: the guardian's body plays a move pose through the telegraph and strikes when it lands.
	var anim: String = BOSS_ANIM.get(str(a.get("type", "slam")), "roar")
	if body:
		body.windup(w, anim)
		_pending_anim = anim
	match a.get("type", "slam"):
		"slam":
			_strike({"shape": "circle", "at": tp, "radius": float(a.get("radius", 6.0)) + (3.0 if phase == 3 else 0.0), "windup": w, "dmg": dmg, "fx": fx})
		"charge":
			var dir := (tp - me)
			dir.y = 0.0
			dir = dir.normalized() if dir.length() > 0.1 else -global_transform.basis.z
			var length := float(a.get("length", 30.0))
			var end := me + dir * length
			var off := end - arena_center
			off.y = 0.0
			if off.length() > GameData.ARENA_RADIUS - 4.0:   # stay inside the arena
				end = arena_center + off.normalized() * (GameData.ARENA_RADIUS - 4.0)
			end.y = _floor_y(end)
			_strike({"shape": "line", "at": me, "to": end, "width": float(a.get("width", 5.0)), "windup": w, "dmg": dmg, "fx": fx, "dash": true})
		"volley":
			var n := int(a.get("count", 5))
			for i in n:
				var spot := tp if i == 0 else tp + Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized() * randf_range(3.0, float(a.get("spread", 8.0)))
				spot.y = _floor_y(spot)
				_strike({"shape": "circle", "at": spot, "radius": float(a.get("radius", 3.5)), "windup": w + i * 0.12, "dmg": dmg, "fx": fx, "bolt": true})
		"nova":
			_strike({"shape": "ring", "at": me, "inner": float(a.get("inner", 8.0)), "radius": float(a.get("outer", 22.0)), "windup": w, "dmg": dmg, "fx": fx, "follow": true})
		"hazard":
			var n := int(a.get("count", 3))
			for i in n:
				var spot := tp if i == 0 else tp + Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized() * randf_range(5.0, 12.0)
				spot.y = _floor_y(spot)
				_strike({"shape": "circle", "at": spot, "radius": float(a.get("radius", 4.0)), "windup": w, "dmg": dmg, "fx": fx,
					"duration": float(a.get("duration", 8.0)), "slow": float(a.get("slow", 1.0)), "color": a.get("color", [0.5, 1.0, 0.2])})
		"quake":
			var n := int(a.get("count", 6))
			var dir := (tp - me)
			dir.y = 0.0
			var step := maxf(dir.length() / n, 3.0)
			dir = dir.normalized() if dir.length() > 0.1 else -global_transform.basis.z
			for i in n:
				var spot := me + dir * step * (i + 1)
				spot.y = _floor_y(spot)
				_strike({"shape": "circle", "at": spot, "radius": float(a.get("radius", 3.5)), "windup": w + i * 0.15, "dmg": dmg, "fx": fx})
		"pull":
			_strike({"shape": "circle", "at": me, "radius": float(a.get("radius", 30.0)), "windup": w, "dmg": dmg,
				"fx": fx, "pull": float(a.get("strength", 14.0)), "follow": true})
		"shield":
			shield_hp = max_hp * float(a.get("amount", 0.06))
			_show_shield(true)
			Events.say("%s raises a ward! Break it." % def["name"])
			_update_label()
		"blink":
			var p2 := Vector2(randf_range(-1, 1), randf_range(-1, 1)).normalized() * randf_range(14.0, 24.0)
			var dest := arena_center + Vector3(p2.x, 0, p2.y)
			dest.y = _floor_y(dest) + 1.0
			FX.play(fx, global_position + Vector3.UP * 2.0, 2.0)
			global_position = dest
			FX.play(fx, dest + Vector3.UP * 2.0, 2.0)
			var land := dest
			land.y -= 1.0
			_strike({"shape": "circle", "at": land, "radius": float(a.get("radius", 8.0)), "windup": w, "dmg": dmg, "fx": fx})


func _target_pos() -> Vector3:
	var p: Vector3 = target.global_position if target and is_instance_valid(target) else global_position
	p.y = _floor_y(p)
	return p


func _floor_y(p: Vector3) -> float:
	return GameData.height(p.x, p.z)


## Queues a telegraphed hit and draws its warning on the ground.
func _strike(s: Dictionary) -> void:
	s["timer"] = float(s["windup"])
	s["live"] = false
	var mi := MeshInstance3D.new()
	mi.top_level = true
	mi.material_override = _warn_mat
	match s["shape"]:
		"line":
			var a: Vector3 = s["at"]
			var b: Vector3 = s["to"]
			var bm := BoxMesh.new()
			bm.size = Vector3(float(s["width"]), 0.1, maxf(a.distance_to(b), 0.5))
			mi.mesh = bm
		"ring":
			var tm := TorusMesh.new()
			tm.inner_radius = float(s["inner"])
			tm.outer_radius = float(s["radius"])
			tm.rings = 48
			mi.mesh = tm
		_:
			var cm := CylinderMesh.new()
			cm.top_radius = 1.0
			cm.bottom_radius = 1.0
			cm.height = 0.1
			mi.mesh = cm
	add_child(mi)
	s["mesh"] = mi
	_place_mesh(s, 0.0)
	strikes.append(s)


func _place_mesh(s: Dictionary, grow: float) -> void:
	var mi: MeshInstance3D = s["mesh"]
	var at: Vector3 = s["at"]
	match s["shape"]:
		"line":
			var b: Vector3 = s["to"]
			var mid := (at + b) * 0.5 + Vector3.UP * 0.15
			mi.global_position = mid
			var flat := Vector3(b.x - at.x, 0, b.z - at.z)
			if flat.length() > 0.01:
				mi.global_rotation = Vector3(0, atan2(flat.x, flat.z), 0)
			mi.scale = Vector3(1, 1, maxf(grow, 0.05))
		"ring":
			mi.global_position = at + Vector3.UP * 0.15
			mi.scale = Vector3(1, 0.05, 1)
			mi.transparency = 1.0 - clampf(grow, 0.2, 1.0)
		_:
			var r := float(s["radius"])
			var g := r if s.get("live", false) else r * maxf(grow, 0.05)
			mi.global_position = at + Vector3.UP * 0.15
			mi.scale = Vector3(g, 1, g)


func _tick_strikes(dt: float) -> void:
	for s: Dictionary in strikes.duplicate():
		if s.get("follow", false):
			s["at"] = Vector3(global_position.x, _floor_y(global_position), global_position.z)
		if s["live"]:
			# Lingering hazard: damage + slow while standing in it.
			s["duration"] = float(s["duration"]) - dt
			for v in _victims():
				if _inside(s, v.global_position):
					v.take_damage(stat("damage") * float(s["dmg"]) * 0.25 * dt * (1.0 - GameState.set_bonus("poison_resist") if not v is Creature else 1.0), 0.0, self)
					if v.has_method("apply_status"):
						v.apply_status(float(s.get("slow", 0.0)))
			if float(s["duration"]) <= 0.0:
				_end_strike(s)
			continue
		s["timer"] = float(s["timer"]) - dt
		_place_mesh(s, 1.0 - clampf(float(s["timer"]) / maxf(float(s["windup"]), 0.01), 0.0, 1.0))
		if float(s["timer"]) <= 0.0:
			_land(s)


## The warning ends: deal damage, play FX, start lingering hazards.
func _land(s: Dictionary) -> void:
	var at: Vector3 = s["at"]
	if body and _pending_anim != "":
		body.strike(_pending_anim)
		_pending_anim = ""
	if s.get("bolt", false):
		FX.projectile(s["fx"], global_position + Vector3.UP * 4.0, at, 120.0)
	if s.get("dash", false):
		var b: Vector3 = s["to"]
		var tw := create_tween()
		tw.tween_property(self, "global_position", b + Vector3.UP, 0.35)
	FX.play(s["fx"], at, 2.0 if s["shape"] == "circle" else 3.0)
	for v in _victims():
		if not _inside(s, v.global_position):
			continue
		if s.has("pull"):
			var d: Vector3 = global_position - v.global_position
			d.y = 0.0
			if v.has_method("apply_status"):
				v.apply_status(0.0, d.normalized() * float(s["pull"]))
			if float(s["dmg"]) > 0.0:
				v.take_damage(stat("damage") * float(s["dmg"]), 0.0, self)
		else:
			v.take_damage(stat("damage") * float(s["dmg"]) * (0.8 if v is Creature else 1.0), 0.0, self)
	if float(s.get("duration", 0.0)) > 0.0:
		s["live"] = true
		var lm := StandardMaterial3D.new()
		var c: Array = s.get("color", [0.5, 1.0, 0.2])
		lm.albedo_color = Color(c[0], c[1], c[2], 0.45)
		lm.emission_enabled = true
		lm.emission = Color(c[0], c[1], c[2])
		lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		(s["mesh"] as MeshInstance3D).material_override = lm
		_place_mesh(s, 1.0)
	else:
		_end_strike(s)


func _end_strike(s: Dictionary) -> void:
	strikes.erase(s)
	var mi: MeshInstance3D = s["mesh"]
	if is_instance_valid(mi):
		mi.queue_free()


func _victims() -> Array:
	var out: Array = []
	var p := _player()
	if p:
		out.append(p)
	for t in GameState.tames:
		if is_instance_valid(t) and t != self:
			out.append(t)
	return out


func _inside(s: Dictionary, p: Vector3) -> bool:
	var at: Vector3 = s["at"]
	var d := Vector2(p.x - at.x, p.z - at.z).length()
	match s["shape"]:
		"ring":
			return d >= float(s["inner"]) and d <= float(s["radius"])
		"line":
			var b: Vector3 = s["to"]
			var a2 := Vector2(at.x, at.z)
			var b2 := Vector2(b.x, b.z)
			var p2 := Vector2(p.x, p.z)
			var cp := Geometry2D.get_closest_point_to_segment(p2, a2, b2)
			return p2.distance_to(cp) <= float(s["width"]) * 0.5
	return d <= float(s["radius"])


func _show_shield(on: bool) -> void:
	if _shield_mesh == null:
		_shield_mesh = MeshInstance3D.new()
		var sm := SphereMesh.new()
		var r := float(def.get("size", 6.0)) * 0.75
		sm.radius = r
		sm.height = r * 2.0
		_shield_mesh.mesh = sm
		var m := StandardMaterial3D.new()
		var acc: Array = def.get("accent", [0.5, 0.8, 1.0])
		m.albedo_color = Color(acc[0], acc[1], acc[2], 0.25)
		m.emission_enabled = true
		m.emission = Color(acc[0], acc[1], acc[2])
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shield_mesh.material_override = m
		_shield_mesh.position.y = r * 0.8
		add_child(_shield_mesh)
	_shield_mesh.visible = on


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
	if shield_hp > 0.0 and state != State.DEAD:
		var absorbed := minf(shield_hp, amount)
		shield_hp -= absorbed
		amount -= absorbed
		if shield_hp <= 0.0:
			_show_shield(false)
			Events.say("%s's ward shatters!" % def["name"])
			FX.play("hit", global_position + Vector3.UP * 3.0, 3.0)
			_update_label()
		if amount <= 0.0:
			body.flash(true)
			return
	super.take_damage(amount, 0.0, attacker)


func _die(attacker: Node) -> void:
	state = State.DEAD
	for s: Dictionary in strikes.duplicate():
		_end_strike(s)
	shield_hp = 0.0
	if _shield_mesh:
		_shield_mesh.visible = false
	_drop_loot()
	GameState.notify("boss", species_id)
	Events.boss_defeated.emit(species_id)
	Events.say("%s has been defeated!" % def["name"])
	FX.play("light_nova", global_position + Vector3.UP * 3.0, 6.0)
	var tw := create_tween()
	tw.tween_property(body, "scale", Vector3.ONE * 0.01, 2.0)
	tw.tween_callback(queue_free)


func _drop_loot() -> void:
	var first := not GameState.bosses_defeated.has(species_id)
	GameState.bosses_defeated[species_id] = int(GameState.bosses_defeated.get(species_id, 0)) + 1
	GameState.grant_artifact(species_id)
	GameState.earn_spell("guardian", species_id)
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
