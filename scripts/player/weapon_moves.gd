extends RefCounted
## How things are held and swung: data/weapon_moves.json turned into poses, and
## one player of those poses for one body (skinned_body.gd, riftwalker_body.gd).
##
## A pose says where the fist of the weapon hand is, which way the weapon points
## and faces, how the body turns, and what the other hand does. A hold is a pose
## for standing, walking, running, being in the air and riding; a swing is a row
## of poses in time. Nothing here knows a bone or a model: the bodies ask for the
## pose of this moment and put their own arms into it, so new characters and new
## weapon models need no new movements.
##
## Directions in the file are the character's own: [right, up, forward].
## Distances for hands are in arm lengths, from the shoulder of that hand.

const FILE := "weapon_moves.json"
const STATES := ["idle", "walk", "run", "air", "ride"]
const COMBO := 0.9                 # seconds after a swing in which the next one of the row follows
static var _cfg := {}
static var _sets := {}             # "family|mirrored" -> {"holds", "swings"} with Pose objects


class Pose:
	var hand := Vector3.ZERO       # fist, from the shoulder, in arm lengths, body axes
	var turn := Quaternion.IDENTITY    # weapon axes (+Z where it points, +X its edge) in body axes
	var elbow := Vector3.DOWN      # where the elbow would rather be
	var twist := 0.0               # body about its own height, radians
	var lean := 0.0                # body forward, radians
	var other := Vector3.ZERO      # fist of the other hand, from its own shoulder
	var other_on := 0.0            # 1 = the other hand goes to `other`
	var step := 0.0                # feet apart, front to back, in leg lengths (+ left foot in front), standing only
	var haft := 0.0                # 1 = the other hand holds the weapon too
	var t := 0.0                   # swings: when, 0..1

	func copy() -> Pose:
		var p := Pose.new()
		p.hand = hand
		p.turn = turn
		p.elbow = elbow
		p.twist = twist
		p.lean = lean
		p.other = other
		p.other_on = other_on
		p.haft = haft
		p.step = step
		p.t = t
		return p

	## Towards another pose.
	func to(b: Pose, k: float) -> Pose:
		var p := Pose.new()
		p.hand = hand.lerp(b.hand, k)
		p.turn = turn.slerp(b.turn, k)
		p.elbow = elbow.lerp(b.elbow, k)
		p.twist = lerpf(twist, b.twist, k)
		p.lean = lerpf(lean, b.lean, k)
		p.other = b.other if other_on < 0.01 else (other if b.other_on < 0.01 else other.lerp(b.other, k))
		p.other_on = lerpf(other_on, b.other_on, k)
		p.haft = lerpf(haft, b.haft, k)
		p.step = lerpf(step, b.step, k)
		return p


# ------------------------------------------------------------------ the file

static func cfg() -> Dictionary:
	if _cfg.is_empty():
		_cfg = GameData._load(FILE)
	return _cfg


## Read the file again (the studio, while somebody is tuning it).
static func reload() -> void:
	_cfg = {}
	_sets = {}


static func kind_of(id: String) -> String:
	var it: Dictionary = GameData.items.get(id.get_slice("#", 0), {})
	var k := str(it.get("class", it.get("held", "")))
	return k if cfg()["kinds"].has(k) else ("" if k == "" else "club")


## Everything about how this item is held: its kind's numbers, and its own over them.
static func hold_of(id: String) -> Dictionary:
	var k := kind_of(id)
	if k == "":
		return {}
	var d: Dictionary = (cfg()["kinds"][k] as Dictionary).duplicate()
	d["kind"] = k
	d.merge(cfg()["items"].get(id.get_slice("#", 0), {}), true)
	return d


static func family(name: String) -> Dictionary:
	return cfg()["families"].get(name, {})


# ------------------------------------------------------------------ fitting a model into the fist

