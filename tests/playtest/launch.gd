extends RefCounted
## Puts the playtest bot under /root (so it outlives quit-to-title, which
## reloads the game scene). Args after `--`:
##   --playtest <bot index> <run number> <run dir> <board file> [goal,goal]


static func attach(tree: SceneTree) -> void:
	if tree.root.has_node("PlaytestBot"):
		return
	var args := OS.get_cmdline_user_args()
	var i := args.find("--playtest")
	if args.size() < i + 5:
		push_error("--playtest needs: <bot index> <run> <run dir> <board file>")
		tree.quit(3)
		return
	var cfg = JSON.parse_string(FileAccess.get_file_as_string("res://tests/playtest/bots.json"))
	var index := int(args[i + 1])
	var run := int(args[i + 2])
	var script: GDScript = load("res://tests/playtest/bot.gd")
	if script == null or not script.can_instantiate():
		print("PLAYTEST HARNESS BROKEN: tests/playtest/bot.gd does not load")
		tree.quit(3)
		return
	var bot: Node = script.new()
	bot.roster = cfg["bots"]
	bot.bot_index = index
	# Guild and Riftwalker rotate so later runs cover new combinations.
	bot.guild_index = (index + run - 1) % GameData.DISTRICT_COUNT
	var walkers: Array = GameData.riftwalkers.keys()
	walkers.sort()
	bot.walker_id = walkers[(index + run - 1) % walkers.size()]
	if args.size() > i + 5 and args[i + 5].begins_with("skip:"):
		bot.skip_goals = Array(args[i + 5].trim_prefix("skip:").split(","))
	elif args.size() > i + 5 and not args[i + 5].begins_with("--"):
		bot.only_goals = Array(args[i + 5].split(","))
	bot.setup(cfg["bots"][index], run, args[i + 3], args[i + 4])
	tree.root.add_child.call_deferred(bot)
