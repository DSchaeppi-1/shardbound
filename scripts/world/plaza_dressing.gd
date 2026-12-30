extends Node3D
## The Tenth Plaza's set dressing, built once at startup: a tiered fountain
## with a floating guild shard, ten guild waystones (obelisk, glowing crystal,
## waving banner, name plate), a ring of market stalls with striped awnings,
## crates and barrels, benches and night lamps. Everything is primitive meshes
## with CC0 textures (assets/CREDITS.md), so no imported models are needed.

const PROPS := "res://assets/textures/props/"
const TERRAIN := "res://assets/textures/terrain/"

var shard: MeshInstance3D = null
var accord_point: Node3D = null
var stalls := 0
var banners := 0
var _t := 0.0
var _mats: Dictionary = {}


func build(streamer: Node) -> void:
	name = "PlazaDressing"
	_mats["stone"] = _tex(streamer, TERRAIN + "rock_face", Color(0.92, 0.9, 0.86), 0.5)
	_mats["dark_stone"] = _tex(streamer, TERRAIN + "rock_face", Color(0.55, 0.53, 0.5), 0.5)
	_mats["wood"] = _tex(streamer, PROPS + "weathered_brown_planks", Color(1.0, 0.92, 0.85), 0.7)
	_mats["metal"] = _plain(Color(0.2, 0.2, 0.22), 0.8, 0.4)
	_fountain(streamer)
	_waystones()
	_market()
	_lamps_and_benches(streamer)


func _process(dt: float) -> void:
	_t += dt
	if shard:
		shard.rotation.y += dt * 0.5
		shard.position.y = 5.6 + sin(_t * 1.3) * 0.18


func _tex(streamer: Node, base: String, tint: Color, scale: float) -> Material:
	var m: StandardMaterial3D = streamer.textured_mat(base, tint, scale) if streamer else null
	return m if m else _plain(tint * 0.7)


