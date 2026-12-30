extends Node3D
## City life and its defence. Citizens (Riftwalker rigs in plain robes) walk
## the street grid of city districts around the player and flee from wild
## creatures. Every so often an incursion - a pack of the district's beasts -
## comes for them: clear it for guild reputation and XP; every citizen who
## falls costs reputation. Tuning in data/citizens.json.

const RIG := preload("res://scripts/player/riftwalker_body.gd")

var player: Node3D
var spawner: Node
var cfg: Dictionary = {}
var citizens: Array = []
var incursion: Array = []          # live raiders of the current incursion
var incursion_guild: Dictionary = {}
var incursions_cleared := 0
var citizens_lost := 0
var _incursion_t := 0.0
var _rng := RandomNumberGenerator.new()
var radius_override := 0.0          # >0: spawn radius (screenshot tour)
var _spawn_cd := 0.0


func _ready() -> void:
	name = "Citizens"
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/citizens.json"))
	cfg = d if d is Dictionary else {}
	_incursion_t = float(cfg.get("incursion", {}).get("first_delay", 180.0))
	_rng.randomize()


var last_usec := 0      # cost of the last frame's update (bench)


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	tick(dt)
	last_usec = Time.get_ticks_usec() - t0


func city_here() -> Dictionary:
	if player == null or not is_instance_valid(player) or player.get("in_undercroft"):
		return {}
	var g := GameData.guild_at(player.global_position.x, player.global_position.z)
	return g if not g.is_empty() and str(g["biome"]) == "city" else {}


