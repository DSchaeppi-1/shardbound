extends "res://tests/playtest/driver.gd"
## A tester who just plays. It starts a new game (or presses Continue after a
## crash) and then keeps choosing something to do: its guild's quests, gathering,
## crafting, engrams, gear, building, taming, hunting, people and their favours,
## bandit camps, guardians, waystones, spells and menus. It never ends on its own
## and it is not told when it will be stopped.
##
## No free items, levels, health or damage: what it has, it earned. The only
## shortcut is a short "unstuck nudge" when its walking cannot get round
## something, and every one is counted.

var guild_index := 0
var walker_id := "thessa"
var resume := false
var _last := ""
var _times: Dictionary = {}       # activity -> times done
var _rest: Dictionary = {}        # activity -> frame before which it is not chosen again
var _talked: Dictionary = {}      # resident id -> frame
var _used: Dictionary = {}        # interactable key -> true
var _next: Dictionary = {}        # upkeep name -> frame
var _level_said := 0
var _busy_fighting := false

const FOODS := ["cooked_meat", "prime_meat", "berries", "mushroom", "raw_meat", "nectar"]
const GATHERABLE := ["wood", "thatch", "fiber", "stone", "flint", "metal_ore", "berries", "mushroom",
	"aether_shard", "thorn", "narcoberry", "spores", "glowdust"]
const BUDGET := {"quests": 900, "gather": 240, "craft": 300, "build": 420, "tame": 360, "pets": 180,
	"hunt": 240, "talk": 420, "side": 600, "explore": 420, "travel": 180, "camp": 480, "guardian": 600,
	"magic": 120, "menus": 90, "pairs": 600, "breed": 700, "army": 900, "sigil": 1200, "boss": 1200,
	"outfit": 900, "practice": 420, "ready": 420, "sell": 900, "goods": 420, "settle": 480, "farm": 420, "herd": 300}


var eyes: Node = null               # eyes.gd, when there is a screen to look at
var _want_male := -1                # only look at wild females (0) or males (1)


func _ready() -> void:
	super._ready()
	var Eyes := preload("res://tests/playtest/eyes.gd")
	if Eyes.can_see():
		eyes = Eyes.new()
		eyes.bot = self
		add_child(eyes)
	_run.call_deferred()


func _run() -> void:
	read_board()
	if not await enter_game():
		bug("high", "The game cannot be started or continued from the title screen")
		get_tree().quit(2)
		return
	say("%s (%s) %s as %s of %s." % [bot_name, bot["role"], "back in after a crash" if resume else "starting out",
		walker_id.capitalize(), GameData.guilds[guild_index]["name"]])
	if not resume:
		await read_my_books()
	while true:                        # the referee ends the test, not the tester
		if player() == null or main.hud.title_screen != null:
			if not await enter_game():
				await secs(5.0)
				continue
		await defend()
		await upkeep()
		await do_activity(choose())


var _titles := 0


## Tell the board what the game says about each new place.
func _physics_process(dt: float) -> void:
	super._physics_process(dt)
	if frame % TPS != 0 or player() == null or not is_instance_valid(main) or main.hud.title_screen != null:
		return
	var t: Control = hud().area_title
	if t.announced != _titles:
		_titles = t.announced
		if t.shown_area != "plaza":
			say("Walked into %s. %s." % [t.name_label.text, t.level_label.text], "chat", {"area": t.shown_area})


## Every new walker opens the pack and leafs through both starter books.
func read_my_books() -> void:
	await frames(3 * TPS)
	var read: Array = []
	for id: String in ["crafting_manual", "adventurers_guide"]:
		if GameState.count(id) < 1:
			bug("medium", "A new walker does not have the %s" % GameData.item_name(id), "", "book-missing-" + id)
			continue
		await tap("inventory")
		var h := hud()
		if not await wait_until_free(func(): return h.menu.visible and h.menu.cells.has(id), 5.0):
			bug("medium", "The %s is not shown in the inventory" % GameData.item_name(id), "", "book-hidden-" + id)
			await close_everything()
			continue
		await press_button(h.menu.cells[id])
		if not await wait_until_free(func(): return h.book_reader != null and h.book_reader.visible, 5.0):
			bug("medium", "Clicking the %s in the inventory does not open it" % GameData.item_name(id), "", "book-shut-" + id)
			await close_everything()
			continue
		var pages: int = h.book_reader.pages().size()
		for i in pages:
			if eyes and (i < 2 or h.book_reader.pages()[i].has("picture")):
				await eyes.look("book")
			if i + 1 < pages:
				await press_button(h.book_reader.next_button)
		if h.book_reader.page != pages - 1:
			bug("medium", "The pages of the %s do not turn" % GameData.item_name(id), "page %d of %d" % [h.book_reader.page + 1, pages], "book-pages-" + id)
		await tap("pause")
		if h.book_reader.visible:
			bug("medium", "Esc does not close the %s" % GameData.item_name(id), "", "book-stuck-" + id)
			h.close_book()
		read.append(GameData.item_name(id))
		await close_everything()
	if not read.is_empty():
		say("I read my %s. Start small, apparently." % " and my ".join(read), "tip", {"books": read.size()})


## Stopped by the referee: say goodbye with the record.
func end_of_test(summary: Dictionary) -> void:
	summary.merge(goal_report(), true)
	for sig in _bug_sigs:
		emit_line({"type": "bug_count", "data": {"sig": sig, "count": _bug_sigs[sig]}})
	emit_line({"type": "summary", "text": "Stopped at %s (level %d): %d quests, %d NPCs met, %d distinct bug(s) seen." % [
		summary["time"], summary["level"], summary["quests_done"].size(), summary["npcs"], _bug_sigs.size()],
		"data": {"summary": summary, "assists": assists, "clicks": [clicks_real, clicks_forced], "dropped_errors": _trap.dropped()}})


# ------------------------------------------------------------------ getting in

func enter_game() -> bool:
	if not await wait_until_free(func(): return is_instance_valid(main) and main.get("hud") != null and (player() != null or main.hud.title_screen != null), 90.0):
		return false
	if player() != null and main.hud.title_screen == null:
		return true
	await frames(90)
	var h := hud()
	var carry_on: bool = resume or not _used.is_empty() or _times.size() > 0
	if not (carry_on and await click(h.title_screen, "Continue")):
		if carry_on:
			say("There was no Continue button, so I had to start a new game.", "warn")
		if not await click(h.title_screen, "New game"):
			return false
		if not await click(h.title_screen, GameData.riftwalkers[walker_id]["name"]):
			return false
		# M26: the walker creator opens over the title.
		if not await wait_until_free(func(): return h.creator != null, 10.0):
			return false
		await frames(30)
		if eyes:
			await eyes.look("creator")
		if not await click(h.creator, "Start Game"):
			bug("high", "The walker creator has no working Start Game button")
			return false
	if not await wait_until_free(func(): return player() != null, 30.0):
		return false
	_grace = 300
	if not await wait_until_free(func(): return not hud().loading_visible(), 40.0):
		bug("medium", "Loading screen never went away")
	await frames(120)
	var p := player()
	if not p.in_room and not p.in_undercroft and absf(p.global_position.y - GameData.height(p.global_position.x, p.global_position.z)) > 6.0:
		bug("high", "Player does not start on the ground after loading", str(p.global_position), "spawn-height")
	return true


## wait_until without a goal deadline (used outside activities).
func wait_until_free(cond: Callable, max_secs: float) -> bool:
	return await wait_until(cond, max_secs)


# ------------------------------------------------------------------ choosing

func _possible(a: String) -> bool:
	match a:
		"side": return not GameState.side.is_empty()
		"pets": return GameState.tames.any(func(t): return is_instance_valid(t))
		"travel": return GameState.waystones_known.size() >= 2
		"camp": return GameState.level >= 5
		"guardian": return GameState.level >= 8 and GameState.count(_sigil()) > 0
	return true


func choose() -> String:
	# Nobody sets out bare-handed twice: get a weapon together first.
	if not _armed() and _last != "craft" and frame >= int(_rest.get("craft", 0)):
		return "craft"
	var mine := goal_choice()
	if mine != "":
		return mine
	var likes: Dictionary = bot["likes"]
	var total := 0.0
	var w: Dictionary = {}
	for a: String in likes:
		if a == _last or frame < int(_rest.get(a, 0)) or not _possible(a):
			continue
		# Things not tried yet come up sooner, so everything gets a turn.
		w[a] = float(likes[a]) * (3.0 if not _times.has(a) else 1.0 / (1.0 + 0.15 * int(_times[a])))
		total += w[a]
	var roll := rng.randf() * total
	for a: String in w:
		roll -= w[a]
		if roll <= 0.0:
			return a
	return "explore"


## What a tester with a goal would rather do now ("" = whatever they like).
func goal_choice() -> String:
	return ""


func goal_upkeep() -> void:
	pass


func goal_report() -> Dictionary:
	return {}


func do_activity(a: String) -> void:
	_last = a
	_times[a] = int(_times.get(a, 0)) + 1
	goal_name = a
	goal_gen += 1
	goal_deadline = frame + int(BUDGET[a]) * TPS
	release_all()
	var box := {"done": false}
	_guard(a, box)
	while not box["done"] and frame < goal_deadline + 60 * TPS:
		await get_tree().physics_frame
	release_all()
	if not box["done"]:
		emit_line({"type": "harness_error", "goal": a, "text": "activity '%s' stalled" % a, "data": {}})
	print("[activity] %s: %s done, %s, level %d, pos %s" % [bot_name, a, clock.stamp(), GameState.level,
		player().global_position.round() if player() else "-"])
	await close_everything()


func _guard(a: String, box: Dictionary) -> void:
	await call("do_" + a)
	box["done"] = true


