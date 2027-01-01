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


# ------------------------------------------------------------------ bespoke spells (M27)

## A long-running emitter (it lives as long as its parent, or `time` if given).
static func stream(parent: Node3D, col: Color, amount: int, life: float, size: float, additive := true) -> CPUParticles3D:
	spawned += 1
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	p.scale_amount_min = size * 0.5
	p.scale_amount_max = size
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.4))
	sc.add_point(Vector2(0.3, 1.0))
	sc.add_point(Vector2(1.0, 0.0 if additive else 1.3))
	p.scale_amount_curve = sc
	var g := Gradient.new()
	if additive:
		g.set_color(0, Color(col.r * 1.4, col.g * 1.4, col.b * 1.4, 0.9))
		g.set_color(1, Color(col.r, col.g, col.b, 0.0))
	else:
		g.set_color(0, Color(col.r, col.g, col.b, 0.0))
		g.add_point(0.2, col)
		g.set_color(g.get_point_count() - 1, Color(col.r, col.g, col.b, 0.0))
	p.color_ramp = g
	var q := QuadMesh.new()
	q.size = Vector2.ONE * 0.5
	q.material = _sprite(additive)
	p.mesh = q
	parent.add_child(p)
	return p


## Great Wave: spray torn off the lip and mist behind it (on the wave node, which
## rolls towards -Z), plus foam it leaves on the ground every so often.
static func wave_crest(wave: Node3D, width: float, height: float) -> void:
	var spray := stream(wave, Color(0.9, 0.97, 1.0, 0.9), 120, 0.9, 0.55, false)
	spray.position = Vector3(0, height * 0.95, -height * 0.3)
	spray.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	spray.emission_box_extents = Vector3(width * 0.45, 0.2, 0.4)
	spray.direction = Vector3(0, 1, -0.6)
	spray.spread = 25.0
	spray.initial_velocity_min = 3.0
	spray.initial_velocity_max = 6.0
	spray.gravity = Vector3(0, -9.0, 0)
	var mist := stream(wave, Color(0.8, 0.9, 0.95, 0.35), 40, 1.6, 2.4, false)
	mist.position = Vector3(0, height * 0.4, height * 0.4)
	mist.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	mist.emission_box_extents = Vector3(width * 0.5, height * 0.3, 0.5)
	mist.gravity = Vector3(0, 0.3, 0)
	var glint := stream(wave, Color(0.7, 0.95, 1.0), 40, 0.5, 0.18)
	glint.position = Vector3(0, height, -height * 0.25)
	glint.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	glint.emission_box_extents = Vector3(width * 0.45, 0.1, 0.2)
	glint.gravity = Vector3(0, -4.0, 0)


static func foam(at: Vector3, width: float) -> void:
	part(scene(), "disc", "disc", _ground(at), Color(0.75, 0.92, 1.0), 1.6, Vector3(width, 1, 2.5), Vector3(width * 1.1, 1, 4.0), 0.9)


