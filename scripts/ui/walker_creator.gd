extends Control
## Walker creation (M26): full-screen character creator shown on New game.
## Left: categories, the walker's name, Start. Centre: the walker on a studio
## stage (drag to turn, wheel to zoom, F toggles face / full body). Right: the
## page's choices as rendered thumbnails and swatches. Bottom: control hints.
## Options and palettes: data/walker_creator.json. Applied in-game by
## walker_look.gd; portraits by walker_portrait.gd.

signal done(look: Dictionary, walker_name: String)
signal cancelled

const WL := preload("res://scripts/player/walker_look.gd")
const WP := preload("res://scripts/ui/walker_portrait.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const ItemIcons := preload("res://scripts/ui/item_icons.gd")
const PAGES := [["presets", "Presets"], ["body", "Body"], ["face", "Face"], ["eyes", "Eyes"], ["hair", "Hair"], ["markings", "Markings"], ["food", "Favourite food"], ["guild", "Guild"]]
const TEAL := Color(0.16, 0.47, 0.5)
const INK := Color(0.05, 0.09, 0.11, 0.82)

var look: Dictionary = {}
var walker_name := "Riftwalker"
var home := ""                     # the guild whose town they start in
var page := "presets"
var stage: SubViewport
var body: Node3D
var cam: Camera3D
var yaw := 0.35
var zoom := 1.0
var framing := "full"
var _drag := false
var _left: VBoxContainer
var _right: VBoxContainer
var _right_title: Label
var _page_btns := {}
var _name_edit: LineEdit
var _thumb_jobs: Array = []        # [look, TextureRect, size, framing]
var _thumbing := false
var _gen := 0                      # page generation: stale thumbnail jobs are dropped
var _presets: Array = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.build()
	mouse_filter = Control.MOUSE_FILTER_STOP
	if look.is_empty():
		look = WL.random(int(Time.get_ticks_usec()))
	for i in 8:
		_presets.append(WL.random(9001 + i * 37))
	_build_backdrop()
	_build_stage()
	_build_left()
	_build_right()
	_build_hints()
	show_page(page)


# ------------------------------------------------------------------ layout

func _build_backdrop() -> void:
	var g := Gradient.new()
	g.set_color(0, TEAL.lightened(0.22))
	g.set_color(1, TEAL.darkened(0.55))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.45)
	gt.fill_to = Vector2(1.05, 1.0)
	gt.width = 512
	gt.height = 512
	var bg := TextureRect.new()
	bg.texture = gt
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)


