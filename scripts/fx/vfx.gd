extends RefCounted
## Spell VFX library (M27). Every effect is a few shared meshes on one shared
## material per mode (assets/shaders/vfx.gdshader): each instance animates by
## tweening its own `life` instance uniform, so there is no per-frame GDScript,
## no material copied per cast, and effects of one kind batch together.
## Particles are small CPUParticles3D bursts on shared soft-sprite materials.
## warm() compiles every shader at load so the first cast never hitches, and
## spell lights are capped so a big fight never floods the light budget.
##
##   VFX.burst(at, col, r)          impact: core flash, shockwave, ground glow, embers, smoke
##   VFX.ring(at, col, r, t)        ground nova: expanding eroding band + inner glow
##   VFX.column(at, col, h, t)      beam from above: streaming light shaft, ground ring
##   VFX.shell(node, col, r, t)     ward / aura: fresnel shell with turning rune bands
##   VFX.glyph(at, facing, col, s)  casting circle in the air, spun up then burned out
##   VFX.trail(node, col)           ember trail behind anything that flies
##   VFX.streak_material()          for lightning ribbons (mode 4)

const SHADER := preload("res://assets/shaders/vfx.gdshader")
const MODE := {"shell": 0, "ring": 1, "beam": 2, "disc": 3, "streak": 4, "fire": 5}
const MAX_LIGHTS := 6

static var _mats: Dictionary = {}
static var _meshes: Dictionary = {}
static var _sprite_mats: Dictionary = {}
static var _noise: NoiseTexture2D = null
static var lights_live := 0
static var spawned := 0                   # effect parts made (tests)


static func scene() -> Node:
	return (Engine.get_main_loop() as SceneTree).current_scene


static func noise() -> NoiseTexture2D:
	if _noise == null:
		var fn := FastNoiseLite.new()
		fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		fn.frequency = 0.018
		fn.fractal_octaves = 3
		_noise = NoiseTexture2D.new()
		_noise.width = 128
		_noise.height = 128
		_noise.seamless = true
		_noise.noise = fn
	return _noise


static func material(kind: String) -> ShaderMaterial:
	if not _mats.has(kind):
		var m := ShaderMaterial.new()
		m.shader = SHADER
		m.set_shader_parameter("mode", MODE[kind])
		m.set_shader_parameter("noise", noise())
		match kind:
			"shell":
				m.set_shader_parameter("bands", 5.0)
				m.set_shader_parameter("depth_fade", 0.4)
			"ring":
				m.set_shader_parameter("scroll", 1.6)
				m.set_shader_parameter("depth_fade", 0.25)
			"beam":
				m.set_shader_parameter("bands", 6.0)
				m.set_shader_parameter("scroll", 1.0)
			"disc":
				m.set_shader_parameter("depth_fade", 0.15)
			"streak":
				m.set_shader_parameter("softness", 0.2)
				m.set_shader_parameter("depth_fade", 0.05)
			"fire":
				m.set_shader_parameter("scroll", 1.4)
				m.set_shader_parameter("softness", 0.45)
				m.set_shader_parameter("depth_fade", 0.5)
		_mats[kind] = m
	return _mats[kind]


static func streak_material() -> ShaderMaterial:
	return material("streak")


static func mesh(id: String) -> Mesh:
	if not _meshes.has(id):
		var m: Mesh
		match id:
			"sphere":
				var s := SphereMesh.new()
				s.radius = 0.5
				s.height = 1.0
				s.radial_segments = 24
				s.rings = 12
				m = s
			"ring":
				var t := TorusMesh.new()
				t.inner_radius = 0.82
				t.outer_radius = 1.0
				t.rings = 48
				t.ring_segments = 6
				m = t
			"beam":
				var c := CylinderMesh.new()
				c.top_radius = 0.5
				c.bottom_radius = 0.5
				c.height = 1.0
				c.radial_segments = 20
				c.rings = 1
				c.cap_top = false
				c.cap_bottom = false
				m = c
			"disc":
				var pm := PlaneMesh.new()
				pm.size = Vector2.ONE
				m = pm
			"quad":
				var q2 := QuadMesh.new()
				q2.size = Vector2.ONE
				m = q2
		_meshes[id] = m
	return _meshes[id]


