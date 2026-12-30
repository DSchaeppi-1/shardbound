extends Node
## Optional co-op over Godot's built-in high-level multiplayer (ENet, no addon).
## The host's world is the truth: on join the host sends its seed, time of day
## and every structure; afterwards built / demolished pieces and door states
## are broadcast, and each peer streams its pose (15 Hz) so the others see a
## name-tagged avatar. Wild creatures and the host's tames are host-authoritative:
## the host streams a 10 Hz snapshot, clients show puppets (their own spawner is
## off) and forward their hits and food; the host tames on their behalf and
## the tame follows that player's avatar. Loot and quests stay per-player.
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
const SNAP_HZ := 10.0
const SNAP_RANGE := 220.0          # creatures this close to any player are sent
const SNAP_MAX := 64
var puppets: Dictionary = {}       # net id -> Creature (clients)
var _puppet_seen: Dictionary = {}  # net id -> msec last in a snapshot
var _next_net_id := 1
var _snap_t := 0.0
var snapshots_received := 0
var hits_received := 0
var _pose_t := 0.0


func _ready() -> void:
	add_to_group("coop")
	Settings.rules_changed.connect(send_rules)
	Events.gear_changed.connect(func() -> void: _look_due = true)
	multiplayer.peer_connected.connect(func(_id: int) -> void: _look_due = true)      # newcomers have not seen us yet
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
	if apply_world:
		Settings.host_rules = {}
	for id in avatars.keys():
		_drop_avatar(id)
	for id in puppets.keys():
		if is_instance_valid(puppets[id]):
			puppets[id].queue_free()
	puppets.clear()
	if world and apply_world and world.get("spawner"):
		world.spawner.set_process(true)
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
	_take_rules.rpc_id(id, Settings.my_rules())
	_status("A Riftwalker joined (%d connected)" % peer_count())


## Everybody plays by the host's world rules (settings).
func send_rules() -> void:
	if online() and is_host() and peer_count() > 0:
		_take_rules.rpc(Settings.my_rules())


@rpc("authority", "call_remote", "reliable")
func _take_rules(r: Dictionary) -> void:
	if apply_world:
		Settings.host_rules = r.merged({"_": 1.0})         # never empty: that would mean our own
		Settings.rules_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _welcome(seed_value: int, tod: float, pieces: Array) -> void:
	welcomed = true
	if world and apply_world and world.get("spawner"):
		# The host owns the wildlife now: stop spawning and drop our own wild creatures.
		world.spawner.set_process(false)
		for n in world.spawner.get_children():
			if n is Creature and not n.tamed:
				n.queue_free()
	if seed_value != GameData.world_seed:
		_status("World seed differs from the host (%d vs %d) - terrain may not match" % [seed_value, GameData.world_seed])
	if world and apply_world:
		world.time_of_day = tod
		for d: Dictionary in pieces:
			_apply_piece(d)
		world.streamer.clear_claimed_plots()
	received_pieces += pieces.size()
	_status("Joined the host's world (%d structures)" % pieces.size())


func _on_peer_disconnected(id: int) -> void:
	_drop_avatar(id)
	_status("A Riftwalker left (%d connected)" % peer_count())


# ------------------------------------------------------------------ poses / avatars

func _process(dt: float) -> void:
	if not online() or local_player == null or not is_instance_valid(local_player):
		return
	if _look_due:
		_look_due = false
		send_look(my_look())
	_pose_t -= dt
	if _pose_t <= 0.0:
		_pose_t = 1.0 / POSE_HZ
		var yaw: float = local_player.get("model").rotation.y if local_player.get("model") else 0.0
		send_pose(local_player.global_position, yaw)
	if is_host() and peer_count() > 0:
		_snap_t -= dt
		if _snap_t <= 0.0:
			_snap_t = 1.0 / SNAP_HZ
			send_snapshot()
	if not multiplayer.is_server():
		_expire_puppets()
	for id in avatars:
		var a: Node3D = avatars[id]
		if is_instance_valid(a):
			var before := a.global_position
			a.global_position = before.lerp(a.get_meta("goal", before), clampf(dt * 12.0, 0.0, 1.0))
			var rig: Node = a.get_node_or_null("Body")
			if rig and dt > 0.0:
				var mv := a.global_position - before
				rig.animate(dt, Vector2(mv.x, mv.z).length() / dt, absf(mv.y) / dt < 3.0, mv.y / dt)


