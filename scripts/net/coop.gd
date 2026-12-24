extends Node
## Optional co-op over Godot's built-in high-level multiplayer (ENet, no addon).
## The host's world is the truth: on join the host sends its seed, time of day
## and every structure; afterwards built / demolished pieces and door states
## are broadcast, and each peer streams its pose (15 Hz) so the others see a
## name-tagged avatar. Creatures, loot and quests stay per-player for now.
##   CLI:  -- --host [port]      -- --join <address> [port]
##   HUD:  F3 co-op panel

signal status_changed(text: String)

const PORT := 24680
const MAX_PEERS := 4
const POSE_HZ := 15.0

var world: Node = null            # main.gd (spawn_saved_piece, player); null in headless test peers
var local_player: Node3D = null
var display_name := "Riftwalker"
var avatars: Dictionary = {}      # peer id -> Node3D
var apply_world := true           # false for in-process test peers that have no world of their own
var welcomed := false
var received_pieces := 0
var _pose_t := 0.0


func _ready() -> void:
	add_to_group("coop")
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(func(): _status("Connected - waiting for the host's world"))
	multiplayer.connection_failed.connect(func(): _status("Connection failed"); leave())
	multiplayer.server_disconnected.connect(func(): _status("Host left"); leave())


func online() -> bool:
	var p := multiplayer.multiplayer_peer
	return p != null and not (p is OfflineMultiplayerPeer) and p.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func is_host() -> bool:
	return online() and multiplayer.is_server()


func host(port: int = PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PEERS)
	if err != OK:
		_status("Could not host on port %d (%s)" % [port, error_string(err)])
		return err
	multiplayer.multiplayer_peer = peer
	welcomed = true
	_status("Hosting on port %d" % port)
	return OK


func join(address: String, port: int = PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		_status("Could not connect to %s:%d (%s)" % [address, port, error_string(err)])
		return err
	multiplayer.multiplayer_peer = peer
	welcomed = false
	_status("Joining %s:%d ..." % [address, port])
	return OK


func leave() -> void:
	if multiplayer.multiplayer_peer and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	for id in avatars.keys():
		_drop_avatar(id)
	welcomed = false


func peer_count() -> int:
	return multiplayer.get_peers().size() if online() else 0


func _status(t: String) -> void:
	status_changed.emit(t)
	if is_inside_tree() and apply_world:
		Events.say("Co-op: " + t)


# ------------------------------------------------------------------ join handshake

func _on_peer_connected(id: int) -> void:
	if not multiplayer.is_server():
		return
	var pieces: Array = []
	for s in GameState.structures:
		if is_instance_valid(s):
			pieces.append(s.to_save())
	var tod: float = world.time_of_day if world else 0.3
	_welcome.rpc_id(id, GameData.world_seed, tod, pieces)
	_status("A Riftwalker joined (%d connected)" % peer_count())


@rpc("authority", "call_remote", "reliable")
func _welcome(seed_value: int, tod: float, pieces: Array) -> void:
	welcomed = true
	if seed_value != GameData.world_seed:
		_status("World seed differs from the host (%d vs %d) - terrain may not match" % [seed_value, GameData.world_seed])
	if world and apply_world:
		world.time_of_day = tod
		for d: Dictionary in pieces:
			_apply_piece(d)
	received_pieces += pieces.size()
	_status("Joined the host's world (%d structures)" % pieces.size())


func _on_peer_disconnected(id: int) -> void:
	_drop_avatar(id)
	_status("A Riftwalker left (%d connected)" % peer_count())


# ------------------------------------------------------------------ poses / avatars

func _process(dt: float) -> void:
	if not online() or local_player == null or not is_instance_valid(local_player):
		return
	_pose_t -= dt
	if _pose_t <= 0.0:
		_pose_t = 1.0 / POSE_HZ
		var yaw: float = local_player.get("model").rotation.y if local_player.get("model") else 0.0
		send_pose(local_player.global_position, yaw)
	for id in avatars:
		var a: Node3D = avatars[id]
		if is_instance_valid(a):
			a.global_position = a.global_position.lerp(a.get_meta("goal", a.global_position), clampf(dt * 12.0, 0.0, 1.0))


func send_pose(pos: Vector3, yaw: float) -> void:
	_pose.rpc(pos, yaw, display_name)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _pose(pos: Vector3, yaw: float, who: String) -> void:
	var id := multiplayer.get_remote_sender_id()
	var a: Node3D = avatars.get(id)
	if a == null or not is_instance_valid(a):
		a = _make_avatar(who)
		avatars[id] = a
		a.global_position = pos
	a.set_meta("goal", pos)
	a.rotation.y = yaw


func _make_avatar(who: String) -> Node3D:
	var a := Node3D.new()
	a.name = "CoopAvatar"
	a.add_to_group("coop_avatar")
	var mi := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.4
	cap.height = 1.8
	mi.mesh = cap
	mi.position.y = 0.9
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.35, 0.7, 1.0)
	m.emission_enabled = true
	m.emission = Color(0.1, 0.3, 0.6)
	mi.material_override = m
	a.add_child(mi)
	var l := Label3D.new()
	l.text = who
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position.y = 2.3
	l.modulate = Color(0.6, 0.85, 1.0)
	a.add_child(l)
	var parent: Node = world if world else self
	parent.add_child(a)
	return a


func _drop_avatar(id: int) -> void:
	var a = avatars.get(id)
	if a and is_instance_valid(a):
		a.queue_free()
	avatars.erase(id)


# ------------------------------------------------------------------ structures

## Called by the building system after a local placement / demolition / door toggle.
func send_piece(d: Dictionary) -> void:
	if online():
		_piece.rpc(d)


func send_remove(slot: String) -> void:
	if online():
		_remove.rpc(slot)


func send_door(slot: String, open: bool) -> void:
	if online():
		_door.rpc(slot, open)


@rpc("any_peer", "call_remote", "reliable")
func _piece(d: Dictionary) -> void:
	received_pieces += 1
	if world and apply_world:
		_apply_piece(d)


func _apply_piece(d: Dictionary) -> void:
	var BS := preload("res://scripts/player/building_system.gd")
	var existing = BS.occupied.get(d.get("slot", ""))
	if existing != null and is_instance_valid(existing):
		return   # already have it
	world.spawn_saved_piece(d)


@rpc("any_peer", "call_remote", "reliable")
func _remove(slot: String) -> void:
	if not (world and apply_world):
		return
	var BS := preload("res://scripts/player/building_system.gd")
	var bp = BS.occupied.get(slot)
	if bp != null and is_instance_valid(bp):
		BS.remove_piece(bp)


@rpc("any_peer", "call_remote", "reliable")
func _door(slot: String, open: bool) -> void:
	if not (world and apply_world):
		return
	var BS := preload("res://scripts/player/building_system.gd")
	var bp = BS.occupied.get(slot)
	if bp != null and is_instance_valid(bp) and bp.has_method("set_open"):
		bp.set_open(open, false, true)
