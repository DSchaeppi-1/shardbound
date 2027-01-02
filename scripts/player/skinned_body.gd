extends "res://scripts/player/riftwalker_body.gd"
## Art pass (S34): the Riftwalker as a real skinned, animated character - the
## Kenney "Animated Characters Protagonists" model (CC0) recoloured per
## character at runtime (char_recolor.gdshader + the mask from
## tools/make_walker_skins.py; looks in data/walker_looks.json) and its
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
var look: Dictionary = {}            # {model, skin, hair, tunic, pants} hex; empty = walker_looks[walker_id]
static var _lib: AnimationLibrary = null   # shared by every skinned character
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


## A deterministic look for an NPC / citizen from the walker_looks.json
## "_people" palette (tunic = their build colour unless `tunic` is given).
static func random_look(seed_v: int, tunic := "") -> Dictionary:
	var pal: Dictionary = GameData._load("walker_looks.json").get("_people", {})
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var pick := func(k: String, fb: String) -> String:
		var a: Array = pal.get(k, [fb])
		return str(a[rng.randi() % a.size()])
	var lk := {"model": pick.call("models", "character-medium"), "skin": pick.call("skins", "#e0a47c"),
		"hair": pick.call("hairs", "#3b2416"), "pants": pick.call("pants", "#2e2622")}
	if tunic != "":
		lk["tunic"] = tunic
	var she := str(lk["model"]).ends_with("feminine")
	lk["cut"] = Wardrobe.HAIR[rng.randi() % Wardrobe.HAIR.size()] if not she else ["long", "bun", "ponytail", "braid", "braids", "bob", "curls", "full", "short"][rng.randi() % 9]
	if not she:
		lk["beard"] = Wardrobe.BEARDS[rng.randi() % Wardrobe.BEARDS.size()]
	lk["w"] = [0.86, 0.92, 1.0, 1.0, 1.06, 1.14, 1.26][rng.randi() % 7]
	lk["h"] = rng.randf_range(0.9, 1.1)
	return lk


## A humanoid body for NPCs / citizens / peers: skinned with `lk` when the
## model is there and Settings "character_model" isn't "classic", else the
## procedural rig. Call build() on the result as before.
static func create(lk: Dictionary) -> Node3D:
	if str(Settings.get_value("character_model")) != "classic" and available():
		var sb = load("res://scripts/player/skinned_body.gd").new()
		sb.look = lk
		return sb
	return load("res://scripts/player/riftwalker_body.gd").new()


func build(cloak_color: Color) -> void:
	build_mats(cloak_color)    # materials for outfits / tools (the primitive rig is not built: ~4 ms a citizen)
	for c in get_children():
		c.free()
	if look.is_empty():
		look = GameData._load("walker_looks.json").get(walker_id, {})
	var ps = _model(str(look.get("model", "character-medium")))
	if not ps is PackedScene:
		ps = _model("character-medium")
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
	_skin(mi, cloak_color)
	_build_anims()
	_make_anchors()
	play("idle")


static var _skin_res: Array = []
static var _models: Dictionary = {}


## Model scenes stay loaded: unloaded with the last citizen wearing one, they came
## back with new meshes, so Wardrobe's shaped-body cache (keyed by mesh) missed.
static func _model(id: String) -> Variant:
	if not _models.has(id):
		_models[id] = load(KDIR + id + ".glb")
	return _models[id]


## The base skin recoloured for this character (skin / hair / tunic /
## trousers); the tunic defaults to the build colour as a dyed fabric.
func _skin(mi: MeshInstance3D, cloak_color: Color) -> void:
	if mi == null:
		return
	if _skin_res.is_empty():               # held here: when the last citizen went, they were read again (~8 ms)
		_skin_res = [load("res://assets/shaders/char_recolor.gdshader"), load(KDIR + "adventurer.png"), load(KDIR + "adventurer_mask.png")]
	var m := ShaderMaterial.new()
	m.shader = _skin_res[0]
	m.set_shader_parameter("base_tex", _skin_res[1])
	m.set_shader_parameter("mask_tex", _skin_res[2])
	var g := (cloak_color.r + cloak_color.g + cloak_color.b) / 3.0
	var mix := float(look.get("tunic_mix", 0.7))
	var dyed := Color(cloak_color.r * 0.8 + g * 0.2, cloak_color.g * 0.8 + g * 0.2, cloak_color.b * 0.8 + g * 0.2) * mix + Color(0.1, 0.1, 0.1) * (1.0 - mix)
	m.set_shader_parameter("skin_col", Color.html(str(look.get("skin", "#e0a47c"))))
	m.set_shader_parameter("hair_col", Color.html(str(look.get("hair", "#4a2218"))))
	m.set_shader_parameter("tunic_col", Color.html(str(look["tunic"])) if look.has("tunic") else dyed)
	m.set_shader_parameter("pants_col", Color.html(str(look.get("pants", "#2e2622"))))
	if str(look.get("model", "")).ends_with("feminine"):
		m.set_shader_parameter("soft_face", 1.0 if look.has("eyes") else 0.5)
	for s in mi.mesh.get_surface_count():
		mi.set_surface_override_material(s, m)
	_mats["body"] = m
	mesh_node = mi
	if look.has("eyes") or int(look.get("tattoo", 0)) > 0:
		m.set_shader_parameter("face_tex", WalkerLook.face_layer(look))
		m.set_shader_parameter("face_rect", Vector4(WalkerLook.FACE_RECT.position.x, WalkerLook.FACE_RECT.position.y, WalkerLook.FACE_RECT.size.x, WalkerLook.FACE_RECT.size.y))
		m.set_shader_parameter("face_on", 1.0)
	if skel:
		if look.has("body"):
			mi.mesh = WalkerLook.shaped_body(mi.mesh, mi.skin, WalkerLook.body_of(look))
		else:
			mi.mesh = Wardrobe.shaped(mi.mesh, mi.skin, float(look.get("w", 1.0)))
		if look.has("head"):
			var hs := WalkerLook.HeadShape.new()
			var sc: Array = WalkerLook.pick("heads", int(look["head"]) - 1).get("scale", [1, 1, 1])
			hs.scale_v = Vector3(float(sc[0]), float(sc[1]), float(sc[2]))
			hs.name = "HeadShape"
			skel.add_child(hs)
		_groom(m)


