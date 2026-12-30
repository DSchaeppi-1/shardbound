extends Node
## Base upkeep: structure decay and wild raids.
## Decay - every structure counts time the player spends away (> DECAY_NEAR m);
##   past its tier's "decay_hours" (building.json) it crumbles. Visiting resets it.
## Raids - every "raids.interval" s, if the player is near a base of at least
##   "raids.min_structures" pieces, a pack of local wild creatures attacks it.

const TICK := 5.0
const DECAY_NEAR := 80.0

var player: Node3D
var spawner: Node3D
var _tick := TICK
var _raid_timer := 0.0


func _ready() -> void:
	_raid_timer = _cfg("interval", 900.0)


func _cfg(key: String, d: float) -> float:
	return float(GameData.building.get("raids", {}).get(key, d))


func _process(dt: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	_tick -= dt
	if _tick <= 0.0:
		decay_tick((TICK - _tick) * Settings.rule("decay"))
		_tick = TICK
	_raid_timer -= dt * Settings.rule("raids")
	if _raid_timer <= 0.0:
		_raid_timer = _cfg("interval", 900.0)
		start_raid()


static func decay_seconds(tier_id: String) -> float:
	return float(GameData.building["tiers"][tier_id].get("decay_hours", 4.0)) * 3600.0


func decay_tick(elapsed: float) -> int:
	var removed := 0
	var BS := preload("res://scripts/player/building_system.gd")
	for s in GameState.structures.duplicate():
		if not is_instance_valid(s):
			continue
		if s.global_position.distance_to(player.global_position) < DECAY_NEAR:
			s.idle = 0.0
			continue
		s.idle += elapsed
		if s.idle > decay_seconds(s.tier_id):
			BS.remove_piece(s)
			removed += 1
	if removed > 0:
		Events.say("%d unattended structures crumbled" % removed)
	return removed


## Base = structures within raids.radius of the player. Returns spawned raiders.
func start_raid() -> Array:
	var radius := _cfg("radius", 60.0)
	var near: Array = []
	var center := Vector3.ZERO
	for s in GameState.structures:
		if is_instance_valid(s) and s.global_position.distance_to(player.global_position) < radius:
			near.append(s)
			center += s.global_position
	if near.size() < int(_cfg("min_structures", 6.0)):
		return []
	center /= near.size()
	var g := GameData.guild_at(center.x, center.z)
	if g.is_empty():
		return []   # the plaza is a safe zone
	var pool: Array = GameData.fit_for(g["creatures"], center.x, center.z)
	if pool.is_empty():
		return []
	var n := int(_cfg("base_size", 2.0)) + GameState.level / 10
	var raiders: Array = []
	var a0 := randf() * TAU
	for i in n:
		var a := a0 + randf_range(-0.4, 0.4)
		var p := center + Vector3(cos(a), 0, sin(a)) * _cfg("spawn_dist", 45.0)
		var c := Creature.new()
		c.setup(pool[randi() % pool.size()], Creature.roll_level(p))
		spawner.add_child(c)
		c.global_position = Vector3(p.x, GameData.height(p.x, p.z) + 1.0, p.z)
		c.set_meta("raider", true)
		var best: Node3D = null
		for s in near:
			if best == null or s.global_position.distance_to(c.global_position) < best.global_position.distance_to(c.global_position):
				best = s
		c.target = best
		c.state = Creature.State.CHASE
		raiders.append(c)
	Events.say("A %s raid is attacking your base!" % g["name"])
	return raiders
