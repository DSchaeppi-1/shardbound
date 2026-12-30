extends Node3D
## The rooms behind the towns' doors (data/rooms.json), and the signs outside.
##
## Press E at a named door: the room is built on the spot, far below the ground
## at the same map position, furnished for what the place is and how well off
## its people are, and thrown away again when you leave. Whoever the timetable
## puts there now is in: asleep in their bed, sitting at the table or at work.

const Kit := preload("res://scripts/world/furniture.gd")
const Style := preload("res://scripts/world/guild_style.gd")
const Civic := preload("res://scripts/world/civic.gd")
const Village := preload("res://scripts/world/village.gd")

const DEPTH := -300.0
const CITIES := ["azure_concord", "skyforge", "gilded_accord", "veilmind", "quickgene_lab"]
const REACH := 3.4               # how near a door the prompt shows (m)
const SIGN_RANGE := 120.0
const BLANKETS := ["#7a4a3a", "#4a6a7a", "#6b7a45", "#7a5a80", "#a0763a", "#3f5f58"]
const ICONS := ["home", "council", "school", "cook", "inn", "smith", "magic", "cards", "armor", "tailor", "dock", "stable", "laundry", "infirmary", "lookout", "archive"]

var main: Node
var player: Node3D = null
var towns: Dictionary = {}       # guild -> place id -> room
var room: Node3D = null          # the one we are in, or null
var here: Dictionary = {}        # its entry, with "guild" and "id"
var kit: RefCounted
var people: Array = []           # townsperson nodes in the room
var out_at := Vector3.ZERO

var _door: Node3D                # one prompt that sits at the nearest door
var _exit: Node3D
var _signs: Dictionary = {}      # "guild/id" -> Node3D
var _t := 0.0
var _lights: Array = []          # daylight through the windows
var _fade: ColorRect
var _busy := false


class Door extends Node3D:
	var rooms: Node3D
	var label := ""
	func _ready() -> void:
		add_to_group("interactable")
	func interact_label() -> String:
		return label
	func interact(_p: Node) -> void:
		rooms.use(self)


func _ready() -> void:
	add_to_group("interiors")
	towns = GameData.rooms.duplicate(true)      # M24: shifted with the towns
	for p: Dictionary in Civic.plots():
		if p["id"] == "hall" and towns.has(p["guild"]):      # the halls of government open too
			var f := Civic.front(p)
			towns[p["guild"]]["civic_hall"] = {"name": p["name"], "type": "public", "kind": "office", "means": 2, "sign": "", "x": p["x"], "z": p["z"], "w": 14.0, "d": 10.0,
				"door": [p["x"] + f.x * 2.5, p["z"] + f.z * 2.5], "front": [int(f.x), int(f.z)], "live": [], "plot": p}
	for gid: String in towns:
		for id: String in towns[gid]:
			towns[gid][id]["guild"] = gid
			towns[gid][id]["id"] = id
	_door = Door.new()
	_door.rooms = self
	add_child(_door)
	var cl := CanvasLayer.new()
	cl.layer = 60
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cl.add_child(_fade)
	add_child(cl)


# ------------------------------------------------------------------ doors and signs

## The door as it stands: planned houses only where one was built.
func open_to(r: Dictionary) -> bool:
	if CITIES.has(r["guild"]):
		return not (r.has("plot") and Village.claimed(r["plot"]))
	if r.has("plot"):
		return not Village.claimed(r["plot"])
	for p: Dictionary in Village.plots():
		if p["guild"] == r["guild"] and p["id"] == r["id"]:
			return not Village.claimed(p)
	return false


static func door_at(r: Dictionary) -> Vector3:
	var x: float = r["door"][0] + r["front"][0] * 0.5
	var z: float = r["door"][1] + r["front"][1] * 0.5
	if r.has("plot"):
		return Vector3(x, Civic.floor_of(r["plot"]), z)
	return Vector3(x, GameData.height(x, z), z)