## Hair cut and beard from the look ("cut", "beard"), as real shapes on the head.
func _groom(m: ShaderMaterial) -> void:
	var cut := str(look.get("cut", ""))
	if cut != "":
		m.set_shader_parameter("bald", 1.0 if cut in ["bald", "mohawk"] else (0.5 if cut == "ring" else 0.0))
	var chin := str(look.get("beard", ""))
	m.set_shader_parameter("stubble", 0.32 if chin != "" and chin != "moustache" else 0.0)
	var h := StandardMaterial3D.new()
	h.albedo_color = Color.html(str(look.get("hair", "#4a2218")))
	h.roughness = 0.7
	h.rim_enabled = true
	h.rim = 0.2
	h.cull_mode = BaseMaterial3D.CULL_DISABLED
	if cut != "" and cut != "bald":
		hair_node = _on_bone("Head", Wardrobe.hair(mesh_node, cut, _head(), _scale), h, Vector3.ZERO)
	if chin != "" and chin != "stubble":
		beard_node = _on_bone("Head", Wardrobe.beard(mesh_node, chin, _head(), _scale), h, Vector3.ZERO)


var hair_node: Node3D = null
var beard_node: Node3D = null


# ------------------------------------------------------------------ gear (wardrobe.gd)

const Wardrobe := preload("res://scripts/player/wardrobe.gd")
const WalkerLook := preload("res://scripts/player/walker_look.gd")
var mesh_node: MeshInstance3D
var bare := false                    # painted clothes off: linen underwear and whatever is worn


## Show this character in exactly what they wear ({slot: item id}). Under it is
## always plain linen underwear, painted on by the body shader itself: a
## sleeveless undershirt and shorts to the knee.
func wear(gear: Dictionary) -> void:
	if mesh_node == null or skel == null:
		return
	if not bare:
		bare = true
		(_mats["body"] as ShaderMaterial).set_shader_parameter("bare", 1.0)
	for slot: String in ["legs", "chest", "feet", "hands", "head", "offhand", "neck"]:
		var id := str(gear.get(slot, ""))
		if worn.get(slot, "") == id:
			continue
		worn[slot] = id
		for n: Node in _worn_nodes.get(slot, []):
			n.queue_free()
		_worn_nodes[slot] = _put_on(slot, id) if id != "" else []
	if hair_node:                                # a helmet flattens the lot; a headband doesn't
		hair_node.visible = (worn.get("head", "") == "" or Wardrobe.look_of(str(GameData.items.get(worn["head"], {}).get("set", ""))).get("parts", {}).get("head", ["x"])[0] in ["band", "halo"])


func _put_on(slot: String, id: String) -> Array:
	var it: Dictionary = GameData.items.get(id, {})
	if slot == "offhand":
		return _offhand(id)
	if slot == "neck":
		return _pendant(it)
	var look := Wardrobe.look_of(str(it.get("set", "")))
	var out: Array = []
	if slot != "head":
		var shell := MeshInstance3D.new()
		shell.name = "Worn_" + slot
		shell.mesh = Wardrobe.cut(mesh_node, slot, look, (float(Wardrobe.GROW[slot]) + float(look.get("metal", 0.0)) * 0.008) / _scale)
		shell.skin = mesh_node.skin
		mesh_node.get_parent().add_child(shell)
		shell.skeleton = shell.get_path_to(skel)
		shell.material_override = Wardrobe.cloth(look)
		out.append(shell)
	for part: String in (look.get("parts", {}) as Dictionary).get(slot, []):
		out.append_array(_hard(part, look))
	return _joined(out)


## The hard parts of a slot, one mesh a bone instead of one a rivet.
func _joined(parts: Array) -> Array:
	var out: Array = []
	var by := {}                       # bone -> [attachments]
	for n: Node3D in parts:
		if n is BoneAttachment3D and n.get_child_count() == 1 and n.get_child(0) is MeshInstance3D and n.get_child(0).get_child_count() == 0:
			by.get_or_add((n as BoneAttachment3D).bone_name, []).append(n)
		else:
			out.append(n)
	for b: String in by:
		var list: Array = by[b]
		var tools := {}                # material -> SurfaceTool
		for n: Node3D in list:
			var mi := n.get_child(0) as MeshInstance3D
			for s in mi.mesh.get_surface_count():
				var m: Material = mi.material_override if mi.material_override else mi.mesh.surface_get_material(s)
				var st: SurfaceTool = tools.get(m)
				if st == null:
					st = SurfaceTool.new()
					st.begin(Mesh.PRIMITIVE_TRIANGLES)
					tools[m] = st
				st.append_from(mi.mesh, s, mi.transform)
		var mesh := ArrayMesh.new()
		for m: Material in tools:
			(tools[m] as SurfaceTool).commit(mesh)
			mesh.surface_set_material(mesh.get_surface_count() - 1, m)
		var keep: Node3D = list[0]
		var one := keep.get_child(0) as MeshInstance3D
		one.mesh = mesh
		one.material_override = null
		one.transform = Transform3D.IDENTITY
		for n: Node3D in list.slice(1):
			n.free()
		out.append(keep)
	return out


## A node on a bone, placed in the T-pose the mesh was made in: `off` is in
## metres from the joint (x = the character's left, y up, z forward).
func _on_bone(bone: String, mesh: Mesh, mat: Material, off: Vector3, rot := Vector3.ZERO, scl := Vector3.ONE) -> Node3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	return _hang_on(bone, mi, off, rot, scl)


## Any node at a bone: offset and turn as seen in the T-pose, in metres.
func _hang_on(bone: String, mi: Node3D, off: Vector3, rot := Vector3.ZERO, scl := Vector3.ONE) -> Node3D:
	var at := BoneAttachment3D.new()
	at.bone_name = bone
	skel.add_child(at)
	var bind := Transform3D.IDENTITY
	for i in mesh_node.skin.get_bind_count():
		if str(mesh_node.skin.get_bind_name(i)) == bone:
			bind = mesh_node.skin.get_bind_pose(i)
	var joint := bind.affine_inverse().origin
	mi.transform = bind * Transform3D(Basis.from_euler(rot).scaled_local(scl / _scale), joint + off / _scale)
	at.add_child(mi)
	return at


## Head size in metres: helmets fit every model.
func _head() -> AABB:
	if _head_box.size == Vector3.ZERO:
		var a: Array = mesh_node.mesh.surface_get_arrays(0)
		var pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
		var wts: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
		var per := bones.size() / pos.size()
		var first := true
		for i in pos.size():
			for j in per:
				if wts[i * per + j] > 0.6 and str(mesh_node.skin.get_bind_name(bones[i * per + j])) == "Head":
					_head_box = AABB(pos[i], Vector3.ZERO) if first else _head_box.expand(pos[i])
					first = false
		var joint := Vector3.ZERO
		for i in mesh_node.skin.get_bind_count():
			if str(mesh_node.skin.get_bind_name(i)) == "Head":
				joint = mesh_node.skin.get_bind_pose(i).affine_inverse().origin
		_head_box = AABB((_head_box.position - joint) * _scale, _head_box.size * _scale)
	return _head_box

var _head_box := AABB()


