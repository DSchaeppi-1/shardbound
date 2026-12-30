extends Node
## Visual effects front-end. Uses Effekseer (EffekseerEmitter3D) when the addon
## is installed and an effect file exists at res://assets/fx/<name>.efkefc;
## otherwise falls back to a one-shot GPUParticles3D burst so the game always runs.

const EFFECT_DIR := "res://assets/fx/"

var _effekseer := false
var _cache: Dictionary = {}
var shake := 0.0            # camera shake strength, read by the player camera

const FALLBACK_COLORS := {
	"fire_bolt": Color(1.0, 0.5, 0.1), "meteor": Color(1.0, 0.35, 0.05),
	"mind_wave": Color(0.4, 0.6, 1.0), "mind_nova": Color(0.5, 0.5, 1.0),
	"shadow_bolt": Color(0.5, 0.2, 0.7), "shadow_nova": Color(0.4, 0.1, 0.6),
	"thorn_burst": Color(0.4, 0.9, 0.3), "nature_nova": Color(0.5, 1.0, 0.4),
	"light_bolt": Color(1.0, 0.95, 0.6), "light_nova": Color(1.0, 1.0, 0.8),
	"hit": Color(1.0, 0.9, 0.8), "tame": Color(1.0, 0.85, 0.3), "heart": Color(1.0, 0.4, 0.6),
	"boss_slam": Color(0.9, 0.7, 0.4), "build": Color(0.9, 0.9, 0.9),
}


func _ready() -> void:
	_effekseer = ClassDB.class_exists("EffekseerEmitter3D")


func play(fx_name: String, where: Vector3, scale: float = 1.0) -> void:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return
	Sound.for_fx(fx_name, where, scale)
	var path := EFFECT_DIR + fx_name + ".efkefc"
	if _effekseer and ResourceLoader.exists(path):
		var em: Node3D = ClassDB.instantiate("EffekseerEmitter3D")
		em.set("effect", load(path))
		em.set("autoplay", true)
		em.set("autofree", true)
		tree.current_scene.add_child(em)
		em.global_position = where
		em.scale = Vector3.ONE * scale
		return
	_fallback(fx_name, where, scale)
	_flash(fx_name, where, scale)
	if fx_name.contains("nova") or fx_name in ["meteor", "boss_slam"]:
		_ring(fx_name, where, scale)
		add_shake(0.25 * scale)


func add_shake(amount: float) -> void:
	if amount >= 0.45 and shake < 0.3:
		Sound.play("boom", null, 1.0, -4.0)
	shake = minf(1.5, shake + amount)


func _process(dt: float) -> void:
	if Engine.time_scale < 1.0 and Time.get_ticks_msec() >= _hit_stop_until:
		Engine.time_scale = 1.0
	shake = maxf(0.0, shake - dt * 2.5)


func _color(fx_name: String) -> Color:
	return FALLBACK_COLORS.get(fx_name, Color.WHITE)


## Short light flash so hits and spells light up their surroundings.
func _flash(fx_name: String, where: Vector3, scale: float) -> void:
	var l := OmniLight3D.new()
	l.light_color = _color(fx_name)
	l.light_energy = 4.0
	l.omni_range = 3.0 + 3.0 * scale
	get_tree().current_scene.add_child(l)
	l.global_position = where + Vector3.UP * 0.5
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, 0.35)
	tw.tween_callback(l.queue_free)


## Expanding shockwave ring on the ground.
func _ring(fx_name: String, where: Vector3, scale: float) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.85
	tm.outer_radius = 1.0
	mi.mesh = tm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = _color(fx_name)
	m.emission_enabled = true
	m.emission = _color(fx_name)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_tree().current_scene.add_child(mi)
	mi.global_position = where + Vector3.UP * 0.2
	mi.scale = Vector3(0.5, 0.3, 0.5)
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(4.0 * scale, 0.3, 4.0 * scale), 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.5)
	tw.chain().tween_callback(mi.queue_free)


## Glowing projectile that flies from -> to, then bursts. Visual only.
var _soft_tex: GradientTexture2D = null
var _vfx_mats: Dictionary = {}
var decals_spawned := 0
var circles_spawned := 0


