extends Node
## Base of a playtest bot: how it presses keys, moves, clicks menus, reads and
## writes the shared chat board, and notices that something is wrong.
## Goals (what a bot actually does) live in bot.gd.
##
## Honesty rule: whenever a bot skips real play (teleport, granted items, extra
## damage, spawned creature) it goes through assist() so the report says so.

const ErrorTrap := preload("res://tests/playtest/error_trap.gd")

var main: Node:                      # current scene (changes after quit-to-title)
	get:
		return get_tree().current_scene
var bot: Dictionary = {}             # entry from bots.json
var bot_name := "Bot"
var run_id := 1
var clock: Node = null              # clock.gd: stamps posts with in-game time
var run_dir := ""
var board_path := ""
var rng := RandomNumberGenerator.new()

var goal_name := "boot"
var frame := 0                       # physics frames since the bot started
var goal_deadline := 0               # frame by which the current goal must end
var goal_gen := 0                    # bumps when a goal is abandoned
var assists: Dictionary = {}         # what -> times
var knowledge: Dictionary = {"resources": {}, "stuck": [], "food": {}, "bugs": {}, "goals": {}}
var _trap: Logger = null
var _out: FileAccess = null
var _bug_sigs: Dictionary = {}       # sig -> times seen by this bot
var _board_offset := 0
var _held: Dictionary = {}           # action -> true
var _grace := 0                      # frames to skip position checks after a teleport / load
var _air_frames := 0
var _below_frames := 0
var _bad_creatures: Dictionary = {}  # instance id -> frames
var _inbox: Array = []               # other bots' posts read this run
var clicks_real := 0
const TPS := 30                     # physics ticks per game second (set in launch.gd)
var clicks_forced := 0


func setup(cfg: Dictionary, run: int, dir: String, board: String) -> void:
	bot = cfg
	bot_name = str(cfg["name"])
	run_id = run
	run_dir = dir
	board_path = board
	rng.seed = hash("%s-%d" % [bot_name, run])
	process_mode = Node.PROCESS_MODE_ALWAYS
	name = "PlaytestBot"

	_out = FileAccess.open(run_dir.path_join(bot_name.to_lower() + ".jsonl"), FileAccess.WRITE)
	_trap = ErrorTrap.new()
	OS.add_logger(_trap)


func _ready() -> void:
	# The headless window is 64x64 by default; real mouse clicks need the game's size.
	get_window().size = Vector2i(1600, 900)


func _exit_tree() -> void:
	if _trap:
		OS.remove_logger(_trap)


func _physics_process(_dt: float) -> void:
	frame += 1
	if _trap:
		var errs: Array = _trap.drain()
		# The engine often logs its own line beside the script error it causes: keep one.
		var scripted := errs.filter(func(e): return int(e["type"]) == 2).map(func(e): return _where(e))
		for e: Dictionary in errs:
			if int(e["type"]) == 0 and scripted.has(_where(e)):
				continue
			_engine_error(e)
	if _grace > 0:
		_grace -= 1
	elif frame % 15 == 0:
		_check_invariants()
	if frame % (10 * TPS) == 0:
		read_board()
		emit_line({"type": "heartbeat", "goal": goal_name, "frame": frame, "pos": pos_arr(player().global_position) if player() else [], "perf": [Time.get_ticks_msec(),
			Performance.get_monitor(Performance.TIME_PROCESS), Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS),
			Performance.get_monitor(Performance.OBJECT_NODE_COUNT), get_tree().get_nodes_in_group("creature").size()]})


# ------------------------------------------------------------------ the board

func emit_line(d: Dictionary) -> void:
	if _out == null:
		return
	d["bot"] = bot_name
	d["run"] = run_id
	d["t"] = int(Time.get_unix_time_from_system())
	if clock:
		d["at"] = clock.stamp()          # how long this tester has been in the world
	_out.store_line(JSON.stringify(d))
	_out.flush()


## Say something on the shared chat board. data is what other bots act on.
func say(text: String, type: String = "chat", data: Dictionary = {}) -> void:
	emit_line({"type": type, "text": text, "data": data, "goal": goal_name})
	print("[%s] %s: %s" % [type, bot_name, text])


