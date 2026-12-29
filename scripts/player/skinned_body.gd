extends "res://scripts/player/riftwalker_body.gd"
## Art pass (S34): the Riftwalker as a real skinned, animated character - the
## Kenney "Animated Characters Protagonists" model (CC0) with an original per-
## walker skin (tools/make_walker_skins.py, data/walker_looks.json) and its
## idle / walk / run / jump / attack / punch / shoot / crouch / death clips.
## Same API as the procedural rig (build, dress, set_held, swing, cast, roll,
## hurt, land, animate), so player.gd, outfits and tools work unchanged:
## hips / spine / head / arm_r / leg_l / grip are anchors that follow the
## skeleton's bones each frame in the model's orientation.

const KDIR := "res://assets/models/characters/kenney/"
const HEIGHT := 1.8                  # metres, top of head
const CLIPS := ["idle", "walk", "run", "jump", "attack", "punch", "shoot", "crouch", "death"]
const LOOPED := ["idle", "walk", "run"]

var walker_id := "kaelis"
var model: Node3D                    # the glTF instance (scaled)
var skel: Skeleton3D
var anim: AnimationPlayer
var clip := ""                       # clip playing now
var _bones := {}                     # anchor -> bone index
var _anchor_off := {}                # anchor -> offset in model space (metres)
var _anchor_scale := {}
var _scale := 0.48


static func available() -> bool:
	return ResourceLoader.exists(KDIR + "character-medium.glb") and ResourceLoader.exists(KDIR + "anims/idle.glb")


func build(cloak_color: Color) -> void:
	super.build(cloak_color)   # materials for outfits / tools (no geometry kept below)
	for c in get_children():
		c.free()
	var looks: Dictionary = GameData._load("walker_looks.json")
	var look: Dictionary = looks.get(walker_id, {})
	var ps = load(KDIR + str(look.get("model", "character-medium")) + ".glb")
	if not ps is PackedScene:
		ps = load(KDIR + "character-medium.glb")
	model = ps.instantiate()
	add_child(model)
	skel = model.find_child("Skeleton3D", true, false)
	var mi: MeshInstance3D = model.find_child("*", true, false) as MeshInstance3D
	for n in model.find_children("*", "MeshInstance3D", true, false):
		mi = n
	# Height from the bind pose (the T-pose mesh is ~3.76 units tall).
	var aabb := mi.get_aabb() if mi else AABB(Vector3.ZERO, Vector3(1, 3.76, 1))
	_scale = HEIGHT / maxf(aabb.size.y, 0.1)
	model.scale = Vector3.ONE * _scale
	model.rotation.y = PI    # the glTF faces -Z; the game's rigs face +Z
	_skin(mi, cloak_color)
	_build_anims()
	_make_anchors()
	play("idle")


## Walker skin on the model's material: albedo from skins/<walker>.png, a soft
## rim + a touch of subsurface so the stylised shapes read in any light.
func _skin(mi: MeshInstance3D, cloak_color: Color) -> void:
	if mi == null:
		return
	var m := StandardMaterial3D.new()
	var tex_path := KDIR + "skins/%s.png" % walker_id
	if ResourceLoader.exists(tex_path):
		m.albedo_texture = load(tex_path)
	elif ResourceLoader.exists(KDIR + "adventurer.png"):
		m.albedo_texture = load(KDIR + "adventurer.png")
	else:
		m.albedo_color = cloak_color
	m.roughness = 0.78
	m.rim_enabled = true
	m.rim = 0.35
	m.rim_tint = 0.4
	m.subsurf_scatter_enabled = true
	m.subsurf_scatter_strength = 0.12
	for s in mi.mesh.get_surface_count():
		mi.set_surface_override_material(s, m)
	_mats["body"] = m


## One AnimationPlayer holding every clip from the separate animation glTFs
## (same skeleton, so their tracks apply as they are).
func _build_anims() -> void:
	anim = AnimationPlayer.new()
	anim.name = "Anim"
	model.add_child(anim)
	anim.root_node = NodePath("..")
	var lib := AnimationLibrary.new()
	for c in CLIPS:
		var ps = load(KDIR + "anims/%s.glb" % c)
		if not ps is PackedScene:
			continue
		var inst: Node = ps.instantiate()
		var ap: AnimationPlayer = inst.find_child("AnimationPlayer", true, false)
		if ap:
			for an in ap.get_animation_list():
				if an.begins_with("0_") or an == "RESET":
					continue   # the exporter's targeting pose
				var a: Animation = ap.get_animation(an).duplicate()
				a.loop_mode = Animation.LOOP_LINEAR if c in LOOPED else Animation.LOOP_NONE
				lib.add_animation(c, a)
				break
		inst.free()
	anim.add_animation_library("", lib)


