extends StaticBody3D
## Where a guild receives strangers, by the Plaza road: its banner and a board.
## While the envoy is elsewhere the board says where they are and when they are
## back, and work can be taken and handed in here, so nobody has to wait.

var envoy: Node3D = null         # guild_npc.gd
var marker: Label3D
var _banner := Node3D.new()      # each stands on its own bit of ground (settle)
var _board := Node3D.new()


func setup(g: Dictionary, who: Node3D) -> void:
	envoy = who
	add_to_group("interactable")
	add_to_group("envoy_post")
	collision_layer = 1
	add_child(_banner)
	add_child(_board)
	var t: Array = g["tint"]
	var col := Color(t[0], t[1], t[2])
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.2, 0.2, 0.22)
	metal.metallic = 0.8
	metal.roughness = 0.4
	# A cloth banner on a pole (same shader as the plaza banners).
	_rod(_banner, metal, 0.05, 0.07, 4.2, Vector3(1.2, 2.1, 0))
	_rod(_banner, metal, 0.035, 0.035, 1.1, Vector3(1.2, 4.1, 0.55)).rotation.x = PI / 2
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
	_banner.add_child(flag)
	# The board: two posts, a plank in the guild's colour and the papers on it.
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.36, 0.25, 0.16)
	wood.roughness = 0.9
	var paint := StandardMaterial3D.new()
	paint.albedo_color = col.darkened(0.25)
	paint.roughness = 0.8
	var paper := StandardMaterial3D.new()
	paper.albedo_color = Color(0.93, 0.89, 0.78)
	paper.roughness = 1.0
	for x: float in [-2.35, -1.25]:
		_box(wood, Vector3(0.1, 1.9, 0.1), Vector3(x, 0.95, 0))
	_box(wood, Vector3(1.3, 0.95, 0.07), Vector3(-1.8, 1.35, 0))
	_box(paint, Vector3(1.5, 0.14, 0.2), Vector3(-1.8, 1.92, 0))
	for i in 5:
		_box(paper, Vector3(0.26, 0.34, 0.012), Vector3(-2.2 + (i % 3) * 0.4, 1.56 - 0.42 * int(i / 3.0), 0.042)).rotation.z = [0.05, -0.04, 0.02, -0.06, 0.07][i]
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(1.3, 2.0, 0.2)
	cs.shape = b
	cs.position = Vector3(-1.8, 1.0, 0)
	cs.name = "Solid"
	add_child(cs)
	marker = Label3D.new()
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.font_size = 110
	marker.pixel_size = 0.006
	marker.outline_size = 16
	marker.modulate = Color(1.0, 0.85, 0.1)
	marker.position = Vector3(-1.8, 2.5, 0)
	_board.add_child(marker)


## Once it is in its place: board and banner go up or down with the slope.
func settle() -> void:
	for e: Array in [[_board, -1.8], [_banner, 1.2]]:
		var at := to_global(Vector3(e[1], 0, 0))
		(e[0] as Node3D).position.y = GameData.height(at.x, at.z) - global_position.y
	($Solid as Node3D).position.y = 1.0 + _board.position.y


func _rod(to: Node3D, m: Material, top: float, bottom: float, h: float, at: Vector3) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	return _mesh(to, c, m, at)


func _box(m: Material, size: Vector3, at: Vector3) -> MeshInstance3D:
	var c := BoxMesh.new()
	c.size = size
	return _mesh(_board, c, m, at)


func _mesh(to: Node3D, mesh: Mesh, m: Material, at: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = at
	to.add_child(mi)
	return mi


## The envoy keeps their hours here: called by town_life.gd as they come and go.
func show_away(away: bool) -> void:
	marker.visible = away
	marker.text = envoy.marker.text


func interact_label() -> String:
	return "" if envoy.receiving else "Read %s's board" % envoy.guild["npc"]


func interact(_player: Node) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud:
		hud.open_npc(envoy, true)
