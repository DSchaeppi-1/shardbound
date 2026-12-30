extends Node
## Residents' side quests (data/side_quests.json, one for each main character of
## the character map; written by the art library's export_quests.py).
##
## Somebody offers theirs once they have confided in you (ASKS_AFTER talks). A
## quest is a list of steps, a step a list of targets of which `need` (or all)
## must be met, in any order:
##   who + ask + say    talk to somebody; may take `items`, may end in `picks`
##   place + min + say  be there for so many game minutes, between `from` and `to` o'clock
##   kind + target      something done in the world, as in quests.json (boss, slay...)
## A pick made on the way changes later lines (`says`) and what people say when
## it is over (`after`). State: GameState.side / side_done / side_track (saved).

const ASKS_AFTER := 4            # conversations before somebody asks a favour
const REACH := 14.0              # m around a place that count as being there
const BLUE := Color(0.55, 0.85, 1.0)

var main: Node
var player: Node3D
var quests: Dictionary = {}      # id (= giver) -> quest
var marks: Dictionary = {}       # person id -> "!" has something to ask, "?" is waited for
var _t := 0.0
var _shown := -1


func _ready() -> void:
	name = "SideQuests"
	add_to_group("side_quests")
	for q: Dictionary in GameData._load("side_quests.json").get("quests", []):
		quests[q["id"]] = q
	Events.quest_updated.connect(refresh_marks)


# ------------------------------------------------------------------ state

func offer_of(who: String) -> Dictionary:
	if not quests.has(who) or GameState.side.has(who) or GameState.side_done.has(who):
		return {}
	return quests[who] if int(GameState.people_met.get(who, [0])[0]) >= ASKS_AFTER else {}


func accept(id: String) -> void:
	GameState.side[id] = {"step": 0, "got": {}, "n": {}, "picks": []}
	GameState.side_track = id
	Events.say("Side quest: " + str(quests[id]["title"]))
	_begin(id)
	Events.quest_updated.emit()


func step(id: String) -> Dictionary:
	return quests[id]["steps"][int(GameState.side[id]["step"])]


func got(id: String, i: int) -> bool:
	return (GameState.side[id]["got"] as Dictionary).has(str(i))


func need(id: String) -> int:
	var s := step(id)
	return int(s.get("need", (s["targets"] as Array).size()))


func have(id: String) -> int:
	return (GameState.side[id]["got"] as Dictionary).size()


## What somebody is waited for: [[quest id, target index], ...]
func asks(who: String) -> Array:
	var out: Array = []
	for id: String in GameState.side:
		var ts: Array = step(id)["targets"]
		for i in ts.size():
			if ts[i].get("who", "") == who and not got(id, i):
				out.append([id, i])
	return out


func target(id: String, i: int) -> Dictionary:
	return step(id)["targets"][i]


## Their line, as it follows from what was picked before.
func line(id: String, i: int) -> String:
	var t := target(id, i)
	for k: String in GameState.side[id]["picks"]:
		if (t.get("says", {}) as Dictionary).has(k):
			return t["says"][k]
	return t["say"]


func can_give(t: Dictionary) -> bool:
	return GameState.has_all(t.get("items", {}))


## A target met. pick = the key chosen, where there is a choice. False if the
## things asked for are not there.
func meet(id: String, i: int, pick := "") -> bool:
	var t := target(id, i)
	if got(id, i) or not can_give(t):
		return false
	for it: String in t.get("items", {}):
		GameState.remove_item(it, int(t["items"][it]))
	var st: Dictionary = GameState.side[id]
	st["got"][str(i)] = true
	if pick != "":
		st["picks"].append(pick)
	if have(id) >= need(id):
		_advance(id)
	Events.quest_updated.emit()
	return true


func _advance(id: String) -> void:
	var st: Dictionary = GameState.side[id]
	for i in (step(id)["targets"] as Array).size():      # a little thanks from every guild that helped
		var who := str(target(id, i).get("who", ""))
		if got(id, i) and who != "":
			var g := guild_of(who)
			if g != quests[id]["guild"]:
				GameState.add_rep(g, 10)
	st["step"] = int(st["step"]) + 1
	st["got"] = {}
	st["n"] = {}
	if int(st["step"]) < (quests[id]["steps"] as Array).size():
		_begin(id)
		return
	var rw: Dictionary = quests[id]["reward"]
	GameState.side_done[id] = {"picks": st["picks"], "told": []}
	GameState.side.erase(id)
	if GameState.side_track == id:
		GameState.side_track = "" if GameState.side.is_empty() else str(GameState.side.keys()[-1])
	for it: String in rw["items"]:
		if GameState.is_gear(it):
			GameState.give(it, int(rw["items"][it]))
		else:
			GameState.add_item(it, int(rw["items"][it]))
	GameState.add_rep(quests[id]["guild"], int(rw["rep"]))
	GameState.gain_xp(int(rw["xp"]))
	GameState.gain_coins(int(rw.get("coins", 15 + int(rw["xp"]) / 12)), "for your trouble")
	Events.say("Side quest complete: " + str(quests[id]["title"]))


