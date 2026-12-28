extends Node3D
## Explorer note: an abandoned camp desk (book on a stone cairn, pennant in the
## guild's colour, small lantern) holding one page of data/explorer_notes.json.
## Read it (E) to add it to the journal and earn XP; it can be re-read forever.
## Three per district. The words are data; this script only places them.

const RADII := [300.0, 600.0, 880.0]      # inner / middle / outer page of each guild
const ANGLES := [0.16, -0.1, -0.2]        # radians off the district's centre line
const CLEAR := 3.0                        # metres kept free of trees and rocks (terrain_streamer)
const SHOW := 220.0

static var _sites: Array = []
static var _sites_seed := 0
static var _meshes: Dictionary = {}

var note_id := ""
var read := false
var guild: Dictionary = {}
var _lamp: Node3D = null


## World position of every note, in the order of the data file. Pure, so the
## chunk streamer can keep these spots clear before the notes exist.
static func sites() -> Array:
	if not _sites.is_empty() and _sites_seed == GameData.world_seed:
		return _sites
	_sites = []
	_sites_seed = GameData.world_seed
	for n: Dictionary in GameData.notes_cfg.get("notes", []):
		_sites.append(_site(n))
	return _sites


static func _site(n: Dictionary) -> Vector3:
	var gi := 0
	for i in GameData.guilds.size():
		if GameData.guilds[i]["id"] == n["guild"]:
			gi = i
	var part := clampi(int(n["part"]) - 1, 0, RADII.size() - 1)
	var c := GameData.district_center(gi, RADII[part])
	var ang: float = atan2(c.x, c.z) + float(ANGLES[part])
	var city: bool = GameData.guilds[gi]["biome"] == "city"
	var pos := Vector3.ZERO
	for tries in 24:
		# Walk inward / outward along the road until the ground is usable.
		var r: float = RADII[part] + (1.0 if tries % 2 == 0 else -1.0) * ceilf(tries * 0.5) * 14.0
		pos = Vector3(sin(ang) * r, 0, cos(ang) * r)
		if city:          # a street crossing: lots fill 6-20, 26-40 and 46-60 m of each chunk
			pos.x = floorf(pos.x / 64.0) * 64.0 + 23.0
			pos.z = floorf(pos.z / 64.0) * 64.0 + 23.0
		if _dry(pos) and GameData.arena_at(pos.x, pos.z, 12.0) < 0 \
				and GameData.guild_at(pos.x, pos.z).get("id", "") == n["guild"] and _slope(pos) < 0.45:
			break
	pos.y = GameData.height(pos.x, pos.z)
	return pos


## No water within a few steps, so the camp never stands in the surf.
static func _dry(p: Vector3) -> bool:
	for o: Vector2 in [Vector2.ZERO, Vector2(6, 0), Vector2(-6, 0), Vector2(0, 6), Vector2(0, -6)]:
		if not GameData.fluid_at(p.x + o.x, p.z + o.y).is_empty():
			return false
	return true


static func _slope(p: Vector3) -> float:
	return Vector2(GameData.height(p.x + 1.5, p.z) - GameData.height(p.x - 1.5, p.z),
		GameData.height(p.x, p.z + 1.5) - GameData.height(p.x, p.z - 1.5)).length() / 3.0


