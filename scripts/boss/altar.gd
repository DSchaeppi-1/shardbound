extends StaticBody3D
## Summoning altar at the far end of each guild district. Offer the guild's
## sigil (earned from the "Prove Your Worth" quest) to call its guardian boss.

var guild: Dictionary = {}
var boss_alive: Node = null
var arena: Node3D = null


func setup(g: Dictionary) -> void:
	guild = g
	add_to_group("interactable")
	add_to_group("boss_altar")
	var t: Array = g["tint"]
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.35, 0.33, 0.38)
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(t[0], t[1], t[2])
	glow.emission_enabled = true
	glow.emission = Color(t[0], t[1], t[2])
	glow.emission_energy_multiplier = 2.0
	var base := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 3.0; bm.bottom_radius = 3.6; bm.height = 1.2
	base.mesh = bm
	base.material_override = stone
	base.position.y = 0.6
	add_child(base)
	for i in 4:
		var a := i * TAU / 4.0
		var pillar := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.6, 5.0, 0.6)
		pillar.mesh = pm
		pillar.material_override = stone
		pillar.position = Vector3(cos(a) * 2.6, 3.0, sin(a) * 2.6)
		add_child(pillar)
	var orb := MeshInstance3D.new()
	var om := SphereMesh.new()
	om.radius = 0.7; om.height = 1.4
	orb.mesh = om
	orb.material_override = glow
	orb.position.y = 2.6
	add_child(orb)
	var light := OmniLight3D.new()
	light.light_color = Color(t[0], t[1], t[2])
	light.light_energy = 3.0
	light.omni_range = 14.0
	light.position.y = 3.0
	add_child(light)
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 3.3; cyl.height = 1.2
	cs.shape = cyl
	cs.position.y = 0.6
	add_child(cs)
	var l := Label3D.new()
	l.text = "Altar of %s\nGuardian: %s" % [g["name"], GameData.bosses[g["boss"]]["name"]]
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 48
	l.pixel_size = 0.006
	l.outline_size = 10
	l.position.y = 6.2
	add_child(l)
	arena = preload("res://scripts/boss/arena.gd").new()
	arena.name = "Arena"
	add_child(arena)
	arena.setup(g["boss"], Color(t[0], t[1], t[2]))
	l.text += "\n" + arena.title()


func interact_label() -> String:
	return "Guardian altar: offer a sigil"


func interact(_player: Node) -> void:
	var bdef: Dictionary = GameData.bosses[guild["boss"]]
	var sigil: String = bdef["summon_item"]
	if boss_alive and is_instance_valid(boss_alive):
		Events.say("The guardian is already here!")
		return
	if not GameState.remove_item(sigil):
		Events.say("The altar needs a %s. Earn it from %s." % [GameData.item_name(sigil), guild["npc"]])
		return
	summon()


func summon() -> Node:
	var boss := preload("res://scripts/boss/boss.gd").new()
	boss.setup(guild["boss"], 60)
	boss.arena_center = global_position
	get_parent().add_child(boss)
	boss.global_position = arena.spawn_point()
	boss_alive = boss
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if p and arena.contains(p.global_position):
		arena.seal(true)
	Events.boss_spawned.emit(boss)
	Events.say("%s has awoken!" % boss.def["name"])
	return boss
