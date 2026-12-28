extends MeshInstance3D
## Whole-world backdrop: one coarse heightmap mesh (GameData.height inside the
## playable radius) that rises into a snow-capped mountain ring beyond it, so
## the horizon shows hills, district colours and peaks instead of empty haze.
## Built once on a worker thread; the shader hides it near the camera where
## the streamed chunks take over.

const EXTENT := 2700.0       # half-size of the grid (m)
const CELLS := 150           # grid cells per side (~36 m)
const RING_START := 1350.0   # mountains begin rising here

var built := false
var _task := -1
var _arrays: Array = []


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
	built = true
	set_process(false)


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
