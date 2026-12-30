extends Node3D
## The Rotbloom Undercroft: a diggable voxel pocket-realm under the Rotbloom
## Circle district, built with Zylann's Voxel Tools (VoxelTerrain + Transvoxel).
## Reached through a rift portal on the surface. Digging (LMB with any tool when
## nothing else is targeted) carves the terrain and yields stone, ore and
## aether shards.
##
## Optional: only built when the editor/runtime includes the voxel module
## (custom Godot 4.7.2 build, see docs/TECH_STACK.md).

const DEPTH := -600.0
const SIZE := Vector3(192, 140, 192)
const SDF_CHANNEL := 1          # VoxelBuffer.CHANNEL_SDF
const MODE_REMOVE := 1          # VoxelTool.MODE_REMOVE

var terrain: Node3D
var tool: Object
var base := Vector3.ZERO        # centre of the realm floor
var surface_portal: Node3D
var exit_portal: Node3D
var viewer: Node3D
var main: Node
var _saved_fog := Color.WHITE
var _saved_density := 0.0


static func available() -> bool:
	return ClassDB.class_exists("VoxelTerrain") and ClassDB.class_exists("VoxelGeneratorNoise")


func setup(m: Node, district: int) -> void:
	main = m
	add_to_group("undercroft")
	var surface := GameData.site_slot(district, "undercroft")
	base = Vector3(surface.x, DEPTH, surface.z)
	terrain = ClassDB.instantiate("VoxelTerrain")
	var gen: Resource = ClassDB.instantiate("VoxelGeneratorNoise")
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n.frequency = 0.025
	n.fractal_octaves = 3
	n.seed = GameData.world_seed + 99
	gen.set("channel", SDF_CHANNEL)
	gen.set("noise", n)
	gen.set("height_start", DEPTH - 20.0)
	gen.set("height_range", 45.0)
	terrain.set("generator", gen)
	terrain.set("mesher", ClassDB.instantiate("VoxelMesherTransvoxel"))
	terrain.set("bounds", AABB(base - Vector3(SIZE.x * 0.5, 90, SIZE.z * 0.5), SIZE))
	terrain.set("generate_collisions", true)
	terrain.set("collision_layer", 1)
	terrain.set("max_view_distance", 128)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.28, 0.24, 0.30)
	mat.uv1_triplanar = true
	mat.roughness = 0.95
	var tex := NoiseTexture2D.new()
	var tn := FastNoiseLite.new()
	tn.frequency = 0.1
	tex.noise = tn
	tex.seamless = true
	mat.albedo_texture = tex
	mat.uv1_scale = Vector3(0.2, 0.2, 0.2)
	terrain.set("material_override", mat)
	add_child(terrain)
	tool = terrain.call("get_voxel_tool")
	tool.set("channel", SDF_CHANNEL)
	_decorate()
	surface_portal = _portal(surface + Vector3(0, 0.2, 0), "Rift to the Undercroft", true)
	exit_portal = _portal(base + Vector3(0, 10, 0), "Rift to the surface", false)


## Glowing fungus lights so the realm reads as underground.
func _decorate() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = GameData.world_seed + 7
	var cap := CylinderMesh.new()
	cap.top_radius = 0.05
	cap.bottom_radius = 0.5
	cap.height = 0.3
	cap.radial_segments = 10
	var stem := CylinderMesh.new()
	stem.top_radius = 0.07
	stem.bottom_radius = 0.1
	stem.height = 0.7
	stem.radial_segments = 6
	var stem_mat := StandardMaterial3D.new()
	stem_mat.albedo_color = Color(0.75, 0.72, 0.65)
	stem_mat.roughness = 0.8
	for i in 30:
		var col := Color(0.5, 1.0, 0.6) if i % 2 == 0 else Color(0.8, 0.5, 1.0)
		var spread := 30.0 if i < 14 else 80.0          # dense around the arrival point
		var at := base + Vector3(rng.randf_range(-spread, spread), rng.randf_range(0, 18), rng.randf_range(-spread, spread))
		var l := OmniLight3D.new()
		l.light_color = col
		l.light_energy = 2.8
		l.omni_range = 18.0
		l.position = at + Vector3.UP * 0.8
		l.add_to_group("undercroft_glow")
		add_child(l)
		# Visible bioluminescent cluster under the light.
		var cm := StandardMaterial3D.new()
		cm.albedo_color = col
		cm.emission_enabled = true
		cm.emission = col
		cm.emission_energy_multiplier = 3.0
		for k in rng.randi_range(4, 7):
			var off := Vector3(rng.randf_range(-1.2, 1.2), 0, rng.randf_range(-1.2, 1.2))
			var sc := rng.randf_range(0.5, 1.4)
			var st := MeshInstance3D.new()
			st.mesh = stem
			st.material_override = stem_mat
			st.position = at + off + Vector3.UP * 0.35 * sc
			st.scale = Vector3.ONE * sc
			add_child(st)
			var cp := MeshInstance3D.new()
			cp.mesh = cap
			cp.material_override = cm
			cp.position = at + off + Vector3.UP * 0.75 * sc
			cp.scale = Vector3.ONE * sc
			add_child(cp)
		var motes := GPUParticles3D.new()
		motes.amount = 16
		motes.lifetime = 4.0
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 2.0
		pm.direction = Vector3.UP
		pm.initial_velocity_min = 0.1
		pm.initial_velocity_max = 0.4
		pm.gravity = Vector3(0, 0.05, 0)
		pm.color = col
		motes.process_material = pm
		var mote := SphereMesh.new()
		mote.radius = 0.04
		mote.height = 0.08
		mote.material = cm
		motes.draw_pass_1 = mote
		motes.position = at + Vector3.UP
		add_child(motes)


