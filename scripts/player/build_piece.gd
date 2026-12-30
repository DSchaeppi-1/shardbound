class_name BuildPiece
extends StaticBody3D
## One placed structure piece (foundation, wall, ceiling...). Collision layer 8.

var piece_id := ""
var tier_id := ""
var cell := Vector2i.ZERO
var level := 0
var slot := ""
var hp := 100.0
var max_hp := 100.0
var is_open := false
var idle := 0.0              # seconds the player has been away (decay)
var _pivot: Node3D = null
var stock: Dictionary = {}   # feeding trough / storage chest: item_id -> count
var ward_mana := 0.0         # ward stone: stored mana that shields nearby structures
var ward_absorbed := 0.0     # stat (tests)
var _ward_dome: MeshInstance3D = null
var _ward_gem_mat: StandardMaterial3D = null
# M23 hearths: campfires and forges burn fuel and go out; E relights them for
# wood, or a fire-breathing tame lights them for free and stokes a blaze.
const FIRE_FUEL := 900.0
var fire := false
var lit := true
var fuel := FIRE_FUEL
var blaze_t := 0.0
var _fire_light: OmniLight3D = null

static var _mats: Dictionary = {}


static func make_mesh(pid: String) -> Mesh:
	var p: Dictionary = GameData.building["pieces"][pid]
	var s: Array = p["size"]
	if p.get("door", false):
		# Two jambs + lintel leave a 1.6 x 2.4 m opening.
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var w := float(s[0]); var h := float(s[1]); var d := float(s[2])
		var side := (w - 1.6) / 2.0
		for part in [[Vector3(-w / 2 + side / 2, 0, 0), Vector3(side, h, d)],
				[Vector3(w / 2 - side / 2, 0, 0), Vector3(side, h, d)],
				[Vector3(0, h / 2 - (h - 2.4) / 2, 0), Vector3(1.6, h - 2.4, d)]]:
			var bm := BoxMesh.new()
			bm.size = part[1]
			st.append_from(bm, 0, Transform3D(Basis(), part[0]))
		return st.commit()
	var box := BoxMesh.new()
	box.size = Vector3(s[0], s[1], s[2])
	return box


static func tier_material(tier_id: String) -> StandardMaterial3D:
	if not _mats.has(tier_id):
		var t: Dictionary = GameData.building["tiers"][tier_id]
		var c: Array = t["color"]
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(c[0], c[1], c[2])
		# CC0 tier texture (building.json "texture"), world-triplanar so seams line up.
		var tex := str(t.get("texture", ""))
		if tex != "" and ResourceLoader.exists(tex + "_diff_1k.jpg"):
			m.albedo_texture = load(tex + "_diff_1k.jpg")
			m.albedo_color = Color(1, 1, 1).lerp(Color(c[0], c[1], c[2]), 0.25)
			if ResourceLoader.exists(tex + "_nor_gl_1k.jpg"):
				m.normal_enabled = true
				m.normal_texture = load(tex + "_nor_gl_1k.jpg")
			m.uv1_triplanar = true
			m.uv1_world_triplanar = true
			m.uv1_scale = Vector3.ONE * float(t.get("tex_scale", 0.5))
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		m.roughness = 0.85 if tier_id in ["thatch", "wood", "stone"] else 0.4
		m.metallic = 0.6 if tier_id in ["metal", "aethersteel"] else 0.0
		if tier_id == "aethersteel":
			m.emission_enabled = true
			m.emission = Color(0.2, 0.6, 1.0)
			m.emission_energy_multiplier = 0.4
		_mats[tier_id] = m
	return _mats[tier_id]


