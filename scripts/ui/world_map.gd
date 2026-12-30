extends Control
## World map (M): the whole shard north-up - terrain image (built once on a
## worker thread from the same colours as the minimap), a soft fog over cells
## the Riftwalker has not explored, district names, markers (guardian altars,
## guild envoys, ley springs, your structures, your tames) and the player arrow.

const RES := 384
const EXTENT := GameData.WORLD_RADIUS + 50.0   # half-width in metres (world radius + border)
const MiniMap := preload("res://scripts/ui/minimap.gd")

var map_tex: ImageTexture
var fog_tex: ImageTexture
var _fog_count := -1
var _task := -1
var builds := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


func open() -> void:
	visible = true
	prepare()
	queue_redraw()


## Draw the chart in the background, on two threads: started a little after the
## game begins, so that the first look at the map does not wait for it.
func prepare() -> void:
	if map_tex == null and _task < 0:
		GameData.water_def("jungle")   # data loaded on the main thread first
		_rows.resize(RES)
		_began = Time.get_ticks_msec()
		_task = WorkerThreadPool.add_group_task(_build_row, RES, 2, false, "world map")


func close() -> void:
	visible = false


var _rows: Array = []              # one PackedByteArray a line of the chart; every thread fills its own
var _began := 0
var took_ms := 0


func _build_row(py: int) -> void:
	var line := PackedByteArray()
	line.resize(RES * 3)
	var z := (float(py) + 0.5) / RES * 2.0 * EXTENT - EXTENT
	for px in RES:
		var x := (float(px) + 0.5) / RES * 2.0 * EXTENT - EXTENT
		var c: Color = MiniMap.pixel_color(x, z)
		if Vector2(x, z).length() > GameData.WORLD_RADIUS:
			c = c.darkened(0.55)
		line[px * 3] = c.r8
		line[px * 3 + 1] = c.g8
		line[px * 3 + 2] = c.b8
	_rows[py] = line


func ready_now() -> bool:
	return map_tex != null


## Block until the terrain image exists (tests).
func wait_built() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_task)
		_task = -1
		var all_ := PackedByteArray()
		for line: PackedByteArray in _rows:
			all_.append_array(line)
		_rows.clear()
		took_ms = Time.get_ticks_msec() - _began
		map_tex = ImageTexture.create_from_image(Image.create_from_data(RES, RES, false, Image.FORMAT_RGB8, all_))
		builds += 1


func _process(_dt: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_group_task_completed(_task):
		wait_built()
		queue_redraw()
	if visible:
		if GameState.explored.size() != _fog_count:
			_rebuild_fog()
		queue_redraw()       # player arrow moves


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_task)
		_task = -1


func _rebuild_fog() -> void:
	_fog_count = GameState.explored.size()
	var n := int(ceil(2.0 * EXTENT / GameState.EXPLORE_CELL))
	var img := Image.create(n, n, false, Image.FORMAT_LA8)
	img.fill(Color(0, 0, 0, 1))
	for key in GameState.explored:
		var parts: PackedStringArray = str(key).split(",")
		var cx := int(parts[0]) + n / 2
		var cz := int(parts[1]) + n / 2
		if cx >= 0 and cz >= 0 and cx < n and cz < n:
			img.set_pixel(cx, cz, Color(0, 0, 0, 0))
	fog_tex = ImageTexture.create_from_image(img)


func map_rect() -> Rect2:
	var side := minf(size.x, size.y) * 0.86
	return Rect2((size - Vector2(side, side)) * 0.5 + Vector2(0, 14), Vector2(side, side))


