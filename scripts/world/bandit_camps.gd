extends Node3D
## M24 bandit camps in the wilds (data/bandits.json "camps"): small (tents round
## a fire), medium (a stake palisade with a watchtower) and large (palisade,
## two gate towers, a longhouse). Sites are chosen once from the world seed;
## each camp builds its structures when the walker comes within BUILD_R, puts
## its crew out within CREW_R, and tidies both away past DROP_R. Beat the crew
## and the chest opens; a cleared camp is re-taken after respawn_days.

const BUILD_R := 320.0
const CREW_R := 190.0
const DROP_R := 380.0
const Bandit := preload("res://scripts/creatures/bandit.gd")
const AFX := preload("res://scripts/fx/ability_fx.gd")

var main: Node
var sites: Array = []           # [{id, size, pos: Vector3, yaw}]
var _live: Dictionary = {}      # id -> CampNode (built)
var _t := 0.0
var built_count := 0            # tests


class CampNode extends Node3D:
	var site: Dictionary
	var big_chest := false
	var mgr: Node
	var crew: Array = []
	var chest: Node3D = null
	var alerted := false
	var spawned := false

	func alert(who: Node3D) -> void:
		if alerted:
			return
		alerted = true
		for b in crew:
			if is_instance_valid(b) and b.state != Creature.State.DEAD and b.state != Creature.State.CHASE and not b.get("yielded"):
				b.state = Creature.State.CHASE
				b.target = who

	func member_died(_b: Node) -> void:
		for b in crew:
			if is_instance_valid(b) and b.state != Creature.State.DEAD:
				return
		mgr.cleared(site)

	func alive() -> int:
		var n := 0
		for b in crew:
			if is_instance_valid(b) and b.state != Creature.State.DEAD:
				n += 1
		return n


class CampChest extends StaticBody3D:
	var camp: Node
	var looted := false

	func interact_label() -> String:
		if looted:
			return ""
		var n: int = camp.alive() if camp.spawned else 1
		return "Open the bandits' chest" if n == 0 and GameState.bandit_camp_state(camp.site["id"]) == "cleared" else "The chest is guarded (%d bandits)" % maxi(n, 1)

	func interact(_p: Node) -> void:
		if looted or GameState.bandit_camp_state(camp.site["id"]) != "cleared":
			Events.say("Beat the bandits first")
			return
		looted = true
		camp.mgr.loot(camp.site, global_position)


func _ready() -> void:
	name = "BanditCamps"
	add_to_group("bandit_camps")
	_plan_sites()


func cfg() -> Dictionary:
	return GameData.bandit_cfg


## A camp size's settings ("keep" = the Bandit Keep).
func camp_cfg(size: String) -> Dictionary:
	return cfg().get("keep", {}) if size == "keep" else cfg().get("camps", {}).get(size, {})


## Deterministic camp sites in the wilds: away from towns, the plaza, roads,
## water and each other; on gentle ground.
func _plan_sites() -> void:
	sites.clear()
	if GameData.keep_r > 0.0:
		sites.append({"id": "keep", "size": "keep", "pos": GameData.keep_pos(), "yaw": GameData.keep_yaw})
	var rng := RandomNumberGenerator.new()
	rng.seed = GameData.world_seed * 31 + 7
	var camps: Dictionary = cfg().get("camps", {})
	for size in ["large", "medium", "small"]:
		var want := int(camps.get(size, {}).get("count", 0))
		var made := 0
		var tries := 0
		while made < want and tries < want * 300:
			tries += 1
			var a := rng.randf() * TAU
			var r := sqrt(rng.randf_range(0.04, 0.82)) * GameData.WORLD_RADIUS
			var p := Vector3(cos(a) * r, 0, sin(a) * r)
			if r < float(camps[size].get("min_r", 0.0)):
				continue        # bigger camps further out (bandits.json min_r)
			if not site_ok(p, float(camps[size].get("radius", 10.0))):
				continue
			var near := false
			for s in sites:
				if (s["pos"] as Vector3).distance_to(p) < 380.0:
					near = true
					break
			if near:
				continue
			p.y = GameData.height(p.x, p.z)
			sites.append({"id": "%s_%d" % [size, made], "size": size, "pos": p, "yaw": rng.randf() * TAU})
			made += 1
	# Scatter keeps off the camp grounds and the keep (terrain_streamer._is_blocked).
	GameData.camp_clear.clear()
	for st in sites:
		var rad := float(camp_cfg(st["size"]).get("radius", 10.0)) + (12.0 if st["size"] == "keep" else 4.0)
		GameData.camp_clear.append([Vector2(st["pos"].x, st["pos"].z), rad])
	for w: Dictionary in GameData.waystone_sites():     # and the waystones
		GameData.camp_clear.append([Vector2(w["pos"].x, w["pos"].z), 4.5])


