extends Node
## M18: the first time you enter a district, a short fly-over - the camera
## sweeps down from high over the district toward the walker while the guild's
## name card shows. Any key / button skips it. Remembered in
## GameState.districts_seen (saved), so it plays once per district.

const TIME := 6.0

var main: Node
var cam: Camera3D
var active := false
var played := 0                 # tests
var _t := 0.0
var _g: Dictionary = {}
var _from_yaw := 0.0
var _focus := Vector3.ZERO
var bars: CanvasLayer = null
var _hidden: Array = []          # HUD pieces hidden during the fly-over


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Events.district_entered.connect(_on_district)


func _on_district(g: Dictionary) -> void:
	if g.is_empty() or g.get("wild", false) or main == null or main.get("smoke") or main.player == null:
		return     # M24: the wilds have no guild fly-over
	if GameState.districts_seen.has(str(g["id"])):
		return
	var pl: Node = main.player
	if pl.get("riding") or pl.get("in_undercroft") or (main.has_method("combat_intensity") and float(main.combat_intensity()) > 0.3):
		return
	play(g)


func play(g: Dictionary) -> void:
	if active or main == null or main.player == null:
		return
	GameState.districts_seen.append(str(g["id"]))
	_g = g
	active = true
	played += 1
	_t = 0.0
	var pl: Node3D = main.player
	var c: Vector3 = GameData.town_centre(GameData.guilds.find(g))
	var to := c - pl.global_position
	to.y = 0.0
	_focus = pl.global_position + to.normalized() * minf(40.0, to.length())
	_from_yaw = atan2(to.x, to.z) + PI     # start behind the walker, looking into the district
	pl.set_physics_process(false)
	if cam == null:
		cam = Camera3D.new()
		cam.name = "DistrictIntroCam"
		cam.fov = 62.0
		cam.far = 3000.0
		main.add_child(cam)
		cam.environment = pl.camera.environment
	cam.current = true
	_place(0.0)
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("boss_title"):
		hud.boss_title(str(g.get("name", "")), str(g.get("theme", "")))
	_letterbox(true, hud)
	Sound.play("chime", null, 0.8, -6.0)


## Cinematic bars over a quieted HUD (status panel, minimap, compass, hotbar).
func _letterbox(on: bool, hud: Node) -> void:
	if on:
		if bars == null:
			bars = CanvasLayer.new()
			bars.layer = 70
			add_child(bars)
			for top in [true, false]:
				var r := ColorRect.new()
				r.color = Color(0, 0, 0, 1)
				r.mouse_filter = Control.MOUSE_FILTER_IGNORE
				r.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE if top else Control.PRESET_BOTTOM_WIDE)
				r.name = "Top" if top else "Bottom"
				bars.add_child(r)
		bars.visible = true
		var hgt := get_viewport().get_visible_rect().size.y * 0.11
		for r in bars.get_children():
			var cr := r as ColorRect
			cr.custom_minimum_size = Vector2(0, 0)
			cr.size.y = 0.0
			if cr.name == "Bottom":
				cr.position.y = get_viewport().get_visible_rect().size.y
			var tw := cr.create_tween()
			tw.tween_property(cr, "size:y", hgt, 0.5).set_ease(Tween.EASE_OUT)
			if cr.name == "Bottom":
				tw.parallel().tween_property(cr, "position:y", get_viewport().get_visible_rect().size.y - hgt, 0.5).set_ease(Tween.EASE_OUT)
		_hidden.clear()
		if hud:
			var nodes: Array = []
			for k in ["status_panel", "minimap", "compass", "hotbar", "crosshair", "help_label", "quest_tracker"]:
				nodes.append(hud.get(k))
			var lay = hud.get("layout")
			if lay:
				nodes.append_array([lay.vitals, lay.hotbar_row, lay.quest_box, lay.portrait.get_parent() if lay.portrait else null])
			for n in nodes:
				if n is CanvasItem and (n as CanvasItem).visible:
					(n as CanvasItem).visible = false
					_hidden.append(n)
	else:
		if bars:
			bars.visible = false
		for n in _hidden:
			if is_instance_valid(n):
				(n as CanvasItem).visible = true
		_hidden.clear()


func _place(t: float) -> void:
	var pl: Node3D = main.player
	var k := clampf(t / TIME, 0.0, 1.0)
	var e := k * k * (3.0 - 2.0 * k)
	var ang := _from_yaw + lerpf(0.9, -0.25, e)
	var dist := lerpf(85.0, 9.0, e)
	var h := lerpf(48.0, 3.2, e)
	var base := pl.global_position.lerp(_focus, 0.5 * (1.0 - e))
	var pos := base + Vector3(sin(ang) * dist, h, cos(ang) * dist)
	pos.y = maxf(pos.y, GameData.height(pos.x, pos.z) + 2.0)
	cam.global_position = pos
	cam.look_at(_focus.lerp(pl.global_position + Vector3.UP * 1.4, e), Vector3.UP)


func _process(dt: float) -> void:
	if not active:
		return
	_t += dt
	_place(_t)
	if _t >= TIME:
		finish()


func finish() -> void:
	if not active:
		return
	active = false
	var pl: Node = main.player
	if pl and is_instance_valid(pl):
		pl.set_physics_process(true)
		pl.camera.current = true
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("boss_title_hide"):
		hud.boss_title_hide()
	_letterbox(false, hud)


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton) and event.is_pressed():
		finish()
		get_viewport().set_input_as_handled()
