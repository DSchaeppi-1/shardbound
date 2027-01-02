extends CanvasLayer
## Code-built HUD: survival bars, district banner, message log, hotbar,
## quest tracker, boss bar, crafting / inventory panel (C), quest log (J),
## NPC dialog, help (F1) and the Riftwalker select title screen.

const Sources := preload("res://scripts/items/sources.gd")
const DialogueBridge := preload("res://scripts/npc/dialogue_bridge.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")

var compass: Control
var minimap: Control
const ItemIcons := preload("res://scripts/ui/item_icons.gd")

var hurt_rect: ColorRect
var hurt_strength := 0.0

signal start_game(riftwalker_id: String, continue_save: bool, slot: String)

var bars := {}
var level_label: Label
var district_label: Label
var log_box: VBoxContainer
var hotbar: Label
var quest_tracker: Label
var boss_box: VBoxContainer
var boss_bar: ProgressBar
var status_panel: PanelContainer
var layout: Node                 # scripts/ui/hud_layout.gd
var prompt_box: PanelContainer
var prompt_label: Label
var tame_label: Label
var _prompt_t := 0.0
var icons: Dictionary = {}
var value_labels: Dictionary = {}
var health_trail: ProgressBar
var _trail_hold := 0.0
var _last_health := -1.0
var boss_label: Label
var boss: Node = null
var panel: PanelContainer
var panel_body: VBoxContainer
var title_screen: Control
var help_label: Label
var _district_fade := 0.0
var _panel_mode := ""
var menu: Control = null           # scripts/ui/character_menu.gd (full screen: crafting, inventory, spells, engrams)
var spells: Control = null         # scripts/ui/spell_hud.gd
const MENU_TABS := {"craft": "craft", "inventory": "inventory", "spells": "spells", "engrams": "engrams", "quests": "quests"}


func _ready() -> void:
	add_to_group("hud")
	process_mode = Node.PROCESS_MODE_ALWAYS     # menus work while the tree is paused
	layer = 10
	_build()
	Events.message.connect(_on_message)
	Events.inventory_changed.connect(_refresh_hotbar)
	Events.quest_updated.connect(_refresh_quests)
	Events.inventory_changed.connect(_refresh_quests)
	Events.district_entered.connect(_on_district)
	Events.boss_spawned.connect(func(b): boss = b; boss_box.visible = true)
	Events.boss_defeated.connect(_on_boss_defeated)
	Events.xp_gained.connect(_on_xp)


func _label(text: String, size: int = 16, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 5)
	return l


func _bar(color: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(240, 16)
	b.show_percentage = false
	var st: Array = UITheme.bar_styles(color)
	b.add_theme_stylebox_override("fill", st[0])
	b.add_theme_stylebox_override("background", st[1])
	return b


func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.build()
	add_child(root)
	compass = preload("res://scripts/ui/compass.gd").new()
	compass.set_anchors_preset(Control.PRESET_CENTER_TOP)
	compass.position = Vector2(-280, 8)
	compass.size = Vector2(560, 38)
	root.add_child(compass)
	minimap = preload("res://scripts/ui/minimap.gd").new()
	minimap.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	minimap.position = Vector2(-212, -212)
	minimap.size = Vector2(196, 196)
	minimap.compass = compass
	root.add_child(minimap)
	# Directional hurt flash (under everything else).
	hurt_rect = ColorRect.new()
	hurt_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	hurt_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hm := ShaderMaterial.new()
	hm.shader = load("res://assets/shaders/hurt_vignette.gdshader")
	hurt_rect.material = hm
	root.add_child(hurt_rect)
	# Stats, top-left: a framed panel, one row per stat (icon + bar + value).
	var frame := PanelContainer.new()
	frame.name = "StatusPanel"
	frame.position = Vector2(12, 12)
	var fs := UITheme.box(Color(0.05, 0.06, 0.08, 0.72), Color(UITheme.ACCENT, 0.6), 1, 8, 10)
	fs.border_width_top = 2
	fs.shadow_color = Color(0, 0, 0, 0.4)
	fs.shadow_size = 8
	frame.add_theme_stylebox_override("panel", fs)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(frame)
	status_panel = frame
	var stats := VBoxContainer.new()
	stats.add_theme_constant_override("separation", 5)
	frame.add_child(stats)
	level_label = _label("", 18, Color(1, 0.9, 0.5))
	stats.add_child(level_label)
	var rule := ColorRect.new()
	rule.color = Color(UITheme.ACCENT, 0.35)
	rule.custom_minimum_size = Vector2(0, 1)
	stats.add_child(rule)
	var Icon := preload("res://scripts/ui/stat_icon.gd")
	for k in [["health", Color(0.85, 0.2, 0.2)], ["mana", Color(0.3, 0.6, 1.0)], ["food", Color(0.85, 0.6, 0.2)], ["stamina", Color(0.3, 0.75, 0.35)], ["xp", Color(0.5, 0.5, 1.0)], ["weight", Color(0.6, 0.55, 0.45)]]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var ic: Control = Icon.new(k[0], k[1])
		ic.tooltip_text = k[0].capitalize()
		row.add_child(ic)
		icons[k[0]] = ic
		var b := _bar(k[1])
		b.tooltip_text = k[0].capitalize()
		var holder: Control = b
		if k[0] == "health":
			# Damage trail: a pale bar behind the fill that holds for a moment
			# after a hit, then drains down to the new value.
			holder = Control.new()
			holder.custom_minimum_size = b.custom_minimum_size
			health_trail = _bar(Color(1.0, 0.85, 0.6))
			health_trail.set_anchors_preset(Control.PRESET_FULL_RECT)
			holder.add_child(health_trail)
			b.set_anchors_preset(Control.PRESET_FULL_RECT)
			b.add_theme_stylebox_override("background", StyleBoxEmpty.new())
			holder.add_child(b)
		var vl := _label("", 11, Color(1, 1, 1, 0.9))
		vl.set_anchors_preset(Control.PRESET_FULL_RECT)
		vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		vl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		vl.offset_right = -6
		vl.add_theme_constant_override("outline_size", 4)
		holder.add_child(vl)
		value_labels[k[0]] = vl
		row.add_child(holder)
		stats.add_child(row)
		bars[k[0]] = b
	# Interaction prompt: "[E] <verb>" pill just under the crosshair.
	prompt_box = PanelContainer.new()
	prompt_box.name = "InteractPrompt"
	prompt_box.set_anchors_preset(Control.PRESET_CENTER)
	prompt_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	prompt_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt_box.add_theme_stylebox_override("panel", UITheme.box(Color(0.04, 0.05, 0.07, 0.78), Color(UITheme.ACCENT, 0.5), 1, 14, 6))
	prompt_box.visible = false
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 8)
	prompt_box.add_child(prow)
	var key := Label.new()
	key.text = "E"
	key.add_theme_font_size_override("font_size", 13)
	key.add_theme_color_override("font_color", Color(0.05, 0.05, 0.07))
	key.add_theme_constant_override("outline_size", 0)
	key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	key.custom_minimum_size = Vector2(22, 20)
	var ks := UITheme.box(UITheme.ACCENT, Color(1, 1, 1, 0.6), 1, 4, 2)
	key.add_theme_stylebox_override("normal", ks)
	prow.add_child(key)
	prompt_label = _label("", 15, Color(1, 1, 1))
	prow.add_child(prompt_label)
	root.add_child(prompt_box)
	prompt_box.offset_top = 40.0
	prompt_box.offset_bottom = 70.0
	# M23: the mount's / nearest tame's ability (N) and the active companion bonuses.
	tame_label = _label("", 13, Color(0.95, 0.9, 0.75))
	tame_label.name = "TameAbility"
	tame_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	tame_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tame_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	tame_label.offset_left = -520.0
	tame_label.offset_right = -16.0
	tame_label.offset_top = -190.0
	tame_label.offset_bottom = -120.0
	tame_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	root.add_child(tame_label)
	# District banner.
	district_label = _label("", 34, Color(1, 1, 1))
	district_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	district_label.position = Vector2(-300, 70)
	district_label.size = Vector2(600, 90)
	district_label.autowrap_mode = TextServer.AUTOWRAP_WORD      # some regions have a long line under their name
	district_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(district_label)
	# Boss bar.
	boss_box = VBoxContainer.new()
	boss_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	boss_box.position = Vector2(-350, 54)   # below the compass
	boss_box.custom_minimum_size = Vector2(700, 40)
	boss_box.visible = false
	boss_label = _label("", 20, Color(1, 0.5, 0.4))
	boss_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boss_box.add_child(boss_label)
	boss_bar = _bar(Color(0.75, 0.1, 0.1))
	boss_bar.custom_minimum_size = Vector2(700, 22)
	boss_box.add_child(boss_bar)
	root.add_child(boss_box)
	# Message log, bottom-left.
	log_box = VBoxContainer.new()
	log_box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	log_box.position = Vector2(16, -230)
	log_box.alignment = BoxContainer.ALIGNMENT_END
	log_box.custom_minimum_size = Vector2(600, 200)
	root.add_child(log_box)
	# Hotbar, bottom-centre.
	hotbar = _label("", 16)
	hotbar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hotbar.position = Vector2(-400, -60)
	hotbar.size = Vector2(800, 50)
	hotbar.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(hotbar)
	# Quest tracker, top-right.
	quest_tracker = _label("", 15, Color(1, 0.95, 0.75))
	quest_tracker.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	quest_tracker.position = Vector2(-380, 16)
	quest_tracker.size = Vector2(360, 300)
	root.add_child(quest_tracker)
	# Crosshair.
	var cross := _label("+", 22)
	cross.set_anchors_preset(Control.PRESET_CENTER)
	cross.position = Vector2(-6, -16)
	root.add_child(cross)
	help_label = _label("F1 help", 13, Color(0.8, 0.8, 0.8))
	help_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	help_label.position = Vector2(-560, -330)
	help_label.size = Vector2(540, 320)
	root.add_child(help_label)
	# Modal panel used for crafting, quests and NPC dialog.
	panel = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-330, -280)
	panel.custom_minimum_size = Vector2(660, 560)
	panel.visible = false
	panel.theme = root.theme
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(630, 530)
	panel.add_child(scroll)
	panel_body = VBoxContainer.new()
	panel_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(panel_body)
	add_child(panel)          # beside the root, not in it: the title screen hides the root, and Settings and Credits open there too
	# Owner's reference layout (docs/reference/hud_layout_reference.webp).
	layout = preload("res://scripts/ui/hud_layout.gd").new()
	layout.name = "Layout"
	add_child(layout)
	layout.apply(self)
	_refresh_hotbar()
	menu = preload("res://scripts/ui/character_menu.gd").new()
	root.add_child(menu)
	menu.setup(self)
	spells = preload("res://scripts/ui/spell_hud.gd").new()
	root.add_child(spells)
	root.move_child(spells, menu.get_index())
	spells.setup(self)
	_refresh_quests()
	_set_help(false)