## Lay a model in the fist. In the hand +Z runs out of the thumb side of the
## fist and +X along the knuckles. Models built in code are made that way, in
## metres. A model from the art pipeline (centered, any size, longest side along
## +Z with its business end up front) is brought to the length of its kind and
## held at the point the file gives - or at its own nodes "Grip" and "OffGrip".
## Returns {"off": where the other hand holds on (metres along +Z), "tip": the far end}.
static func mount(id: String, n: Node3D, made_in_code: bool) -> Dictionary:
	var h := hold_of(id)
	var length := float(h.get("length", 0.9))
	var at := float(h.get("hold", 0.12))
	var fit := Transform3D.IDENTITY
	var off := float(h.get("off", 0.0))
	if not made_in_code:
		var turn: Array = h.get("turn", [0, 0, 0])
		fit.basis = Basis.from_euler(Vector3(deg_to_rad(turn[0]), deg_to_rad(turn[1]), deg_to_rad(turn[2])))
		var box := bounds(n, fit)
		var s := length / maxf(box.size.z, 0.001)
		fit = Transform3D(fit.basis.scaled(Vector3.ONE * s), Vector3.ZERO)
		var g := n.find_child("Grip", true, false) as Node3D
		if g:
			fit.origin = -(fit * _inside(g, n))
		else:
			var c := box.get_center() * s
			fit.origin = -Vector3(c.x, c.y, box.position.z * s + length * at)
		var g2 := n.find_child("OffGrip", true, false) as Node3D
		if g2:
			off = (fit * _inside(g2, n)).z
	n.transform = lay(str(h.get("lies", "fist"))) * fit
	return {"off": off, "tip": length * (1.0 - at)}


static func _inside(g: Node3D, root: Node3D) -> Vector3:
	var x := Transform3D.IDENTITY
	var n: Node = g
	while n != root and n is Node3D:
		x = (n as Node3D).transform * x
		n = n.get_parent()
	return x.origin


## How a kind lies in the hand, from the axes it is modeled in.
static func lay(how: String) -> Transform3D:
	match how:
		"bow", "gun":              # modeled pointing +Z with +Y up: points along the knuckles, stands on the fist
			return Transform3D(Basis(Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0)), Vector3.ZERO)
		"claw":                    # strapped over the back of the hand
			return Transform3D(Basis(Vector3(0, 0, 1), Vector3(0, -1, 0), Vector3(1, 0, 0)), Vector3.ZERO)
	return Transform3D.IDENTITY


static func bounds(n: Node3D, x := Transform3D.IDENTITY) -> AABB:
	var out := AABB()
	var first := true
	for m: Node in ([n] + n.find_children("*", "MeshInstance3D", true, false)):
		var mi := m as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var y := Transform3D.IDENTITY
		var q: Node = mi
		while q != n and q is Node3D:
			y = (q as Node3D).transform * y
			q = q.get_parent()
		var b := (x * y) * mi.mesh.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out


# ------------------------------------------------------------------ poses from numbers

## Body axes from the character's [right, up, forward]. The skinned body has its
## right at -X; the classic rig carries its weapon at +X, so it moves mirrored.
static func body(v: Variant, mirrored: bool) -> Vector3:
	return Vector3(float(v[0]) * (1.0 if mirrored else -1.0), float(v[1]), float(v[2]))


## The two sides of an arm of length 1 reaching for `hand`: direction of the
## upper arm and of the forearm.
static func reach(hand: Vector3, elbow: Vector3, upper := 0.47, fore := 0.53) -> Array:
	var d := clampf(hand.length(), absf(upper - fore) + 0.02, (upper + fore) * 0.995)
	var dir := hand.normalized() if hand.length() > 0.001 else Vector3.FORWARD
	var side := elbow - dir * elbow.dot(dir)
	side = side.normalized() if side.length() > 0.001 else dir.cross(Vector3.RIGHT).normalized()
	var along := (upper * upper + d * d - fore * fore) / (2.0 * d)
	var e := dir * along + side * sqrt(maxf(0.0, upper * upper - along * along))
	return [e.normalized(), (dir * d - e).normalized()]


