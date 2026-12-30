extends Node
## HUD layout after the owner's reference (docs/reference/hud_layout_reference.webp):
##   - minimap in a top corner, quest cards stacked under it (Settings hud_side:
##     "left" (default, as the owner asked) or "right", as in the reference image)
##   - health and mana in the bottom middle either side of a centre emblem,
##     stamina as a thin bar under them
##   - a clickable hotbar under that: abilities (Q F R Z Y) and items (1-6), each
##     slot showing its key and its cooldown
##   - the player portrait bottom-right (level, name, XP, food, weight); click it
##     for the inventory
##   - the guardian bar across the very top (the compass hides during the fight)
## The existing bars are re-parented, not rebuilt, so every system that talks to
## them keeps working.

const SLOT := 52.0

var hud: Node
var root: Control
var vitals: Control
var hotbar_row: HBoxContainer
var quest_box: VBoxContainer
var portrait: Button
var slots: Dictionary = {}           # slot id -> {button, key, cd label, icon}
var _t := 0.0


func apply(h: Node) -> void:
	hud = h
	root = hud.status_panel.get_parent()
	_place_minimap_and_quests()
	_build_vitals()
	_build_hotbar()
	_build_portrait()
	_place_boss_bar()
	hud.help_label.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	hud.help_label.position = Vector2(16, -120)
	hud.status_panel.visible = false       # its rows now live in the new places
	hud.status_panel.set_meta("moved", true)
	hud.hotbar.visible = false             # text hotbar replaced by slots (still updated for tests)


func side() -> String:
	return str(Settings.get_value("hud_side"))


# ------------------------------------------------------------------ minimap + quests

func _place_minimap_and_quests() -> void:
	var mm: Control = hud.minimap
	var left := side() != "right"
	mm.set_anchors_preset(Control.PRESET_TOP_LEFT if left else Control.PRESET_TOP_RIGHT)
	mm.position = Vector2(16, 16) if left else Vector2(root.size.x - 212, 16)
	if not left:
		mm.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		mm.offset_left = -212
		mm.offset_right = -16
		mm.offset_top = 16
		mm.offset_bottom = 212
	hud.quest_tracker.visible = false
	quest_box = VBoxContainer.new()
	quest_box.name = "QuestCards"
	quest_box.add_theme_constant_override("separation", 6)
	quest_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(quest_box)
	if left:
		quest_box.set_anchors_preset(Control.PRESET_TOP_LEFT)
		quest_box.position = Vector2(16, 226)
	else:
		quest_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		quest_box.offset_left = -300
		quest_box.offset_right = -16
		quest_box.offset_top = 226
	quest_box.custom_minimum_size = Vector2(284, 0)
	refresh_quests()


var side_next: Label = null          # the followed side quest's "Next: ..." line


