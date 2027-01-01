extends Node
## Art pass (S36): one smooth "clay" skin over a creature's primitive body.
## The procedural CreatureBody (capsules + spheres on animated joints) keeps
## doing all the animation; this node hides its body-material primitives and
## draws a single smooth surface instead, skinned to bones that copy those
## primitives' transforms every frame.
##
## Offline (tools/bake_creature_meshes.gd): the primitives are smooth-unioned
## into a distance field, polygonised with surface nets, and each vertex is
## weighted to its nearest primitives -> assets/creatures/smooth/<id>.res.
## Runtime: attach() loads that mesh, checks the primitive signature still
## matches (falls back to the primitives if the body plan changed).

const DIR := "res://assets/creatures/smooth/"
const BLEND := 0.065         # smooth-union radius (body units, size 1); S38: 0.09 melted muscles into balloons
const CELL := 0.05           # surface-nets cell size (body units)
const WEIGHT_FALLOFF := 0.07

var body: Node3D
var prims: Array = []        # MeshInstance3D primitives, bone i = prims[i]
var skel: Skeleton3D
var smooth: MeshInstance3D


# ------------------------------------------------------------------ shared

## Each species' smooth mesh took ~30 ms to read on its first spawn (in one
## frame): ask the loader threads for all of them when the world opens.
static func prefetch() -> int:
	var n := 0
	for f in DirAccess.get_files_at(DIR):
		var path := DIR + f.trim_suffix(".remap")
		if path.ends_with(".res") and not ResourceLoader.has_cached(path):
			if ResourceLoader.load_threaded_request(path, "", true) == OK:
				n += 1
	return n


## Body-material capsule / sphere primitives in a deterministic order.
static func collect(b: Node3D) -> Array:
	var out: Array = []
	var mat = b.get("_mat")
	for mi in b.find_children("*", "MeshInstance3D", true, false):
		if mi.material_override == mat and (mi.mesh is CapsuleMesh or mi.mesh is SphereMesh) and not mi.has_meta("smooth_skin"):
			out.append(mi)
	return out


## Transform of node n relative to the body (works out of the tree too).
static func rel(n: Node, b: Node3D) -> Transform3D:
	var t := Transform3D()
	while n != null and n != b:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


static func signature(list: Array) -> PackedStringArray:
	var sig := PackedStringArray()
	for mi in list:
		var m: Mesh = mi.mesh
		sig.append(("c%.3f/%.3f" % [m.radius, m.height]) if m is CapsuleMesh else ("s%.3f" % m.radius))
	return sig


# ------------------------------------------------------------------ bake

