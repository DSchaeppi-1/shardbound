extends Node3D
## See how weapons are held and swung, and tune it.
##   godot --path . res://tools/weapon_studio.tscn
## Pick a weapon and a movement, drag the time, turn the figure with the mouse.
## Change data/weapon_moves.json in any editor and press F5: the figure moves by
## the new numbers at once. A model put into assets/models/equipment/<item>.glb
## shows up here first; its kind's length, hold and turn are in the same file.
##
## Contact sheets without a window to click in (one row a weapon):
##   ... weapon_studio.tscn -- --sheet out.png iron_sword,iron_dagger [side|front]
## Or a film, as numbered pictures (30 a second): standing, walking, running, every swing:
##   ... weapon_studio.tscn -- --film out_dir iron_sword,iron_dagger [side|front]

const SB := preload("res://scripts/player/skinned_body.gd")
const RIG := preload("res://scripts/player/riftwalker_body.gd")
const Moves := preload("res://scripts/player/weapon_moves.gd")
const Armory := preload("res://scripts/items/armory.gd")
const WAYS := ["Standing", "Walking", "Running", "Jumping", "Riding"]

var who: Node3D
var spin: Node3D
var item := "iron_sword"
var way := 0
var swing := -1                    # -1 = just hold it
var u := 0.0
var playing := true
var slow := 1.0
var classic := false
var feminine := false
var info: Label
var items: Array = []
var swings_box: OptionButton
var slider: HSlider
var cam: Camera3D


func _ready() -> void:
	for id: String in GameData.items:
		if GameData.items[id].get("type", "") == "tool" and not id.contains("#"):
			items.append(id)
	items.sort_custom(func(a: String, b: String) -> bool:
		var ka: String = Moves.kind_of(a)
		var kb: String = Moves.kind_of(b)
		return ka < kb if ka != kb else a < b)
	_light()
	var a := OS.get_cmdline_user_args()
	if a.size() >= 3 and a[0] == "--sheet":
		await _sheet(a[1], a[2].split(","), a[3] if a.size() > 3 else "side")
		get_tree().quit()
		return
	if a.size() >= 3 and a[0] == "--film":
		await _film(a[1], a[2].split(","), a[3] if a.size() > 3 else "side")
		get_tree().quit()
		return
	spin = Node3D.new()
	add_child(spin)
	cam = Camera3D.new()
	cam.fov = 38
	cam.position = Vector3(0, 1.15, 4.2)
	add_child(cam)
	_floor()
	_panel()
	_make()


func _light() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.2, 0.22, 0.26)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.84, 0.95)
	env.ambient_light_energy = 0.7
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	for l: Array in [[Vector3(-0.9, -0.7, 0), 1.3], [Vector3(-0.3, 2.3, 0), 0.6]]:
		var d := DirectionalLight3D.new()
		d.rotation = l[0]
		d.light_energy = l[1]
		add_child(d)


func _floor() -> void:
	var m := MeshInstance3D.new()
	var p := PlaneMesh.new()
	p.size = Vector2(5, 5)
	m.mesh = p
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.32, 0.36, 0.32)
	m.material_override = mat
	add_child(m)
	var arrow := MeshInstance3D.new()          # the way the figure faces
	var c := CylinderMesh.new()
	c.top_radius = 0.0
	c.bottom_radius = 0.12
	c.height = 0.35
	arrow.mesh = c
	arrow.rotation.x = PI * 0.5
	arrow.position = Vector3(0, 0.02, 1.1)
	arrow.scale = Vector3(1, 1, 0.1)
	spin.add_child(arrow)


func figure(id: String, rig := false, she := false) -> Node3D:
	var b: Node3D = RIG.new() if rig else SB.new()
	if not rig:
		b.look = {"model": "character-feminine" if she else "character-medium", "skin": "#e0a47c", "hair": "#4a2218", "tunic": "#4f6d8f", "pants": "#3a2f28", "cut": "bob" if she else "short"}
	add_child(b)
	b.build(Color(0.4, 0.55, 0.75))
	b.set_held(id)
	return b


func _make() -> void:
	if who:
		who.queue_free()
	who = figure(item, classic, feminine)
	who.reparent(spin, false)
	swings_box.clear()
	swings_box.add_item("Hold", 0)
	var f: Dictionary = Moves.family(who.moves.fam)
	for s: String in f.get("swings", []):
		swings_box.add_item(s)
	if f.has("cast"):
		swings_box.add_item("cast: " + str(f["cast"]))
	swing = mini(swing, swings_box.item_count - 2)
	swings_box.select(swing + 1)


func _panel() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var v := VBoxContainer.new()
	v.position = Vector2(16, 12)
	v.custom_minimum_size.x = 330
	layer.add_child(v)
	var pick := func(list: Array, cb: Callable) -> OptionButton:
		var o := OptionButton.new()
		for x: String in list:
			o.add_item(x)
		o.item_selected.connect(cb)
		v.add_child(o)
		return o
	var names: Array = items.map(func(i: String) -> String: return "%s  -  %s%s" % [Moves.kind_of(i), GameData.item_name(i), "  (model)" if Armory.has_model(i) else ""])
	var o1: OptionButton = pick.call(names, func(i: int) -> void:
		item = items[i]
		_make())
	o1.select(maxi(0, items.find(item)))
	pick.call(["Skinned, broad", "Skinned, slim", "Classic model"], func(i: int) -> void:
		classic = i == 2
		feminine = i == 1
		_make())
	pick.call(WAYS, func(i: int) -> void: way = i)
	swings_box = pick.call(["Hold"], func(i: int) -> void:
		swing = i - 1
		u = 0.0)
	pick.call(["Full speed", "Half speed", "A fifth"], func(i: int) -> void: slow = [1.0, 0.5, 0.2][i])
	slider = HSlider.new()
	slider.max_value = 1.0
	slider.step = 0.005
	slider.value_changed.connect(func(x: float) -> void:
		if not playing:
			u = x)
	v.add_child(slider)
	var b := CheckButton.new()
	b.text = "Playing (off: drag the time)"
	b.button_pressed = true
	b.toggled.connect(func(on: bool) -> void: playing = on)
	v.add_child(b)
	info = Label.new()
	v.add_child(info)


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT:
		spin.rotation.y += e.relative.x * 0.01
	elif e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		cam.position.z = clampf(cam.position.z + (-0.25 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 0.25), 1.6, 8.0)
	elif e is InputEventKey and e.pressed and e.keycode == KEY_F5:
		Moves.reload()
		_make()