## One animated part: mesh + mode, tinted, its life run 0 -> 1 over `time`.
## grow = scale at the end (from `scale0`). Returns the node (already in the tree).
static func part(parent: Node, mesh_id: String, kind: String, at: Vector3, col: Color, time: float,
		scale0: Vector3, scale1: Vector3, energy := 2.4, life0 := 0.0) -> MeshInstance3D:
	spawned += 1
	var mi := MeshInstance3D.new()
	mi.mesh = mesh(mesh_id)
	mi.material_override = material(kind)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	parent.add_child(mi)
	if parent is Node3D and parent != scene():
		mi.position = at
	else:
		mi.global_position = at
	mi.scale = scale0
	mi.set_instance_shader_parameter("tint", col)
	mi.set_instance_shader_parameter("energy", energy)
	mi.set_instance_shader_parameter("seed", randf() * 10.0)
	mi.set_instance_shader_parameter("life", life0)
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", scale1, time).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float) -> void: mi.set_instance_shader_parameter("life", v), life0, 1.05, time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(mi.queue_free)
	return mi


## A light that pulses and dies; skipped when too many are already lit.
static func pulse_light(at: Vector3, col: Color, energy: float, rng: float, time: float) -> void:
	if lights_live >= MAX_LIGHTS or scene() == null:
		return
	lights_live += 1
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng
	l.shadow_enabled = false
	scene().add_child(l)
	l.global_position = at
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void:
		lights_live -= 1
		l.queue_free())


# ------------------------------------------------------------------ particles

static func _sprite(additive: bool) -> StandardMaterial3D:
	var key := "add" if additive else "mix"
	if not _sprite_mats.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.vertex_color_use_as_albedo = true
		m.albedo_texture = _soft()
		m.proximity_fade_enabled = true
		m.proximity_fade_distance = 0.4
		m.disable_receive_shadows = true
		_sprite_mats[key] = m
	return _sprite_mats[key]


static var _soft_tex: GradientTexture2D = null


static func _soft() -> GradientTexture2D:
	if _soft_tex == null:
		_soft_tex = GradientTexture2D.new()
		_soft_tex.fill = GradientTexture2D.FILL_RADIAL
		_soft_tex.fill_from = Vector2(0.5, 0.5)
		_soft_tex.fill_to = Vector2(1.0, 0.5)
		_soft_tex.width = 64
		_soft_tex.height = 64
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.add_point(0.3, Color(1, 1, 1, 0.55))
		g.set_color(g.get_point_count() - 1, Color(1, 1, 1, 0))
		_soft_tex.gradient = g
	return _soft_tex


## A one-shot spray of glowing embers (additive) or smoke (alpha, `additive` false).
static func spray(at: Vector3, col: Color, amount: int, speed: float, size: float, time: float,
		additive := true, rise := 1.5, spread := 180.0, dir := Vector3.UP, parent: Node = null, quad := 0.5) -> CPUParticles3D:
	if scene() == null:
		return null
	spawned += 1
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = maxi(amount, 1)
	p.lifetime = time
	p.explosiveness = 0.92
	p.randomness = 0.4
	p.local_coords = false
	p.direction = dir
	p.spread = spread
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, rise, 0)
	p.damping_min = speed * 0.6
	p.damping_max = speed * 1.2
	p.scale_amount_min = size * 0.5
	p.scale_amount_max = size
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.3 if additive else 0.5))
	sc.add_point(Vector2(0.2, 1.0))
	sc.add_point(Vector2(1.0, 0.0 if additive else 1.4))
	p.scale_amount_curve = sc
	var g := Gradient.new()
	if additive:
		g.set_color(0, Color(1, 1, 1, 1))
		g.add_point(0.25, Color(col.r * 1.6, col.g * 1.6, col.b * 1.6, 1))
		g.set_color(g.get_point_count() - 1, Color(col.r * 0.6, col.g * 0.3, col.b * 0.3, 0))
	else:
		g.set_color(0, Color(col.r, col.g, col.b, 0.0))
		g.add_point(0.15, Color(col.r, col.g, col.b, col.a))
		g.set_color(g.get_point_count() - 1, Color(col.r, col.g, col.b, 0.0))
	p.color_ramp = g
	var q := QuadMesh.new()
	q.size = Vector2.ONE * quad
	q.material = _sprite(additive)
	p.mesh = q
	(parent if parent else scene()).add_child(p)
	p.global_position = at
	p.emitting = true
	p.finished.connect(p.queue_free)
	return p