func _process(dt: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	if room:
		if player.global_position.y > DEPTH + 60.0 or player.global_position.y < DEPTH - 30.0:
			_close()                         # carried off by a waystone, a rift or a reload
			return
		_live(dt)
		return
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.15
	var at := player.global_position
	var best := REACH
	_door.label = ""
	for gid: String in towns:
		var t: Dictionary = towns[gid]
		var first: Dictionary = t.values()[0]
		if absf(first["x"] - at.x) + absf(first["z"] - at.z) > 420.0:
			_drop_signs(gid)
			continue
		for id: String in t:
			var r: Dictionary = t[id]
			var d := Vector2(r["door"][0] + r["front"][0] * 0.5 - at.x, r["door"][1] + r["front"][1] * 0.5 - at.z).length()
			var k := gid + "/" + id
			if d < SIGN_RANGE and not player.in_undercroft:
				if not _signs.has(k) and open_to(r):
					_signs[k] = _sign(r)
					return                       # one a tick
			elif _signs.has(k) and d > SIGN_RANGE + 15.0:
				_signs[k].queue_free()
				_signs.erase(k)
			if d < best and _signs.has(k) and not player.in_undercroft and absf(at.y - door_at(r).y) < 3.0:
				best = d
				_door.global_position = door_at(r) + Vector3.UP
				_door.label = "Enter " + str(r["name"])
				_door.set_meta("room", r)


func _drop_signs(gid: String) -> void:
	for k: String in _signs.keys():
		if k.begins_with(gid + "/"):
			_signs[k].queue_free()
			_signs.erase(k)


static var _icon_mat: Array = []

## Shops and public places hang a painted board from a post beside the door;
## homes have a small plate with the house number.
func _sign(r: Dictionary) -> Node3D:
	var st := Style.of(r["guild"])
	var n := Node3D.new()
	if r.has("plot"):
		return n                             # its name is over the porch
	var f := Vector3(r["front"][0], 0, r["front"][1])
	var side := f.cross(Vector3.UP)
	var shop: bool = r["type"] != "home"
	var at: Vector3 = Vector3(r["door"][0], 0, r["door"][1]) + side * 1.75 + f * (0.9 if shop else 0.6)
	at.y = GameData.height(at.x, at.z)
	n.position = at
	n.rotation.y = atan2(f.x, f.z)
	var k := Kit.new()
	k.holder = n
	var wood: Color = (st["wood"] as Color)
	if shop:
		k.box("wood", wood, Vector3(0.14, 3.3, 0.14), Vector3(0, 1.65, 0))
		k.box("wood", wood, Vector3(1.25, 0.1, 0.1), Vector3(0.45, 3.15, 0))
		k.between("wood", wood, Vector3(0, 2.7, 0), Vector3(0.5, 3.12, 0), 0.035)
		for x: float in [0.2, 0.9]:
			k.between("metal", Kit.IRON, Vector3(x, 3.1, 0), Vector3(x, 2.93, 0), 0.012)
		k.box("wood", (st["trim"] as Color), Vector3(0.98, 1.0, 0.07), Vector3(0.55, 2.43, 0))
		k.box("plain", (st["linen"] as Color), Vector3(0.88, 0.9, 0.085), Vector3(0.55, 2.43, 0))
		k.ball("glow", (st["glow"] as Color).lerp(Color(1, 0.8, 0.5), 0.5) * 1.6, Vector3(0.14, 0.18, 0.14), Vector3(0, 3.42, 0))
	else:
		k.box("wood", wood, Vector3(0.09, 1.3, 0.09), Vector3(0, 0.65, 0))
		k.box("wood", (st["trim"] as Color), Vector3(0.5, 0.36, 0.05), Vector3(0, 1.4, 0))
		k.box("plain", (st["linen"] as Color), Vector3(0.44, 0.3, 0.06), Vector3(0, 1.4, 0))
	k.flush(n, SIGN_RANGE)
	for s: float in [0.0, PI]:
		if shop:
			var q := MeshInstance3D.new()
			q.mesh = Kit.mesh("plane")
			q.material_override = _icon(ICONS.find(r["kind"]), st["trim"])
			q.scale = Vector3(0.62, 0.62, 1)
			q.position = Vector3(0.55, 2.55, 0.05 if s == 0.0 else -0.05)
			q.rotation.y = s
			q.visibility_range_end = 60.0
			n.add_child(q)
		var l := Label3D.new()
		l.text = str(r["name"]) if shop else str(int(r["number"]))
		l.font_size = 40 if shop else 96
		l.pixel_size = 0.0021 if shop else 0.0024
		l.width = 390.0
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if shop else TextServer.AUTOWRAP_OFF
		l.modulate = (st["trim"] as Color).darkened(0.45)
		l.outline_size = 0
		l.double_sided = false
		l.line_spacing = -8.0
		l.position = Vector3(0.55, 2.13, 0.05 if s == 0.0 else -0.05) if shop else Vector3(0, 1.4, 0.04 if s == 0.0 else -0.04)
		l.rotation.y = s
		l.visibility_range_end = 45.0
		n.add_child(l)
	add_child(n)
	return n


static func _icon(i: int, col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load("res://assets/textures/sign_icons.png")
	m.albedo_color = col.darkened(0.3)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.uv1_scale = Vector3(0.25, 0.25, 1)
	m.uv1_offset = Vector3((i % 4) * 0.25, int(i / 4.0) * 0.25, 0)
	return m


# ------------------------------------------------------------------ in and out

func use(d: Node3D) -> void:
	if _busy:
		return
	if d == _door:
		if _door.has_meta("room") and _door.label != "":
			enter(_door.get_meta("room"))
	else:
		leave()


func _blink(f: Callable) -> void:
	if main and main.get("smoke"):
		f.call()
		return
	_busy = true
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.18)
	tw.tween_callback(f)
	tw.tween_interval(0.08)
	tw.tween_property(_fade, "color:a", 0.0, 0.3)
	tw.tween_callback(func() -> void: _busy = false)


func enter(r: Dictionary) -> void:
	_blink(_go_in.bind(r))


func leave() -> void:
	_blink(_go_out)


func _go_in(r: Dictionary) -> void:
	if room:
		_close()
	here = r
	out_at = door_at(r) + Vector3(r["front"][0], 0, r["front"][1]) * 1.3 + Vector3.UP * 0.3
	build(r)
	player.in_undercroft = true
	player.in_room = true
	player.global_position = _exit.global_position + Vector3(0, 0.1, -1.5)
	player.velocity = Vector3.ZERO
	player._yaw = 0.0
	player._pitch = -0.2
	player.model.rotation.y = PI
	Sound.play("door", player.global_position)
	_live(0.0)


func _go_out() -> void:
	if room == null:
		return
	player.global_position = out_at
	player.velocity = Vector3.ZERO
	player._yaw = atan2(-float(here["front"][0]), -float(here["front"][1]))
	Sound.play("door", player.global_position)
	_close()


func _close() -> void:
	if room == null:
		return
	room.queue_free()
	room = null
	people.clear()
	_lights.clear()
	player.in_undercroft = false
	player.in_room = false
	player.last_district = -99


# ------------------------------------------------------------------ people indoors

## Puts everyone the timetable has here in a place of their own.
func _live(dt: float) -> void:
	var day: float = clampf(sin((float(main.time_of_day) - 0.25) * TAU) * 1.5 + 0.2, 0.0, 1.0)
	(Kit.mat("pane") as StandardMaterial3D).albedo_color = Color(0.08, 0.1, 0.2).lerp(Color(1.5, 1.6, 1.75), day)
	for l: OmniLight3D in _lights:
		l.light_energy = 1.5 * day
	var life: Node = main.town_life
	for c: Node3D in people:
		if life.talking == c:
			var to: Vector3 = player.global_position - c.global_position
			if to.length() > 5.0 or not (main.hud.panel.visible and main.hud._panel_mode == "npc"):
				life.talking = null
			elif c.get_meta("act") == "stand":
				c.rotation.y = lerp_angle(c.rotation.y, atan2(to.x, to.z), clampf(dt * 8.0, 0.0, 1.0))
	_t -= dt
	if _t > 0.0:
		return
	_t = 1.0
	var want := inside(here["guild"], here["id"], life)
	for c: Node3D in people.duplicate():
		if not want.has(c.info) and life.talking != c:
			people.erase(c)
			c.queue_free()
	for p: Dictionary in want:
		if not people.any(func(c: Node3D) -> bool: return c.info == p):
			_seat(p, want[p], life)


## Who is behind this door at this minute: person -> what they are doing.
static func inside(guild: String, id: String, life: Node) -> Dictionary:
	var out := {}
	for t: Dictionary in life.towns:
		if t["guild"] != guild:
			continue
		for p: Dictionary in t["people"]:
			var w: Dictionary = life.at(t, p, life.clock())
			if w["place"] == id and not w["walk"]:
				out[p] = str(w["act"])
	return out


func _seat(p: Dictionary, act: String, life: Node) -> void:
	var how: String = {"sleep": "sleep", "eat": "sit", "read": "sit", "learn": "sit", "rest": "sit"}.get(act, "stand")
	var taken: Array = people.map(func(c: Node3D) -> int: return c.get_meta("seat"))
	var pick := -1
	for want: String in [how, "stand", "sit"]:
		for i in kit.seats.size():
			if kit.seats[i]["act"] == want and not taken.has(i):
				pick = i
				break
		if pick >= 0:
			break
	if pick < 0:
		return
	var s: Dictionary = kit.seats[pick]
	var c: Node3D = preload("res://scripts/npc/townsperson.gd").new()
	room.add_child(c)
	c.setup(p, life)
	c.set_meta("seat", pick)
	c.set_meta("act", s["act"])
	c.transform = s["at"]
	c.show_out(true)
	c.settle(s["act"])
	people.append(c)


# ------------------------------------------------------------------ building a room

func build(r: Dictionary) -> void:
	var st := Style.of(r["guild"])
	_lights.clear()
	room = Node3D.new()
	room.name = "Room"
	room.position = Vector3(r["door"][0], DEPTH, r["door"][1])
	add_child(room)
	kit = Kit.new()
	kit.holder = room
	kit.body = StaticBody3D.new()
	kit.rng.seed = hash(str(r["guild"]) + str(r["id"]))
	room.add_child(kit.body)
	var means: int = r["means"]
	var side: bool = r["front"][0] != 0
	var home: bool = r["kind"] == "home"
	var w := clampf(r["d"] if side else r["w"], 8.4 if home else 9.4, 9.6 if home else 12.0)
	var d := clampf(r["w"] if side else r["d"], 8.4 if home else 9.0, 9.4 if home else 10.6)
	if home and r["live"].size() > 4:
		w = maxf(w, 9.4)
		d = maxf(d, 9.4)
	if r["kind"] in ["council", "office"]:
		w = maxf(w, 13.0)
		d = maxf(d, 13.0)
	var h: float = [3.3, 3.7, 4.3][means]
	shell(st, r, w, d, h)
	match str(r["kind"]):
		"home": _home(st, r, w, d)
		"council": _council(st, r, w, d, h)
		"office": _office(st, r, w, d, h)
		"school": _school(st, r, w, d)
		"cook": _cook(st, r, w, d)
		"inn": _inn(st, r, w, d)
		"infirmary": _infirmary(st, r, w, d)
		"laundry": _laundry(st, r, w, d)
		"stable": _stable(st, r, w, d)
		_: _shop(st, r, w, d)
	motif(str(r["guild"]), st, w, d, h)
	_exit = Door.new()
	_exit.rooms = self
	_exit.label = "Leave " + str(r["name"])
	_exit.position = Vector3(0, 1.0, d * 0.5 - 0.1)
	room.add_child(_exit)
	kit.flush(room)


## Floor, walls, ceiling, door and windows. The door is at +z.
func shell(st: Dictionary, r: Dictionary, w: float, d: float, h: float) -> void:
	var cut: float = minf(w, d) * float(st["cut"])
	var hw := w * 0.5
	var hd := d * 0.5
	var plan := PackedVector2Array([Vector2(-hw + cut, -hd), Vector2(hw - cut, -hd), Vector2(hw, -hd + cut), Vector2(hw, hd - cut), Vector2(hw - cut, hd), Vector2(-hw + cut, hd), Vector2(-hw, hd - cut), Vector2(-hw, -hd + cut)])
	kit.box(st["floor_kind"], st["floor"], Vector3(w + 0.6, 0.3, d + 0.6), Vector3(0, -0.15, 0))
	kit.solid(Vector3(w + 4.0, 1.0, d + 4.0), Vector3(0, -0.5, 0))
	kit.solid(Vector3(w + 4.0, 1.0, d + 4.0), Vector3(0, h + 2.6 if st["top"] != "flat" else h + 0.5, 0))
	for i in 8:
		var a := plan[i]
		var b := plan[(i + 1) % 8]
		var l := a.distance_to(b)
		if l < 0.05:
			continue
		var m := (a + b) * 0.5
		var out := Vector2(b.y - a.y, a.x - b.x).normalized()
		if out.dot(m) < 0.0:
			out = -out
		var yaw := atan2(out.x, out.y)
		kit.place(Vector3(m.x + out.x * 0.15, 0, m.y + out.y * 0.15), yaw, func() -> void:
			kit.box(st["wall_kind"], st["wall"], Vector3(l + 0.24, h, 0.3), Vector3(0, h * 0.5, 0))
			kit.solid(Vector3(l + 0.4, h + 4.0, 0.3), Vector3(0, h * 0.5, 0))
			kit.box("wood", st["trim"], Vector3(l + 0.02, 0.22, 0.06), Vector3(0, 0.11, -0.17))
			kit.box("wood", st["trim"], Vector3(l + 0.02, 0.16, 0.1), Vector3(0, h - 0.08, -0.17))
			if int(r["means"]) == 2:
				kit.box("wood", (st["trim"] as Color).lightened(0.1), Vector3(l + 0.02, 0.07, 0.05), Vector3(0, 1.15, -0.17))
				kit.box("plain", (st["cloth"] as Color).lerp(st["wall"], 0.45), Vector3(l, 0.92, 0.012), Vector3(0, 0.67, -0.156)))
		kit.box("wood", st["trim"], Vector3(0.2, h, 0.2), Vector3(a.x, h * 0.5, a.y), Vector3(0, yaw, 0))
	_ceiling(st, plan, h)
	# door
	kit.box("wood", (st["wood"] as Color) * 1.1, Vector3(1.3, 2.3, 0.1), Vector3(0, 1.15, hd - 0.04))
	for x: float in [-0.72, 0.72]:
		kit.box("wood", st["trim"], Vector3(0.16, 2.45, 0.2), Vector3(x, 1.22, hd - 0.05))
	kit.box("wood", st["trim"], Vector3(1.75, 0.18, 0.22), Vector3(0, 2.45, hd - 0.05))
	kit.ball("metal", Kit.GOLD, Vector3.ONE * 0.09, Vector3(0.48, 1.1, hd - 0.13))
	kit.place(Vector3(0, 0, hd - 0.9), 0.0, kit.box.bind("straw", Color(0.9, 0.8, 0.6), Vector3(1.2, 0.03, 0.7), Vector3(0, 0.015, 0)))
	# windows: two in the front wall, one in each side
	var sills := [[Vector3(-hw * 0.5 - 0.35, 1.75, hd - 0.02), PI], [Vector3(hw * 0.5 + 0.35, 1.75, hd - 0.02), PI], [Vector3(-hw + 0.02, 1.8, 0.4), PI * 0.5], [Vector3(hw - 0.02, 1.8, 0.4), -PI * 0.5]]
	if cut > 1.6:
		sills = [[Vector3(-hw + cut * 0.5, 1.75, hd - cut * 0.5), PI * 0.75], [Vector3(hw - cut * 0.5, 1.75, hd - cut * 0.5), -PI * 0.75], sills[2], sills[3]]
	for s: Array in sills:
		kit.place(s[0], s[1], kit.window.bind(st, 1.05, 1.35))
	kit.light(Color(1.0, 0.9, 0.78), 1.1, 9.0, Vector3(0, h - 0.6, hd - 0.9))        # so nothing facing the door is black
	for x: float in [-1.0, 1.0]:
		_lights.append(kit.light(Color(0.85, 0.92, 1.0), 1.5, 7.5, Vector3(x * (hw - 1.0), 2.2, 0.9)))


func _ceiling(st: Dictionary, plan: PackedVector2Array, h: float) -> void:
	var rings: Array = [[1.02, h], [0.0, h]]                    # share of the plan, height
	match str(st["top"]):
		"dome": rings = [[1.02, h - 0.02], [0.93, h + 0.75], [0.74, h + 1.35], [0.42, h + 1.8], [0.0, h + 1.95]]
		"tent": rings = [[1.02, h - 0.02], [0.72, h + 0.55], [0.4, h + 1.25], [0.12, h + 2.1], [0.0, h + 2.15]]
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	s.set_smooth_group(-1)
	for i in rings.size() - 1:
		for j in 8:
			var a := plan[j]
			var b := plan[(j + 1) % 8]
			var q: Array = []
			for e in [[a, i], [b, i], [b, i + 1], [a, i + 1]]:
				var k: float = rings[e[1]][0]
				q.append(Vector3(e[0].x * k, rings[e[1]][1], e[0].y * k))
			for t in [0, 1, 2, 0, 2, 3]:
				s.add_vertex(q[t])
	s.generate_normals()
	var m := MeshInstance3D.new()
	m.mesh = s.commit()
	var c := (Kit.mat("cloth" if st["top"] == "tent" else "plaster") as StandardMaterial3D).duplicate() as StandardMaterial3D
	c.vertex_color_use_as_albedo = false
	c.albedo_color = (st["wall"] as Color).lerp(st["linen"], 0.3)
	c.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.material_override = c
	room.add_child(m)
	if st["top"] == "flat":
		var n := 4
		for i in n:
			kit.box("wood", st["wood"], Vector3(plan[2].x * 2.0, 0.24, 0.22), Vector3(0, h - 0.12, lerpf(plan[0].y, plan[4].y, (i + 0.5) / n)))
	else:                                                       # poles or ribs up to the crown
		for j in 8:
			for i in rings.size() - 2:
				var a := plan[j] * float(rings[i][0]) * 0.985
				var b := plan[j] * float(rings[i + 1][0]) * 0.985
				kit.between("wood", (st["wood"] as Color) * 1.1, Vector3(a.x, rings[i][1] - 0.05, a.y), Vector3(b.x, rings[i + 1][1] - 0.05, b.y), 0.06)


## The thing you would only see in this guild's houses.
func motif(guild: String, st: Dictionary, w: float, d: float, h: float) -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	match guild:
		"azure_concord":                         # a plumb line in every room, dead still
			kit.between("metal", Kit.GOLD, Vector3(hw - 0.9, h, hd - 0.9), Vector3(hw - 0.9, 1.0, hd - 0.9), 0.008)
			kit.put("cone", "metal", Kit.GOLD, Vector3(0.2, 0.36, 0.2), Vector3(hw - 0.9, 0.85, hd - 0.9), Vector3(PI, 0, 0))
			kit.ball("metal", Kit.GOLD, Vector3.ONE * 0.13, Vector3(hw - 0.9, 1.05, hd - 0.9))
		"thornwild_pact":                        # ribs that nearly meet
			for z: float in [-hd * 0.45, hd * 0.45]:
				for s: float in [-1.0, 1.0]:
					var was := Vector3(s * (hw - 0.25), 0, z)
					for i in 7:
						var t := (i + 1) / 7.0
						var to := Vector3(s * (hw - 0.25) * (1.0 - 0.93 * pow(t, 2.4)), (h + 1.35) * sin(t * PI * 0.5), z)
						kit.between("plain", (st["metal"] as Color) * (0.85 + 0.02 * i), was, to, 0.13 * (1.0 - t * 0.7))
						was = to
		"skyforge":                              # everything hangs, with a weight opposite
			for s: float in [-1.0, 1.0]:
				kit.between("plain", Color(0.25, 0.18, 0.12), Vector3(s * (hw - 0.5), h, -hd + 1.6), Vector3(s * (hw - 0.5), 2.2, -hd + 1.6), 0.02)
			kit.box("metal", st["trim"], Vector3(0.36, 0.42, 0.36), Vector3(hw - 0.5, 2.0, -hd + 1.6))
			kit.turned("pot", "metal", st["metal"], 0.5, 0.4, Vector3(-hw + 0.5, 1.85, -hd + 1.6))
			for i in 10:
				for x: float in [-hw + 0.02, hw - 0.02]:
					kit.ball("metal", st["metal"], Vector3(0.05, 0.07, 0.07), Vector3(x, h - 0.4, -hd + 0.5 + i * (d - 1.0) / 9.0))
		"rotbloom_circle":                       # gills overhead, caps in the corners
			for i in 28:
				var a := TAU * i / 28.0
				var o := Vector3(cos(a), 0, sin(a))
				kit.between("plain", (st["linen"] as Color) * 0.8, o * minf(hw, hd) * 0.72 + Vector3(0, h + 1.05, 0), o * 0.3 + Vector3(0, h + 1.75, 0), 0.03)
			for i in 9:
				var a := 0.6 + i * 0.7
				var p := Vector3(cos(a) * (hw - 0.55 - (i % 3) * 0.16), 0, sin(a) * (hd - 0.55 - (i % 2) * 0.2))
				if absf(p.x) < 1.2 and p.z > 0.0:
					continue
				kit.rod("plain", Kit.PALE, 0.03, 0.2, p + Vector3(0, 0.1, 0))
				kit.turned("cap", "glow", (st["glow"] as Color) * (1.0 + 0.3 * (i % 2)), 0.24, 0.13, p + Vector3(0, 0.18, 0))
		"gilded_accord":                         # comb cells on the wall, some full
			for i in 19:
				var x := (i % 5) * 0.42 + (0.21 if int(i / 5.0) % 2 else 0.0)
				var p := Vector3(-hw + 0.06, 2.95 - int(i / 5.0) * 0.36, -hd + 2.2 + x)
				kit.put("hex", "metal", Kit.GOLD, Vector3(0.44, 0.1, 0.44), p, Vector3(0, 0, PI * 0.5))
				kit.put("hex", "shiny" if i % 3 else "glow", Color(1.0, 0.66, 0.16) if i % 3 else Color(1.7, 1.1, 0.35), Vector3(0.37, 0.12, 0.37), p, Vector3(0, 0, PI * 0.5))
		"cinderhorde":                           # bell mouths for lamps, a drum by the wall
			for s: float in [-1.0, 1.0]:
				var p := Vector3(s * (hw - 0.6), 2.2, -hd * 0.35)
				kit.turned("horn", "metal", Color(0.12, 0.1, 0.12), 0.5, 0.6, p)
				kit.ball("glow", (st["glow"] as Color) * 2.2, Vector3(0.24, 0.12, 0.24), p + Vector3(0, 0.6, 0))
			kit.turned("barrel", "wood", st["cloth"], 0.7, 0.6, Vector3(hw - 0.95, 0, hd * 0.55))
			kit.rod("cloth", st["linen"], 0.3, 0.02, Vector3(hw - 0.95, 0.6, hd * 0.55))
		"stormroot":                             # posts that split in two, then two again
			for s: float in [-1.0, 1.0]:
				var foot := Vector3(s * (hw - 0.7), 0, -hd * 0.3)
				_fork(foot, Vector3(-s * 0.1, 1, 0), 1.7, 0.1, 2, st)
				kit.ball("glow", (st["glow"] as Color) * 1.8, Vector3(0.12, 0.34, 0.12), foot + Vector3(-s * 0.2, 1.6, 0.1))
		"veilmind":                              # mirrors that won't show you, and a piece gone
			for i in 3:
				var p := Vector3(-hw + 0.05, 1.9, -hd + 1.4 + i * 1.2)
				kit.box("metal", st["metal"], Vector3(0.05, 1.5, 0.85), p)
				if i == 1:
					kit.box("plain", Color(0.02, 0.02, 0.05), Vector3(0.06, 1.38, 0.73), p)
				else:
					kit.box("shiny", Color(0.16, 0.18, 0.32), Vector3(0.06, 1.38, 0.73), p)
		"verdant_wardens":                       # bells on every line
			for z: float in [-hd * 0.3, hd * 0.35]:
				kit.between("plain", Kit.PALE, Vector3(-hw, h - 0.1, z), Vector3(hw, h - 0.1, z), 0.012)
				for i in 9:
					var p := Vector3(-hw + (i + 0.5) * w / 9.0, h - 0.4, z)
					kit.turned("bell", "metal", Color(0.9, 0.92, 0.95), 0.15, 0.18, p)
					kit.ball("metal", Color(0.8, 0.82, 0.85), Vector3.ONE * 0.04, p)
		"quickgene_lab":                         # one round window, and moss
			var p := Vector3(0, 2.55, -hd + 0.04)
			if here.get("kind", "") != "home":
				kit.put("ring", "shiny", st["trim"], Vector3(1.9, 1.2, 1.9), p, Vector3(PI * 0.5, 0, 0))
				kit.put("rod", "pane", Color(0.8, 1.0, 0.95), Vector3(1.66, 0.03, 1.66), p, Vector3(PI * 0.5, 0, 0))
			for i in 12:
				kit.ball("plain", Color(0.35, 0.55, 0.3).lerp(Color(0.55, 0.7, 0.35), (i % 3) * 0.4), Vector3(0.6, 0.12, 0.3), Vector3(-hw * 0.6 + i * w * 0.055, h - 0.02, -hd + 0.2))


func _fork(at: Vector3, dir: Vector3, l: float, r: float, more: int, st: Dictionary) -> void:
	var to := at + dir.normalized() * l
	kit.between("bark", (st["wood"] as Color) * 1.3, at, to, r)
	if more > 0:
		for s: float in [-1.0, 1.0]:
			_fork(to, dir + Vector3(0.12 * s, 0, 0.5 * s) if more % 2 == 0 else dir + Vector3(0.5 * s, 0, 0.12 * s), l * 0.62, r * 0.68, more - 1, st)


# ------------------------------------------------------------------ what is in it

func _blanket(i: int) -> Color:
	return Color.html(BLANKETS[(i + kit.rng.seed % 6) % BLANKETS.size()])


func _home(st: Dictionary, r: Dictionary, w: float, d: float) -> void:
	var means: int = r["means"]
	var hw := w * 0.5
	var hd := d * 0.5
	var live: Array = r["live"]
	var grown := live.filter(func(p: Dictionary) -> bool: return p["age"] >= 17)
	var kids := live.filter(func(p: Dictionary) -> bool: return p["age"] < 17)
	var g := str(r["guild"])
	kit.place(Vector3(0, 0, -hd + 0.42), 0.0, kit.hearth.bind(st, means))
	# beds along both walls from the back, heads to the wall
	var slots: Array = []
	var z0 := -hd + 1.7 + float(st["cut"]) * 2.4
	var step := 1.35 if means < 2 else 1.9
	for i in 4:
		slots.append([Vector3(-hw + 1.12, 0, z0 + i * step), PI * 0.5])
	for i in 2:
		slots.append([Vector3(hw - 1.12, 0, z0 + i * step), -PI * 0.5])
	var n := 0
	var g_left := grown.size()
	while g_left > 0 and n < slots.size():
		var double := g_left >= 2 and means > 0
		if double and n % 4 != 0:                                  # a wide bed needs more wall
			slots[n][0].z += 0.3
		kit.place(slots[n][0], slots[n][1], kit.bed.bind(st, means, _blanket(n), false, double))
		if double:
			for k in range(n + 1, mini(4, slots.size())):
				slots[k][0].z += 0.75
		g_left -= 2 if double else 1
		n += 1
	for i in kids.size():
		if n < slots.size() and (slots[n][0] as Vector3).z < hd - 0.8:
			kit.place(slots[n][0], slots[n][1], kit.bed.bind(st, mini(means, 1), _blanket(n), true))
		n += 1
	# the table, in the light from the front windows
	var at := Vector3(0.35, 0, 0.75)
	kit.place(at, 0.0, kit.dining.bind(st, means, maxi(live.size(), 2), g))
	if means > 0:
		kit.place(at, 0.0, kit.rug.bind(st, 3.6, 2.9, float(st["cut"]) > 0.25))
	kit.place(Vector3(0, minf(3.2, 3.3) + 0.35 * means, 0.6), 0.0, kit.hanging_lamp.bind(st, 0.75, means == 2))
	# kitchen side
	var kz := 1.9 if n > 4 else -0.6
	kit.place(Vector3(hw - 0.3, 0, kz), -PI * 0.5, kit.shelves.bind(st, 1.5, 1.5 + 0.35 * means, "food"))
	if means == 0:
		kit.place(Vector3(hw - 0.55, 0, kz + 1.3), 0.0, kit.barrel)
		kit.place(Vector3(-1.75, 0, -hd + 0.55), 0.0, kit.stool.bind(st))
		kit.place(Vector3(1.7, 0, -hd + 0.75), 0.4, kit.sacks.bind(2))
		kit.place(Vector3(1.45, 0, -hd + 0.2), 0.0, kit.broom)
		kit.wash_line(Vector3(-hw + 0.4, 2.6, 1.6), Vector3(-0.4, 2.7, -hd + 1.1))
	else:
		kit.place(Vector3(1.9, 0, -hd + 0.42), 0.0, kit.wardrobe.bind(st, means))
		kit.place(Vector3(-1.75, 0, -hd + 1.3), 0.7, kit.armchair.bind(st))
		kit.place(Vector3(hw - 0.75, 0, hd - 0.9 - float(st["cut"]) * 2.5), 0.0, kit.plant)
	if means == 2:
		kit.place(Vector3(1.75, 0, -hd + 1.55), -0.7, kit.armchair.bind(st))
		kit.place(Vector3(0, 0, -hd + 1.7), 0.0, kit.rug.bind(st, 2.4, 1.5))
		kit.place(Vector3(-hw + 0.24, 0, hd - 1.9), PI * 0.5, kit.shelves.bind(st, 1.8, 2.2, "books"))
		for i in 2:
			kit.place(Vector3((-2.2 if i == 0 else 2.0) * 1.0, 2.75, -hd + 0.04), 0.0, kit.picture.bind([st["cloth"], st["accent"]][i], 0.7, 0.85))
	elif means == 1:
		kit.place(Vector3(hw - 0.05, 2.0, 1.9), -PI * 0.5, kit.picture.bind(st["accent"], 0.5, 0.6))
	if kids.size() > 0:
		kit.place(Vector3(-1.6, 0, hd - 1.2), 0.4, kit.toys)
	for i in 3:
		kit.seat("stand", Vector3([-1.1, 1.2, 1.9][i], 0, [-hd + 2.0, -hd + 1.9, 2.4][i]), [0.4, PI, -2.0][i])


const WARES := {"smith": "metal", "armor": "metal", "magic": "jars", "cards": "cards", "tailor": "cloth", "archive": "files", "dock": "files", "lookout": "books"}

func _shop(st: Dictionary, r: Dictionary, w: float, d: float) -> void:
	var means: int = r["means"]
	var hw := w * 0.5
	var hd := d * 0.5
	var kind := str(r["kind"])
	var cut := float(st["cut"]) * minf(w, d)
	var span := w - cut * 2.0
	var fill: String = WARES.get(kind, "food")
	kit.place(Vector3(0, 0, -hd + 2.6), 0.0, kit.counter.bind(st, 3.4))
	kit.seat("stand", Vector3(0, 0, -hd + 1.75), 0.0)
	kit.seat("stand", Vector3(1.1, 0, -hd + 1.8), -0.3)
	kit.seat("stand", Vector3(-1.4, 0, 0.6), 2.6)
	kit.seat("stand", Vector3(1.9, 0, 1.2), -2.4)
	var each := minf(1.9, span / 3.0 - 0.1)
	for i in 3:
		kit.place(Vector3((i - 1) * (each + 0.12), 0, -hd + 0.24), 0.0, kit.shelves.bind(st, each, 2.3, fill))
	for s: float in [-1.0, 1.0]:
		kit.place(Vector3(s * (hw - 0.24), 0, -hd + cut + 1.0), -s * PI * 0.5, kit.shelves.bind(st, 1.5, 1.9, fill if s < 0 else "food" if kind == "dock" else fill))
	kit.place(Vector3(0, 0, 0.9), 0.0, kit.rug.bind(st, 3.4, 2.4, float(st["cut"]) > 0.25))
	kit.place(Vector3(0, 3.35 + 0.35 * means, 0.7), 0.0, kit.hanging_lamp.bind(st, 0.7, means == 2))
	kit.place(Vector3(0, 0.98, -hd + 2.6), 0.0, func() -> void:
		kit.box("wood", (st["wood"] as Color) * 1.4, Vector3(0.36, 0.2, 0.26), Vector3(1.25, 0.13, 0))      # the till
		kit.box("metal", Kit.GOLD, Vector3(0.2, 0.03, 0.02), Vector3(1.25, 0.15, 0.14))
		kit.box("plain", Kit.PALE, Vector3(0.32, 0.03, 0.24), Vector3(0.6, 0.05, 0.05), Vector3(0, 0.2, 0))
		kit.candle(Vector3(-1.45, 0.03, 0)))
	kit.place(Vector3(hw - 0.35 - cut * 0.4, 0, hd - 1.9 - cut * 0.4), -PI * 0.5, kit.bench.bind(st, 1.5, true))
	match kind:
		"smith":
			kit.place(Vector3(-hw + 1.4, 0, 0.9), PI * 0.5, _forge.bind(st))
			kit.place(Vector3(2.4, 0, -0.4), 0.0, _rack.bind(st, false))
			kit.place(Vector3(-0.9, 1.01, -hd + 2.6), 0.0, _blade.bind(0.8))
		"armor":
			for i in 3:
				kit.place(Vector3(-hw + 0.9, 0, -0.4 + i * 1.15), PI * 0.5, _stand.bind(st, true, i))
			kit.place(Vector3(2.5, 0, -0.4), 0.0, _rack.bind(st, true))
		"tailor":
			for i in 3:
				kit.place(Vector3(-hw + 0.9, 0, -0.4 + i * 1.15), PI * 0.5, _stand.bind(st, false, i))
			kit.place(Vector3(2.4, 0, -0.2), 0.3, _bolts.bind(st))
			for i in 3:
				kit.rod("cloth", _blanket(i), 0.09, 0.7, Vector3(-0.6 + i * 0.2, 1.1, -hd + 2.6), Vector3(PI * 0.5, 0, 0))
		"magic":
			for i in 5:
				var a := TAU * i / 5.0
				kit.ball("glow", (st["glow"] as Color) * (1.2 + 0.5 * (i % 2)), Vector3.ONE * (0.1 + 0.03 * (i % 3)), Vector3(cos(a) * 0.9, 2.3 + 0.2 * (i % 2), 0.7 + sin(a) * 0.9))
			kit.place(Vector3(-hw + 1.3, 0, 0.8), 0.0, _cauldron.bind(st))
			kit.light(st["glow"], 1.6, 6.0, Vector3(-hw + 1.4, 1.3, 0.8))
		"cards":
			for s: float in [-1.0, 1.0]:
				kit.place(Vector3(s * 2.2, 0, 0.9), 0.0, _card_table.bind(st, means))
		"dock", "lookout":
			kit.place(Vector3(-2.3, 0, 0.7), 0.3, _map_table.bind(st))
			kit.place(Vector3(2.6, 0, -0.2), 0.2, kit.crate)
			kit.place(Vector3(2.5, 0.7, -0.15), 0.5, kit.crate.bind(Kit.WOOD * 1.2, 0.5))
			kit.place(Vector3(3.0, 0, 0.8), 0.0, kit.barrel)
			for i in 3:
				kit.put("ring", "plain", Color(0.7, 0.58, 0.4), Vector3(0.6, 1.2, 0.6) * (1.0 - i * 0.1), Vector3(-hw + 0.9, 0.06 + i * 0.09, hd - 1.5 - cut * 0.5))
			_spyglass(st, Vector3(hw - 1.3, 0, 0.6))
		"archive":
			for i in 2:
				kit.place(Vector3(-2.6 + i * 5.2, 0, 0.5), PI * 0.5, kit.shelves.bind(st, 2.6, 2.3, "files"))
			kit.place(Vector3(0, 0, 1.2), 0.0, _map_table.bind(st))
	if r["live"].size() > 0:                                   # they sleep behind a curtain at the back
		var z := hd - 1.2 - cut * 0.55
		kit.place(Vector3(-hw + 1.15 + cut * 0.3, 0, z), PI * 0.5, kit.bed.bind(st, mini(means, 1), _blanket(1), false, r["live"].size() > 1 and means > 0))
		for i in 9:
			kit.box("cloth", (st["cloth"] as Color) * (0.85 + 0.15 * (i % 2)), Vector3(0.26, 2.1, 0.05), Vector3(-hw + 0.25 + i * 0.25, 1.15, z - 1.0 + 0.03 * (i % 2)))


func _blade(l: float) -> void:
	kit.box("metal", Color(0.8, 0.83, 0.88), Vector3(l * 0.75, 0.012, 0.055), Vector3(l * 0.12, 0.01, 0))
	kit.box("metal", Kit.GOLD, Vector3(0.03, 0.03, 0.2), Vector3(-l * 0.26, 0.01, 0))
	kit.rod("wood", Kit.WOOD * 0.7, 0.016, l * 0.2, Vector3(-l * 0.37, 0.01, 0), Vector3(0, 0, PI * 0.5))


func _forge(st: Dictionary) -> void:
	kit.box("stone", st["hearth"], Vector3(1.6, 0.8, 1.1), Vector3(0, 0.4, -0.5))
	kit.solid(Vector3(1.6, 1.0, 1.1), Vector3(0, 0.5, -0.5))
	for i in 14:
		kit.ball("glow", Color(3.0, 0.9 + 0.1 * (i % 4), 0.2), Vector3(0.16, 0.1, 0.16), Vector3(-0.5 + (i % 5) * 0.25, 0.82, -0.75 + int(i / 5.0) * 0.25))
	kit.put("cone", "metal", Kit.IRON, Vector3(1.7, 1.0, 1.3), Vector3(0, 2.4, -0.5))
	kit.light(Color(1.0, 0.45, 0.15), 2.4, 6.0, Vector3(0, 1.3, -0.1))
	kit.rod("wood", Kit.WOOD, 0.24, 0.5, Vector3(0.2, 0.25, 0.9))
	kit.box("metal", Kit.IRON * 1.3, Vector3(0.62, 0.16, 0.24), Vector3(0.2, 0.72, 0.9))
	kit.box("metal", Kit.IRON * 1.3, Vector3(0.24, 0.16, 0.18), Vector3(0.2, 0.57, 0.9))
	kit.put("cone", "metal", Kit.IRON * 1.3, Vector3(0.18, 0.3, 0.14), Vector3(0.65, 0.73, 0.9), Vector3(0, 0, -PI * 0.5))
	kit.between("wood", Kit.WOOD * 1.3, Vector3(0.1, 0.83, 0.8), Vector3(0.45, 0.85, 1.05), 0.014)
	kit.solid(Vector3(0.6, 0.8, 0.5), Vector3(0.2, 0.4, 0.9))
	kit.seat("stand", Vector3(-0.5, 0, 1.0), PI * 0.5)


func _rack(st: Dictionary, shields: bool) -> void:
	for x: float in [-0.9, 0.9]:
		kit.box("wood", st["wood"], Vector3(0.1, 1.6, 0.4), Vector3(x, 0.8, 0))
	for y: float in [0.35, 1.35]:
		kit.box("wood", st["wood"], Vector3(1.8, 0.09, 0.12), Vector3(0, y, 0))
	for i in (3 if shields else 6):
		if shields:
			var p := Vector3(-0.58 + i * 0.58, 0.9, 0.14)
			kit.rod("metal", [st["trim"], st["cloth"], st["accent"]][i], 0.27, 0.05, p, Vector3(PI * 0.5, 0, 0))
			kit.put("ring", "metal", Kit.GOLD, Vector3(0.56, 0.4, 0.56), p + Vector3(0, 0, 0.02), Vector3(PI * 0.5, 0, 0))
			kit.ball("metal", Kit.GOLD, Vector3(0.13, 0.13, 0.08), p + Vector3(0, 0, 0.04))
		else:
			kit.place(Vector3(-0.7 + i * 0.28, 0.85, 0.1), 0.0, func() -> void:
				var was: Transform3D = kit.base
				kit.base = was * Transform3D(Basis(Vector3.BACK, -PI * 0.5), Vector3.ZERO)
				_blade(1.0 + 0.12 * (i % 3))
				kit.base = was)
	kit.solid(Vector3(1.9, 1.6, 0.4), Vector3(0, 0.8, 0))


## A dummy in armor or in a coat.
func _stand(st: Dictionary, armor: bool, i: int) -> void:
	kit.rod("wood", Kit.WOOD, 0.22, 0.05, Vector3(0, 0.03, 0))
	kit.rod("wood", Kit.WOOD, 0.03, 0.9, Vector3(0, 0.45, 0))
	var c: Color = [st["cloth"], st["accent"], st["trim"]][i]
	if armor:
		kit.turned("dress", "metal", (c as Color).lerp(Color(0.8, 0.82, 0.86), 0.45), 0.72, 0.85, Vector3(0, 0.72, 0))
		for s: float in [-1.0, 1.0]:
			kit.ball("metal", (st["metal"] as Color), Vector3(0.24, 0.18, 0.26), Vector3(0.24 * s, 1.4, 0))
		kit.ball("metal", Color(0.75, 0.78, 0.82), Vector3(0.27, 0.32, 0.3), Vector3(0, 1.72, 0))
		kit.box("plain", Color(0.05, 0.05, 0.07), Vector3(0.19, 0.035, 0.05), Vector3(0, 1.72, 0.135))
	else:
		kit.turned("dress", "cloth", c, 0.8, 1.15, Vector3(0, 0.38, 0))
		kit.put("ring", "metal", Kit.GOLD, Vector3(0.42, 0.5, 0.42), Vector3(0, 1.07, 0))
		kit.ball("wood", Kit.WOOD * 1.5, Vector3(0.16, 0.2, 0.16), Vector3(0, 1.62, 0))
	kit.solid(Vector3(0.5, 1.7, 0.5), Vector3(0, 0.85, 0))


func _bolts(st: Dictionary) -> void:
	kit.box("wood", st["wood"], Vector3(1.7, 0.7, 0.8), Vector3(0, 0.35, 0))
	kit.solid(Vector3(1.7, 0.9, 0.8), Vector3(0, 0.45, 0))
	for i in 9:
		var row := int(i / 4.0) if i < 7 else 2
		var x: float = ([-0.6, -0.2, 0.2, 0.6, -0.4, 0.0, 0.4, -0.2, 0.2] as Array)[i]
		if i in [4, 5, 6]:
			row = 1
		kit.rod("cloth", Color.html(BLANKETS[i % 6]).lerp(st["accent"], 0.25), 0.115, 0.74, Vector3(x, 0.82 + row * 0.2, 0), Vector3(PI * 0.5, 0, 0))
		kit.rod("wood", Kit.PALE, 0.03, 0.8, Vector3(x, 0.82 + row * 0.2, 0), Vector3(PI * 0.5, 0, 0))


func _cauldron(st: Dictionary) -> void:
	kit.turned("pot", "metal", Kit.IRON, 1.1, 0.8, Vector3(0, 0.15, 0))
	kit.rod("glow", (st["glow"] as Color) * 1.5, 0.45, 0.02, Vector3(0, 0.76, 0))
	for i in 6:
		kit.ball("glow", (st["glow"] as Color) * 2.0, Vector3.ONE * (0.05 + 0.02 * (i % 3)), Vector3(cos(i * 1.7) * 0.25, 0.85 + i * 0.13, sin(i * 1.7) * 0.25))
	for i in 3:
		var a := TAU * i / 3.0
		kit.rod("metal", Kit.IRON, 0.04, 0.2, Vector3(cos(a) * 0.35, 0.1, sin(a) * 0.35))
	kit.solid(Vector3(1.0, 1.0, 1.0), Vector3(0, 0.5, 0))


func _card_table(st: Dictionary, means: int) -> void:
	kit.dining(st, 0, 2, "", false)
	kit.box("cloth", st["accent"], Vector3(1.2, 0.012, 0.8), Vector3(0, 0.79, 0))
	for i in 8:
		var c: Color = Color.html(BLANKETS[i % 6])
		kit.box("shiny", c.lightened(0.25), Vector3(0.09, 0.006, 0.13), Vector3(-0.42 + (i % 4) * 0.26, 0.8, -0.2 if i < 4 else 0.2), Vector3(0, 0.1 * (i % 3), 0))
	kit.box("shiny", st["cloth"], Vector3(0.1, 0.07, 0.14), Vector3(0.5, 0.83, 0))
	if means == 2:
		kit.wine_glass(Vector3(-0.52, 0.79, 0.05))


func _map_table(st: Dictionary) -> void:
	kit.box("wood", st["wood"], Vector3(1.9, 0.08, 1.1), Vector3(0, 0.82, 0))
	for x: float in [-0.8, 0.8]:
		kit.box("wood", st["wood"], Vector3(0.1, 0.8, 0.9), Vector3(x, 0.4, 0))
	kit.box("plain", Color(0.92, 0.85, 0.66), Vector3(1.4, 0.01, 0.85), Vector3(0, 0.866, 0), Vector3(0, 0.06, 0))
	for i in 7:
		kit.box("plain", [st["trim"], st["cloth"], st["accent"]][i % 3], Vector3(0.24 + 0.05 * (i % 3), 0.012, 0.02), Vector3(-0.5 + i * 0.15, 0.868, sin(i * 2.0) * 0.28), Vector3(0, i * 0.8, 0))
	kit.candle(Vector3(0.75, 0.86, -0.35))
	kit.rod("metal", Kit.GOLD, 0.07, 0.03, Vector3(-0.75, 0.88, 0.3))
	kit.solid(Vector3(1.9, 0.86, 1.1), Vector3(0, 0.43, 0))
	kit.seat("stand", Vector3(0, 0, -0.9), 0.0)


func _spyglass(st: Dictionary, at: Vector3) -> void:
	for i in 3:
		var a := TAU * i / 3.0
		kit.between("wood", st["wood"], at + Vector3(0, 1.2, 0), at + Vector3(cos(a) * 0.4, 0, sin(a) * 0.4), 0.025)
	kit.between("metal", Kit.GOLD, at + Vector3(-0.1, 1.15, 0.35), at + Vector3(0.12, 1.5, -0.4), 0.06)
	kit.between("metal", Kit.GOLD, at + Vector3(0.12, 1.5, -0.4), at + Vector3(0.2, 1.62, -0.68), 0.08)


func _cook(st: Dictionary, r: Dictionary, w: float, d: float) -> void:
	var means: int = r["means"]
	var hw := w * 0.5
	var hd := d * 0.5
	var cut := float(st["cut"]) * minf(w, d)
	kit.place(Vector3(-1.3, 0, -hd + 0.42), 0.0, kit.hearth.bind(st, means))
	kit.place(Vector3(1.6, 0, -hd + 0.24), 0.0, kit.shelves.bind(st, minf(2.4, w - cut * 2 - 2.6), 2.2, "food"))
	kit.place(Vector3(0.2, 0, -hd + 2.5), 0.0, kit.counter.bind(st, 4.0))
	kit.place(Vector3(0.2, 1.01, -hd + 2.5), 0.0, func() -> void:
		for i in 4:
			kit.loaf(Vector3(-1.6 + i * 0.4, 0, 0.05), 1.0, 0.3 * i)
		kit.stew(Vector3(0.3, 0, 0))
		kit.dish(Vector3(0.85, 0, 0), str(r["guild"]))
		kit.roast(Vector3(1.5, 0, 0), Color(0.85, 0.85, 0.9)))
	kit.seat("stand", Vector3(0.2, 0, -hd + 1.7), 0.0)
	kit.seat("stand", Vector3(1.4, 0, -hd + 1.6), 0.4)
	for i in 5:                                                 # strings of onions and sausages
		for j in 4:
			kit.ball("shiny", Color(0.85, 0.6, 0.3) if i % 2 else Color(0.6, 0.2, 0.14), Vector3(0.09, 0.1, 0.09), Vector3(0.4 + i * 0.5, 2.9 - j * 0.1, -hd + 1.2))
	var n := 0
	for x: float in [-hw * 0.5, hw * 0.5]:
		for z: float in [0.55, 3.0]:
			if z > hd - 1.6 - cut * 0.4 or n == 4:
				continue
			kit.place(Vector3(x, 0, z), 0.0, kit.dining.bind(st, means, 4, str(r["guild"]), n < 3))
			n += 1
	for x: float in [-hw * 0.45, hw * 0.45]:
		kit.place(Vector3(x, 3.4 + 0.3 * means, 0.8), 0.0, kit.hanging_lamp.bind(st, 0.8, means == 2))
	kit.place(Vector3(hw - 0.7 - cut * 0.2, 0, -hd + 2.3 + cut * 0.4), 0.0, kit.barrel)
	kit.place(Vector3(-hw + 0.8 + cut * 0.2, 0, -hd + 2.3 + cut * 0.4), 0.0, kit.sacks)
	if r["live"].size() > 0:
		kit.seat("sleep", Vector3(1.6, 0.05, -hd + 1.3), PI * 0.5)


func _inn(st: Dictionary, r: Dictionary, w: float, d: float) -> void:
	var means: int = r["means"]
	var hw := w * 0.5
	var hd := d * 0.5
	var cut := float(st["cut"]) * minf(w, d)
	# bar on the left, fire on the right, beds behind curtains at the back
	kit.place(Vector3(-hw + 1.9, 0, 0.6), PI * 0.5, kit.counter.bind(st, 3.2))
	kit.place(Vector3(-hw + 0.24, 0, 0.6), PI * 0.5, kit.shelves.bind(st, 2.8, 2.2, "food"))
	for i in 5:
		kit.bottle(Vector3(-hw + 1.9, 1.01, -0.6 + i * 0.3), [Color(0.05, 0.16, 0.08), Color(0.3, 0.1, 0.05), Color(0.1, 0.12, 0.3)][i % 3])
	for i in 3:
		kit.mug(Vector3(-hw + 2.05, 1.01, 1.0 + i * 0.25))
		kit.place(Vector3(-hw + 2.75, 0, -0.4 + i * 0.95), 0.0, kit.stool.bind(st))
	kit.seat("stand", Vector3(-hw + 1.1, 0, 0.6), PI * 0.5)
	kit.seat("stand", Vector3(-hw + 1.1, 0, -0.5), PI * 0.5)
	kit.place(Vector3(hw - 0.42, 0, 1.1), -PI * 0.5, kit.hearth.bind(st, means))
	kit.place(Vector3(0.9, 0, 0.9), 0.0, kit.dining.bind(st, means, 6, str(r["guild"])))
	kit.place(Vector3(0.9, 0, 0.9), 0.0, kit.rug.bind(st, 3.8, 2.9))
	var beds := int((w - cut * 2.0) / (2.2 if means == 2 else 1.7))
	for i in beds:
		var x := (i - (beds - 1) * 0.5) * (2.2 if means == 2 else 1.7)
		kit.place(Vector3(x, 0, -hd + 1.15), 0.0, kit.bed.bind(st, means, _blanket(i)))
		if i > 0:
			var cx := x - (1.1 if means == 2 else 0.85)
			for j in 7:
				kit.box("cloth", (st["linen"] as Color) * (0.82 + 0.12 * (j % 2)), Vector3(0.05, 2.2, 0.3), Vector3(cx + 0.03 * (j % 2), 1.2, -hd + 0.25 + j * 0.3))
	kit.place(Vector3(0.9, 3.4 + 0.3 * means, 0.9), 0.0, kit.hanging_lamp.bind(st, 0.8, means == 2))
	kit.place(Vector3(hw - 0.9 - cut * 0.4, 0, hd - 1.0 - cut * 0.4), 0.0, kit.plant)
	kit.place(Vector3(-hw + 1.0 + cut * 0.3, 0, hd - 1.0 - cut * 0.35), 0.0, kit.barrel)


func _school(st: Dictionary, r: Dictionary, w: float, d: float) -> void:
	var hd := d * 0.5
	var hw := w * 0.5
	kit.box("wood", st["wood"], Vector3(3.6, 1.6, 0.08), Vector3(0, 1.9, -hd + 0.06))
	kit.box("plain", Color(0.1, 0.17, 0.14), Vector3(3.4, 1.4, 0.09), Vector3(0, 1.9, -hd + 0.065))
	for i in 4:                                                 # today's sums
		kit.box("plain", Color(0.9, 0.92, 0.88), Vector3([0.9, 1.3, 0.7, 1.1][i], 0.035, 0.01), Vector3(-0.7 + 0.3 * (i % 2), 2.35 - i * 0.26, -hd + 0.115))
	kit.put("ring", "plain", Color(0.9, 0.92, 0.88), Vector3(0.6, 0.1, 0.6), Vector3(1.05, 1.95, -hd + 0.115), Vector3(PI * 0.5, 0, 0))
	kit.place(Vector3(-1.9, 0, -hd + 1.6), 0.0, func() -> void:
		kit.box("wood", st["wood"], Vector3(1.5, 0.8, 0.7), Vector3(0, 0.4, 0))
		kit.solid(Vector3(1.5, 0.8, 0.7), Vector3(0, 0.4, 0))
		for i in 4:
			kit.box("cloth", _blanket(i), Vector3(0.3, 0.055, 0.22), Vector3(-0.45, 0.83 + i * 0.056, 0), Vector3(0, i * 0.2, 0))
		kit.ball("shiny", Color(0.75, 0.12, 0.1), Vector3.ONE * 0.09, Vector3(0.1, 0.845, 0.1))
		kit.turned("bell", "metal", Kit.GOLD, 0.16, 0.17, Vector3(0.5, 0.8, 0)))
	kit.seat("stand", Vector3(0.6, 0, -hd + 1.5), 0.0)
	kit.seat("stand", Vector3(-hw + 1.2, 0, 0.0), 1.2)
	var rows := 3 if d > 10.0 else 2
	for i in rows:
		for x: float in [-1.0, 1.0]:
			kit.place(Vector3(x * w * 0.22, 0, -0.9 + i * 1.7), 0.0, func() -> void:
				kit.box("wood", (st["wood"] as Color) * 1.2, Vector3(2.0, 0.05, 0.5), Vector3(0, 0.68, 0), Vector3(0.08, 0, 0))
				for q: float in [-0.85, 0.85]:
					kit.box("wood", st["wood"], Vector3(0.06, 0.66, 0.4), Vector3(q, 0.33, 0))
				kit.solid(Vector3(2.0, 0.7, 0.5), Vector3(0, 0.35, 0))
				for q: float in [-0.5, 0.5]:
					kit.box("plain", Color(0.18, 0.2, 0.24), Vector3(0.3, 0.012, 0.22), Vector3(q, 0.72, 0.02), Vector3(0.08, 0, 0))
					kit.rod("plain", Kit.PALE, 0.008, 0.1, Vector3(q + 0.22, 0.72, 0), Vector3(PI * 0.5, 0.4, 0))
					kit.seat("sit", Vector3(q, 0, 0.6), PI)
				kit.place(Vector3(0, 0, 0.6), 0.0, kit.bench.bind(st, 1.9)))
	kit.place(Vector3(hw - 0.24, 0, 1.6), -PI * 0.5, kit.shelves.bind(st, 1.8, 1.9, "books"))
	kit.place(Vector3(-hw + 0.24, 0, 1.6), PI * 0.5, kit.shelves.bind(st, 1.8, 1.9, "books"))
	kit.place(Vector3(0, 3.6, 0), 0.0, kit.hanging_lamp.bind(st, 0.7))
	kit.place(Vector3(1.9, 0.8, -hd + 1.5), 0.0, func() -> void:       # a globe on its stand
		kit.rod("wood", st["wood"], 0.03, 0.9, Vector3(0, -0.4, 0))
		kit.rod("wood", st["wood"], 0.22, 0.04, Vector3(0, -0.78, 0))
		kit.ball("shiny", Color(0.35, 0.55, 0.7), Vector3.ONE * 0.5, Vector3(0, 0.3, 0))
		for i in 5:
			kit.ball("plain", Color(0.45, 0.6, 0.3), Vector3(0.2, 0.17, 0.2), Vector3(cos(i * 1.4) * 0.17, 0.3 + sin(i * 2.1) * 0.13, sin(i * 1.4) * 0.17))
		kit.put("ring", "metal", Kit.GOLD, Vector3(0.62, 0.4, 0.62), Vector3(0, 0.3, 0), Vector3(PI * 0.5, 0, 0.4)))


func _infirmary(st: Dictionary, r: Dictionary, w: float, d: float) -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	var cut := float(st["cut"]) * minf(w, d)
	for s: float in [-1.0, 1.0]:
		for i in int((d - cut * 1.2 - 1.0) / 1.75):
			var z := -hd + 1.0 + cut * 0.6 + i * 1.75
			kit.place(Vector3(s * (hw - 1.15), 0, z), -s * PI * 0.5, kit.bed.bind(st, 1, (st["linen"] as Color).lerp(st["cloth"], 0.35)))
			kit.place(Vector3(s * (hw - 0.4), 0, z + 0.85), 0.0, func() -> void:
				kit.box("wood", st["wood"], Vector3(0.42, 0.55, 0.42), Vector3(0, 0.275, 0))
				kit.jug(Vector3(0, 0.55, 0), Color(0.9, 0.95, 0.95)))
	kit.place(Vector3(0, 0, -hd + 0.24), 0.0, kit.shelves.bind(st, 2.4, 2.2, "jars"))
	kit.place(Vector3(0, 0, -hd + 1.7), 0.0, kit.counter.bind(st, 1.8))
	kit.place(Vector3(0, 0, 0.6), 0.0, kit.rug.bind(st, 1.8, d * 0.55))
	kit.place(Vector3(0, 1.01, -hd + 1.7), 0.0, func() -> void:
		kit.flowers(Vector3(-0.6, 0, 0), st["accent"])
		for i in 3:
			kit.rod("cloth", Kit.PALE, 0.05, 0.1, Vector3(0.2 + i * 0.13, 0.05, 0)))
	kit.place(Vector3(0, 3.7, 0.4), 0.0, kit.hanging_lamp.bind(st, 0.7, int(r["means"]) == 2))
	kit.seat("stand", Vector3(0, 0, -hd + 1.1), 0.0)
	kit.seat("stand", Vector3(1.0, 0, 0.4), PI * 0.5)
	kit.seat("stand", Vector3(-1.0, 0, 1.4), -PI * 0.5)


func _laundry(st: Dictionary, _r: Dictionary, w: float, d: float) -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	kit.place(Vector3(0, 0, -hd + 0.42), 0.0, kit.hearth.bind(st, 0))
	for i in 4:
		var p := Vector3(-hw + 1.6 + i * (w - 3.2) / 3.0, 0, -0.4)
		kit.turned("barrel", "wood", st["wood"], 1.3, 0.85, p)
		kit.rod("shiny", Color(0.75, 0.88, 0.95), 0.52, 0.02, p + Vector3(0, 0.74, 0))
		for j in 7:
			kit.ball("shiny", Color.WHITE, Vector3.ONE * (0.12 + 0.05 * (j % 3)), p + Vector3(cos(j * 2.4) * 0.3, 0.78, sin(j * 2.4) * 0.3))
		kit.box("wood", Kit.WOOD * 1.4, Vector3(0.36, 0.7, 0.05), p + Vector3(0.2, 0.95, 0.2), Vector3(-0.4, 0, 0))
		kit.solid(Vector3(1.2, 0.9, 1.2), p + Vector3(0, 0.45, 0))
		kit.seat("stand", p + Vector3(0, 0, 1.0), PI)
	for z: float in [1.4, 2.6]:
		kit.wash_line(Vector3(-hw + 0.2, 2.7, z), Vector3(hw - 0.2, 2.7, z))
	for s: float in [-1.0, 1.0]:
		kit.place(Vector3(s * (hw - 0.24), 0, 1.6), -s * PI * 0.5, kit.shelves.bind(st, 1.9, 1.7, "linen"))
	kit.place(Vector3(2.2, 0, -hd + 1.2), 0.0, kit.sacks)
	kit.place(Vector3(0, 3.6, 0.4), 0.0, kit.hanging_lamp.bind(st, 0.6))


func _stable(st: Dictionary, _r: Dictionary, w: float, d: float) -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	kit.box("straw", Color(1.0, 0.9, 0.6), Vector3(w - 0.6, 0.05, d - 2.4), Vector3(0, 0.02, -0.9))
	for i in 4:
		var x := -hw + 0.3 + i * (w - 0.6) / 3.0
		kit.box("wood", st["wood"], Vector3(0.12, 1.3, 2.8), Vector3(x, 0.65, -hd + 1.6))
		kit.solid(Vector3(0.12, 1.3, 2.8), Vector3(x, 0.65, -hd + 1.6))
		if i < 3:
			var m := x + (w - 0.6) / 6.0
			kit.box("wood", (st["wood"] as Color) * 0.8, Vector3(1.6, 0.45, 0.55), Vector3(m, 0.5, -hd + 0.5))
			kit.box("straw", Color(1.0, 0.85, 0.45), Vector3(1.5, 0.3, 0.45), Vector3(m, 0.68, -hd + 0.5))
			for s: float in [-0.4, 0.4]:                      # saddles on the rail
				kit.ball("cloth", _blanket(i), Vector3(0.5, 0.3, 0.7), Vector3(x + 0.05, 1.42, -hd + 1.7 + s * 1.6))
	for i in 5:
		var p := Vector3(hw - 1.0 - (i % 3) * 0.95, 0.3 + 0.6 * int(i / 3.0), 1.7)
		kit.rod("straw", Color(1.0, 0.85, 0.5), 0.42, 0.85, p + Vector3(0, 0.12, 0), Vector3(PI * 0.5, 0, 0))
	kit.solid(Vector3(3.0, 1.2, 0.9), Vector3(hw - 1.9, 0.6, 1.7))
	kit.place(Vector3(-hw + 1.2, 0, 1.6), 0.0, kit.barrel)
	kit.place(Vector3(-hw + 0.24, 0, 0.6), PI * 0.5, kit.shelves.bind(st, 1.5, 1.6, "metal"))
	kit.place(Vector3(-1.2, 0, 1.6), 0.0, kit.bench.bind(st, 1.8))
	kit.place(Vector3(0, 3.6, 0.6), 0.0, kit.hanging_lamp.bind(st, 0.6))
	kit.place(Vector3(2.6, 0, hd - 1.1), -PI * 0.5, kit.bed.bind(st, 0, _blanket(0)))
	for i in 3:
		kit.seat("stand", Vector3(-1.5 + i * 1.6, 0, 0.6), 0.4 * i - 0.4)


## The seat of the guild: ten chairs at one table, and nobody has ever moved the
## tenth. The guild's own window burns behind the leader's place.
func _council(st: Dictionary, r: Dictionary, w: float, d: float, h: float) -> void:
	var hd := d * 0.5
	var hw := w * 0.5
	var means: int = r["means"]
	kit.box(st["floor_kind"], (st["floor"] as Color) * 1.25, Vector3(5.6, 0.25, 2.0), Vector3(0, 0.125, -hd + 1.1))
	kit.solid(Vector3(5.6, 0.25, 2.0), Vector3(0, 0.125, -hd + 1.1))
	var glass := MeshInstance3D.new()
	glass.mesh = Kit.mesh("plane")
	glass.material_override = glass_mat(str(r["guild"]), 1)
	glass.scale = Vector3(1.75, 3.5, 1) if h > 4.0 else Vector3(1.5, 3.0, 1)
	glass.position = Vector3(0, glass.scale.y * 0.5 + 0.55, -hd + 0.03)
	room.add_child(glass)
	for s: float in [-1.0, 1.0]:
		kit.box("wood", st["trim"], Vector3(0.14, glass.scale.y + 0.2, 0.14), Vector3(s * (glass.scale.x * 0.5 + 0.06), glass.position.y, -hd + 0.05))
		kit.box("wood", st["trim"], Vector3(glass.scale.x + 0.3, 0.14, 0.14), Vector3(0, glass.position.y + s * (glass.scale.y * 0.5 + 0.05), -hd + 0.05))
		for i in 3:                                             # banners
			kit.box("cloth", [st["cloth"], st["accent"], st["cloth"]][i], Vector3(0.26, 2.6, 0.03), Vector3(s * (2.2 + i * 0.27), 1.75, -hd + 0.1 + 0.02 * (i % 2)))
		kit.place(Vector3(s * 2.0, 0.25, -hd + 1.5), 0.0, kit.candlestick.bind(Vector3(0, 0.0, 0), st["metal"]))
		kit.place(Vector3(s * (hw - 0.24), 0, 1.8), -s * PI * 0.5, kit.shelves.bind(st, 2.2, 2.2, "files" if s < 0 else "books"))
		for z: float in [-1.0, 3.4]:
			kit.place(Vector3(s * (hw - 0.45), 0, z), -s * PI * 0.5, kit.bench.bind(st, 2.0, true))
	kit.light((st["glow"] as Color).lerp(Color.WHITE, 0.4), 2.2, 7.0, Vector3(0, 2.4, -hd + 1.4))
	var c := Vector3(0, 0, 0.5)
	var rad := 1.75
	kit.rod("wood", st["wood"], rad, 0.09, c + Vector3(0, 0.76, 0))
	kit.rod("cloth", st["cloth"], rad * 0.72, 0.012, c + Vector3(0, 0.812, 0))
	kit.put("ring", "metal", st["metal"], Vector3(rad * 1.5, 0.3, rad * 1.5), c + Vector3(0, 0.8, 0))
	kit.rod("wood", (st["wood"] as Color) * 0.8, 0.4, 0.74, c + Vector3(0, 0.37, 0))
	kit.solid(Vector3(rad * 1.8, 0.8, rad * 1.8), c + Vector3(0, 0.4, 0))
	for i in 10:
		var a := TAU * i / 10.0 - PI * 0.5
		var p := c + Vector3(cos(a), 0, sin(a)) * (rad + 0.35)
		var yaw := atan2(cos(a), sin(a))
		if i == 5:                                              # the tenth: the same chair, in dust and pale wood
			var bare := st.duplicate()
			bare["wood"] = Color(0.8, 0.78, 0.74)
			kit.place(p, yaw, kit.chair.bind(bare, 1))
			continue
		kit.place(p, yaw, kit.chair.bind(st, maxi(1, means)))
		kit.seat("sit", p, yaw + PI)
		var q := c + Vector3(cos(a), 0, sin(a)) * (rad - 0.4)
		kit.box("plain", Kit.PALE, Vector3(0.24, 0.012, 0.32), q + Vector3(0, 0.82, 0), Vector3(0, yaw + 0.1, 0))
		if means == 2:
			kit.wine_glass(q + Vector3(cos(a + 1.6), 0, sin(a + 1.6)) * 0.24 + Vector3(0, 0.815, 0))
	kit.candlestick(c + Vector3(0, 0.82, 0), st["metal"])
	kit.place(c, 0.0, kit.rug.bind(st, 6.0, 6.0, true))
	kit.place(c + Vector3(0, h - 0.1, 0), 0.0, kit.hanging_lamp.bind(st, 1.0, true))
	kit.seat("stand", Vector3(0, 0.25, -hd + 1.4), 0.0)
	kit.seat("stand", Vector3(2.6, 0, -hd + 2.6), -0.4)
	kit.seat("stand", Vector3(-2.6, 0, -hd + 2.8), 0.4)


static var _glass: Dictionary = {}

## Stained glass that shines by itself (tools/make_stained_glass.py).
static func glass_mat(guild: String, n: int) -> StandardMaterial3D:
	var k := "%s_%d" % [guild, n]
	if not _glass.has(k):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_texture = load("res://assets/textures/glass/%s.jpg" % k)
		m.albedo_color = Color(1.5, 1.5, 1.5)
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_glass[k] = m
	return _glass[k]


## A hall of government: a long counter with three clerks' windows, desks
## behind it, files to the ceiling, and benches for everyone who is waiting.
func _office(st: Dictionary, r: Dictionary, w: float, d: float, h: float) -> void:
	var hd := d * 0.5
	var hw := w * 0.5
	kit.box("wood", st["wood"], Vector3(w - 3.0, 1.05, 0.5), Vector3(-1.2, 0.525, 0.6))
	kit.box("wood", (st["trim"] as Color), Vector3(w - 2.8, 0.08, 0.72), Vector3(-1.2, 1.09, 0.6))
	kit.solid(Vector3(w - 3.0, 1.1, 0.6), Vector3(-1.2, 0.55, 0.6))
	for i in 3:
		var x := -4.6 + i * 3.4
		for s: float in [-1.35, 1.35]:
			kit.box("wood", st["trim"], Vector3(0.1, 1.5, 0.1), Vector3(x + s, 1.85, 0.6))
		kit.box("wood", st["trim"], Vector3(2.8, 0.42, 0.12), Vector3(x, 2.75, 0.6))
		for k in 6:                              # brass bars, with a gap to pass papers under
			kit.rod("metal", st["metal"], 0.016, 1.1, Vector3(x - 1.1 + k * 0.44, 2.0, 0.6))
		kit.box("plain", Kit.PALE, Vector3(0.34, 0.015, 0.44), Vector3(x - 0.3, 1.14, 0.62), Vector3(0, 0.2, 0))
		kit.rod("metal", st["metal"], 0.05, 0.05, Vector3(x + 0.4, 1.15, 0.7))
		kit.turned("bell", "metal", st["metal"], 0.13, 0.1, Vector3(x + 0.7, 1.13, 0.72))
		var l := Label3D.new()
		l.text = ["Complaints", "Permits", "Names and births"][i]
		l.font_size = 64
		l.pixel_size = 0.0035
		l.outline_size = 0
		l.modulate = st["linen"] if (st["trim"] as Color).get_luminance() < 0.5 else Color(0.12, 0.1, 0.1)
		l.position = Vector3(x, 2.75, 0.67)
		room.add_child(l)
		kit.seat("stand", Vector3(x, 0, -0.2), 0.0)
		kit.place(Vector3(x, 0, -2.5), 0.0, func() -> void:      # a clerk's desk, buried
			kit.box("wood", (st["wood"] as Color) * 1.15, Vector3(1.9, 0.07, 0.95), Vector3(0, 0.76, 0))
			for s: float in [-0.75, 0.75]:
				kit.box("wood", st["wood"], Vector3(0.36, 0.74, 0.85), Vector3(s, 0.37, 0))
			kit.solid(Vector3(1.9, 0.8, 0.95), Vector3(0, 0.4, 0))
			for q in 4:
				for z in 3 + int(kit.rng.randi() % 7):
					kit.box("plain", Kit.PALE * kit.rng.randf_range(0.86, 1.02), Vector3(0.25, 0.03, 0.34), Vector3(-0.7 + q * 0.38, 0.81 + z * 0.031, -0.2 + 0.1 * (q % 2)), Vector3(0, kit.rng.randf_range(-0.2, 0.2), 0))
			kit.candlestick(Vector3(0.78, 0.8, 0.1), st["metal"])
			kit.place(Vector3(0, 0, -0.85), PI, kit.chair.bind(st, 1))
			kit.seat("sit", Vector3(0, 0, -0.85), 0.0))
	for i in 4:
		kit.place(Vector3(-4.6 + i * 3.05, 0, -hd + 0.25), 0.0, kit.shelves.bind(st, 2.6, minf(h - 0.6, 3.4), "files"))
	for s: float in [-1.0, 1.0]:
		for z in 2:
			kit.place(Vector3(s * 3.4, 0, 3.0 + z * 1.5), 0.0, kit.bench.bind(st, 3.2, true))
	kit.place(Vector3(0, 0, 4.0), 0.0, kit.rug.bind(st, 1.8, 4.6))
	var glass := MeshInstance3D.new()
	glass.mesh = Kit.mesh("plane")
	glass.material_override = glass_mat(str(r["guild"]), 3)
	glass.scale = Vector3(1.6, 3.2, 1)
	glass.position = Vector3(hw - 0.03, 2.2, 3.4)
	glass.rotation.y = -PI * 0.5
	room.add_child(glass)
	for x: float in [-3.4, 3.4]:
		kit.place(Vector3(x, h - 0.1, 2.6), 0.0, kit.hanging_lamp.bind(st, 0.9, true))
	kit.light((st["glow"] as Color).lerp(Color(1, 0.9, 0.75), 0.6), 1.8, 8.0, Vector3(0, 2.8, -2.2))
	kit.place(Vector3(hw - 0.7, 0, 0.4), 0.0, kit.plant)
	# somebody's number came up long ago
	kit.box("wood", st["wood"], Vector3(1.4, 0.75, 0.07), Vector3(4.9, 2.6, 0.6))
	for x: float in [4.4, 5.4]:
		kit.between("metal", Kit.IRON, Vector3(x, 2.9, 0.6), Vector3(x, h, 0.6), 0.012)
	var num := Label3D.new()
	num.text = "Now serving\n9"
	num.font_size = 56
	num.pixel_size = 0.0034
	num.outline_size = 0
	num.modulate = Color(1.0, 0.86, 0.5)
	num.position = Vector3(4.9, 2.6, 0.65)
	room.add_child(num)