func _hard(part: String, look: Dictionary) -> Array:
	var base: Material = Wardrobe.hard(look, "base")
	var trim: Material = Wardrobe.hard(look, "trim")
	var glow: Material = Wardrobe.hard(look, "glow") if look.has("glow") else trim
	var h := _head()
	var c := h.get_center()
	var r := h.size * 0.5
	var fit := Vector3(r.x, r.y, r.z)
	var out: Array = []
	match part:
		"band":
			out.append(_on_bone("Head", Wardrobe.torus(0.96, 1.08), base, c + Vector3(0, r.y * 0.28, 0), Vector3(-0.08, 0, 0), Vector3(fit.x, 0.12, fit.z)))
		"wings":                      # feathers swept back from the temples
			for sx: float in [-1.0, 1.0]:
				for k in 4:
					out.append(_on_bone("Head", _blade_mesh(0.05, 0.24 - k * 0.03, 0.012), trim, Vector3(c.x + sx * r.x * 1.08, c.y + r.y * (0.42 - k * 0.12), c.z + r.z * (0.25 - k * 0.12)), Vector3(-0.5 - k * 0.28, 0, -sx * (0.2 + k * 0.05))))
		"antlers":
			for sx: float in [-1.0, 1.0]:
				for k: Array in [[1.0, 0.8, 0.13, 0.7, 0.026], [1.35, 1.1, 0.15, 0.25, 0.021], [1.5, 1.42, 0.13, -0.25, 0.015], [1.6, 0.98, 0.1, 1.2, 0.014]]:
					out.append(_on_bone("Head", _cone(k[4], k[2]) if k[4] < 0.016 else _cyl(k[4] * 0.75, k[4], k[2]), trim, Vector3(c.x + sx * r.x * k[0], c.y + r.y * k[1], c.z), Vector3(0, 0, -sx * k[3])))
		"goggles":
			for sx: float in [-1.0, 1.0]:
				out.append(_on_bone("Head", _cyl(0.05, 0.055, 0.045), trim, Vector3(c.x + sx * r.x * 0.42, c.y + r.y * 0.5, c.z + r.z * 1.04), Vector3(PI * 0.5 - 0.25, 0, 0)))
				out.append(_on_bone("Head", _cyl(0.038, 0.038, 0.05), glow, Vector3(c.x + sx * r.x * 0.42, c.y + r.y * 0.5, c.z + r.z * 1.05), Vector3(PI * 0.5 - 0.25, 0, 0)))
			out.append(_on_bone("Head", _box(Vector3(0.05, 0.02, 0.02)), trim, Vector3(c.x, c.y + r.y * 0.5, c.z + r.z * 1.06)))
		"caps":                       # mushrooms: on the crown and the shoulders
			for k in 5:
				var am := TAU * k / 5.0 + 0.6
				var qm := Vector3(c.x + cos(am) * r.x * 0.55, c.y + r.y * (0.98 - 0.1 * (k % 2)), c.z + sin(am) * r.z * 0.5)
				out.append(_on_bone("Head", _cyl(0.012, 0.016, 0.07), Wardrobe.hard({"base": "#e2d9bf"}, "base"), qm + Vector3(0, 0.02, 0)))
				out.append(_on_bone("Head", Wardrobe.dome(1.0), glow if k % 2 else trim, qm + Vector3(0, 0.05, 0), Vector3(cos(am) * 0.2, 0, 0), Vector3(0.05, 0.035, 0.05)))
		"shoulder_caps":
			for side: String in ["Left", "Right"]:
				var ss := 1.0 if side == "Left" else -1.0
				for k in 3:
					out.append(_on_bone(side + "Arm", Wardrobe.dome(1.0), [trim, base, glow][k], Vector3(ss * (0.0 + k * 0.05), 0.05 - k * 0.006, 0.03 - k * 0.03), Vector3(0, 0, -ss * 0.3), Vector3(0.075 - k * 0.015, 0.05, 0.075 - k * 0.015)))
		"halo":                       # a coin-edged circlet
			out.append(_on_bone("Head", Wardrobe.torus(0.97, 1.1), trim, c + Vector3(0, r.y * 0.36, 0), Vector3(-0.08, 0, 0), Vector3(fit.x * 1.03, 0.3, fit.z * 1.05)))
			for k in 7:
				var ah := (float(k) - 3.0) * 0.36
				out.append(_on_bone("Head", _cyl(0.026, 0.026, 0.01), trim, Vector3(c.x + sin(ah) * r.x * 1.1, c.y + r.y * 0.56, c.z + cos(ah) * r.z * 1.12), Vector3(PI * 0.5, 0, 0) + Vector3(0, ah, 0)))
		"flames":
			for k in 7:
				var af := (float(k) - 3.0) * 0.4
				out.append(_on_bone("Head", _cone(0.03, 0.2 - absf(k - 3.0) * 0.025), glow if k % 2 else base, Vector3(c.x + sin(af) * r.x * 0.8, c.y + r.y * (1.14 - 0.02 * absf(k - 3.0)), c.z - r.z * 0.1), Vector3(-0.25, 0, -af * 0.7)))
		"veil":
			out.append(_on_bone("Head", _box(Vector3(r.x * 1.5, r.y * 0.75, 0.012)), base, Vector3(c.x, c.y - r.y * 0.56, c.z + r.z * 1.08), Vector3(0.06, 0, 0)))
			out.append(_on_bone("Head", _box(Vector3(r.x * 1.55, 0.02, 0.018)), trim, Vector3(c.x, c.y - r.y * 0.2, c.z + r.z * 1.1)))
			out.append(_on_bone("Head", _sphere(0.028), glow, Vector3(c.x, c.y + r.y * 0.52, c.z + r.z * 1.06)))
		"leaves":
			for k in 9:
				var al := TAU * k / 9.0
				out.append(_on_bone("Head", _blade_mesh(0.07, 0.17, 0.008), base if k % 2 else trim, Vector3(c.x + sin(al) * r.x * 1.0, c.y + r.y * 0.62, c.z + cos(al) * r.z * 1.0), Vector3(cos(al) * 0.45, 0, -sin(al) * 0.45)))
		"visor":
			out.append(_on_bone("Head", _box(Vector3(r.x * 1.75, r.y * 0.34, 0.03)), glow, Vector3(c.x, c.y + r.y * 0.06, c.z + r.z * 1.07)))
			for sx: float in [-1.0, 1.0]:
				out.append(_on_bone("Head", _cyl(0.03, 0.03, 0.09), trim, Vector3(c.x + sx * r.x * 1.06, c.y, c.z + r.z * 0.2), Vector3(0, 0, PI * 0.5)))
		"slats":                      # split wood tied over the chest
			var wsl := _girth("Chest")
			for k in 5:
				out.append(_on_bone("Chest", _box(Vector3(0.062, 0.27, 0.022)), base, Vector3((k - 2) * 0.066, 0.03, wsl.y * (1.14 - 0.06 * absf(k - 2.0))), Vector3(0, (k - 2) * 0.16, 0)))
			for y: float in [0.1, -0.04]:
				out.append(_on_bone("Chest", _box(Vector3(0.33, 0.022, 0.012)), trim, Vector3(0, y, wsl.y * 1.24)))
		"ribs":
			var wr := _girth("Chest")
			for k in 4:
				for sx: float in [-1.0, 1.0]:
					out.append(_on_bone("Chest", _box(Vector3(0.125, 0.026, 0.024)), trim, Vector3(sx * 0.075, 0.13 - k * 0.062, wr.y * 1.12), Vector3(0, sx * 0.3, sx * 0.22)))
			out.append(_on_bone("Chest", _box(Vector3(0.034, 0.25, 0.026)), trim, Vector3(0, 0.03, wr.y * 1.17)))
		"spikes":
			for side: String in ["Left", "Right"]:
				var sp := 1.0 if side == "Left" else -1.0
				for k in 3:
					out.append(_on_bone(side + "Arm", _cone(0.024, 0.15 - k * 0.025), trim, Vector3(sp * (0.0 + k * 0.055), 0.11 - k * 0.012, 0), Vector3(0, 0, -sp * (0.25 + k * 0.25))))
		"boiler":                     # a gear on the chest, pipes over the back
			var wb := _girth("Chest")
			out.append(_on_bone("Chest", _cyl(0.075, 0.075, 0.03), trim, Vector3(0, 0.08, wb.y * 1.12), Vector3(PI * 0.5, 0, 0)))
			for k in 8:
				var ag := TAU * k / 8.0
				out.append(_on_bone("Chest", _box(Vector3(0.028, 0.028, 0.028)), trim, Vector3(cos(ag) * 0.084, 0.08 + sin(ag) * 0.084, wb.y * 1.12), Vector3(0, 0, ag)))
			out.append(_on_bone("Chest", _sphere(0.034), glow, Vector3(0, 0.08, wb.y * 1.2)))
			for sx: float in [-1.0, 1.0]:
				out.append(_on_bone("Chest", _cyl(0.034, 0.034, 0.3), trim, Vector3(sx * 0.08, 0.07, -wb.y * 1.25)))
				out.append(_on_bone("Chest", _cone(0.05, 0.05), base, Vector3(sx * 0.08, 0.24, -wb.y * 1.25)))
		"chain":                      # a treasurer's chain with a great coin
			var wq := _girth("UpperChest")
			for k in 13:
				var aq := PI * (0.08 + 0.84 * k / 12.0)
				out.append(_on_bone("UpperChest", _cyl(0.021, 0.021, 0.01), trim, Vector3(cos(aq) * 0.15, 0.12 - sin(aq) * 0.15, wq.y * 1.13 + 0.012), Vector3(PI * 0.5, 0, 0)))
			out.append(_on_bone("UpperChest", _cyl(0.05, 0.05, 0.016), trim, Vector3(0, -0.07, wq.y * 1.2), Vector3(PI * 0.5, 0, 0)))
		"cracks":                     # molten seams
			var wk := _girth("Chest")
			for k: Array in [[0.0, 0.1, 0.5], [0.06, 0.03, -0.6], [-0.07, 0.02, 0.8], [0.02, -0.05, -0.2], [-0.05, 0.13, -0.9]]:
				out.append(_on_bone("Chest", _box(Vector3(0.014, 0.12, 0.012)), glow, Vector3(k[0], k[1], wk.y * 1.13), Vector3(0, k[0] * 2.0, k[2])))
		"crystals":
			for side: String in ["Left", "Right"]:
				var sc := 1.0 if side == "Left" else -1.0
				for k in 3:
					out.append(_on_bone(side + "Arm", _cone(0.03 - k * 0.005, 0.18 - k * 0.04), glow, Vector3(sc * (0.02 + k * 0.045), 0.11 - k * 0.01, (k - 1) * 0.04), Vector3((k - 1) * 0.4, 0, -sc * (0.2 + k * 0.2))))
		"vines":
			var wv := _girth("Chest")
			for k in 16:
				var av := k * 0.62
				out.append(_on_bone("Chest", _sphere(0.026), trim, Vector3(cos(av) * wv.x * 0.62, -0.12 + k * 0.022, sin(av) * wv.y * 1.08)))
				if k % 3 == 0:
					out.append(_on_bone("Chest", _blade_mesh(0.045, 0.09, 0.006), trim, Vector3(cos(av) * wv.x * 0.66, -0.1 + k * 0.022, sin(av) * wv.y * 1.18), Vector3(sin(av) * 0.9, 0, -cos(av) * 0.9)))
		"mantle":                     # big leaves over the shoulders
			for side: String in ["Left", "Right"]:
				var sm := 1.0 if side == "Left" else -1.0
				for k in 4:
					out.append(_on_bone(side + "Arm", _blade_mesh(0.12, 0.2, 0.01), base if k % 2 else trim, Vector3(sm * (0.02 + 0.01 * k), 0.1, (k - 1.5) * 0.05), Vector3((k - 1.5) * 0.5, 0, -sm * 1.75)))
		"flasks":                     # glowing tubes on the back and arms
			var wf2 := _girth("Chest")
			for k in 3:
				out.append(_on_bone("Chest", _cyl(0.03, 0.03, 0.26), glow, Vector3((k - 1) * 0.085, 0.06, -wf2.y * 1.2)))
				for y: float in [-0.075, 0.195]:
					out.append(_on_bone("Chest", _cyl(0.037, 0.037, 0.03), trim, Vector3((k - 1) * 0.085, y, -wf2.y * 1.2)))
			for side: String in ["Left", "Right"]:
				var sf := 1.0 if side == "Left" else -1.0
				out.append(_on_bone(side + "Arm", _cyl(0.016, 0.016, 0.16), glow, Vector3(sf * 0.1, 0.075, 0), Vector3(0, 0, PI * 0.5)))
		"tassets":
			var wt := _girth("Spine")
			for k in 6:
				var at2 := TAU * (k + 0.5) / 6.0
				out.append(_on_bone("Hips", _box(Vector3(0.13, 0.19, 0.018)), base, Vector3(sin(at2) * wt.x * 1.1, _above_hips() - 0.12, cos(at2) * wt.y * 1.24), Vector3(-0.2, at2, 0)))
				out.append(_on_bone("Hips", _box(Vector3(0.13, 0.02, 0.022)), trim, Vector3(sin(at2) * wt.x * 1.18, _above_hips() - 0.21, cos(at2) * wt.y * 1.36), Vector3(-0.2, at2, 0)))
		"drape":                      # a short cape down the back
			var wd := _girth("UpperChest")
			out.append(_on_bone("UpperChest", _box(Vector3(0.36, 0.62, 0.014)), base, Vector3(0, -0.18, -wd.y * 1.45), Vector3(0.13, 0, 0)))
			out.append(_on_bone("UpperChest", _box(Vector3(0.38, 0.03, 0.02)), trim, Vector3(0, -0.485, -wd.y * 1.45 - 0.04), Vector3(0.13, 0, 0)))
		"studs":
			for side: String in ["LeftLeg", "RightLeg"]:
				for k in 3:
					out.append(_on_bone(side, _cone(0.017, 0.05), trim, Vector3(0, -0.07 - k * 0.06, 0.075 - k * 0.006), Vector3(PI * 0.5, 0, 0)))
		"cap", "helm", "hood":
			var y := c.y + r.y * (0.12 if part != "hood" else -0.05)
			out.append(_on_bone("Head", Wardrobe.dome(1.0), base, Vector3(c.x, y, c.z - r.z * 0.06), Vector3(-0.16, 0, 0), Vector3(fit.x * 1.07, r.y * (1.04 if part != "hood" else 1.24), fit.z * 1.09)))
			out.append(_on_bone("Head", Wardrobe.torus(0.98, 1.1), trim, Vector3(c.x, y, c.z - r.z * 0.06), Vector3(-0.16, 0, 0), Vector3(fit.x * 1.06, 0.14, fit.z * 1.08)))
			if part == "helm":            # cheek plates and a nose guard leave the face open
				for sx in [-1.0, 1.0]:
					out.append(_on_bone("Head", _box(Vector3(0.02, r.y * 0.85, r.z * 0.85)), base, Vector3(c.x + sx * r.x * 1.03, c.y - r.y * 0.3, c.z + r.z * 0.1), Vector3(0, 0, sx * 0.08)))
				out.append(_on_bone("Head", _box(Vector3(0.028, r.y * 0.62, 0.02)), trim, Vector3(c.x, c.y + r.y * 0.02, c.z + r.z * 1.08)))
				out.append(_on_bone("Head", _box(Vector3(r.x * 1.7, r.y * 0.85, 0.02)), base, Vector3(c.x, c.y - r.y * 0.3, c.z - r.z * 1.02)))
			elif part == "hood":          # cloth down the back and sides
				for k in 7:
					var a := PI * 0.5 + (float(k) - 3.0) * 0.44
					out.append(_on_bone("Head", _box(Vector3(r.x * 0.62, r.y * 1.1, 0.02)), base, Vector3(c.x + cos(a) * r.x * 1.06, c.y - r.y * 0.5, c.z - 0.01 - sin(a) * r.z * 1.08), Vector3(0, atan2(-cos(a), sin(a)), 0)))
		"ears":
			for sx in [-1.0, 1.0]:
				out.append(_on_bone("Head", _cone(0.045, 0.1), trim, Vector3(c.x + sx * r.x * 0.6, c.y + r.y * 1.05, c.z), Vector3(0, 0, -sx * 0.45)))
		"crest":
			for k in 4:
				out.append(_on_bone("Head", _cone(0.03, 0.15 - k * 0.02), trim, Vector3(c.x, c.y + r.y * (1.16 - k * 0.12), c.z + r.z * (0.35 - k * 0.42)), Vector3(-0.35 - k * 0.3, 0, 0)))
		"horns":
			for sx in [-1.0, 1.0]:
				out.append(_on_bone("Head", _cyl(0.03, 0.042, 0.1), trim, Vector3(c.x + sx * r.x * 1.25, c.y + r.y * 0.52, c.z), Vector3(0, 0, -sx * 1.25)))
				out.append(_on_bone("Head", _cone(0.03, 0.17), trim, Vector3(c.x + sx * r.x * 1.52, c.y + r.y * 0.84, c.z), Vector3(0, 0, -sx * 0.3)))
		"crown":
			for k in 5:
				var a2 := (float(k) - 2.0) * 0.42
				out.append(_on_bone("Head", _cone(0.022, 0.13 - absf(k - 2.0) * 0.025), glow, Vector3(c.x + sin(a2) * r.x * 0.95, c.y + r.y * 0.98, c.z + cos(a2) * r.z * 0.6), Vector3(0.15, 0, -a2 * 0.5)))
		"rope", "belt", "sash":
			var w := _girth("Spine")
			out.append(_on_bone("Hips", Wardrobe.torus(0.94, 1.08), trim, Vector3(0, _above_hips(), 0), Vector3.ZERO, Vector3(w.x * 1.06, 0.1 if part == "rope" else 0.26, w.y * 1.08)))
			if part != "rope":
				out.append(_on_bone("Hips", _box(Vector3(0.07, 0.055, 0.02)), glow if part == "sash" or look.has("glow") else Wardrobe.hard({"base": "#c9a24a", "metal": 0.8, "rough": 0.35}, "base"), Vector3(0, _above_hips(), w.y * 1.12)))
			if part == "sash":
				out.append(_on_bone("Hips", _box(Vector3(0.09, 0.42, 0.012)), trim, Vector3(0, _above_hips() - 0.24, w.y * 1.2), Vector3(-0.08, 0, 0)))
		"skirt":
			var ws := _girth("Spine")
			out.append(_on_bone("Hips", _cyl(1.0, 1.42, 0.5), base, Vector3(0, _above_hips() - 0.25, 0), Vector3.ZERO, Vector3(ws.x * 1.03, 1.0, ws.y * 1.1)))
			out.append(_on_bone("Hips", Wardrobe.torus(0.98, 1.04), trim, Vector3(0, _above_hips() - 0.5, 0), Vector3.ZERO, Vector3(ws.x * 1.45, 0.3, ws.y * 1.55)))
		"fur":
			var wf := Vector2(0.2, _girth("UpperChest").y)
			for k in 9:
				var a3 := TAU * k / 9.0
				out.append(_on_bone("UpperChest", _cone(0.05, 0.09), trim, Vector3(cos(a3) * wf.x * 0.72, 0.13, sin(a3) * wf.y * 0.8), Vector3(sin(a3) * 1.9, 0, -cos(a3) * 1.9)))
		"pauldrons", "scales":
			for side in ["Left", "Right"]:
				var sx := 1.0 if side == "Left" else -1.0
				for k in (3 if part == "scales" else 2):
					out.append(_on_bone(side + "Arm", Wardrobe.dome(1.0), base if k == 0 or part == "scales" else trim, Vector3(sx * (0.03 + k * 0.055), 0.015 - k * 0.012, 0), Vector3(0, 0, -sx * 0.25), Vector3(0.105 - k * 0.012, 0.075, 0.1 - k * 0.006)))
				if look.has("glow"):
					out.append(_on_bone(side + "Arm", _cone(0.02, 0.11), glow, Vector3(sx * 0.05, 0.12, 0), Vector3(0, 0, -sx * 0.2)))
		"ridge", "core":
			var wc := _girth("Chest")
			if part == "ridge":
				out.append(_on_bone("Chest", _box(Vector3(0.022, 0.24, 0.02)), trim, Vector3(0, 0.07, wc.y * 1.12)))
			else:
				out.append(_on_bone("Chest", _sphere(0.04), glow, Vector3(0, 0.1, wc.y * 1.1)))
		"knees":
			for side in ["LeftLeg", "RightLeg"]:
				out.append(_on_bone(side, Wardrobe.dome(1.0), base, Vector3(0, 0.0, 0.055), Vector3(PI * 0.5, 0, 0), Vector3(0.062, 0.05, 0.07)))
		"cuffs":
			for side in ["Left", "Right"]:
				var sx2 := 1.0 if side == "Left" else -1.0
				out.append(_on_bone(side + "ForeArm", _cyl(1.0, 0.8, 0.09), trim, Vector3(sx2 * 0.07, 0, 0), Vector3(0, 0, sx2 * PI * 0.5), Vector3(0.075, 1.0, 0.075)))
	return out