## One card per active quest: title, objective, progress bar (gold when ready).
func refresh_quests() -> void:
	if quest_box == null:
		return
	for c in quest_box.get_children():
		c.queue_free()
	var head: Label = hud._label("QUESTS (J)", 13, Color(1, 0.88, 0.55))
	quest_box.add_child(head)
	var UITheme := preload("res://scripts/ui/ui_theme.gd")
	var n := 0
	var sq: Node = get_tree().get_first_node_in_group("side_quests")
	if sq and GameState.side.has(GameState.side_track):      # the side quest being followed
		n += 1
		var sid := str(GameState.side_track)
		var sc := PanelContainer.new()
		sc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sc.add_theme_stylebox_override("panel", UITheme.box(Color(0.05, 0.06, 0.08, 0.78), Color(sq.BLUE, 0.6), 1, 6, 7))
		var sv := VBoxContainer.new()
		sc.add_child(sv)
		sv.add_child(hud._label(str(sq.quests[sid]["title"]), 14, sq.BLUE))
		for said: String in [str(sq.step(sid)["goal"]), sq.progress(sid)]:
			if said != "":
				var sl: Label = hud._label(said, 12, Color(0.85, 0.85, 0.82))
				sl.autowrap_mode = TextServer.AUTOWRAP_WORD
				sl.custom_minimum_size = Vector2(268, 0)
				sv.add_child(sl)
		side_next = hud._label(sq.next_hint(sid), 12, sq.BLUE.lightened(0.3))    # who / where next, and how far (kept fresh in _process)
		side_next.autowrap_mode = TextServer.AUTOWRAP_WORD
		side_next.custom_minimum_size = Vector2(268, 0)
		sv.add_child(side_next)
		quest_box.add_child(sc)
	for key in GameState.active_quests:
		if n >= 4:
			break
		n += 1
		var a: Dictionary = GameState.active_quests[key]
		var q := GameState.quest_def(a["id"])
		var ready := GameState.quest_ready(key)
		var card := PanelContainer.new()
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_theme_stylebox_override("panel", UITheme.box(Color(0.05, 0.06, 0.08, 0.78), Color(UITheme.ACCENT, 0.8 if ready else 0.35), 1, 6, 7))
		var col := VBoxContainer.new()
		card.add_child(col)
		var top := HBoxContainer.new()
		var t: Label = hud._label(str(q.get("title", "?")), 14, Color(1, 0.95, 0.85))
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		t.clip_text = true
		top.add_child(t)
		top.add_child(hud._label("%d / %d" % [GameState.quest_progress(key), int(q.get("count", 1))], 13, Color(1, 0.85, 0.4) if ready else Color(0.85, 0.85, 0.8)))
		col.add_child(top)
		var sub: Label = hud._label(_turn_in(key) if ready else hud.Sources.goal(q), 11, Color(1, 0.85, 0.4) if ready else Color(0.75, 0.75, 0.72))
		sub.autowrap_mode = TextServer.AUTOWRAP_WORD
		sub.custom_minimum_size = Vector2(268, 0)
		col.add_child(sub)
		if not ready and str(q.get("guild", "")) == "*":          # the first hour: how, on the card itself
			var how: Label = hud._label(hud.Sources.hint(q), 10, Color(0.62, 0.68, 0.72))
			how.autowrap_mode = TextServer.AUTOWRAP_WORD
			how.custom_minimum_size = Vector2(268, 0)
			if how.text != "":
				col.add_child(how)
		var pb: ProgressBar = hud._bar(UITheme.ACCENT if ready else Color(0.85, 0.6, 0.25))
		pb.custom_minimum_size = Vector2(270, 5)
		pb.max_value = maxf(1.0, float(q.get("count", 1)))
		pb.value = GameState.quest_progress(key)
		col.add_child(pb)
		quest_box.add_child(card)
	if n == 0:
		giver_hint = hud._label(nearest_giver(), 13, Color(0.85, 0.85, 0.8))
		giver_hint.autowrap_mode = TextServer.AUTOWRAP_WORD
		giver_hint.custom_minimum_size = Vector2(268, 0)
		quest_box.add_child(giver_hint)


var giver_hint: Label = null


## With no quest: who to go to, how far and which way (kept fresh in _process).
func nearest_giver() -> String:
	var p := get_tree().get_first_node_in_group("player") as Node3D
	var best: Node3D = null
	# The envoys, and their boards by the Plaza road (work is taken there while they are away).
	for n in get_tree().get_nodes_in_group("guild_npc") + get_tree().get_nodes_in_group("envoy_post"):
		if n.get("marker") and n.marker.text == "!" and n.marker.visible and p:
			if best == null or (n as Node3D).global_position.distance_to(p.global_position) < best.global_position.distance_to(p.global_position):
				best = n
	if best == null or p == null:
		return "Find a guild quest giver (yellow !)"
	var d := Vector2(best.global_position.x - p.global_position.x, best.global_position.z - p.global_position.z).length()
	var g: Dictionary = best.guild if best.get("guild") is Dictionary else best.envoy.guild
	var who := ("%s of the %s" if not best.is_in_group("envoy_post") else "The board of %s, %s,") % [g["npc"], g["name"]]
	if d < 6.0:
		return "%s has work for you: press E" % who
	return "%s has work for you (yellow !): %d m %s" % [who, int(d), preload("res://scripts/npc/side_quests.gd").heading_word(p.global_position, best.global_position)]


# ------------------------------------------------------------------ vitals