func close_everything() -> void:
	release_all()
	if player() == null or not is_instance_valid(main) or main.hud.title_screen != null:
		return
	var h := hud()
	if h.menu and h.menu.visible:
		h.menu.close()
	if h.world_map_open():
		h.toggle_world_map()
	if h.panel.visible:
		h.close_panel()
	if h.paused():
		h.resume()
	if player().builder.active:
		player().builder.set_active(false)
	player().set_mouse_captured(true)
	await frames(2)


# ------------------------------------------------------------------ upkeep

func _due(what: String, every_secs: float) -> bool:
	if frame < int(_next.get(what, 0)):
		return false
	_next[what] = frame + int(every_secs * TPS)
	return true


func upkeep() -> void:
	if player() == null:
		return
	goal_name = "upkeep"
	goal_deadline = frame + 120 * TPS
	if GameState.carry_weight() > GameState.max_carry() * 0.85:
		await lighten()
	await eat_if_needed()
	if GameState.level > _level_said:
		if _level_said > 0:
			say("I'm level %d now." % GameState.level, "tip", {"level": GameState.level})
		_level_said = GameState.level
	if _due("engrams", 420.0):
		await learn_something("engrams")
	if _due("spells", 600.0):
		await learn_something("spellbook")
	if _due("gear", 300.0):
		await wear_best()
	if _due("save", 420.0):
		await tap("save")
		await frames(10)
	await goal_upkeep()
	await close_everything()


func eat_if_needed() -> void:
	if GameState.food >= 60.0 and GameState.health >= GameState.max_health * 0.6:
		return
	for f: String in FOODS:
		if GameState.count(f) > 0:
			var before := GameState.count(f) + GameState.count("berries")
			await tap("eat")
			await frames(10)
			return
	if GameState.food < 40.0 and not expired():
		await gather("berries", 12, 90.0)


# ------------------------------------------------------------------ menus: learn, wear, craft

func _open_menu(action: String) -> bool:
	var h := hud()
	if h.menu and h.menu.visible:
		h.menu.close()
	await tap(action)
	await frames(4)
	if h.menu == null or not h.menu.visible:
		if main.combat_intensity() <= 0.0 and player() and not player().in_room:
			bug("medium", "Pressing the %s key does not open its menu" % action, "", "menu-open|" + action)
		return false
	return true


func _close_menu() -> void:
	var h := hud()
	await tap("pause")
	if h.menu and h.menu.visible:
		bug("medium", "Esc does not close the full-screen menu", "tab %s" % h.menu.tab, "menu-esc")
		h.menu.close()
	if h.paused():
		h.resume()


func learn_something(action: String) -> void:
	var pool: Array = GameData.recipes.map(func(r): return str(r["out"])) if action == "engrams" else GameData.spells.keys()
	var can: Array = pool.filter(func(id): return not GameState.knows(id) and GameState.engram_block(id) == "")
	if can.is_empty() or not await _open_menu(action):
		return
	var id: String = can[rng.randi() % can.size()]
	var menu: Control = hud().menu
	var cell: Button = menu.cells.get(id)
	if cell == null:
		bug("medium", "A learnable %s is missing from its menu page" % ("engram" if action == "engrams" else "spell"), id, "nocell|" + action + id)
	else:
		await press_button(cell)
		await frames(4)
		var b := menu.body.find_child("Learn", true, false) as Button
		if b == null or b.disabled:
			bug("medium", "Nothing to press to learn %s although it can be learned" % id, "", "nolearn|" + action)
		else:
			await press_button(b)
			await frames(4)
			if not GameState.knows(id):
				bug("high", "Pressing Learn does not learn it", id, "learn-dead|" + action)
			else:
				say("Learned %s." % str(GameState.engram(id).get("name", GameData.item_name(id))), "tip", {"learned": id})
	await _close_menu()


func _score(id: String) -> float:
	var it: Dictionary = GameData.items.get(id, {})
	return (float(it.get("damage", 0)) + float(it.get("armor", 0)) * 4.0 + float(it.get("value", 0)) * 0.01) * GameState.worth(id) if not it.is_empty() else 0.0


func wear_best() -> void:
	var want: Dictionary = {}        # slot -> item
	for id: String in GameState.inventory:
		if not GameState.is_gear(id) or GameState.count(id) < 1:
			continue
		var slot := GameState.slot_of(id)
		var now := str(want.get(slot, GameState.worn(slot)))
		if slot != "" and (now == "" or _score(id) > _score(now) * 1.05):
			want[slot] = id
	for slot in want:
		if GameState.worn(slot) != want[slot]:
			await use_from_inventory(want[slot])


## Click a thing in the inventory, which wears or wields it.
func use_from_inventory(id: String) -> bool:
	if not await _open_menu("inventory"):
		return false
	var cell: Button = hud().menu.cells.get(id)
	var ok := false
	if cell == null:
		bug("medium", "Something you carry is not shown in the inventory", id, "inv-missing|" + id)
	else:
		await press_button(cell)
		await frames(6)
		ok = GameState.worn(GameState.slot_of(id)) == id
		if not ok:
			bug("medium", "Clicking a piece of gear in the inventory does not wear it", id, "wear-dead|" + GameState.slot_of(id))
	await _close_menu()
	return ok


func equip(tool_id: String) -> bool:
	if GameState.equipped == tool_id:
		return true
	if GameState.count(tool_id) <= 0:
		return false
	var i := player().tools_owned().find(tool_id)
	if i >= 0 and i < 5:
		await tap("slot_%d" % (i + 2))
		await frames(4)
		if GameState.equipped == tool_id:
			return true
		bug("medium", "Number key does not equip the tool shown for it", "wanted %s on key %d, got '%s'" % [tool_id, i + 2, GameState.equipped], "slotkey")
		return false
	return await use_from_inventory(tool_id)


func _armed() -> bool:
	return player() != null and player().tools_owned().any(func(id): return float(GameData.items[id].get("damage", 0)) >= 6.0)


func _best_weapon() -> void:
	var best := ""
	for id: String in player().tools_owned():
		if best == "" or _score(id) > _score(best):
			best = id
	if best != "":
		await equip(best)


## Make one of `item` through the crafting menu, getting what it takes first.
func craft(item: String) -> bool:
	var r := GameData.recipe_for(item)
	if r.is_empty():
		bug("medium", "No recipe for " + item)
		return false
	if not GameState.knows(item):
		if GameState.engram_block(item) != "":
			return false
		await learn_something_exact(item)
		if not GameState.knows(item):
			return false
	if GameState.level < int(r.get("level", 1)) or GameState.bosses_beaten() < int(r.get("bosses", 0)):
		return false
	for k: String in r["needs"]:
		if GameState.count(k) < int(r["needs"][k]) and not await obtain(k, int(r["needs"][k])):
			return false
	var st: String = r.get("station", "")
	if st != "" and not GameState.near_station(st):
		if GameState.station_node(st) == null and not await build(st, "thatch"):
			return false
		var s := GameState.station_node(st)
		if s != null and not GameState.near_station(st):
			if flat_dist(s.global_position, player().global_position) > 500.0:
				return false
			if await approach(s, 2.0):
				if GameState.count("wood") < 4:
					await gather("wood", 8, 60.0)
					if not await approach(s, 2.0):
						return false
				await tap("interact")
				await frames(10)
		if not GameState.near_station(st):
			return false
	if not hud()._can_craft(r):
		return false
	if not await _open_menu("craft_menu"):
		return false
	var menu: Control = hud().menu
	var cell: Button = menu.cells.get(item)
	var ok := false
	if cell == null:
		bug("medium", "A recipe you can make is missing from the crafting menu", item, "nocell|craft")
	else:
		await press_button(cell)
		await frames(4)
		var b := menu.body.find_child("Craft", true, false) as Button
		var can: bool = hud()._can_craft(r)
		if b == null or (b.disabled and can):
			bug("medium", "Craft button is %s with everything needed" % ("missing" if b == null else "greyed out"), item, "craftbtn|" + ("gone" if b == null else "grey"))
		elif can:
			var before := _owned(item)
			await press_button(b)
			await frames(8)
			ok = _owned(item) > before
			if not ok:
				bug("high", "Crafting uses the button but adds nothing", item, "craft-nothing|" + item)
	await _close_menu()
	return ok


## How many of a thing we carry. A second piece of gear is "thing#2".
func _owned(item: String) -> int:
	var n := 0
	for id: String in GameState.inventory:
		if GameState.base_of(id) == item:
			n += GameState.count(id)
	return n


func learn_something_exact(id: String) -> void:
	if not await _open_menu("engrams"):
		return
	var cell: Button = hud().menu.cells.get(id)
	if cell:
		await press_button(cell)
		await frames(4)
		var b := hud().menu.body.find_child("Learn", true, false) as Button
		if b and not b.disabled:
			await press_button(b)
			await frames(4)
	await _close_menu()


## Get at least n of an item by gathering, hunting or crafting it.
func obtain(item: String, n: int) -> bool:
	if GameState.count(item) >= n:
		return true
	if item in GATHERABLE:
		await gather(item, n, 150.0)
	elif item in ["hide", "raw_meat", "prime_meat", "chitin", "keratin"]:
		for i in 4:
			if GameState.count(item) >= n or expired():
				break
			await slay("any")
	elif not GameData.recipe_for(item).is_empty() and not expired():
		for i in 8:
			if GameState.count(item) >= n or not await craft(item):
				break
	return GameState.count(item) >= n


