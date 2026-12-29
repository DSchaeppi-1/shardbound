extends StaticBody3D
## Quest giver standing in a guild district. Shows "!" when a quest is
## available and "?" when one is ready to turn in. E opens the quest dialog.

var guild: Dictionary = {}
var marker: Label3D
var body: Node3D = null


var _anim_skip := 0.0


func _process(dt: float) -> void:
	if body == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_to(global_position) > 70.0:
		return      # nobody close enough to see it breathe
	body.animate(dt, 0.0, true)


func setup(g: Dictionary) -> void:
	guild = g
	add_to_group("interactable")
	add_to_group("guild_npc")
	collision_layer = 1
	var t: Array = g["tint"]
	var col := Color(t[0], t[1], t[2])
	# A Riftwalker-style rig in the guild's colours (idle, breathing).
	body = preload("res://scripts/player/skinned_body.gd").create(preload("res://scripts/player/skinned_body.gd").random_look(hash(str(g.get("id", "")))))   # art pass: skinned when available
	body.name = "Body"
	add_child(body)
	body.build(col.darkened(0.1))
	body.dress(GameData._load("outfits.json").get(str(g.get("id", "")), {}))   # M19 guild outfit
	body.scale = Vector3.ONE * 1.08
	# Guild banner: a cloth banner on a pole (same shader as the plaza banners).
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.2, 0.2, 0.22)
	metal.metallic = 0.8
	metal.roughness = 0.4
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.05; pm.bottom_radius = 0.07; pm.height = 4.2
	pole.mesh = pm
	pole.material_override = metal
	pole.position = Vector3(1.2, 2.1, 0)
	add_child(pole)
	var bar := MeshInstance3D.new()
	var barm := CylinderMesh.new()
	barm.top_radius = 0.035; barm.bottom_radius = 0.035; barm.height = 1.1
	bar.mesh = barm
	bar.material_override = metal
	bar.position = Vector3(1.2, 4.1, 0.55)
	bar.rotation.x = PI / 2
	add_child(bar)
	var q := QuadMesh.new()
	q.size = Vector2(0.95, 1.9)
	q.subdivide_width = 5
	q.subdivide_depth = 10
	var bmat := ShaderMaterial.new()
	bmat.shader = load("res://assets/shaders/banner.gdshader")
	bmat.set_shader_parameter("albedo", col)
	bmat.set_shader_parameter("trim", col.lightened(0.55))
	var flag := MeshInstance3D.new()
	flag.mesh = q
	flag.material_override = bmat
	flag.position = Vector3(1.22, 3.15, 0.55)
	flag.rotation.y = PI / 2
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


func interact_label() -> String:
	return "Talk to %s" % guild.get("npc", "the envoy")


func interact(_player: Node) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud:
		hud.open_npc(self)