func _process(dt: float) -> void:
	if who == null or spin == null:
		return
	var m: Moves = who.moves
	dt *= slow
	var speed: float = [0.0, 3.0, 10.0, 6.0, 0.0][way]
	who.riding = way == 4
	if swing >= 0:
		var row: Array = Moves.set_of(m.fam, m.mirrored)["swings"]
		if playing:
			u = fmod(u + dt / (float(row[swing]["time"]) + 0.35), 1.0 + 0.35 / float(row[swing]["time"]))
			slider.set_value_no_signal(minf(u, 1.0))
		who.animate(dt, speed, way != 3)
		m.freeze(swing, minf(u, 1.0))
		info.text = "%s   %.0f%%   lands at %.0f%%" % [row[swing]["id"], minf(u, 1.0) * 100.0, float(row[swing]["hit"]) * 100.0]
	else:
		m.swing_id = ""
		who.animate(dt, speed, way != 3)
		info.text = "%s: family %s" % [m.hold.get("kind", ""), m.fam]
	info.text += "\nfist to tip %.2f m, other hand at %.2f m\nF5 reads the file again" % [m.tip, m.off]


# ------------------------------------------------------------------ contact sheets

func _sheet(path: String, ids: Array, view: String) -> void:
	var cells: Array = []
	for r in ids.size():
		var id: String = ids[r]
		var rig := id.begins_with("classic:")
		var she := id.begins_with("she:")
		id = id.get_slice(":", 1) if rig or she else id
		var c := 0
		for w in 4:
			cells.append([r, c, id, rig, she, w, -1, 0.0])
			c += 1
		var m := Moves.new()
		m.take(id)
		var row: Array = Moves.set_of(m.fam, false)["swings"]
		for s in row.size():
			var ks: Array = row[s]["keys"]
			for k: int in [0, 1, 2]:
				if k < ks.size():
					cells.append([r, c, id, rig, she, 0, s, (ks[k] as Moves.Pose).t])
					c += 1
	var cols := 0
	for c: Array in cells:
		cols = maxi(cols, int(c[1]) + 1)
	cols += 1
	const W := 1.75
	const H := 2.35
	for c: Array in cells:
		var b := figure(c[2], c[3], c[4])
		var at := Vector3(int(c[1]) * W, -int(c[0]) * H, 0)
		b.position = at
		b.rotation.y = {"side": PI * 0.5 - 0.35, "front": 0.0, "back": PI - 0.5, "left": -PI * 0.5 + 0.35}[view]
		var speed: float = [0.0, 3.0, 10.0, 6.0][c[5]]
		for i in 40:
			b.animate(1.0 / 60.0, speed, c[5] != 3)
			if b.get("anim"):
				b.anim.advance(1.0 / 60.0)
		if int(c[6]) >= 0:
			b.moves.freeze(c[6], c[7])
			if b.get("anim"):
				b._pose_arms()
			else:
				b._pose_rig(1.0)
		b.process_mode = Node.PROCESS_MODE_DISABLED
	var cam2 := Camera3D.new()
	cam2.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam2.size = ids.size() * H
	cam2.position = Vector3((cols - 2) * W * 0.5, H * 0.5 - (ids.size() - 1) * H * 0.5 - 0.15, 12)
	add_child(cam2)
	cam2.make_current()
	var px := 200.0
	var vp := get_viewport() as Window
	vp.size = Vector2i(int(cols * px * W / H), int(ids.size() * px))
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	vp.get_texture().get_image().save_png(path)
	print("sheet ", path)


func _film(dir: String, ids: Array, view: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	const W := 3.1
	var cols := ceili(ids.size() / 2.0)
	var folk: Array = []
	for i in ids.size():
		var b := figure(ids[i], false, i % 3 == 1)
		b.position = Vector3((i % cols) * W, -(i / cols) * 2.5, 0)
		b.rotation.y = {"side": PI * 0.5 - 0.55, "front": 0.25}[view]
		b.anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		folk.append(b)
	var c := Camera3D.new()
	c.projection = Camera3D.PROJECTION_ORTHOGONAL
	c.size = 5.0
	c.position = Vector3((cols - 1) * W * 0.5 + 0.15, -0.2, 12)
	add_child(c)
	c.make_current()
	var px := 330.0
	(get_viewport() as Window).size = Vector2i(int(cols * W * px / 2.5) / 2 * 2, int(px) * 2)
	for f in 330:
		for b: Node3D in folk:
			var t := f / 30.0
			var speed := 0.0 if t < 1.0 else (3.0 if t < 2.3 else (10.0 if t < 4.2 else 0.0))
			if t >= 5.0 and t < 10.3 and b.attack_t <= 0.0 and f % 3 == 0:
				b.swing(0.0)
			for k in 2:
				b.animate(1.0 / 60.0, speed, true)
				b.anim.advance(1.0 / 60.0)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join("%04d.png" % f))
	print("film ", dir)
