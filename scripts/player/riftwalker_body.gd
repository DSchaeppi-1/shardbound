extends Node3D
## Articulated procedural Riftwalker: hips, spine, hooded head, two-segment
## arms and legs, a cape and the equipped tool in the right hand. Built from
## primitive meshes (no imported assets) and animated procedurally:
## idle breathing, walk/run gait (stride from ground speed), jump/fall tuck,
## landing squash, attack slash, spell cast and a riding seat.
## Faces +Z (the player turns `model.rotation.y = atan2(dir.x, dir.z)`).

const HIP_Y := 0.95
const ATTACK_TIME := 0.35
const CAST_TIME := 0.45
const STRIDE := 2.4          # metres per full gait cycle
const RUN_SPEED := 10.5

var hips: Node3D
var spine: Node3D
var head: Node3D
var cape: Node3D
var leg_l: Node3D
var leg_r: Node3D
var knee_l: Node3D
var knee_r: Node3D
var arm_l: Node3D
var arm_r: Node3D
var elbow_l: Node3D
var elbow_r: Node3D
var grip: Node3D
var held_id := "-"            # item id of the tool mesh in the hand ("" = fists)

var gait_phase := 0.0
var pose := "idle"            # idle / walk / run / air / attack / cast / ride
var attack_t := 0.0
var cast_t := 0.0
var land_t := 0.0
var riding := false
var _breath := 0.0
var _mats: Dictionary = {}


## Build the rig in the given cloak colour.
func build(cloak_color: Color) -> void:
	build_mats(cloak_color)
	_build_rig()


## The materials outfits and tools are painted with (the skinned body needs only these).
func build_mats(cloak_color: Color) -> void:
	_mats["cloak"] = _mat(cloak_color.darkened(0.18))
	_mats["trim"] = _mat(cloak_color.darkened(0.55).lerp(Color(0.2, 0.18, 0.16), 0.35))
	_mats["tunic"] = _mat(Color(0.68, 0.62, 0.52).lerp(cloak_color, 0.15))
	_mats["skin"] = _mat(Color(0.85, 0.7, 0.58))
	_mats["leather"] = _mat(Color(0.28, 0.2, 0.14))
	_mats["metal"] = _mat(Color(0.62, 0.64, 0.68), 0.7, 0.35)
	var SD := preload("res://scripts/fx/surface_detail.gd")
	SD.apply(_mats["cloak"], "fabric", 6.0)
	SD.apply(_mats["trim"], "fabric", 6.0)
	SD.apply(_mats["tunic"], "fabric", 7.0)
	SD.apply(_mats["skin"], "skin", 4.0)
	SD.apply(_mats["leather"], "leather", 4.0)
	_mats["wood"] = _mat(Color(0.45, 0.31, 0.18))
	var glow := _mat(cloak_color.lightened(0.3))
	glow.emission_enabled = true
	glow.emission = cloak_color.lightened(0.2)
	glow.emission_energy_multiplier = 2.0
	_mats["glow"] = glow

	var eye := _mat(Color(0.05, 0.04, 0.04), 0.0, 0.1)
	_mats["eye"] = eye
	_mats["brow"] = _mat(Color(0.16, 0.1, 0.07))
	_mats["lip"] = _mat(Color(0.42, 0.2, 0.18), 0.0, 0.6)


