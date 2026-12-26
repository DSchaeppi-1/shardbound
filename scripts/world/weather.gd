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


func force(k: String) -> void:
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
			if remaining <= 0.0:
				start(roll(biome))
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

func flash() -> void:
	flashes += 1
	var env: Environment = main.env
	var e0 := env.background_energy_multiplier
	var tw := create_tween()
	tw.tween_property(env, "background_energy_multiplier", e0 + 2.5, 0.05)
	tw.tween_property(env, "background_energy_multiplier", e0, 0.25)
	get_tree().create_timer(_rng.randf_range(0.4, 1.6)).timeout.connect(func(): Sound.play("boom", null, 0.7, -2.0))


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
