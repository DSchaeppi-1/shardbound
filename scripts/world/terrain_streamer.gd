extends Node3D
## Streams terrain chunks around a target (the player). Each chunk gets a mesh,
## a Jolt HeightMapShape3D collider and deterministic scatter: trees, rocks,
## ore, crystals and - in city districts - procedural buildings.
##
## Heavy sampling of GameData.height() runs on the WorkerThreadPool; nodes are
## created on the main thread a few chunks per frame.
##
## If the Terrain3D addon is installed and a baked heightmap exists, the
## TerrainProvider uses Terrain3D for the ground instead and this node only
## streams scatter (set `build_ground = false`).

const ExplorerNote := preload("res://scripts/world/explorer_note.gd")
const CHUNK := 64.0
const BUILD_BUDGET_USEC := 6000   # main-thread chunk building per frame
var _stage_queue: Array = []      # [key, heights, root] waiting for scatter + fluid
var stages_finished := 0
var _warm: Array = []
const RES := 2.0                       # render/sample spacing (m)
const N := int(CHUNK / RES) + 1        # samples per side (33)

@export var load_radius := 4           # chunks
@export var build_ground := true
var target: Node3D

var _chunks: Dictionary = {}           # Vector2i -> Node3D
var _pending: Dictionary = {}          # Vector2i -> task id
var _results: Dictionary = {}          # Vector2i -> PackedFloat32Array
var _ground_prep: Dictionary = {}      # Vector2i -> [mesh arrays, collision heights] (worker-built)
var _mutex := Mutex.new()
var forage = preload("res://scripts/world/forage.gd").new(self)
var _forage_t := 0.0
const Mining := preload("res://scripts/world/mining.gd")
var _defs := {}                    # RESOURCE_DEFS and the veins of data/mining.json
var veins: Array = []              # what stands in the chunks around and is worth a name
var harvested: Dictionary = {}         # scatter id -> unix time harvested

var _ground_mat: Material
var _meshes: Dictionary = {}
var _mats: Dictionary = {}
var _tex_mats: Dictionary = {}

const HarvestableScript := preload("res://scripts/world/harvestable.gd")
const DistrictProps := preload("res://scripts/world/district_props.gd")
const Civic := preload("res://scripts/world/civic.gd")
const Village := preload("res://scripts/world/village.gd")
const GroundPlants := preload("res://scripts/world/ground_plants.gd")
var props_placed := 0


const TERRAIN_TEX := "res://assets/textures/terrain/"
const PROPS_TEX := "res://assets/textures/props/"
const TERRAIN_LAYERS := {"ground": "forrest_ground_01", "grass": "leafy_grass", "mud": "brown_mud_leaves_01",
	"ash": "red_mud_stones", "paving": "cobblestone_floor_08", "rock": "rock_face", "snow": "snow_02"}
const NO_NORMAL := ["ground", "snow"]     # stay under 16 samplers (Compatibility)


func _ready() -> void:
	_ground_mat = _make_splat_material()
	if _ground_mat == null:
		_ground_mat = _make_fallback_material()
	_build_shared_meshes()
	GroundPlants.warm()        # CC0 plant glTFs, loaded once
	forage.prepare()
	_scanned_boulders()
	# Warm-up: decode the building / roof textures now instead of on the first city chunk.
	for base in [PROPS_TEX + "plastered_wall_04", PROPS_TEX + "roof_tiles_14"]:
		for suffix in ["_diff_1k.jpg", "_nor_gl_1k.jpg"]:
			if ResourceLoader.exists(base + suffix):
				_warm.append(load(base + suffix))   # keep a reference so the cache holds it


## Poly Haven texture splat (ground/rock/snow). Null if any texture is missing.
func _make_splat_material() -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = load("res://assets/shaders/terrain_splat.gdshader")
	if sm.shader == null:
		return null
	for layer: String in TERRAIN_LAYERS:
		var base: String = TERRAIN_TEX + TERRAIN_LAYERS[layer]
		var alb := base + "_diff_1k.jpg"
		var nrm := base + "_nor_gl_1k.jpg"
		if not ResourceLoader.exists(alb) or not ResourceLoader.exists(nrm):
			return null
		sm.set_shader_parameter(layer + "_albedo", load(alb))
		if not NO_NORMAL.has(layer):
			sm.set_shader_parameter(layer + "_normal", load(nrm))
	return sm


func _make_fallback_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.95
	var tex := NoiseTexture2D.new()
	var n := FastNoiseLite.new()
	n.frequency = 0.08
	tex.noise = n
	tex.seamless = true
	tex.width = 256
	tex.height = 256
	tex.color_ramp = Gradient.new()
	tex.color_ramp.set_color(0, Color(0.6, 0.6, 0.6))
	tex.color_ramp.set_color(1, Color(0.85, 0.85, 0.85))
	m.albedo_texture = tex
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(0.15, 0.15, 0.15)
	return m


func chunk_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CHUNK), floori(p.z / CHUNK))


func is_loaded_at(p: Vector3) -> bool:
	return _chunks.has(chunk_of(p))


var last_usec := 0      # cost of the last frame's update (bench)


