extends "res://tests/playtest/keeper.gd"
## Chad: the most money. Knows what shopkeepers pay, gathers and makes what
## brings most for the work, carries it to town and sells it at the counter,
## and takes on paid work on the way. Keeps his books: what came from where.

const Trade := preload("res://scripts/npc/trade.gd")

var earned := {}                   # "sales" / "work" / "finds" -> tallies
var by_item := {}                  # item -> tallies it brought
var spent := 0
var best_sale := ["", 0]
var trips := 0
var _coins := -1
var _selling := false
var _shut: Dictionary = {}         # keeper -> frame before which he is not tried again
var _drained: Dictionary = {}      # keeper -> game day his purse was empty


func _ok(a: String) -> bool:
	return _last != a and frame >= int(_rest.get(a, 0))


## Every tally that comes in or goes out is written down.
func _physics_process(dt: float) -> void:
	super._physics_process(dt)
	if player() == null or main.hud.title_screen != null:
		_coins = -1
		return
	if _coins < 0:
		_coins = GameState.coins
	var d: int = GameState.coins - _coins
	_coins = GameState.coins
	if d < 0:
		spent -= d
	elif d > 0:
		var how := "sales" if _selling else ("work" if goal_name in ["quests", "side", "sigil"] else "finds")
		earned[how] = int(earned.get(how, 0)) + d


# ------------------------------------------------------------------ what is worth carrying

## What the pack would bring, item by item, at the best counter there is.
func _pack_worth() -> float:
	var sum := 0.0
	for id: String in GameState.inventory:
		if _keep(id) or GameState.count(id) < 1:
			continue
		sum += Trade.worth(id) * 0.5 * GameState.count(id)
	return sum


## Not for sale: what he wears, his best weapon and tools, and something to eat.
func _keep(id: String) -> bool:
	if GameData.items.get(id, {}).get("type", "") in ["key", "trophy", "book"] or id.contains("sigil"):
		return true
	if GameState.is_gear(id):
		return GameState.worn(GameState.slot_of(id)) == id or id == GameState.equipped or id in ["stone_pick", "stone_hatchet"] or id == _best_blade()
	return id == "cooked_meat"


func _best_blade() -> String:
	var best := ""
	for id: String in player().tools_owned() if player() else []:
		if best == "" or _score(id) > _score(best):
			best = id
	return best


## What to spend the next while on: [tallies for the work of one, item, how].
## The work is counted in things to gather.
func _best_deal() -> Array:
	var best := [0.0, "", "gather"]
	for id: String in ["aether_shard", "metal_ore", "spores", "glowdust", "thorn", "flint", "mushroom"]:
		if frame < int(_gave_up.get("get_" + id, 0)):
			continue
		var each: float = Trade.plain_worth(id) * 0.5 / (4.0 if id in ["aether_shard", "glowdust", "thorn"] else 1.0)
		if each > best[0]:
			best = [each, id, "gather"]
	for r: Dictionary in GameData.recipes:
		var id := str(r["out"])
		if int(r.get("level", 1)) > GameState.level or GameState.bosses_beaten() < int(r.get("bosses", 0)) or frame < int(_gave_up.get("make_" + id, 0)):
			continue
		if not GameState.knows(id) and GameState.engram_block(id) != "":
			continue
		var work := 3.0
		for k: String in r["needs"]:
			work += float(r["needs"][k]) * (0.5 if k in ["thatch", "fiber", "wood"] else 1.0)
			if not k in GATHERABLE:
				work = 1.0e9
		var each: float = Trade.plain_worth(id) * 0.5 * float(r.get("count", 1)) / work
		if each > best[0]:
			best = [each, id, "make"]
	return best


# ------------------------------------------------------------------ choosing