## Radial white-to-clear sprite shared by trails and glows.
func soft_texture() -> GradientTexture2D:
	if _soft_tex == null:
		_soft_tex = GradientTexture2D.new()
		_soft_tex.fill = GradientTexture2D.FILL_RADIAL
		_soft_tex.fill_from = Vector2(0.5, 0.5)
		_soft_tex.fill_to = Vector2(1.0, 0.5)
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.35, Color(1, 1, 1, 0.6))
		_soft_tex.gradient = g
	return _soft_tex


func _glow_mat(c: Color, billboard: bool) -> StandardMaterial3D:
	var key := c.to_html() + str(billboard)
	if _vfx_mats.has(key):
		return _vfx_mats[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_texture = soft_texture()
	m.albedo_color = c
	m.vertex_color_use_as_albedo = true
	if billboard:
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_vfx_mats[key] = m
	return m


## Spell bolt: white-hot core in a coloured halo, a long soft glowing trail and a
## travelling light; on arrival the spell's burst plays and a scorch mark stays.
func projectile(fx_name: String, from: Vector3, to: Vector3, speed: float = 70.0) -> void:
	Sound.play("cast", from, 1.0, -3.0)
	var col := _color(fx_name)
	var root := Node3D.new()
	var core := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.16
	sm.height = 0.32
	core.mesh = sm
	var cm := StandardMaterial3D.new()
	cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cm.albedo_color = col.lerp(Color.WHITE, 0.7)
	cm.emission_enabled = true
	cm.emission = col.lerp(Color.WHITE, 0.5)
	cm.emission_energy_multiplier = 8.0
	core.material_override = cm
	root.add_child(core)
	var halo := MeshInstance3D.new()
	var hq := QuadMesh.new()
	hq.size = Vector2(1.6, 1.6)
	var hm := _glow_mat(Color(col.r * 2.0, col.g * 2.0, col.b * 2.0, 0.9), false).duplicate()
	hm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	hm.vertex_color_use_as_albedo = false
	halo.mesh = hq
	halo.material_override = hm
	root.add_child(halo)
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = 3.0
	l.omni_range = 6.0
	root.add_child(l)
	var trail := GPUParticles3D.new()
	trail.amount = 90
	trail.lifetime = 0.5
	trail.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.spread = 25.0
	pm.initial_velocity_min = 0.1
	pm.initial_velocity_max = 0.8
	pm.gravity = Vector3(0, 0.4, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.1
	var sc := Curve.new()
	sc.add_point(Vector2(0, 1.0))
	sc.add_point(Vector2(1, 0.1))
	var sct := CurveTexture.new()
	sct.curve = sc
	pm.scale_curve = sct
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 1))
	ramp.set_color(1, Color(col.r, col.g, col.b, 0.0))
	ramp.add_point(0.25, Color(col.r * 1.4, col.g * 1.4, col.b * 1.4, 0.8))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	trail.process_material = pm
	var tq := QuadMesh.new()
	tq.size = Vector2(0.6, 0.6)
	tq.material = _glow_mat(Color.WHITE, true)
	trail.draw_pass_1 = tq
	root.add_child(trail)
	get_tree().current_scene.add_child(root)
	root.global_position = from
	var t := maxf(0.05, from.distance_to(to) / speed)
	var tw := root.create_tween()
	tw.tween_property(root, "global_position", to, t)
	tw.tween_callback(func():
		play(fx_name, to, 1.2)
		scorch(to, col, 1.6)
		core.visible = false
		halo.visible = false
		trail.emitting = false
		l.visible = false)
	tw.tween_interval(0.6)
	tw.tween_callback(root.queue_free)