func _process(_dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_process_inner(_dt)
	_forage_t += _dt
	if _forage_t > 1.0:
		_forage_t = 0.0
		forage.tick()
		veins = veins.filter(func(v: Variant) -> bool: return is_instance_valid(v) and not v.is_queued_for_deletion())
	_name_vein(_dt)
	last_usec = Time.get_ticks_usec() - t0


func _process_inner(_dt: float) -> void:
	if target == null:
		return
	var c := chunk_of(target.global_position)
	# Request missing chunks, nearest first.
	var wanted: Array = []
	for dz in range(-load_radius, load_radius + 1):
		for dx in range(-load_radius, load_radius + 1):
			if dx * dx + dz * dz > load_radius * load_radius + 1:
				continue
			wanted.append(c + Vector2i(dx, dz))
	wanted.sort_custom(func(a, b): return (a - c).length_squared() < (b - c).length_squared())
	var started := 0
	for k in wanted:
		if _chunks.has(k) or _pending.has(k):
			continue
		if started >= 4:
			break
		var key: Vector2i = k
		_pending[key] = WorkerThreadPool.add_task(_sample_chunk.bind(key))
		started += 1
	# Finish completed tasks under a per-frame time budget (always at least one).
	var t0 := Time.get_ticks_usec()
	var built := _drain_stages(t0)
	for key in _pending.keys():
		# Start another chunk only while under half the budget: a ground build is
		# ~4 ms, and "start if under budget" let a stage + a ground build stack up.
		if built >= 1 and Time.get_ticks_usec() - t0 > BUILD_BUDGET_USEC / 2:
			break
		if WorkerThreadPool.is_task_completed(_pending[key]):
			WorkerThreadPool.wait_for_task_completion(_pending[key])
			_pending.erase(key)
			_mutex.lock()
			var h: PackedFloat32Array = _results.get(key, PackedFloat32Array())
			_results.erase(key)
			_mutex.unlock()
			_build_chunk(key, h, true)
			built += 1
	# Unload far chunks - one per frame, and not on a frame that already built:
	# freeing a city chunk's thousands of nodes is a frame spike of its own.
	if built == 0:
		for key in _chunks.keys():
			if (key - c).length() > load_radius + 2:
				_chunks[key].queue_free()
				_chunks.erase(key)
				break


## Share of the chunks within `radius` of a point that are built (0..1);
## drives the loading screen.
func load_progress(p: Vector3, radius: int = 2) -> float:
	var c := chunk_of(p)
	var total := 0
	var have := 0
	for dz in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			if dx * dx + dz * dz > radius * radius + 1:
				continue
			total += 1
			if _chunks.has(c + Vector2i(dx, dz)):
				have += 1
	var frac := float(have) / float(maxi(total, 1))
	return frac if _stage_queue.is_empty() else minf(frac, 0.95)


## Synchronously make sure the chunk under a point exists (used at spawn).
func ensure_loaded(p: Vector3) -> void:
	var key := chunk_of(p)
	if _chunks.has(key):
		return
	_sample_chunk(key)
	_mutex.lock()
	var h: PackedFloat32Array = _results.get(key, PackedFloat32Array())
	_results.erase(key)
	_mutex.unlock()
	_build_chunk(key, h)


func _sample_chunk(key: Vector2i) -> void:
	var h := PackedFloat32Array()
	h.resize(N * N)
	var ox := key.x * CHUNK
	var oz := key.y * CHUNK
	for j in N:
		for i in N:
			h[j * N + i] = GameData.height(ox + i * RES, oz + j * RES)
	var gd := _ground_data(key, h) if build_ground else []   # mesh + collider data off the main thread
	_mutex.lock()
	_results[key] = h
	if not gd.is_empty():
		_ground_prep[key] = gd
	_mutex.unlock()


## staged = ground now, scatter + fluid in a later budget slot (see _process).
func _build_chunk(key: Vector2i, h: PackedFloat32Array, staged: bool = false) -> void:
	var root := Node3D.new()
	root.name = "Chunk_%d_%d" % [key.x, key.y]
	root.position = Vector3(key.x * CHUNK, 0, key.y * CHUNK)
	add_child(root)
	_chunks[key] = root
	if build_ground and h.size() == N * N:
		var gt0 := Time.get_ticks_usec()
		_build_ground(root, key, h)
		phase_worst["ground"] = maxf(float(phase_worst.get("ground", 0.0)), (Time.get_ticks_usec() - gt0) / 1000.0)
	if staged:
		# City chunks get an extra slot: buildings (+ guild architecture) first,
		# then trees / rocks / props, so no single frame carries all of it.
		var c := Vector3(key.x * CHUNK + CHUNK * 0.5, 0, key.y * CHUNK + CHUNK * 0.5)
		var cg := GameData.guild_at(c.x, c.z)
		var phase := "city" if not cg.is_empty() and str(cg.get("biome", "")) == "city" else "all"
		_stage_queue.append([key, h, root, phase])
		return
	_finish_chunk(root, key, h)
	_plant(root, key, h)


var city_stages := 0      # chunks whose buildings ran in their own slot (tests)


var phase_worst: Dictionary = {}   # phase -> worst msec seen (bench)


func _finish_chunk(root: Node3D, key: Vector2i, h: PackedFloat32Array, phase: String = "all") -> void:
	var pt0 := Time.get_ticks_usec()
	_finish_inner(root, key, h, phase)
	var ms := (Time.get_ticks_usec() - pt0) / 1000.0
	phase_worst[phase] = maxf(float(phase_worst.get(phase, 0.0)), ms)


func _finish_inner(root: Node3D, key: Vector2i, h: PackedFloat32Array, phase: String) -> void:
	if phase == "city":
		_scatter(root, key, h, "city")
		city_stages += 1
		_stage_queue.append([key, h, root, "rest"])
		return
	_scatter(root, key, h, phase)
	_build_fluid(root, key, h)
	stages_finished += 1


## What can be picked, cooked and grazed (data/foods.json), once the chunk stands.
func _plant(root: Node3D, key: Vector2i, h: PackedFloat32Array) -> void:
	if root.has_meta("forage"):
		var m: Array = root.get_meta("forage")
		root.remove_meta("forage")
		forage.plant(root, key, h, m[0], m[1])


## Run queued second stages; returns how many ran. Drops chunks unloaded meanwhile.
func _drain_stages(t0: int) -> int:
	var n := 0
	while not _stage_queue.is_empty():
		if n >= 1 and Time.get_ticks_usec() - t0 > BUILD_BUDGET_USEC:
			break
		var e: Array = _stage_queue.pop_front()
		if not is_instance_valid(e[2]) or _chunks.get(e[0]) != e[2]:
			continue   # unloaded before its second stage ran
		var phase := str(e[3]) if e.size() > 3 else "all"
		if phase == "forage":
			_plant(e[2], e[0], e[1])
		else:
			_finish_chunk(e[2], e[0], e[1], phase)
			if phase != "city" and e[2].has_meta("forage"):
				_stage_queue.append([e[0], e[1], e[2], "forage"])
		n += 1
	return n


## Pure data for a chunk's ground (thread-safe: runs on the sampling worker):
## [mesh arrays, 1 m collision heights]. The main thread only commits them.
func _ground_data(key: Vector2i, h: PackedFloat32Array) -> Array:
	var ox := key.x * CHUNK
	var oz := key.y * CHUNK
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	verts.resize(N * N)
	norms.resize(N * N)
	cols.resize(N * N)
	var standard := not (_ground_mat is ShaderMaterial)
	for j in N:
		for i in N:
			var wx := ox + i * RES
			var wz := oz + j * RES
			var y := h[j * N + i]
			var nrm := _grid_normal(h, i, j)
			var col := GameData.ground_color(wx, wz)
			col.a = GameData.ground_layer(wx, wz)
			if standard:
				col = col.lerp(Color(0.42, 0.40, 0.37), clampf((1.0 - nrm.y) * 2.5, 0.0, 1.0))
				if y > 120.0:
					col = col.lerp(Color(0.95, 0.95, 0.98), clampf((y - 120.0) / 30.0, 0, 1))
			var k := j * N + i
			verts[k] = Vector3(i * RES, y, j * RES)
			norms[k] = nrm
			cols[k] = col
	var idx := PackedInt32Array()
	idx.resize((N - 1) * (N - 1) * 6)
	var w := 0
	for j in N - 1:
		for i in N - 1:
			var a := j * N + i
			idx[w] = a; idx[w + 1] = a + 1; idx[w + 2] = a + N
			idx[w + 3] = a + 1; idx[w + 4] = a + N + 1; idx[w + 5] = a + N
			w += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	# Collision: 1 m HeightMapShape3D built by bilinear upsampling (no shape scaling needed).
	var cn := int(CHUNK) + 1
	var data := PackedFloat32Array()
	data.resize(cn * cn)
	for j in cn:
		for i in cn:
			var fx := i / RES
			var fz := j / RES
			var i0 := mini(int(fx), N - 2)
			var j0 := mini(int(fz), N - 2)
			var tx := fx - i0
			var tz := fz - j0
			var a := lerpf(h[j0 * N + i0], h[j0 * N + i0 + 1], tx)
			var b := lerpf(h[(j0 + 1) * N + i0], h[(j0 + 1) * N + i0 + 1], tx)
			data[j * cn + i] = lerpf(a, b, tz)
	return [arrays, data]


func _build_ground(root: Node3D, key: Vector2i, h: PackedFloat32Array) -> void:
	_mutex.lock()
	var gd: Array = _ground_prep.get(key, [])
	_ground_prep.erase(key)
	_mutex.unlock()
	if gd.is_empty():
		gd = _ground_data(key, h)      # sync path (ensure_loaded) or not prepared
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, gd[0])
	var mi := MeshInstance3D.new()
	mi.mesh = am
	mi.material_override = _ground_mat
	root.add_child(mi)
	var cn := int(CHUNK) + 1
	var shape := HeightMapShape3D.new()
	shape.map_width = cn
	shape.map_depth = cn
	shape.map_data = gd[1]
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = Vector3(CHUNK * 0.5, 0, CHUNK * 0.5)   # heightmap shapes are centred
	body.add_child(cs)
	root.add_child(body)


func _grid_normal(h: PackedFloat32Array, i: int, j: int) -> Vector3:
	var l := h[j * N + maxi(i - 1, 0)]
	var r := h[j * N + mini(i + 1, N - 1)]
	var d := h[maxi(j - 1, 0) * N + i]
	var u := h[mini(j + 1, N - 1) * N + i]
	return Vector3(l - r, 2.0 * RES, d - u).normalized()


# ---------------------------------------------------------------- scatter

