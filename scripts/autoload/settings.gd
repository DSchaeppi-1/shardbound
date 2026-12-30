extends Node
## Player options, saved to user://settings.cfg: audio bus volumes, mouse
## sensitivity / invert Y, field of view, shadow quality and key rebinding.
## Applied on startup; the HUD settings panel (F2) edits them live.

signal rules_changed

const PATH := "user://settings.cfg"
const BUSES := ["Music", "SFX", "Ambience"]
const DEFAULTS := {"master": 0.8, "music": 0.6, "sfx": 0.8, "ambience": 0.7,
	"mouse_sens": 1.0, "invert_y": false, "fov": 70.0, "shadows": true, "quality": 3,   # quality 0 low .. 3 ultra
	"auto_quality": true, "graphics_step": 0, "render_scale": 1.0, "show_fps": false,      # frame_keeper.gd
	"subtitles": false, "colorblind": false, "hud_scale": 1.0,
	"hud_side": "left",
	"character_model": "skinned"}   # "classic" = the procedural primitive rig   # minimap + quest cards corner ("right" = as in the reference image)                         # M20 accessibility


## Colour-blind-safe palette (blue / orange instead of green / red) when the
## option is on; every hostile / friendly / bar colour goes through this.
const SAFE := {"hostile": Color(1.0, 0.6, 0.1), "friendly": Color(0.35, 0.65, 1.0), "health": Color(0.95, 0.55, 0.1), "ok": Color(0.4, 0.75, 1.0), "bad": Color(1.0, 0.6, 0.15)}
const NORMAL := {"hostile": Color(1, 0.6, 0.5), "friendly": Color(0.6, 1.0, 0.6), "health": Color(0.85, 0.18, 0.15), "ok": Color(0.6, 1.0, 0.6), "bad": Color(1.0, 0.5, 0.45)}


func ui_color(role: String) -> Color:
	return (SAFE if bool(get_value("colorblind")) else NORMAL).get(role, Color.WHITE)

var values: Dictionary = DEFAULTS.duplicate()
var bindings: Dictionary = {}     # action -> physical keycode (overrides InputSetup.KEYS)
var path := PATH                  # tests point this elsewhere


func _ready() -> void:
	_ensure_buses()
	load_settings()
	InputSetup.register()
	apply()


func _ensure_buses() -> void:
	for b: String in BUSES:
		if AudioServer.get_bus_index(b) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, b)
			AudioServer.set_bus_send(i, "Master")


func get_value(key: String):
	return values.get(key, DEFAULTS.get(key))


# ---------------------------------------------------------------- world rules (data/world_rules.json)

var host_rules: Dictionary = {}   # as a guest in co-op: the host's, instead of our own
static var _rule_doc: Array = []


static func rule_groups() -> Array:
	if _rule_doc.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/world_rules.json"))
		_rule_doc = d["groups"] if d is Dictionary else []
	return _rule_doc


## How the world is set: 1 = as designed. Read by whatever it changes.
func rule(key: String) -> float:
	if not host_rules.is_empty():
		return float(host_rules.get(key, 1.0))
	return float(values.get("rule_" + key, 1.0))


func set_rule(key: String, v: float) -> void:
	if is_equal_approx(v, 1.0):
		values.erase("rule_" + key)
	else:
		values["rule_" + key] = v
	rules_changed.emit()


## Only those that are not 1.
func my_rules() -> Dictionary:
	var out := {}
	for k: String in values:
		if k.begins_with("rule_"):
			out[k.trim_prefix("rule_")] = values[k]
	return out


func reset_rules() -> void:
	for k: String in my_rules():
		values.erase("rule_" + k)
	rules_changed.emit()


func set_value(key: String, v) -> void:
	values[key] = v
	apply()


static func linear_db(v: float) -> float:
	return linear_to_db(maxf(v, 0.0001))


func apply() -> void:
	AudioServer.set_bus_volume_db(0, linear_db(float(get_value("master"))))
	for b: String in BUSES:
		var i := AudioServer.get_bus_index(b)
		if i >= 0:
			AudioServer.set_bus_volume_db(i, linear_db(float(get_value(b.to_lower()))))
	for action: String in bindings:
		_bind(action, int(bindings[action]))
	var p := get_tree().get_first_node_in_group("player") if is_inside_tree() else null
	if p and p.get("camera"):
		p.camera.fov = float(get_value("fov"))
	var sun := get_tree().get_first_node_in_group("sun") if is_inside_tree() else null
	if sun is DirectionalLight3D:
		sun.shadow_enabled = bool(get_value("shadows"))
	var hud := get_tree().get_first_node_in_group("hud") if is_inside_tree() else null
	if hud and hud.has_method("apply_accessibility"):
		hud.apply_accessibility()
	var scene := get_tree().current_scene if is_inside_tree() else null
	if is_inside_tree():
		get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if float(get_value("render_scale")) < 0.99 and RenderingServer.get_current_rendering_method() == "forward_plus" else Viewport.SCALING_3D_MODE_BILINEAR
		get_viewport().scaling_3d_scale = clampf(float(get_value("render_scale")), 0.5, 1.0)
	if scene and scene.has_method("apply_quality"):
		scene.apply_quality(int(get_value("quality")))


func mouse_factor() -> Vector2:
	var s := float(get_value("mouse_sens"))
	return Vector2(s, -s if bool(get_value("invert_y")) else s)


## Rebind an action to one key. The key is taken away from any other action
## that used it, so two actions never share a key.
func rebind(action: String, keycode: int) -> void:
	if not InputMap.has_action(action):
		return
	for other: StringName in InputMap.get_actions():
		if other == action or str(other).begins_with("ui_"):
			continue
		for ev in InputMap.action_get_events(other):
			if ev is InputEventKey and ev.physical_keycode == keycode:
				InputMap.action_erase_event(other, ev)
	bindings[action] = keycode
	_bind(action, keycode)


func _bind(action: String, keycode: int) -> void:
	if not InputMap.has_action(action):
		return
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			InputMap.action_erase_event(action, ev)
	var k := InputEventKey.new()
	k.physical_keycode = keycode
	InputMap.action_add_event(action, k)


func key_name(action: String) -> String:
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			return OS.get_keycode_string(ev.physical_keycode)
		if ev is InputEventMouseButton:
			return "Mouse %d" % ev.button_index
	return "-"


func reset_bindings() -> void:
	bindings.clear()
	for action: String in InputSetup.KEYS:
		if InputMap.has_action(action):
			InputMap.action_erase_events(action)
	InputSetup.register(true)


func save_settings() -> bool:
	var cf := ConfigFile.new()
	for k in values:
		cf.set_value("options", k, values[k])
	for a in bindings:
		cf.set_value("keys", a, bindings[a])
	return cf.save(path) == OK


func load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(path) != OK:
		return
	for k in cf.get_section_keys("options") if cf.has_section("options") else []:
		values[k] = cf.get_value("options", k)
	for a in cf.get_section_keys("keys") if cf.has_section("keys") else []:
		bindings[a] = int(cf.get_value("keys", a))
