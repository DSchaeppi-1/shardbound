extends Node
## A tester's eyes. With a screen (not --headless) the world is drawn only for
## the moment of a look, so looking costs little. Each look saves a picture to
## <run>/shots/<tester>/ with a line in shots.jsonl, and checks it for what can be
## told without judgement: a blank screen, missing textures, HUD text on top of
## other HUD, and not being able to see your own character.

const MAX_SHOTS := 60
const EVERY := 1200.0              # game seconds between looks at nothing in particular
const SIZE := Vector2i(1280, 720)
const BOXES := ["log_box", "minimap", "compass", "prompt_box", "boss_box"]

var bot: Node
var dir := ""
var count := 0
var busy := false
var _next := 0.0
var _clock := 0.0
var _areas := 0
var _deaths := 0
var _queued: Array = []            # [when, reason]
var _visited: Dictionary = {}      # area -> looked at its title already


static func can_see() -> bool:
	return DisplayServer.get_name() != "headless"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	dir = bot.run_dir.path_join("shots").path_join(str(bot.bot_name).to_lower())
	DirAccess.make_dir_recursive_absolute(dir)
	while FileAccess.file_exists(dir.path_join("%03d.png" % count)):   # carried on after a crash
		count += 1
	RenderingServer.render_loop_enabled = false


func _physics_process(dt: float) -> void:
	_clock += dt
	if bot.player() == null or bot.main.hud.title_screen != null or bot.main.hud.loading_visible():
		return
	var keeper := get_tree().get_first_node_in_group("frame_keeper")
	if keeper:
		keeper.active = false       # judge the picture the game means to show
	var hud: CanvasLayer = bot.hud()
	if hud.area_title.announced != _areas:
		_areas = hud.area_title.announced
		var here: String = str(hud.area_title.shown_area)
		if not _visited.has(here):            # a look is slow without a graphics card
			_visited[here] = true
			_queued.append([_clock + 0.8, "area"])
	var deaths := int(bot.clock.rec.get("deaths", 0)) if bot.clock else 0
	if deaths > _deaths:
		if deaths <= 2:
			_queued.append([_clock + 1.0, "respawn"])
		_deaths = deaths
	if _clock >= _next:
		_next = _clock + EVERY
		_queued.append([_clock + 2.0, "walkabout"])
	if not busy and not _queued.is_empty() and _clock >= float(_queued[0][0]):
		look(str(_queued.pop_front()[1]))


## Draw the screen, keep the picture, check it. Await to know it is done.
func look(reason: String) -> void:
	while busy:
		await get_tree().physics_frame
	if count >= MAX_SHOTS:
		return
	busy = true
	var began := Time.get_ticks_msec()
	var froze := not get_tree().paused
	get_tree().paused = true       # a still picture: nothing moves between the two frames
	var img := await _draw()
	var hud: CanvasLayer = bot.hud()
	var seen: Array = _check(img, hud)
	var p: Player = bot.player()
	if p != null and not hud.busy() and p.riding == null and p.model.is_visible_in_tree():
		var shown := await _walker_shown(img, p)
		if shown >= 0.0 and shown < 0.12:
			seen.append(["visual-hidden-walker", "I can't see my own character: something is between it and the camera"])
	RenderingServer.render_loop_enabled = false
	if froze:
		get_tree().paused = false
	var file := dir.path_join("%03d.png" % count)
	img.resize(SIZE.x, SIZE.y)
	img.save_png(file)
	count += 1
	var area := str(hud.area_title.name_label.text)
	var short := "shots/%s/%s" % [str(bot.bot_name).to_lower(), file.get_file()]
	var log := FileAccess.open(dir.path_join("shots.jsonl"), FileAccess.READ_WRITE if FileAccess.file_exists(dir.path_join("shots.jsonl")) else FileAccess.WRITE)
	log.seek_end()
	log.store_line(JSON.stringify({"file": file.get_file(), "reason": reason, "at": bot.clock.stamp() if bot.clock else "",
		"area": area, "goal": bot.goal_name, "pos": bot.pos_arr(bot.player().global_position) if bot.player() else [], "seconds": snappedf((Time.get_ticks_msec() - began) / 1000.0, 0.1), "hour": snappedf(fposmod(bot.main.time_of_day, 1.0) * 24.0, 0.1), "seen": seen.map(func(s): return s[1])}))
	for s: Array in seen:
		bot.bug("low", s[1], "picture %s, near %s during '%s'" % [short, area, bot.goal_name], s[0])
	busy = false


func _draw() -> Image:
	RenderingServer.render_loop_enabled = true
	for i in 2:                    # so shadows and particles have caught up
		await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