func _set_help(full: bool) -> void:
	if not full:
		help_label.text = "F1 controls"
		return
	help_label.text = """WASD move   Shift sprint   Space jump / fly up   Ctrl fly down
LMB attack / harvest   E talk, feed, ride   Q spell   F ultimate
1 fists, 2-6 tools   X eat   G tame follow/stay   H tame breeding   V load tame   U unload tame   N tame / mount ability   ; tames attack my target   ' tame stance   \\ tame holds ability
7 8 9 0 spells   right button: readied spell   T (held) spell wheel   , . / quick food
B build mode: [ ] piece, T tier, R rotate, LMB place, X demolish
I inventory   C crafting   L spells   O engrams   J quests   F2 settings   F3 co-op   F5 save   F9 load   R guild spell (K cycle)   MMB lock-on   M map   P photo mode   Tab mouse
Taming: club or tranq it until unconscious, then E to feed.
Breeding: tame a male + female, press H on both, keep them close.
Riding: LMB uses the mount's own attacks. Tames ridden or following give their companion bonus (bestiary, J)."""


## Health damage trail: on a drop it holds 0.45 s, then drains (fast at
## first, easing in). Healing snaps the trail up with the bar.
func _update_trail(dt: float) -> void:
	if health_trail == null:
		return
	var hp: float = GameState.health
	health_trail.max_value = GameState.max_health
	if _last_health >= 0.0 and hp < _last_health - 0.01:
		_trail_hold = 0.45
	_last_health = hp
	if hp >= health_trail.value:
		health_trail.value = hp
		return
	if _trail_hold > 0.0:
		_trail_hold -= dt
		return
	health_trail.value = maxf(hp, health_trail.value - maxf(GameState.max_health * 0.6, (health_trail.value - hp) * 4.0) * dt)


var pickups_flown := 0
var last_fly: Control


## A gathered resource icon pops at the hit point and flies into the carry
## (weight) icon, which pulses when it lands.
func fly_pickup(item_id: String, n: int, world_pos: Vector3, delay: float = 0.0) -> void:
	var cam := get_viewport().get_camera_3d()
	var target: Control = icons.get("weight")
	if cam == null or target == null or cam.is_position_behind(world_pos):
		return
	pickups_flown += 1
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tr := TextureRect.new()
	tr.texture = ItemIcons.icon(item_id)
	tr.custom_minimum_size = Vector2(26, 26)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	box.add_child(tr)
	box.add_child(_label("+%d" % n, 14, Color(1, 0.95, 0.7)))
	status_panel.get_parent().add_child(box)
	last_fly = box
	var start := cam.unproject_position(world_pos) + Vector2(randf_range(-14, 14), randf_range(-10, 4))
	box.position = start
	box.modulate.a = 0.0
	var end := target.get_global_rect().get_center() - Vector2(13, 13)
	var tw := box.create_tween()
	tw.tween_interval(delay)
	tw.tween_property(box, "modulate:a", 1.0, 0.08)
	tw.parallel().tween_property(box, "position", start + Vector2(0, -28), 0.25).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(box, "position", end, 0.5).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(box, "scale", Vector2(0.6, 0.6), 0.5)
	tw.tween_callback(func() -> void:
		target.pivot_offset = target.size * 0.5
		var pt := target.create_tween()
		pt.tween_property(target, "scale", Vector2(1.35, 1.35), 0.07)
		pt.tween_property(target, "scale", Vector2.ONE, 0.15)
		box.queue_free())


## "+12 XP" in purple beside the crosshair whenever experience comes in. What
## comes in quick succession adds up in one line instead of piling up.
const XP_PURPLE := Color(0.86, 0.6, 1.0)
var xp_pop: Label = null
var _xp_sum := 0
var _xp_tw: Tween = null


func _on_xp(amount: int) -> void:
	if title_screen != null:
		return
	if xp_pop == null:
		xp_pop = _label("", 30, XP_PURPLE)
		xp_pop.name = "XpPop"
		xp_pop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		xp_pop.set_anchors_preset(Control.PRESET_CENTER)
		xp_pop.modulate.a = 0.0
		status_panel.get_parent().add_child(xp_pop)
	_xp_sum = (_xp_sum if _xp_tw and _xp_tw.is_valid() else 0) + amount
	xp_pop.text = "+%d XP" % _xp_sum
	xp_pop.position = xp_pop.get_parent_area_size() * 0.5 + Vector2(70, -50)
	xp_pop.pivot_offset = Vector2(0, 16)
	xp_pop.modulate.a = 1.0
	xp_pop.scale = Vector2.ONE * 1.35
	if _xp_tw:
		_xp_tw.kill()
	_xp_tw = xp_pop.create_tween()
	_xp_tw.tween_property(xp_pop, "scale", Vector2.ONE, 0.18)
	_xp_tw.tween_interval(0.9)
	_xp_tw.tween_property(xp_pop, "position:y", xp_pop.position.y - 46.0, 0.6)
	_xp_tw.parallel().tween_property(xp_pop, "modulate:a", 0.0, 0.6)


# ------------------------------------------------------------------ loading screen

const LOADING_MIN := 1.2          # seconds the card stays up at least
const LOADING_MAX := 10.0         # give up waiting on the streamer after this
var loading: Control = null
var loading_bar: ProgressBar
var loading_tip: Label
var loading_where := Vector3.ZERO
var _loading_t := 0.0
var _loading_fading := false


## Full-screen card while the chunks around `where` stream in: district name
## and theme, a random tip (data/tips.json), a progress bar. Fades out once
## the area is built (or after LOADING_MAX).
func show_loading(where: Vector3) -> void:
	loading_where = where
	_loading_t = 0.0
	_loading_fading = false
	if loading == null:
		loading = Control.new()
		loading.name = "LoadingScreen"
		loading.set_anchors_preset(Control.PRESET_FULL_RECT)
		loading.mouse_filter = Control.MOUSE_FILTER_STOP
		loading.theme = UITheme.build()
		add_child(loading)
		var bg := ColorRect.new()
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg.color = Color(0.03, 0.035, 0.05)
		loading.add_child(bg)
		var glow := TextureRect.new()
		glow.set_anchors_preset(Control.PRESET_FULL_RECT)
		var gt := GradientTexture2D.new()
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.45)
		gt.fill_to = Vector2(1.1, 1.0)
		var gg := Gradient.new()
		gg.set_color(0, Color(0.22, 0.17, 0.08, 1.0))
		gg.set_color(1, Color(0.0, 0.0, 0.0, 0.0))
		gt.gradient = gg
		glow.texture = gt
		glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		loading.add_child(glow)
		var col := VBoxContainer.new()
		col.set_anchors_preset(Control.PRESET_CENTER)
		col.grow_horizontal = Control.GROW_DIRECTION_BOTH
		col.grow_vertical = Control.GROW_DIRECTION_BOTH
		col.custom_minimum_size = Vector2(720, 0)
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.add_theme_constant_override("separation", 14)
		loading.add_child(col)
		col.name = "Col"
		var place := _label("", 40, Color(1, 0.88, 0.55))
		place.name = "Place"
		place.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(place)
		var theme_l := _label("", 18, Color(0.85, 0.84, 0.8))
		theme_l.name = "Theme"
		theme_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(theme_l)
		var rule := ColorRect.new()
		rule.color = Color(UITheme.ACCENT, 0.45)
		rule.custom_minimum_size = Vector2(0, 1)
		col.add_child(rule)
		loading_tip = _label("", 16, Color(0.9, 0.9, 0.86))
		loading_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		loading_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		loading_tip.custom_minimum_size = Vector2(720, 0)
		col.add_child(loading_tip)
		loading_bar = _bar(UITheme.ACCENT)
		loading_bar.custom_minimum_size = Vector2(720, 8)
		loading_bar.max_value = 1.0
		col.add_child(loading_bar)
	var g: Dictionary = GameData.guild_at(where.x, where.z)
	(loading.get_node("Col/Place") as Label).text = "The Tenth Plaza" if g.is_empty() else str(g.get("name", ""))
	(loading.get_node("Col/Theme") as Label).text = "Neutral ground, where all ten guilds meet" if g.is_empty() else str(g.get("theme", ""))
	var tips: Array = GameData._load("tips.json").get("tips", [])
	loading_tip.text = ("Tip: " + str(tips[randi() % tips.size()])) if not tips.is_empty() else ""
	loading_bar.value = 0.0
	loading.modulate.a = 1.0
	loading.visible = true
	move_child(loading, get_child_count() - 1)


func loading_visible() -> bool:
	return loading != null and loading.visible


func _update_loading(dt: float) -> void:
	if not loading_visible() or _loading_fading:
		return
	_loading_t += dt
	var main := get_tree().current_scene
	var prog := 1.0
	if main and main.get("streamer") != null:
		prog = main.streamer.load_progress(loading_where)
	loading_bar.value = lerpf(loading_bar.value, prog, clampf(dt * 8.0, 0.0, 1.0))
	if (prog >= 1.0 and _loading_t >= LOADING_MIN) or _loading_t >= LOADING_MAX:
		_loading_fading = true
		loading_bar.value = 1.0
		var tw := loading.create_tween()
		tw.tween_property(loading, "modulate:a", 0.0, 0.6)
		tw.tween_callback(func() -> void: loading.visible = false)


var lock_reticle: Control = null


## Lock-on reticle: four gold corner ticks turning slowly around the target.
func _update_reticle() -> void:
	var pl := get_tree().get_first_node_in_group("player")
	var tgt: Node3D = null
	if pl and pl.get("lock_target") != null and is_instance_valid(pl.lock_target):
		tgt = pl.lock_target
	if tgt == null:
		if lock_reticle:
			lock_reticle.visible = false
		return
	if lock_reticle == null:
		lock_reticle = Control.new()
		lock_reticle.name = "LockReticle"
		lock_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lock_reticle.size = Vector2(64, 64)
		lock_reticle.pivot_offset = Vector2(32, 32)
		lock_reticle.draw.connect(func() -> void:
			var c := Vector2(32, 32)
			for k in 4:
				var a := float(k) * PI * 0.5 + PI * 0.25
				var tip := c + Vector2(cos(a), sin(a)) * 16.0
				var l1 := tip + Vector2(cos(a + 2.4), sin(a + 2.4)) * 9.0
				var l2 := tip + Vector2(cos(a - 2.4), sin(a - 2.4)) * 9.0
				lock_reticle.draw_polyline(PackedVector2Array([l1, tip, l2]), Color(0, 0, 0, 0.7), 4.0, true)
				lock_reticle.draw_polyline(PackedVector2Array([l1, tip, l2]), Color(1.0, 0.82, 0.35), 2.0, true)
			lock_reticle.draw_circle(c, 2.5, Color(1.0, 0.82, 0.35)))
		add_child(lock_reticle)
	var cam := get_viewport().get_camera_3d()
	var aim := tgt.global_position + Vector3.UP * float(tgt.def.get("size", 1.0)) * 0.6 if tgt.get("def") is Dictionary else tgt.global_position
	lock_reticle.visible = cam != null and not cam.is_position_behind(aim)
	if lock_reticle.visible:
		lock_reticle.position = cam.unproject_position(aim) - Vector2(32, 32)
		lock_reticle.rotation = Time.get_ticks_msec() / 1000.0 * 0.6


