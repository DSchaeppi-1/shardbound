extends StaticBody3D
## Quest giver standing in a guild district. Shows "!" when a quest is
## available and "?" when one is ready to turn in. E opens the quest dialog.

var guild: Dictionary = {}
var marker: Label3D


func setup(g: Dictionary) -> void:
	guild = g
	add_to_group("interactable")
	add_to_group("guild_npc")
	collision_layer = 1
	var t: Array = g["tint"]
	var robe := StandardMaterial3D.new()
	robe.albedo_color = Color(t[0], t[1], t[2]).darkened(0.2)
	var bm := CapsuleMesh.new()
	bm.radius = 0.42
	bm.height = 1.9
	var b := MeshInstance3D.new()
	b.mesh = bm
	b.material_override = robe
	b.position.y = 0.95
	add_child(b)
	var hm := SphereMesh.new()
	hm.radius = 0.24
	hm.height = 0.48
	var h := MeshInstance3D.new()
	h.mesh = hm
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(0.8, 0.66, 0.55)
	h.material_override = skin
	h.position.y = 2.05
	add_child(h)
	# Guild banner.
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.05; pm.bottom_radius = 0.05; pm.height = 4.0
	pole.mesh = pm
	pole.position = Vector3(1.2, 2.0, 0)
	add_child(pole)
	var flag := MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(0.05, 1.4, 0.9)
	flag.mesh = fm
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(t[0], t[1], t[2])
	fmat.emission_enabled = true
	fmat.emission = Color(t[0], t[1], t[2]) * 0.4
	flag.material_override = fmat
	flag.position = Vector3(1.2, 3.2, 0.48)
	add_child(flag)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.45
	cap.height = 1.9
	cs.shape = cap
	cs.position.y = 0.95
	add_child(cs)
	var name_l := Label3D.new()
	name_l.text = "%s\n<%s>" % [g["npc"], g["name"]]
	name_l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_l.font_size = 40
	name_l.pixel_size = 0.005
	name_l.outline_size = 10
	name_l.position.y = 2.7
	add_child(name_l)
	marker = Label3D.new()
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.font_size = 140
	marker.pixel_size = 0.006
	marker.outline_size = 16
	marker.modulate = Color(1.0, 0.85, 0.1)
	marker.no_depth_test = true
	marker.position.y = 3.7
	add_child(marker)
	Events.quest_updated.connect(refresh)
	Events.inventory_changed.connect(refresh)
	refresh()


func ready_quests() -> Array:
	var out: Array = []
	for key in GameState.active_quests:
		if GameState.active_quests[key]["guild"] == guild["id"] and GameState.quest_ready(key):
			out.append(key)
	return out


func refresh() -> void:
	if ready_quests().size() > 0:
		marker.text = "?"
	elif GameState.available_quests(guild["id"]).size() > 0:
		marker.text = "!"
	else:
		marker.text = ""


func interact(_player: Node) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud:
		hud.open_npc(self)