func _build_shared_meshes() -> void:
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.25; trunk.bottom_radius = 0.4; trunk.height = 6.0
	_meshes["trunk"] = trunk
	# Crowns = a darker lumpy core (fills the gaps) + alpha-cut leaf cards around it.
	_meshes["canopy"] = lumpy_crown(2.6 * 0.8, 2.1 * 0.8, 7, 11)
	_meshes["palm"] = lumpy_crown(3.4 * 0.8, 1.0 * 0.8, 8, 23)
	_meshes["canopy_cards"] = card_crown(2.6, 2.1, 150, 12, 1.5)
	_meshes["palm_cards"] = card_crown(3.4, 1.0, 190, 24, 1.6)
	_meshes["bush"] = lumpy_crown(0.9, 0.6, 5, 37)
	_meshes["rock"] = lumpy_crown(1.15, 0.7, 4, 51)     # boulder cluster (replaced by scanned stones below if present)
	_meshes["ore_rock"] = _meshes["rock"]
	var crystal := PrismMesh.new()
	crystal.size = Vector3(0.7, 2.2, 0.7)
	_meshes["crystal"] = crystal
	# Hanging moss: a ragged open skirt of strands under swamp caps.
	_meshes["moss"] = _moss_mesh(2.0, 1.8)
	var mush := CylinderMesh.new()
	mush.top_radius = 2.2; mush.bottom_radius = 0.2; mush.height = 1.0
	_meshes["mushcap"] = mush
	var stem := CylinderMesh.new()             # ground mushrooms: without it the cap hangs in the air
	stem.top_radius = 0.3; stem.bottom_radius = 0.45; stem.height = 1.2
	_meshes["stem"] = stem
	_meshes["pine"] = pine_crown(2.1, 7.5, 5, 61)      # M24: conifers for the mountain ranges
	var cols := {"bark": Color(0.35, 0.25, 0.16), "leaf": Color(0.16, 0.42, 0.12), "jungle_leaf": Color(0.10, 0.36, 0.10),
			"bush": Color(0.22, 0.45, 0.18), "berry_bush": Color(0.45, 0.25, 0.40), "rock": Color(0.5, 0.5, 0.52),
			"ore": Color(0.55, 0.40, 0.30), "spore": Color(0.55, 0.35, 0.55), "ash": Color(0.22, 0.18, 0.17), "moss": Color(0.2, 0.27, 0.12), "stem": Color(0.82, 0.76, 0.66),
			"pine": Color(0.08, 0.22, 0.12)}
	# CC0 texture sets for scatter (tinted by the flat colour); plain colour if missing.
	var tex_sets := {"bark": [PROPS_TEX + "bark_brown_02", 0.6], "rock": [TERRAIN_TEX + "rock_face", 0.35],
			"ore": [TERRAIN_TEX + "rock_face", 0.35], "ash": [TERRAIN_TEX + "rock_face", 0.35]}
	for k in cols:
		var m: StandardMaterial3D = null
		if tex_sets.has(k):
			var tint: Color = Color(0.95, 0.9, 0.85) if k == "bark" else (cols[k] as Color).lightened(0.35)
			m = textured_mat(tex_sets[k][0], tint, tex_sets[k][1])
		if m == null:
			m = StandardMaterial3D.new()
			m.albedo_color = cols[k]
		m.roughness = 0.9
		_mats[k] = m
	# Wind sway for canopies and bushes (data/foliage.json "sway").
	var fd = JSON.parse_string(FileAccess.get_file_as_string("res://data/foliage.json"))
	var sway: Dictionary = fd.get("sway", {}) if fd is Dictionary else {}
	for k: String in sway:
		if not cols.has(k):
			continue
		var sm := ShaderMaterial.new()
		sm.shader = load("res://assets/shaders/foliage_sway.gdshader")
		sm.set_shader_parameter("albedo", cols[k])
		sm.set_shader_parameter("sway", float(sway[k]))
		_mats[k] = sm
	# Leaf-card crowns (same sway as their cores).
	var leaf_tex = load("res://assets/textures/foliage/leaf_card.png")
	for k in ["leaf", "jungle_leaf"]:
		var cmat := ShaderMaterial.new()
		cmat.shader = load("res://assets/shaders/foliage_cards.gdshader")
		cmat.set_shader_parameter("leaf_tex", leaf_tex)
		cmat.set_shader_parameter("albedo", (cols[k] as Color).lightened(0.1))
		cmat.set_shader_parameter("sway", float(sway.get(k, 0.12)))
		_mats["leaf_cards" if k == "leaf" else "jungle_cards"] = cmat
		if _mats[k] is ShaderMaterial:   # the core sits inside: darker, no rim
			_mats[k].set_shader_parameter("albedo", (cols[k] as Color).darkened(0.25))
	# Core + cards in one two-surface mesh: one MultiMesh (draw batch) per crown
	# kind, materials on the surfaces (scatter mat "*" = no override).
	for pair in [["canopy", "leaf", "leaf_cards"], ["palm", "jungle_leaf", "jungle_cards"]]:
		var both := ArrayMesh.new()
		for part in [[_meshes[pair[0]], pair[1]], [_meshes[pair[0] + "_cards"], pair[2]]]:
			both.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, (part[0] as ArrayMesh).surface_get_arrays(0))
			both.surface_set_material(both.get_surface_count() - 1, _mats[part[1]])
		_meshes[pair[0]] = both
	var cm := StandardMaterial3D.new()
	cm.albedo_color = Color(0.4, 0.85, 1.0, 0.85)
	cm.emission_enabled = true
	cm.emission = Color(0.2, 0.6, 1.0)
	cm.emission_energy_multiplier = 1.5
	cm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mats["crystal"] = cm
	Mining.make_looks(_meshes, _mats, func(c: Color) -> StandardMaterial3D:
		var m := textured_mat(TERRAIN_TEX + "rock_face", c.lightened(0.2), 0.35)
		if m == null:
			m = StandardMaterial3D.new()
			m.albedo_color = c
		m.roughness = 0.9
		return m)
	_defs = Mining.defs(RESOURCE_DEFS)


