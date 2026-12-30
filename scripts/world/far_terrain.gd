extends MeshInstance3D
## Whole-world backdrop: one coarse heightmap mesh (GameData.height inside the
## playable radius) that rises into a snow-capped mountain ring beyond it, so
## the horizon shows hills, district colours and peaks instead of empty haze.
## Built once on a worker thread; the shader hides it near the camera where
## the streamed chunks take over.

const Architecture := preload("res://scripts/world/architecture.gd")
const EXTENT := GameData.WORLD_RADIUS + 1300.0   # half-size of the grid (m)
const CELLS := 256           # grid cells per side (~54 m at the M24 world size)
const RING_START := GameData.WORLD_RADIUS - 50.0  # mountains begin rising here

var built := false
var _task := -1
var _arrays: Array = []
var _towers: Array = []          # [Transform3D, Color] skyline boxes (worker output)
var skyline: MultiMeshInstance3D = null
var city_mat: ShaderMaterial = null


func start() -> void:
	name = "FarTerrain"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/far_terrain.gdshader")
	material_override = m
	_task = WorkerThreadPool.add_task(_build_arrays)


func _process(_dt: float) -> void:
	if built or _task < 0 or not WorkerThreadPool.is_task_completed(_task):
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays)
	mesh = am
	_arrays = []
	_build_skyline()
	built = true
	set_process(false)


func _build_skyline() -> void:
	city_mat = ShaderMaterial.new()
	city_mat.shader = load("res://assets/shaders/far_city.gdshader")
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = BoxMesh.new()
	mm.instance_count = _towers.size()
	for i in _towers.size():
		mm.set_instance_transform(i, _towers[i][0])
		mm.set_instance_color(i, _towers[i][1])
	skyline = MultiMeshInstance3D.new()
	skyline.name = "Skyline"
	skyline.multimesh = mm
	skyline.material_override = city_mat
	skyline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(skyline)
	_towers = []


## Skyline boxes for every city chunk: 9 lots like the real blocks, random heights.
func _plan_towers() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = GameData.world_seed + 4242
	var c := int(GameData.WORLD_RADIUS / 64.0) + 1
	for cz in range(-c, c):
		for cx in range(-c, c):
			var ox := cx * 64.0
			var oz := cz * 64.0
			var g := GameData.guild_at(ox + 32.0, oz + 32.0)
			if g.is_empty() or str(g["biome"]) != "city" or Vector2(ox + 32.0, oz + 32.0).length() > GameData.WORLD_RADIUS - 40.0:
				continue
			var t: Array = g["tint"]
			var base := Color(t[0], t[1], t[2]).lerp(Color(0.72, 0.68, 0.62), 0.35)
			var style: Dictionary = Architecture.style_of(g["id"])
			if not style.is_empty():
				base = Architecture.color(style, "wall")
			for ly in 3:
				for lx in 3:
					if rng.randf() > float(g.get("building_density", 0.6)):
						continue
					var w := rng.randf_range(7.0, 14.0)
					var d := rng.randf_range(7.0, 14.0)
					var floors := rng.randi_range(2, 7) if rng.randf() > 0.08 else rng.randi_range(10, 18)
					var hgt := floors * 3.5
					if not style.is_empty():     # same outline as the streamed buildings
						hgt = Architecture.tower_height(style, floors) * float(style["skyline_height"])
						w *= float(style["skyline_width"])
						d *= float(style["skyline_width"])
					var x := ox + 6.0 + lx * 20.0 + 7.0
					var z := oz + 6.0 + ly * 20.0 + 7.0
					var y := GameData.height(x, z) - 1.0 + hgt * 0.5
					_towers.append([Transform3D(Basis.from_scale(Vector3(w, hgt, d)), Vector3(x, y, z)), base.darkened(rng.randf() * 0.18)])


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


static func ring_height(x: float, z: float, noise: FastNoiseLite) -> float:
	var r := Vector2(x, z).length()
	var t := clampf((r - RING_START) / 700.0, 0.0, 1.0)
	var ridge := 1.0 - absf(noise.get_noise_2d(x, z))          # sharp ridgelines
	return pow(t, 1.4) * (160.0 + ridge * ridge * 260.0) + noise.get_noise_2d(x * 3.0, z * 3.0) * 25.0 * t


func _build_arrays() -> void:
	_plan_towers()
	var noise := FastNoiseLite.new()
	noise.seed = GameData.world_seed + 77
	noise.frequency = 0.0016
	noise.fractal_octaves = 4
	var n := CELLS + 1
	var step := EXTENT * 2.0 / CELLS
	var hs := PackedFloat32Array()
	hs.resize(n * n)
	var cols := PackedColorArray()
	cols.resize(n * n)
	for j in n:
		for i in n:
			var x := -EXTENT + i * step
			var z := -EXTENT + j * step
			var r := Vector2(x, z).length()
			var h := 0.0
			var c := Color(0.38, 0.4, 0.3)
			if r < GameData.WORLD_RADIUS:
				h = GameData.height(x, z)
				c = GameData.ground_color(x, z)
			else:
				var ex := x / r * (GameData.WORLD_RADIUS - 5.0)
				var ez := z / r * (GameData.WORLD_RADIUS - 5.0)
				h = GameData.height(ex, ez)
				c = GameData.ground_color(ex, ez).lerp(Color(0.34, 0.31, 0.28), clampf((r - GameData.WORLD_RADIUS) / 120.0, 0.0, 1.0))
			h += ring_height(x, z, noise)
			hs[j * n + i] = h - 1.5          # sit just under the real chunks
			cols[j * n + i] = c
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var vcols := PackedColorArray()
	var idx := PackedInt32Array()
	verts.resize(n * n)
	norms.resize(n * n)
	vcols.resize(n * n)
	for j in n:
		for i in n:
			var k := j * n + i
			verts[k] = Vector3(-EXTENT + i * step, hs[k], -EXTENT + j * step)
			var hl := hs[j * n + maxi(i - 1, 0)]
			var hr := hs[j * n + mini(i + 1, n - 1)]
			var hd := hs[maxi(j - 1, 0) * n + i]
			var hu := hs[mini(j + 1, n - 1) * n + i]
			norms[k] = Vector3(hl - hr, 2.0 * step, hd - hu).normalized()
			vcols[k] = cols[k]
	for j in CELLS:
		for i in CELLS:
			var a := j * n + i
			idx.append_array([a, a + 1, a + n, a + 1, a + n + 1, a + n])
	_arrays.resize(Mesh.ARRAY_MAX)
	_arrays[Mesh.ARRAY_VERTEX] = verts
	_arrays[Mesh.ARRAY_NORMAL] = norms
	_arrays[Mesh.ARRAY_COLOR] = vcols
	_arrays[Mesh.ARRAY_INDEX] = idx
