extends RefCounted
## Puts a tester and the referee clock under /root (so they outlive quit to
## title, which reloads the game scene). Args after `--`:
##   --playtest <tester index> <round> <run dir> <board file> <days> [resume]


static func attach(tree: SceneTree) -> void:
	Engine.physics_ticks_per_second = 30   # fewer, longer physics steps: two game days in less real time
	if tree.root.has_node("PlaytestBot"):
		return
	var args := OS.get_cmdline_user_args()
	var i := args.find("--playtest")
	if args.size() < i + 6:
		push_error("--playtest needs: <index> <round> <run dir> <board file> <days>")
		tree.quit(3)
		return
	var cfg = JSON.parse_string(FileAccess.get_file_as_string("res://tests/playtest/testers.json"))
	var run := int(args[i + 2])
	var index := int(args[i + 1])
	var who: Dictionary = cfg["testers"][index]
	var script: GDScript = load("res://tests/playtest/%s.gd" % who.get("script", "tester"))
	var clock_script: GDScript = load("res://tests/playtest/clock.gd")
	if script == null or not script.can_instantiate() or clock_script == null or not clock_script.can_instantiate():
		print("PLAYTEST HARNESS BROKEN: the tester scripts do not load")
		tree.quit(3)
		return
	var clock: Node = clock_script.new()
	clock.setup(args[i + 3].path_join(str(who["name"]).to_lower() + ".state.json"), float(args[i + 5]))
	var bot: Node = script.new()
	# Guild and Riftwalker rotate so later rounds cover new combinations.
	bot.guild_index = (index * 5 + run - 1) % GameData.DISTRICT_COUNT
	var walkers: Array = GameData.riftwalkers.keys()
	walkers.sort()
	bot.walker_id = walkers[(index * 3 + run - 1) % walkers.size()]
	bot.resume = args.size() > i + 6 and args[i + 6] == "resume"
	bot.clock = clock
	clock.bot = bot
	bot.setup(who, run, args[i + 3], args[i + 4])
	tree.root.add_child.call_deferred(clock)
	tree.root.add_child.call_deferred(bot)
