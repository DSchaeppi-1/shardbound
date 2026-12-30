extends RefCounted
## Shapes the walker's own spells are made of: lightning, orbs, ice, stone, water.

const AFX := preload("res://scripts/fx/ability_fx.gd")
const VFX := preload("res://scripts/fx/vfx.gd")


static func scene() -> Node:
	return (Engine.get_main_loop() as SceneTree).current_scene


static func gone(n: Node, t: float) -> void:
	var ref: WeakRef = weakref(n)          # it may be freed with its parent first
	n.get_tree().create_timer(t).timeout.connect(func() -> void:
		var node = ref.get_ref()
		if node:
			node.queue_free())


static func glow(col: Color, alpha := 1.0, energy := 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(col.r * energy, col.g * energy, col.b * energy, alpha)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func solid(col: Color, rough := 0.3, alpha := 1.0, emit := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col, alpha)
	m.roughness = rough
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emit
	return m


static func part(parent: Node, mesh: Mesh, mat: Material, at := Vector3.ZERO, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = at
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func light(parent: Node3D, col: Color, rng := 9.0, energy := 3.0) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = col
	l.omni_range = rng
	l.light_energy = energy
	l.shadow_enabled = false
	parent.add_child(l)
	return l


static func ball(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 16
	s.rings = 8
	return s


static func spike(r: float, h: float, sides := 5) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = 0.0
	c.bottom_radius = r
	c.height = h
	c.radial_segments = sides
	c.rings = 1
	return c


## A jagged bolt with forks, bright for a blink.
static func lightning(from: Vector3, to: Vector3, col: Color, width := 0.09) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := clampi(int(from.distance_to(to) / 1.4), 5, 22)
	var side := (to - from).cross(Vector3.UP)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized()
	var up := (to - from).cross(side).normalized()
	var pts: Array[Vector3] = []
	for i in n + 1:
		var k := float(i) / n
		var j := sin(k * PI) * 0.55 + 0.05
		pts.append(from.lerp(to, k) + side * randf_range(-j, j) + up * randf_range(-j, j))
	_ribbon(st, pts, side, up, width * 2.6)       # wide ribbons: the streak shader keeps a thin hot core
	for f in n / 4:
		var i := randi() % n
		var b: Array[Vector3] = [pts[i]]
		for s in 3:
			b.append(b[-1] + (to - from) / n * 0.7 + side * randf_range(-0.7, 0.7) + up * randf_range(-0.7, 0.7))
		_ribbon(st, b, side, up, width * 1.2)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = VFX.streak_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scene().add_child(mi)
	mi.set_instance_shader_parameter("tint", col.lightened(0.35))
	mi.set_instance_shader_parameter("energy", 3.2)
	mi.set_instance_shader_parameter("seed", randf() * 10.0)
	# Strike, flicker, strike again, then burn out through the noise.
	var tw := mi.create_tween()
	var lf := func(v: float) -> void: mi.set_instance_shader_parameter("life", v)
	tw.tween_method(lf, 0.0, 0.55, 0.05)
	tw.tween_method(lf, 0.55, 0.05, 0.04)
	tw.tween_method(lf, 0.05, 1.05, 0.22)
	tw.tween_callback(mi.queue_free)
	VFX.pulse_light(to, col, 6.0, 14.0, 0.28)
	VFX.spray(to, col.lightened(0.4), 14, 6.0, 0.18, 0.35, true, -4.0)
	FX.sparks(to, (from - to).normalized(), 1.2)


static func _ribbon(st: SurfaceTool, pts: Array[Vector3], a: Vector3, b: Vector3, w: float) -> void:
	for i in pts.size() - 1:
		var t := w * (1.0 - 0.5 * float(i) / pts.size())
		var u0 := float(i) / pts.size()
		var u1 := float(i + 1) / pts.size()
		for ax: Vector3 in [a * t, b * t]:
			var vs := [pts[i] - ax, pts[i] + ax, pts[i + 1] + ax, pts[i] - ax, pts[i + 1] + ax, pts[i + 1] - ax]
			var uv := [Vector2(u0, 0), Vector2(u0, 1), Vector2(u1, 1), Vector2(u0, 0), Vector2(u1, 1), Vector2(u1, 0)]
			for k in 6:
				st.set_uv(uv[k])
				st.add_vertex(vs[k])


## A glowing ball that flies there and then does something.
static func orb(from: Vector3, to: Vector3, col: Color, r: float, speed: float, done: Callable, hot := false) -> Node3D:
	var o := Node3D.new()
	scene().add_child(o)
	o.global_position = from
	part(o, ball(r), glow(col.lightened(0.5), 1.0, 2.2))
	var halo := part(o, ball(r * 1.7), glow(col, 0.35, 1.4))
	light(o, col, 6.0 + r * 8.0, 2.5)
	if hot:
		AFX.hearth_flames(o)
		if r > 1.5:                        # a rock burning up, not a lamp
			halo.scale = Vector3.ONE * 0.9
			var rock := StandardMaterial3D.new()
			rock.albedo_texture = preload("res://assets/textures/neutral/stone.jpg")
			rock.albedo_color = Color(0.35, 0.2, 0.15)
			rock.emission_enabled = true
			rock.emission = Color(0.2, 0.035, 0.0)
			for i in 7:
				var b := BoxMesh.new()
				b.size = Vector3.ONE * r * randf_range(0.9, 1.5)
				part(o, b, rock, Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * r * 0.55, Vector3(randf() * TAU, randf() * TAU, randf() * TAU))
	VFX.trail(o, col, 0.35 + r * 0.6, int(clampf(30.0 + r * 20.0, 30, 80)))
	var t := maxf(from.distance_to(to) / speed, 0.05)
	halo.create_tween().set_loops(int(t / 0.24) + 1).tween_property(halo, "scale", Vector3.ONE * 1.25, 0.12).from(Vector3.ONE * 0.9)
	var tw := o.create_tween()
	tw.tween_property(o, "global_position", to, t)
	tw.tween_callback(func() -> void:
		done.call()
		o.queue_free())
	return o


## A blast: flash ball, ring, sparks, scorched ground.
static func blast(at: Vector3, col: Color, r: float) -> void:
	FX.spell_fx += 1
	VFX.burst(at, col, r)
	FX.sparks(at, Vector3.UP, 0.8 + r * 0.1)
	FX.scorch(Vector3(at.x, GameData.height(at.x, at.z), at.z), col, r * 0.6)
	FX.add_shake(clampf(r * 0.05, 0.1, 0.8))


## Ice standing up around something for a while.
static func ice(at: Vector3, r: float, t: float, n := 6, tall := 1.0) -> Node3D:
	var o := Node3D.new()
	scene().add_child(o)
	o.global_position = at
	var m := solid(Color(0.62, 0.88, 1.0), 0.08, 0.72, 0.35)
	m.metallic_specular = 0.9
	for i in n:
		var a := TAU * i / n + randf_range(-0.2, 0.2)
		var h := r * randf_range(1.0, 1.9) * tall
		part(o, spike(h * 0.2, h, 5), m, Vector3(cos(a) * r * 0.8, h * 0.4, sin(a) * r * 0.8), Vector3(sin(a) * 0.35, a, -cos(a) * 0.35))
	o.scale = Vector3(1, 0.05, 1)
	var tw := o.create_tween()
	tw.tween_property(o, "scale", Vector3.ONE, 0.18).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tw.tween_interval(maxf(t - 0.5, 0.1))
	tw.tween_property(o, "scale", Vector3(0.9, 0.02, 0.9), 0.3)
	tw.tween_callback(o.queue_free)
	return o


static func circle(parent: Node3D, col: Color, rings: int, r: float) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = Vector2.ONE * r * 2.0
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/rune_circle.gdshader")
	m.set_shader_parameter("col", col)
	m.set_shader_parameter("rings", float(rings))
	var mi := part(parent, q, m, Vector3(0, 0.08, 0), Vector3(-PI / 2, 0, 0))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## A breaking wave, `w` wide and `h` high, rolling towards -Z: foam in the vertex colour.
static func wave(w: float, h: float) -> ArrayMesh:
	# back foot, back, shoulder, lip, inside of the curl, front foot (z, y, foam)
	var prof: Array[Vector3] = [Vector3(2.6, -0.3, 0.0), Vector3(1.5, 0.35, 0.0), Vector3(0.7, 0.78, 0.05), Vector3(0.0, 1.0, 0.5), Vector3(-0.75, 0.94, 1.0), Vector3(-1.0, 0.72, 1.0), Vector3(-0.6, 0.62, 0.55), Vector3(-0.25, 0.4, 0.12), Vector3(-0.35, 0.12, 0.35), Vector3(-0.9, -0.3, 0.9)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	var n := 28
	var at := func(i: int, j: int) -> Array:
		var x := (float(i) / n - 0.5) * w
		var side := 1.0 - pow(absf(float(i) / n - 0.5) * 2.0, 3.0)
		var hh := h * (0.25 + 0.75 * side) * (1.0 + 0.09 * sin(i * 1.3) + 0.06 * sin(i * 2.9))
		var q := prof[j]
		return [Vector3(x, q.y * hh, q.x * h * 0.45 + 0.25 * sin(i * 0.8 + j)), Color(q.z * (0.75 + 0.25 * sin(i * 2.2 + j * 1.7)), 0, 0)]
	for i in n:
		for j in prof.size() - 1:
			for c: Array in [[i, j], [i, j + 1], [i + 1, j + 1], [i, j], [i + 1, j + 1], [i + 1, j]]:
				var v: Array = at.call(c[0], c[1])
				st.set_color(v[1])
				st.add_vertex(v[0])
	st.generate_normals()
	return st.commit()


static func wave_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = """shader_type spatial;
render_mode cull_disabled;
varying vec3 at;
void vertex() { at = VERTEX; VERTEX.y += 0.12 * sin(TIME * 7.0 + VERTEX.x * 1.4); }
void fragment() {
	float streak = 0.5 + 0.5 * sin(at.x * 5.0 + sin(at.y * 4.0 + TIME * 5.0) * 1.6);
	float foam = smoothstep(0.35, 0.85, COLOR.r + streak * 0.28 * COLOR.r);
	vec3 deep = mix(vec3(0.02, 0.16, 0.24), vec3(0.10, 0.48, 0.58), clamp(at.y * 0.28, 0.0, 1.0));
	ALBEDO = mix(deep + 0.05 * streak, vec3(0.93, 0.97, 1.0), foam);
	ROUGHNESS = mix(0.08, 0.8, foam);
	SPECULAR = 0.7;
	EMISSION = deep * 0.25;
	ALPHA = mix(0.88, 0.97, foam);
}"""
	return m
