extends Node
## The walker's own magic (data/magic.json): casting, cooldowns, mastery and the
## effect of every spell. Child of the player ("Magic").
##   7 8 9 0         cast the first four spells of the wheel
##   T (held)        the wheel: the mouse picks which spell the right button casts
##   right button    cast the readied spell
## Cantrips barely slow you. Sorceries slow you and a hard blow breaks them. High
## magic roots you, eats reagents, and everybody nearby can see the circle.

const Mining := preload("res://scripts/world/mining.gd")
const MFX := preload("res://scripts/magic/magic_fx.gd")
const AFX := preload("res://scripts/fx/ability_fx.gd")
const VFX := preload("res://scripts/fx/vfx.gd")
const RANKS := [0, 10, 40, 120, 300]                  # casts for each rank of mastery
const RANK_NAMES := ["Novice", "Adept", "Skilled", "Expert", "Master"]
const LAND := {"ember": "ember", "root": "verdance", "gloom": "gloom", "aether": "aether", "storm": "aether", "tide": "verdance"}
const PACE := {"cantrip": 0.85, "sorcery": 0.45, "high": 0.12}
const FLY_MANA := 4.0
const FIRE_TIME := 120.0

var p: CharacterBody3D
var casting: Dictionary = {}       # {id, t, total}
var cds: Dictionary = {}
var ready_i := 0                   # which of the belt the right button casts
var flying := false
var _wings: Node3D = null              # Fly: the wings of light (VFX.wings)
var feather_t := 0.0
var slow_time_t := 0.0
var regen_t := 0.0
var veil_t := 0.0
var channel: Dictionary = {}       # {id, c, t, tick}
var zones: Array = []              # storms, waves, quakes: {kind, node, t, tick, ...}
var fires: Array = []              # conjured cooking fires
var casts := 0                     # tests
var broken := 0                    # tests
var last_error := ""
var _circle: MeshInstance3D = null
var _spark: MeshInstance3D = null
var _tint: ColorRect = null


static func def(id: String) -> Dictionary:
	return GameData.spells.get(id, {})


static func color(id: String) -> Color:
	return Color.html(str(GameData.magic_schools.get(def(id).get("school", "aether"), {}).get("color", "#ffffff")))


static func rank(id: String) -> int:
	var n := int(GameState.mastery.get(id, 0))
	var r := 0
	for i in RANKS.size():
		if n >= int(RANKS[i]):
			r = i
	return r


static func power(id: String) -> float:
	return GameState.spell_power() * (1.0 + 0.08 * rank(id))


func cost(id: String) -> float:
	var c := float(def(id).get("mana", 0)) * GameState.walker_bonus("spell_cost")
	if p and GameData.element_at(p.global_position.x, p.global_position.z) == LAND.get(def(id).get("school", ""), ""):
		c *= 0.85
	return c


func cast_time(id: String) -> float:
	return float(def(id).get("cast", 0.3)) / GameState.companion_bonus("haste")


## Why this can't be cast now ("" = it can).
func block(id: String) -> String:
	var d := def(id)
	if d.is_empty() or not GameState.knows(id):
		return "You don't know that spell"
	if id == "fly" and flying:
		return ""
	if float(cds.get(id, 0.0)) > 0.0:
		return "%s: %d s" % [d["name"], ceili(float(cds[id]))]
	if GameState.mana < cost(id):
		return "Not enough mana for %s (%d)" % [d["name"], ceili(cost(id))]
	for r: String in d.get("reagents", {}):
		if GameState.count(r) < int(d["reagents"][r]):
			return "%s needs %d %s" % [d["name"], int(d["reagents"][r]), GameData.item_name(r)]
	if p.in_undercroft and id in ["fly", "recall", "falling_star", "tempest", "great_wave"]:
		return "There is no sky down here"
	if p.riding and id in ["fly", "blink", "recall"]:
		return "Dismount first"
	return ""


func start(id: String) -> bool:
	if not casting.is_empty() or not channel.is_empty():
		return false
	last_error = block(id)
	if last_error != "":
		Events.say(last_error)
		if last_error.begins_with("Not enough mana"):
			var hud := get_tree().get_first_node_in_group("hud")
			if hud:
				hud.flash_mana()
		return false
	if id == "fly" and flying:
		land()
		return true
	p.drop_blow()
	casting = {"id": id, "t": 0.0, "total": cast_time(id)}
	if p.body:
		p.body.cast()
		p._tell("cast")
	Sound.play("cast", p.global_position, 0.9 if def(id)["tier"] == "cantrip" else 0.65, -8.0)
	var rings: int = {"cantrip": 1, "sorcery": 2, "high": 3}[def(id)["tier"]]
	_circle = MFX.circle(p, color(id), rings, 0.8 + 0.7 * rings)
	_spark = MFX.part(p, MFX.ball(0.09 + 0.05 * rings), MFX.glow(color(id), 0.9, 2.0))
	return true


func cancel(why := "") -> void:
	if casting.is_empty():
		return
	casting = {}
	_clear()
	if why != "":
		broken += 1
		Events.say(why)
		Sound.play("breath_hiss", p.global_position, 1.3, -6.0)


func _clear() -> void:
	for n: Node in [_circle, _spark]:
		if n and is_instance_valid(n):
			n.queue_free()
	_circle = null
	_spark = null


## A blow while casting: cantrips are too quick to mind, the rest can break.
func jolted(amount: float) -> void:
	if not casting.is_empty() and def(casting["id"])["tier"] != "cantrip" and amount > GameState.max_health * 0.07:
		cancel("%s slips away from you" % def(casting["id"])["name"])


## How fast the walker moves while casting, against their usual pace.
func pace() -> float:
	if not channel.is_empty():
		return 0.35
	return 1.0 if casting.is_empty() else float(PACE[def(casting["id"])["tier"]])


func keys() -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if p.builder and p.builder.active or (hud and hud.busy()):
		return
	for i in 4:
		if Input.is_action_just_pressed("spell_%d" % (i + 1)) and i < GameState.belt.size():
			ready_i = i
			start(str(GameState.belt[i]))
	if Input.is_action_just_pressed("cast_ready") and readied() != "":
		start(readied())