static func _plain(c: Color, metal: float = 0.0, rough: float = 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metal
	m.roughness = rough
	return m


func _mesh(mesh: Mesh, mat: Material, at: Vector3, parent: Node3D = self, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = at
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _cyl(top: float, bottom: float, h: float, seg: int = 32) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = seg
	return c


static func _box(s: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = s
	return b


# ------------------------------------------------------------------ fountain

func _fountain(streamer: Node) -> void:
	var y := GameData.height(0, -6)
	var root := StaticBody3D.new()
	root.name = "Fountain"
	root.position = Vector3(0, y, -6)
	add_child(root)
	var stone: Material = _mats["stone"]
	_mesh(_cyl(7.0, 7.4, 0.5), _mats["dark_stone"], Vector3(0, 0.1, 0), root)      # plinth
	_mesh(_cyl(6.4, 6.6, 0.9), stone, Vector3(0, 0.6, 0), root)                   # basin wall
	_mesh(_cyl(6.6, 6.6, 0.15), _mats["dark_stone"], Vector3(0, 1.1, 0), root)     # rim cap
	var water_mat: Material = streamer.fluid_material("water", {"color": [0.12, 0.36, 0.45]}) if streamer and streamer.has_method("fluid_material") else _plain(Color(0.2, 0.45, 0.7))
	_mesh(_cyl(6.1, 6.1, 0.1), water_mat, Vector3(0, 0.95, 0), root)
	_mesh(_cyl(0.9, 1.3, 2.6, 16), stone, Vector3(0, 2.2, 0), root)                # pedestal
	_mesh(_cyl(2.6, 0.9, 0.7, 32), stone, Vector3(0, 3.6, 0), root)                # upper bowl
	_mesh(_cyl(2.4, 2.4, 0.08), water_mat, Vector3(0, 3.92, 0), root)
	_mesh(_cyl(0.35, 0.5, 1.4, 12), _mats["dark_stone"], Vector3(0, 4.5, 0), root) # spire
	# The floating Tenth shard: a slowly turning, glowing crystal.
	var cm := StandardMaterial3D.new()
	cm.albedo_color = Color(0.75, 0.9, 1.0, 0.9)
	cm.emission_enabled = true
	cm.emission = Color(0.45, 0.75, 1.0)
	cm.emission_energy_multiplier = 2.6
	cm.roughness = 0.05
	cm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var crystal := PrismMesh.new()
	crystal.size = Vector3(0.9, 1.8, 0.9)
	shard = _mesh(crystal, cm, Vector3(0, 5.6, 0), root)
	# Where the Rebinding is performed: a point on the rim facing the plaza.
	accord_point = Node3D.new()
	accord_point.set_script(preload("res://scripts/world/fountain_shard.gd"))
	accord_point.name = "AccordPoint"
	accord_point.position = Vector3(0, 0.6, 7.3)
	root.add_child(accord_point)
	var under := _mesh(crystal, cm, Vector3(0, -1.2, 0), shard, Vector3(PI, 0, 0))
	under.scale = Vector3(1, 0.6, 1)
	var glow := OmniLight3D.new()
	glow.light_color = Color(0.5, 0.75, 1.0)
	glow.light_energy = 1.6
	glow.omni_range = 9.0
	glow.position = Vector3(0, 5.2, 0)
	root.add_child(glow)
	# Water spilling from the upper bowl.
	var spill := GPUParticles3D.new()
	spill.amount = 120
	spill.lifetime = 0.9
	spill.position = Vector3(0, 3.9, 0)
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_radius = 2.5
	pm.emission_ring_inner_radius = 2.4
	pm.emission_ring_height = 0.05
	pm.emission_ring_axis = Vector3.UP
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 8.0
	pm.initial_velocity_min = 0.4
	pm.initial_velocity_max = 0.8
	pm.gravity = Vector3(0, -9.0, 0)
	pm.color = Color(0.8, 0.92, 1.0, 0.6)
	spill.process_material = pm
	var drop := _box(Vector3(0.04, 0.3, 0.04))
	var dm := _plain(Color(0.8, 0.92, 1.0))
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.albedo_color = Color(0.85, 0.95, 1.0, 0.45)
	dm.roughness = 0.05
	drop.material = dm
	spill.draw_pass_1 = drop
	root.add_child(spill)
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 6.8
	cyl.height = 1.3
	cs.shape = cyl
	cs.position.y = 0.6
	root.add_child(cs)


# ------------------------------------------------------------------ waystones

func _waystones() -> void:
	var bshader := load("res://assets/shaders/banner.gdshader")
	for i in GameData.DISTRICT_COUNT:
		var g: Dictionary = GameData.guilds[i]
		var dir := GameData.district_center(i, 1.0)
		dir.y = 0
		dir = dir.normalized()
		var p := dir * 60.0
		var t: Array = g["tint"]
		var col := Color(t[0], t[1], t[2])
		var root := Node3D.new()
		root.name = "Waystone_%d" % i
		root.position = Vector3(p.x, GameData.height(p.x, p.z), p.z)
		root.rotation.y = atan2(dir.x, dir.z)
		root.add_to_group("waystone")
		add_child(root)
		_mesh(_box(Vector3(2.2, 0.5, 2.2)), _mats["dark_stone"], Vector3(0, 0.25, 0), root)
		_mesh(_box(Vector3(1.6, 0.4, 1.6)), _mats["stone"], Vector3(0, 0.7, 0), root)
		var ob := _mesh(_cyl(0.35, 0.65, 4.2, 4), _mats["stone"], Vector3(0, 3.0, 0), root)
		ob.rotation.y = PI / 4
		var cm := StandardMaterial3D.new()
		cm.albedo_color = col
		cm.emission_enabled = true
		cm.emission = col
		cm.emission_energy_multiplier = 2.2
		cm.roughness = 0.1
		var gem := PrismMesh.new()
		gem.size = Vector3(0.6, 1.0, 0.6)
		_mesh(gem, cm, Vector3(0, 5.6, 0), root)
		_mesh(gem, cm, Vector3(0, 4.8, 0), root, Vector3(PI, 0, 0)).scale = Vector3(1, 0.5, 1)
		var gl := OmniLight3D.new()
		gl.light_color = col
		gl.light_energy = 0.8
		gl.omni_range = 5.0
		gl.position = Vector3(0, 5.3, 0)
		gl.distance_fade_enabled = true
		gl.distance_fade_begin = 80.0
		gl.distance_fade_length = 30.0
		root.add_child(gl)
		# Banner on a pole beside the stone, facing the fountain.
		_mesh(_cyl(0.06, 0.08, 6.5, 8), _mats["metal"], Vector3(1.6, 3.25, 0), root)
		_mesh(_cyl(0.04, 0.04, 1.4, 6), _mats["metal"], Vector3(1.6, 6.3, -0.7), root, Vector3(PI / 2, 0, 0))
		var q := QuadMesh.new()
		q.size = Vector2(1.2, 2.8)
		q.subdivide_width = 6
		q.subdivide_depth = 12
		var bm := ShaderMaterial.new()
		bm.shader = bshader
		bm.set_shader_parameter("albedo", col.darkened(0.15))
		bm.set_shader_parameter("trim", col.lightened(0.5))
		var ban := _mesh(q, bm, Vector3(1.62, 4.9, -0.7), root, Vector3(0, PI / 2, 0))
		ban.add_to_group("guild_banner")
		banners += 1
		var l := Label3D.new()
		l.text = g["name"] + "\n" + g["biome"]
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.font_size = 48
		l.pixel_size = 0.006
		l.outline_size = 10
		l.modulate = col.lightened(0.6)
		l.position = Vector3(0, 7.0, 0)
		root.add_child(l)


# ------------------------------------------------------------------ market

func _market() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1010
	var cloth_cols := [Color(0.75, 0.18, 0.14), Color(0.16, 0.36, 0.7), Color(0.85, 0.65, 0.2), Color(0.25, 0.55, 0.3),
		Color(0.55, 0.25, 0.6), Color(0.9, 0.88, 0.8)]
	for k in 8:
		var a := TAU * float(k) / 8.0 + PI / 8.0
		var r := 34.0
		var pos := Vector3(sin(a) * r, 0, cos(a) * r)
		pos.y = GameData.height(pos.x, pos.z)
		var st := StaticBody3D.new()
		st.name = "Stall_%d" % k
		st.position = pos
		st.rotation.y = a + PI                                  # counter faces the fountain
		st.add_to_group("plaza_stall")
		add_child(st)
		var wood: Material = _mats["wood"]
		_mesh(_box(Vector3(3.2, 1.0, 1.2)), wood, Vector3(0, 0.5, 0.4), st)           # counter
		_mesh(_box(Vector3(3.4, 0.08, 1.4)), wood, Vector3(0, 1.04, 0.4), st)
		for x in [-1.55, 1.55]:
			for z in [-0.6, 1.0]:
				_mesh(_box(Vector3(0.12, 2.8, 0.12)), wood, Vector3(x, 1.4, z), st)
		# Striped awning: alternating coloured slats, tilted toward the front.
		var c1: Color = cloth_cols[k % cloth_cols.size()]
		var c2 := Color(0.95, 0.92, 0.85)
		for s in 6:
			var sm := _plain(c1 if s % 2 == 0 else c2, 0.0, 0.9)
			var sl := _mesh(_box(Vector3(0.6, 0.04, 2.2)), sm, Vector3(-1.5 + 0.6 * s, 2.85, 0.25), st)
			sl.rotation.x = -0.25
		# Wares: crates, a barrel, produce.
		for c in rng.randi_range(2, 4):
			var cb := _mesh(_box(Vector3.ONE * rng.randf_range(0.45, 0.7)), wood, Vector3(rng.randf_range(-1.4, 1.4), 0.3, -0.9 - rng.randf() * 0.5), st)
			cb.rotation.y = rng.randf() * PI
		_mesh(_cyl(0.32, 0.32, 0.8, 14), wood, Vector3(1.9, 0.4, 0.2), st)
		for f in 5:
			var fm := _plain(Color(rng.randf_range(0.5, 0.95), rng.randf_range(0.2, 0.7), rng.randf_range(0.1, 0.3)), 0.0, 0.5)
			var sp := SphereMesh.new()
			sp.radius = 0.12
			sp.height = 0.24
			_mesh(sp, fm, Vector3(-1.2 + f * 0.5, 1.16, 0.45 + rng.randf_range(-0.2, 0.2)), st)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(3.4, 1.1, 1.4)
		cs.shape = bs
		cs.position = Vector3(0, 0.55, 0.4)
		st.add_child(cs)
		stalls += 1


# ------------------------------------------------------------------ lamps + benches

func _lamps_and_benches(streamer: Node) -> void:
	var lamp_mat: Material = streamer.lamp_material() if streamer and streamer.has_method("lamp_material") else _plain(Color(1, 0.9, 0.6))
	for k in 12:
		# Turned a little so no post stands between the spawn point and its camera.
		var a := TAU * float(k) / 12.0 + 0.13
		var pos := Vector3(sin(a) * 18.0, 0, cos(a) * 18.0 - 6.0)
		pos.y = GameData.height(pos.x, pos.z)
		var lp := Node3D.new()
		lp.position = pos
		lp.add_to_group("street_lamp")
		add_child(lp)
		_mesh(_cyl(0.07, 0.12, 4.0, 8), _mats["metal"], Vector3(0, 2.0, 0), lp)
		_mesh(_cyl(0.28, 0.18, 0.5, 8), _mats["metal"], Vector3(0, 4.15, 0), lp)
		var hs := SphereMesh.new()
		hs.radius = 0.22
		hs.height = 0.44
		_mesh(hs, lamp_mat, Vector3(0, 3.95, 0), lp)
		if k % 3 == 0:
			var ol := OmniLight3D.new()
			ol.light_color = Color(1.0, 0.78, 0.45)
			ol.omni_range = 12.0
			ol.light_energy = 0.0
			ol.position = Vector3(0, 3.8, 0)
			ol.add_to_group("street_lamp_light")
			lp.add_child(ol)
		# Bench between lamps, facing the fountain.
		var b := Node3D.new()
		var ba := a + TAU / 24.0
		b.position = Vector3(sin(ba) * 17.0, GameData.height(sin(ba) * 17.0, cos(ba) * 17.0 - 6.0), cos(ba) * 17.0 - 6.0)
		b.rotation.y = ba + PI
		add_child(b)
		_mesh(_box(Vector3(2.0, 0.1, 0.5)), _mats["wood"], Vector3(0, 0.5, 0), b)
		_mesh(_box(Vector3(2.0, 0.5, 0.08)), _mats["wood"], Vector3(0, 0.85, -0.25), b)
		for x in [-0.85, 0.85]:
			_mesh(_box(Vector3(0.1, 0.5, 0.45)), _mats["dark_stone"], Vector3(x, 0.25, 0), b)
