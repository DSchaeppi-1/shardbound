extends Node3D
## Keeps a population of wild creatures around the player, chosen from the
## species list of whichever guild district they stand in. Wild creatures far
## from the player are despawned; tames are never touched.

@export var max_wild := 30   # M21: was 36; day / night activity splits the roster too
@export var spawn_min := 45.0
@export var spawn_max := 150.0
@export var despawn_dist := 230.0

var herds_spawned := 0     # tests
var target: Node3D
var streamer: Node
var _tick := 0.0


var last_usec := 0      # cost of the last frame (bench)


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_process_inner(dt)
	last_usec = Time.get_ticks_usec() - t0


func _process_inner(dt: float) -> void:
	if target == null:
		return
	_join_herd()
	_tick -= dt
	if _tick > 0.0:
		return
	_tick = 0.5
	var wild := 0
	for n in get_children():
		var c := n as Creature
		if c == null or c.tamed:
			continue
		if c.global_position.distance_to(target.global_position) > despawn_dist:
			c.queue_free()
		else:
			wild += 1
	if target.get("in_undercroft"):
		return
	if wild < room():
		spawn_one()


## How many wild ones may be about (a world rule scales it).
func room() -> int:
	return roundi(max_wild * Settings.rule("wild_number"))


func spawn_one() -> Creature:
	var a := randf() * TAU
	var d := randf_range(spawn_min, spawn_max)
	var p := target.global_position + Vector3(cos(a) * d, 0, sin(a) * d)
	if Vector2(p.x, p.z).length() > GameData.WORLD_RADIUS - GameData.BORDER_WIDTH:
		return null
	if streamer and not streamer.is_loaded_at(p):
		return null
	var g := GameData.guild_at(p.x, p.z)
	if g.is_empty():
		return null   # the plaza is a safe zone
	if GameData.home_dist(p.x, p.z) < GameData.HOME_SAFE:
		return null   # so is the walker's own town
	var id := pick_species(g, p)
	if id == "":
		return null
	var c := Creature.new()
	c.setup(id, Creature.roll_level(p))
	add_child(c)
	c.global_position = Vector3(p.x, GameData.height(p.x, p.z) + 1.0, p.z)
	_spawn_herd(id, p, c.level, g)
	return c


## M21: most spawns are the district's own creatures; some are Wilds (roam
## everywhere) and, at night, Glassfallen (came down with the sky).
## creatures.json "pools": {name: {chance, night_chance, ids}}.
func pick_species(g: Dictionary, at := Vector3(0, 0, 9999)) -> String:
	var night := Creature.is_night()
	for pname in ["glassfallen", "wilds"]:
		var pl: Dictionary = GameData.creature_pools.get(pname, {})
		var ids: Array = pl.get("ids", []).filter(func(x): return GameData.species.has(x) and Creature.awake(GameData.species[x], night))
		ids = GameData.fit_for(ids, at.x, at.z)
		var ch := float(pl.get("night_chance" if night else "chance", 0.0))
		if not ids.is_empty() and randf() < ch:
			return ids[randi() % ids.size()]
	var pool: Array = GameData.fit_for(g["creatures"], at.x, at.z)
	if pool.is_empty():
		return ""
	var awake: Array = pool.filter(func(x): return GameData.species.has(x) and Creature.awake(GameData.species[x], night))
	if not awake.is_empty():
		pool = awake      # only what is awake at this hour (fall back to all if none)
	return pool[randi() % pool.size()]



## M24: grazers in the wilds come in herds (region "herd": [min, max]).
## Returns how many extra herd members were added.
func _spawn_herd(id: String, p: Vector3, lvl: int, g: Dictionary) -> int:
	var herd: Array = g.get("herd", [])
	var sd: Dictionary = GameData.species.get(id, {})
	if herd.size() != 2 or str(sd.get("diet", "")) != "herbivore" or not (str(sd.get("temperament", "")) in ["passive", "skittish", "territorial"]):
		return 0
	var made := 0
	var extra := randi_range(int(herd[0]), int(herd[1])) - 1
	for k in mini(extra, room() + 6 - get_child_count() - herd_queue.size()):
		var q := p + Vector3(randf_range(-9.0, 9.0), 0, randf_range(-9.0, 9.0))
		if not GameData.fluid_at(q.x, q.z).is_empty():
			continue
		herd_queue.append([id, q, clampi(lvl + randi_range(-1, 1), 1, 99)])
		made += 1
	return made


## Herd members queued by _spawn_herd, joining one a frame: a creature takes
## 3-15 ms to put together, so a whole herd at once was a 30 ms frame.
var herd_queue: Array = []


func _join_herd() -> void:
	while not herd_queue.is_empty():
		var e: Array = herd_queue.pop_front()
		var q: Vector3 = e[1]
		if q.distance_to(target.global_position) > despawn_dist or (streamer and not streamer.is_loaded_at(q)):
			continue                     # walked away before it arrived
		var m := Creature.new()
		m.setup(e[0], e[2])
		add_child(m)
		m.global_position = Vector3(q.x, GameData.height(q.x, q.z) + 1.0, q.z)
		herds_spawned += 1
		return