## Moss curtain: thin hanging strands of varying length around a ring
## (origin at the top; vertex colour red = 1 at the top so sway reads as hanging).
static func _moss_mesh(r: float, len: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 314
	for k in 46:
		var a := TAU * k / 46.0 + rng.randf_range(-0.05, 0.05)
		var rr := r * rng.randf_range(0.55, 1.0)
		var l := len * rng.randf_range(0.35, 1.0)
		var w := rng.randf_range(0.08, 0.16)
		var c := Vector3(cos(a) * rr, 0, sin(a) * rr)
		var side := Vector3(-sin(a), 0, cos(a)) * w
		var tipv := c + Vector3(0, -l, 0) + Vector3(cos(a), 0, sin(a)) * 0.1
		var n := Vector3(cos(a), 0.2, sin(a)).normalized()
		for v in [[c - side, 1.0], [c + side, 1.0], [tipv, 0.3]]:
			st.set_color(Color(v[1], 0, 0))
			st.set_normal(n)
			st.add_vertex(v[0])
		for v in [[c + side, 1.0], [c - side, 1.0], [tipv, 0.3]]:
			st.set_color(Color(v[1], 0, 0))
			st.set_normal(-n)
			st.add_vertex(v[0])
	return st.commit()


## Art pass: the harvestable rock becomes a cluster of CC0 scanned stones
## (data/ground_plants.json "boulders") with their own material; ore keeps
## the lumpy mesh so its tint still reads.
func _scanned_boulders() -> void:
	var parts: Array = []
	for bp in GroundPlants.cfg().get("boulders", {}).get("parts", []):
		var ms := GroundPlants.model_meshes(str(bp[0]))
		if ms.is_empty():
			return   # all or nothing: keep the procedural boulders
		var b := Basis(Vector3.UP, float(bp[4])).scaled(Vector3.ONE * float(bp[1]))
		parts.append([ms[0], Transform3D(b, Vector3(float(bp[2]), -0.4, float(bp[3])))])
	var m := GroundPlants.bake_parts(parts)
	if m:
		m.set_meta("own_mat", true)
		_meshes["rock"] = m
	# Logs / stumps (harvestable): sunk so the 0.3 m placement lift doesn't float them.
	var ex: Dictionary = GroundPlants.cfg().get("extras", {})
	for pair in [["log_ph", "log"], ["stump_ph", "stump"]]:
		_meshes[pair[0]] = _meshes["trunk"]   # fallback: a plain trunk
		var ms := GroundPlants.model_meshes(str(ex.get(pair[1], {}).get("scene", "")))
		if not ms.is_empty():
			var sink := 0.3 + float(ex.get(pair[1], {}).get("sink", 0.1))
			var lm := GroundPlants.bake_parts([[ms[0], Transform3D(Basis(), Vector3(0, -sink, 0))]])
			lm.set_meta("own_mat", true)
			_meshes[pair[0]] = lm


## Leaf cards for a crown of radius r / half-height hh: `n` alpha-cut quads of
## leaf-cluster texture spread over the crown shell, each leaning outward from
## its twig base. Normals point out from the crown centre (soft, rounded
## shading); COLOR.r = occlusion (dark below / inside), COLOR.g = per-card random.
static func card_crown(r: float, hh: float, n: int, seed_v: int, size: float) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var made := 0
	var tries := 0
	while made < n and tries < n * 4:
		tries += 1
		var dir := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		if dir.y < -0.45 and rng.randf() < 0.6:
			continue   # fewer cards underneath
		var shell := rng.randf_range(0.72, 1.04)
		var e := Vector3(dir.x * r, dir.y * hh, dir.z * r) * shell
		var shade_n := (Vector3(e.x / (r * r), e.y / (hh * hh), e.z / (r * r)).normalized() + Vector3.UP * 0.25).normalized()
		var out := (Vector3(dir.x, dir.y * 0.6 + 0.35, dir.z) + Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 0.3).normalized()
		var side := out.cross(Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized())
		if side.length() < 0.1:
			continue
		side = side.normalized()
		var sz := size * rng.randf_range(0.75, 1.2)
		var b := e - out * sz * 0.3
		var t := e + out * sz * 0.7
		var hw := side * sz * 0.5
		var ao := clampf(0.25 + 0.75 * (dir.y * 0.5 + 0.5) * remap(shell, 0.72, 1.04, 0.6, 1.0), 0.0, 1.0)
		var cr := rng.randf()
		var quad := [[b - hw, Vector2(0, 1)], [b + hw, Vector2(1, 1)], [t + hw, Vector2(1, 0)], [t - hw, Vector2(0, 0)]]
		for k in [0, 1, 2, 0, 2, 3]:
			st.set_color(Color(ao, cr, 0))
			st.set_normal(shade_n)
			st.set_uv(quad[k][1])
			st.add_vertex(quad[k][0])
		made += 1
	return st.commit()


## A tree crown made of `lumps` noise-displaced, overlapping spheres merged into
## one mesh (fits roughly inside radius r, half-height hh). Vertex colour red
## bakes crown occlusion: dark underneath and in the core, bright on top.
## M24 conifer: `tiers` drooping, ragged cones stacked up a trunk (radius r at
## the bottom, total height h), one surface.
static func pine_crown(r: float, h: float, tiers: int, seed_v: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 12
	for t in tiers:
		var f := float(t) / float(tiers)
		var base_y := f * h * 0.82
		var rad := r * (1.0 - f * 0.78)
		var tip_y := base_y + h * 0.34 * (1.0 - f * 0.35)
		var tip := Vector3(0, tip_y, 0)
		var ring: Array = []
		for k in seg:
			var a := TAU * float(k) / seg
			var rr := rad * (0.82 + 0.3 * rng.randf())
			ring.append(Vector3(cos(a) * rr, base_y - rad * 0.18 * rng.randf(), sin(a) * rr))   # drooping, ragged hem
		for k in seg:
			var a0: Vector3 = ring[k]
			var a1: Vector3 = ring[(k + 1) % seg]
			var n := (a1 - a0).cross(tip - a0).normalized()
			if n.y < 0.0:
				n = -n
			for v in [a0, tip, a1]:
				st.set_normal((n + (v - Vector3(0, v.y, 0)).normalized() * 0.4).normalized())
				st.add_vertex(v)
			# underside so the tiers read from below
			var c := Vector3(0, base_y + rad * 0.15, 0)
			for v in [a0, a1, c]:
				st.set_normal(Vector3.DOWN)
				st.add_vertex(v)
	return st.commit()


static func lumpy_crown(r: float, hh: float, lumps: int, seed_v: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var noise := FastNoiseLite.new()
	noise.seed = seed_v
	noise.frequency = 1.6 / r
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sph := SphereMesh.new()
	sph.radial_segments = 14
	sph.rings = 7
	var base: Array = sph.get_mesh_arrays()
	var bv: PackedVector3Array = base[Mesh.ARRAY_VERTEX]
	var bi: PackedInt32Array = base[Mesh.ARRAY_INDEX]
	for l in lumps:
		var centre := Vector3.ZERO
		var lr := r * 0.62
		if l > 0:
			var a := TAU * float(l) / float(lumps - 1) + rng.randf_range(-0.3, 0.3)
			var rad := r * rng.randf_range(0.38, 0.55)
			centre = Vector3(cos(a) * rad, rng.randf_range(-0.35, 0.25) * hh, sin(a) * rad)
			lr = r * rng.randf_range(0.42, 0.55)
		else:
			centre.y = hh * 0.25
		var squash := hh / r * 1.25
		var verts := PackedVector3Array()
		for v in bv:
			var dir := v.normalized()
			var p := centre + Vector3(dir.x * lr, dir.y * lr * squash, dir.z * lr)
			p += dir * noise.get_noise_3dv(p) * lr * 0.35
			verts.append(p)
		for k in range(0, bi.size(), 3):
			for t in 3:
				var p: Vector3 = verts[bi[k + t]]
				var n := (p - centre).normalized()
				var up := clampf((p.y + hh) / (2.0 * hh), 0.0, 1.0)
				var outer := clampf(Vector2(p.x, p.z).length() / r, 0.0, 1.0)
				var occl := clampf(0.25 + up * 0.55 + outer * 0.35, 0.0, 1.0)
				st.set_color(Color(occl, 0, 0))
				st.set_normal(n)
				st.add_vertex(p)
	st.index()
	return st.commit()


## Triplanar albedo+normal material from a Poly Haven 1K set ("<base>_diff_1k.jpg"
## and "<base>_nor_gl_1k.jpg"), cached by base+tint. Null when the files are absent.
func textured_mat(base: String, tint: Color, scale: float) -> StandardMaterial3D:
	var key := "%s|%s|%.2f" % [base, tint.to_html(false), scale]
	if _tex_mats.has(key):
		return _tex_mats[key]
	var alb := base + "_diff_1k.jpg"
	var nrm := base + "_nor_gl_1k.jpg"
	if not ResourceLoader.exists(alb):
		return null
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(alb)
	m.albedo_color = tint
	if ResourceLoader.exists(nrm):
		m.normal_enabled = true
		m.normal_texture = load(nrm)
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * scale
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_tex_mats[key] = m
	return m


func _mat(name: String) -> Material:
	return _mats[name]


## phase: "all" (everything), "city" (buildings only, blocked lots kept on the
## root), "rest" (everything after the buildings).
func _scatter(root: Node3D, key: Vector2i, h: PackedFloat32Array, phase: String = "all") -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(key.x, key.y, GameData.world_seed))
	var ox := key.x * CHUNK
	var oz := key.y * CHUNK
	var center := Vector3(ox + CHUNK * 0.5, 0, oz + CHUNK * 0.5)
	var r := Vector2(center.x, center.z).length()
	if r > GameData.WORLD_RADIUS - 40.0:
		return
	var g := GameData.guild_at(center.x, center.z)
	if g.is_empty():
		village().build_chunk(root, CHUNK)       # a town may reach into the Plaza's chunks
		civic().build_chunk(root, CHUNK)
		_scatter_plaza(root, rng)
		return
	var biome: String = g["biome"]
	var tree_n := int(float(g["tree_density"]) * 40.0)
	var tree_kind: String = g.get("tree", "tree_" + biome)    # M24: wild regions pick their own trees
	var bush_mult := float(g.get("bushes", 1.0))
	var rock_mult := float(g.get("rocks", 1.0))
	var tier_dist := r / GameData.WORLD_RADIUS   # richer resources further out
	var idx := 0
	var batch := {}   # "mesh|mat" -> [Array[Transform3D], Array[[body, slot]]]
	# Buildings first so trees don't grow out of them.
	var blocked: Array = []
	if phase == "rest":
		blocked = root.get_meta("blocked", [])
		rng.state = int(root.get_meta("rng_state", rng.state))
	elif biome == "city":
		_city_block(root, key, rng, g, blocked)
		village().build_chunk(root, CHUNK)
		civic().build_chunk(root, CHUNK, blocked)
		if phase == "city":
			root.set_meta("blocked", blocked)
			root.set_meta("rng_state", rng.state)
			return
	if biome != "city":
		village().build_chunk(root, CHUNK)
		civic().build_chunk(root, CHUNK, blocked)
	for site: Vector3 in ExplorerNote.sites():
		if chunk_of(site) == key:
			blocked.append(Rect2(site.x, site.z, 0, 0).grow(ExplorerNote.CLEAR))
	for t in tree_n:
		var p := _rand_point(rng, ox, oz)
		if _is_blocked(p, blocked):
			continue
		if g.has("tree_line") and GameData.height(p.x, p.z) > float(g["tree_line"]):
			continue              # bare rock and snow above the tree line
		_place_resource(root, key, idx, tree_kind, p, rng, batch)
		idx += 1
	for t in int((6 + int(rng.randi() % 6)) * bush_mult):
		var p := _rand_point(rng, ox, oz)
		if _is_blocked(p, blocked):
			continue
		var kind := "bush"
		var roll := rng.randf()
		if roll < 0.35: kind = "berry_bush"
		elif roll < 0.45 and biome in ["swamp", "jungle"]: kind = "mushroom"
		elif roll < 0.55: kind = "narco_bush"
		_place_resource(root, key, idx, kind, p, rng, batch)
		idx += 1
	for t in int((3 + int(rng.randi() % 4)) * rock_mult):
		var p := _rand_point(rng, ox, oz)
		if _is_blocked(p, blocked):
			continue
		var kind := "rock"
		var roll := rng.randf()
		if roll < 0.15 + tier_dist * 0.35 + float(g.get("ore", 0.0)) or biome == "volcanic" and roll < 0.4:
			kind = "ore"
		elif roll > 0.97 - tier_dist * 0.12:
			kind = "crystal"
		var gy := grid_height(h, key, p.x, p.z)
		var vein: String = Mining.turn(kind, forage.tier_at(p.x, p.z, gy, biome), forage.country(g), gy > 60.0, float(absi(hash("vein|%d|%d|%d" % [key.x, key.y, idx])) % 9973) / 9973.0)
		if vein != kind and not [Vector3(1.6, 0, 0), Vector3(-1.6, 0, 0), Vector3(0, 0, 1.6), Vector3(0, 0, -1.6)].any(func(o: Vector3) -> bool: return _is_blocked(p + o, blocked)):
			kind = vein                 # the big ones keep clear of doors and streets
		_place_resource(root, key, idx, kind, p, rng, batch)
		idx += 1
	if biome in ["jungle", "swamp"]:
		# One wood kind per chunk (logs or stumps): one draw batch, not two.
		var wood_kind := "fallen_log" if biome == "swamp" or rng.randf() < 0.6 else "stump"
		for kind in [wood_kind]:
			for t in rng.randi_range(1, int(g.get("logs", 3 if biome == "jungle" else 2))):
				var p := _rand_point(rng, ox, oz)
				if _is_blocked(p, blocked) or not GameData.fluid_at(p.x, p.z).is_empty():
					continue
				_place_resource(root, key, idx, kind, p, rng, batch)
				idx += 1
	if biome == "volcanic" and rng.randf() < 0.5:
		_vent(root, _rand_point(rng, ox, oz), rng, blocked)
	if biome == "jungle":
		_light_shafts(root, ox, oz, rng)
	props_placed += DistrictProps.build(root, key, rng, g, blocked, self)   # M19 guild dressing
	GroundPlants.build(root, key, rng, biome, blocked, self, h)              # CC0 fern / reed / flower beds
	root.set_meta("forage", [g, blocked])         # planted in a slot of its own (_plant)
	_flush_batch(root, batch)


var _shaft_mat: ShaderMaterial = null
var _shaft_mesh: QuadMesh = null
var shafts_built := 0


func shaft_material() -> ShaderMaterial:
	if _shaft_mat == null:
		_shaft_mat = ShaderMaterial.new()
		_shaft_mat.shader = load("res://assets/shaders/light_shaft.gdshader")
	return _shaft_mat


## 5 sun shafts per jungle chunk falling through canopy gaps (one MultiMesh).
func _light_shafts(root: Node3D, ox: float, oz: float, rng: RandomNumberGenerator) -> void:
	if _shaft_mesh == null:
		_shaft_mesh = QuadMesh.new()
		_shaft_mesh.size = Vector2.ONE
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _shaft_mesh
	mm.instance_count = 5
	for i in 5:
		var x := ox + rng.randf() * CHUNK
		var z := oz + rng.randf() * CHUNK
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(x, GameData.height(x, z), z) - root.position))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "LightShafts"
	mmi.multimesh = mm
	mmi.material_override = shaft_material()
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-40, -10, -40), Vector3(CHUNK + 80, 60, CHUNK + 80))
	set_range(mmi, 130.0)
	root.add_child(mmi)
	shafts_built += 1