## Scorch / residue decal where a spell lands; fades out over a few seconds.
func scorch(at: Vector3, col: Color, size: float = 1.5) -> void:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return
	decals_spawned += 1
	var d := Decal.new()
	d.size = Vector3(size * 2.0, 2.0, size * 2.0)
	d.texture_albedo = soft_texture()
	d.texture_emission = soft_texture()
	d.modulate = Color(0.08, 0.06, 0.05).lerp(col, 0.15)
	d.emission_energy = 1.5
	d.albedo_mix = 0.85
	d.upper_fade = 0.2
	d.lower_fade = 0.2
	tree.current_scene.add_child(d)
	d.global_position = at + Vector3.UP * 0.3
	var tw := d.create_tween()
	tw.tween_property(d, "emission_energy", 0.0, 0.8)
	tw.tween_interval(4.0)
	tw.tween_property(d, "albedo_mix", 0.0, 1.5)
	tw.tween_callback(d.queue_free)


## Casting glyph: a spinning ring of the spell's colour in front of the caster.
func cast_circle(at: Vector3, facing: Vector3, col: Color, scale: float = 1.0) -> void:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return
	circles_spawned += 1
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.42 * scale
	tm.outer_radius = 0.5 * scale
	tm.rings = 40
	tm.ring_segments = 6
	ring.mesh = tm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(col.r * 2.0, col.g * 2.0, col.b * 2.0, 1.0)
	ring.material_override = m
	var inner := MeshInstance3D.new()
	var im := TorusMesh.new()
	im.inner_radius = 0.22 * scale
	im.outer_radius = 0.26 * scale
	im.rings = 24
	im.ring_segments = 4
	inner.mesh = im
	inner.material_override = m
	ring.add_child(inner)
	tree.current_scene.add_child(ring)
	ring.global_position = at
	if facing.length() > 0.01:
		ring.look_at(at + facing, Vector3.UP)
		ring.rotate_object_local(Vector3.RIGHT, PI / 2)
	ring.scale = Vector3.ONE * 0.3
	var tw := ring.create_tween().set_parallel(true)
	tw.tween_property(ring, "scale", Vector3.ONE * 1.2, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(ring, "rotation:y", ring.rotation.y + 2.0, 0.6)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.6).set_delay(0.15)
	tw.chain().tween_callback(ring.queue_free)


func _fallback(fx_name: String, where: Vector3, scale: float) -> void:
	var p := GPUParticles3D.new()
	p.one_shot = true
	p.amount = int(24 * clampf(scale, 0.5, 4.0))
	p.lifetime = 0.6
	p.explosiveness = 0.95
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3.UP
	m.spread = 180.0
	m.initial_velocity_min = 2.0 * scale
	m.initial_velocity_max = 6.0 * scale
	m.gravity = Vector3(0, -6, 0)
	m.scale_min = 0.5
	m.scale_max = 1.2
	m.color = FALLBACK_COLORS.get(fx_name, Color.WHITE)
	p.process_material = m
	var mesh := SphereMesh.new()
	mesh.radius = 0.08 * scale
	mesh.height = 0.16 * scale
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.emission_enabled = true
	mat.emission = m.color
	mesh.material = mat
	p.draw_pass_1 = mesh
	get_tree().current_scene.add_child(p)
	p.global_position = where
	p.emitting = true
	get_tree().create_timer(p.lifetime + 0.5).timeout.connect(p.queue_free)


# ------------------------------------------------------------------ combat feel

var sparks_fired := 0


## Armour-break sparks: a hot, fast, gravity-bent spray of streaks along `dir`.
func sparks(where: Vector3, dir: Vector3, scale: float = 1.0) -> void:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return
	sparks_fired += 1
	var p := GPUParticles3D.new()
	p.one_shot = true
	p.amount = int(48 * clampf(scale, 0.5, 3.0))
	p.lifetime = 0.9
	p.explosiveness = 1.0
	var m := ParticleProcessMaterial.new()
	var d := (dir.normalized() * 0.6 + Vector3.UP) if dir.length() > 0.01 else Vector3.UP
	m.direction = d.normalized()
	m.spread = 70.0
	var vk := sqrt(clampf(scale, 0.5, 4.0))     # big bosses spray wider, not absurdly faster
	m.initial_velocity_min = 4.0 * vk
	m.initial_velocity_max = 10.0 * vk
	m.gravity = Vector3(0, -14, 0)
	m.damping_min = 2.0
	m.damping_max = 5.0
	m.particle_flag_align_y = true            # streaks point along their velocity
	m.scale_min = 0.6
	m.scale_max = 1.3
	m.color = Color(1.0, 0.75, 0.3)
	p.process_material = m
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.03, 0.35, 0.03) * clampf(scale, 0.5, 3.0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.6, 0.2)
	mesh.material = mat
	p.draw_pass_1 = mesh
	p.visibility_aabb = AABB(Vector3(-12, -12, -12), Vector3(24, 24, 24))
	tree.current_scene.add_child(p)
	p.global_position = where
	p.emitting = true
	_flash("hit", where, scale * 1.6)
	tree.create_timer(p.lifetime + 0.5).timeout.connect(p.queue_free)

