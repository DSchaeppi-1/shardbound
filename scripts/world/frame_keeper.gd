extends Node
## Keeps the game smooth on whatever computer it runs on. With "Automatic" on
## (Settings, F2) it watches the frame rate and eases the graphics a step when
## it stays low; it never steps back up by itself, so it can't see-saw. The test
## in the settings tries every step where you stand and picks the best that
## holds 60. Steps: [quality 0..3, share of the resolution the world is drawn at].

const STEPS := [[3, 1.0], [2, 1.0], [1, 1.0], [1, 0.8], [0, 0.8], [0, 0.62]]
const NAMES := ["Ultra", "High", "Medium", "Medium, softer picture", "Low, softer picture", "Lowest"]
const LOW := 42.0                 # frames a second that count as too few
const GOAL := 58.0
const WATCH := 5.0                # seconds of it before anything changes
const SETTLE := 12.0              # after starting, loading or a change

var step := 0
var active := false               # not in tests, tools or without a screen
var testing := false
var results: Array = []           # of the last test: [frames a second, slowest 1%]
var _slow := 0.0
var _wait := SETTLE
var _label: Label


func _ready() -> void:
	add_to_group("frame_keeper")
	process_mode = Node.PROCESS_MODE_ALWAYS
	active = DisplayServer.get_name() != "headless"
	for a: String in ["--smoke", "--gear", "--shots", "--bench"]:
		active = active and a not in OS.get_cmdline_user_args()
	step = int(Settings.get_value("graphics_step"))
	var layer := CanvasLayer.new()
	layer.layer = 30
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(12, 4)
	_label.add_theme_font_size_override("font_size", 14)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 5)
	layer.add_child(_label)
	show_rate(bool(Settings.get_value("show_fps")))


func show_rate(on: bool) -> void:
	_label.visible = on


## Use a step of the ladder and remember it.
func use(s: int, keep := true) -> void:
	step = clampi(s, 0, STEPS.size() - 1)
	Settings.values["quality"] = STEPS[step][0]
	Settings.values["render_scale"] = STEPS[step][1]
	Settings.values["graphics_step"] = step
	Settings.apply()
	if keep:
		Settings.save_settings()
	_slow = 0.0
	_wait = SETTLE


func _process(dt: float) -> void:
	if _label.visible:
		_label.text = "%d fps  %.1f ms  %s" % [Engine.get_frames_per_second(), 1000.0 / maxf(1.0, Engine.get_frames_per_second()), NAMES[step] if bool(Settings.get_value("auto_quality")) else ""]
	if active and not testing and bool(Settings.get_value("auto_quality")):
		watch(dt, get_tree().paused)


## One frame of watching; true when it eased the graphics.
func watch(dt: float, paused := false) -> bool:
	if paused or dt > 0.5:                 # menus, and the hiccup of a loading world
		_slow = maxf(0.0, _slow - dt)
		return false
	if _wait > 0.0:
		_wait -= dt
		return false
	_slow = _slow + dt if dt > 1.0 / LOW else maxf(0.0, _slow - dt * 2.0)
	if _slow < WATCH or step >= STEPS.size() - 1:
		return false
	use(step + 1)
	Events.say("Eased the graphics to keep things smooth: %s (Settings, F2)" % NAMES[step])
	return true


## Turn once round on the spot at every step, from the finest down, and stay on
## the first that holds the goal. done.call(text) when finished.
func test(done: Callable) -> void:
	if testing:
		return
	testing = true
	results = []
	var was_sync := DisplayServer.window_get_vsync_mode()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var cap := Engine.max_fps
	Engine.max_fps = 0
	var p := get_tree().get_first_node_in_group("player")
	var yaw: float = p._yaw if p else 0.0
	var best := STEPS.size() - 1
	for s in STEPS.size():
		use(s, false)
		var since := Time.get_ticks_msec()
		for i in 20:                       # let the picture settle, but not for ever
			await get_tree().process_frame
			if Time.get_ticks_msec() - since > 1000:
				break
		var times: Array = []
		var t := 0.0
		while t < 3.0:
			var t0 := Time.get_ticks_usec()
			if p:
				p._yaw = yaw + TAU * t / 3.0
			await get_tree().process_frame
			var d := (Time.get_ticks_usec() - t0) / 1e6
			t += d
			times.append(d)
		results.append(rate(times))
		if float(results[-1][0]) >= GOAL:
			best = s
			break
	if p:
		p._yaw = yaw
	Engine.max_fps = cap
	DisplayServer.window_set_vsync_mode(was_sync)
	use(best)
	testing = false
	done.call(report())


## [average frames a second, frames a second in the slowest 1%]
static func rate(times: Array) -> Array:
	if times.is_empty():
		return [0.0, 0.0]
	var sorted := times.duplicate()
	sorted.sort()
	sorted.reverse()
	var sum := 0.0
	for d: float in times:
		sum += d
	var n := maxi(1, times.size() / 100)
	var worst := 0.0
	for i in n:
		worst += float(sorted[i])
	return [times.size() / maxf(sum, 1e-6), n / maxf(worst, 1e-6)]


func report() -> String:
	var lines: Array = []
	for i in results.size():
		lines.append("%s: %.0f frames a second, %.0f at the slowest" % [NAMES[i], results[i][0], results[i][1]])
	lines.append("Now set to: %s" % NAMES[step])
	return "\n".join(lines)