func _row(k: String) -> Control:
	var b: Control = hud.bars[k]
	var r: Control = b.get_parent()
	return r.get_parent() if k == "health" else r     # health sits in its trail holder


func _build_vitals() -> void:
	vitals = VBoxContainer.new()
	vitals.name = "Vitals"
	vitals.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vitals.add_theme_constant_override("separation", 3)
	root.add_child(vitals)
	vitals.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	vitals.grow_horizontal = Control.GROW_DIRECTION_BOTH
	vitals.grow_vertical = Control.GROW_DIRECTION_BEGIN
	vitals.offset_bottom = -SLOT - 26.0
	vitals.offset_top = vitals.offset_bottom - 52.0
	vitals.offset_left = -330.0
	vitals.offset_right = 330.0
	var top := HBoxContainer.new()
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_theme_constant_override("separation", 10)
	vitals.add_child(top)
	var hp := _row("health")
	hp.get_parent().remove_child(hp)
	top.add_child(hp)
	var emblem := Label.new()      # centre emblem: the walker's level
	emblem.name = "Emblem"
	emblem.custom_minimum_size = Vector2(46, 30)
	emblem.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	emblem.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var UITheme := preload("res://scripts/ui/ui_theme.gd")
	emblem.add_theme_stylebox_override("normal", UITheme.box(Color(0.06, 0.06, 0.08, 0.9), Color(UITheme.ACCENT, 0.9), 2, 15, 2))
	emblem.add_theme_color_override("font_color", Color(1, 0.88, 0.55))
	top.add_child(emblem)
	var mp := _row("mana")
	mp.get_parent().remove_child(mp)
	top.add_child(mp)
	var st := _row("stamina")
	st.get_parent().remove_child(st)
	var st_wrap := CenterContainer.new()
	st_wrap.add_child(st)
	vitals.add_child(st_wrap)
	(hud.bars["stamina"] as ProgressBar).custom_minimum_size = Vector2(360, 8)


# ------------------------------------------------------------------ hotbar

func _build_hotbar() -> void:
	hotbar_row = HBoxContainer.new()
	hotbar_row.name = "HotbarSlots"
	hotbar_row.add_theme_constant_override("separation", 6)
	root.add_child(hotbar_row)
	hotbar_row.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	hotbar_row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hotbar_row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hotbar_row.offset_bottom = -14.0
	hotbar_row.offset_top = -14.0 - SLOT
	for id in ["q", "f", "r", "z", "y", "|", "1", "2", "3", "4", "5", "6"]:
		if id == "|":
			var gap := Control.new()
			gap.custom_minimum_size = Vector2(14, 0)
			hotbar_row.add_child(gap)
			continue
		hotbar_row.add_child(_slot(id))
	var w := hotbar_row.get_combined_minimum_size().x
	hotbar_row.offset_left = -w * 0.5
	hotbar_row.offset_right = w * 0.5


func _slot(id: String) -> Control:
	var UITheme := preload("res://scripts/ui/ui_theme.gd")
	var b := Button.new()
	b.name = "Slot_" + id
	b.custom_minimum_size = Vector2(SLOT, SLOT)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_stylebox_override("normal", UITheme.box(Color(0.06, 0.07, 0.1, 0.85), Color(UITheme.ACCENT, 0.45), 1, 6, 2))
	b.add_theme_stylebox_override("hover", UITheme.box(Color(0.1, 0.11, 0.15, 0.9), UITheme.ACCENT, 1, 6, 2))
	b.add_theme_stylebox_override("pressed", UITheme.box(Color(UITheme.ACCENT, 0.3), UITheme.ACCENT, 1, 6, 2))
	var icon := TextureRect.new()
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.offset_left = 8
	icon.offset_top = 6
	icon.offset_right = -8
	icon.offset_bottom = -12
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(icon)
	var glyph: Label = hud._label("", 20, Color(1, 1, 1))     # ability glyph when there's no item icon
	glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(glyph)
	var key: Label = hud._label(id.to_upper(), 11, Color(1, 0.88, 0.55))
	key.position = Vector2(4, SLOT - 18)
	key.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(key)
	var cd: Label = hud._label("", 15, Color(1, 1, 1))
	cd.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cd.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cd.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cd.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(cd)
	b.pressed.connect(func(): press(id))
	slots[id] = {"button": b, "icon": icon, "glyph": glyph, "cd": cd}
	return b