# ------------------------------------------------------------------ accessibility (M20)

var caption_label: Label = null
var _caption_t := 0.0


## HUD scale (status panel, prompt, hotbar region) and the colour-blind palette.
func apply_accessibility() -> void:
	var sc := float(Settings.get_value("hud_scale"))
	if layout and layout.vitals:
		for n in [layout.vitals, layout.hotbar_row, layout.quest_box, layout.portrait.get_parent()]:
			var c := n as Control
			c.pivot_offset = Vector2(c.size.x * 0.5, c.size.y) if n != layout.quest_box else Vector2.ZERO
			c.scale = Vector2.ONE * sc
	if status_panel:
		status_panel.pivot_offset = Vector2.ZERO
		status_panel.scale = Vector2.ONE * sc
	if minimap:
		minimap.pivot_offset = minimap.size
		minimap.scale = Vector2.ONE * sc
	if hotbar:
		hotbar.pivot_offset = Vector2(hotbar.size.x * 0.5, hotbar.size.y)
		hotbar.scale = Vector2.ONE * sc
	if bars.has("health"):
		var st: Array = UITheme.bar_styles(Settings.ui_color("health"))
		(bars["health"] as ProgressBar).add_theme_stylebox_override("fill", st[0])
	if icons.has("health"):
		icons["health"].color = Settings.ui_color("health")
		(icons["health"] as Control).queue_redraw()


## A subtitle line (lower third), with a direction hint when the sound has a position.
func caption(text: String, pos = null) -> void:
	if caption_label == null:
		caption_label = _label("", 17, Color(1, 1, 1))
		caption_label.name = "Caption"
		caption_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		caption_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
		caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		add_child(caption_label)
		caption_label.offset_top = -236.0      # above the hint pill and the vitals
		caption_label.offset_bottom = -210.0
		caption_label.offset_left = -400.0
		caption_label.offset_right = 400.0
	var dir := ""
	var cam := get_viewport().get_camera_3d()
	if pos is Vector3 and cam:
		var local: Vector3 = cam.global_transform.affine_inverse() * pos
		dir = "  >" if local.x > 4.0 else ("<  " if local.x < -4.0 else "")
	caption_label.text = (dir if dir.begins_with("<") else "") + text + (dir if dir.ends_with(">") else "")
	caption_label.visible = true
	_caption_t = 3.0


## Refresh the E prompt ~8x a second (the target scan walks two groups).
func _update_prompt(dt: float) -> void:
	if prompt_box == null:
		return
	_prompt_t -= dt
	if _prompt_t > 0.0:
		return
	_prompt_t = 0.12
	var pl := get_tree().get_first_node_in_group("player")
	if tame_label and pl:
		tame_label.text = tame_text(pl)
	var txt: String = pl.interact_prompt() if pl and pl.has_method("interact_prompt") and not (panel and panel.visible) else ""
	prompt_box.visible = txt != ""
	if txt != "" and prompt_label.text != txt:
		prompt_label.text = txt
		var w := prompt_box.get_combined_minimum_size().x
		prompt_box.offset_left = -w * 0.5
		prompt_box.offset_right = w * 0.5


func _process(dt: float) -> void:
	if hurt_rect:
		hurt_strength = move_toward(hurt_strength, 0.0, dt * 1.8)
		(hurt_rect.material as ShaderMaterial).set_shader_parameter("strength", hurt_strength)
	level_label.text = "%s  -  Level %d" % [GameState.display_name(), GameState.level]
	bars["health"].max_value = GameState.max_health
	bars["health"].value = GameState.health
	_update_trail(dt)
	_update_prompt(dt)
	_update_loading(dt)
	_update_reticle()
	if caption_label and caption_label.visible:
		_caption_t -= dt
		if _caption_t <= 0.0:
			caption_label.visible = false
	_explore_t -= dt
	if _explore_t <= 0.0:
		_explore_t = 0.5
		var epl := get_tree().get_first_node_in_group("player") as Node3D
		if epl and not epl.get("in_undercroft"):
			GameState.mark_explored(epl.global_position)
		if epl:
			for cn in get_tree().get_nodes_in_group("creature"):
				var cc := cn as Creature
				if cc and not GameState.species_seen.has(cc.species_id) and GameData.species.has(cc.species_id) and cc.global_position.distance_to(epl.global_position) < 25.0:
					GameState.species_seen.append(cc.species_id)   # M20 bestiary
					Events.say("New in your bestiary: %s (J)" % str(GameData.species[cc.species_id].get("name", cc.species_id)))
	bars["food"].value = GameState.food
	bars["mana"].max_value = GameState.max_mana()
	bars["mana"].value = GameState.mana
	var pl := get_tree().get_first_node_in_group("player") as Node3D
	if pl:
		var el := GameData.element_at(pl.global_position.x, pl.global_position.z)
		var ec := GameData.element_color(el)
		var strong := el == GameState.walker_element()
		bars["mana"].modulate = ec.lightened(0.2) * (1.0 + 0.25 * sin(Time.get_ticks_msec() / 250.0)) if strong else ec
		bars["mana"].tooltip_text = "%s mana %.0f / %.0f%s" % [GameData.mana_cfg.get("elements", {}).get(el, {}).get("name", el), GameState.mana, GameState.max_mana(), " (your element: faster regen)" if strong else ""]
	var mnt = get_tree().get_first_node_in_group("player").get("riding") if get_tree().get_first_node_in_group("player") else null
	if mnt != null and is_instance_valid(mnt):
		bars["stamina"].max_value = mnt.max_mount_stamina()
		bars["stamina"].value = mnt.mount_stamina
	else:
		bars["stamina"].max_value = 100.0
		bars["stamina"].value = GameState.stamina
	bars["xp"].max_value = GameData.xp_for_level(GameState.level)
	bars["xp"].value = GameState.xp
	bars["weight"].max_value = GameState.max_carry()
	bars["weight"].value = minf(GameState.carry_weight(), GameState.max_carry())
	bars["weight"].modulate = Color(1.6, 0.4, 0.4) if GameState.overloaded() else Color.WHITE
	bars["weight"].tooltip_text = "%.0f / %.0f" % [GameState.carry_weight(), GameState.max_carry()]
	for vk in value_labels:
		var vb: ProgressBar = bars[vk]
		var vtxt := "%d / %d" % [roundi(vb.value), roundi(vb.max_value)] if vk != "xp" else "%d%%" % roundi(100.0 * vb.value / maxf(vb.max_value, 1.0))
		(value_labels[vk] as Label).text = "" if vb.max_value > 99999.0 else vtxt   # tour god-mode
	if _district_fade > 0.0:
		_district_fade -= dt
		district_label.modulate.a = clampf(_district_fade, 0.0, 1.0)
		district_label.position.y = 124.0 if boss_box.visible else 70.0   # stay clear of the boss bar
	if boss and is_instance_valid(boss):
		boss_label.text = boss.display_name()
		boss_bar.max_value = boss.max_hp
		boss_bar.value = boss.hp
	var p := get_tree().get_first_node_in_group("player")
	if p:
		var cd: Vector2 = p.cooldowns()
		var w := GameState.walker()
		var q := "%s %s" % [w.get("q", {}).get("name", "Q"), "READY" if cd.x <= 0 else "%.0fs" % cd.x]
		var f := "%s %s" % [w.get("f", {}).get("name", "F"), "READY" if cd.y <= 0 else "%.0fs" % cd.y]
		var gs: String = p.equipped_guild_spell() if p.has_method("equipped_guild_spell") else ""
		var gtxt := ""
		if gs != "":
			var gcd := float(p.spell_cd.get(gs, 0.0))
			gtxt = "    [R] %s %s" % [p.GuildSpells.all()[gs]["name"], "READY" if gcd <= 0.0 else "%.0fs" % gcd]
		hotbar.text = _hotbar_text(p) + "\n[Q] " + q + "    [F] " + f + gtxt + "    [Z] Summon (%d)" % int(GameData.mana_cost("summon")) + ("    [Y] %s" % GameState.artifact_name(GameState.equipped_artifact) if GameState.equipped_artifact != "" else "")


## Brief red pulse on the mana bar when a spell can't be paid for.
func flash_mana() -> void:
	var b: ProgressBar = bars.get("mana")
	if b:
		var tw := create_tween()
		tw.tween_property(b, "self_modulate", Color(2.0, 0.4, 0.4), 0.08)
		tw.tween_property(b, "self_modulate", Color.WHITE, 0.4)


var world_map: Control = null
var _explore_t := 0.0


## Have the chart ready before anybody asks for it.
func chart_world() -> void:
	if world_map == null:
		_make_world_map()
	world_map.prepare()


func _make_world_map() -> void:
	world_map = preload("res://scripts/ui/world_map.gd").new()
	world_map.name = "WorldMap"
	world_map.theme = UITheme.build()
	add_child(world_map)


func toggle_world_map() -> void:
	if world_map == null:
		_make_world_map()
	if world_map.visible:
		world_map.close()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		var pl := get_tree().get_first_node_in_group("player") as Node3D
		if pl:
			GameState.mark_explored(pl.global_position)
		world_map.open()
		if world_map.get_parent() == self:
			move_child(world_map, get_child_count() - 1)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		Sound.play("ui_open")


func world_map_open() -> bool:
	return world_map != null and world_map.visible


func _unhandled_input(event: InputEvent) -> void:
	if menu and menu.visible and (event.is_action_pressed("pause") or (menu.tab == "map" and event.is_action_pressed("world_map"))):
		menu.close()
		get_viewport().set_input_as_handled()
		return
	if world_map_open() and (event.is_action_pressed("pause") or event.is_action_pressed("world_map")):
		toggle_world_map()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("pause"):
		if title_screen and title_screen.visible:
			if panel.visible:
				close_panel()
			elif title_page != "main":
				title_page_main()
		elif _panel_mode == "note":
			close_panel()
		else:
			toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if title_screen and title_screen.visible:
		return
	if paused():
		return
	if event.is_action_pressed("craft_menu"):
		toggle_panel("craft")
	elif event.is_action_pressed("inventory"):
		toggle_panel("inventory")
	elif event.is_action_pressed("spellbook"):
		toggle_panel("spells")
	elif event.is_action_pressed("engrams"):
		toggle_panel("engrams")
	elif event.is_action_pressed("quest_log"):
		toggle_panel("quests")
	elif event.is_action_pressed("settings_menu"):
		toggle_panel("settings")
	elif event.is_action_pressed("coop_menu"):
		toggle_panel("coop")
	elif event.is_action_pressed("help"):
		_set_help(help_label.text.length() < 20)
	elif event.is_action_pressed("world_map") and (menu.visible or not panel.visible):
		menu.toggle("map")