func _build_rig() -> void:
	hips = _joint(self, Vector3(0, HIP_Y, 0), "Hips")
	_part(hips, _box(Vector3(0.34, 0.16, 0.21)), "leather", Vector3(0, 0.02, 0))
	# Tunic skirt around the hips (flared) with a darker hem.
	_part(hips, _cyl(0.19, 0.28, 0.38), "tunic", Vector3(0, -0.12, 0))
	_part(hips, _cyl(0.28, 0.29, 0.05), "trim", Vector3(0, -0.3, 0))

	spine = _joint(hips, Vector3(0, 0.08, 0), "Spine")
	_part(spine, _cyl(0.2, 0.17, 0.28), "tunic", Vector3(0, 0.14, 0))                  # waist
	var chest := _part(spine, _capsule(0.2, 0.42), "tunic", Vector3(0, 0.4, 0.0))       # chest, broader at the shoulders
	chest.scale = Vector3(1.25, 1.0, 0.92)
	_part(spine, _box(Vector3(0.42, 0.075, 0.27)), "leather", Vector3(0, 0.03, 0))      # belt
	_part(spine, _box(Vector3(0.09, 0.07, 0.03)), "metal", Vector3(0, 0.03, 0.14))      # buckle
	_part(spine, _box(Vector3(0.12, 0.13, 0.08)), "leather", Vector3(0.17, -0.02, 0.1)) # pouch
	var strap := _part(spine, _box(Vector3(0.06, 0.62, 0.02)), "leather", Vector3(0, 0.34, 0.185))
	strap.rotation.z = 0.62                                                             # cross-body strap
	var strap_b := _part(spine, _box(Vector3(0.06, 0.62, 0.02)), "leather", Vector3(0, 0.34, -0.17))
	strap_b.rotation.z = -0.62
	_part(spine, _sphere(0.05), "glow", Vector3(-0.08, 0.44, 0.2))                     # rift spark sigil on the strap
	_part(spine, _box(Vector3(0.52, 0.09, 0.28)), "cloak", Vector3(0, 0.6, 0))           # mantle

	head = _joint(spine, Vector3(0, 0.68, 0), "Head")
	_part(head, _cyl(0.055, 0.065, 0.1), "skin", Vector3(0, 0.02, 0))                   # neck
	var face := _part(head, _sphere(0.13), "skin", Vector3(0, 0.17, 0.03))
	face.scale = Vector3(0.95, 1.08, 1.0)
	eyes.clear()
	brows.clear()
	for ex in [-0.045, 0.045]:
		var e := _part(head, _sphere(0.018), "eye", Vector3(ex, 0.19, 0.145))
		eyes.append(e)
		var b := _joint(head, Vector3(ex, 0.218, 0.142), "Brow")
		_part(b, _box(Vector3(0.042, 0.009, 0.012)), "brow", Vector3.ZERO)
		brows.append(b)
	mouth = _part(head, _box(Vector3(0.05, 0.008, 0.012)), "lip", Vector3(0, 0.115, 0.142))
	var hood := _part(head, _sphere(0.165), "cloak", Vector3(0, 0.21, -0.05))           # hood shell (open face)
	hood.scale = Vector3(1.0, 1.05, 1.0)
	var tip := _part(head, _cone(0.09, 0.22), "cloak", Vector3(0, 0.3, -0.16))         # hood point falling back
	tip.rotation.x = -2.2
	_part(head, _box(Vector3(0.24, 0.04, 0.06)), "trim", Vector3(0, 0.3, 0.1))          # hood brim
	for hx in [-0.13, 0.13]:
		_part(head, _box(Vector3(0.04, 0.22, 0.1)), "cloak", Vector3(hx, 0.17, 0.06))   # hood sides frame the face

	cape = _joint(spine, Vector3(0, 0.6, -0.15), "Cape")
	_part(cape, _box(Vector3(0.5, 0.55, 0.03)), "cloak", Vector3(0, -0.27, 0))
	var cape_low := _joint(cape, Vector3(0, -0.53, 0), "CapeLow")
	_part(cape_low, _box(Vector3(0.54, 0.5, 0.03)), "cloak", Vector3(0, -0.24, 0))
	_part(cape_low, _box(Vector3(0.55, 0.05, 0.035)), "trim", Vector3(0, -0.48, 0))     # hem
	cape.set_meta("low", cape_low)

	for side in [-1, 1]:
		var hip := _joint(hips, Vector3(0.11 * side, -0.04, 0), "Leg")
		_part(hip, _capsule(0.08, 0.46), "leather", Vector3(0, -0.22, 0))
		var knee := _joint(hip, Vector3(0, -0.44, 0), "Knee")
		_part(knee, _sphere(0.072), "trim", Vector3(0, 0.0, 0.03))                      # knee pad
		_part(knee, _cyl(0.075, 0.068, 0.3), "leather", Vector3(0, -0.28, 0))              # tall boot shaft
		_part(knee, _cyl(0.085, 0.085, 0.05), "leather", Vector3(0, -0.12, 0))          # boot cuff
		_part(knee, _capsule(0.06, 0.2), "leather", Vector3(0, -0.08, 0))
		var boot := _part(knee, _box(Vector3(0.12, 0.09, 0.24)), "leather", Vector3(0, -0.43, 0.05))
		boot.rotation.x = 0.05
		var sh := _joint(spine, Vector3(0.27 * side, 0.52, 0), "Arm")
		var pd := _part(sh, _sphere(0.095), "cloak", Vector3(0.01 * side, 0.02, 0))       # shoulder plate
		pd.scale = Vector3(1.1, 0.75, 1.1)
		_part(sh, _capsule(0.058, 0.32), "tunic", Vector3(0, -0.15, 0))
		var el := _joint(sh, Vector3(0, -0.3, 0), "Elbow")
		_part(el, _capsule(0.05, 0.26), "skin", Vector3(0, -0.12, 0))
		_part(el, _cyl(0.062, 0.056, 0.13), "leather", Vector3(0, -0.16, 0))            # bracer
		var hand := _part(el, _box(Vector3(0.075, 0.1, 0.085)), "leather", Vector3(0, -0.3, 0.01))   # glove
		hand.rotation.x = 0.15
		if side < 0:
			leg_l = hip
			knee_l = knee
			arm_l = sh
			elbow_l = el
		else:
			leg_r = hip
			knee_r = knee
			arm_r = sh
			elbow_r = el
	grip = _joint(elbow_r, Vector3(0, -0.3, 0.02), "Grip")


## Show the equipped tool (items.json "held": pick / hatchet / club / spear /
## crossbow / blade) in the right hand. "" = fists.
func set_held(item_id: String) -> void:
	if item_id == held_id or grip == null:
		return
	held_id = item_id
	for c in grip.get_children():
		c.queue_free()
	moves.take(item_id)
	_armed()
	if item_id == "":
		return
	var n: Node3D = Armory.node(item_id)          # scripts/items/armory.gd
	if n:
		var how: Dictionary = Moves.mount(item_id, n, not Armory.has_model(item_id))
		moves.off = float(how["off"])
		moves.tip = float(how["tip"])
		grip.add_child(n)


const Armory := preload("res://scripts/items/armory.gd")
const Moves := preload("res://scripts/player/weapon_moves.gd")
var moves: Moves = _hands()          # how the thing in hand is held and swung


## The classic rig has its weapon arm at +X, so it moves in mirror image.
func _hands() -> Moves:
	var m := Moves.new()
	m.mirrored = true
	return m


## Something was taken in hand or put away.
func _armed() -> void:
	pass


## Where the tip of the weapon is in the world (trails, tests).
func tip_at() -> Vector3:
	var out: Vector3 = Moves.lay(str(moves.hold.get("lies", "fist"))) * Vector3(0, 0, moves.tip)
	return grip.global_transform * out