## Read everything new on the board and remember what is useful.
func read_board() -> void:
	if not FileAccess.file_exists(board_path):
		return
	var f := FileAccess.open(board_path, FileAccess.READ)
	if f == null:
		return
	if f.get_length() < _board_offset:
		_board_offset = 0
	f.seek(_board_offset)
	while f.get_position() < f.get_length():
		var start := f.get_position()
		var line := f.get_line()
		if f.eof_reached() and not line.ends_with("}"):
			f.seek(start)          # half-written line: read it next time
			break
		_board_offset = f.get_position()
		var d = JSON.parse_string(line) if line.begins_with("{") else null
		if d is Dictionary:
			_learn(d)


func _learn(d: Dictionary) -> void:
	if str(d.get("bot", "")) == bot_name and int(d.get("run", 0)) == run_id:
		return
	_inbox.append(d)
	var data: Dictionary = d.get("data", {}) if d.get("data") is Dictionary else {}
	match str(d.get("type", "")):
		"plan":   # what this bot's brain asked for after an earlier run
			if str(d.get("bot", "")) == bot_name and int(d.get("run", 0)) < run_id:
				knowledge["plan"] = str(data.get("goal", ""))
		"tip":
			if data.has("resource"):
				var spots: Array = knowledge["resources"].get(data["resource"], [])
				if spots.size() < 40:
					spots.append(data["pos"])
				knowledge["resources"][data["resource"]] = spots
			if data.has("species"):
				knowledge["food"][data["species"]] = data["food"]
		"warn":
			if data.has("stuck"):
				knowledge["stuck"].append(data["stuck"])
		"bug":
			if data.has("sig"):
				knowledge["bugs"][data["sig"]] = data
		"result":
			if data.has("goal"):
				var g: Dictionary = knowledge["goals"].get(data["goal"], {"pass": 0, "fail": 0})
				var k := "pass" if data.get("outcome", "") == "pass" else "fail"
				g[k] = int(g[k]) + 1
				knowledge["goals"][data["goal"]] = g


# ------------------------------------------------------------------ bugs

## File a bug. Same signature twice in one bot just counts up (reported at end).
## severity: crash | high | medium | low
func bug(severity: String, title: String, detail: String = "", sig: String = "") -> void:
	if sig == "":
		sig = title
	sig = sig.md5_text().substr(0, 10)
	if _bug_sigs.has(sig):
		_bug_sigs[sig] += 1
		return
	_bug_sigs[sig] = 1
	var p := player()
	var where := pos_arr(p.global_position) if p else []
	var known: bool = knowledge["bugs"].has(sig)
	emit_line({"type": "bug", "goal": goal_name, "text": ("I can reproduce this too: " if known else "Found a bug: ") + title,
		"data": {"sig": sig, "severity": severity, "title": title, "detail": detail, "pos": where, "frame": frame, "goal": goal_name}})
	print("[BUG %s] %s: %s" % [severity, bot_name, title])


## The first line of game code (not harness code) involved in an error.
func _where(e: Dictionary) -> String:
	for t in e["trace"]:
		if str(t).begins_with("res://") and not str(t).begins_with("res://tests/"):
			return str(t)
	return "%s:%d" % [e["file"], e["line"]]


func _engine_error(e: Dictionary) -> void:
	var msg: String = e["rationale"] if e["rationale"] != "" else e["code"]
	var file: String = e["file"]
	var trace: Array = e["trace"]
	var game_frames: Array = trace.filter(func(t): return str(t).begins_with("res://") and not str(t).begins_with("res://tests/"))
	if file.begins_with("res://tests/playtest") or (game_frames.is_empty() and not trace.is_empty() and str(trace[0]).begins_with("res://tests/playtest")):
		emit_line({"type": "harness_error", "goal": goal_name, "text": "%s (%s:%d)" % [msg, file, e["line"]], "data": {"trace": trace}})
		print("[HARNESS] %s: %s %s:%d" % [bot_name, msg, file, e["line"]])
		return
	var kind := int(e["type"])   # 0 error, 1 warning, 2 script, 3 shader
	if kind == 1:
		return
	var where := _where(e)
	var norm := RegEx.create_from_string("[0-9]+").sub(msg, "#", true)
	bug("high" if kind == 2 else "medium",
		"%s: %s (%s)" % ["Script error" if kind == 2 else "Engine error", msg.substr(0, 160), where.replace("res://", "")],
		"%s\n%s" % [msg, "\n".join(PackedStringArray(trace))],
		"err|" + norm + "|" + where)