var title_card: VBoxContainer = null


## Boss intro name card (centre screen), faded in; boss_title_hide fades it out.
func boss_title(name: String, sub: String) -> void:
	if title_card == null:
		title_card = VBoxContainer.new()
		# Full-width strip a third of the way down: clear of the boss bar.
		title_card.anchor_left = 0.0
		title_card.anchor_right = 1.0
		title_card.anchor_top = 0.3
		title_card.anchor_bottom = 0.3
		title_card.offset_left = 0.0
		title_card.offset_right = 0.0
		title_card.offset_top = 0.0
		title_card.offset_bottom = 0.0
		title_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var t := _label("", 54, Color(1.0, 0.82, 0.42))
		t.name = "Name"
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		t.add_theme_constant_override("outline_size", 10)
		title_card.add_child(t)
		var s := _label("", 22, Color(0.9, 0.88, 0.84))
		s.name = "Sub"
		s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title_card.add_child(s)
		add_child(title_card)
	(title_card.get_node("Name") as Label).text = name.to_upper()
	(title_card.get_node("Sub") as Label).text = sub
	title_card.visible = true
	title_card.modulate.a = 0.0
	create_tween().tween_property(title_card, "modulate:a", 1.0, 0.6)


func boss_title_hide() -> void:
	if title_card and title_card.visible:
		var tw := create_tween()
		tw.tween_property(title_card, "modulate:a", 0.0, 0.8)
		tw.tween_callback(func(): title_card.visible = false)


const TRUTH_TIME := 8.0
var truth_card: PanelContainer = null
var truth_text: Label = null
var truth_speaker: Label = null
var _truth_tween: Tween = null


func _on_boss_defeated(id: String) -> void:
	boss_box.visible = false
	boss = null
	show_guardian_truth(id)


## The one true sentence a guardian speaks as it falls (data/lore.json),
## centred for a few seconds; the journal keeps it (see _fill_quests).
func show_guardian_truth(id: String) -> void:
	var truth := str(GameData.lore_cfg.get("guardian_truths", {}).get(id, ""))
	if truth == "":
		return
	if truth_card == null:
		truth_card = PanelContainer.new()
		truth_card.anchor_left = 0.2
		truth_card.anchor_right = 0.8
		truth_card.anchor_top = 0.26
		truth_card.anchor_bottom = 0.26
		truth_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Dark backing: the arena behind can be any brightness.
		var back := StyleBoxFlat.new()
		back.bg_color = Color(0.03, 0.03, 0.05, 0.72)
		back.set_corner_radius_all(6)
		back.set_content_margin_all(18)
		truth_card.add_theme_stylebox_override("panel", back)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 8)
		truth_text = _label("", 28, Color(0.96, 0.93, 0.85))
		truth_text.autowrap_mode = TextServer.AUTOWRAP_WORD
		truth_speaker = _label("", 18, Color(1.0, 0.82, 0.42))
		for l: Label in [truth_text, truth_speaker]:
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			box.add_child(l)
		truth_card.add_child(box)
		add_child(truth_card)
	truth_text.text = "\"%s\"" % truth
	truth_speaker.text = str(GameData.bosses.get(id, {}).get("name", "Guardian"))
	truth_card.visible = true
	truth_card.modulate.a = 0.0
	if _truth_tween:
		_truth_tween.kill()
	_truth_tween = create_tween()
	_truth_tween.tween_property(truth_card, "modulate:a", 1.0, 0.8)
	_truth_tween.tween_interval(TRUTH_TIME)
	_truth_tween.tween_property(truth_card, "modulate:a", 0.0, 1.2)
	_truth_tween.tween_callback(func(): truth_card.visible = false)


## Flash the screen edge toward `dir` (screen space, y down).
func hurt_flash(dir: Vector2, amount: float = 1.0) -> void:
	hurt_strength = clampf(maxf(hurt_strength, amount), 0.0, 1.0)
	(hurt_rect.material as ShaderMaterial).set_shader_parameter("dir", dir)


func _on_message(text: String) -> void:
	var l := _label(text, 15)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART   # narrow column, clear of the hotbar
	l.custom_minimum_size.x = log_box.custom_minimum_size.x
	log_box.add_child(l)
	while log_box.get_child_count() > 8:
		UITheme.discard(log_box.get_child(0))
	var tw := create_tween()
	tw.tween_interval(6.0)
	tw.tween_property(l, "modulate:a", 0.0, 1.5)


func _on_district(g: Dictionary) -> void:
	if g.is_empty():
		district_label.text = "The Tenth Plaza\nNeutral ground"
	else:
		district_label.text = "%s\n%s" % [g["name"], g["theme"]]
	_district_fade = 4.0


func _hotbar_text(p: Node) -> String:
	var parts: Array = ["[1] Fists" + (" *" if GameState.equipped == "" else "")]
	var i := 2
	for t in p.tools_owned():
		if i > 6:
			break
		parts.append("[%d] %s%s" % [i, GameData.item_name(t), " *" if GameState.equipped == t else ""])
		i += 1
	return "   ".join(parts)


func _refresh_hotbar() -> void:
	pass                          # the layout's slots refresh themselves (hud_layout.gd)


func _refresh_quests() -> void:
	var lines: Array = ["QUESTS (J)"]
	for key in GameState.active_quests:
		var a: Dictionary = GameState.active_quests[key]
		var q := GameState.quest_def(a["id"])
		var mark := "  [ready]" if GameState.quest_ready(key) else ""
		lines.append("- %s  %d/%d%s" % [q["title"], GameState.quest_progress(key), int(q["count"]), mark])
	for id: String in GameState.side:
		var sq: Node = get_tree().get_first_node_in_group("side_quests")
		if sq:
			lines.append("- %s: %s" % [sq.quests[id]["title"], sq.step(id)["goal"]])
	if lines.size() == 1:
		lines.append("Find a guild quest giver (yellow !)")
	quest_tracker.text = "\n".join(lines)
	if layout:
		layout.refresh_quests()
	if _panel_mode == "quests":
		_fill_quests()


# ------------------------------------------------------------------ panel

## Something on the screen is taking the keys: a menu, a panel, the map, a pause.
func busy() -> bool:
	return panel.visible or (menu != null and menu.visible) or world_map_open() or paused() or (title_screen != null and title_screen.visible)


## The quest log inside the full-screen menu (its Quests tab).
func show_quests() -> void:
	_panel_mode = "quests"
	panel.visible = true
	panel.move_to_front()
	_fill_quests()


func toggle_panel(mode: String) -> void:
	if MENU_TABS.has(mode):
		if panel.visible and _panel_mode != "quests":
			close_panel()
		menu.toggle(mode)
		return
	menu.close()
	if panel.visible and _panel_mode == mode:
		close_panel()
		return
	_panel_mode = mode
	panel.visible = true
	panel.move_to_front()     # above the title / pause menus
	Sound.play("ui_open", null, 1.0, -6.0)
	_set_mouse(false)
	match mode:
		"settings": _fill_settings()
		"coop": _fill_coop()
		"bestiary": _fill_bestiary()
		"credits": _fill_credits()
		"travel": _fill_travel()


# ------------------------------------------------------------------ settings

const REBINDABLE := ["move_forward", "move_back", "move_left", "move_right", "jump", "sprint", "descend",
	"interact", "ability_q", "ability_f", "summon", "artifact_cycle", "dodge", "eat", "tame_follow", "tame_breed", "tame_load", "tame_unload", "tame_attack", "tame_stance", "tame_abilities",
	"build_mode", "build_rotate", "build_tier", "craft_menu", "inventory", "spellbook", "engrams", "spell_wheel", "spell_1", "spell_2", "spell_3", "spell_4", "quick_2", "quick_3", "quick_4", "quest_log", "settings_menu", "coop_menu", "save", "load"]
var rebinding := ""          # action waiting for a key press ("" = none)


func _input(event: InputEvent) -> void:
	if rebinding == "" or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	get_viewport().set_input_as_handled()
	if event.physical_keycode != KEY_ESCAPE:
		Settings.rebind(rebinding, event.physical_keycode)
		Settings.save_settings()
	rebinding = ""
	_fill_settings()


