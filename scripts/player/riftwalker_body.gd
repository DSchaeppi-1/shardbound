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
	_mats["cloak"] = _mat(cloak_color.darkened(0.18))
	_mats["trim"] = _mat(cloak_color.darkened(0.45))
	_mats["skin"] = _mat(Color(0.85, 0.7, 0.58))
	_mats["leather"] = _mat(Color(0.28, 0.2, 0.14))
	_mats["metal"] = _mat(Color(0.62, 0.64, 0.68), 0.7, 0.35)
	var SD := preload("res://scripts/fx/surface_detail.gd")
	SD.apply(_mats["cloak"], "fabric", 6.0)
	SD.apply(_mats["trim"], "fabric", 6.0)
	SD.apply(_mats["skin"], "skin", 4.0)
	SD.apply(_mats["leather"], "leather", 4.0)
	_mats["wood"] = _mat(Color(0.45, 0.31, 0.18))
	var glow := _mat(cloak_color.lightened(0.3))
	glow.emission_enabled = true
	glow.emission = cloak_color.lightened(0.2)
	glow.emission_energy_multiplier = 2.0
	_mats["glow"] = glow

	hips = _joint(self, Vector3(0, HIP_Y, 0), "Hips")
	_part(hips, _box(Vector3(0.36, 0.16, 0.22)), "leather", Vector3(0, 0.02, 0))
	# Tunic skirt around the hips.
	_part(hips, _cyl(0.2, 0.27, 0.34), "cloak", Vector3(0, -0.1, 0))

	spine = _joint(hips, Vector3(0, 0.08, 0), "Spine")
	_part(spine, _capsule(0.19, 0.62), "cloak", Vector3(0, 0.3, 0))
	_part(spine, _box(Vector3(0.4, 0.07, 0.24)), "leather", Vector3(0, 0.05, 0))      # belt
	_part(spine, _sphere(0.055), "glow", Vector3(0, 0.36, 0.17))                       # rift spark sigil
	_part(spine, _box(Vector3(0.5, 0.1, 0.26)), "trim", Vector3(0, 0.55, 0))            # shoulder mantle

	head = _joint(spine, Vector3(0, 0.68, 0), "Head")
	_part(head, _cyl(0.055, 0.06, 0.1), "skin", Vector3(0, 0.02, 0))                    # neck
	_part(head, _sphere(0.14), "skin", Vector3(0, 0.17, 0.03))
	_part(head, _sphere(0.155), "cloak", Vector3(0, 0.21, -0.065))                      # hood (behind the face)
	_part(head, _box(Vector3(0.18, 0.035, 0.05)), "trim", Vector3(0, 0.27, 0.12))        # hood brim

	cape = _joint(spine, Vector3(0, 0.58, -0.13), "Cape")
	_part(cape, _box(Vector3(0.46, 0.9, 0.03)), "trim", Vector3(0, -0.45, 0))

	for side in [-1, 1]:
		var hip := _joint(hips, Vector3(0.11 * side, -0.04, 0), "Leg")
		_part(hip, _capsule(0.075, 0.46), "leather", Vector3(0, -0.22, 0))
		var knee := _joint(hip, Vector3(0, -0.44, 0), "Knee")
		_part(knee, _capsule(0.065, 0.44), "leather", Vector3(0, -0.21, 0))
		_part(knee, _box(Vector3(0.12, 0.09, 0.22)), "trim", Vector3(0, -0.43, 0.04))   # boot
		var sh := _joint(spine, Vector3(0.27 * side, 0.52, 0), "Arm")
		_part(sh, _sphere(0.08), "trim", Vector3.ZERO)                                   # pauldron
		_part(sh, _capsule(0.06, 0.32), "cloak", Vector3(0, -0.15, 0))
		var el := _joint(sh, Vector3(0, -0.3, 0), "Elbow")
		_part(el, _capsule(0.052, 0.28), "skin", Vector3(0, -0.13, 0))
		_part(el, _sphere(0.055), "leather", Vector3(0, -0.29, 0))                      # glove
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
	if item_id == "":
		return
	var shape := str(GameData.items.get(item_id, {}).get("held", "club"))
	match shape:
		"pick", "hatchet":
			_part(grip, _cyl(0.022, 0.022, 0.7), "wood", Vector3(0, 0, 0.2), Vector3(PI / 2, 0, 0))
			var hd := _box(Vector3(0.38, 0.07, 0.06)) if shape == "pick" else _box(Vector3(0.05, 0.16, 0.14))
			_part(grip, hd, "metal", Vector3(0, 0.0 if shape == "pick" else 0.07, 0.5))
		"spear":
			_part(grip, _cyl(0.02, 0.02, 1.6), "wood", Vector3(0, 0, 0.35), Vector3(PI / 2, 0, 0))
			_part(grip, _cone(0.045, 0.2), "metal", Vector3(0, 0, 1.25), Vector3(PI / 2, 0, 0))
		"crossbow":
			_part(grip, _box(Vector3(0.06, 0.06, 0.5)), "wood", Vector3(0, 0, 0.2))
			_part(grip, _box(Vector3(0.5, 0.04, 0.04)), "metal", Vector3(0, 0, 0.4))
		"blade":
			_part(grip, _box(Vector3(0.05, 0.04, 0.16)), "leather", Vector3(0, 0, 0.04))
			_part(grip, _box(Vector3(0.2, 0.04, 0.04)), "metal", Vector3(0, 0, 0.13))
			_part(grip, _box(Vector3(0.06, 0.015, 0.8)), "glow", Vector3(0, 0, 0.55))
		_:
			_part(grip, _cyl(0.03, 0.06, 0.65), "wood", Vector3(0, 0, 0.28), Vector3(PI / 2, 0, 0))


func swing() -> void:
	attack_t = ATTACK_TIME


func cast() -> void:
	cast_t = CAST_TIME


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
			var k := 1.0 - attack_t / ATTACK_TIME
			var raise := -2.7
			var ax := lerpf(0.0, raise, k / 0.3) if k < 0.3 else lerpf(raise, -0.15, _ease((k - 0.3) / 0.7))
			t["arm_r"] = Vector3(ax, 0, 0.15)
			t["elbow_r"] = -0.2
			spine_y = lerpf(-0.35, 0.4, _ease(k))
			spine_x = maxf(spine_x, 0.1 + 0.2 * k)
		"cast":
			var k2 := 1.0 - cast_t / CAST_TIME
			var reach := -1.55 * _ease(minf(1.0, k2 * 3.0))
			t["arm_l"] = Vector3(reach, 0, -0.12)
			t["arm_r"] = Vector3(reach, 0, 0.12)
			t["elbow_l"] = 0.0
			t["elbow_r"] = 0.0
			spine_x = -0.08
	hip_y -= land_t * 0.14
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
	head.rotation.x = -spine.rotation.x * 0.6     # keep the gaze level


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
