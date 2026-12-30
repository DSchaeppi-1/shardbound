extends Control
## The full-screen character menu, after the owner's reference: tabs along the
## top; what you are on the left, you in the middle wearing what you wear, what
## you carry on the right.
##   Crafting (C)  Inventory (I)  Spells (L)  Engrams (O)  Map (M)  Quests (J)
## Hovering a piece of gear compares it with the one you have on. Click wears or
## eats it, dragging works too, X drops one (Shift: all), R repairs, Z takes apart.
## A shopkeeper opens one more page, "trade", which has no tab.

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const Icons := preload("res://scripts/ui/item_icons.gd")
const Facts := preload("res://scripts/ui/item_facts.gd")
const Craft := preload("res://scripts/magic/spellcraft.gd")
const TABS := [["craft", "CRAFTING", "tab_craft"], ["inventory", "INVENTORY", "tab_all"], ["spells", "SPELLS", "tab_spells"], ["engrams", "ENGRAMS", "tab_engrams"], ["map", "MAP", "recall"], ["quests", "QUESTS", "tab_other"]]
const SIDE_L := ["head", "neck", "hands", "weapon"]
const SIDE_R := ["chest", "legs", "feet", "offhand"]
const FILTERS := [["all", "tab_all", "Everything"], ["gear", "tab_armor", "Armor & weapons"], ["food", "tab_food", "Food"], ["matter", "tab_matter", "Materials"], ["other", "tab_other", "Saddles, arrows & keepsakes"]]
const SORTS := ["type", "rarity", "value", "weight", "name"]
const Trade := preload("res://scripts/npc/trade.gd")
const Sources := preload("res://scripts/items/sources.gd")
const BRANCHES := [["all", "tab_all", "Everything"], ["arms", "tab_arms", "Tools & weapons"], ["armor", "tab_armor", "Armor"], ["food", "tab_food", "Food & drink"], ["craft", "tab_craft", "Materials"], ["saddles", "tab_saddles", "Saddles"]]
const TIERS := [["cantrip", "Cantrips", "Quick, cheap, always at hand"], ["sorcery", "Sorceries", "Stand your ground: a hard blow breaks them"], ["high", "High magic", "Rooted while casting, and it eats reagents"]]
const DIM := Color(0.62, 0.62, 0.6)
const GOOD := Color(0.5, 0.95, 0.5)
const BAD := Color(1.0, 0.45, 0.4)

var hud: Node
var tab := ""
var filter := "all"
var sort := "type"
var branch := "all"
var picked := {"craft": "", "spells": "", "engrams": ""}
var cells: Dictionary = {}          # id -> Button of the page now shown
var hovered := ""
var tip: Control
var back: ColorRect
var body: Control
var header: Control
var footer: Label
var tab_row: HBoxContainer
var head_info: HBoxContainer
var doll: SubViewport
var doll_box: SubViewportContainer
var doll_spin: Node3D
var doll_body: Node3D
var _doll_key := ""
var _dirty := false
var _spin_v := 0.0
var _scroll: ScrollContainer = null
var _keep_scroll := 0
var keeper: Dictionary = {}         # the shopkeeper of the trade page


func setup(h: Node) -> void:
	hud = h
	name = "CharacterMenu"
	theme = UITheme.build()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	back = ColorRect.new()
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sm := ShaderMaterial.new()
	sm.shader = Shader.new()
	sm.shader.code = """shader_type canvas_item;
void fragment() {
	vec2 q = UV - vec2(0.42, 0.45);
	float glow = exp(-dot(q * vec2(1.7, 1.3), q * vec2(1.7, 1.3)) * 5.0);
	vec3 c = mix(vec3(0.030, 0.034, 0.045), vec3(0.135, 0.130, 0.135), glow);
	float grain = fract(sin(dot(floor(FRAGCOORD.xy), vec2(12.98, 78.2))) * 43758.5);
	COLOR = vec4(c + (grain - 0.5) * 0.008, 0.988);
}"""
	back.material = sm
	add_child(back)
	header = _header()
	add_child(header)
	body = Control.new()
	body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	body.offset_left = 40
	body.offset_right = -40
	body.offset_top = 92
	body.offset_bottom = -52
	add_child(body)
	footer = _text("", 13, DIM)
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_top = -40
	footer.offset_bottom = -12
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(footer)
	_build_doll()
	Events.inventory_changed.connect(func() -> void: _dirty = true)
	Events.gear_changed.connect(func() -> void: _dirty = true)
	Events.level_up.connect(func(_l: int) -> void: _dirty = true)


func open(t: String) -> void:
	hide_tip()
	var was := tab
	tab = t
	visible = true
	move_to_front()
	back.visible = t != "map"
	body.visible = t not in ["map", "quests"]
	footer.visible = t != "map"
	if was == "map" and t != "map" and hud.world_map_open():
		hud.toggle_world_map()
	if was == "quests" and t != "quests":
		hud.panel.visible = false
	Sound.play("ui_open" if was == "" else "ui_click", null, 1.0, -8.0)
	match t:
		"map":
			if not hud.world_map_open():
				hud.toggle_world_map()
			if hud.world_map.get_parent() != self:      # under the tabs
				hud.world_map.reparent(self, false)
			move_child(hud.world_map, header.get_index())
			hud.world_map.offset_top = header.offset_bottom
			mouse_filter = Control.MOUSE_FILTER_IGNORE
		"quests":
			mouse_filter = Control.MOUSE_FILTER_STOP
			hud.show_quests()
		_:
			mouse_filter = Control.MOUSE_FILTER_STOP
	_keep_scroll = 0
	refresh()
	hud._set_mouse(false)


func toggle(t: String) -> void:
	if visible and tab == t:
		close()
	else:
		open(t)


func close() -> void:
	if not visible:
		return
	visible = false
	hide_tip()
	var was := tab
	tab = ""
	_clear_shelf()
	if was == "map" and hud.world_map_open():
		hud.toggle_world_map()
	if was == "quests":
		hud.panel.visible = false
		hud._panel_mode = ""
	hud._set_mouse(hud.title_screen == null and not hud.paused())


func step_tab(by: int) -> void:
	if tab == "trade":
		return
	var names: Array = TABS.map(func(t: Array) -> String: return t[0])
	open(names[posmod(names.find(tab) + by, names.size())])


# ------------------------------------------------------------------ small parts

func _text(s: String, size := 14, col := Color(0.93, 0.92, 0.88)) -> Label:
	var l: Label = hud._label(s, size, col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _wrapped(s: String, size: int, col: Color, w: float) -> Label:
	var l := _text(s, size, col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.custom_minimum_size.x = w
	return l


func _pic(tex: Texture2D, size: float, tint := Color.WHITE) -> TextureRect:
	var t := TextureRect.new()
	t.texture = tex
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2.ONE * size
	t.self_modulate = tint
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return t


func _vbox(sep := 6) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


func _hbox(sep := 6) -> HBoxContainer:
	var v := HBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


func _gap() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## A square button; every cell of every page is one.
func _tile(size: float, edge: Color, strong := false) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2.ONE * size
	var fill := Color(edge, 1.0).darkened(0.84)
	b.add_theme_stylebox_override("normal", UITheme.box(Color(fill, 0.92), Color(edge, 0.95 if strong else 0.38), 2 if strong else 1, 5, 3))
	b.add_theme_stylebox_override("hover", UITheme.box(Color(fill.lightened(0.09), 0.98), Color(edge.lightened(0.2), 1.0), 2, 5, 3))
	b.add_theme_stylebox_override("pressed", UITheme.box(Color(edge, 0.35), Color.WHITE, 2, 5, 3))
	b.add_theme_stylebox_override("focus", UITheme.box(Color(0, 0, 0, 0), Color(1, 0.95, 0.75), 2, 5, 3))
	return b


func _fill_tile(b: Button, tex: Texture2D, tint := Color.WHITE, pad := 9.0) -> TextureRect:
	var t := _pic(tex, 0.0, tint)
	b.add_child(t)
	t.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, int(pad))
	return t


func _corner(b: Button, s: String, col: Color, right := true, bottom := true) -> void:
	var l := _text(s, 12, col)
	b.add_child(l)
	l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 4)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if right else HORIZONTAL_ALIGNMENT_LEFT
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM if bottom else VERTICAL_ALIGNMENT_TOP


func _plain(text: String, cb: Callable, size := 14) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.pressed.connect(cb)
	return b


func _panel(margin := 14) -> PanelContainer:
	var c := PanelContainer.new()
	c.add_theme_stylebox_override("panel", UITheme.box(Color(0.045, 0.05, 0.065, 0.82), Color(UITheme.ACCENT, 0.2), 1, 8, margin))
	return c


# ------------------------------------------------------------------ header