## Half width and half depth (metres) of the body where a bone starts.
func _girth(bone: String) -> Vector2:
	if not _girths.has(bone):
		var a: Array = mesh_node.mesh.surface_get_arrays(0)
		var y := 0.0
		for i in mesh_node.skin.get_bind_count():
			if str(mesh_node.skin.get_bind_name(i)) == bone:
				y = mesh_node.skin.get_bind_pose(i).affine_inverse().origin.y
		var g := Vector2.ZERO
		for v: Vector3 in a[Mesh.ARRAY_VERTEX]:
			if absf(v.y - y) < 0.16 and absf(v.x) < 0.75:
				g = Vector2(maxf(g.x, absf(v.x)), maxf(g.y, absf(v.z)))
		_girths[bone] = g * _scale
	return _girths[bone]

var _girths := {}


## A leaf or feather: a flat pointed blade, `w` wide and `h` high.
static func _blade_mesh(w: float, h: float, t: float) -> Mesh:
	var key := "%.3f|%.3f|%.3f" % [w, h, t]
	if not _leaf.has(key):
		var a := Armory.new()
		a.make = {}
		a.blade("x", [[-h * 0.5, -w * 0.12, w * 0.12], [-h * 0.1, -w * 0.5, w * 0.5], [h * 0.2, -w * 0.36, w * 0.36], [h * 0.5, 0.0, 0.001]], t, Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)), Vector3.ZERO))
		_leaf[key] = (a.st["x"] as SurfaceTool).commit()
	return _leaf[key]