const HIT_STOP_COOLDOWN := 0.18
var hit_stop_enabled := true
var _hit_stop_until := 0
var _hit_stop_ready := 0
var _dissolve_noise: NoiseTexture2D = null


## Floating number that rises and fades. kind: "deal" (white), "crit" (gold),
## "hurt" (red), "heal" (green), "torpor" (purple), "struct" (grey).
func damage_number(where: Vector3, amount: float, kind: String = "deal") -> Label3D:
	var tree := get_tree()
	if tree == null or tree.current_scene == null or amount < 0.5:
		return null
	var cols := {"deal": Color(1, 1, 1), "crit": Color(1.0, 0.85, 0.25), "hurt": Color(1.0, 0.35, 0.3),
		"heal": Color(0.45, 1.0, 0.5), "torpor": Color(0.75, 0.5, 1.0), "struct": Color(0.8, 0.8, 0.8)}
	var l := Label3D.new()
	l.text = str(int(round(amount)))
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.0012 if kind != "crit" else 0.0016
	l.font_size = 40
	l.outline_size = 10
	l.modulate = cols.get(kind, Color.WHITE)
	l.outline_modulate = Color(0, 0, 0, 0.8)
	l.add_to_group("damage_number")
	tree.current_scene.add_child(l)
	# Spread rapid hits so their numbers don't stack on one spot.
	var near := 0
	for o in tree.get_nodes_in_group("damage_number"):
		if o != l and (o as Node3D).global_position.distance_to(where) < 2.5:
			near += 1
	l.global_position = where + Vector3(randf_range(-0.9, 0.9), 0.65 * mini(near, 5), randf_range(-0.9, 0.9))
	var tw := l.create_tween().set_parallel(true)
	tw.tween_property(l, "global_position", l.global_position + Vector3(0, 1.6, 0), 0.9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(l, "modulate:a", 0.0, 0.9).set_delay(0.35)
	tw.chain().tween_callback(l.queue_free)
	return l


## Freeze-frame on a solid hit: Engine.time_scale drops for `ms` real milliseconds.
## Rate-limited so flurries and AoE don't stutter. Returns true if it fired.
func hit_stop(ms: int = 55, scale: float = 0.05) -> bool:
	if not hit_stop_enabled:
		return false
	var now := Time.get_ticks_msec()
	if now < _hit_stop_ready:
		return false
	_hit_stop_ready = now + int(HIT_STOP_COOLDOWN * 1000.0) + ms
	_hit_stop_until = now + ms
	Engine.time_scale = scale
	return true


func hit_stop_active() -> bool:
	return Time.get_ticks_msec() < _hit_stop_until


func dissolve_noise() -> NoiseTexture2D:
	if _dissolve_noise == null:
		_dissolve_noise = NoiseTexture2D.new()
		var n := FastNoiseLite.new()
		n.frequency = 0.08
		_dissolve_noise.noise = n
		_dissolve_noise.seamless = true
		_dissolve_noise.width = 128
		_dissolve_noise.height = 128
	return _dissolve_noise


# ------------------------------------------------------------------ footstep puffs

const PUFF_POOL := 12
var _puffs: Array = []
var _puff_i := 0
var puffs_fired := 0


func _make_puff() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.one_shot = true
	p.amount = 10
	p.lifetime = 0.7
	p.explosiveness = 0.95
	p.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 70.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.6
	pm.gravity = Vector3(0, -1.2, 0)
	pm.damping_min = 2.0
	pm.damping_max = 3.0
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.8))
	curve.add_point(Vector2(1, 0))
	var ct := CurveTexture.new()
	ct.curve = curve
	pm.alpha_curve = ct
	p.process_material = pm
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.28, 0.28)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = preload("res://scripts/world/weather.gd")._soft_dot()
	mesh.material = mat
	p.draw_pass_1 = mesh
	p.emitting = false
	return p


