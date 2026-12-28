extends Node3D
## Weather: picks a weather kind per district (data/weather.json weights),
## ramps its intensity in and out, and drives particles that follow the
## camera (rain / ash / spores), wind (grass + canopy sway), extra fog,
## ground wetness (terrain splat shader), lightning flashes + thunder and the
## rain loop. Hidden in the Undercroft.

const DATA := "res://data/weather.json"

var main: Node
var cfg: Dictionary = {}
var kind := "clear"
var intensity := 0.0              # 0..1, ramps toward 1 while a spell lasts
var remaining := 0.0              # seconds left of the current spell
var locked := false               # tests / screenshots pin the weather
var biome := "plaza"
var _target := "clear"            # kind fading in after the current one fades out
var _particles: Dictionary = {}   # name -> GPUParticles3D
var _lightning_t := 6.0
var _base_sway: Dictionary = {}   # ShaderMaterial -> base sway
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	cfg = d if d is Dictionary else {"kinds": {"clear": {}}, "biomes": {}}
	_rng.randomize()
	for n in ["rain", "ash", "spores"]:
		_particles[n] = _make_particles(n)
	Events.district_entered.connect(func(g: Dictionary): set_biome("plaza" if g.is_empty() else str(g.get("biome", "plaza"))))


func kind_def(k: String = kind) -> Dictionary:
	return cfg.get("kinds", {}).get(k, {})


## Weighted pick from the biome's table.
func roll(b: String) -> String:
	var table: Dictionary = cfg.get("biomes", {}).get(b, {"clear": 1})
	var total := 0.0
	for k in table:
		total += float(table[k])
	var r := _rng.randf() * total
	for k in table:
		r -= float(table[k])
		if r <= 0.0:
			return k
	return "clear"


func set_biome(b: String) -> void:
	biome = b
	if locked:
		return
	var table: Dictionary = cfg.get("biomes", {}).get(b, {})
	if not table.has(kind):
		start(roll(b))


## Begin a new spell. Immediate = skip the fade (tests / screenshots).
func start(k: String, immediate: bool = false) -> void:
	var dur: Array = cfg.get("dur", [90, 240])
	remaining = _rng.randf_range(float(dur[0]), float(dur[1]))
	if immediate or k == kind:
		kind = k
		_target = k
		if immediate:
			intensity = 1.0 if k != "clear" else 0.0
		return
	_target = k   # fade the current kind out first


# ------------------------------------------------------------------ approaching fronts

const WET := ["rain", "storm"]
const CURTAINS := 7
var incoming := ""               # wet kind on its way ("" = none)
var front_t := 0.0               # seconds until it arrives
var front_len := 45.0
var front_dir := Vector3.RIGHT   # where it comes from (flat, unit)
var fronts := 0                  # tests
var _curtains: Array = []
var _curtain_mat: ShaderMaterial
var _rumble_t := 0.0


## A front of `k` starts approaching from a random bearing; it arrives (the
## weather actually starts) after `approach` seconds (weather.json, 45 s).
func begin_front(k: String, secs: float = -1.0) -> void:
	incoming = k
	front_len = secs if secs > 0.0 else float(cfg.get("approach", 45.0))
	front_t = front_len
	var a := _rng.randf() * TAU
	front_dir = Vector3(cos(a), 0.0, sin(a))
	fronts += 1
	remaining = front_len + 5.0
	if _curtains.is_empty():
		_curtain_mat = ShaderMaterial.new()
		_curtain_mat.shader = preload("res://assets/shaders/rain_curtain.gdshader")
		for i in CURTAINS:
			var mi := MeshInstance3D.new()
			var q := QuadMesh.new()
			q.size = Vector2(1.0, 1.0)
			q.center_offset = Vector3(0, 0.5, 0)
			mi.mesh = q
			mi.material_override = _curtain_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.extra_cull_margin = 400.0
			main.add_child(mi)
			_curtains.append(mi)
	var names := {0: "east", 1: "south-east", 2: "south", 3: "south-west", 4: "west", 5: "north-west", 6: "north", 7: "north-east"}
	var oct := int(round(fposmod(atan2(front_dir.z, front_dir.x), TAU) / (TAU / 8.0))) % 8
	Events.say("%s is coming from the %s" % ["A storm" if k == "storm" else "Rain", names[oct]])


func front_amount() -> float:
	return 0.0 if incoming == "" else 1.0 - front_t / maxf(front_len, 0.01)


