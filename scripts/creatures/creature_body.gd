class_name CreatureBody
extends Node3D
## Procedural placeholder body built from primitives (quadruped, biped, flyer,
## insect) with a code-driven walk cycle. Swap for a rigged glTF later: keep
## the public API (setup / animate / set_tint) and the rest of the game is unaffected.

var body_type := "quad"
var legs: Array[Node3D] = []
var wings: Array[Node3D] = []
var head: Node3D
var torso: MeshInstance3D
var _phase := 0.0
var tail: Node3D = null
var look_at_world := Vector3.INF      # head turns toward this (Vector3.INF = look ahead)
var ground_pitch := 0.0               # body lean from the terrain slope (radians)
var ground_roll := 0.0
var squash := 0.0                     # landing squash, decays to 0
var plant_feet := false               # creature sets this when the player is near (cost control)
var leg_stretch: PackedFloat32Array = PackedFloat32Array()   # last per-leg length factor (tests)
const LEG_MIN := 0.6
const LEG_MAX := 1.55
var _breath := 0.0
var _torso_base := Vector3.ZERO
var _torso_scale := Vector3.ONE
var _head_base := Vector3.ZERO
var _tail_base := Vector3.ZERO
var _anim_ready := false
const HEAD_YAW_MAX := 1.0             # ~57 degrees
const HEAD_PITCH_MAX := 0.5
var _mat: StandardMaterial3D
var _accent: StandardMaterial3D
## Art pass (S36): per-species proportions from creatures.json "shape" (set
## before setup). Missing keys = 1.0 (or the default noted) - see _sh().
var shape: Dictionary = {}


func _sh(k: String, d: float = 1.0) -> float:
	return float(shape.get(k, d))


var _hs := 1.0             # head scale the builder used (horns / tusks size from it)
var wing_rest := -0.35     # wing angle on the ground (dragons hold theirs half raised)
var _snout_front := 0.45   # head-local z of the snout tip (at _hs = 1)


func setup(kind: String, color: Color, accent: Color, size: float) -> void:
	body_type = kind
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = color
	_mat.roughness = 0.75
	_accent = StandardMaterial3D.new()
	_accent.albedo_color = accent
	_accent.roughness = 0.5
	var SD := preload("res://scripts/fx/surface_detail.gd")
	var skin: String = {"quad": "scales", "biped": "skin", "flyer": "feathers", "insect": "chitin"}.get(kind, "scales")
	SD.apply(_mat, skin, 1.6 / maxf(size, 0.5))
	SD.apply(_accent, "chitin" if kind == "insect" else "leather", 2.0 / maxf(size, 0.5))
	match kind:
		"quad": _build_quad()
		"biped": _build_biped()
		"flyer": _build_flyer()
		"insect": _build_insect()
		"serpent": _build_serpent()
		"blob": _build_blob()
		_: _build_quad()
	if _leg_lift != 0.0:   # longer legs lift the body, shorter ones lower it (feet stay on the ground)
		# Longer legs: lift everything that isn't a leg so the feet stay on the ground.
		for ch in get_children():
			if ch is Node3D and not legs.has(ch):
				(ch as Node3D).position.y += _leg_lift
	scale = Vector3.ONE * size
	_apply_translucent()
	if _carnivore and head and body_type in ["quad", "biped", "serpent"] and _sh("fangs", 1.0) > 0.0 and _sh("snout") > 0.2:
		_fangs()


## Elementals of rain / dust: a see-through body (re-applied after the skin).
func _apply_translucent() -> void:
	if _sh("translucent", 0.0) > 0.0 and _mat:
		_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat.albedo_color.a = 1.0 - _sh("translucent", 0.0)
		_mat.rim_enabled = true
		_mat.rim = 0.8


var skin_base := Color(-1, 0, 0)     # base colour of an applied skin (r < 0 = none)
var skin_glow: ShaderMaterial = null  # additive glow pass of the skin (cracks, veins, spots)


## M19 skin from creatures.json (see scripts/fx/creature_skin.gd).
func apply_skin(spec: Dictionary, size: float) -> void:
	if spec.is_empty() or _mat == null:
		return
	skin_base = preload("res://scripts/fx/creature_skin.gd").apply(_mat, spec, _mat.albedo_color, size)
	skin_glow = _mat.next_pass as ShaderMaterial
	_apply_translucent()
	if spec.has("accent"):
		var a: Array = spec["accent"]
		_accent.albedo_color = Color(a[0], a[1], a[2])


## The creature's main colour (skin base if skinned) - for fur, debris, dissolve.
func skin_color() -> Color:
	if skin_base.r >= 0.0:
		return skin_base
	return _mat.albedo_color if _mat else Color(0.5, 0.5, 0.5)


func set_tint(color: Color) -> void:
	if skin_base.r >= 0.0:
		return   # a skinned body keeps its pattern
	_mat.albedo_color = color
	for sh in fur_shells:
		(sh as ShaderMaterial).set_shader_parameter("fur_color", color.lightened(0.05))


const FUR_SHELLS := 7
var fur_shells: Array = []


## Fur: FUR_SHELLS offset shells chained as next_pass on the body material
## (every part in the body colour gets them). `length` is in metres at size 1.
func add_fur(length: float) -> void:
	if length <= 0.0 or not fur_shells.is_empty():
		return
	var sh := preload("res://assets/shaders/fur_shell.gdshader")
	var prev: Material = _mat
	while prev.next_pass != null:    # after the skin glow pass, if any
		prev = prev.next_pass
	for i in FUR_SHELLS:
		var m := ShaderMaterial.new()
		m.shader = sh
		m.set_shader_parameter("shell_t", float(i + 1) / float(FUR_SHELLS))
		m.set_shader_parameter("fur_len", length)
		# Coat colour from the skin pattern itself (stripes / spots carry into the fur).
		if _mat.albedo_texture:
			m.set_shader_parameter("skin_tex", _mat.albedo_texture)
			m.set_shader_parameter("use_skin", true)
			m.set_shader_parameter("skin_scale", _mat.uv1_scale)
			m.set_shader_parameter("fur_color", Color.WHITE)
		else:
			m.set_shader_parameter("fur_color", skin_color().lightened(0.05))
		m.set_shader_parameter("mane", _sh("mane_len", 0.0))
		m.set_shader_parameter("tip_light", _sh("fur_tips", 0.25))
		m.set_shader_parameter("density", 72.0 / maxf(_sh("fur_coarse", 1.0), 0.3))
		prev.next_pass = m
		prev = m
		fur_shells.append(m)


var flinch_amt := 0.0                 # hit recoil, decays to 0


## Hit recoil: the body rocks back and the head snaps up. strength 0..1.
func flinch(strength: float) -> void:
	flinch_amt = maxf(flinch_amt, clampf(strength, 0.0, 1.0))


var glow_color := Color(0, 0, 0, 0)    # summoned spirits keep glowing after a hit flash


func flash(on: bool) -> void:
	_mat.emission_enabled = on or glow_color.a > 0.0
	_mat.emission = Color(1, 0.3, 0.2) if on else glow_color