## Plans that turn cheap things into dear ones.
func wishes() -> Array:
	var out: Array = ["wooden_club"]
	var by: Array = []
	for r: Dictionary in GameData.recipes:
		var id := str(r["out"])
		if int(r.get("level", 1)) <= GameState.level + 2 and not r.has("rep") and int(r.get("bosses", 0)) == 0 and not GameState.knows(id) \
			and (r["needs"] as Dictionary).keys().all(func(k: String) -> bool: return k in GATHERABLE):
			by.append([Trade.plain_worth(id) * float(r.get("count", 1)), id])
	by.sort_custom(func(x: Array, y: Array) -> bool: return x[0] > y[0])
	return out + by.slice(0, 2).map(func(x: Array) -> String: return x[1])


## How far the nearest town is, by foot or waystone.
func _to_market() -> float:
	var best := INF
	for c: Vector2 in GameData.town_centres:
		best = minf(best, _road_left(c))
	return best


func choose() -> String:
	if player() == null:
		return "explore"
	if lacks_tools() and _last != "ready":
		return "ready"
	# A pack worth the walk: little when the market is round the corner, more from afar.
	if _ok("sell") and _pack_worth() > clampf(_to_market() * 0.06, 25.0, 140.0) and not _counters().is_empty():
		return "sell"
	if _to_market() < 700.0 and _ok("quests") and rng.randf() < 0.5:
		return "quests"
	if _ok("goods"):
		return "goods"
	if GameState.active_quests.is_empty() == false and _ok("quests"):
		return "quests"
	return super.choose()


func goal_choice() -> String:
	return ""


## Get or make whatever pays best now.
func do_goods() -> void:
	var deal := _best_deal()
	var id := str(deal[1])
	if id == "":
		return
	if deal[2] == "gather":
		var had := GameState.count(id)
		await gather(id, had + 40, 300.0)
		if GameState.count(id) == had:
			_gave_up["get_" + id] = frame + 1200 * TPS
		return
	var made := 0
	for i in 5:
		await defend()
		if expired() or GameState.carry_weight() > GameState.max_carry() * 0.85 or not await craft(id):
			break
		made += 1
	if made == 0:
		_gave_up["make_" + id] = frame + 1200 * TPS
	else:
		say("Made %d x %s to sell. A shop should pay about %d tallies apiece." % [made, GameData.item_name(id), int(Trade.plain_worth(id) * 0.5)], "tip", {"made": id})


# ------------------------------------------------------------------ selling

func _guild_i(gid: String) -> int:
	for i in GameData.guilds.size():
		if GameData.guilds[i]["id"] == gid:
			return i
	return 0


## Counters worth a walk, best first: [score, keeper].
func _counters() -> Array:
	var out: Array = []
	for who: String in Trade.cfg()["keepers"]:
		var shop := Trade.shop_of(who)
		if frame < int(_shut.get(who, 0)) or int(_drained.get(who, -1)) == Trade.today():
			continue
		var sum := 0.0
		for id: String in GameState.inventory:
			if not _keep(id):
				sum += Trade.offer(shop, id) * GameState.count(id)
		sum = minf(sum, float(Trade.kind(shop)["purse"]))
		if sum < 5.0:
			continue
		var way := _road_left(GameData.town_centres[_guild_i(shop["town"])])
		out.append([sum / (400.0 + way), who])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	return out


func do_sell() -> void:
	var before := GameState.coins
	var list := _counters()
	if list.is_empty():
		return
	var town := str(Trade.shop_of(list[0][1])["town"])
	trips += 1
	var at: Vector2 = GameData.town_centres[_guild_i(town)]
	if flat_dist(ground(at.x, at.y), player().global_position) > 260.0:
		await go(ground(at.x, at.y), 40.0, 900.0)
		await secs(3.0)
	if player() == null or flat_dist(ground(at.x, at.y), player().global_position) > 320.0:
		return
	for c: Array in _counters().filter(func(x: Array) -> bool: return str(Trade.shop_of(x[1])["town"]) == town):
		if expired():
			break
		await visit(str(c[1]))
	var got := GameState.coins - before
	if got > 0:
		say("Back from market in %s with %d tallies. I have %d now." % [GameData.guild_name(town), got, GameState.coins], "tip", {"told": "market%d" % trips})