func _header() -> Control:
	var h := Control.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	h.offset_bottom = 74
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var strip := ColorRect.new()
	strip.color = Color(0.02, 0.022, 0.03, 0.94)
	strip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.add_child(strip)
	var line := ColorRect.new()
	line.color = Color(UITheme.ACCENT, 0.4)
	line.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	line.offset_top = -1
	h.add_child(line)
	tab_row = _hbox(4)
	tab_row.position = Vector2(36, 13)
	h.add_child(tab_row)
	head_info = _hbox(18)
	head_info.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	head_info.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	head_info.offset_right = -36
	head_info.alignment = BoxContainer.ALIGNMENT_END
	head_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(head_info)
	return h


func _fill_header() -> void:
	for c in tab_row.get_children() + head_info.get_children():
		c.queue_free()
	tab_row.add_child(_key_hint("LB"))
	for t: Array in TABS:
		var on: bool = t[0] == tab
		var b := Button.new()
		b.text = "  " + str(t[1])
		b.focus_mode = Control.FOCUS_NONE
		b.icon = Icons.glyph(t[2])
		b.add_theme_constant_override("icon_max_width", 22)
		b.add_theme_font_size_override("font_size", 17)
		var col := UITheme.ACCENT if on else Color(0.62, 0.63, 0.65)
		for st: String in ["normal", "hover", "pressed"]:
			var sb: StyleBoxFlat = UITheme.box(Color(UITheme.ACCENT, 0.1) if on else Color(1, 1, 1, 0.05 if st == "hover" else 0.0), UITheme.ACCENT, 0, 3, 10)
			sb.border_width_bottom = 3 if on else 0
			b.add_theme_stylebox_override(st, sb)
		for k: String in ["font_color", "icon_normal_color"]:
			b.add_theme_color_override(k, col)
		for k: String in ["font_hover_color", "icon_hover_color", "icon_pressed_color"]:
			b.add_theme_color_override(k, col.lightened(0.35))
		var id := str(t[0])
		b.pressed.connect(func() -> void: open(id))
		tab_row.add_child(b)
	tab_row.add_child(_key_hint("RB"))
	var need := GameData.xp_for_level(GameState.level)
	var lv := _vbox(3)
	lv.alignment = BoxContainer.ALIGNMENT_CENTER
	var row := _hbox(8)
	row.add_child(_text("LEVEL %d" % GameState.level, 17, Color(1, 0.9, 0.6)))
	row.add_child(_gap())
	row.add_child(_text("%d / %d" % [GameState.xp, need], 12, DIM))
	lv.add_child(row)
	var bar: ProgressBar = hud._bar(Color(0.55, 0.75, 1.0))
	bar.custom_minimum_size = Vector2(190, 6)
	bar.max_value = need
	bar.value = GameState.xp
	lv.add_child(bar)
	head_info.add_child(lv)
	for v: Array in [["coin", "%d" % GameState.coins, "tallies, the coin of the Gilded Tally", Color(1.0, 0.82, 0.4)], ["tab_engrams", "%d" % GameState.engram_points, "engram points to spend", Color(0.65, 0.85, 1.0)],
			["stat_weight", "%.1f / %.0f" % [GameState.carry_weight(), GameState.max_carry()], "carried", BAD if GameState.overloaded() else Color(0.9, 0.88, 0.8)]]:
		var box := _hbox(6)
		box.tooltip_text = v[2]
		box.add_child(_pic(Icons.glyph(v[0]), 24, v[3]))
		var l := _text(v[1], 17, v[3])
		box.add_child(l)
		head_info.add_child(box)


func _key_hint(s: String) -> Label:
	var l := _text(s, 12, Color(0.75, 0.75, 0.72))
	l.add_theme_stylebox_override("normal", UITheme.box(Color(1, 1, 1, 0.07), Color(1, 1, 1, 0.25), 1, 5, 5))
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.visible = not Input.get_connected_joypads().is_empty()
	return l


# ------------------------------------------------------------------ pages

func refresh() -> void:
	_dirty = false
	if not visible:
		return
	if _scroll and is_instance_valid(_scroll):
		_keep_scroll = _scroll.scroll_vertical
	_scroll = null
	hide_tip()
	_fill_header()
	if doll_box.get_parent():
		doll_box.get_parent().remove_child(doll_box)
	for c in body.get_children():
		body.remove_child(c)
		c.queue_free()
	cells = {}
	doll.render_target_update_mode = SubViewport.UPDATE_ALWAYS if tab == "inventory" else SubViewport.UPDATE_DISABLED
	match tab:
		"inventory": _page_inventory()
		"craft": _page_craft()
		"spells": _page_spells()
		"engrams": _page_engrams()
		"trade": _page_trade()
		"quests": footer.text = "Esc  close"
	if _scroll:
		var keep := _keep_scroll
		var s := _scroll
		(func() -> void:
			if is_instance_valid(s):
				s.scroll_vertical = keep).call_deferred()


func _process(dt: float) -> void:
	if not visible:
		return
	if _dirty:
		refresh()
	if tab == "inventory" and doll_body:
		_spin_v = lerpf(_spin_v, Input.get_axis("look_left", "look_right") * 2.5, clampf(dt * 6.0, 0.0, 1.0))
		doll_spin.rotation.y += _spin_v * dt
		doll_body.animate(dt, 0.0, true)


func _input(e: InputEvent) -> void:
	if not visible or tab == "map":
		if visible and e is InputEventJoypadButton and e.pressed and e.button_index in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
			step_tab(-1 if e.button_index == JOY_BUTTON_LEFT_SHOULDER else 1)
			get_viewport().set_input_as_handled()
		return
	if e is InputEventJoypadButton and e.pressed:
		match e.button_index:
			JOY_BUTTON_LEFT_SHOULDER: step_tab(-1)
			JOY_BUTTON_RIGHT_SHOULDER: step_tab(1)
			JOY_BUTTON_B: close()
			JOY_BUTTON_X: _drop(hovered, false)
			JOY_BUTTON_Y: _repair(hovered)
			_: return
		get_viewport().set_input_as_handled()
	elif e is InputEventKey and e.pressed and not e.echo and tab in ["inventory", "trade"] and hovered != "":
		var k: int = e.physical_keycode if e.physical_keycode != 0 else e.keycode
		if tab == "trade":
			return
		if k == KEY_Z:
			_salvage(hovered)
		elif k >= KEY_2 and k <= KEY_6 and GameState.slot_of(hovered) == "weapon":
			GameState.set_bar(k - KEY_2, hovered)
			Events.say("%s is on key %d" % [GameState.piece_name(hovered), k - KEY_0])
		elif k == KEY_X:
			_drop(hovered, e.shift_pressed)
		elif k == KEY_R:
			_repair(hovered)
		elif k == KEY_T:
			GameState.temper(hovered)
		elif k in [KEY_1, KEY_2, KEY_3, KEY_4] and _eats(hovered):
			GameState.set_quick(k - KEY_1, hovered)
		else:
			return
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ inventory

func _page_inventory() -> void:
	footer.text = "Click  wear / take off / eat / read      X  drop one   Shift+X  all      R  repair      T  temper      Z  take apart      1-4  food on a quick key      2-6  weapon on a key      Drag the figure to turn it      I / Esc  close"
	var row := _hbox(26)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	body.add_child(row)
	var left := _vbox(9)
	left.custom_minimum_size.x = 232
	row.add_child(left)
	_stats(left)
	row.add_child(_doll_side())
	row.add_child(_pack())
	row.add_child(_drop_strip())