func _slider(key: String, lo: float, hi: float, step: float, label: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	var l := _label(label.rpad(18), 14)
	l.custom_minimum_size = Vector2(180, 0)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = float(Settings.get_value(key))
	s.custom_minimum_size = Vector2(260, 0)
	var val := _label("%.2f" % s.value, 14)
	s.value_changed.connect(func(v): Settings.set_value(key, v); val.text = "%.2f" % v; Settings.save_settings(); if key == "hud_scale": apply_accessibility())
	row.add_child(s)
	row.add_child(val)
	return row


var settings_tab := "game"         # game | world


func _settings_tabs() -> void:
	var row := HBoxContainer.new()
	row.name = "Tabs"
	for t: Array in [["game", "Sound, picture and keys"], ["world", "World rules"]]:
		var b := Button.new()
		b.name = t[0]
		b.text = t[1]
		b.toggle_mode = true
		b.button_pressed = settings_tab == t[0]
		b.custom_minimum_size = Vector2(250, 38)
		b.pressed.connect(func() -> void:
			settings_tab = t[0]
			_fill_settings(), CONNECT_DEFERRED)
		row.add_child(b)
	panel_body.add_child(row)


## Sliders for how the game plays (data/world_rules.json).
func _world_rules() -> void:
	var guest: bool = not Settings.host_rules.is_empty()
	var intro := _label("You play by the host's rules while you are in their world." if guest else "How the world treats you. x1 is the game as designed; changes work at once, in every game you load.", 13, Color(0.75, 0.75, 0.72))
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD
	intro.custom_minimum_size = Vector2(590, 0)
	panel_body.add_child(intro)
	for g: Dictionary in Settings.rule_groups():
		panel_body.add_child(_label("\n" + str(g["name"]), 18, Color(1, 0.9, 0.5)))
		for r: Array in g["rules"]:
			panel_body.add_child(_rule_row(r, guest))
	var back := Button.new()
	back.name = "RulesBack"
	back.text = "Set everything back to x1"
	back.disabled = guest or Settings.my_rules().is_empty()
	back.pressed.connect(func() -> void:
		Settings.reset_rules()
		Settings.save_settings()
		_rules_moved()
		_fill_settings(), CONNECT_DEFERRED)
	panel_body.add_child(back)


func _rule_row(r: Array, guest: bool) -> Control:
	var key := str(r[0])
	var box := VBoxContainer.new()
	box.name = "Rule_" + key
	box.add_theme_constant_override("separation", 0)
	var row := HBoxContainer.new()
	var l := _label(str(r[1]), 14)
	l.custom_minimum_size = Vector2(210, 0)
	row.add_child(l)
	var s := HSlider.new()
	s.name = "Slider"
	s.min_value = float(r[2])
	s.max_value = float(r[3])
	s.step = float(r[4])
	s.value = Settings.rule(key)
	s.editable = not guest
	s.custom_minimum_size = Vector2(290, 24)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var show_ := func(v: Label) -> void:
		v.text = "x%s" % String.num(s.value, 2)
		v.modulate = Color.WHITE if is_equal_approx(s.value, 1.0) else Color(1, 0.85, 0.4)
	var val := _label("", 15)
	val.custom_minimum_size = Vector2(60, 0)
	show_.call(val)
	s.value_changed.connect(func(v: float) -> void:
		Settings.set_rule(key, v)
		show_.call(val)
		Settings.save_settings()
		_rules_moved()
		var back := panel_body.get_node_or_null("RulesBack") as Button
		if back:
			back.disabled = Settings.my_rules().is_empty())
	row.add_child(s)
	row.add_child(val)
	box.add_child(row)
	var about := _label(str(r[5]), 12, Color(0.68, 0.68, 0.66))
	about.autowrap_mode = TextServer.AUTOWRAP_WORD
	about.custom_minimum_size = Vector2(590, 0)
	box.add_child(about)
	return box


func _rules_moved() -> void:
	get_tree().call_group("creature", "rules_moved")


func _fill_settings() -> void:
	_clear_panel("Settings (F2)")
	_settings_tabs()
	if settings_tab == "world":
		_world_rules()
		return
	for spec in [["master", 0, 1, 0.05, "Master volume"], ["music", 0, 1, 0.05, "Music"], ["sfx", 0, 1, 0.05, "Effects"],
			["ambience", 0, 1, 0.05, "Ambience"], ["mouse_sens", 0.2, 3, 0.05, "Mouse sensitivity"], ["fov", 55, 100, 1, "Field of view"]]:
		panel_body.add_child(_slider(spec[0], spec[1], spec[2], spec[3], spec[4]))
	panel_body.add_child(_slider("hud_scale", 0.75, 1.5, 0.05, "HUD scale"))
	for spec in [["invert_y", "Invert mouse Y"], ["shadows", "Sun shadows"], ["subtitles", "Subtitles for sounds"], ["colorblind", "Colour-blind-safe colours"]]:
		var cb := CheckBox.new()
		cb.text = spec[1]
		cb.button_pressed = bool(Settings.get_value(spec[0]))
		var key: String = spec[0]
		cb.toggled.connect(func(on): Settings.set_value(key, on); Settings.save_settings(); apply_accessibility())
		panel_body.add_child(cb)
	_graphics_part()
	panel_body.add_child(_label("\nKeys  (click, then press a key; Esc cancels)", 18, Color(1, 0.9, 0.5)))
	var grid := GridContainer.new()
	grid.columns = 4
	for action: String in REBINDABLE:
		grid.add_child(_label(action.replace("_", " ").capitalize(), 13))
		var b := Button.new()
		b.text = "..." if rebinding == action else Settings.key_name(action)
		b.custom_minimum_size = Vector2(90, 0)
		b.pressed.connect(func(): rebinding = action; _fill_settings())
		grid.add_child(b)
	panel_body.add_child(grid)
	var reset := Button.new()
	reset.text = "Reset keys to defaults"
	reset.pressed.connect(func(): Settings.reset_bindings(); Settings.save_settings(); _fill_settings())
	panel_body.add_child(reset)
	var cr := Button.new()
	cr.text = "Credits"
	cr.pressed.connect(func() -> void: toggle_panel("credits"), CONNECT_DEFERRED)
	panel_body.add_child(cr)


var _rate_text := ""             # what the last frame rate test found


func _graphics_part() -> void:
	var keeper: Node = get_tree().get_first_node_in_group("frame_keeper")
	if keeper == null:
		return
	panel_body.add_child(_label("\nGraphics", 18, Color(1, 0.9, 0.5)))
	var row := HBoxContainer.new()
	row.name = "GraphicsSteps"
	var auto := bool(Settings.get_value("auto_quality"))
	var pick := func(text: String, on: bool, what: Callable) -> void:
		var b := Button.new()
		b.text = text
		b.toggle_mode = true
		b.button_pressed = on
		b.pressed.connect(func() -> void:
			what.call()
			Settings.save_settings()
			_fill_settings(), CONNECT_DEFERRED)
		row.add_child(b)
	pick.call("Automatic", auto, func() -> void: Settings.set_value("auto_quality", true))
	for i: int in [0, 1, 2, 4, 5]:
		pick.call(["Ultra", "High", "Medium", "", "Low", "Lowest"][i], not auto and keeper.step == i, func() -> void:
			Settings.set_value("auto_quality", false)
			keeper.use(i))
	panel_body.add_child(row)
	panel_body.add_child(_label("Automatic eases the graphics by itself when the game runs slowly. Now: %s." % keeper.NAMES[keeper.step], 13, Color(0.75, 0.75, 0.72)))
	var cb := CheckBox.new()
	cb.text = "Show the frame rate"
	cb.button_pressed = bool(Settings.get_value("show_fps"))
	cb.toggled.connect(func(on: bool) -> void:
		Settings.set_value("show_fps", on)
		Settings.save_settings()
		keeper.show_rate(on))
	panel_body.add_child(cb)
	var t := Button.new()
	t.name = "RateTest"
	t.text = "Test this computer and pick the best setting (up to 20 seconds)"
	t.disabled = title_screen != null or keeper.testing
	t.tooltip_text = "Start or load a game first" if title_screen != null else "Looks round once at each setting, where you stand"
	t.pressed.connect(func() -> void:
		_rate_text = ""
		resume()
		close_panel()
		visible = false
		keeper.test(func(text: String) -> void:
			_rate_text = text
			visible = true
			toggle_panel("settings")), CONNECT_DEFERRED)
	panel_body.add_child(t)
	if _rate_text != "":
		panel_body.add_child(_label(_rate_text, 14, Color(0.7, 0.95, 0.7)))


func _fill_credits() -> void:
	_clear_panel("Credits")
	panel_body.add_child(_label("Shardbound is made with Godot Engine (godotengine.org, MIT license).\nWith thanks to the people whose work is in it:", 14, Color(0.85, 0.84, 0.8)))
	for e: Array in preload("res://scripts/ui/credits.gd").entries():
		panel_body.add_child(_label(str(e[0]), 15, Color(1, 0.88, 0.55)))
		var l := _label("%s\n%s" % [e[1], e[2]], 13, Color(0.85, 0.85, 0.82))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(600, 0)
		panel_body.add_child(l)


# ------------------------------------------------------------------ co-op

var _coop_status := "Offline"


func _fill_coop() -> void:
	_clear_panel("Co-op (F3)")
	var coop := get_tree().get_first_node_in_group("coop")
	if coop == null:
		panel_body.add_child(_label("Co-op is not available.", 15))
		return
	if not coop.status_changed.is_connected(_on_coop_status):
		coop.status_changed.connect(_on_coop_status)
	var state := "Hosting" if coop.is_host() else ("Connected" if coop.online() else "Offline")
	panel_body.add_child(_label("%s  -  %d other Riftwalker(s)\n%s" % [state, coop.peer_count(), _coop_status], 15))
	panel_body.add_child(_label("Builds, demolitions and doors are shared; creatures, loot and quests stay your own.", 13, Color(0.8, 0.8, 0.8)))
	var row := HBoxContainer.new()
	var addr := LineEdit.new()
	addr.placeholder_text = "host address (e.g. 192.168.1.20)"
	addr.text = "127.0.0.1"
	addr.custom_minimum_size = Vector2(260, 0)
	row.add_child(addr)
	var port := SpinBox.new()
	port.min_value = 1024
	port.max_value = 65535
	port.value = coop.PORT
	row.add_child(port)
	panel_body.add_child(row)
	var buttons := HBoxContainer.new()
	for spec in [["Host", func(): coop.host(int(port.value)); _fill_coop()],
			["Join", func(): coop.join(addr.text.strip_edges(), int(port.value)); _fill_coop()],
			["Leave", func(): coop.leave(); _coop_status = "Offline"; _fill_coop()]]:
		var b := Button.new()
		b.text = spec[0]
		b.pressed.connect(spec[1])
		buttons.add_child(b)
	panel_body.add_child(buttons)


func _on_coop_status(t: String) -> void:
	_coop_status = t
	if _panel_mode == "coop":
		_fill_coop()


func close_panel() -> void:
	if menu and menu.visible:
		menu.close()
		return
	panel.visible = false
	_panel_mode = ""
	_set_mouse(title_screen == null and not paused())


func _set_mouse(captured: bool) -> void:
	var p := get_tree().get_first_node_in_group("player")
	if p:
		p.set_mouse_captured(captured)


func _clear_panel(title: String) -> void:
	UITheme.clear(panel_body)
	var h := HBoxContainer.new()
	var t := _label(title, 22, Color(1, 0.9, 0.5))
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(t)
	var x := Button.new()
	x.text = "Close"
	x.pressed.connect(close_panel)
	h.add_child(x)
	panel_body.add_child(h)


func _can_craft(r: Dictionary) -> bool:
	var st: String = r.get("station", "")
	return GameState.knows(r["out"]) and GameState.has_all(r["needs"]) and GameState.level >= int(r.get("level", 1)) and (st == "" or GameState.near_station(st))


var bestiary_sel := ""


func _fill_bestiary() -> void:
	_clear_panel("Bestiary")
	preload("res://scripts/ui/bestiary.gd").fill(self, panel_body, bestiary_sel)


## "600 XP, 10 Metal Ingot, teaches Smith's Breath".
func quest_reward(q: Dictionary) -> String:
	var rw: Dictionary = q.get("reward", {})
	var parts: Array = ["%d XP" % int(rw.get("xp", 0))]
	for id: String in rw.get("items", {}):
		parts.append("%d %s" % [int(rw["items"][id]), GameData.item_name(id)] if int(rw["items"][id]) > 1 else GameData.item_name(id))
	if rw.get("sigil", false):
		parts.append("the guild's sigil")
	var spell := GameState.spell_of_quest(q["id"])
	if spell != "":
		parts.append(("the spell %s" if not GameState.knows(spell) else "%s (you know it)") % GameData.spells[spell]["name"])
	return ", ".join(parts)


func _fill_quests() -> void:
	_clear_panel("Quest Log")
	var bbox := HBoxContainer.new()     # wrapped: the journal's page list counts direct buttons
	var bb := Button.new()
	bb.text = "Open the Bestiary (%d species met)" % GameState.species_seen.size()
	bb.pressed.connect(func(): toggle_panel("bestiary"))
	bbox.add_child(bb)
	for m: Array in [["walker", "Walker's Handbook"], ["guild", "Guild Handbook"]]:
		if m[0] == "walker" or GameState.home_guild != "":
			var mb := Button.new()
			mb.text = m[1]
			mb.pressed.connect(func() -> void:
				menu.close()
				open_manual(m[0]), CONNECT_DEFERRED)
			bbox.add_child(mb)
	panel_body.add_child(bbox)
	for key in GameState.active_quests:
		var a: Dictionary = GameState.active_quests[key]
		var q := GameState.quest_def(a["id"])
		var l := _label("%s  (%d/%d)\n   %s\n   Goal: %s. %s\n   Reward: %s" % [q["title"], GameState.quest_progress(key), int(q["count"]), q["text"], quest_goal(q), Sources.hint(q), quest_reward(q)], 14)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.custom_minimum_size = Vector2(600, 0)
		panel_body.add_child(l)
	if GameState.active_quests.is_empty():
		panel_body.add_child(_label("No active quests.", 14))
	_fill_side_list()
	var RB := preload("res://scripts/magic/rebinding.gd")
	panel_body.add_child(_label("\nThe Rebinding%s" % ("  - complete: the Accord is whole" if GameState.accord_rebound else "  - then channel the shard above the Plaza fountain"), 18, Color(1.0, 0.85, 0.5)))
	for rl in RB.lines(get_tree()):
		panel_body.add_child(_label("   " + str(rl), 14))
	var shards: Array = GameData.lore_cfg.get("shards", [])
	panel_body.add_child(_label("\nJournal - memories of the Accord (%d/%d)" % [GameState.lore_read.size(), shards.size()], 18, Color(0.7, 0.85, 1.0)))
	for li in GameState.lore_read:
		if int(li) < shards.size():
			var e: Dictionary = shards[int(li)]
			var ll := _label("%s\n   %s" % [e["title"], e["text"]], 13, Color(0.85, 0.88, 0.95))
			ll.autowrap_mode = TextServer.AUTOWRAP_WORD
			ll.custom_minimum_size = Vector2(600, 0)
			panel_body.add_child(ll)
	# Derived from the guardians beaten, so older saves get their pages too.
	var truths: Dictionary = GameData.lore_cfg.get("guardian_truths", {})
	var heard: Array = truths.keys().filter(func(id): return GameState.bosses_defeated.has(id))
	panel_body.add_child(_label("\nLast words of the guardians (%d/%d)" % [heard.size(), truths.size()], 18, Color(1.0, 0.82, 0.42)))
	for id in heard:
		var tl := _label("%s\n   \"%s\"" % [GameData.bosses[id]["name"], truths[id]], 13, Color(0.96, 0.93, 0.85))
		tl.autowrap_mode = TextServer.AUTOWRAP_WORD
		tl.custom_minimum_size = Vector2(600, 0)
		panel_body.add_child(tl)
	_fill_note_list()
	panel_body.add_child(_label("\nGuild reputation", 18, Color(1, 0.9, 0.5)))
	for g in GameData.guilds:
		panel_body.add_child(_label("%s: %d%s" % [g["name"], int(GameState.reputation.get(g["id"], 0)),
			"   (sigil earned)" if GameState.sigils.has(g["id"]) else ""], 13))


## Journal: explorer notes found so far, by guild; each title opens the page.
func _fill_note_list() -> void:
	var all: Array = GameData.notes_cfg.get("notes", [])
	panel_body.add_child(_label("\nExplorer notes (%d/%d)" % [GameState.notes_read.size(), all.size()], 18, Color(1.0, 0.82, 0.5)))
	if GameState.notes_read.is_empty():
		panel_body.add_child(_label("Look for a lit lantern and a pennant beside the roads.", 13))
	for g in GameData.guilds:
		var mine: Array = all.filter(func(n): return n["guild"] == g["id"])
		var found: Array = mine.filter(func(n): return GameState.notes_read.has(n["id"]))
		if found.is_empty():
			continue
		panel_body.add_child(_label("%s - %s (%d/%d)" % [g["name"], found[0]["author"], found.size(), mine.size()], 13, Color(0.8, 0.82, 0.88)))
		for n: Dictionary in found:
			_note_button("%d.  %s" % [int(n["part"]), n["title"]], n["id"])
	if GameState.all_notes_read():
		_note_button(str(GameData.explorer_note("closing")["title"]), "closing")


func _note_button(text: String, id: String) -> void:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.pressed.connect(show_note.bind(id))
	panel_body.add_child(b)


var note_text: RichTextLabel = null


## Reading page for one explorer note (or "closing"). *Stars* in the data are italics.
## A temple window or a notice board: its picture and what it says.
func open_reading(title: String, text: String, pic := "") -> void:
	_panel_mode = "reading"
	panel.visible = true
	panel.move_to_front()
	Sound.play("ui_open", null, 1.0, -6.0)
	_set_mouse(false)
	_clear_panel(title)
	(panel_body.get_parent() as ScrollContainer).scroll_vertical = 0
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	panel_body.add_child(row)
	if pic != "":
		var r := TextureRect.new()
		r.texture = load(pic)
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r.custom_minimum_size = Vector2(220, 440)
		row.add_child(r)
	var l := _label(text, 18, Color(0.93, 0.9, 0.82))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.custom_minimum_size = Vector2(340 if pic != "" else 580, 0)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)