func _check(img: Image, hud: CanvasLayer) -> Array:
	var out: Array = []
	var small := img.duplicate() as Image
	small.resize(64, 36, Image.INTERPOLATE_BILINEAR)
	var sum := 0.0
	var squares := 0.0
	var magenta := 0
	for y in 36:
		for x in 64:
			var c := small.get_pixel(x, y)
			var l := c.get_luminance()
			sum += l
			squares += l * l
			if c.r > 0.9 and c.g < 0.1 and c.b > 0.9:
				magenta += 1
	var mean := sum / 2304.0
	if sqrt(maxf(0.0, squares / 2304.0 - mean * mean)) < 0.012:
		out.append(["visual-flat", "The screen is one flat colour"])
	if magenta > 46:
		out.append(["visual-magenta", "Bright pink patches on screen: a texture or shader is missing"])
	if not hud.busy():
		out.append_array(_overlaps(hud))
	return out


## HUD words drawn on top of other HUD.
func _overlaps(hud: CanvasLayer) -> Array:
	var things: Array = []          # [name, Rect2]
	for n: String in BOXES:
		var c = hud.get(n)
		if c == null or not (c as Control).is_visible_in_tree():
			continue
		if n == "log_box":
			for l in (c as Control).get_children():
				if l is Label and (l as Label).modulate.a > 0.5:
					things.append(["the message log", _text_rect(l)])
		else:
			things.append([{"minimap": "the minimap", "compass": "the compass", "prompt_box": "the action prompt", "boss_box": "the boss bar"}[n], (c as Control).get_global_rect()])
	var layout = hud.get("layout")
	if layout:
		for pair: Array in [["the health bars", layout.vitals], ["the hotbar", layout.hotbar_row]]:
			if pair[1] != null and (pair[1] as Control).is_visible_in_tree():
				things.append([pair[0], (pair[1] as Control).get_global_rect()])
	if hud.area_title.modulate.a > 0.5:
		for l in [hud.area_title.name_label, hud.area_title.theme_label, hud.area_title.level_label]:
			if l.visible:
				things.append(["the area title", _text_rect(l)])
	var out: Array = []
	var told := {}
	for i in things.size():
		for j in range(i + 1, things.size()):
			var a: String = things[i][0]
			var b: String = things[j][0]
			var hit: Rect2 = (things[i][1] as Rect2).intersection(things[j][1])
			if a != b and hit.get_area() > 600.0 and not told.has(a + b):
				told[a + b] = true
				out.append(["visual-overlap-%s-%s" % [a, b], "On screen, %s is drawn over %s" % [a, b]])
	return out


## Where a label's words are, not its whole (often much wider) box.
func _text_rect(l: Label) -> Rect2:
	var box := l.get_global_rect()
	var wrap := l.autowrap_mode != TextServer.AUTOWRAP_OFF
	var s := l.get_theme_font("font").get_multiline_string_size(l.text, l.horizontal_alignment, box.size.x if wrap else -1.0, l.get_theme_font_size("font_size"))
	var x := box.position.x
	if l.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER:
		x += (box.size.x - s.x) * 0.5
	elif l.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT:
		x += box.size.x - s.x
	return Rect2(Vector2(x, box.position.y), s)


## How much of the space the walker should fill changes when it is taken away
## (0 = it cannot be seen at all). -1 when it is not on screen to judge.
func _walker_shown(with_it: Image, p: Player) -> float:
	var cam: Camera3D = p.camera
	var feet: Vector3 = p.global_position
	var head: Vector3 = feet + Vector3.UP * 1.75
	if cam != get_viewport().get_camera_3d() or cam.is_position_behind(head):
		return -1.0
	var scale := Vector2(with_it.get_size()) / get_viewport().get_visible_rect().size
	var top := cam.unproject_position(head) * scale
	var bottom := cam.unproject_position(feet) * scale
	var h := bottom.y - top.y
	if h < 40.0 or h > with_it.get_height():
		return -1.0
	var r := Rect2i(Rect2(top.x - h * 0.16, top.y, h * 0.32, h)).intersection(Rect2i(Vector2i.ZERO, with_it.get_size()))
	if r.get_area() < 400:
		return -1.0
	p.model.visible = false
	var without := await _draw()
	p.model.visible = true
	var changed := 0
	var total := 0
	for y in range(r.position.y, r.end.y, 2):
		for x in range(r.position.x, r.end.x, 2):
			var a := with_it.get_pixel(x, y)
			var b := without.get_pixel(x, y)
			total += 1
			if absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > 0.06:
				changed += 1
	return float(changed) / float(total)
