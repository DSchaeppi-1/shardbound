extends Control
## Magic on the HUD: the four spell keys and the readied spell over the
## portrait, quick food left of the hotbar, the casting bar, and the wheel (T held).

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const Icons := preload("res://scripts/ui/item_icons.gd")
const Craft := preload("res://scripts/magic/spellcraft.gd")
const KEYS := ["7", "8", "9", "0", "RMB"]
const SIZE := 46.0

var hud: Node
var slots: Array = []
var foods: Array = []
var bar: ProgressBar
var bar_label: Label
var bar_box: VBoxContainer
var lasting: HBoxContainer
var wheel_open := false
var _aim := Vector2.ZERO
var _t := 0.0


func setup(h: Node) -> void:
	hud = h
	name = "SpellHud"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	slots = _row(5, -(5 * (SIZE + 5.0) - 5.0) - 16.0, 1.0, 122.0)
	foods = _row(4, -352.0 - 4 * (SIZE + 5.0) + 5.0)
	bar_box = VBoxContainer.new()
	bar_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar_box)
	bar_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	bar_box.offset_left = -150
	bar_box.offset_right = 150
	bar_box.offset_top = -208
	bar_box.offset_bottom = -170
	bar_label = hud._label("", 15)
	bar_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bar_box.add_child(bar_label)
	bar = hud._bar(Color.WHITE)
	bar.custom_minimum_size = Vector2(300, 9)
	bar.max_value = 1.0
	bar_box.add_child(bar)
	lasting = HBoxContainer.new()                  # enchantments and other things that last
	lasting.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lasting.alignment = BoxContainer.ALIGNMENT_CENTER
	lasting.add_theme_constant_override("separation", 10)
	add_child(lasting)
	lasting.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	lasting.offset_left = -300
	lasting.offset_right = 300
	lasting.offset_top = -164
	lasting.offset_bottom = -140


func _row(n: int, from: float, side := 0.5, up := 14.0) -> Array:
	var out: Array = []
	for i in n:
		var p := Panel.new()
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(p)
		p.anchor_left = side
		p.anchor_right = side
		p.anchor_top = 1.0
		p.anchor_bottom = 1.0
		p.offset_left = from + i * (SIZE + 5.0)
		p.offset_right = p.offset_left + SIZE
		p.offset_bottom = -up
		p.offset_top = -up - SIZE
		var pic := TextureRect.new()
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(pic)
		pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 7)
		var key: Label = hud._label("", 10, Color(1, 0.88, 0.55))
		key.position = Vector2(4, 0)
		p.add_child(key)
		var cd: Label = hud._label("", 14)
		p.add_child(cd)
		cd.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 3)
		cd.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		cd.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		out.append({"panel": p, "pic": pic, "key": key, "cd": cd})
	return out


func _paint(s: Dictionary, tex: Texture2D, tint: Color, key: String, note: String, on: bool, faded: bool) -> void:
	(s["pic"] as TextureRect).texture = tex
	(s["pic"] as TextureRect).self_modulate = Color(tint, 0.35 if faded else 1.0)
	(s["key"] as Label).text = key
	(s["cd"] as Label).text = note
	(s["panel"] as Panel).add_theme_stylebox_override("panel", UITheme.box(Color(0.06, 0.07, 0.1, 0.85), tint if on else Color(0.95, 0.78, 0.4, 0.3), 2 if on else 1, 6, 2))


func _process(dt: float) -> void:
	var p := get_tree().get_first_node_in_group("player")
	if p == null or p.get("magic") == null:
		return
	var m: Node = p.magic
	_wheel_keys(p)
	var going: bool = not m.casting.is_empty() or not m.channel.is_empty()
	bar_box.visible = going
	if going:
		var id := str(m.casting.get("id", m.channel.get("id", "")))
		bar.value = clampf(float(m.casting["t"]) / maxf(float(m.casting["total"]), 0.01), 0.0, 1.0) if not m.casting.is_empty() else float(m.channel["t"]) / float(Craft.def(id)["time"])
		bar.modulate = Craft.color(id).lightened(0.2)
		bar_label.text = Craft.def(id)["name"]
	if wheel_open:
		queue_redraw()
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.12
	for i in 5:
		var id: String = m.readied() if i == 4 else (str(GameState.belt[i]) if i < GameState.belt.size() else "")
		if id == "":
			_paint(slots[i], null, Color(0.6, 0.6, 0.6), KEYS[i], "", false, true)
			continue
		var cd := float(m.cds.get(id, 0.0))
		_paint(slots[i], Icons.glyph(id), Craft.color(id), KEYS[i], "%d" % ceili(cd) if cd > 0.0 else "", i == m.ready_i or i == 4, cd > 0.0 or GameState.mana < m.cost(id))
	for i in 4:
		var id := str(GameState.quick[i])
		(foods[i]["panel"] as Panel).visible = id != ""
		if id != "":
			_paint(foods[i], Icons.icon(id), Color.WHITE, ["X", ",", ".", "/"][i], str(GameState.count(id)), false, GameState.count(id) < 1)
	var shown: Array = []                              # [key, icon, color, seconds left (-1 = no clock)]
	for c: String in GameState.meals:                 # what you ate
		shown.append(["meal " + str(GameState.meals[c]["id"]), Icons.icon(GameState.meals[c]["id"]), Color.WHITE, GameState.meal_left(c)])
	for k: String in GameState.enchants:
		shown.append([str(GameState.enchants[k]["id"]), null, Color.WHITE, float(GameState.enchants[k]["t"])])
	for v: Array in [["slow_time", m.slow_time_t], ["veil", m.veil_t], ["featherfall", m.feather_t], ["rejuvenate", m.regen_t], ["fly", 1.0 if m.flying else 0.0], ["quicken", float(GameState.buffs.get("haste", {}).get("t", 0.0))]]:
		if float(v[1]) > 0.0:
			shown.append([v[0], null, Color.WHITE, -1.0 if v[0] == "fly" else float(v[1])])
	_show_lasting(shown)


