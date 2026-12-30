extends Control
## A readable book (data/books.json): one parchment page at a time, turned with
## the arrow buttons or keys. Recipe and building costs are read from the game
## data, so the pages stay true when the numbers change.

signal closed

const UITheme := preload("res://scripts/ui/ui_theme.gd")
static var reading := false        # the walker stands still while a book is open

const INK := Color(0.2, 0.13, 0.06)
const FADED := Color(0.45, 0.34, 0.2)

var book := ""
var page := 0
var heading: Label
var body: VBoxContainer
var number: Label
var back_button: Button
var next_button: Button
var scroll: ScrollContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.build()
	theme.set_constant("outline_size", "Label", 0)          # ink on paper, not HUD text
	theme.set_constant("outline_size", "RichTextLabel", 0)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0.02, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	var paper := PanelContainer.new()
	paper.add_theme_stylebox_override("panel", UITheme.box(Color(0.93, 0.87, 0.71), Color(0.36, 0.2, 0.09), 8, 10, 26))
	paper.custom_minimum_size = Vector2(620, 600)
	centre.add_child(paper)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	paper.add_child(v)
	heading = _label("", 26, INK)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(heading)
	v.add_child(HSeparator.new())
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(scroll)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	scroll.add_child(body)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 14)
	v.add_child(foot)
	back_button = _button(foot, "<  Back", func() -> void: turn(-1))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(gap)
	number = _label("", 15, FADED)
	foot.add_child(number)
	var gap2 := Control.new()
	gap2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(gap2)
	_button(foot, "Close (Esc)", close)
	next_button = _button(foot, "Next  >", func() -> void: turn(1))
	visible = false


func open(id: String) -> void:
	book = id
	page = 0
	visible = true
	reading = true
	_show()


func close() -> void:
	if not visible:
		return
	visible = false
	reading = false
	closed.emit()


func _exit_tree() -> void:
	reading = false


func pages() -> Array:
	return GameData.books.get(book, {}).get("pages", [])


func turn(step: int) -> void:
	var to := clampi(page + step, 0, pages().size() - 1)
	if to != page:
		page = to
		Sound.play("ui_click", null, 1.0, -8.0)
		_show()


func _input(e: InputEvent) -> void:
	if not visible or not e.is_pressed() or e.is_echo():
		return
	if e.is_action("ui_left") or (e is InputEventJoypadButton and e.button_index == JOY_BUTTON_LEFT_SHOULDER):
		turn(-1)
	elif e.is_action("ui_right") or (e is InputEventJoypadButton and e.button_index == JOY_BUTTON_RIGHT_SHOULDER):
		turn(1)
	elif e is InputEventJoypadButton and e.button_index == JOY_BUTTON_B:
		close()
	else:
		return
	get_viewport().set_input_as_handled()


func _show() -> void:
	for c in body.get_children():
		body.remove_child(c)
		c.queue_free()
	var p: Dictionary = pages()[page]
	heading.text = str(p["title"])
	if p.has("picture"):
		var pic := TextureRect.new()
		pic.texture = load(str(p["picture"]))
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.custom_minimum_size = Vector2(560, 266)
		body.add_child(pic)
		var caps := HBoxContainer.new()
		for side: String in ["left", "right"]:
			var cap := _label(str(p.get(side, "")), 16, INK)
			cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			caps.add_child(cap)
		body.add_child(caps)
	for id: String in p.get("recipes", []):
		_line(GameData.item_name(id), recipe_line(id))
	for id: String in p.get("pieces", []):
		var piece: Dictionary = GameData.building["pieces"].get(id, {})
		var cost: Dictionary = piece.get("cost", {})
		_line(str(piece.get("name", id)), "%d thatch, or %d wood" % [int(cost.get("thatch", 0)), int(cost.get("wood", 0))])
	if p.has("text"):
		var t := RichTextLabel.new()
		t.bbcode_enabled = true
		t.fit_content = true
		t.add_theme_color_override("default_color", INK)
		t.add_theme_constant_override("outline_size", 0)
		t.add_theme_font_size_override("normal_font_size", 18)
		t.add_theme_font_size_override("bold_font_size", 18)
		t.add_theme_font_size_override("italics_font_size", 18)
		t.text = str(p["text"])
		body.add_child(t)
	scroll.scroll_vertical = 0
	number.text = "Page %d of %d" % [page + 1, pages().size()]
	back_button.disabled = page == 0
	next_button.disabled = page == pages().size() - 1


## "10 Thatch, 1 Wood, 1 Flint  (level 2, learn it first: O)"
static func recipe_line(id: String) -> String:
	for r: Dictionary in GameData.recipes:
		if str(r["out"]) != id:
			continue
		var parts: Array = []
		for k: String in r["needs"]:
			parts.append("%d %s" % [int(r["needs"][k]), GameData.item_name(k)])
		var notes: Array = []
		if int(r.get("level", 1)) > 1:
			notes.append("level %d" % int(r["level"]))
		if int(r.get("points", 0)) > 0:
			notes.append("learn it first: O")
		if str(r.get("station", "")) != "":
			notes.append("at a %s" % str(r["station"]).capitalize())
		return ", ".join(parts) + ("" if notes.is_empty() else "  (%s)" % ", ".join(notes))
	return ""


func _line(name: String, detail: String) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.add_child(_label(name, 18, INK))
	var d := _label(detail, 15, FADED)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD
	d.custom_minimum_size.x = 540
	box.add_child(d)
	body.add_child(box)


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("outline_size", 0)
	return l


func _button(into: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	into.add_child(b)
	return b
