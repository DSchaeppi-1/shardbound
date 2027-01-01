extends RefCounted
## M23 ability effects: particle breath cones, radar pings, heal / spore /
## war-cry bursts, binding roots, the drain tether, ward bubble, lantern wisp,
## hearth flames and the Shadow Veil shimmer. Static helpers; every effect
## parents itself to the current scene (or its target) and frees itself.

static var fired: Dictionary = {}      # effect name -> count (tests)

const ELEMENT_RAMP := {
	"ember":    [Color(1.0, 0.8, 0.3, 0.7), Color(1.0, 0.42, 0.05, 0.8), Color(0.7, 0.12, 0.02, 0.55), Color(0.12, 0.09, 0.08, 0.0)],
	"aether":   [Color(0.85, 0.95, 1.0, 0.5), Color(0.5, 0.78, 1.0, 0.85), Color(0.3, 0.42, 1.0, 0.6), Color(0.2, 0.25, 0.6, 0.0)],
	"gloom":    [Color(0.75, 0.95, 0.5, 0.5), Color(0.4, 0.8, 0.25, 0.85), Color(0.4, 0.18, 0.55, 0.6), Color(0.15, 0.08, 0.2, 0.0)],
	"verdance": [Color(0.85, 1.0, 0.7, 0.5), Color(0.5, 0.9, 0.35, 0.85), Color(0.22, 0.55, 0.18, 0.6), Color(0.1, 0.25, 0.1, 0.0)],
}


static func _count(n: String) -> void:
	fired[n] = int(fired.get(n, 0)) + 1


static func _scene() -> Node:
	var ml := Engine.get_main_loop() as SceneTree
	return ml.current_scene if ml else null


static func _ramp(cols: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.2, 0.55, 1.0])
	g.colors = PackedColorArray(cols)
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


static func _curve(points: Array) -> CurveTexture:
	var c := Curve.new()
	for p in points:
		c.add_point(p)
	var t := CurveTexture.new()
	t.curve = c
	return t


