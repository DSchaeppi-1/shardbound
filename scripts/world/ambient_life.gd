extends Node3D
## Ambient life (data/ambient.json): per-biome particle sets that follow the
## player near the ground (fireflies at night in jungle/swamp, embers in the
## badlands, dust motes by day on the Plaza, glowing motes in city streets at
## night, sunlit dust in the jungle shafts and pollen on the breeze by day)
## plus a flock of birds circling overhead. Eased by daylight, thinned
## by rain, off in the Undercroft.

const DATA := "res://data/ambient.json"
const Weather := preload("res://scripts/world/weather.gd")

var main: Node
var cfg: Dictionary = {}
var biome := "plaza"
var sets: Dictionary = {}          # name -> GPUParticles3D
var birds: MultiMeshInstance3D
var _bird_count := 0
var _flock_center := Vector3.ZERO
var _bird_phase: Array = []        # per bird [radius, speed, height, offset]
var _bird_t := 0.0                 # game time (pauses with hit-stop)
var bird_positions: PackedVector3Array = PackedVector3Array()   # last placed (the dummy renderer can't read MultiMesh back)


func _ready() -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	cfg = d if d is Dictionary else {"sets": {}, "biomes": {}}
	for n: String in cfg.get("sets", {}):
		sets[n] = _make_set(n, cfg["sets"][n])
	_make_birds(24)
	Events.district_entered.connect(func(g: Dictionary): set_biome("plaza" if g.is_empty() else str(g.get("biome", "plaza"))))


func set_biome(b: String) -> void:
	biome = b
	_bird_count = int(cfg.get("biomes", {}).get(b, {}).get("birds", 0))


func active_sets() -> Array:
	return cfg.get("biomes", {}).get(biome, {}).get("sets", [])


## 0..1 strength of a set right now (daylight window x rain).
func strength(n: String) -> float:
	var s: Dictionary = cfg.get("sets", {}).get(n, {})
	if s.is_empty() or not (n in active_sets()):
		return 0.0
	var day: float = main.daylight() if main and main.has_method("daylight") else 1.0
	var v := 1.0
	match str(s.get("time", "any")):
		"night": v = clampf(1.0 - day * 1.6, 0.0, 1.0)
		"day": v = clampf(day * 1.4 - 0.2, 0.0, 1.0)
	if s.get("rain_dampen", false) and main and main.get("weather"):
		var wk: String = main.weather.kind
		if wk in ["rain", "storm"]:
			v *= 1.0 - main.weather.intensity * 0.85
	return v


func _process(dt: float) -> void:
	if main == null or main.player == null:
		return
	var p: Node3D = main.player
	var under: bool = p.in_undercroft
	global_position = Vector3(p.global_position.x, p.global_position.y, p.global_position.z)
	for n in sets:
		var st := 0.0 if under else strength(n)
		var ps: GPUParticles3D = sets[n]
		ps.emitting = st > 0.03
		ps.amount_ratio = clampf(st, 0.05, 1.0)
	_tick_birds(dt, under)