static var _leaf := {}


func _above_hips() -> float:
	return 0.075


func _offhand(id: String) -> Array:
	var out: Array = []
	var it: Dictionary = GameData.items.get(id, {})
	var wood: Material = _mats["wood"]
	var metal: Material = _mats["metal"]
	var kind := str(it.get("held", ""))
	if kind not in ["torch", "orb"]:
		var n: Node3D = Armory.node(id)
		if n == null:
			return out
		if kind in ["shield_round", "shield_tall", "cogshield", "buckler"]:
			# T-pose: the top of the forearm turns outward when the arm hangs.
			return [_hang_on("LeftForeArm", n, Vector3(0.12, 0.085, 0.0), Vector3(0, PI * 0.5, 0))]
		return [_hang_on("LeftHand", n, Vector3(0.07, -0.02, 0.03), Vector3(0, 0, 0))]
	match kind:
		"torch":
			out.append(_on_bone("LeftHand", _cyl(0.018, 0.014, 0.42), wood, Vector3(0.05, 0.0, 0.16), Vector3(PI * 0.5, 0, 0)))
			var flame := _on_bone("LeftHand", _sphere(0.055), _ember(), Vector3(0.05, 0.0, 0.4), Vector3.ZERO, Vector3(1, 1, 1.5))
			var l := OmniLight3D.new()
			l.light_color = Color(1.0, 0.68, 0.32)
			l.light_energy = 1.7
			l.omni_range = 13.0
			flame.get_child(0).add_child(l)
			out.append(flame)
		"orb":
			var g := StandardMaterial3D.new()
			g.albedo_color = Color(0.45, 0.75, 1.0)
			g.emission_enabled = true
			g.emission = Color(0.4, 0.7, 1.0)
			g.emission_energy_multiplier = 2.2
			out.append(_on_bone("LeftHand", _sphere(0.075), g, Vector3(0.09, -0.07, 0.03)))
			out.append(_on_bone("LeftHand", Wardrobe.torus(0.085, 0.1), metal, Vector3(0.09, -0.07, 0.03), Vector3(0.5, 0, 0.3)))
	return out