## The classic rig's arms, after its own gait: shoulder and elbow are plain
## joints with the limb along their -Y.
func _pose_rig(k: float) -> void:
	var p: Moves.Pose = moves.now
	if p == null or k <= 0.0:
		return
	spine.rotation.y = lerp_angle(spine.rotation.y, p.twist, k)
	spine.rotation.x = lerpf(spine.rotation.x, spine.rotation.x + p.lean, k)
	if pose == "attack" and absf(p.step) > 0.01 and leg_l.rotation.length() < 0.6:
		leg_l.rotation.x = lerpf(leg_l.rotation.x, p.step * 0.9, k)
		leg_r.rotation.x = lerpf(leg_r.rotation.x, -p.step * 0.9, k)
	var here := global_transform.basis.orthonormalized()
	var left := moves.main_left()
	var arm: Node3D = arm_l if left else arm_r
	var elbow: Node3D = elbow_l if left else elbow_r
	var fist := _reach_rig(arm, elbow, p.hand * 0.62, p.elbow, here, k)
	var turn := here * Basis(p.turn)
	grip.global_transform = Transform3D(turn, fist)
	var hold_on := p.haft * float(absf(moves.off) > 0.01)
	if hold_on > 0.05 or p.other_on > 0.05:
		var a2: Node3D = arm_r if left else arm_l
		var e2: Node3D = elbow_r if left else elbow_l
		var want: Vector3 = p.other * 0.62
		if hold_on > 0.05:
			want = here.inverse() * (fist + turn * (Moves.lay(str(moves.hold.get("lies", "fist"))).basis.z) * moves.off - a2.global_position)
		_reach_rig(a2, e2, want, Vector3(-p.elbow.x, p.elbow.y, p.elbow.z), here, k * maxf(hold_on, p.other_on))


func _reach_rig(arm: Node3D, elbow: Node3D, want: Vector3, bend: Vector3, here: Basis, k: float) -> Vector3:
	var r := Moves.reach(want / 0.6, bend, 0.5, 0.5)
	var q := (here * _limb(r[0], bend)).get_rotation_quaternion()
	arm.global_basis = Basis(arm.global_basis.orthonormalized().get_rotation_quaternion().slerp(q, k))
	q = (here * _limb(r[1], bend)).get_rotation_quaternion()
	elbow.global_basis = Basis(elbow.global_basis.orthonormalized().get_rotation_quaternion().slerp(q, k))
	return elbow.global_position - elbow.global_basis.y.normalized() * 0.3


static func _limb(dir: Vector3, bend: Vector3) -> Basis:
	var y := -dir
	var z := -(bend - dir * bend.dot(dir))
	z = z.normalized() if z.length() > 0.01 else y.cross(Vector3.RIGHT).normalized()
	return Basis(y.cross(z), y, z)


var hurt_t := 0.0
# Face: eyes blink every few seconds; brows + mouth carry an expression
# ("calm" / "focus" on attack + cast / "pain" when hurt).
var eyes: Array = []
var brows: Array = []
var mouth: MeshInstance3D
var expression := "calm"
var blink_count := 0
var _blink_in := 2.5
var _blink_t := 0.0
var roll_t := 0.0
const ROLL_TIME := 0.45


# ------------------------------------------------------------------ guild outfits (M19)

var outfit_parts := 0          # kit parts added by dress() (tests)


## Re-colour the rig in a guild's outfit (data/outfits.json) and add its kit:
## small code-built parts that follow the guild's shape rule. Call after build().
func dress(outfit: Dictionary) -> void:
	if outfit.is_empty() or spine == null:
		return
	var hexc := func(k: String, fb: Color) -> Color: return Color.html(str(outfit[k])) if outfit.has(k) else fb
	(_mats["cloak"] as StandardMaterial3D).albedo_color = hexc.call("cloak", Color.GRAY)
	(_mats["trim"] as StandardMaterial3D).albedo_color = hexc.call("trim", Color.DIM_GRAY)
	(_mats["tunic"] as StandardMaterial3D).albedo_color = hexc.call("trim", Color.GRAY).lerp(Color(0.68, 0.62, 0.52), 0.55)
	(_mats["metal"] as StandardMaterial3D).albedo_color = hexc.call("metal", Color(0.62, 0.64, 0.68))
	var g: StandardMaterial3D = _mats["glow"]
	g.albedo_color = hexc.call("glow", Color.WHITE)
	g.emission = g.albedo_color
	for k in outfit.get("kit", []):
		_kit(str(k))


# ------------------------------------------------------------------ gear on the classic rig

const WearLooks := preload("res://scripts/player/wardrobe.gd")
var worn: Dictionary = {}            # slot -> item id shown
var _worn_nodes: Dictionary = {}     # slot -> [Node]


## Shows what is worn ({slot: item id}) as plates and cloth over the rig's own
## clothes, in the colors of the set (data/armor_looks.json).
func wear(gear: Dictionary) -> void:
	if spine == null:
		return
	for slot: String in ["head", "chest", "legs", "hands", "feet", "neck", "offhand"]:
		var id := str(gear.get(slot, ""))
		if worn.get(slot, "") == id:
			continue
		worn[slot] = id
		for n: Node in _worn_nodes.get(slot, []):
			n.queue_free()
		_worn_nodes[slot] = _plates(slot, id) if id != "" else []
	for c in head.get_children():        # the hood comes off for a helmet
		if c is MeshInstance3D and (c as MeshInstance3D).material_override in [_mats["cloak"], _mats["trim"]]:
			c.visible = worn.get("head", "") == ""