## Build the smooth skinned mesh for a body (rest pose, body-local units).
static func bake(b: Node3D) -> ArrayMesh:
	var list := collect(b)
	if list.is_empty():
		return null
	# Primitive table: inverse rest transform, kind, radius, half segment, scale.
	var P: Array = []
	var PB: Array = []          # each primitive's bounds (grown by the blend): culling
	var box := AABB()
	for i in list.size():
		var mi: MeshInstance3D = list[i]
		var t := rel(mi, b)
		var m: Mesh = mi.mesh
		var r: float = m.radius
		var half := maxf(0.0, m.height * 0.5 - r) if m is CapsuleMesh else 0.0
		var sc := t.basis.get_scale()
		P.append([t.affine_inverse(), r, half, minf(sc.x, minf(sc.y, sc.z))])
		var ab := t * m.get_aabb()
		PB.append(ab.grow(BLEND * 1.5 + CELL))
		box = ab if i == 0 else box.merge(ab)
	box = box.grow(BLEND * 2.0 + CELL * 2.0)
	var n := Vector3i((box.size / CELL).ceil()) + Vector3i.ONE
	var nx := n.x
	var ny := n.y
	var nz := n.z
	var field := PackedFloat32Array()
	field.resize(nx * ny * nz)
	# Blocks of BLK^3 samples evaluate only the primitives whose bounds reach
	# them (everything else is far outside: 1.0). ~5-10x faster than all-prims.
	const BLK := 6
	for bk in range(0, nz, BLK):
		for bj in range(0, ny, BLK):
			for bi in range(0, nx, BLK):
				var lo := box.position + Vector3(bi, bj, bk) * CELL
				var bb := AABB(lo, Vector3(BLK, BLK, BLK) * CELL)
				var sub_p: Array = []
				for q in P.size():
					if PB[q].intersects(bb):
						sub_p.append(P[q])
				for k in range(bk, mini(bk + BLK, nz)):
					for j in range(bj, mini(bj + BLK, ny)):
						for i in range(bi, mini(bi + BLK, nx)):
							field[(k * ny + j) * nx + i] = _sdf(sub_p, box.position + Vector3(i, j, k) * CELL) if not sub_p.is_empty() else 1.0
	# Surface nets: one vertex per sign-changing cell, at the mean edge crossing.
	var cell_vert := {}
	var verts := PackedVector3Array()
	var corners := [Vector3i(0, 0, 0), Vector3i(1, 0, 0), Vector3i(0, 1, 0), Vector3i(1, 1, 0),
		Vector3i(0, 0, 1), Vector3i(1, 0, 1), Vector3i(0, 1, 1), Vector3i(1, 1, 1)]
	var edges := [[0, 1], [2, 3], [4, 5], [6, 7], [0, 2], [1, 3], [4, 6], [5, 7], [0, 4], [1, 5], [2, 6], [3, 7]]
	for k in nz - 1:
		for j in ny - 1:
			for i in nx - 1:
				var v := PackedFloat32Array()
				v.resize(8)
				var inside := 0
				for c in 8:
					var cc: Vector3i = corners[c]
					v[c] = field[((k + cc.z) * ny + j + cc.y) * nx + i + cc.x]
					if v[c] < 0.0:
						inside += 1
				if inside == 0 or inside == 8:
					continue
				var acc := Vector3.ZERO
				var cnt := 0
				for e in edges:
					var a: float = v[e[0]]
					var bb: float = v[e[1]]
					if (a < 0.0) != (bb < 0.0):
						var tt := a / (a - bb)
						acc += Vector3(corners[e[0]]).lerp(Vector3(corners[e[1]]), tt)
						cnt += 1
				cell_vert[Vector3i(i, j, k)] = verts.size()
				verts.append(box.position + (Vector3(i, j, k) + acc / float(cnt)) * CELL)
	# Quads across every sign-changing grid edge, wound outward.
	var idx := PackedInt32Array()
	for k in range(1, nz - 1):
		for j in range(1, ny - 1):
			for i in range(1, nx - 1):
				var f0 := field[(k * ny + j) * nx + i]
				for axis in 3:
					var o := Vector3i(1, 0, 0) if axis == 0 else (Vector3i(0, 1, 0) if axis == 1 else Vector3i(0, 0, 1))
					var f1 := field[((k + o.z) * ny + j + o.y) * nx + i + o.x]
					if (f0 < 0.0) == (f1 < 0.0):
						continue
					var u := Vector3i(0, 1, 0) if axis == 0 else (Vector3i(0, 0, 1) if axis == 1 else Vector3i(1, 0, 0))
					var w := Vector3i(0, 0, 1) if axis == 0 else (Vector3i(1, 0, 0) if axis == 1 else Vector3i(0, 1, 0))
					var base := Vector3i(i, j, k)
					var q := [base, base - u, base - u - w, base - w]
					var ok := true
					for c in q:
						if not cell_vert.has(c):
							ok = false
					if not ok:
						continue
					var ids := [cell_vert[q[0]], cell_vert[q[1]], cell_vert[q[2]], cell_vert[q[3]]]
					if f0 < 0.0:
						ids.reverse()
					idx.append_array([ids[0], ids[1], ids[2], ids[0], ids[2], ids[3]])
	# Normals from the field gradient; bone weights from the nearest primitives.
	var normals := PackedVector3Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var colors := PackedColorArray()
	colors.resize(verts.size())
	normals.resize(verts.size())
	bones.resize(verts.size() * 4)
	weights.resize(verts.size() * 4)
	var e := CELL * 0.5
	for vi in verts.size():
		var p := verts[vi]
		var near: Array = []
		for q in P.size():
			if PB[q].has_point(p):
				near.append(P[q])
		if near.is_empty():
			near = P
		var g := Vector3(_sdf(near, p + Vector3(e, 0, 0)) - _sdf(near, p - Vector3(e, 0, 0)),
			_sdf(near, p + Vector3(0, e, 0)) - _sdf(near, p - Vector3(0, e, 0)),
			_sdf(near, p + Vector3(0, 0, e)) - _sdf(near, p - Vector3(0, 0, e)))
		normals[vi] = g.normalized() if g.length() > 0.0 else Vector3.UP
		# Baked shading (S38): ambient occlusion from the field (creases between legs
		# and body go dark) x countershading (darker back, lighter belly, as animals are).
		var nv := normals[vi]
		var occ := 0.0
		var near_ao: Array = []
		for q in P.size():
			if PB[q].grow(0.3).has_point(p):
				near_ao.append(P[q])
		for dk: float in [0.05, 0.12, 0.25]:
			occ += maxf(0.0, dk - _sdf(near_ao, p + nv * dk)) / dk * (0.5 if dk > 0.2 else 0.35)
		var ao := clampf(1.0 - occ * 0.9, 0.42, 1.0)
		var cs := lerpf(1.0, 0.8, smoothstep(-0.2, 0.9, nv.y))
		colors[vi] = Color(ao * cs, ao * cs, ao * cs)
		var ds: Array = []
		for pi in P.size():
			ds.append([_prim(P[pi], p), pi])
		ds.sort_custom(func(x, y): return x[0] < y[0])
		var dmin: float = ds[0][0]
		var tot := 0.0
		var ws := [0.0, 0.0, 0.0, 0.0]
		for s in 4:
			if s < ds.size():
				ws[s] = exp(-(float(ds[s][0]) - dmin) / WEIGHT_FALLOFF)
				tot += ws[s]
		for s in 4:
			bones[vi * 4 + s] = int(ds[s][1]) if s < ds.size() else 0
			weights[vi * 4 + s] = ws[s] / tot if tot > 0.0 else (1.0 if s == 0 else 0.0)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.set_meta("signature", signature(list))
	mesh.set_meta("baked_shading", true)
	var rests: Array = []
	for mi in list:
		rests.append(rel(mi, b))
	mesh.set_meta("rests", rests)
	return mesh