# ------------------------------------------------------------------ what the others wear

var _look_due := true
var looks: Dictionary = {}         # peer id -> what they said they look like
var acts_received := 0             # tests


## Everything needed to draw this player: hero, armor, guild outfit, what is in
## the hand and the spell on it.
func my_look() -> Dictionary:
	var g := {}
	for s: String in GameState.gear:
		g[s] = GameState.base_of(str(GameState.gear[s]))
	return {"walker": GameState.riftwalker_id, "gear": g, "outfit": GameState.worn_outfit, "held": GameState.base_of(GameState.equipped), "edge": str(GameState.enchants.get("weapon", {}).get("id", ""))}


func send_look(l: Dictionary) -> void:
	if online():
		_look.rpc(l)


@rpc("any_peer", "call_remote", "reliable")
func _look(l: Dictionary) -> void:
	var id := multiplayer.get_remote_sender_id()
	looks[id] = l
	if avatars.has(id) and is_instance_valid(avatars[id]):
		_dress(avatars[id], l)


## A blow or a cast, seen by the others.
func send_act(what: String, within := 0.0, which := -1) -> void:
	if online():
		_act.rpc(what, within, which)


@rpc("any_peer", "call_remote", "unreliable")
func _act(what: String, within := 0.0, which := -1) -> void:
	acts_received += 1
	var a: Node3D = avatars.get(multiplayer.get_remote_sender_id())
	if a == null or not is_instance_valid(a):
		return
	var rig := a.get_node_or_null("Body")
	if rig and what == "swing":
		rig.swing(clampf(within, 0.0, 3.0), clampi(which, -1, 9))      # the same swing they see
	elif rig and what == "cast":
		rig.cast()


## What came over the wire is checked: only items and heroes this game knows.
func _dress(a: Node3D, l: Dictionary) -> void:
	var hero := str(l.get("walker", ""))
	if not GameData.riftwalkers.has(hero):
		return
	var outfit := str(l.get("outfit", ""))
	var key := hero + "|" + outfit
	var rig: Node3D = a.get_node_or_null("Body")
	if rig == null or str(a.get_meta("look", "")) != key:
		if rig:
			rig.name = "Old"
			rig.queue_free()
		rig = preload("res://scripts/player/skinned_body.gd").create({})
		if rig.get("walker_id") != null:
			rig.walker_id = hero
		rig.name = "Body"
		a.add_child(rig)
		var c: Array = GameData.riftwalkers[hero].get("color", [0.35, 0.7, 1.0])
		rig.build(Color(c[0], c[1], c[2]))
		var kit: Dictionary = GameData._load("outfits.json").get(outfit, {}) if outfit != "" else {}
		if not kit.is_empty():
			rig.dress(kit)
		a.set_meta("look", key)
	var on := {}
	var sent: Variant = l.get("gear", {})
	if sent is Dictionary and outfit == "":
		for s: Variant in sent:
			if GameState.GEAR_SLOTS.has(str(s)) and str(GameData.items.get(str(sent[s]), {}).get("slot", "")) == str(s):
				on[str(s)] = str(sent[s])
	if outfit == "":
		rig.wear(on)
	var held := str(l.get("held", ""))
	rig.set_held(held if GameData.items.get(held, {}).get("type", "") == "tool" else "")
	var edge := str(l.get("edge", ""))
	Player.shine(rig, edge if GameData.spells.has(edge) else "")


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
		peer_names[id] = who
		if looks.has(id):
			_dress(a, looks[id])
		if multiplayer.is_server():
			reclaim_tames(id, who)
	a.set_meta("goal", pos)
	a.rotation.y = yaw