func readied() -> String:
	return str(GameState.belt[ready_i]) if ready_i < GameState.belt.size() else ""


func _physics_process(dt: float) -> void:
	for k: String in cds.keys():
		cds[k] = float(cds[k]) - dt
		if float(cds[k]) <= 0.0:
			cds.erase(k)
	_tick_cast(dt)
	_tick_channel(dt)
	_tick_self(dt)
	_tick_zones(dt)


func _tick_cast(dt: float) -> void:
	if casting.is_empty():
		return
	casting["t"] = float(casting["t"]) + dt
	var k := clampf(float(casting["t"]) / maxf(float(casting["total"]), 0.01), 0.0, 1.0)
	if _circle:
		(_circle.material_override as ShaderMaterial).set_shader_parameter("progress", k)
	if _spark:
		_spark.global_position = _hand()
		_spark.scale = Vector3.ONE * (0.3 + k)
	if k >= 1.0:
		_finish(str(casting["id"]))


func _finish(id: String) -> void:
	casting = {}
	_clear()
	var why := block(id)
	if why != "":
		Events.say(why)
		return
	last_error = ""
	call("_" + id, id)
	if last_error != "":                 # nothing there to cast it at: it costs nothing
		Events.say(last_error)
		return
	GameState.spend_mana(cost(id))
	for r: String in def(id).get("reagents", {}):
		GameState.remove_item(r, int(def(id)["reagents"][r]))
	cds[id] = float(def(id)["cooldown"])
	casts += 1
	var was := rank(id)
	GameState.mastery[id] = int(GameState.mastery.get(id, 0)) + 1
	if rank(id) > was:
		Events.say("%s: %s" % [def(id)["name"], RANK_NAMES[rank(id)]])
	GameState.notify("cast", id)
	if p.body:
		p.body.cast()
		p._tell("cast")
	FX.cast_circle(_hand(), p._forward(), color(id), 0.6 if def(id)["tier"] == "cantrip" else 1.1)


# ------------------------------------------------------------------ aiming

func _hand() -> Vector3:
	return p.global_position + Vector3.UP * 1.35 + p._forward() * 0.75


func ground(at: Vector3) -> Vector3:
	return Vector3(at.x, p.global_position.y if p.in_undercroft else GameData.height(at.x, at.z), at.z)


## Where the walker looks, no further than `dist` (on the ground if it's empty air).
func aim(dist: float) -> Vector3:
	var hit: Dictionary = p._ray(dist + 6.0)
	var at: Vector3 = hit.get("position", p.camera.global_position + p._forward() * (dist + 4.0))
	var flat := at - p.global_position
	if flat.length() > dist:
		at = p.global_position + flat.normalized() * dist
	return at


func foes(at: Vector3, r: float) -> Array:
	var out: Array = []
	for n in get_tree().get_nodes_in_group("creature"):
		var c := n as Creature
		if c and not c.tamed and c.state != Creature.State.DEAD and c.global_position.distance_to(at) < r + float(c.def.get("size", 1.0)) * 0.6:
			out.append(c)
	return out


## The creature looked at, forgiving a little; null = nobody.
func victim(dist := 45.0) -> Creature:
	var hit: Dictionary = p._ray(dist)
	if hit.get("collider") is Creature and not (hit["collider"] as Creature).tamed:
		return hit["collider"]
	var best: Creature = null
	var score := 0.965                     # cosine: about 15 degrees off at most
	for c: Creature in foes(p.global_position, dist):
		var to: Vector3 = _heart(c) - p.camera.global_position
		var s: float = to.normalized().dot(p._forward())
		if s > score:
			score = s
			best = c
	return best


func _heart(c: Creature) -> Vector3:
	return c.global_position + Vector3.UP * (0.3 + 0.8 * float(c.def.get("size", 1.0)))


func hurt(c: Creature, dmg: float, torpor := 0.0) -> void:
	if is_instance_valid(c) and c.state != Creature.State.DEAD:
		p._hit_creature(c, dmg, torpor)


func wet(c: Creature) -> bool:
	return Time.get_ticks_msec() < int(c.get_meta("wet_until", 0))


func soak(c: Creature, t := 10.0) -> void:
	c.set_meta("wet_until", Time.get_ticks_msec() + int(t * 1000.0))
	c.dots = c.dots.filter(func(d: Dictionary) -> bool: return d["kind"] != "burn")


func burn(c: Creature, dps: float, t := 4.0) -> void:
	if wet(c):
		c.set_meta("wet_until", 0)          # it only dries them
		return
	c.dots.append({"dps": dps, "t": t, "kind": "burn", "src": p})


func hold(c: Creature, t: float) -> void:
	c.root_t = maxf(c.root_t, t * (0.25 if c.is_boss() else 1.0))


func shove(c: Creature, dir: Vector3, v: float) -> void:
	if c.is_boss():
		return
	dir.y = 0.0
	c.knock = dir.normalized() * v / sqrt(maxf(float(c.def.get("size", 1.0)), 0.5))
	c.stagger = maxf(c.stagger, 0.6)


func heal(n: float) -> void:
	GameState.health = minf(GameState.max_health, GameState.health + n)
	FX.damage_number(p.global_position + Vector3.UP * 2.2, n, "heal")


func _nobody() -> void:
	last_error = "Nothing there to cast it at"


## Harvestables of a sort near a point.
func _things(at: Vector3, r: float, ok: Callable) -> Array:
	return get_tree().get_nodes_in_group("harvestable").filter(func(h: Node) -> bool:
		return (h as Node3D).global_position.distance_to(at) < r and not h.is_queued_for_deletion() and bool(ok.call(h)))


## The tree or rock looked at, up to 30 paces off.
func _looked_at(ok: Callable) -> Node3D:
	var best: Node3D = null
	var score := 0.93
	for h: Node3D in _things(p.global_position, 30.0, ok):
		var to: Vector3 = h.global_position + Vector3.UP - p.camera.global_position
		var s: float = to.normalized().dot(p._forward()) - to.length() * 0.0012
		if s > score or (to.length() < 5.0 and s > 0.6 and best == null):
			score = maxf(s, 0.6)
			best = h
	return best


static func is_rock(h: Node) -> bool:
	return Mining.is_vein(str(h.kind)) or str(h.kind).contains("boulder")