func init(pid: String, t: String, c: Vector2i, lvl: int, s: String) -> void:
	piece_id = pid
	tier_id = t
	cell = c
	level = lvl
	slot = s
	collision_layer = 8
	add_to_group("structure")
	var p: Dictionary = GameData.building["pieces"][pid]
	max_hp = float(p["hp"]) * float(GameData.building["tiers"][t]["hp_mult"])
	hp = max_hp
	var mi := MeshInstance3D.new()
	mi.mesh = make_mesh(pid)
	mi.material_override = tier_material(t)
	add_child(mi)
	if pid == "cook_pot":
		mi.visible = false
		_pot(mi.material_override)
	var cs := CollisionShape3D.new()
	if p.get("door", false):
		cs.shape = mi.mesh.create_trimesh_shape()
	else:
		var b := BoxShape3D.new()
		var sz: Array = p["size"]
		b.size = Vector3(sz[0], sz[1], sz[2])
		cs.shape = b
	add_child(cs)
	if p.has("hinge"):
		# Door / gate leaf swings around a vertical hinge at local x = hinge.
		var hx := float(p["hinge"])
		_pivot = Node3D.new()
		_pivot.position.x = hx
		add_child(_pivot)
		for n: Node3D in [mi, cs]:
			remove_child(n)
			n.position.x = -hx
			_pivot.add_child(n)
		add_to_group("interactable")
	if p.get("trough", false):
		add_to_group("feeding_trough")
		add_to_group("interactable")
	if p.has("station"):
		add_to_group("station")
		set_meta("station", p["station"])
		if p.has("light"):
			var lc: Array = p["light"]
			var ol := OmniLight3D.new()
			ol.light_color = Color(lc[0], lc[1], lc[2])
			ol.light_energy = 2.5
			ol.add_to_group("station_light")
			ol.omni_range = 9.0
			ol.position.y = 0.8
			add_child(ol)
			fire = true
			_fire_light = ol
			add_to_group("hearth")
			add_to_group("interactable")
			set_process(true)
	if p.has("storage"):
		add_to_group("storage")
		add_to_group("interactable")
	if p.has("ward"):
		add_to_group("ward_stone")
		add_to_group("interactable")
		_build_ward_visuals(float(p["ward"].get("radius", 16.0)))


func ward_cfg() -> Dictionary:
	return GameData.building["pieces"][piece_id].get("ward", {})


func _build_ward_visuals(radius: float) -> void:
	var col := GameData.element_color("aether")
	_ward_gem_mat = StandardMaterial3D.new()
	_ward_gem_mat.albedo_color = col
	_ward_gem_mat.emission_enabled = true
	_ward_gem_mat.emission = col
	_ward_gem_mat.emission_energy_multiplier = 0.2
	var gem := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(0.5, 0.8, 0.5)
	gem.mesh = pm
	gem.material_override = _ward_gem_mat
	gem.position.y = 1.55
	add_child(gem)
	_ward_dome = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius
	sm.is_hemisphere = true
	sm.radial_segments = 48
	sm.rings = 16
	_ward_dome.mesh = sm
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	dm.cull_mode = BaseMaterial3D.CULL_DISABLED
	dm.albedo_color = Color(col.r, col.g, col.b, 0.0)
	dm.rim_enabled = true
	_ward_dome.material_override = dm
	_ward_dome.position.y = -1.1
	_ward_dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ward_dome.visible = false
	add_child(_ward_dome)


func is_ward() -> bool:
	return is_in_group("ward_stone")


## E on a ward stone: pour your mana into it (up to its capacity).
func ward_charge_from_player() -> float:
	var cap := float(ward_cfg().get("capacity", 200.0))
	var give := minf(GameState.mana, cap - ward_mana)
	if give <= 0.5:
		Events.say("Ward Stone: %.0f / %.0f mana%s" % [ward_mana, cap, " (full)" if ward_mana >= cap - 0.5 else " - you have no mana to give"])
		return 0.0
	GameState.mana -= give
	ward_mana += give
	GameState.notify("ward", "stone")
	_ward_glow()
	flare(0.6)
	Events.say("You pour %.0f mana into the Ward Stone (%.0f / %.0f): your structures are shielded" % [give, ward_mana, cap])
	return give