## One of the two handbooks (scripts/ui/manuals.gd).
func open_manual(id: String) -> void:
	var m: Dictionary = preload("res://scripts/ui/manuals.gd").pages(id)
	open_reading(m["title"], m["text"])


func show_note(id: String) -> void:
	var n := GameData.explorer_note(id)
	if n.is_empty() or (id == "closing" and not GameState.all_notes_read()):
		return
	_panel_mode = "note"
	panel.visible = true
	panel.move_to_front()
	Sound.play("ui_open", null, 1.0, -6.0)
	_set_mouse(false)
	_clear_panel(n["title"])
	(panel_body.get_parent() as ScrollContainer).scroll_vertical = 0
	var by := _label("%s, %s\n%s" % [n["author"], n["role"], n["when"]], 14, Color(0.78, 0.74, 0.66))
	by.autowrap_mode = TextServer.AUTOWRAP_WORD
	by.custom_minimum_size = Vector2(600, 0)
	panel_body.add_child(by)
	var page := PanelContainer.new()
	var paper := StyleBoxFlat.new()
	paper.bg_color = Color(0.91, 0.86, 0.73)
	paper.set_corner_radius_all(3)
	paper.set_content_margin_all(16)
	page.add_theme_stylebox_override("panel", paper)
	note_text = RichTextLabel.new()
	note_text.bbcode_enabled = true
	note_text.fit_content = true
	note_text.scroll_active = false
	note_text.custom_minimum_size = Vector2(556, 0)
	var ink := Color(0.16, 0.12, 0.09)
	note_text.add_theme_color_override("default_color", ink)
	note_text.add_theme_constant_override("line_separation", 1)
	for f in ["normal_font_size", "italics_font_size"]:
		note_text.add_theme_font_size_override(f, 16)
	note_text.add_theme_font_override("normal_font", panel.get_theme_default_font())
	note_text.add_theme_font_override("italics_font", _slanted())
	var star := RegEx.create_from_string("\\*([^*]+)\\*")
	note_text.text = star.sub(str(n["text"]).replace("[", "[lb]"), "[i]$1[/i]", true)
	page.add_child(note_text)
	panel_body.add_child(page)
	var back := Button.new()
	back.text = "All pages (%d/%d)" % [GameState.notes_read.size(), GameData.notes_cfg["notes"].size()]
	back.pressed.connect(_open_journal)
	panel_body.add_child(back)


func _slanted() -> Font:
	var f := FontVariation.new()
	f.base_font = panel.get_theme_default_font()
	f.variation_transform = Transform2D(Vector2(1, 0.0), Vector2(0.2, 1), Vector2.ZERO)
	return f


func _open_journal() -> void:
	_panel_mode = "quests"
	_fill_quests()


## The guild's envoy, wherever they are; away = reading their board by the Plaza road.
func open_npc(npc: Node, away := false) -> void:
	_panel_mode = "npc"
	panel.visible = true
	_set_mouse(false)
	_npc_away = away
	_side_open = []
	_npc_said = {} if away or npc.town == null or npc.info.is_empty() else npc.town.next_line(npc)
	_fill_npc(npc)


var _npc_away := false
var _npc_said: Dictionary = {}


func _npc_where(npc: Node) -> void:
	if npc.town == null or npc.info.is_empty():
		return
	var now: String = npc.town.describe(npc)
	if _npc_away:
		var l := _label("%s is not here: %s%s.\nReceives visitors here from %s.\nWork can be taken and handed in at this board." % [npc.guild["npc"], now[0].to_lower(), now.substr(1), npc.town.hours(npc.info)], 15, Color(0.95, 0.9, 0.75))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.custom_minimum_size = Vector2(600, 0)
		panel_body.add_child(l)
		return
	panel_body.add_child(_label("%s\n%s" % [npc.info["job"], now], 14, Color(0.75, 0.8, 0.88)))


func _npc_line() -> void:
	if _npc_said.is_empty():
		return
	var l := _label("\"%s\"" % _npc_said["text"], 17, Color(0.95, 0.9, 0.75))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.custom_minimum_size = Vector2(600, 0)
	panel_body.add_child(l)
	if int(_npc_said["left"]) > 0:
		panel_body.add_child(_label("Has more to tell you. Come back in a while.", 13, Color(0.7, 0.7, 0.7)))


## A resident of a town: one line per conversation (town_life.gd picks it).
func open_person(c: Node, said: Dictionary) -> void:
	_panel_mode = "npc"
	panel.visible = true
	_set_mouse(false)
	_side_open = []
	_fill_person(c, said)


func _fill_person(c: Node, said: Dictionary) -> void:
	_clear_panel(str(c.info["name"]))
	panel_body.add_child(_label("%s\n%s" % [c.info["job"], c.town.describe(c)], 14, Color(0.75, 0.8, 0.88)))
	var l := _label("\n\"%s\"\n" % said["text"], 17, Color(0.95, 0.9, 0.75))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.custom_minimum_size = Vector2(600, 0)
	panel_body.add_child(l)
	if int(said["left"]) > 0:
		panel_body.add_child(_label("Has more to tell you. Come back in a while.", 13, Color(0.7, 0.7, 0.7)))
	_shop_part(c.info)
	_side_part(str(c.info["id"]), func(text: String) -> void: _fill_person(c, {"text": text, "left": 0}))


## A shopkeeper trades wherever you meet them.
func _shop_part(info: Dictionary) -> void:
	var Trade := preload("res://scripts/npc/trade.gd")
	var shop: Dictionary = Trade.shop_of(str(info["id"]))
	if shop.is_empty():
		return
	var b := Button.new()
	b.name = "Trade"
	b.text = "Trade  -  %s (%s)" % [shop["name"], str(Trade.kind(shop)["title"]).to_lower()]
	b.pressed.connect(func() -> void: menu.open_shop(info), CONNECT_DEFERRED)
	panel_body.add_child(b)


var _side_open: Array = []       # [quest id, target index] of the question just asked