## A guardian who fell before anybody asked counts as well.
func _begin(id: String) -> void:
	var ts: Array = step(id)["targets"]
	for i in ts.size():
		if ts[i].get("kind", "") == "boss" and GameState.bosses_defeated.has(ts[i]["target"]):
			meet(id, i)
			return


## From GameState.notify: slay, tame, boss and so on.
func on_deed(kind: String, what: String) -> void:
	for id: String in GameState.side.keys():
		var ts: Array = step(id)["targets"]
		for i in ts.size():
			if ts[i].get("kind", "") != kind or got(id, i) or not ts[i]["target"] in ["any", what]:
				continue
			var n: Dictionary = GameState.side[id]["n"]
			n[str(i)] = float(n.get(str(i), 0.0)) + 1.0
			if n[str(i)] >= float(ts[i]["count"]):
				meet(id, i)
				break
			Events.quest_updated.emit()


# ------------------------------------------------------------------ being somewhere

func _process(dt: float) -> void:
	_t += dt
	if _t < 0.25 or player == null or not is_instance_valid(player):
		return
	wait(_t * 1440.0 / float(main.DAY_LENGTH) * float(main.clock_rate()))
	_t = 0.0


## So many game minutes went by.
func wait(minutes: float) -> void:
	for id: String in GameState.side.keys():
		var ts: Array = step(id)["targets"]
		for i in ts.size():
			if not ts[i].has("place") or got(id, i) or not is_open(ts[i]) or not at_place(ts[i]):
				continue
			var n: Dictionary = GameState.side[id]["n"]
			n[str(i)] = float(n.get(str(i), 0.0)) + minutes
			if n[str(i)] >= float(ts[i]["min"]):
				if main.hud.panel.visible:       # reading something: told when they look up
					continue
				var said := str(ts[i]["say"])
				var title := str(quests[id]["title"])
				meet(id, i)
				main.hud.open_tale(title, said)
				return
			if int(n[str(i)]) != _shown:
				_shown = int(n[str(i)])
				Events.quest_updated.emit()


func at_place(t: Dictionary) -> bool:
	var w := where(t)
	return Vector2(w.x - player.global_position.x, w.z - player.global_position.z).length() < REACH


func is_open(t: Dictionary) -> bool:
	if not t.has("from"):
		return true
	var h: float = main.town_life.clock() / 60.0
	var a := float(t["from"])
	var b := float(t["to"])
	return h >= a and h < b if a < b else h >= a or h < b


# ------------------------------------------------------------------ pointing the way

func guild_of(who: String) -> String:
	for t: Dictionary in main.town_life.towns:
		for p: Dictionary in t["people"]:
			if p["id"] == who:
				return t["guild"]
	return ""


## Where a target is at this minute.
func where(t: Dictionary) -> Vector3:
	var at := Vector2.ZERO
	if t.has("who"):
		at = main.town_life.whereabouts(t["who"])["pos"]
	elif t.has("place") and t["place"] != "plaza":
		for town: Dictionary in main.town_life.towns:
			if town["guild"] == t["guild"]:
				at = Vector2(town["places"][t["place"]]["x"], town["places"][t["place"]]["z"])
	elif t.get("kind", "") == "boss":
		for a: Node3D in main.altars:
			if a.guild["boss"] == t["target"]:
				return a.global_position
	return Vector3(at.x, GameData.height(at.x, at.y), at.y)


## One line for the journal: who or where, and what to know about it.
func describe(id: String, i: int) -> String:
	var t := target(id, i)
	var out := ""
	if t.has("who"):
		var w: Dictionary = main.town_life.whereabouts(t["who"])
		out = "%s, %s: %s" % [w["name"], GameData.guild_name(guild_of(t["who"])), w["doing"]]
		for it: String in t.get("items", {}):
			out += "  (bring %d %s, you have %d)" % [int(t["items"][it]), GameData.item_name(it), GameState.count(it)]
	elif t.has("place"):
		out = "The Plaza" if t["place"] == "plaza" else "%s, %s" % [_place_name(t), GameData.guild_name(t["guild"])]
		out += hours(t)
	else:
		out = "%s: %d / %d" % [preload("res://scripts/items/sources.gd").goal(t), int(GameState.side[id]["n"].get(str(i), 0)), int(t.get("count", 1))]
	return out + ("   - done" if got(id, i) else "")


## Where a target is, in a few words, without any quest state (offers, the HUD card).
func short(t: Dictionary) -> String:
	if t.has("who"):
		return "%s (%s)" % [main.town_life.whereabouts(t["who"])["name"], GameData.guild_name(guild_of(t["who"]))]
	if t.has("place"):
		return "The Plaza" if t["place"] == "plaza" else "%s, %s%s" % [_place_name(t), GameData.guild_name(t["guild"]), hours(t)]
	return preload("res://scripts/items/sources.gd").goal(t)


