extends Node3D
## Streamed grass: a ring of 12 m patches around the player, each one
## MultiMesh of tapered blades, densities per biome (data/foliage.json).
## Patches are built when they enter the ring and freed when they leave;
## blades skip water/lava, steep slopes, the Undercroft and arenas' edges.

const Civic := preload("res://scripts/world/civic.gd")
const PATCH := 12.0
const GRID := 2.0                 # matches the terrain's vertex spacing
const RING := 3                 # patches each side of the player's patch
const DATA := "res://data/foliage.json"

var player: Node3D
var streamer: Node = null          # terrain streamer (frame budget sharing)
const STREAM_YIELD_USEC := 4000
var yields := 0
var _yield_run := 0
var density: Dictionary = {}    # biome -> blades per patch
var tints: Dictionary = {}      # biome -> [r, g, b] blended into the ground colour
var patches: Dictionary = {}    # Vector2i -> MultiMeshInstance3D
var _mesh: ArrayMesh
var _mat: ShaderMaterial
var _center := Vector2i(1 << 20, 0)


func _ready() -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	density = d.get("grass_per_patch", {}) if d is Dictionary else {}
	tints = d.get("grass_tint", {}) if d is Dictionary else {}
	_mesh = blade_mesh()
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://assets/shaders/grass.gdshader")
	_mat.set_shader_parameter("fade_radius", PATCH * (RING + 0.5))


## One clump: three tapered, curved blades fanned around the root (UV.y runs
## root -> tip). Normals point up so the blades shade like the ground they grow
## from instead of flickering card-like with the view.
static func blade_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var specs := [[0.0, 0.55, 0.0], [2.1, 0.42, 0.06], [4.2, 0.48, -0.05]]   # yaw, height, offset
	for sp in specs:
		var b := Basis(Vector3.UP, float(sp[0]))
		var h: float = sp[1]
		var off := b * Vector3(float(sp[2]), 0, 0.04)
		var w := 0.075
		var rows: Array = []
		for i in 5:
			var t := float(i) / 4.0
			var half := w * (1.0 - t) * 0.5 + 0.003
			var bend := t * t * 0.16
			rows.append([b * Vector3(-half, t * h, bend) + off, b * Vector3(half, t * h, bend) + off, t])
		for i in 4:
			var a: Array = rows[i]
			var c: Array = rows[i + 1]
			for v in [[a[0], 0.0, a[2]], [a[1], 1.0, a[2]], [c[0], 0.0, c[2]], [a[1], 1.0, a[2]], [c[1], 1.0, c[2]], [c[0], 0.0, c[2]]]:
				st.set_normal(Vector3.UP)
				st.set_uv(Vector2(v[1], v[2]))
				st.add_vertex(v[0])
	return st.commit()


const FRAME_BUDGET_USEC := 5000   # patch building spread over frames (one patch ~5 ms)

var _queue: Array = []            # Vector2i keys still to build, nearest first
var max_built_per_frame := 0      # stat for the smoke test (queued builds only)


var last_usec := 0      # cost of the last frame's update (bench)