func site_ok(p: Vector3, radius: float) -> bool:
	if Vector2(p.x, p.z).length() < 500.0 or Vector2(p.x, p.z).length() > GameData.WORLD_RADIUS - GameData.BORDER_WIDTH - 60.0:
		return false
	if not GameData.is_wild(p.x, p.z):
		return false
	if GameData.keep_r > 0.0 and Vector2(p.x, p.z).distance_to(GameData.keep_xz) < 600.0:
		return false
	for i in GameData.DISTRICT_COUNT:
		if GameData.territory_dist(i, p.x, p.z) < 900.0:
			return false
	if GameData.road_dist(p.x, p.z) < radius + 25.0 or GameData.range_at(p.x, p.z) > 0.2:
		return false
	var h0 := GameData.height(p.x, p.z)
	for o: Vector2 in [Vector2(radius, 0), Vector2(-radius, 0), Vector2(0, radius), Vector2(0, -radius), Vector2.ZERO]:
		if not GameData.fluid_at(p.x + o.x, p.z + o.y).is_empty():
			return false
		if absf(GameData.height(p.x + o.x, p.z + o.y) - h0) > radius * 0.35:
			return false
	return true


func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.5
	var pl: Node3D = main.player if main and main.get("player") else null
	if pl == null:
		return
	for s in sites:
		var d := Vector2(pl.global_position.x - s["pos"].x, pl.global_position.z - s["pos"].z).length()
		var id: String = s["id"]
		var big := 1.6 if s["size"] == "keep" else 1.0
		if d < BUILD_R * big and not _live.has(id):
			_live[id] = build_camp(s)
		elif d > DROP_R * big and _live.has(id):
			drop(id)
		if _live.has(id) and d < CREW_R * big:
			var cn: CampNode = _live[id]
			if not cn.spawned and GameState.bandit_camp_state(id) != "cleared":
				spawn_crew(cn)


func drop(id: String) -> void:
	var cn: CampNode = _live[id]
	for b in cn.crew:
		if is_instance_valid(b):
			b.queue_free()
	cn.queue_free()
	_live.erase(id)


func camp_node(id: String) -> Node:
	return _live.get(id, null)


# ------------------------------------------------------------------ crews

func spawn_crew(cn: CampNode) -> void:
	cn.spawned = true
	var c: Dictionary = camp_cfg(cn.site["size"])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(cn.site["id"])
	var lvl := Creature.roll_level(cn.site["pos"])
	var towers: Array = cn.get_meta("tower_tops", [])
	var ti := 0
	for rid: String in c.get("crew", []):
		var b: Creature = Bandit.new()
		b.setup(rid, clampi(lvl + rng.randi_range(-2, 3), 1, 99))
		main.spawner.add_child(b)
		var at: Vector3
		if rid == "bandit_archer" and ti < towers.size():
			at = towers[ti]
			ti += 1
		else:
			var a := rng.randf() * TAU
			var rr := rng.randf_range(2.5, float(c.get("radius", 10.0)) * 0.7)
			at = cn.site["pos"] + Vector3(cos(a) * rr, 0, sin(a) * rr)
			at.y = GameData.height(at.x, at.z)
		b.global_position = at + Vector3.UP * 0.4
		b.home = at
		b.camp = cn
		cn.crew.append(b)
	if cn.site["size"] == "keep":
		var kb: Creature = Bandit.new()
		kb.setup("bandit_king", clampi(lvl + 8, 10, 99))
		main.spawner.add_child(kb)
		var throne: Vector3 = cn.get_meta("throne", cn.site["pos"])
		kb.global_position = throne + Vector3.UP * 0.5
		kb.home = throne
		kb.camp = cn
		cn.crew.append(kb)
		cn.set_meta("king", kb)
	crews_spawned += 1