func _build_stage() -> void:
	var box := SubViewportContainer.new()
	box.name = "Stage"
	box.stretch = true
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	box.gui_input.connect(_stage_input)
	add_child(box)
	stage = WP.stage(box, look, Vector2i(1280, 720), "full")
	cam = stage.get_node("Cam")
	body = stage.get_node("Walker")
	# A soft contact shadow and a pale floor disc under the feet.
	var disc := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2.6, 2.6)
	disc.mesh = pm
	var g := Gradient.new()
	g.set_color(0, Color(0.02, 0.06, 0.07, 0.55))
	g.set_color(1, Color(0.02, 0.06, 0.07, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	var m := StandardMaterial3D.new()
	m.albedo_texture = gt
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	disc.material_override = m
	disc.position.y = 0.01
	stage.add_child(disc)
	_aim()


func _panel(l: float, r: float, t: float, b: float) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := UITheme.box(INK, Color(UITheme.ACCENT, 0.4), 1, 12, 18)
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 12
	p.add_theme_stylebox_override("panel", sb)
	p.anchor_left = l
	p.anchor_right = r
	p.anchor_top = t
	p.anchor_bottom = b
	add_child(p)
	return p


func _lab(text: String, size: int, col := UITheme.TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l


func _build_left() -> void:
	var p := _panel(0.0, 0.0, 0.0, 1.0)
	p.offset_left = 28
	p.offset_right = 318
	p.offset_top = 28
	p.offset_bottom = -76
	_left = VBoxContainer.new()
	_left.add_theme_constant_override("separation", 5)
	p.add_child(_left)
	_left.add_child(_lab("CREATE YOUR", 15, UITheme.MUTED))
	_left.add_child(_lab("WALKER", 26, UITheme.ACCENT))
	_left.add_child(HSeparator.new())
	var grp := ButtonGroup.new()
	for pg in PAGES:
		var b := Button.new()
		b.text = "  " + pg[1]
		b.toggle_mode = true
		b.button_group = grp
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 34)
		b.add_theme_font_size_override("font_size", 18)
		var id: String = pg[0]
		b.pressed.connect(func(): show_page(id))
		_left.add_child(b)
		_page_btns[id] = b
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left.add_child(sp)
	_left.add_child(_lab("Name", 14, UITheme.MUTED))
	_name_edit = LineEdit.new()
	_name_edit.text = walker_name
	_name_edit.max_length = 20
	_name_edit.custom_minimum_size = Vector2(0, 40)
	_name_edit.add_theme_font_size_override("font_size", 18)
	_name_edit.text_changed.connect(func(t: String): walker_name = t)
	_left.add_child(_name_edit)
	var start := Button.new()
	start.name = "Start"
	start.text = "Start Game"
	start.custom_minimum_size = Vector2(0, 46)
	start.add_theme_font_size_override("font_size", 22)
	start.add_theme_stylebox_override("normal", UITheme.box(Color(UITheme.ACCENT, 0.85), UITheme.ACCENT, 1, 8, 10))
	start.add_theme_stylebox_override("hover", UITheme.box(UITheme.ACCENT.lightened(0.15), Color.WHITE, 1, 8, 10))
	start.add_theme_color_override("font_color", Color(0.08, 0.06, 0.03))
	start.add_theme_color_override("font_hover_color", Color(0.08, 0.06, 0.03))
	start.pressed.connect(finish)
	_left.add_child(start)
	var back := Button.new()
	back.text = "Back"
	back.pressed.connect(func(): cancelled.emit())
	_left.add_child(back)


func _build_right() -> void:
	var p := _panel(1.0, 1.0, 0.0, 1.0)
	p.offset_left = -478
	p.offset_right = -28
	p.offset_top = 28
	p.offset_bottom = -76
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	_right_title = _lab("", 24, UITheme.ACCENT)
	v.add_child(_right_title)
	v.add_child(HSeparator.new())
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	_right = VBoxContainer.new()
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right.add_theme_constant_override("separation", 10)
	sc.add_child(_right)


func _build_hints() -> void:
	var bar := HBoxContainer.new()
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.anchor_right = 1.0
	bar.offset_left = 28
	bar.offset_right = -28
	bar.offset_top = -62
	bar.offset_bottom = -20
	bar.add_theme_constant_override("separation", 22)
	add_child(bar)
	for h in [["Drag", "Turn"], ["Wheel", "Zoom"], ["F", "Face / body"], ["Tab", "Next page"]]:
		bar.add_child(_hint(h[0], h[1]))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(sp)
	var rnd := Button.new()
	rnd.text = "  R   Random  "
	rnd.pressed.connect(randomize_look)
	bar.add_child(rnd)
	var ok := Button.new()
	ok.text = "  Enter   OK  "
	ok.pressed.connect(finish)
	bar.add_child(ok)


func _hint(key: String, what: String) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var k := PanelContainer.new()
	k.add_theme_stylebox_override("panel", UITheme.box(Color(1, 1, 1, 0.9), Color(0, 0, 0, 0), 0, 5, 5))
	var kl := _lab(key, 14, Color(0.06, 0.08, 0.1))
	kl.add_theme_constant_override("outline_size", 0)
	k.add_child(kl)
	h.add_child(k)
	h.add_child(_lab(what, 15, Color(0.92, 0.96, 0.96)))
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return h


# ------------------------------------------------------------------ pages

func show_page(id: String) -> void:
	page = id
	_gen += 1
	_thumb_jobs.clear()
	if _page_btns.has(id):
		_page_btns[id].button_pressed = true
	UITheme.clear(_right)
	for pg in PAGES:
		if pg[0] == id:
			_right_title.text = pg[1]
	var c := WL.cfg()
	match id:
		"presets":
			_section("Start from a walker")
			var g := _grid(4)
			for i in _presets.size():
				var lk: Dictionary = _presets[i]
				_thumb(g, lk, func(): _set_all(lk), _same(lk), "head", Vector2(84, 96))
		"body":
			_section("Build")
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			_right.add_child(row)
			for sx in c["sexes"]:
				var s: Dictionary = sx
				var b := Button.new()
				b.text = str(s["name"])
				b.toggle_mode = true
				b.button_pressed = str(look.get("sex", "masc")) == str(s["id"])
				b.custom_minimum_size = Vector2(196, 44)
				b.add_theme_font_size_override("font_size", 18)
				b.pressed.connect(func(): _apply({"sex": s["id"], "model": s["model"]} if s["id"] == "masc" else {"sex": s["id"], "model": s["model"], "beard": ""}))
				row.add_child(b)
			if str(look.get("sex", "masc")) == "fem":
				_section("Figure")
				for part: Array in [["bust", "Bust"], ["waist", "Waist (slimmer)"], ["hips", "Hips"], ["thighs", "Thighs"]]:
					_scale_row(part[0], part[1])
			_section("Body shape")
			var g := _grid(5)
			for i in c["bodies"].size():
				var n: int = i + 1
				var v := _with({"body": n})
				_thumb(g, v, func(): _apply({"body": n}), int(look.get("body", 3)) == n, "figure", Vector2(64, 118), "%d  %s" % [n, c["bodies"][i]["name"]])
			_section("Height")
			var hr: Array = c["height"]
			var sl := HSlider.new()
			sl.min_value = float(hr[0])
			sl.max_value = float(hr[1])
			sl.step = 0.01
			sl.value = float(look.get("h", 1.0))
			sl.custom_minimum_size = Vector2(0, 28)
			var hl := _lab("", 14, UITheme.MUTED)
			var show_h := func(val: float) -> void: hl.text = "%.2f m tall" % (1.8 * val * float(WL.pick("bodies", int(look.get("body", 3)) - 1).get("h", 1.0)))
			show_h.call(sl.value)
			sl.value_changed.connect(func(val: float): show_h.call(val); _apply({"h": val}, false))
			_right.add_child(sl)
			_right.add_child(hl)
			_section("Skin")
			_swatches(c["skins"], "skin")
		"face":
			_section("Head shape")
			var g := _grid(4)
			for i in c["heads"].size():
				var n: int = i + 1
				_thumb(g, _with({"head": n}), func(): _apply({"head": n}), int(look.get("head", 1)) == n, "head", Vector2(84, 90), "%d  %s" % [n, c["heads"][i]["name"]])
			_section("Skin")
			_swatches(c["skins"], "skin")
		"eyes":
			_section("Eye shape")
			var g := _grid(4)
			for i in c["eyes"].size():
				var n: int = i + 1
				_thumb(g, _with({"eyes": n}), func(): _apply({"eyes": n}), int(look.get("eyes", 1)) == n, "face", Vector2(84, 84), "%d  %s" % [n, c["eyes"][i]["name"]])
			_section("Eye colour")
			_swatches(c["eye_cols"], "eye_col")
		"hair":
			_section("Hair style")
			var g := _grid(5)
			for i in c["hair"].size():
				var cut: String = c["hair"][i]
				_thumb(g, _with({"cut": cut}), func(): _apply({"cut": cut}), str(look.get("cut", "")) == cut, "head", Vector2(64, 72), "%d  %s" % [i + 1, c["hair_names"].get(cut, cut)])
			_section("Hair colour")
			_swatches(c["hairs"], "hair")
			if str(look.get("sex", "masc")) == "masc":
				_section("Facial hair")
				var gb := _grid(4)
				for bd in c["beards"]:
					var bs: String = bd
					_thumb(gb, _with({"beard": bs}), func(): _apply({"beard": bs}), str(look.get("beard", "")) == bs, "head", Vector2(84, 84), "None" if bs == "" else bs.capitalize())
		"markings":
			_section("Tattoo")
			var g := _grid(4)
			for i in c["tattoos"].size():
				var n: int = i
				_thumb(g, _with({"tattoo": n}), func(): _apply({"tattoo": n}), int(look.get("tattoo", 0)) == n, "face", Vector2(84, 84), ("%d  " % n if n > 0 else "") + str(c["tattoos"][i]))
			_section("Ink")
			_swatches(c["inks"], "ink")
		"food":
			_section("Favourite food")
			_right.add_child(_wrap_lab("Eating your favourite fills you %d%% more and leaves you energised (stamina recovers faster for %d minutes)." % [int((float(c["favourite"]["food_mult"]) - 1.0) * 100), int(float(c["favourite"]["buff_time"]) / 60.0)]))
			var g := _grid(3)
			for f in c["foods"]:
				var fid: String = f
				var b := _choice(g, func(): _apply({"food": fid}, false), str(look.get("food", "")) == fid, Vector2(120, 64), str(GameData.items.get(fid, {}).get("name", fid.capitalize())))
				b.get_meta("img").texture = ItemIcons.icon(fid)
		"guild":
			_section("Your guild")
			_right.add_child(_wrap_lab("You begin in your guild's town, and wake there if you fall. Every guild still has work for you, whichever you choose."))
			for gd: Dictionary in GameData.guilds:
				var gid: String = gd["id"]
				var b := Button.new()
				b.text = "%s\n%s" % [gd["name"], gd["theme"]]
				b.alignment = HORIZONTAL_ALIGNMENT_LEFT
				b.toggle_mode = true
				b.button_pressed = home == gid
				b.custom_minimum_size = Vector2(400, 54)
				b.add_theme_font_size_override("font_size", 15)
				b.pressed.connect(func() -> void:
					home = gid
					show_page(page))
				_right.add_child(b)
	_kick_thumbs()


## One scale of the figure: x0 (flat) to x2, x1 = as the body shape has it.
func _scale_row(key: String, text: String) -> void:
	var row := HBoxContainer.new()
	row.name = "Scale_" + key
	row.add_theme_constant_override("separation", 10)
	var l := _lab(text, 15)
	l.custom_minimum_size = Vector2(130, 0)
	row.add_child(l)
	var s := HSlider.new()
	s.name = "Slider"
	s.min_value = 0.0
	s.max_value = 2.0
	s.step = 0.1
	s.value = float(look.get(key, 1.0))
	s.custom_minimum_size = Vector2(190, 28)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var v := _lab("x%.1f" % s.value, 15, UITheme.MUTED)
	s.value_changed.connect(func(val: float) -> void:
		v.text = "x%.1f" % val
		_apply({key: val}, false))
	s.drag_ended.connect(func(_moved: bool) -> void: show_page.call_deferred(page))      # the thumbnails follow when you let go
	row.add_child(s)
	row.add_child(v)
	_right.add_child(row)


func _section(t: String) -> void:
	_right.add_child(_lab(t.to_upper(), 13, Color(0.7, 0.86, 0.88)))


func _wrap_lab(t: String) -> Label:
	var l := _lab(t, 14, UITheme.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.custom_minimum_size = Vector2(400, 0)
	return l


func _grid(cols: int) -> GridContainer:
	var g := GridContainer.new()
	g.columns = cols
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 8)
	_right.add_child(g)
	return g


## A selectable tile: image on top, caption under it.
func _choice(parent: Control, cb: Callable, on: bool, img_size: Vector2, caption := "") -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = on
	b.custom_minimum_size = img_size + Vector2(8, 8 + (18 if caption != "" else 0))
	b.add_theme_stylebox_override("normal", UITheme.box(Color(0.12, 0.2, 0.23, 0.9), Color(1, 1, 1, 0.08), 1, 8, 4))
	b.add_theme_stylebox_override("hover", UITheme.box(Color(0.16, 0.28, 0.31, 0.95), Color(UITheme.ACCENT, 0.7), 1, 8, 4))
	b.add_theme_stylebox_override("pressed", UITheme.box(Color(0.2, 0.36, 0.38, 0.98), UITheme.ACCENT, 2, 8, 4))
	b.tooltip_text = caption
	b.pressed.connect(cb)
	var tr := TextureRect.new()
	tr.custom_minimum_size = img_size
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.position = Vector2(4, 4)
	tr.size = img_size
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(tr)
	if caption != "":
		var l := _lab(caption, 11, Color(0.88, 0.92, 0.92))
		l.position = Vector2(4, img_size.y + 5)
		l.size = Vector2(img_size.x, 16)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.clip_text = true
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(l)
	b.set_meta("img", tr)
	parent.add_child(b)
	return b


## A tile whose picture is a rendered portrait of `v` (queued, rendered in turn).
func _thumb(parent: Control, v: Dictionary, cb: Callable, on: bool, fr: String, img_size: Vector2, caption := "") -> void:
	var b := _choice(parent, cb, on, img_size, caption)
	var tr: TextureRect = b.get_meta("img")
	var sz := 200 if fr == "figure" else 128
	var have := WP.cached(v, sz, fr)
	if have:
		tr.texture = have
	else:
		_thumb_jobs.append([v, tr, sz, fr])


func _kick_thumbs() -> void:
	if _thumbing:
		return
	_thumbing = true
	var gen := _gen
	while not _thumb_jobs.is_empty() and is_inside_tree():
		if gen != _gen:
			gen = _gen
		var j: Array = _thumb_jobs.pop_front()
		var tex: Texture2D = await WP.render(self, j[0], j[2], j[3])
		if is_instance_valid(j[1]):
			j[1].texture = tex
	_thumbing = false


func _swatches(cols: Array, key: String) -> void:
	var g := _grid(8)
	g.add_theme_constant_override("h_separation", 6)
	for hx in cols:
		var h: String = hx
		var b := Button.new()
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(42, 42)
		var on := str(look.get(key, "")).to_lower() == h.to_lower()
		b.add_theme_stylebox_override("normal", UITheme.box(Color.html(h), Color(1, 1, 1, 0.15), 1, 22, 0))
		b.add_theme_stylebox_override("hover", UITheme.box(Color.html(h), UITheme.ACCENT, 2, 22, 0))
		b.add_theme_stylebox_override("pressed", UITheme.box(Color.html(h), Color.WHITE, 3, 22, 0))
		b.button_pressed = on
		b.pressed.connect(func(): _apply({key: h}))
		g.add_child(b)


# ------------------------------------------------------------------ look changes

func _with(change: Dictionary) -> Dictionary:
	var v := look.duplicate()
	v.merge(change, true)
	return v


func _same(v: Dictionary) -> bool:
	return JSON.stringify(v, "", true) == JSON.stringify(look, "", true)


func _apply(change: Dictionary, refresh_page := true) -> void:
	look.merge(change, true)
	_rebuild_body()
	if refresh_page:
		show_page(page)


func _set_all(v: Dictionary) -> void:
	var food := str(look.get("food", v.get("food", "")))
	look = v.duplicate()
	look["food"] = food
	_rebuild_body()
	show_page(page)


func randomize_look() -> void:
	var food := str(look.get("food", ""))
	look = WL.random(int(Time.get_ticks_usec()))
	if food != "":
		look["food"] = food
	_rebuild_body()
	show_page(page)


func _rebuild_body() -> void:
	if body:
		UITheme.discard(body)
	body = WP.make_body(look)
	stage.add_child(body)
	body.build(WP.CLOTH)
	_aim()


func _aim() -> void:
	WP.aim(cam, framing, WL.height(look), yaw, zoom)
	if framing == "full":
		cam.position.x -= 0.0
	if body:
		body.rotation.y = 0.0


func finish() -> void:
	if walker_name.strip_edges() == "":
		walker_name = "Riftwalker"
	if not look.has("food"):
		look["food"] = WL.cfg()["foods"][0]
	done.emit(look.duplicate(), walker_name.strip_edges())


# ------------------------------------------------------------------ input

func _stage_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_drag = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = clampf(zoom - 0.08, 0.45, 1.3)
			_aim()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = clampf(zoom + 0.08, 0.45, 1.3)
			_aim()
	elif e is InputEventMouseMotion and _drag:
		yaw -= (e as InputEventMouseMotion).relative.x * 0.01
		_aim()


func _unhandled_key_input(e: InputEvent) -> void:
	var k := e as InputEventKey
	if k == null or not k.pressed or k.echo or _name_edit.has_focus():
		return
	match k.keycode:
		KEY_R:
			randomize_look()
		KEY_F:
			framing = "head" if framing == "full" else "full"
			_aim()
		KEY_Q:
			yaw += 0.3
			_aim()
		KEY_E:
			yaw -= 0.3
			_aim()
		KEY_TAB:
			var ids := PAGES.map(func(p): return p[0])
			show_page(ids[(ids.find(page) + 1) % ids.size()])
		KEY_ENTER, KEY_KP_ENTER:
			finish()
		KEY_ESCAPE:
			cancelled.emit()
		_:
			return
	get_viewport().set_input_as_handled()