## Weapon axes from where it points and where its edge should face. Without an
## edge the fist decides: knuckles in line with the forearm, as far as they can be.
static func turned(point: Vector3, edge: Vector3) -> Quaternion:
	var z := point.normalized()
	var x := edge - z * edge.dot(z)
	if x.length() < 0.05:
		x = Vector3.DOWN - z * Vector3.DOWN.dot(z)
	if x.length() < 0.05:
		x = Vector3.BACK - z * Vector3.BACK.dot(z)
	x = x.normalized()
	return Basis(x, z.cross(x), z).get_rotation_quaternion()


## Roll a weapon about its own length, no more than needed, until the wrist can
## follow: late in a cut the hand turns over. It keeps pointing where it points.
## Done once for every key pose; done every frame, a blade in line with the arm
## would flip about.
static func ease_wrist(turn: Basis, fore: Vector3, most := 1.45) -> Basis:
	if fore.dot(turn.x) >= cos(most):
		return turn
	var best := fore - turn.z * fore.dot(turn.z)
	var room := best.length()
	if room < 0.05:                    # arm and weapon in one line: any roll is as good
		return turn
	best /= room
	var phi := best.signed_angle_to(turn.x, turn.z)
	var limit := acos(clampf(cos(most) / room, -1.0, 1.0))
	if absf(phi) <= limit:
		return turn
	# close to that line, ease off again, so nothing jumps
	return turn.rotated(turn.z, -signf(phi) * (absf(phi) - limit) * smoothstep(0.05, 0.2, room))


static func pose_from(d: Dictionary, mirrored: bool, knuckles: bool, main_left: bool) -> Pose:
	var p := Pose.new()
	var out := -1.0 if main_left else 1.0
	p.hand = body(d["hand"], mirrored)
	p.elbow = body(d.get("elbow", [0.55 * out, -1.0, -0.35]), mirrored)
	var fore: Vector3 = reach(p.hand, p.elbow)[1]
	var point := body(d["point"], mirrored)
	if knuckles:                   # bows, crossbows, claws: `point` runs along the knuckles, `top` out of the fist
		var top := body(d.get("top", [0, 1, 0]), mirrored)
		p.turn = turned(top - point.normalized() * top.dot(point.normalized()), point)
	else:
		var held := Basis(turned(point, body(d["edge"], mirrored) if d.has("edge") else fore))
		for i in 6:                    # the wrist sits behind the fist, and moves as the hand rolls
			var wrist := p.hand - held.x * 0.126 - held.y * 0.05
			held = ease_wrist(held, reach(wrist, p.elbow)[1])
		p.turn = held.get_rotation_quaternion()
	p.twist = deg_to_rad(float(d.get("twist", 0.0))) * (-1.0 if mirrored else 1.0)
	p.lean = deg_to_rad(float(d.get("lean", 0.0)))
	p.haft = float(d.get("haft", 0.0))
	p.step = float(d.get("step", 0.0)) * (-1.0 if mirrored else 1.0)
	if d.has("other"):
		p.other = body(d["other"], mirrored)
		p.other_on = 1.0
	p.t = float(d.get("t", 0.0))
	return p


## A family's holds and swings as poses, made once.
static func set_of(name: String, mirrored: bool) -> Dictionary:
	var key := "%s|%s" % [name, mirrored]
	if _sets.has(key):
		return _sets[key]
	var f := family(name)
	var knuckles := bool(f.get("knuckles", false))
	var left := str(f.get("main", "right")) == "left"
	var two := float(f.get("haft", 0.0))
	var holds := {}
	for s: String in STATES:
		var d: Dictionary = (f["hold"]["idle"] as Dictionary).duplicate()
		d.merge(f["hold"].get(s, {}), true)
		d["haft"] = d.get("haft", two)
		holds[s] = pose_from(d, mirrored, knuckles, left)
	var swings: Array = []
	for w: String in f.get("swings", []) + ([f["cast"]] if f.has("cast") else []):
		var sw: Dictionary = cfg()["swings"][w]
		var keys: Array = []
		var before := {}
		for k: Dictionary in sw["keys"]:         # a key says only what changes from the one before
			var d := before.duplicate()
			d.merge(k, true)
			before = d.duplicate()
			before.erase("edge")
			d["haft"] = d.get("haft", two)
			keys.append(pose_from(d, mirrored, knuckles, left))
		for i in range(1, keys.size()):          # the short way round, all along
			if (keys[i] as Pose).turn.dot((keys[i - 1] as Pose).turn) < 0.0:
				keys[i].turn = -keys[i].turn
		swings.append({"id": w, "time": float(sw["time"]), "hit": float(sw["hit"]), "legs": str(sw.get("legs", "")), "keys": keys})
	_sets[key] = {"holds": holds, "swings": swings, "row": f.get("swings", []).size()}
	return _sets[key]