func _portal(at: Vector3, text: String, down: bool) -> Node3D:
	var p := StaticBody3D.new()
	p.set_script(preload("res://scripts/world/rift_portal.gd"))
	add_child(p)
	p.global_position = at
	p.setup(self, text, down)
	return p


func enter(player: Node3D) -> void:
	player.in_undercroft = true
	_ensure_viewer(player)
	player.global_position = exit_portal.global_position + Vector3(3, 1, 0)
	player.velocity = Vector3.ZERO
	if main and main.env:
		_saved_fog = main.env.fog_light_color
		_saved_density = main.env.fog_density
		main.env.fog_light_color = Color(0.25, 0.18, 0.3)
		main.env.fog_density = 0.02
	Sound.set_ambience("undercroft")
	Sound.set_music("undercroft")
	Sound.set_reverb(true)
	Events.say("You descend into the Rotbloom Undercroft. Dig with LMB.")


func leave(player: Node3D) -> void:
	player.in_undercroft = false
	Sound.set_reverb(false)
	player.global_position = surface_portal.global_position + Vector3(3, 2, 0)
	player.velocity = Vector3.ZERO
	if main and main.env:
		main.env.fog_light_color = _saved_fog
		main.env.fog_density = _saved_density
	player.last_district = -99   # re-emit the district so its ambience returns
	Events.say("You return to the surface.")


func _ensure_viewer(player: Node3D) -> void:
	if viewer and is_instance_valid(viewer):
		return
	viewer = ClassDB.instantiate("VoxelViewer")
	viewer.set("view_distance", 128)
	player.add_child(viewer)


func contains(p: Vector3) -> bool:
	return AABB(base - Vector3(SIZE.x * 0.5, 90, SIZE.z * 0.5), SIZE).has_point(p)


## Ray against voxels; returns the hit voxel position or INF.
func raycast(from: Vector3, dir: Vector3, dist: float) -> Vector3:
	var hit = tool.call("raycast", from, dir.normalized(), dist)
	if hit == null:
		return Vector3.INF
	return Vector3(hit.get("position"))


func sdf_at(p: Vector3) -> float:
	return float(tool.call("get_voxel_f", Vector3i(p.floor())))


## Voxel Tools silently drops edits on blocks that are not loaded/editable yet.
func can_edit(at: Vector3, radius: float = 1.8) -> bool:
	if tool == null:
		return false
	if not tool.has_method("is_area_editable"):
		return true
	var r := Vector3.ONE * (radius + 4.0)   # do_sphere touches a padded area around the sphere
	return bool(tool.call("is_area_editable", AABB(at - r, r * 2.0)))


func dig(at: Vector3, radius: float = 1.8) -> Dictionary:
	if not can_edit(at, radius):
		return {}   # not streamed in yet - no free loot for an edit that would be ignored
	tool.set("mode", MODE_REMOVE)
	tool.call("do_sphere", at, radius)
	var got := {"stone": randi_range(2, 4)}
	var depth01 := clampf((DEPTH + 20.0 - at.y) / 60.0, 0.0, 1.0)
	if randf() < 0.35 + depth01 * 0.3:
		got["metal_ore"] = randi_range(1, 3)
	if randf() < 0.08 + depth01 * 0.15:
		got["aether_shard"] = 1
	if randf() < 0.2:
		got["spores"] = 1
	for k in got:
		GameState.add_item(k, got[k], true)
	FX.play("hit", at, 1.0)
	return got