func _stats(into: VBoxContainer) -> void:
	var w := GameState.walker()
	into.add_child(_text(str(w.get("name", "Riftwalker")), 24, Color(1, 0.9, 0.6)))
	into.add_child(_wrapped(str(w.get("title", w.get("role", ""))), 13, DIM, 226))
	var a := GameState.armor()
	for s: Array in [["stat_health", "Health", "%.0f / %.0f" % [GameState.health, GameState.max_health], Color(0.95, 0.4, 0.38)],
			["stat_stamina", "Stamina", "%.0f" % GameState.stamina, Color(0.95, 0.8, 0.35)],
			["stat_mana", "Mana", "%.0f / %.0f" % [GameState.mana, GameState.max_mana()], Color(0.45, 0.7, 1.0)],
			["stat_armor", "Armor", "%.0f   (%.0f%% less harm)" % [a, (1.0 - GameState.armor_mult()) * 100.0], Color(0.75, 0.8, 0.88)],
			["stat_damage", "Damage", "%.0f" % GameState.weapon_damage(), Color(1.0, 0.62, 0.35)],
			["stat_speed", "Attack speed", "%.2f a second" % GameState.attack_speed(), Color(0.95, 0.9, 0.7)],
			["stat_power", "Spell power", "%.0f%%" % (GameState.spell_power() * 100.0), Color(0.78, 0.6, 1.0)],
			["stat_harvest", "Harvest", "%.0f%%" % (GameState.walker_bonus("harvest") * 100.0), Color(0.6, 0.85, 0.5)]]:
		var r := _hbox(11)
		var disc := PanelContainer.new()
		disc.add_theme_stylebox_override("panel", UITheme.box(Color(Color(s[3]).darkened(0.78), 0.95), Color(s[3], 0.6), 1, 19, 7))
		disc.add_child(_pic(Icons.glyph(s[0]), 22, s[3]))
		r.add_child(disc)
		var v := _vbox(-2)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.add_child(_text(s[1], 12, DIM))
		v.add_child(_text(s[2], 15))
		r.add_child(v)
		into.add_child(r)
	for k: String in GameState.enchants:
		var e: Dictionary = GameState.enchants[k]
		var id := str(e["id"])
		var r := _hbox(8)
		r.add_child(_pic(Icons.glyph(id), 20, Craft.color(id)))
		r.add_child(_text("%s  %d:%02d" % [Craft.def(id).get("name", id), int(e["t"]) / 60, int(e["t"]) % 60], 13, Craft.color(id).lightened(0.3)))
		into.add_child(r)
	for c: String in GameState.meals:
		var m: Dictionary = GameState.meals[c]
		var left := GameState.meal_left(c)
		var mr := _hbox(8)
		mr.add_child(_pic(Icons.icon(m["id"]), 20))
		mr.add_child(_text("%s  %d:%02d" % [GameData.item_name(m["id"]), int(left) / 60, int(left) % 60], 13, Color(0.75, 0.95, 0.65)))
		mr.tooltip_text = "\n".join(GameState.Kitchen.effects(m["id"]))
		into.add_child(mr)
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	into.add_child(sp)
	into.add_child(_text("QUICK FOOD", 12, DIM))
	var q := _hbox(6)
	for i in 4:
		var id := str(GameState.quick[i])
		var b := _tile(52, Color(0.7, 0.85, 0.5) if id != "" else Color(0.5, 0.5, 0.5))
		if id != "":
			var pic := _fill_tile(b, Icons.icon(id))
			var n := GameState.count(id)
			pic.modulate.a = 1.0 if n > 0 else 0.3
			_corner(b, str(n), Color.WHITE)
		_corner(b, ["X", ",", ".", "/"][i], Color(1, 0.88, 0.55), false, false)
		b.tooltip_text = "Drop food here. X alone eats whatever is best if this is empty." if i == 0 else "Drop food here"
		b.pressed.connect(func() -> void: GameState.set_quick(i, ""))
		b.set_drag_forwarding(Callable(), func(_at: Vector2, d: Variant) -> bool: return d is Dictionary and _eats(str(d.get("item", ""))),
			func(_at: Vector2, d: Variant) -> void: GameState.set_quick(i, str(d["item"])))
		q.add_child(b)
	into.add_child(q)


func _eats(id: String) -> bool:
	return str(GameData.items.get(id, {}).get("type", "")) == "food"


func _doll_side() -> Control:
	var row := _hbox(10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side: Array in [SIDE_L, SIDE_R]:
		var col := _vbox(16)
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		for s: String in side:
			col.add_child(_slot(s))
		row.add_child(col)
		if side == SIDE_L:
			var frame := _vbox(4)
			frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			doll_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
			frame.add_child(doll_box)
			_dress_doll()
			if GameState.worn_outfit != "":
				frame.add_child(_wrapped("The %s outfit is worn over your armor. Its envoy can take it off you again." % GameData.guild_name(GameState.worn_outfit), 12, DIM, 200))
			row.add_child(frame)
	return row


func _slot(s: String) -> Control:
	var id := GameState.worn(s)
	var relic := s == "neck" and id == "" and GameState.equipped_artifact != ""
	var v := _vbox(3)
	var b := _tile(84, Facts.color(id) if id != "" else (Color(1, 0.8, 0.4) if relic else Color(0.5, 0.52, 0.56)), id != "" or relic)
	if id != "":
		_fill_tile(b, Icons.icon(id), Color.WHITE, 11)
		_wear_bar(b, id)
		_hover(b, id, true)
	elif relic:
		_fill_tile(b, Icons.glyph("relic"), Color(1, 0.8, 0.4), 13)
		b.tooltip_text = "Relic: %s" % GameState.artifact_name(GameState.equipped_artifact)
	else:
		_fill_tile(b, Icons.glyph("slot_" + s), Color(1, 1, 1, 0.16), 17)
	b.pressed.connect(func() -> void:
		if id != "":
			GameState.unequip(s)
		elif relic:
			GameState.wear_relic(GameState.equipped_artifact))
	b.set_drag_forwarding(func(_at: Vector2) -> Variant: return _drag(id) if id != "" else null,
		func(_at: Vector2, d: Variant) -> bool: return d is Dictionary and GameState.slot_of(str(d.get("item", ""))) == s,
		func(_at: Vector2, d: Variant) -> void:
			if GameState.worn(s) != str(d["item"]):
				GameState.equip(str(d["item"])))
	v.add_child(b)
	var l := _text(str(Facts.SLOTS[s]).to_upper(), 10, DIM)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	return v


func _wear_bar(b: Button, id: String) -> void:
	var d := GameState.durability(id)
	if d >= 0.995:
		return
	var bar := ColorRect.new()
	bar.color = Color(0.45, 0.9, 0.45) if d > 0.5 else (Color(1, 0.8, 0.3) if d > 0.2 else BAD)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(bar)
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.anchor_right = maxf(d, 0.04)
	bar.offset_left = 5
	bar.offset_right = -5 if d > 0.15 else 5
	bar.offset_top = -7
	bar.offset_bottom = -4


func _drag(id: String) -> Dictionary:
	var pic := _pic(Icons.icon(id), 56)
	pic.modulate.a = 0.85
	set_drag_preview(pic)
	hide_tip()
	return {"item": id}


static func _group(id: String) -> String:
	if GameState.is_gear(id):
		return "gear"
	match str(GameData.items.get(id, {}).get("type", "")):
		"food": return "food"
		"saddle", "ammo": return "other"
	return "other" if id.ends_with("sigil") or id.ends_with("trophy") else "matter"


func _carried() -> Array:
	var ids: Array = GameState.inventory.keys().filter(func(k: String) -> bool: return GameState.count(k) > 0 and (filter == "all" or _group(k) == filter))
	var order := ["gear", "food", "matter", "other"]
	var key := func(k: String) -> Array:
		match sort:
			"rarity": return [-GameState.quality(k) if GameState.is_gear(k) else 1, order.find(_group(k))]
			"weight": return [-GameState.piece(k, "weight") * GameState.count(k), 0]
			"value": return [-Trade.worth(k) * GameState.count(k), 0]
			"name": return [0, 0]
		return [order.find(_group(k)), Facts.SLOTS.keys().find(GameState.slot_of(k))]
	ids.sort_custom(func(a: String, b: String) -> bool:
		var ka: Array = key.call(a)
		var kb: Array = key.call(b)
		if ka[0] != kb[0]:
			return ka[0] < kb[0]
		if ka[1] != kb[1]:
			return ka[1] < kb[1]
		return GameData.item_name(a) < GameData.item_name(b))
	return ids


func _tabs(list: Array, now: String, pick: Callable) -> HBoxContainer:
	var row := _hbox(6)
	for f: Array in list:
		var on: bool = f[0] == now
		var b := _tile(44, UITheme.ACCENT if on else Color(0.55, 0.56, 0.6), on)
		_fill_tile(b, Icons.glyph(f[1]), UITheme.ACCENT if on else Color(0.7, 0.7, 0.7), 8)
		b.tooltip_text = f[2]
		var id := str(f[0])
		b.pressed.connect(func() -> void:
			_keep_scroll = 0
			_scroll = null
			pick.call(id)
			refresh())
		row.add_child(b)
	return row


func _pack() -> Control:
	var p := _panel()
	p.custom_minimum_size.x = 556
	var v := _vbox(10)
	p.add_child(v)
	var top := _tabs(FILTERS, filter, func(id: String) -> void: filter = id)
	top.add_child(_gap())
	v.add_child(top)
	var title := ""
	for f: Array in FILTERS:
		if f[0] == filter:
			title = str(f[2]).to_upper()
	var ids := _carried()
	var tr := _hbox()
	tr.add_child(_text(title, 18, Color(1, 0.9, 0.6)))
	tr.add_child(_gap())
	tr.add_child(_text("%d kinds" % ids.size(), 13, DIM))
	v.add_child(tr)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_scroll)
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 7)
	grid.add_theme_constant_override("v_separation", 7)
	grid.add_to_group("inventory_grid")
	_scroll.add_child(grid)
	for id: String in ids:
		grid.add_child(_item_cell(id))
	var relics: Array = []
	if filter in ["all", "gear"]:                      # relics are worn round the neck, but weigh nothing
		for a: String in GameState.artifacts:
			var on := GameState.equipped_artifact == a
			var b := _tile(98, Color(1, 0.8, 0.4), on)
			_fill_tile(b, Icons.glyph("relic"), Color(1, 0.8, 0.4), 10)
			b.tooltip_text = "Relic: %s" % GameState.artifact_name(a)
			b.pressed.connect(func() -> void: GameState.wear_relic(a))
			relics.append(b)
	if not relics.is_empty():
		var rr := _hbox(7)
		rr.add_child(_text("RELICS", 12, DIM))
		for b: Button in relics:
			b.custom_minimum_size = Vector2(56, 56)
			rr.add_child(b)
		v.add_child(rr)
	if ids.is_empty():
		v.add_child(_text("Nothing of this kind yet.", 14, DIM))
	var foot := _hbox(8)
	foot.add_child(_text("SORT BY", 12, DIM))
	for s: String in SORTS:
		var b := Button.new()
		b.flat = true
		b.text = s.to_upper()
		b.add_theme_font_size_override("font_size", 13)
		b.add_theme_color_override("font_color", UITheme.ACCENT if s == sort else Color(0.7, 0.7, 0.68))
		b.pressed.connect(func() -> void:
			sort = s
			refresh())
		foot.add_child(b)
	v.add_child(foot)
	return p