func _make_avatar(who: String) -> Node3D:
	var a := Node3D.new()
	a.name = "CoopAvatar"
	a.add_to_group("coop_avatar")
	var rig: Node3D = preload("res://scripts/player/skinned_body.gd").create(preload("res://scripts/player/skinned_body.gd").random_look(hash(who)))
	rig.name = "Body"
	a.add_child(rig)
	rig.build(Color(0.35, 0.7, 1.0))     # allies wear blue
	rig.scale = Vector3.ONE * float(rig.look.get("h", 1.0))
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


# ------------------------------------------------------------------ creatures (host-authoritative)

func _creature_pool() -> Array:
	var out: Array = []
	if world and world.get("spawner"):
		for n in world.spawner.get_children():
			if n is Creature and n.state != Creature.State.DEAD:
				out.append(n)
	return out


## Host: [[id, species, level, pos, yaw, state, hp01, tamed, male], ...] for
## creatures near any player, at most SNAP_MAX.
func build_snapshot() -> Array:
	var near: Array = []
	if local_player:
		near.append(local_player.global_position)
	for id in avatars:
		if is_instance_valid(avatars[id]):
			near.append(avatars[id].global_position)
	var snap: Array = []
	for c: Creature in _creature_pool():
		var ok := false
		for q: Vector3 in near:
			if c.global_position.distance_to(q) < SNAP_RANGE:
				ok = true
				break
		if not ok:
			continue
		if c.net_id == 0:
			c.net_id = _next_net_id
			_next_net_id += 1
		snap.append([c.net_id, c.species_id, c.level, c.global_position, c.rotation.y, c.state,
			c.hp / maxf(c.max_hp, 1.0), c.tamed, c.male, c.owner_peer if c.tamed else -1])
		if snap.size() >= SNAP_MAX:
			break
	return snap


func send_snapshot() -> void:
	_snapshot.rpc(build_snapshot())


@rpc("authority", "call_remote", "unreliable_ordered")
func _snapshot(snap: Array) -> void:
	snapshots_received += 1
	var now := Time.get_ticks_msec()
	for e: Array in snap:
		var id: int = e[0]
		var c: Creature = puppets.get(id)
		if c == null or not is_instance_valid(c):
			c = Creature.of(str(e[1]))
			c.setup(str(e[1]), int(e[2]), {"male": bool(e[8])})
			c.puppet = true
			c.net_id = id
			c.set_meta("coop", self)   # the coop node that owns this puppet
			var parent: Node = world.spawner if world and world.get("spawner") else self
			parent.add_child(c)
			c.global_position = e[3]
			puppets[id] = c
		c.net_goal = e[3]
		c.net_yaw = float(e[4])
		c.state = int(e[5]) if int(e[5]) != Creature.State.DEAD else c.state
		c.hp = float(e[6]) * c.max_hp
		var owner: int = int(e[9]) if e.size() > 9 else -1
		var mine: bool = bool(e[7]) and owner == multiplayer.get_unique_id()
		if bool(e[7]) != c.tamed or mine != c.owned_by_me:
			if mine and not c.owned_by_me:
				_on_my_tame(c)
			c.tamed = bool(e[7])
			c.owned_by_me = mine
			c.owner_peer = owner
			c._update_label()
		_puppet_seen[id] = now


## Puppets the host stopped sending (out of range / despawned) fade out.
func _expire_puppets() -> void:
	var now := Time.get_ticks_msec()
	for id in puppets.keys():
		if now - int(_puppet_seen.get(id, now)) > 2000:
			if is_instance_valid(puppets[id]):
				puppets[id].queue_free()
			puppets.erase(id)
			_puppet_seen.erase(id)


func find_by_net_id(id: int) -> Creature:
	for c: Creature in _creature_pool():
		if c.net_id == id:
			return c
	return null