func do_craft() -> void:
	for round_i in 6:
		if expired():
			return
		await defend()
		var want: Array = []
		for r: Dictionary in GameData.recipes:
			var id := str(r["out"])
			if int(r.get("level", 1)) > GameState.level or GameState.bosses_beaten() < int(r.get("bosses", 0)):
				continue
			if not GameState.knows(id) and GameState.engram_block(id) != "":
				continue
			if GameState.is_gear(id) and GameState.count(id) > 0:
				continue
			var easy: bool = (r["needs"] as Dictionary).keys().all(func(k): return GameState.count(k) >= int(r["needs"][k]) or k in GATHERABLE)
			if easy:
				want.append(id)
		if want.is_empty():
			return
		var id: String = want[rng.randi() % want.size()]
		if not _armed() and "wooden_club" in want:
			id = "wooden_club"
		if await craft(id):
			say("Made a %s." % GameData.item_name(id), "tip", {"made": id})
			if GameState.is_gear(id):
				await wear_best()
		_next.erase("gear")


# ------------------------------------------------------------------ walking

## Get there on foot (or mounted). Long journeys follow the roads, where the
## wild creatures are weaker and the waystones stand.
func go(dest: Vector3, stop: float = 2.5, max_secs: float = 45.0, _lead: float = 30.0) -> bool:
	var p := player()
	if p == null:
		return false
	var far := flat_dist(p.global_position, dest)
	if far > 200.0:                      # a long road does not use up the time for the deed
		goal_deadline += int(far / 4.0 * TPS)
	if far > 700.0 and not p.in_room:
		await _ride_the_waystones(dest)
		p = player()
		if p == null:
			return false
		far = flat_dist(p.global_position, dest)
	if far > 400.0 and not p.in_room:
		var died: int = clock.rec["deaths"]
		for leg: Vector3 in _road_route(dest):
			if not await _walk(leg, 10.0, 60.0):
				if expired() or player() == null or int(clock.rec["deaths"]) > died:
					return false
	return await _walk(dest, stop, max_secs)


## From the plaza, an attuned waystone near the far end saves the walk.
func _ride_the_waystones(dest: Vector3) -> void:
	var here := player().global_position
	var plaza: Dictionary = GameData.waystone("plaza")
	if flat_dist(here, plaza["pos"]) > 250.0:
		return
	var known := GameData.waystone_sites().filter(func(w): return w["id"] != "plaza" and GameState.waystones_known.has(w["id"]))
	known.sort_custom(func(a, b): return flat_dist(a["pos"], dest) < flat_dist(b["pos"], dest))
	if known.is_empty() or flat_dist(known[0]["pos"], dest) > flat_dist(here, dest) - 500.0:
		return
	await take_waystone(plaza, known[0])


## Stand at one attuned waystone and choose another from its list.
func take_waystone(from: Dictionary, to: Dictionary) -> bool:
	await _walk(from["pos"] + Vector3(2.5, 0, 2.5), 3.5, 90.0)
	if player() == null:
		return false
	var stones := get_tree().get_nodes_in_group("interactable").filter(func(n): return str(n.interact_label()).begins_with("Travel") and n.global_position.distance_to(player().global_position) < 12.0)
	if stones.is_empty() or not await super.approach(stones[0], 2.5):
		return false
	await tap("interact")
	await frames(8)
	if not hud().panel.visible:
		bug("medium", "E on an attuned waystone opens no travel list", str(from["name"]), "travel-open")
		return false
	var list := buttons(hud().panel).filter(func(b): return b.text.begins_with(str(to["name"]) + "  "))
	if list.is_empty():
		bug("medium", "An attuned waystone is missing from the travel list", str(to["name"]), "travel-missing")
		hud().close_panel()
		return false
	var here := player().global_position
	var fighting: bool = main.combat_intensity() > 0.3
	_grace = 150
	await press_button(list[0])
	await secs(4.0)
	if hud().panel.visible:
		hud().close_panel()
	if flat_dist(player().global_position, here) < 30.0:
		if not fighting:
			bug("high", "Choosing a destination at a waystone does not travel", str(to["name"]), "travel-dead")
		return false
	say("Took the waystone to %s." % to["name"], "tip", {"waystone": "ride_" + str(to["id"])})
	return true


func _road_route(dest: Vector3) -> Array:
	var here := Vector2(player().global_position.x, player().global_position.z)
	var there := Vector2(dest.x, dest.z)
	var mine := int(GameData.district_coord(here.x, here.y)) % GameData.DISTRICT_COUNT
	var theirs := int(GameData.district_coord(there.x, there.y)) % GameData.DISTRICT_COUNT
	var out: Array = []
	var along := maxf(here.length(), 150.0)
	if mine != theirs and here.length() > 400.0:      # back to the plaza first
		while along > 150.0:
			along -= 90.0
			out.append(_on_road(mine, maxf(along, 100.0)))
		along = 150.0
	var end := minf(there.length(), GameData.TOWN_RING - 250.0)
	while absf(end - along) > 100.0:
		along += 90.0 if end > along else -90.0
		out.append(_on_road(theirs, along))
	return out


func _on_road(i: int, along: float) -> Vector3:
	var at := GameData.road_point(i, along)
	return ground(at.x, at.y)


func _walk(dest: Vector3, stop: float, max_secs: float) -> bool:
	await _stop_building()
	var p := player()
	if p == null:
		return false
	max_secs = maxf(max_secs, flat_dist(p.global_position, dest) / 4.0 + 30.0)
	var end := frame + int(max_secs * TPS)
	var last := p.global_position
	var check_at := frame + 3 * TPS
	var stalls := 0
	var nudges := 0
	var path := PackedVector3Array()
	var path_i := 0
	var repath_at := 0
	var around := Vector3.ZERO
	var mark_d := flat_dist(p.global_position, dest)
	var mark_at := frame + 12 * TPS
	press("move_forward")
	while frame < end and not expired() and flat_dist(p.global_position, dest) > stop:
		if frame >= repath_at:
			repath_at = frame + 4 * TPS
			path = main.nav.path(p.global_position, dest) if main.nav.ready_once else PackedVector3Array()
			path_i = 1
			if GameState.stamina > 25.0 and flat_dist(p.global_position, dest) > 10.0:
				press("sprint")
			else:
				release("sprint")
		var wp := dest
		while path_i < path.size() and flat_dist(path[path_i], p.global_position) < 1.2:
			path_i += 1
		if path_i < path.size() and path[path.size() - 1].distance_to(dest) < stop + 6.0:
			wp = path[path_i]
		if frame % 6 == 0 or around == Vector3.ZERO:
			around = _steer(wp, dest, stop)
		face(around)
		await get_tree().physics_frame
		p = player()
		if p == null:
			return false
		if OS.has_environment("PLAYTEST_TRACE") and frame % 300 == 0:
			print("[go] pos %s vel %.1f held %s stalls %d nudges %d fluid '%s' pressed %s busy %s yaw %.1f wp %s" % [p.global_position.round(), Vector2(p.velocity.x, p.velocity.z).length(), _held.keys(), stalls, nudges, p.in_fluid, Input.is_action_pressed("move_forward"), hud().busy(), p._yaw, wp.round()])
		if frame % (5 * TPS) == 0 and GameState.health < GameState.max_health * 0.7:
			for f: String in FOODS:
				if GameState.count(f) > 0:
					await tap("eat")
					break
		if frame % 45 == 0 and not _busy_fighting:
			if flat_dist(p.global_position, last) > 120.0:
				print("[died] %s woke at the plaza on the way to %s, level %d" % [bot_name, dest.round(), GameState.level])
				break                    # we died and woke up at the plaza
			var foe := _attacker()
			if foe and not _can_beat(foe):
				press("sprint")          # a fight we would lose: run past it
			elif foe:
				release_all()
				await fight_back(foe)
				p = player()
				if p == null:
					return false
				press("move_forward")
				last = p.global_position
				check_at = frame + 3 * TPS
		if frame >= mark_at:
			mark_at = frame + 12 * TPS
			var d_now := flat_dist(p.global_position, dest)
			if mark_d - d_now < 4.0 and not _busy_fighting and nudges < 12:
				stalls = 5                   # circling or wedged: not getting closer
				last = p.global_position
				check_at = frame
			mark_d = d_now
		if frame >= check_at:
			check_at = frame + 3 * TPS
			if flat_dist(p.global_position, last) < 0.8:
				stalls += 1
				await tap("jump")
				var side := "move_left" if stalls % 2 == 0 else "move_right"
				if stalls >= 3:
					release("move_forward")
				press(side)
				await secs(0.6 + stalls * 0.4)
				release(side)
				press("move_forward")
				if stalls >= 5:
					if nudges == 0 and not p.in_room and await is_trapped():
						bug("high", "Player is trapped and cannot move in any direction",
							"at %s while walking to %s" % [p.global_position, dest], "trapped|%d|%d" % [int(p.global_position.x / 8), int(p.global_position.z / 8)])
					p = player()
					if p.in_room or nudges >= 12:
						break
					nudges += 1
					stalls = 0
					var to := (dest - p.global_position) * Vector3(1, 0, 1)
					var at := p.global_position + to.normalized() * minf(14.0, to.length())
					_grace = 120
					main.streamer.ensure_loaded(at)
					p.global_position = ground(at.x, at.z, 1.5)
					p.velocity = Vector3.ZERO
					assist("unstuck nudge")
					await frames(10)
					press("move_forward")
			else:
				stalls = maxi(stalls - 1, 0)
			last = p.global_position
	release_all()
	if p and flat_dist(dest, p.global_position) > 40.0 and stop < 9.0:
		print("[walk] %s stopped %.0f m short of %s at %s (%s), carrying %.0f/%.0f, busy %s" % [bot_name, flat_dist(p.global_position, dest), dest.round(), p.global_position.round(),
			"out of time" if expired() or frame >= end else "stuck", GameState.carry_weight(), GameState.max_carry(), hud().busy()])
	return p != null and flat_dist(p.global_position, dest) <= stop + 0.5