## Side quests in a conversation: what they ask of you, and what you came for.
## again.call(text) draws the panel anew with their answer.
func _side_part(who: String, again: Callable) -> void:
	var sq: Node = get_tree().get_first_node_in_group("side_quests")
	if sq == null:
		return
	var press := func(text: String, on: bool, what: Callable) -> void:
		var b := Button.new()
		b.text = text
		b.disabled = not on
		b.pressed.connect(what, CONNECT_DEFERRED)      # it clears the panel, this button with it
		panel_body.add_child(b)
	if not _side_open.is_empty():
		var id: String = _side_open[0]
		var i: int = _side_open[1]
		for k: Dictionary in sq.target(id, i)["picks"]:
			press.call(k["ask"], sq.can_give(sq.target(id, i)), func() -> void:
				_side_open = []
				sq.meet(id, i, k["key"])
				again.call(k["say"]))
		return
	for a: Array in sq.asks(who):
		var t: Dictionary = sq.target(a[0], a[1])
		var text := str(t["ask"])
		for it: String in t.get("items", {}):
			text += "  (%d / %d %s)" % [mini(GameState.count(it), int(t["items"][it])), int(t["items"][it]), GameData.item_name(it)]
		panel_body.add_child(_label("\n" + str(sq.quests[a[0]]["title"]), 15, sq.BLUE))
		press.call(text, sq.can_give(t), func() -> void:
			var said: String = sq.line(a[0], a[1])
			if t.has("picks"):
				_side_open = a
			else:
				sq.meet(a[0], a[1])
			again.call(said))
	var q: Dictionary = sq.offer_of(who)
	if not q.is_empty():
		panel_body.add_child(_label("\n" + str(q["title"]), 17, sq.BLUE))
		var l := _label("\"%s\"" % q["offer"], 15, Color(0.95, 0.9, 0.75))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.custom_minimum_size = Vector2(600, 0)
		panel_body.add_child(l)
		var plain := _label(sq.summary(q), 13, Color(0.75, 0.85, 0.95))       # what it asks, in plain words
		plain.autowrap_mode = TextServer.AUTOWRAP_WORD
		plain.custom_minimum_size = Vector2(600, 0)
		panel_body.add_child(plain)
		press.call("I'll do it", true, func() -> void:
			sq.accept(who)
			again.call(str(q["offer"])))


## What you saw when you waited somewhere for a side quest.
func open_tale(title: String, text: String) -> void:
	_panel_mode = "tale"
	panel.visible = true
	_set_mouse(false)
	_clear_panel(title)
	var l := _label("\n%s\n" % text, 17, Color(0.88, 0.92, 1.0))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.custom_minimum_size = Vector2(600, 0)
	panel_body.add_child(l)


## Journal: side quests under way, with everybody still waited for.
func _fill_side_list() -> void:
	var sq: Node = get_tree().get_first_node_in_group("side_quests")
	if sq == null or (GameState.side.is_empty() and GameState.side_done.is_empty()):
		return
	var put := func(text: String, size: int, col: Color) -> void:
		var l := _label(text, size, col)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.custom_minimum_size = Vector2(600, 0)
		panel_body.add_child(l)
	panel_body.add_child(_label("\nSide quests (%d / %d done)" % [GameState.side_done.size(), sq.quests.size()], 18, sq.BLUE))
	for id: String in GameState.side:
		var many := "  (%d / %d)" % [sq.have(id), sq.need(id)] if sq.need(id) > 1 else ""
		put.call("%s, for %s\n   %s%s" % [sq.quests[id]["title"], sq.main.town_life.whereabouts(id)["name"], sq.step(id)["goal"], many], 14, Color(0.95, 0.95, 0.9))
		for i in (sq.step(id)["targets"] as Array).size():
			put.call("      " + sq.describe(id, i), 13, Color(0.6, 0.65, 0.6) if sq.got(id, i) else Color(0.78, 0.85, 0.92))
		var row := HBoxContainer.new()
		var b := Button.new()
		b.text = "On the compass" if GameState.side_track == id else "Show on the compass"
		b.disabled = GameState.side_track == id
		b.pressed.connect(func() -> void:
			GameState.side_track = id
			Events.quest_updated.emit(), CONNECT_DEFERRED)
		row.add_child(b)
		panel_body.add_child(row)
	if not GameState.side_done.is_empty():
		put.call("Done: " + ", ".join(GameState.side_done.keys().filter(func(k: String) -> bool: return sq.quests.has(k)).map(func(k: String) -> String: return sq.quests[k]["title"])), 13, Color(0.7, 0.75, 0.7))


func _greet_async(label: Label, g: Dictionary) -> void:
	var txt: String = await DialogueBridge.greeting(get_tree(), g["npc"], g)
	if is_instance_valid(label):
		label.text = txt


var _done_text := ""


## What a quest asks, in words (bridging quests name who takes it in).
static func quest_goal(q: Dictionary) -> String:
	return Sources.goal(q)


func _fill_npc(npc: Node) -> void:
	var g: Dictionary = npc.guild
	_clear_panel("%s  -  %s" % [g["npc"], g["name"]])
	var greet := _label(DialogueBridge.fallback_greeting(DialogueBridge.greeting_state(g["npc"], g)), 15, Color(0.95, 0.9, 0.75))
	greet.autowrap_mode = TextServer.AUTOWRAP_WORD
	greet.custom_minimum_size = Vector2(600, 0)
	_npc_where(npc)
	if _npc_away:
		greet.free()
	else:
		panel_body.add_child(greet)
		if DialogueBridge.available():
			_greet_async(greet, g)
		_npc_line()
	if _done_text != "":                 # a bridging quest's answer, spoken on turn-in
		var dl := _label(_done_text, 16, Color(1, 0.92, 0.7))
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD
		dl.custom_minimum_size = Vector2(600, 0)
		panel_body.add_child(dl)
		_done_text = ""
	if not _npc_away and not npc.info.is_empty():
		_side_part(str(npc.info["id"]), func(text: String) -> void:
			_npc_said = {"text": text, "left": 0}
			_fill_npc(npc))
		if not _side_open.is_empty():
			return                       # one thing at a time
	for key in npc.ready_quests():
		var q := GameState.quest_def(GameState.active_quests[key]["id"])
		var b := Button.new()
		b.text = "Turn in: " + q["title"]
		b.pressed.connect(func():
			if GameState.turn_in(key):
				_done_text = str(q.get("done_text", ""))
			_fill_npc(npc))
		panel_body.add_child(b)
	var avail := GameState.available_quests(g["id"])
	for q in avail:
		var l := _label("\n%s\n\"%s\"\nGoal: %s. %s\nReward: %s" % [q["title"], q["text"], quest_goal(q), Sources.hint(q), quest_reward(q)], 14)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.custom_minimum_size = Vector2(600, 0)
		panel_body.add_child(l)
		var b := Button.new()
		b.text = "Accept"
		var qq: Dictionary = q
		b.pressed.connect(func(): GameState.accept_quest(qq, g["id"]); _fill_npc(npc))
		panel_body.add_child(b)
	if avail.is_empty() and npc.ready_quests().is_empty():
		panel_body.add_child(_label("\n\"Return when you have grown stronger, Riftwalker.\"", 15))
	# M19: wear the guild's colours once it trusts you.
	var pl := get_tree().get_first_node_in_group("player")
	if pl and pl.has_method("wear_outfit") and int(GameState.reputation.get(g["id"], 0)) >= int(pl.OUTFIT_REP):
		var ob := Button.new()
		var wearing: bool = GameState.worn_outfit == str(g["id"])
		ob.text = "Take off the %s colours" % g["name"] if wearing else "Wear the %s colours" % g["name"]
		ob.pressed.connect(func(): pl.wear_outfit("" if wearing else str(g["id"])); _fill_npc(npc))
		panel_body.add_child(ob)


# ------------------------------------------------------------------ title

var title_box: VBoxContainer = null
var _hidden_for_title: Array = []
var title_page := ""            # main / new / load
var new_slot := "slot1"


## Title screen over the live world (main.gd orbits a camera over the Plaza):
## a translucent side column with Continue / New game / Load game / Settings / Quit.
func show_title() -> void:
	_hidden_for_title.clear()
	for c in get_children():          # no gameplay HUD behind the title
		if c is CanvasItem and c.visible and c != panel:
			c.visible = false
			_hidden_for_title.append(c)
	title_screen = Control.new()
	title_screen.name = "TitleScreen"
	title_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	title_screen.theme = UITheme.build()
	add_child(title_screen)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.02, 0.05, 0.72)
	shade.anchor_bottom = 1.0
	shade.anchor_right = 0.0
	shade.offset_right = 560.0
	title_screen.add_child(shade)
	var fade := ColorRect.new()     # soft edge between the column and the world
	fade.color = Color(0.02, 0.02, 0.05, 0.32)
	fade.anchor_bottom = 1.0
	fade.offset_left = 560.0
	fade.offset_right = 600.0
	title_screen.add_child(fade)
	title_box = VBoxContainer.new()
	title_box.position = Vector2(56, 90)
	title_box.custom_minimum_size = Vector2(450, 0)
	title_box.add_theme_constant_override("separation", 10)
	title_screen.add_child(title_box)
	title_screen.modulate.a = 0.0
	create_tween().tween_property(title_screen, "modulate:a", 1.0, 1.2)
	title_page_main()
	_set_mouse(false)


func _title_header() -> void:
	UITheme.clear(title_box)
	title_box.add_child(_label("SHARDBOUND", 64, Color(1, 0.85, 0.4)))
	title_box.add_child(_label("The Ten Guilds", 26, Color(0.85, 0.88, 0.95)))
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 30)
	title_box.add_child(sp)


func _title_button(text: String, cb: Callable, size: int = 22) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", size)
	b.pressed.connect(cb)
	_menu_sounds(b)
	title_box.add_child(b)
	return b


func title_page_main() -> void:
	title_page = "main"
	_title_header()
	var last := GameState.latest_slot()
	if last != "":
		var info := GameState.save_info(last)
		var wname: String = info["name"] if str(info.get("name", "")) != "" else str(GameData.riftwalkers.get(info["riftwalker"], {}).get("name", info["riftwalker"]))
		_title_button("Continue  -  %s, level %d" % [wname, int(info["level"])],
			func(): _begin(str(info["riftwalker"]), true, last if last != "autosave" else GameState.SLOTS[0], last))
	_title_button("New game", title_page_new)
	if last != "":
		_title_button("Load game", title_page_load)
	_title_button("Settings", func(): toggle_panel("settings"))
	_title_button("Credits", func(): toggle_panel("credits"))
	_title_button("Quit", func(): get_tree().quit())
	_focus_first(title_box)
	title_box.add_child(_label("\nTen guilds, one shattered city. Tame, build, survive.", 15, Color(0.75, 0.78, 0.85)))