func _item_cell(id: String) -> Button:
	var on := GameState.is_gear(id) and GameState.worn(GameState.slot_of(id)) == id
	var b := _tile(98, Facts.color(id), on)
	_fill_tile(b, Icons.icon(id), Color.WHITE, 7 if GameState.is_gear(id) else 15)
	var n := GameState.count(id)
	if n > 1:
		_corner(b, str(n), Color.WHITE)
	if on:
		_corner(b, "WORN" if GameState.slot_of(id) != "weapon" else "IN HAND", Color(1, 0.88, 0.55), false, false)
	if GameState.is_gear(id):
		_wear_bar(b, id)
	b.pressed.connect(func() -> void: use(id))
	b.set_drag_forwarding(func(_at: Vector2) -> Variant: return _drag(id), Callable(), Callable())
	_hover(b, id, false)
	cells[id] = b
	return b


## What a click does with a carried thing.
func use(id: String) -> void:
	if GameData.items.get(id, {}).get("type", "") == "book":
		hud.open_book(str(GameData.items[id]["book"]))
	elif GameState.is_gear(id):
		GameState.equip(id)
		Sound.play("ui_confirm", null, 1.0, -8.0)
	elif _eats(id):
		GameState.eat(id)
		Events.say("Ate " + GameData.item_name(id))
	else:
		Events.say(Facts.about(id) if Facts.about(id) != "" else "%s: a material" % GameData.item_name(id))


func _drop(id: String, all: bool) -> void:
	var p := get_tree().get_first_node_in_group("player")
	var n := GameState.count(id)
	if id == "" or n < 1 or p == null:
		return
	if id.ends_with("sigil") or id.ends_with("trophy"):
		Events.say("You would never get another one")
		return
	if GameState.is_keepsake(id):
		Events.say("You keep your books")
		return
	n = n if all else 1
	if GameState.remove_item(id, n):
		load("res://scripts/player/dropped_sack.gd").drop(p, id, n)
		Events.say("Dropped %d %s" % [n, GameData.item_name(id)])


func _repair(id: String) -> void:
	if not GameState.is_gear(id) or GameState.durability(id) >= 1.0:
		return
	if not GameState.repair(id):
		var parts: Array = []
		var c := GameState.repair_cost(id)
		for k: String in c:
			parts.append("%d %s" % [c[k], GameData.item_name(k)])
		Events.say("Repairing it takes %s" % ", ".join(parts))


func _salvage(id: String) -> void:
	if not GameState.is_gear(id):
		return
	if GameState.worn(GameState.slot_of(id)) == id:
		Events.say("Take it off first")
	else:
		GameState.salvage(id)


func _drop_strip() -> Control:
	var b := Button.new()
	b.custom_minimum_size = Vector2(86, 0)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_stylebox_override("normal", UITheme.box(Color(0.1, 0.05, 0.05, 0.6), Color(0.8, 0.35, 0.3, 0.45), 1, 8, 8))
	b.add_theme_stylebox_override("hover", UITheme.box(Color(0.2, 0.07, 0.06, 0.75), Color(1, 0.45, 0.4, 0.9), 1, 8, 8))
	var v := _vbox(8)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.add_child(_pic(Icons.glyph("drop"), 34, Color(0.95, 0.55, 0.5)))
	var l := _text("DROP", 15, Color(0.95, 0.6, 0.55))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	var l2 := _text("drag here\nto drop all", 11, DIM)
	l2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l2)
	b.set_drag_forwarding(Callable(), func(_at: Vector2, d: Variant) -> bool: return d is Dictionary and d.has("item"),
		func(_at: Vector2, d: Variant) -> void: _drop(str(d["item"]), true))
	return b


# ------------------------------------------------------------------ the figure

func _build_doll() -> void:
	doll_box = SubViewportContainer.new()
	doll_box.stretch = true
	doll_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	doll = SubViewport.new()
	doll.own_world_3d = true
	doll.transparent_bg = true
	doll.msaa_3d = Viewport.MSAA_4X
	doll.render_target_update_mode = SubViewport.UPDATE_DISABLED
	doll_box.add_child(doll)
	var cam := Camera3D.new()
	cam.fov = 27
	cam.position = Vector3(0, 1.12, 5.1)
	cam.rotation.x = -0.03
	doll.add_child(cam)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.66, 0.78)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	we.environment = env
	doll.add_child(we)
	for l: Array in [[Vector3(-0.55, -0.6, 0), Color(1.0, 0.94, 0.85), 1.15], [Vector3(-0.3, 2.5, 0), Color(0.5, 0.65, 1.0), 0.9]]:
		var d := DirectionalLight3D.new()
		d.rotation = l[0]
		d.light_color = l[1]
		d.light_energy = l[2]
		doll.add_child(d)
	doll_spin = Node3D.new()
	doll_spin.rotation.y = 0.35
	doll.add_child(doll_spin)
	var disc := MeshInstance3D.new()
	var cy := CylinderMesh.new()
	cy.top_radius = 0.62
	cy.bottom_radius = 0.7
	cy.height = 0.08
	cy.radial_segments = 48
	disc.mesh = cy
	disc.position.y = -0.04
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.2, 0.2, 0.23)
	m.roughness = 0.6
	disc.material_override = m
	doll.add_child(disc)
	doll_box.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT:
			doll_spin.rotation.y += e.relative.x * 0.011)


func _dress_doll() -> void:
	var p := get_tree().get_first_node_in_group("player")
	if p == null:
		return
	var key := "%s|%s|%s" % [GameState.riftwalker_id, GameState.worn_outfit, Settings.get_value("character_model")]
	if key != _doll_key or doll_body == null:
		_doll_key = key
		if doll_body:
			doll_body.queue_free()
		doll_body = p._new_body()
		doll_spin.add_child(doll_body)
		var c: Array = GameState.walker().get("color", [0.8, 0.8, 0.8])
		doll_body.build(Color(c[0], c[1], c[2]))
		if GameState.worn_outfit != "":
			doll_body.dress(GameData._load("outfits.json").get(GameState.worn_outfit, {}))
	if GameState.worn_outfit == "":
		doll_body.wear(GameState.gear)
	doll_body.set_held(GameState.equipped)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and doll_box and is_instance_valid(doll_box) and doll_box.get_parent() == null:
		doll_box.free()


# ------------------------------------------------------------------ tooltips

func _hover(b: Button, id: String, worn_one: bool) -> void:
	var on := func() -> void:
		hovered = id
		show_tip(b, id, worn_one)
	var off := func() -> void:
		if hovered == id:
			hovered = ""
			hide_tip()
	b.mouse_entered.connect(on)
	b.focus_entered.connect(on)
	b.mouse_exited.connect(off)
	b.focus_exited.connect(off)


func hide_tip() -> void:
	if tip and is_instance_valid(tip):
		tip.queue_free()
	tip = null
	hovered = ""