# ------------------------------------------------------------------ invariants

func _check_invariants() -> void:
	var p := player()
	if p == null or not is_instance_valid(p) or not p.is_inside_tree():
		return
	var pos := p.global_position
	if not (is_finite(pos.x) and is_finite(pos.y) and is_finite(pos.z)):
		bug("high", "Player position became NaN/infinite", str(pos))
		return
	var indoors: bool = p.in_room or p.in_undercroft
	if not indoors:
		# Lowest ground within 2 m: the terrain mesh slopes across sharp banks.
		var gy := GameData.height(pos.x, pos.z)
		for off: Vector2 in [Vector2(2, 0), Vector2(-2, 0), Vector2(0, 2), Vector2(0, -2)]:
			gy = minf(gy, GameData.height(pos.x + off.x, pos.z + off.y))
		# Standing on something or swimming is not falling: the height function
		# and the ground mesh differ a little at river banks.
		_below_frames = _below_frames + 15 if pos.y < gy - 2.0 and not p.is_on_floor() and p.in_fluid == "" else 0
		if _below_frames >= TPS:
			bug("high", "Player fell under the terrain", "pos %s, ground %.1f" % [pos, gy])
			_below_frames = 0
		var flying: bool = p.riding != null and is_instance_valid(p.riding) and p.riding.can_fly()
		_air_frames = _air_frames + 15 if (pos.y > gy + 25.0 and not flying and not p.is_on_floor() and p.riding == null) else 0
		if _air_frames >= 10 * TPS:
			bug("medium", "Player hangs in mid-air for 10 s", "pos %s, ground %.1f" % [pos, gy])
			_air_frames = 0
	for v: Array in [["health", GameState.health, -500.0, GameState.max_health + 0.5], ["stamina", GameState.stamina, -0.5, 100.5],
			["food", GameState.food, -0.5, 100.5], ["mana", GameState.mana, -0.5, GameState.max_mana() + 0.5]]:
		var x: float = v[1]
		if not is_finite(x) or x < v[2] or x > v[3]:
			bug("medium", "Stat out of range: %s" % v[0], "%s = %s (allowed %s..%s)" % [v[0], x, v[2], v[3]], "stat|" + str(v[0]))
	for id in GameState.inventory:
		if int(GameState.inventory[id]) < 0:
			bug("high", "Negative item count: %s" % id, str(GameState.inventory[id]), "neg|" + str(id))
		if not GameData.items.has(id):
			bug("medium", "Unknown item id in inventory: %s" % id, "", "item|" + str(id))
	for t in GameState.tames:
		if not is_instance_valid(t):
			bug("medium", "Freed creature left in the tames list", "", "freed-tame")
			break
	var photo: bool = main.get("photo") != null and main.photo.get("active") == true   # pauses on purpose
	var looking: bool = get("eyes") != null and get("eyes").busy   # holds the picture still
	if get_tree().paused and not photo and not looking:
		var hud := get_tree().get_first_node_in_group("hud")
		if hud and not hud.paused():
			bug("high", "Game is paused but no pause menu is visible (softlock)")
	if frame % 120 == 0:
		_check_creatures()


func _check_creatures() -> void:
	var p := player()
	for n in get_tree().get_nodes_in_group("creature"):
		var c := n as Creature
		if c == null or not c.is_inside_tree():
			continue
		var pos := c.global_position
		if not (is_finite(pos.x) and is_finite(pos.y) and is_finite(pos.z)):
			bug("high", "Creature position became NaN/infinite: %s" % c.species_id, "", "nan|" + c.species_id)
			continue
		var wrong := ""
		if pos.distance_to(p.global_position) < 90.0 and not p.in_undercroft:
			if pos.y < GameData.height(pos.x, pos.z) - 3.0:
				wrong = "under the terrain"
			elif c.hp <= 0.0 and c.state != Creature.State.DEAD:
				wrong = "at 0 health but not dead"
		var id := c.get_instance_id()
		if wrong == "":
			_bad_creatures.erase(id)
		else:
			_bad_creatures[id] = int(_bad_creatures.get(id, 0)) + 1
			if _bad_creatures[id] == 3:
				bug("medium", "Creature %s: %s" % [wrong, c.species_id], "pos %s" % pos, "creature|%s|%s" % [wrong, c.species_id])