## Tempest: a funnel twisting down out of the cloud (two counter-turning
## shells), rain from the cloud, dust whirling round the foot. Lives `time` s.
static func tempest(node: Node3D, col: Color, time: float) -> void:
	if not _meshes.has("funnel"):
		var c := CylinderMesh.new()
		c.top_radius = 0.5
		c.bottom_radius = 0.09
		c.height = 1.0
		c.radial_segments = 24
		c.rings = 6
		c.cap_top = false
		c.cap_bottom = false
		_meshes["funnel"] = c
	for k in 2:
		var spin := Node3D.new()
		node.add_child(spin)
		spin.position = Vector3(0, 5.6, 0)
		var f := part(spin, "funnel", "beam", Vector3.ZERO, col.lerp(Color(0.55, 0.6, 0.72), 0.6), time, Vector3(5.5 - k, 10.5, 5.5 - k), Vector3(6.5 - k, 11.0, 6.5 - k), 0.22 - k * 0.08)
		f.set_instance_shader_parameter("life", 0.0)
		var tw := spin.create_tween().set_loops()
		tw.tween_property(spin, "rotation:y", TAU * (1.0 if k == 0 else -1.0), 1.4 + k * 0.6).as_relative()
	var rain := stream(node, Color(0.7, 0.8, 0.95, 0.6), 160, 0.55, 0.12, false)
	rain.position = Vector3(0, 10.0, 0)
	rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	rain.emission_sphere_radius = 6.0
	rain.direction = Vector3.DOWN
	rain.spread = 4.0
	rain.initial_velocity_min = 16.0
	rain.initial_velocity_max = 20.0
	rain.gravity = Vector3(0, -12, 0)
	# The twister is dust: a column that spirals up from a tight foot and widens into the cloud.
	var dust := stream(node, Color(0.42, 0.42, 0.44, 0.7), 200, 1.7, 3.4, false)
	dust.position = Vector3(0, 0.4, 0)
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	dust.emission_ring_axis = Vector3.UP
	dust.emission_ring_radius = 1.0
	dust.emission_ring_inner_radius = 0.3
	dust.emission_ring_height = 0.4
	dust.direction = Vector3.UP
	dust.spread = 8.0
	dust.initial_velocity_min = 5.0
	dust.initial_velocity_max = 7.0
	dust.damping_min = 0.0
	dust.damping_max = 0.5
	dust.tangential_accel_min = 9.0
	dust.tangential_accel_max = 14.0
	dust.radial_accel_min = 1.5
	dust.radial_accel_max = 2.5
	dust.gravity = Vector3(0, 0.5, 0)
	var skirt := stream(node, Color(0.5, 0.47, 0.42, 0.6), 60, 1.4, 3.4, false)   # debris kicked out round the foot
	skirt.position = Vector3(0, 0.3, 0)
	skirt.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	skirt.emission_ring_axis = Vector3.UP
	skirt.emission_ring_radius = 2.5
	skirt.emission_ring_inner_radius = 1.2
	skirt.emission_ring_height = 0.2
	skirt.initial_velocity_min = 0.5
	skirt.initial_velocity_max = 1.5
	skirt.tangential_accel_min = 6.0
	skirt.tangential_accel_max = 9.0
	skirt.gravity = Vector3(0, 0.4, 0)


## Worldshake: glowing cracks that split out across the ground from `at`.
static func cracks(at: Vector3, col: Color, r: float, time: float, n := 9) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var o := _ground(at)
	for i in n:
		var a := TAU * i / n + randf_range(-0.25, 0.25)
		var d := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-d.z, 0, d.x)
		var pts: Array[Vector3] = []
		var steps := 9
		for s in steps + 1:
			var k := float(s) / steps
			var p := o + d * (k * r * randf_range(0.8, 1.05)) + side * randf_range(-0.5, 0.5) * k * 2.0
			p.y = GameData.height(p.x, p.z) + 0.06
			pts.append(p)
		for s in steps:
			var w := 0.55 * (1.0 - float(s) / steps) + 0.12
			var u0 := float(s) / steps
			var u1 := float(s + 1) / steps
			var vs := [pts[s] - side * w, pts[s] + side * w, pts[s + 1] + side * w, pts[s] - side * w, pts[s + 1] + side * w, pts[s + 1] - side * w]
			var uv := [Vector2(u0, 0), Vector2(u0, 1), Vector2(u1, 1), Vector2(u0, 0), Vector2(u1, 1), Vector2(u1, 0)]
			for v in 6:
				st.set_uv(uv[v])
				st.add_vertex(vs[v] - o)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = material("streak")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scene().add_child(mi)
	mi.global_position = o
	mi.set_instance_shader_parameter("tint", col.lerp(Color(1.0, 0.45, 0.12), 0.7))     # the deep earth glows molten
	mi.set_instance_shader_parameter("energy", 1.9)
	mi.set_instance_shader_parameter("life", 0.0)
	spawned += 1
	# Split open fast, glow, then cool and close up through the noise.
	var tw := mi.create_tween()
	mi.scale = Vector3(0.05, 1, 0.05)
	tw.tween_property(mi, "scale", Vector3.ONE, 0.35).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_interval(maxf(time - 1.0, 0.1))
	tw.tween_method(func(v: float) -> void: mi.set_instance_shader_parameter("life", v), 0.0, 1.05, 0.65)
	tw.tween_callback(mi.queue_free)