static func is_tree(h: Node) -> bool:
	return str(h.kind).begins_with("tree") or str(h.kind) in ["fallen_log", "stump"]


# ------------------------------------------------------------------ ember

func _kindle(id: String) -> void:
	var c := victim(28.0)
	if c:
		FX.projectile("fire_bolt", _hand(), _heart(c))
		hurt(c, float(def(id)["damage"]) * power(id))
		burn(c, 3.0 * power(id))
		return
	var at := aim(9.0)
	for s in get_tree().get_nodes_in_group("station"):
		if s.has_method("ignite") and s.get("fire") and (s as Node3D).global_position.distance_to(at) < 3.0:
			s.ignite(false)
			return
	at = ground(at)
	while fires.size() > 2:
		var old: Node = fires.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	var f := Node3D.new()
	f.name = "KindledFire"
	f.set_meta("station", "campfire")
	f.add_to_group("station")
	get_tree().current_scene.add_child(f)
	f.global_position = at
	var log := CylinderMesh.new()
	log.top_radius = 0.06
	log.bottom_radius = 0.07
	log.height = 0.8
	for i in 3:
		MFX.part(f, log, MFX.solid(Color(0.16, 0.1, 0.07), 0.95), Vector3(0, 0.08, 0), Vector3(PI / 2, i * PI / 3.0, 0))
	AFX.hearth_flames(f).position.y = 0.1
	MFX.light(f, Color(1.0, 0.55, 0.2), 10.0, 2.2).position.y = 0.8
	fires.append(f)
	MFX.gone(f, FIRE_TIME)


func _scorch_ray(id: String) -> void:
	var c := victim(35.0)
	var to := _heart(c) if c else aim(30.0)
	FX.projectile("fire_bolt", _hand(), to, 110.0)
	MFX.lightning(_hand(), to, color(id), 0.05)
	if c:
		hurt(c, float(def(id)["damage"]) * power(id))
		burn(c, 5.0 * power(id))


func _smelt(_id: String) -> void:
	var n := mini(GameState.count("metal_ore"), 40) / 2
	if n < 1:
		last_error = "You carry no metal ore"
		return
	GameState.remove_item("metal_ore", n * 2)
	GameState.add_item("metal_ingot", n)
	Events.say("+%d %s" % [n, GameData.item_name("metal_ingot")])
	FX.spell_aura(p, Color(1.0, 0.5, 0.15), 1.4, 1.0)
	FX.sparks(_hand(), Vector3.UP, 2.0)


func _fireball(id: String) -> void:
	var c := victim(50.0)
	var to := _heart(c) if c else aim(45.0)
	var r := float(def(id)["radius"])
	var dmg := float(def(id)["damage"]) * power(id)
	MFX.orb(_hand(), to, color(id), 0.32, 26.0, func() -> void:
		MFX.blast(to, color(id), r)
		Sound.play("boom", to, 1.0)
		for f: Creature in foes(to, r):
			hurt(f, dmg * lerpf(1.0, 0.5, clampf(f.global_position.distance_to(to) / r, 0.0, 1.0)))
			burn(f, 7.0 * power(id))
			shove(f, f.global_position - to, 7.0), true)


func _falling_star(id: String) -> void:
	var c := victim(60.0)
	var at := ground(c.global_position if c else aim(50.0))
	var r := float(def(id)["radius"])
	var dmg := float(def(id)["damage"]) * power(id)
	var mark := Node3D.new()
	get_tree().current_scene.add_child(mark)
	mark.global_position = at
	var ring := MFX.circle(mark, color(id), 3, r)
	(ring.material_override as ShaderMaterial).set_shader_parameter("progress", 1.0)
	Sound.play("call_quad", at, 0.5)
	var star := MFX.orb(at + Vector3(26, 62, 14), at, Color(1.0, 0.45, 0.12), 2.2, 44.0, func() -> void:
		MFX.blast(at + Vector3.UP, color(id), r)
		MFX.blast(at + Vector3.UP * 3.0, Color(1.0, 0.8, 0.4), r * 0.6)
		FX.spell_beam(at, color(id), 30.0, 0.9)
		FX.debris(at, "chips", 2.0, r * 0.6)
		FX.add_shake(1.0)
		Sound.play("boom", at, 0.6, 4.0)
		mark.queue_free()
		for f: Creature in foes(at, r):
			hurt(f, dmg * lerpf(1.0, 0.45, clampf(f.global_position.distance_to(at) / r, 0.0, 1.0)))
			burn(f, 14.0 * power(id), 6.0)
			shove(f, f.global_position - at, 12.0), true)
	star.name = "FallingStar"


# ------------------------------------------------------------------ tide

func _conjure_water(id: String) -> void:
	var c := victim(28.0)
	if c:
		FX.projectile("mind_wave", _hand(), _heart(c), 40.0)
		FX.puff(_heart(c), Color(0.55, 0.8, 1.0, 0.8), 1.4, true)
		soak(c)
		c.slow_t = maxf(c.slow_t, 3.0)
		hurt(c, 5.0 * power(id))
		return
	var at := aim(9.0)
	for f in fires:
		if is_instance_valid(f) and (f as Node3D).global_position.distance_to(at) < 2.5:
			FX.puff((f as Node3D).global_position + Vector3.UP * 0.4, Color(0.8, 0.85, 0.9, 0.8), 1.6)
			Sound.play("breath_hiss", at, 1.0)
			fires.erase(f)
			f.queue_free()
			return
	FX.puff(_hand(), Color(0.55, 0.8, 1.0, 0.8), 0.8, true)
	Sound.play("step_water", p.global_position, 1.1)
	GameState.stamina = minf(GameState.stamina + 35.0, 100.0 * GameState.walker_bonus("stamina"))
	Events.say("Cold and clear. You feel less tired.")


func _rime(id: String) -> void:
	var c := victim(35.0)
	FX.projectile("mind_wave", _hand(), _heart(c) if c else aim(30.0), 60.0)
	if c:
		hurt(c, float(def(id)["damage"]) * power(id))
		c.slow_t = maxf(c.slow_t, 4.0)
		MFX.ice(c.global_position, 0.5 * float(c.def.get("size", 1.0)), 0.9, 4)