## A wild creature that is after us and close.
## A newcomer's caution: bend the path around animals that would start a fight
## (aggressive ones notice from 24 m, territorial ones from 9 m).
func _steer(wp: Vector3, dest: Vector3, stop: float) -> Vector3:
	var p := player()
	var ahead := (wp - p.global_position) * Vector3(1, 0, 1)
	if ahead.length() < 2.0:
		return wp
	ahead = ahead.normalized()
	var push := Vector3.ZERO
	for n in get_tree().get_nodes_in_group("creature"):
		var c := n as Creature
		if c == null or c.tamed or c.state == Creature.State.DEAD or c.state == Creature.State.UNCONSCIOUS:
			continue
		var temper := str(c.def.get("temperament", ""))
		var room := 30.0 if temper == "aggressive" else (16.0 if temper == "territorial" else 0.0)
		var away := (p.global_position - c.global_position) * Vector3(1, 0, 1)
		var d := away.length()
		if d >= room or d < 0.1 or flat_dist(c.global_position, dest) < stop + 5.0 or ahead.dot(-away / d) < -0.3:
			continue
		# Mostly sidestep, to the side we are already on.
		var side := Vector3(-ahead.z, 0, ahead.x)
		if side.dot(away) < 0.0:
			side = -side
		push += (side * 1.5 + away / d * 0.5) * ((room - d) / room) * 2.0
	if push == Vector3.ZERO:
		return wp
	return p.global_position + (ahead + push).normalized() * 12.0


## Would a sensible player stand and fight this one?
func _can_beat(c: Creature) -> bool:
	return _armed() and c.level <= GameState.level + 2 and GameState.health > GameState.max_health * 0.5 \
		and float(c.def.get("damage", 0)) * 4.0 < GameState.health


## Something is biting while our hands are busy: fight it, or get away.
func defend() -> void:
	var foe := _attacker()
	if foe == null or _busy_fighting:
		return
	if _can_beat(foe):
		await fight_back(foe)
		return
	var p := player()
	var away := (p.global_position - foe.global_position) * Vector3(1, 0, 1)
	face(p.global_position + away.normalized() * 20.0)
	press("move_forward")
	press("sprint")
	await secs(6.0)
	release_all()


func _attacker() -> Creature:
	var p := player()
	for n in get_tree().get_nodes_in_group("creature"):
		var c := n as Creature
		if c and not c.tamed and c.state != Creature.State.DEAD and c.state != Creature.State.UNCONSCIOUS and c.target == p and c.global_position.distance_to(p.global_position) < 7.0:
			return c
	return null


## Number keys and E do nothing while building: put the hammer away first.
func _stop_building() -> void:
	if player() != null and player().builder.active:
		await tap("build_mode")


func fight_back(c) -> void:
	_busy_fighting = true
	await _stop_building()
	await _best_weapon()
	await fight(c, func(): return not is_instance_valid(c) or c.state == Creature.State.DEAD, 25.0)
	_busy_fighting = false


func approach(node: Node3D, reach: float = 3.0) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	var p := player()
	if flat_dist(p.global_position, node.global_position) > 1500.0:
		return false
	return await super.approach(node, reach)


## Fight it until `done` or it is time to run.
func fight(c, done: Callable, max_secs: float) -> bool:   # c may be freed mid-fight
	var end := frame + int(max_secs * TPS)
	var next_extra := frame + 4 * TPS
	while frame < end and not expired():
		if not is_instance_valid(c) or done.call():
			release_all()
			return true
		var p := player()
		if p == null:
			return false
		if GameState.health < GameState.max_health * 0.3:
			await eat_if_needed()
			p = player()
			if p == null or not is_instance_valid(c):
				release_all()
				return p != null and done.call()
			if GameState.health < GameState.max_health * 0.3:
				release_all()
				face(p.global_position * 2.0 - c.global_position)      # turn and run
				press("move_forward")
				press("sprint")
				await secs(5.0)
				release_all()
				return false
		var d: float = flat_dist(p.global_position, c.global_position) - float(c.def.get("size", 1.0)) * 0.6
		face(c.global_position, -0.2)
		var w: Dictionary = GameData.items.get(GameState.equipped, {})
		var reach := 14.0 if w.get("ranged", false) else 2.2
		if d > reach:
			if d > 60.0:
				release_all()
				return false
			press("move_forward")
			press("sprint")
			await frames(8)
		else:
			release_all()
			await tap("attack")
			await secs(0.5)
		if frame >= next_extra:
			next_extra = frame + 4 * TPS
			await tap(["ability_q", "creature_ability", "dodge", "spell_1", "spell_2"][rng.randi() % 5])
	release_all()
	return not is_instance_valid(c) or done.call()


# ------------------------------------------------------------------ gathering and hunting

const Mining := preload("res://scripts/world/mining.gd")


## The label over a vein says which pick it takes.
func _too_hard(n: Node3D) -> bool:
	var best := 0
	for id: String in player().tools_owned():
		best = maxi(best, Mining.power(id))
	return Mining.hard(str(n.kind)) > best


func nearest_harvestable(item: String, skip: Dictionary) -> Node3D:
	var best: Node3D = null
	var best_d := 120.0
	for n in get_tree().get_nodes_in_group("harvestable"):
		if not n.yields.has(item) or skip.has(n.get_instance_id()) or _too_hard(n):
			continue
		var d: float = n.global_position.distance_to(player().global_position)
		if d < best_d:
			best = n
			best_d = d
	return best


func gather(item: String, n: int, max_secs: float = 90.0) -> void:
	if GameState.count(item) >= n or not item in GATHERABLE or player() == null:
		return
	if GameState.carry_weight() > GameState.max_carry() * 0.85:
		await lighten()
	var tool_id := "hatchet" if item in ["wood", "thatch", "fiber"] else "pick"
	for t: String in player().tools_owned():
		if str(GameData.items[t].get("held", "")) == tool_id:
			await equip(t)
			break
	if GameData.items.get(GameState.equipped, {}).get("ranged", false):
		await tap("slot_1")                    # a bow gathers nothing: bare hands do
		await frames(4)
	var end := frame + int(max_secs * TPS)
	var skip: Dictionary = {}
	var moved := 0
	while GameState.count(item) < n and frame < end and not expired():
		var node := nearest_harvestable(item, skip)
		if node == null:
			if moved >= 3:
				break
			moved += 1
			var spots: Array = knowledge["resources"].get(item, [])
			var here := player().global_position
			var spot: Vector3
			if moved == 1 and not spots.is_empty() and Vector3(spots[0][0], here.y, spots[0][2]).distance_to(here) < 900.0:
				spot = Vector3(spots[0][0], spots[0][1], spots[0][2])
			else:
				var a := rng.randf() * TAU
				spot = here + Vector3(sin(a), 0, cos(a)) * rng.randf_range(120.0, 260.0)
			await go(ground(spot.x, spot.z), 6.0, 60.0)
			await secs(1.0)
			continue
		var node_id := node.get_instance_id()
		if not await go(node.global_position, 2.2, 25.0):
			skip[node_id] = true
			continue
		await defend()
		if not is_instance_valid(node) or player() == null:
			continue
		var before := GameState.count(item)
		var near := flat_dist(node.global_position, player().global_position) < 2.8
		for t: String in player().tools_owned():       # a fight on the way left the weapon in hand
			if str(GameData.items[t].get("held", "")) == tool_id:
				await equip(t)
				break
		if not is_instance_valid(node) or player() == null:
			continue
		for hit in 14:
			if not is_instance_valid(node) or GameState.count(item) >= n or expired():
				break
			face(node.global_position)
			await tap("attack")
			await secs(0.6)
		if GameState.count(item) == before:
			skip[node_id] = true
			if near and is_instance_valid(node) and skip.size() >= 4 and GameState.carry_weight() < GameState.max_carry() * 0.9 and _attacker() == null:
				bug("medium", "Hitting a harvestable yields nothing of what it lists",
					"%s lists %s; stood %.1f m away, holding '%s'" % [node.kind, node.yields, flat_dist(player().global_position, node.global_position), GameState.equipped], "harvest|" + item)
				break
		elif GameState.count(item) > before and player() and not knowledge["resources"].has(item):
			knowledge["resources"][item] = [pos_arr(player().global_position)]
			say("%s can be gathered around (%d, %d)." % [GameData.item_name(item), player().global_position.x, player().global_position.z],
				"tip", {"resource": item, "pos": pos_arr(player().global_position)})


## Too much to carry slows you to a crawl: drop the heaviest piles (they stay in
## a sack on the ground), the way a player would, with Shift+X in the inventory.
func lighten() -> void:
	for round_i in 5:
		if GameState.carry_weight() <= GameState.max_carry() * 0.6 or expired():
			return
		var worst := ""
		var most := 0.0
		for id: String in GameState.inventory:
			var w := float(GameData.items.get(id, {}).get("weight", 0.5)) * GameState.count(id)
			if w > most and not GameState.is_gear(id) and not id.ends_with("sigil") and not id.ends_with("trophy") and id != "berries":
				worst = id
				most = w
		if worst == "" or not await _open_menu("inventory"):
			return
		var cell: Button = hud().menu.cells.get(worst)
		if cell == null:
			await _close_menu()
			return
		var before := GameState.count(worst)
		var scroll := cell.get_parent()
		while scroll != null and not (scroll is ScrollContainer):
			scroll = scroll.get_parent()
		if scroll:
			(scroll as ScrollContainer).ensure_control_visible(cell)
		await beat(2)
		var at := cell.get_global_transform_with_canvas() * (cell.size * 0.5)
		var move := InputEventMouseMotion.new()
		move.position = at
		move.global_position = at
		Input.parse_input_event(move)
		Input.flush_buffered_events()
		await beat(2)
		if hud().menu.hovered != worst:
			hud().menu._hover(cell, worst, false)       # no pointer in a headless window
		var k := InputEventKey.new()
		k.physical_keycode = KEY_X
		k.keycode = KEY_X
		k.shift_pressed = true
		k.pressed = true
		Input.parse_input_event(k)
		Input.flush_buffered_events()
		await beat(2)
		var up := k.duplicate()
		up.pressed = false
		Input.parse_input_event(up)
		await beat(1)
		var left := GameState.count(worst)
		await _close_menu()
		if left >= before:
			bug("medium", "Shift+X on a carried thing in the inventory drops nothing", "%s x%d" % [worst, before], "drop-dead")
			return


