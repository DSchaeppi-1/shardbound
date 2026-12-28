extends StaticBody3D
## A swirling rift: E to travel between the surface and the Undercroft.

var realm: Node
var down := true


func setup(r: Node, text: String, d: bool) -> void:
	realm = r
	down = d
	add_to_group("interactable")
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.6
	tm.outer_radius = 2.2
	ring.mesh = tm
	ring.rotation.x = PI / 2
	ring.position.y = 2.4
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.55, 0.3, 0.9)
	m.emission_enabled = true
	m.emission = Color(0.6, 0.3, 1.0)
	m.emission_energy_multiplier = 3.0
	ring.material_override = m
	add_child(ring)
	var light := OmniLight3D.new()
	light.light_color = Color(0.6, 0.35, 1.0)
	light.light_energy = 3.0
	light.omni_range = 12.0
	light.position.y = 2.4
	add_child(light)
	var l := Label3D.new()
	l.text = text + "\n[E]"
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 44
	l.pixel_size = 0.006
	l.outline_size = 10
	l.position.y = 5.2
	add_child(l)
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.4
	cyl.height = 0.4
	cs.shape = cyl
	add_child(cs)


func _process(dt: float) -> void:
	get_child(0).rotation.z += dt * 1.5


func interact_label() -> String:
	return "Descend into the Undercroft" if down else "Return to the surface"


func interact(player: Node) -> void:
	if down:
		realm.enter(player)
	else:
		realm.leave(player)