func _ember() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 0.75, 0.3)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.5, 0.12)
	m.emission_energy_multiplier = 4.0
	return m


func _pendant(it: Dictionary) -> Array:
	var c: Array = it.get("icon_color", [1.0, 0.85, 0.4])
	var look := {"base": "#c9a24a", "metal": 0.8, "rough": 0.3, "glow": Color(c[0], c[1], c[2]).to_html(false)}
	var w := _girth("UpperChest")
	return [_on_bone("UpperChest", Wardrobe.torus(0.94, 1.0), Wardrobe.hard(look, "base"), Vector3(0, 0.12, 0.02), Vector3(0.5, 0, 0), Vector3(0.115, 0.12, w.y * 0.95)),
		_on_bone("UpperChest", _sphere(0.03), Wardrobe.hard(look, "glow"), Vector3(0, 0.07, w.y * 1.12), Vector3.ZERO, Vector3(1, 1.3, 0.7))]


## Guild outfits on the skinned body: the kit parts as on the rig, and the
## outfit's cloak / trim colours dye the tunic and trousers.
func dress(outfit: Dictionary) -> void:
	super.dress(outfit)
	var m = _mats.get("body")
	if m is ShaderMaterial and not outfit.is_empty():
		if outfit.has("cloak"):
			m.set_shader_parameter("tunic_col", Color.html(str(outfit["cloak"])).darkened(0.1))
		if outfit.has("trim"):
			m.set_shader_parameter("pants_col", Color.html(str(outfit["trim"])).darkened(0.35))


## One AnimationPlayer holding every clip from the separate animation glTFs
## (same skeleton, so their tracks apply as they are).
func _build_anims() -> void:
	anim = AnimationPlayer.new()
	anim.name = "Anim"
	model.add_child(anim)
	anim.root_node = NodePath("..")
	if _lib == null:
		_lib = _load_lib()
	anim.add_animation_library("", _lib)


static func _load_lib() -> AnimationLibrary:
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
	return lib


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
		"cape": ["UpperChest", Vector3(0, 0.12, -0.2), 1.0],   # upper back: rag tails hang from here
	}
	for k in spec:
		var n := Node3D.new()
		n.name = k.capitalize().replace(" ", "")
		add_child(n)
		set(k, n)
		_bones[k] = skel.find_bone(spec[k][0]) if skel else -1
		_anchor_off[k] = spec[k][1]
		_anchor_scale[k] = float(spec[k][2])
	elbow_r = arm_r
	elbow_l = arm_l
	knee_l = leg_l
	knee_r = leg_r
	_follow()


