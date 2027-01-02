extends Node
## Plays the first minutes through the real screens: title, Settings, Credits,
## New game, walker creator, then picks every kind of bush with E, in the rain
## too. Meant for RELEASE builds: an editor build stops a script from freeing a
## button in the middle of its own click with an error, a release build crashes,
## so the smoke test (editor build) cannot see that kind of bug.
##   Shardbound -- --play          (any build; add --headless for no window)
##   ... --few: one choice a creator page; --many: 60 bushes of a kind
##   ... --gather: only the picking; --slow: one of each, no time limit (software rendering)
## Ends with "N passed, 0 failed" and exit code 0.

var main: Node
var hud: Node
var passes := 0
var failures: Array = []


func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		failures.append(what)
	print("  PASS " if cond else "  FAIL ", what, "   (%d s)" % (Time.get_ticks_msec() / 1000))


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func until(cond: Callable, max_s: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > max_s * 1000.0:
			return false
		await get_tree().process_frame
	return true


func click_at(at: Vector2) -> void:
	for down: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = at
		e.global_position = at
		get_viewport().push_input(e, true)
		await frames(1)


## A real click in the middle of a button (so a button that is hidden, covered
## or off the screen fails, as it would for a player).
func click(b: Control) -> void:
	if b == null or not b.is_visible_in_tree():
		return
	await click_at(b.get_global_rect().get_center())
	await frames(2)


func button(root: Node, text: String) -> Button:
	for b: Node in root.find_children("*", "Button", true, false):
		if (b as Button).is_visible_in_tree() and (b as Button).text.strip_edges().begins_with(text):
			return b
	return null


## --pics DIR: a picture of each step (needs a window).
func pic(what: String) -> void:
	var a := OS.get_cmdline_user_args()
	if "--pics" in a and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg(a[a.find("--pics") + 1] + "/" + what + ".jpg", 0.9)


func run(m: Node) -> void:
	main = m
	hud = m.hud
	print("=== Shardbound play test (%s build) ===" % ("debug" if OS.is_debug_build() else "release"))
	if DisplayServer.get_name() == "headless":      # a 64 px window otherwise: nothing could be clicked
		get_tree().root.content_scale_size = Vector2i(1600, 900)
		get_tree().root.size = Vector2i(1600, 900)
	await frames(20)
	print("  window ", get_viewport().get_visible_rect().size)
	if not "--gather" in OS.get_cmdline_user_args():
		if not "--few" in OS.get_cmdline_user_args():
			await _title()
		await _creator()
	else:                                     # only the picking
		hud._begin("thessa", false)
		await frames(2)
	await _gather()
	print("%d passed, %d failed" % [passes, failures.size()])
	for f: String in failures:
		print("  FAILED: ", f)
	get_tree().quit(1 if not failures.is_empty() else 0)


func _title() -> void:
	for page: String in ["Settings", "Credits"]:
		await click(button(hud.title_screen, page))
		check(hud.panel.is_visible_in_tree(), "title: %s opens" % page)
		await pic("title_" + page.to_lower())
		if page == "Settings" and hud.panel.is_visible_in_tree():
			await click(button(hud.panel, "World rules"))
			check(hud.settings_tab == "world", "title: a Settings tab can be clicked")
			await click(button(hud.panel, "Sound, picture"))
			hud.close_panel()
		elif hud.panel.is_visible_in_tree():
			await click(button(hud.panel, "Close"))
		check(not hud.panel.visible, "title: %s closes" % page)
		hud.panel.visible = false


func _creator() -> void:
	await click(button(hud.title_screen, "New game"))
	check(hud.title_page == "new", "New game page opens")
	for b: Node in hud.title_box.find_children("*", "Button", true, false):
		if (b as Button).text.contains("Q: "):
			await click(b)
			break
	check(hud.creator != null, "the walker creator opens")
	var c: Node = hud.creator
	for pg: Array in c.PAGES:
		if "--pics" in OS.get_cmdline_user_args():      # the pictures: two pages, as a woman
			if not pg[0] in ["body", "guild"]:
				continue
			c._apply({"sex": "fem", "model": "character-feminine", "beard": "", "cut": "long", "body": 3, "tattoo": 0, "bust": 1.0, "waist": 1.0, "hips": 1.0, "thighs": 1.0})
			await click(c._page_btns[pg[0]])
			await until(func() -> bool: return not c._thumbing, 60.0)
			await pic("creator_" + str(pg[0]))
			continue
		await click(c._page_btns[pg[0]])
		check(c.page == pg[0], "creator page %s" % pg[0])
		var n: int = c._right.find_children("*", "Button", true, false).size()
		for i in n:
			var all_: Array = c._right.find_children("*", "Button", true, false)
			if i < all_.size() and not ("--few" in OS.get_cmdline_user_args() and i != 1):
				var b: Button = all_[i]
				if not b.get_global_rect().has_point(b.get_global_rect().get_center()):
					continue
				(c._right.get_parent() as ScrollContainer).ensure_control_visible(b)
				await frames(1)
				if is_instance_valid(b):
					await click(b)
		check(is_instance_valid(c) and c.body != null, "creator page %s: %d choices clicked" % [pg[0], n])
	await click(c._left.get_node("Start"))
	check(await until(func() -> bool: return main.player != null, 20.0), "the game starts")


func _gather() -> void:
	var p: Node = main.player
	await until(func() -> bool: return hud.loading == null or not hud.loading.visible, 120.0 if "--slow" in OS.get_cmdline_user_args() else 30.0)
	await frames(30)
	await pic("spawn")
	if GameState.home_guild != "":
		check(GameData.home_dist(p.global_position.x, p.global_position.z) < 40.0, "the walker starts in the town of their guild (%s)" % GameState.home_guild)
		check(GameState.count("walker_handbook") == 1 and GameState.count("guild_handbook") == 1, "both handbooks are in the pack")
		for id: String in ["walker", "guild"]:
			hud.open_manual(id)
			await frames(2)
			check(hud.panel.is_visible_in_tree() and not hud.panel_body.find_children("*", "Label", true, false).any(func(l: Node) -> bool: return (l as Label).text.contains("{")), "the %s handbook opens, every word filled in" % id)
			await pic("book_" + id)
			hud.close_panel()
		var hard := 0
		for i in 300:
			var a := randf() * TAU
			var at: Vector3 = p.global_position + Vector3(cos(a), 0, sin(a)) * randf_range(60.0, 400.0)
			hard = maxi(hard, Creature.roll_level(at))
			for s: String in GameData.fit_for(GameData.guild_at(at.x, at.z).get("creatures", []) + GameData.creature_pools["wilds"]["ids"], at.x, at.z):
				if s in GameData.DRAGONS or str(GameData.species[s]["temperament"]) == "aggressive":
					hard = 99
		check(hard <= 4, "round the home town beasts are level 4 at most, no dragons, no hunters (%d)" % hard)
	for q: Dictionary in GameState.available_quests("azure_concord"):      # with quests under way that count what is picked
		GameState.accept_quest(q, "azure_concord")
	for wet: bool in [false, true]:
		if wet:
			main.weather.force("storm")
		for kind: String in ["berry_bush", "narco_bush", "mushroom"]:
			var done := 0
			for at: Variant in _bushes(kind):
				if done >= (1 if "--slow" in OS.get_cmdline_user_args() else (60 if "--many" in OS.get_cmdline_user_args() else 6)):
					break
				done += await _pick(p, at, kind)
			check(done > 0, "%s picked by hand%s (%d)" % [kind, " in a storm" if wet else "", done])
	await frames(120)
	for g: Dictionary in GameData.guilds:          # no fly-over on the first visit: it holds the walker
		if not GameState.districts_seen.has(g["id"]):
			GameState.districts_seen.append(g["id"])
	await until(func() -> bool: return p.is_physics_processing(), 20.0)
	p.global_position = GameData.home_spot(GameState.home_guild) + Vector3(200, 10, 0)
	p._respawn()
	check(GameData.home_dist(p.global_position.x, p.global_position.z) < 15.0, "a fallen walker wakes in the town of their guild")
	for g: Dictionary in GameData.guilds:          # every town's place of arrival: on the ground, nothing in the way
		var spot := GameData.home_spot(str(g["id"]))
		main.streamer.ensure_loaded(spot)
		p.global_position = spot
		p.velocity = Vector3.ZERO
		await until(func() -> bool: return p.global_position.y < spot.y - 0.5 and p.is_on_floor(), 4.0)
		var q := PhysicsShapeQueryParameters3D.new()
		var body := SphereShape3D.new()
		body.radius = 0.5
		q.shape = body
		q.transform.origin = p.global_position + Vector3.UP * 1.2
		q.exclude = [p.get_rid()]
		var near: Array = p.get_world_3d().direct_space_state.intersect_shape(q).filter(func(h: Dictionary) -> bool: return h["collider"] is StaticBody3D)
		var off := Vector2(p.global_position.x - spot.x, p.global_position.z - spot.z).length()
		for h: Dictionary in near:
			print("    in the way: ", h["collider"].name, " ", h["collider"].get("kind"), " ", h["collider"].global_position - p.global_position, " ", h["collider"].get_parent().name)
		check(off < 1.5 and near.is_empty() and absf(p.global_position.y - GameData.height(p.global_position.x, p.global_position.z)) < 1.2, "%s: room to stand where its walkers arrive (slid %.1f m, %.1f m over the ground, %d in the way)" % [g["name"], off, p.global_position.y - GameData.height(p.global_position.x, p.global_position.z), near.size()])


func _bushes(kind: String) -> Array:
	var out: Array = []
	for h: Node in get_tree().get_nodes_in_group("harvestable"):
		if h.kind == kind:
			out.append(h)
	if out.is_empty():                        # none near: walk the world for one
		for k in 40:
			var a := k * 2.4
			var r := 250.0 + k * 45.0
			var w := Vector3(cos(a) * r, 0, sin(a) * r)
			w.y = GameData.height(w.x, w.z) + 2.0
			main.streamer.ensure_loaded(w)
			for h: Node in get_tree().get_nodes_in_group("harvestable"):
				if h.kind == kind:
					out.append(h)
			if not out.is_empty():
				break
	return out


var tries := 0


func _pick(p: Node, bush: Variant, kind: String) -> int:
	if not is_instance_valid(bush):
		return 0
	# Beside it, on top of it, and walking into it: the body under the player's
	# feet or against their chest is the one that goes.
	var how := tries % 3
	tries += 1
	p.global_position = bush.global_position + [Vector3(1.2, 1.0, 0), Vector3(0, 2.0, 0), Vector3(0, 0.6, 1.9)][how]
	p.velocity = Vector3.ZERO
	p.rotation.y = 0.0
	if how == 2:
		Input.action_press("move_forward")
	await frames(30 if how == 1 else 12)
	if not is_instance_valid(bush) or not p.interact_prompt().begins_with("Pick"):
		return 0
	var xp0: float = GameState.xp + GameState.level * 1000000
	for i in 3:                               # E, and E again at once, as people do
		var e := InputEventAction.new()
		e.action = "interact"
		e.pressed = true
		Input.parse_input_event(e)
		await frames(1)
		var u := InputEventAction.new()
		u.action = "interact"
		Input.parse_input_event(u)
		await frames(1)
	await frames(4)
	if tries == 1:
		await pic("picked")
	await frames(16)
	Input.action_release("move_forward")
	print("    %d s: picked " % (Time.get_ticks_msec() / 1000), kind, " xp +", GameState.xp + GameState.level * 1000000 - xp0)
	var gone: bool = not is_instance_valid(bush) or bush.spent
	if gone and GameState.xp + GameState.level * 1000000 <= xp0:
		check(false, "%s gives experience" % kind)
	return 1 if gone else 0
