extends Node3D
## Town life: the named residents of a town live their planned day around the
## player. Homes, jobs, timetables, paths and lines come from data/towns/*.json.
## Where somebody is depends only on the clock, so it survives saving, loading
## and co-op. People go in and out by the front door (interiors.gd seats them in
## the room), whoever keeps a shop minds its door, and yards are in the open.

const RADIUS := 85.0            # people have bodies this close to the player
const NEW_LINE_AFTER := 60.0    # game minutes before somebody has something new to say
const Civic := preload("res://scripts/world/civic.gd")
const DOING := {"sleep": "Asleep at", "eat": "Eating at", "laundry": "Doing laundry at", "school": "At school in", "teach": "Teaching at",
	"work": "Working at", "shop": "Shopping at", "play": "Playing at", "chat": "Chatting at", "visit": "Visiting", "walk": "Strolling at",
	"sing": "Singing at", "watch": "Keeping watch at", "tend": "Tending", "cook": "Cooking at", "hunt": "Hunting at", "gather": "Gathering at",
	"fish": "Fishing at", "train": "Training at", "read": "Reading at", "deliver": "Delivering to", "rest": "Resting at", "quiet": "Sitting quietly in", "bench": "Taking the air in", "meet": "Meeting at"}

var player: Node3D
var main: Node
var towns: Array = []
var people := {}                # id -> townsperson (only near the player)
var talking: Node3D = null
var _found: Dictionary = {}      # id -> [town, person]
var last_usec := 0
var _build_cd := 0.0
var _n := 0                      # ticks: people behind doors are looked up every sixth


func _ready() -> void:
	name = "TownLife"
	for f in ["azure_concord", "skyforge", "gilded_accord", "veilmind", "quickgene_lab",
			"thornwild_pact", "rotbloom_circle", "cinderhorde", "stormroot", "verdant_wardens"]:
		var d = GameData.town_file(f)     # M24: translated to the town's new place
		if not d.is_empty():
			towns.append(d)
			_prepare(d)
			for p: Dictionary in d["people"]:
				_found[p["id"]] = [d, p]
			if d.has("doors"):
				_hang_doors(d)
	for n: Node3D in main.npcs:
		var who := {}
		for t in towns:
			if t["guild"] == n.guild["id"]:
				who = (t["people"] as Array).filter(func(p: Dictionary) -> bool: return p.has("envoy"))[0]
				n.temple = t["civic"].get("temple", {})
				var spot := _v2([t["places"]["post"]["x"], t["places"]["post"]["z"]])
				n.post.global_position = Vector3(spot.x, GameData.height(spot.x, spot.y), spot.y)
				n.post.settle()
		n.embody(who, self)


func envoy_of(p: Dictionary) -> Node3D:
	for n: Node3D in main.npcs:
		if n.info == p:
			return n
	return null


