extends RefCounted
## Furniture and food from simple shapes, for the rooms behind the doors
## (interiors.gd) and the temples and squares (civic.gd).
##
## Pieces are only collected here; flush() turns them into one MultiMesh per
## shape and material, so a full room is a few dozen draws. Everything is placed
## relative to `base` (x right, y up, +z the side people sit or stand at).

const TEX := "res://assets/textures/"

var base := Transform3D.IDENTITY
var body: StaticBody3D = null            # gets a box for everything solid
var holder: Node3D = null                # lights and other real nodes go here
var seats: Array = []                    # where people can be: {at: Transform3D, act: "sit"/"sleep"/"stand"}
var rng := RandomNumberGenerator.new()
var served: Dictionary = {}              # what is on the tables: "bread", "wine", "cloth" (tests)

var _parts: Dictionary = {}              # "shape|material" -> [[Transform3D, Color], ...]
static var _meshes: Dictionary = {}
static var _mats: Dictionary = {}

const WOOD := Color(0.5, 0.33, 0.2)
const PALE := Color(0.95, 0.92, 0.84)
const IRON := Color(0.22, 0.22, 0.25)
const GOLD := Color(1.0, 0.74, 0.3)
const CRUST := Color(0.72, 0.42, 0.17)

# outlines turned on a lathe: [radius, height], unit size
const TURNED := {
	"bottle": [[0.0, 0.0], [0.13, 0.0], [0.14, 0.03], [0.14, 0.55], [0.11, 0.66], [0.05, 0.74], [0.045, 0.96], [0.055, 0.97], [0.055, 1.0], [0.0, 1.0]],
	"glass": [[0.0, 0.0], [0.2, 0.0], [0.19, 0.03], [0.03, 0.08], [0.025, 0.45], [0.12, 0.52], [0.21, 0.68], [0.2, 0.86], [0.16, 1.0], [0.15, 1.0], [0.18, 0.85], [0.18, 0.7], [0.0, 0.55]],
	"wine": [[0.0, 0.56], [0.1, 0.57], [0.175, 0.69], [0.178, 0.8], [0.0, 0.8]],
	"plate": [[0.0, 0.0], [0.3, 0.0], [0.5, 0.6], [0.5, 1.0], [0.3, 0.4], [0.0, 0.4]],
	"bowl": [[0.0, 0.0], [0.22, 0.0], [0.42, 0.45], [0.5, 1.0], [0.45, 1.0], [0.36, 0.5], [0.0, 0.25]],
	"mug": [[0.0, 0.0], [0.42, 0.0], [0.42, 1.0], [0.36, 1.0], [0.36, 0.7], [0.0, 0.7]],
	"jug": [[0.0, 0.0], [0.25, 0.0], [0.38, 0.25], [0.36, 0.5], [0.2, 0.78], [0.24, 1.0], [0.18, 1.0], [0.14, 0.8], [0.0, 0.8]],
	"pot": [[0.0, 0.0], [0.3, 0.0], [0.48, 0.2], [0.5, 0.6], [0.42, 0.85], [0.48, 1.0], [0.4, 1.0], [0.36, 0.8], [0.0, 0.7]],
	"barrel": [[0.0, 0.0], [0.38, 0.0], [0.47, 0.25], [0.5, 0.5], [0.47, 0.75], [0.38, 1.0], [0.34, 1.0], [0.34, 0.94], [0.0, 0.94]],
	"leg": [[0.0, 0.0], [0.4, 0.0], [0.5, 0.06], [0.3, 0.12], [0.28, 0.3], [0.5, 0.6], [0.34, 0.8], [0.5, 0.88], [0.5, 1.0], [0.0, 1.0]],
	"bell": [[0.5, 0.0], [0.42, 0.12], [0.33, 0.45], [0.27, 0.78], [0.14, 0.94], [0.0, 1.0]],
	"dress": [[0.0, 0.0], [0.5, 0.0], [0.42, 0.25], [0.24, 0.58], [0.3, 0.78], [0.26, 0.92], [0.09, 1.0], [0.0, 1.0]],
	"flame": [[0.0, 0.0], [0.3, 0.12], [0.42, 0.32], [0.3, 0.62], [0.1, 0.88], [0.0, 1.0]],
	"egg": [[0.0, 0.0], [0.24, 0.06], [0.4, 0.2], [0.48, 0.4], [0.44, 0.62], [0.32, 0.82], [0.16, 0.95], [0.0, 1.0]],
	"cap": [[0.0, 0.0], [0.5, 0.0], [0.47, 0.35], [0.33, 0.72], [0.15, 0.94], [0.0, 1.0]],
	"horn": [[0.07, 0.0], [0.1, 0.4], [0.18, 0.7], [0.34, 0.9], [0.5, 1.0], [0.46, 1.0], [0.3, 0.88], [0.14, 0.68], [0.05, 0.4]],
	"sack": [[0.0, 0.0], [0.42, 0.0], [0.5, 0.2], [0.46, 0.55], [0.3, 0.76], [0.16, 0.82], [0.24, 1.0], [0.0, 0.9]],
}


# ------------------------------------------------------------------ shapes

func put(shape: String, kind: String, col: Color, size: Vector3, at: Vector3, rot := Vector3.ZERO) -> void:
	var k := shape + "|" + kind
	if not _parts.has(k):
		_parts[k] = []
	_parts[k].append([base * Transform3D(Basis.from_euler(rot) * Basis.from_scale(size), at), col])


## Boxes and rods are placed by their middle, turned shapes by their foot.
func box(kind: String, col: Color, size: Vector3, at: Vector3, rot := Vector3.ZERO) -> void:
	put("box", kind, col, size, at, rot)


func rod(kind: String, col: Color, r: float, h: float, at: Vector3, rot := Vector3.ZERO) -> void:
	put("rod", kind, col, Vector3(r * 2.0, h, r * 2.0), at, rot)


func ball(kind: String, col: Color, size: Vector3, at: Vector3, rot := Vector3.ZERO) -> void:
	put("ball", kind, col, size, at, rot)


func turned(shape: String, kind: String, col: Color, w: float, h: float, at: Vector3, rot := Vector3.ZERO) -> void:
	put(shape, kind, col, Vector3(w, h, w), at, rot)


func between(kind: String, col: Color, a: Vector3, b: Vector3, r: float) -> void:
	var d := b - a
	if d.length() < 0.001:
		return
	var up := d.normalized()
	var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	var k := "rod|" + kind
	if not _parts.has(k):
		_parts[k] = []
	_parts[k].append([base * Transform3D(Basis(side * r * 2.0, d, side.cross(up) * r * 2.0), (a + b) * 0.5), col])


## A box you can't walk through.
func solid(size: Vector3, at: Vector3, rot_y := 0.0) -> void:
	if body == null:
		return
	var cs := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	cs.shape = s
	cs.transform = base * Transform3D(Basis(Vector3.UP, rot_y), at)
	body.add_child(cs)


func light(col: Color, energy: float, reach: float, at: Vector3, shadow := false) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 1.3
	l.shadow_enabled = shadow
	l.position = base * at
	holder.add_child(l)
	return l