func _ice_lance(id: String) -> void:
	var c := victim(50.0)
	var to := _heart(c) if c else aim(45.0)
	var from := _hand()
	var o := Node3D.new()
	get_tree().current_scene.add_child(o)
	o.look_at_from_position(from, to + Vector3(0.001, 0, 0.001))
	MFX.part(o, MFX.spike(0.13, 1.9, 6), MFX.solid(Color(0.65, 0.9, 1.0), 0.05, 0.85, 0.8), Vector3.ZERO, Vector3(-PI / 2, 0, 0))
	MFX.light(o, color(id), 7.0, 2.0)
	var dmg := float(def(id)["damage"]) * power(id)
	var tw := o.create_tween()
	tw.tween_property(o, "global_position", to, from.distance_to(to) / 65.0)
	tw.tween_callback(func() -> void:
		o.queue_free()
		FX.puff(to, Color(0.8, 0.93, 1.0, 0.9), 1.2)
		Sound.play("hit", to, 1.5)
		if is_instance_valid(c):
			var brittle := wet(c) or c.slow_t > 0.0 or c.root_t > 0.0
			hurt(c, dmg * (2.0 if brittle else 1.0))
			c.slow_t = maxf(c.slow_t, 2.0))


func _winters_ring(id: String) -> void:
	var r := float(def(id)["radius"])
	FX.spell_ring(p.global_position + Vector3.UP * 0.2, color(id), r, 0.6)
	MFX.ice(p.global_position, r * 0.8, 1.2, 26, 0.2)
	Sound.play("nova", p.global_position, 1.5)
	for c: Creature in foes(p.global_position, r):
		var t := float(def(id)["time"]) * (1.5 if wet(c) else 1.0)
		hurt(c, float(def(id)["damage"]) * power(id))
		hold(c, t)
		c.slow_t = maxf(c.slow_t, t + 2.0)
		MFX.ice(c.global_position, 0.7 * float(c.def.get("size", 1.0)), t)


func _great_wave(id: String) -> void:
	var dir: Vector3 = p._forward()
	dir.y = 0.0
	dir = dir.normalized()
	var o := Node3D.new()
	o.name = "GreatWave"
	get_tree().current_scene.add_child(o)
	o.look_at_from_position(ground(p.global_position + dir * 3.0), ground(p.global_position + dir * 3.0) + dir)
	MFX.part(o, MFX.wave(18.0, 3.8), MFX.wave_material())
	VFX.wave_crest(o, 18.0, 3.8)
	zones.append({"kind": "wave", "node": o, "id": id, "t": 2.6, "dir": dir, "hit": {}, "tick": 0.0})
	Sound.play("amb_rain", p.global_position, 0.6, 6.0)


# ------------------------------------------------------------------ storm

func _gust(id: String) -> void:
	var f: Vector3 = p._forward()
	AFX.burst(_hand() + f * 1.5, "dust", 2.0, Color(0.85, 0.9, 1.0))
	FX.spell_ring(p.global_position + f * 2.0 + Vector3.UP * 0.4, Color(0.85, 0.9, 1.0), 4.0, 0.35)
	Sound.play("shimmer", p.global_position, 0.6)
	for c: Creature in foes(p.global_position, float(def(id)["length"])):
		var to: Vector3 = c.global_position - p.global_position
		if to.normalized().dot(f) > 0.45:
			hurt(c, float(def(id)["damage"]) * power(id))
			shove(c, to, 13.0)


func _featherfall(id: String) -> void:
	feather_t = float(def(id)["time"])
	FX.spell_aura(p, color(id), 1.4, 0.9)
	FX.debris(p.global_position + Vector3.UP, "leaves", 0.6, 0.6, Color(0.95, 0.95, 1.0))


func _strike(c: Creature, from: Vector3, id: String, dmg: float) -> void:
	MFX.lightning(from, _heart(c), color(id))
	hurt(c, dmg * (1.5 if wet(c) else 1.0))
	c.stagger = maxf(c.stagger, 0.25)


## Lightning from one to the next nearest that hasn't had it yet.
func _jump(first: Creature, id: String, dmg: float, n: int, falloff: float) -> int:
	var from := _hand()
	var c := first
	var done := {}
	while c and n > 0:
		_strike(c, from, id, dmg)
		done[c.get_instance_id()] = true
		from = _heart(c)
		var reach := 11.0 if wet(c) else 7.0
		dmg *= falloff
		n -= 1
		var next: Creature = null
		for f: Creature in foes(c.global_position, reach):
			if not done.has(f.get_instance_id()) and (next == null or f.global_position.distance_to(from) < next.global_position.distance_to(from)):
				next = f
		c = next
	return done.size()


func _bolt(id: String) -> void:
	var c := victim(55.0)
	Sound.play("breath_spark", p.global_position, 0.7, 4.0)
	FX.add_shake(0.25)
	if c:
		_jump(c, id, float(def(id)["damage"]) * power(id), 4 if wet(c) else 2, 0.5)
	else:
		MFX.lightning(_hand(), aim(45.0), color(id))


func _chain_storm(id: String) -> void:
	var c := victim(55.0)
	if c == null:
		_nobody()
		return
	Sound.play("breath_spark", p.global_position, 0.55, 6.0)
	FX.add_shake(0.4)
	_jump(c, id, float(def(id)["damage"]) * power(id), int(def(id)["jumps"]), 0.88)


func _fly(id: String) -> void:
	flying = true
	p.velocity.y = 11.0
	FX.spell_ring(p.global_position, color(id), 3.0, 0.5)
	AFX.burst(p.global_position, "dust", 1.5, Color(0.9, 0.9, 1.0))
	if _wings == null or not is_instance_valid(_wings):
		_wings = VFX.wings(p.model if p.get("model") else p, color(id))
	Events.say("You are off the ground. Jump rises, Ctrl sinks, the same spell lands you.")