func _tick_front(dt: float) -> void:
	if incoming == "":
		for c in _curtains:
			(c as Node3D).visible = false
		if main.get("sky_mat") and main.sky_mat:
			main.sky_mat.set_shader_parameter("front", 0.0)
		return
	front_t -= dt
	var k := front_amount()
	var cam_pos: Vector3 = main.player.camera.global_position
	var dist := lerpf(220.0, 90.0, k)
	var side := Vector3(-front_dir.z, 0.0, front_dir.x)
	for i in _curtains.size():
		var mi: MeshInstance3D = _curtains[i]
		var off := (float(i) - float(CURTAINS - 1) * 0.5) * 55.0
		var p := cam_pos + front_dir * (dist + absf(off) * 0.25) + side * off
		p.y = GameData.height(p.x, p.z) - 5.0
		mi.global_position = p
		mi.scale = Vector3(70.0, 140.0, 1.0)
		mi.visible = true
	_curtain_mat.set_shader_parameter("amount", smoothstep(0.0, 0.3, k) * (1.0 if incoming == "storm" else 0.75))
	if main.get("sky_mat") and main.sky_mat:
		main.sky_mat.set_shader_parameter("front_dir", front_dir)
		main.sky_mat.set_shader_parameter("front", k)
	if incoming == "storm":
		_rumble_t -= dt
		if _rumble_t <= 0.0:
			_rumble_t = _rng.randf_range(6.0, 12.0)
			Sound.play("boom", null, 0.45, -20.0 + k * 8.0)   # distant thunder
	if front_t <= 0.0:
		var arrived := incoming
		incoming = ""
		start(arrived)


func force(k: String) -> void:
	incoming = ""
	locked = true
	start(k, true)
	_apply(0.0)


func particles_on(n: String) -> bool:
	return _particles.has(n) and (_particles[n] as GPUParticles3D).emitting


func wind_mult() -> float:
	return lerpf(1.0, float(kind_def().get("wind", 1.0)), intensity)


func overcast() -> float:
	return float(kind_def().get("overcast", 0.0)) * intensity


func fog_extra() -> float:
	return float(kind_def().get("fog", 0.0)) * intensity


func wetness() -> float:
	return float(kind_def().get("wet", 0.0)) * intensity


func _process(dt: float) -> void:
	if main == null or main.player == null:
		return
	var ramp := float(cfg.get("ramp", 8.0))
	if _target != kind:
		intensity = move_toward(intensity, 0.0, dt / ramp)
		if intensity <= 0.0:
			kind = _target
	else:
		intensity = move_toward(intensity, 1.0 if kind != "clear" else 0.0, dt / ramp)
		if not locked:
			remaining -= dt
			if remaining <= 0.0 and incoming == "":
				var nxt := roll(biome)
				if nxt in WET and nxt != kind and not main.player.in_undercroft:
					begin_front(nxt)     # rain you can see coming
				else:
					start(nxt)
	_tick_front(dt)
	_apply(dt)


func _apply(dt: float) -> void:
	if main == null or main.player == null:
		return
	var under: bool = main.player.in_undercroft
	var cam: Camera3D = main.player.camera
	global_position = cam.global_position
	var pk: String = str(kind_def().get("particles", ""))
	for n in _particles:
		var p: GPUParticles3D = _particles[n]
		var on: bool = n == pk and intensity > 0.02 and not under
		p.emitting = on
		p.amount_ratio = clampf(intensity, 0.05, 1.0)
	# Wind on grass + canopies.
	var w := wind_mult()
	if main.get("grass") and main.grass.get("_mat"):
		_set_sway(main.grass._mat, w)
	if main.get("streamer"):
		for k in main.streamer._mats:
			var m = main.streamer._mats[k]
			if m is ShaderMaterial and m.shader and m.shader.resource_path.ends_with("foliage_sway.gdshader"):
				_set_sway(m, w)
		var gm = main.streamer.get("_ground_mat")
		if gm is ShaderMaterial:
			gm.set_shader_parameter("wetness", 0.0 if under else wetness())
	Sound.set_rain(0.0 if under else float(kind_def().get("sound", 0.0)) * intensity)
	# Lightning: brief sky + sun flash, thunder a moment later.
	if kind_def().get("lightning", false) and intensity > 0.6 and not under:
		_lightning_t -= dt
		if _lightning_t <= 0.0:
			_lightning_t = _rng.randf_range(7.0, 18.0)
			flash()


func _set_sway(m: ShaderMaterial, mult: float) -> void:
	if not _base_sway.has(m):
		var v = m.get_shader_parameter("sway")
		_base_sway[m] = float(v) if v != null else 0.15
	m.set_shader_parameter("sway", float(_base_sway[m]) * mult)


var flashes := 0

var bolts := 0
var last_strike := Vector3.ZERO


func flash() -> void:
	flashes += 1
	var env: Environment = main.env
	var e0 := env.background_energy_multiplier
	var tw := create_tween()
	tw.tween_property(env, "background_energy_multiplier", e0 + 2.5, 0.05)
	tw.tween_property(env, "background_energy_multiplier", e0, 0.25)
	var dist := 400.0
	var pl: Node3D = main.player if main and main.get("player") else null
	if pl and is_instance_valid(pl):
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(80.0, 260.0)
		var at := pl.global_position + Vector3(cos(a) * r, 0, sin(a) * r)
		at.y = GameData.height(at.x, at.z)
		strike(at)
		dist = r
	# Thunder follows at the speed of sound, quieter with distance.
	get_tree().create_timer(dist / 343.0).timeout.connect(func(): Sound.play("boom", null, 0.7, -2.0 - dist / 40.0))