## Clicking a slot does what its key does.
func press(id: String) -> void:
	var p := get_tree().get_first_node_in_group("player")
	if p == null:
		return
	match id:
		"q": p.cast_q()
		"f": p.cast_f()
		"r": p.cast_guild_spell()
		"z": p.summon()
		"y": GameState.cycle_artifact()
		_: p._equip_slot(int(id) - 1)


func _refresh_hotbar(p: Node) -> void:
	var w := GameState.walker()
	var cd: Vector2 = p.cooldowns()
	var elem := Color(w.get("color", [1, 1, 1])[0], w.get("color", [1, 1, 1])[1], w.get("color", [1, 1, 1])[2])
	var gs: String = p.equipped_guild_spell()
	var gs_def: Dictionary = p.GuildSpells.all().get(gs, {})
	var info := {
		"q": [str(w.get("q", {}).get("name", "Q")), "✦", elem, cd.x],
		"f": [str(w.get("f", {}).get("name", "F")), "✸", elem.lightened(0.2), cd.y],
		"r": [str(gs_def.get("name", "no guild spell yet")), "◈" if gs != "" else "·", Color.html(str(gs_def.get("color", "#666666"))), float(p.spell_cd.get(gs, 0.0))],
		"z": ["Summon a spirit (%d mana)" % int(GameData.mana_cost("summon")), "❂", Color(0.6, 0.85, 1.0), 0.0],
		"y": [GameState.artifact_name(GameState.equipped_artifact) if GameState.equipped_artifact != "" else "No relic", "♦" if GameState.equipped_artifact != "" else "·", Color(1, 0.85, 0.4), 0.0],
	}
	for id in info:
		var s: Dictionary = slots[id]
		var v: Array = info[id]
		(s["button"] as Button).tooltip_text = "[%s] %s" % [id.to_upper(), v[0]]
		(s["glyph"] as Label).text = v[1]
		(s["glyph"] as Label).add_theme_color_override("font_color", v[2])
		(s["cd"] as Label).text = "%.0f" % v[3] if float(v[3]) > 0.0 else ""
		(s["button"] as Button).modulate = Color(0.6, 0.6, 0.6) if float(v[3]) > 0.0 else Color.WHITE
	var tools: Array = [""] + p.tools_owned()
	var ItemIcons := preload("res://scripts/ui/item_icons.gd")
	for i in 6:
		var s: Dictionary = slots[str(i + 1)]
		var t: String = tools[i] if i < tools.size() else "-"
		(s["icon"] as TextureRect).texture = ItemIcons.icon(t) if t != "" and t != "-" else null
		(s["glyph"] as Label).text = "✊" if t == "" else ""
		(s["button"] as Button).tooltip_text = "[%d] %s" % [i + 1, "Fists" if t == "" else ("empty" if t == "-" else GameData.item_name(t))]
		var on: bool = (t == "" and GameState.equipped == "") or (t != "" and t != "-" and GameState.equipped == t)
		(s["button"] as Button).add_theme_stylebox_override("normal", preload("res://scripts/ui/ui_theme.gd").box(Color(0.06, 0.07, 0.1, 0.85), Color(1, 0.85, 0.4) if on else Color(0.95, 0.78, 0.4, 0.35), 2 if on else 1, 6, 2))


# ------------------------------------------------------------------ portrait