## The King's call at 60 % health: guards pour out of the keep.
func call_guards(cn: CampNode) -> void:
	var c: Dictionary = camp_cfg("keep")
	var door: Vector3 = cn.get_meta("keep_door", cn.site["pos"])
	var lvl := Creature.roll_level(cn.site["pos"]) + 2
	for rid: String in c.get("guards", []):
		var b: Creature = Bandit.new()
		b.setup(rid, lvl)
		main.spawner.add_child(b)
		b.global_position = door + Vector3(randf_range(-2.0, 2.0), 0.5, randf_range(-2.0, 2.0))
		b.home = door
		b.camp = cn
		cn.crew.append(b)
		b.state = Creature.State.CHASE
		b.target = main.player
	guards_called += 1


var guards_called := 0          # tests


var crews_spawned := 0          # tests


func cleared(site: Dictionary) -> void:
	GameState.set_bandit_camp(site["id"], "cleared")
	var c: Dictionary = camp_cfg(site["size"])
	GameState.gain_xp(int(c.get("xp", 100)))
	Events.say("Bandit camp cleared! The chest is yours (E)")
	Sound.play("level_up", site["pos"], 0.8)
	camps_cleared += 1


var camps_cleared := 0          # tests


func loot(site: Dictionary, at: Vector3) -> Dictionary:
	var c: Dictionary = camp_cfg(site["size"])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(site["id"]) + int(GameState.bandit_camps.get(site["id"], {}).get("day", 0))
	var got := {}
	var lt: Dictionary = c.get("loot", {})
	for item in lt:
		var n := rng.randi_range(int(lt[item][0]), int(lt[item][1]))
		if n > 0 and GameData.items.has(item):
			GameState.give(item, n)
			got[item] = n
	GameState.gain_coins({"small": 45, "medium": 110, "large": 240}.get(str(site["size"]), 600), "from their strongbox")
	GameState.set_bandit_camp(site["id"], "looted")
	var parts: Array = []
	for k in got:
		parts.append("+%d %s" % [got[k], GameData.item_name(k)])
	Events.say("Bandit hoard: " + "  ".join(parts))
	FX.loot_pillar(self, "rare", 20.0).global_position = at
	Sound.play("chime", at)
	return got


# ------------------------------------------------------------------ structures

var _mats: Dictionary = {}


func _mat(k: String, col: Color, rough := 0.85) -> StandardMaterial3D:
	if not _mats.has(k):
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.roughness = rough
		if k == "cloth":
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mats[k] = m
	return _mats[k]


func _part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	parent.add_child(mi)
	return mi


func _box(parent: Node3D, size: Vector3, mat: Material, pos: Vector3, rot := Vector3.ZERO, solid := false) -> void:
	var b := BoxMesh.new()
	b.size = size
	_part(parent, b, mat, pos, rot)
	if solid:
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		sb.add_child(cs)
		sb.position = pos
		sb.rotation = rot
		parent.add_child(sb)


func _cyl(parent: Node3D, r: float, h: float, mat: Material, pos: Vector3, rot := Vector3.ZERO, top := -1.0) -> void:
	var c := CylinderMesh.new()
	c.top_radius = r if top < 0.0 else top
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 8
	_part(parent, c, mat, pos, rot)


func _ground(cn: Node3D, local: Vector3) -> float:
	var w := cn.global_transform * local
	return GameData.height(w.x, w.z) - cn.global_position.y