func _ward_glow() -> void:
	if _ward_gem_mat:
		_ward_gem_mat.emission_energy_multiplier = 0.2 + 3.0 * ward_mana / maxf(float(ward_cfg().get("capacity", 200.0)), 1.0)


## Briefly show the shield dome.
func flare(strength: float = 1.0) -> void:
	if _ward_dome == null:
		return
	_ward_dome.visible = true
	var m := _ward_dome.material_override as StandardMaterial3D
	m.albedo_color.a = 0.28 * strength
	var tw := create_tween()
	tw.tween_property(m, "albedo_color:a", 0.0, 0.7)
	tw.tween_callback(func(): _ward_dome.visible = false)


## The charged ward stone covering `pos`, or null.
static func ward_for(tree: SceneTree, pos: Vector3) -> Node:
	for w in tree.get_nodes_in_group("ward_stone"):
		if is_instance_valid(w) and w.ward_mana > 0.0 and w.global_position.distance_to(pos) <= float(w.ward_cfg().get("radius", 16.0)):
			return w
	return null


func is_storage() -> bool:
	return is_in_group("storage")


func storage_capacity() -> float:
	return float(GameData.building["pieces"][piece_id].get("storage", 0)) * float(GameData.building["tiers"][tier_id]["hp_mult"]) ** 0.5


func stock_weight() -> float:
	var w := 0.0
	for id in stock:
		w += float(GameData.items.get(id, {}).get("weight", 0.5)) * int(stock[id])
	return w


## Chest E: deposit all resources that fit; with nothing to deposit, take everything back.
func storage_interact() -> int:
	var moved := 0
	for id: String in GameState.inventory.keys():
		if GameData.items.get(id, {}).get("type", "") != "resource":
			continue
		var w := float(GameData.items.get(id, {}).get("weight", 0.5))
		var n := mini(GameState.count(id), int(floor((storage_capacity() - stock_weight()) / maxf(w, 0.001))))
		if n > 0 and GameState.remove_item(id, n):
			stock[id] = int(stock.get(id, 0)) + n
			moved += n
	if moved > 0:
		Events.say("Chest: stored %d items (%.0f / %.0f)" % [moved, stock_weight(), storage_capacity()])
		return moved
	for id: String in stock.keys():
		GameState.add_item(id, int(stock[id]), true)
		moved += int(stock[id])
	stock.clear()
	Events.say("Chest: took %d items" % moved if moved > 0 else "Chest is empty")
	return -moved


func is_trough() -> bool:
	return is_in_group("feeding_trough")


## E on a trough: deposit every tame-edible food from the player's inventory.
## Prompt text for E ("" = nothing to do here).
func interact_label() -> String:
	if fire and not lit:
		return "Light the %s (%d wood)" % [GameData.building["pieces"].get(piece_id, {}).get("name", piece_id), RELIGHT_WOOD]
	if is_ward():
		return "Charge the ward stone"
	if _pivot != null:
		return "Close" if is_open else "Open"
	if is_storage():
		return "Open storage"
	if is_trough():
		return "Stock the trough"
	return ""


func interact(_player: Node) -> void:
	if fire and not lit:
		if GameState.remove_item("wood", RELIGHT_WOOD):
			ignite(false)
		else:
			Events.say("Needs %d wood to relight - or a fire-breathing tame" % RELIGHT_WOOD)
		return
	if is_ward():
		ward_charge_from_player()
		return
	if _pivot != null:
		set_open(not is_open)
		return
	if is_storage():
		storage_interact()
		return
	if not is_trough():
		return
	var moved := 0
	for id: String in GameState.inventory.keys():
		var it: Dictionary = GameData.items.get(id, {})
		if it.get("type", "") != "food" or it.has("torpor") or (it.get("dish", false) and not it.has("feeds")) or int(it.get("tier_no", 1)) > 2 and not it.has("feeds"):
			continue
		var n := GameState.count(id)
		if n > 0 and GameState.remove_item(id, n):
			stock[id] = int(stock.get(id, 0)) + n
			moved += n
	var total := 0
	for k in stock:
		total += int(stock[k])
	Events.say("Trough: deposited %d food (%d stored)" % [moved, total] if moved > 0 else "Trough holds %d food - bring berries, meat or kibble" % total)


