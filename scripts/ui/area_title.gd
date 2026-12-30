extends VBoxContainer
## The area's name pops up when you arrive in it, spawn in it, or go deep enough
## for it to turn more dangerous: red = too hard for your level, yellow = about
## right, green = easy. Recommended levels come from scripts/world/area_levels.gd.

const Areas := preload("res://scripts/world/area_levels.gd")

const HOLD := 3.5
const SETTLE := 0.6        # you must stay this long across a border (no flicker)
const REPEAT_AFTER := 20.0 # the same area is not announced again sooner than this
const JUMP := 40.0         # moved this far at once: a spawn, respawn or waystone

var hud: Node
var name_label: Label
var theme_label: Label
var level_label: Label
var shown_area := ""       # the area the last title was for
var shown_rank := 0        # the worst danger announced while in it
var announced := 0         # titles shown (tests)
var _pending := ""
var _pending_t := 0.0
var _last_shown := {}      # area -> time
var _last_pos := Vector3.INF
var _clock := 0.0
var _tween: Tween


func _init() -> void:
	name = "AreaTitle"
	anchor_right = 1.0
	offset_left = 0.0
	offset_right = 0.0
	offset_top = 72.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate.a = 0.0
	name_label = _label(46, 12)
	theme_label = _label(17, 6)
	level_label = _label(20, 7)


func _label(size: int, outline: int) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", outline)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


func _process(dt: float) -> void:
	_clock += dt
	var p := get_tree().get_first_node_in_group("player") as Node3D
	# Wait out the loading screen and the guild fly-over / guardian name card, then announce.
	if p == null or (hud.loading != null and hud.loading.visible) or hud.title_screen != null or (hud.title_card != null and hud.title_card.visible):
		if _tween:
			_tween.kill()
		modulate.a = 0.0
		_last_pos = Vector3.INF
		return
	var at := p.global_position
	var key := str(GameData.guild_at(at.x, at.z).get("id", "plaza"))
	var arrived := _last_pos == Vector3.INF or at.distance_to(_last_pos) > JUMP
	_last_pos = at
	if arrived:
		show_area(at)
		return
	if key != shown_area:
		if key != _pending:
			_pending = key
			_pending_t = 0.0
		_pending_t += dt
		if _pending_t >= SETTLE:
			if _clock - float(_last_shown.get(key, -REPEAT_AFTER)) >= REPEAT_AFTER:
				show_area(at)
			else:
				shown_area = key      # just stepped back over a border
				shown_rank = _rank_at(at, key)
		return
	_pending = ""
	if _rank_at(at, key) > shown_rank and _clock - float(_last_shown.get(key, 0.0)) >= REPEAT_AFTER:
		show_area(at)


func _rank_at(at: Vector3, key: String) -> int:
	return 0 if key == "plaza" else Areas.danger(GameState.level, Areas.recommended(at.x, at.z))


## Pop the title for the spot `at`, coloured for the walker's level.
func show_area(at: Vector3) -> void:
	var g := GameData.guild_at(at.x, at.z)
	var key := str(g.get("id", "plaza"))
	var rank := _rank_at(at, key)
	shown_area = key
	shown_rank = rank
	_pending = ""
	_last_shown[key] = _clock
	announced += 1
	name_label.text = "The Tenth Plaza" if g.is_empty() else str(g["name"])
	theme_label.text = "" if g.is_empty() else str(g.get("theme", ""))
	theme_label.visible = theme_label.text != ""
	if g.is_empty():
		level_label.text = "Neutral ground  ·  safe"
	else:
		var band := Areas.recommended(at.x, at.z)
		level_label.text = "Recommended level %d-%d  ·  %s (you are level %d)" % [band.x, band.y, Areas.words(rank), GameState.level]
	name_label.add_theme_color_override("font_color", Areas.color(rank))
	theme_label.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))
	level_label.add_theme_color_override("font_color", Areas.color(rank).lerp(Color.WHITE, 0.35))
	if _tween:
		_tween.kill()
	pivot_offset = Vector2(size.x * 0.5, size.y * 0.5)
	modulate.a = 0.0
	scale = Vector2(0.75, 0.75)
	_tween = create_tween()
	_tween.tween_property(self, "scale", Vector2(1.08, 1.08), 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.parallel().tween_property(self, "modulate:a", 1.0, 0.18)
	_tween.tween_property(self, "scale", Vector2.ONE, 0.12)
	_tween.tween_interval(HOLD)
	_tween.tween_property(self, "modulate:a", 0.0, 0.8)