var _vent_res: Dictionary = {}
var vents_built := 0


## Volcanic vent: a dark cinder cone with a glowing crater and a smoke column
## (shared meshes / materials; hidden past 220 m).
func _vent(root: Node3D, p: Vector3, rng: RandomNumberGenerator, blocked: Array) -> void:
	if _is_blocked(p, blocked) or not GameData.fluid_at(p.x, p.z).is_empty():
		return
	if _vent_res.is_empty():
		var cone := CylinderMesh.new()
		cone.top_radius = 1.3
		cone.bottom_radius = 3.4
		cone.height = 2.2
		cone.radial_segments = 14
		_vent_res["cone"] = cone
		var crater := CylinderMesh.new()
		crater.top_radius = 1.22
		crater.bottom_radius = 0.8
		crater.height = 0.12
		crater.radial_segments = 14
		var cm := StandardMaterial3D.new()
		cm.albedo_color = Color(1.0, 0.45, 0.12)
		cm.emission_enabled = true
		cm.emission = Color(1.0, 0.38, 0.08)
		cm.emission_energy_multiplier = 4.0
		crater.material = cm
		_vent_res["crater"] = crater
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3.UP
		pm.spread = 12.0
		pm.initial_velocity_min = 1.5
		pm.initial_velocity_max = 2.6
		pm.gravity = Vector3(0.4, 0.25, 0.2)       # drifts with the wind, keeps rising
		pm.scale_min = 1.2
		pm.scale_max = 2.4
		var sc := Curve.new()
		sc.add_point(Vector2(0, 0.4))
		sc.add_point(Vector2(1, 2.2))
		var sct := CurveTexture.new()
		sct.curve = sc
		pm.scale_curve = sct
		var ramp := Gradient.new()
		ramp.set_color(0, Color(0.9, 0.45, 0.2, 0.9))           # lit from below by the crater
		ramp.set_color(1, Color(0.32, 0.3, 0.3, 0.0))
		ramp.add_point(0.12, Color(0.16, 0.13, 0.12, 0.85))
		ramp.add_point(0.6, Color(0.22, 0.2, 0.2, 0.5))
		var rt := GradientTexture1D.new()
		rt.gradient = ramp
		pm.color_ramp = rt
		_vent_res["smoke_pm"] = pm
		var puff := QuadMesh.new()
		puff.size = Vector2(2.2, 2.2)
		var sm := StandardMaterial3D.new()
		sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.vertex_color_use_as_albedo = true
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
		var soft := GradientTexture2D.new()
		soft.fill = GradientTexture2D.FILL_RADIAL
		soft.fill_from = Vector2(0.5, 0.5)
		soft.fill_to = Vector2(1.0, 0.5)
		var sg := Gradient.new()
		sg.set_color(0, Color(1, 1, 1, 1))
		sg.set_color(1, Color(1, 1, 1, 0))
		soft.gradient = sg
		sm.albedo_texture = soft
		puff.material = sm
		_vent_res["puff"] = puff
	var v := Node3D.new()
	v.position = p - root.position + Vector3(0, -0.3, 0)
	v.add_to_group("volcanic_vent")
	root.add_child(v)
	var cmi := MeshInstance3D.new()
	cmi.mesh = _vent_res["cone"]
	cmi.material_override = _mats.get("ash")
	cmi.position.y = 1.1
	set_range(cmi, 260.0)
	v.add_child(cmi)
	var crm := MeshInstance3D.new()
	crm.mesh = _vent_res["crater"]
	crm.position.y = 2.2
	set_range(crm, 260.0)
	v.add_child(crm)
	var smoke := GPUParticles3D.new()
	smoke.amount = 28
	smoke.lifetime = 5.0
	smoke.preprocess = 5.0
	smoke.process_material = _vent_res["smoke_pm"]
	smoke.draw_pass_1 = _vent_res["puff"]
	smoke.position.y = 2.3
	smoke.visibility_aabb = AABB(Vector3(-8, -2, -8), Vector3(16, 22, 16))
	set_range(smoke, 220.0)
	v.add_child(smoke)
	blocked.append(Rect2(p.x - 3.5, p.z - 3.5, 7, 7))
	vents_built += 1


