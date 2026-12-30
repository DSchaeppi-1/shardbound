extends Node
## Co-op between two copies of the game, the way players run it. Start both
## within a few seconds; each prints what it sees of the other ("NET ..."):
##   godot --headless --path . tests/coop_pair.tscn -- --host 24699
##   godot --headless --path . tests/coop_pair.tscn -- --join 127.0.0.1 24699

func _ready() -> void:
	_go.call_deferred()
func _go() -> void:
	var tree := get_tree()
	var me := self
	get_parent().remove_child(me)
	tree.root.add_child(me)
	tree.change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	for i in 30: await tree.process_frame
	var main := tree.current_scene
	var args := OS.get_cmdline_user_args()
	var host := "--host" in args
	GameState.riftwalker_id = "kaelis" if host else "thessa"
	main._start("kaelis" if host else "thessa", false)
	for i in 30: await tree.process_frame
	if host:
		GameState.equip(GameState.gain_gear("iron_chest", 2)); GameState.equip(GameState.gain_gear("iron_mace", 1))
	else:
		GameState.equip(GameState.gain_gear("veilmind_chest", 2)); GameState.equip(GameState.gain_gear("veilmind_weapon", 1))
	var said := 0
	main.coop.status_changed.connect(func(x): print("NET status ", "HOST " if host else "GUEST ", x))
	var t00 := Time.get_ticks_msec()
	var i := 0
	while Time.get_ticks_msec() - t00 < (32000 if host else 20000):
		await tree.process_frame
		i += 1
		if i == 500 and not host: main.player.attack()
		if i == 700 and not host:
			GameState.unequip("chest"); GameState.equip(GameState.gain_gear("rotbloom_circle_helm", 0))
		if i % 60 == 0: main.player.attack()
		var co: Node = main.coop
		for id in co.avatars:
			var b: Node = co.avatars[id].get_node_or_null("Body")
			var now := "%s sees %s wearing %s holding %s, %d blows" % ["HOST" if host else "GUEST", b.get("walker_id") if b else "?", b.worn.values().filter(func(x): return x != "") if b else [], b.held_id if b else "", mini(co.acts_received, 1)]
			if hash(now) != said:
				said = hash(now); print("NET ", now)
	print("NET done ", main.coop.online())
	tree.quit()