func _exit_tree() -> void:
	# Pool entries that never entered a scene are not freed by it.
	for d in _prints:
		if is_instance_valid(d) and not d.is_inside_tree():
			d.free()
	_prints.clear()
	for p in _puffs:
		if is_instance_valid(p) and not p.is_inside_tree():
			p.free()
	_puffs.clear()


# ------------------------------------------------------------------ footprints

const PRINT_POOL := 48
var _prints: Array = []
var _print_i := 0
var prints_placed := 0
var _print_tex: ImageTexture = null


## Does this ground keep footprints? Ash / sand, snow and swamp mud do.
static func soft_ground(x: float, z: float, surf: String) -> bool:
	if surf == "sand" or surf == "snow":
		return true
	if surf == "water" or surf == "stone" or surf == "wood":
		return false
	return str(GameData.guild_at(x, z).get("biome", "")) == "swamp"


## Foot-shaped soft dark mask (sole + heel) and a matching normal map of the
## hollow, drawn once.
var _print_nrm: ImageTexture = null


static func _foot_depth(u: float, v: float) -> float:
	var sole := Vector2(u / 0.62, (v - 0.25) / 0.7).length()   # toes toward +Z (facing)
	var heel := Vector2(u / 0.48, (v + 0.55) / 0.36).length()
	var d := minf(sole, heel)
	return clampf((1.0 - d) * 2.5, 0.0, 1.0) - clampf(1.0 - absf(d - 1.05) * 7.0, 0.0, 1.0) * 0.3


func _footprint_texture() -> ImageTexture:
	if _print_tex:
		return _print_tex
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var nimg := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var e := 2.0 / n
	for y in n:
		for x in n:
			var u := (float(x) + 0.5) / n * 2.0 - 1.0
			var v := (float(y) + 0.5) / n * 2.0 - 1.0
			var h := _foot_depth(u, v)
			img.set_pixel(x, y, Color(0.0, 0.0, 0.0, clampf(absf(h) * 1.3, 0.0, 0.9)))
			var dx := (_foot_depth(u + e, v) - _foot_depth(u - e, v)) * 1.6
			var dy := (_foot_depth(u, v + e) - _foot_depth(u, v - e)) * 1.6
			var nv := Vector3(dx, dy, 1.0).normalized()   # a hollow: walls face inward
			nimg.set_pixel(x, y, Color(nv.x * 0.5 + 0.5, nv.y * 0.5 + 0.5, nv.z * 0.5 + 0.5, clampf(absf(h) * 2.0, 0.0, 1.0)))
	_print_tex = ImageTexture.create_from_image(img)
	_print_nrm = ImageTexture.create_from_image(nimg)
	return _print_tex


## Press a fading footprint into soft ground. yaw = facing, side = -1 / 1.
func footprint(at: Vector3, yaw: float, side: float, size: float = 1.0) -> void:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return
	var d: Decal
	var fresh := _prints.size() < PRINT_POOL
	if not fresh and not is_instance_valid(_prints[_print_i]):   # freed with the previous world
		_prints.clear()
		_print_i = 0
		fresh = true
	if fresh:
		d = Decal.new()
		d.texture_albedo = _footprint_texture()
		d.texture_normal = _print_nrm
		d.normal_fade = 0.5
		d.upper_fade = 0.3
		d.lower_fade = 0.3
		_prints.append(d)
	else:
		d = _prints[_print_i]
		_print_i = (_print_i + 1) % PRINT_POOL
	if not is_instance_valid(d):
		return
	if d.get_parent() != tree.current_scene:
		if d.get_parent():
			d.get_parent().remove_child(d)
		tree.current_scene.add_child(d)
	var s := clampf(size, 0.6, 4.0)
	d.size = Vector3(0.24 * s, 0.6, 0.36 * s)
	d.modulate = Color(0.06, 0.05, 0.045)   # pressed, damp ground reads darker
	d.albedo_mix = 0.9
	var off := Vector3(cos(yaw), 0, -sin(yaw)) * side * 0.11 * s
	d.global_transform = Transform3D(Basis(Vector3.UP, yaw), at + off + Vector3.UP * 0.15)
	if d.has_meta("tw"):
		var old: Tween = d.get_meta("tw")
		if old and old.is_valid():
			old.kill()
	var tw := d.create_tween()
	tw.tween_interval(9.0)
	tw.tween_property(d, "albedo_mix", 0.0, 3.0)
	d.set_meta("tw", tw)
	prints_placed += 1