## Front doors for a guild whose towers are still plain boxes: a panel in a
## frame, after the guild's shape rule. "knot": a knotted cord hangs on it.
## "gap": one post is missing, and so is the handle. "egg": an oval with one
## round window. At most two draw calls a town.
func _hang_doors(t: Dictionary) -> void:
	var c: Array = t["doors"]["colors"]
	var style := str(t["doors"]["style"])
	var hung := 0
	var boxes: Array = []        # [Transform3D, Color]
	var rounds: Array = []       # rings of the knots, or the ovals of the eggs
	for k in t["places"]:
		var pl: Dictionary = t["places"][k]
		if not pl.has("door"):
			continue
		var d := _v2(pl["door"])
		var f := _v2(pl["front"])
		var side := f.orthogonal()
		var y := GameData.height(d.x + f.x * 0.4, d.y + f.y * 0.4)
		var o := Transform3D(Basis(Vector3.UP, atan2(f.x, f.y)), Vector3(d.x, y, d.y))
		var drop := maxf(0.2, y - minf(GameData.height(d.x + side.x, d.y + side.y), GameData.height(d.x - side.x, d.y - side.y)) + 0.1)
		hung += 1
		var low := drop * 0.5
		var parts: Array = [] if style == "egg" else [[Vector3(0, 1.35 - low, 0.04), Vector3(1.5, 2.7 + drop, 0.12), c[0]], [Vector3(0.85, 1.4 - low, 0.06), Vector3(0.2, 2.8 + drop, 0.24), c[1]]]
		if style == "egg":
			var wall := Vector3(0, 1.35 - low, 0)
			for e in [[wall, Vector3(2.2, 3.2 + drop, 0.3), c[1]], [wall, Vector3(1.8, 2.8 + drop, 0.42), c[0]], [Vector3(0, 1.75, 0.17), Vector3(0.7, 0.7, 0.16), c[1]], [Vector3(0, 1.75, 0.2), Vector3(0.52, 0.52, 0.16), c[2]]]:
				rounds.append([o * Transform3D(Basis().scaled(e[1]), e[0]), Color.html(e[2])])
		elif style == "knot":
			parts.append_array([[Vector3(-0.85, 1.4 - low, 0.06), Vector3(0.2, 2.8 + drop, 0.24), c[1]], [Vector3(0, 2.85, 0.08), Vector3(2.1, 0.24, 0.34), c[1]],
				[Vector3(-0.09, 1.3, 0.13), Vector3(0.06, 0.6, 0.06), c[2]], [Vector3(0.09, 1.25, 0.13), Vector3(0.06, 0.7, 0.06), c[2]]])
			for sx in [-0.09, 0.09]:
				rounds.append([o * Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3(sx, 1.72, 0.14)), Color.html(c[2])])
		else:       # the lintel stops short, and a bare plate marks where a handle was
			parts.append_array([[Vector3(0.3, 2.85, 0.08), Vector3(1.5, 0.24, 0.34), c[1]], [Vector3(-0.5, 1.25, 0.11), Vector3(0.16, 0.42, 0.04), c[1]], [Vector3(-0.5, 1.25, 0.135), Vector3(0.06, 0.06, 0.02), c[2]]])
		for b in parts:
			boxes.append([o * Transform3D(Basis().scaled(b[1]), b[0]), Color.html(b[2])])
	var ring := TorusMesh.new()
	ring.inner_radius = 0.1
	ring.outer_radius = 0.17
	ring.rings = 14
	ring.ring_segments = 6
	var egg := SphereMesh.new()
	egg.radial_segments = 28
	egg.rings = 14
	for part in [[BoxMesh.new(), boxes], [egg if style == "egg" else ring, rounds]]:
		if part[1].is_empty():
			continue
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = 0.45
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = part[0]
		mm.instance_count = part[1].size()
		for i in mm.instance_count:
			mm.set_instance_transform(i, part[1][i][0])
			mm.set_instance_color(i, part[1][i][1])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = m
		mi.visibility_range_end = 220.0
		mi.set_meta("doors", hung)
		hung = 0
		mi.add_to_group("town_doors")
		add_child(mi)


## Every walk as a list of points from door to door, with its length.
func _prepare(t: Dictionary) -> void:
	# A tent's flap or a hollow tree's mouth lies behind its doorstep: people go all the way in.
	var deep := 1.4 if t["guild"] in ["cinderhorde", "stormroot", "verdant_wardens"] else 0.0
	var camp: bool = GameData.villages.has(t["guild"])
	for k in t["places"]:
		var pl: Dictionary = t["places"][k]
		if pl.has("door"):
			pl["sill"] = _v2(pl["door"]) - _v2(pl["front"]) * deep
	t["civic"] = {}
	for q: Dictionary in Civic.plots():
		if q["guild"] == t["guild"] and q["id"] != "hall":
			t["civic"][q["id"]] = q
	for p: Dictionary in t["people"]:
		for di in p["day"].size():
			var s: Dictionary = p["day"][di]
			if not s.has("leave"):
				continue
			var a := str(s["from"])
			var b := str(s["place"])
			var pts: Array = (t["paths"].get(a + ">" + b, t["paths"].get(b + ">" + a, [])) as Array).duplicate()
			if not t["paths"].has(a + ">" + b):
				pts.reverse()
			var line := PackedVector2Array()
			if t["places"][a].has("door"):
				line.append(t["places"][a]["sill"])
				if camp:                       # straight out first: the path may start round the corner
					line.append(_v2(t["places"][a]["door"]) + _v2(t["places"][a]["front"]) * 1.6)
			for q in pts:
				line.append(_v2(q))
			if t["places"][b].has("door"):
				if camp:
					line.append(_v2(t["places"][b]["door"]) + _v2(t["places"][b]["front"]) * 1.6)
				line.append(t["places"][b]["sill"])
			if s.has("seat"):                  # up the steps, down the aisle and into the pew
				var spot: Dictionary = Civic.seat(t["civic"][b], int(s["seat"]))
				line.append_array(spot["way"])
				s["spot"] = spot
			var got: Dictionary = p["day"][di - 1].get("spot", {})
			if not got.is_empty():
				var back: PackedVector2Array = (got["way"] as PackedVector2Array).duplicate()
				back.reverse()
				back.append_array(line)
				line = back
			s["line"] = line
			var m := 0.0
			for i in range(1, line.size()):
				m += line[i].distance_to(line[i - 1])
			s["m"] = m
			if camp:                           # a short hop still takes time at both doors: set off a little sooner
				var before: Dictionary = p["day"][di - 1]
				var need := (m + 9.0) / (9.0 if s.has("run") else 3.3)
				var most := fposmod(float(s["at"]) - float(before["at"]), 1440.0) - 1.0
				var dur := fposmod(float(s["at"]) - float(s["leave"]), 1440.0)
				if dur < need:
					s["leave"] = fposmod(float(s["at"]) - maxf(dur, minf(need, most)), 1440.0)