func to_screen(p: Vector3) -> Vector2:
	var r := map_rect()
	return r.position + Vector2((p.x + EXTENT) / (2.0 * EXTENT), (p.z + EXTENT) / (2.0 * EXTENT)) * r.size


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.025, 0.035, 0.92))
	var r := map_rect()
	var font := get_theme_default_font()
	draw_string(font, Vector2(r.position.x, r.position.y - 16), "THE SHARD  -  the ten guild districts and the wilds between", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1, 0.88, 0.55))
	draw_string(font, Vector2(r.end.x - 260, r.position.y - 16), "M / Esc: close", HORIZONTAL_ALIGNMENT_RIGHT, 260, 14, Color(0.7, 0.7, 0.68))
	if map_tex == null:
		draw_rect(r, Color(0.08, 0.08, 0.1))
		draw_string(font, r.get_center() - Vector2(80, 0), "Charting the shard...", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.85, 0.85, 0.8))
		return
	draw_texture_rect(map_tex, r, false)
	if fog_tex:
		# Fog pixel i = explore cell (i - n/2): world [(i - n/2) * CELL, +CELL).
		var n := fog_tex.get_width()
		var cell: float = GameState.EXPLORE_CELL
		var a := to_screen(Vector3(-float(n / 2) * cell, 0, -float(n / 2) * cell))
		var b := to_screen(Vector3(float(n - n / 2) * cell, 0, float(n - n / 2) * cell))
		draw_texture_rect(fog_tex, Rect2(a, b - a), false, Color(0.05, 0.055, 0.07, 0.86))
	draw_rect(r, Color(0.95, 0.78, 0.4, 0.7), false, 2.0)
	# Where the quests under way want you: a ring round the town, explored or not.
	for at: Vector3 in preload("res://scripts/ui/compass.gd").quest_towns():
		var qc := to_screen(at) - Vector2(0, 5)
		draw_arc(qc, 24.0, 0.0, TAU, 40, Color(0, 0, 0, 0.7), 5.0, true)
		draw_arc(qc, 24.0, 0.0, TAU, 40, Color(1.0, 0.85, 0.2), 2.5, true)
	# District names (the map knows the guilds even where you have not been).
	for i in GameData.guilds.size():
		var g: Dictionary = GameData.guilds[i]
		var c := to_screen(GameData.town_centre(i))
		var t := str(g.get("name", ""))
		var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		draw_string_outline(font, c - Vector2(w * 0.5, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, Color(0, 0, 0, 0.85))
		draw_string(font, c - Vector2(w * 0.5, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.96, 0.92, 0.82))
	var pc := to_screen(Vector3.ZERO)
	draw_string_outline(font, pc + Vector2(-44, 4), "The Plaza", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 5, Color(0, 0, 0, 0.85))
	draw_string(font, pc + Vector2(-44, 4), "The Plaza", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 0.9, 0.6))
	var main := get_tree().current_scene
	# Markers, only where explored.
	if main:
		# M24: attuned waystones, bandit camps you have seen, the Bandit Keep.
		for w: Dictionary in GameData.waystone_sites():
			if GameState.waystones_known.has(w["id"]):
				_diamond(to_screen(w["pos"]), 5.0, Color(0.45, 0.85, 1.0))
		var bcm = main.get("bandit_camps")
		if bcm:
			var font2 := get_theme_default_font()
			for st: Dictionary in bcm.sites:
				if GameState.is_explored(st["pos"]):
					var sp := to_screen(st["pos"])
					var col := Color(0.95, 0.3, 0.2) if GameState.bandit_camp_state(st["id"]) == "" else Color(0.6, 0.6, 0.55)
					draw_string_outline(font2, sp + Vector2(-6, 6), "☠" if st["size"] == "keep" else "⚔", HORIZONTAL_ALIGNMENT_LEFT, -1, 16 if st["size"] == "keep" else 12, 4, Color(0, 0, 0, 0.8))
					draw_string(font2, sp + Vector2(-6, 6), "☠" if st["size"] == "keep" else "⚔", HORIZONTAL_ALIGNMENT_LEFT, -1, 16 if st["size"] == "keep" else 12, col)
		for a in main.get("altars") if main.get("altars") != null else []:
			if is_instance_valid(a) and GameState.is_explored(a.global_position):
				_diamond(to_screen(a.global_position), 7.0, Color(0.9, 0.25, 0.2))
		for n in main.get("npcs") if main.get("npcs") != null else []:
			if is_instance_valid(n) and GameState.is_explored(n.global_position):
				var q := to_screen(n.global_position)
				draw_circle(q, 5.0, Color(0, 0, 0, 0.8))
				draw_string(font, q + Vector2(-3, 6), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 0.85, 0.2))
		if main.get("side_quests"):      # the side quest being followed, explored or not
			for sp: Vector3 in main.side_quests.points():
				var sc := to_screen(sp)
				draw_circle(sc, 8.0, Color(0, 0, 0, 0.8))
				draw_string(font, sc + Vector2(-4, 6), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, main.side_quests.BLUE)
		for s in main.get("ley_springs") if main.get("ley_springs") != null else []:
			if is_instance_valid(s) and GameState.is_explored(s.global_position):
				var ec: Dictionary = GameData.mana_cfg.get("elements", {}).get(str(s.get("element")), {})
				var col: Array = ec.get("color", [0.5, 0.8, 1.0])
				draw_circle(to_screen(s.global_position), 3.5, Color(col[0], col[1], col[2]))
	var seen := {}
	for st in GameState.structures:
		if is_instance_valid(st):
			var k := Vector2i(floori(st.global_position.x / 24.0), floori(st.global_position.z / 24.0))
			if not seen.has(k):
				seen[k] = true
				var q2 := to_screen(st.global_position)
				draw_rect(Rect2(q2 - Vector2(3, 3), Vector2(6, 6)), Color(0.95, 0.75, 0.35))
	for t in GameState.tames:
		if is_instance_valid(t):
			draw_circle(to_screen(t.global_position), 3.0, Color(0.35, 0.95, 0.4))
	var pl := get_tree().get_first_node_in_group("player") as Node3D
	if pl:
		var yaw: float = pl.model.rotation.y if pl.get("model") else pl.rotation.y
		var fwd := Vector2(sin(yaw), cos(yaw))
		var q3 := to_screen(pl.global_position)
		var side := Vector2(-fwd.y, fwd.x)
		draw_colored_polygon(PackedVector2Array([q3 + fwd * 11.0, q3 - fwd * 6.0 + side * 6.0, q3 - fwd * 3.0, q3 - fwd * 6.0 - side * 6.0]), Color(1, 1, 1))
		draw_polyline(PackedVector2Array([q3 + fwd * 11.0, q3 - fwd * 6.0 + side * 6.0, q3 - fwd * 3.0, q3 - fwd * 6.0 - side * 6.0, q3 + fwd * 11.0]), Color(0, 0, 0), 1.5, true)
	# Legend.
	var ly := r.end.y + 6.0
	var lx := r.position.x
	for item in [["altar", Color(0.9, 0.25, 0.2)], ["envoy !", Color(1, 0.85, 0.2)], ["your quest", Color(1, 0.85, 0.2)], ["side quest ?", Color(0.55, 0.85, 1.0)], ["ley spring", Color(0.5, 0.8, 1.0)], ["your build", Color(0.95, 0.75, 0.35)], ["tame", Color(0.35, 0.95, 0.4)]]:
		draw_circle(Vector2(lx + 5, ly + 9), 4.0, item[1])
		draw_string(font, Vector2(lx + 14, ly + 14), item[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.8, 0.8, 0.78))
		lx += 110.0


func _diamond(c: Vector2, s: float, col: Color) -> void:
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s), c + Vector2(s, 0), c + Vector2(0, s), c + Vector2(-s, 0)]), col)
	draw_polyline(PackedVector2Array([c + Vector2(0, -s), c + Vector2(s, 0), c + Vector2(0, s), c + Vector2(-s, 0), c + Vector2(0, -s)]), Color(0, 0, 0, 0.8), 1.5)