## A hungry tame within range takes one item it can eat. Returns food value (0 = none).
func take_food_for(diet: String, favorite: String) -> float:
	for id: String in GameState.Kitchen.fodder(stock.keys(), diet, favorite):
		if int(stock.get(id, 0)) <= 0:
			continue
		stock[id] = int(stock[id]) - 1
		if int(stock[id]) <= 0:
			stock.erase(id)
		return float(GameData.items.get(id, {}).get("food", 5))
	return 0.0


func set_open(on: bool, instant: bool = false, from_network: bool = false) -> void:
	if _pivot == null:
		return
	is_open = on
	if not from_network and is_inside_tree():
		var coop := get_tree().get_first_node_in_group("coop")
		if coop:
			coop.send_door(slot, on)
	var target := deg_to_rad(-100.0) if on else 0.0
	if instant or not is_inside_tree():
		_pivot.rotation.y = target
	else:
		create_tween().tween_property(_pivot, "rotation:y", target, 0.35).set_trans(Tween.TRANS_SINE)


## Level-0 foundations on slopes get stone stilts from each corner down to the terrain.
func add_supports() -> void:
	var p: Dictionary = GameData.building["pieces"][piece_id]
	var s: Array = p["size"]
	var bottom := global_position.y - float(s[1]) * 0.5
	for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var lx := c.x * (float(s[0]) * 0.5 - 0.25)
		var lz := c.y * (float(s[2]) * 0.5 - 0.25)
		var wp := global_transform * Vector3(lx, 0, lz)
		var gap := bottom - GameData.height(wp.x, wp.z)
		if gap < 0.15:
			continue
		var depth := gap + 0.6   # sink into the ground a bit
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.45, depth, 0.45)
		m.mesh = bm
		m.material_override = tier_material(tier_id)
		m.position = Vector3(lx, -float(s[1]) * 0.5 - depth * 0.5, lz)
		m.set_meta("support", true)
		add_child(m)
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = bm.size
		col.shape = box
		col.position = m.position
		add_child(col)


func supports() -> int:
	var n := 0
	for ch in get_children():
		if ch.has_meta("support"):
			n += 1
	return n


func take_damage(amount: float, _torpor: float, _attacker: Node) -> void:
	if is_inside_tree():
		var w = ward_for(get_tree(), global_position)
		if w:
			var cfg: Dictionary = w.ward_cfg()
			var absorbed: float = amount * float(cfg.get("absorb", 0.85))
			var cost: float = absorbed * float(cfg.get("mana_per_damage", 0.5))
			if cost > w.ward_mana:
				absorbed *= w.ward_mana / maxf(cost, 0.001)
				cost = w.ward_mana
			w.ward_mana -= cost
			w.ward_absorbed += absorbed
			w._ward_glow()
			w.flare(clampf(absorbed / 30.0, 0.3, 1.0))
			amount -= absorbed
	hp -= amount
	FX.damage_number(global_position + Vector3.UP * 1.5, amount, "struct")
	if hp <= 0.0:
		preload("res://scripts/player/building_system.gd").remove_piece(self)


func to_save() -> Dictionary:
	var t := global_transform
	return {"piece": piece_id, "tier": tier_id, "cell": [cell.x, cell.y], "level": level, "slot": slot, "hp": hp,
		"stock": stock, "ward_mana": ward_mana, "open": is_open, "idle": idle, "origin": [t.origin.x, t.origin.y, t.origin.z],
		"basis": [t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y, t.basis.y.z, t.basis.z.x, t.basis.z.y, t.basis.z.z]}