func _plates(slot: String, id: String) -> Array:
	var it: Dictionary = GameData.items.get(id, {})
	var out: Array = []
	if slot == "offhand":
		var n: Node3D = Armory.node(id)
		if n == null:
			return out
		elbow_l.add_child(n)
		if str(it.get("held", "")) in ["shield_round", "shield_tall", "cogshield", "buckler"]:
			n.transform = Transform3D(Basis(Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, -1, 0)), Vector3(-0.09, -0.16, 0))
		else:
			n.position = Vector3(0, -0.32, 0.06)
		return [n]
	var look: Dictionary = WearLooks.look_of(str(it.get("set", "")))
	if slot == "neck":
		var c: Array = it.get("icon_color", [1.0, 0.85, 0.4])
		look = {"base": "#c9a24a", "metal": 0.8, "rough": 0.3, "glow": Color(c[0], c[1], c[2]).to_html(false)}
	var base: Material = WearLooks.hard(look, "base")
	var trim: Material = WearLooks.hard(look, "trim")
	var glow: Material = WearLooks.hard(look, "glow") if look.has("glow") else trim
	var put := func(on: Node3D, m: Mesh, mat: Material, at: Vector3, scl := Vector3.ONE, rot := Vector3.ZERO) -> void:
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.material_override = mat
		mi.position = at
		mi.rotation = rot
		mi.scale = scl
		on.add_child(mi)
		out.append(mi)
	var parts: Array = (look.get("parts", {}) as Dictionary).get(slot, [])
	match slot:
		"head":
			if parts.has("band") or parts.is_empty():
				put.call(head, WearLooks.torus(0.13, 0.15), base, Vector3(0, 0.24, 0.02))
			else:
				put.call(head, WearLooks.dome(0.165), base, Vector3(0, 0.2, 0.0), Vector3(1, 1.05, 1.1))
				put.call(head, WearLooks.torus(0.15, 0.178), trim, Vector3(0, 0.205, 0.0), Vector3(1, 1, 1.1))
			if parts.has("helm") or parts.has("hood"):
				for sx: float in [-1.0, 1.0]:
					put.call(head, _box(Vector3(0.02, 0.2, 0.16)), base, Vector3(sx * 0.145, 0.12, 0.0))
				put.call(head, _box(Vector3(0.28, 0.2, 0.02)), base, Vector3(0, 0.12, -0.14))
			if parts.has("horns") or parts.has("antlers") or parts.has("ears") or parts.has("wings"):
				for sx: float in [-1.0, 1.0]:
					put.call(head, _cone(0.03, 0.2), trim, Vector3(sx * 0.18, 0.36, 0), Vector3.ONE, Vector3(0, 0, -sx * 0.5))
			if parts.has("crown") or parts.has("flames") or parts.has("crest"):
				for k in 5:
					put.call(head, _cone(0.018, 0.12), glow, Vector3((k - 2) * 0.05, 0.39 - absf(k - 2.0) * 0.02, 0.02))
			if parts.has("goggles") or parts.has("visor"):
				put.call(head, _box(Vector3(0.22, 0.045, 0.02)), glow, Vector3(0, 0.26 if parts.has("goggles") else 0.19, 0.17))
		"chest":
			put.call(spine, _capsule(0.215, 0.46), base, Vector3(0, 0.38, 0), Vector3(1.26, 1.0, 0.96))
			put.call(spine, _cyl(0.225, 0.21, 0.1), trim, Vector3(0, 0.08, 0), Vector3(1.0, 1, 0.92))
			for a: Node3D in [arm_l, arm_r]:
				put.call(a, _capsule(0.07, 0.3), base, Vector3(0, -0.12, 0))
				put.call(a, WearLooks.dome(0.125), trim if not parts.has("pauldrons") else base, Vector3(0, 0.02, 0), Vector3(1.05, 0.8, 1.05))
			if look.has("glow"):
				put.call(spine, _sphere(0.045), glow, Vector3(0, 0.44, 0.2))
			if parts.has("spikes") or parts.has("crystals"):
				for a: Node3D in [arm_l, arm_r]:
					for k in 3:
						put.call(a, _cone(0.022, 0.13), glow if parts.has("crystals") else trim, Vector3(0, 0.13, (k - 1) * 0.06), Vector3.ONE, Vector3((k - 1) * 0.4, 0, 0))
			if parts.has("skirt") or parts.has("tassets"):
				put.call(hips, _cyl(0.22, 0.34 if parts.has("skirt") else 0.3, 0.55 if parts.has("skirt") else 0.3), base, Vector3(0, -0.2 if parts.has("skirt") else -0.12, 0))
		"legs":
			for l: Node3D in [leg_l, leg_r]:
				put.call(l, _capsule(0.092, 0.48), base, Vector3(0, -0.22, 0))
			for l: Node3D in [knee_l, knee_r]:
				put.call(l, _sphere(0.085), trim if not parts.has("knees") else base, Vector3(0, 0, 0.03))
				put.call(l, _cyl(0.088, 0.082, 0.2), base, Vector3(0, -0.12, 0))
		"feet":
			for l: Node3D in [knee_l, knee_r]:
				put.call(l, _cyl(0.09, 0.08, 0.2), base, Vector3(0, -0.32, 0))
				put.call(l, _cyl(0.098, 0.098, 0.03), trim, Vector3(0, -0.22, 0))
				put.call(l, _box(Vector3(0.14, 0.11, 0.27)), base, Vector3(0, -0.43, 0.05))
		"hands":
			for e: Node3D in [elbow_l, elbow_r]:
				put.call(e, _box(Vector3(0.09, 0.115, 0.1)), base, Vector3(0, -0.3, 0.01))
				put.call(e, _cyl(0.072, 0.064, 0.12), base, Vector3(0, -0.2, 0))
				put.call(e, WearLooks.torus(0.06, 0.08), trim, Vector3(0, -0.14, 0))
		"neck":
			put.call(spine, WearLooks.torus(0.13, 0.14), base, Vector3(0, 0.58, 0.05), Vector3.ONE, Vector3(0.7, 0, 0))
			put.call(spine, _sphere(0.032), glow, Vector3(0, 0.49, 0.19))
	return out