func seat(act: String, at: Vector3, yaw := 0.0) -> void:
	seats.append({"act": act, "at": base * Transform3D(Basis(Vector3.UP, yaw), at)})


## Runs `f` with everything moved to `at` and turned by `yaw`.
func place(at: Vector3, yaw: float, f: Callable) -> void:
	var was := base
	base = base * Transform3D(Basis(Vector3.UP, yaw), at)
	f.call()
	base = was


func flush(to: Node3D, far := 0.0) -> int:
	var n := 0
	for k: String in _parts:
		var id := k.split("|")
		var list: Array = _parts[k]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh(id[0])
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i][0])
			mm.set_instance_color(i, list[i][1])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mat(id[1])
		if id[1] in ["glow", "clear", "pane"]:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if far > 0.0:
			mmi.visibility_range_end = far
		to.add_child(mmi)
		n += list.size()
	_parts = {}
	return n


static func mesh(id: String) -> Mesh:
	if _meshes.has(id):
		return _meshes[id]
	var m: Mesh
	match id:
		"leaves":                                # a crown in a 1 x 1 x 1 box
			m = load("res://scripts/world/terrain_streamer.gd").card_crown(0.5, 0.5, 46, 5, 0.42)
		"box":
			m = BoxMesh.new()
		"rod":
			var c := CylinderMesh.new()
			c.top_radius = 0.5
			c.bottom_radius = 0.5
			c.height = 1.0
			c.radial_segments = 14
			c.rings = 1
			m = c
		"round":                              # a rod seen close to
			var c := CylinderMesh.new()
			c.top_radius = 0.5
			c.bottom_radius = 0.5
			c.height = 1.0
			c.radial_segments = 28
			c.rings = 1
			m = c
		"cone":
			var c := CylinderMesh.new()
			c.top_radius = 0.0
			c.bottom_radius = 0.5
			c.height = 1.0
			c.radial_segments = 14
			c.rings = 1
			m = c
		"hex":
			var c := CylinderMesh.new()
			c.top_radius = 0.5
			c.bottom_radius = 0.5
			c.height = 1.0
			c.radial_segments = 6
			c.rings = 1
			m = c
		"ring":
			var t := TorusMesh.new()
			t.inner_radius = 0.42
			t.outer_radius = 0.5
			t.rings = 24
			t.ring_segments = 8
			m = t
		"ball":
			var s := SphereMesh.new()
			s.radius = 0.5
			s.height = 1.0
			s.radial_segments = 16
			s.rings = 8
			m = s
		"plane":
			var q := QuadMesh.new()
			m = q
		_:
			m = _lathe(TURNED[id])
	_meshes[id] = m
	return m