static func _sprite_mat(additive: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = preload("res://scripts/world/weather.gd")._soft_dot()
	m.disable_receive_shadows = true
	return m


static func _particles(amount: int, life: float, size: float, additive: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.fixed_fps = 0            # simulate on the real frame time (no catch-up stalls on slow frames)
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	q.material = _sprite_mat(additive)
	p.draw_pass_1 = q
	return p


## CPU particles simulate the same on every renderer (incl. Compatibility and
## slow frames); the effects are small, so the CPU cost is negligible.
static func _to_cpu(g: GPUParticles3D) -> CPUParticles3D:
	var c := CPUParticles3D.new()
	c.convert_from_particles(g)
	c.local_coords = g.local_coords
	c.one_shot = g.one_shot
	c.explosiveness = g.explosiveness
	if not String(g.name).is_empty():
		c.name = g.name              # a fresh node has no name yet, and set_name("") is an error
	c.fixed_fps = 0
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.free()
	return c


static func _free_after(n: Node, t: float) -> void:
	var tw := n.create_tween()
	tw.tween_interval(t)
	tw.tween_callback(n.queue_free)


## A breath: a stream of flame / sparks / venom / spores pouring along `dir`
## for `dur` seconds, widening to the cone's half-angle, with a flickering light.
static func breath(from: Vector3, dir: Vector3, rng: float, half: float, element: String, dur: float = 0.7) -> CPUParticles3D:
	var sc := _scene()
	if sc == null:
		return null
	_count("breath")
	var life := 0.7
	var p := _particles(int(clampf(rng * 12.0, 50.0, 180.0)), life, 0.55 + rng * 0.05, element == "aether")
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0, 1)
	pm.spread = rad_to_deg(half) * 0.8
	pm.initial_velocity_min = rng / life * 0.8
	pm.initial_velocity_max = rng / life * 1.15
	pm.damping_min = 1.0
	pm.damping_max = 3.0
	pm.gravity = Vector3(0, 1.5 if element == "ember" else -2.0, 0)
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.2
	pm.scale_min = 0.5
	pm.scale_max = 1.0
	pm.scale_curve = _curve([Vector2(0, 0.35), Vector2(0.5, 1.4), Vector2(1, 2.4)])
	pm.color_ramp = _ramp(ELEMENT_RAMP.get(element, ELEMENT_RAMP["ember"]))
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.6
	pm.turbulence_noise_scale = 3.0
	p.process_material = pm
	var cp := _to_cpu(p)
	sc.add_child(cp)
	p = null
	cp.global_position = from
	if dir.length() > 0.01:
		cp.global_basis = Basis.looking_at(-dir.normalized(), Vector3.UP)
	cp.emitting = true
	var l := OmniLight3D.new()
	var ramp: Array = ELEMENT_RAMP.get(element, ELEMENT_RAMP["ember"])
	l.light_color = ramp[1]
	l.light_energy = 3.5
	l.omni_range = rng * 1.1
	sc.add_child(l)
	l.global_position = from + dir.normalized() * rng * 0.45
	var tw := cp.create_tween()
	tw.tween_interval(dur)
	tw.tween_callback(func(): cp.emitting = false)
	tw.parallel().tween_property(l, "light_energy", 0.0, dur + 0.4)
	tw.tween_interval(life + 0.2)
	tw.tween_callback(l.queue_free)
	tw.tween_callback(cp.queue_free)
	return cp


## Radar ping: a bright ring sweeping out across the ground to `radius`.
static func ping(at: Vector3, col: Color, radius: float, time: float = 1.4) -> void:
	var sc := _scene()
	if sc == null:
		return
	_count("ping")
	for k in 2:
		var mi := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.96
		tm.outer_radius = 1.0
		tm.rings = 48
		mi.mesh = tm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.no_depth_test = true
		m.albedo_color = Color(col.r * 1.6, col.g * 1.6, col.b * 1.6, 0.9)
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sc.add_child(mi)
		mi.global_position = at + Vector3.UP * 0.3
		mi.scale = Vector3(1.0, 0.2, 1.0)
		var tw := mi.create_tween().set_parallel(true)
		tw.tween_property(mi, "scale", Vector3(radius, 0.2, radius), time).set_delay(k * 0.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_property(m, "albedo_color:a", 0.0, time).set_delay(k * 0.35)
		tw.chain().tween_callback(mi.queue_free)


## Burst of motes: heal (rising green), spores (drifting cloud), war (orange
## dust shock), lull (slow pink motes), ward (blue sparkles), dig (dirt).
static func burst(at: Vector3, kind: String, radius: float, col: Color) -> CPUParticles3D:
	var sc := _scene()
	if sc == null:
		return null
	_count(kind)
	var cfg: Dictionary = {
		"heal":   {"n": 70, "life": 1.8, "size": 0.35, "add": true, "up": 2.5, "v": 0.6, "g": 0.6, "t": 0.9},
		"spores": {"n": 120, "life": 3.5, "size": 1.6, "add": false, "up": 0.4, "v": 1.2, "g": -0.1, "t": 1.4},
		"war":    {"n": 90, "life": 1.0, "size": 0.9, "add": false, "up": 0.3, "v": 9.0, "g": -3.0, "t": 0.2},
		"lull":   {"n": 40, "life": 3.0, "size": 0.4, "add": true, "up": 1.0, "v": 0.5, "g": 0.3, "t": 1.5},
		"ward":   {"n": 60, "life": 1.2, "size": 0.25, "add": true, "up": 1.0, "v": 1.5, "g": 0.0, "t": 0.6},
		"leap":   {"n": 50, "life": 0.9, "size": 0.8, "add": false, "up": 0.2, "v": 5.0, "g": -2.0, "t": 0.15},
	}.get(kind, {"n": 50, "life": 1.2, "size": 0.4, "add": true, "up": 1.0, "v": 1.0, "g": 0.0, "t": 0.6})
	var p := _particles(int(cfg["n"]), float(cfg["life"]), float(cfg["size"]), bool(cfg["add"]))
	p.one_shot = true
	p.explosiveness = 0.9 if kind in ["war", "leap"] else 0.25
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING if kind in ["war", "leap", "heal"] else ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = radius * (0.15 if kind in ["war", "leap"] else 0.7)
	pm.emission_ring_inner_radius = pm.emission_ring_radius * 0.6
	pm.emission_ring_height = 0.2
	pm.emission_sphere_radius = radius * 0.55
	pm.direction = Vector3(0, float(cfg["up"]), 0) if kind not in ["war", "leap"] else Vector3(1, 0.15, 0)
	pm.spread = 180.0 if kind in ["war", "leap", "spores"] else 25.0
	pm.flatness = 0.85 if kind in ["war", "leap"] else 0.0
	pm.initial_velocity_min = float(cfg["v"]) * 0.6
	pm.initial_velocity_max = float(cfg["v"]) * 1.2
	pm.gravity = Vector3(0, float(cfg["g"]), 0)
	pm.damping_min = 0.5 if kind != "war" else 6.0
	pm.damping_max = 1.0 if kind != "war" else 9.0
	pm.scale_curve = _curve([Vector2(0, 0.4), Vector2(0.3, 1.0), Vector2(1, 1.3 if kind == "spores" else 0.0)])
	var c0 := col.lightened(0.4)
	pm.color_ramp = _ramp([Color(c0.r, c0.g, c0.b, 0.0), Color(c0.r, c0.g, c0.b, 0.9), Color(col.r, col.g, col.b, 0.6), Color(col.r, col.g, col.b, 0.0)])
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = float(cfg["t"])
	p.process_material = pm
	var cp := _to_cpu(p)
	sc.add_child(cp)
	cp.global_position = at + Vector3.UP * (1.0 if kind == "spores" else 0.3)
	cp.emitting = true
	_free_after(cp, float(cfg["life"]) + 0.5)
	return cp


## Binding roots / silk: barbed spikes burst from the ground round a foe and
## sink again when the snare ends.
static func roots(target: Node3D, t: float, col: Color) -> void:
	if target == null or not is_instance_valid(target):
		return
	_count("roots")
	var root := Node3D.new()
	target.add_child(root)
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.8
	var sz := float(target.def.get("size", 1.0)) if target is Creature else 1.0
	var bs := maxf(target.global_basis.get_scale().x, 0.01)
	for k in 7:
		var a := TAU * float(k) / 7.0 + randf() * 0.4
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.09 * sz
		cone.height = (1.0 + randf() * 0.6) * sz
		cone.radial_segments = 5
		var mi := MeshInstance3D.new()
		mi.mesh = cone
		mi.material_override = m
		mi.position = Vector3(cos(a), 0.0, sin(a)) * 0.55 * sz / bs
		mi.rotation = Vector3(sin(a) * 0.5, 0.0, -cos(a) * 0.5)
		mi.scale = Vector3.ONE / bs
		root.add_child(mi)
	root.scale = Vector3(1, 0.01, 1)
	var tw := root.create_tween()
	tw.tween_property(root, "scale", Vector3.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(maxf(t - 0.5, 0.1))
	tw.tween_property(root, "scale", Vector3(1, 0.01, 1), 0.35)
	tw.tween_callback(root.queue_free)


## Drain: a writhing tether from the victim to the caster, motes flowing along it.
static func tether(from: Node3D, to: Node3D, col: Color, t: float = 0.7) -> void:
	var sc := _scene()
	if sc == null or from == null or to == null:
		return
	_count("tether")
	var a := from.global_position + Vector3.UP * 1.0
	var b := to.global_position + Vector3.UP * 1.2
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.06
	cm.bottom_radius = 0.14
	cm.height = maxf(a.distance_to(b), 0.1)
	cm.radial_segments = 6
	mi.mesh = cm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(col.r * 1.5, col.g * 1.5, col.b * 1.5, 0.85)
	mi.material_override = m
	sc.add_child(mi)
	mi.global_position = (a + b) * 0.5
	var d := (b - a).normalized()
	if absf(d.dot(Vector3.UP)) < 0.99:
		mi.global_basis = Basis.looking_at(d, Vector3.UP) * Basis(Vector3.RIGHT, PI / 2)
	var tw := mi.create_tween()
	tw.tween_property(m, "albedo_color:a", 0.0, t)
	tw.tween_callback(mi.queue_free)
	var p := _particles(40, 0.5, 0.3, true)
	p.one_shot = true
	p.explosiveness = 0.2
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0, -1)
	pm.spread = 6.0
	pm.initial_velocity_min = a.distance_to(b) / 0.5
	pm.initial_velocity_max = a.distance_to(b) / 0.45
	pm.gravity = Vector3.ZERO
	pm.color_ramp = _ramp([col.lightened(0.5), col, col.darkened(0.3), Color(col.r, col.g, col.b, 0.0)])
	p.process_material = pm
	var cp := _to_cpu(p)
	sc.add_child(cp)
	cp.global_position = a
	cp.global_basis = Basis.looking_at(-d if d.length() > 0.0 else Vector3.FORWARD, Vector3.UP)
	cp.emitting = true
	_free_after(cp, 1.2)


## Shell Ward: a faceted bubble round the walker while the ward holds.
static func ward_bubble(target: Node3D, col: Color) -> MeshInstance3D:
	if target == null:
		return null
	_count("ward_bubble")
	var old := target.get_node_or_null("WardBubble")
	if old:
		old.queue_free()
	var mi := MeshInstance3D.new()
	mi.name = "WardBubble"
	var sm := SphereMesh.new()
	sm.radius = 1.15
	sm.height = 2.5
	sm.radial_segments = 10
	sm.rings = 6
	mi.mesh = sm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(col.r, col.g, col.b, 0.22)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3.UP * 1.0
	target.add_child(mi)
	mi.scale = Vector3.ONE * 0.2
	mi.create_tween().tween_property(mi, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return mi


## Lantern Glow: a bobbing wisp of light that floats over the walker's shoulder.
static func wisp(col: Color) -> MeshInstance3D:
	_count("wisp")
	var mi := MeshInstance3D.new()
	mi.name = "LanternWisp"
	var sm := SphereMesh.new()
	sm.radius = 0.12
	sm.height = 0.24
	mi.mesh = sm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col.lerp(Color(1, 0.95, 0.8), 0.6)
	m.emission_enabled = true
	m.emission = col.lerp(Color(1, 0.9, 0.7), 0.5)
	m.emission_energy_multiplier = 6.0
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var halo := _particles(16, 1.2, 0.5, true)
	var pm := ParticleProcessMaterial.new()
	pm.gravity = Vector3(0, 0.3, 0)
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.15
	pm.initial_velocity_max = 0.2
	pm.color_ramp = _ramp([Color(1, 0.95, 0.8, 0.0), Color(1, 0.9, 0.6, 0.5), Color(col.r, col.g, col.b, 0.3), Color(col.r, col.g, col.b, 0.0)])
	halo.process_material = pm
	halo.local_coords = true
	mi.add_child(_to_cpu(halo))
	return mi


## A blazing hearth: a column of licking flames and sparks over the fire pit.
static func hearth_flames(parent: Node3D) -> CPUParticles3D:
	_count("hearth_flames")
	var p := _particles(48, 0.9, 0.55, true)
	p.name = "BlazeFlames"
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.35
	pm.direction = Vector3.UP
	pm.spread = 12.0
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 2.4
	pm.gravity = Vector3(0, 1.0, 0)
	pm.scale_curve = _curve([Vector2(0, 1.0), Vector2(1, 0.1)])
	pm.color_ramp = _ramp(ELEMENT_RAMP["ember"])
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.8
	p.process_material = pm
	var cp := _to_cpu(p)
	parent.add_child(cp)
	cp.position = Vector3.UP * 0.4
	cp.emitting = true
	return cp


static var _veil_mat: ShaderMaterial = null


## Shadow Veil shimmer: a rippling violet rim over every mesh of the node
## (creature and rider). on = false removes it.
static func veil(node: Node, on: bool) -> int:
	if node == null:
		return 0
	if _veil_mat == null:
		_veil_mat = ShaderMaterial.new()
		_veil_mat.shader = preload("res://assets/shaders/veil.gdshader")
	var n := 0
	for mi in node.find_children("*", "GeometryInstance3D", true, false):
		if mi is GPUParticles3D or mi is CPUParticles3D or mi is Label3D:
			continue
		(mi as GeometryInstance3D).material_overlay = _veil_mat if on else null
		n += 1
	if on:
		_count("veil")
	return n
