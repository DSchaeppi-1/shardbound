extends Node
## Visual effects front-end. Uses Effekseer (EffekseerEmitter3D) when the addon
## is installed and an effect file exists at res://assets/fx/<name>.efkefc;
## otherwise falls back to a one-shot GPUParticles3D burst so the game always runs.

const EFFECT_DIR := "res://assets/fx/"

var _effekseer := false
var _cache: Dictionary = {}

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
