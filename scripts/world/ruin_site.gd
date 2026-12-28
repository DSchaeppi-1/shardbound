extends Node3D
## Ancient ruin: a broken colonnade and fallen arch, overgrown, around a
## floating memory shard. Read it (E) to add a page of the Accord's story to
## your journal, plus XP and a breath of mana. Each shard is read once.

var shard_index := 0
var read := false
var _shard: MeshInstance3D
var pillar: Node3D = null         # rare-loot light while the memory is unread
var _t := 0.0


func setup(index: int, streamer: Node) -> void:
	shard_index = index
	add_to_group("interactable")
	add_to_group("ruin_site")
	read = GameState.lore_read.has(index)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9000 + index
	var stone: Material = streamer.textured_mat("res://assets/textures/terrain/rock_face", Color(1.25, 1.22, 1.15), 0.4) if streamer else null
	if stone == null:
		var sm := StandardMaterial3D.new()
		sm.albedo_color = Color(0.6, 0.58, 0.54)
		stone = sm
	var moss := StandardMaterial3D.new()
	moss.albedo_color = Color(0.22, 0.38, 0.16)
	moss.roughness = 1.0
	# Plinth.
	_box(Vector3(9.0, 0.5, 6.0), Vector3(0, 0.15, 0), stone, Vector3.ZERO)
	# Colonnade: some standing, some broken, one fallen.
	for k in 6:
		var x := -3.6 + k * 1.45
		for zz in [-2.3, 2.3]:
			var h := rng.randf_range(1.2, 4.6) if rng.randf() < 0.8 else 0.0
			if h <= 0.0:
				var fallen := _cyl(0.32, 3.6, Vector3(x + 1.0, 0.75, zz + rng.randf_range(-0.6, 0.6)), stone)
				fallen.rotation = Vector3(0, rng.randf() * PI, PI / 2)
				continue
			_cyl(0.34, h, Vector3(x, 0.4 + h * 0.5, zz), stone)
			if h > 4.0:
				_box(Vector3(0.9, 0.3, 0.9), Vector3(x, 0.4 + h + 0.15, zz), stone, Vector3.ZERO)
			if rng.randf() < 0.5:
				var mm := _cyl(0.37, h * 0.35, Vector3(x, 0.4 + h * 0.2, zz), moss)
				mm.scale = Vector3(1, 1, 1)
	# A lintel still bridging two columns, cracked.
	_box(Vector3(3.2, 0.45, 0.7), Vector3(-2.9, 4.9, -2.3), stone, Vector3(0, 0, 0.06))
	# Memory shard.
	var cm := StandardMaterial3D.new()
	cm.albedo_color = Color(0.85, 0.9, 1.0, 0.85)
	cm.emission_enabled = true
	cm.emission = Color(0.65, 0.8, 1.0)
	cm.emission_energy_multiplier = 2.2
	cm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var pm := PrismMesh.new()
	pm.size = Vector3(0.45, 1.0, 0.45)
	_shard = MeshInstance3D.new()
	_shard.mesh = pm
	_shard.material_override = cm
	_shard.position = Vector3(0, 1.8, 0)
	add_child(_shard)
	if not read:
		pillar = FX.loot_pillar(self, "rare", 28.0)
	var l := OmniLight3D.new()
	l.light_color = Color(0.65, 0.8, 1.0)
	l.light_energy = 1.0
	l.omni_range = 6.0
	l.position = Vector3(0, 1.8, 0)
	l.distance_fade_enabled = true
	l.distance_fade_begin = 80.0
	l.distance_fade_length = 20.0
	_shard.add_child(l)
	_shard.visible = not read


func _process(dt: float) -> void:
	_t += dt
	if _shard and _shard.visible:
		_shard.rotation.y += dt * 0.8
		_shard.position.y = 1.8 + sin(_t * 1.5) * 0.12


func _box(size: Vector3, at: Vector3, mat: Material, rot: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = mat
	mi.position = at
	mi.rotation = rot
	add_child(mi)
	return mi


func _cyl(r: float, h: float, at: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r * 0.92
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 10
	mi.mesh = c
	mi.material_override = mat
	mi.position = at
	add_child(mi)
	return mi


func interact_label() -> String:
	return "Recall the memory" if read else "Touch the memory stone"


func interact(_player: Node) -> void:
	var shards: Array = GameData.lore_cfg.get("shards", [])
	if shard_index >= shards.size():
		return
	var e: Dictionary = shards[shard_index]
	if read:
		Events.say("\"%s\" - you remember: %s" % [e["title"], e["text"]])
		return
	read = true
	GameState.lore_read.append(shard_index)
	GameState.notify("remember", "shard")
	_shard.visible = false
	if is_instance_valid(pillar):
		pillar.queue_free()
	GameState.gain_xp(150)
	GameState.mana = minf(GameState.max_mana(), GameState.mana + 30.0)
	FX.play("mind_nova", global_position + Vector3.UP * 1.8, 1.0)
	Sound.play("chime", global_position)
	Events.say("Memory shard %d/%d - \"%s\": %s" % [GameState.lore_read.size(), shards.size(), e["title"], e["text"]])