## The hovered item, and beside it what you have on in that place.
func show_tip(at: Control, id: String, worn_one := false) -> void:
	if tip and is_instance_valid(tip):
		tip.queue_free()
	hovered = id
	var row := _hbox(8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var slot := GameState.slot_of(id)
	var other := GameState.worn(slot) if slot != "" else ""
	if other != "" and other != id and not worn_one:
		row.add_child(_card(other, "", "WORN NOW"))
	row.add_child(_card(id, other if other != id else "", "WORN NOW" if other == id else ""))
	tip = row
	add_child(row)
	row.reset_size()
	var r := at.get_global_rect()
	var s := row.get_combined_minimum_size()
	var x := r.position.x - s.x - 10.0
	if x < 12.0:
		x = r.end.x + 10.0
	row.global_position = Vector2(clampf(x, 12.0, maxf(12.0, size.x - s.x - 12.0)), clampf(r.position.y - 20.0, 84.0, maxf(84.0, size.y - s.y - 50.0)))


func _card(id: String, against: String, flag: String) -> Control:
	var col := Facts.color(id)
	var c := PanelContainer.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_theme_stylebox_override("panel", UITheme.box(Color(0.03, 0.033, 0.045, 0.97), Color(col, 0.75), 1, 7, 13))
	c.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var v := _vbox(4)
	c.add_child(v)
	if flag != "":
		v.add_child(_text(flag, 11, Color(1, 0.85, 0.5)))
	var top := _hbox(10)
	top.add_child(_pic(Icons.icon(id), 42))
	var nm := _vbox(-1)
	nm.add_child(_text(GameState.piece_name(id), 17, Color(1, 0.98, 0.93)))
	nm.add_child(_text(Facts.kind(id), 13, col))
	top.add_child(nm)
	v.add_child(top)
	v.add_child(HSeparator.new())
	_number_rows(v, id, against)
	var facts := _vbox(1)
	if GameState.is_gear(id):
		var d := GameState.durability(id)
		facts.add_child(_text("Durability %d%%%s" % [ceili(d * 100.0), "  - worn out, half as good" if d <= 0.0 else ""], 13, DIM if d > 0.2 else BAD))
	var lv := int(GameData.recipe_for(id).get("level", 0))
	if lv > 1 and GameState.is_gear(id):
		facts.add_child(_text("Engram level %d" % lv, 13, DIM))
	if GameState.is_gear(id) and not (GameState.made.get(id, {}).get("mods", {}) as Dictionary).is_empty():
		_mods_line(facts, id)
	var w := Trade.worth(id)
	if w >= 1.0:
		facts.add_child(_text("Worth %.0f %s%s" % [w, "tally" if roundi(w) == 1 else "tallies", "   (%.0f)" % (w * GameState.count(id)) if GameState.count(id) > 1 else ""], 13, Color(0.9, 0.78, 0.45)))
	facts.add_child(_text("Weight %.1f%s" % [GameState.piece(id, "weight") * maxi(1, GameState.count(id)), "   (%d)" % GameState.count(id) if GameState.count(id) > 1 else ""], 13, DIM))
	v.add_child(facts)
	var about := Facts.about(id)
	for line: String in GameState.Kitchen.effects(id):
		v.add_child(_wrapped(line, 13, GOOD, 230))
	if about != "" and not GameState.is_gear(id) or id == "torch":
		v.add_child(_wrapped(about, 13, Color(0.8, 0.79, 0.74), 230))
	var set_text := Facts.set_line(id)
	if set_text != "":
		v.add_child(_wrapped(set_text, 12, Color(0.6, 0.85, 1.0), 230))
	c.custom_minimum_size.x = 232
	return c


## How each number came out against the plan: "Damage +12%   Speed -3%".
func _mods_line(into: VBoxContainer, id: String) -> void:
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 0)
	var mods: Dictionary = GameState.made[id]["mods"]
	for k: String in mods:
		var d := (float(mods[k]) - 1.0) * 100.0
		g.add_child(_text("%s %+.0f%%" % [{"power": "Bonuses", "wear": "Durability", "weight": "Lightness"}.get(k, k.capitalize()), d], 11, GOOD.darkened(0.1) if d > 0.5 else (BAD.lightened(0.1) if d < -0.5 else DIM)))
	into.add_child(_text("Made against the plan", 11, DIM))
	into.add_child(g)


## Stat lines; against = another item, whose numbers give the green and red.
func _number_rows(v: VBoxContainer, id: String, against := "", plan := false) -> void:
	var mine := Facts.numbers(id, plan)
	var theirs := Facts.numbers(against) if against != "" else {}
	for k: String in mine.keys() + theirs.keys().filter(func(x: String) -> bool: return not mine.has(x)):
		var n: Array = mine[k] if mine.has(k) else theirs[k]
		var val := float(n[1]) if mine.has(k) else 0.0
		var r := _hbox(10)
		var l := _text(n[0], 14, Color(0.86, 0.85, 0.8) if mine.has(k) else DIM)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(l)
		var range_: Array = n[4] if mine.has(k) else []
		if plan and not range_.is_empty():               # what you could end up with
			r.add_child(_text(str(n[2]) % range_[0] + " to " + str(n[2]) % range_[1], 14, Color.WHITE))
		else:
			r.add_child(_text(str(n[2]) % val if mine.has(k) else "-", 14, Color.WHITE if not k.begins_with("p_") else Color(0.75, 0.6, 1.0)))
		if against != "":
			var d := val - (float(theirs[k][1]) if theirs.has(k) else 0.0)
			var better := (d < 0.0) if n[3] else (d > 0.0)
			var fmt := "%+.2f" if str(n[2]).contains(".2f") else "%+.0f"
			var dl := _text((fmt % d) if absf(d) > 0.004 else "=", 13, DIM if absf(d) <= 0.004 else (GOOD if better else BAD))
			dl.custom_minimum_size.x = 40
			dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			r.add_child(dl)
		v.add_child(r)


# ------------------------------------------------------------------ list pages (crafting, spells, engrams)

## Filters over a scrolling list of titled groups on the left, one thing in
## full on the right.
func _split(top: Control) -> Array:
	var row := _hbox(20)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	body.add_child(row)
	var left := _panel()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var lv := _vbox(10)
	left.add_child(lv)
	if top:
		lv.add_child(top)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lv.add_child(_scroll)
	var list := _vbox(12)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(list)
	row.add_child(left)
	var right := _panel(20)
	right.custom_minimum_size.x = 440
	var rv := _vbox(9)
	right.add_child(rv)
	row.add_child(right)
	return [list, rv, lv]


func _section(list: VBoxContainer, title: String, note: String, col: Color, columns := 12) -> GridContainer:
	var h := _hbox(12)
	h.add_child(_text(title, 17, col))
	h.add_child(_text(note, 12, DIM))
	list.add_child(h)
	var g := GridContainer.new()
	g.columns = columns
	g.add_theme_constant_override("h_separation", 7)
	g.add_theme_constant_override("v_separation", 7)
	list.add_child(g)
	return g


func _pick(page: String, id: String) -> void:
	picked[page] = id
	Sound.play("ui_click", null, 1.0, -10.0)
	refresh()


func _title(rv: VBoxContainer, tex: Texture2D, tint: Color, name_: String, sub: String, sub_col: Color) -> void:
	var top := _hbox(14)
	var b := _tile(84, tint if tint != Color.WHITE else sub_col, true)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.focus_mode = Control.FOCUS_NONE
	_fill_tile(b, tex, tint, 11)
	top.add_child(b)
	var v := _vbox(2)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(_wrapped(name_, 23, Color(1, 0.96, 0.88), 290))
	v.add_child(_wrapped(sub, 14, sub_col, 290))
	top.add_child(v)
	rv.add_child(top)
	rv.add_child(HSeparator.new())


func _needs(rv: VBoxContainer, title: String, needs: Dictionary) -> void:
	rv.add_child(_text(title, 12, DIM))
	for k: String in needs:
		var have := GameState.count(k)
		var r := _hbox(10)
		r.add_child(_pic(Icons.icon(k), 30))
		var l := _text(GameData.item_name(k), 15)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(l)
		r.add_child(_text("%d / %d" % [have, int(needs[k])], 15, GOOD if have >= int(needs[k]) else BAD))
		rv.add_child(r)


func _spring(rv: VBoxContainer) -> void:
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(sp)


## "Learn (8 points)", or why not.
func _learn_button(rv: VBoxContainer, id: String) -> void:
	if GameState.engram(id).has("earned") and not GameState.knows(id):
		rv.add_child(_text("NOT FOR POINTS: IT IS EARNED", 12, DIM))
		rv.add_child(_wrapped(GameState.earned_by(id), 18, Color(1, 0.85, 0.4), 390))
		return
	var why := GameState.engram_block(id)
	var pts := int(GameState.engram(id).get("points", 0))
	var group := str(GameState.engram(id).get("group", ""))
	if group != "":
		rv.add_child(_text("Teaches all five pieces of the set." if group.ends_with("armor") else "Teaches arrows and bolts of this kind.", 13, Color(0.65, 0.85, 1.0)))
	var b := _plain("Learn for %d points" % pts if why == "" else ("Needs %s" % why if why.contains("points") else why), func() -> void:
		if GameState.learn(id):
			refresh(), 18)
	b.name = "Learn"
	b.disabled = why != ""
	b.custom_minimum_size.y = 46
	rv.add_child(b)
	rv.add_child(_text("You have %d engram points. Every level gives more." % GameState.engram_points, 12, DIM))