## Anchors for outfits / tools: plain nodes (not scaled with the model) that
## follow a bone's position every frame, in the model's facing.
func _make_anchors() -> void:
	# [bone, offset, scale]: outfit kit parts are placed for the procedural
	# rig (shoulders 0.66 above the spine origin, a small head), so the spine
	# anchor sits 0.6 below the upper chest and the head anchor is enlarged
	# for the big stylised head.
	var spec := {
		"hips": ["Hips", Vector3.ZERO, 1.0],
		"spine": ["UpperChest", Vector3(0, -0.6, 0), 1.0],
		"head": ["Head", Vector3(0, -0.06, 0), 1.6],
		"arm_r": ["RightArm", Vector3.ZERO, 1.0],
		"arm_l": ["LeftArm", Vector3.ZERO, 1.0],
		"leg_l": ["LeftUpLeg", Vector3.ZERO, 1.0],
		"leg_r": ["RightUpLeg", Vector3.ZERO, 1.0],
		"grip": ["RightHand", Vector3.ZERO, 1.0],
	}
	for k in spec:
		var n := Node3D.new()
		n.name = k.capitalize().replace(" ", "")
		add_child(n)
		set(k, n)
		_bones[k] = skel.find_bone(spec[k][0]) if skel else -1
		_anchor_off[k] = spec[k][1]
		_anchor_scale[k] = float(spec[k][2])
	cape = null
	elbow_r = arm_r
	elbow_l = arm_l
	knee_l = leg_l
	knee_r = leg_r
	_follow()


func _follow() -> void:
	if skel == null:
		return
	var mb := global_transform.basis.orthonormalized()
	for k in _bones:
		var bi: int = _bones[k]
		if bi < 0:
			continue
		var n: Node3D = get(k)
		var bt := skel.global_transform * skel.get_bone_global_pose(bi)
		if k == "grip":
			# Tool along the fist: the hand bone's frame, turned so the handle
			# points forward-up out of the closed hand.
			var hb := bt.basis.orthonormalized()
			n.global_transform = Transform3D(Basis(hb.x, hb.z, -hb.y).orthonormalized(), bt.origin)
		else:
			n.global_transform = Transform3D(mb.scaled(Vector3.ONE * float(_anchor_scale[k])), bt.origin + mb * _anchor_off[k])


func play(c: String, speed: float = 1.0, blend: float = 0.15) -> void:
	if anim == null or not anim.has_animation(c):
		return
	anim.speed_scale = speed
	if c != clip:
		clip = c
		anim.play(c, blend)


## Drive the character: picks the clip from the same state the procedural rig
## uses (attack / cast / roll / air / ride / run / walk / idle).
func animate(dt: float, ground_speed: float, on_floor: bool, vertical_speed: float = 0.0) -> void:
	if model == null:
		return
	attack_t = maxf(0.0, attack_t - dt)
	cast_t = maxf(0.0, cast_t - dt)
	land_t = move_toward(land_t, 0.0, dt * 4.0)
	hurt_t = maxf(0.0, hurt_t - dt)
	roll_t = maxf(0.0, roll_t - dt)
	# Forward somersault for the dodge roll on top of the crouch clip.
	var r := 1.0 - roll_t / ROLL_TIME if roll_t > 0.0 else 0.0
	model.rotation.x = -TAU * _ease(r) if roll_t > 0.0 else 0.0   # negated: the model is turned 180 degrees
	model.position.y = sin(r * PI) * 0.45 if roll_t > 0.0 else -land_t * 0.08
	model.rotation.z = hurt_t * 0.6 if hurt_t > 0.0 else 0.0
	if riding:
		pose = "ride"
		play("crouch", 0.0)
	elif roll_t > 0.0:
		pose = "roll"
		play("crouch", 1.5, 0.05)
	elif attack_t > 0.0:
		pose = "attack"
		var a := "punch" if held_id == "" else "attack"
		play(a, anim.get_animation(a).length / ATTACK_TIME if anim.has_animation(a) else 1.0, 0.05)
	elif cast_t > 0.0:
		pose = "cast"
		play("shoot", 1.6, 0.08)
	elif not on_floor:
		pose = "air"
		play("jump", 0.8 if vertical_speed > 0.0 else 0.4)
	elif ground_speed > 6.0:
		pose = "run"
		play("run", clampf(ground_speed / RUN_SPEED, 0.7, 1.5))
	elif ground_speed > 0.4:
		pose = "walk"
		play("walk", clampf(ground_speed / 3.2, 0.6, 1.6))
	else:
		pose = "idle"
		play("idle")
	_follow()