func tick(dt: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	var g := city_here()
	var radius := float(cfg.get("radius", 90.0))
	# Despawn far / dead citizens, top up the crowd while in a city.
	for c in citizens.duplicate():
		if not is_instance_valid(c) or c.global_position.distance_to(player.global_position) > radius * 1.3:
			if is_instance_valid(c):
				c.queue_free()
			citizens.erase(c)
	_spawn_cd -= dt
	if not g.is_empty() and _spawn_cd <= 0.0 and citizens.size() < int(cfg.get("max", 10)):
		_spawn_cd = 0.15          # one rig per few frames: building one is ~70 nodes
		for tries in 3:
			var n0 := citizens.size()
			_spawn_citizen()
			if citizens.size() > n0:
				break
	for c in citizens:
		_walk(c, dt)
	_tick_wardens(dt, g)
	_tick_incursion(dt, g)


# ------------------------------------------------------------------ citizens

func _spawn_citizen() -> void:
	var radius := radius_override if radius_override > 0.0 else float(cfg.get("radius", 90.0))
	var pp := player.global_position
	var along_z := _rng.randf() < 0.5
	var line := (floorf((pp.x if along_z else pp.z) / 64.0) + float(_rng.randi_range(-1, 1))) * 64.0 + 3.0
	var t := (pp.z if along_z else pp.x) + _rng.randf_range(-radius * 0.8, radius * 0.8)
	var pos := Vector3(line, 0, t) if along_z else Vector3(t, 0, line)
	if pos.distance_to(pp) < 12.0 or not GameData.fluid_at(pos.x, pos.z).is_empty():
		return
	var g := GameData.guild_at(pos.x, pos.z)
	if g.is_empty() or str(g["biome"]) != "city":
		return
	pos.y = GameData.height(pos.x, pos.z)
	var c := Node3D.new()
	c.set_script(preload("res://scripts/world/citizen.gd"))
	add_child(c)
	c.global_position = pos
	var robes: Array = cfg.get("robes", [[0.5, 0.4, 0.3]])
	var rc: Array = robes[_rng.randi() % robes.size()]
	c.setup(Color(rc[0], rc[1], rc[2]), float(cfg.get("hp", 40.0)), self)
	var dirv := Vector3(0, 0, 1) if along_z else Vector3(1, 0, 0)
	c.dir = dirv * (1.0 if _rng.randf() < 0.5 else -1.0)
	var sp: Array = cfg.get("speed", [1.1, 1.7])
	c.speed = _rng.randf_range(float(sp[0]), float(sp[1]))
	citizens.append(c)


func _walk(c: Node3D, dt: float) -> void:
	var threat := _nearest_threat(c.global_position, float(cfg.get("flee_radius", 16.0)))
	var v: Vector3 = c.dir * c.speed
	c.fleeing = threat != null
	if threat:
		var away: Vector3 = c.global_position - threat.global_position
		away.y = 0.0
		v = away.normalized() * float(cfg.get("flee_speed", 4.0))
	var np: Vector3 = c.global_position + v * dt
	if not GameData.fluid_at(np.x, np.z).is_empty():
		c.dir = -c.dir
		return
	np.y = GameData.height(np.x, np.z)
	c.global_position = np
	if v.length() > 0.05:
		c.rotation.y = lerp_angle(c.rotation.y, atan2(v.x, v.z), clampf(dt * 8.0, 0.0, 1.0))
	c.body.animate(dt, v.length(), true)


func _nearest_threat(p: Vector3, r: float) -> Node3D:
	var best: Node3D = null
	var bd := r
	for n in get_tree().get_nodes_in_group("creature"):
		var cr := n as Creature
		if cr == null or cr.tamed or cr.state == Creature.State.DEAD or cr.state == Creature.State.UNCONSCIOUS:
			continue
		var d := cr.global_position.distance_to(p)
		if d < bd and (cr.state == Creature.State.CHASE or cr.has_meta("incursion")):
			bd = d
			best = cr
	return best


func citizen_fell(c: Node3D) -> void:
	if wardens.has(c):
		wardens.erase(c)
		return
	citizens.erase(c)
	citizens_lost += 1
	var g := GameData.guild_at(c.global_position.x, c.global_position.z)
	if not g.is_empty():
		GameState.add_rep(str(g["id"]), -int(cfg.get("incursion", {}).get("penalty", 10)))
		Events.say("A citizen of the %s has fallen!" % g["name"])


# ------------------------------------------------------------------ wardens

const WARDENS := 2
const WARDEN_RANGE := 30.0
const WARDEN_BOLT_CD := 2.5
const WARDEN_BOLT_DMG := 25.0
var wardens: Array = []
var warden_bolts := 0


## Guild Wardens: armed citizens in guild colours who patrol near the player in
## a city and, during an incursion, close in and hurl Aether bolts at the beasts.
func _tick_wardens(dt: float, g: Dictionary) -> void:
	for w in wardens.duplicate():
		if not is_instance_valid(w) or w.global_position.distance_to(player.global_position) > float(cfg.get("radius", 90.0)) * 1.3:
			if is_instance_valid(w):
				w.queue_free()
			wardens.erase(w)
	if not g.is_empty() and wardens.size() < WARDENS and _spawn_cd <= 0.0:
		_spawn_cd = 0.15
		_spawn_warden(g)
	for w in wardens:
		w.set_meta("cd", float(w.get_meta("cd", 0.0)) - dt)
		var foe: Node3D = null
		var bd := WARDEN_RANGE
		for r in incursion:
			if is_instance_valid(r) and r.state != Creature.State.DEAD:
				var d: float = r.global_position.distance_to(w.global_position)
				if d < bd:
					bd = d
					foe = r
		var v := Vector3.ZERO
		if foe:
			var to: Vector3 = foe.global_position - w.global_position
			to.y = 0.0
			if to.length() > 14.0:
				v = to.normalized() * 3.5
			w.rotation.y = atan2(to.x, to.z)
			if float(w.get_meta("cd")) <= 0.0:
				w.set_meta("cd", WARDEN_BOLT_CD)
				warden_bolt(w, foe)
		else:
			v = w.dir * w.speed * 0.6
		var np: Vector3 = w.global_position + v * dt
		np.y = GameData.height(np.x, np.z)
		if GameData.fluid_at(np.x, np.z).is_empty():
			w.global_position = np
		if v.length() > 0.05 and foe == null:
			w.rotation.y = atan2(v.x, v.z)
		w.body.animate(dt, v.length(), true)


func _spawn_warden(g: Dictionary) -> void:
	var n0 := citizens.size()
	_spawn_citizen()
	if citizens.size() == n0:
		return
	var w: Node3D = citizens.pop_back()     # reuse the street placement, then dress as a warden
	w.remove_from_group("citizen")
	w.add_to_group("guild_warden")
	var t: Array = g["tint"]
	w.body.queue_free()
	w.body = preload("res://scripts/player/skinned_body.gd").create(preload("res://scripts/player/skinned_body.gd").random_look(w.get_instance_id()))
	w.add_child(w.body)
	w.body.build(Color(t[0], t[1], t[2]))
	w.body.scale = Vector3.ONE * 1.05
	w.body.set_held("aether_blade")
	w.hp = 200.0
	wardens.append(w)


func warden_bolt(w: Node3D, foe: Node3D) -> void:
	warden_bolts += 1
	w.body.cast()
	FX.projectile("mind_wave", w.global_position + Vector3.UP * 1.5, foe.global_position + Vector3.UP, 60.0)
	foe.take_damage(WARDEN_BOLT_DMG + GameState.level * 2.0, 0.0, null)


# ------------------------------------------------------------------ incursions

func _tick_incursion(dt: float, g: Dictionary) -> void:
	if not incursion.is_empty():
		for r in incursion.duplicate():
			if not is_instance_valid(r) or r.state == Creature.State.DEAD:
				incursion.erase(r)
			elif (r.target == null or not is_instance_valid(r.target)) and not citizens.is_empty():
				r.target = _nearest_citizen(r.global_position)
				r.state = Creature.State.CHASE
		if incursion.is_empty():
			_incursion_won()
		return
	if g.is_empty():
		return
	_incursion_t -= dt * Settings.rule("raids")
	if _incursion_t <= 0.0:
		start_incursion()


func _nearest_citizen(p: Vector3) -> Node3D:
	var best: Node3D = null
	for c in citizens:
		if is_instance_valid(c) and (best == null or c.global_position.distance_to(p) < best.global_position.distance_to(p)):
			best = c
	return best


## A pack of the district's wild beasts storms the streets. Returns the raiders.
func start_incursion() -> Array:
	var ic: Dictionary = cfg.get("incursion", {})
	_incursion_t = float(ic.get("interval", 480.0))
	var g := city_here()
	if g.is_empty() or not incursion.is_empty():
		return []
	var pool: Array = g.get("creatures", [])
	if pool.is_empty():
		return []
	incursion_guild = g
	var a0 := _rng.randf() * TAU
	var n := int(ic.get("size", 3)) + GameState.level / 12
	for i in n:
		var a := a0 + _rng.randf_range(-0.5, 0.5)
		var p := player.global_position + Vector3(cos(a), 0, sin(a)) * float(ic.get("spawn_dist", 38.0))
		var c := Creature.new()
		c.setup(pool[_rng.randi() % pool.size()], Creature.roll_level(p))
		(spawner if spawner else get_parent()).add_child(c)
		c.global_position = Vector3(p.x, GameData.height(p.x, p.z) + 1.0, p.z)
		c.set_meta("incursion", true)
		var t := _nearest_citizen(c.global_position)
		c.target = t if t else player
		c.state = Creature.State.CHASE
		incursion.append(c)
	Events.say("Incursion! Wild beasts are attacking the citizens of the %s - defend them!" % g["name"])
	Sound.play("sting_boss", null, 1.2, -6.0)
	return incursion


func _incursion_won() -> void:
	incursions_cleared += 1
	GameState.incursions_cleared += 1
	GameState.notify("defend", "city")
	var ic: Dictionary = cfg.get("incursion", {})
	if not incursion_guild.is_empty():
		GameState.add_rep(str(incursion_guild["id"]), int(ic.get("rep", 25)))
		GameState.gain_xp(int(ic.get("xp", 300)))
		Events.say("The citizens of the %s are safe. Reputation +%d" % [incursion_guild["name"], int(ic.get("rep", 25))])
	incursion_guild = {}