## The pose of a swing at u (0..1): from where the hands were, through the keys,
## and back into the hold.
static func at(sw: Dictionary, u: float, from: Pose, back: Pose) -> Pose:
	var ks: Array = sw["keys"]
	var row: Array = [from] + ks + [back]
	var ts: Array = [0.0] + ks.map(func(k: Pose) -> float: return k.t) + [1.0]
	var i := 0
	while i < ts.size() - 2 and u > float(ts[i + 1]):
		i += 1
	var a: Pose = row[i]
	var b: Pose = row[i + 1]
	var t0 := float(ts[i])
	var t1 := maxf(float(ts[i + 1]), t0 + 0.001)
	var k := clampf((u - t0) / (t1 - t0), 0.0, 1.0)
	if i == 0 or i == row.size() - 2:
		k = k * k * (3.0 - 2.0 * k)
	var p := a.to(b, k)
	if i > 0 and i < row.size() - 2:             # through the keys in one sweep, no corners
		var a0: Pose = row[i - 1]
		var b1: Pose = row[i + 2]
		p.hand = a.hand.cubic_interpolate_in_time(b.hand, a0.hand, b1.hand, k, t1 - t0, float(ts[i - 1]) - t0, float(ts[i + 2]) - t0)
		p.turn = a.turn.spherical_cubic_interpolate_in_time(b.turn, a0.turn, b1.turn, k, t1 - t0, float(ts[i - 1]) - t0, float(ts[i + 2]) - t0).normalized()
	return p


# ------------------------------------------------------------------ one body's hands

var id := ""                       # item in hand
var hold := {}                     # hold_of(id)
var fam := ""
var mirrored := false
var off := 0.0                     # where the other hand holds on
var tip := 0.8
var weight := 0.0                  # 0 = the clip's own arms, 1 = this
var now: Pose = null               # what the body should show this frame
var swing_id := ""                 # swing under way ("" = none)
var swing_no := -1                 # its place in the row
var other_busy := false            # a shield or lantern in the other hand: it can't hold on
var _sw := {}
var _u := 0.0
var _dur := 0.4
var _from: Pose = null
var _since := 99.0
var _hold: Pose = null
var _step := 0.0                   # gait, for the sway
var _yaw := INF
var _drag := 0.0


func take(item: String) -> void:
	id = item
	hold = hold_of(item) if item != "" else {}
	fam = str(hold.get("moves", ""))
	_sw = {}
	swing_id = ""
	swing_no = -1
	now = null
	_hold = null
	if family(fam).is_empty():
		fam = ""


func ready_() -> bool:
	return fam != ""


func main_left() -> bool:
	return str(family(fam).get("main", "right")) == "left"


## Start the next swing of the row, or a particular one. `within` = seconds
## until the next blow is allowed: a fast weapon swings faster. Returns seconds.
func swing(within := 0.0, which := -1) -> float:
	if fam == "":
		return 0.0
	var s := set_of(fam, mirrored)
	if int(s["row"]) == 0:
		return 0.0
	swing_no = which if which >= 0 else (swing_no + 1 if _since < COMBO else 0)
	swing_no = swing_no % int(s["row"])
	return _begin(s["swings"][swing_no], within)


## The family's own way to cast (staffs); 0 = it has none.
func cast() -> float:
	var s := set_of(fam, mirrored) if fam != "" else {}
	if s.is_empty() or (s["swings"] as Array).size() <= int(s["row"]):
		return 0.0
	return _begin(s["swings"][-1], 0.0)