## A steady ember trail behind a moving node (projectiles); stops with it.
static func trail(node: Node3D, col: Color, size := 0.5, amount := 40) -> CPUParticles3D:
	spawned += 1
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = 0.45
	p.local_coords = false
	p.spread = 30.0
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.9
	p.gravity = Vector3(0, 0.6, 0)
	p.scale_amount_min = size * 0.6
	p.scale_amount_max = size
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 1.0))
	sc.add_point(Vector2(1.0, 0.0))
	p.scale_amount_curve = sc
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.add_point(0.2, Color(col.r * 1.5, col.g * 1.5, col.b * 1.5, 0.9))
	g.set_color(g.get_point_count() - 1, Color(col.r, col.g, col.b, 0))
	p.color_ramp = g
	var q := QuadMesh.new()
	q.size = Vector2.ONE * 0.5
	q.material = _sprite(true)
	p.mesh = q
	node.add_child(p)
	return p


# ------------------------------------------------------------------ effects

static func _ground(at: Vector3) -> Vector3:
	return Vector3(at.x, GameData.height(at.x, at.z) + 0.08, at.z)


## Impact: a white-hot core that blooms and burns away, a shockwave along the
## ground, a glow pool, embers flung out and smoke rolling up after.
static func burst(at: Vector3, col: Color, r: float) -> void:
	if scene() == null:
		return
	var root := scene()
	var g := _ground(at)
	part(root, "sphere", "fire", at, col.lightened(0.2), 0.5, Vector3.ONE * 0.3, Vector3.ONE * r * 0.9, 1.6)
	part(root, "sphere", "fire", at + Vector3.UP * r * 0.2, col, 0.75, Vector3.ONE * 0.5, Vector3.ONE * r * 1.25, 1.0)
	part(root, "sphere", "shell", at, col, 0.35, Vector3.ONE * 0.5, Vector3.ONE * r * 1.9, 0.7)   # the heat shock
	part(root, "ring", "ring", g, col, 0.55, Vector3(0.4, 0.2, 0.4), Vector3(r * 1.25, 0.2, r * 1.25), 1.6)
	part(root, "disc", "disc", g, col, 0.9, Vector3.ONE * r * 0.6, Vector3.ONE * r * 2.0, 1.0)
	# The fireball itself: big additive puffs that billow out and up, white to tint to dark.
	spray(at, col, int(clampf(8.0 + r * 3.0, 10, 24)), 1.2 + r * 0.9, 0.9 + r * 0.45, 0.65, true, 2.5, 180.0, Vector3.UP, null, 1.0)
	spray(at, col, int(clampf(10.0 + r * 6.0, 12, 48)), 4.0 + r * 2.0, 0.3 + r * 0.04, 0.9)
	spray(at + Vector3.UP * 0.3, Color(0.16, 0.14, 0.13, 0.55), int(clampf(4.0 + r * 2.0, 5, 16)), 1.0 + r * 0.4, 1.0 + r * 0.35, 1.8, false, 1.2, 70.0)
	pulse_light(at + Vector3.UP * 0.6, col, 6.0, 4.0 + r * 3.0, 0.45)


## Ground nova: a band that sweeps out and burns away, an inner glow, sparks
## rising off the rim.
static func ring(at: Vector3, col: Color, r: float, time := 0.6) -> void:
	if scene() == null:
		return
	var g := _ground(at)
	part(scene(), "ring", "ring", g, col, time, Vector3(0.3, 0.2, 0.3), Vector3(r, 0.2, r), 1.7)
	part(scene(), "ring", "ring", g + Vector3.UP * 0.05, col.lightened(0.2), time * 0.7, Vector3(0.2, 0.15, 0.2), Vector3(r * 0.62, 0.15, r * 0.62), 1.2)
	part(scene(), "disc", "disc", g, col, time * 1.4, Vector3.ONE * r * 0.4, Vector3.ONE * r * 1.8, 0.8)
	spray(g + Vector3.UP * 0.2, col, int(clampf(r * 5.0, 8, 36)), r * 1.6, 0.3, time + 0.4, true, 2.5, 80.0, Vector3.UP)