func do_gather() -> void:
	var items := ["wood", "thatch", "fiber", "stone", "flint", "berries", "metal_ore", "mushroom"]
	for i in 3:
		if expired():
			return
		var item: String = items[rng.randi() % items.size()]
		await gather(item, GameState.count(item) + rng.randi_range(10, 30), 75.0)


func nearest_wild(species: String, radius: float = 90.0) -> Creature:
	var best: Creature = null
	var best_d := radius
	for n in get_tree().get_nodes_in_group("creature"):
		var c := n as Creature
		if c == null or c.tamed or c.is_boss() or c.state == Creature.State.DEAD or (species != "any" and c.species_id != species) or c.species_id.begins_with("bandit"):
			continue
		if c.level > GameState.level + 8 or (_want_male >= 0 and int(c.male) != _want_male):
			continue
		var d := c.global_position.distance_to(player().global_position)
		if d < best_d:
			best = c
			best_d = d
	return best


## Look for a creature, walking about until one turns up.
func find_wild(species: String) -> Creature:
	for i in 4:
		var c := nearest_wild(species)
		if c or expired() or player() == null:
			return c
		var base := GameData.district_center(guild_index, rng.randf_range(150.0, 600.0))
		var here := player().global_position
		var to := (base - here) * Vector3(1, 0, 1)
		var at := here + to.normalized() * minf(220.0, to.length()) + Vector3(rng.randf_range(-60, 60), 0, rng.randf_range(-60, 60))
		await go(ground(at.x, at.z), 8.0, 80.0)
	return nearest_wild(species)


func slay(species: String) -> bool:
	var c := await find_wild(species)
	if c == null:
		return false
	var id := c.species_id
	await _best_weapon()
	await go(c.global_position, 6.0, 30.0)
	if not is_instance_valid(c):
		return false
	var dead := func(): return not is_instance_valid(c) or c.state == Creature.State.DEAD
	if not await fight(c, dead, 40.0):
		return false
	await secs(3.0)
	if is_instance_valid(c) and c.state == Creature.State.DEAD:
		# The corpse can be harvested for meat and hide.
		for i in 6:
			if not is_instance_valid(c) or expired():
				break
			face(c.global_position, -0.4)
			await tap("attack")
			await secs(0.6)
		await secs(20.0)
		if is_instance_valid(c):
			bug("low", "A dead creature stays in the world long after it died", id, "corpse|" + id)
	return true


func do_hunt() -> void:
	for i in 3:
		if expired() or not await slay("any"):
			return


# ------------------------------------------------------------------ building

## A flat, dry, open spot near where we are.
func base_spot() -> Vector3:
	var mine := GameState.structures.filter(func(s): return is_instance_valid(s) and s.piece_id == "foundation" and flat_dist(s.global_position, player().global_position) < 250.0)
	if not mine.is_empty():
		return mine[0].global_position
	var c := player().global_position
	for k in 60:
		var p := c + Vector3(rng.randf_range(-90, 90), 0, rng.randf_range(-90, 90))
		var hs := [GameData.height(p.x - 4, p.z - 4), GameData.height(p.x + 4, p.z + 4), GameData.height(p.x - 4, p.z + 4), GameData.height(p.x + 4, p.z - 4)]
		if hs.max() - hs.min() < 0.8 and GameData.fluid_at(p.x, p.z).is_empty():
			return ground(p.x, p.z)
	return ground(c.x, c.z)


func _select_piece(piece_id: String, tier: String) -> bool:
	var b: Node = player().builder
	if not b.active:
		await tap("build_mode")
	if not b.active:
		if not player().in_room:
			bug("high", "B does not open build mode", "", "buildmode")
		return false
	for i in b.piece_ids.size() + 1:
		if b.piece_ids[b.piece_i] == piece_id:
			break
		await tap("build_next")
	for i in b.tier_ids.size() + 1:
		if b.tier() == tier:
			break
		await tap("build_tier")
	return b.piece_ids[b.piece_i] == piece_id and b.tier() == tier


func build(piece_id: String, tier: String) -> bool:
	var done := await _place_piece(piece_id, tier)
	if player() != null and player().builder.active:
		await tap("build_mode")
		if player().builder.active:
			bug("medium", "B does not close build mode", "", "buildmode-off")
	return done


func _place_piece(piece_id: String, tier: String) -> bool:
	if player() == null or player().in_room:
		return false
	var b: Node = player().builder
	var def: Dictionary = GameData.building["pieces"].get(piece_id, {})
	if def.is_empty():
		bug("medium", "Asked to build a piece that does not exist: " + piece_id)
		return false
	if GameState.level < int(GameData.building["tiers"][tier].get("unlock_level", 1)):
		return false
	var cost: Dictionary = b.cost_for(piece_id, tier)
	for k: String in cost:
		if GameState.count(k) < int(cost[k]) and not await obtain(k, int(cost[k])):
			return false
	var needs_found := piece_id in ["wall", "doorway", "pillar", "ceiling", "door"]
	var founds := GameState.structures.filter(func(s): return is_instance_valid(s) and s.piece_id == "foundation" and flat_dist(s.global_position, player().global_position) < 80.0)
	if needs_found and founds.is_empty():
		if not await build("foundation", tier):
			return false
		founds = GameState.structures.filter(func(s): return is_instance_valid(s) and s.piece_id == "foundation" and flat_dist(s.global_position, player().global_position) < 80.0)
	if piece_id == "door" and not await build("doorway", tier):
		return false
	var spot := base_spot()
	for attempt in 20:
		if expired() or not GameState.has_all(cost):
			return false
		var aim: Vector3
		if needs_found:
			var f: Node3D = founds[attempt % founds.size()]
			if flat_dist(f.global_position, player().global_position) > 8.0:
				await go(f.global_position + Vector3(6, 0, 0), 2.0, 30.0)
			aim = f.global_position + Vector3.UP * 0.3
		else:
			if flat_dist(spot, player().global_position) > 14.0 or attempt % 8 == 0:
				await go(spot + Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-6, 6)), 3.0, 30.0)
			var a := (attempt % 8) * TAU / 8.0
			aim = player().global_position + Vector3(sin(a), 0, cos(a)) * (5.0 + attempt % 3 * 2.5)
			aim.y = GameData.height(aim.x, aim.z)
		if not await _select_piece(piece_id, tier):
			return false
		var eye := player().global_position + Vector3.UP * 1.6
		var flat := Vector2(aim.x - eye.x, aim.z - eye.z).length()
		face(aim, clampf(atan2(aim.y - eye.y, flat), -1.2, 0.3))
		await frames(4)
		if not b._valid:
			await tap("build_rotate")
			continue
		var before := GameState.structures.size()
		await tap("attack")
		await frames(8)
		if GameState.structures.size() > before:
			say("Built a %s." % def["name"], "tip", {"built": piece_id})
			return true
		if b._valid:
			bug("medium", "Green build ghost but clicking places nothing", piece_id, "ghost|" + piece_id)
	say("I found nowhere to put a %s around here." % def["name"], "warn", {"noplace": piece_id})
	return false


func do_build() -> void:
	var pieces: Array = ["foundation", "foundation", "wall", "doorway", "campfire", "forge", "door", "ceiling", "pillar", "ward_stone"]
	pieces = pieces.filter(func(x): return GameData.building["pieces"].has(x))
	for i in 3:
		if expired():
			return
		await defend()
		var piece: String = pieces[rng.randi() % pieces.size()]
		var before := GameState.structures.size()
		if not GameState.structures.any(func(s): return is_instance_valid(s) and s.piece_id == "foundation"):
			piece = "foundation"
		await build(piece, "thatch")


# ------------------------------------------------------------------ taming and tames

func _can_club(id: String, lvl: int) -> bool:
	var probe := Creature.new()
	probe.setup(id, lvl)
	var club: Dictionary = GameData.items["wooden_club"]
	var dmg := float(club.get("damage", 5)) * GameState.walker_bonus("damage") * (1.0 + GameState.level * 0.02)
	var torp := float(club.get("torpor", 0))
	var ok := torp > 0.0 and ceilf(probe.max_torpor / torp) < ceilf(probe.max_hp / dmg)
	probe.free()
	return ok


