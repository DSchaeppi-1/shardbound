extends Node3D
## Hand-authored boss arena around a guild altar (layouts in data/arenas.json).
## GameData flattens the terrain under it; this node adds the stone floor, cover
## props (nav obstacles, so creatures path around them) and a shimmering barrier
## that seals the fight while the guardian lives.

const R := GameData.ARENA_RADIUS
const BARRIER_SEGMENTS := 32
const BARRIER_HEIGHT := 14.0

var boss_id := ""
var layout: Dictionary = {}
var tint := Color.WHITE
var prop_spots: Array = []      # [Vector2 local xz, float radius]
var barrier: StaticBody3D
var sealed := false


func setup(bid: String, guild_tint: Color) -> void:
	boss_id = bid
	tint = guild_tint
	layout = GameData.arenas.get(bid, {})
	_build_floor()
	for d: Dictionary in layout.get("props", []):
		if d.has("at"):
			var at: Array = d["at"]
			_add_prop(d, Vector2(at[0], at[1]), 0.0)
		else:
			var n := int(d.get("count", 1))
			var off := deg_to_rad(float(d.get("offset", 0.0)))
			for i in n:
				var a := off + TAU * float(i) / n
				var pos := Vector2(cos(a), sin(a)) * float(d.get("ring", 20.0))
				_add_prop(d, pos, a)
	_build_barrier()


func title() -> String:
	return layout.get("title", "Guardian Arena")


func contains(world_pos: Vector3, margin: float = 0.0) -> bool:
	var l := world_pos - global_position
	return Vector2(l.x, l.z).length() < R + margin


## Free spot for the guardian to appear: on an 18 m circle, away from cover.
func spawn_point() -> Vector3:
	for step in 24:
		var a := PI * 0.5 + step * TAU / 24.0
		var p := Vector2(cos(a), sin(a)) * 18.0
		var free := true
		for s: Array in prop_spots:
			if p.distance_to(s[0]) < float(s[1]) + 6.0:
				free = false
				break
		if free:
			return global_position + Vector3(p.x, 1.0, p.y)
	return global_position + Vector3(0, 1, 18)


func seal(on: bool) -> void:
	if sealed == on:
		return
	sealed = on
	barrier.visible = on
	for c in barrier.get_children():
		if c is CollisionShape3D:
			(c as CollisionShape3D).set_deferred("disabled", not on)
	if on:
		Events.say("The %s is sealed - no retreat!" % title())
		FX.play("light_nova", global_position + Vector3.UP, 4.0)
	else:
		Events.say("The barrier around the %s fades." % title())


func _physics_process(_dt: float) -> void:
	if not sealed:
		return
	var altar := get_parent()
	var b: Node = altar.get("boss_alive")
	var boss_gone: bool = b == null or not is_instance_valid(b) or b.get("state") == Creature.State.DEAD
	var p := get_tree().get_first_node_in_group("player") as Node3D
	# Unseal when the fight ends, or the player died / left (respawned elsewhere).
	if boss_gone or p == null or not contains(p.global_position, 15.0):
		seal(false)


# ------------------------------------------------------------------ building