func _begin(sw: Dictionary, within: float) -> float:
	_sw = sw
	swing_id = sw["id"]
	_dur = float(sw["time"])
	if within > 0.0:
		_dur = clampf(within * 0.94, 0.2, _dur)
	_u = 0.0
	_from = now.copy() if now else set_of(fam, mirrored)["holds"]["idle"].copy()
	if _from.turn.dot((_sw["keys"][0] as Pose).turn) < 0.0:
		_from.turn = -_from.turn
	return _dur


## Seconds until the swing under way lands (0 = it has, or there is none).
func until_hit() -> float:
	return maxf(0.0, (float(_sw["hit"]) - _u) * _dur) if swing_id != "" else 0.0


## The blow of the swing under way lands in `left` seconds, whatever the frames
## did in between. Never backwards, and never by more than a hand's breadth.
func keep_time(left: float) -> void:
	if swing_id == "" or _u >= float(_sw["hit"]):
		return
	var due := float(_sw["hit"]) - maxf(left, 0.0) / maxf(_dur, 0.05)
	_u = clampf(due, _u, _u + 0.12)


## Seconds from the start of the next swing to its landing, at an easy pace.
func next_hit() -> float:
	var s := set_of(fam, mirrored) if fam != "" else {}
	if s.is_empty() or int(s["row"]) == 0:
		return 0.0
	var sw: Dictionary = s["swings"][(swing_no + 1 if _since < COMBO else 0) % int(s["row"])]
	return float(sw["time"]) * float(sw["hit"])


## Break off: the hands go back to the hold from wherever they are.
func stop() -> void:
	if swing_id != "":
		swing_id = ""
		_hold = now.copy() if now else null
		if _hold:
			_hold.step = 0.0


func legs() -> String:
	return str(_sw.get("legs", "")) if swing_id != "" else ""


## One frame. speed = over the ground; yaw = the way the body faces.
func update(dt: float, speed: float, state: String, yaw: float, shown := true) -> void:
	weight = move_toward(weight, 1.0 if shown and fam != "" else 0.0, dt * 7.0)
	if fam == "":
		return
	var h: Dictionary = set_of(fam, mirrored)["holds"]
	var want: Pose
	if state in ["air", "ride"]:
		want = h[state]
	else:                              # the faster, the further it lies down
		want = (h["idle"] as Pose).to(h["walk"], clampf(speed / 3.2, 0.0, 1.0)).to(h["run"], smoothstep(3.6, 9.0, speed))
	_hold = want.copy() if _hold == null else _hold.to(want, 1.0 - exp(-dt * 9.0))
	var p := _hold.copy()
	# it has weight: it bobs with the steps and trails behind a turn
	_step = fmod(_step + dt * TAU * speed / 2.4, TAU * 8.0)
	var go := clampf(speed / 9.0, 0.0, 1.0) * float(state != "ride")
	p.hand += Vector3(0.0, sin(_step * 2.0) * 0.035, sin(_step) * 0.07) * go
	var spun := wrapf(yaw - _yaw, -PI, PI) / maxf(dt, 0.001) if _yaw != INF else 0.0
	_yaw = yaw
	_drag = lerpf(_drag, clampf(-spun * 0.045, -0.4, 0.4), 1.0 - exp(-dt * 10.0))
	p.turn = Quaternion(Vector3.UP, _drag) * Quaternion(Vector3.RIGHT, sin(_step * 2.0) * 0.05 * go) * p.turn
	if swing_id != "":
		_u += dt / maxf(_dur, 0.05)
		if _u >= 1.0:
			swing_id = ""
			_since = 0.0
		else:
			p = at(_sw, _u, _from, p)
	else:
		_since += dt
	if other_busy:
		p.haft = 0.0
		if family(fam).get("other_free", true):
			p.other_on = 0.0
	now = p


## Put a swing at a point of its course (tests, the studio).
func freeze(which: int, u: float) -> void:
	swing(0.0, which)
	_from = set_of(fam, mirrored)["holds"]["idle"].copy()
	if _from.turn.dot((_sw["keys"][0] as Pose).turn) < 0.0:
		_from.turn = -_from.turn
	now = at(_sw, u, _from, set_of(fam, mirrored)["holds"]["idle"])
	weight = 1.0