# ------------------------------------------------------------------ crafting

func _page_craft() -> void:
	footer.text = "Click  choose      Double click  craft it      C / Esc  close"
	var top := _tabs(BRANCHES, branch, func(id: String) -> void: branch = id)
	top.add_child(_gap())
	for k: String in GameState.Smith.SKILLS:
		top.add_child(_skill_badge(k))
	var parts := _split(top)
	var list: VBoxContainer = parts[0]
	var recs: Array = GameData.recipes.filter(func(r: Dictionary) -> bool: return branch == "all" or str(r.get("branch", "")) == branch)
	var ready: Array = recs.filter(func(r: Dictionary) -> bool: return hud._can_craft(r))
	var known: Array = recs.filter(func(r: Dictionary) -> bool: return GameState.knows(r["out"]) and not ready.has(r))
	var rest: Array = recs.filter(func(r: Dictionary) -> bool: return not GameState.knows(r["out"]))
	if picked["craft"] == "" or not recs.any(func(r: Dictionary) -> bool: return r["out"] == picked["craft"]):
		var first: Array = ready + known + rest
		picked["craft"] = str(first[0]["out"]) if not first.is_empty() else ""
	for g: Array in [["Ready to make", "you carry everything it takes", ready, GOOD], ["Known", "something is missing", known, Color(1, 0.9, 0.6)], ["Not learned yet", "learn them on the Engrams page" if branch != "food" else "find what goes into them, and you will know how", rest, DIM]]:
		if (g[2] as Array).is_empty():
			continue
		var grid := _section(list, "%s  (%d)" % [g[0], (g[2] as Array).size()], g[1], g[3])
		grid.add_to_group("recipe_cards")
		for r: Dictionary in g[2]:
			grid.add_child(_recipe_cell(r, g[0]))
	_recipe_page(parts[1], str(picked["craft"]))


## One crafting skill: picture, level, how far to the next.
func _skill_badge(k: String) -> Control:
	var Smith := GameState.Smith
	var lv := GameState.skill_level(k)
	var row := _hbox(8)
	row.tooltip_text = "%s: %s\n%s" % [Smith.SKILLS[k][0], Smith.title(lv), Smith.SKILLS[k][1]]
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(_pic(Icons.glyph(Smith.SKILLS[k][2]), 26, Color(0.95, 0.8, 0.5)))
	var v := _vbox(2)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(_text("%s %d" % [Smith.SKILLS[k][0], GameState.craft_skill(k)], 13))
	var bar: ProgressBar = hud._bar(Color(0.95, 0.75, 0.4))
	bar.custom_minimum_size = Vector2(84, 5)
	bar.min_value = Smith.xp_for(lv)
	bar.max_value = Smith.xp_for(lv + 1)
	bar.value = float(GameState.craft_xp.get(k, 0.0))
	v.add_child(bar)
	row.add_child(v)
	return row


## What this pair of hands can hope for: the skill, and the odds of each quality.
func _odds(rv: VBoxContainer, id: String) -> void:
	var Smith := GameState.Smith
	var k: String = Smith.skill_of(id)
	var lv := GameState.craft_skill(k)
	var h := _hbox(8)
	h.add_child(_pic(Icons.glyph(Smith.SKILLS[k][2]), 20, Color(0.95, 0.8, 0.5)))
	var at_home: float = Smith.command_of(id, lv)
	h.add_child(_text("%s %d  -  %s" % [Smith.SKILLS[k][0], lv, "beyond you for now" if at_home < 0.15 else ("you will manage" if at_home < 0.45 else ("well within your skill" if at_home < 0.85 else "second nature"))], 14, Color(0.95, 0.85, 0.6)))
	rv.add_child(h)
	var o: Array = Smith.odds(id, lv)
	var row := _hbox(10)
	for q in 5:
		row.add_child(_text("%s %s%%" % [GameState.QUALITY[q], ("%.1f" if float(o[q]) < 10.0 else "%.0f") % o[q]], 12, GameState.QUALITY_COLORS[q]))
	rv.add_child(row)


func _recipe_cell(r: Dictionary, how: String) -> Button:
	var id := str(r["out"])
	var b := _tile(78, UITheme.ACCENT if picked["craft"] == id else (GOOD if how == "Ready to make" else Color(0.6, 0.6, 0.62)), picked["craft"] == id)
	var pic := _fill_tile(b, Icons.icon(id), Color.WHITE, 6 if GameState.is_gear(id) else 11)
	if how != "Ready to make":
		pic.modulate = Color(0.75, 0.75, 0.75, 0.85) if how == "Known" else Color(0.4, 0.4, 0.45, 0.65)
	if GameState.count(id) > 0:
		_corner(b, str(GameState.count(id)), Color.WHITE)
	b.tooltip_text = GameData.item_name(id)
	b.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.double_click and hud._can_craft(r):
			GameState.craft(id))
	b.pressed.connect(func() -> void: _pick("craft", id))
	cells[id] = b
	return b


func _recipe_page(rv: VBoxContainer, id: String) -> void:
	if id == "":
		return
	var r := GameData.recipe_for(id)
	_title(rv, Icons.icon(id), Color.WHITE, GameData.item_name(id) + ("  x%d" % int(r.get("count", 1)) if int(r.get("count", 1)) > 1 else ""),
		str(Facts.SLOTS[GameState.slot_of(id)]) if GameState.is_gear(id) else Facts.kind(id), UITheme.ACCENT)
	if GameState.is_gear(id):
		var mine: Array = GameState.inventory.keys().filter(func(k: String) -> bool: return GameState.base_of(k) == id)
		if not mine.is_empty():
			mine.sort_custom(func(x: String, y: String) -> bool: return GameState.Smith.score(GameState.made.get(x, {})) > GameState.Smith.score(GameState.made.get(y, {})))
			rv.add_child(_text("You have %d. The best: %s, %s" % [mine.size(), GameState.piece_name(mine[0]), GameState.QUALITY[GameState.quality(mine[0])].to_lower()], 13, Facts.color(mine[0])))
	_number_rows(rv, id, GameState.worn(GameState.slot_of(id)) if GameState.is_gear(id) else "", true)
	if Facts.set_line(id) != "":
		rv.add_child(_wrapped(Facts.set_line(id), 13, Color(0.6, 0.85, 1.0), 390))
	var about := Facts.about(id)
	if about != "" and not GameState.is_gear(id):
		rv.add_child(_wrapped(about, 13, Color(0.8, 0.79, 0.74), 390))
	for line: String in GameState.Kitchen.effects(id):
		rv.add_child(_text(line, 15, GOOD))
	rv.add_child(HSeparator.new())
	_needs(rv, "TAKES", r["needs"])
	for k: String in r["needs"]:                # where to get what is missing
		if GameState.count(k) < int(r["needs"][k]) and Sources.text(k) != "":
			rv.add_child(_wrapped("%s: %s" % [GameData.item_name(k), Sources.text(k)], 13, Color(0.65, 0.85, 1.0), 390))
	var st := str(r.get("station", ""))
	if st != "":
		var near := GameState.near_station(st)
		rv.add_child(_text("At a burning %s%s" % [str(GameData.building["pieces"].get(st, {}).get("name", st)).to_lower(), "" if near else ": none near you"], 14, GOOD if near else BAD))
	if GameState.is_gear(id):
		_odds(rv, id)
		rv.add_child(_wrapped("Every number lands somewhere in its range; practice lifts both ends. Rare and finer pieces carry bonuses of their own.", 12, DIM, 390))
	_spring(rv)
	if r.get("found", false) and not GameState.knows(id):
		rv.add_child(_text("You will know how once you have held all of it.", 14, DIM))
		return
	if not GameState.knows(id):
		_learn_button(rv, id)
		return
	var row := _hbox(8)
	for n: int in [1, 5] if not GameState.is_gear(id) else [1]:
		var b := _plain("Craft" if n == 1 else "Craft %d" % n, func() -> void:
			for i in n:
				if not GameState.craft(id):
					break
			refresh(), 18)
		if n == 1:
			b.name = "Craft"
		b.custom_minimum_size = Vector2(0, 46)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.disabled = not hud._can_craft(r)
		row.add_child(b)
	rv.add_child(row)


# ------------------------------------------------------------------ engrams

