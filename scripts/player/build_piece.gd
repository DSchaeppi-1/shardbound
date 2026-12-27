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
	if p.has("storage"):
		add_to_group("storage")
		add_to_group("interactable")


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
func interact(_player: Node) -> void:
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
		if it.get("type", "") != "food" or it.has("torpor"):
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
	for id in ["kibble", favorite, "prime_meat", "cooked_meat", "raw_meat", "mushroom", "berries", "nectar"]:
		if id == "" or int(stock.get(id, 0)) <= 0:
			continue
		var meat: bool = id.contains("meat")
		if id != "kibble" and id != favorite and (diet == "carnivore") != meat:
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
	hp -= amount
	FX.damage_number(global_position + Vector3.UP * 1.5, amount, "struct")
	if hp <= 0.0:
		preload("res://scripts/player/building_system.gd").remove_piece(self)


func to_save() -> Dictionary:
	var t := global_transform
	return {"piece": piece_id, "tier": tier_id, "cell": [cell.x, cell.y], "level": level, "slot": slot, "hp": hp,
		"stock": stock, "open": is_open, "idle": idle, "origin": [t.origin.x, t.origin.y, t.origin.z],
		"basis": [t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y, t.basis.y.z, t.basis.z.x, t.basis.z.y, t.basis.z.z]}
