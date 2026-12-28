extends Node3D
## Runtime navmesh (Godot's NavigationServer3D, which bakes with Recast).
##
## Bakes a square tile around the player on a worker thread: terrain triangles
## come straight from the analytic GameData.height() field, and obstacles
## (city buildings, player structures) are added as boxes. Rebakes when the
## player moves far from the tile centre or something is built/demolished.
## Creatures query paths through `path(from, to)`.

const TILE := 160.0          # metres per side
const STEP := 2.0            # terrain sample spacing
const REBAKE_DIST := 50.0
const CELL := 0.5

var target: Node3D
var region: NavigationRegion3D
var center := Vector3(INF, 0, INF)
var ready_once := false
var bakes := 0

var _task := -1
var _data: NavigationMeshSourceGeometryData3D
var _pending_mesh: NavigationMesh
var _baking := false
var _dirty := false
var _map: RID


func _ready() -> void:
	region = NavigationRegion3D.new()
	add_child(region)
	_map = get_world_3d().navigation_map
	NavigationServer3D.map_set_cell_size(_map, CELL)
	NavigationServer3D.map_set_cell_height(_map, CELL * 0.5)
	Events.structure_built.connect(func(_p, _t): _dirty = true)


func mark_dirty() -> void:
	_dirty = true


func _new_mesh() -> NavigationMesh:
	var nm := NavigationMesh.new()
	nm.cell_size = CELL
	nm.cell_height = CELL * 0.5
	nm.agent_radius = 1.0
	nm.agent_height = 2.0
	nm.agent_max_climb = 1.0
	nm.agent_max_slope = 42.0
	nm.region_min_size = 4.0
	nm.edge_max_error = 1.6
	return nm


var last_usec := 0      # cost of the last frame (bench)


func _process(_dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_process_inner(_dt)
	last_usec = Time.get_ticks_usec() - t0


func _process_inner(_dt: float) -> void:
	if target == null:
		return
	var p := target.global_position
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_pending_mesh = _new_mesh()
		NavigationServer3D.bake_from_source_geometry_data_async(_pending_mesh, _data, _on_baked)
		return
	if _baking or _task >= 0:
		return
	if _dirty or Vector2(p.x - center.x, p.z - center.z).length() > REBAKE_DIST:
		_dirty = false
		_start_bake(Vector3(snappedf(p.x, 8.0), 0, snappedf(p.z, 8.0)))


func _start_bake(c: Vector3) -> void:
	_baking = true
	center = c
	# Snapshot obstacles on the main thread (scene access is not thread-safe).
	var boxes: Array = []
	var half := TILE * 0.5 + 8.0
	for n in get_tree().get_nodes_in_group("nav_obstacle"):
		var b := n as Node3D
		if absf(b.global_position.x - c.x) < half and absf(b.global_position.z - c.z) < half:
			boxes.append([b.global_transform, b.get_meta("nav_size", Vector3.ONE * 4.0), b.get_meta("nav_offset", Vector3.ZERO)])
	for n in get_tree().get_nodes_in_group("structure"):
		var s := n as Node3D
		if s.piece_id in ["foundation", "ramp", "ceiling"]:
			continue   # walkable pieces: leave as surface below (foundations are low)
		if absf(s.global_position.x - c.x) < half and absf(s.global_position.z - c.z) < half:
			var sz: Array = GameData.building["pieces"][s.piece_id]["size"]
			boxes.append([s.global_transform, Vector3(sz[0], sz[1], sz[2]), Vector3.ZERO])
	_data = NavigationMeshSourceGeometryData3D.new()
	_task = WorkerThreadPool.add_task(_build_geometry.bind(c, boxes))


func _build_geometry(c: Vector3, boxes: Array) -> void:
	var n := int(TILE / STEP) + 1
	var ox := c.x - TILE * 0.5
	var oz := c.z - TILE * 0.5
	var h := PackedFloat32Array()
	h.resize(n * n)
	for j in n:
		for i in n:
			h[j * n + i] = GameData.height(ox + i * STEP, oz + j * STEP)
	var faces := PackedVector3Array()
	faces.resize((n - 1) * (n - 1) * 6)
	var k := 0
	for j in n - 1:
		for i in n - 1:
			var a := Vector3(ox + i * STEP, h[j * n + i], oz + j * STEP)
			var b := Vector3(ox + (i + 1) * STEP, h[j * n + i + 1], oz + j * STEP)
			var d := Vector3(ox + i * STEP, h[(j + 1) * n + i], oz + (j + 1) * STEP)
			var e := Vector3(ox + (i + 1) * STEP, h[(j + 1) * n + i + 1], oz + (j + 1) * STEP)
			# Winding: counter-clockwise seen from above (Recast keeps upward faces).
			faces[k] = a; faces[k + 1] = b; faces[k + 2] = d
			faces[k + 3] = b; faces[k + 4] = e; faces[k + 5] = d
			k += 6
	_data.add_faces(faces, Transform3D.IDENTITY)
	for bx in boxes:
		var xf: Transform3D = bx[0]
		var size: Vector3 = bx[1]
		var off: Vector3 = bx[2]
		_data.add_faces(box_faces(size), xf * Transform3D(Basis(), off))


## Triangles of an axis-aligned box centred on the origin, outward facing in the
## same winding as the terrain. Pure math: no Mesh resources on worker threads
## (creating those there can deadlock with the main thread at shutdown).
static func box_faces(size: Vector3) -> PackedVector3Array:
	var h := size * 0.5
	var out := PackedVector3Array()
	for axis in 3:
		for sgn: float in [-1.0, 1.0]:
			var nrm := Vector3.ZERO
			nrm[axis] = sgn
			var u := Vector3.ZERO
			var v := Vector3.ZERO
			u[(axis + 1) % 3] = 1.0
			v[(axis + 2) % 3] = 1.0
			var c := nrm * h
			var du := u * h
			var dv := v * h
			var q := [c - du - dv, c + du - dv, c + du + dv, c - du + dv]
			for tri: Array in [[q[0], q[1], q[2]], [q[0], q[2], q[3]]]:
				var a: Vector3 = tri[0]
				var b: Vector3 = tri[1]
				var d: Vector3 = tri[2]
				if (d - a).cross(b - a).dot(nrm) < 0.0:
					var t := b
					b = d
					d = t
				out.append_array(PackedVector3Array([a, b, d]))
	return out


func _on_baked() -> void:
	call_deferred("_apply")


func _apply() -> void:
	region.navigation_mesh = _pending_mesh
	_baking = false
	ready_once = true
	bakes += 1


func covers(p: Vector3) -> bool:
	return ready_once and absf(p.x - center.x) < TILE * 0.5 - 4.0 and absf(p.z - center.z) < TILE * 0.5 - 4.0


## Path on the navmesh, or empty if either end is outside the baked tile.
func path(from: Vector3, to: Vector3) -> PackedVector3Array:
	if not covers(from) or not covers(to):
		return PackedVector3Array()
	return NavigationServer3D.map_get_path(_map, from, to, true)


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