# ------------------------------------------------------------------ time

func player() -> Player:
	var p = main.get("player") if main != null and is_instance_valid(main) else null
	return p if p != null and is_instance_valid(p) else null


func hud() -> CanvasLayer:
	return main.hud


func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Game seconds (the harness runs with a fixed 60 fps step).
func secs(s: float) -> void:
	await frames(int(s * TPS))


## True once the current goal is out of time; every loop checks this.
func expired() -> bool:
	return frame >= goal_deadline


func wait_until(cond: Callable, max_secs: float) -> bool:
	var end := frame + int(max_secs * TPS)
	while frame < end:
		if cond.call():
			return true
		await get_tree().physics_frame
	return cond.call()


# ------------------------------------------------------------------ input

## The same events a keyboard / mouse would produce, through the input map.
func _event(action: String, pressed: bool) -> void:
	var binds := InputMap.action_get_events(action)
	var ev: InputEvent = null
	for b in binds:
		if b is InputEventKey or b is InputEventMouseButton:
			ev = b.duplicate()
			break
	if ev == null:
		bug("medium", "Action has no key or mouse binding: %s" % action)
		return
	if ev is InputEventMouseButton:
		var size := get_viewport().get_visible_rect().size
		ev.position = size * 0.5
		ev.global_position = size * 0.5
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func press(action: String) -> void:
	if not _held.has(action):
		_held[action] = true
		_event(action, true)


func release(action: String) -> void:
	if _held.has(action):
		_held.erase(action)
		_event(action, false)


func release_all() -> void:
	for a in _held.keys():
		release(a)


func tap(action: String) -> void:
	_event(action, true)
	await beat(2)
	_event(action, false)
	await beat(1)


## Wait until the game has drawn (processed) n more frames, at least 3 ticks.
func beat(n: int) -> void:
	for i in n:
		await get_tree().process_frame
		await get_tree().physics_frame
	await get_tree().physics_frame


## Click a visible, enabled button by the start of its label. False if absent.
func click(root: Node, label: String) -> bool:
	var b := find_button(root, label)
	if b == null or b.disabled:
		return false
	await press_button(b)
	return true


## A real mouse click on the button, through the GUI, like a player's. Only if
## the click does not arrive (scrolled away, off screen) is the signal sent by hand.
func press_button(b: Button) -> void:
	var scroll := b.get_parent()
	while scroll != null and not (scroll is ScrollContainer):
		scroll = scroll.get_parent()
	if scroll:
		(scroll as ScrollContainer).ensure_control_visible(b)
	await frames(2)
	if not is_instance_valid(b):
		return
	var at := b.get_global_transform_with_canvas() * (b.size * 0.5)
	var hit := [false]
	var mark := func(): hit[0] = true
	b.pressed.connect(mark)
	var move := InputEventMouseMotion.new()
	move.position = at
	move.global_position = at
	Input.parse_input_event(move)
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = at
		ev.global_position = at
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
	await frames(3)
	if hit[0]:
		clicks_real += 1
	elif is_instance_valid(b) and b.is_visible_in_tree() and not b.disabled:
		clicks_forced += 1
		if b.toggle_mode:
			b.button_pressed = not b.button_pressed
		b.pressed.emit()
		await frames(3)
	if is_instance_valid(b) and b.pressed.is_connected(mark):
		b.pressed.disconnect(mark)


func find_button(root: Node, label: String) -> Button:
	for b in buttons(root):
		if b.text.begins_with(label):
			return b
	return null


func buttons(root: Node) -> Array:
	var out: Array = []
	if root == null or not is_instance_valid(root):
		return out
	for n in root.find_children("*", "Button", true, false):
		if (n as Button).is_visible_in_tree():
			out.append(n)
	return out


# ------------------------------------------------------------------ assists

func assist(what: String) -> void:
	assists[what] = int(assists.get(what, 0)) + 1


# ------------------------------------------------------------------ movement

func pos_arr(p: Vector3) -> Array:
	return [snappedf(p.x, 0.1), snappedf(p.y, 0.1), snappedf(p.z, 0.1)]


func ground(x: float, z: float, lift: float = 0.0) -> Vector3:
	return Vector3(x, GameData.height(x, z) + lift, z)


func flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func face(target: Vector3, pitch: float = -0.25) -> void:
	var p := player()
	var d := target - p.global_position
	p._yaw = atan2(-d.x, -d.z)
	p._pitch = pitch