## Beam from above: a shaft that drops in, streams upward and erodes out.
static func column(at: Vector3, col: Color, h := 22.0, time := 0.7, w := 2.2) -> void:
	if scene() == null:
		return
	var g := _ground(at)
	part(scene(), "beam", "beam", g + Vector3.UP * h * 0.5, col, time, Vector3(w * 0.3, h, w * 0.3), Vector3(w, h, w), 1.8)
	part(scene(), "beam", "beam", g + Vector3.UP * h * 0.5, col.lightened(0.4), time * 0.6, Vector3(w * 0.15, h, w * 0.15), Vector3(w * 0.35, h, w * 0.35), 2.4)
	ring(g, col, w * 1.6, time * 0.8)
	pulse_light(g + Vector3.UP * 1.5, col, 7.0, 10.0, time)


## Ward / aura: a fresnel shell with rune bands that burns in, holds, and out.
static func shell(target: Node3D, col: Color, r := 1.1, time := 1.2) -> void:
	if target == null or not is_instance_valid(target):
		return
	var s := part(target, "sphere", "shell", Vector3.UP * r * 0.95, col, time, Vector3.ONE * r * 1.6, Vector3.ONE * r * 2.2, 1.4, 0.0)
	# Burn in fast, hold, burn out: restart life as 1 -> 0.15 -> 1.
	var tw := s.create_tween()
	tw.tween_method(func(v: float) -> void: s.set_instance_shader_parameter("life", v), 0.9, 0.12, minf(0.25, time * 0.3))
	tw.tween_interval(maxf(time * 0.45, 0.05))
	tw.tween_method(func(v: float) -> void: s.set_instance_shader_parameter("life", v), 0.12, 1.05, time * 0.35)
	spray(target.global_position + Vector3.UP * 0.2, col, 14, 1.2, 0.22, time, true, 2.0, 30.0)