## Find the shopkeeper wherever they are, ask to trade and sell what they take.
func visit(who: String) -> bool:
	var shop := Trade.shop_of(who)
	goal_deadline = maxi(goal_deadline, frame + 150 * TPS)
	var spot: Vector2 = main.town_life.whereabouts(who)["pos"]
	await go(ground(spot.x, spot.y), 6.0, 120.0)
	await secs(2.0)
	var man: Node3D = null
	for n in get_tree().get_nodes_in_group("townsperson"):
		if str(n.info.get("id", "")) == who and n.is_visible_in_tree():
			man = n
	if man == null or not await approach(man, 2.0) or not is_instance_valid(man) or player().interact_target() != man:
		_shut[who] = frame + 500 * TPS             # indoors, asleep or out: try again later
		return false
	await tap("interact")
	await frames(12)
	var ask := find_button(hud().panel, "Trade")
	if ask == null:
		bug("high", "A shopkeeper offers no trade", who, "notrade")
		await close_everything()
		return false
	await press_button(ask)
	await frames(8)
	var menu: Control = hud().menu
	if not menu.visible or menu.tab != "trade":
		bug("high", "Choosing Trade opens no shop", who, "shop-dead")
		await close_everything()
		return false
	_selling = true
	var made := 0
	for i in 160:
		if expired() or not menu.visible:
			break
		var goods: Array = GameState.inventory.keys().filter(func(id: String) -> bool:
			return not _keep(id) and GameState.count(id) > 0 and Trade.offer(shop, id) > 0 and Trade.offer(shop, id) <= int(Trade.shelf(who)["purse"]) and menu.cells.has("sell|" + id))
		if goods.is_empty():
			break
		goods.sort_custom(func(a: String, b: String) -> bool: return Trade.offer(shop, a) > Trade.offer(shop, b))
		var id: String = goods[0]
		var asks := Trade.offer(shop, id)
		var had := GameState.count(id)
		var coins := GameState.coins
		await press_button(menu.cells["sell|" + id])
		await frames(3)
		var got := GameState.coins - coins
		if got <= 0 or GameState.count(id) >= had:
			bug("high", "Selling at a counter takes no goods or gives no money", "%s to %s for %d; tallies %d -> %d, had %d, have %d" % [id, who, asks, coins, GameState.coins, had, GameState.count(id)], "sell-dead")
			break
		if got < asks:
			bug("medium", "A shopkeeper pays less than the price shown", "%s: shown %d, paid %d" % [id, asks, got], "sell-less")
		made += got
		var base := GameState.base_of(id)
		by_item[base] = int(by_item.get(base, 0)) + got
		if got > int(best_sale[1]):
			best_sale = [GameData.item_name(id), got]
	_selling = false
	if int(Trade.shelf(who)["purse"]) < 8:
		_drained[who] = Trade.today()
	if made > 0:
		say("%s of %s paid me %d tallies%s." % [main.town_life.whereabouts(who)["name"], shop["name"], made, ", and has nothing left today" if _drained.has(who) else ""], "tip", {"told": "sold%s%d" % [who, Trade.today()]})
	else:
		_shut[who] = frame + 900 * TPS
	await close_everything()
	return made > 0


func progress() -> Array:
	var top: Array = by_item.keys()
	top.sort_custom(func(a: String, b: String) -> bool: return by_item[a] > by_item[b])
	var from: Array = earned.keys().map(func(k: String) -> String: return "%s %d" % [k, earned[k]])
	return ["%d tallies in hand" % GameState.coins, "earned: %s" % (", ".join(from) if not from.is_empty() else "nothing yet"), "spent %d" % spent,
		"%d trips to market" % trips, "sells best: %s" % (", ".join(top.slice(0, 4).map(func(k: String) -> String: return "%s (%d)" % [GameData.item_name(k), by_item[k]])) if not top.is_empty() else "nothing yet"),
		"best single sale: %s for %d" % best_sale if int(best_sale[1]) > 0 else "no sale yet", "level %d" % GameState.level]