## Far travel: place the player (an assist), then let the world stream in.
func teleport(dest: Vector3) -> void:
	var p := player()
	release_all()
	if p.riding:
		p.dismount()
	_grace = 240
	main.streamer.ensure_loaded(dest)
	p.global_position = ground(dest.x, dest.z, 1.5) if dest.y <= GameData.height(dest.x, dest.z) + 1.5 else dest
	p.velocity = Vector3.ZERO
	assist("teleported")
	await frames(20)


## Walk (really walk) to a point. Far away: teleport to `lead` metres short of
## it first. Returns true when within `stop` metres.
func go(dest: Vector3, stop: float = 2.5, max_secs: float = 45.0, lead: float = 30.0) -> bool:
	var p := player()
	if p == null or p.riding:
		return false
	if flat_dist(p.global_position, dest) > 60.0:
		var back := Vector3(-dest.x, 0, -dest.z)
		back = back.normalized() if back.length() > 1.0 else Vector3.BACK
		await teleport(dest + back * lead)
		p = player()
	var end := frame + int(max_secs * TPS)
	var last := p.global_position
	var check_at := frame + 90
	var stalls := 0
	var path := PackedVector3Array()
	var path_i := 0
	var repath_at := 0
	press("move_forward")
	press("sprint")
	while frame < end and not expired() and flat_dist(p.global_position, dest) > stop:
		if frame >= repath_at:
			repath_at = frame + 120
			path = main.nav.path(p.global_position, dest) if main.nav.ready_once else PackedVector3Array()
			path_i = 1
		var wp := dest
		while path_i < path.size() and flat_dist(path[path_i], p.global_position) < 1.2:
			path_i += 1
		if path_i < path.size() and path[path.size() - 1].distance_to(dest) < stop + 6.0:
			wp = path[path_i]
		face(wp)
		if flat_dist(p.global_position, dest) < 8.0:
			release("sprint")
		await get_tree().physics_frame
		p = player()
		if p == null:
			return false
		if frame >= check_at:
			check_at = frame + 90
			if flat_dist(p.global_position, last) < 0.7:
				stalls += 1
				# Hop, then sidestep round whatever it is.
				await tap("jump")
				var side := "move_left" if stalls % 2 == 0 else "move_right"
				release("move_forward")
				press(side)
				await secs(0.6 + stalls * 0.2)
				release(side)
				press("move_forward")
				if stalls >= 4:
					break
			last = p.global_position
	release_all()
	var ok := p != null and flat_dist(p.global_position, dest) <= stop
	if not ok and stalls >= 4:
		if await is_trapped():
			bug("high", "Player is trapped and cannot move in any direction",
				"at %s while walking to %s" % [p.global_position, dest], "trapped|%d|%d" % [int(p.global_position.x / 8), int(p.global_position.z / 8)])
		say("I got blocked at (%d, %d) on the way to (%d, %d)." % [p.global_position.x, p.global_position.z, dest.x, dest.z],
			"warn", {"stuck": pos_arr(p.global_position)})
		await teleport(dest)
		ok = flat_dist(player().global_position, dest) <= stop + 3.0
	return ok


func is_trapped() -> bool:
	var p := player()
	for i in 8:
		var a := i * TAU / 8.0
		var from := p.global_position
		face(from + Vector3(sin(a), 0, cos(a)) * 5.0)
		press("move_forward")
		await tap("jump")
		await secs(0.8)
		release("move_forward")
		if flat_dist(p.global_position, from) > 1.0:
			return false
	return true


## Walk up to an interactable and make sure E would act on it.
func approach(node: Node3D, reach: float = 3.0) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	var p := player()
	for attempt in 4:
		var from := node.global_position
		var dir := p.global_position - from
		dir.y = 0.0
		if attempt > 0 or dir.length() < 0.2:
			var a := attempt * TAU / 4.0 + 0.3
			dir = Vector3(sin(a), 0, cos(a))
		var spot := from + dir.normalized() * reach
		await go(spot, 1.0, 20.0, 12.0)
		p = player()
		if p == null or not is_instance_valid(node):
			return false
		face(node.global_position)
		await frames(4)
		if not is_instance_valid(node):
			return false
		if p.interact_target() == node:
			return true
	return false