## Casting circle in the air in front of the caster.
static func glyph(at: Vector3, facing: Vector3, col: Color, scale := 1.0) -> void:
	if scene() == null:
		return
	var q := QuadMesh.new()
	q.size = Vector2.ONE * 1.4 * scale
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/rune_circle.gdshader")
	m.set_shader_parameter("col", col)
	m.set_shader_parameter("rings", 2.0)
	m.set_shader_parameter("progress", 0.0)
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scene().add_child(mi)
	mi.global_position = at
	if facing.length() > 0.01 and absf(facing.normalized().dot(Vector3.UP)) < 0.98:
		mi.look_at(at + facing, Vector3.UP)       # the quad's face turns back to the caster
	mi.scale = Vector3.ONE * 0.2
	spawned += 1
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", Vector3.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float) -> void: m.set_shader_parameter("progress", v), 0.0, 1.0, 0.2)
	tw.tween_property(mi, "rotation:z", mi.rotation.z + 2.4, 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(mi, "transparency", 1.0, 0.35).set_delay(0.3)
	tw.chain().tween_callback(mi.queue_free)
	spray(at, col, 10, 2.0, 0.18, 0.5, true, 0.0, 180.0)
	pulse_light(at, col, 2.5, 3.0, 0.3)


## Compile every VFX shader / sprite once at load (a frame off-screen), so the
## first spell of the game does not stall on shader compilation.
static func warm(host: Node3D) -> void:
	if DisplayServer.get_name() == "headless":
		return                       # nothing compiles without a renderer (and it costs the tests)
	for k: String in MODE:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh("quad")
		mi.material_override = material(k)
		mi.set_instance_shader_parameter("life", 0.99)
		host.add_child(mi)
		mi.position = Vector3(0, -500, 0)
		host.get_tree().create_timer(0.5).timeout.connect(mi.queue_free)
	for add: bool in [true, false]:
		var mi2 := MeshInstance3D.new()
		mi2.mesh = mesh("quad")
		mi2.material_override = _sprite(add)
		host.add_child(mi2)
		mi2.position = Vector3(0, -500, 0)
		host.get_tree().create_timer(0.5).timeout.connect(mi2.queue_free)


# ------------------------------------------------------------------ enchantments

const ENCHANT_STYLE := {"ember": 0, "tide": 1, "storm": 2, "gloom": 3, "root": 4, "aether": 5}
static var _enchant_mats: Dictionary = {}


## The animated overlay for an enchantment of `school` (cached per school).
static func enchant_material(school: String, grow := 0.012, pattern := 6.0, world := false) -> ShaderMaterial:
	var key := "%s|%.3f|%.1f|%s" % [school, grow, pattern, world]
	if not _enchant_mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = preload("res://assets/shaders/vfx_enchant.gdshader")
		var c := Color.html(str(GameData.magic_schools.get(school, {}).get("color", "#ffffff")))
		m.set_shader_parameter("col", Color(c, 0.85))
		m.set_shader_parameter("style", int(ENCHANT_STYLE.get(school, 5)))
		m.set_shader_parameter("grow", grow)
		m.set_shader_parameter("scale", pattern)
		m.set_shader_parameter("world_space", world)
		m.set_shader_parameter("noise", noise())
		_enchant_mats[key] = m
	return _enchant_mats[key]


## Motes that rise off an enchanted thing: embers, frost glitter, sparks, smoke...
static func enchant_motes(on: Node3D, school: String, amount := 12) -> CPUParticles3D:
	var c := Color.html(str(GameData.magic_schools.get(school, {}).get("color", "#ffffff")))
	var p := CPUParticles3D.new()
	p.name = "EnchantMotes"
	p.amount = amount
	p.lifetime = 0.8
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.03, 0.35, 0.03)
	p.direction = Vector3.UP
	p.spread = 25.0
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.7
	p.gravity = {"ember": Vector3(0, 1.4, 0), "tide": Vector3(0, -0.5, 0), "storm": Vector3.ZERO, "gloom": Vector3(0, 0.6, 0), "root": Vector3(0, -0.8, 0)}.get(school, Vector3(0, 0.4, 0))
	p.scale_amount_min = 0.06
	p.scale_amount_max = 0.13 if school != "gloom" else 0.32
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.2))
	sc.add_point(Vector2(0.3, 1.0))
	sc.add_point(Vector2(1.0, 0.0))
	p.scale_amount_curve = sc
	var g := Gradient.new()
	g.set_color(0, Color(c.r * 1.3, c.g * 1.3, c.b * 1.3, 0.75) if school != "gloom" else Color(c.r * 0.5, c.g * 0.3, c.b * 0.6, 0.6))
	g.set_color(1, Color(c.r, c.g, c.b, 0.0))
	p.color_ramp = g
	var q := QuadMesh.new()
	q.size = Vector2.ONE * 0.5
	q.material = _sprite(school != "gloom")
	p.mesh = q
	# Fill the biggest mesh under `on` (the blade): centred on its bounds, sized in metres.
	var host: MeshInstance3D = null
	for m in on.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.mesh and (host == null or mi.get_aabb().get_longest_axis_size() > host.get_aabb().get_longest_axis_size()):
			host = mi
	on.add_child(p)
	if host and host.is_inside_tree():
		# Lined up with the blade, in metres: the node itself carries no scale.
		var box := host.get_aabb()
		var gb := host.global_transform.basis
		var s := gb.get_scale()
		p.global_transform = Transform3D(gb.orthonormalized(), host.global_transform * box.get_center())
		var ext := Vector3(box.size.x * s.x, box.size.y * s.y, box.size.z * s.z) * 0.42
		var longest := maxf(ext.x, maxf(ext.y, ext.z))
		p.emission_box_extents = Vector3(minf(ext.x, maxf(longest * 0.08, 0.02)) if ext.x < longest else ext.x,
			minf(ext.y, maxf(longest * 0.08, 0.02)) if ext.y < longest else ext.y,
			minf(ext.z, maxf(longest * 0.08, 0.02)) if ext.z < longest else ext.z)     # thin as the blade, long as the blade
	return p