func _part(mesh: Mesh, mat: Material, pos: Vector3, parent: Node3D = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


## Capsules and spheres are shared by size (nothing edits them once made; to change
## one, make a new mesh): ~60 parts a creature no longer each build their own.
static var _prims := {}


func _capsule(r: float, h: float) -> CapsuleMesh:
	var key := "c%.4f|%.4f" % [r, h]
	var c: CapsuleMesh = _prims.get(key)
	if c == null:
		if _prims.size() >= 4000:
			_prims.clear()
		c = CapsuleMesh.new()
		c.radius = r
		c.height = h
		c.radial_segments = 12
		c.rings = 4
		_prims[key] = c
	return c


func _sphere(r: float) -> SphereMesh:
	var key := "s%.4f" % r
	var s: SphereMesh = _prims.get(key)
	if s == null:
		if _prims.size() >= 4000:
			_prims.clear()
		s = SphereMesh.new()
		s.radius = r
		s.height = r * 2.0
		s.radial_segments = 12
		s.rings = 6
		_prims[key] = s
	return s


## Two-segment leg: hip pivot (swings), thigh, knee pivot (bends), shin, foot.
## rest_len is the full hip-to-sole length; _plant_feet stretches the hip pivot.
var leg_mult := 1.0       # M19: species leg_scale (long wading / spider legs); set before setup()
var _leg_lift := 0.0
var _leg_lift_set := false


func _leg(pos: Vector3, length: float, r: float) -> Node3D:
	var lm := leg_mult * _sh("legs")
	if lm != 1.0:
		var lift := length * (lm - 1.0)
		_leg_lift = lift if not _leg_lift_set else maxf(_leg_lift, lift)
		_leg_lift_set = true
		pos.y += lift
		length *= lm
	var pivot := Node3D.new()
	pivot.position = pos
	add_child(pivot)
	var upper := length * 0.5
	_part(_capsule(r * 1.35, upper + r), _mat, Vector3(0, -upper * 0.5, 0), pivot)
	var knee := Node3D.new()
	knee.name = "Knee"
	knee.position = Vector3(0, -upper, 0)
	pivot.add_child(knee)
	_part(_sphere(r * 1.15), _mat, Vector3.ZERO, knee)
	# Shin tapers to a slim ankle (sinewy, not a column); heavy bodies keep it thick.
	var shin := _part(_capsule(r * lerpf(0.9, 0.72, clampf(1.6 - _sh("leg_r"), 0.0, 1.0)), upper + r * 0.5), _mat, Vector3(0, -upper * 0.5, 0), knee)
	shin.scale = Vector3(1.0, 1.0, 1.0)
	var foot := Node3D.new()        # container: _plant_feet keeps it unsquashed
	foot.name = "Foot"
	foot.position = Vector3(0, -upper, 0.04)
	knee.add_child(foot)
	_foot(foot, r)
	pivot.set_meta("rest_len", length)
	pivot.set_meta("foot", foot)
	pivot.set_meta("knee", knee)
	legs.append(pivot)
	return pivot


var _claw_mat: StandardMaterial3D = null
var _hoof_mat: StandardMaterial3D = null


## Foot style: shape "feet" = paw / hoof / talon / pad / none; otherwise chosen
## from the body: insects none, birds talons, raptors talons, ungulates hooves.
func foot_style() -> String:
	if shape.has("feet"):
		return str(shape["feet"])
	match body_type:
		"insect": return "none"
		"flyer": return "talon"
		"biped": return "talon" if _sh("pitch", 0.5) >= 1.0 else "paw"
	if _sh("legs") >= 0.95 and _sh("neck") >= 0.5 and not _carnivore:
		return "hoof"
	return "paw"


var _carnivore := false      # set by the creature before setup (fangs, paws)
var fierce := 0.0            # 0 gentle .. 1 a predator's glare (brows, lids, fangs); set before setup
var night_eyes := false      # night hunters: eyes that glow in the dark


## A claw: a curved keratin hook (dark root, pale tip) along +Z, curling down.
func _claw(parent: Node3D, at: Vector3, length: float, r0: float, curl: float = 1.0, yaw: float = 0.0) -> void:
	var dirv := Vector3(sin(yaw), 0, cos(yaw))
	var pts := [at, at + dirv * length * 0.45 + Vector3(0, length * 0.08, 0), at + dirv * length * 0.85 - Vector3(0, length * 0.1 * curl, 0), at + dirv * length - Vector3(0, length * 0.42 * curl, 0)]
	var mi := MeshInstance3D.new()
	var kc := Color.html(str(shape.get("claw_color", "#2a221c")))
	mi.mesh = horn_mesh(pts, r0, kc, kc.lerp(Color(0.86, 0.8, 0.68), 0.75), 8, 7)
	mi.material_override = _horn_material()
	parent.add_child(mi)


func _foot(foot: Node3D, r: float) -> void:
	match foot_style():
		"none":
			pass
		"hoof":
			if _hoof_mat == null:
				_hoof_mat = StandardMaterial3D.new()
				_hoof_mat.albedo_color = Color(0.12, 0.1, 0.09)
				_hoof_mat.roughness = 0.5
			for sx in [-1.0, 1.0]:              # split hoof: two toes
				var h := CylinderMesh.new()
				h.top_radius = r * 0.62
				h.bottom_radius = r * 0.78
				h.height = r * 0.95
				h.radial_segments = 10
				var hm := MeshInstance3D.new()
				hm.mesh = h
				hm.material_override = _hoof_mat
				hm.position = Vector3(sx * r * 0.42, -r * 0.1, r * 0.18)
				hm.scale = Vector3(0.85, 1.0, 1.2)
				foot.add_child(hm)
			_part(_sphere(r * 1.0), _mat, Vector3(0, r * 0.45, 0), foot)    # fetlock
		"talon":
			_part(_sphere(r * 0.9), _mat, Vector3(0, r * 0.1, 0), foot)
			var tl := r * 1.9 * _sh("talon", 1.0)
			for k in 3:
				var ya := (float(k) - 1.0) * 0.42
				var toe := _part(_capsule(r * 0.32, tl), _mat, Vector3(sin(ya) * tl * 0.45, -r * 0.35, cos(ya) * tl * 0.45), foot)
				toe.rotation = Vector3(PI / 2, ya, 0)
				_claw(foot, Vector3(sin(ya) * tl * 0.9, -r * 0.35, cos(ya) * tl * 0.9), tl * 0.55, r * 0.26, 1.3, ya)
			var back := _part(_capsule(r * 0.28, tl * 0.6), _mat, Vector3(0, -r * 0.3, -tl * 0.28), foot)
			back.rotation.x = PI / 2
			_claw(foot, Vector3(0, -r * 0.3, -tl * 0.55), tl * 0.4, r * 0.22, 1.2, PI)
		"pad":                                 # webbed: four spread flat toes, no claws
			for k in 4:
				var ya2 := (float(k) - 1.5) * 0.45
				var pt := _part(_sphere(r * 0.55), _mat, Vector3(sin(ya2) * r * 1.1, -r * 0.45, cos(ya2) * r * 1.1), foot)
				pt.scale = Vector3(1.0, 0.35, 1.0)
			_part(_sphere(r * 1.05), _mat, Vector3(0, -r * 0.2, r * 0.2), foot).scale = Vector3(1.0, 0.5, 1.2)
		_:                                     # paw: pad, four toes, curved claws
			var pad := _part(_sphere(r * 1.15), _mat, Vector3(0, -r * 0.15, r * 0.25), foot)
			pad.scale = Vector3(1.05, 0.62, 1.3)
			var cl := r * 0.95 * _sh("claws", 1.0)
			for k in 4:
				var ya3 := (float(k) - 1.5) * 0.32
				var tp := Vector3(sin(ya3) * r * 1.05, -r * 0.35, r * 0.9 + cos(ya3) * r * 0.45)
				_part(_sphere(r * 0.42), _mat, tp, foot)
				_claw(foot, tp + Vector3(0, r * 0.08, r * 0.3), cl, r * 0.17, 1.4, ya3 * 0.6)


## How fierce a species looks (brows, lids, eye colour): carnivores and
## aggressive / territorial temperaments; shape "fierce" overrides.
static func fierceness(d: Dictionary) -> float:
	var shp: Dictionary = d.get("shape", {})
	if shp.has("fierce"):
		return float(shp["fierce"])
	var f := 0.0
	if str(d.get("diet", "")) == "carnivore":
		f += 0.55
	match str(d.get("temperament", "")):
		"aggressive": f += 0.45
		"territorial": f += 0.3
	return clampf(f, 0.0, 1.0)


## Two curved upper fangs at the front of the jaw, showing past the lip.
func _fangs() -> void:
	var f := _snout_front * _hs
	var L := 0.15 * _hs * _sh("fangs", 1.0)
	for sx in [-1.0, 1.0]:
		var at := Vector3(sx * 0.07 * _hs * _sh("snout_r"), -0.08 * _hs, f - 0.09 * _hs)
		var pts := [at, at + Vector3(sx * 0.005, -L * 0.45, 0.01), at + Vector3(0, -L * 0.85, -0.01), at + Vector3(0, -L, -0.04 * _hs)]
		var mi := MeshInstance3D.new()
		mi.mesh = horn_mesh(pts, 0.03 * _hs * _sh("fangs", 1.0), Color(0.9, 0.86, 0.74), Color(0.98, 0.97, 0.92), 8, 7)
		mi.material_override = _horn_material()
		head.add_child(mi)


## Biped hands: a palm, three curled fingers and a thumb, every one clawed.
func _hand(arm: Node3D, at: Vector3, ar: float) -> void:
	var hs2 := _sh("hands", 1.0)
	var hr := minf(ar * 1.0, 0.15) * hs2
	var hand := Node3D.new()
	hand.name = "Hand"
	hand.position = at
	arm.add_child(hand)
	_part(_sphere(hr), _mat, Vector3.ZERO, hand).scale = Vector3(1.0, 1.1, 0.75)
	var fl := hr * 1.6 * _sh("fingers", 1.0)
	for k in 3:
		var fx := (float(k) - 1.0) * hr * 0.55
		var fing := _part(_capsule(hr * 0.24, fl), _mat, Vector3(fx, -hr * 0.6 - fl * 0.4, hr * 0.25), hand)
		fing.rotation.x = 0.45
		if not shape.get("blunt_hands", false):
			_claw(hand, Vector3(fx, -hr * 0.55 - fl * 0.85, hr * 0.45 + fl * 0.3), fl * 0.55, hr * 0.18, 1.6, 0.0)
	var th := _part(_capsule(hr * 0.24, fl * 0.7), _mat, Vector3(hr * 0.75, -hr * 0.35, hr * 0.35), hand)
	th.rotation = Vector3(0.5, 0, 0.7)
var _membrane_mat: StandardMaterial3D = null


func _membrane_material() -> StandardMaterial3D:
	if _membrane_mat == null:
		_membrane_mat = StandardMaterial3D.new()
		# Birds (flyer body) wear their body colour on the wing; dragons and bats the accent.
		var wc: Color = _mat.albedo_color if body_type == "flyer" and not shape.get("accent_wings", false) else _accent.albedo_color
		_membrane_mat.albedo_color = wc.darkened(0.15)
		_membrane_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_membrane_mat.roughness = 0.6
		_membrane_mat.backlight_enabled = true
		_membrane_mat.backlight = wc.lightened(0.2)
		_membrane_mat.rim_enabled = true
		_membrane_mat.rim = 0.3
	return _membrane_mat


## Membrane panel: leading edge from x=0 to x=span (side-signed), trailing edge
## through `trail` z-depths at 0, 1/3, 2/3, 1 of the span, scalloped between
## the struts. Slight camber (rises mid-panel).
static func _wing_membrane(side: float, span: float, trail: Array, lead_z: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 12
	for i in n:
		var t0 := float(i) / n
		var t1 := float(i + 1) / n
		var p0 := Vector3(side * span * t0, 0, lead_z * t0)
		var p1 := Vector3(side * span * t1, 0, lead_z * t1)
		var d0 := _trail_z(trail, t0)
		var d1 := _trail_z(trail, t1)
		var q0 := Vector3(p0.x, -0.04 * sin(t0 * PI), d0)
		var q1 := Vector3(p1.x, -0.04 * sin(t1 * PI), d1)
		var m0 := (p0 + q0) * 0.5 + Vector3(0, 0.03, 0)
		var m1 := (p1 + q1) * 0.5 + Vector3(0, 0.03, 0)
		for tri in [[p0, p1, m0], [p1, m1, m0], [m0, m1, q0], [m1, q1, q0]]:
			var nn: Vector3 = ((tri[1] - tri[0]).cross(tri[2] - tri[0])).normalized()
			if nn.y < 0.0:
				nn = -nn
			for v in tri:
				st.set_normal(nn)
				st.add_vertex(v)
	return st.commit()


static func _trail_z(trail: Array, t: float) -> float:
	var seg := clampf(t * 3.0, 0.0, 2.999)
	var k := int(seg)
	var f := seg - k
	var z := lerpf(float(trail[k]), float(trail[k + 1]), f)
	return z + sin(f * PI) * 0.12      # scallop between struts
var jaw: Node3D = null
var bite_t := 0.0
var tail_segs: Array = []


func _claw_material() -> StandardMaterial3D:
	if _claw_mat == null:
		_claw_mat = StandardMaterial3D.new()
		_claw_mat.albedo_color = Color(0.12, 0.1, 0.09)
		_claw_mat.roughness = 0.35
	return _claw_mat


static func _cone(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = 0.0
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 6
	c.rings = 1
	return c


## Hinged lower jaw with a row of teeth; opens on bite().
func _jaw(head_node: Node3D, at: Vector3, length: float, r: float) -> void:
	jaw = Node3D.new()
	jaw.name = "Jaw"
	jaw.position = at
	head_node.add_child(jaw)
	_part(_capsule(r, length), _mat, Vector3(0, 0, length * 0.45), jaw).rotation.x = PI / 2
	var tooth_mat := _eye_material_white()
	for k in 4:
		for side in [-1.0, 1.0]:
			var t := _part(_cone(r * 0.22, r * 0.7), tooth_mat, Vector3(side * r * 0.62, r * 0.75, length * (0.25 + k * 0.17)), jaw)
			t.rotation.x = 0.0
	for k in 3:
		for side in [-1.0, 1.0]:
			var ut := _part(_cone(r * 0.2, r * 0.6), tooth_mat, Vector3(side * r * 0.62, -r * 0.35, length * (0.32 + k * 0.17)), head_node)
			ut.position += at
			ut.rotation.x = PI


func _eye_material_white() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.95, 0.92, 0.82)
	m.roughness = 0.3
	return m


## Open the jaw for a bite / roar.
func bite() -> void:
	strike("bite")


var windup_t := 0.0
var _windup_total := 0.4
# M23 move poses: the wind-up gathers into the move's tell, strike() releases it.
const STRIKE_TIME := {"bite": 0.35, "claw": 0.4, "pound": 0.5, "stomp": 0.55, "tail_slam": 0.6, "gore": 0.5,
	"headbutt": 0.4, "kick": 0.4, "peck": 0.25, "dive": 0.55, "pounce": 0.55, "sting": 0.4, "lash": 0.4,
	"coil": 0.7, "roll": 0.8, "wings": 0.6, "slam": 0.5, "breath": 1.0, "roar": 0.9}
var move_anim := ""
var strike_t := 0.0          # seconds into the strike (counts up to STRIKE_TIME)
var _strike_total := 0.35
var strikes := 0             # tests
var arms: Array[Node3D] = [] # biped shoulder pivots (claw / pound)
var _claw_side := 0
var m_pose := {}             # last move pose offsets (tests)


## Attack tell: gather into the move's pose (rear back, arms up, tail cocked ...).
func windup(dur: float, anim: String = "bite") -> void:
	windup_t = dur
	_windup_total = maxf(dur, 0.05)
	move_anim = anim
	strike_t = 0.0


## Release the move: the pose plays out over STRIKE_TIME[anim].
func strike(anim: String = "bite") -> void:
	move_anim = anim
	windup_t = 0.0
	_strike_total = float(STRIKE_TIME.get(anim, 0.4))
	strike_t = 0.0001
	strikes += 1
	if anim in ["bite", "breath", "roar", "pounce", "roll"] or jaw == null:
		bite_t = 0.35 if anim == "bite" or anim == "pounce" else 0.6
	if anim == "claw":
		_claw_side = 1 - _claw_side
	if anim in ["slam", "stomp", "pound"]:
		squash = maxf(squash, 0.18)


## Move pose for this frame: w = wind-up 0..1, s = strike envelope 0..1 (peaks early).
func _move_pose(dt: float) -> Dictionary:
	var w := 0.0
	var s := 0.0
	var sp := 0.0     # strike progress 0..1
	if windup_t > 0.0:
		w = smoothstep(0.0, 1.0, 1.0 - windup_t / _windup_total)
	elif strike_t > 0.0:
		strike_t += dt
		sp = clampf(strike_t / _strike_total, 0.0, 1.0)
		s = sin(minf(sp * 1.6, 1.0) * PI * 0.5) * (1.0 - smoothstep(0.55, 1.0, sp))
		w = 1.0 - smoothstep(0.0, 0.25, sp)
		if sp >= 1.0:
			strike_t = 0.0
			move_anim = ""
	var o := {"head": 0.0, "pitch": 0.0, "lunge": 0.0, "yaw": 0.0, "w": w, "s": s, "sp": sp}
	match move_anim:
		"bite", "pounce":
			o["head"] = -0.25 * w + 0.4 * s
			o["pitch"] = -0.12 * w + 0.08 * s
			o["lunge"] = (0.35 if move_anim == "bite" else 0.9) * s
		"claw":
			o["pitch"] = -0.1 * w
			o["lunge"] = 0.2 * s
		"pound", "stomp":
			o["pitch"] = -0.42 * w + 0.22 * s
			o["head"] = -0.2 * w + 0.15 * s
		"tail_slam":
			o["yaw"] = -0.5 * w + (sp * TAU if sp > 0.0 else 0.0)
		"gore", "headbutt":
			o["head"] = 0.45 * w + 0.25 * s
			o["pitch"] = 0.1 * w
			o["lunge"] = (0.9 if move_anim == "gore" else 0.5) * s
		"kick":
			o["pitch"] = 0.18 * w - 0.1 * s
		"peck":
			o["head"] = -0.3 * w + 0.9 * s
			o["pitch"] = 0.1 * s
		"dive":
			o["pitch"] = -0.3 * w + 0.5 * s
			o["lunge"] = 0.8 * s
		"sting", "lash":
			o["pitch"] = -0.2 * w + 0.15 * s
		"coil", "roll":
			o["yaw"] = sin(sp * TAU * 1.5) * 0.6 if move_anim == "coil" else 0.0
			o["roll"] = sp * TAU if move_anim == "roll" else 0.0
		"wings":
			o["pitch"] = -0.25 * w
		"slam":
			o["pitch"] = -0.1 * w
			o["hop"] = 0.6 * s
		"breath", "roar":
			o["head"] = -0.55 * w + (-0.25 + 0.35 * s if sp > 0.0 else 0.0)
			o["pitch"] = -0.15 * w
	m_pose = o
	return o


## Limb poses for the move (after the walk cycle has set legs / wings).
func _apply_move_limbs(o: Dictionary) -> void:
	if move_anim == "":
		for a in arms:
			a.rotation.x = lerp_angle(a.rotation.x, float(a.get_meta("rest_x", 0.0)), 0.2)
		return
	var w := float(o["w"])
	var s := float(o["s"])
	match move_anim:
		"claw":
			if not arms.is_empty():
				var a: Node3D = arms[_claw_side % arms.size()]
				a.rotation.x = float(a.get_meta("rest_x", 0.0)) - 2.3 * w + 2.6 * s
			elif legs.size() >= 2:
				var l: Node3D = legs[_claw_side % 2]
				l.rotation.x = -1.2 * w + 0.5 * s
		"pound":
			for a in arms:
				a.rotation.x = float(a.get_meta("rest_x", 0.0)) - 2.8 * w + 3.0 * s
			if arms.is_empty() and legs.size() >= 2:
				for i in 2:
					legs[i].rotation.x = -1.0 * w + 0.3 * s
		"stomp":
			if legs.size() >= 4:
				for i in 2:
					legs[i].rotation.x = -1.1 * w + 0.4 * s
			elif legs.size() >= 1:
				legs[0].rotation.x = -1.2 * w + 0.4 * s
		"kick":
			if legs.size() >= 4:
				for i in [2, 3]:
					legs[i].rotation.x = 0.4 * w + 1.3 * s * (1.0 if body_type != "biped" else -1.0)
			elif legs.size() >= 2:
				legs[_claw_side % 2].rotation.x = 0.5 * w - 1.5 * s
		"wings":
			for i in wings.size():
				var side := -1.0 if i == 0 else 1.0
				wings[i].rotation.z = side * (0.9 * w - 1.1 * s)
		"pounce", "dive":
			for i in legs.size():
				legs[i].rotation.x = (-0.9 if i < 2 else 0.6) * s
	if tail and move_anim in ["tail_slam", "sting", "lash"]:
		tail.rotation.x = _tail_base.x - (0.9 if move_anim == "sting" else 0.3) * w + 0.7 * s
		tail.rotation.y = _tail_base.y + (1.2 * s if move_anim != "sting" else 0.0)
		for k in tail_segs.size():
			(tail_segs[k] as Node3D).rotation.z = (0.6 * w - 0.9 * s) * (1.0 if move_anim != "sting" else -0.6)


var _veil_on := false


## Shadow Veil: the body dims and turns half see-through.
func set_veil(on: bool) -> void:
	_veil_on = on
	for mi in find_children("*", "MeshInstance3D", true, false):
		(mi as GeometryInstance3D).transparency = 0.45 if on else 0.0


var _stone_hide_mat: StandardMaterial3D = null


## Stone Hide: a craggy grey-brown crust over the whole body.
func set_stone(on: bool) -> void:
	if on and _stone_hide_mat == null:
		_stone_hide_mat = StandardMaterial3D.new()
		_stone_hide_mat.albedo_color = Color(0.5, 0.46, 0.4, 0.55)
		_stone_hide_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_stone_hide_mat.roughness = 1.0
		_stone_hide_mat.albedo_texture = FX.dissolve_noise()
		_stone_hide_mat.uv1_triplanar = true
		_stone_hide_mat.grow = true
		_stone_hide_mat.grow_amount = 0.02
	for mi in find_children("*", "MeshInstance3D", true, false):
		if mi.get_parent() == saddle or (saddle and saddle.is_ancestor_of(mi)):
			continue
		(mi as GeometryInstance3D).material_overlay = _stone_hide_mat if on else null


## Chain two tapering segments onto the tail so its sway ripples to the tip.
func _segment_tail(length: float, r: float, count: int = 2, taper: float = 0.72) -> void:
	var parent: Node3D = tail
	var seg_len := length * 0.62
	var rr := r
	var at := Vector3(0, -length * 0.45, 0)
	for k in count:
		rr *= taper
		var pv := Node3D.new()
		pv.name = "TailSeg%d" % k
		pv.position = at
		parent.add_child(pv)
		_part(_sphere(rr * 1.05), _mat, Vector3.ZERO, pv)
		_part(_capsule(rr, seg_len), _mat, Vector3(0, -seg_len * 0.45, 0), pv)
		tail_segs.append(pv)
		parent = pv
		at = Vector3(0, -seg_len * 0.85, 0)
		seg_len *= 0.85


func tail_tip() -> Node3D:
	return tail_segs[tail_segs.size() - 1] if not tail_segs.is_empty() else tail


var _eye_mat: StandardMaterial3D = null
# Face: blinking eyes + brow ridges. expression: calm / angry (chasing,
# biting) / pain (just hit) / out (unconscious, eyes shut).
var eye_pivots: Array[Node3D] = []
var brow_pivots: Array[Node3D] = []
var aggressive := false
var idle_pose := ""                   # "" / "graze" / "sniff" / "sleep" (creature decides)
var _idle_k := 0.0                    # blend 0..1 into the pose
var expression := "calm"
var blink_count := 0
var _blink_in := randf_range(1.0, 5.0)
var _blink_t := 0.0
var _pupil_mat: StandardMaterial3D = null


## Glossy eye with a dark pupil, looking along +Z of the parent.
func _eye(parent: Node3D, pos: Vector3, r: float) -> void:
	if _eye_mat == null:
		# Predators: amber; grazers: dark and calm; override with shape eye_color.
		var ec := Color(0.95, 0.68, 0.16) if fierce > 0.5 else Color(0.28, 0.18, 0.11)
		if shape.has("eye_color"):
			ec = Color.html(str(shape["eye_color"]))
		_eye_mat = StandardMaterial3D.new()
		_eye_mat.albedo_color = ec
		_eye_mat.roughness = 0.08
		_eye_mat.clearcoat_enabled = true
		_eye_mat.clearcoat = 1.0
		if night_eyes or shape.has("eye_glow"):
			var gc := Color.html(str(shape.get("eye_glow", ec.lightened(0.25).to_html())))
			_eye_mat.emission_enabled = true
			_eye_mat.emission = gc
			_eye_mat.emission_energy_multiplier = 2.2   # reads as eyeshine in the dark, a glint by day
		_pupil_mat = StandardMaterial3D.new()
		_pupil_mat.albedo_color = Color(0.03, 0.02, 0.02)
		_pupil_mat.roughness = 0.05
	# Pivot per eye so it can blink (scale.y) without moving the socket.
	var piv := Node3D.new()
	piv.name = "Eye"
	piv.position = pos
	parent.add_child(piv)
	_part(_sphere(r), _eye_mat, Vector3.ZERO, piv)
	var pupil := _part(_sphere(r * 0.55), _pupil_mat, Vector3(signf(pos.x) * r * 0.15, r * 0.05, r * 0.62), piv)
	pupil.scale = Vector3(0.22, 1.15, 0.5) if str(shape.get("pupil", "")) == "slit" else Vector3(0.8, 1.0, 0.5)
	eye_pivots.append(piv)
	# Brow ridge in the body colour; tilts down over the eye when aggressive.
	var bp := Node3D.new()
	bp.name = "Brow"
	bp.position = pos + Vector3(0, r * 0.95, -r * 0.05)
	parent.add_child(bp)
	var ridge := _part(_sphere(r * (1.05 + 0.35 * fierce)), _mat, Vector3(-signf(pos.x) * r * 0.1 * fierce, -r * 0.12 * fierce, 0), bp)
	ridge.scale = Vector3(1.35 + 0.35 * fierce, 0.32 + 0.16 * fierce, 0.9)
	brow_pivots.append(bp)


func _build_quad() -> void:
	# Proportions: len / girth (torso), chest / haunch, hump, neck (0 = none) +
	# neck_up (radians), head, snout + snout_r, tail (0 = stub) + tail_r,
	# legs (length) + leg_r + stance (x spread), ears.
	var ln := _sh("len")
	var gr := _sh("girth")
	var lift := 0.42 * maxf(gr - 1.0, 0.0)            # wide bodies stand taller (belly off the ground)
	var by := 1.0 + lift
	torso = _part(_capsule(0.45 * gr, maxf(1.6 * ln, 0.9 * gr + 0.1)), _mat, Vector3(0, by, 0))
	torso.rotation.x = PI / 2
	var chest := _part(_sphere(0.5 * gr), _mat, Vector3(0, 0.42 * ln, -0.04), torso)   # torso-local: +Y is forward, +Z is down
	var chs := lerpf(1.0, _sh("chest"), 0.6)            # toned down: chest / haunch scale on top of girth
	chest.scale = Vector3(1.05, 1.1, 1.08) * chs
	var haunch := _part(_sphere(0.47 * gr), _mat, Vector3(0, -0.45 * ln, -0.03), torso)
	haunch.scale = Vector3(1.08, 1.0, 1.0) * lerpf(1.0, _sh("haunch"), 0.6)
	if _sh("hump", 0.0) > 0.0:
		var hump := _part(_sphere(0.38 * gr * _sh("hump", 0.0)), _mat, Vector3(0, 0.3 * ln, -0.32 * gr), torso)
		hump.scale = Vector3(1.0, 1.3, 0.8)
	var front := 0.42 * ln + 0.55 * gr * chs            # chest front edge, body units
	var nk := _sh("neck")
	var up := _sh("neck_up", 0.9) - 0.22 * fierce      # predators carry the head low
	var nlen := 0.75 * nk
	var head_at: Vector3
	if nk > 0.05:
		var nbase := Vector3(0, by + 0.1 + 0.15 * (gr - 1.0), front - 0.18 * gr)
		var ndir := Vector3(0, sin(up), cos(up))
		var neck := _part(_capsule(0.21 * gr * lerpf(1.0, 0.8, clampf(nk - 1.0, 0.0, 1.0)), nlen + 0.42 * gr), _mat, nbase + ndir * nlen * 0.5)
		neck.rotation.x = PI / 2 - up
		head_at = nbase + ndir * (nlen + 0.12) + Vector3(0, 0, 0.12 * (gr - 1.0))
	else:
		head_at = Vector3(0, by + 0.08, front + 0.1)    # neckless: head sits on the chest (toads)
	head = Node3D.new()
	head.position = head_at
	add_child(head)
	var hs := _sh("head") * 1.2                          # stylised: bigger heads
	_hs = hs
	var skull := _part(_sphere(0.32 * hs), _mat, Vector3.ZERO, head)
	skull.scale = Vector3(0.95, 0.9, 1.1)
	var sn := _sh("snout")
	var snr := _sh("snout_r")
	_snout_front = (0.3 * (0.5 + 0.5 * sn) + 0.25 * sn) if sn > 0.05 else 0.3
	if sn > 0.05:
		_part(_capsule(0.15 * hs * snr, 0.5 * hs * sn), _mat, Vector3(0, -0.02 * hs, 0.3 * hs * (0.5 + 0.5 * sn)), head).rotation.x = PI / 2   # snout
	_jaw(head, Vector3(0, -0.14 * hs, 0.1 * hs), 0.42 * hs * maxf(sn, 0.5), 0.11 * hs * snr)
	_part(_sphere(0.09 * hs * snr), _accent, Vector3(0, -0.04 * hs, 0.3 * hs + 0.25 * hs * maxf(sn, 0.4)), head)   # nose
	_eye(head, Vector3(0.17 * hs, 0.1 * hs, 0.2 * hs), 0.075 * hs)
	_eye(head, Vector3(-0.17 * hs, 0.1 * hs, 0.2 * hs), 0.075 * hs)
	if _sh("ears", 0.0) > 0.0:
		var es := _sh("ears", 0.0)
		for sx in ([1.0] if shape.get("one_ear", false) else [-1.0, 1.0]):   # Veilmind: one piece missing
			var ear := _part(_capsule(0.06 * hs * es, 0.26 * hs * es), _mat, Vector3(sx * 0.2 * hs, 0.24 * hs, -0.04 * hs), head)
			ear.rotation = Vector3(-0.3, 0, -sx * 0.6)
			ear.scale = Vector3(1.0, 1.0, 0.45)
	# Ridge spines along the back.
	for i in 4:
		var sp := PrismMesh.new()
		sp.size = Vector3(0.05, 0.3, 0.25)
		_part(sp, _accent, Vector3(0, by + 0.48 * gr, (0.5 - i * 0.33) * ln))
	var tlen := 0.9 * _sh("tail")
	var tr := 0.16 * _sh("tail_r")
	tail = _part(_capsule(tr, maxf(tlen, tr * 2.0 + 0.05)), _mat, Vector3(0, by, -0.7 * ln - 0.4 * maxf(tlen / 0.9, 0.3)))
	tail.rotation.x = PI / 2.6
	if tlen > 0.2:
		_segment_tail(tlen, tr)
	var lr := 0.12 * _sh("leg_r")
	var lx := 0.3 * gr * _sh("stance")
	var lz := 0.55 * ln
	for x in [-lx, lx]:
		for z in [lz, -lz]:
			_leg(Vector3(x, 0.85 + lift, z), 0.85 + lift, lr)
	# Muscle: shoulder and haunch masses on fierce / heavy bodies (definition, not a balloon).
	var mu := maxf(fierce, _sh("muscle", 0.0))
	if mu > 0.3:
		for x2 in [-lx, lx]:
			var sh_m := _part(_sphere(0.24 * gr * (0.8 + 0.4 * mu)), _mat, Vector3(x2 * 1.05, by + 0.08 * gr, lz * 0.95))
			sh_m.scale = Vector3(0.75, 1.15, 1.0)
			var th_m := _part(_sphere(0.22 * gr * (0.8 + 0.4 * mu)), _mat, Vector3(x2 * 1.05, by - 0.02 * gr, -lz * 0.95))
			th_m.scale = Vector3(0.7, 1.1, 1.05)
	if _sh("wings", 0.0) > 0.0:                        # dragons: wings at the shoulders
		wing_rest = 0.55
		for side in [-1.0, 1.0]:
			_wing(side, Vector3(side * 0.32 * gr, by + 0.36 * gr, 0.32 * ln), _sh("wings", 0.0) * 1.6)
	if _sh("gliders", 0.0) > 0.0:
		_gliders(by + 0.05, ln, gr)


## M19: legless serpent / eel - a low body, a long segmented tail that the
## tail sway turns into a slither, a flat head with a jaw, a dorsal fin row.
func _build_serpent() -> void:
	# Proportions (M21): girth, len (tail length + segment count), fins (0 = none).
	var gr := _sh("girth")
	var ln := _sh("len")
	torso = _part(_capsule(0.3 * gr, 1.3), _mat, Vector3(0, 0.32 * gr, 0.1))
	torso.rotation.x = PI / 2
	head = Node3D.new()
	head.position = Vector3(0, 0.42, 0.95)
	add_child(head)
	var skull := _part(_sphere(0.27), _mat, Vector3.ZERO, head)
	skull.scale = Vector3(1.05, 0.75, 1.3)
	_jaw(head, Vector3(0, -0.1, 0.08), 0.38, 0.1)
	_eye(head, Vector3(0.15, 0.08, 0.18), 0.06)
	_eye(head, Vector3(-0.15, 0.08, 0.18), 0.06)
	for i in int(5 * _sh("fins")):
		var fin := PrismMesh.new()
		fin.size = Vector3(0.03, 0.22, 0.3)
		_part(fin, _accent, Vector3(0, 0.62, 0.55 - i * 0.28))
	tail = _part(_capsule(0.26 * gr, 1.0), _mat, Vector3(0, 0.3 * gr, -0.9))
	tail.rotation.x = PI / 2
	_segment_tail(1.1 * ln, 0.26 * gr, int(round(5 * ln)), lerpf(0.85, 0.92, clampf(ln - 1.0, 0.0, 1.0)))


func _build_biped() -> void:
	# Proportions: pitch (torso lean, 0.5 upright .. 1.3 level like a running
	# dinosaur), girth, chest, head, snout + snout_r, tail, legs + leg_r,
	# arm_r + arm_len.
	var gr := _sh("girth")
	var pitch := _sh("pitch", 0.5)
	torso = _part(_capsule(0.4 * gr, 1.2), _mat, Vector3(0, 1.5, 0))
	torso.rotation.x = pitch
	var fwd := Vector3(0, cos(pitch), sin(pitch))       # torso axis (toward the head)
	var top := Vector3(0, 1.5, 0) + fwd * 0.55
	var chs := lerpf(1.0, _sh("chest"), 0.5)
	if _sh("chest") != 1.0:
		var ch := _part(_sphere(0.42 * gr), _mat, top - fwd * 0.2 + Vector3(0, 0, 0.08))
		ch.scale = Vector3(1.1, 0.95, 0.9) * chs
	var shoulder_r := 0.42 * gr * chs
	var bneck := _part(_capsule(0.16 * gr, 0.5), _mat, top + Vector3(0, 0.2, 0.15))
	bneck.rotation.x = 0.7
	head = Node3D.new()
	var hunch := maxf(pitch - 0.6, 0.0)                 # hunched bodies carry the head forward, not up
	head.position = top + Vector3(0, 0.35 + 0.1 * (1.0 - pitch) + 0.3 * maxf(chs * gr - 1.0, 0.0) * (1.0 - hunch * 2.0) - hunch * 0.35, 0.3 + 0.15 * maxf(chs * gr - 1.0, 0.0) + hunch * 0.5)
	add_child(head)
	var hs := _sh("head") * 1.2                          # stylised: bigger heads
	_hs = hs
	_part(_sphere(0.28 * hs), _mat, Vector3.ZERO, head)
	var sn := _sh("snout")
	_snout_front = (0.25 * (0.5 + 0.5 * sn) + 0.22 * sn) if sn > 0.05 else 0.28
	if sn > 0.05:
		_part(_capsule(0.12 * hs * _sh("snout_r"), 0.45 * hs * sn), _mat, Vector3(0, -0.02 * hs, 0.25 * hs * (0.5 + 0.5 * sn)), head).rotation.x = PI / 2
	_jaw(head, Vector3(0, -0.12 * hs, 0.08 * hs), 0.36 * hs * maxf(sn, 0.5), 0.09 * hs * _sh("snout_r"))
	if _sh("eyes") > 0.0:                               # eyes 0 = a smudged, faceless head (the Faded)
		_eye(head, Vector3(0.14 * hs, 0.09 * hs, 0.18 * hs), 0.065 * hs * _sh("eyes"))
		_eye(head, Vector3(-0.14 * hs, 0.09 * hs, 0.18 * hs), 0.065 * hs * _sh("eyes"))
	if _sh("nose", 0.0) > 0.0:                         # long hooked nose (snatchkin)
		var nz := _part(_capsule(0.05 * hs, 0.28 * hs * _sh("nose", 0.0)), _mat, Vector3(0, -0.02 * hs, 0.26 * hs), head)
		nz.rotation.x = PI / 2 + 0.45
	if _sh("ears", 0.0) > 0.0:                         # bipeds: ears out to the sides (goblin) or up
		var es := _sh("ears", 0.0)
		var side_out := _sh("ear_out", 1.0)
		for sx in [-1.0, 1.0]:
			var ear := _part(_capsule(0.055 * hs * es, 0.3 * hs * es), _mat, Vector3(sx * 0.27 * hs, 0.05 * hs, -0.02 * hs), head)
			ear.rotation = Vector3(-0.25, 0, -sx * lerpf(0.4, 1.35, side_out))
			ear.scale = Vector3(1.0, 1.0, 0.4)
	var tlen := 1.3 * _sh("tail")
	# Tail root at the base of the torso; short tails tuck in (they still sway).
	var troot := Vector3(0, 1.5, 0) - fwd * 0.5
	var tk := clampf(_sh("tail"), 0.0, 1.0)
	tail = _part(_capsule(0.18 * gr, maxf(tlen, 0.4)), _mat, troot + Vector3(0, -0.15, -0.12 - 0.5 * tk))
	tail.rotation.x = PI / 2.4
	if tlen > 0.3:
		_segment_tail(tlen, 0.18 * gr)
	for x in [-0.25 * gr, 0.25 * gr]:
		_leg(Vector3(x, 1.1, 0.0), 1.1, 0.14 * _sh("leg_r"))
	var ar := 0.07 * _sh("arm_r")
	var al := 0.5 * _sh("arm_len")
	if _sh("wing_arms", 0.0) > 0.0:                    # wyverns: the wings are the arms
		wing_rest = 0.35
		for sx in [-1.0, 1.0]:
			_wing(sx, top + Vector3(sx * shoulder_r, 0.0, 0.0), _sh("wing_arms", 0.0) * 1.7)
		return
	if _sh("arms") <= 0.0:                              # plant monsters on a stem: no arms
		return
	var mu2 := maxf(fierce, _sh("muscle", 0.0))
	if mu2 > 0.5 and ar > 0.09:                         # brutes: deltoids over the shoulders
		for sx3 in [-1.0, 1.0]:
			var dm := _part(_sphere(ar * 1.7), _mat, top + Vector3(sx3 * (shoulder_r + ar * 0.2), 0.02, 0.02))
			dm.scale = Vector3(1.0, 0.85, 1.0)
	# Arms hang from shoulder pivots, hands slightly forward; arm_raise lifts
	# them toward the front (1.4 = reaching straight out, like a shambling walker).
	for sx in [-1.0, 1.0]:
		var sp := Node3D.new()
		sp.name = "Shoulder"
		sp.position = top + Vector3(sx * (shoulder_r + ar * 0.4), -0.05, 0.05)
		sp.rotation = Vector3(-0.25 - _sh("arm_raise", 0.0), 0, sx * 0.08)
		sp.set_meta("rest_x", sp.rotation.x)
		arms.append(sp)
		add_child(sp)
		var arm := _part(_capsule(ar, al + ar * 2.0), _mat, Vector3(0, -(al * 0.5 + ar * 0.5), 0), sp)
		_hand(arm, Vector3(0, -(al * 0.5 + ar), 0.02), ar)


func _build_flyer() -> void:
	# Proportions (M21): girth, upright (0 level .. 1 standing tall like an
	# owl), head, beak (length; hook bends it down), tail, legs.
	var gr := _sh("girth")
	var up := clampf(_sh("upright", 0.0), 0.0, 1.0)
	torso = _part(_capsule(0.35 * gr, 1.2), _mat, Vector3(0, 0.9 + up * 0.2, -up * 0.2))
	torso.rotation.x = PI / 2 * (1.0 - up * 0.75)
	head = Node3D.new()
	head.position = Vector3(0, 1.15 + up * 0.55, 0.75 - up * 0.6)
	add_child(head)
	var hs := _sh("head")
	_hs = hs
	_part(_sphere(0.26 * hs), _mat, Vector3.ZERO, head)
	_eye(head, Vector3(0.14 * hs, 0.08 * hs, 0.14 * hs), 0.06 * hs * _sh("eyes"))
	_eye(head, Vector3(-0.14 * hs, 0.08 * hs, 0.14 * hs), 0.06 * hs * _sh("eyes"))
	var bk := _sh("beak")
	var beak := PrismMesh.new()
	beak.size = Vector3(0.15 * hs, 0.35 * hs * bk, 0.15 * hs)
	var bm := _part(beak, _accent, Vector3(0, -0.05 * hs, (0.2 + 0.1 * bk) * hs), head)
	bm.rotation.x = PI / 2 + _sh("hook", 0.0)
	for side in [-1.0, 1.0]:
		_wing(side, Vector3(side * 0.3, 1.05, 0.05), 1.0)
	var tail := BoxMesh.new()
	tail.size = Vector3(0.5, 0.04, 0.6) * Vector3(1.0, 1.0, _sh("tail"))
	var tm := _part(tail, _accent, Vector3(0, 0.9 - up * 0.3, -0.85 - 0.3 * (_sh("tail") - 1.0) + up * 0.3))
	tm.rotation.x = -up * 0.9
	for x in [-0.15, 0.15]:
		_leg(Vector3(x, 0.6, 0.0), 0.55, 0.06)


## One bat-style wing (arm bone along the leading edge, finger struts, a
## translucent scalloped membrane on an inner and an outer joint) at `at`,
## `span` x the flyer's size. Used by flyers, winged quads and wyvern arms.
func _wing(side: float, at: Vector3, span: float) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = at
	pivot.scale = Vector3.ONE * span
	add_child(pivot)
	var feathered: bool = body_type == "flyer" and not shape.get("accent_wings", false)
	_part(_capsule(0.045, 0.9), _mat if feathered else _accent, Vector3(side * 0.42, 0.02, 0), pivot).rotation.z = PI / 2
	if feathered:
		_feathers(pivot, side, 0.84, 6, 0.42, 0.62)      # secondaries along the arm
	else:
		_part(_wing_membrane(side, 0.84, [0.0, -0.75, -0.85, -0.7], 0.0), _membrane_material(), Vector3.ZERO, pivot)
	var outer_j := Node3D.new()
	outer_j.name = "Outer"
	outer_j.position = Vector3(side * 0.84, 0, 0)
	pivot.add_child(outer_j)
	_part(_capsule(0.035, 0.85), _mat if feathered else _accent, Vector3(side * 0.4, 0.02, 0.03), outer_j).rotation.z = PI / 2 - side * 0.15
	if feathered:
		_feathers(outer_j, side, 0.82, 7, 0.62, 0.95, true)   # primaries fan out at the tip
	else:
		for f in 3:
			var strut := _part(_capsule(0.018, 0.85), _accent, Vector3.ZERO, outer_j)
			var fa := -0.35 - f * 0.42
			strut.position = Vector3(side * cos(fa) * 0.4, 0.015, sin(fa) * 0.4)
			strut.rotation = Vector3(0, -side * fa, PI / 2)
		_part(_wing_membrane(side, 0.82, [-0.7, -0.62, -0.42, -0.05], 0.06), _membrane_material(), Vector3.ZERO, outer_j)
	pivot.set_meta("outer", outer_j)
	wings.append(pivot)
	return pivot


var _feather_mat: StandardMaterial3D = null


## S38 bird wings: a row of overlapping flight feathers (flattened tapered
## blades) hanging back from a wing bone; `fan` spreads the primaries at the tip.
func _feathers(parent: Node3D, side: float, span: float, n: int, l0: float, l1: float, fan: bool = false) -> void:
	if _feather_mat == null:
		_feather_mat = StandardMaterial3D.new()
		_feather_mat.vertex_color_use_as_albedo = true
		_feather_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_feather_mat.roughness = 0.75
	var base := _mat.albedo_color if _mat.albedo_texture == null else skin_color()
	if skin_base.r >= 0.0:
		base = skin_base
	var tipc := base.darkened(0.45)
	if shape.has("feather_tip"):
		tipc = Color.html(str(shape["feather_tip"]))
	for k in n:
		var t := (float(k) + 0.5) / float(n)
		var x := side * span * t
		var ln := lerpf(l0, l1, t if fan else 0.5)
		var ang := (-0.15 - 0.55 * t) if fan else -0.1      # primaries rake back toward the tip
		var dirv := Vector3(side * sin(-ang) * 0.6, -0.02, -cos(ang))
		var w := 0.11 * (1.0 - 0.3 * t)
		var pts := [Vector3(x, 0.0, 0.0), Vector3(x, -0.005, 0.0) + dirv * ln * 0.35, Vector3(x, -0.01, 0.0) + dirv * ln * 0.75, Vector3(x, -0.02, 0.0) + dirv * ln]
		var fm := MeshInstance3D.new()
		fm.mesh = horn_mesh(pts, w, base, tipc, 8, 6)
		fm.scale = Vector3(1.0, 0.12, 1.0)                    # flattened into a blade
		fm.material_override = _feather_mat
		parent.add_child(fm)


## M21: flat glide membranes along the ribs (kite lizards); they flap with the wings.
func _gliders(y: float, ln: float, gr: float) -> void:
	for side in [-1.0, 1.0]:
		var pivot := Node3D.new()
		pivot.position = Vector3(side * 0.4 * gr, y, 0.0)
		add_child(pivot)
		var m := _part(_wing_membrane(side, 0.9 * _sh("gliders", 1.0), [0.55 * ln, 0.6 * ln, 0.1, -0.55 * ln], 0.0), _membrane_material(), Vector3(0, 0, 0.45 * ln), pivot)
		m.scale = Vector3(1.0, 1.0, 1.0)
		wings.append(pivot)


## M21 blob (Yolkling): one egg-shaped gel body with a lit yolk inside, eyes on
## the front, no legs - it bounces (the squash on landing does the rest).
func _build_blob() -> void:
	var gr := _sh("girth")
	torso = _part(_sphere(0.55 * gr), _mat, Vector3(0, 0.55 * gr, 0))
	torso.scale = Vector3(1.0, 1.2, 1.0)
	head = Node3D.new()
	head.position = Vector3(0, 0.8 * gr, 0.42 * gr)
	add_child(head)
	_hs = gr
	_eye(head, Vector3(0.15 * gr, 0.0, 0.02), 0.08 * gr)
	_eye(head, Vector3(-0.15 * gr, 0.0, 0.02), 0.08 * gr)
	var yolk := MeshInstance3D.new()
	yolk.mesh = _sphere(0.24 * gr)
	var ym := StandardMaterial3D.new()
	ym.albedo_color = _accent.albedo_color
	ym.emission_enabled = true
	ym.emission = _accent.albedo_color
	ym.emission_energy_multiplier = 1.4
	yolk.material_override = ym
	yolk.position = Vector3(0, 0.5 * gr, 0.05)
	yolk.set_meta("smooth_skin", true)        # not part of the smoothed body
	add_child(yolk)


## M21 elementals: pieces circling the body (glass shards, flames, raindrops,
## leaves) on a spinning ring; shape orbit = count, orbit_r = radius.
var orbit: Node3D = null
var orbit_speed := 0.8


func _orbiters(kind: String) -> void:
	var n := int(_sh("orbit", 10.0))
	var rr := 0.8 * _sh("orbit_r", 1.0)
	var y: float = (torso.position.y if torso else 1.0)
	orbit = Node3D.new()
	orbit.name = "Orbit"
	orbit.position = Vector3(0, y, 0)
	add_child(orbit)
	var rng := RandomNumberGenerator.new()
	rng.seed = 919
	var m: Material
	var mesh: Mesh
	match kind:
		"shards":
			m = _glass_material()
			var pm := PrismMesh.new()
			pm.size = Vector3(0.12, 0.4, 0.08)
			mesh = pm
		"flames":
			var fm := StandardMaterial3D.new()
			fm.albedo_color = Color(1.0, 0.55, 0.15)
			fm.emission_enabled = true
			fm.emission = Color(1.0, 0.45, 0.1)
			fm.emission_energy_multiplier = 3.0
			m = fm
			mesh = _sphere(0.09)
			orbit_speed = 1.8
		"drops":
			var dm := StandardMaterial3D.new()
			dm.albedo_color = Color(0.7, 0.85, 1.0, 0.7)
			dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			dm.roughness = 0.05
			m = dm
			mesh = _sphere(0.06)
			orbit_speed = 0.5
		_:   # leaves
			var lm := StandardMaterial3D.new()
			lm.albedo_color = Color(0.62, 0.55, 0.3)
			lm.cull_mode = BaseMaterial3D.CULL_DISABLED
			m = lm
			var qm := QuadMesh.new()
			qm.size = Vector2(0.16, 0.1)
			mesh = qm
			orbit_speed = 2.4
	for i in n:
		var a := TAU * float(i) / float(n) + rng.randf_range(-0.2, 0.2)
		var r := rr * rng.randf_range(0.75, 1.15)
		var pc := MeshInstance3D.new()
		pc.mesh = mesh
		pc.material_override = m
		pc.position = Vector3(cos(a) * r, rng.randf_range(-0.5, 0.7) * _sh("orbit_h", 1.0), sin(a) * r)
		pc.rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
		if kind == "flames":
			pc.scale = Vector3(1.0, 1.8, 1.0)
		orbit.add_child(pc)


func _build_insect() -> void:
	# Proportions: girth, abdomen (rear segment), thorax, head, legs_n (6 / 8),
	# legs (length), stance (spread), insect_wings (bees, flies).
	var gr := _sh("girth")
	var ab := _sh("abdomen")
	torso = _part(_sphere(0.5 * gr), _mat, Vector3(0, 0.7, -0.3 - 0.2 * (ab - 1.0)))
	torso.scale = Vector3(1.0, 0.7, 1.4) * ab
	_part(_sphere(0.35 * gr * _sh("thorax")), _accent, Vector3(0, 0.65, 0.45))
	head = Node3D.new()
	head.position = Vector3(0, 0.7, 0.85 + 0.1 * (_sh("thorax") - 1.0))
	add_child(head)
	var hs := _sh("head")
	_hs = hs
	_part(_sphere(0.22 * hs), _mat, Vector3.ZERO, head)
	_eye(head, Vector3(0.13 * hs, 0.06 * hs, 0.13 * hs), 0.08 * hs * _sh("eyes"))
	_eye(head, Vector3(-0.13 * hs, 0.06 * hs, 0.13 * hs), 0.08 * hs * _sh("eyes"))
	for x in [-0.12, 0.12]:
		var ant := _part(_capsule(0.02, 0.5), _accent, Vector3(x * hs, 0.25 * hs, 0.15 * hs), head)
		ant.rotation.x = -0.6
	var zs := [0.5, 0.1, -0.3] if int(_sh("legs_n", 6.0)) <= 6 else [0.55, 0.25, -0.05, -0.35]
	var lx := 0.4 * gr * _sh("stance")
	for x in [-lx, lx]:
		for z in zs:
			var l := _leg(Vector3(x, 0.65, z), 0.7, 0.05 * _sh("leg_r"))
			l.rotation.z = signf(x) * 0.6
	if _sh("insect_wings", 0.0) > 0.0:
		for side in [-1.0, 1.0]:
			var pv := Node3D.new()
			pv.position = Vector3(side * 0.2 * gr, 0.95, 0.35)
			add_child(pv)
			var wm := _part(_sphere(0.5 * _sh("insect_wings", 0.0)), _membrane_material(), Vector3(side * 0.45 * _sh("insect_wings", 0.0), 0, -0.15), pv)
			wm.scale = Vector3(1.0, 0.04, 0.45)
			wings.append(pv)


## speed01: 0 idle .. 1 full run; unconscious lays the body on its side.
## Called by the creature after landing; impact = downward speed (m/s).
func land(impact: float) -> void:
	squash = maxf(squash, clampf(impact / 18.0, 0.0, 0.35))


func _capture_rest() -> void:
	_anim_ready = true
	if torso:
		_torso_base = torso.position
		_torso_scale = torso.scale
	if head:
		_head_base = head.position
	if tail:
		_tail_base = tail.rotation


func animate(dt: float, speed01: float, unconscious: bool, flying: bool) -> void:
	if not _anim_ready:
		_capture_rest()
	_animate_extras(dt, speed01, unconscious, flying)
	if unconscious:
		rotation.z = lerpf(rotation.z, PI / 2, dt * 3.0)
		return
	_phase += dt * (2.0 + speed01 * 10.0)
	var swing := 0.15 + speed01 * 0.6
	for i in legs.size():
		var off := PI if (i % 2) == 1 else 0.0
		if body_type == "insect":
			off = PI * (i % 3) * 0.66
		var ground := 0.0 if flying else 1.0
		var ph := _phase + off
		var lift := maxf(0.0, sin(ph + PI * 0.5)) * (0.25 + speed01 * 0.9)     # knee folds on the swing
		var kn: Node3D = legs[i].get_meta("knee", null)
		if kn:
			kn.rotation.x = (0.12 + lift) * ground + (0.9 if flying else 0.0)
			legs[i].rotation.x = (sin(ph) * swing - (0.12 + lift) * 0.45) * ground - (0.5 if flying else 0.0)
		else:
			legs[i].rotation.x = sin(ph) * swing * ground
	for i in wings.size():
		var side := -1.0 if i == 0 else 1.0
		var wph := _phase * (1.6 if flying else 0.4)
		var flap := sin(wph) * (0.9 if flying else 0.1)
		wings[i].rotation.z = side * (flap + (0.0 if flying else wing_rest))
		var oj: Node3D = wings[i].get_meta("outer") if wings[i].has_meta("outer") else null
		if oj:
			# Outer panel lags the stroke (curls on the downbeat); at rest it folds back over the body.
			var fk := 0.0 if flying else 1.0
			oj.rotation.z = lerp_angle(oj.rotation.z, side * sin(wph - 0.8) * 0.55 * (1.0 - fk), clampf(dt * 10.0, 0.0, 1.0))
			oj.rotation.y = lerp_angle(oj.rotation.y, side * 2.4 * fk, clampf(dt * 6.0, 0.0, 1.0))
	if torso:
		torso.position.y = _torso_base.y + sin(_phase * 2.0) * 0.04 * speed01
	_idle_k = move_toward(_idle_k, 1.0 if idle_pose != "" else 0.0, dt * (0.8 if idle_pose == "sleep" else 2.5))
	if idle_pose == "sleep" or (_idle_k > 0.0 and _last_pose == "sleep"):
		# Lie down: legs fold under the body, which sinks onto them.
		for i in legs.size():
			var fold := (1.1 if i < 2 else -1.0) if body_type != "insect" else 0.5
			legs[i].rotation.x = lerpf(legs[i].rotation.x, fold, _idle_k)
			var kn2: Node3D = legs[i].get_meta("knee", null)
			if kn2:
				kn2.rotation.x = lerpf(kn2.rotation.x, -fold * 1.6 if i < 2 else 1.9, _idle_k)
	if idle_pose != "":
		_last_pose = idle_pose
	_apply_move_limbs(m_pose if not m_pose.is_empty() else {"w": 0.0, "s": 0.0})


var _last_pose := ""


## How far the body sinks when lying down (0 = standing).
func sleep_drop() -> float:
	return _idle_k * 0.42 * scale.y if _last_pose == "sleep" else 0.0


## Per-leg ground probes: each leg stretches / shortens so its foot reaches
## the terrain under it (single-segment legs, so a length change instead of
## two-bone IK). The foot sphere is counter-scaled so it stays round.
func _plant_feet(dt: float, active: bool) -> void:
	if leg_stretch.size() != legs.size():
		leg_stretch.resize(legs.size())
	for i in legs.size():
		var leg: Node3D = legs[i]
		var want := 1.0
		if active and leg.is_inside_tree():
			var rest := float(leg.get_meta("rest_len", 1.0))
			var top := leg.global_position
			var s := global_transform.basis.get_scale().y
			var foot_xz := leg.global_transform * Vector3(0, -rest, 0)
			var ground := GameData.height(foot_xz.x, foot_xz.z)
			want = clampf((top.y - ground) / maxf(rest * s, 0.01), LEG_MIN, LEG_MAX)
		var cur := lerpf(leg.scale.y, want, clampf(dt * 12.0, 0.0, 1.0))
		leg.scale.y = cur
		leg_stretch[i] = cur
		var foot = leg.get_meta("foot", null)
		if foot and is_instance_valid(foot):
			foot.scale.y = 1.0 / maxf(cur, 0.01)


## Breathing, head look-at, slope lean, landing squash, tail sway, feet.
func _animate_extras(dt: float, speed01: float, unconscious: bool, flying: bool) -> void:
	_plant_feet(dt, plant_feet and not flying and not unconscious and body_type != "insect" and idle_pose != "sleep")
	_breath += dt * lerpf(1.6, 4.5, speed01) * (0.55 if idle_pose == "sleep" else 1.0)
	var b := sin(_breath)
	if torso:
		var k := 1.0 + b * 0.025
		var sq := 1.0 - squash
		torso.scale = Vector3(_torso_scale.x * k * (1.0 + squash * 0.5), _torso_scale.y * k * sq, _torso_scale.z * k)
	squash = move_toward(squash, 0.0, dt * 1.2)
	if orbit:
		orbit.rotation.y += dt * orbit_speed * (1.0 + speed01)
		orbit.position.y += sin(_breath * 0.7) * dt * 0.05
	# Lean into the slope (not while flying or knocked out).
	var lean := 0.0 if (flying or unconscious) else 1.0
	flinch_amt = move_toward(flinch_amt, 0.0, dt * 3.5)
	windup_t = maxf(0.0, windup_t - dt)
	var mo := _move_pose(dt)
	var wk := 1.0 - windup_t / _windup_total if windup_t > 0.0 else 0.0
	var rear := -smoothstep(0.0, 0.7, wk) * 0.22 if windup_t > 0.0 and move_anim == "" else 0.0
	var recoil := -flinch_amt * 0.32 + rear + float(mo["pitch"])    # rock back (nose up); wind-up rears too
	var mk := 14.0 if move_anim != "" else 6.0
	rotation.x = lerp_angle(rotation.x, ground_pitch * lean + recoil, clampf(dt * (22.0 if flinch_amt > 0.05 else mk), 0.0, 1.0))
	rotation.y = lerp_angle(rotation.y, float(mo["yaw"]), clampf(dt * (30.0 if move_anim == "tail_slam" else 8.0), 0.0, 1.0)) if move_anim != "tail_slam" else float(mo["yaw"])
	position.z = lerpf(position.z, float(mo["lunge"]) * _hs * 0.8, clampf(dt * 16.0, 0.0, 1.0))
	if mo.has("roll"):
		rotation.z = float(mo["roll"])
	if not unconscious and not mo.has("roll"):
		rotation.z = lerp_angle(rotation.z, ground_roll * lean, clampf(dt * 6.0, 0.0, 1.0))
	position.y = lerpf(position.y, -squash * 0.4 - sleep_drop() + float(mo.get("hop", 0.0)), clampf(dt * 10.0, 0.0, 1.0))
	if head:
		var yaw := 0.0
		var pitch := sin(_phase * 0.5) * 0.05 + b * 0.02 - flinch_amt * 0.5 + float(mo["head"])
		match _last_pose if _idle_k > 0.0 else "":
			"graze":   # nose to the ground, chewing bob
				pitch += _idle_k * (0.75 + sin(_breath * 3.0) * 0.06)
			"sniff":   # quick dips and a sweep from side to side
				pitch += _idle_k * (0.45 + maxf(0.0, sin(_breath * 9.0)) * 0.12)
			"sleep":
				pitch += _idle_k * 0.3
		if look_at_world != Vector3.INF and not unconscious:
			var local: Vector3 = (head.get_parent() as Node3D).to_local(look_at_world) - _head_base
			yaw = clampf(atan2(local.x, local.z), -HEAD_YAW_MAX, HEAD_YAW_MAX)
			pitch += clampf(-atan2(local.y, Vector2(local.x, local.z).length()), -HEAD_PITCH_MAX, HEAD_PITCH_MAX)
		if _last_pose == "sniff" and _idle_k > 0.0:
			yaw += sin(_breath * 0.9) * 0.5 * _idle_k
		head.rotation.y = lerp_angle(head.rotation.y, yaw, clampf(dt * 5.0, 0.0, 1.0))
		head.rotation.x = lerp_angle(head.rotation.x, pitch, clampf(dt * (18.0 if move_anim != "" else 5.0), 0.0, 1.0))
	if tail and not (move_anim in ["tail_slam", "sting", "lash"]):
		tail.rotation.y = _tail_base.y + sin(_phase * 0.8 + 1.0) * lerpf(0.12, 0.35, speed01)
		tail.rotation.x = _tail_base.x + b * 0.04
		for k in tail_segs.size():
			(tail_segs[k] as Node3D).rotation.z = sin(_phase * 0.8 + 1.0 - (k + 1) * 0.9) * lerpf(0.18, 0.4, speed01)
	_animate_face(dt, unconscious)
	if jaw:
		bite_t = maxf(0.0, bite_t - dt)
		var open := (0.55 * sin(clampf(bite_t / 0.35, 0.0, 1.0) * PI)) + maxf(0.0, b) * 0.04
		if windup_t > 0.0:
			open = maxf(open, 0.22 * smoothstep(0.2, 1.0, 1.0 - windup_t / _windup_total))
		if move_anim in ["breath", "roar"] and strike_t > 0.0:
			open = maxf(open, 0.6)
		jaw.rotation.x = lerpf(jaw.rotation.x, open, clampf(dt * 20.0, 0.0, 1.0))


func _animate_face(dt: float, unconscious: bool) -> void:
	if eye_pivots.is_empty():
		return
	if unconscious or (idle_pose == "sleep" and _idle_k > 0.6):
		expression = "out"
	elif flinch_amt > 0.25:
		expression = "pain"
	elif aggressive or bite_t > 0.0:
		expression = "angry"
	else:
		expression = "calm"
	_blink_in -= dt
	if _blink_in <= 0.0 and expression != "out":
		_blink_t = 0.14
		blink_count += 1
		_blink_in = randf_range(2.0, 6.0)
	_blink_t = maxf(0.0, _blink_t - dt)
	var lid: float = {"calm": 1.0 - 0.28 * fierce, "angry": 0.55, "pain": 0.3, "out": 0.08}[expression]
	if _blink_t > 0.0:
		lid = 0.1
	var r := clampf(dt * 18.0, 0.0, 1.0)
	for e in eye_pivots:
		e.scale.y = lid if _blink_t > 0.0 else lerpf(e.scale.y, lid, r)
	var tilt: float = {"calm": 0.32 * fierce, "angry": 0.55, "pain": -0.3, "out": 0.0}[expression]
	for bp in brow_pivots:
		bp.rotation.z = lerpf(bp.rotation.z, tilt * signf(bp.position.x), r)
		bp.rotation.x = lerpf(bp.rotation.x, 0.3 if expression == "angry" else 0.18 * fierce, r)


## Death: swap every part to the dissolve shader (keeping its colour) and burn it away.
func dissolve(duration: float = 0.9) -> ShaderMaterial:
	var dm := ShaderMaterial.new()
	dm.shader = preload("res://assets/shaders/dissolve.gdshader")
	dm.set_shader_parameter("noise_tex", FX.dissolve_noise())
	dm.set_shader_parameter("albedo", skin_color())
	var accent_dm := dm.duplicate() as ShaderMaterial
	accent_dm.set_shader_parameter("albedo", _accent.albedo_color if _accent else Color(0.7, 0.7, 0.7))
	for mi in find_children("*", "MeshInstance3D", true, false):
		var src: Material = (mi as MeshInstance3D).material_override
		(mi as MeshInstance3D).material_override = accent_dm if src == _accent else dm
	var tw := create_tween().set_parallel(true)
	tw.tween_method(func(v: float): dm.set_shader_parameter("progress", v), 0.0, 1.0, duration)
	tw.tween_method(func(v: float): accent_dm.set_shader_parameter("progress", v), 0.0, 1.0, duration)
	set_meta("dissolving", true)
	return dm


# ------------------------------------------------------------------ silhouette extras

var extras_built: Array = []


var _stone_mat: StandardMaterial3D = null
var _glass_mat: StandardMaterial3D = null


func _stone_material() -> StandardMaterial3D:
	if _stone_mat == null:
		_stone_mat = StandardMaterial3D.new()
		_stone_mat.albedo_color = Color(0.46, 0.47, 0.44).lerp(_accent.albedo_color if _accent else Color.GRAY, 0.25)
		_stone_mat.roughness = 0.95
		preload("res://scripts/fx/surface_detail.gd").apply(_stone_mat, "chitin", 3.0)
	return _stone_mat


## Glassfallen glass: pale, glossy, lit from inside (shape glass_color, hex).
func _glass_material() -> StandardMaterial3D:
	if _glass_mat == null:
		var gc := Color.html(str(shape.get("glass_color", "#9fd8ff")))
		_glass_mat = StandardMaterial3D.new()
		_glass_mat.albedo_color = gc.lightened(0.3)
		_glass_mat.roughness = 0.08
		_glass_mat.metallic = 0.2
		_glass_mat.emission_enabled = true
		_glass_mat.emission = gc
		_glass_mat.emission_energy_multiplier = 1.6
		_glass_mat.rim_enabled = true
		_glass_mat.rim = 0.6
	return _glass_mat


# ------------------------------------------------------------------ horns (S37)

var _horn_mat: StandardMaterial3D = null

## Horn / tusk curves per style: 4 bezier control points in head-local units
## (x = the right-hand side; mirrored for the left), at head scale 1.
const HORN_STYLES := {
	"sweep": [Vector3(0.14, 0.2, 0.02), Vector3(0.3, 0.46, -0.08), Vector3(0.34, 0.58, -0.38), Vector3(0.28, 0.52, -0.66)],
	"curl": [Vector3(0.16, 0.18, 0.0), Vector3(0.46, 0.38, -0.24), Vector3(0.6, -0.16, -0.3), Vector3(0.38, -0.22, 0.14)],
	"bull": [Vector3(0.2, 0.17, 0.02), Vector3(0.52, 0.2, 0.06), Vector3(0.64, 0.4, 0.16), Vector3(0.56, 0.62, 0.26)],
	"hooks": [Vector3(0.1, 0.24, 0.0), Vector3(0.15, 0.56, -0.15), Vector3(0.22, 0.62, -0.46), Vector3(0.26, 0.36, -0.52)],
	"up": [Vector3(0.12, 0.22, 0.04), Vector3(0.18, 0.5, 0.02), Vector3(0.2, 0.7, -0.04), Vector3(0.16, 0.86, -0.1)],
}


func _horn_material() -> StandardMaterial3D:
	if _horn_mat == null:
		_horn_mat = StandardMaterial3D.new()
		_horn_mat.vertex_color_use_as_albedo = true
		_horn_mat.roughness = 0.42
		_horn_mat.metallic_specular = 0.6
		_horn_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _horn_mat


## A pair of horns (or tusks, or one nose horn) on the head, sized from the head
## scale and shape keys horn_len / horn_r; root in the accent colour fading to
## ivory at the tip.
func _horn_pair(style: String) -> void:
	var L := _hs * _sh("horn_len")
	var r0 := 0.07 * _hs * _sh("horn_r")
	var root := (_accent.albedo_color if _accent else Color(0.4, 0.35, 0.3)).darkened(0.35)
	var tip := Color(0.93, 0.89, 0.78)
	var pts: Array = []
	var sides := [-1.0, 1.0]
	if style == "nose":
		var f := _snout_front * _hs
		pts = [Vector3(0, 0.05 * _hs, f - 0.12 * _hs), Vector3(0, 0.32 * L, f + 0.02 * _hs), Vector3(0, 0.55 * L, f - 0.04 * _hs), Vector3(0, 0.7 * L, f - 0.16 * _hs)]
		sides = [1.0]
		r0 *= 1.5
	elif style == "tusks":
		var f2 := _snout_front * _hs
		pts = [Vector3(0.1 * _hs, -0.14 * _hs, f2 - 0.15 * _hs), Vector3(0.2 * L, -0.24 * L, f2 + 0.12 * L), Vector3(0.26 * L, 0.02 * L, f2 + 0.3 * L), Vector3(0.16 * L, 0.26 * L, f2 + 0.28 * L)]
		r0 *= 1.15
		tip = Color(0.96, 0.94, 0.86)
		root = tip.darkened(0.15)
	else:
		for c: Vector3 in HORN_STYLES.get(style, HORN_STYLES["sweep"]):
			pts.append(c * L)
		pts[0] = HORN_STYLES.get(style, HORN_STYLES["sweep"])[0] * _hs   # root stays on the skull
	for sx in sides:
		var mp: Array = []
		for c: Vector3 in pts:
			mp.append(Vector3(c.x * sx, c.y, c.z))
		var mi := MeshInstance3D.new()
		mi.mesh = horn_mesh(mp, r0, root, tip)
		mi.material_override = _horn_material()
		head.add_child(mi)


## Branching antlers: a main beam per side (up and back) with tines that
## fork forward off it; shape keys antler_len / antler_tines.
func _antlers() -> void:
	var L := _hs * _sh("antler_len")
	var r0 := 0.05 * _hs * _sh("horn_r")
	var col := (_accent.albedo_color if _accent else Color(0.8, 0.72, 0.58)).lerp(Color(0.72, 0.6, 0.44), 0.5)
	var tipc := col.lightened(0.35)
	var beam := [Vector3(0.12, 0.24, -0.02), Vector3(0.34, 0.6, -0.16), Vector3(0.5, 0.88, -0.3), Vector3(0.56, 1.08, -0.22)]
	var tines := int(_sh("antler_tines", 3.0))
	for sx in [-1.0, 1.0]:
		var bp: Array = []
		for i in 4:
			var c: Vector3 = beam[i] * (L if i > 0 else _hs)
			bp.append(Vector3(c.x * sx, c.y, c.z))
		var mi := MeshInstance3D.new()
		mi.mesh = horn_mesh(bp, r0, col, tipc)
		mi.material_override = _horn_material()
		head.add_child(mi)
		for k in tines:
			var t := 0.35 + 0.55 * float(k) / float(maxi(tines - 1, 1))
			var o := _bez(bp, t)
			var tl := 0.32 * L * (1.0 - 0.3 * t)
			var tp := [o, o + Vector3(0.04 * sx, 0.1, 0.12) * tl * 3.0, o + Vector3(0.06 * sx, 0.3, 0.2) * tl * 3.0, o + Vector3(0.05 * sx, 0.42, 0.14) * tl * 3.0]
			var ti := MeshInstance3D.new()
			ti.mesh = horn_mesh(tp, r0 * 0.6, col, tipc, 8, 7)
			ti.material_override = _horn_material()
			head.add_child(ti)


## A tube along a polyline with a radius per point (snail shells); vertex
## colour fades `c0` -> `c1` along it. Ends are left open (they sit in the body).
static func tube_mesh(path: PackedVector3Array, radii: PackedFloat32Array, c0: Color, c1: Color, sides: int = 12) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []
	var prev_n := Vector3.ZERO
	var n_pts := path.size()
	for i in n_pts:
		var tan := (path[mini(i + 1, n_pts - 1)] - path[maxi(i - 1, 0)]).normalized()
		var n := prev_n
		if n == Vector3.ZERO or absf(n.dot(tan)) > 0.95:
			n = tan.cross(Vector3.RIGHT if absf(tan.x) < 0.9 else Vector3.UP).normalized()
		n = (n - tan * n.dot(tan)).normalized()
		prev_n = n
		var b := tan.cross(n)
		var ring: Array = []
		var t := float(i) / float(maxi(n_pts - 1, 1))
		for k in sides:
			var a := TAU * float(k) / float(sides)
			var dirv := n * cos(a) + b * sin(a)
			ring.append([path[i] + dirv * radii[i] * (1.0 + 0.05 * sin(t * 90.0)), dirv, c0.lerp(c1, t)])
		rings.append(ring)
	for i in n_pts - 1:
		for k in sides:
			var k2 := (k + 1) % sides
			for v in [rings[i][k], rings[i + 1][k], rings[i + 1][k2], rings[i][k], rings[i + 1][k2], rings[i][k2]]:
				st.set_color(v[2])
				st.set_normal(v[1])
				st.add_vertex(v[0])
	return st.commit()


static func _bez(p: Array, t: float) -> Vector3:
	var u := 1.0 - t
	return p[0] * u * u * u + p[1] * 3.0 * u * u * t + p[2] * 3.0 * u * t * t + p[3] * t * t * t


## Tapered tube along a cubic bezier, closed to a point; vertex colour fades
## root -> tip (ridged a little for a horn's growth rings).
## Horns, claws, spines and fins come out the same for the same inputs, and a
## creature has a dozen of them (0.2 ms each in GDScript): build each once and
## share it. Spawning a creature went from ~8.7 to ~5.8 ms (perf.md S52).
static var _horns := {}
static var horns_built := 0               # tests


static func horn_mesh(p: Array, r0: float, root: Color, tip: Color, segs: int = 14, sides: int = 9) -> ArrayMesh:
	var key := var_to_str([p, r0, root, tip, segs, sides])
	var m: ArrayMesh = _horns.get(key)
	if m == null:
		if _horns.size() >= 2000:
			_horns.clear()                   # bred colours could otherwise grow it without end
		m = _horn_mesh(p, r0, root, tip, segs, sides)
		_horns[key] = m
		horns_built += 1
	return m


static func _horn_mesh(p: Array, r0: float, root: Color, tip: Color, segs: int = 14, sides: int = 9) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []
	var prev_n := Vector3.ZERO
	for i in segs + 1:
		var t := float(i) / float(segs)
		var c := _bez(p, t)
		var tan := (_bez(p, minf(t + 0.01, 1.0)) - _bez(p, maxf(t - 0.01, 0.0))).normalized()
		var n := prev_n
		if n == Vector3.ZERO or absf(n.dot(tan)) > 0.95:
			n = tan.cross(Vector3.UP if absf(tan.y) < 0.9 else Vector3.RIGHT).normalized()
		n = (n - tan * n.dot(tan)).normalized()       # parallel transport (no twisting)
		prev_n = n
		var b := tan.cross(n)
		var r := r0 * pow(1.0 - t, 0.8) * (1.0 + 0.06 * sin(t * 40.0)) + 0.003
		var ring: Array = []
		for k in sides:
			var a := TAU * float(k) / float(sides)
			var dir := n * cos(a) + b * sin(a)
			ring.append([c + dir * r, dir, root.lerp(tip, pow(t, 0.7))])
		rings.append(ring)
	for i in segs:
		for k in sides:
			var k2 := (k + 1) % sides
			for v in [rings[i][k], rings[i + 1][k], rings[i + 1][k2], rings[i][k], rings[i + 1][k2], rings[i][k2]]:
				st.set_color(v[2])
				st.set_normal(v[1])
				st.add_vertex(v[0])
	return st.commit()


## Species-specific parts from creatures.json "extras" (horns, horn, antlers,
## frill, crest, mane, tail_club, tail_spikes, wing_tips). Accent material.
func add_extras(list: Array) -> int:
	for e in list:
		var ok := true
		match str(e):
			"horns":
				ok = head != null
				if ok:
					_horn_pair(str(shape.get("horn_style", "sweep")))
			"tusks":
				ok = head != null
				if ok:
					_horn_pair("tusks")
			"horn":
				ok = head != null
				if ok:
					_horn_pair("nose")
			"antlers":
				ok = head != null
				if ok:
					_antlers()
			"frill":   # a fan of curved spines behind the head (S38: was a flat disc)
				ok = head != null
				if ok:
					var fr_n := 7
					var fl := 0.42 * _hs * _sh("frill_len", 1.0)
					var root := (_accent.albedo_color if _accent else Color.GRAY).darkened(0.2)
					for k in fr_n:
						var fa := lerpf(-1.15, 1.15, float(k) / float(fr_n - 1))
						var base := Vector3(sin(fa) * 0.2 * _hs, 0.1 * _hs + cos(fa) * 0.16 * _hs, -0.12 * _hs)
						var outd := Vector3(sin(fa), cos(fa) * 0.9 + 0.25, -0.55).normalized()
						var ln2 := fl * (1.0 - 0.25 * absf(fa))
						var pts := [base, base + outd * ln2 * 0.4, base + outd * ln2 * 0.8 + Vector3(0, 0, -0.04 * _hs), base + outd * ln2 + Vector3(0, -0.03 * _hs, -0.08 * _hs)]
						var fm := MeshInstance3D.new()
						fm.mesh = horn_mesh(pts, 0.03 * _hs, root, root.lightened(0.5), 8, 6)
						fm.material_override = _horn_material()
						head.add_child(fm)
			"shell":   # M19: domed carapace over the back (tortoise-like); wears the skin
				var ty: float = torso.position.y if torso else 1.0
				var sh := _part(_sphere(0.8), _mat, Vector3(0, ty + 0.12, 0))
				sh.scale = Vector3(0.95, 0.62, 1.2)
				var rim := MeshInstance3D.new()
				var rt := TorusMesh.new()
				rt.inner_radius = 0.7
				rt.outer_radius = 0.82
				rim.mesh = rt
				rim.material_override = _accent
				rim.position = Vector3(0, ty - 0.12, 0)
				rim.scale = Vector3(1.0, 0.6, 1.25)
				add_child(rim)
			"back_plates":   # M21: two rows of flat scutes down the back (crocodilians)
				var py: float = torso.position.y if torso else 1.0
				var pg := _sh("girth")
				var pl := _sh("len")
				for i in 7:
					for sx in [-1.0, 1.0]:
						var sc := BoxMesh.new()
						sc.size = Vector3(0.16, 0.07, 0.2) * pg
						var pz := (0.6 - i * 0.22) * pl
						var pc := _part(sc, _accent, Vector3(sx * 0.13 * pg, py + 0.4 * pg - absf(pz) * 0.05, pz))
						pc.rotation = Vector3(0.1, 0, -sx * 0.25)
			"sickle_claws":   # M21: one big curved claw on each foot (raptors)
				for lg in legs:
					var kn: Node3D = lg.get_meta("knee", null)
					if kn:
						var rl: float = float(lg.get_meta("rest_len", 1.0))
						var cp := [Vector3(0.0, -rl * 0.5, 0.05), Vector3(0.0, -rl * 0.5 + 0.12, 0.18), Vector3(0.0, -rl * 0.5 + 0.06, 0.32), Vector3(0.0, -rl * 0.5 - 0.06, 0.34)]
						var cl := MeshInstance3D.new()
						cl.mesh = horn_mesh(cp, 0.045, Color(0.22, 0.18, 0.15), Color(0.85, 0.8, 0.7), 10, 7)
						cl.material_override = _horn_material()
						kn.add_child(cl)
			"fork_tail":   # M21: a tail that splits into two tips
				if tail:
					var tt := tail_tip()
					var tlen := 0.5 * _sh("tail")
					for sx in [-1.0, 1.0]:
						var fp := [Vector3(0, -0.35, 0), Vector3(sx * 0.12, -0.55, 0), Vector3(sx * 0.3, -0.75 - tlen * 0.3, 0), Vector3(sx * 0.38, -0.95 - tlen * 0.4, 0)]
						var fk := MeshInstance3D.new()
						fk.mesh = horn_mesh(fp, 0.07 * _sh("tail_r"), _mat.albedo_color, _accent.albedo_color, 10, 8)
						fk.material_override = _horn_material()
						tt.add_child(fk)
				else:
					ok = false
			"sack":   # M21: an oversized patched sack on the back (snatchkin)
				var ty2: float = torso.position.y if torso else 1.0
				var sk := _part(_sphere(0.42), _accent, Vector3(0, ty2 + 0.25, -0.38))
				sk.scale = Vector3(1.0, 1.15, 0.85)
				_part(_capsule(0.06, 0.25), _accent, Vector3(0, ty2 + 0.72, -0.4))
			"stone_plates":   # M21: boulder plates on the shoulders and back (boulder troll)
				var srng := RandomNumberGenerator.new()
				srng.seed = 31
				var ty3: float = torso.position.y if torso else 1.0
				var sg := _sh("girth")
				for i in 7:
					var sx2 := -1.0 if i % 2 == 0 else 1.0
					var at := Vector3(sx2 * srng.randf_range(0.2, 0.4) * sg, ty3 + srng.randf_range(0.25, 0.55) * sg, srng.randf_range(-0.35, 0.05))
					if i == 6:
						at.x = 0.0
					var st := _part(_sphere(srng.randf_range(0.2, 0.3) * sg), _stone_material(), at)
					st.scale = Vector3(1.1, 0.75, 1.0)
					st.rotation = Vector3(srng.randf(), srng.randf(), srng.randf())
			"glass_core":   # M21 Glassfallen: a lit glass heart showing through the chest
				var ty4: float = torso.position.y if torso else 1.0
				var tz := 0.32 if body_type == "biped" else 0.55
				_part(_sphere(0.2 * _sh("girth")), _glass_material(), Vector3(0, ty4 + 0.18, tz))
			"glass_plates":   # M21 Glassfallen: cracked glass plates down the back that glow
				var ty5: float = torso.position.y if torso else 1.0
				for i in 6:
					var gp := PrismMesh.new()
					gp.size = Vector3(0.05, 0.34 - i * 0.02, 0.3)
					var gpm := _part(gp, _glass_material(), Vector3(0, ty5 + 0.44 * _sh("girth"), (0.55 - i * 0.24) * _sh("len")))
					gpm.rotation.z = (0.18 if i % 2 == 0 else -0.18)
			"gill_cap":   # M21: a walking mushroom's wide cap, gills underneath (Bloomshroom)
				var cr := 0.62 * _hs * _sh("cap", 1.0)
				var cap := CylinderMesh.new()
				cap.top_radius = cr * 0.35
				cap.bottom_radius = cr
				cap.height = 0.34 * cr
				cap.radial_segments = 20
				var cp := _part(cap, _mat, Vector3(0, 0.2 * _hs, -0.04), head)
				var dome := _part(_sphere(cr * 0.62), _mat, Vector3(0, 0.14 * cr, 0), cp)
				dome.scale = Vector3(1.0, 0.55, 1.0)
				for i in 18:
					var ga := TAU * float(i) / 18.0
					var gl := BoxMesh.new()
					gl.size = Vector3(0.02, 0.07 * cr, cr * 0.85)
					var g := _part(gl, _accent, Vector3(sin(ga) * cr * 0.5, -0.17 * cr, cos(ga) * cr * 0.5), cp)
					g.rotation.y = ga
			"leaf_crown":   # M21: a treant's crown of leaf cards on the head and shoulders (Archroot)
				var TS := preload("res://scripts/world/terrain_streamer.gd")
				var lm := ShaderMaterial.new()
				lm.shader = preload("res://assets/shaders/foliage_cards.gdshader")
				lm.set_shader_parameter("leaf_tex", load("res://assets/textures/foliage/leaf_card.png"))
				lm.set_shader_parameter("albedo", _accent.albedo_color)
				lm.set_shader_parameter("sway", 0.05)
				var crown := MeshInstance3D.new()
				var cs := _sh("crown", 1.0)
				crown.mesh = TS.card_crown(0.9 * _hs * cs, 0.6 * _hs * cs, int(70 * cs * cs), 5, 0.6 * _hs)
				crown.material_override = lm
				crown.position = Vector3(0, 0.5 * _hs, -0.15)
				head.add_child(crown)
			"flower_head":   # M21: a glass flower head around a toothed maw (Glassbloom)
				var gmat := _glass_material()
				for i in 9:
					var pa := TAU * float(i) / 9.0
					var pet := _part(_sphere(0.26 * _hs), gmat, Vector3(sin(pa) * 0.3 * _hs, cos(pa) * 0.3 * _hs, 0.02), head)
					pet.scale = Vector3(0.55, 1.0, 0.18)
					pet.rotation = Vector3(0.35, 0, -pa)
				_part(_sphere(0.14 * _hs), _accent, Vector3(0, 0, 0.12 * _hs), head)
			"root_feet":   # M21: roots spreading from each foot
				for lg in legs:
					var kn2: Node3D = lg.get_meta("knee", null)
					if kn2:
						var rl2: float = float(lg.get_meta("rest_len", 1.0))
						for k in 4:
							var ra := TAU * float(k) / 4.0 + 0.4
							var rp := [Vector3(0, -rl2 * 0.5 + 0.05, 0), Vector3(sin(ra) * 0.12, -rl2 * 0.5 - 0.02, cos(ra) * 0.12), Vector3(sin(ra) * 0.24, -rl2 * 0.5 - 0.06, cos(ra) * 0.24), Vector3(sin(ra) * 0.34, -rl2 * 0.5 - 0.08, cos(ra) * 0.34)]
							var rt := MeshInstance3D.new()
							rt.mesh = horn_mesh(rp, 0.05, _mat.albedo_color.darkened(0.2), _mat.albedo_color.darkened(0.45), 8, 7)
							rt.material_override = _horn_material()
							kn2.add_child(rt)
			"seed_ball":   # M21: a seed ball pushed ahead (Loam Roller)
				var sb := _part(_sphere(0.55 * _sh("ball", 1.0)), _stone_material(), Vector3(0, 0.55 * _sh("ball", 1.0), 1.55))
				sb.scale = Vector3(1.0, 0.95, 1.0)
			"orbit_shards", "orbit_flames", "orbit_drops", "orbit_leaves":
				_orbiters(str(e).trim_prefix("orbit_"))
			"dewlap":   # M21: a long straight fold hanging under the neck (Plumbline Ox)
				if head:
					var dl := _part(_capsule(0.1 * _hs, 0.7 * _hs), _mat, Vector3(0, -0.38 * _hs, -0.12 * _hs), head)
					dl.scale = Vector3(0.45, 1.0, 1.0)
			"nose_weight":   # M21: a brass plumb weight hung from the nose ring
				if head:
					var nm := StandardMaterial3D.new()
					nm.albedo_color = Color(0.78, 0.6, 0.3)
					nm.metallic = 0.85
					nm.roughness = 0.3
					var f3 := _snout_front * _hs
					var ring := MeshInstance3D.new()
					var tor := TorusMesh.new()
					tor.inner_radius = 0.035 * _hs
					tor.outer_radius = 0.05 * _hs
					ring.mesh = tor
					ring.material_override = nm
					ring.position = Vector3(0, -0.08 * _hs, f3)
					ring.rotation.x = PI / 2
					head.add_child(ring)
					var wt := MeshInstance3D.new()
					wt.mesh = _cone(0.05 * _hs, 0.14 * _hs)
					wt.material_override = nm
					wt.position = Vector3(0, -0.24 * _hs, f3)
					wt.rotation.x = PI
					head.add_child(wt)
			"throat_sac":   # M21: a red throat sac it booms with (Bellthroat Vulture)
				if head:
					var ts := _part(_sphere(0.2 * _hs), _accent, Vector3(0, -0.26 * _hs, 0.08 * _hs), head)
					ts.scale = Vector3(0.9, 1.1, 0.8)
			"gill_ruff":   # M21: gill fronds behind the head (Gill Otter)
				if head:
					for i in 10:
						var ga2 := -PI * 0.5 + PI * float(i) / 9.0
						var fr := _part(_capsule(0.03 * _hs, 0.3 * _hs), _accent, Vector3(cos(ga2) * 0.26 * _hs, sin(ga2) * 0.2 * _hs + 0.04, -0.12 * _hs), head)
						fr.rotation = Vector3(-0.9, 0, -cos(ga2) * 0.9)
			"half_mask":   # M21: a dark patch over exactly half the face (Halfmask Fox)
				if head:
					var hm := StandardMaterial3D.new()
					hm.albedo_color = Color(0.08, 0.07, 0.07)
					hm.roughness = 0.8
					var mk := _part(_sphere(0.3 * _hs), hm, Vector3(-0.06 * _hs, 0.04 * _hs, 0.07 * _hs), head)
					mk.scale = Vector3(0.55, 0.82, 0.95)
			"snail_shell":   # a coiled shell tube with one clean piece missing (Gapshell Snail)
				var sy: float = torso.position.y if torso else 0.4
				var gap := clampf(_sh("shell_gap", 0.45), 0.0, 1.0)
				var c0 := Vector3(0.0, sy + 0.62, -0.05)
				var pts_a := PackedVector3Array()
				var pts_b := PackedVector3Array()
				var rad_a := PackedFloat32Array()
				var rad_b := PackedFloat32Array()
				for i in 61:
					var t := float(i) / 60.0
					var ang := t * TAU * 2.2
					var rr := lerpf(0.5, 0.04, pow(t, 0.8))
					var pt := c0 + Vector3(lerpf(0.0, 0.16, t), sin(ang) * rr, cos(ang) * rr)
					var tr := lerpf(0.3, 0.03, pow(t, 0.75))
					if t < gap - 0.04:
						pts_a.append(pt); rad_a.append(tr)
					elif t > gap + 0.04:
						pts_b.append(pt); rad_b.append(tr)
				for pr in [[pts_a, rad_a], [pts_b, rad_b]]:
					if (pr[0] as PackedVector3Array).size() >= 2:
						var shm := MeshInstance3D.new()
						shm.mesh = tube_mesh(pr[0], pr[1], _accent.albedo_color.darkened(0.2), _accent.albedo_color.lightened(0.25))
						shm.material_override = _horn_material()
						add_child(shm)
			"eye_stalks":   # M21: two stalks with eyes on the ends (snails)
				if head:
					for sx in [-1.0, 1.0]:
						var stalk := _part(_capsule(0.035 * _hs, 0.4 * _hs), _mat, Vector3(sx * 0.1 * _hs, 0.3 * _hs, 0.05 * _hs), head)
						stalk.rotation = Vector3(-0.35, 0, -sx * 0.25)
						_eye(stalk, Vector3(0, 0.22 * _hs, 0), 0.06 * _hs)
			"quilt_scales":   # M21: rows of soft quilted plates over the back (Quilt Pangolin)
				var qy: float = torso.position.y if torso else 1.0
				var qg := _sh("girth")
				var ql := _sh("len")
				# Overlapping shingles: each row tilts back over the next, offset half a plate.
				for row in 8:
					var rk := 6 if row % 2 == 0 else 5
					for k in rk:
						var qa := -1.25 + 2.5 * (float(k) + (0.0 if row % 2 == 0 else 0.5)) / 5.0
						var qp := PrismMesh.new()
						qp.size = Vector3(0.3, 0.07, 0.34) * qg
						var qm := _part(qp, _accent, Vector3(sin(qa) * 0.45 * qg, qy + cos(qa) * 0.41 * qg, (0.7 - row * 0.2) * ql))
						qm.rotation = Vector3(0.35, 0, -qa)
			"bristles":   # S38: a crest of stiff dark hackles along the spine (boars, wolves)
				var bty: float = torso.position.y if torso else 1.0
				var bg := _sh("girth")
				var bl := _sh("len")
				var bc := _mat.albedo_color.darkened(0.55)
				for i in 11:
					var t := float(i) / 10.0
					var bz := lerpf(0.75, -0.55, t) * bl
					var bh := 0.22 * bg * _sh("bristle_len", 1.0) * (1.0 - 0.6 * absf(t - 0.3))
					var bb := Vector3(0, bty + 0.42 * bg + 0.06 * sin(t * PI), bz)
					var bp2 := [bb, bb + Vector3(0, bh * 0.5, -bh * 0.1), bb + Vector3(0, bh * 0.85, -bh * 0.3), bb + Vector3(0, bh, -bh * 0.5)]
					var bm := MeshInstance3D.new()
					bm.mesh = horn_mesh(bp2, 0.035 * bg, bc, bc.lightened(0.25), 6, 5)
					bm.material_override = _horn_material()
					add_child(bm)
			"rags":   # S38: torn cloth strips hanging from the shoulders and waist (the forgotten)
				var rty: float = torso.position.y if torso else 1.4
				var rm := StandardMaterial3D.new()
				rm.albedo_color = Color.html(str(shape.get("rag_color", "#3a3734")))
				rm.roughness = 0.95
				rm.cull_mode = BaseMaterial3D.CULL_DISABLED
				var rrng := RandomNumberGenerator.new()
				rrng.seed = 404
				for i in 14:
					var ra := TAU * float(i) / 14.0 + rrng.randf_range(-0.15, 0.15)
					var rlen := rrng.randf_range(0.35, 0.8)
					var strip := BoxMesh.new()
					strip.size = Vector3(rrng.randf_range(0.08, 0.16), rlen, 0.012)
					var rr2 := 0.46 * _sh("girth") + 0.03   # just outside the body surface
					var ry := rty + (0.35 if i % 2 == 0 else -0.25)
					var st2 := MeshInstance3D.new()
					st2.mesh = strip
					st2.material_override = rm
					# Placed through the torso's transform, so a hunched body keeps its rags on.
					var tpos := torso.transform * Vector3(cos(ra) * rr2 / torso.scale.x, (ry - rty) / torso.scale.y, sin(ra) * rr2 / torso.scale.z) if torso else Vector3(cos(ra) * rr2, ry, sin(ra) * rr2)
					st2.position = tpos - Vector3(0, rlen * 0.5, 0)
					st2.rotation = Vector3(rrng.randf_range(-0.12, 0.12), -ra + PI / 2, rrng.randf_range(-0.1, 0.1))
					add_child(st2)
			"back_grove":   # S38: small trees growing along the back (Worldroot Behemoth)
				var TS2 := preload("res://scripts/world/terrain_streamer.gd")
				var gy: float = torso.position.y if torso else 1.0
				var gg := _sh("girth")
				var gl := _sh("len")
				var lm2 := ShaderMaterial.new()
				lm2.shader = preload("res://assets/shaders/foliage_cards.gdshader")
				lm2.set_shader_parameter("leaf_tex", load("res://assets/textures/foliage/leaf_card.png"))
				lm2.set_shader_parameter("albedo", Color(0.2, 0.42, 0.14))
				lm2.set_shader_parameter("sway", 0.04)
				var bark := StandardMaterial3D.new()
				bark.albedo_color = Color(0.3, 0.22, 0.15)
				bark.roughness = 0.95
				for i in 5:
					var tz2 := lerpf(0.55, -0.6, float(i) / 4.0) * gl
					var tx2 := (0.12 if i % 2 == 0 else -0.14) * gg
					var th := 0.45 + 0.12 * float(i % 3)
					var trunk := MeshInstance3D.new()
					var tcm := CylinderMesh.new()
					tcm.top_radius = 0.03
					tcm.bottom_radius = 0.06
					tcm.height = th
					trunk.mesh = tcm
					trunk.material_override = bark
					trunk.position = Vector3(tx2, gy + 0.42 * gg + th * 0.5, tz2)
					add_child(trunk)
					var cr2 := MeshInstance3D.new()
					cr2.mesh = TS2.card_crown(0.3, 0.24, 28, 40 + i, 0.3)
					cr2.material_override = lm2
					cr2.position = Vector3(tx2, gy + 0.42 * gg + th + 0.12, tz2)
					add_child(cr2)
			"spine_dome":   # M21: a hedgehog's dome of spines over the back
				var dy: float = torso.position.y if torso else 1.0
				var rng := RandomNumberGenerator.new()
				rng.seed = 77
				var gr := _sh("girth")
				for i in 90:
					var u := rng.randf()
					var az := rng.randf() * TAU
					var el := acos(1.0 - u * 1.1)          # upper dome, a little past the sides
					var dir := Vector3(sin(el) * cos(az), cos(el), sin(el) * sin(az) * 1.25)
					var spn := _part(_cone(0.075, 0.55 * rng.randf_range(0.8, 1.2)), _accent, Vector3(0, dy, 0) + dir * Vector3(0.5, 0.48, 0.75) * gr)
					spn.basis = Basis(Quaternion(Vector3.UP, (dir + Vector3(0, 0, -0.35)).normalized()))   # point out, raked back
			"fungal_caps":   # M19: shelf mushrooms growing from the back
				var fy: float = torso.position.y if torso else 1.0
				for i in 4:
					var cap := _part(_sphere(0.2 - i * 0.03), _accent, Vector3((0.12 if i % 2 == 0 else -0.14), fy + 0.36 - i * 0.02, 0.45 - i * 0.3))
					cap.scale = Vector3(1.0, 0.32, 1.0)
					_part(_capsule(0.04, 0.16), _accent, Vector3(cap.position.x, fy + 0.26 - i * 0.02, cap.position.z))
			"crest":
				var cm := PrismMesh.new()
				cm.size = Vector3(0.05, 0.32, 0.5)
				if head: _part(cm, _accent, Vector3(0, 0.3, -0.05), head)
			"mane":
				for i in 5:
					var sm := _sphere(0.14 - i * 0.012)
					_part(sm, _accent, Vector3(0, (torso.position.y if torso else 1.0) + 0.42 - i * 0.03, 0.55 - i * 0.22))
			"tail_club":
				if tail:
					_part(_sphere(0.24), _accent, Vector3(0, -0.45, 0), tail_tip())
				else:
					ok = false
			"tail_spikes":
				if tail:
					for i in 3:
						var sp := PrismMesh.new()
						sp.size = Vector3(0.04, 0.2, 0.12)
						_part(sp, _accent, Vector3(0, -0.15 - i * 0.14, 0.1), tail).rotation.x = -PI / 2
				else:
					ok = false
			"wing_tips":
				for w in wings:
					for c in w.get_children():
						if c is MeshInstance3D and (c as MeshInstance3D).mesh is BoxMesh:
							var bx := (c as MeshInstance3D).mesh as BoxMesh
							var tip := BoxMesh.new()
							tip.size = Vector3(bx.size.x * 0.3, bx.size.y * 1.2, bx.size.z * 0.9)
							_part(tip, _accent, c.position + Vector3(signf(c.position.x) * bx.size.x * 0.4, 0, -bx.size.z * 0.1), w)
				ok = not wings.is_empty()
			_:
				ok = false
		if ok:
			extras_built.append(str(e))
	return extras_built.size()


## Mutated creatures: their accent glows faintly in a hue set by the mutation count.
func mutation_glow(mutations: int) -> void:
	if mutations <= 0:
		return
	_accent.emission_enabled = true
	_accent.emission = Color.from_hsv(fposmod(0.08 * mutations, 1.0), 0.8, 1.0)
	_accent.emission_energy_multiplier = clampf(0.25 + 0.15 * mutations, 0.25, 1.2)


# ------------------------------------------------------------------ saddle (M23)

var saddle: Node3D = null
var saddle_seat_h := 0.0      # saddle-local height of the seat top


## A fitted riding saddle: a cloth blanket draped over the back (follows the
## torso's cross-section, element-coloured with a gold hem), a girth strap
## round the belly, a leather seat with pommel and cantle, stirrups, buckles.
## Blanket and strap scale with the creature; the seat is rider-sized.
func add_saddle(cloth: Color, lift: float = 0.0) -> Node3D:
	remove_saddle()
	if torso == null:
		return null
	var ab: AABB = torso.transform * torso.get_aabb()
	var hw := ab.size.x * 0.5
	var hh := ab.size.y * 0.5
	var cy := ab.get_center().y
	var cz := ab.get_center().z + (ab.size.z * 0.06 if body_type == "quad" else 0.0)
	var sz := maxf(scale.x, 0.05)
	var rs := clampf(sqrt(sz), 0.9, 1.35) / sz          # body-local units per rider metre
	# Fit to the visible surface: the smooth skin's back (muscle, humps, chest)
	# is above and wider than the inner torso capsule.
	var band := maxf(ab.size.z, ab.size.y) * 0.12
	var prof := _back_profile(cz, band, cy)
	var tilt := 0.0
	if not prof.is_empty():
		var bottom := cy - hh
		var top_y := float(prof["top"])
		hw = clampf(float(prof["hw"]), hw, hw * 1.6)       # wings / arms don't widen the strap
		cy = (top_y + bottom) * 0.5
		hh = (top_y - bottom) * 0.5
		var pf := _back_profile(cz + band * 1.5, band * 0.6, cy - hh * 0.2)
		var pb := _back_profile(cz - band * 1.5, band * 0.6, cy - hh * 0.2)
		if not pf.is_empty() and not pb.is_empty():
			tilt = clampf(-atan2(float(pf["top"]) - float(pb["top"]), band * 3.0), -0.6, 0.6)
	saddle = Node3D.new()
	saddle.name = "Saddle"
	saddle.position = Vector3(0, cy, cz)
	saddle.rotation.x = tilt
	add_child(saddle)
	var out := 0.025 / sz + lift * 0.6                    # sit just outside the skin / fur
	var blanket_l := minf(0.95 * rs, ab.size.z * 0.55) if body_type != "biped" else minf(0.85 * rs, ab.size.y * 0.5)
	var cloth_m := StandardMaterial3D.new()
	cloth_m.albedo_color = cloth
	cloth_m.roughness = 0.85
	cloth_m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var hem_m := StandardMaterial3D.new()
	hem_m.albedo_color = Color(0.85, 0.66, 0.28)
	hem_m.metallic = 0.6
	hem_m.roughness = 0.4
	hem_m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var leather := StandardMaterial3D.new()
	leather.albedo_color = Color(0.3, 0.17, 0.09)
	leather.roughness = 0.55
	leather.metallic_specular = 0.6
	var dark_leather := StandardMaterial3D.new()
	dark_leather.albedo_color = Color(0.16, 0.09, 0.05)
	dark_leather.roughness = 0.6
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color(0.8, 0.62, 0.3)
	brass.metallic = 0.9
	brass.roughness = 0.3
	# Blanket: a sheet bent over the back, down to ~55 % of the flank.
	var drape := 1.15
	_arc_sheet(saddle, hw + out, hh + out, -drape, drape, blanket_l, cloth_m)
	for side in [-1.0, 1.0]:                              # gold hem along the lower edges
		var a0: float = side * drape
		_arc_sheet(saddle, hw + out * 1.6, hh + out * 1.6, minf(a0, a0 - side * 0.09), maxf(a0, a0 - side * 0.09), blanket_l * 1.02, hem_m)
	# Girth strap round the belly + a breast strap for quads.
	var strap_w := 0.07 * rs
	_arc_sheet(saddle, hw + out * 2.0, hh + out * 2.0, -PI, PI, strap_w, dark_leather, Vector3(0, 0, -blanket_l * 0.18))
	# Seat (rider-sized), sitting on the top of the back.
	var top := hh + out * 2.5
	var seat := Node3D.new()
	seat.position = Vector3(0, top, 0)
	seat.scale = Vector3.ONE * rs
	saddle.add_child(seat)
	var base := BoxMesh.new()
	base.size = Vector3(0.46, 0.08, 0.62)
	_part(base, leather, Vector3(0, 0.04, 0), seat)
	var pad := _capsule(0.2, 0.62)
	var pm := _part(pad, leather, Vector3(0, 0.08, 0), seat)
	pm.rotation.x = PI / 2
	pm.scale = Vector3(1.05, 0.45, 1.0)
	var cantle := _capsule(0.06, 0.42)
	var cm := _part(cantle, leather, Vector3(0, 0.17, -0.28), seat)
	cm.rotation = Vector3(0.35, 0, PI / 2)
	var pommel := CylinderMesh.new()
	pommel.top_radius = 0.035
	pommel.bottom_radius = 0.06
	pommel.height = 0.2
	_part(pommel, dark_leather, Vector3(0, 0.18, 0.3), seat).rotation.x = -0.35
	var knob := _sphere(0.045)
	_part(knob, brass, Vector3(0, 0.29, 0.34), seat)
	for side in [-1.0, 1.0]:
		var skirt := BoxMesh.new()                        # leather skirt flaps
		skirt.size = Vector3(0.025, 0.3, 0.42)
		var sk := _part(skirt, leather, Vector3(side * 0.25, -0.08, 0), seat)
		sk.rotation.z = side * 0.32
		var strap := BoxMesh.new()                        # stirrup leathers
		strap.size = Vector3(0.02, 0.55, 0.05)
		var st := _part(strap, dark_leather, Vector3(side * 0.31, -0.32, 0.06), seat)
		st.rotation.z = side * 0.14
		var ring := TorusMesh.new()                       # stirrup iron
		ring.inner_radius = 0.06
		ring.outer_radius = 0.085
		var rm := _part(ring, brass, Vector3(side * 0.35, -0.62, 0.06), seat)
		rm.rotation.z = PI / 2
		var buckle := BoxMesh.new()
		buckle.size = Vector3(0.012, 0.06, 0.06)
		_part(buckle, brass, Vector3(side * 0.27, -0.12, 0.06), seat)
	saddle_seat_h = top + 0.16 * rs
	return saddle


func remove_saddle() -> void:
	if saddle and is_instance_valid(saddle):
		saddle.queue_free()
	saddle = null


## A sheet bent along the ellipse (rx, ry) around the saddle origin from angle
## a0 to a1 (0 = top, +x side positive), `length` along z.
func _arc_sheet(parent: Node3D, rx: float, ry: float, a0: float, a1: float, length: float, mat: Material, off: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := maxi(4, int(absf(a1 - a0) * 8.0))
	var pts: Array = []
	for i in n + 1:
		var a := lerpf(a0, a1, float(i) / n)
		pts.append(Vector3(sin(a) * rx, cos(a) * ry, 0.0))
	for i in n:
		var p0: Vector3 = pts[i]
		var p1: Vector3 = pts[i + 1]
		var nrm := Vector3(p0.x / maxf(rx * rx, 1e-4), p0.y / maxf(ry * ry, 1e-4), 0).normalized()
		var hz := length * 0.5
		var q := [p0 + Vector3(0, 0, -hz), p1 + Vector3(0, 0, -hz), p1 + Vector3(0, 0, hz), p0 + Vector3(0, 0, hz)]
		for k in [0, 1, 2, 0, 2, 3]:
			st.set_normal(nrm)
			st.add_vertex(q[k] + off)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	parent.add_child(mi)
	return mi



## Highest point and half-width of the smooth skin in a slice around z = cz
## (only vertices above y_min, so hanging limbs don't count). {} = no skin.
func _back_profile(cz: float, band: float, y_min: float) -> Dictionary:
	for sk in get_children():
		if not (sk is Skeleton3D):
			continue
		for mi in sk.get_children():
			if not (mi is MeshInstance3D) or (mi as MeshInstance3D).mesh == null:
				continue
			var verts: PackedVector3Array = (mi as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var top := -INF
			var hw := 0.0
			for v in verts:
				if absf(v.z - cz) > band or v.y < y_min:
					continue
				if absf(v.x) < band:
					top = maxf(top, v.y)
				hw = maxf(hw, absf(v.x))
			if top > -INF:
				return {"top": top, "hw": hw}
	return {}