func _follow() -> void:
	if skel == null or not is_inside_tree():
		return                       # built before it was added (co-op avatars): _process places the anchors
	var mb := global_transform.basis.orthonormalized()
	for k in _bones:
		var bi: int = _bones[k]
		if bi < 0:
			continue
		var n: Node3D = get(k)
		var bt := skel.global_transform * skel.get_bone_global_pose(bi)
		if k == "grip":
			# In the fist: out of the thumb side, edge along the knuckles.
			if _b.is_empty():
				_learn_bones()
			var side := "Left" if moves.main_left() else "Right"
			if side == "Left":
				bt = skel.global_transform * _at("LeftHand")
			var palm: Transform3D = _palm[side]
			n.global_transform = Transform3D(bt.basis.orthonormalized() * palm.basis, bt.origin + bt.basis * palm.origin)
		else:
			n.global_transform = Transform3D(mb.scaled(Vector3.ONE * float(_anchor_scale[k])), bt.origin + mb * _anchor_off[k])


# ------------------------------------------------------------------ the arms that hold a weapon

const SPINE := ["Spine", "Chest", "UpperChest"]
var _b := {}                       # bone name -> index
var _rest := {}                    # bone index -> global rest basis
var _unbend := {}                  # limb bone -> undoes the direction it has at rest
var _palm := {}                    # side -> the fist in the hand bone's frame (Transform3D)


func _hands() -> Moves:
	return Moves.new()


## The weapon layer runs right after the clip has been put on the bones, and
## only for somebody who has something in hand.
func _armed() -> void:
	if anim == null or skel == null:
		return
	if held_id != "" and not anim.mixer_applied.is_connected(_pose_arms):
		if _b.is_empty():
			_learn_bones()
		anim.mixer_applied.connect(_pose_arms)
	elif held_id == "" and anim.mixer_applied.is_connected(_pose_arms):
		anim.mixer_applied.disconnect(_pose_arms)
		_undo()
		moves.weight = 0.0


## The model was made standing with its arms out, palms down, facing +Z: that
## tells how a fist lies in a hand bone, whatever way the bone's own axes go.
func _learn_bones() -> void:
	for n: String in SPINE + ["HipsCtrl", "Neck", "LeftArm", "LeftForeArm", "LeftHand", "RightArm", "RightForeArm", "RightHand", "LeftUpLeg", "LeftLeg", "LeftFoot", "RightUpLeg", "RightLeg", "RightFoot"]:
		var i := skel.find_bone(n)
		_b[n] = i
		if i >= 0:
			_rest[i] = skel.get_bone_global_rest(i).basis.orthonormalized()
	for side: String in ["Left", "Right"]:
		for l: Array in [["Arm", "ForeArm", "Hand", Vector3.FORWARD], ["UpLeg", "Leg", "Foot", Vector3.BACK]]:      # joints bulge back / forward
			for i in 2:
				var d: Vector3 = (skel.get_bone_global_rest(_b[side + l[i + 1]]).origin - skel.get_bone_global_rest(_b[side + l[i]]).origin).normalized()
				_unbend[side + l[i]] = _aim(d, l[3]).inverse()
		var out := Vector3(1.0 if side == "Left" else -1.0, 0, 0)       # along the fingers
		var fist := Basis(out, Vector3.BACK.cross(out), Vector3.BACK)     # +X knuckles, +Z out of the thumb side
		var h: Basis = _rest[_b[side + "Hand"]]
		_palm[side] = Transform3D(h.inverse() * fist, h.inverse() * (out * 0.125 + Vector3.DOWN * 0.05))


func _at(n: String) -> Transform3D:
	return skel.get_bone_global_pose(_b[n])


## Turn a bone so that its basis in the skeleton is `want`, k of the way there.
func _turn_bone(n: String, want: Basis, k: float) -> void:
	var i: int = _b[n]
	var up := skel.get_bone_global_pose(skel.get_bone_parent(i)).basis.orthonormalized()
	var was := skel.get_bone_pose_rotation(i)
	skel.set_bone_pose_rotation(i, was.slerp((up.inverse() * want).get_rotation_quaternion(), k))
	_mine[i] = [_mine[i][0] if _mine.has(i) else was, skel.get_bone_pose_rotation(i)]


var _mine := {}                    # bone -> [as the clip left it, as we left it]
var _hips := []                    # the same for the place of the hips


## Not every clip moves every bone. One it leaves alone still stands as we
## turned it a frame ago: put that back before turning it again.
func _undo() -> void:
	for i: int in _mine:
		if skel.get_bone_pose_rotation(i) == _mine[i][1]:
			skel.set_bone_pose_rotation(i, _mine[i][0])
	_mine.clear()
	if not _hips.is_empty() and skel.get_bone_pose_position(_b["HipsCtrl"]) == _hips[1]:
		skel.set_bone_pose_position(_b["HipsCtrl"], _hips[0])
	_hips.clear()


func _pose_arms() -> void:
	_undo()
	var p: Moves.Pose = moves.now
	var k := smoothstep(0.0, 1.0, moves.weight)
	if p == null or k <= 0.0 or clip == "death":
		_follow()
		return
	if absf(p.step) > 0.01 and _still > 0.01:
		_plant_feet(p.step, k * _still)
	if absf(p.twist) > 0.002 or absf(p.lean) > 0.002:
		var part := Quaternion(Vector3.UP, p.twist * k / 3.0) * Quaternion(Vector3.RIGHT, p.lean * k / 3.0)
		for n: String in SPINE:
			_turn_bone(n, Basis(part) * _at(n).basis.orthonormalized(), 1.0)
		_turn_bone("Neck", Basis(Quaternion(Vector3.UP, -p.twist * k * 0.75)) * _at("Neck").basis.orthonormalized(), 1.0)      # eyes on the target
	var main := "Left" if moves.main_left() else "Right"
	var rest_hand := "Right" if main == "Left" else "Left"
	var turn := Basis(p.turn)
	var fist := _reach_arm(main, p.hand, turn, p.elbow, k)
	var on := p.haft * float(absf(moves.off) > 0.01)
	if on > 0.03:
		# the other hand slides along the shaft until it can reach
		var a := _arm_length(rest_hand)
		var from := _at(rest_hand + "Arm").origin
		var bend := Vector3(-p.elbow.x, p.elbow.y, p.elbow.z)
		var s := moves.off / _scale
		var along: Vector3 = turn * (Moves.lay(str(moves.hold.get("lies", "fist"))).basis.z)
		var to := (fist + along * s - from) / a
		for i in 6:
			if to.length() < 1.12:
				break
			s *= 0.82
			to = (fist + along * s - from) / a
		var fore: Vector3 = Moves.reach(to, bend)[1]
		_reach_arm(rest_hand, to, Basis(Moves.turned(turn.z, fore)), bend, k * on)
	elif p.other_on > 0.03:
		var bend2 := Vector3(-p.elbow.x, p.elbow.y, p.elbow.z)
		var fore2: Vector3 = Moves.reach(p.other, bend2)[1]
		_reach_arm(rest_hand, p.other, Basis(Moves.turned(Vector3.UP, fore2)), bend2, k * p.other_on)
	_follow()


