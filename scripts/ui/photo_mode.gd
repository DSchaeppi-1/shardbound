extends CanvasLayer
## Photo mode (P): the world freezes (single player), the HUD hides and a free
## camera takes over. WASD / Space / Ctrl fly (Shift = faster), hold the right
## mouse button to look, sliders set depth of field, exposure and the time of
## day. Enter / F12 saves a PNG (without the panel) to user://photos/.
## P or Esc returns to the game exactly as it was (time of day restored).

const FLY_SPEED := 6.0
const LEASH := 40.0               # metres from the player (chunks stay loaded)

var active := false
var cam: Camera3D
var photos_saved := 0
var last_path := ""
var _prev_cam: Camera3D
var _was_paused := false
var _tod0 := 0.0
var _yaw := 0.0
var _pitch := 0.0
var _looking := false
var _anchor := Vector3.ZERO
var panel: PanelContainer
var _sliders: Dictionary = {}
var _held_player: Node3D = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 60
	_build_panel()


func _main() -> Node:
	return get_tree().current_scene


func _hud() -> Node:
	return get_tree().get_first_node_in_group("hud")


func toggle() -> void:
	if active:
		exit()
	else:
		enter()


func enter() -> bool:
	var hud := _hud()
	if active or hud == null or (hud.title_screen and hud.title_screen.visible) or hud.paused() or hud.panel.visible:
		return false
	_prev_cam = get_viewport().get_camera_3d()
	if _prev_cam == null:
		return false
	active = true
	var main := _main()
	cam = Camera3D.new()
	cam.name = "PhotoCamera"
	cam.fov = _prev_cam.fov
	cam.far = _prev_cam.far
	cam.environment = _prev_cam.environment
	var attr := CameraAttributesPractical.new()
	cam.attributes = attr
	main.add_child(cam)
	cam.global_transform = _prev_cam.global_transform
	cam.current = true
	var e := cam.global_transform.basis.get_euler()
	_pitch = e.x
	_yaw = e.y
	var pl := get_tree().get_first_node_in_group("player") as Node3D
	_anchor = pl.global_position if pl else cam.global_position
	_tod0 = float(main.get("time_of_day")) if main.get("time_of_day") != null else 0.0
	_sliders["time"].set_value_no_signal(_tod0)
	_sliders["fov"].set_value_no_signal(_prev_cam.fov)
	hud.visible = false
	_was_paused = get_tree().paused
	var online: bool = main.get("coop") != null and main.coop.online()
	get_tree().paused = not online
	if online and pl:
		pl.process_mode = Node.PROCESS_MODE_DISABLED   # co-op keeps running: just hold the walker still
		_held_player = pl
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	panel.visible = true
	_apply()
	return true


func exit() -> void:
	if not active:
		return
	active = false
	panel.visible = false
	var main := _main()
	if main.get("time_of_day") != null:
		main.time_of_day = _tod0
		if main.has_method("_update_sun"):
			main._update_sun()
	if is_instance_valid(_prev_cam):
		_prev_cam.current = true
	if is_instance_valid(cam):
		cam.queue_free()
	cam = null
	var hud := _hud()
	if hud:
		hud.visible = true
	get_tree().paused = _was_paused
	if is_instance_valid(_held_player):
		_held_player.process_mode = Node.PROCESS_MODE_INHERIT
	_held_player = null
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(dt: float) -> void:
	if not active or cam == null:
		return
	var v := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var up := (1.0 if Input.is_action_pressed("jump") else 0.0) - (1.0 if Input.is_action_pressed("descend") else 0.0)
	var speed := FLY_SPEED * (3.0 if Input.is_action_pressed("sprint") else 1.0)
	var b := Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
	var pos := cam.global_position + (b * Vector3(v.x, 0.0, v.y) + Vector3.UP * up) * speed * dt
	var off := pos - _anchor
	if off.length() > LEASH:
		pos = _anchor + off.normalized() * LEASH
	pos.y = maxf(pos.y, GameData.height(pos.x, pos.z) + 0.3)
	cam.global_transform = Transform3D(b, pos)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_P:
		toggle()
		get_viewport().set_input_as_handled()
		return
	if not active:
		return
	if event.is_action_pressed("pause"):
		exit()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and (event.physical_keycode == KEY_ENTER or event.physical_keycode == KEY_F12):
		save_photo()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		_looking = event.pressed
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _looking else Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseMotion and _looking:
		_yaw -= event.relative.x * 0.003
		_pitch = clampf(_pitch - event.relative.y * 0.003, -1.45, 1.45)


## Grab the frame without the panel; returns the saved path ("" on failure).
func save_photo() -> String:
	if not active:
		return ""
	panel.visible = false
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	panel.visible = active
	DirAccess.make_dir_recursive_absolute("user://photos")
	var path := "user://photos/shard_%s.png" % Time.get_datetime_string_from_system().replace(":", "-")
	if FileAccess.file_exists(path):
		path = path.trim_suffix(".png") + "_%d.png" % photos_saved
	if img == null or img.save_png(path) != OK:
		return ""
	photos_saved += 1
	last_path = path
	Events.say("Photo saved: %s" % ProjectSettings.globalize_path(path))
	return path


func _apply() -> void:
	if cam == null:
		return
	var attr := cam.attributes as CameraAttributesPractical
	var focus: float = _sliders["focus"].value
	attr.dof_blur_far_enabled = focus > 0.5
	attr.dof_blur_far_distance = focus
	attr.dof_blur_far_transition = maxf(2.0, focus * 0.6)
	attr.dof_blur_near_enabled = focus > 0.5 and focus < 20.0
	attr.dof_blur_near_distance = focus * 0.35
	attr.dof_blur_near_transition = maxf(0.5, focus * 0.25)
	attr.dof_blur_amount = _sliders["blur"].value
	attr.exposure_multiplier = _sliders["exposure"].value
	cam.fov = _sliders["fov"].value
	var main := _main()
	if main.get("time_of_day") != null:
		main.time_of_day = float(_sliders["time"].value)
		if main.has_method("_update_sun"):
			main._update_sun()


func _build_panel() -> void:
	panel = PanelContainer.new()
	panel.name = "PhotoPanel"
	panel.theme = preload("res://scripts/ui/ui_theme.gd").build()
	panel.position = Vector2(16, 16)
	panel.visible = false
	add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	panel.add_child(col)
	var title := Label.new()
	title.text = "PHOTO MODE"
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(1, 0.88, 0.5))
	col.add_child(title)
	for spec in [["focus", "Focus distance", 0.0, 80.0, 0.0], ["blur", "Blur", 0.0, 0.3, 0.1], ["exposure", "Exposure", 0.3, 2.5, 1.0], ["fov", "Field of view", 25.0, 100.0, 70.0], ["time", "Time of day", 0.0, 1.0, 0.3]]:
		var row := HBoxContainer.new()
		var l := Label.new()
		l.text = spec[1]
		l.custom_minimum_size = Vector2(130, 0)
		row.add_child(l)
		var s := HSlider.new()
		s.min_value = spec[2]
		s.max_value = spec[3]
		s.step = 0.0
		s.value = spec[4]
		s.custom_minimum_size = Vector2(200, 18)
		s.value_changed.connect(func(_v: float) -> void: _apply())
		row.add_child(s)
		col.add_child(row)
		_sliders[spec[0]] = s
	var hint := Label.new()
	hint.text = "WASD / Space / Ctrl fly, Shift faster, hold RMB to look\nEnter or F12: save photo    P / Esc: back"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.75, 0.75, 0.72))
	col.add_child(hint)
