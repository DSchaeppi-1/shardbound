extends Node
## Night hunters: after dark, outside the cities and the plaza, a pack of the
## district's carnivores (a few levels above the locals, eyes burning red)
## stalks and hunts the player. One pack at a time; packs melt back into the
## dark at dawn. The night is when the world is most dangerous.

const NIGHT_START := 0.6          # main.night_level threshold
const PACK_INTERVAL := 150.0      # seconds between packs
const SPAWN_DIST := 48.0
const LEVEL_BONUS := 3

var main: Node
var pack: Array = []
var packs_sent := 0
var _cool := 40.0


func _process(dt: float) -> void:
	tick(dt)


func hunting_ground(p: Vector3) -> Dictionary:
	var g := GameData.guild_at(p.x, p.z)
	if g.is_empty() or str(g["biome"]) == "city":
		return {}
	return g


func tick(dt: float) -> void:
	if main == null or main.player == null or not is_instance_valid(main.player):
		return
	var pl: Node3D = main.player
	for c in pack.duplicate():
		if not is_instance_valid(c) or c.state == Creature.State.DEAD or c.tamed:
			pack.erase(c)
	var night: float = main.night_level
	if night < NIGHT_START * 0.5 and not pack.is_empty():
		_dawn()
		return
	if night < NIGHT_START or pl.get("in_undercroft") or not pack.is_empty():
		return
	_cool -= dt
	if _cool > 0.0:
		return
	_cool = PACK_INTERVAL
	release_pack()


## Spawn a hunting pack around the player. Returns the hunters.
func release_pack() -> Array:
	var pl: Node3D = main.player
	var g := hunting_ground(pl.global_position)
	if g.is_empty():
		return []
	var hunters: Array = []
	for sid in GameData.fit_for(g.get("creatures", []), pl.global_position.x, pl.global_position.z):
		var d: Dictionary = GameData.species.get(sid, {})
		if d.get("diet", "") == "carnivore" and d.get("temperament", "") in ["aggressive", "territorial"]:
			hunters.append(sid)
	if hunters.is_empty():
		return []
	var a0 := randf() * TAU
	var n := 2 + GameState.level / 15
	for i in n:
		var a := a0 + randf_range(-0.6, 0.6)
		var p: Vector3 = pl.global_position + Vector3(cos(a), 0, sin(a)) * SPAWN_DIST
		var c := Creature.new()
		c.setup(hunters[randi() % hunters.size()], Creature.roll_level(p) + LEVEL_BONUS)
		main.spawner.add_child(c)
		c.global_position = Vector3(p.x, GameData.height(p.x, p.z) + 1.0, p.z)
		c.set_meta("night_hunter", true)
		_burning_eyes(c)
		c.target = pl
		c.state = Creature.State.CHASE
		pack.append(c)
	packs_sent += 1
	Events.say("Something is hunting you in the dark...")
	Sound.call_for(pack[0], "aggro")
	return pack


func _burning_eyes(c: Creature) -> void:
	var em := StandardMaterial3D.new()
	em.albedo_color = Color(1.0, 0.25, 0.1)
	em.emission_enabled = true
	em.emission = Color(1.0, 0.2, 0.05)
	em.emission_energy_multiplier = 9.0
	c.body._eye_mat = em
	if c.body.head:
		var glow := OmniLight3D.new()
		glow.light_color = Color(1.0, 0.15, 0.05)
		glow.light_energy = 1.6
		glow.omni_range = 1.4
		glow.position = Vector3(0, 0.1, 0.3)
		c.body.head.add_child(glow)
	for mi in c.body.find_children("*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D)
		if m.mesh is SphereMesh and (m.mesh as SphereMesh).radius < 0.1 and m.material_override and (m.material_override as StandardMaterial3D).roughness <= 0.1 and (m.material_override as StandardMaterial3D).albedo_color.r > 0.9:
			m.material_override = em


func _dawn() -> void:
	for c in pack:
		if is_instance_valid(c) and c.state != Creature.State.DEAD:
			c.state = Creature.State.DEAD
			c.body.dissolve(1.5)
			c.get_tree().create_timer(1.6).timeout.connect(c.queue_free)
	pack.clear()
	Events.say("Dawn breaks; the night hunters slink away")
