extends Node
## Grid-snapped base building. B toggles build mode; [ / ] or mouse wheel cycle
## pieces, T cycles material tier, R rotates, LMB places, X demolishes the
## aimed piece (refunds half). Walls, doorways, pillars and ceilings need a
## foundation (or a ceiling below for upper storeys).

const BuildPiece := preload("res://scripts/player/build_piece.gd")
const STOREY := 3.3

var player: Node3D
var active := false
var piece_ids: Array = []
var tier_ids: Array = []
var piece_i := 0
var tier_i := 0
var rot := 0
var ghost: MeshInstance3D
var _ghost_mat: ShaderMaterial
var _last_slot := ""
var _pop := 0.0
var snaps := 0                 # slot changes (tests)
var _valid := false
var _place_xform := Transform3D.IDENTITY
var _place_info := {}

static var cell_base: Dictionary = {}    # Vector2i -> foundation base y
static var occupied: Dictionary = {}     # slot key -> BuildPiece


func _ready() -> void:
	piece_ids = GameData.building.get("pieces", {}).keys()
	tier_ids = GameData.building.get("tiers", {}).keys()
	_ghost_mat = ShaderMaterial.new()
	_ghost_mat.shader = preload("res://assets/shaders/build_ghost.gdshader")
	ghost = MeshInstance3D.new()
	ghost.visible = false
	ghost.material_override = _ghost_mat
	ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func grid() -> float:
	return float(GameData.building.get("grid", 4.0))


func piece() -> Dictionary:
	return GameData.building["pieces"][piece_ids[piece_i]]


func tier() -> String:
	return tier_ids[tier_i]