func tame(species: String) -> Creature:
	if GameState.count("wooden_club") <= 0 and not await craft("wooden_club"):
		return null
	var c: Creature = null
	for i in 3:
		c = await find_wild(species)
		if c == null or expired():
			return null
		if _can_club(c.species_id, c.level) and (species != "any" or c.def.get("temperament", "") != "aggressive"):
			break
		if species != "any":
			break
		c = null
	if c == null:
		return null
	var id := c.species_id
	var food: String = c.def.get("favorite_food", "berries")
	if not GameData.items.has(food):
		bug("medium", "A creature's favourite food is not an item: %s" % food, id, "favfood|" + id)
		food = "berries"
	if c.best_food() == "":
		await gather("berries", 20, 90.0)
		if not is_instance_valid(c):
			return null
	if not await equip("wooden_club"):
		return null
	await go(c.global_position, 5.0, 40.0)
	if not is_instance_valid(c):
		return null
	var out := func(): return not is_instance_valid(c) or c.state == Creature.State.UNCONSCIOUS or c.state == Creature.State.DEAD
	await fight(c, out, 40.0)
	if not is_instance_valid(c) or c.state != Creature.State.UNCONSCIOUS:
		say("A %s got away or died before the club put it out." % GameData.species.get(id, {}).get("name", id), "warn", {"fragile": id})
		return null
	var feeds := 0
	while is_instance_valid(c) and not c.tamed and feeds < 40 and not expired() and c.state == Creature.State.UNCONSCIOUS:
		if c.best_food() == "":
			say("Ran out of food while taming.", "warn")
			return null
		if player().interact_target() != c and not await approach(c, 1.8 + float(c.def.get("size", 1.0))):
			if is_instance_valid(c) and c.state == Creature.State.UNCONSCIOUS and flat_dist(c.global_position, player().global_position) < 6.0:
				bug("medium", "Cannot target an unconscious creature to feed it", "%s; E would act on %s" % [id, player().interact_target()], "feedtarget")
			return null
		var t0: float = c.taming
		var f: String = c.best_food()
		await tap("interact")
		await frames(10)
		feeds += 1
		if is_instance_valid(c) and not c.tamed and c.state == Creature.State.UNCONSCIOUS and c.taming <= t0 and not GameData.items[f].has("torpor"):
			bug("medium", "Feeding an unconscious creature does not raise taming", "%s fed %s" % [id, f], "nofeed|" + f)
			return null
		await secs(1.0)
	if not is_instance_valid(c) or not c.tamed:
		return null
	if not GameState.tames.has(c):
		bug("high", "A tamed creature is not added to your tames", id, "tamelist")
	say("Tamed a %s (level %d)." % [c.def.get("name", id), c.level], "tip", {"species": id, "food": food})
	return c


func do_tame() -> void:
	await tame("any")


func do_pets() -> void:
	var mine := GameState.tames.filter(func(t): return is_instance_valid(t))
	if mine.is_empty():
		return
	mine.sort_custom(func(a, b): return a.global_position.distance_to(player().global_position) < b.global_position.distance_to(player().global_position))
	var t: Creature = mine[0]
	if flat_dist(t.global_position, player().global_position) > 800.0:
		return
	await go(t.global_position, 3.0, 40.0)
	if not is_instance_valid(t):
		return
	if player()._nearest_tame(15.0) == t:
		var was: int = t.state
		await tap("tame_follow")
		await frames(10)
		if is_instance_valid(t) and t.state == was and was in [Creature.State.FOLLOW, Creature.State.STAY]:
			bug("medium", "The follow / stay key does not change a tame's order", t.species_id, "followkey")
		await tap("tame_follow")
		await tap("creature_ability")
		await tap("tame_load")
		await tap("tame_unload")
		await tap("tame_breed")
	if is_instance_valid(t) and t.def.get("rideable", false) and t.maturity >= 1.0 and await approach(t, 1.5 + float(t.def.get("size", 1.0))):
		await tap("interact")
		await frames(20)
		if player().riding == null:
			if player().interact_prompt().begins_with("Ride"):
				bug("medium", "E on a rideable tame does not mount it", t.species_id, "mount")
		else:
			var from := player().global_position
			var a := rng.randf() * TAU
			await go(ground(from.x + sin(a) * 90.0, from.z + cos(a) * 90.0), 6.0, 30.0)
			await tap("creature_ability")
			if player().riding:
				await tap("interact")
				await frames(20)
				if player().riding != null:
					bug("high", "Cannot dismount with E", "", "dismount")
					player().dismount()


# ------------------------------------------------------------------ people

func _people() -> Array:
	var here := player().global_position
	var out := get_tree().get_nodes_in_group("townsperson").filter(func(n):
		return n.is_visible_in_tree() and str(n.interact_label()) != "" and n.global_position.distance_to(here) < 250.0 and frame - int(_talked.get(str(n.info.get("id", "")), -100000)) > TPS * 600)
	out.sort_custom(func(a, b): return a.global_position.distance_to(here) < b.global_position.distance_to(here))
	return out


## Press whatever the conversation offers (favours asked, answers), then leave.
func answer() -> void:
	var h := hud()
	for i in 4:
		var offers := buttons(h.panel).filter(func(b): return b.text != "Close" and not b.disabled)
		if offers.is_empty():
			break
		var text: String = offers[0].text
		await press_button(offers[0])
		await frames(8)
		if text == "I'll do it":
			say("Took on a favour: %s." % str(GameState.side_track).capitalize(), "tip", {"side": str(GameState.side_track)})


func talk_with(n: Node3D) -> bool:
	var id := str(n.info.get("id", ""))
	_talked[id] = frame
	if not await approach(n, 2.0):
		return false
	if not is_instance_valid(n) or player().interact_target() != n:
		return false
	await tap("interact")
	await frames(12)
	if not hud().panel.visible:
		bug("high", "Pressing E on a townsperson opens nothing", "%s; build mode %s, riding %s, health %d, prompt '%s'" % [id, player().builder.active, player().riding != null, int(GameState.health), player().interact_prompt()], "talk-dead")
		return false
	await answer()
	await tap("pause")
	if hud().panel.visible:
		bug("medium", "Esc does not close a conversation", "", "talk-esc")
		hud().close_panel()
	if hud().paused():
		hud().resume()
	return true


## The road actually left to walk: from here, or from the plaza by waystone.
func _road_left(at: Vector2) -> float:
	var here := Vector2(player().global_position.x, player().global_position.z)
	var walk := at.distance_to(here)
	for w: Dictionary in GameData.waystone_sites():
		if w["id"] != "plaza" and GameState.waystones_known.has(w["id"]):
			walk = minf(walk, at.distance_to(Vector2(w["pos"].x, w["pos"].z)) + here.distance_to(Vector2(0, 64)))
	return walk


## With nothing promised to anyone, serve whichever guild is easiest to reach.
func _nearest_guild() -> int:
	var best := guild_index
	var least := _road_left(GameData.town_centres[guild_index])
	for i in GameData.DISTRICT_COUNT:
		var d := _road_left(GameData.town_centres[i])
		if d < least - 300.0 and not GameState.available_quests(GameData.guilds[i]["id"]).is_empty():
			best = i
			least = d
	return best


func _go_to_town() -> void:
	var towns: Array = main.town_life.towns
	if towns.is_empty():
		return
	var here := Vector2(player().global_position.x, player().global_position.z)
	var best := []
	for t: Dictionary in towns:
		for key in t["places"]:
			var at := Vector2(t["places"][key]["x"], t["places"][key]["z"])
			best.append([_road_left(at), at])
			break
	best.sort_custom(func(a, b): return a[0] < b[0])
	var pick: Array = best[0] if best[0][0] > 150.0 or best.size() < 2 else best[rng.randi_range(0, 1)]
	print("[town] %s heads for a town %.0f m away at %s" % [bot_name, pick[0], pick[1].round()])
	await go(ground(pick[1].x, pick[1].y), 12.0, 200.0)
	await secs(3.0)


func do_talk() -> void:
	var talked := 0
	for i in 10:
		if expired() or talked >= 6:
			return
		var around := _people()
		if around.is_empty():
			await _go_to_town()
			around = _people()
			if around.is_empty() and not expired():
				await _go_to_town()      # fell on the way: ride as far as we got and try again
				around = _people()
			print("[town] %s sees %d resident(s), %d in the group, town_life has %d" % [bot_name, around.size(), get_tree().get_nodes_in_group("townsperson").size(), main.town_life.people.size()])
			if around.is_empty():
				return
		if await talk_with(around[0]):
			talked += 1


func do_side() -> void:
	var sq: Node = get_tree().get_first_node_in_group("side_quests")
	if sq == null or GameState.side.is_empty():
		return
	var id: String = str(GameState.side_track) if GameState.side.has(GameState.side_track) else str(GameState.side.keys()[0])
	for turn in 6:
		if expired() or not GameState.side.has(id):
			break
		var targets: Array = sq.step(id)["targets"]
		var i := -1
		for k in targets.size():
			if not sq.got(id, k):
				i = k
				break
		if i < 0:
			return
		var t: Dictionary = sq.target(id, i)
		if t.has("kind"):
			return
		if not sq.is_open(t):
			await secs(30.0)
			return
		var progress := "%s:%d:%d" % [id, int(GameState.side[id]["step"]), sq.have(id)]
		for it: String in t.get("items", {}):
			if not await obtain(it, int(t["items"][it])):
				return
		var at: Vector3 = sq.where(t)
		if flat_dist(at, player().global_position) > 2500.0:
			return
		await go(at, 3.0, 300.0)
		if t.has("who"):
			await secs(2.0)
			var found: Node3D = null
			for n in get_tree().get_nodes_in_group("townsperson"):
				if str(n.info.get("id", "")) == str(t["who"]):
					found = n
			if found and found.is_visible_in_tree():
				await talk_with(found)
		else:
			await secs(8.0)
			if hud().panel.visible:
				await answer()
				await close_everything()
		if GameState.side_done.has(id):
			say("Finished a favour: %s." % str(sq.quests[id]["title"]), "tip", {"side_done": id})
		elif GameState.side.has(id) and "%s:%d:%d" % [id, int(GameState.side[id]["step"]), sq.have(id)] == progress:
			say("The favour '%s' did not move on where the journal pointed me." % str(sq.quests[id]["title"]), "warn", {"sidestuck": id})
			return


# ------------------------------------------------------------------ guild quests

func _envoy() -> Node3D:
	return main.npcs[guild_index]