func _process(_dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_process_inner(_dt)
	last_usec = Time.get_ticks_usec() - t0


func _process_inner(_dt: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	visible = not bool(player.get("in_undercroft"))
	if not visible:
		return
	_mat.set_shader_parameter("player_pos", player.global_position)
	var c := Vector2i(floori(player.global_position.x / PATCH), floori(player.global_position.z / PATCH))
	if c != _center:
		# A first fill or a teleport rebuilds at once; walking queues the new row.
		var jump := patches.is_empty() or absi(c.x - _center.x) > RING or absi(c.y - _center.y) > RING
		_center = c
		refresh(jump)
	# Share the frame with terrain streaming: skip queued (non-urgent) patches on
	# frames where the streamer already spent most of the budget.
	if streamer and int(streamer.get("last_usec")) > STREAM_YIELD_USEC and _yield_run < 3 and not _queue.is_empty():
		yields += 1
		_yield_run += 1
		return       # (never more than 3 frames in a row, so grass can't starve)
	_yield_run = 0
	var t0 := Time.get_ticks_usec()
	var n := 0
	while not _queue.is_empty() and Time.get_ticks_usec() - t0 < FRAME_BUDGET_USEC:
		var k: Vector2i = _queue.pop_front()
		if not patches.has(k) and _in_ring(k):
			patches[k] = _build_patch(k)
			n += 1
	max_built_per_frame = maxi(max_built_per_frame, n)


func _in_ring(k: Vector2i) -> bool:
	return absi(k.x - _center.x) <= RING and absi(k.y - _center.y) <= RING


## Free patches outside the ring and build (immediate) or queue (nearest first)
## the missing ones. Returns how many were built right now.
func refresh(immediate: bool = true) -> int:
	var built := 0
	var missing: Array = []
	for dz in range(-RING, RING + 1):
		for dx in range(-RING, RING + 1):
			var k := _center + Vector2i(dx, dz)
			if not patches.has(k):
				missing.append(k)
	for k in patches.keys():
		if not _in_ring(k):
			if is_instance_valid(patches[k]):
				patches[k].queue_free()
			patches.erase(k)
	missing.sort_custom(func(a: Vector2i, b: Vector2i): return (a - _center).length_squared() < (b - _center).length_squared())
	# Immediate (first fill / teleport) builds only the 3x3 under the player;
	# the outer ring is queued so a teleport costs ~50 ms, not ~400 ms.
	_queue.clear()
	for k in missing:
		if immediate and (absi(k.x - _center.x) <= 1 and absi(k.y - _center.y) <= 1):
			patches[k] = _build_patch(k)
			built += 1
		else:
			_queue.append(k)
	return built


func blades_for(x: float, z: float) -> int:
	var g := GameData.guild_at(x, z)
	var biome := "plaza" if g.is_empty() else str(g["biome"])
	return int(density.get(biome, 0))


func _build_patch(k: Vector2i) -> MultiMeshInstance3D:
	var ox := k.x * PATCH
	var oz := k.y * PATCH
	var n := blades_for(ox + PATCH * 0.5, oz + PATCH * 0.5)
	var cg := GameData.guild_at(ox + PATCH * 0.5, oz + PATCH * 0.5)
	var tint: Array = tints.get("plaza" if cg.is_empty() else str(cg["biome"]), [])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(k) ^ 0x5eed
	var xforms: Array = []
	var cols: Array = []
	var patch_col := GameData.ground_color(ox + PATCH * 0.5, oz + PATCH * 0.5)    # once per patch, not per blade
	if tint.size() == 3:
		patch_col = patch_col.lerp(Color(tint[0], tint[1], tint[2]), 0.5)
	var pl := GameData.ground_layer(ox + PATCH * 0.5, oz + PATCH * 0.5)
	var paved := pl > 0.6 and pl < 0.7
	if paved:
		n = int(n * 0.12) + 1
	# Sample the patch once on the terrain's own 2 m vertex grid (7 x 7) and
	# interpolate per blade - ~100 lookups instead of ~4 per blade. Cells with
	# any wet corner still get the exact per-blade water check (shores).
	var gn := int(PATCH / GRID) + 1
	var hg := PackedFloat32Array()
	hg.resize(gn * gn)
	var wetg := PackedByteArray()
	wetg.resize(gn * gn)
	for gj in gn:
		for gi in gn:
			var gx := ox + gi * GRID
			var gz := oz + gj * GRID
			hg[gj * gn + gi] = GameData.height(gx, gz)
			wetg[gj * gn + gi] = 0 if GameData.fluid_at(gx, gz).is_empty() else 1
	var floors: Array = Civic.plots().filter(func(p: Dictionary) -> bool: return p["id"] != "square" and (p["rect"] as Rect2).intersects(Rect2(ox, oz, PATCH, PATCH)))
	for i in n:
		var fx := rng.randf() * PATCH
		var fz := rng.randf() * PATCH
		var x := ox + fx
		var z := oz + fz
		if floors.any(func(p: Dictionary) -> bool: return (p["rect"] as Rect2).has_point(Vector2(x, z))):
			continue                              # no grass through a temple floor
		var ci := mini(int(fx / GRID), gn - 2)
		var cj := mini(int(fz / GRID), gn - 2)
		var a := cj * gn + ci
		if wetg[a] + wetg[a + 1] + wetg[a + gn] + wetg[a + gn + 1] > 0 and not GameData.fluid_at(x, z).is_empty():
			continue
		var u := fx / GRID - ci
		var v := fz / GRID - cj
		var h00 := hg[a]
		var h10 := hg[a + 1]
		var h01 := hg[a + gn]
		var h11 := hg[a + gn + 1]
		var y := lerpf(lerpf(h00, h10, u), lerpf(h01, h11, u), v)
		var slope := (absf(h10 - h00) + absf(h01 - h00)) * 0.4      # per 0.8 m, as before
		if slope > 0.9:
			continue

		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.7, 1.5))
		b = b.rotated(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.0, 0.25))
		xforms.append(Transform3D(b, Vector3(x, y - 0.03, z)))
		var gc := patch_col
		cols.append(gc.lightened(rng.randf_range(0.0, 0.15)).darkened(rng.randf_range(0.0, 0.12)))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		mm.set_instance_color(i, cols[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mmi


func blade_count() -> int:
	var t := 0
	for k in patches:
		if is_instance_valid(patches[k]):
			t += patches[k].multimesh.instance_count
	return t