static func _lathe(line: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 18
	for i in line.size() - 1:
		var a := Vector2(line[i][0], line[i][1])
		var b := Vector2(line[i + 1][0], line[i + 1][1])
		var out := Vector2(b.y - a.y, a.x - b.x).normalized()
		for s in n:
			var p: Array = []
			for q in [[a, s], [b, s], [b, s + 1], [a, s + 1]]:
				var ang := TAU * float(q[1]) / n
				p.append([Vector3(cos(ang) * q[0].x, q[0].y, sin(ang) * q[0].x), Vector3(cos(ang) * out.x, out.y, sin(ang) * out.x)])
			for t in [0, 2, 1, 0, 3, 2]:
				st.set_normal(p[t][1])
				st.add_vertex(p[t][0])
	return st.commit()


## Normal maps behind the textured kinds (albedo: TEX + "neutral/<kind>.jpg").
const SKIN_TEX := {"wood": "props/weathered_brown_planks", "stone": "building/castle_brick_07", "plaster": "props/plastered_wall_04",
	"plate": "building/metal_plate", "bark": "props/bark_brown_02", "straw": "building/thatch_roof_angled"}


## Every texture mat() can load, so a loader thread can read them early (Civic.prefetch).
static func texture_paths() -> PackedStringArray:
	var out := PackedStringArray([TEX + "neutral/slab.jpg", "res://assets/textures/foliage/leaf_card.png"])
	for kind: String in SKIN_TEX:
		out.append(TEX + "neutral/%s.jpg" % kind)
		out.append(TEX + str(SKIN_TEX[kind]) + "_nor_gl_1k.jpg")
	return out


## Materials take their colour from each piece; "glow" goes past white on purpose.
const LEAVES := {"leaf_wool": Color(0.38, 0.56, 0.22), "leaf_copper": Color(0.8, 0.34, 0.12)}


static func mat(kind: String) -> Material:
	if _mats.has(kind):
		return _mats[kind]
	if LEAVES.has(kind):                       # put these on the "leaves" mesh, in Color.WHITE
		var lm := ShaderMaterial.new()
		lm.shader = load("res://assets/shaders/foliage_cards.gdshader")
		lm.set_shader_parameter("leaf_tex", load("res://assets/textures/foliage/leaf_card.png"))
		lm.set_shader_parameter("albedo", LEAVES[kind])
		lm.set_shader_parameter("backlight_col", (LEAVES[kind] as Color).lightened(0.2))
		lm.set_shader_parameter("sway", 0.02)
		_mats[kind] = lm
		return lm
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = kind != "glow"
	m.roughness = 0.8
	var tex: String = SKIN_TEX.get(kind, "")
	match kind:
		"slab":
			m.albedo_texture = load(TEX + "neutral/slab.jpg")
			m.uv1_triplanar = true
			m.uv1_world_triplanar = true
			m.uv1_scale = Vector3.ONE * 0.36
			m.roughness = 0.55
	if tex != "":
		m.albedo_texture = load(TEX + "neutral/%s.jpg" % kind)
		m.normal_enabled = true
		m.normal_texture = load(TEX + tex + "_nor_gl_1k.jpg")
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * {"wood": 0.8, "stone": 0.4, "plaster": 0.35, "plate": 0.5, "bark": 0.6, "straw": 0.6}[kind]
	match kind:
		"plate":
			m.metallic = 0.55
			m.roughness = 0.5
		"metal":
			m.metallic = 0.75
			m.roughness = 0.32
		"shiny":
			m.roughness = 0.12
			m.clearcoat_enabled = true
		"glow":
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		"clear":
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 0.05
			m.metallic_specular = 0.9
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"cloth":
			m.roughness = 1.0
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"pane":                                  # window glass: main colour set by the hour (interiors.gd)
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mats[kind] = m
	return m


# ------------------------------------------------------------------ food

func loaf(at: Vector3, s := 1.0, yaw := 0.0) -> void:
	ball("plain", CRUST, Vector3(0.34, 0.16, 0.19) * s, at + Vector3(0, 0.07 * s, 0), Vector3(0, yaw, 0))
	for i in 3:
		var off := Vector3((i - 1) * 0.08 * s, 0.142 * s, 0).rotated(Vector3.UP, yaw)
		ball("plain", Color(0.93, 0.76, 0.5), Vector3(0.022, 0.02, 0.12) * s, at + off, Vector3(0, yaw + 0.5, 0))


func bread_board(at: Vector3, yaw := 0.0) -> void:
	served["bread"] = true
	box("wood", WOOD * 1.3, Vector3(0.5, 0.03, 0.28), at + Vector3(0, 0.015, 0), Vector3(0, yaw, 0))
	var r := Basis(Vector3.UP, yaw)
	loaf(at + r * Vector3(-0.06, 0.03, 0), 1.0, yaw)
	for i in 2:                                  # slices already cut
		rod("plain", Color(0.96, 0.86, 0.66), 0.07, 0.025, at + r * Vector3(0.15 + i * 0.045, 0.05 + i * 0.012, 0.01), Vector3(0, yaw, PI * 0.5 - 0.9))
	box("metal", Color(0.8, 0.82, 0.85), Vector3(0.2, 0.006, 0.026), at + r * Vector3(0.12, 0.036, 0.11), Vector3(0, yaw + 0.15, 0))
	box("wood", WOOD * 0.7, Vector3(0.09, 0.016, 0.024), at + r * Vector3(0.255, 0.04, 0.09), Vector3(0, yaw + 0.15, 0))


func soup(at: Vector3, col := Color(0.6, 0.42, 0.18)) -> void:
	turned("bowl", "plain", Color(0.62, 0.5, 0.38), 0.24, 0.09, at)
	rod("shiny", col, 0.09, 0.01, at + Vector3(0, 0.065, 0))
	between("wood", WOOD, at + Vector3(0.03, 0.07, 0), at + Vector3(0.17, 0.13, 0.05), 0.008)


func mug(at: Vector3, col := Color(0.55, 0.42, 0.3)) -> void:
	turned("mug", "plain", col, 0.11, 0.13, at)
	put("ring", "plain", col, Vector3(0.09, 0.1, 0.09), at + Vector3(0.065, 0.065, 0), Vector3(PI * 0.5, 0, 0))


func plate(at: Vector3, col: Color, full := true) -> void:
	turned("plate", "shiny", col, 0.3, 0.03, at)
	if full:
		for i in 3:
			var a := rng.randf() * TAU
			var c: Color = [Color(0.55, 0.2, 0.12), Color(0.35, 0.55, 0.2), Color(0.9, 0.7, 0.35)][i]
			ball("shiny", c, Vector3(0.09, 0.05, 0.07), at + Vector3(cos(a) * 0.05, 0.03, sin(a) * 0.05), Vector3(0, a, 0))


func wine_glass(at: Vector3) -> void:
	served["wine"] = true
	turned("glass", "clear", Color(0.9, 0.95, 1.0, 0.35), 0.19, 0.21, at)
	turned("wine", "shiny", Color(0.42, 0.02, 0.08), 0.19, 0.21, at)


func bottle(at: Vector3, col := Color(0.05, 0.16, 0.08), label := Color(0.95, 0.9, 0.75)) -> void:
	turned("bottle", "shiny", col, 0.32, 0.34, at)
	rod("plain", label, 0.0455, 0.09, at + Vector3(0, 0.1, 0))
	rod("shiny", Color(0.6, 0.1, 0.12), 0.018, 0.05, at + Vector3(0, 0.32, 0))


func jug(at: Vector3, col := Color(0.6, 0.45, 0.32)) -> void:
	turned("jug", "plain", col, 0.24, 0.27, at)
	put("ring", "plain", col, Vector3(0.13, 0.12, 0.18), at + Vector3(0.1, 0.15, 0), Vector3(PI * 0.5, 0, 0))


## A whole roast bird on its platter, with roots round it.
func roast(at: Vector3, dish := GOLD) -> void:
	put("rod", "metal", dish, Vector3(0.62, 0.025, 0.42), at + Vector3(0, 0.02, 0))
	var skin := Color(0.62, 0.3, 0.1)
	ball("shiny", skin, Vector3(0.36, 0.22, 0.25), at + Vector3(0, 0.13, 0))
	ball("shiny", skin * 1.1, Vector3(0.2, 0.17, 0.2), at + Vector3(-0.1, 0.17, 0))
	for z: float in [-1.0, 1.0]:
		ball("shiny", skin, Vector3(0.2, 0.1, 0.1), at + Vector3(0.1, 0.12, 0.1 * z), Vector3(0, -0.4 * z, 0.3))
		between("plain", PALE, at + Vector3(0.18, 0.14, 0.13 * z), at + Vector3(0.27, 0.18, 0.16 * z), 0.013)
		ball("plain", PALE, Vector3(0.04, 0.04, 0.04), at + Vector3(0.275, 0.182, 0.162 * z))
		ball("shiny", skin * 0.9, Vector3(0.16, 0.05, 0.09), at + Vector3(-0.06, 0.15, 0.13 * z))
	for i in 9:
		var a := TAU * i / 9.0
		ball("shiny", [Color(0.9, 0.42, 0.1), Color(0.85, 0.7, 0.35), Color(0.3, 0.5, 0.15)][i % 3], Vector3(0.07, 0.055, 0.06), at + Vector3(cos(a) * 0.255, 0.055, sin(a) * 0.165))


func ham(at: Vector3) -> void:
	put("rod", "metal", Color(0.85, 0.85, 0.9), Vector3(0.5, 0.025, 0.34), at + Vector3(0, 0.02, 0))
	ball("shiny", Color(0.72, 0.3, 0.24), Vector3(0.34, 0.24, 0.24), at + Vector3(-0.03, 0.14, 0), Vector3(0, 0, 0.2))
	rod("shiny", Color(0.92, 0.55, 0.5), 0.1, 0.03, at + Vector3(-0.17, 0.13, 0), Vector3(0, 0, PI * 0.5 + 0.2))
	between("plain", PALE, at + Vector3(0.1, 0.17, 0), at + Vector3(0.25, 0.21, 0), 0.018)
	for i in 3:
		rod("shiny", Color(0.92, 0.55, 0.5), 0.09, 0.012, at + Vector3(-0.2 - i * 0.012, 0.045 + i * 0.01, 0.06 * (i - 1)), Vector3(0, 0, 0.12))


func cheese(at: Vector3, s := 1.0) -> void:
	rod("plain", Color(0.95, 0.76, 0.3), 0.13 * s, 0.09 * s, at + Vector3(0, 0.045 * s, 0))
	box("plain", Color(1.0, 0.9, 0.6), Vector3(0.13, 0.092, 0.05) * s, at + Vector3(0.1 * s, 0.046 * s, 0.02), Vector3(0, 0.4, 0))
	put("cone", "plain", Color(1.0, 0.88, 0.55), Vector3(0.12, 0.06, 0.09) * s, at + Vector3(0.24 * s, 0.03 * s, 0.05))


func fruit(at: Vector3, dish: Color) -> void:
	turned("bowl", "shiny", dish, 0.36, 0.14, at)
	for i in 8:
		var a := i * 2.4
		var r := 0.1 if i < 6 else 0.02
		ball("shiny", [Color(0.75, 0.12, 0.1), Color(0.9, 0.55, 0.1), Color(0.5, 0.65, 0.15)][i % 3], Vector3.ONE * 0.09, at + Vector3(cos(a) * r, 0.14 + (0.05 if i >= 6 else 0.0), sin(a) * r))
	for i in 10:                                 # grapes over the edge
		ball("shiny", Color(0.35, 0.1, 0.4), Vector3.ONE * 0.036, at + Vector3(0.15 + (i % 3) * 0.018, 0.13 - int(i / 3.0) * 0.022, (i % 2) * 0.03 - 0.015))


func stew(at: Vector3, col := Color(0.5, 0.25, 0.1)) -> void:
	turned("pot", "metal", IRON, 0.36, 0.24, at)
	rod("shiny", col, 0.145, 0.01, at + Vector3(0, 0.175, 0))
	for i in 5:
		ball("shiny", [Color(0.9, 0.45, 0.12), Color(0.45, 0.2, 0.12), Color(0.9, 0.8, 0.5)][i % 3], Vector3(0.06, 0.035, 0.05), at + Vector3(cos(i * 1.3) * 0.08, 0.185, sin(i * 1.3) * 0.08))
	between("wood", WOOD, at + Vector3(0.05, 0.16, 0), at + Vector3(0.2, 0.34, 0.06), 0.012)


## What each guild adds to its table, rich or poor.
func dish(at: Vector3, guild: String) -> void:
	match guild:
		"rotbloom_circle":
			turned("plate", "plain", Color(0.35, 0.32, 0.26), 0.34, 0.04, at)
			for i in 5:
				var p := at + Vector3(cos(i * 1.26) * 0.08, 0.03, sin(i * 1.26) * 0.08)
				rod("plain", PALE, 0.014, 0.05, p + Vector3(0, 0.02, 0))
				turned("cap", "shiny", Color(0.72, 0.5, 0.86) if i % 2 else Color(0.82, 0.68, 0.48), 0.09, 0.05, p + Vector3(0, 0.04, 0))
		"gilded_accord":
			turned("plate", "metal", GOLD, 0.34, 0.03, at)
			for i in 7:
				var a := TAU * i / 6.0
				put("hex", "shiny", Color(1.0, 0.66, 0.12), Vector3(0.085, 0.06, 0.085), at + (Vector3(cos(a) * 0.078, 0.05, sin(a) * 0.078) if i < 6 else Vector3(0, 0.05, 0)))
		"veilmind", "azure_concord":
			turned("plate", "shiny", Color(0.8, 0.84, 0.92), 0.4, 0.03, at)
			ball("shiny", Color(0.45, 0.55, 0.62), Vector3(0.28, 0.05, 0.085), at + Vector3(0, 0.045, 0))
			put("cone", "shiny", Color(0.4, 0.5, 0.58), Vector3(0.09, 0.08, 0.02), at + Vector3(0.15, 0.045, 0), Vector3(0, 0, PI * 0.5))
			for i in 3:
				rod("shiny", Color(1.0, 0.9, 0.3), 0.03, 0.008, at + Vector3(-0.08 + i * 0.07, 0.035, 0.075))
		"quickgene_lab":
			turned("bowl", "shiny", Color(0.55, 0.85, 0.78), 0.32, 0.1, at)
			for i in 5:
				turned("egg", "shiny", Color(0.96, 0.92, 0.84) if i % 2 else Color(0.7, 0.88, 0.8), 0.09, 0.11, at + Vector3(cos(i * 1.26) * 0.07, 0.06, sin(i * 1.26) * 0.07))
		"verdant_wardens":
			cheese(at, 1.2)
		"thornwild_pact":
			ham(at)
		"cinderhorde":
			for i in 4:                              # skewers off the vent
				between("metal", IRON, at + Vector3(-0.17, 0.03, -0.09 + i * 0.06), at + Vector3(0.17, 0.03, -0.09 + i * 0.06), 0.005)
				for j in 4:
					ball("shiny", Color(0.5, 0.2, 0.08) if j % 2 else Color(0.8, 0.25, 0.12), Vector3(0.05, 0.045, 0.045), at + Vector3(-0.1 + j * 0.065, 0.035, -0.09 + i * 0.06))
		_:
			turned("bowl", "plain", Color(0.7, 0.5, 0.35), 0.32, 0.1, at)
			for i in 7:
				ball("plain", Color(0.72, 0.52, 0.3), Vector3(0.08, 0.065, 0.065), at + Vector3(cos(i * 2.2) * 0.07, 0.08 + (0.04 if i > 4 else 0.0), sin(i * 2.2) * 0.07))


func candle(at: Vector3, h := 0.14, lit := true) -> void:
	rod("plain", Color(0.98, 0.93, 0.78), 0.022, h, at + Vector3(0, h * 0.5, 0))
	if lit:
		turned("flame", "glow", Color(3.0, 1.9, 0.7), 0.045, 0.08, at + Vector3(0, h, 0))


func candlestick(at: Vector3, col := GOLD) -> void:
	turned("plate", "metal", col, 0.18, 0.025, at)
	rod("metal", col, 0.015, 0.34, at + Vector3(0, 0.17, 0))
	between("metal", col, at + Vector3(-0.14, 0.26, 0), at + Vector3(0.14, 0.26, 0), 0.011)
	for i in 3:
		var p := at + Vector3((i - 1) * 0.14, 0.34 if i == 1 else 0.27, 0)
		turned("bowl", "metal", col, 0.07, 0.03, p)
		candle(p + Vector3(0, 0.02, 0), 0.13)


func flowers(at: Vector3, col: Color) -> void:
	turned("jug", "shiny", Color(0.85, 0.88, 0.95), 0.16, 0.2, at)
	for i in 7:
		var a := i * 2.4
		var tip := at + Vector3(cos(a) * 0.1, 0.36 + (i % 3) * 0.05, sin(a) * 0.1)
		between("plain", Color(0.3, 0.5, 0.2), at + Vector3(0, 0.17, 0), tip, 0.005)
		ball("plain", col.lerp(Color.WHITE, (i % 3) * 0.3), Vector3(0.075, 0.055, 0.075), tip)


# ------------------------------------------------------------------ furniture

func chair(st: Dictionary, means: int) -> void:      # faces -z, toward the table
	var w: Color = st["wood"]
	if means == 0:
		stool(st)
		return
	for x: float in [-0.19, 0.19]:
		for z: float in [-0.18, 0.2]:
			box("wood", w, Vector3(0.05, 0.46 if z < 0 else 1.05, 0.05), Vector3(x, 0.23 if z < 0 else 0.525, z))
	box("wood", w, Vector3(0.46, 0.05, 0.46), Vector3(0, 0.46, 0))
	if means == 2:
		box("cloth", st["cloth"], Vector3(0.42, 0.08, 0.42), Vector3(0, 0.51, 0))
		box("cloth", st["cloth"], Vector3(0.36, 0.5, 0.05), Vector3(0, 0.84, 0.18))
		box("metal", GOLD, Vector3(0.46, 0.05, 0.07), Vector3(0, 1.1, 0.2))
		for x: float in [-0.21, 0.21]:
			ball("metal", GOLD, Vector3.ONE * 0.075, Vector3(x, 1.13, 0.2))
	else:
		for y: float in [0.68, 0.84, 1.0]:
			box("wood", w * 1.15, Vector3(0.34, 0.07, 0.025), Vector3(0, y, 0.2))


func stool(st: Dictionary) -> void:
	rod("wood", st["wood"], 0.18, 0.05, Vector3(0, 0.45, 0))
	for i in 3:
		var a := TAU * i / 3.0
		between("wood", (st["wood"] as Color) * 0.85, Vector3(cos(a) * 0.1, 0.44, sin(a) * 0.1), Vector3(cos(a) * 0.17, 0, sin(a) * 0.17), 0.02)


func bench(st: Dictionary, long := 1.6, back := false) -> void:
	var w: Color = st["wood"]
	box("wood", w, Vector3(long, 0.06, 0.38), Vector3(0, 0.45, 0))
	for x: float in [-long * 0.5 + 0.12, long * 0.5 - 0.12]:
		box("wood", w * 0.8, Vector3(0.07, 0.43, 0.34), Vector3(x, 0.215, 0))
		if back:
			box("wood", w * 0.8, Vector3(0.07, 0.95, 0.06), Vector3(x, 0.47, 0.2))
	box("wood", w * 0.8, Vector3(long - 0.3, 0.05, 0.05), Vector3(0, 0.2, 0))
	if back:
		for y: float in [0.68, 0.86]:
			box("wood", w * 1.1, Vector3(long, 0.11, 0.035), Vector3(0, y, 0.2))
	solid(Vector3(long, 0.5, 0.4), Vector3(0, 0.25, 0))


## A dining table laid for `n`, by means: bare boards and bread, a stew to
## share, or a cloth to the knee with a roast and wine.
func dining(st: Dictionary, means: int, n: int, guild: String, laid := true) -> void:
	n = clampi(n, 1, 8)
	var long := 0.9 + 0.62 * ceilf(n * 0.5) if n > 2 else 1.3
	var wide := 1.15 if means == 2 else 0.9
	var w: Color = st["wood"]
	var top := 0.78
	box("wood", w, Vector3(long, 0.06, wide), Vector3(0, top - 0.03, 0))
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var p := Vector3(x * (long * 0.5 - 0.1), 0, z * (wide * 0.5 - 0.1))
			if means == 2:
				turned("leg", "wood", w * 0.8, 0.14, top - 0.05, p)
			else:
				box("wood", w * 0.85, Vector3(0.08, top - 0.05, 0.08), p + Vector3(0, (top - 0.05) * 0.5, 0))
	solid(Vector3(long, top, wide), Vector3(0, top * 0.5, 0))
	if means == 2:                               # cloth, folds, runner and fringe
		served["cloth"] = true
		var c: Color = st["linen"]
		box("cloth", c, Vector3(long + 0.06, 0.02, wide + 0.06), Vector3(0, top + 0.01, 0))
		for side in 4:
			var along := long if side % 2 == 0 else wide
			var out := (wide if side % 2 == 0 else long) * 0.5 + 0.035
			var folds := int(along / 0.11)
			for i in folds:
				var q := Vector3((float(i) + 0.5) / folds * (along + 0.06) - (along + 0.06) * 0.5, top - 0.18, out + (0.012 if i % 2 else -0.004)).rotated(Vector3.UP, side * PI * 0.5)
				box("cloth", c * (1.0 if i % 2 else 0.86), Vector3((along + 0.06) / folds + 0.004, 0.38, 0.02), q, Vector3(0, side * PI * 0.5, 0))
		box("cloth", st["cloth"], Vector3(long + 0.08, 0.012, 0.36), Vector3(0, top + 0.022, 0))
		for x: float in [-1.0, 1.0]:
			box("cloth", st["cloth"], Vector3(0.012, 0.3, 0.36), Vector3(x * (long * 0.5 + 0.055), top - 0.13, 0))
			for i in 7:
				rod("metal", GOLD, 0.009, 0.07, Vector3(x * (long * 0.5 + 0.055), top - 0.31, -0.15 + i * 0.05))
		top += 0.03
	var per := ceili(n * 0.5)
	for i in n:
		var s := 1.0 if i % 2 == 0 else -1.0
		var x := (float(int(i / 2.0)) - (per - 1) * 0.5) * 0.62
		var z := (wide * 0.5 + 0.28) * s
		place(Vector3(x, 0, z), 0.0 if s > 0 else PI, chair.bind(st, means))
		seat("sit", Vector3(x, 0, z), 0.0 if s < 0 else PI)
		if not laid:
			continue
		var set_at := Vector3(x, top, (wide * 0.5 - 0.2) * s)
		match means:
			0: soup(set_at)
			1:
				plate(set_at, Color(0.75, 0.66, 0.52))
				mug(set_at + Vector3(0.19, 0, -0.08 * s))
			_:
				turned("plate", "metal", GOLD, 0.35, 0.02, set_at)
				plate(set_at + Vector3(0, 0.012, 0), Color(0.97, 0.96, 0.94))
				wine_glass(set_at + Vector3(0.2, 0, -0.12 * s))
				for k: float in [-0.19, 0.185]:
					box("metal", Color(0.92, 0.92, 0.95), Vector3(0.016, 0.008, 0.19), set_at + Vector3(k, 0.006, 0.02 * s))
				put("cone", "cloth", st["cloth"], Vector3(0.09, 0.13, 0.05), set_at + Vector3(-0.27, 0.065, 0))
	if not laid:
		candle(Vector3(0, top, 0))
		return
	match means:
		0:                                       # one loaf, one jug, one candle end
			bread_board(Vector3(-0.1, top, 0), 0.2)
			jug(Vector3(0.32, top, 0.02))
			candle(Vector3(-0.45, top, 0.1), 0.05)
		1:
			stew(Vector3(0, top, 0))
			bread_board(Vector3(-0.45, top, 0.02), -0.15)
			dish(Vector3(0.45, top, 0), guild)
			if long > 2.0:
				jug(Vector3(0.85, top, 0.03), Color(0.4, 0.45, 0.5))
				candle(Vector3(-0.88, top, 0))
		_:
			roast(Vector3(0, top, 0))
			candlestick(Vector3(-0.5, top, 0))
			dish(Vector3(0.52, top, 0), guild)
			bottle(Vector3(0.24, top, -0.24))
			bottle(Vector3(-0.27, top, 0.25), Color(0.25, 0.12, 0.05))
			if long > 2.0:
				ham(Vector3(-0.92, top, 0))
				fruit(Vector3(0.92, top, 0), Color(0.95, 0.95, 1.0))
				bottle(Vector3(0.7, top, 0.22))
			if long > 2.6:
				candlestick(Vector3(1.22, top, 0))
				loaf(Vector3(-1.25, top, 0))


## Head at -z against the wall.
func bed(st: Dictionary, means: int, col: Color, small := false, double := false) -> void:
	var l := 1.4 if small else 2.05
	var w := 1.6 if double else (0.75 if small else 0.95)
	var wd: Color = st["wood"]
	if means == 0:                               # straw and a patched blanket
		box("wood", wd * 0.8, Vector3(w, 0.14, l), Vector3(0, 0.09, 0))
		box("straw", Color(1.0, 0.9, 0.6), Vector3(w - 0.06, 0.14, l - 0.06), Vector3(0, 0.23, 0))
		box("cloth", col, Vector3(w + 0.02, 0.07, l * 0.62), Vector3(0, 0.32, l * 0.17))
		for i in 4:
			box("cloth", col.lerp([Color.WHITE, Color.BLACK, Color(0.8, 0.5, 0.3)][i % 3], 0.35), Vector3(0.2, 0.074, 0.22), Vector3((i % 2) * 0.36 - 0.18, 0.322, l * 0.05 + int(i / 2.0) * 0.42))
		box("cloth", Color(0.85, 0.8, 0.7), Vector3(w * 0.7, 0.1, 0.28), Vector3(0, 0.34, -l * 0.5 + 0.22))
	else:
		box("wood", wd, Vector3(w + 0.08, 0.3, l + 0.04), Vector3(0, 0.25, 0))
		box("wood", wd, Vector3(w + 0.14, 1.15 if means == 2 else 0.9, 0.08), Vector3(0, 0.575 if means == 2 else 0.45, -l * 0.5 - 0.02))
		box("wood", wd, Vector3(w + 0.14, 0.62, 0.07), Vector3(0, 0.31, l * 0.5 + 0.02))
		box("cloth", PALE, Vector3(w, 0.2, l - 0.04), Vector3(0, 0.47, 0))
		box("cloth", col, Vector3(w + 0.1, 0.16, l * 0.66), Vector3(0, 0.53, l * 0.155))
		box("cloth", PALE, Vector3(w + 0.104, 0.17, 0.2), Vector3(0, 0.532, -l * 0.17))
		for i in (2 if double else 1):
			box("cloth", Color.WHITE, Vector3(0.62 if double else w * 0.75, 0.15, 0.34), Vector3((i - 0.5) * 0.74 if double else 0.0, 0.63, -l * 0.5 + 0.24), Vector3(-0.15, 0, 0))
	if means == 2 and not small:                 # posts, canopy and drawn curtains
		var hw := w * 0.5 + 0.06
		for x: float in [-hw, hw]:
			for z: float in [-l * 0.5, l * 0.5]:
				turned("leg", "wood", wd * 0.85, 0.12, 2.25, Vector3(x, 0, z))
				ball("metal", GOLD, Vector3.ONE * 0.1, Vector3(x, 2.33, z))
			for i in 4:
				box("cloth", (st["cloth"] as Color) * (0.85 + 0.15 * (i % 2)), Vector3(0.05 + 0.02 * (i % 2), 1.9, 0.11), Vector3(x, 1.25, -l * 0.5 + 0.08 + i * 0.1))
		box("cloth", st["cloth"], Vector3(w + 0.2, 0.05, l + 0.12), Vector3(0, 2.24, 0))
		for z: float in [-1.0, 1.0]:
			box("cloth", st["cloth"], Vector3(w + 0.22, 0.22, 0.03), Vector3(0, 2.13, z * (l * 0.5 + 0.06)))
			box("metal", GOLD, Vector3(w + 0.23, 0.025, 0.035), Vector3(0, 2.03, z * (l * 0.5 + 0.06)))
	solid(Vector3(w, 0.55, l), Vector3(0, 0.27, 0))
	var lie := 0.3 if means == 0 else 0.6
	seat("sleep", Vector3(-0.36 if double else 0.0, lie, 0))
	if double:
		seat("sleep", Vector3(0.36, lie, 0))


## Against a wall (at -z), the fire toward the room.
func hearth(st: Dictionary, means: int, pot := true) -> void:
	var c: Color = st["hearth"]
	for x: float in [-0.75, 0.75]:
		box("stone", c, Vector3(0.4, 1.3, 0.7), Vector3(x, 0.65, 0))
	box("stone", c, Vector3(1.9, 0.35, 0.72), Vector3(0, 1.45, 0))
	box("wood", st["wood"], Vector3(2.1, 0.09, 0.86), Vector3(0, 1.66, 0.02))
	box("stone", c * 0.9, Vector3(1.2, 1.9, 0.5), Vector3(0, 2.6, -0.1))
	box("stone", c * 0.6, Vector3(1.6, 0.1, 1.1), Vector3(0, 0.05, 0.15))
	box("plain", Color(0.05, 0.04, 0.04), Vector3(1.1, 1.25, 0.06), Vector3(0, 0.65, -0.3))
	for i in 4:
		between("bark", Color(0.6, 0.45, 0.35), Vector3(-0.35, 0.16 + 0.07 * int(i / 2.0), -0.08 + 0.12 * (i % 2)), Vector3(0.35, 0.18 + 0.06 * int(i / 2.0), 0.08 - 0.14 * (i % 2)), 0.055)
	for i in 6:
		turned("flame", "glow", [Color(3.2, 1.2, 0.25), Color(3.4, 2.0, 0.6)][i % 2], 0.24 - 0.02 * i, 0.5 - 0.05 * absf(i - 2.5), Vector3(-0.28 + i * 0.11, 0.2, 0.03 * (i % 3)))
	light(Color(1.0, 0.62, 0.34), 3.0, 10.0, Vector3(0, 0.75, 0.75), true)
	if pot:
		between("metal", IRON, Vector3(-0.6, 1.1, 0), Vector3(0.6, 1.1, 0), 0.02)
		between("metal", IRON, Vector3(0, 1.1, 0), Vector3(0, 0.95, 0), 0.01)
		turned("pot", "metal", IRON, 0.42, 0.32, Vector3(0, 0.63, 0))
	if means == 2:
		candlestick(Vector3(-0.8, 1.7, 0.1))
		flowers(Vector3(0.75, 1.7, 0.1), st["accent"])
		put("ring", "metal", GOLD, Vector3(0.9, 0.3, 0.9), Vector3(0, 2.6, 0.17), Vector3(PI * 0.5, 0, 0))
		rod("metal", Color(0.85, 0.9, 1.0), 0.38, 0.02, Vector3(0, 2.6, 0.16), Vector3(PI * 0.5, 0, 0))
	else:
		candle(Vector3(-0.7, 1.7, 0.1))
		mug(Vector3(0.6, 1.7, 0.1))
	solid(Vector3(1.95, 3.0, 0.8), Vector3(0, 1.5, 0))


## Shelves against a wall; `fill` names what stands on them.
func shelves(st: Dictionary, wide: float, high: float, fill: String) -> void:
	var w: Color = st["wood"]
	for x: float in [-wide * 0.5, wide * 0.5]:
		box("wood", w * 0.85, Vector3(0.06, high, 0.36), Vector3(x, high * 0.5, 0))
	box("wood", w * 0.5, Vector3(wide, high, 0.03), Vector3(0, high * 0.5, -0.17))
	var rows := int(high / 0.5)
	for r in rows + 1:
		var y := 0.08 + r * (high - 0.12) / rows
		box("wood", w, Vector3(wide, 0.045, 0.36), Vector3(0, y, 0))
		if r == rows:
			break
		var x := -wide * 0.5 + 0.14
		while x < wide * 0.5 - 0.1:
			x += _stock(st, fill, Vector3(x, y + 0.023, 0.02))
	solid(Vector3(wide, high, 0.4), Vector3(0, high * 0.5, 0))


func _stock(st: Dictionary, fill: String, at: Vector3) -> float:
	var hue := Color.from_hsv(rng.randf(), 0.45, 0.65)
	match fill:
		"books":
			var h := rng.randf_range(0.24, 0.36)
			box("cloth", hue.lerp(st["cloth"], 0.4), Vector3(0.05, h, 0.22), at + Vector3(0, h * 0.5, 0), Vector3(0, 0, 0.12 if rng.randf() < 0.1 else 0.0))
			return 0.058 if rng.randf() > 0.06 else 0.22
		"jars":
			var col := (st["glow"] as Color).lerp(Color.from_hsv(rng.randf(), 0.7, 1.0), 0.45)
			turned("bottle", "clear", Color(0.85, 0.95, 1.0, 0.3), 0.55, 0.3, at)
			rod("glow", col * 1.4, 0.055, 0.12, at + Vector3(0, 0.07, 0))
			rod("wood", WOOD, 0.024, 0.04, at + Vector3(0, 0.31, 0))
			return 0.21
		"cloth":
			for i in 4:
				box("cloth", hue.lerp(st["accent"], 0.4) * (0.8 + 0.1 * i), Vector3(0.4, 0.075, 0.28), at + Vector3(0.12, 0.04 + i * 0.077, 0))
			return 0.5
		"food":
			match rng.randi() % 5:
				0: loaf(at + Vector3(0.06, 0, 0), 0.9)
				1: turned("pot", "plain", hue * 0.9, 0.24, 0.24, at)
				2: cheese(at, 0.9)
				3: bottle(at, Color(0.3, 0.2, 0.05))
				_: turned("sack", "cloth", Color(0.75, 0.66, 0.5), 0.26, 0.3, at)
			return 0.36
		"metal":
			match rng.randi() % 3:
				0: rod("metal", Color(0.7, 0.72, 0.76), 0.1, 0.16, at + Vector3(0, 0.08, 0))
				1: put("ring", "metal", IRON * 1.6, Vector3(0.24, 0.3, 0.24), at + Vector3(0, 0.13, 0), Vector3(PI * 0.5, 0, 0))
				_: box("metal", Color(0.6, 0.45, 0.3), Vector3(0.22, 0.08, 0.14), at + Vector3(0, 0.04, 0))
			return 0.33
		"cards":
			box("shiny", hue, Vector3(0.13, 0.2, 0.09), at + Vector3(0, 0.1, 0))
			box("shiny", Color(1, 0.95, 0.8), Vector3(0.08, 0.1, 0.092), at + Vector3(0, 0.11, 0))
			return 0.19
		"files":
			rod("plain", Color(0.94, 0.88, 0.72) * rng.randf_range(0.8, 1.0), 0.045, 0.3, at + Vector3(0, 0.05, 0), Vector3(PI * 0.5, 0, 0))
			rod("plain", Color(0.94, 0.88, 0.72) * 0.9, 0.045, 0.3, at + Vector3(0.05, 0.13, 0), Vector3(PI * 0.5, 0, 0))
			return 0.13
		"eggs":
			turned("egg", "shiny", [Color(0.93, 0.95, 0.9), Color(0.55, 0.85, 0.78), Color(1.0, 0.7, 0.8)][rng.randi() % 3], 0.2, 0.26, at)
			return 0.27
		"linen":
			for i in 3:
				box("cloth", Color(0.96, 0.95, 0.9) * (0.88 + 0.05 * i), Vector3(0.36, 0.09, 0.28), at + Vector3(0.1, 0.045 + i * 0.092, 0))
			return 0.46
	turned("mug", "plain", hue, 0.12, 0.14, at)
	return 0.2


func counter(st: Dictionary, long: float) -> void:
	box("wood", st["wood"], Vector3(long, 0.95, 0.55), Vector3(0, 0.475, 0))
	box("wood", (st["wood"] as Color) * 1.25, Vector3(long + 0.14, 0.07, 0.72), Vector3(0, 0.98, 0.02))
	for i in int(long / 0.6):
		box("wood", (st["wood"] as Color) * 0.75, Vector3(0.44, 0.62, 0.03), Vector3(-long * 0.5 + 0.35 + i * 0.6, 0.5, 0.285))
	solid(Vector3(long, 1.0, 0.65), Vector3(0, 0.5, 0))


func rug(st: Dictionary, w: float, d: float, round_one := false) -> void:
	var c: Color = st["cloth"]
	for i in 4:
		var k := 1.0 - i * 0.2
		var col: Color = [c, st["accent"], c * 0.75, (st["linen"] as Color) * 0.9][i]
		if round_one:
			put("rod", "cloth", col, Vector3(w * k, 0.012, d * k), Vector3(0, 0.008 + i * 0.004, 0))
		else:
			box("cloth", col, Vector3(w - i * 0.36, 0.012, d - i * 0.36), Vector3(0, 0.008 + i * 0.004, 0))


## Hangs on the wall behind -z.
func picture(col: Color, w := 0.7, h := 0.9) -> void:
	box("wood", WOOD * 0.6, Vector3(w + 0.12, h + 0.12, 0.05), Vector3.ZERO)
	box("plain", col, Vector3(w, h, 0.055), Vector3(0, 0, 0.004))
	ball("plain", col.lerp(Color(0.95, 0.8, 0.65), 0.75), Vector3(w * 0.34, h * 0.32, 0.03), Vector3(0, h * 0.13, 0.025))
	ball("plain", col.darkened(0.4), Vector3(w * 0.66, h * 0.5, 0.03), Vector3(0, -h * 0.24, 0.022))


func window(st: Dictionary, w := 1.1, h := 1.5) -> void:
	box("pane", Color.WHITE, Vector3(w, h, 0.03), Vector3.ZERO)
	for x: float in [-0.5, 0.0, 0.5]:
		box("wood", st["trim"], Vector3(0.07, h + 0.14, 0.08), Vector3(x * w, 0, 0.02))
	for y: float in [-0.5, 0.05, 0.5]:
		box("wood", st["trim"], Vector3(w + 0.14, 0.07, 0.08), Vector3(0, y * h, 0.02))
	box("wood", st["trim"], Vector3(w + 0.3, 0.06, 0.24), Vector3(0, -h * 0.5 - 0.06, 0.08))
	for s: float in [-1.0, 1.0]:
		for i in 3:
			box("cloth", (st["cloth"] as Color) * (0.85 + 0.15 * (i % 2)), Vector3(0.09, h + 0.3, 0.05 + 0.02 * (i % 2)), Vector3(s * (w * 0.5 + 0.03 + i * 0.08), 0, 0.08))
	between("metal", GOLD * 0.8, Vector3(-w * 0.5 - 0.35, h * 0.5 + 0.18, 0.09), Vector3(w * 0.5 + 0.35, h * 0.5 + 0.18, 0.09), 0.016)


func hanging_lamp(st: Dictionary, drop: float, rich := false) -> void:
	between("metal", IRON, Vector3.ZERO, Vector3(0, -drop, 0), 0.012)
	var g: Color = (st["glow"] as Color).lerp(Color(1.0, 0.8, 0.5), 0.6)
	if rich:
		put("ring", "metal", GOLD, Vector3(1.3, 0.6, 1.3), Vector3(0, -drop, 0))
		for i in 8:
			var a := TAU * i / 8.0
			var p := Vector3(cos(a) * 0.6, -drop + 0.03, sin(a) * 0.6)
			candle(p, 0.14)
			between("metal", GOLD, Vector3(0, -drop + 0.6, 0), p, 0.008)
	else:
		turned("horn", "metal", IRON, 0.34, 0.16, Vector3(0, -drop, 0), Vector3(PI, 0, 0))
		ball("glow", g * 2.2, Vector3(0.15, 0.2, 0.15), Vector3(0, -drop - 0.12, 0))
	light(g, 2.6 if rich else 2.0, 10.0, Vector3(0, -drop - 0.35, 0))


func barrel(col := WOOD) -> void:
	turned("barrel", "wood", col, 0.62, 0.86, Vector3.ZERO)
	for y: float in [0.2, 0.62]:
		put("ring", "metal", IRON, Vector3(0.64, 0.4, 0.64), Vector3(0, y, 0))
	solid(Vector3(0.6, 0.86, 0.6), Vector3(0, 0.43, 0))


func crate(col := WOOD, s := 0.7) -> void:
	box("wood", col, Vector3(s, s, s), Vector3(0, s * 0.5, 0))
	for y: float in [0.06, s - 0.06]:
		box("wood", col * 0.7, Vector3(s + 0.04, 0.09, s + 0.04), Vector3(0, y, 0))
	solid(Vector3(s, s, s), Vector3(0, s * 0.5, 0))


func wardrobe(st: Dictionary, means: int) -> void:
	if means == 0:                               # a chest is all there is
		box("wood", st["wood"], Vector3(0.95, 0.42, 0.5), Vector3(0, 0.21, 0))
		box("wood", (st["wood"] as Color) * 1.2, Vector3(1.0, 0.1, 0.55), Vector3(0, 0.46, 0))
		box("metal", IRON, Vector3(0.12, 0.14, 0.02), Vector3(0, 0.38, 0.265))
		solid(Vector3(1.0, 0.5, 0.55), Vector3(0, 0.25, 0))
		return
	var h := 2.2 if means == 2 else 1.9
	box("wood", st["wood"], Vector3(1.3, h, 0.6), Vector3(0, h * 0.5, 0))
	box("wood", (st["wood"] as Color) * 1.25, Vector3(1.42, 0.1, 0.7), Vector3(0, h, 0))
	for x: float in [-0.31, 0.31]:
		box("wood", (st["wood"] as Color) * 1.2, Vector3(0.52, h - 0.35, 0.03), Vector3(x, h * 0.5, 0.3))
		ball("metal", GOLD, Vector3.ONE * 0.05, Vector3(x * 0.25, h * 0.5, 0.33))
	solid(Vector3(1.35, h, 0.65), Vector3(0, h * 0.5, 0))


func armchair(st: Dictionary) -> void:           # faces +z
	var c: Color = st["cloth"]
	box("cloth", c, Vector3(0.8, 0.36, 0.7), Vector3(0, 0.26, 0))
	box("cloth", c * 1.1, Vector3(0.6, 0.12, 0.6), Vector3(0, 0.48, 0.04))
	box("cloth", c, Vector3(0.8, 0.8, 0.2), Vector3(0, 0.75, -0.32), Vector3(-0.12, 0, 0))
	for x: float in [-0.4, 0.4]:
		box("cloth", c * 0.9, Vector3(0.17, 0.34, 0.7), Vector3(x, 0.57, 0))
		rod("cloth", c * 0.9, 0.1, 0.72, Vector3(x, 0.74, 0), Vector3(PI * 0.5, 0, 0))
	seat("sit", Vector3(0, 0, 0.06), 0.0)
	solid(Vector3(0.95, 0.8, 0.75), Vector3(0, 0.4, 0))


func toys() -> void:
	for i in 6:
		box("wood", [Color(0.9, 0.35, 0.3), Color(0.3, 0.55, 0.9), Color(0.95, 0.8, 0.3)][i % 3], Vector3.ONE * 0.11, Vector3((i % 3) * 0.13 - 0.1, 0.055 + 0.11 * int(i / 3.0), 0), Vector3(0, i * 0.7, 0))
	ball("cloth", Color(0.8, 0.3, 0.25), Vector3.ONE * 0.22, Vector3(0.42, 0.11, 0.15))
	ball("cloth", Color(0.7, 0.55, 0.4), Vector3(0.18, 0.2, 0.15), Vector3(-0.42, 0.1, 0.1))        # a stuffed bear
	ball("cloth", Color(0.7, 0.55, 0.4), Vector3.ONE * 0.14, Vector3(-0.42, 0.25, 0.1))
	for x: float in [-0.05, 0.05]:
		ball("cloth", Color(0.6, 0.45, 0.32), Vector3.ONE * 0.05, Vector3(-0.42 + x, 0.32, 0.1))


func plant(col := Color(0.3, 0.5, 0.22)) -> void:
	turned("pot", "plain", Color(0.7, 0.42, 0.3), 0.36, 0.32, Vector3.ZERO)
	for i in 11:
		var a := i * 2.4
		var r := 0.12 + 0.03 * i
		ball("plain", col.lerp(Color(0.6, 0.75, 0.3), (i % 3) * 0.2), Vector3(0.09, 0.42, 0.2), Vector3(cos(a) * r * 0.5, 0.48, sin(a) * r * 0.5), Vector3(0.6 * sin(a), 0, -0.6 * cos(a)))


func broom() -> void:
	between("wood", WOOD * 1.3, Vector3(0, 0.25, 0.12), Vector3(0, 1.5, 0), 0.016)
	put("cone", "straw", Color(1.0, 0.85, 0.5), Vector3(0.24, 0.42, 0.16), Vector3(0, 0.18, 0.13))


func sacks(n := 3) -> void:
	for i in n:
		turned("sack", "cloth", Color(0.76, 0.66, 0.5) * (0.85 + 0.1 * (i % 2)), 0.5, 0.62, Vector3((i % 2) * 0.46 - 0.2, 0.0 if i < 2 else 0.45, (i % 3) * 0.08))


func wash_line(from: Vector3, to: Vector3) -> void:
	between("plain", PALE, from, to, 0.01)
	var n := int(from.distance_to(to) / 0.5)
	for i in n:
		var p := from.lerp(to, (i + 0.5) / n)
		var c: Color = [Color(0.95, 0.94, 0.9), Color(0.6, 0.7, 0.85), Color(0.85, 0.6, 0.5)][i % 3]
		var h := 0.45 + 0.2 * (i % 2)
		var along := (to - from).normalized()
		box("cloth", c, Vector3(0.38, h, 0.02), p - Vector3(0, h * 0.5, 0), Vector3(0, atan2(-along.z, along.x), 0))
