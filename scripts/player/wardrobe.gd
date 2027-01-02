extends RefCounted
## What a skinned character wears (skinned_body.gd). A garment is cut out of the
## character's own mesh - the triangles its slot covers, pushed out along the
## normals - so it bends with every animation. Hard parts (helmets, pauldrons,
## shields) are built from primitives in the bind pose and hang on one bone.
## Looks per armor set: data/armor_looks.json.

const SD := preload("res://scripts/fx/surface_detail.gd")
const GROW := {"legs": 0.012, "chest": 0.02, "feet": 0.026, "hands": 0.02}     # metres
static var _cuts: Dictionary = {}       # mesh + slot + grow -> ArrayMesh
static var _looks: Dictionary = {}


static func look_of(set_id: String) -> Dictionary:
	if _looks.is_empty():
		_looks = GameData._load("armor_looks.json")
	return _looks.get(set_id, {})


## Does this vertex belong to the slot? b = its strongest bone; up = height in
## the bind pose (0 ground .. 1 top of head); out = distance along the arm (0 .. 1).
static func _covers(slot: String, b: String, up: float, out: float, look: Dictionary) -> bool:
	match slot:
		"chest":
			if b in ["Spine", "Chest", "UpperChest", "LeftShoulder", "RightShoulder", "Neck"]:
				return b != "Neck" or bool(look.get("collar", false))
			if b == "Hips":
				return up > float(look.get("hem", 0.5))
			return b.ends_with("Arm") and out < float(look.get("sleeve", 0.62))
		"legs":
			return b == "Hips" or b.ends_with("UpLeg") or (b.ends_with("Leg") and up > float(look.get("cuff", 0.07)))
		"feet":
			return b.ends_with("Foot") or b.ends_with("Toes") or (b.ends_with("Leg") and not b.ends_with("UpLeg") and up < float(look.get("shaft", 0.17)))
		"hands":
			return b.contains("Hand") or (b.ends_with("ForeArm") and out > float(look.get("glove", 0.68)))
	return false


## The part of `src` that a slot covers, grown by `grow` mesh units.
static func cut(src: MeshInstance3D, slot: String, look: Dictionary, grow: float) -> ArrayMesh:
	var key := "%s|%s|%.3f|%s" % [src.mesh.resource_path + str(src.mesh.get_rid().get_id()), slot, grow, str(look.get("cut", ""))]
	if _cuts.has(key):
		return _cuts[key]
	var a: Array = src.mesh.surface_get_arrays(0)
	var pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var nor: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
	var wts: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var per := bones.size() / pos.size()
	var box := src.mesh.get_aabb()
	# Split vertices (UV seams, hard edges) must move together: one normal per place.
	var soft := {}
	for i in pos.size():
		var k := pos[i].snapped(Vector3.ONE * 0.002)
		soft[k] = soft.get(k, Vector3.ZERO) + nor[i]
	var on := PackedByteArray()
	on.resize(pos.size())
	for i in pos.size():
		var best := 0
		for j in per:
			if wts[i * per + j] > wts[i * per + best]:
				best = j
		var b := str(src.skin.get_bind_name(bones[i * per + best]))
		on[i] = int(_covers(slot, b, (pos[i].y - box.position.y) / box.size.y, absf(pos[i].x) / (box.size.x * 0.5), look))
	var keep := PackedInt32Array()
	var rim := {}
	for t in range(0, idx.size(), 3):
		var n := on[idx[t]] + on[idx[t + 1]] + on[idx[t + 2]]
		if n == 3:
			keep.append_array([idx[t], idx[t + 1], idx[t + 2]])
		elif n > 0:
			for j in 3:
				if on[idx[t + j]]:
					rim[pos[idx[t + j]].snapped(Vector3.ONE * 0.002)] = true
	var col := PackedColorArray()
	col.resize(pos.size())
	for i in pos.size():
		var k := pos[i].snapped(Vector3.ONE * 0.002)
		col[i] = Color(1.0 if rim.has(k) else 0.0, 0, 0)
		pos[i] += (soft[k] as Vector3).normalized() * grow
	a[Mesh.ARRAY_VERTEX] = pos
	a[Mesh.ARRAY_COLOR] = col
	a[Mesh.ARRAY_INDEX] = keep
	for extra in [Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1]:
		a[extra] = null
	var out := ArrayMesh.new()
	if not keep.is_empty():
		var st := SurfaceTool.new()        # tangents, for the weave / leather bumps
		var raw := ArrayMesh.new()
		raw.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if per == 8 else 0)
		st.create_from(raw, 0)
		st.generate_tangents()
		st.commit(out)
	_cuts[key] = out
	return out