var debris_fired := 0
var last_debris := ""
var _leaf_tex: ImageTexture = null


## Pointed-oval leaf with a midrib, white (tinted per particle).
func _leaf_texture() -> ImageTexture:
	if _leaf_tex:
		return _leaf_tex
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var u := (float(x) + 0.5) / n * 2.0 - 1.0
			var v := (float(y) + 0.5) / n * 2.0 - 1.0
			var w := 0.55 * (1.0 - v * v)              # pointed at both ends
			var inside := absf(u) < w
			var rib := 0.8 if absf(u) < 0.06 else 1.0
			img.set_pixel(x, y, Color(rib, rib, rib, 1.0 if inside else 0.0))
	img.generate_mipmaps()
	_leaf_tex = ImageTexture.create_from_image(img)
	return _leaf_tex


## Harvest debris: "leaves" flutter down slowly from a crown (green-to-autumn
## ramp), "chips" are stone flakes kicked out fast under gravity.
func debris(where: Vector3, kind: String, scale: float = 1.0, radius: float = 0.0, tint: Color = Color(0, 0, 0, 0)) -> void:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return
	debris_fired += 1
	last_debris = kind
	var feathers := kind == "feathers"
	var leaves := kind == "leaves" or feathers   # feathers flutter like leaves
	var p := GPUParticles3D.new()
	p.one_shot = true
	p.amount = int((10 if feathers else (34 if leaves else 14)) * clampf(scale, 0.5, 2.5))
	p.lifetime = 1.8 if feathers else (2.6 if leaves else 0.8)
	p.explosiveness = 0.85 if leaves else 1.0
	var m := ParticleProcessMaterial.new()
	if leaves and radius > 0.0:
		m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		m.emission_ring_axis = Vector3.UP
		m.emission_ring_radius = radius
		m.emission_ring_inner_radius = radius * 0.3
		m.emission_ring_height = 0.4
	else:
		m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		m.emission_sphere_radius = (0.35 if feathers else (1.6 if leaves else 0.3)) * scale
	m.direction = Vector3.UP
	m.spread = 180.0 if leaves else 60.0
	m.initial_velocity_min = 0.3 if leaves else 2.5
	m.initial_velocity_max = 1.2 if leaves else 5.5
	m.gravity = Vector3(0, -1.1, 0) if leaves else Vector3(0, -15, 0)
	m.damping_min = 1.5 if leaves else 0.5
	m.damping_max = 2.5 if leaves else 1.0
	if leaves:
		m.turbulence_enabled = true          # flutter
		m.turbulence_noise_strength = 1.2
		m.turbulence_noise_scale = 2.0
		m.turbulence_influence_min = 0.15
		m.turbulence_influence_max = 0.35
	m.angle_min = 0.0
	m.angle_max = 360.0
	m.angular_velocity_min = -220.0
	m.angular_velocity_max = 220.0
	m.scale_min = 0.6
	m.scale_max = 1.3
	var g := Gradient.new()
	if tint.a > 0.0:
		g.set_color(0, tint.darkened(0.15))
		g.set_color(1, tint.lightened(0.35))
	elif leaves:
		g.set_color(0, Color(0.45, 0.75, 0.25))
		g.set_color(1, Color(0.95, 0.75, 0.3))
	else:
		g.set_color(0, Color(0.45, 0.43, 0.4))
		g.set_color(1, Color(0.62, 0.6, 0.56))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	m.color_initial_ramp = gt
	p.process_material = m
	var mesh: PrimitiveMesh = QuadMesh.new() if leaves else BoxMesh.new()
	if leaves:
		(mesh as QuadMesh).size = Vector2(0.2, 0.14)
	else:
		(mesh as BoxMesh).size = Vector3(0.07, 0.05, 0.06)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.8
	if leaves:
		mat.albedo_texture = _leaf_texture()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.alpha_scissor_threshold = 0.5
		mat.backlight_enabled = true                  # sunlit leaves glow through
		mat.backlight = Color(0.45, 0.55, 0.25)
		mat.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES   # keeps the spin angle
		mat.billboard_keep_scale = true
	mesh.material = mat
	p.draw_pass_1 = mesh
	p.visibility_aabb = AABB(Vector3(-8, -12, -8), Vector3(16, 16, 16))
	tree.current_scene.add_child(p)
	p.global_position = where
	p.emitting = true
	tree.create_timer(p.lifetime + 0.5).timeout.connect(p.queue_free)