func talk_to_envoy() -> bool:
	var npc: Node3D = _envoy()
	var h := hud()
	if h.panel.visible:
		h.close_panel()
	for tries in 2:
		if expired():
			return false
		var targets: Array = [npc, npc.post] if npc.out_now else [npc.post, npc]
		for t: Node3D in targets:
			if t == null or not is_instance_valid(t) or (t.has_method("interact_label") and t.interact_label() == ""):
				continue
			if flat_dist(player().global_position, t.global_position) > 6.0:
				await go(t.global_position, 4.0, 400.0)
			if not is_instance_valid(t) or flat_dist(player().global_position, t.global_position) > 60.0:
				continue
			if await approach(t):
				await tap("interact")
				await frames(12)
				if h.panel.visible:
					return true
				bug("high", "Pressing E on a guild envoy or their board opens nothing", "%s" % GameData.guilds[guild_index]["npc"], "envoy-dead")
			elif is_instance_valid(t) and flat_dist(player().global_position, t.global_position) < 5.0 and t.interact_label() != "":
				bug("medium", "Stood beside a guild envoy or their board but E will not act on it",
					"E would act on %s" % player().interact_target(), "envoy-target")
		await secs(5.0)
	say("I could not get to the envoy of %s." % GameData.guilds[guild_index]["name"], "warn", {"noenvoy": guild_index})
	return false


func _visit_envoy() -> void:
	if not await talk_to_envoy():
		return
	var h := hud()
	for i in 20:                                   # hand in what is ready
		var turn := find_button(h.panel, "Turn in")
		if turn == null:
			break
		var label := turn.text
		var before := GameState.done_quests.size()
		await press_button(turn)
		await frames(6)
		if GameState.done_quests.size() == before:
			bug("high", "'Turn in' button does nothing", label, "turnin-dead")
			break
		say("Handed in '%s'." % label.trim_prefix("Turn in: "), "tip", {"quest_done": label})
	for i in 12:
		var before := GameState.active_quests.size()
		if not await click(h.panel, "Accept"):
			break
		await frames(6)
		if GameState.active_quests.size() <= before:
			bug("high", "'Accept' button does nothing", "", "accept-dead")
			break
	await tap("pause")
	if h.panel.visible:
		h.close_panel()
	if h.paused():
		h.resume()


func do_quests() -> void:
	if GameState.active_quests.is_empty():
		guild_index = _nearest_guild()
	var gid: String = GameData.guilds[guild_index]["id"]
	var mine := func(): return GameState.active_quests.keys().filter(func(k): return GameState.active_quests[k]["guild"] == gid)
	if mine.call().is_empty() or mine.call().any(func(k): return GameState.quest_ready(k)):
		await _visit_envoy()
	var keys: Array = mine.call()
	if keys.is_empty():
		if GameState.available_quests(gid).is_empty() and not GameState.done_quests.is_empty():
			guild_index = (guild_index + 1) % GameData.DISTRICT_COUNT
			say("That guild has nothing left for me; off to %s." % GameData.guilds[guild_index]["name"], "tip", {"guild": guild_index})
		return
	keys.shuffle()
	for key: String in keys:
		if expired():
			break
		if not GameState.active_quests.has(key) or GameState.quest_ready(key):
			continue
		var q := GameState.quest_def(GameState.active_quests[key]["id"])
		var before := GameState.quest_progress(key)
		var did := await solve(q, key)
		if GameState.active_quests.has(key) and did and GameState.quest_progress(key) == before and not GameState.quest_ready(key):
			bug("medium", "Quest does not progress although its deed was done", "%s (%s %s), progress %d/%d" % [q["title"], q["kind"], q["target"], before, int(q["count"])], "quest|" + str(q["id"]))
	if mine.call().any(func(k): return GameState.quest_ready(k)):
		await _visit_envoy()


## Do (some of) what the quest asks. True only if the deed was really done.
func solve(q: Dictionary, key: String) -> bool:
	var target: String = q["target"]
	var left := int(q["count"]) - GameState.quest_progress(key)
	if left <= 0:
		return false
	match str(q["kind"]):
		"collect":
			var before := GameState.quest_progress(key)
			await gather(target, GameState.count(target) + left, 180.0)
			return GameState.quest_progress(key) > before
		"build":
			return await build(target, "thatch")
		"tame":
			return await tame(target) != null
		"slay":
			var c := await find_wild(target)
			if c == null:
				return false
			await _best_weapon()
			var dead := func(): return not is_instance_valid(c) or c.state == Creature.State.DEAD
			await go(c.global_position, 6.0, 30.0)
			return is_instance_valid(c) and await fight(c, dead, 40.0) and is_instance_valid(c) and c.state == Creature.State.DEAD
		"craft":
			return await craft(target)
		"channel":
			return await channel(target)
		"remember":
			return await remember(1)
		"summon":
			return await call_spirit()
		"ward":
			return await charge_ward()
		"defend":
			if main.citizens.incursion.is_empty():
				return false
			for c in main.citizens.incursion.duplicate():
				if is_instance_valid(c) and not expired():
					await go(c.global_position, 8.0, 60.0)
					await fight(c, func(): return not is_instance_valid(c) or c.state == Creature.State.DEAD, 30.0)
			return false
		"breed":
			return false
		_:
			bug("medium", "A quest has a kind nothing handles", "%s: %s" % [q["title"], q["kind"]], "questkind|" + str(q["kind"]))
			return false


func channel(element: String) -> bool:
	var springs: Array = main.ley_springs.filter(func(s): return (element == "any" or s.element == element) and s.charge >= 1.0)
	if springs.is_empty():
		return false
	springs.sort_custom(func(a, b): return a.global_position.distance_to(player().global_position) < b.global_position.distance_to(player().global_position))
	var s: Node3D = springs[0]
	await go(s.global_position, 4.0, 300.0)
	if await approach(s, 3.5):
		var uses: int = s.uses
		await tap("interact")
		await frames(10)
		if s.uses == uses:
			bug("medium", "Pressing E on a charged ley spring does nothing", "", "spring-dead")
		return s.uses > uses
	return false


func remember(_n: int) -> bool:
	var list: Array = main.ruins.filter(func(r): return not r.read)
	if list.is_empty():
		return false
	list.sort_custom(func(a, b): return a.global_position.distance_to(player().global_position) < b.global_position.distance_to(player().global_position))
	var r: Node3D = list[0]
	await go(r.global_position, 4.0, 300.0)
	if await approach(r, 3.0):
		var before := GameState.lore_read.size()
		await tap("interact")
		await frames(10)
		if GameState.lore_read.size() == before:
			bug("medium", "Touching a memory stone gives no memory", "ruin at %s" % r.global_position, "ruin-e")
		return GameState.lore_read.size() > before
	return false


func call_spirit() -> bool:
	var Summoning := preload("res://scripts/magic/summoning.gd")
	if Summoning.active_spirit(get_tree()):
		return false
	if GameState.mana < GameData.mana_cost("summon"):
		await secs(30.0)
		if GameState.mana < GameData.mana_cost("summon"):
			return false
	await tap("summon")
	await frames(30)
	var ok: bool = Summoning.active_spirit(get_tree()) != null
	if not ok and not player().in_room and player().riding == null:
		bug("medium", "Z with enough mana summons nothing", "at %s" % player().global_position, "nosummon")
	return ok


func charge_ward() -> bool:
	if not await build("ward_stone", "thatch"):
		return false
	var wards := get_tree().get_nodes_in_group("ward_stone")
	if wards.is_empty():
		return false
	var w: Node3D = wards[-1]
	if await approach(w, 2.0):
		await tap("interact")
		await frames(10)
		return w.ward_mana > 0.0
	bug("medium", "Cannot target a Ward Stone you just placed", "E would act on %s" % player().interact_target(), "wardtarget")
	return false


# ------------------------------------------------------------------ the world

func _key_of(n: Node3D) -> String:
	return "%s|%d|%d" % [n.interact_label(), int(n.global_position.x / 4), int(n.global_position.z / 4)]


func _sights(radius: float) -> Array:
	var here := player().global_position
	var out := get_tree().get_nodes_in_group("interactable").filter(func(n):
		if n.is_in_group("townsperson") or not n.has_method("interact_label") or not (n as Node3D).is_visible_in_tree():
			return false
		var label := str(n.interact_label())
		return label != "" and not label.begins_with("Travel") and n.global_position.distance_to(here) < radius and not _used.has(_key_of(n)))
	out.sort_custom(func(a, b): return a.global_position.distance_to(here) < b.global_position.distance_to(here))
	return out


func leave_indoors() -> void:
	for tries in 4:
		var p := player()
		if p == null or (not p.in_room and not p.in_undercroft):
			return
		var exits := get_tree().get_nodes_in_group("interactable").filter(func(n):
			var l := str(n.interact_label()).to_lower() if n.has_method("interact_label") else ""
			return ("leave" in l or "outside" in l or "go out" in l or "climb" in l or "way out" in l) and n.global_position.distance_to(p.global_position) < 60.0)
		if exits.is_empty():
			await secs(3.0)
			continue
		if await approach(exits[0], 1.5):
			await tap("interact")
			await secs(2.0)
			await close_everything()
	var p := player()
	if p and (p.in_room or p.in_undercroft):
		var labels := get_tree().get_nodes_in_group("interactable").filter(func(n): return n.global_position.distance_to(p.global_position) < 30.0).map(func(n): return str(n.interact_label()))
		bug("high", "Went indoors and cannot find the way out", "at %s; nearby prompts: %s" % [p.global_position, labels], "indoors")


func look_at_something(n: Node3D) -> void:
	_used[_key_of(n)] = true
	var label := str(n.interact_label())
	if not await approach(n, 2.5):
		return
	if not is_instance_valid(n) or player().interact_target() != n:
		return
	var key := _key_of(n)
	await tap("interact")
	await secs(1.5)
	_used[key] = true
	var h := hud()
	if h.panel.visible:
		await answer()
		await tap("pause")
		if h.panel.visible:
			bug("medium", "Esc does not close what '%s' opens" % label.get_slice(" ", 0), label, "esc|" + label.get_slice(" ", 0))
	await close_everything()
	if player() and (player().in_room or player().in_undercroft):
		# Look round indoors, then come back out.
		for thing in _sights(12.0).slice(0, 2):
			if str(thing.interact_label()).to_lower().contains("leave"):
				continue
			if await approach(thing, 1.5):
				_used[_key_of(thing)] = true
				await tap("interact")
				await secs(1.0)
				await close_everything()
		await leave_indoors()