static func _v2(a: Array) -> Vector2:
	return Vector2(a[0], a[1])


## Minutes since midnight.
func clock() -> float:
	return float(main.time_of_day) * 1440.0


## Where one person is at a minute of the day:
## {walk, run, act, place, out, pos (Vector2), face (Vector2), speed (m per game minute)}
static func at(t: Dictionary, p: Dictionary, minute: float) -> Dictionary:
	var day: Array = p["day"]
	var m := fposmod(minute, 1440.0)
	var n := day.size()
	for i in n:
		var s: Dictionary = day[i]
		if s.has("leave"):
			var dur := fposmod(float(s["at"]) - float(s["leave"]), 1440.0)
			var gone := fposmod(m - float(s["leave"]), 1440.0)
			if gone < dur:
				return _walking(t, day[i - 1], s, p, gone / dur, dur)
		var nx: Dictionary = day[(i + 1) % n]
		var stay := fposmod(float(nx.get("leave", nx["at"])) - float(s["at"]), 1440.0)
		if fposmod(m - float(s["at"]), 1440.0) < stay:
			return _staying(t, s, p, minute)
	return _staying(t, day[n - 1], p, minute)


static func _walking(t: Dictionary, before: Dictionary, s: Dictionary, p: Dictionary, f: float, dur: float) -> Dictionary:
	var line: PackedVector2Array = s["line"]
	var left := f * float(s["m"])
	var pos := line[0]
	var dir := Vector2.DOWN
	for i in range(1, line.size()):
		var d := line[i].distance_to(line[i - 1])
		if d < 0.01:
			continue
		dir = (line[i] - line[i - 1]) / d
		pos = line[i - 1] + dir * minf(left, d)
		if left <= d:
			break
		left -= d
	# Everyone keeps their own lane, so families walk side by side; single file at the doors.
	var edge := minf(f, 1.0 - f) * float(s["m"])
	pos += dir.orthogonal() * float(s["lane"]) * clampf((edge - 1.0) / 3.0, 0.0, 1.0)
	# Out of the spot they stood in, and into the one they will stand in.
	var total := float(s["m"])
	var a: Dictionary = _staying(t, before, p, float(s["leave"]))
	var b: Dictionary = _staying(t, s, p, float(s["at"]))
	var near := minf(10.0 if t["guild"] in GameData.villages else 6.0, total * 0.5)
	pos += (a["pos"] - line[0]) * clampf(1.0 - f * total / near, 0.0, 1.0)
	pos += (b["pos"] - line[line.size() - 1]) * clampf(1.0 - (1.0 - f) * total / near, 0.0, 1.0)
	return {"walk": true, "run": s.has("run"), "act": s["act"], "place": s["place"], "from": s["from"], "out": true, "pos": pos, "face": dir, "speed": float(s["m"]) / dur}