func setup(n: Dictionary, streamer: Node) -> void:
	note_id = n["id"]
	read = GameState.notes_read.has(note_id)
	for g in GameData.guilds:
		if g["id"] == n["guild"]:
			guild = g
	add_to_group("interactable")
	add_to_group("explorer_note")
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(note_id)
	var tint: Array = guild.get("tint", [0.7, 0.6, 0.4])
	var colour := Color(tint[0], tint[1], tint[2])
	var stone: Material = streamer.textured_mat("res://assets/textures/terrain/rock_face", Color(1.2, 1.17, 1.1), 0.5) if streamer else _flat(Color(0.6, 0.58, 0.54))
	var wood := _flat(Color(0.30, 0.20, 0.12))
	# Cairn: three rough courses, sunk a little so slopes don't show a gap.
	var y := -0.5
	for k in 3:
		var s := 1.5 - k * 0.22
		_part("box", stone, Vector3(0, y + 0.25, 0), Vector3(s, 0.52, s * 0.8), Vector3(0, rng.randf_range(-0.3, 0.3), 0))
		y += 0.5
	# The book, open, tilted to the reader on the +z side.
	var desk := Node3D.new()
	desk.position = Vector3(0, y + 0.08, 0)
	desk.rotation.x = 0.35
	add_child(desk)
	_part("box", _flat(colour.darkened(0.35)), Vector3(0, 0, 0), Vector3(0.86, 0.04, 0.58), Vector3.ZERO, desk)
	var paper := _flat(Color(0.93, 0.88, 0.74))
	for sx: float in [-1.0, 1.0]:
		_part("box", paper, Vector3(sx * 0.2, 0.05, 0), Vector3(0.39, 0.05, 0.52), Vector3(0, 0, sx * 0.09), desk)
		for line in 6:
			_part("box", wood, Vector3(sx * 0.2, 0.078 + 0.0, -0.19 + line * 0.07), Vector3(0.28 - 0.1 * float(line == 5), 0.006, 0.012), Vector3(0, 0, sx * 0.09), desk)
	# Pennant on a leaning pole.
	var pole := _part("cyl", wood, Vector3(-0.85, 1.3, -0.35), Vector3(0.07, 3.6, 0.07), Vector3(0.04, 0, 0.07))
	pole.name = "Pole"
	_part("flag", _flat(colour), Vector3(-1.42, 2.7, -0.38), Vector3(0.95, 0.6, 0.04), Vector3(0, 0, PI / 2.0 + 0.07))
	# Lantern: lit until the page is read.
	_part("box", wood, Vector3(0.52, y + 0.02, -0.2), Vector3(0.2, 0.05, 0.2), Vector3.ZERO)
	_part("box", wood, Vector3(0.52, y + 0.36, -0.2), Vector3(0.22, 0.05, 0.22), Vector3.ZERO)
	_lamp = Node3D.new()
	_lamp.position = Vector3(0.52, y + 0.19, -0.2)
	add_child(_lamp)
	var glow := _flat(Color(1.0, 0.85, 0.55))
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.72, 0.36)
	glow.emission_energy_multiplier = 2.5
	_part("box", glow, Vector3.ZERO, Vector3(0.15, 0.28, 0.15), Vector3.ZERO, _lamp)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.76, 0.45)
	l.light_energy = 1.4
	l.omni_range = 6.0
	l.position.y = 0.25
	l.distance_fade_enabled = true
	l.distance_fade_begin = 60.0
	l.distance_fade_length = 20.0
	_lamp.add_child(l)
	_lamp.visible = not read
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.4, 1.6, 1.1)
	cs.shape = shape
	cs.position.y = 0.3
	body.add_child(cs)
	add_child(body)


## Keep the lantern in step with a loaded save.
func refresh() -> void:
	read = GameState.notes_read.has(note_id)
	_lamp.visible = not read


func interact_label() -> String:
	return "Read the page again" if read else "Read the page left here"


func interact(_player: Node) -> void:
	if not read:
		GameState.read_note(note_id)
		refresh()
		Sound.play("chime", global_position)
	get_tree().call_group("hud", "show_note", note_id)


func _flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m


func _part(mesh: String, mat: Material, at: Vector3, size: Vector3, rot: Vector3, parent: Node3D = self) -> MeshInstance3D:
	if not _meshes.has(mesh):
		match mesh:
			"box": _meshes[mesh] = BoxMesh.new()
			"flag": _meshes[mesh] = PrismMesh.new()
			"cyl":
				var c := CylinderMesh.new()
				c.top_radius = 0.4
				c.bottom_radius = 0.5
				c.height = 1.0
				c.radial_segments = 8
				_meshes[mesh] = c
	var mi := MeshInstance3D.new()
	mi.mesh = _meshes[mesh]
	mi.material_override = mat
	mi.transform = Transform3D(Basis.from_euler(rot) * Basis.from_scale(size), at)
	mi.visibility_range_end = SHOW if size.y > 0.2 else 60.0
	parent.add_child(mi)
	return mi