## A visible lightning bolt: jagged emissive segments from the cloud base to
## the ground with one branch, plus a strike light that floods the area.
func strike(at: Vector3) -> Node3D:
	bolts += 1
	last_strike = at
	var root := Node3D.new()
	root.name = "LightningBolt"
	main.add_child(root)
	root.global_position = at
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.85, 0.9, 1.0)
	m.emission_enabled = true
	m.emission = Color(0.75, 0.85, 1.0)
	m.emission_energy_multiplier = 12.0
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var top := 220.0
	var pts: Array = [Vector3(0, top, 0)]
	var p := Vector3(0, top, 0)
	for i in 14:
		p = Vector3(p.x + _rng.randf_range(-9, 9), top * (1.0 - float(i + 1) / 14.0), p.z + _rng.randf_range(-9, 9))
		pts.append(p)
	pts[pts.size() - 1] = Vector3.ZERO
	_bolt_path(root, pts, m, 0.7)
	var b0: Vector3 = pts[5]
	var branch: Array = [b0]
	for i in 5:
		b0 = b0 + Vector3(_rng.randf_range(4, 14), -_rng.randf_range(10, 22), _rng.randf_range(-8, 8))
		branch.append(b0)
	_bolt_path(root, branch, m, 0.35)
	var l := OmniLight3D.new()
	l.light_color = Color(0.75, 0.85, 1.0)
	l.light_energy = 10.0
	l.omni_range = 140.0
	l.position = Vector3(0, 30, 0)
	root.add_child(l)
	var tw := root.create_tween().set_parallel(true)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.35).set_delay(0.08)
	tw.tween_property(l, "light_energy", 0.0, 0.3).set_delay(0.05)
	tw.chain().tween_callback(root.queue_free)
	return root


func _bolt_path(root: Node3D, pts: Array, m: Material, w: float) -> void:
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var seg := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(w, a.distance_to(b), w)
		seg.mesh = bm
		seg.material_override = m
		seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(seg)
		seg.position = (a + b) * 0.5
		var dir := (b - a).normalized()
		if absf(dir.dot(Vector3.FORWARD)) < 0.99:
			seg.basis = Basis.looking_at(dir, Vector3.FORWARD).rotated(Vector3.UP, 0.0) * Basis(Vector3.RIGHT, PI / 2)


func _make_particles(n: String) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Weather_" + n
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(28, 1, 28)
	var mesh := QuadMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	match n:
		"rain":
			p.amount = 4200
			p.lifetime = 1.1
			p.position.y = 16.0
			pm.direction = Vector3(0.15, -1, 0.05)
			pm.spread = 3.0
			pm.initial_velocity_min = 24.0
			pm.initial_velocity_max = 30.0
			pm.gravity = Vector3(0, -20, 0)
			mesh.size = Vector2(0.03, 0.7)
			mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
			pm.color = Color(0.78, 0.84, 0.95, 0.6)
		"ash":
			p.amount = 1600
			p.lifetime = 7.0
			p.position.y = 7.0
			pm.direction = Vector3(0.3, -1, 0.1)
			pm.initial_velocity_min = 0.6
			pm.initial_velocity_max = 1.4
			pm.gravity = Vector3(0.3, -0.6, 0)
			pm.turbulence_enabled = true
			pm.turbulence_noise_strength = 0.6
			mesh.size = Vector2(0.14, 0.14)
			pm.emission_box_extents = Vector3(22, 6, 22)
			pm.color = Color(0.32, 0.3, 0.29, 0.85)
		"spores":
			p.amount = 900
			p.lifetime = 9.0
			p.position.y = 2.0
			pm.emission_box_extents = Vector3(24, 4, 24)
			pm.direction = Vector3(0, 1, 0)
			pm.initial_velocity_min = 0.1
			pm.initial_velocity_max = 0.4
			pm.gravity = Vector3(0, 0.05, 0)
			pm.turbulence_enabled = true
			pm.turbulence_noise_strength = 1.2
			mesh.size = Vector2(0.12, 0.12)
			pm.color = Color(0.85, 0.6, 1.0, 0.85)
			mat.emission_enabled = true
			mat.emission = Color(0.7, 0.4, 1.0)
			mat.emission_energy_multiplier = 1.5
	if n != "rain":
		mat.albedo_texture = _soft_dot()   # round, soft-edged flakes / motes
	mesh.material = mat
	p.draw_pass_1 = mesh
	p.process_material = pm
	p.local_coords = false
	p.emitting = false
	p.visibility_aabb = AABB(Vector3(-32, -24, -32), Vector3(64, 48, 64))
	add_child(p)
	return p


static func _soft_dot() -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.45, Color(1, 1, 1, 0.75))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 32
	t.height = 32
	return t