static func _staying(t: Dictionary, s: Dictionary, p: Dictionary, minute: float) -> Dictionary:
	var pl: Dictionary = t["places"][s["place"]]
	if s.has("spot"):
		var way: PackedVector2Array = s["spot"]["way"]
		return {"walk": false, "run": false, "act": s["act"], "place": s["place"], "out": true, "sit": true, "pos": way[way.size() - 1], "face": s["spot"]["face"], "speed": 0.0}
	var r := {"walk": false, "run": false, "act": s["act"], "place": s["place"], "out": false, "pos": Vector2(pl["x"], pl["z"]), "face": Vector2.DOWN, "speed": 0.0}
	if pl.has("door"):
		var front := _v2(pl["front"])
		r["pos"] = pl["sill"]
		r["face"] = front
		if str(p.get("keeps", "")) == str(s["place"]) and str(s["act"]) in ["work", "teach", "cook", "laundry", "tend"]:
			r["out"] = true            # minding the shop: beside the open door
			r["pos"] = _v2(pl["door"]) + front * 1.0 + front.orthogonal() * 1.5 * float(p.get("side", 1))
		return r
	r["out"] = str(s["act"]) != "sleep"
	if p.has("envoy") and str(s["place"]) == "post":        # beside the banner, looking toward the Plaza
		r["face"] = -(r["pos"] as Vector2).normalized()
		return r
	var n := float(p["npc"])
	var a := n * 2.4
	var off: float = pl.get("ring", 1.6)      # what stands in the middle of the yard is walked round
	if str(s["act"]) in ["play", "train"]:       # round and round the yard
		var wide := maxf(2.6, off)
		a = n * 2.4 + minute * 2.86 / wide
		r["speed"] = 2.86
		r["pos"] += Vector2(cos(a), sin(a)) * wide
		r["face"] = Vector2(-sin(a), cos(a))
	else:
		var ring := Vector2(cos(a), sin(a))
		r["pos"] += ring * (off + fmod(n, 3.0) * (0.9 if off < 2.0 else 0.3))
		r["face"] = -ring
	return r


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	tick(dt)
	last_usec = Time.get_ticks_usec() - t0