func _page_engrams() -> void:
	footer.text = "Click  choose      Double click  learn it      Spells are learned on the Spells page, with the same points      O / Esc  close"
	if branch == "food":                   # dishes are found, not learned: no tab for them here
		branch = "all"
	var parts := _split(_tabs(BRANCHES.filter(func(b: Array) -> bool: return b[0] != "food"), branch, func(id: String) -> void: branch = id))
	var list: VBoxContainer = parts[0]
	var recs: Array = GameData.recipes.filter(func(r: Dictionary) -> bool: return not r.get("found", false) and (branch == "all" or str(r.get("branch", "")) == branch))
	recs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var la := int(a.get("level", 1))
		var lb := int(b.get("level", 1))
		return la < lb if la != lb else str(a["out"]) < str(b["out"]))
	if picked["engrams"] == "" or not recs.any(func(r: Dictionary) -> bool: return r["out"] == picked["engrams"]):
		picked["engrams"] = ""
		for r: Dictionary in recs:
			if picked["engrams"] == "" and GameState.engram_block(r["out"]) == "":
				picked["engrams"] = str(r["out"])
		if picked["engrams"] == "":
			picked["engrams"] = str(recs[0]["out"])
	var bands := [[1, 5], [6, 10], [11, 15], [16, 20], [21, 25], [26, 30], [31, 99]]
	for band: Array in bands:
		var here: Array = recs.filter(func(r: Dictionary) -> bool: return int(r.get("level", 1)) >= int(band[0]) and int(r.get("level", 1)) <= int(band[1]))
		if here.is_empty():
			continue
		var reached := GameState.level >= int(band[0])
		var grid := _section(list, "Level %d%s" % [band[0], " and up" if int(band[1]) == 99 else " to %d" % band[1]], "" if reached else "not there yet", Color(1, 0.9, 0.6) if reached else DIM)
		for r: Dictionary in here:
			grid.add_child(_engram_cell(str(r["out"]), "engrams", Icons.icon(r["out"]), Color.WHITE))
	var id := str(picked["engrams"])
	var rv: VBoxContainer = parts[1]
	var e := GameState.engram(id)
	_title(rv, Icons.icon(id), Color.WHITE, GameData.item_name(id), "Known" if GameState.knows(id) else "Engram, level %d" % int(e.get("level", 1)), GOOD if GameState.knows(id) else UITheme.ACCENT)
	_number_rows(rv, id, "", true)
	if Facts.set_line(id) != "":
		rv.add_child(_wrapped(Facts.set_line(id), 13, Color(0.6, 0.85, 1.0), 390))
	if e.has("rep"):
		rv.add_child(_text("Taught to friends of %s (%d / %d reputation)" % [GameData.guild_name(e["guild"]), int(GameState.reputation.get(e["guild"], 0)), int(e["rep"])], 13, DIM))
	var about := Facts.about(id)
	if about != "":
		rv.add_child(_wrapped(about, 13, Color(0.8, 0.79, 0.74), 390))
	rv.add_child(HSeparator.new())
	_needs(rv, "MADE FROM", e["needs"])
	if str(e.get("station", "")) != "":
		rv.add_child(_text("At a burning %s" % str(GameData.building["pieces"].get(e["station"], {}).get("name", e["station"])).to_lower(), 14, DIM))
	_spring(rv)
	if GameState.knows(id):
		rv.add_child(_plain("Make it", func() -> void:
			picked["craft"] = id
			open("craft"), 18))
	else:
		_learn_button(rv, id)


func _engram_cell(id: String, page: String, tex: Texture2D, tint: Color, size := 78.0) -> Button:
	var on: bool = picked[page] == id
	var knows := GameState.knows(id)
	var can := GameState.engram_block(id) == ""
	var edge := UITheme.ACCENT if on else (GOOD.darkened(0.15) if knows else (Color(0.65, 0.85, 1.0) if can else Color(0.45, 0.45, 0.48)))
	var b := _tile(size, edge, on or can)
	var pic := _fill_tile(b, tex, tint, 6 if GameState.is_gear(id) else 11)
	if not knows:
		pic.modulate = Color(0.85, 0.85, 0.9, 0.9) if can else Color(0.42, 0.42, 0.46, 0.7)
		_corner(b, str(int(GameState.engram(id).get("points", 0))) if not GameState.engram(id).has("earned") else "!", Color(0.7, 0.88, 1.0) if can else (Color(1, 0.85, 0.4) if GameState.engram(id).has("earned") else DIM))
	else:
		var ck := _pic(Icons.glyph("check"), 15, GOOD)
		b.add_child(ck)
		ck.position = Vector2.ONE * (size - 19.0)
	b.tooltip_text = str(GameState.engram(id).get("name", GameData.item_name(id)))
	b.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.double_click:
			GameState.learn(id))
	b.pressed.connect(func() -> void: _pick(page, id))
	cells[id] = b
	return b


# ------------------------------------------------------------------ spells

func _page_spells() -> void:
	footer.text = "7 8 9 0  cast the first four      Hold T  the wheel      Right mouse button  cast the spell the wheel points at      Drag a spell onto a place below      L / Esc  close"
	var parts := _split(null)
	var list: VBoxContainer = parts[0]
	if picked["spells"] == "":
		picked["spells"] = str(GameData.spells.keys()[0])
	for t: Array in TIERS:
		var h := _hbox(12)
		h.add_child(_text(str(t[1]).to_upper(), 18, Color(1, 0.9, 0.6)))
		h.add_child(_text(t[2], 13, DIM))
		list.add_child(h)
		var row := _hbox(12)
		list.add_child(row)
		for sc: String in GameData.magic_schools:
			var s: Dictionary = GameData.magic_schools[sc]
			var col := Color.html(str(s["color"]))
			var v := _vbox(6)
			v.custom_minimum_size.x = 154
			var hh := _hbox(6)
			hh.add_child(_pic(Icons.glyph("sch_" + sc), 18, col))
			hh.add_child(_text(s["name"], 13, col.lightened(0.2)))
			v.add_child(hh)
			var g := GridContainer.new()
			g.columns = 2
			g.add_theme_constant_override("h_separation", 6)
			g.add_theme_constant_override("v_separation", 6)
			v.add_child(g)
			for id: String in GameData.spells:
				var d: Dictionary = GameData.spells[id]
				if d["tier"] == t[0] and d["school"] == sc:
					var b := _engram_cell(id, "spells", Icons.glyph(id), col, 72.0)
					b.set_drag_forwarding(func(_at: Vector2) -> Variant:
						if not GameState.knows(id):
							return null
						set_drag_preview(_pic(Icons.glyph(id), 50, col))
						return {"spell": id}, Callable(), Callable())
					g.add_child(b)
			row.add_child(v)
	_belt(parts[2])
	_spell_page(parts[1], str(picked["spells"]))


## The eight places of the wheel; the first four are also keys.
func _belt(lv: VBoxContainer) -> void:
	lv.add_child(HSeparator.new())
	var row := _hbox(8)
	row.add_child(_wrapped("AT HAND\nclick a place to put the chosen spell there", 12, DIM, 130))
	for i in 8:
		var id := str(GameState.belt[i]) if i < GameState.belt.size() else ""
		var b := _tile(66, Craft.color(id) if id != "" else Color(0.45, 0.45, 0.48), id != "" and i < 4)
		if id != "":
			_fill_tile(b, Icons.glyph(id), Craft.color(id), 10)
			b.tooltip_text = Craft.def(id)["name"]
		_corner(b, ["7", "8", "9", "0", "T", "T", "T", "T"][i], Color(1, 0.88, 0.55), false, false)
		b.name = "Belt%d" % i
		b.pressed.connect(func() -> void: place_spell(i, str(picked["spells"])))
		b.set_drag_forwarding(Callable(), func(_at: Vector2, d: Variant) -> bool: return d is Dictionary and d.has("spell"),
			func(_at: Vector2, d: Variant) -> void: place_spell(i, str(d["spell"])))
		row.add_child(b)
	lv.add_child(row)


## A spell already on the wheel swaps places with the one that was there.
func place_spell(i: int, id: String) -> void:
	if not GameState.knows(id):
		Events.say("Learn %s first" % Craft.def(id)["name"])
		return
	var belt := GameState.belt
	while belt.size() <= i:
		belt.append("")
	var from := belt.find(id)
	if from >= 0:
		belt[from] = belt[i]
	belt[i] = id
	while not belt.is_empty() and str(belt[-1]) == "":
		belt.pop_back()
	Sound.play("ui_confirm", null, 1.0, -8.0)
	refresh()


