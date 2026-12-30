extends Node
## M20 first-hour guidance (data/hints.json): a one-line hint pill above the
## hotbar the first time something worth explaining happens. Each hint shows
## once per save (GameState.hints_shown).

const SHOW_TIME := 7.0

var hud: Node
var box: PanelContainer
var label: Label
var shown_now := ""              # tests
var _cfg: Dictionary = {}
var _t := 0.0
var _vis_t := 0.0


func _ready() -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/hints.json"))
	_cfg = d.get("hints", {}) if d is Dictionary else {}


func _build() -> void:
	box = PanelContainer.new()
	box.name = "HintPill"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var UITheme := preload("res://scripts/ui/ui_theme.gd")
	box.add_theme_stylebox_override("panel", UITheme.box(Color(0.05, 0.06, 0.09, 0.82), Color(UITheme.ACCENT, 0.7), 1, 10, 9))
	label = Label.new()
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", Color(1, 0.95, 0.82))
	box.add_child(label)
	box.visible = false
	hud.add_child(box)
	box.offset_bottom = -150.0     # above the vitals + hotbar
	box.offset_top = -186.0


## Show hint `id` if it hasn't been shown in this save. Returns true if shown.
func show(id: String) -> bool:
	if GameState.hints_shown.has(id) or not _cfg.has(id) or hud == null:
		return false
	if box == null:
		_build()
	GameState.hints_shown.append(id)
	shown_now = id
	label.text = str(_cfg[id])
	var w := box.get_combined_minimum_size().x
	box.offset_left = -w * 0.5
	box.offset_right = w * 0.5
	box.visible = true
	box.modulate.a = 0.0
	var tw := box.create_tween()
	tw.tween_property(box, "modulate:a", 1.0, 0.3)
	_vis_t = SHOW_TIME
	Sound.play("ui_open", null, 1.2, -10.0)
	return true


func _process(dt: float) -> void:
	if box and box.visible:
		_vis_t -= dt
		if _vis_t <= 0.0:
			box.visible = false
	_t -= dt
	if _t > 0.0 or hud == null:
		return
	_t = 1.0
	var main := get_tree().current_scene
	if main == null or main.get("player") == null or main.get("smoke"):
		return
	if box and box.visible:
		return    # one at a time
	_check(main, main.player)


func _check(main: Node, p: Node3D) -> void:
	if main.has_method("daylight") and main.daylight() < 0.15 and show("first_night"):
		return
	if GameState.overloaded() and show("overloaded"):
		return
	if GameState.food < 25.0 and show("hungry"):
		return
	if GameState.health < GameState.max_health * 0.3 and show("low_health"):
		return
	if main.get("weather") and main.weather.get("incoming") != "" and show("rain_front"):
		return
	if not GameState.tames.is_empty() and show("first_tame"):
		return
	if p.get("builder") and p.builder.active and show("build_mode"):
		return
	if GameState.level >= 2 and GameState.engram_points > 0 and show("engrams"):
		return
	if GameState.made.size() >= 2 and not GameState.craft_xp.is_empty() and show("smithing"):
		return
	if GameState.coins > 0 and show("coins"):
		return
	if p.interact_prompt().begins_with("Pick ") and show("forage"):
		return
	if GameState.level >= 2 and GameState.hints_shown.has("engrams") and show("magic"):
		return
	if p.has_method("equipped_guild_spell") and p.equipped_guild_spell() != "" and show("guild_spell"):
		return
	for n in get_tree().get_nodes_in_group("creature"):
		var c := n as Creature
		if c and c.state == Creature.State.UNCONSCIOUS and not c.tamed and c.global_position.distance_to(p.global_position) < 12.0:
			if show("unconscious"):
				return
			break
	for s in main.get("ley_springs") if main.get("ley_springs") != null else []:
		if is_instance_valid(s) and s.global_position.distance_to(p.global_position) < 9.0:
			show("ley_spring")
			return
