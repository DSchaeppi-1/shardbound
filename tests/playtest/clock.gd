extends Node
## The referee. Counts in-game time, keeps the record of what was achieved and
## ends the test. The tester never reads the length of the test from here: it
## only stamps its board posts with `elapsed`.

const DAY := 2880.0              # main.gd DAY_LENGTH: seconds of game time in one day

var elapsed := 0.0               # game seconds spent in the world, across restarts
var _limit := 2.0 * DAY
var _state := ""
var _done := false
var bot: Node = null
var rec := {"npcs": {}, "talks": 0, "gained": {}, "tamed": {}, "killed": {}, "born": 0, "built": {},
	"crafted_gear": [], "districts": {}, "deaths": 0, "max_level": 1}
var _inv: Dictionary = {}
var _panel_key := ""
var _save_at := 0.0
var _recent_deaths: Array = []
var _scene_id := 0


func setup(state_path: String, days: float) -> void:
	name = "PlaytestClock"
	process_mode = Node.PROCESS_MODE_ALWAYS
	_state = state_path
	_limit = days * DAY
	if FileAccess.file_exists(_state):
		var d = JSON.parse_string(FileAccess.get_file_as_string(_state))
		if d is Dictionary:
			elapsed = float(d.get("elapsed", 0.0))
			rec.merge(d.get("rec", {}), true)


func _ready() -> void:
	Events.creature_tamed.connect(func(c): _count("tamed", str(c.species_id)))
	Events.creature_killed.connect(func(id, by_player): if by_player: _count("killed", str(id)))
	Events.creature_born.connect(func(_c): rec["born"] = int(rec["born"]) + 1)
	Events.structure_built.connect(func(piece, _tier): _count("built", str(piece)))
	Events.message.connect(_on_message)
	Events.district_entered.connect(func(g): rec["districts"][str(g.get("name", "The Tenth Plaza"))] = true)


func _on_message(text: String) -> void:
	if not text.begins_with("You fell..."):
		return
	rec["deaths"] = int(rec["deaths"]) + 1
	_recent_deaths = _recent_deaths.filter(func(t): return elapsed - t < 90.0)
	_recent_deaths.append(elapsed)
	if _recent_deaths.size() == 3 and bot and is_instance_valid(bot):
		bot.bug("high", "Killed again and again right after waking up", "3 deaths within 90 s of game time", "death-loop")
	var p = get_tree().current_scene.get("player")
	var foe = p.combat_target if p else null
	var by := "%s lv %d" % [foe.species_id, foe.level] if foe != null and "species_id" in foe else "hazard or unknown"
	print("[death] at %s by %s, player level %d" % [p.global_position.round() if p else Vector3.ZERO, by, GameState.level])


func _count(kind: String, what: String, n: int = 1) -> void:
	rec[kind][what] = int(rec[kind].get(what, 0)) + n


func stamp() -> String:
	var minutes := int(elapsed / DAY * 1440.0)
	return "Day %d, %02d:%02d" % [minutes / 1440 + 1, (minutes / 60) % 24, minutes % 60]


func _physics_process(dt: float) -> void:
	if _done:
		return
	var main := get_tree().current_scene
	var p = main.get("player") if main else null
	if p == null or not is_instance_valid(p):
		_inv = {}
		return
	if main.get_instance_id() != _scene_id:      # a load: do not count the save's items as new
		_scene_id = main.get_instance_id()
		_inv = {}
	# The world clock's own rate, so Slow Time slows the test clock the same way.
	elapsed += dt * Creature.time_rate
	_wait_for_ground(main, p)
	_watch(main)
	if elapsed >= _save_at:
		_save_at = elapsed + 30.0
		save_state()
	if elapsed >= _limit:
		_finish()


## The test clock runs several times faster than real time, but the ground is
## built on worker threads in real time: hold the game until it is there, or the
## tester outruns the world.
func _wait_for_ground(main: Node, p: Node3D) -> void:
	var s = main.get("streamer")
	if s == null or p.in_room or p.in_undercroft:
		return
	var c: Vector2i = s.chunk_of(p.global_position)
	for dz in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			if not s._chunks.has(c + Vector2i(dx, dz)):
				OS.delay_msec(25)
				return


func _watch(main: Node) -> void:
	if Engine.get_physics_frames() % 20 != 0:
		return
	var now: Dictionary = GameState.inventory
	if not _inv.is_empty():
		for id in now:
			var more := int(now[id]) - int(_inv.get(id, 0))
			if more > 0:
				_count("gained", str(id), more)
	_inv = now.duplicate()
	rec["max_level"] = maxi(int(rec["max_level"]), GameState.level)
	# Who the tester is talking to: the title of the open conversation.
	var hud: Node = main.get("hud")
	var key := ""
	if hud and hud.panel.visible and hud._panel_mode == "npc":
		for l in hud.panel_body.find_children("*", "Label", true, false):
			key = l.text
			break
	if key != "" and key != _panel_key:
		var who := key.get_slice("  -  ", 0)
		rec["npcs"][who] = int(rec["npcs"].get(who, 0)) + 1
		rec["talks"] = int(rec["talks"]) + 1
	_panel_key = key


func save_state() -> void:
	var f := FileAccess.open(_state, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"elapsed": elapsed, "rec": rec}))


## What the character has to show for its time, read from the game itself.
func summary() -> Dictionary:
	var quests: Array = []
	for id in GameState.done_quests:
		quests.append(str(GameState.quest_def(str(id).get_slice(":", str(id).get_slice_count(":") - 1)).get("title", id)))
	var tames: Array = []
	for t in GameState.tames:
		if is_instance_valid(t):
			tames.append("%s lv %d" % [t.def.get("name", t.species_id), t.level])
	var gear: Array = []
	for id in GameState.inventory:
		if GameState.is_gear(id):
			gear.append(GameData.item_name(id))
	var learned: Array = []
	for id in GameState.known:
		if int(GameState.engram(id).get("points", 0)) > 0:
			learned.append(str(GameState.engram(id).get("name", GameData.item_name(id))))
	var bosses: Array = []
	for id in GameState.bosses_defeated:
		bosses.append(str(GameData.bosses.get(id, {}).get("name", id)))
	return {
		"time": stamp(), "game_hours": snappedf(elapsed / DAY * 24.0, 0.1),
		"level": GameState.level, "deaths": rec["deaths"],
		"quests_done": quests, "quests_active": GameState.active_quests.size(),
		"side_quests_done": GameState.side_done.keys(), "side_quests_active": GameState.side.keys(),
		"npcs": rec["npcs"].size(), "npc_conversations": rec["talks"], "npc_names": rec["npcs"].keys(),
		"inventory": GameState.inventory.duplicate(), "gained": rec["gained"], "gear": gear,
		"engrams": learned, "tames": tames, "tamed_total": rec["tamed"], "born": rec["born"],
		"killed": rec["killed"], "built": rec["built"], "guardians": bosses,
		"waystones": GameState.waystones_known.size(), "notes_read": GameState.notes_read.size(),
		"districts": rec["districts"].keys(),
	}


func _finish() -> void:
	_done = true
	save_state()
	if bot and is_instance_valid(bot):
		bot.end_of_test(summary())
	get_tree().quit(0)