var spell_fx := 0


## Expanding ground ring in any colour (guild spells): grows to `radius`, fades.
func spell_ring(where: Vector3, col: Color, radius: float, time: float = 0.5) -> void:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return
	spell_fx += 1
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.9
	tm.outer_radius = 1.0
	tm.rings = 32
	mi.mesh = tm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(col.r * 2.0, col.g * 2.0, col.b * 2.0, 1.0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tree.current_scene.add_child(mi)
	mi.global_position = where + Vector3.UP * 0.15
	mi.scale = Vector3(0.3, 0.2, 0.3)
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(radius, 0.2, radius), time).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(m, "albedo_color:a", 0.0, time).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(mi.queue_free)


## Short-lived column of light (Plumbfall, Third Strike): drops in, fades.
func spell_beam(where: Vector3, col: Color, height: float = 22.0, time: float = 0.6) -> void:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return
	spell_fx += 1
	var host := Node3D.new()
	tree.current_scene.add_child(host)
	host.global_position = where
	var pil := loot_pillar(host, "common", height)
	var mi: MeshInstance3D = pil.get_child(0)
	(mi.material_override as ShaderMaterial).set_shader_parameter("tint", col)
	pil.scale = Vector3(2.2, 1.0, 2.2)
	var tw := host.create_tween()
	tw.tween_method(func(v: float) -> void: (mi.material_override as ShaderMaterial).set_shader_parameter("strength", v), 2.5, 0.0, time)
	tw.tween_callback(host.queue_free)
	_flash("light_nova", where, 1.5)


## A fading shell around a node (wards, heals, buffs) in the spell's colour.
func spell_aura(target: Node3D, col: Color, time: float = 1.2, radius: float = 1.1) -> void:
	if target == null or not is_instance_valid(target):
		return
	spell_fx += 1
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.2
	mi.mesh = sm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_FRONT          # inside-out: a soft rim around the walker
	m.albedo_color = Color(col.r, col.g, col.b, 0.5)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3.UP * 1.0
	target.add_child(mi)
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3.ONE * 1.15, time * 0.3)
	tw.tween_property(m, "albedo_color:a", 0.0, time * 0.7)
	tw.tween_callback(mi.queue_free)
var pillars_made := 0


static func rarity_color(rarity: String) -> Color:
	var c: Array = GameData.loot.get("rarity_colors", {}).get(rarity, [1.0, 1.0, 1.0])
	return Color(c[0], c[1], c[2])