func title_page_new() -> void:
	title_page = "new"
	_title_header()
	title_box.add_child(_label("Save slot", 18, Color(0.8, 0.9, 1)))
	var row := HBoxContainer.new()
	title_box.add_child(row)
	var group := ButtonGroup.new()
	for s in GameState.SLOTS:
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.text = "%s%s" % [s.replace("slot", "Slot "), "" if GameState.save_info(s).is_empty() else " (overwrite)"]
		b.button_pressed = s == new_slot
		var ss: String = s
		b.pressed.connect(func(): new_slot = ss)
		row.add_child(b)
	title_box.add_child(_label("\nChoose your calling, then create your walker", 18, Color(0.8, 0.9, 1)))
	for id in GameData.riftwalkers:
		var w: Dictionary = GameData.riftwalkers[id]
		var wid: String = id
		_title_button("%s  (%s)  -  Q: %s, F: %s" % [w["name"], w["element"], w["q"]["name"], w["f"]["name"]],
			func(): open_creator(wid), 16)
	_title_button("Back", title_page_main, 18)
	_focus_first(title_box)


func title_page_load() -> void:
	title_page = "load"
	_title_header()
	title_box.add_child(_label("Load game", 18, Color(0.8, 0.9, 1)))
	for s in GameState.SLOTS + ["autosave"]:
		var info := GameState.save_info(s)
		var label: String = s.replace("slot", "Slot ").capitalize() + "  -  "
		if info.is_empty():
			label += "empty"
		else:
			var wname: String = info["name"] if str(info.get("name", "")) != "" else str(GameData.riftwalkers.get(info["riftwalker"], {}).get("name", info["riftwalker"]))
			var when := Time.get_datetime_string_from_unix_time(int(info["saved_at"]), true) if int(info["saved_at"]) > 0 else "?"
			label += "%s, level %d, %d guardians  (%s)" % [wname, int(info["level"]), int(info["bosses"]), when]
		var ss: String = s
		var b := _title_button(label, func(): _begin(str(info.get("riftwalker", "")), true, ss if ss != "autosave" else GameState.SLOTS[0], ss), 16)
		b.disabled = info.is_empty()
		if not info.is_empty() and not (info.get("look", {}) as Dictionary).is_empty():
			_slot_face(b, info["look"])
	_title_button("Back", title_page_main, 18)


## M26: the walker creator over the title (scripts/ui/walker_creator.gd);
## Start begins a new run in `new_slot` with the created look and name.
var creator: Control = null


func open_creator(wid: String) -> void:
	if creator:
		creator.queue_free()
	creator = preload("res://scripts/ui/walker_creator.gd").new()
	creator.name = "WalkerCreator"
	creator.home = str(GameData.riftwalkers.get(wid, {}).get("home", ""))
	creator.walker_name = str(GameData.riftwalkers.get(wid, {}).get("name", "Riftwalker")).split(" ")[0]
	if title_screen:
		title_screen.visible = false
	add_child(creator)
	creator.done.connect(func(lk: Dictionary, nm: String):
		GameState.walker_look = lk
		GameState.walker_name = nm
		GameState.home_guild = creator.home
		creator.queue_free()
		creator = null
		_begin(wid, false, new_slot))
	creator.cancelled.connect(func():
		creator.queue_free()
		creator = null
		if title_screen:
			title_screen.visible = true
			_focus_first(title_box))


## Start a run. `slot` is where it saves; `from` is the file it loads (autosave
## continues into slot 1).
func _begin(id: String, cont: bool, slot: String = "slot1", from: String = "") -> void:
	if cont and from != "" and from != slot:
		_copy_save(from, slot)
	close_title()
	_set_mouse(true)
	start_game.emit(id, cont, slot)


## A save slot's button shows that walker's face (M26 portraits).
func _slot_face(b: Button, lk: Dictionary) -> void:
	b.custom_minimum_size.y = 64
	b.expand_icon = false
	var tex: Texture2D = await preload("res://scripts/ui/walker_portrait.gd").render(b, lk, 56, "head")
	if is_instance_valid(b):
		b.icon = tex


## Remove the title screen and bring the gameplay HUD back.
func close_title() -> void:
	if title_screen:
		title_screen.queue_free()
	title_screen = null
	title_box = null
	for c in _hidden_for_title:
		if is_instance_valid(c):
			c.visible = true
	_hidden_for_title.clear()
	close_panel()


## Hover / focus tick and confirm chime on a menu button.
func _menu_sounds(b: Button) -> void:
	b.mouse_entered.connect(func(): Sound.play("ui_hover", null, 1.0, -14.0))
	b.focus_entered.connect(func(): Sound.play("ui_hover", null, 1.0, -14.0))
	b.pressed.connect(func(): Sound.play("ui_confirm", null, 1.0, -10.0))
	menu_buttons_wired += 1


var menu_buttons_wired := 0


## Gamepad / keyboard navigation: give the first enabled button focus.
func _focus_first(box: Control) -> void:
	for c in box.get_children():
		if c is Button and not (c as Button).disabled:
			(func() -> void:                 # the page may have been drawn again by then
				if is_instance_valid(c) and c.is_inside_tree():
					c.grab_focus()).call_deferred()
			return


func _copy_save(from: String, to: String) -> void:
	var txt := FileAccess.get_file_as_string(GameState.SAVE_DIR + from + ".json")
	var f := FileAccess.open(GameState.SAVE_DIR + to + ".json", FileAccess.WRITE)
	if f and txt != "":
		f.store_string(txt)


# ------------------------------------------------------------------ pause menu

var pause_menu: Control = null


func paused() -> bool:
	return pause_menu != null and pause_menu.visible


## Esc: close an open panel first, otherwise toggle the pause menu. Single
## player pauses the tree; in co-op the world keeps running behind the menu.
func toggle_pause() -> void:
	if title_screen:
		return
	if panel.visible:
		close_panel()
		return
	if paused():
		resume()
		return
	if pause_menu == null:
		pause_menu = Control.new()
		pause_menu.name = "PauseMenu"
		pause_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
		pause_menu.theme = UITheme.build()
		add_child(pause_menu)
		var dim := ColorRect.new()
		dim.color = Color(0.0, 0.0, 0.03, 0.55)
		dim.set_anchors_preset(Control.PRESET_FULL_RECT)
		pause_menu.add_child(dim)
	_fill_pause()
	pause_menu.visible = true
	move_child(pause_menu, get_child_count() - 1)
	var main := get_tree().current_scene
	var online: bool = main != null and main.get("coop") != null and main.coop.online()
	get_tree().paused = not online
	Sound.play("ui_open", null, 1.0, -6.0)
	_set_mouse(false)


func resume() -> void:
	if pause_menu:
		pause_menu.visible = false
	close_panel()
	get_tree().paused = false
	_set_mouse(true)


func _fill_pause(page: String = "main") -> void:
	var old := pause_menu.get_node_or_null("Box")
	if old:
		UITheme.discard(old)          # one of its buttons is what was clicked
	var box := VBoxContainer.new()
	box.name = "Box"
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-190, -230)
	box.custom_minimum_size = Vector2(380, 0)
	box.add_theme_constant_override("separation", 10)
	pause_menu.add_child(box)
	var head := _label("PAUSED", 44, Color(1, 0.85, 0.4))
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(head)
	var specs: Array = []
	if page == "main":
		specs = [["Resume", resume],
			["Save  (%s)" % GameState.current_slot.replace("slot", "Slot "), func(): GameState.save_game(); _fill_pause()],
			["Save to slot...", func(): _fill_pause("slots")],
			["Settings", func(): toggle_panel("settings")],
			["Quit to title", func(): resume(); get_tree().current_scene.quit_to_title()],
			["Quit game", func(): GameState.save_game(); get_tree().quit()]]
	else:
		for s in GameState.SLOTS:
			var info := GameState.save_info(s)
			var ss: String = s
			var txt: String = s.replace("slot", "Slot ") + ("  -  empty" if info.is_empty() else "  -  level %d" % int(info["level"]))
			specs.append([txt, func(): GameState.current_slot = ss; GameState.save_game(); _fill_pause()])
		specs.append(["Back", func(): _fill_pause()])
	for sp in specs:
		var b := Button.new()
		b.text = sp[0]
		b.add_theme_font_size_override("font_size", 20)
		var cb: Callable = sp[1]
		b.pressed.connect(cb)
		_menu_sounds(b)
		box.add_child(b)
	_focus_first(box)



## "[N] Fire Breath - ready" for the mount (or nearest tame), then the companion
## bonuses in effect ("Companions: +60% fibre, +50% carry weight").
func tame_text(pl: Node) -> String:
	var lines: Array = []
	var c = pl.get("riding")
	if c == null and pl.has_method("_nearest_tame"):
		c = pl._nearest_tame(15.0)
	if c != null and is_instance_valid(c) and c.ability_name() != "":
		var st := "ON" if c.veiled else ("ready" if c.ability_ready() else "%ds" % ceili(c._ability_cd))
		lines.append("[N] %s: %s - %s" % [c.display_name(), c.ability_name(), st])
	var parts: Array = []
	var names: Dictionary = GameData.combat_cfg.get("synergy_names", {})
	for k in GameState._companion:
		var v := float(GameState._companion[k])
		var lab := str(names.get(k, str(k).replace("loot_", "").replace("_", " ")))
		parts.append("%s%d%% %s" % ["+" if v >= 1.0 else "-", int(round(absf(v - 1.0) * 100.0)), lab])
	if not parts.is_empty():
		lines.append("Companions: " + ", ".join(parts))
	return "\n".join(lines)



# ------------------------------------------------------------------ M24 fast travel

var travel_from := ""


func open_travel(from_id: String) -> void:
	travel_from = from_id
	if panel.visible and _panel_mode == "travel":
		_fill_travel()
	else:
		toggle_panel("travel")


## Every attuned waystone, nearest first, with the road distance saved.
func _fill_travel() -> void:
	_clear_panel("Waystones - travel")
	var here: Dictionary = GameData.waystone(travel_from)
	var from_p: Vector3 = here.get("pos", Vector3.ZERO)
	var known: Array = GameData.waystone_sites().filter(func(w): return GameState.waystones_known.has(w["id"]) and w["id"] != travel_from)
	known.sort_custom(func(a, b): return (a["pos"] as Vector3).distance_to(from_p) < (b["pos"] as Vector3).distance_to(from_p))
	var hint := _label("Walk past a waystone to attune it. %d of %d attuned." % [GameState.waystones_known.size(), GameData.waystone_sites().size()], 13, Color(0.8, 0.8, 0.75))
	panel_body.add_child(hint)
	if known.is_empty():
		panel_body.add_child(_label("No other waystone is attuned yet.", 15))
		return
	for w: Dictionary in known:
		var b := Button.new()
		var km: float = (w["pos"] as Vector3).distance_to(from_p) / 1000.0
		b.text = "%s   (%.1f km)" % [w["name"], km]
		var wid: String = w["id"]
		b.pressed.connect(func():
			var pl := get_tree().get_first_node_in_group("player")
			if pl and pl.has_method("fast_travel") and pl.fast_travel(wid):
				close_panel())
		panel_body.add_child(b)