## Client -> host: apply a hit on the host's creature.
func send_hit(id: int, amount: float, torpor_amount: float) -> void:
	if online() and id != 0:
		_hit.rpc_id(1, id, amount, torpor_amount)


@rpc("any_peer", "call_remote", "reliable")
func _hit(id: int, amount: float, torpor_amount: float) -> void:
	if not multiplayer.is_server():
		return
	hits_received += 1
	var c := find_by_net_id(id)
	if c:
		c.take_damage(amount, torpor_amount, avatars.get(multiplayer.get_remote_sender_id()))


func send_died(id: int) -> void:
	if is_host() and peer_count() > 0:
		_died.rpc(id)


@rpc("authority", "call_remote", "reliable")
func _died(id: int) -> void:
	var c: Creature = puppets.get(id)
	if c and is_instance_valid(c):
		c.puppet_die()
	puppets.erase(id)
	_puppet_seen.erase(id)


# ------------------------------------------------------------------ co-op taming

var feeds_received := 0
var commands_received := 0
var peer_names: Dictionary = {}    # peer id -> display name (from poses)
var my_tames: Array = []           # client: puppets the host says are ours


## Client -> host: torpor and/or taming points from our own food.
func send_feed(id: int, torpor_amount: float, taming_points: float) -> void:
	if online() and id != 0:
		_feed.rpc_id(1, id, torpor_amount, taming_points)


@rpc("any_peer", "call_remote", "reliable")
func _feed(id: int, torpor_amount: float, taming_points: float) -> void:
	if not multiplayer.is_server():
		return
	feeds_received += 1
	var c := find_by_net_id(id)
	if c == null or c.tamed or c.state != Creature.State.UNCONSCIOUS:
		return
	var peer := multiplayer.get_remote_sender_id()
	c.torpor = minf(c.max_torpor, c.torpor + torpor_amount)
	c.taming += taming_points
	if c.taming >= c.taming_needed:
		c.become_tamed_by_peer(peer, avatars.get(peer))
	c._update_label()


## Client: the host confirmed a tame of ours - local XP / quest credit.
func _on_my_tame(c: Creature) -> void:
	if not my_tames.has(c):
		my_tames.append(c)
	if apply_world:
		Events.say("Tamed %s! (co-op)" % c.display_name())
		GameState.gain_xp(50 + c.level * 10)
		GameState.notify("tame", c.species_id)


## Host: hand saved tames back to a returning Riftwalker (matched by name).
func reclaim_tames(peer: int, who: String) -> int:
	var n := 0
	for c: Creature in _creature_pool():
		if c.tamed and c.owner_peer == 0 and c.owner_name == who and who != "" and not GameState.tames.has(c):
			c.owner_peer = peer
			c.owner_node = avatars.get(peer)
			c.state = Creature.State.FOLLOW
			c._update_label()
			n += 1
	return n


## Client -> host: an order for one of our tames.
func send_command(id: int, cmd: String) -> void:
	if online() and id != 0:
		_command.rpc_id(1, id, cmd)


@rpc("any_peer", "call_remote", "reliable")
func _command(id: int, cmd: String) -> void:
	if not multiplayer.is_server():
		return
	var c := find_by_net_id(id)
	if c == null or c.owner_peer != multiplayer.get_remote_sender_id():
		return   # not theirs
	commands_received += 1
	match cmd:
		"follow":
			c.state = Creature.State.STAY if c.state == Creature.State.FOLLOW else Creature.State.FOLLOW
			c._update_label()


func send_ride(id: int, on: bool) -> void:
	if online() and id != 0:
		_ride.rpc_id(1, id, on)


@rpc("any_peer", "call_remote", "reliable")
func _ride(id: int, on: bool) -> void:
	if not multiplayer.is_server():
		return
	var c := find_by_net_id(id)
	var peer := multiplayer.get_remote_sender_id()
	if c == null or c.owner_peer != peer:
		return
	commands_received += 1
	c.rider_avatar = avatars.get(peer) if on else null