## Feet apart for a blow, and down into the knees. The feet stay flat.
func _plant_feet(step: float, k: float) -> void:
	var leg := skel.get_bone_rest(_b["LeftLeg"]).origin.length() + skel.get_bone_rest(_b["LeftFoot"]).origin.length()
	var feet := {}
	for side: String in ["Left", "Right"]:
		feet[side] = _at(side + "Foot")
	var hips: int = _b["HipsCtrl"]
	var sink := leg * (1.0 - sqrt(maxf(0.0, 1.0 - step * step * 0.36))) + absf(step) * leg * 0.06
	var stood := skel.get_bone_pose_position(hips)
	skel.set_bone_pose_position(hips, stood + Vector3(0, -sink, absf(step) * leg * 0.16) * k)
	_hips = [stood, skel.get_bone_pose_position(hips)]
	for side: String in ["Left", "Right"]:
		var x: Transform3D = feet[side]
		var to := x.origin + Vector3(0, 0, step * leg * (0.6 if side == "Left" else -0.42) + absf(step) * leg * 0.1) * k
		var from := _at(side + "UpLeg").origin
		var up := skel.get_bone_rest(_b[side + "Leg"]).origin.length()
		var low := skel.get_bone_rest(_b[side + "Foot"]).origin.length()
		var out := Vector3(0.25 if side == "Left" else -0.25, 0, 1)
		var r := Moves.reach((to - from) / (up + low), out, up / (up + low), low / (up + low))
		_turn_bone(side + "UpLeg", _aim(r[0], out) * _unbend[side + "UpLeg"] * _rest[_b[side + "UpLeg"]], 1.0)
		_turn_bone(side + "Leg", _aim(r[1], out) * _unbend[side + "Leg"] * _rest[_b[side + "Leg"]], 1.0)
		_turn_bone(side + "Foot", x.basis.orthonormalized(), 1.0)


var _still := 1.0                  # 1 = standing: a blow may move the feet


func _arm_length(side: String) -> float:
	return skel.get_bone_rest(_b[side + "ForeArm"]).origin.length() + skel.get_bone_rest(_b[side + "Hand"]).origin.length()


## Bring a fist to `to` (arm lengths from its shoulder) with the thing in it
## turned as asked; the wrist, forearm and elbow follow. Returns the fist.
func _reach_arm(side: String, to: Vector3, turn: Basis, elbow: Vector3, k: float) -> Vector3:
	var up := skel.get_bone_rest(_b[side + "ForeArm"]).origin.length()
	var fore := skel.get_bone_rest(_b[side + "Hand"]).origin.length()
	var a := up + fore
	var from := _at(side + "Arm").origin
	var palm: Transform3D = _palm[side]
	var hand := turn * palm.basis.inverse()
	var wrist := from + to * a - hand * palm.origin
	var r := Moves.reach((wrist - from) / a, elbow, up / a, fore / a)
	var upper: Basis = _aim(r[0], elbow) * _unbend[side + "Arm"] * _rest[_b[side + "Arm"]]
	var lower: Basis = _aim(r[1], elbow) * _unbend[side + "ForeArm"]
	# half of the wrist's turning is done by the forearm
	var bent: Quaternion = (hand * (lower * _rest[_b[side + "Hand"]]).inverse()).get_rotation_quaternion()
	var axis: Vector3 = r[1]
	var roll := 2.0 * atan2(Vector3(bent.x, bent.y, bent.z).dot(axis), bent.w)
	lower = Basis(axis, wrapf(roll, -PI, PI) * 0.55) * lower
	_turn_bone(side + "Arm", upper, k)
	_turn_bone(side + "ForeArm", lower * _rest[_b[side + "ForeArm"]], k)
	_turn_bone(side + "Hand", hand, k)
	var h := _at(side + "Hand")
	return h.origin + h.basis.orthonormalized() * palm.origin


## A frame with X along a limb and Y towards the side its joint bends out to.
static func _aim(dir: Vector3, side: Vector3) -> Basis:
	var y := side - dir * side.dot(dir)
	y = y.normalized() if y.length() > 0.01 else dir.cross(Vector3.RIGHT).normalized()
	return Basis(dir, y, dir.cross(y))


## How far the wrist is bent back from the forearm, radians (tests, the studio).
func wrist_bend() -> float:
	var side := "Left" if moves.main_left() else "Right"
	var fore := (_at(side + "Hand").origin - _at(side + "ForeArm").origin).normalized()
	var hand := _at(side + "Hand").basis.orthonormalized() * (_palm[side] as Transform3D).basis
	return fore.angle_to(hand.x)


## Anchors keep following the bones even when nobody calls animate()
## (display figures, a paused NPC): outfit parts and tools stay attached.
func _process(_dt: float) -> void:
	_follow()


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
	model.rotation.x = TAU * _ease(r) if roll_t > 0.0 else 0.0
	model.position.y = sin(r * PI) * 0.45 if roll_t > 0.0 else -land_t * 0.08
	model.rotation.z = -hurt_t * 0.6 if hurt_t > 0.0 else 0.0
	if riding:
		pose = "ride"
		play("crouch", 0.0)
	elif roll_t > 0.0:
		pose = "roll"
		play("crouch", 1.5, 0.05)
	elif attack_t > 0.0:
		pose = "attack"
		if moves.ready_():                # the arms are the weapon layer's; the legs go on with what they do
			var l: String = moves.legs()
			if ground_speed > 6.0:
				play("run", clampf(ground_speed / RUN_SPEED, 0.7, 1.5))
			elif ground_speed > 0.4:
				play("walk", clampf(ground_speed / 3.2, 0.6, 1.6))
			elif l != "" and anim.has_animation(l):
				play(l, anim.get_animation(l).length / attack_time, 0.06)
			else:
				play("idle")
		else:
			play("punch", anim.get_animation("punch").length / attack_time if anim.has_animation("punch") else 1.0, 0.05)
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
	_still = move_toward(_still, 1.0 if on_floor and not riding and ground_speed < 0.4 else 0.0, dt * 8.0)
	moves.other_busy = str(worn.get("offhand", "")) != ""
	moves.update(dt, ground_speed, "ride" if riding else ("ground" if on_floor else "air"), global_transform.basis.get_euler().y, roll_t <= 0.0 and clip != "death")
	_follow()
