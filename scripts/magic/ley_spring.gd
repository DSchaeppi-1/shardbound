extends Node3D
## Ley spring: a well where the land's element wells up. A ring of standing
## stones around a glowing pool, a pillar of light visible from far away and
## rising motes. Channel it (E) to refill your mana and deepen your attunement
## to its element (+10 % regen there per step, up to +100 %); it then dims and
## recharges over RECHARGE seconds.

const RECHARGE := 180.0
const ATTUNE_STEP := 0.1

var element := "aether"
var charge := 1.0                 # 1 = ready
var uses := 0
var _pool_mat: StandardMaterial3D
var _beam_mat: StandardMaterial3D
var _light: OmniLight3D
var _motes: GPUParticles3D
var _t := 0.0


func setup(el: String) -> void:
	element = el
	add_to_group("interactable")
	add_to_group("ley_spring")
	var col := GameData.element_color(el)
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.42, 0.4, 0.38)
	stone.roughness = 0.9
	preload("res://scripts/fx/surface_detail.gd").apply(stone, "leather", 0.8)
	for k in 7:
		var a := TAU * k / 7.0
		var st := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.5, 1.4 + 0.5 * sin(k * 2.3), 0.4)
		st.mesh = bm
		st.material_override = stone
		st.position = Vector3(cos(a) * 2.2, bm.size.y * 0.5 - 0.1, sin(a) * 2.2)
		st.rotation = Vector3(0.08 * sin(k * 1.7), -a, 0.1 * cos(k))
		add_child(st)
	_pool_mat = StandardMaterial3D.new()
	_pool_mat.albedo_color = col.darkened(0.3)
	_pool_mat.emission_enabled = true
	_pool_mat.emission = col
	_pool_mat.emission_energy_multiplier = 2.5
	_pool_mat.roughness = 0.05
	var pool := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 1.5
	pm.bottom_radius = 1.5
	pm.height = 0.08
	pool.mesh = pm
	pool.material_override = _pool_mat
	pool.position.y = 0.05
	add_child(pool)
	# Light pillar: tall, unshaded, additive - a landmark across the district.
	_beam_mat = StandardMaterial3D.new()
	_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_beam_mat.albedo_color = Color(col.r, col.g, col.b, 0.22)
	_beam_mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	_beam_mat.distance_fade_min_distance = 2.0
	_beam_mat.distance_fade_max_distance = 12.0
	var beam := MeshInstance3D.new()
	var bc := CylinderMesh.new()
	bc.top_radius = 0.2
	bc.bottom_radius = 0.9
	bc.height = 60.0
	bc.cap_top = false
	bc.cap_bottom = false
	beam.mesh = bc
	beam.material_override = _beam_mat
	beam.position.y = 30.0
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beam)
	_light = OmniLight3D.new()
	_light.light_color = col
	_light.light_energy = 1.6
	_light.omni_range = 9.0
	_light.position.y = 1.2
	_light.distance_fade_enabled = true
	_light.distance_fade_begin = 90.0
	_light.distance_fade_length = 30.0
	add_child(_light)
	_motes = GPUParticles3D.new()
	_motes.amount = 40
	_motes.lifetime = 3.0
	var mp := ParticleProcessMaterial.new()
	mp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	mp.emission_sphere_radius = 1.4
	mp.direction = Vector3.UP
	mp.spread = 10.0
	mp.initial_velocity_min = 0.6
	mp.initial_velocity_max = 1.4
	mp.gravity = Vector3(0, 0.3, 0)
	mp.color = col.lightened(0.3)
	_motes.process_material = mp
	var mote := SphereMesh.new()
	mote.radius = 0.05
	mote.height = 0.1
	var mm := StandardMaterial3D.new()
	mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm.vertex_color_use_as_albedo = true
	mm.emission_enabled = true
	mm.emission = col
	mm.emission_energy_multiplier = 3.0
	mote.material = mm
	_motes.draw_pass_1 = mote
	_motes.position.y = 0.4
	add_child(_motes)


func _process(dt: float) -> void:
	_t += dt
	if charge < 1.0:
		charge = minf(1.0, charge + dt / RECHARGE)
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_to(global_position) > 400.0:
		_motes.emitting = false
		return       # far: skip the per-frame material pulse
	var k := 0.25 + 0.75 * charge
	_pool_mat.emission_energy_multiplier = (2.0 + 0.6 * sin(_t * 2.0)) * k
	_beam_mat.albedo_color.a = 0.22 * k * k
	_light.light_energy = 1.6 * k
	_motes.emitting = charge >= 1.0


func display_name() -> String:
	return "%s ley spring" % GameData.mana_cfg.get("elements", {}).get(element, {}).get("name", element)


## Channel the spring: full mana and a step of attunement, then it recharges.
## Text for the HUD interaction prompt.
func interact_label() -> String:
	return ("Channel the " + display_name()) if charge >= 1.0 else (display_name() + " (gathering power)")


func interact(_player: Node) -> void:
	if charge < 1.0:
		Events.say("The %s is spent; its power gathers again (%d s)" % [display_name(), int((1.0 - charge) * RECHARGE)])
		return
	charge = 0.0
	uses += 1
	GameState.mana = GameState.max_mana()
	var att := minf(1.0, float(GameState.attunement.get(element, 0.0)) + ATTUNE_STEP)
	GameState.attunement[element] = att
	GameState.notify("channel", element)
	FX.play("nature_nova" if element == "verdance" else ("fire_bolt" if element == "ember" else ("shadow_nova" if element == "gloom" else "mind_nova")), global_position + Vector3.UP, 1.5)
	Sound.play("chime", global_position)
	Events.say("You channel the %s: mana surges. %s attunement %d%%" % [display_name(), GameData.mana_cfg.get("elements", {}).get(element, {}).get("name", element), int(att * 100.0)])