## Build one camp's structures (local space, y = ground under each piece).
func build_camp(s: Dictionary) -> CampNode:
	if s["size"] == "keep":
		return build_keep(s)
	var cn := CampNode.new()
	cn.site = s
	cn.mgr = self
	cn.name = "Camp_" + str(s["id"])
	add_child(cn)
	cn.add_to_group("bandit_camp")
	cn.global_position = s["pos"]
	cn.rotation.y = float(s["yaw"])
	var c: Dictionary = camp_cfg(s["size"])
	var R := float(c.get("radius", 10.0))
	var wood := _mat("wood", Color(0.36, 0.25, 0.16))
	var dark := _mat("darkwood", Color(0.22, 0.15, 0.1))
	var cloth_cols := [Color(0.45, 0.12, 0.1), Color(0.32, 0.28, 0.2), Color(0.2, 0.2, 0.18)]
	var stone := _mat("stone", Color(0.42, 0.4, 0.38))
	# Campfire: stone ring, logs, fire, light.
	var fy := _ground(cn, Vector3.ZERO)
	for k in 8:
		var a := TAU * k / 8.0
		var sp := SphereMesh.new()
		sp.radius = 0.28
		sp.height = 0.4
		_part(cn, sp, stone, Vector3(cos(a) * 0.9, fy + 0.12, sin(a) * 0.9))
	for k in 3:
		_cyl(cn, 0.1, 1.3, dark, Vector3(0, fy + 0.25, 0), Vector3(PI / 2, TAU * k / 3.0, 0.35))
	var fire := Node3D.new()
	fire.position = Vector3(0, fy, 0)
	cn.add_child(fire)
	AFX.hearth_flames(fire)
	var fl := OmniLight3D.new()
	fl.light_color = Color(1.0, 0.55, 0.2)
	fl.light_energy = 2.4
	fl.omni_range = 12.0
	fl.position = Vector3(0, fy + 1.2, 0)
	cn.add_child(fl)
	# Log seats.
	for k in 3:
		var a := TAU * k / 3.0 + 0.5
		var p := Vector3(cos(a) * 2.6, 0, sin(a) * 2.6)
		p.y = _ground(cn, p) + 0.22
		_cyl(cn, 0.22, 1.8, wood, p, Vector3(PI / 2, a + PI / 2, 0))
	# Tents: A-frame cloth on poles, round the fire.
	var tents := int(c.get("tents", 2))
	for k in tents:
		var a := TAU * (k + 0.5) / tents
		var tp := Vector3(cos(a) * R * 0.55, 0, sin(a) * R * 0.55)
		tp.y = _ground(cn, tp)
		var tent := Node3D.new()
		tent.position = tp
		tent.rotation.y = -a + PI / 2
		cn.add_child(tent)
		var pm := PrismMesh.new()
		pm.size = Vector3(2.8, 1.9, 3.6)
		_part(tent, pm, _mat("cloth%d" % (k % 3), cloth_cols[k % 3]), Vector3(0, 0.95, 0))
		for z in [-1.75, 1.75]:
			_cyl(tent, 0.05, 2.1, dark, Vector3(0, 1.0, z))
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(2.4, 1.6, 3.4)
		cs.shape = bs
		cs.position.y = 0.8
		sb.add_child(cs)
		tent.add_child(sb)
	# Crates and the chest.
	for k in 2 + int(R / 8.0):
		var a := TAU * k / (2 + int(R / 8.0)) + 1.1
		var p := Vector3(cos(a) * R * 0.35, 0, sin(a) * R * 0.35)
		p.y = _ground(cn, p) + 0.4
		_box(cn, Vector3(0.8, 0.8, 0.8), wood, p, Vector3(0, a, 0), true)
	var ch := CampChest.new()
	ch.camp = cn
	var chp := Vector3(0, 0, -R * 0.25)
	chp.y = _ground(cn, chp)
	ch.position = chp
	cn.add_child(ch)
	ch.add_to_group("interactable")
	var cbm := BoxMesh.new()
	cbm.size = Vector3(1.2, 0.7, 0.75)
	_part(ch, cbm, _mat("chest", Color(0.42, 0.24, 0.12)), Vector3(0, 0.35, 0))
	var band := BoxMesh.new()
	band.size = Vector3(1.24, 0.1, 0.79)
	_part(ch, band, _mat("iron", Color(0.3, 0.3, 0.32), 0.4), Vector3(0, 0.55, 0))
	var ccs := CollisionShape3D.new()
	var cbs := BoxShape3D.new()
	cbs.size = cbm.size
	ccs.shape = cbs
	ccs.position.y = 0.35
	ch.add_child(ccs)
	cn.chest = ch
	if GameState.bandit_camp_state(s["id"]) == "looted":
		ch.looted = true
	# Bandit banner.
	var bp := Vector3(R * 0.2, 0, R * 0.2)
	bp.y = _ground(cn, bp)
	_cyl(cn, 0.06, 4.5, dark, bp + Vector3(0, 2.25, 0))
	_box(cn, Vector3(1.3, 0.85, 0.04), _mat("banner", Color(0.08, 0.06, 0.06)), bp + Vector3(0.68, 3.9, 0))
	_box(cn, Vector3(0.5, 0.5, 0.05), _mat("mark", Color(0.75, 0.1, 0.08)), bp + Vector3(0.68, 3.9, 0.01), Vector3(0, 0, PI / 4))
	if c.get("palisade", false):
		_palisade(cn, R, wood, dark)
	var tops: Array = []
	for k in int(c.get("towers", 0)):
		var side := 1.0 if k == 0 else -1.0
		var tw := Vector3(R * 0.98, 0, side * 3.6) if int(c.get("towers", 0)) > 1 else Vector3(-R * 0.6, 0, R * 0.55)
		tops.append(_tower(cn, tw, wood, dark))
	cn.set_meta("tower_tops", tops)
	if c.get("longhouse", false):
		_longhouse(cn, Vector3(-R * 0.45, 0, -R * 0.35), wood, dark)
	built_count += 1
	return cn