var _lasting_now: Array = []       # keys of what the row shows; the nodes stay while it is the same


func _show_lasting(shown: Array) -> void:
	var keys: Array = shown.map(func(e: Array) -> String: return e[0])
	if keys != _lasting_now:
		_lasting_now = keys
		for c in lasting.get_children():
			lasting.remove_child(c)
			c.queue_free()
		for e: Array in shown:
			var meal: bool = e[1] != null
			var pic := TextureRect.new()
			pic.texture = e[1] if meal else Icons.glyph(e[0])
			pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pic.custom_minimum_size = Vector2.ONE * (22.0 if meal else 20.0)
			pic.self_modulate = Color.WHITE if meal else Craft.color(e[0])
			lasting.add_child(pic)
			lasting.add_child(hud._label("", 12, Color(0.8, 0.95, 0.7) if meal else Craft.color(e[0]).lightened(0.35)))
	for i in shown.size():
		var left := float(shown[i][3])
		(lasting.get_child(i * 2 + 1) as Label).text = "" if left < 0.0 else "%d:%02d" % [int(left) / 60, int(left) % 60]


# ------------------------------------------------------------------ the wheel

func _wheel_keys(p: Node) -> void:
	if p.builder and p.builder.active or hud.busy():
		if wheel_open:
			set_wheel(false)
		return
	if Input.is_action_just_pressed("spell_wheel"):
		set_wheel(true)
	elif wheel_open and not Input.is_action_pressed("spell_wheel"):
		var i := pointed()
		if i >= 0:
			p.magic.ready_i = i
			Sound.play("ui_confirm", null, 1.0, -8.0)
		set_wheel(false)


func set_wheel(on: bool) -> void:
	wheel_open = on
	_aim = Vector2.ZERO
	queue_redraw()


## The mouse steers the wheel, not the camera, while it is open.
func _input(e: InputEvent) -> void:
	if wheel_open and e is InputEventMouseMotion:
		_aim = (_aim + e.relative).limit_length(120.0)
		get_viewport().set_input_as_handled()


## Which of the eight the mouse points at; -1 = none.
func pointed() -> int:
	if _aim.length() < 28.0:
		return -1
	var i := posmod(roundi((_aim.angle() + PI / 2.0) / (TAU / 8.0)), 8)
	return i if i < GameState.belt.size() and str(GameState.belt[i]) != "" else -1


func _draw() -> void:
	if not wheel_open:
		return
	var c := size * 0.5
	var at := pointed()
	draw_circle(c, 210.0, Color(0.02, 0.025, 0.04, 0.72))
	draw_arc(c, 210.0, 0.0, TAU, 96, Color(UITheme.ACCENT, 0.5), 1.5, true)
	var font := ThemeDB.fallback_font
	for i in 8:
		var a := TAU * i / 8.0 - PI / 2.0
		var q := c + Vector2.from_angle(a) * 145.0
		var id := str(GameState.belt[i]) if i < GameState.belt.size() else ""
		var col := Craft.color(id) if id != "" else Color(0.4, 0.4, 0.42)
		draw_circle(q, 44.0 if i == at else 37.0, Color(col.darkened(0.75), 0.95))
		draw_arc(q, 44.0 if i == at else 37.0, 0.0, TAU, 48, col if i == at else Color(col, 0.5), 3.0 if i == at else 1.5, true)
		if id != "":
			var r := 29.0 if i == at else 24.0
			draw_texture_rect(Icons.glyph(id), Rect2(q - Vector2.ONE * r, Vector2.ONE * r * 2.0), false, col)
	draw_circle(c + _aim * 0.4, 4.0, Color(1, 1, 1, 0.8))
	if at >= 0:
		var d := Craft.def(str(GameState.belt[at]))
		draw_string(font, c + Vector2(-80, 62), d["name"], HORIZONTAL_ALIGNMENT_CENTER, 160, 18, Color(1, 0.95, 0.85))
	else:
		draw_string(font, c + Vector2(-80, 62), "choose a spell", HORIZONTAL_ALIGNMENT_CENTER, 160, 14, Color(0.7, 0.7, 0.7))
