extends Control
## Minimap (north-up): a RES x RES terrain image covering RANGE metres around
## the player, rebuilt on the WorkerThreadPool when the player drifts REBUILD m
## from its centre. Shows water / lava, height shading, the compass markers,
## tames (green) and nearby wild creatures (red), and the player arrow.

const RES := 96
const RANGE := 220.0
const REBUILD := 30.0
var player: Node3D
var compass: Control
var map_tex: ImageTexture
var center := Vector3.INF
var builds := 0
var _task := -1
var _pending_img: Image
var _pending_center := Vector3.ZERO
var _mutex := Mutex.new()


func _ready() -> void:
	custom_minimum_size = Vector2(196, 196)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	GameData.water_def("jungle")   # load data/water.json on the main thread before workers read it


static func pixel_color(x: float, z: float) -> Color:
	var f := GameData.fluid_at(x, z)
	if not f.is_empty():
		return Color(0.9, 0.35, 0.1) if f["kind"] == "lava" else Color(0.16, 0.38, 0.55)
	var h := GameData.height(x, z)
	var dx := GameData.height(x + 2.0, z) - h
	var c := GameData.ground_color(x, z).lightened(0.12)
	c = c.darkened(clampf(dx * 0.35, -0.3, 0.4))   # light from the west
	if h > 100.0:
		c = c.lerp(Color(0.95, 0.95, 0.97), clampf((h - 100.0) / 40.0, 0.0, 1.0))
	return c


func _build(c: Vector3) -> void:
	var img := Image.create(RES, RES, false, Image.FORMAT_RGB8)
	var step := RANGE / RES
	for j in RES:
		for i in RES:
			img.set_pixel(i, j, pixel_color(c.x - RANGE * 0.5 + (i + 0.5) * step, c.z - RANGE * 0.5 + (j + 0.5) * step))
	_mutex.lock()
	_pending_img = img
	_pending_center = c
	_mutex.unlock()


## Synchronous rebuild (first frame / tests).
func rebuild_now() -> void:
	if player == null:
		return
	_build(player.global_position)
	_take_pending()


func _take_pending() -> void:
	_mutex.lock()
	var img := _pending_img
	_pending_img = null
	var c := _pending_center
	_mutex.unlock()
	if img:
		if map_tex == null:
			map_tex = ImageTexture.create_from_image(img)
		else:
			map_tex.update(img)
		center = c
		builds += 1


func _process(_dt: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_take_pending()
	if center == Vector3.INF:
		rebuild_now()
	elif _task < 0 and Vector2(player.global_position.x - center.x, player.global_position.z - center.z).length() > REBUILD:
		_task = WorkerThreadPool.add_task(_build.bind(player.global_position))
	queue_redraw()


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## World position -> local pixel position inside the control.
func to_map(p: Vector3) -> Vector2:
	var s := size.x / RANGE
	return size * 0.5 + Vector2(p.x - player.global_position.x, p.z - player.global_position.z) * s


func _draw() -> void:
	if player == null:
		return
	var w := size.x
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.03, 0.03, 0.05, 0.75))
	if map_tex and center != Vector3.INF:
		# The image is centred on `center`; shift it by how far the player moved since.
		var off := Vector2(center.x - player.global_position.x, center.z - player.global_position.z) * (w / RANGE)
		draw_texture_rect(map_tex, Rect2(off, size), false, Color(1, 1, 1, 0.92))
	var r := Rect2(Vector2.ZERO, size)
	if compass:
		for m in compass.markers():
			var mp := to_map(m["pos"])
			if r.has_point(mp):
				draw_circle(mp, 4.0, Color(0, 0, 0, 0.8))
				draw_circle(mp, 3.0, m["color"])
	for t in GameState.tames:
		if is_instance_valid(t):
			var tp := to_map(t.global_position)
			if r.has_point(tp):
				draw_circle(tp, 2.5, Color(0.45, 1.0, 0.5))
	for c in get_tree().get_nodes_in_group("creature"):
		if c.get("tamed") or not is_instance_valid(c):
			continue
		if (c as Node3D).global_position.distance_to(player.global_position) < 70.0:
			var cp := to_map(c.global_position)
			if r.has_point(cp):
				draw_circle(cp, 2.0, Color(1.0, 0.35, 0.3, 0.9))
	# Player arrow, pointing along the camera heading.
	var hd: float = compass.heading() if compass else 0.0
	var dir := Vector2(sin(hd), -cos(hd))
	var side := Vector2(-dir.y, dir.x)
	var cpos := size * 0.5
	draw_colored_polygon(PackedVector2Array([cpos + dir * 8.0, cpos - dir * 5.0 + side * 5.0, cpos - dir * 2.5, cpos - dir * 5.0 - side * 5.0]), Color(1.0, 0.85, 0.4))
	draw_rect(r, Color(0.95, 0.78, 0.4, 0.6), false, 1.5)
	draw_string(get_theme_default_font(), Vector2(w * 0.5 - 4, 13), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 0.85, 0.45))