static func _prim(pr: Array, p: Vector3) -> float:
	var q: Vector3 = (pr[0] as Transform3D) * p
	var half: float = pr[2]
	q.y -= clampf(q.y, -half, half)
	return (q.length() - float(pr[1])) * float(pr[3])


static func _sdf(P: Array, p: Vector3) -> float:
	var d := 1e9
	for pr in P:
		var b := _prim(pr, p)
		var h := maxf(BLEND - absf(d - b), 0.0) / BLEND
		d = minf(d, b) - h * h * BLEND * 0.25
	return d


# ------------------------------------------------------------------ runtime

## Put the baked smooth skin on a built body. Returns the skin node or null
## (no bake for this species, or the body plan changed since the bake).
static func attach(b: Node3D, species: String) -> Node:
	var path := DIR + species + ".res"
	if not ResourceLoader.exists(path):
		return null
	var mesh = load(path)
	if not mesh is ArrayMesh:
		return null
	var list := collect(b)
	if signature(list) != PackedStringArray(mesh.get_meta("signature", PackedStringArray())):
		return null
	var node = load("res://scripts/creatures/smooth_body.gd").new()
	node.name = "SmoothSkin"
	node.body = b
	node.prims = list
	b.add_child(node)
	var sk := Skeleton3D.new()
	sk.name = "Skel"
	b.add_child(sk)
	var skin := Skin.new()
	var rests: Array = mesh.get_meta("rests", [])
	for i in list.size():
		sk.add_bone("p%d" % i)
		skin.add_bind(i, (rests[i] as Transform3D).affine_inverse())
	var mi := MeshInstance3D.new()
	mi.name = "Smooth"
	mi.set_meta("smooth_skin", true)
	mi.mesh = mesh
	mi.skin = skin
	mi.material_override = b.get("_mat")
	var bm = b.get("_mat")
	if bm is StandardMaterial3D and mesh.get_meta("baked_shading", false):
		(bm as StandardMaterial3D).vertex_color_use_as_albedo = true   # AO + countershading
	sk.add_child(mi)
	mi.skeleton = NodePath("..")
	node.skel = sk
	node.smooth = mi
	for p in list:
		(p as MeshInstance3D).layers = 0          # hidden, but its children (eyes, teeth) still draw
		(p as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node._update()
	return node


func _process(_dt: float) -> void:
	_update()


func _update() -> void:
	if skel == null or body == null:
		return
	for i in prims.size():
		var p: MeshInstance3D = prims[i]
		if is_instance_valid(p):
			skel.set_bone_pose(i, rel(p, body))
