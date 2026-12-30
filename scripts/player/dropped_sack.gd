extends StaticBody3D
## What the walker drops: a tied sack that keeps its things until picked up (E).
## Everything dropped at one spot goes into the same sack.

var contents: Dictionary = {}


static func drop(p: Node3D, id: String, n: int) -> void:
	var sack: Node3D = null
	for s in p.get_tree().get_nodes_in_group("dropped_sack"):
		if (s as Node3D).global_position.distance_to(p.global_position) < 4.0:
			sack = s
	if sack == null:
		sack = load("res://scripts/player/dropped_sack.gd").new()
		p.get_tree().current_scene.add_child(sack)
		var f: Vector3 = p._forward()
		f.y = 0.0
		var at: Vector3 = p.global_position + f.normalized() * 1.4
		sack.global_position = Vector3(at.x, p.global_position.y if p.in_undercroft else GameData.height(at.x, at.z), at.z)
	sack.contents[id] = int(sack.contents.get(id, 0)) + n


func _init() -> void:
	collision_layer = 0
	add_to_group("interactable")
	add_to_group("dropped_sack")
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color(0.5, 0.38, 0.24)
	cloth.roughness = 1.0
	for part: Array in [[0.3, Vector3(0, 0.24, 0), Vector3(1, 0.85, 1)], [0.12, Vector3(0.02, 0.52, 0), Vector3(1, 0.9, 1)]]:
		var m := MeshInstance3D.new()
		var s := SphereMesh.new()
		s.radius = part[0]
		s.height = float(part[0]) * 2.0
		m.mesh = s
		m.material_override = cloth
		m.position = part[1]
		m.scale = part[2]
		add_child(m)


func interact_label() -> String:
	return "Pick up your sack"


func interact(_p: Node) -> void:
	for id: String in contents:
		GameState.add_item(id, int(contents[id]))
	queue_free()