static func cloth(look: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/garment.gdshader")
	m.set_shader_parameter("base", Color.html(str(look.get("base", "#8a7350"))))
	m.set_shader_parameter("trim", Color.html(str(look.get("trim", "#4a3826"))))
	m.set_shader_parameter("glow", Color.html(str(look["glow"])) if look.has("glow") else Color.BLACK)
	m.set_shader_parameter("metal", float(look.get("metal", 0.0)))
	m.set_shader_parameter("rough", float(look.get("rough", 0.85)))
	m.set_shader_parameter("detail", float(look.get("detail", 8.0)))
	m.set_shader_parameter("bump_tex", SD.normal_tex(str(look.get("weave", "fabric"))))
	return m


static func hard(look: Dictionary, part: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.html(str(look.get("trim" if part == "trim" else ("glow" if part == "glow" else "base"), "#8a8a90")))
	m.metallic = float(look.get("metal", 0.0)) * (1.0 if part != "glow" else 0.0)
	m.roughness = float(look.get("rough", 0.85))
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if part == "glow":
		m.emission_enabled = true
		m.emission = m.albedo_color
		m.emission_energy_multiplier = 1.8
	else:
		SD.apply(m, str(look.get("weave", "leather")), 3.0)
	return m


static func dome(r: float) -> Mesh:
	var key := "dome|%.3f" % r
	if _cuts.has(key):
		return _cuts[key]
	var s := SphereMesh.new()
	s.radius = 1.0
	s.height = 1.0
	s.is_hemisphere = true
	s.radial_segments = 28
	s.rings = 10
	var a: Array = s.get_mesh_arrays()
	var pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	for i: int in a[Mesh.ARRAY_INDEX]:            # these heads are boxy: so is what fits on them
		var p := pos[i]
		var n := pow(pow(absf(p.x), 3.4) + pow(absf(p.y), 3.4) + pow(absf(p.z), 3.4), 1.0 / 3.4)
		st.add_vertex(p / maxf(n, 0.001) * r if p.y > 0.001 else Vector3(p.x, p.y, p.z) / maxf(n, 0.001) * r)
	st.generate_normals()
	st.index()                       # unindexed, it would vanish when joined with other parts
	var out := st.commit()
	_cuts[key] = out
	return out


static func torus(inner: float, outer: float) -> Mesh:
	var t := TorusMesh.new()
	t.inner_radius = inner
	t.outer_radius = outer
	t.rings = 24
	t.ring_segments = 8
	return t


# ------------------------------------------------------------------ builds, hair and beards

const HAIR := ["crop", "short", "full", "quiff", "curls", "bob", "long", "ponytail", "bun", "topknot", "braid", "braids", "mohawk", "ring", "bald"]
const BEARDS := ["", "stubble", "moustache", "goatee", "beard", "chops", "long", "braided"]
static var _mask: Image = null


## The same body thinner (width < 1) or stouter: pushed along soft normals,
## most at the belly, least at the head and hands.
static func shaped(src: Mesh, skin: Skin, width: float) -> Mesh:
	width = snappedf(width, 0.04)
	if absf(width - 1.0) < 0.02:
		return src
	var key := "shape|%d|%.2f" % [src.get_rid().get_id(), width]
	if _cuts.has(key):
		return _cuts[key]
	var a: Array = src.surface_get_arrays(0)
	var pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var nor: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
	var wts: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / pos.size()
	var box := src.get_aabb()
	var soft := {}
	for i in pos.size():
		var k := pos[i].snapped(Vector3.ONE * 0.002)
		soft[k] = soft.get(k, Vector3.ZERO) + nor[i]
	var push := (width - 1.0) * box.size.y * 0.16
	for i in pos.size():
		var amount := 0.0
		for j in per:
			var b := str(skin.get_bind_name(bones[i * per + j]))
			var w := 0.5
			if b in ["Hips", "Spine", "Chest", "UpperChest"]:
				w = 1.0
			elif b.contains("Hand") or b.ends_with("Foot") or b.ends_with("Toes"):
				w = 0.12
			elif b == "Head":
				w = 0.18
			elif b == "Neck" or b.ends_with("ForeArm") or (b.ends_with("Leg") and not b.ends_with("UpLeg")):
				w = 0.35
			amount += w * wts[i * per + j]
		var n := (soft[pos[i].snapped(Vector3.ONE * 0.002)] as Vector3).normalized()
		var up := (pos[i].y - box.position.y) / box.size.y
		if width > 1.0:
			amount *= 1.0 + 1.1 * maxf(0.0, n.z) * exp(-pow((up - 0.5) / 0.07, 2.0))        # a belly
		pos[i] += n * push * amount
	a[Mesh.ARRAY_VERTEX] = pos
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if per == 8 else 0)
	_cuts[key] = out
	return out


## Hair for a cut, in the head bone's space at the size of the model: the painted
## scalp lifted off the head, plus what hangs, stands or is tied up.
## Two surfaces are merged into one mesh, so a head costs one extra draw.
static func hair(src: MeshInstance3D, style: String, box: AABB, scale: float) -> ArrayMesh:
	return _grown("hair", src, style, box, scale)


static func beard(src: MeshInstance3D, style: String, box: AABB, scale: float) -> ArrayMesh:
	return _grown("beard", src, style, box, scale)


static func _grown(kind: String, src: MeshInstance3D, style: String, box: AABB, scale: float) -> ArrayMesh:
	var key := "%s|%s|%.4f" % [kind, style, box.size.y]
	if _cuts.has(key):
		return _cuts[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	var c := box.get_center()
	var r := box.size * 0.5
	if kind == "hair":
		_hair(st, src, style, c, r, scale)
	else:
		_beard(st, src, style, c, r, scale)
	st.generate_normals()
	var out := st.commit()
	_cuts[key] = out
	return out


## The head's own triangles where `inside(point in metres, uv)` holds, moved out by `off`.
static func _lift(st: SurfaceTool, src: MeshInstance3D, scale: float, off: Callable) -> void:
	var a: Array = src.mesh.surface_get_arrays(0)
	var pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var nor: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
	var wts: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var per := bones.size() / pos.size()
	var bind := Transform3D.IDENTITY
	var hb := -1
	for i in src.skin.get_bind_count():
		if str(src.skin.get_bind_name(i)) == "Head":
			hb = i
			bind = src.skin.get_bind_pose(i)
	var joint := bind.affine_inverse().origin
	var soft := {}
	for i in pos.size():
		var k := pos[i].snapped(Vector3.ONE * 0.002)
		soft[k] = soft.get(k, Vector3.ZERO) + nor[i]
	for t in range(0, idx.size(), 3):
		var ps: Array = []
		var any := false
		for j in 3:
			var i := idx[t + j]
			var on_head := false
			for w in per:
				if bones[i * per + w] == hb and wts[i * per + w] > 0.5:
					on_head = true
			if not on_head:
				break
			var n := (soft[pos[i].snapped(Vector3.ONE * 0.002)] as Vector3).normalized()
			var p := (pos[i] - joint) * scale
			var d: float = off.call(p, uv[i], n)
			any = any or d > 0.0
			ps.append(p + n * maxf(d, -0.004))
		if ps.size() == 3 and any:
			for p: Vector3 in ps:
				st.add_vertex(p)


static func _add(st: SurfaceTool, m: Mesh, at: Vector3, rot := Vector3.ZERO, scl := Vector3.ONE) -> void:
	st.append_from(m, 0, Transform3D(Basis.from_euler(rot).scaled_local(scl), at))


static func _is_hair(uv: Vector2) -> bool:
	if _mask == null:
		_mask = (load("res://assets/models/characters/kenney/adventurer_mask.png") as Texture2D).get_image()
		if _mask.is_compressed():
			_mask.decompress()
	var c := _mask.get_pixelv(Vector2i(uv * Vector2(_mask.get_size() - Vector2i.ONE)).clamp(Vector2i.ZERO, _mask.get_size() - Vector2i.ONE))
	return c.g > 0.5 and uv.y < 0.47


static func _ball(r: float) -> Mesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 10
	s.rings = 5
	return s


static func _tube(top: float, bottom: float, h: float) -> Mesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = 8
	c.rings = 1
	return c


static func _hair(st: SurfaceTool, src: MeshInstance3D, style: String, c: Vector3, r: Vector3, scale: float) -> void:
	var thick: float = {"crop": 0.008, "short": 0.018, "quiff": 0.016, "full": 0.04, "curls": 0.03, "bob": 0.028, "long": 0.024, "mohawk": 0.0, "ring": 0.02}.get(style, 0.014)
	_lift(st, src, scale, func(p: Vector3, uv: Vector2, n: Vector3) -> float:
		if not _is_hair(uv):
			return -1.0
		if n.z > 0.4 and p.y < c.y + r.y * 0.6:
			return -1.0                                 # the fringe stays painted: lifted, its big triangles hung over the eyes
		if style == "ring" and p.y > c.y + r.y * 0.42:
			return -1.0                                 # bare on top
		var top := smoothstep(c.y - r.y * 0.2, c.y + r.y, p.y)
		if style in ["quiff", "full"]:
			return thick * (0.5 + top)
		return thick)
	match style:
		"quiff":
			for k in 4:
				_add(st, _ball(0.07), Vector3(c.x + (k - 1.5) * r.x * 0.36, c.y + r.y * (0.88 + 0.03 * k), c.z + r.z * 0.45), Vector3(-0.35, 0, 0.12 * (k - 1.5)), Vector3(1.0, 0.75, 1.5))
		"full":
			for k in 7:
				var a := TAU * k / 7.0
				_add(st, _ball(0.055), Vector3(c.x + cos(a) * r.x * 0.75, c.y + r.y * (0.86 + 0.08 * sin(k * 2.1)), c.z + sin(a) * r.z * 0.72))
		"curls":
			for k in 46:
				var a := k * 2.4
				var up := 1.0 - (k + 0.5) / 46.0 * 1.15
				var flat := sqrt(maxf(0.0, 1.0 - up * up))
				if sin(a) > 0.45 and up < 0.55:
					continue                            # not over the face
				_add(st, _ball(0.052 + 0.008 * sin(k * 1.7)), Vector3(c.x + cos(a) * flat * r.x * 1.06, c.y + up * r.y * 1.04, c.z + sin(a) * flat * r.z * 1.02))
		"bob", "long":
			_curtain(st, src, c, r, scale, style == "long")
		"ponytail", "braid":
			_add(st, _ball(0.05), Vector3(c.x, c.y + r.y * 0.45, c.z - r.z * 1.02))
			for k in 6:
				_add(st, _ball(0.052 - k * 0.0045), Vector3(c.x + (0.012 * (1 if k % 2 else -1) if style == "braid" else 0.0), c.y + r.y * 0.3 - k * 0.062, c.z - r.z * (1.13 - 0.008 * k * k)), Vector3.ZERO, Vector3(1, 1.25 if style == "ponytail" else 0.95, 0.9))
		"braids":
			for sx in [-1.0, 1.0]:
				for k in 6:
					_add(st, _ball(0.04 - k * 0.003), Vector3(c.x + sx * (r.x * 1.02 + 0.006 * (1 if k % 2 else -1)), c.y - r.y * 0.15 - k * 0.055, c.z - r.z * 0.12 + k * 0.004))
		"bun":
			_add(st, _ball(0.085), Vector3(c.x, c.y + r.y * 0.55, c.z - r.z * 1.12), Vector3.ZERO, Vector3(1, 0.95, 0.85))
		"topknot":
			_add(st, _tube(0.03, 0.04, 0.05), Vector3(c.x, c.y + r.y * 1.08, c.z - r.z * 0.15))
			_add(st, _ball(0.062), Vector3(c.x, c.y + r.y * 1.08 + 0.055, c.z - r.z * 0.18))
		"mohawk":
			for k in 8:
				var a := -0.75 + k * 0.36
				_add(st, _ball(0.05), Vector3(c.x, c.y + cos(a) * r.y * 1.06, c.z - sin(a) * r.z * 1.03), Vector3(-a, 0, 0), Vector3(0.55, 1.5, 1.05))


## Hair that hangs: one sheet of locks from ear to ear round the back, lying on
## the head itself as far down as there is head, then drawn in to the neck and
## down over the back. (It was a fence of straight tubes that stood off the head.)
static func _curtain(st: SurfaceTool, src: MeshInstance3D, c: Vector3, r: Vector3, scale: float, long: bool) -> void:
	var head: Array = _head_points(src, scale)
	const COLS := 33
	const ROWS := 12
	var top := c.y + r.y * 0.5
	var chin := c.y - r.y * 0.72
	var end := c.y - r.y * (3.5 if long else 1.02)
	var grid: Array = []
	for i in ROWS:
		var row: Array = []
		for j in COLS:
			var u := float(j) / (COLS - 1) * 2.0 - 1.0            # -1 .. 1, ear to ear
			var a := -PI * 0.5 + u * PI * 0.53                     # 0 = right, PI / 2 = front
			var lock := absf(sin(u * 17.0)) * 0.012 + sin(u * 41.0) * 0.003
			var low := end + (r.y * (0.55 if long else 0.1)) * u * u + absf(sin(u * 23.0)) * r.y * 0.1     # longest in the middle, ragged
			var y := lerpf(top, low, pow(float(i) / (ROWS - 1), 0.9))
			var rad := _reach(head, c, a, maxf(y, chin))
			var p := Vector3(c.x + cos(a) * rad, y, c.z + sin(a) * rad)
			var out := Vector3(cos(a), 0, sin(a))
			var k := smoothstep(top, top - r.y * 0.35, y)
			p += out * (0.012 + 0.014 * k + lock * k)
			if y < chin:                                         # below the head: in to the nape, then over the shoulders
				var d := clampf((chin - y) / (r.y * 0.9), 0.0, 1.0)
				p.x = lerpf(p.x, c.x + (p.x - c.x) * (0.84 if long else 0.94), d)
				if long:
					p.z = lerpf(p.z, minf(p.z, c.z - r.z * (0.98 - 0.25 * absf(u))), d)
					p.z -= 0.05 * smoothstep(chin - r.y * 0.6, chin - r.y * 2.4, y)      # the back leans out under it
			row.append(p)
		grid.append(row)
	for i in ROWS - 1:
		for j in COLS - 1:
			for v: Vector3 in [grid[i][j], grid[i + 1][j], grid[i][j + 1], grid[i][j + 1], grid[i + 1][j], grid[i + 1][j + 1]]:
				st.add_vertex(v)


## The corners of the head, in metres from its joint.
static func _head_points(src: MeshInstance3D, scale: float) -> Array:
	var a: Array = src.mesh.surface_get_arrays(0)
	var pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
	var wts: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / pos.size()
	var hb := -1
	for i in src.skin.get_bind_count():
		if str(src.skin.get_bind_name(i)) == "Head":
			hb = i
	var joint := src.skin.get_bind_pose(hb).affine_inverse().origin
	var tris: Array = []
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	for t in range(0, idx.size(), 3):
		var on := 0
		for j in 3:
			for w in per:
				if bones[idx[t + j] * per + w] == hb and wts[idx[t + j] * per + w] > 0.5:
					on += 1
		if on == 3:
			tris.append([(pos[idx[t]] - joint) * scale, (pos[idx[t + 1]] - joint) * scale, (pos[idx[t + 2]] - joint) * scale])
	return tris


## How far the head reaches from its upright axis at height y, looking along a.
static func _reach(tris: Array, c: Vector3, a: float, y: float) -> float:
	var from := Vector3(c.x, y, c.z)
	var dir := Vector3(cos(a), 0, sin(a))
	var best := 0.0
	for t: Array in tris:
		if (t[0].y < y and t[1].y < y and t[2].y < y) or (t[0].y > y and t[1].y > y and t[2].y > y):
			continue
		var hit = Geometry3D.ray_intersects_triangle(from, dir, t[0], t[1], t[2])
		if hit != null:
			best = maxf(best, (hit as Vector3).distance_to(from))
	return best if best > 0.0 else 0.09


static func _beard(st: SurfaceTool, src: MeshInstance3D, style: String, c: Vector3, r: Vector3, scale: float) -> void:
	var lip := c.y - r.y * 0.42            # just above the mouth
	var chin := c.y - r.y * 0.86
	var front := c.z + r.z * 0.98
	if style in ["beard", "long", "braided", "chops"]:
		_lift(st, src, scale, func(p: Vector3, uv: Vector2, n: Vector3) -> float:
			if _is_hair(uv) or p.z < c.z - r.z * 0.1 or n.z < -0.2:
				return -1.0
			var side := absf(p.x - c.x) / r.x
			if style == "chops":
				return 0.016 if side > 0.62 and p.y < c.y and p.y > chin else -1.0
			var line := lerpf(lip - r.y * 0.16, c.y - r.y * 0.05, smoothstep(0.35, 0.95, side))
			return 0.02 if p.y < line else -1.0)
	if style in ["beard", "long", "braided", "goatee"]:
		_add(st, _ball(0.052), Vector3(c.x, chin, front - 0.02), Vector3.ZERO, Vector3(1.0 if style == "goatee" else 1.7, 0.85, 0.7))
	if style == "goatee":
		_add(st, _tube(0.036, 0.008, 0.07), Vector3(c.x, chin - 0.055, front - 0.012), Vector3(-0.15, 0, 0))
	if style == "long":
		for k in 5:
			_add(st, _tube(0.05, 0.02, 0.24), Vector3(c.x + (k - 2) * 0.034, chin - 0.12 + absf(k - 2.0) * 0.022, front - 0.022), Vector3(-0.12, 0, (k - 2) * 0.09), Vector3(1, 1, 0.7))
	if style == "braided":
		for k in 5:
			_add(st, _ball(0.036 - k * 0.003), Vector3(c.x + 0.006 * (1 if k % 2 else -1), chin - 0.05 - k * 0.045, front - 0.018))
	if style in ["moustache", "beard", "long", "braided"]:
		for sx in [-1.0, 1.0]:
			_add(st, _ball(0.03), Vector3(c.x + sx * 0.032, lip, front + 0.004), Vector3(0, 0, sx * -0.3), Vector3(1.35, 0.5, 0.55))