func do_explore() -> void:
	await leave_indoors()
	for i in 5:
		if expired():
			return
		var sights := _sights(220.0)
		if not sights.is_empty():
			await look_at_something(sights[0])
			continue
		# Nothing new close by: head for a waystone not yet attuned, or a town.
		var here := player().global_position
		var far := GameData.waystone_sites().filter(func(w): return not GameState.waystones_known.has(w["id"]))
		far.sort_custom(func(a, b): return (a["pos"] as Vector3).distance_to(here) < (b["pos"] as Vector3).distance_to(here))
		if not far.is_empty() and rng.randf() < 0.7:
			var w: Dictionary = far[rng.randi_range(0, mini(1, far.size() - 1))]
			await go(w["pos"] + Vector3(2.5, 0, 2.5), 4.0, 400.0)
			await secs(1.0)
			if flat_dist(player().global_position, w["pos"]) < 5.0:
				if not GameState.waystones_known.has(w["id"]):
					bug("medium", "Standing at a waystone does not attune it", str(w["name"]), "attune")
				else:
					say("Attuned the waystone %s." % w["name"], "tip", {"waystone": w["id"]})
		else:
			await _go_to_town()


func do_travel() -> void:
	var here := player().global_position
	var known := GameData.waystone_sites().filter(func(w): return GameState.waystones_known.has(w["id"]))
	known.sort_custom(func(a, b): return (a["pos"] as Vector3).distance_to(here) < (b["pos"] as Vector3).distance_to(here))
	if known.size() < 2 or (known[0]["pos"] as Vector3).distance_to(here) > 1200.0:
		return
	await take_waystone(known[0], known[rng.randi_range(1, known.size() - 1)])


func do_camp() -> void:
	var camps: Node = get_tree().get_first_node_in_group("bandit_camps")
	if camps == null:
		return
	var here := player().global_position
	var sites: Array = camps.sites.filter(func(s): return str(s.get("size", "")) != "keep" and (str(s.get("size", "")) == "small" or GameState.level >= 14) and GameState.bandit_camp_state(s["id"]) != "looted" and (s["pos"] as Vector3).distance_to(here) < 2500.0)
	if sites.is_empty():
		return
	sites.sort_custom(func(a, b): return (a["pos"] as Vector3).distance_to(here) < (b["pos"] as Vector3).distance_to(here))
	var s: Dictionary = sites[0]
	await _best_weapon()
	await go(s["pos"], 14.0, 400.0)
	await secs(3.0)
	while not expired() and GameState.bandit_camp_state(s["id"]) != "cleared" and player() and flat_dist(player().global_position, s["pos"]) < 80.0:
		var crew := get_tree().get_nodes_in_group("creature").filter(func(c): return c.species_id.begins_with("bandit") and c.state != Creature.State.DEAD and c.global_position.distance_to(s["pos"]) < 70.0)
		if crew.is_empty():
			break
		crew.sort_custom(func(a, b): return a.global_position.distance_to(player().global_position) < b.global_position.distance_to(player().global_position))
		var foe = crew[0]
		var died: int = clock.rec["deaths"]
		await go(foe.global_position, 5.0, 20.0)
		if is_instance_valid(foe):
			await fight(foe, func(): return not is_instance_valid(foe) or foe.state == Creature.State.DEAD, 30.0)
		if int(clock.rec["deaths"]) > died or GameState.health < GameState.max_health * 0.35:
			say("The bandits are too much for me right now.", "warn", {"campfled": s["id"]})
			_rest["camp"] = frame + TPS * 1500
			return
	await secs(3.0)
	var chests := get_tree().get_nodes_in_group("interactable").filter(func(n): return "chest" in str(n.interact_label()).to_lower() and n.global_position.distance_to(s["pos"]) < 60.0)
	if GameState.bandit_camp_state(s["id"]) == "cleared" and not chests.is_empty():
		var n: Node3D = chests[0]
		if await approach(n, 2.0):
			await tap("interact")
			await secs(2.0)
			if GameState.bandit_camp_state(s["id"]) != "looted":
				bug("medium", "The chest of a cleared bandit camp does not open", str(n.interact_label()), "campchest")
			else:
				say("Cleared a bandit camp and took its hoard.", "tip", {"camp": s["id"]})


func _sigil() -> String:
	return str(GameData.bosses[GameData.guilds[guild_index]["boss"]]["summon_item"])


func do_guardian() -> void:
	var bdef: Dictionary = GameData.bosses[GameData.guilds[guild_index]["boss"]]
	var altar: Node3D = main.altars[guild_index]
	await _best_weapon()
	await go(altar.global_position, 6.0, 500.0)
	if not await approach(altar, 4.5):
		return
	await tap("interact")
	await frames(30)
	var boss = altar.boss_alive
	if boss == null or not is_instance_valid(boss):
		bug("high", "Offering the sigil does not summon the guardian", str(bdef["name"]), "nosummonboss")
		return
	say("%s has been summoned." % bdef["name"], "tip", {"boss": bdef["name"]})
	var died: int = clock.rec["deaths"]
	while not expired() and is_instance_valid(boss) and boss.state != Creature.State.DEAD and int(clock.rec["deaths"]) == died:
		var p := player()
		await eat_if_needed()
		var d := flat_dist(p.global_position, boss.global_position)
		if d > 60.0:
			break
		face(boss.global_position, -0.15)
		if d - float(boss.def.get("size", 2.0)) * 0.6 > 2.5:
			press("move_forward")
			await frames(10)
			release_all()
			continue
		await tap("attack")
		if rng.randf() < 0.2:
			await tap(["ability_q", "ability_f", "dodge", "spell_1"][rng.randi() % 4])
		await secs(0.4)
	if not is_instance_valid(boss) or boss.state == Creature.State.DEAD:
		await secs(4.0)
		say("%s is down." % bdef["name"], "tip", {"bossdown": bdef["name"]})
		if not GameState.bosses_defeated.has(GameData.guilds[guild_index]["boss"]):
			bug("high", "Killing a guardian is not recorded as a win", str(bdef["name"]), "bosswin")
	else:
		say("%s beat me." % bdef["name"], "warn", {"bosslost": bdef["name"]})
		_rest["guardian"] = frame + TPS * 1800


# ------------------------------------------------------------------ magic and menus

func do_magic() -> void:
	await learn_something("spellbook")
	for i in 14:
		if expired():
			return
		var key: String = ["spell_1", "spell_2", "spell_3", "spell_4", "ability_q", "ability_f", "guild_spell", "summon", "artifact_cycle", "spell_cycle"][rng.randi() % 10]
		face(player().global_position + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * 10.0, rng.randf_range(-0.5, 0.1))
		await tap(key)
		await secs(rng.randf_range(0.5, 2.5))
	press("spell_wheel")
	await secs(0.6)
	release("spell_wheel")


func _snapshot() -> Dictionary:
	return {"level": GameState.level, "inventory": GameState.inventory.duplicate(),
		"tames": GameState.tames.filter(func(t): return is_instance_valid(t)).size(),
		"structures": GameState.structures.filter(func(s): return is_instance_valid(s)).size(),
		"quests": GameState.done_quests.size(), "waystones": GameState.waystones_known.size(), "engrams": GameState.known.size()}


func do_menus() -> void:
	var pick := rng.randi_range(0, 5)
	var h := hud()
	match pick:
		0:
			await tap("world_map")
			await secs(2.0)
			await tap("world_map")
		1:
			await tap("quest_log")
			await secs(1.0)
			await _close_menu()
		2:
			for a: String in ["craft_menu", "inventory", "spellbook", "engrams"]:
				if await _open_menu(a):
					await secs(0.5)
					await _close_menu()
		3:
			await tap("settings_menu")
			await secs(1.0)
			await tap("settings_menu")
		4:
			await tap("pause")
			await frames(10)
			if not h.paused():
				bug("medium", "Esc in the open world does not pause", "", "nopause")
			else:
				await click(h.pause_menu, "Save to slot")
				await frames(10)
				await click(h.pause_menu, "Back")
				await frames(10)
				await click(h.pause_menu, "Resume")
		5:
			await save_quit_continue()


func save_quit_continue() -> void:
	var p := player()
	if p.riding:
		p.dismount()
	if main.combat_intensity() > 0.0 or p.in_room:
		return
	await tap("save")
	await frames(10)
	var before := _snapshot()
	var id := main.get_instance_id()
	await tap("pause")
	await frames(10)
	if not await click(hud().pause_menu, "Quit to title"):
		return
	if not await wait_until(func(): return is_instance_valid(main) and main.get_instance_id() != id and main.get("hud") != null and main.hud.title_screen != null, 60.0):
		bug("high", "Quit to title does not return to the title screen", "", "quit-title")
		return
	resume = true
	if not await enter_game():
		bug("high", "Cannot continue after quitting to the title", "", "continue")
		return
	var after := _snapshot()
	for key in before:
		if key == "inventory":
			var lost := []
			for item in before[key]:
				if int(after[key].get(item, 0)) < int(before[key][item]):
					lost.append("%s %d -> %d" % [item, before[key][item], after[key].get(item, 0)])
			if not lost.is_empty():
				bug("high", "Items are lost after save, quit and Continue", str(lost), "lost|inventory")
		elif int(after[key]) < int(before[key]):
			bug("high", "Progress is lost after save, quit and Continue: " + str(key), "%s -> %s" % [before[key], after[key]], "lost|" + str(key))