## One MultiMeshInstance3D per mesh+material in the chunk (a few draw calls
## instead of thousands). Harvestables keep [multimesh, index] to hide themselves.
func _flush_batch(root: Node3D, batch: Dictionary) -> void:
	for k in batch:
		var parts: Array = k.split("|")
		var xfs: Array = batch[k][0]
		var owners: Array = batch[k][1]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _meshes[parts[0]]
		mm.instance_count = xfs.size()
		for i in xfs.size():
			mm.set_instance_transform(i, xfs[i])
			owners[i].visual_refs.append([mm, i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		if parts[1] != "*" and not mm.mesh.has_meta("own_mat"):
			mmi.material_override = _mat(parts[1])
		apply_lod(mmi, parts[0])
		root.add_child(mmi)


# ------------------------------------------------------------------ LOD

static var _lod: Dictionary = {}


static func lod() -> Dictionary:
	if _lod.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/lod.json"))
		_lod = d if d is Dictionary else {"scatter": {}}
	return _lod


## Visibility range (with a self fade) and shadow policy for one scatter batch.
static func apply_lod(gi: GeometryInstance3D, mesh_name: String) -> void:
	var l := lod()
	var sc: Dictionary = l.get("scatter", {})
	set_range(gi, float(sc.get(mesh_name, sc.get("default", 220.0))))
	if mesh_name in l.get("no_shadow", []):
		gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func set_range(gi: GeometryInstance3D, end: float) -> void:
	gi.visibility_range_end = end
	gi.visibility_range_end_margin = float(lod().get("fade_margin", 12.0))
	gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


func _scatter_plaza(root: Node3D, rng: RandomNumberGenerator) -> void:
	pass  # The plaza is decorated once by World (fountain, waystones).


var vein_label: Label3D = null
var _label_t := 0.0


## The vein in front of you says what it is and what it takes.
func _name_vein(dt: float) -> void:
	_label_t -= dt
	if _label_t > 0.0 or target == null:
		return
	_label_t = 0.2
	var best: Node3D = null
	var near := 6.5
	for v: Variant in veins:
		if not is_instance_valid(v) or v.is_queued_for_deletion() or not v.is_inside_tree():
			continue
		var d: float = v.global_position.distance_to(target.global_position)
		if d < near:
			near = d
			best = v
	if vein_label == null:
		vein_label = Label3D.new()
		vein_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		vein_label.pixel_size = 0.0045
		vein_label.font_size = 48
		vein_label.outline_size = 14
		vein_label.no_depth_test = true
		add_child(vein_label)
	vein_label.visible = best != null
	if best == null:
		return
	var kind: String = best.kind
	var can: bool = maxi(Mining.power(GameState.equipped), Mining.spell_power("stonebreak")) >= Mining.hard(kind)
	vein_label.text = Mining.title(kind) + ("" if can else "\ntakes %s" % Mining.needs(kind))
	vein_label.modulate = Color(1, 0.97, 0.88) if can else Color(1.0, 0.55, 0.45)
	vein_label.global_position = best.global_position + Vector3.UP * (1.3 * best.scale.y + 0.7)


## Ground height from a chunk's sampled grid (bilinear, matches the rendered
## mesh); falls back to the analytic height outside the chunk.
func grid_height(h: PackedFloat32Array, key: Vector2i, x: float, z: float) -> float:
	var fx := (x - key.x * CHUNK) / RES
	var fz := (z - key.y * CHUNK) / RES
	if h.size() != N * N or fx < 0.0 or fz < 0.0 or fx > N - 1 or fz > N - 1:
		return GameData.height(x, z)
	var i0 := mini(int(fx), N - 2)
	var j0 := mini(int(fz), N - 2)
	var tx := fx - i0
	var tz := fz - j0
	var a := lerpf(h[j0 * N + i0], h[j0 * N + i0 + 1], tx)
	var b := lerpf(h[(j0 + 1) * N + i0], h[(j0 + 1) * N + i0 + 1], tx)
	return lerpf(a, b, tz)


func _rand_point(rng: RandomNumberGenerator, ox: float, oz: float) -> Vector3:
	var x := ox + rng.randf() * CHUNK
	var z := oz + rng.randf() * CHUNK
	return Vector3(x, GameData.height(x, z), z)


func _is_blocked(p: Vector3, blocked: Array) -> bool:
	if Village.blocks(p.x, p.z):
		return true   # plots and footpaths of the planned towns
	if GameData.road_dist(p.x, p.z) < 6.0:
		return true   # M24: keep the roads clear
	if GameData.in_camp_ground(p.x, p.z):
		return true   # M24: bandit camps and the keep
	if GameData.arena_at(p.x, p.z, 3.0) >= 0:
		return true   # keep boss arenas clear
	for b in blocked:
		if (b as Rect2).has_point(Vector2(p.x, p.z)):
			return true
	return false


const RESOURCE_DEFS := {
	"tree_jungle":  {"yield": {"wood": 3, "thatch": 4}, "hp": 120, "mesh": ["trunk", "palm"], "mat": ["bark", "*"], "scale": [1.3, 2.2]},
	"tree_city":    {"yield": {"wood": 2, "thatch": 3}, "hp": 80,  "mesh": ["trunk", "canopy"], "mat": ["bark", "*"], "scale": [0.6, 0.9]},
	"tree_swamp":   {"yield": {"wood": 2, "thatch": 2, "fiber": 2}, "hp": 90, "mesh": ["trunk", "mushcap", "moss"], "mat": ["bark", "spore", "moss"], "scale": [0.9, 1.5]},
	"tree_volcanic":{"yield": {"wood": 2}, "hp": 70, "mesh": ["trunk"], "mat": ["ash"], "scale": [0.8, 1.2]},
	# M24 wild trees (data/wilds.json "tree"): tall broadleaf woods, lone plains trees, mountain pines.
	"tree_forest":  {"yield": {"wood": 4, "thatch": 3}, "hp": 140, "mesh": ["trunk", "canopy"], "mat": ["bark", "*"], "scale": [1.35, 2.3]},
	"tree_plains":  {"yield": {"wood": 3, "thatch": 3}, "hp": 110, "mesh": ["trunk", "canopy"], "mat": ["bark", "*"], "scale": [1.0, 1.7]},
	"tree_pine":    {"yield": {"wood": 3, "thatch": 1, "fiber": 1}, "hp": 110, "mesh": ["trunk", "pine"], "mat": ["bark", "pine"], "scale": [0.8, 1.5]},
	"bush":         {"yield": {"fiber": 3, "thatch": 1}, "hp": 20, "mesh": ["bush"], "mat": ["bush"], "scale": [0.8, 1.3]},
	"berry_bush":   {"yield": {"berries": 3, "fiber": 1}, "hp": 20, "mesh": ["bush"], "mat": ["berry_bush"], "scale": [0.8, 1.2]},
	"narco_bush":   {"yield": {"narcoberry": 3, "fiber": 1}, "hp": 20, "mesh": ["bush"], "mat": ["spore"], "scale": [0.7, 1.0]},
	"mushroom":     {"yield": {"mushroom": 2, "spores": 1}, "hp": 15, "mesh": ["stem", "mushcap"], "mat": ["stem", "spore"], "scale": [0.4, 0.6]},
	"rock":         {"yield": {"stone": 3, "flint": 2}, "hp": 150, "mesh": ["rock"], "mat": ["rock"], "scale": [0.8, 1.8]},
	"ore":          {"yield": {"metal_ore": 2, "stone": 1}, "hp": 220, "mesh": ["ore_rock"], "mat": ["ore"], "scale": [1.0, 1.6]},
	"crystal":      {"yield": {"aether_shard": 1, "stone": 1}, "hp": 260, "mesh": ["crystal"], "mat": ["crystal"], "scale": [0.8, 1.4]},
	# Art pass (S35): CC0 fallen trunks and stumps as harvestable wood (jungle / swamp).
	"fallen_log":   {"yield": {"wood": 4, "fiber": 1}, "hp": 90, "mesh": ["log_ph"], "mat": ["bark"], "scale": [1.6, 2.2]},
	"stump":        {"yield": {"wood": 2}, "hp": 70, "mesh": ["stump_ph"], "mat": ["bark"], "scale": [1.2, 1.8]},
}


func _place_resource(root: Node3D, key: Vector2i, idx: int, kind: String, p: Vector3, rng: RandomNumberGenerator, batch: Dictionary) -> void:
	var id := "%d,%d,%d" % [key.x, key.y, idx]
	var def: Dictionary = _defs[kind]
	var s := rng.randf_range(def["scale"][0], def["scale"][1])
	var rot := rng.randf() * TAU
	if harvested.has(id) and Time.get_unix_time_from_system() - harvested[id] < 600.0 * Settings.rule("regrow"):
		return   # respawns after 10 minutes
	var body := StaticBody3D.new()
	body.set_script(HarvestableScript)
	body.setup(id, kind, def["yield"], float(def["hp"]) * s, self)
	body.position = p - root.position
	body.rotation.y = rot
	body.scale = Vector3.ONE * s
	var meshes: Array = def["mesh"]
	var mats: Array = def["mat"]
	var top := 0.0
	for m in meshes.size():
		var mi := Node3D.new()   # placement helper only; drawn via MultiMesh
		if meshes[m] == "trunk":
			mi.position.y = 3.0
			top = 6.0
		elif meshes[m] in ["canopy", "palm", "mushcap"] and top > 0.0:
			mi.position.y = top + 0.5
		elif meshes[m] == "pine" and top > 0.0:
			mi.position.y = 1.6         # the cone stack rises from low on the trunk
		elif meshes[m] == "moss" and top > 0.0:
			mi.position.y = top + 0.2
		elif meshes[m] == "mushcap":
			mi.position.y = 0.8
		elif meshes[m] == "stem":
			mi.position.y = 0.45
		elif meshes[m] == "crystal":
			mi.position.y = 1.0
		else:
			mi.position.y = 0.3
		var bk: String = meshes[m] + "|" + mats[m]
		if not batch.has(bk):
			batch[bk] = [[], []]
		batch[bk][0].append(body.transform * mi.transform)
		batch[bk][1].append(body)
		mi.free()
	var cs := CollisionShape3D.new()
	if top > 0.0:
		var cap := CylinderShape3D.new()
		cap.radius = 0.45; cap.height = top
		cs.shape = cap
		cs.position.y = top * 0.5
	else:
		var sph := SphereShape3D.new()
		sph.radius = 0.9
		cs.shape = sph
		cs.position.y = 0.5
	body.add_child(cs)
	root.add_child(body)
	if Mining.is_ore(kind) or kind == "streaked_rock":
		veins.append(body)
	if kind in ["berry_bush", "narco_bush", "mushroom"]:
		forage.add_bush(key, body, p)


var _arch: RefCounted = null
var _civic: RefCounted = null
var _village: RefCounted = null


func civic() -> RefCounted:
	if _civic == null:
		_civic = Civic.new(self)
	return _civic


## Guild building styles, created on first use.
func village() -> RefCounted:
	if _village == null:
		_village = Village.new(self)
	return _village


## After a save or a host's world put its bases down: take away the planned
## buildings that stood in for them before they arrived.
func clear_claimed_plots() -> void:
	for p: Dictionary in Village.plots() + Civic.plots():
		var key := chunk_of(Vector3(p["x"], 0, p["z"]))
		if _chunks.has(key) and Village.claimed(p):
			var old: Node3D = _chunks[key]
			_chunks.erase(key)
			remove_child(old)
			old.queue_free()
			ensure_loaded(Vector3(p["x"], 0, p["z"]))


func architecture() -> RefCounted:
	if _arch == null:
		_arch = load("res://scripts/world/architecture.gd").new(self)
	return _arch


func _city_block(root: Node3D, key: Vector2i, rng: RandomNumberGenerator, g: Dictionary, blocked: Array) -> void:
	var density := float(g["building_density"])
	var tint: Array = g["tint"]
	var base_col := Color(tint[0], tint[1], tint[2]).lerp(Color(0.72, 0.68, 0.62), 0.35)
	var roof_col := Color(tint[0], tint[1], tint[2]).darkened(0.35)
	var ox := key.x * CHUNK
	var oz := key.y * CHUNK
	var arch: Dictionary = GameData.architecture.get("styles", {}).get(g["id"], {})
	# 4x4 lots of 16 m with 4 m streets (city grid aligned to chunk).
	for ly in 3:
		for lx in 3:
			if rng.randf() > density:
				continue
			var w := rng.randf_range(7.0, 14.0)
			var d := rng.randf_range(7.0, 14.0)
			var cx := ox + 6.0 + lx * 20.0 + 7.0
			var cz := oz + 6.0 + ly * 20.0 + 7.0
			var floors := rng.randi_range(2, 7)
			if rng.randf() < 0.08:
				floors = rng.randi_range(10, 18)   # landmark spire
			if GameData.arena_at(cx, cz, maxf(w, d) * 0.75 + 2.0) >= 0:
				continue
			if Civic.clears(cx, cz, w, d):        # a temple, hall or square stands here instead
				rng.randi(); rng.randf(); rng.randi()
				continue
			var hgt := floors * 3.5
			var gy := minf(minf(GameData.height(cx - w / 2, cz - d / 2), GameData.height(cx + w / 2, cz + d / 2)),
				minf(GameData.height(cx - w / 2, cz + d / 2), GameData.height(cx + w / 2, cz - d / 2))) - 1.0
			blocked.append(Rect2(cx - w / 2 - 1.5, cz - d / 2 - 1.5, w + 3, d + 3))
			if not arch.is_empty():
				# Same rng draws as the generic building below, so the chunk's scatter stays put.
				rng.randi(); rng.randf(); rng.randi()
				architecture().build(root, arch, cx, cz, w, d, floors, gy, hash([key, lx, ly, GameData.world_seed]))
				continue
			var body := StaticBody3D.new()
			body.position = Vector3(cx, gy, cz) - root.position
			body.add_to_group("nav_obstacle")
			body.set_meta("nav_size", Vector3(w, hgt, d))
			body.set_meta("nav_offset", Vector3(0, hgt * 0.5, 0))
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(w, hgt, d)
			mi.mesh = bm
			# Shared procedural facade (windows, ledges, night glow); per-building look via instance uniforms.
			var shade := base_col.darkened(float(rng.randi() % 4) * 0.06)
			dress_wall(mi, {"size": Vector3(w, hgt, d), "tint": Vector3(shade.r, shade.g, shade.b) * 1.1, "seed": rng.randf() * 100.0})
			mi.position.y = hgt * 0.5
			body.add_child(mi)
			# Roof: pyramid / dome / flat.
			var roof := MeshInstance3D.new()
			var rmat: StandardMaterial3D = textured_mat(PROPS_TEX + "roof_tiles_14", roof_col.lightened(0.2), 0.4)
			if rmat == null:
				rmat = StandardMaterial3D.new()
				rmat.albedo_color = roof_col
			var style := rng.randi() % 3
			if style == 0:
				var pm := PrismMesh.new()
				pm.size = Vector3(w + 0.6, 3.0, d + 0.6)
				pm.material = rmat
				roof.mesh = pm
				roof.position.y = hgt + 1.5
			elif style == 1:
				var sm := SphereMesh.new()
				sm.radius = minf(w, d) * 0.45
				sm.height = minf(w, d) * 0.6
				sm.material = rmat
				roof.mesh = sm
				roof.position.y = hgt
			else:
				var cm := CylinderMesh.new()
				cm.top_radius = 0.0
				cm.bottom_radius = minf(w, d) * 0.3
				cm.height = 6.0
				cm.material = rmat
				roof.mesh = cm
				roof.position.y = hgt + 3.0
			body.add_child(roof)
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(w, hgt, d)
			cs.shape = box
			cs.position.y = hgt * 0.5
			body.add_child(cs)
			root.add_child(body)
	if not arch.is_empty():
		architecture().flush(root, arch)
	_street_lamps(root, key)


func _exit_tree() -> void:
	# Never let worker tasks outlive the scene (they read GameData).
	for key in _pending:
		WorkerThreadPool.wait_for_task_completion(_pending[key])
	_pending.clear()


# ------------------------------------------------------------------ water / lava

var _fluid_mats: Dictionary = {}


## A water or lava surface plane for the chunk when its terrain dips below the
## district's fluid level (data/water.json).
## River ribbons: each segment is drawn by the chunk holding its first point
## (so no segment is drawn twice). UV.y runs downstream in metres / 8.
# ------------------------------------------------------------------ night lights

var _window_mat: StandardMaterial3D = null
var _lamp_mat: StandardMaterial3D = null


var _facade_mat: ShaderMaterial = null
var _plain_facade: Shader = null   # the facade shader without per-instance values
var _wall_mats: Array = []         # WeakRefs: a material per wall, on the OpenGL fallback only
var _night := 0.0


## The one facade material every city building shares (assets/shaders/facade.gdshader).
func facade_material() -> ShaderMaterial:
	if _facade_mat == null:
		_facade_mat = ShaderMaterial.new()
		_facade_mat.shader = load("res://assets/shaders/facade.gdshader")
		if ResourceLoader.exists(PROPS_TEX + "plastered_wall_04_diff_1k.jpg"):
			_facade_mat.set_shader_parameter("wall_albedo", load(PROPS_TEX + "plastered_wall_04_diff_1k.jpg"))
			_facade_mat.set_shader_parameter("wall_normal", load(PROPS_TEX + "plastered_wall_04_nor_gl_1k.jpg"))
	return _facade_mat


## Give one wall block its own size, colour and style. Forward+ holds these per
## instance; the OpenGL fallback has room for only about 256 instances, fewer
## than one city, so there each wall gets a material of its own.
func dress_wall(mi: MeshInstance3D, look: Dictionary) -> void:
	if RenderingServer.get_rendering_device() != null:
		mi.material_override = facade_material()
		for k: String in look:
			mi.set_instance_shader_parameter(k, look[k])
		return
	if _plain_facade == null:
		_plain_facade = Shader.new()
		_plain_facade.code = facade_material().shader.code.replace("instance uniform ", "uniform ")
	var mat := facade_material().duplicate() as ShaderMaterial
	mat.shader = _plain_facade
	for k: String in look:
		mat.set_shader_parameter(k, look[k])
	mat.set_shader_parameter("night", _night)
	mi.material_override = mat
	_wall_mats.append(weakref(mat))


func set_facade_night(v: float) -> void:
	facade_material().set_shader_parameter("night", v)
	if absf(v - _night) < 0.02:
		return
	_night = v
	for i in range(_wall_mats.size() - 1, -1, -1):
		var mat: ShaderMaterial = _wall_mats[i].get_ref()
		if mat == null:
			_wall_mats.remove_at(i)        # that chunk has been unloaded
		else:
			mat.set_shader_parameter("night", v)


## Emissive material for small lit details (and the night-light tests); the
## facade shader carries the building windows themselves.
func window_material() -> StandardMaterial3D:
	if _window_mat == null:
		_window_mat = StandardMaterial3D.new()
		_window_mat.albedo_color = Color(0.1, 0.1, 0.12)
		_window_mat.emission_enabled = true
		_window_mat.emission = Color(1.0, 0.8, 0.45)
		_window_mat.emission_energy_multiplier = 0.6
	return _window_mat


func lamp_material() -> StandardMaterial3D:
	if _lamp_mat == null:
		_lamp_mat = StandardMaterial3D.new()
		_lamp_mat.albedo_color = Color(0.95, 0.85, 0.6)
		_lamp_mat.emission_enabled = true
		_lamp_mat.emission = Color(1.0, 0.78, 0.45)
		_lamp_mat.emission_energy_multiplier = 0.0
	return _lamp_mat


## Three lamp posts along the chunk's edge street; the middle one carries a
## real light (short range, fades with distance) that only burns at night.
func _street_lamps(root: Node3D, key: Vector2i) -> void:
	var ox := key.x * CHUNK
	var oz := key.y * CHUNK
	var pole := CylinderMesh.new()
	pole.top_radius = 0.08
	pole.bottom_radius = 0.12
	pole.height = 4.6
	var head := SphereMesh.new()
	head.radius = 0.32
	head.height = 0.5
	var pole_mat: StandardMaterial3D = _mats.get("ash", StandardMaterial3D.new())
	for k in 3:
		var x := ox + 2.0
		var z := oz + 12.0 + k * 20.0
		var y := GameData.height(x, z)
		var lamp := Node3D.new()
		lamp.position = Vector3(x, y, z) - root.position
		lamp.add_to_group("street_lamp")
		var pm := MeshInstance3D.new()
		pm.mesh = pole
		pm.material_override = pole_mat
		pm.position.y = 2.3
		lamp.add_child(pm)
		var hm := MeshInstance3D.new()
		hm.mesh = head
		hm.material_override = lamp_material()
		hm.position.y = 4.75
		hm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lamp.add_child(hm)
		set_range(pm, 260.0)
		set_range(hm, 320.0)
		if k == 1:
			var ol := OmniLight3D.new()
			ol.light_color = Color(1.0, 0.78, 0.5)
			ol.omni_range = 14.0
			ol.light_energy = 0.0
			ol.position.y = 4.5
			ol.distance_fade_enabled = true
			ol.distance_fade_begin = 90.0
			ol.distance_fade_length = 30.0
			ol.add_to_group("street_lamp_light")
			lamp.add_child(ol)
		root.add_child(lamp)


var rapids_max := 0.0      # steepest river segment built so far (tests)


func _build_rivers(root: Node3D, key: Vector2i) -> int:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var quads := 0
	var color: Array = []
	for rv: Dictionary in GameData.rivers:
		var pts: PackedVector2Array = rv["points"]
		var lv: PackedFloat32Array = rv["levels"]
		var w := float(rv["width"]) * 0.56
		var along := 0.0
		for i in pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			var seg_len := a.distance_to(b)
			if Vector2i(floori(a.x / CHUNK), floori(a.y / CHUNK)) == key:
				var dir_a := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
				var dir_b := (pts[mini(i + 2, pts.size() - 1)] - pts[i]).normalized()
				var na := Vector2(-dir_a.y, dir_a.x) * w
				var nb := Vector2(-dir_b.y, dir_b.x) * w
				var o := root.position
				var v0 := Vector3(a.x - na.x, lv[i], a.y - na.y) - o
				var v1 := Vector3(a.x + na.x, lv[i], a.y + na.y) - o
				var v2 := Vector3(b.x - nb.x, lv[i + 1], b.y - nb.y) - o
				var v3 := Vector3(b.x + nb.x, lv[i + 1], b.y + nb.y) - o
				var u0 := along / 8.0
				var u1 := (along + seg_len) / 8.0
				# Drop per metre of this segment (x10, clamped) -> rapids in the shader.
				var drop := clampf((lv[i] - lv[i + 1]) / maxf(seg_len, 0.1) * 10.0, 0.0, 1.0)
				rapids_max = maxf(rapids_max, drop)
				for tri in [[v0, Vector2(0, u0)], [v2, Vector2(0, u1)], [v1, Vector2(1, u0)], [v1, Vector2(1, u0)], [v2, Vector2(0, u1)], [v3, Vector2(1, u1)]]:
					st.set_color(Color(drop, 0, 0))
					st.set_normal(Vector3.UP)
					st.set_uv(tri[1])
					st.add_vertex(tri[0])
				quads += 1
				color = rv["color"]
			along += seg_len
	if quads == 0:
		return 0
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = river_material(color)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_range(mi, float(lod().get("fluid", 420.0)))
	mi.add_to_group("fluid_surface")
	mi.add_to_group("river_surface")
	mi.set_meta("kind", "water")
	root.add_child(mi)
	return quads


func river_material(c: Array) -> ShaderMaterial:
	var key := "river" + str(c)
	if _fluid_mats.has(key):
		return _fluid_mats[key]
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/river.gdshader")
	m.set_shader_parameter("wave_a", _noise_tex(0.05, true, 21))
	m.set_shader_parameter("wave_b", _noise_tex(0.09, true, 37))
	if c.size() == 3:
		m.set_shader_parameter("deep_color", Color(c[0], c[1], c[2]))
		m.set_shader_parameter("shallow_color", Color(c[0], c[1], c[2]).lightened(0.35))
	_fluid_mats[key] = m
	return m


func _build_fluid(root: Node3D, key: Vector2i, h: PackedFloat32Array) -> void:
	_build_rivers(root, key)
	var center := Vector3(key.x * CHUNK + CHUNK * 0.5, 0, key.y * CHUNK + CHUNK * 0.5)
	var g := GameData.guild_at(center.x, center.z)
	if g.is_empty():
		return
	var w := GameData.water_def(str(g["biome"]))
	if w.is_empty():
		return
	var level := float(w["level"])
	var lowest := INF
	for v in h:
		lowest = minf(lowest, v)
	if lowest >= level:
		return
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(CHUNK + 0.5, CHUNK + 0.5)
	pm.subdivide_width = 8
	pm.subdivide_depth = 8
	mi.mesh = pm
	mi.position = Vector3(CHUNK * 0.5, level, CHUNK * 0.5)
	mi.material_override = fluid_material(str(w["kind"]), w)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_range(mi, float(lod().get("fluid", 420.0)))
	mi.add_to_group("fluid_surface")
	mi.set_meta("kind", w["kind"])
	root.add_child(mi)


func fluid_material(kind: String, w: Dictionary) -> ShaderMaterial:
	var key := kind + str(w.get("color", ""))
	if _fluid_mats.has(key):
		return _fluid_mats[key]
	var m := ShaderMaterial.new()
	if kind == "lava":
		m.shader = load("res://assets/shaders/lava.gdshader")
		m.set_shader_parameter("flow_noise", _noise_tex(0.02, false, 11))
	else:
		m.shader = load("res://assets/shaders/water.gdshader")
		m.set_shader_parameter("wave_a", _noise_tex(0.05, true, 21))
		m.set_shader_parameter("wave_b", _noise_tex(0.09, true, 37))
		m.set_shader_parameter("caustic_light", 1.0)
		m.set_shader_parameter("murk", float(w.get("murk", 0.0)))
		if w.has("color"):
			var c: Array = w["color"]
			m.set_shader_parameter("deep_color", Color(c[0], c[1], c[2]))
			m.set_shader_parameter("shallow_color", Color(c[0], c[1], c[2]).lightened(0.35))
	_fluid_mats[key] = m
	return m


static func _noise_tex(freq: float, normal: bool, seed_value: int) -> NoiseTexture2D:
	var t := NoiseTexture2D.new()
	var n := FastNoiseLite.new()
	n.frequency = freq
	n.seed = seed_value
	n.fractal_octaves = 4
	t.noise = n
	t.seamless = true
	t.width = 256
	t.height = 256
	t.as_normal_map = normal
	t.bump_strength = 6.0
	return t
