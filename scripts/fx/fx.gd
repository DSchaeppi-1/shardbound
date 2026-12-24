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
func projectile(fx_name: String, from: Vector3, to: Vector3, speed: float = 70.0) -> void:
	Sound.play("cast", from, 1.0, -3.0)
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.25
	sm.height = 0.5
	mi.mesh = sm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = _color(fx_name)
	m.emission_enabled = true
	m.emission = _color(fx_name)
	m.emission_energy_multiplier = 4.0
	mi.material_override = m
	root.add_child(mi)
	var l := OmniLight3D.new()
	l.light_color = _color(fx_name)
	l.light_energy = 2.5
	l.omni_range = 5.0
	root.add_child(l)
	var trail := GPUParticles3D.new()
	trail.amount = 40
	trail.lifetime = 0.35
	trail.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.spread = 15.0
	pm.initial_velocity_min = 0.2
	pm.initial_velocity_max = 1.0
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.4
	pm.scale_max = 1.0
	pm.color = _color(fx_name)
	trail.process_material = pm
	var dm := SphereMesh.new()
	dm.radius = 0.1
	dm.height = 0.2
	dm.material = m
	trail.draw_pass_1 = dm
	root.add_child(trail)
	get_tree().current_scene.add_child(root)
	root.global_position = from
	var t := maxf(0.05, from.distance_to(to) / speed)
	var tw := root.create_tween()
	tw.tween_property(root, "global_position", to, t)
	tw.tween_callback(func(): play(fx_name, to, 1.2); root.queue_free())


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