## The offer, in plain words: what the first step asks, of whom, and how many steps follow.
func summary(q: Dictionary) -> String:
	var s0: Dictionary = q["steps"][0]
	var ts: Array = s0["targets"]
	var n := int(s0.get("need", ts.size()))
	var names: Array = ts.map(func(t: Dictionary) -> String: return short(t))
	var who := ", ".join(names.slice(0, 5)) + (", and others" if names.size() > 5 else "")
	var how := ("any %d of: " % n) if n < ts.size() else ""
	var more: int = (q["steps"] as Array).size() - 1
	return "First: %s - %s%s.%s" % [s0["goal"], how, who, ("" if more <= 0 else "  Then %d more step%s." % [more, "" if more == 1 else "s"])]


## The open target nearest the walker, as "Name (Guild), 140 m NE"; "" if none.
func next_hint(id: String) -> String:
	if player == null or not GameState.side.has(id):
		return ""
	var ts: Array = step(id)["targets"]
	var best := -1
	var bd := INF
	for i in ts.size():
		if got(id, i):
			continue
		var w := where(ts[i])
		var d := Vector2(w.x - player.global_position.x, w.z - player.global_position.z).length() if w != Vector3.ZERO or ts[i].has("place") else INF
		if best < 0 or d < bd:
			best = i
			bd = d
	if best < 0:
		return ""
	var t: Dictionary = ts[best]
	if bd == INF or bd < REACH:
		return "Next: " + short(t)
	var w2 := where(t)
	return "Next: %s, %d m %s" % [short(t), int(bd), heading_word(player.global_position, w2)]


## Compass word from a to b (north = -Z, as on the compass).
static func heading_word(a: Vector3, b: Vector3) -> String:
	var deg := fposmod(rad_to_deg(atan2(b.x - a.x, -(b.z - a.z))), 360.0)
	return ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][int(round(deg / 45.0)) % 8]


func hours(t: Dictionary) -> String:
	return ", between %d:00 and %d:00" % [int(t["from"]), int(t["to"])] if t.has("from") else ""


func _place_name(t: Dictionary) -> String:
	for town: Dictionary in main.town_life.towns:
		if town["guild"] == t["guild"]:
			return town["places"][t["place"]]["name"]
	return ""


## Under the goal on the HUD card: how far along, or what the wait depends on.
func progress(id: String) -> String:
	var ts: Array = step(id)["targets"]
	for i in ts.size():
		if ts[i].has("place") and not got(id, i) and at_place(ts[i]):
			if not is_open(ts[i]):
				return "This is the place" + hours(ts[i])
			return "Stay here: %d / %d minutes" % [int(GameState.side[id]["n"].get(str(i), 0)), int(ts[i]["min"])]
	return "%d / %d" % [have(id), need(id)] if need(id) > 1 else ""


## Open targets of the quest being followed: [Vector3, ...] for compass and map.
func points() -> Array:
	var id := str(GameState.side_track)
	if not GameState.side.has(id):
		return []
	var out: Array = []
	var ts: Array = step(id)["targets"]
	for i in ts.size():
		if not got(id, i) and (not ts[i].has("kind") or ts[i]["kind"] == "boss"):
			out.append(where(ts[i]))
	return out


# ------------------------------------------------------------------ over their heads, and afterward

func refresh_marks() -> void:
	marks.clear()
	for id: String in quests:
		if not offer_of(id).is_empty():
			marks[id] = "!"
	for id: String in GameState.side:
		var ts: Array = step(id)["targets"]
		for i in ts.size():
			if ts[i].has("who") and not got(id, i):
				marks[ts[i]["who"]] = "?"
	get_tree().call_group("has_side_mark", "show_side_mark")


static func mark(on: Node3D, text: String, y: float) -> void:
	var l: Label3D = on.get_node_or_null("SideMark")
	if l == null:
		if text == "":
			return
		l = Label3D.new()
		l.name = "SideMark"
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.font_size = 110
		l.pixel_size = 0.005
		l.outline_size = 16
		l.modulate = BLUE
		l.position.y = y
		on.add_child(l)
	l.text = text


## Something that came of a finished quest and that this person has not said yet.
func news(who: String) -> String:
	for id: String in GameState.side_done:
		var d: Dictionary = GameState.side_done[id]
		var i := -1
		for a: Dictionary in quests.get(id, {}).get("after", []):
			i += 1
			if a["who"] == who and (not a.has("pick") or (d["picks"] as Array).has(a["pick"])) and not (d["told"] as Array).has(float(i)):
				d["told"].append(float(i))          # float: as it comes back from a save
				return a["text"]
	return ""


## Everything of that sort they have said, for when their lines come round again.
func told(who: String) -> Array:
	var out: Array = []
	for id: String in GameState.side_done:
		for i: float in GameState.side_done[id]["told"]:
			var a: Dictionary = quests[id]["after"][int(i)] if quests.has(id) else {}
			if a.get("who", "") == who:
				out.append(a["text"])
	return out