func tick(dt: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	var per_s: float = 1440.0 / float(main.DAY_LENGTH) * float(main.clock_rate())       # game minutes per real second
	var hud: Node = main.hud
	if talking and (not is_instance_valid(talking) or not (hud.panel.visible and hud._panel_mode == "npc") or player.global_position.distance_to(talking.global_position) > 9.0):
		talking = null
	_build_cd -= dt
	_n += 1
	var here := Vector2(player.global_position.x, player.global_position.z)
	var under: bool = player.get("in_undercroft") == true
	for t in towns:
		var near := not under and here.distance_to(_v2(t["centre"])) < RADIUS + 110.0
		for p: Dictionary in t["people"]:
			if p.has("envoy"):
				_envoy(t, p, here, under, dt, per_s)
				continue
			var c: Node3D = people.get(p["id"])
			if not near:
				if c:
					people.erase(p["id"])
					c.queue_free()
				continue
			if (c == null or not c.out_now) and (_n + int(p["npc"])) % 6 != 0:
				continue
			var lag: float = c.lag if c else 0.0
			var w := at(t, p, clock() - lag)
			var show: bool = w["out"] and here.distance_to(w["pos"]) < RADIUS
			if c == null:
				if not show or _build_cd > 0.0:
					continue
				_build_cd = 0.12            # one body every few frames
				c = preload("res://scripts/npc/townsperson.gd").new()
				add_child(c)
				c.setup(p, self)
				c.temple = t["civic"].get("temple", {})
				people[p["id"]] = c
				c.rotation.y = atan2(w["face"].x, w["face"].y)
			if show or talking == c:
				_place(c, w, dt, per_s)
			elif c.out_now:
				c.show_out(false)


## The envoy always exists, near or far: the compass and the map point at them.
func _envoy(t: Dictionary, p: Dictionary, here: Vector2, under: bool, dt: float, per_s: float) -> void:
	var c := envoy_of(p)
	if c == null:
		return
	var close: bool = not under and here.distance_to(Vector2(c.position.x, c.position.z)) < RADIUS + 25.0
	if c != talking and not (close and c.out_now) and _n > 1 and (_n + int(p["npc"])) % (6 if close else 40) != 0:
		return
	var w := at(t, p, clock() - c.lag)
	var receiving: bool = w["place"] == "post" and not w["walk"]
	if receiving != c.receiving:
		c.receiving = receiving
		c.refresh()
	if w["out"] or c == talking:
		_place(c, w, dt, per_s)
		return
	c.lag = 0.0
	var pos: Vector2 = w["pos"]
	if c.out_now or absf(pos.x - c.position.x) + absf(pos.y - c.position.z) > 0.02:
		c.sit(false)
		c.show_out(false)
		c.position = Vector3(pos.x, GameData.height(pos.x, pos.y), pos.y)


## When an envoy next receives at the post: "10:00 to 12:40".
func hours(p: Dictionary) -> String:
	var day: Array = p["day"]
	for i in day.size():
		if day[i]["place"] == "post":
			var nx: Dictionary = day[(i + 1) % day.size()]
			var a := int(day[i]["at"])
			var b := int(nx.get("leave", nx["at"]))
			return "%d:%02d to %d:%02d" % [a / 60, a % 60, b / 60, b % 60]
	return ""


func _place(c: Node3D, w: Dictionary, dt: float, per_s: float) -> void:
	if not c.out_now:
		c.show_out(true)
	c.sit(w.get("sit", false))
	if c == talking:
		# Stops and turns to the player; the rest of the day waits.
		c.lag += dt * per_s
		var to: Vector3 = player.global_position - c.global_position
		if not c.sitting:
			c.rotation.y = lerp_angle(c.rotation.y, atan2(to.x, to.z), clampf(dt * 8.0, 0.0, 1.0))
			c.body.animate(dt, 0.0, true)
		return
	var hurry := 1.0
	if c.lag > 0.0:                      # makes up the time at half as fast again
		c.lag = maxf(0.0, c.lag - dt * per_s * 0.5)
		hurry = 1.5
	var pos: Vector2 = w["pos"]
	if absf(pos.x - c.position.x) + absf(pos.y - c.position.z) > 0.02:     # the ground is only looked up on the move
		var wade := GameData.fluid_at(pos.x, pos.y)
		var y := GameData.height(pos.x, pos.y)
		if str(w["place"]) == "temple" or str(w.get("from", "")) == "temple":
			y = Civic.stand_y(c.temple, pos.x, pos.y)
		c.position = Vector3(pos.x, maxf(y, float(wade.get("level", -INF)) - 0.6), pos.y)      # knee deep at a ford, never under
	c.rotation.y = lerp_angle(c.rotation.y, atan2(w["face"].x, w["face"].y), clampf(dt * 8.0, 0.0, 1.0))
	if c.sitting:
		return
	c.speed = float(w["speed"]) * per_s * hurry
	# The run clip starts at 6 m/s; a late child should look it at 4.
	c.body.animate(dt, 7.0 if w["run"] else c.speed, true)


## What they are up to, for the talk panel.
func describe(c: Node3D) -> String:
	var t: Dictionary = towns[0]
	for u in towns:
		if (u["people"] as Array).has(c.info):
			t = u
	return doing(t, c.info, clock() - c.lag)


## Somebody who need not be near: {pos, name, doing}.
func whereabouts(id: String) -> Dictionary:
	if _found.has(id):
		var t: Dictionary = _found[id][0]
		var p: Dictionary = _found[id][1]
		var e := envoy_of(p) if p.has("envoy") else null
		return {"pos": at(t, p, clock())["pos"], "name": e.guild["npc"] if e else p["name"], "doing": doing(t, p, clock())}
	return {"pos": Vector2.ZERO, "name": id, "doing": ""}


func doing(t: Dictionary, p: Dictionary, minute: float) -> String:
	var w := at(t, p, minute)
	var pn := str(t["places"][w["place"]]["name"])
	if w["walk"] and w["place"] == "post" and p.has("envoy"):
		return "On the way to the Plaza road"
	if w["walk"]:
		return ("Running late for %s" if w["run"] else "On the way to %s") % pn
	if w["place"] == "post" and p.has("envoy"):
		return "Receiving visitors by the Plaza road"
	if w["act"] == "sleep" and p["home"] == w["place"]:
		return "Asleep at home, %s" % pn
	return "%s %s" % [DOING.get(w["act"], "At"), pn]


# ------------------------------------------------------------------ talking

## What somebody says now. Each conversation brings the next of their lines,
## once an hour of game time has passed since the last new one; when they have
## told everything, the old ones come round again.
func next_line(c: Node3D) -> Dictionary:
	var id := str(c.info["id"])
	var lines: Array = c.info["lines"]
	var now := float(main.day_count) * 1440.0 + clock()
	var v: Array = GameState.people_met.get(id, [0, -1e9])
	var n := int(v[0])
	if absf(now - float(v[1])) < NEW_LINE_AFTER:
		return {"text": v[2] if v.size() > 2 else lines[(n - 1) % lines.size()], "again": true, "left": maxi(0, lines.size() - n)}
	var fresh: String = main.side_quests.news(id)          # what came of a side quest goes first
	var all: Array = lines + main.side_quests.told(id)
	var said: String = fresh if fresh != "" else all[n % all.size()]
	if fresh == "":
		n += 1
	GameState.people_met[id] = [n, now, said]
	main.side_quests.refresh_marks()                       # they may have a favour to ask now
	return {"text": said, "again": false, "left": maxi(0, lines.size() - n)}