func _make_set(n: String, s: Dictionary) -> GPUParticles3D:
	var ps := GPUParticles3D.new()
	ps.name = "Ambient_" + n
	ps.amount = int(s.get("amount", 150))
	ps.lifetime = float(s.get("life", 6.0))
	ps.local_coords = false
	var pm := ParticleProcessMaterial.new()
	var h: Array = s.get("height", [0.5, 3.0])
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	var ext := float(s.get("extent", 26.0))    # half-width of the box around the player
	pm.emission_box_extents = Vector3(ext, (float(h[1]) - float(h[0])) * 0.5, ext)
	ps.position.y = (float(h[0]) + float(h[1])) * 0.5
	var sp: Array = s.get("speed", [0.1, 0.3])
	pm.initial_velocity_min = float(sp[0])
	pm.initial_velocity_max = float(sp[1])
	pm.direction = Vector3(0, 1, 0) if s.get("rise", false) else Vector3(1, 0.2, 0)
	pm.spread = 180.0 if not s.get("rise", false) else 25.0
	pm.gravity = Vector3(0, 0.25 if s.get("rise", false) else 0.0, 0)
	if s.has("wind"):     # steady drift (pollen on the breeze)
		var w: Array = s["wind"]
		pm.gravity += Vector3(float(w[0]), 0.0, float(w[1]))
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.0
	pm.turbulence_noise_scale = 3.0
	# Fade in / out over each particle's life.
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0))
	curve.add_point(Vector2(0.2, 1))
	curve.add_point(Vector2(0.8, 1))
	curve.add_point(Vector2(1, 0))
	var ct := CurveTexture.new()
	ct.curve = curve
	pm.alpha_curve = ct
	var c: Array = s.get("color", [1, 1, 1])
	var col := Color(c[0], c[1], c[2])
	var mesh := QuadMesh.new()
	var sz := float(s.get("size", 0.06))
	mesh.size = Vector2(sz, sz)
	var mat := StandardMaterial3D.new()
	# "lit" sets take real lighting (additive): they sparkle where the sun
	# reaches - in the canopy shafts - and vanish in shadow, like real dust.
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX if s.get("lit", false) else BaseMaterial3D.SHADING_MODE_UNSHADED
	if s.get("lit", false):
		mat.disable_ambient_light = true
		mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = col * float(s.get("glow", 1.0))
	mat.albedo_texture = Weather._soft_dot()
	mesh.material = mat
	ps.draw_pass_1 = mesh
	ps.process_material = pm
	ps.emitting = false
	ps.visibility_aabb = AABB(Vector3(-30, -14, -30), Vector3(60, 28, 60))
	add_child(ps)
	return ps


# ------------------------------------------------------------------ birds

static func bird_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Two wings meeting at a small body (forward = -Z).
	for side in [-1.0, 1.0]:
		st.add_vertex(Vector3(0, 0, -0.25))
		st.add_vertex(Vector3(side * 0.9, 0.08, 0.15))
		st.add_vertex(Vector3(0, 0, 0.2))
	return st.commit()


func _make_birds(n: int) -> void:
	birds = MultiMeshInstance3D.new()
	birds.name = "Birds"
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = bird_mesh()
	mm.instance_count = n
	mm.visible_instance_count = 0
	birds.multimesh = mm
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://assets/shaders/bird.gdshader")
	birds.material_override = mat
	birds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	birds.top_level = true
	add_child(birds)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in n:
		_bird_phase.append([rng.randf_range(14.0, 34.0), rng.randf_range(0.25, 0.5) * (1.0 if i % 3 else -1.0), rng.randf_range(28.0, 46.0), rng.randf() * TAU])


func _tick_birds(dt: float, under: bool) -> void:
	var p: Node3D = main.player
	var want: int = 0 if under else _bird_count
	if main.has_method("daylight") and main.daylight() < 0.15:
		want = 0   # roosting at night
	birds.multimesh.visible_instance_count = mini(want, birds.multimesh.instance_count)
	if want == 0:
		return
	# The flock lazily follows the player, staying ~40 m ahead of them.
	var goal := p.global_position + Vector3(25, 0, -30)
	_flock_center = goal if _flock_center == Vector3.ZERO else _flock_center.lerp(goal, clampf(dt * 0.15, 0.0, 1.0))
	var ground := GameData.height(_flock_center.x, _flock_center.z)
	_bird_t += dt
	var t := _bird_t
	for i in want:
		var ph: Array = _bird_phase[i]
		var a: float = t * float(ph[1]) + float(ph[3])
		var pos := Vector3(_flock_center.x + cos(a) * float(ph[0]), ground + float(ph[2]) + sin(t * 0.7 + i) * 2.0, _flock_center.z + sin(a) * float(ph[0]))
		var tangent := Vector3(-sin(a), 0, cos(a)) * signf(float(ph[1]))
		var b := Basis.looking_at(tangent, Vector3.UP).rotated(tangent.normalized(), 0.35 * signf(float(ph[1])))
		birds.multimesh.set_instance_transform(i, Transform3D(b.scaled(Vector3.ONE * 1.3), pos))
		if bird_positions.size() <= i:
			bird_positions.resize(i + 1)
		bird_positions[i] = pos