## A shard of rock that heaves up out of the ground and sinks back.
static func shard(at: Vector3, h: float) -> void:
	var g := _ground(at)
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.0
	c.bottom_radius = h * 0.32
	c.height = h
	c.radial_segments = 5
	c.rings = 1
	m.mesh = c
	if not _sprite_mats.has("rock"):
		var rm := StandardMaterial3D.new()
		rm.albedo_texture = preload("res://assets/textures/neutral/stone.jpg")
		rm.albedo_color = Color(0.5, 0.45, 0.4)
		rm.roughness = 0.95
		rm.uv1_triplanar = true
		_sprite_mats["rock"] = rm
	m.material_override = _sprite_mats["rock"]
	scene().add_child(m)
	m.global_position = g + Vector3.DOWN * h * 0.6
	m.rotation = Vector3(randf_range(-0.35, 0.35), randf() * TAU, randf_range(-0.35, 0.35))
	spawned += 1
	var tw := m.create_tween()
	tw.tween_property(m, "global_position:y", g.y + h * 0.3, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.9)
	tw.tween_property(m, "global_position:y", g.y - h * 0.7, 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(m.queue_free)
	spray(g + Vector3.UP * 0.3, Color(0.35, 0.32, 0.28, 0.6), 6, 2.0, 1.0, 1.0, false, 0.5, 60.0)


## Drain Life: one live tether from `from` to `to` (both followed every frame)
## with motes of life flowing along it. `alive` says when to let go.
static func tether(from: Node3D, to: Node3D, col: Color, time: float, alive: Callable) -> Node3D:
	var root := Node3D.new()
	scene().add_child(root)
	var beam := MeshInstance3D.new()
	beam.mesh = mesh("beam")
	beam.material_override = material("beam")
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(beam)
	beam.set_instance_shader_parameter("tint", col)
	beam.set_instance_shader_parameter("energy", 2.4)
	beam.set_instance_shader_parameter("life", 0.2)
	var core := MeshInstance3D.new()
	core.mesh = mesh("beam")
	core.material_override = material("beam")
	root.add_child(core)
	core.set_instance_shader_parameter("tint", col.lightened(0.5))
	core.set_instance_shader_parameter("energy", 3.0)
	core.set_instance_shader_parameter("life", 0.1)
	var motes := stream(root, col, 50, 0.5, 0.25)
	motes.direction = Vector3.FORWARD
	motes.spread = 6.0
	motes.gravity = Vector3.ZERO
	spawned += 1
	var wf: WeakRef = weakref(from)       # held weakly: the drained one may be freed mid-beam
	var wt: WeakRef = weakref(to)
	var step := func(_v: float) -> void:
		var from_n: Node3D = wf.get_ref()
		var to_n: Node3D = wt.get_ref()
		if not (is_instance_valid(from_n) and is_instance_valid(to_n)) or not alive.call():
			if is_instance_valid(root) and not root.has_meta("fading"):
				root.set_meta("fading", true)
				motes.emitting = false
				var fo := root.create_tween()
				fo.tween_method(func(l: float) -> void:
					beam.set_instance_shader_parameter("life", l)
					core.set_instance_shader_parameter("life", l), 0.2, 1.05, 0.3)
				fo.tween_callback(root.queue_free)
			return
		var a := from_n.global_position + Vector3.UP * 1.0
		var b := to_n.global_position + Vector3.UP * 1.2
		var mid := (a + b) * 0.5
		var d := b - a
		var len := maxf(d.length(), 0.1)
		var basis := _up_basis(d) 
		var wob := 1.0 + 0.15 * sin(Time.get_ticks_msec() * 0.02)
		beam.global_transform = Transform3D(basis * Basis.from_scale(Vector3(0.35 * wob, len, 0.35 * wob)), mid)
		core.global_transform = Transform3D(basis * Basis.from_scale(Vector3(0.1, len, 0.1)), mid)
		motes.global_position = a
		motes.direction = motes.global_transform.basis.inverse() * d.normalized()
		var spd := len / 0.45
		motes.initial_velocity_min = spd * 0.9
		motes.initial_velocity_max = spd
	var tw := root.create_tween()
	tw.tween_method(step, 0.0, 1.0, time)
	tw.tween_callback(func() -> void: step.call(0.0); root.set_meta("done", true))
	tw.tween_interval(0.4)
	tw.tween_callback(func() -> void:
		if is_instance_valid(root):
			root.queue_free())
	return root


static func _up_basis(dir: Vector3) -> Basis:
	var d := dir.normalized()
	if d.dot(Vector3.UP) > 0.9999:
		return Basis()
	if d.dot(Vector3.UP) < -0.9999:
		return Basis(Vector3.RIGHT, PI)
	return Basis(Vector3.UP.cross(d).normalized(), acos(clampf(Vector3.UP.dot(d), -1.0, 1.0)))


## Slow Time: a slow ripple out across the world, a clock of runes turning under
## the walker, and motes that hang almost still around them for `time` s.
static func time_ripple(who: Node3D, col: Color, time: float) -> Node3D:
	var at := who.global_position
	part(scene(), "sphere", "shell", at + Vector3.UP, col, 1.6, Vector3.ONE * 2.0, Vector3.ONE * 52.0, 1.1)
	part(scene(), "ring", "ring", _ground(at), col, 1.4, Vector3(1, 0.3, 1), Vector3(26, 0.3, 26), 1.6)
	var root := Node3D.new()
	who.add_child(root)
	var q := PlaneMesh.new()
	q.size = Vector2.ONE * 7.0
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/rune_circle.gdshader")
	m.set_shader_parameter("col", Color(col, 0.75))
	m.set_shader_parameter("rings", 3.0)
	m.set_shader_parameter("progress", 0.0)
	var clock := MeshInstance3D.new()
	clock.mesh = q
	clock.material_override = m
	clock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(clock)
	clock.position = Vector3(0, 0.1, 0)
	var tw := root.create_tween()
	tw.tween_method(func(v: float) -> void: m.set_shader_parameter("progress", v), 0.0, 1.0, 0.6)
	var spin := clock.create_tween().set_loops()
	spin.tween_property(clock, "rotation:y", -TAU, 12.0).as_relative()
	var motes := stream(root, col, 60, 4.0, 0.16)
	motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	motes.emission_sphere_radius = 4.0
	motes.position = Vector3.UP * 1.2
	motes.initial_velocity_min = 0.02
	motes.initial_velocity_max = 0.1
	motes.gravity = Vector3.ZERO
	spawned += 1
	tw.tween_interval(maxf(time - 1.1, 0.1))
	tw.tween_method(func(v: float) -> void: m.set_shader_parameter("progress", v), 1.0, 0.0, 0.5)
	tw.tween_callback(func() -> void: motes.emitting = false)
	tw.tween_interval(0.6)
	tw.tween_callback(root.queue_free)
	return root


## Fly: two wings of light on the walker's back that beat while airborne,
## with a trail of motes. Free the returned node to fold them away.
static func wings(on: Node3D, col: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "SpellWings"
	on.add_child(root)
	root.position = Vector3(0, 1.35, -0.22)
	for sx: float in [-1.0, 1.0]:
		var wing := Node3D.new()
		root.add_child(wing)
		for f in 6:
			var feather := MeshInstance3D.new()
			feather.mesh = mesh("quad")
			feather.material_override = material("streak")
			feather.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			wing.add_child(feather)
			var len := 1.5 - absf(f - 1.5) * 0.18
			var ang := deg_to_rad(10.0 + f * 16.0)
			feather.rotation = Vector3(0, 0, -sx * (PI * 0.5 - ang))
			feather.position = Vector3(sx * cos(ang) * len * 0.5, sin(ang) * len * 0.5 - 0.1, -f * 0.02)
			feather.scale = Vector3(len, 0.32, 1)
			feather.set_instance_shader_parameter("tint", col.lightened(0.2))
			feather.set_instance_shader_parameter("energy", 1.15)
			feather.set_instance_shader_parameter("seed", randf() * 10.0)
			feather.set_instance_shader_parameter("life", 0.0)
		var beat := wing.create_tween().set_loops()
		beat.tween_property(wing, "rotation", Vector3(0, -sx * 0.5, sx * 0.45), 0.32).set_trans(Tween.TRANS_SINE)
		beat.tween_property(wing, "rotation", Vector3(0, -sx * 0.2, -sx * 0.35), 0.38).set_trans(Tween.TRANS_SINE)
	var trail := stream(root, col, 40, 0.7, 0.2)
	trail.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	trail.emission_box_extents = Vector3(1.3, 0.4, 0.1)
	trail.gravity = Vector3(0, -1.0, 0)
	spawned += 1
	root.scale = Vector3(0.1, 0.1, 0.1)
	root.create_tween().tween_property(root, "scale", Vector3.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return root