func cost_for(piece_id: String, tier_id: String) -> Dictionary:
	var p: Dictionary = GameData.building["pieces"][piece_id]
	var item: String = GameData.building["tier_costs"][tier_id][0]
	var key := item
	var amount := int(p["cost"].get(key, 5))
	var cost := {item: amount}
	if tier_id == "thatch":
		cost["fiber"] = maxi(1, amount / 2)
	return cost


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("build_mode"):
		set_active(not active)
	if not active:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cycle_piece(1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cycle_piece(-1)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			place()
	if event.is_action_pressed("build_next"): _cycle_piece(1)
	if event.is_action_pressed("build_prev"): _cycle_piece(-1)
	if event.is_action_pressed("build_rotate"): rot = (rot + 1) % 4
	if event.is_action_pressed("build_tier"):
		tier_i = (tier_i + 1) % tier_ids.size()
		var td: Dictionary = GameData.building["tiers"][tier()]
		var lock := ""
		if not GameState.tier_unlocked(tier()):
			lock = "  (locked: level %d%s)" % [int(td["unlock_level"]), ", defeat a guardian" if int(td.get("unlock_bosses", 0)) > 0 else ""]
		Events.say("Tier: " + td["name"] + lock)
	if event.is_action_pressed("eat"):
		demolish()


func set_active(on: bool) -> void:
	active = on
	if ghost.get_parent() == null:
		player.get_tree().current_scene.add_child(ghost)
	ghost.visible = on
	_refresh_ghost_mesh()
	Events.say("Build mode %s" % ("ON  ([ ] piece, T tier, R rotate, LMB place, X demolish)" if on else "OFF"))


func _cycle_piece(d: int) -> void:
	piece_i = (piece_i + d + piece_ids.size()) % piece_ids.size()
	_refresh_ghost_mesh()


func _refresh_ghost_mesh() -> void:
	ghost.mesh = BuildPiece.make_mesh(piece_ids[piece_i])


func _process(dt: float) -> void:
	if not active:
		return
	_update_ghost()
	_pop = move_toward(_pop, 0.0, dt * 4.0)
	_ghost_mat.set_shader_parameter("pop", _pop)
	ghost.scale = Vector3.ONE * (1.0 + _pop * 0.05)


func _update_ghost() -> void:
	var cam: Camera3D = player.camera
	var from := cam.global_position
	var to := from - cam.global_transform.basis.z * 24.0
	var q := PhysicsRayQueryParameters3D.create(from, to, 1 | 8)
	q.exclude = [player.get_rid()]
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	var aim: Vector3 = hit.get("position", to)
	var g := grid()
	var cell := Vector2i(floori(aim.x / g), floori(aim.z / g))
	var level := 0
	if hit and hit.collider is BuildPiece:
		var bp: BuildPiece = hit.collider
		cell = bp.cell
		level = bp.level + (1 if bp.piece_id == "ceiling" else 0)
	var pid: String = piece_ids[piece_i]
	var p := piece()
	var base_y: float
	if cell_base.has(cell):
		base_y = cell_base[cell] + level * STOREY
	else:
		var cx := (cell.x + 0.5) * g
		var cz := (cell.y + 0.5) * g
		base_y = maxf(maxf(GameData.height(cx - g / 2, cz - g / 2), GameData.height(cx + g / 2, cz + g / 2)),
			maxf(GameData.height(cx - g / 2, cz + g / 2), GameData.height(cx + g / 2, cz - g / 2)))
		level = 0
	var basis := Basis(Vector3.UP, rot * PI / 2.0)
	var off: Array = p["offset"]
	var local := basis * Vector3(off[0], off[1], off[2])
	var origin := Vector3((cell.x + 0.5) * g, base_y, (cell.y + 0.5) * g) + local
	if p.has("pitch"):
		basis = basis * Basis(Vector3.RIGHT, deg_to_rad(float(p["pitch"])))
	_place_xform = Transform3D(basis, origin)
	var slot := _slot_key(pid, cell, level)
	var needs_found := pid in ["wall", "doorway", "pillar", "ceiling"]
	var ok := not occupied.has(slot)
	if needs_found and not cell_base.has(cell):
		ok = false
	if pid == "foundation" and level > 0:
		ok = false
	if p.get("needs_doorway", false):
		var dw = occupied.get("%d,%d,%d,edge%d" % [cell.x, cell.y, level, rot])
		if dw == null or not is_instance_valid(dw) or dw.piece_id != "doorway":
			ok = false
	if not GameState.tier_unlocked(tier()):
		ok = false
	if not GameState.has_all(cost_for(pid, tier())):
		ok = false
	if player.global_position.distance_to(origin) > 14.0:
		ok = false
	_valid = ok
	_place_info = {"cell": cell, "level": level, "slot": slot}
	ghost.global_transform = _place_xform
	_ghost_mat.set_shader_parameter("tint", Color(0.3, 1.0, 0.45) if ok else Color(1.0, 0.25, 0.2))
	if slot != _last_slot:
		# Snapped to a new slot: a little pop and a soft tick.
		_last_slot = slot
		_pop = 1.0
		snaps += 1
		Sound.play("ui_hover", null, 0.8 if ok else 0.6, -14.0)


func _slot_key(pid: String, cell: Vector2i, level: int) -> String:
	var slot := "floor"
	match pid:
		"wall", "doorway", "pen_fence", "gate": slot = "edge%d" % rot
		"door": slot = "door%d" % rot
		"pillar": slot = "corner%d" % rot
		"ceiling": slot = "ceiling"
		"ramp": slot = "ramp"
		"feeding_trough": slot = "trough"
		"storage_chest": slot = "chest"
		"campfire", "forge", "kibble_mill", "cook_pot": slot = pid
	return "%d,%d,%d,%s" % [cell.x, cell.y, level, slot]


func place() -> void:
	if player.in_room:
		Events.say("Not in somebody's house")
		return
	if not _valid:
		Events.say("Can't place here (needs foundation / materials / level)")
		return
	var pid: String = piece_ids[piece_i]
	if not GameState.pay(cost_for(pid, tier())):
		return
	var bp := spawn_piece(player.get_tree().current_scene, pid, tier(), _place_xform,
		_place_info["cell"], _place_info["level"], _place_info["slot"])
	FX.play("build", bp.global_position, 1.0)
	var coop := player.get_tree().get_first_node_in_group("coop")
	if coop:
		coop.send_piece(bp.to_save())
	land_juice(bp)
	GameState.gain_xp(4)
	GameState.notify("build", pid)
	Events.structure_built.emit(pid, tier())


var landed := 0                # placement animations played (tests)


## The piece drops into place (meshes only - the body is already where it
## belongs), squashes on contact, kicks up a ring of dust and thuds.
func land_juice(bp: Node3D) -> void:
	landed += 1
	var meshes: Array = []
	for ch in bp.get_children():
		if ch is MeshInstance3D:
			meshes.append(ch)
	for m in meshes:
		var mi: MeshInstance3D = m
		var rest := mi.position
		var rest_s := mi.scale
		mi.position = rest + Vector3.UP * 0.7
		var tw := mi.create_tween()
		tw.tween_property(mi, "position", rest, 0.16).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tw.tween_property(mi, "scale", rest_s * Vector3(1.05, 0.92, 1.05), 0.05)
		tw.tween_property(mi, "scale", rest_s, 0.12).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	var tree := bp.get_tree()
	if tree:
		var piece: WeakRef = weakref(bp)
		tree.create_timer(0.16).timeout.connect(func() -> void:
			var built = piece.get_ref()
			if built == null:
				return
			var base: Vector3 = built.global_position
			var col: Color = GameData.ground_color(base.x, base.z)
			for k in 6:
				var a := float(k) / 6.0 * TAU
				FX.puff(base + Vector3(cos(a), 0.0, sin(a)) * grid() * 0.45, col, 0.9)
			Sound.play("land", base, 0.75, -3.0)
			FX.add_shake(0.12))


static func spawn_piece(parent: Node, pid: String, tier_id: String, xform: Transform3D, cell: Vector2i, level: int, slot: String) -> Node3D:
	var bp: BuildPiece = BuildPiece.new()
	bp.init(pid, tier_id, cell, level, slot)
	parent.add_child(bp)
	bp.global_transform = xform
	occupied[slot] = bp
	if pid == "foundation" and level == 0:
		var off: Array = GameData.building["pieces"][pid]["offset"]
		cell_base[cell] = xform.origin.y - float(off[1]) + 0.5   # top of foundation
	GameState.structures.append(bp)
	if pid == "foundation" and level == 0:
		bp.add_supports()
	return bp


func demolish() -> void:
	var cam: Camera3D = player.camera
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position - cam.global_transform.basis.z * 20.0, 8)
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	if hit and hit.collider is BuildPiece:
		var bp: BuildPiece = hit.collider
		var c := cost_for(bp.piece_id, bp.tier_id)
		for k in c:
			GameState.add_item(k, int(c[k]) / 2, true)
		var coop := player.get_tree().get_first_node_in_group("coop")
		if coop:
			coop.send_remove(bp.slot)
		remove_piece(bp)
		Events.say("Demolished %s" % bp.piece_id)


static func remove_piece(bp: Node3D) -> void:
	occupied.erase(bp.slot)
	if bp.piece_id == "foundation" and bp.level == 0:
		cell_base.erase(bp.cell)
	GameState.structures.erase(bp)
	bp.queue_free()
	var nav := bp.get_tree().get_first_node_in_group("nav_manager")
	if nav:
		nav.mark_dirty()


static func clear_all() -> void:
	for s in GameState.structures:
		if is_instance_valid(s):
			s.queue_free()
	GameState.structures.clear()
	occupied.clear()
	cell_base.clear()