func _build_portrait() -> void:
	var UITheme := preload("res://scripts/ui/ui_theme.gd")
	var box := HBoxContainer.new()
	box.name = "PortraitBox"
	box.add_theme_constant_override("separation", 8)
	root.add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.offset_right = -16
	box.offset_bottom = -14
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 2)
	info.alignment = BoxContainer.ALIGNMENT_END
	var lvl: Label = hud.level_label
	lvl.get_parent().remove_child(lvl)
	lvl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lvl.add_theme_font_size_override("font_size", 15)
	info.add_child(lvl)
	for k in ["xp", "food", "weight"]:
		var r := _row(k)
		r.get_parent().remove_child(r)
		(hud.bars[k] as ProgressBar).custom_minimum_size = Vector2(150, 8)
		info.add_child(r)
	box.add_child(info)
	portrait = Button.new()
	portrait.name = "Portrait"
	portrait.custom_minimum_size = Vector2(74, 74)
	portrait.focus_mode = Control.FOCUS_NONE
	portrait.tooltip_text = "Inventory (I)"
	var w := GameState.walker()
	var c: Array = w.get("color", [0.8, 0.5, 0.3])
	var col := Color(c[0], c[1], c[2])
	portrait.add_theme_stylebox_override("normal", UITheme.box(col.darkened(0.45), UITheme.ACCENT, 2, 10, 2))
	portrait.add_theme_stylebox_override("hover", UITheme.box(col.darkened(0.25), Color(1, 0.95, 0.7), 2, 10, 2))
	portrait.add_theme_stylebox_override("pressed", UITheme.box(col, Color(1, 0.95, 0.7), 2, 10, 2))
	portrait.text = str(w.get("name", "R")).substr(0, 1)
	portrait.add_theme_font_size_override("font_size", 34)
	portrait.add_theme_color_override("font_color", col.lightened(0.5))
	portrait.pressed.connect(func(): hud.toggle_panel("inventory"))
	box.add_child(portrait)
	var face := TextureRect.new()
	face.name = "Face"
	face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	face.offset_left = 3
	face.offset_top = 3
	face.offset_right = -3
	face.offset_bottom = -3
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait.add_child(face)
	refresh_portrait()


## The portrait shows the created walker's face (M26); the initial otherwise.
func refresh_portrait() -> void:
	if portrait == null:
		return
	var face := portrait.get_node_or_null("Face") as TextureRect
	var w := GameState.walker()
	if GameState.walker_look.is_empty() or face == null:
		portrait.text = str(w.get("name", "R")).substr(0, 1)
		if face:
			face.texture = null
		return
	portrait.text = ""
	var lk := GameState.walker_look.duplicate()
	var tex: Texture2D = await preload("res://scripts/ui/walker_portrait.gd").render(portrait, lk, 128, "head")
	if is_instance_valid(face):
		face.texture = tex
	# Minimap moved to the top: the old bottom-right corner is the portrait now.


# ------------------------------------------------------------------ boss bar

func _place_boss_bar() -> void:
	# Full-width-ish bar centred across the top (owner's reference).
	var bb: Control = hud.boss_box
	bb.set_anchors_preset(Control.PRESET_CENTER_TOP)
	bb.offset_left = -350.0
	bb.offset_right = 350.0
	bb.offset_top = 10.0
	bb.offset_bottom = 50.0
	if hud.boss_label:
		hud.boss_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Message feed: a narrow bottom-left column that stops short of the hotbar.
	hud.log_box.custom_minimum_size = Vector2(400, 200)
	hud.log_box.offset_left = 16.0
	hud.log_box.offset_top = -280.0
	hud.log_box.offset_bottom = -66.0


func _process(dt: float) -> void:
	if hud == null:
		return
	var p := get_tree().get_first_node_in_group("player")
	# Compass steps aside while a guardian's bar is up.
	hud.compass.visible = not hud.boss_box.visible and not _hidden_by_intro()
	var em := vitals.find_child("Emblem", true, false) as Label
	if em:
		em.text = str(GameState.level)
	_t -= dt
	if _t > 0.0 or p == null:
		return
	_t = 0.2
	_refresh_hotbar(p)
	if is_instance_valid(giver_hint):
		giver_hint.text = nearest_giver()
	if is_instance_valid(side_next):
		var sq: Node = get_tree().get_first_node_in_group("side_quests")
		if sq:
			side_next.text = sq.next_hint(str(GameState.side_track))


func _hidden_by_intro() -> bool:
	var main := get_tree().current_scene
	return main != null and main.get("intro") != null and main.intro.active


## "Done: go and see Seren of the Azure Concord."
static func _turn_in(key: String) -> String:
	for g: Dictionary in GameData.guilds:
		if g["id"] == GameState.quest_turn_in_guild(key):
			return "Done: go and see %s of the %s" % [g["npc"], g["name"]]
	return "Ready to turn in"