func _kit(k: String) -> void:
	var sh := 0.27     # shoulder half-width
	match k:
		"high_collar":
			_kp(spine, _cyl(0.16, 0.13, 0.16), "trim", Vector3(0, 0.71, -0.03))
		"plumb_weight":
			_kp(spine, _cyl(0.006, 0.006, 0.22), "metal", Vector3(0, 0.5, 0.2))
			_kp(spine, _cone(0.035, 0.08), "metal", Vector3(0, 0.36, 0.2), Vector3(PI, 0, 0))
		"shoulder_horns":
			# Thornwild: one pair of curved horns rising from the shoulders, tips almost meeting.
			for sx: float in [-1.0, 1.0]:
				var at := Vector3(sx * (sh - 0.02), 0.68, -0.02)
				for i in range(1, 6):
					var t := float(i) / 5.0
					var nxt := Vector3(sx * lerpf(sh - 0.02, 0.06, pow(t, 0.8)), 0.68 + sin(t * PI * 0.55) * 0.42, -0.02 + t * 0.1)
					_kp_seg(spine, at, nxt, lerpf(0.045, 0.012, t), "metal")
					at = nxt
		"rope_harness":
			# Skyforge: two tarred ropes crossed over the chest, a belt.
			_kp_seg(spine, Vector3(-0.2, 0.64, 0.17), Vector3(0.18, 0.12, 0.2), 0.018, "trim")
			_kp_seg(spine, Vector3(0.2, 0.64, 0.17), Vector3(-0.18, 0.12, 0.2), 0.018, "trim")
			_kp(spine, _torus(0.2, 0.225), "trim", Vector3(0, 0.1, 0.01))
		"counterweight":
			# ...and the small iron counterweight on a rope at the hip, machine tags beside it.
			_kp_seg(spine, Vector3(0.2, 0.1, 0.12), Vector3(0.22, -0.12, 0.13), 0.008, "trim")
			_kp(spine, _box(Vector3(0.06, 0.08, 0.05)), "metal", Vector3(0.22, -0.16, 0.13))
			for i in 3:
				_kp(spine, _box(Vector3(0.03, 0.045, 0.005)), "metal", Vector3(-0.16 + i * 0.035, 0.03 - i * 0.012, 0.21), Vector3(0, 0, 0.2 * (i - 1)))
		"knot_belt":
			# Gilded Tally: a cord belt knotted once for each open debt.
			_kp(spine, _torus(0.2, 0.22), "metal", Vector3(0, 0.1, 0.01))
			for i in 4:
				var x := -0.09 + i * 0.06
				_kp_seg(spine, Vector3(x, 0.09, 0.21), Vector3(x + 0.01, -0.07 - i * 0.02, 0.22), 0.007, "metal")
				_kp(spine, _sphere(0.014), "trim", Vector3(x + 0.005, -0.01 - i * 0.01, 0.22))
		"wax_seal":
			_kp(spine, _cyl(0.05, 0.05, 0.015), "glow", Vector3(0, 0.44, 0.205), Vector3(PI / 2, 0, 0))
			_kp(spine, _cyl(0.03, 0.03, 0.02), "trim", Vector3(0, 0.44, 0.215), Vector3(PI / 2, 0, 0))
		"throat_wrap":
			# Cinderhorde: felt wound round the throat...
			for i in 3:
				_kp(spine, _torus(0.07, 0.105), "trim", Vector3(0, 0.66 + i * 0.035, 0.0))
		"back_horn":
			# ...and a flared horn slung across the back, bell over the shoulder.
			var a := Vector3(-0.14, 0.18, -0.2)
			var b := Vector3(0.16, 0.66, -0.2)
			_kp_seg(spine, a, a.lerp(b, 0.6), 0.025, "metal")
			var bell := _kp(spine, _cyl(0.11, 0.03, 0.18), "metal", a.lerp(b, 0.82))
			bell.basis = _up_to(b - a)
			_kp(spine, _cyl(0.1, 0.1, 0.01), "glow", b + (b - a).normalized() * 0.01).basis = bell.basis
		"hair_rods":
			# Stormroot: copper rods in the hair that fork, and fork again.
			for sx: float in [-1.0, 1.0]:
				var root := Vector3(sx * 0.07, 0.3, -0.06)
				var mid := root + Vector3(sx * 0.04, 0.12, -0.03)
				_kp_seg(head, root, mid, 0.008, "metal")
				for f: float in [-1.0, 1.0]:
					var tip := mid + Vector3(sx * 0.02 + f * 0.025, 0.06, -0.01)
					_kp_seg(head, mid, tip, 0.006, "metal")
					_kp(head, _sphere(0.008), "glow", tip)
		"split_sash":
			# White rope over one shoulder that splits in two at the waist.
			var top := Vector3(-0.2, 0.64, 0.18)
			var fork := Vector3(0.06, 0.28, 0.21)
			_kp_seg(spine, top, fork, 0.02, "cloak")
			_kp_seg(spine, fork, Vector3(0.2, 0.06, 0.19), 0.016, "cloak")
			_kp_seg(spine, fork, Vector3(0.02, 0.02, 0.21), 0.016, "cloak")
		"reed_hat":
			# Rotbloom: a broad reed hat, its underside layered like gills.
			_kp(head, _cyl(0.05, 0.34, 0.1), "trim", Vector3(0, 0.38, 0))
			for i in 3:
				_kp(head, _cyl(0.3 - i * 0.06, 0.3 - i * 0.06, 0.012), "cloak", Vector3(0, 0.325 - i * 0.008, 0))
		"sewn_sleeve":
			# Veilmind: the left sleeve sewn shut over a hand they no longer remember losing.
			var arm: Node3D = elbow_l if elbow_l else arm_l
			if arm:
				_kp(arm, _capsule(0.06, 0.34), "cloak", Vector3(0, -0.3, 0.0))
				_kp(arm, _sphere(0.062), "cloak", Vector3(0, -0.46, 0.0))
				_kp(arm, _box(Vector3(0.008, 0.012, 0.11)), "metal", Vector3(0, -0.5, 0.0))
		"blanket_cloak":
			# Verdant Wardens: an undyed blanket over the shoulders, rolled at the neck.
			_kp(spine, _capsule(0.05, 0.56), "trim", Vector3(0, 0.66, -0.06), Vector3(0, 0, PI / 2))
			_kp(spine, _box(Vector3(0.52, 0.62, 0.04)), "trim", Vector3(0, 0.36, -0.19), Vector3(-0.08, 0, 0))
			for sx: float in [-1.0, 1.0]:
				_kp(spine, _box(Vector3(0.12, 0.44, 0.035)), "trim", Vector3(sx * 0.22, 0.44, 0.05), Vector3(0, 0, sx * 0.08))
		"bell_crook":
			# ...and a shepherd's crook across the back, hung with silver bells.
			var c0 := Vector3(-0.22, -0.1, -0.24)
			var c1 := Vector3(0.24, 0.95, -0.24)
			_kp_seg(spine, c0, c1, 0.014, "cloak")
			var hook := _kp(spine, _torus(0.05, 0.065), "cloak", c1 + Vector3(-0.05, 0.03, 0))
			hook.rotation = Vector3(0, PI / 2, 0)
			for i in 2:
				var bp := c1.lerp(c0, 0.12 + i * 0.08) + Vector3(0, -0.05, 0.02)
				_kp(spine, _cyl(0.004, 0.022, 0.035), "metal", bp)
		"quilted_collar":
			# Quickgene: a round quilted collar.
			_kp(spine, _torus(0.1, 0.19), "trim", Vector3(0, 0.66, 0))
			for i in 8:
				var aq := TAU * i / 8.0
				_kp(spine, _sphere(0.035), "trim", Vector3(sin(aq) * 0.145, 0.67, cos(aq) * 0.145))
		"half_mask":
			_kp(head, _box(Vector3(0.2, 0.07, 0.04)), "trim", Vector3(0, 0.13, 0.15))
		"fungal_caps":
			for sx in [-1.0, 1.0]:
				var c := _kp(spine, _sphere(0.1), "trim", Vector3(sx * sh, 0.66, 0))
				c.scale = Vector3(1.0, 0.35, 1.0)
				_kp(spine, _sphere(0.02), "glow", Vector3(sx * (sh - 0.04), 0.69, 0.06))
		"vial_pack":
			for i in 3:
				_kp(spine, _capsule(0.022, 0.09), "glow", Vector3(-0.12 + i * 0.06, 0.03, 0.15))