func _spell_page(rv: VBoxContainer, id: String) -> void:
	var d := Craft.def(id)
	var col := Craft.color(id)
	var tier := ""
	for t: Array in TIERS:
		if t[0] == d["tier"]:
			tier = str(t[1])
	_title(rv, Icons.glyph(id), col, d["name"], "%s of %s" % [{"Cantrips": "Cantrip", "Sorceries": "Sorcery", "High magic": "High magic"}[tier], GameData.magic_schools[d["school"]]["name"]], col.lightened(0.25))
	rv.add_child(_wrapped(d["text"], 16, Color(0.93, 0.91, 0.85), 390))
	rv.add_child(HSeparator.new())
	var p := get_tree().get_first_node_in_group("player")
	var rows: Array = [["Mana", "%d" % ceili(p.magic.cost(id) if p else float(d["mana"]))], ["Casting", "%.1f s" % float(d["cast"])], ["Rest between casts", "%d s" % int(d["cooldown"]) if float(d["cooldown"]) >= 2.0 else "%.1f s" % float(d["cooldown"])]]
	if d.has("damage"):
		rows.append(["Damage", "%.0f%s" % [float(d["damage"]) * Craft.power(id), {"mana_dart": " x 3", "worldshake": " x 3", "drain_life": " twice a second"}.get(id, "")]])
	if d.has("heal"):
		rows.append(["Healing", "%.0f" % (float(d["heal"]) * Craft.power(id))])
	if d.has("torpor"):
		rows.append(["Torpor", "%.0f" % (float(d["torpor"]) * Craft.power(id))])
	if d.has("radius"):
		rows.append(["Reach around it", "%.0f m" % float(d["radius"])])
	if d.has("time"):
		var s := float(d["time"])
		rows.append(["Lasts", "%d min" % int(s / 60.0) if s >= 60.0 else "%.0f s" % s])
	for r: Array in rows:
		var h := _hbox()
		h.add_child(_text(r[0], 14, DIM))
		h.add_child(_gap())
		h.add_child(_text(r[1], 15))
		rv.add_child(h)
	if d.has("reagents"):
		_needs(rv, "EACH CASTING TAKES", d["reagents"])
	if GameState.knows(id):
		var rk := Craft.rank(id)
		var n := int(GameState.mastery.get(id, 0))
		var next: int = Craft.RANKS[mini(rk + 1, Craft.RANKS.size() - 1)]
		rv.add_child(HSeparator.new())
		var h := _hbox()
		h.add_child(_text("Mastery: %s" % Craft.RANK_NAMES[rk], 14, Color(1, 0.9, 0.6)))
		h.add_child(_gap())
		h.add_child(_text("%d casts" % n if n >= next else "%d / %d casts" % [n, next], 13, DIM))
		rv.add_child(h)
		var bar: ProgressBar = hud._bar(col)
		bar.custom_minimum_size = Vector2(390, 6)
		bar.max_value = next
		bar.value = n
		rv.add_child(bar)
		rv.add_child(_text("Each rank makes it 8% stronger.", 12, DIM))
	else:
		for k: String in d.get("after", []):
			rv.add_child(_text("After %s" % Craft.def(k)["name"], 14, GOOD if GameState.knows(k) else BAD))
		_spring(rv)
		_learn_button(rv, id)


# ------------------------------------------------------------------ trade

const ON_SHELF := "#shop"          # shelf pieces are looked up under this name while the page is open


func open_shop(who: Dictionary) -> void:
	keeper = who
	hud.close_panel()
	open("trade")


func _clear_shelf() -> void:
	for id: String in GameState.made.keys():
		if id.ends_with(ON_SHELF):
			GameState.made.erase(id)
			GameData.items.erase(id)


func _page_trade() -> void:
	_clear_shelf()
	var who := str(keeper["id"])
	var shop := Trade.shop_of(who)
	var s := Trade.shelf(who)
	footer.text = "Click  buy or sell one      Shift + click  ten      Shelves and purses are filled again every morning      Esc  leave"
	var row := _hbox(26)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	body.add_child(row)
	var theirs := _half(row, str(shop["name"]), "%s, %s" % [keeper["name"], str(keeper["job"]).to_lower()], "has %d tallies to spend" % int(s["purse"]))
	var serve := _hbox(10)
	if Trade.bed_price(who) > 0:
		var b := _plain("A bed for the night  -  %d tallies" % Trade.bed_price(who), func() -> void:
			if Trade.rest(who):
				Events.say("You sleep like a stone. It is seven in the morning.")
				close())
		b.name = "Bed"
		b.disabled = GameState.coins < Trade.bed_price(who)
		serve.add_child(b)
	if Trade.lesson_price(who) > 0:
		var b := _plain("Study cards: 3 engram points  -  %d tallies" % Trade.lesson_price(who) if not s["taught"] else "No more study cards today", func() -> void:
			Trade.lesson(who)
			refresh())
		b.name = "Lesson"
		b.disabled = s["taught"] or GameState.coins < Trade.lesson_price(who)
		serve.add_child(b)
	if serve.get_child_count() > 0:
		(theirs[1] as VBoxContainer).add_child(serve)
	var stock: Array = s["stock"].keys()
	stock.sort_custom(func(a: String, b: String) -> bool:
		var ga := GameState.is_gear(a)
		var gb := GameState.is_gear(b)
		return ga if ga != gb else Trade.shelf_price(who, a) > Trade.shelf_price(who, b))
	for id: String in stock:
		var as_id := id
		if s["pieces"].has(id):                       # its own make, for the tooltip
			as_id = id + ON_SHELF
			GameData.items[as_id] = GameData.items[id]
			GameState.made[as_id] = s["pieces"][id]
		var why := Trade.no_sale(who, id)
		var b := _goods_cell(as_id, int(s["stock"][id]), Trade.shelf_price(who, id), why == "")
		b.set_meta("buy", id)
		if why.contains("reputation"):
			_corner(b, "FRIENDS", BAD, false, false)
		b.pressed.connect(func() -> void:
			var no := Trade.no_sale(who, id)
			if no != "":
				Events.say("You need %s" % no if no.ends_with("tallies") else no)
				Sound.play("ui_click", null, 0.7, -6.0)
			elif Trade.buy(who, id, 10 if Input.is_key_pressed(KEY_SHIFT) else 1):
				refresh())
		(theirs[0] as GridContainer).add_child(b)
		cells["buy|" + id] = b
	var yours := _half(row, "Your pack", "They pay best for what they deal in%s" % (", and more as the guild warms to you" if Trade.favor(shop) < 1.0 else ""), "%d tallies" % GameState.coins)
	filter = "all"
	var goods: Array = _carried().filter(func(k: String) -> bool: return Trade.offer(shop, k) > 0 and not (GameState.is_gear(k) and GameState.worn(GameState.slot_of(k)) == k))
	goods.sort_custom(func(a: String, b: String) -> bool:
		var da := Trade.deals_in(shop, a)
		var db := Trade.deals_in(shop, b)
		return da if da != db else Trade.offer(shop, a) > Trade.offer(shop, b))
	for id: String in goods:
		var b := _goods_cell(id, GameState.count(id), Trade.offer(shop, id), int(s["purse"]) >= Trade.offer(shop, id))
		if not Trade.deals_in(shop, id):
			b.modulate = Color(0.72, 0.72, 0.75)
		b.pressed.connect(func() -> void:
			if Trade.sell(who, id, 10 if Input.is_key_pressed(KEY_SHIFT) else 1) > 0:
				refresh()
			else:
				Events.say("%s has no more money today" % keeper["name"]))
		(yours[0] as GridContainer).add_child(b)
		cells["sell|" + id] = b
	if goods.is_empty():
		(yours[1] as VBoxContainer).add_child(_text("Nothing here they would take.", 14, DIM))


## One side of the counter: [grid, box].
func _half(row: HBoxContainer, title: String, sub: String, money: String) -> Array:
	var p := _panel(18)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := _vbox(10)
	p.add_child(v)
	var h := _hbox(8)
	var names := _vbox(-1)
	names.add_child(_text(title, 23, Color(1, 0.9, 0.6)))
	names.add_child(_text(sub, 13, DIM))
	h.add_child(names)
	h.add_child(_gap())
	h.add_child(_pic(Icons.glyph("coin"), 24, Color(1.0, 0.82, 0.4)))
	h.add_child(_text(money, 16, Color(1.0, 0.82, 0.4)))
	v.add_child(h)
	v.add_child(HSeparator.new())
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sc)
	var g := GridContainer.new()
	g.columns = 6
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 8)
	sc.add_child(g)
	row.add_child(p)
	return [g, v]


func _goods_cell(id: String, n: int, tallies: int, can: bool) -> Button:
	var b := _tile(104, Facts.color(id))
	var pic := _fill_tile(b, Icons.icon(id), Color.WHITE, 17)
	pic.offset_top -= 8
	pic.offset_bottom -= 8
	if n > 1:
		_corner(b, str(n), Color.WHITE, true, false)
	var tag := _text("%d" % tallies, 14, Color(1.0, 0.82, 0.4) if can else BAD)
	b.add_child(tag)
	tag.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	tag.offset_top = -24
	tag.offset_bottom = -4
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hover(b, id, false)
	return b