# ------------------------------------------------------------------ M23 hearths

const RELIGHT_WOOD := 2
const BLAZE_TIME := 120.0
var ignitions := 0                  # tests


## Light (or refuel) the fire. blaze = stoked by dragonfire: extra output for a while.
func ignite(blaze: bool) -> void:
	if not fire:
		return
	lit = true
	fuel = FIRE_FUEL
	ignitions += 1
	if blaze:
		blaze_t = BLAZE_TIME
	if _fire_light:
		_fire_light.visible = true
	FX.play("meteor" if blaze else "hit", global_position + Vector3.UP * 0.6, 0.6 if blaze else 0.4)


func _process(dt: float) -> void:
	if not fire:
		set_process(false)
		return
	blaze_t = maxf(0.0, blaze_t - dt)
	if lit:
		fuel -= dt
		if fuel <= 0.0:
			lit = false
			blaze_t = 0.0
			Events.say("A %s burned out" % GameData.building["pieces"].get(piece_id, {}).get("name", piece_id))
	if _fire_light:
		_fire_light.visible = lit
	if blaze_t > 0.0 and _blaze_light == null:
		_blaze_light = OmniLight3D.new()
		_blaze_light.light_color = Color(1.0, 0.5, 0.15)
		_blaze_light.omni_range = 12.0
		_blaze_light.position.y = 1.4
		add_child(_blaze_light)
	if blaze_t > 0.0 and _flames == null:
		_flames = preload("res://scripts/fx/ability_fx.gd").hearth_flames(self)
	if _flames:
		_flames.emitting = blaze_t > 0.0
	if _blaze_light:
		_blaze_light.visible = blaze_t > 0.0
		_blaze_light.light_energy = 2.0 + sin(Time.get_ticks_msec() * 0.02) * 0.6


var _blaze_light: OmniLight3D = null
var _flames: CPUParticles3D = null


## A cooking pot on three legs over a fire.
func _pot(mat: Material) -> void:
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.13, 0.13, 0.15)
	iron.metallic = 0.6
	iron.roughness = 0.45
	var soup := StandardMaterial3D.new()
	soup.albedo_color = Color(0.72, 0.38, 0.14)
	soup.roughness = 0.25
	var put := func(m: Mesh, mt: Material, at: Vector3, rot := Vector3.ZERO, scl := Vector3.ONE) -> void:
		var x := MeshInstance3D.new()
		x.mesh = m
		x.material_override = mt
		x.position = at
		x.rotation = rot
		x.scale = scl
		add_child(x)
	var belly := SphereMesh.new()
	belly.radius = 0.42
	belly.height = 0.84
	put.call(belly, iron, Vector3(0, 0.62, 0), Vector3.ZERO, Vector3(1, 0.8, 1))
	var rim := TorusMesh.new()
	rim.inner_radius = 0.33
	rim.outer_radius = 0.41
	put.call(rim, iron, Vector3(0, 0.88, 0))
	var top := CylinderMesh.new()
	top.top_radius = 0.34
	top.bottom_radius = 0.34
	top.height = 0.03
	put.call(top, soup, Vector3(0, 0.87, 0))
	var pole := CylinderMesh.new()
	pole.top_radius = 0.03
	pole.bottom_radius = 0.045
	pole.height = 1.9
	var log := CylinderMesh.new()
	log.top_radius = 0.07
	log.bottom_radius = 0.07
	log.height = 0.8
	for i in 3:
		var a := TAU * i / 3.0
		put.call(pole, mat, Vector3(cos(a) * 0.38, 0.88, sin(a) * 0.38), Vector3(-sin(a) * 0.42, 0, cos(a) * 0.42))
		put.call(log, mat, Vector3(cos(a + 1.0) * 0.18, 0.1, sin(a + 1.0) * 0.18), Vector3(PI * 0.5, a, 0))