## A rarity-coloured column of light over a reward (parented to it, so it goes
## when the reward does), with a glowing ground ring. Returns the pillar node.
func loot_pillar(parent: Node3D, rarity: String, height: float = 36.0) -> Node3D:
	pillars_made += 1
	var col := rarity_color(rarity)
	var root := Node3D.new()
	root.name = "LootPillar"
	root.set_meta("rarity", rarity)
	parent.add_child(root)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.22
	cm.bottom_radius = 0.42
	cm.height = height
	cm.cap_top = false
	cm.cap_bottom = false
	cm.radial_segments = 16
	mi.mesh = cm
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/light_pillar.gdshader")
	m.set_shader_parameter("tint", col)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position.y = height * 0.5
	root.add_child(mi)
	var ring := MeshInstance3D.new()
	var rm := TorusMesh.new()
	rm.inner_radius = 0.9
	rm.outer_radius = 1.15
	ring.mesh = rm
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	rmat.albedo_color = col * 0.9
	ring.material_override = rmat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.scale = Vector3(1.0, 0.15, 1.0)
	ring.position.y = 0.06
	root.add_child(ring)
	var tw := ring.create_tween().set_loops()
	tw.tween_property(ring, "scale", Vector3(1.25, 0.15, 1.25), 1.1).set_trans(Tween.TRANS_SINE)
	tw.tween_property(ring, "scale", Vector3(1.0, 0.15, 1.0), 1.1).set_trans(Tween.TRANS_SINE)
	return root


var glints := 0


## Attack tell: a sharp star of light (two crossed additive cards) at a
## creature's eye that flares and fades in ~0.3 s, plus a pinprick light.
func glint(where: Vector3, col: Color = Color(1.0, 0.95, 0.8), scale: float = 1.0) -> void:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return
	glints += 1
	var root := Node3D.new()
	tree.current_scene.add_child(root)
	root.global_position = where
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_texture = soft_texture()
	mat.albedo_color = col * 3.0
	mat.no_depth_test = true
	for k in 2:
		var q := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(0.9, 0.07) * scale if k == 0 else Vector2(0.07, 0.9) * scale
		q.mesh = qm
		q.material_override = mat
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(q)
	root.scale = Vector3.ONE * 0.2
	var tw := root.create_tween()
	tw.tween_property(root, "scale", Vector3.ONE, 0.09).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(root, "rotation:z", 0.6, 0.3)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.2)
	tw.tween_callback(root.queue_free)


## Small dust (or splash) burst at a foot. scale ~ creature size.
func puff(where: Vector3, color: Color, scale: float = 1.0, splash: bool = false) -> void:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return
	if _puffs.is_empty():
		for i in PUFF_POOL:
			_puffs.append(_make_puff())
	if not is_instance_valid(_puffs[_puff_i]):   # freed with the previous world
		_puffs[_puff_i] = _make_puff()
	var p: GPUParticles3D = _puffs[_puff_i]
	_puff_i = (_puff_i + 1) % PUFF_POOL
	if p.get_parent() != tree.current_scene:
		if p.get_parent():
			p.get_parent().remove_child(p)
		tree.current_scene.add_child(p)
	var pm := p.process_material as ParticleProcessMaterial
	pm.color = Color(0.85, 0.92, 1.0, 0.8) if splash else Color(color.lightened(0.25), 0.55)
	pm.initial_velocity_max = (3.0 if splash else 1.6) * scale
	pm.gravity = Vector3(0, -9.0 if splash else -1.2, 0)
	p.scale = Vector3.ONE * clampf(scale, 0.5, 4.0)
	p.global_position = where + Vector3.UP * 0.05
	p.restart()
	p.emitting = true
	puffs_fired += 1


## An arrow or bolt in flight: seen for a moment on its way, then stuck where it hit.
func arrow(from: Vector3, to: Vector3) -> void:
	var tree := get_tree()
	if tree == null or tree.current_scene == null or from.distance_to(to) < 0.6:
		return
	var a := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.012
	c.bottom_radius = 0.012
	c.height = 0.8
	c.radial_segments = 5
	c.rings = 1
	a.mesh = c
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.5, 0.38, 0.24)
	a.material_override = m
	tree.current_scene.add_child(a)
	var d := (to - from).normalized()
	a.global_position = from
	a.basis = Basis(Quaternion(Vector3.UP, d)) if absf(d.y) < 0.999 else Basis()
	var tw := a.create_tween()
	tw.tween_property(a, "global_position", to - d * 0.3, clampf(from.distance_to(to) / 90.0, 0.04, 0.6))
	tw.tween_interval(1.6)
	tw.tween_callback(a.queue_free)