## A ring of sharpened stakes with a gate gap facing +x.
func _palisade(cn: Node3D, R: float, wood: Material, _dark: Material) -> void:
	var n := int(TAU * R / 0.55)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var stake := CylinderMesh.new()
	stake.top_radius = 0.0
	stake.bottom_radius = 0.24
	stake.height = 0.9
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.24
	shaft.bottom_radius = 0.26
	shaft.height = 3.0
	var st := SurfaceTool.new()
	st.append_from(shaft, 0, Transform3D(Basis(), Vector3(0, 1.5, 0)))
	st.append_from(stake, 0, Transform3D(Basis(), Vector3(0, 3.45, 0)))
	mm.mesh = st.commit()
	var xf: Array = []
	for k in n:
		var a := TAU * k / n
		if absf(wrapf(a, -PI, PI)) < 0.2:
			continue                       # the gate
		var p := Vector3(cos(a) * R, 0, sin(a) * R)
		p.y = _ground(cn, p) - 0.3
		xf.append(Transform3D(Basis(Vector3.UP, randf() * TAU).scaled(Vector3(1, randf_range(0.85, 1.15), 1)), p))
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = wood
	cn.add_child(mmi)
	# Colliders: one box per ~3 m of wall.
	var segs := int(TAU * R / 3.0)
	for k in segs:
		var a := TAU * (k + 0.5) / segs
		if absf(wrapf(a, -PI, PI)) < 0.26:
			continue
		var p := Vector3(cos(a) * R, 0, sin(a) * R)
		p.y = _ground(cn, p) + 1.6
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.6, 3.6, TAU * R / segs + 0.2)
		cs.shape = bs
		sb.add_child(cs)
		sb.position = p
		sb.rotation.y = -a
		cn.add_child(sb)


## A watchtower: four posts, a platform with a rail and a pitched roof. Returns
## the platform top (world space) for an archer.
func _tower(cn: Node3D, at: Vector3, wood: Material, dark: Material) -> Vector3:
	at.y = _ground(cn, at)
	var h := 5.2
	for o in [Vector3(-1.1, 0, -1.1), Vector3(1.1, 0, -1.1), Vector3(-1.1, 0, 1.1), Vector3(1.1, 0, 1.1)]:
		_cyl(cn, 0.14, h + 2.4, dark, at + o + Vector3(0, (h + 2.4) * 0.5, 0))
	_box(cn, Vector3(2.8, 0.2, 2.8), wood, at + Vector3(0, h, 0), Vector3.ZERO, true)
	for o in [Vector3(0, 0, -1.35), Vector3(0, 0, 1.35)]:
		_box(cn, Vector3(2.8, 0.7, 0.08), wood, at + o + Vector3(0, h + 0.45, 0))
	for o in [Vector3(-1.35, 0, 0), Vector3(1.35, 0, 0)]:
		_box(cn, Vector3(0.08, 0.7, 2.8), wood, at + o + Vector3(0, h + 0.45, 0))
	var roof := PrismMesh.new()
	roof.size = Vector3(3.4, 1.2, 3.4)
	_part(cn, roof, _mat("cloth0", Color(0.45, 0.12, 0.1)), at + Vector3(0, h + 2.9, 0))
	# A ladder.
	for k in 7:
		_box(cn, Vector3(0.7, 0.06, 0.06), dark, at + Vector3(0, 0.5 + k * 0.72, 1.5))
	return cn.global_transform * (at + Vector3(0, h + 0.15, 0))