func land() -> void:
	if _wings and is_instance_valid(_wings):
		var w := _wings
		_wings = null
		var tw := w.create_tween()
		tw.tween_property(w, "scale", Vector3.ONE * 0.05, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		tw.tween_callback(w.queue_free)
	if flying:
		flying = false
		feather_t = maxf(feather_t, 8.0)
		cds["fly"] = 2.0


func _tempest(id: String) -> void:
	var at := ground(aim(35.0))
	var o := Node3D.new()
	o.name = "Tempest"
	get_tree().current_scene.add_child(o)
	o.global_position = at
	var cloud := MFX.solid(Color(0.17, 0.17, 0.24), 1.0, 0.92, 0.05)
	for i in 16:
		var a := i * 2.4
		var r := 1.2 + 5.2 * sqrt(i / 16.0)
		MFX.part(o, MFX.ball(randf_range(1.4, 2.4)), cloud, Vector3(cos(a) * r, 11.0 + randf_range(-0.6, 0.8), sin(a) * r)).scale.y = 0.55
	MFX.light(o, color(id), 22.0, 2.5).position.y = 8.0
	VFX.tempest(o, color(id), float(def(id)["time"]))
	zones.append({"kind": "storm", "node": o, "id": id, "t": float(def(id)["time"]), "tick": 0.3})
	Sound.play("amb_rain", at, 1.0, 5.0)


# ------------------------------------------------------------------ root

func _stonebreak(id: String) -> void:
	var h := _looked_at(is_rock)
	if h == null:
		last_error = "No rock, ore or crystal in sight"
		return
	var at := h.global_position + Vector3.UP * 0.7
	FX.projectile("light_bolt", _hand(), at, 60.0)
	FX.debris(at, "chips", 1.3, 0.6)
	FX.add_shake(0.15)
	p.show_haul(h.harvest(52.0 * power(id), "iron_pick" if GameState.level >= 9 else "stone_pick", 1.0 + 0.08 * rank(id), Mining.spell_power(id)), at)


## Calls one vein, however deep it sits, and shows where the others are.
func _deepcall(id: String) -> void:
	GameState.senses["ore"] = {"t": float(def(id)["time"]), "range": float(def(id)["radius"])}
	FX.spell_ring(p.global_position + Vector3.UP * 0.2, color(id), 14.0, 0.9)
	FX.add_shake(0.35)
	Sound.play("boom", p.global_position, 0.6, 1.0)
	var h := _looked_at(is_rock)
	if h == null:
		return
	var at := h.global_position + Vector3.UP * 0.7
	FX.debris(at, "chips", 2.2, 1.0)
	p.show_haul(h.harvest(float(h.hp) + 1.0, "iron_pick", 1.0 + 0.08 * rank(id), Mining.spell_power(id)), at)


func _timberfall(id: String) -> void:
	var h := _looked_at(is_tree)
	if h == null:
		last_error = "No tree in sight"
		return
	var at := h.global_position + Vector3.UP * 1.1
	FX.projectile("thorn_burst", _hand(), at, 60.0)
	p.show_haul(h.harvest(26.0 * power(id), "iron_hatchet" if GameState.level >= 9 else "stone_hatchet", 1.0 + 0.08 * rank(id)), at)
	for i in 2:                                       # the axe with nobody holding it swings on
		get_tree().create_timer(0.22 * (i + 1)).timeout.connect(func() -> void:
			if is_instance_valid(h) and not h.is_queued_for_deletion():
				FX.debris(at, "chips", 0.9, 0.4, Color(0.6, 0.42, 0.25))
				p.show_haul(h.harvest(26.0 * power(id), "stone_hatchet", 0.5), at))


func _gather(id: String) -> void:
	var got := 0
	for h: Node in _things(p.global_position, float(def(id)["radius"]), func(x: Node) -> bool: return str(x.kind).ends_with("bush") or str(x.kind) == "mushroom"):
		p.show_haul(h.harvest(999.0, "", 1.0), (h as Node3D).global_position)
		got += 1
	var F = get_tree().current_scene.streamer.forage
	for plant: RefCounted in F.near(p.global_position, float(def(id)["radius"])):
		if plant.node == null:
			p.show_haul(F.pick(plant), plant.pos)
			got += 1
	if got == 0:
		last_error = "Nothing ripe within reach"
		return
	FX.debris(p.global_position + Vector3.UP, "leaves", 1.4, 3.0)


func _rootcage(id: String) -> void:
	var c := victim(35.0)
	var at := ground(c.global_position if c else aim(30.0))
	var r := float(def(id)["radius"])
	FX.spell_ring(at + Vector3.UP * 0.2, color(id), r, 0.6)
	Sound.play("harvest_wood", at, 0.6)
	for f: Creature in foes(at, r):
		hurt(f, float(def(id)["damage"]) * power(id))
		hold(f, float(def(id)["time"]))
		AFX.roots(f, float(def(id)["time"]), color(id))


func _stone_wall(id: String) -> void:
	var dir: Vector3 = p._forward()
	dir.y = 0.0
	dir = dir.normalized()
	var at := ground(p.global_position + dir * clampf(p.global_position.distance_to(aim(12.0)), 3.0, 12.0))
	var w := StaticBody3D.new()
	w.name = "StoneWall"
	w.collision_layer = 1
	get_tree().current_scene.add_child(w)
	w.look_at_from_position(at, at + dir)
	var m := MFX.solid(Color(0.62, 0.58, 0.52), 0.95)
	m.albedo_texture = preload("res://assets/textures/neutral/stone.jpg")
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * 0.45
	for i in 7:
		var h := randf_range(2.7, 3.6)
		var b := BoxMesh.new()
		b.size = Vector3(1.25, h + 1.0, randf_range(0.7, 1.0))
		MFX.part(w, b, m, Vector3((i - 3) * 1.12, h * 0.5 - 0.5, randf_range(-0.12, 0.12)), Vector3(randf_range(-0.05, 0.05), randf_range(-0.12, 0.12), randf_range(-0.06, 0.06)))
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(8.0, 4.0, 0.9)
	cs.shape = bs
	cs.position.y = 1.4
	w.add_child(cs)
	w.scale = Vector3(1, 0.02, 1)
	FX.debris(at, "chips", 1.6, 3.0)
	FX.add_shake(0.35)
	Sound.play("harvest_stone", at, 0.5, 4.0)
	for c: Creature in foes(at, 2.2):
		shove(c, c.global_position - p.global_position, 6.0)
	var tw := w.create_tween()
	tw.tween_property(w, "scale", Vector3.ONE, 0.35).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tw.tween_interval(float(def(id)["time"]))
	tw.tween_property(w, "scale", Vector3(1, 0.02, 1), 0.6)
	tw.tween_callback(w.queue_free)


func _worldshake(id: String) -> void:
	VFX.cracks(p.global_position, color(id), float(def(id)["radius"]), 2.8)
	zones.append({"kind": "quake", "node": null, "at": p.global_position, "id": id, "t": 2.8, "tick": 0.0})


# ------------------------------------------------------------------ aether

func _mana_dart(id: String) -> void:
	var wc: WeakRef = weakref(victim(40.0))     # held weakly: a target freed before the dart flies is no error
	for i in 3:
		get_tree().create_timer(0.07 * i + 0.01).timeout.connect(func() -> void:
			var c: Node = wc.get_ref()
			var to: Vector3 = _heart(c) if is_instance_valid(c) else aim(35.0)
			FX.projectile("light_bolt", _hand() + Vector3(randf_range(-0.3, 0.3), randf_range(-0.1, 0.3), 0), to, 75.0)
			if is_instance_valid(c):
				hurt(c, float(def(id)["damage"]) * power(id)))


func _glowmote(id: String) -> void:
	p.lantern(float(def(id)["time"]), color(id))


func _mend(id: String) -> void:
	var n := float(def(id)["heal"]) * power(id)
	if GameState.health < GameState.max_health - 1.0:
		heal(n)
		FX.spell_aura(p, Color(0.6, 1.0, 0.6), 1.2, 0.9)
		return
	var best: Creature = null
	for t in GameState.tames:
		if is_instance_valid(t) and t.hp < t.max_hp and t.global_position.distance_to(p.global_position) < 15.0 and (best == null or t.hp / t.max_hp < best.hp / best.max_hp):
			best = t
	if best == null:
		last_error = "Nobody here is hurt"
		return
	best.hp = minf(best.max_hp, best.hp + n * 2.0)
	FX.spell_aura(best, Color(0.6, 1.0, 0.6), 1.2, 1.4)


func _set_right(id: String) -> void:
	var walls := 0
	for s in get_tree().get_nodes_in_group("structure"):
		if (s as Node3D).global_position.distance_to(p.global_position) < float(def(id)["radius"]) and s.hp < s.max_hp:
			s.hp = minf(s.max_hp, s.hp + s.max_hp * 0.35)
			FX.glint((s as Node3D).global_position, color(id), 1.0)
			walls += 1
	var worst := ""
	for g: String in GameState.gear.values() + [GameState.equipped]:
		if g != "" and GameState.durability(g) < 0.999 and (worst == "" or GameState.durability(g) < GameState.durability(worst)):
			worst = g
	if worst != "":
		GameState.made[worst]["dur"] = minf(1.0, GameState.durability(worst) + 0.5)
		GameState._gear_moved()
		Events.say("Your %s looks almost new" % GameData.item_name(worst))
	elif walls == 0:
		last_error = "Nothing here is broken"
		return
	Sound.play("build", p.global_position, 1.2)


func _blink(id: String) -> void:
	var dir: Vector3 = p._forward()
	if not flying and dir.y < 0.15:            # along the ground, however you look at it
		dir.y = 0.05
		dir = dir.normalized()
	var from: Vector3 = p.global_position
	var q := PhysicsRayQueryParameters3D.create(from + Vector3.UP * 1.1, from + Vector3.UP * 1.1 + dir * float(def(id)["length"]), 1 | 8)
	q.exclude = [p.get_rid()]
	var hit: Dictionary = p.get_world_3d().direct_space_state.intersect_ray(q)
	var to: Vector3 = (hit["position"] as Vector3) - dir * 0.9 if hit else from + Vector3.UP * 1.1 + dir * float(def(id)["length"])
	to.y -= 1.0
	if not p.in_undercroft:
		to.y = maxf(to.y, GameData.height(to.x, to.z) + 0.1)
	for at: Vector3 in [from, to]:
		FX.spell_beam(at, color(id), 4.0, 0.35)
		FX.glint(at + Vector3.UP, color(id), 2.0)
	p.global_position = to
	p.velocity = Vector3.ZERO
	p.invuln = maxf(p.invuln, 0.25)
	Sound.play("shimmer", to, 1.5)


func _quicken(id: String) -> void:
	GameState.add_buff("swift", 1.33, float(def(id)["time"]))
	GameState.add_buff("haste", 1.33, float(def(id)["time"]))
	FX.spell_aura(p, color(id), 1.6, 1.0)


func _rejuvenate(id: String) -> void:
	regen_t = float(def(id)["time"])
	FX.spell_ring(p.global_position + Vector3.UP * 0.2, Color(0.6, 1.0, 0.6), float(def(id)["radius"]), 0.8)


func _recall(id: String) -> void:
	var to := Vector3(0, GameData.height(0, 0) + 2.0, 8)
	var built := get_tree().get_nodes_in_group("structure")
	if not built.is_empty():
		var s: Node3D = built[-1]
		to = s.global_position + Vector3(2.5, 0, 2.5)
		to.y = maxf(GameData.height(to.x, to.z), s.global_position.y) + 1.5
	FX.spell_beam(p.global_position, color(id), 24.0, 0.8)
	p.global_position = to
	p.velocity = Vector3.ZERO
	FX.spell_beam(to, color(id), 24.0, 0.8)


func _slow_time(id: String) -> void:
	slow_time_t = float(def(id)["time"])
	Creature.time_rate = float(def(id)["rate"])
	FX.spell_fx += 1
	VFX.time_ripple(p, color(id), slow_time_t)
	Sound.play("heartbeat", p.global_position, 0.6, 6.0)
	if _tint == null:
		var cl := CanvasLayer.new()
		cl.layer = 0
		_tint = ColorRect.new()
		_tint.color = Color(0.25, 0.4, 0.75, 0.0)
		_tint.set_anchors_preset(Control.PRESET_FULL_RECT)
		_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cl.add_child(_tint)
		add_child(cl)
	_tint.create_tween().tween_property(_tint, "color:a", 0.2, 0.4)


func _time_back() -> void:
	slow_time_t = 0.0
	Creature.time_rate = 1.0
	if _tint:
		_tint.create_tween().tween_property(_tint, "color:a", 0.0, 0.5)


# ------------------------------------------------------------------ gloom

func _drowse(id: String) -> void:
	var c := victim(40.0)
	FX.projectile("shadow_bolt", _hand(), _heart(c) if c else aim(35.0), 45.0)
	if c:
		hurt(c, 1.0, float(def(id)["torpor"]) * power(id))


func _sip(id: String) -> void:
	var c := victim(20.0)
	if c == null:
		_nobody()
		return
	AFX.tether(c, p, Color(0.85, 0.15, 0.3), 0.5)
	var dmg := float(def(id)["damage"]) * power(id)
	hurt(c, dmg)
	heal(dmg * 0.6)


func _veil(id: String) -> void:
	veil_t = float(def(id)["time"])
	if p.body:
		AFX.veil(p.body, true)
	FX.puff(p.global_position + Vector3.UP, Color(0.2, 0.12, 0.28, 0.9), 2.0)
	for c: Creature in foes(p.global_position, 30.0):
		if c.target == p and not c.is_boss():
			c.target = null
			c.state = Creature.State.WANDER


func _dread(id: String) -> void:
	AFX.burst(p.global_position + Vector3.UP, "smoke", float(def(id)["radius"]) * 0.6, color(id))
	FX.spell_ring(p.global_position + Vector3.UP * 0.2, color(id), float(def(id)["radius"]), 0.6)
	Sound.play("call_quad", p.global_position, 0.45, 3.0)
	for c: Creature in foes(p.global_position, float(def(id)["radius"])):
		if c.is_boss() or c.state == Creature.State.UNCONSCIOUS:
			continue
		c.target = p
		c.state = Creature.State.FLEE
		c.calm_t = maxf(c.calm_t, float(def(id)["time"]))


func _drain_life(id: String) -> void:
	_join(id)


func _subdue(id: String) -> void:
	_join(id)


func _join(id: String) -> void:
	var c := victim(28.0)
	if c == null or c.state == Creature.State.UNCONSCIOUS:
		_nobody()
		return
	channel = {"id": id, "c": c, "t": float(def(id)["time"]), "tick": 0.0}
	var mine := channel
	var from: Node3D = c if id == "drain_life" else p
	var to: Node3D = p if id == "drain_life" else c
	channel["fx"] = VFX.tether(from, to, color(id), float(def(id)["time"]) + 0.2, func() -> bool: return is_same(channel, mine))
	Sound.play("heartbeat", c.global_position, 0.8, 4.0)


func _tick_channel(dt: float) -> void:
	if channel.is_empty():
		return
	var id := str(channel["id"])
	var alive: bool = is_instance_valid(channel["c"]) and (channel["c"] as Creature).state != Creature.State.DEAD
	if not alive or (channel["c"] as Creature).global_position.distance_to(p.global_position) > 36.0:
		channel = {}
		return
	var c := channel["c"] as Creature
	channel["t"] = float(channel["t"]) - dt
	channel["tick"] = float(channel["tick"]) - dt
	if float(channel["tick"]) <= 0.0:
		channel["tick"] = 0.5
		if not channel.has("fx"):
			AFX.tether(c if id == "drain_life" else p, p if id == "drain_life" else c, color(id), 0.55)
		else:
			VFX.spray(c.global_position + Vector3.UP * 1.0, color(id), 8, 2.0, 0.22, 0.4)
		c.slow_t = maxf(c.slow_t, 0.8)
		if id == "drain_life":
			var dmg := float(def(id)["damage"]) * power(id)
			hurt(c, dmg)
			heal(dmg * 0.5)
		elif c.is_boss():
			hurt(c, 30.0 * power(id))
			c.stagger = maxf(c.stagger, 0.3)
		elif c.is_in_group("bandit"):        # their will breaks, not their head: they change sides
			hold(c, 0.8)
			c.bend(1.0 / 7.0)
			if c.tamed:
				channel = {}
				return
		else:
			hold(c, 0.8)
			hurt(c, 0.0, c.max_torpor / 7.0)
			if c.state == Creature.State.UNCONSCIOUS:
				c.torpor = c.max_torpor
				c.taming = maxf(c.taming, c.taming_needed * 0.33)
				c._update_label()
				FX.spell_aura(c, color(id), 1.6, 1.6)
				channel = {}
				return
	if float(channel["t"]) <= 0.0:
		channel = {}


# ------------------------------------------------------------------ things that last

func _enchant(id: String) -> void:
	var slot := str(def(id)["enchant"])
	if slot == "weapon" and GameState.equipped == "":
		last_error = "Take a weapon in your hand first"
		return
	GameState.enchants[slot] = {"id": id, "t": float(def(id)["time"])}
	FX.spell_aura(p, color(id), 1.4, 0.8)
	Sound.play("shimmer", p.global_position, 0.8)
	Events.gear_changed.emit()


func _burning_edge(id: String) -> void: _enchant(id)
func _rimed_edge(id: String) -> void: _enchant(id)
func _storm_edge(id: String) -> void: _enchant(id)
func _leeching_edge(id: String) -> void: _enchant(id)
func _ironbark(id: String) -> void: _enchant(id)


func _second_breath(id: String) -> void:
	GameState.enchants["soul"] = {"id": id, "t": float(def(id)["time"])}
	FX.spell_beam(p.global_position, color(id), 12.0, 1.0)
	Events.say("Something waits for you, a little way off, and will wait half an hour.")


## Called when the walker would die: Second Breath spends itself instead.
func refuse_death() -> bool:
	if not GameState.enchants.has("soul"):
		return false
	GameState.enchants.erase("soul")
	GameState.health = GameState.max_health * 0.6
	p.invuln = 2.0
	FX.spell_beam(p.global_position, color("second_breath"), 20.0, 1.0)
	for c: Creature in foes(p.global_position, 8.0):
		shove(c, c.global_position - p.global_position, 14.0)
	Events.say("Not yet.")
	return true


## A blow with an enchanted weapon.
func edge(c: Creature, dmg: float) -> void:
	var id := str(GameState.enchants.get("weapon", {}).get("id", ""))
	match id:
		"burning_edge":
			burn(c, 5.0 * power(id), 4.0)
			FX.sparks(_heart(c), Vector3.UP, 1.0)
		"rimed_edge":
			c.slow_t = maxf(c.slow_t, 2.5)
			hurt(c, 6.0 * power(id))
			FX.puff(_heart(c), Color(0.75, 0.92, 1.0, 0.8), 0.7)
		"storm_edge":
			var n := 0
			for f: Creature in foes(c.global_position, 8.0):
				if f != c and n < 2:
					n += 1
					MFX.lightning(_heart(c), _heart(f), color(id), 0.05)
					hurt(f, dmg * 0.4)
		"leeching_edge":
			heal(dmg / 6.0)


func _tick_self(dt: float) -> void:
	feather_t = maxf(0.0, feather_t - dt)
	if flying:
		GameState.mana = maxf(0.0, GameState.mana - FLY_MANA * GameState.walker_bonus("spell_cost") * dt)
		if GameState.mana <= 0.0 or p.in_undercroft or p.riding:
			land()
			Events.say("Your flight runs out")
		elif Engine.get_physics_frames() % 6 == 0:
			FX.glint(p.global_position + Vector3(randf_range(-0.3, 0.3), 0.1, randf_range(-0.3, 0.3)), color("fly"), 0.7)
	if slow_time_t > 0.0:
		slow_time_t -= dt
		if slow_time_t <= 0.0:
			_time_back()
	if veil_t > 0.0:
		veil_t -= dt
		GameState.veil_t = 0.25
		GameState.veil_detect = 0.15
		if veil_t <= 0.0 and p.body:
			AFX.veil(p.body, false)
	if regen_t > 0.0:
		var was := int(regen_t)
		regen_t -= dt
		if int(regen_t) != was:
			var n := float(def("rejuvenate")["heal"]) * power("rejuvenate")
			heal(n)
			for t in GameState.tames:
				if is_instance_valid(t) and t.global_position.distance_to(p.global_position) < float(def("rejuvenate")["radius"]):
					t.hp = minf(t.max_hp, t.hp + n * 2.0)
					FX.glint(t.global_position + Vector3.UP, Color(0.6, 1.0, 0.6), 1.2)


func _tick_zones(dt: float) -> void:
	for z: Dictionary in zones.duplicate():
		z["t"] = float(z["t"]) - dt
		z["tick"] = float(z["tick"]) - dt
		var id := str(z["id"])
		var node: Node3D = z["node"]
		match str(z["kind"]):
			"storm":
				var here := foes(node.global_position, 13.0)
				if not here.is_empty():       # it walks after them
					var to: Vector3 = here[0].global_position - node.global_position
					to.y = 0.0
					node.global_position += to.limit_length(2.2 * dt)
				node.global_position.y = ground(node.global_position).y
				node.rotation.y += dt * 0.7
				for c: Creature in here:
					if not c.is_boss():
						var inward := node.global_position - c.global_position
						inward.y = 0.0
						if inward.length() > 2.5:
							c.global_position += inward.normalized() * 1.6 * dt
					soak(c, 2.0)
				if float(z["tick"]) <= 0.0:
					z["tick"] = 0.55
					var top := node.global_position + Vector3(randf_range(-3, 3), 11, randf_range(-3, 3))
					if here.is_empty():
						MFX.lightning(top, ground(node.global_position + Vector3(randf_range(-7, 7), 0, randf_range(-7, 7))), color(id), 0.07)
					else:
						_strike(here[randi() % here.size()], top, id, float(def(id)["damage"]) * power(id) / 1.5)
					Sound.play("breath_spark", node.global_position, randf_range(0.5, 0.8), 2.0)
			"wave":
				node.global_position += (z["dir"] as Vector3) * 14.0 * dt
				node.global_position.y = ground(node.global_position).y
				node.scale.y = clampf(minf(float(z["t"]) * 2.5, (2.6 - float(z["t"])) * 5.0 + 0.2), 0.05, 1.0)
				if float(z["tick"]) <= 0.0:
					z["tick"] = 0.12
					FX.puff(node.global_position + node.global_transform.basis.x * randf_range(-7, 7) + Vector3.UP * 0.5, Color(0.85, 0.94, 1.0, 0.8), 1.8, true)
					if randf() < 0.4:
						VFX.foam(node.global_position + node.global_transform.basis.z * 2.5, 16.0)
				for c: Creature in foes(node.global_position, 9.0):
					var rel := c.global_position - node.global_position
					if absf(rel.dot(z["dir"])) < 2.2 and not (z["hit"] as Dictionary).has(c.get_instance_id()):
						z["hit"][c.get_instance_id()] = true
						soak(c, 14.0)
						hurt(c, float(def(id)["damage"]) * power(id))
						shove(c, z["dir"], 15.0)
			"quake":
				if float(z["tick"]) <= 0.0:
					z["tick"] = 0.9
					var at: Vector3 = z["at"]
					var r := float(def(id)["radius"])
					FX.add_shake(0.8)
					FX.spell_ring(at + Vector3.UP * 0.2, color(id), r, 0.8)
					Sound.play("boom", at, 0.5, 4.0)
					for i in 8:
						var a := randf() * TAU
						FX.debris(ground(at + Vector3(cos(a), 0, sin(a)) * randf_range(3.0, r)), "chips", 1.5, 1.0)
					for i in 5:
						var b := randf() * TAU
						VFX.shard(at + Vector3(cos(b), 0, sin(b)) * randf_range(2.5, r * 0.9), randf_range(1.4, 3.2))
					for c: Creature in foes(at, r):
						hurt(c, float(def(id)["damage"]) * power(id))
						if not c.is_boss():
							c.stagger = maxf(c.stagger, 0.8)
					for h: Node in _things(at, 12.0, is_rock).slice(0, 8):
						p.show_haul(h.harvest(120.0, "iron_pick", 0.6, Mining.spell_power("worldshake")), (h as Node3D).global_position)
		if float(z["t"]) <= 0.0:
			zones.erase(z)
			if node:
				node.queue_free()


func _exit_tree() -> void:
	Creature.time_rate = 1.0
	for f in fires:
		if is_instance_valid(f):
			f.queue_free()
