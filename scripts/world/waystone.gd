extends StaticBody3D
## M24 waystone: a standing stone with a glowing rune and a floating shard.
## Walk past it to attune; E at any waystone opens the travel list to every
## attuned one (hud.gd "travel"). See GameData.waystone_sites().

const ATTUNE_R := 14.0
var info: Dictionary = {}
var _gem: MeshInstance3D = null
var _t := 0.0


func setup(w: Dictionary) -> void:
	info = w
	add_to_group("travel_stone")
	add_to_group("interactable")
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.5, 0.5, 0.54)
	stone.roughness = 0.9
	var base := CylinderMesh.new()
	base.top_radius = 1.6
	base.bottom_radius = 1.9
	base.height = 0.5
	base.radial_segments = 8
	_part(base, stone, Vector3(0, 0.15, 0))
	var pillar := CylinderMesh.new()
	pillar.top_radius = 0.38
	pillar.bottom_radius = 0.6
	pillar.height = 3.6
	pillar.radial_segments = 4
	var pm := _part(pillar, stone, Vector3(0, 2.2, 0))
	pm.rotation.y = PI / 4
	var rune := StandardMaterial3D.new()
	rune.albedo_color = Color(0.4, 0.8, 1.0)
	rune.emission_enabled = true
	rune.emission = Color(0.4, 0.8, 1.0)
	rune.emission_energy_multiplier = 1.5
	var band := BoxMesh.new()
	band.size = Vector3(0.95, 0.12, 0.95)
	for y in [1.4, 2.6]:
		var bm := _part(band, rune, Vector3(0, y, 0))
		bm.rotation.y = PI / 4
	var gem := PrismMesh.new()
	gem.size = Vector3(0.5, 0.9, 0.5)
	_gem = _part(gem, rune, Vector3(0, 4.6, 0))
	var l := OmniLight3D.new()
	l.light_color = Color(0.5, 0.8, 1.0)
	l.light_energy = 1.4
	l.omni_range = 9.0
	l.position = Vector3(0, 4.2, 0)
	add_child(l)
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.7
	cyl.height = 4.0
	cs.shape = cyl
	cs.position.y = 2.0
	add_child(cs)
	var lab := Label3D.new()
	lab.text = str(w["name"])
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.font_size = 34
	lab.pixel_size = 0.004
	lab.outline_size = 9
	lab.position.y = 5.6
	lab.visibility_range_end = 30.0
	add_child(lab)
	_dim(not GameState.waystones_known.has(str(w["id"])))


func _part(m: Mesh, mat: Material, at: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.position = at
	add_child(mi)
	return mi


func _dim(off: bool) -> void:
	if _gem:
		var m: StandardMaterial3D = _gem.material_override
		m.emission_energy_multiplier = 0.25 if off else 1.6


func interact_label() -> String:
	return "Travel from %s" % info.get("name", "the waystone") if GameState.waystones_known.has(str(info.get("id", ""))) else ""


func interact(_p: Node) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("open_travel"):
		hud.open_travel(str(info["id"]))


func _process(dt: float) -> void:
	_t += dt
	if _gem:
		_gem.position.y = 4.6 + sin(_t * 1.7) * 0.15
		_gem.rotation.y = _t * 0.8
	if int(_t * 4.0) % 2 != 0:
		return
	var pl := get_tree().get_first_node_in_group("player") as Node3D
	if pl and not GameState.waystones_known.has(str(info["id"])) and pl.global_position.distance_to(global_position) < ATTUNE_R:
		attune()


func attune() -> void:
	if GameState.waystones_known.has(str(info["id"])):
		return
	GameState.waystones_known.append(str(info["id"]))
	_dim(false)
	FX.spell_ring(global_position, Color(0.5, 0.85, 1.0), 6.0, 0.8)
	FX.play("light_nova", global_position + Vector3.UP * 3.0, 1.0)
	Sound.play("chime", global_position)
	Events.say("Waystone attuned: %s (E to travel)" % info["name"])