func _longhouse(cn: Node3D, at: Vector3, wood: Material, dark: Material) -> void:
	at.y = _ground(cn, at)
	var L := 9.0
	var W := 5.0
	_box(cn, Vector3(W, 2.6, 0.3), wood, at + Vector3(0, 1.3, -L * 0.5), Vector3.ZERO, true)
	_box(cn, Vector3(0.3, 2.6, L), wood, at + Vector3(-W * 0.5, 1.3, 0), Vector3.ZERO, true)
	_box(cn, Vector3(0.3, 2.6, L), wood, at + Vector3(W * 0.5, 1.3, 0), Vector3.ZERO, true)
	_box(cn, Vector3(W * 0.32, 2.6, 0.3), wood, at + Vector3(-W * 0.34, 1.3, L * 0.5), Vector3.ZERO, true)
	_box(cn, Vector3(W * 0.32, 2.6, 0.3), wood, at + Vector3(W * 0.34, 1.3, L * 0.5), Vector3.ZERO, true)
	var roof := PrismMesh.new()
	roof.size = Vector3(W + 1.0, 2.2, L + 0.8)
	_part(cn, roof, _mat("thatch", Color(0.5, 0.42, 0.24)), at + Vector3(0, 3.7, 0))
	for z in [-L * 0.5, L * 0.5]:
		_cyl(cn, 0.12, 4.9, dark, at + Vector3(0, 2.45, z))



# ------------------------------------------------------------------ the Bandit Keep