func _mat(c: Color, glow: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.85
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	return m


func _col(a: Variant, fallback: Color) -> Color:
	if a is Array and (a as Array).size() >= 3:
		return Color(a[0], a[1], a[2])
	return fallback


func _build_floor() -> void:
	var floor_c := _col(layout.get("floor"), Color(0.5, 0.5, 0.52))
	var trim_c := _col(layout.get("trim"), tint)
	var disc := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = R
	cm.bottom_radius = R
	cm.height = 0.12
	cm.radial_segments = 64
	disc.mesh = cm
	disc.material_override = _mat(floor_c)
	disc.position.y = 0.0
	disc.name = "ArenaFloor"
	add_child(disc)
	# Glowing inlaid rings mark the outer edge and the inner duelling circle.
	for rr: float in [R - 0.4, 12.0]:
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = rr - 0.35
		tm.outer_radius = rr
		tm.rings = 64
		ring.mesh = tm
		ring.scale = Vector3(1, 0.15, 1)
		ring.position.y = 0.07
		ring.material_override = _mat(trim_c, 1.6)
		add_child(ring)


func _add_prop(d: Dictionary, pos: Vector2, angle: float) -> void:
	var kind: String = d.get("type", "pillar")
	var sz: Array = d.get("size", [1.5, 6.0, 1.5])
	var size := Vector3(sz[0], sz[1], sz[2]) if sz.size() >= 3 else Vector3(1.5, 6, 1.5)
	var c := tint if d.get("tint", false) else _col(d.get("color"), Color(0.55, 0.55, 0.58))
	var body := StaticBody3D.new()
	body.position = Vector3(pos.x, 0, pos.y)
	add_child(body)
	var mesh_size := size
	var shape: Shape3D
	match kind:
		"wall":
			body.rotation.y = -angle - PI * 0.5   # long side tangent to the ring
			_mesh(body, _box(size), Vector3(0, size.y * 0.5, 0), _mat(c))
			shape = _box_shape(size)
		"column":
			_mesh(body, _cyl(size.x * 0.5, size.x * 0.5, size.y, 12), Vector3(0, size.y * 0.5, 0), _mat(c))
			_mesh(body, _cyl(size.x * 0.75, size.x * 0.75, 0.6, 12), Vector3(0, size.y, 0), _mat(c.darkened(0.15)))
			shape = _cyl_shape(size.x * 0.5, size.y)
		"rock":
			body.rotation.y = angle * 3.7
			var sm := SphereMesh.new()
			sm.radius = 0.5
			sm.height = 1.0
			var mi := _mesh(body, sm, Vector3(0, size.y * 0.35, 0), _mat(c))
			mi.scale = size
			shape = _box_shape(size * Vector3(0.8, 0.8, 0.8))
		"crystal":
			body.rotation.y = angle
			var cr := _mesh(body, _cyl(size.x * 0.12, size.x * 0.5, size.y, 6), Vector3(0, size.y * 0.5, 0), _mat(c, 2.2))
			cr.rotation.z = 0.12
			shape = _cyl_shape(size.x * 0.45, size.y)
			var gl := OmniLight3D.new()
			gl.light_color = c
			gl.light_energy = 1.2
			gl.omni_range = 7.0
			gl.position.y = size.y * 0.6
			body.add_child(gl)
		"brazier":
			mesh_size = Vector3(1.4, 1.6, 1.4)
			_mesh(body, _cyl(0.35, 0.5, 1.2, 10), Vector3(0, 0.6, 0), _mat(Color(0.25, 0.24, 0.24)))
			_mesh(body, _cyl(0.75, 0.4, 0.4, 12), Vector3(0, 1.35, 0), _mat(Color(0.3, 0.28, 0.27)))
			var flame := SphereMesh.new()
			flame.radius = 0.45
			flame.height = 0.9
			_mesh(body, flame, Vector3(0, 1.75, 0), _mat(c, 4.0))
			var fl := OmniLight3D.new()
			fl.light_color = c
			fl.light_energy = 2.5
			fl.omni_range = 12.0
			fl.position.y = 2.2
			body.add_child(fl)
			shape = _cyl_shape(0.6, 1.6)
		"tree":
			var bark := _col(d.get("color"), Color(0.32, 0.22, 0.14))
			_mesh(body, _cyl(size.x * 0.35, size.x * 0.5, size.y, 8), Vector3(0, size.y * 0.5, 0), _mat(bark))
			var canopy := SphereMesh.new()
			canopy.radius = size.y * 0.32
			canopy.height = size.y * 0.5
			_mesh(body, canopy, Vector3(0, size.y * 0.95, 0), _mat(tint.lerp(Color(0.15, 0.35, 0.12), 0.6)))
			shape = _cyl_shape(size.x * 0.45, size.y)
			mesh_size = Vector3(size.x, size.y, size.x)
		"obelisk":
			body.rotation.y = angle
			_mesh(body, _cyl(size.x * 0.12, size.x * 0.6, size.y, 4), Vector3(0, size.y * 0.5, 0), _mat(c))
			var cap := SphereMesh.new()
			cap.radius = size.x * 0.25
			cap.height = size.x * 0.5
			_mesh(body, cap, Vector3(0, size.y + 0.3, 0), _mat(tint, 3.0))
			shape = _box_shape(Vector3(size.x * 0.7, size.y, size.x * 0.7))
		_:  # pillar
			_mesh(body, _box(size), Vector3(0, size.y * 0.5, 0), _mat(c))
			shape = _box_shape(size)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position.y = mesh_size.y * (0.35 if kind == "rock" else 0.5)
	body.add_child(cs)
	body.add_to_group("nav_obstacle")
	body.add_to_group("arena_prop")
	body.set_meta("nav_size", mesh_size)
	body.set_meta("nav_offset", Vector3(0, mesh_size.y * 0.5, 0))
	prop_spots.append([pos, maxf(mesh_size.x, mesh_size.z) * 0.5])


func _build_barrier() -> void:
	barrier = StaticBody3D.new()
	barrier.name = "Barrier"
	add_child(barrier)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(tint.r, tint.g, tint.b, 0.18)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var wall := CylinderMesh.new()
	wall.top_radius = R + 0.5
	wall.bottom_radius = R + 0.5
	wall.height = BARRIER_HEIGHT
	wall.cap_top = false
	wall.cap_bottom = false
	wall.radial_segments = 64
	_mesh(barrier, wall, Vector3(0, BARRIER_HEIGHT * 0.5, 0), m)
	var seg_len := TAU * (R + 0.5) / BARRIER_SEGMENTS + 0.5
	for i in BARRIER_SEGMENTS:
		var a := TAU * float(i) / BARRIER_SEGMENTS
		var cs := CollisionShape3D.new()
		cs.shape = _box_shape(Vector3(seg_len, BARRIER_HEIGHT, 0.6))
		cs.position = Vector3(cos(a) * (R + 0.8), BARRIER_HEIGHT * 0.5, sin(a) * (R + 0.8))
		cs.rotation.y = -a - PI * 0.5
		cs.disabled = true
		barrier.add_child(cs)
	barrier.visible = false


func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _box(s: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = s
	return b


func _cyl(top: float, bottom: float, h: float, seg: int) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = seg
	return c


func _box_shape(s: Vector3) -> BoxShape3D:
	var b := BoxShape3D.new()
	b.size = s
	return b


func _cyl_shape(r: float, h: float) -> CylinderShape3D:
	var c := CylinderShape3D.new()
	c.radius = r
	c.height = h
	return c