## A round bar from a to b (horns, ropes, rods).
func _kp_seg(parent: Node3D, a: Vector3, b: Vector3, r: float, mat: String) -> MeshInstance3D:
	var m := _kp(parent, _cyl(r, r, maxf(a.distance_to(b), 0.001)), mat, (a + b) * 0.5)
	if a.distance_to(b) > 0.0001:
		m.basis = _up_to(b - a)
	return m


## A rotation taking +Y onto `dir` (safe for straight down).
static func _up_to(dir: Vector3) -> Basis:
	var d := dir.normalized()
	if d.dot(Vector3.UP) < -0.9999:
		return Basis(Vector3.RIGHT, PI)
	if d.dot(Vector3.UP) > 0.9999:
		return Basis()
	var axis := Vector3.UP.cross(d).normalized()
	return Basis(axis, acos(clampf(Vector3.UP.dot(d), -1.0, 1.0)))


static func _torus(inner: float, outer: float) -> TorusMesh:
	var t := TorusMesh.new()
	t.inner_radius = inner
	t.outer_radius = outer
	t.rings = 20
	t.ring_segments = 8
	return t


func _kp(parent: Node3D, mesh: Mesh, mat: String, at: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	outfit_parts += 1
	return _part(parent, mesh, mat, at, rot)


## Hit recoil: torso snaps back, arms fly out. strength 0..1.
func hurt(strength: float) -> void:
	hurt_t = clampf(strength, 0.3, 1.0) * 0.35


## Forward roll (dodge).
func roll() -> void:
	roll_t = ROLL_TIME


## Strike with what is in the hand. `within` = seconds until the next blow, so
## fast weapons swing faster; `which` = a particular swing of the row.
func swing(within := 0.0, which := -1) -> void:
	attack_t = moves.swing(within, which)
	attack_time = attack_t if attack_t > 0.0 else ATTACK_TIME
	attack_t = attack_time


## Seconds until the blow under way lands: the swing's own moment, or a fist's.
func until_hit() -> float:
	if moves.swing_id != "":
		return moves.until_hit()
	return maxf(0.0, attack_t - attack_time * 0.55)


## A swing timed to land in `t` seconds (a foe's wind-up).
func swing_to_land(t: float) -> void:
	swing()
	if moves.swing_id != "":
		var hit := float(moves._sw["hit"])
		moves._dur = clampf(t / hit, 0.12, moves._dur * 1.5)
		attack_t = moves._dur
		attack_time = attack_t


func stop_swing() -> void:
	moves.stop()
	attack_t = 0.0


var attack_time := ATTACK_TIME       # length of the blow under way


func cast() -> void:
	cast_t = maxf(CAST_TIME, moves.cast())


## Landing squash; `impact` ~ fall speed / 20.
func land(impact: float) -> void:
	land_t = clampf(impact, 0.2, 1.0)


## Drive the rig. Call every physics frame with horizontal ground speed.
func animate(dt: float, ground_speed: float, on_floor: bool, vertical_speed: float = 0.0) -> void:
	if hips == null:
		return
	attack_t = maxf(0.0, attack_t - dt)
	cast_t = maxf(0.0, cast_t - dt)
	land_t = move_toward(land_t, 0.0, dt * 4.0)
	_breath += dt * 1.6
	var run := clampf((ground_speed - 6.0) / (RUN_SPEED - 6.0), 0.0, 1.0)
	var moving := clampf(ground_speed / 2.0, 0.0, 1.0)
	if on_floor and ground_speed > 0.3:
		gait_phase = fmod(gait_phase + dt * TAU * ground_speed / STRIDE, TAU * 64.0)
	pose = "ride" if riding else ("air" if not on_floor else ("run" if run > 0.5 else ("walk" if moving > 0.3 else "idle")))
	if attack_t > 0.0:
		pose = "attack"
	elif cast_t > 0.0:
		pose = "cast"

	# Targets: [leg x, leg z, knee] per side, arms [x, z, elbow], spine x/y, hips y, cape x.
	var s := sin(gait_phase)
	var amp := lerpf(0.5, 0.95, run) * moving
	var t := {}
	t["leg_l"] = Vector3(-s * amp, 0, 0)
	t["leg_r"] = Vector3(s * amp, 0, 0)
	t["knee_l"] = 0.12 + maxf(0.0, sin(gait_phase + 1.3)) * 1.2 * amp
	t["knee_r"] = 0.12 + maxf(0.0, sin(gait_phase + PI + 1.3)) * 1.2 * amp
	t["arm_l"] = Vector3(s * amp * 0.8, 0, -0.08)
	t["arm_r"] = Vector3(-s * amp * 0.8, 0, 0.08)
	t["elbow_l"] = -(0.25 + run * 0.9)
	t["elbow_r"] = -(0.25 + run * 0.9)
	var spine_x := run * 0.22 + moving * 0.05
	var spine_y := s * 0.12 * amp
	var hip_y := HIP_Y - (1.0 - cos(2.0 * gait_phase)) * 0.5 * 0.05 * amp
	hip_y += sin(_breath) * 0.006 * (1.0 - moving)
	var cape_x := 0.1 + moving * 0.35 + run * 0.4
	match pose:
		"air":
			var up := clampf(vertical_speed / 8.0, -1.0, 1.0)
			t["leg_l"] = Vector3(-0.6, 0, 0)
			t["leg_r"] = Vector3(0.25, 0, 0)
			t["knee_l"] = 1.0
			t["knee_r"] = 0.5
			t["arm_l"] = Vector3(-0.4 - up * 0.4, 0, -0.55)
			t["arm_r"] = Vector3(-0.4 - up * 0.4, 0, 0.55)
			cape_x = 0.6 - up * 0.3
		"ride":
			t["leg_l"] = Vector3(-1.3, 0, -0.45)
			t["leg_r"] = Vector3(-1.3, 0, 0.45)
			t["knee_l"] = 1.5
			t["knee_r"] = 1.5
			t["arm_l"] = Vector3(-0.7, 0, -0.1)
			t["arm_r"] = Vector3(-0.7, 0, 0.1)
			t["elbow_l"] = -0.6
			t["elbow_r"] = -0.6
			spine_x = 0.25
			spine_y = 0.0
			hip_y = HIP_Y - 0.25
			cape_x = 0.5
		"attack":
			var k := 1.0 - attack_t / attack_time
			var raise := -2.7
			var ax := lerpf(0.0, raise, k / 0.3) if k < 0.3 else lerpf(raise, -0.15, _ease((k - 0.3) / 0.7))
			t["arm_r"] = Vector3(ax, 0, 0.15)
			t["elbow_r"] = -0.2
			spine_y = lerpf(-0.35, 0.4, _ease(k))
			spine_x = maxf(spine_x, 0.1 + 0.2 * k)
		"cast":
			var k2 := clampf(1.0 - cast_t / CAST_TIME, 0.0, 1.0)
			var reach := -1.55 * _ease(minf(1.0, k2 * 3.0))
			t["arm_l"] = Vector3(reach, 0, -0.12)
			t["arm_r"] = Vector3(reach, 0, 0.12)
			t["elbow_l"] = 0.0
			t["elbow_r"] = 0.0
			spine_x = -0.08
	hip_y -= land_t * 0.14
	if roll_t > 0.0:
		roll_t = maxf(0.0, roll_t - dt)
		var rk := 1.0 - roll_t / ROLL_TIME
		pose = "roll"
		t["leg_l"] = Vector3(-1.6, 0, 0)
		t["leg_r"] = Vector3(-1.5, 0, 0)
		t["knee_l"] = 2.0
		t["knee_r"] = 2.0
		t["arm_l"] = Vector3(-1.2, 0, -0.2)
		t["arm_r"] = Vector3(-1.2, 0, 0.2)
		spine_x = 0.9
		hip_y = HIP_Y - 0.45 * sin(rk * PI)
		hips.rotation.x = rk * TAU            # tuck and tumble forward
	elif hips.rotation.x != 0.0:
		hips.rotation.x = 0.0
	if hurt_t > 0.0:
		hurt_t = maxf(0.0, hurt_t - dt)
		var hk := hurt_t / 0.35
		spine_x -= 0.5 * hk
		t["arm_l"] = (t["arm_l"] as Vector3) + Vector3(-0.6, 0, -0.7) * hk
		t["arm_r"] = (t["arm_r"] as Vector3) + Vector3(-0.6, 0, 0.7) * hk
	var k_rate := clampf(dt * 18.0, 0.0, 1.0)
	leg_l.rotation = leg_l.rotation.lerp(t["leg_l"], k_rate)
	leg_r.rotation = leg_r.rotation.lerp(t["leg_r"], k_rate)
	knee_l.rotation.x = lerpf(knee_l.rotation.x, t["knee_l"] + land_t * 0.9, k_rate)
	knee_r.rotation.x = lerpf(knee_r.rotation.x, t["knee_r"] + land_t * 0.9, k_rate)
	var arm_rate := clampf(dt * (30.0 if pose == "attack" else 18.0), 0.0, 1.0)
	arm_l.rotation = arm_l.rotation.lerp(t["arm_l"], arm_rate)
	arm_r.rotation = arm_r.rotation.lerp(t["arm_r"], arm_rate)
	elbow_l.rotation.x = lerpf(elbow_l.rotation.x, t["elbow_l"], arm_rate)
	elbow_r.rotation.x = lerpf(elbow_r.rotation.x, t["elbow_r"], arm_rate)
	spine.rotation.x = lerpf(spine.rotation.x, spine_x + land_t * 0.2, k_rate)
	spine.rotation.y = lerpf(spine.rotation.y, spine_y, arm_rate)
	spine.scale = Vector3.ONE * (1.0 + sin(_breath) * 0.01)
	hips.position.y = lerpf(hips.position.y, hip_y, k_rate)
	cape.rotation.x = lerpf(cape.rotation.x, cape_x + sin(_breath * 2.3) * 0.03, clampf(dt * 6.0, 0.0, 1.0))
	var cl: Node3D = cape.get_meta("low", null)
	if cl:
		cl.rotation.x = lerpf(cl.rotation.x, cape_x * 0.6 + sin(_breath * 3.1 + 1.0) * 0.06 * (0.3 + moving), clampf(dt * 4.0, 0.0, 1.0))
	moves.other_busy = str(worn.get("offhand", "")) != ""
	moves.update(dt, ground_speed, "ride" if riding else ("ground" if on_floor else "air"), global_transform.basis.get_euler().y, roll_t <= 0.0)
	_pose_rig(moves.weight)
	head.rotation.x = -spine.rotation.x * 0.6     # keep the gaze level
	_animate_face(dt)


func _animate_face(dt: float) -> void:
	if mouth == null:
		return
	expression = "pain" if hurt_t > 0.0 else ("focus" if attack_t > 0.0 or cast_t > 0.0 else "calm")
	_blink_in -= dt
	if _blink_in <= 0.0:
		_blink_t = 0.13
		blink_count += 1
		_blink_in = randf_range(2.2, 5.5)
	var lid := 1.0
	if _blink_t > 0.0:
		_blink_t = maxf(0.0, _blink_t - dt)
		lid = 0.12
	elif expression == "pain":
		lid = 0.35          # squeezed shut
	elif expression == "focus":
		lid = 0.7
	var r := clampf(dt * 20.0, 0.0, 1.0)
	for e in eyes:
		(e as Node3D).scale.y = lid if _blink_t > 0.0 else lerpf((e as Node3D).scale.y, lid, r)
	# Brows: tilt inward (z) and drop (y) for focus, raise inner ends for pain.
	var tilt := {"calm": 0.0, "focus": 0.35, "pain": -0.4}[expression] as float
	var drop := {"calm": 0.0, "focus": -0.008, "pain": 0.006}[expression] as float
	for i in brows.size():
		var b: Node3D = brows[i]
		var side := -1.0 if i == 0 else 1.0
		b.rotation.z = lerpf(b.rotation.z, tilt * side, r)   # inner ends down for focus
		b.position.y = lerpf(b.position.y, 0.218 + drop, r)
	var open := {"calm": 1.0, "focus": 0.8, "pain": 3.2}[expression] as float
	var wide := {"calm": 1.0, "focus": 1.25, "pain": 0.85}[expression] as float
	mouth.scale = mouth.scale.lerp(Vector3(wide, open, 1.0), r)


static func _ease(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


# ------------------------------------------------------------------ builders

func _mat(c: Color, metal: float = 0.0, rough: float = 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metal
	m.roughness = rough
	return m


func _joint(parent: Node3D, at: Vector3, n: String) -> Node3D:
	var j := Node3D.new()
	j.name = n
	j.position = at
	parent.add_child(j)
	return j


func _part(parent: Node3D, mesh: Mesh, mat: String, at: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mats[mat]
	mi.position = at
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


static func _cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = 12
	c.rings = 1
	return c


static func _cone(r: float, h: float) -> CylinderMesh:
	return _cyl(0.0, r, h)


static func _capsule(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = maxf(h, r * 2.0)
	c.radial_segments = 12
	c.rings = 4
	return c


static func _sphere(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 14
	s.rings = 7
	return s