## The Bandit Keep: a stone castle on a levelled plateau. Curtain walls with a
## walkable wall-walk and merlons, four round corner towers with red roofs, a
## gatehouse facing +x (toward the plaza), stairs up to the walls, a square
## keep with a throne before its door, tents, fires and the King's hoard.
func build_keep(s: Dictionary) -> CampNode:
	var cn := CampNode.new()
	cn.site = s
	cn.mgr = self
	cn.name = "BanditKeep"
	add_child(cn)
	cn.add_to_group("bandit_camp")
	cn.add_to_group("bandit_keep")
	cn.global_position = s["pos"]
	cn.rotation.y = float(s["yaw"])
	var c: Dictionary = camp_cfg("keep")
	var H := float(c.get("half", 30.0))
	var WH := float(c.get("wall_h", 9.0))
	var stone: Material = _keep_stone()
	var dark_stone := _mat("darkstone", Color(0.33, 0.31, 0.3))
	var roofm := _mat("roof", Color(0.45, 0.1, 0.08))
	var wood := _mat("wood", Color(0.36, 0.25, 0.16))
	var dark := _mat("darkwood", Color(0.22, 0.15, 0.1))
	var T := 2.4                     # wall thickness
	var gate := 7.0                  # gate opening
	var found := 4.0                 # foundation below the floor
	var tops: Array = []
	# Curtain walls (+x side split round the gate).
	for side in [Vector3(0, 0, -H), Vector3(0, 0, H)]:
		_box(cn, Vector3(H * 2.0 + T, WH + found, T), stone, side + Vector3(0, (WH - found) * 0.5, 0), Vector3.ZERO, true)
	_box(cn, Vector3(T, WH + found, H * 2.0), stone, Vector3(-H, (WH - found) * 0.5, 0), Vector3.ZERO, true)
	var seg := (H * 2.0 - gate) * 0.5
	for zs in [-1.0, 1.0]:
		_box(cn, Vector3(T, WH + found, seg), stone, Vector3(H, (WH - found) * 0.5, zs * (gate * 0.5 + seg * 0.5)), Vector3.ZERO, true)
	_box(cn, Vector3(T + 0.4, 2.2, gate + 1.0), dark_stone, Vector3(H, WH - 1.1, 0), Vector3.ZERO, true)   # lintel over the gate
	# Merlons along the outer edge of the wall-walk (one MultiMesh).
	var mer := BoxMesh.new()
	mer.size = Vector3(1.0, 1.3, 0.7)
	var mx: Array = []
	var step := 2.2
	for k in int(H * 2.0 / step):
		var t := -H + (k + 0.5) * step
		mx.append(Transform3D(Basis(), Vector3(t, WH + 0.65, -H - T * 0.35)))
		mx.append(Transform3D(Basis(), Vector3(t, WH + 0.65, H + T * 0.35)))
		mx.append(Transform3D(Basis(Vector3.UP, PI / 2), Vector3(-H - T * 0.35, WH + 0.65, t)))
		if absf(t) > gate * 0.5 + 0.5:
			mx.append(Transform3D(Basis(Vector3.UP, PI / 2), Vector3(H + T * 0.35, WH + 0.65, t)))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mer
	mm.instance_count = mx.size()
	for i in mx.size():
		mm.set_instance_transform(i, mx[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = stone
	cn.add_child(mmi)
	# Archer posts on the wall-walk.
	for o in [Vector3(0, 0, -H), Vector3(0, 0, H), Vector3(-H, 0, -H * 0.4), Vector3(-H, 0, H * 0.4)]:
		tops.append(cn.global_transform * (o + Vector3(0, WH + 0.2, 0)))
	# Corner towers.
	for cx in [-1.0, 1.0]:
		for cz in [-1.0, 1.0]:
			var tp := Vector3(cx * H, 0, cz * H)
			_cyl(cn, 4.2, WH + 6.0 + found, stone, tp + Vector3(0, (WH + 6.0 - found) * 0.5, 0))
			var tsb := StaticBody3D.new()
			var tcs := CollisionShape3D.new()
			var tcyl := CylinderShape3D.new()
			tcyl.radius = 4.2
			tcyl.height = WH + 6.0 + found
			tcs.shape = tcyl
			tsb.add_child(tcs)
			tsb.position = tp + Vector3(0, (WH + 6.0 - found) * 0.5, 0)
			cn.add_child(tsb)
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = 5.0
			cone.height = 5.5
			cone.radial_segments = 10
			_part(cn, cone, roofm, tp + Vector3(0, WH + 6.0 + 2.75, 0))
			tops.append(cn.global_transform * (tp + Vector3(0, WH + 6.2, 0)))
	# Gatehouse towers flank the gate.
	for zs in [-1.0, 1.0]:
		var gp := Vector3(H + 1.5, 0, zs * (gate * 0.5 + 3.2))
		_box(cn, Vector3(6.0, WH + 4.5 + found, 6.0), stone, gp + Vector3(0, (WH + 4.5 - found) * 0.5, 0), Vector3.ZERO, true)
		var pr := PrismMesh.new()
		pr.size = Vector3(6.6, 3.0, 6.6)
		_part(cn, pr, roofm, gp + Vector3(0, WH + 4.5 + 1.5, 0))
	# Stairs up to the wall-walk (inside, along the north and south walls).
	for zs in [-1.0, 1.0]:
		for k in 10:
			var sh := WH * float(k + 1) / 10.0
			_box(cn, Vector3(1.4, sh, 2.0), dark_stone, Vector3(-H * 0.5 + k * 1.3, sh * 0.5, zs * (H - T * 0.5 - 1.2)), Vector3.ZERO, true)
	# The keep: a square tower with a door facing the gate.
	var kp := Vector3(-H * 0.35, 0, 0)
	var KS := 15.0
	var KH := 17.0
	_box(cn, Vector3(KS, KH + found, 1.6), stone, kp + Vector3(0, (KH - found) * 0.5, -KS * 0.5), Vector3.ZERO, true)
	_box(cn, Vector3(KS, KH + found, 1.6), stone, kp + Vector3(0, (KH - found) * 0.5, KS * 0.5), Vector3.ZERO, true)
	_box(cn, Vector3(1.6, KH + found, KS), stone, kp + Vector3(-KS * 0.5, (KH - found) * 0.5, 0), Vector3.ZERO, true)
	for zs in [-1.0, 1.0]:
		_box(cn, Vector3(1.6, KH + found, KS * 0.5 - 2.0), stone, kp + Vector3(KS * 0.5, (KH - found) * 0.5, zs * (KS * 0.25 + 1.0)), Vector3.ZERO, true)
	_box(cn, Vector3(1.8, KH - 5.0, 4.2), stone, kp + Vector3(KS * 0.5, 5.0 + (KH - 5.0) * 0.5, 0), Vector3.ZERO, true)   # over the door
	_box(cn, Vector3(KS + 0.6, 0.6, KS + 0.6), dark_stone, kp + Vector3(0, KH, 0), Vector3.ZERO, true)
	var kpr := PrismMesh.new()
	kpr.size = Vector3(KS + 1.2, 4.0, KS + 1.2)
	_part(cn, kpr, roofm, kp + Vector3(0, KH + 2.3, 0))
	for k in 6:     # banners down the keep's face
		var bz := -KS * 0.35 + k * KS * 0.14
		if absf(bz) < 2.5:
			continue
		_box(cn, Vector3(0.05, 4.5, 1.4), _mat("banner", Color(0.08, 0.06, 0.06)), kp + Vector3(KS * 0.5 + 0.85, KH - 4.0, bz))
		_box(cn, Vector3(0.06, 0.9, 0.9), _mat("mark", Color(0.75, 0.1, 0.08)), kp + Vector3(KS * 0.5 + 0.9, KH - 3.6, bz), Vector3(PI / 4, 0, 0))
	cn.set_meta("keep_door", cn.global_transform * (kp + Vector3(KS * 0.5 + 2.0, 0.2, 0)))
	# The throne before the keep's door, on a dais.
	var throne := kp + Vector3(KS * 0.5 + 7.0, 0, 0)
	_box(cn, Vector3(5.0, 0.6, 5.0), dark_stone, throne + Vector3(0, 0.3, 0), Vector3.ZERO, true)
	_box(cn, Vector3(1.4, 1.0, 1.4), _mat("throne", Color(0.35, 0.08, 0.08)), throne + Vector3(-0.8, 1.1, 0))
	_box(cn, Vector3(0.3, 2.6, 1.6), _mat("throne", Color(0.35, 0.08, 0.08)), throne + Vector3(-1.5, 1.9, 0))
	cn.set_meta("throne", cn.global_transform * (throne + Vector3(1.5, 0.7, 0)))
	# Courtyard: fires, tents, crates.
	for fp in [Vector3(H * 0.45, 0, -H * 0.5), Vector3(H * 0.45, 0, H * 0.5)]:
		var fire := Node3D.new()
		fire.position = fp
		cn.add_child(fire)
		AFX.hearth_flames(fire)
		var fl := OmniLight3D.new()
		fl.light_color = Color(1.0, 0.55, 0.2)
		fl.light_energy = 2.6
		fl.omni_range = 14.0
		fl.position = fp + Vector3(0, 1.4, 0)
		cn.add_child(fl)
		for k in 8:
			var a := TAU * k / 8.0
			var sp := SphereMesh.new()
			sp.radius = 0.3
			sp.height = 0.42
			_part(cn, sp, dark_stone, fp + Vector3(cos(a) * 1.0, 0.12, sin(a) * 1.0))
	var cloth_cols := [Color(0.45, 0.12, 0.1), Color(0.32, 0.28, 0.2), Color(0.2, 0.2, 0.18)]
	for k in 5:
		var tp2 := Vector3(H * 0.1 + (k % 3) * 6.0 - 6.0, 0, (-1.0 if k < 3 else 1.0) * H * 0.7)
		var tent := Node3D.new()
		tent.position = tp2
		cn.add_child(tent)
		var pm := PrismMesh.new()
		pm.size = Vector3(2.8, 1.9, 3.6)
		_part(tent, pm, _mat("cloth%d" % (k % 3), cloth_cols[k % 3]), Vector3(0, 0.95, 0))
	for k in 6:
		_box(cn, Vector3(0.8, 0.8, 0.8), wood, Vector3(-H * 0.75 + (k % 2) * 1.0, 0.4, -6.0 + k * 2.2), Vector3(0, k * 0.7, 0), true)
	# The King's hoard.
	var ch := CampChest.new()
	ch.camp = cn
	ch.position = kp + Vector3(KS * 0.5 + 9.5, 0, 3.5)
	cn.add_child(ch)
	ch.add_to_group("interactable")
	var cbm := BoxMesh.new()
	cbm.size = Vector3(1.8, 1.0, 1.1)
	_part(ch, cbm, _mat("chest", Color(0.42, 0.24, 0.12)), Vector3(0, 0.5, 0))
	var band := BoxMesh.new()
	band.size = Vector3(1.84, 0.14, 1.14)
	_part(ch, band, _mat("gold", Color(0.85, 0.65, 0.25), 0.3), Vector3(0, 0.8, 0))
	var ccs := CollisionShape3D.new()
	var cbs := BoxShape3D.new()
	cbs.size = cbm.size
	ccs.shape = cbs
	ccs.position.y = 0.5
	ch.add_child(ccs)
	cn.chest = ch
	cn.big_chest = true
	if GameState.bandit_camp_state(s["id"]) == "looted":
		ch.looted = true
	cn.set_meta("tower_tops", tops)
	built_count += 1
	return cn



var _stone_mat: Material = null


## Pale dressed stone for the keep (the CC0 rock texture, lightened), plain grey without it.
func _keep_stone() -> Material:
	if _stone_mat == null:
		var tm = null
		if main and main.get("streamer") and main.streamer.has_method("textured_mat"):
			tm = main.streamer.textured_mat(main.streamer.TERRAIN_TEX + "rock_face", Color(0.92, 0.9, 0.86), 0.45)
		if tm == null:
			tm = StandardMaterial3D.new()
			tm.albedo_color = Color(0.62, 0.6, 0.56)
		tm.roughness = 0.92
		tm.uv1_triplanar = true
		_stone_mat = tm
	return _stone_mat
