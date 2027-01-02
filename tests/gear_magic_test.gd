extends Node
## Gear, engrams, the walker's own magic, the full-screen menu and how people
## look. Runs at the end of the smoke test, or alone and much quicker:
##   godot --headless --path . -- --gear

const Craft := preload("res://scripts/magic/spellcraft.gd")
const Wardrobe := preload("res://scripts/player/wardrobe.gd")
const SB := preload("res://scripts/player/skinned_body.gd")

var t: Node             # smoke_test.gd: check(), frames(), main
var p: Player
var made: Array = []


func run(smoke: Node) -> void:
	t = smoke
	p = t.main.player
	p.global_position = Vector3(60, GameData.height(60, 60) + 1.0, 60)
	p.velocity = Vector3.ZERO
	await t.frames(30)
	_gear()
	_smithing()
	_trade()
	await _holding()
	await _landing()
	await _kitchen()
	await _mining()
	await _earned()
	await _audit()
	await _world_rules()
	await _easy_start()
	await _crowd()
	_engrams()
	await _magic()
	await _menu()
	_people()
	_keeper()
	_save()
	for c in made:
		if is_instance_valid(c):
			c.queue_free()


func _gear() -> void:
	GameState.reset_state()
	var names: Array = []
	for id: String in GameData.items:
		if GameData.items[id].get("type", "") in ["armor", "tool"] and GameData.recipe_for(id).is_empty() and id != "aether_blade":
			names.append(id)
	t.check(names.is_empty(), "every piece of gear has a recipe %s" % [names])
	t.check(not GameState.equip("hide_chest"), "you can't wear what you don't carry")
	GameState.gain_gear("hide_chest", 0)
	GameState.gain_gear("hide_head", 0)
	t.check(is_equal_approx(GameState.armor_mult(), 1.0) and GameState.equip("hide_chest") and GameState.armor() > 0.0 and GameState.armor_mult() < 1.0, "armor worn takes the edge off a blow (%.0f armor)" % GameState.armor())
	var plain := GameState.armor()
	var better := GameState.gain_gear("hide_chest", 3)
	t.check(better == "hide_chest#2" and GameState.count("hide_chest") == 1 and GameState.count(better) == 1 and GameState.quality("hide_chest") == 0 and GameState.quality(better) == 3 and GameState.slot_of(better) == "chest", "a second piece of a kind is a piece of its own")
	GameState.made[better]["mods"] = GameState.made["hide_chest"]["mods"]
	GameState.equip(better)
	t.check(is_equal_approx(GameState.armor(), plain * 1.5), "a finer piece protects better")
	GameState.equip("hide_chest")
	t.check(not GameState.salvage("hide_chest") and GameState.salvage(better) and GameState.count(better) == 0 and GameState.count("hide") > 0, "what you don't wear can be taken apart for some of what went in")
	GameState.inventory.erase("hide")
	GameState.inventory.erase("fiber")
	p.invuln = 0.0
	p.ward_t = 0.0
	p.ward_hp = 0.0
	GameState.health = GameState.max_health
	var h0 := GameState.health
	p.take_damage(20.0, 0.0, null)
	t.check(absf((h0 - GameState.health) - 20.0 * GameState.armor_mult()) < 0.6 and GameState.durability("hide_chest") < 1.0, "a hit is weakened by armor and wears it (lost %.1f of 20)" % (h0 - GameState.health))
	GameState.made["hide_chest"]["dur"] = 0.0
	t.check(is_equal_approx(GameState.armor(), plain * 0.5) and not GameState.repair("hide_chest"), "worn out it is half as good; repairs cost materials")
	for k: String in GameState.repair_cost("hide_chest"):
		GameState.add_item(k, 50, true)
	t.check(GameState.repair("hide_chest") and is_equal_approx(GameState.armor(), plain), "repaired as good as new")
	GameState.gain_gear("iron_sword", 0)
	GameState.gain_gear("war_hammer", 0)
	GameState.equip("iron_sword")
	var fast := GameState.attack_speed()
	GameState.equip("war_hammer")
	t.check(GameState.equipped == "war_hammer" and GameState.attack_speed() < fast, "a hammer is slower than a sword (%.2f / %.2f)" % [GameState.attack_speed(), fast])
	GameState.gain_gear("shard_pendant", 0)
	var m0 := GameState.max_mana()
	GameState.equip("shard_pendant")
	t.check(GameState.max_mana() > m0, "a pendant gives mana")
	GameState.artifacts.append("the_colossus_engine")
	GameState.wear_relic("the_colossus_engine")
	t.check(GameState.worn("neck") == "" and is_equal_approx(GameState.max_mana(), m0), "a relic takes the pendant's place round the neck")
	GameState.wear_relic("the_colossus_engine")
	GameState.remove_item("hide_chest", 1)
	t.check(GameState.worn("chest") == "", "what you no longer carry comes off")
	# what the body shows
	for id: String in ["fiber_legs", "plate_chest", "plate_head", "spellweave_chest", "wooden_shield"]:
		GameState.gain_gear(id, 0)
		GameState.equip(id)
	if p.body.has_method("play"):
		var mat: ShaderMaterial = p.body._mats["body"]
		t.check(float(mat.get_shader_parameter("bare")) == 1.0 and p.body.worn.values().filter(func(v: String) -> bool: return v != "").size() == 4 and p.body._worn_nodes["legs"].size() > 0 and p.body._worn_nodes["offhand"].size() > 0, "the figure wears what you wear, over plain linen underwear %s" % [p.body.worn])
		var bad: Array = []
		for set_: String in ["fiber", "hide", "chitin", "plate", "aethersteel", "spellweave"]:
			for s: String in ["head", "chest", "legs", "hands", "feet"]:
				p.body.wear({s: "%s_%s" % [set_, s]})
				if (p.body._worn_nodes[s] as Array).is_empty():
					bad.append(set_ + " " + s)
		t.check(bad.is_empty(), "all 30 pieces of armor have a shape of their own %s" % [bad])
		p._show_gear()
	var odds := [0, 0, 0, 0, 0]
	for i in 4000:
		odds[GameState.Smith.roll_quality("hide_chest", GameState.Smith.difficulty("hide_chest"))] += 1
	t.check(odds[0] > 1900 and odds[1] > odds[2] and odds[2] > odds[3] and odds[3] > odds[4], "finer work is rarer %s" % [odds])


## The roster (data/equipment.json), the crafting skills and what they do to a piece.
func _smithing() -> void:
	var Smith := GameState.Smith
	GameState.reset_state()
	var roster: Dictionary = GameData._load("equipment.json")["items"]
	var lost: Array = []
	for id: String in roster:
		var e: Dictionary = roster[id]
		var real := str(e.get("same_as", id))
		if not GameData.items.has(real) or (e["type"] != "saddle" and GameData.recipe_for(real).is_empty()):
			lost.append(id)
		if not e.has("same_as") and not e.get("existing", false):
			for k: String in e["cost"]:
				if not GameData.items.has(k):
					lost.append("%s needs %s" % [id, k])
	t.check(roster.size() == 190 and lost.is_empty(), "all 190 things on the equipment list can be made %s" % [lost])
	var wild: Array = []
	for id: String in GameData.items:
		if GameState.is_gear(id):
			for lv: int in [0, 40, 100]:
				var s: Vector2 = Smith.span(id, lv)
				var m: Dictionary = Smith.roll(id, 0, lv)["mods"]
				for k: String in m:
					var by := 0.5 if k == "speed" else 1.0
					if float(m[k]) < 1.0 + (s.x - 1.0) * by - 0.011 or float(m[k]) > 1.0 + (s.y - 1.0) * by + 0.011:
						wild.append("%s %s %s" % [id, k, m[k]])
	t.check(wild.is_empty(), "every number lands inside the maker's range %s" % [wild.slice(0, 4)])
	var novice: Vector2 = Smith.span("iron_dagger", 0)
	var master: Vector2 = Smith.span("iron_dagger", 100)
	t.check(novice.y < 1.1 and master.x > 1.0 and master.y > 1.3 and Smith.span("aethersteel_sword" if GameData.items.has("aethersteel_sword") else "aethersteel_axe", 20).y < Smith.span("primitive_axe", 20).y, "a master's worst beats the plan, hard plans want more skill (%s to %s)" % [novice, master])
	t.check(Smith.odds("iron_dagger", 100)[4] > Smith.odds("iron_dagger", 0)[4] * 10.0, "legendary work comes with skill")
	var kinds := {}
	for id: String in GameData.items:
		if GameState.is_gear(id):
			kinds[Smith.skill_of(id)] = int(kinds.get(Smith.skill_of(id), 0)) + 1
	t.check(kinds.size() == 4, "each of the four skills makes something to wear or wield %s" % [kinds])
	# practice
	GameState.level = 20
	for k: String in GameData.recipe_for("primitive_axe")["needs"]:
		GameState.add_item(k, 900, true)
	GameState.known["primitive_axe"] = true
	var made_all := true
	for i in 12:
		made_all = GameState.craft("primitive_axe") and made_all
	t.check(made_all and GameState.skill_level("smith") >= 5 and GameState.skill_level("armor") == 0 and GameState.count("primitive_axe#12") == 1, "making weapons makes a weaponsmith (%d after 12)" % GameState.skill_level("smith"))
	var first: float = Smith.lesson("primitive_axe", 0)
	t.check(Smith.lesson("primitive_axe", 80) < first * 0.3 and Smith.lesson("iron_dagger", 0) > first, "easy work teaches less and less")
	# what a roll does
	var id_ := GameState.gain_gear("iron_dagger", 2, 50.0)
	GameState.made[id_]["mods"] = {"damage": 1.2, "speed": 1.04, "weight": 1.25, "wear": 1.0}
	GameState.made[id_]["plus"] = {"lifesteal": 0.02}
	GameState.equip(id_)
	t.check(is_equal_approx(GameState.piece(id_, "damage"), float(GameData.items["iron_dagger"]["damage"]) * 1.3 * 1.2) and is_equal_approx(GameState.piece(id_, "weight"), 0.8) and GameState.piece_name(id_).begins_with("Keen"), "its modifiers are in its numbers and its name (%s)" % GameState.piece_name(id_))
	t.check(is_equal_approx(GameState.gear_plus("lifesteal"), 0.02) and GameState.made[GameState.gain_gear("iron_mace", 4, 60.0)]["plus"].size() == 3, "fine pieces carry bonuses of their own")
	# guild sets
	t.check(GameState.set_bonus("move_speed") == 0.0 and GameState.engram_block("stormroot_chest").contains("reputation") == false, "no set, no bonus")
	GameState.level = 60
	GameState.bosses_defeated = {"a": 1}
	t.check(GameState.engram_block("stormroot_chest").contains("reputation"), "a guild shares its armor with friends only")
	var n := 0
	for s: String in ["helm", "chest", "legs", "gloves", "boots"]:
		GameState.equip(GameState.gain_gear("stormroot_" + s, 0))
		n += 1
		if n == 3:
			t.check(is_equal_approx(GameState.set_bonus("move_speed"), 0.05), "three pieces of a guild's armor give half its bonus")
	t.check(is_equal_approx(GameState.set_bonus("move_speed"), 0.1), "five give all of it")
	# shield
	GameState.equip(GameState.gain_gear("elemental_shield", 0))
	p.invuln = 0.0
	p.ward_t = 0.0
	p.ward_hp = 0.0
	var foe := _foe(p.global_position + Vector3(p._forward().x, 0, p._forward().z).normalized() * 3.0)
	var hits := p.blocked
	GameState.health = 500.0
	p.take_damage(40.0, 0.0, foe)
	var front := 500.0 - GameState.health
	foe.global_position = p.global_position - Vector3(p._forward().x, 0, p._forward().z).normalized() * 3.0
	GameState.health = 500.0
	p.take_damage(40.0, 0.0, foe)
	t.check(p.blocked == hits + 1 and front < (500.0 - GameState.health) * 0.9, "a shield takes a share of a blow from the front only (%.1f / %.1f)" % [front, 500.0 - GameState.health])
	foe.queue_free()
	# ammunition
	GameState.equip(GameState.gain_gear("iron_bow", 0))
	t.check(GameState.ammo_for(GameState.equipped) == "" and GameState.shoot(GameState.equipped, false) == 1.0, "a bow shoots without arrows, plainly")
	GameState.add_item("hunter_arrows", 5, true)
	GameState.add_item("elemental_arrows", 1, true)
	GameState.add_item("aethersteel_bolts", 5, true)
	t.check(GameState.ammo_for(GameState.equipped) == "elemental_arrows" and GameState.shoot(GameState.equipped, false) > 1.3 and GameState.ammo_for(GameState.equipped) == "hunter_arrows", "good arrows hit harder, the best go first, bolts don't fit a bow")
	# keys
	GameState.set_bar(2, id_)
	t.check(p.tools_owned()[2] == id_, "a weapon stays on the key you put it on")
	# save
	GameState.craft_xp["arcane"] = 777.0
	var was: Dictionary = GameState.made[id_].duplicate(true)
	GameState.save_game("slot3")
	GameState.reset_state()
	t.check(not GameData.items.has("primitive_axe#2"), "a new game forgets the second pieces")
	GameState.load_game("slot3")
	t.check(GameState.craft_xp["arcane"] == 777.0 and is_equal_approx(GameState.piece(id_, "damage"), float(GameData.items["iron_dagger"]["damage"]) * 1.3 * 1.2) and GameData.items.has("primitive_axe#2") and GameState.bar[2] == id_ and was["plus"] == GameState.made[id_]["plus"], "rolls, skills, second pieces and keys survive a save")
	GameState.delete_save("slot3")
	GameState.reset_state()


## Shops (data/shops.json), money and what things are worth.
func _trade() -> void:
	var Trade := preload("res://scripts/npc/trade.gd")
	GameState.reset_state()
	var keepers: Dictionary = Trade.cfg()["keepers"]
	var folk := {}
	for g: Dictionary in GameData.guilds:
		for q: Dictionary in GameData._load("towns/%s.json" % g["id"]).get("people", []):
			folk[q["id"]] = g["id"]
	var towns := {}
	var wrong: Array = []
	for who: String in keepers:
		var sh: Dictionary = keepers[who]
		towns[sh["town"]] = int(towns.get(sh["town"], 0)) + 1
		if folk.get(who, "") != sh["town"] or not Trade.cfg()["kinds"].has(sh["kind"]):
			wrong.append(who)
	t.check(towns.size() == 10 and towns.values().min() >= 7 and wrong.is_empty(), "seven shops or more in each of the ten towns, each with a keeper who lives there %s %s" % [towns, wrong])
	var free_: Array = []
	for id: String in GameData.items:
		if GameData.items[id].get("type", "") not in ["key", "trophy"] and Trade.plain_worth(id) <= 0.0:
			free_.append(id)
	t.check(free_.is_empty(), "everything but keepsakes is worth something %s" % [free_])
	t.check(Trade.plain_worth("aethersteel_mace") > Trade.plain_worth("iron_mace") * 2.0 and Trade.plain_worth("iron_mace") > Trade.plain_worth("primitive_mace"), "better materials, dearer goods (%d / %d / %d)" % [Trade.plain_worth("aethersteel_mace"), Trade.plain_worth("iron_mace"), Trade.plain_worth("primitive_mace")])
	GameState.level = 20
	var who_ := "ivo_hale"
	var shop: Dictionary = Trade.shop_of(who_)
	var s: Dictionary = Trade.shelf(who_)
	t.check(s["pieces"].size() >= 5 and s["stock"].size() > s["pieces"].size() and Trade.shelf(who_) == s, "a smith's shelf holds weapons and arrows, the same all day %s" % [s["stock"].keys()])
	var loops: Array = []
	for id: String in s["stock"]:
		if Trade.shelf_price(who_, id) <= Trade.plain_worth(id) * 0.7:
			loops.append(id)
	GameState.reputation["azure_concord"] = 9999
	for id: String in GameData.items:
		if Trade.offer(shop, id) > Trade.price(shop, id):
			loops.append(id)
	GameState.reputation = {}
	t.check(loops.is_empty(), "nobody gets rich carrying things from the shelf to the counter %s" % [loops])
	var piece_: String = s["pieces"].keys()[0]
	t.check(not Trade.buy(who_, piece_), "no money, no goods")
	GameState.coins = 100000
	var made_: Dictionary = (s["pieces"][piece_] as Dictionary).duplicate(true)
	var cost: int = Trade.shelf_price(who_, piece_)
	t.check(Trade.buy(who_, piece_) and GameState.coins == 100000 - cost and GameState.made[piece_]["mods"] == made_["mods"] and not s["stock"].has(piece_), "you get the very piece on the shelf (%d tallies)" % cost)
	var purse := int(s["purse"])
	var got: int = Trade.sell(who_, piece_)
	t.check(got > 0 and got < cost and GameState.count(piece_) == 0 and int(s["purse"]) == purse - got and s["pieces"].has(piece_), "sold back for less (%d), and it is on the shelf again" % got)
	GameState.add_item("metal_ingot", 5000, true)
	var n := 0
	while Trade.sell(who_, "metal_ingot", 100) > 0 and n < 200:
		n += 1
	t.check(GameState.count("metal_ingot") > 0 and int(s["purse"]) < Trade.offer(shop, "metal_ingot"), "a purse has a bottom")
	GameState.add_item("berries", 10, true)
	t.check(Trade.offer(Trade.shop_of("tilda_thwaite"), "prime_meat") > Trade.offer(shop, "prime_meat"), "a cook pays more for meat than a smith")
	GameState.health = 5.0
	t.main.time_of_day = 0.8
	var day: int = t.main.day_count
	t.check(Trade.rest("osric_hale") and GameState.health == GameState.max_health and absf(t.main.time_of_day - 7.0 / 24.0) < 0.001 and t.main.day_count == day + 1, "a night at the inn: whole again at seven in the morning")
	t.check(Trade.shelf(who_) != s and int(Trade.shelf(who_)["purse"]) > int(s["purse"]), "new day, new shelf, full purse")
	var pts := GameState.engram_points
	var price1: int = Trade.lesson_price("lettice_quarrie")
	t.check(Trade.lesson("lettice_quarrie") and GameState.engram_points == pts + 3 and not Trade.lesson("lettice_quarrie") and Trade.lesson_price("lettice_quarrie") > price1, "study cards teach once a day and get dearer")
	# the page
	var menu: Control = t.main.hud.menu
	menu.open_shop({"id": who_, "name": "Ivo Hale", "job": "Weaponsmith"})
	var on_shelf: Array = menu.cells.keys().filter(func(k: String) -> bool: return k.begins_with("buy|"))
	var had := GameState.coins
	(menu.cells["buy|hunter_arrows"] as Button).pressed.emit()
	t.check(menu.visible and menu.tab == "trade" and on_shelf.size() == Trade.shelf(who_)["stock"].size() and GameState.count("hunter_arrows") == 1 and GameState.coins < had, "the trade page shows the shelf and a click buys")
	menu.close()
	t.check(not GameState.made.keys().any(func(k: String) -> bool: return k.ends_with("#shop")), "leaving the shop leaves nothing behind")
	GameState.coins = 321
	GameState.save_game("slot3")
	GameState.reset_state()
	t.check(GameState.coins == 0, "a new game starts poor")
	GameState.load_game("slot3")
	t.check(GameState.coins == 321 and GameState.shops.has(who_) and GameState.lessons == 1, "money and shelves survive a save")
	GameState.delete_save("slot3")
	GameState.reset_state()


## Smooth on every computer: frame_keeper.gd, and the credits page.
func _keeper() -> void:
	var k: Node = t.get_tree().get_first_node_in_group("frame_keeper")
	var keep: Dictionary = Settings.values.duplicate()
	var real := Settings.path
	Settings.path = "user://keeper_test.cfg"
	k.use(0)
	k._wait = 1.0
	var eased := false
	for i in 60 * 30:
		eased = k.watch(1.0 / 90.0) or eased
	t.check(not eased and k.step == 0, "a smooth game keeps its graphics")
	for i in 30 * 9:
		eased = k.watch(1.0 / 30.0) or eased
	t.check(eased and k.step == 1 and int(Settings.get_value("quality")) == 2, "a slow one is eased a step")
	for i in 30 * 200:
		k.watch(1.0 / 30.0)
	t.check(k.step == k.STEPS.size() - 1 and float(Settings.get_value("render_scale")) < 0.7 and int(Settings.get_value("quality")) == 0, "and further if need be, down to the last step")
	k._wait = 0.0
	k.use(0)
	k._wait = 0.0
	for i in 40:
		k.watch(0.9)
	t.check(k.step == 0, "the hiccups of loading don't count")
	var r: Array = k.rate([0.01, 0.01, 0.01, 0.05])
	t.check(is_equal_approx(r[0], 50.0) and is_equal_approx(r[1], 20.0), "average and slowest frames are told apart %s" % [r])
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://keeper_test.cfg"))
	Settings.path = real
	Settings.values = keep
	Settings.apply()
	k.step = int(Settings.get_value("graphics_step"))
	var cr: Array = preload("res://scripts/ui/credits.gd").entries()
	t.check(cr.size() >= 3 and cr.any(func(e: Array) -> bool: return str(e[1]).contains("game-icons.net") and str(e[1]).contains("Lorc") and str(e[1]).contains("Delapouite") and str(e[2]).contains("CC BY 3.0")), "the game itself names the icon artists and their license (%d entries)" % cr.size())
	var hud: Node = t.main.hud
	hud.toggle_panel("credits")
	t.check(hud.panel.visible and hud.panel_body.get_child_count() > cr.size() * 2, "the credits page opens")
	hud.toggle_panel("settings")
	t.check(hud.panel_body.find_child("GraphicsSteps", true, false) != null and hud.panel_body.find_child("RateTest", true, false) != null, "graphics settings and the frame rate test are in the settings")
	hud.close_panel()


## How weapons are held and swung: data/weapon_moves.json, weapon_moves.gd.
func _holding() -> void:
	var Moves := preload("res://scripts/player/weapon_moves.gd")
	var Armory := preload("res://scripts/items/armory.gd")
	var cfg: Dictionary = Moves.cfg()
	var lost: Array = []
	for id: String in GameData.items:
		if GameData.items[id].get("type", "") == "tool":
			var fam_ := str(Moves.hold_of(id).get("moves", ""))
			if not cfg["families"].has(fam_) or not cfg["kinds"].has(str(GameData.items[id].get("class", ""))):
				lost.append(id)
	for f: String in cfg["families"]:
		for w: String in cfg["families"][f]["swings"]:
			if not cfg["swings"].has(w):
				lost.append(f + " " + w)
	t.check(lost.is_empty() and cfg["families"].size() >= 14, "every weapon has a family of movements (%d families, %d swings) %s" % [cfg["families"].size(), cfg["swings"].size(), lost])
	var b: Node3D = SB.new()
	b.look = {"model": "character-medium", "skin": "#e0a47c", "hair": "#4a2218"}
	t.main.add_child(b)
	b.build(Color.WHITE)
	b.set_process(false)
	b.anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL      # frames by hand
	var go := func(speed: float, n: int) -> void:
		for i in n:
			b.animate(1.0 / 60.0, speed, true)
			b.anim.advance(1.0 / 60.0)
	var up := func() -> float:             # how steeply the weapon stands, degrees; negative when it points backwards
		var d: Vector3 = b.tip_at() - b.grip.global_position
		return rad_to_deg(asin(clampf(d.normalized().y, -1.0, 1.0))) * (1.0 if d.z > 0.0 else -1.0)
	var wrong: Array = []
	var loose_: Array = []
	var bent: Array = []
	var small: Array = []
	var worst := 0.0
	var jumps: Array = []
	var seen := {}
	for id: String in ["iron_sword", "iron_dagger", "gilded_accord_weapon", "cinderhorde_weapon", "war_axe", "iron_mace", "iron_pick", "war_hammer", "iron_spear", "azure_concord_weapon", "rotbloom_circle_weapon", "storm_staff", "iron_bow", "iron_crossbow", "quickgene_lab_weapon"]:
		b.set_held(id)
		go.call(0.0, 40)
		var stand: float = up.call()
		var hand: String = "LeftHand" if b.moves.main_left() else "RightHand"
		var far: float = b.grip.global_position.distance_to((b.skel.global_transform * b._at(hand)).origin)
		go.call(10.0, 60)
		var run_: float = up.call()
		var far2: float = b.grip.global_position.distance_to((b.skel.global_transform * b._at(hand)).origin)
		if far > 0.09 or far2 > 0.09 or b.clip != "run":
			loose_.append("%s %.2f %.2f" % [id, far, far2])
		if b.moves.fam not in ["bow", "crossbow", "claw"] and not (stand > 30.0 and stand < 82.0 and run_ > 8.0 and run_ < stand - 12.0):
			wrong.append("%s %.0f -> %.0f" % [id, stand, run_])
		go.call(0.0, 40)
		seen[b.moves.fam] = true
		var row: Array = Moves.set_of(b.moves.fam, false)["swings"]
		for s_ in row.size():
			b.moves.freeze(s_, 0.0)
			var last: Vector3 = b.tip_at()
			var way := 0.0
			var was: Quaternion = b.grip.global_basis.orthonormalized().get_rotation_quaternion()
			for i in 21:
				b.moves.freeze(s_, i / 20.0)
				b.anim.advance(0.0)
				way += last.distance_to(b.tip_at()) if i > 0 else 0.0
				last = b.tip_at()
				worst = maxf(worst, rad_to_deg(b.wrist_bend()))
				if rad_to_deg(b.wrist_bend()) > 110.0:
					bent.append("%s %s %.2f: %.0f" % [id, row[s_]["id"], i / 20.0, rad_to_deg(b.wrist_bend())])
			for i in 61:                       # a sixtieth of a second apart at the most
				b.moves.freeze(s_, i / 60.0)
				b.anim.advance(0.0)
				var q: Quaternion = b.grip.global_basis.orthonormalized().get_rotation_quaternion()
				if i > 0 and rad_to_deg(was.angle_to(q)) > 42.0:
					jumps.append("%s %s %.2f: %.0f" % [id, row[s_]["id"], i / 60.0, rad_to_deg(was.angle_to(q))])
				was = q
			if way < 0.6 and b.moves.fam not in ["bow", "crossbow"] and str(row[s_]["id"]) != "staff_raise":
				small.append("%s %.2f" % [row[s_]["id"], way])
	t.check(wrong.is_empty(), "standing, weapons stand up and lean forward; running, they lie down further that way %s" % [wrong])
	t.check(loose_.is_empty(), "the weapon stays in the fist, standing and running %s" % [loose_])
	t.check(bent.is_empty(), "no wrist bends further than a wrist can (%.0f degrees at most) %s" % [worst, bent.slice(0, 14)])
	t.check(jumps.is_empty(), "no swing jumps from one frame to the next %s" % [jumps.slice(0, 12)])
	t.check(small.is_empty() and seen.size() >= 14, "every swing travels (%d families) %s" % [seen.size(), small])
	# blows follow each other
	b.set_held("iron_sword")
	go.call(0.0, 20)
	var order: Array = []
	for i in 4:
		b.swing(0.5)
		order.append(b.moves.swing_id)
		go.call(0.0, 34)
	b.swing(0.2)
	var quick: float = b.attack_t
	b.set_held("war_hammer")
	b.swing(0.8)
	t.check(order == ["cut_left", "cut_right", "chop", "cut_left"] and b.attack_t > quick * 2.0 and b.moves.until_hit() > 0.1, "blows follow each other in a row, a hammer's slower than a sword's %s" % [order])
	b.set_held("iron_sword")
	go.call(8.0, 10)
	b.swing(0.5)
	go.call(8.0, 5)
	t.check(b.pose == "attack" and b.clip == "run", "the legs run on through a blow")
	b.set_held("gilded_accord_weapon")
	go.call(3.0, 200)
	var chest: Vector3 = b._at("UpperChest").basis.z
	t.check(chest.z > 0.7, "the body doesn't wind itself up over time (%.2f)" % chest.z)
	b.set_held("")
	go.call(0.0, 5)
	t.check(not b.anim.mixer_applied.is_connected(b._pose_arms) and b.moves.now == null, "empty hands cost nothing")
	# models that are still to come
	var model := Node3D.new()
	var part := MeshInstance3D.new()
	var bx := BoxMesh.new()
	bx.size = Vector3(0.2, 0.05, 1.0)          # the art pipeline's unit-sized, centered model
	part.mesh = bx
	model.add_child(part)
	var how: Dictionary = Moves.mount("iron_sword", model, false)
	var box: AABB = Moves.bounds(model, model.transform)
	var kind_: Dictionary = cfg["kinds"]["sword"]
	t.check(is_equal_approx(box.size.z, float(kind_["length"])) and absf(box.position.z + float(kind_["length"]) * float(kind_["hold"])) < 0.001 and absf(box.end.z - float(how["tip"])) < 0.001, "a new model is brought to its kind's length and laid in the fist at the grip")
	var mark := Node3D.new()
	mark.name = "Grip"
	mark.position = Vector3(0, 0, -0.25)
	model.add_child(mark)
	Moves.mount("iron_sword", model, false)
	t.check((model.transform * mark.position).length() < 0.001, "or at its own Grip node")
	model.free()
	b.queue_free()
	var rig: Node3D = preload("res://scripts/player/riftwalker_body.gd").new()
	t.main.add_child(rig)
	rig.build(Color.WHITE)
	rig.set_held("iron_sword")
	for i in 40:
		rig.animate(1.0 / 60.0, 0.0, true)
	var out: Vector3 = (rig.tip_at() - rig.grip.global_position).normalized()
	t.check(out.y > 0.5 and out.z > 0.2 and rig.grip.global_position.distance_to(rig.elbow_r.global_position) < 0.4, "the classic model holds it the same way")
	rig.queue_free()
	await t.frames(1)


## Damage falls when the weapon lands, not at the press of the button.
func _landing() -> void:
	GameState.reset_state()
	GameState.level = 20
	for c: Creature in p.magic.foes(p.global_position, 80.0):
		c.global_position += Vector3(0, 0, 220)
	for c in t.get_tree().get_nodes_in_group("creature"):     # tames following from earlier tests would stand in the way
		if is_instance_valid(c) and c.get("tamed") and (c as Node3D).global_position.distance_to(p.global_position) < 80.0:
			c.set("state", Creature.State.STAY)
			(c as Node3D).global_position += Vector3(0, 0, -220)
	p.magic.casting = {}
	p._pitch = 0.0
	p.velocity = Vector3.ZERO
	var why: Array = []
	var strike := func(id: String) -> Array:       # [seconds foretold, seconds it took, hurt at the press?]
		GameState.equipped = GameState.gain_gear(id, 0) if id != "" else ""
		await t.frames(12)
		var foe := _foe(_ahead(2.0))
		foe.set_physics_process(false)
		p._attack_cd = 0.0
		var hp0 := foe.hp
		p.attack()
		var told := float(p.blow.get("t", 0.0))
		var early := foe.hp < hp0
		var n := 0
		while foe.hp >= hp0 and n < 90:
			await t.get_tree().physics_frame
			n += 1
		if n >= 90 and why.is_empty():
			for g: String in ["creature", "harvestable"]:
				for x: Node3D in t.get_tree().get_nodes_in_group(g):
					if x.global_position.distance_to(p.global_position) < 5.0:
						why.append("%s %.1f m %s" % [x.name, x.global_position.distance_to(p.global_position), x.get("state")])
			why.append("landed %d riding %s under %s at %s look %s foe %.2f" % [p.blows_landed, p.riding != null, p.in_undercroft, p.global_position, p._forward(), foe.global_position.distance_to(p.global_position)])
		foe.queue_free()
		return [told, n / 60.0, early]
	var sword: Array = await strike.call("iron_sword")
	var hammer: Array = await strike.call("war_hammer")
	var bow: Array = await strike.call("iron_bow")
	var fist: Array = await strike.call("")
	var off: Array = [sword, hammer, bow, fist].filter(func(r: Array) -> bool: return r[2] or absf(float(r[0]) - float(r[1])) > 0.035)
	t.check(off.is_empty() and float(hammer[1]) > float(sword[1]) + 0.05 and float(sword[1]) > 0.08 and float(fist[1]) < 0.3, "blows land with the swing: sword %.2f s, hammer %.2f s, bow %.2f s, fist %.2f s after the press %s" % [sword[1], hammer[1], bow[1], fist[1], why])
	# broken off, or too late
	GameState.equipped = GameState.gain_gear("war_hammer", 0)
	await t.frames(12)
	var foe2 := _foe(_ahead(2.0))
	foe2.set_physics_process(false)
	var h := foe2.hp
	p._attack_cd = 0.0
	GameState.stamina = 100.0
	p.attack()
	await t.frames(4)
	p.dodge()
	await t.frames(50)
	t.check(foe2.hp == h and p.blow.is_empty() and p.body.moves.swing_id == "", "a roll breaks the blow off")
	foe2.global_position = _ahead(2.0)
	p._attack_cd = 0.0
	p.attack()
	await t.frames(4)
	foe2.global_position = _ahead(9.0)
	await t.frames(50)
	t.check(foe2.hp == h, "who gets out of the way in time is not hit")
	foe2.global_position = _ahead(2.0)
	p._attack_cd = 0.0
	p.attack()
	await t.frames(4)
	GameState.equipped = ""
	await t.frames(40)
	t.check(foe2.hp == h, "nor by a weapon that was put away")
	foe2.queue_free()
	# a bandit's weapon lands when it hurts
	var b: Creature = Creature.of("bandit_thug")
	b.setup("bandit_thug", 5)
	t.main.add_child(b)
	b.global_position = _ahead(1.6)
	b.state = Creature.State.CHASE
	b.target = p
	GameState.max_health = 9000.0
	GameState.health = 9000.0
	p.invuln = 0.0
	var apart := 9.0
	var swung_first := false
	for i in 240:
		var hp1 := GameState.health
		swung_first = swung_first or (b._windup_end > 0 and b.human.moves.swing_id != "")
		await t.get_tree().physics_frame
		p.invuln = 0.0
		if GameState.health < hp1 - 0.5:
			var m: RefCounted = b.human.moves
			apart = absf(float(m._sw.get("hit", 0.0)) - float(m._u)) * float(m._dur) if m.swing_id != "" else 9.0
			break
	t.check(swung_first and apart < 0.06, "a bandit's weapon is where it hurts when it hurts (%.3f s apart)" % apart)
	b.queue_free()
	GameState.reset_state()
	await t.frames(2)


## What grows, what is cooked of it and what that does: data/foods.json.
func _kitchen() -> void:
	var K := preload("res://scripts/items/kitchen.gd")
	var F := preload("res://scripts/world/forage.gd")
	GameState.reset_state()
	var plants: Dictionary = K.plants()
	var dishes: Dictionary = K.dishes()
	var wrong: Array = []
	for d: String in dishes:
		var it: Dictionary = GameData.items.get(d, {})
		if GameData.recipe_for(d).is_empty() or not K.COURSES.has(it.get("course", "")) or (K.effects(d).is_empty()):
			wrong.append(d)
		var most := 1
		for k: String in dishes[d]["needs"]:
			if not GameData.items.has(k):
				wrong.append("%s: %s" % [d, k])
			most = maxi(most, int(GameData.items[k].get("tier_no", 1)))
		if most > int(dishes[d]["tier"]):
			wrong.append("%s asks for something harder than itself" % d)
	t.check(plants.size() >= 50 and dishes.size() >= 55 and wrong.is_empty(), "%d wild plants, %d dishes, everything that goes into them exists %s" % [plants.size(), dishes.size(), wrong])
	# where it grows: the whole map, a point every 80 m
	var spots := {}
	var soft: Array = []
	for x in range(-5500, 5501, 80):
		for z in range(-5500, 5501, 80):
			if Vector2(x, z).length() > GameData.WORLD_RADIUS - 60.0:
				continue
			var g: Dictionary = GameData.guild_at(x, z)
			if g.is_empty() or not GameData.fluid_at(x, z).is_empty():
				continue
			var y := GameData.height(x, z)
			var tier: int = F.tier_at(x, z, y, str(g.get("biome", "")))
			var here: Array = F.choices(F.country(g), tier, y > 60.0)
			var sum: float = here.reduce(func(a: float, c: Array) -> float: return a + float(c[1]), 0.0)
			for c: Array in here:          # plants a patch, on average
				spots[c[0]] = float(spots.get(c[0], 0.0)) + float(c[1]) / sum * float([4.0, 4.0, 3.0, 1.5, 1.0][int(plants[c[0]]["tier"]) - 1])
				if int(plants[c[0]]["tier"]) > tier:
					soft.append(c[0])
	var nowhere: Array = plants.keys().filter(func(id: String) -> bool: return float(spots.get(id, 0.0)) < 3.0)
	var share := [0.0, 0.0, 0.0, 0.0, 0.0]
	for id: String in spots:
		share[int(plants[id]["tier"]) - 1] += float(spots[id]) / plants.values().filter(func(p_: Dictionary) -> bool: return p_["tier"] == plants[id]["tier"]).size()
	t.check(nowhere.is_empty() and soft.is_empty(), "every plant grows somewhere, and none in easier country than its own %s" % [nowhere])
	t.check(share[4] < share[2] * 0.6 and F.tier_at(300, 0, 5.0) == 1 and F.tier_at(3000, 0, 5.0) == 3 and F.tier_at(5000, 0, 5.0) == 5, "the best of them are the hardest to come by %s" % [share.map(func(v: float) -> int: return int(v))])
	# in the world
	var S = t.main.streamer
	var at := Vector3(420, 0, 260)
	var got_plant: RefCounted = null
	for i in 12:
		S.ensure_loaded(at + Vector3((i % 4) * 64, 0, (i / 4) * 64))
	for q: RefCounted in S.forage.near(at + Vector3(96, 0, 64), 160.0):
		if q.node == null:
			got_plant = q
			break
	t.check(got_plant != null and S.forage.placed > 20, "plants stand in the chunks around (%d in %d so far, %.2f ms a chunk, %.1f at worst)" % [S.forage.placed, S.forage.chunks, S.forage.total_usec / 1000.0 / S.forage.chunks, S.forage.worst_usec / 1000.0])
	var hill := Vector3.ZERO           # up in the mountains: only where one can stand
	for i in 900:
		hill = Vector3.RIGHT.rotated(Vector3.UP, i * 2.399) * (1500.0 + i * 4.0)
		if GameData.height(hill.x, hill.z) > 70.0:
			break
	for i in 9:
		S.ensure_loaded(hill + Vector3((i % 3 - 1) * 64, 0, (i / 3 - 1) * 64))
	await t.frames(3)
	var up: Array = S.forage.near(hill, 130.0, func(q: RefCounted) -> bool: return q.node == null)
	var walls: Array = up.filter(func(q: RefCounted) -> bool:
		var ray := PhysicsRayQueryParameters3D.create(q.pos + Vector3.UP * 3.0, q.pos - Vector3.UP * 3.0, 1)
		var under: Dictionary = p.get_world_3d().direct_space_state.intersect_ray(ray)
		return under.is_empty() or (under["normal"] as Vector3).y < 0.62)          # 52 degrees
	t.check(up.size() >= 3 and walls.is_empty(), "in the mountains too, but never on a cliff (%d plants, %d out of reach)" % [up.size(), walls.size()])
	for tm in GameState.tames:          # tames left following from earlier tests would jump to us and take the E
		if is_instance_valid(tm) and tm.state == Creature.State.FOLLOW:
			tm.state = Creature.State.STAY
	p.global_position = got_plant.pos + Vector3(0.8, 0.6, 0)
	p.velocity = Vector3.ZERO
	await t.frames(2)
	for cr in p.get_tree().get_nodes_in_group("creature"):          # and nobody else stands in reach of the E
		if is_instance_valid(cr) and (cr as Node3D).global_position.distance_to(p.global_position) < 6.0:
			cr.set("state", Creature.State.STAY)
			(cr as Node3D).global_position += Vector3(0, 0, 14)
	await t.frames(1)
	var there: Array = S.forage.near(p.global_position, 2.4)
	var first: RefCounted = there[0]
	var said: String = p.interact_prompt()
	var before := GameState.inventory.duplicate()
	p.interact()
	t.check(said.begins_with("Pick ") and GameState.inventory != before and not first.ripe(), "E picks what is ripe (%s)" % said)
	S.forage.tick()
	var still: bool = first.node == null and not first.ripe()
	first.back_at = 1.0
	S.forage.tick()
	t.check(first.node != null or (still and first.ripe()), "and it grows back where it stood")
	# a bush is gone once it is used up: no more E on it
	var bush: RefCounted = null
	for list: Array in S.forage.beds.values():
		for q: RefCounted in list:
			if q.bush and q.ripe():
				bush = q
	var stood: bool = bush != null and bush.ripe()
	if bush:
		bush.node.harvest(9999.0, "", 1.0)
	await t.frames(3)
	t.check(stood and bush.node.spent and not bush.node.is_in_group("harvestable") and not bush.ripe() and S.forage.near(bush.pos, 1.0).all(func(q: RefCounted) -> bool: return q != bush), "a used-up bush offers nothing more")
	# plant-eaters get there first
	var cow := Creature.of("bell_ewe")
	cow.setup("bell_ewe", 2)
	t.main.spawner.add_child(cow)
	cow.set_physics_process(false)
	cow.global_position = got_plant.pos + Vector3(1, 0.5, 0)
	got_plant.back_at = 0.0
	for i in 60:
		cow._smell_food()
		if cow._bite != null:
			break
	var on_way: RefCounted = cow._bite
	if on_way:
		cow.global_position = on_way.pos + Vector3(0.5, 0.5, 0)
	var ate: bool = cow.browse()
	await t.get_tree().create_timer(2.3).timeout
	t.check(on_way != null and ate and cow.idle_action == "graze" and not on_way.ripe(), "wild plant-eaters go to plants and eat them")
	cow.queue_free()
	# learning by finding
	GameState.reset_state()
	GameState.level = 40
	GameState.add_item("carrot", 9, true)
	var one := GameState.knows("roast_roots")
	GameState.add_item("potato", 9, true)
	t.check(not one and GameState.knows("roast_roots") and not GameState.knows("feast_of_ten"), "hold everything that goes into a dish and you know how to make it")
	t.check(not GameState.craft("roast_roots"), "but not without a fire")
	var fire := Node3D.new()
	fire.set_meta("station", "cook_pot")
	fire.add_to_group("station")
	t.main.add_child(fire)
	fire.global_position = p.global_position + Vector3(1, 0, 0)
	t.check(GameState.craft("roast_roots") and GameState.count("roast_roots") >= 1 and float(GameState.craft_xp.get("cook", 0.0)) > 0.0, "a cooking pot does for a campfire, and cooking teaches cooking")
	fire.queue_free()
	# what it does
	var feel := func() -> Array: return [GameState.weapon_damage(), GameState.armor(), GameState.max_health, GameState.max_mana(), GameState.spell_power(), GameState.attack_speed(), GameState.max_carry(), GameState.walker_bonus("mana_regen"), GameState.companion_bonus("swift"), GameState.companion_bonus("xp"),
		GameState.walker_bonus("harvest"), GameState.companion_bonus("food_drain"), GameState.companion_bonus("loot"), GameState.gear_plus("lifesteal"), GameState.companion_bonus("stamina_regen"), GameState.meal_bonus("veil_detect"), GameState.resist_mult("ember"), GameState.resist_mult("gloom"), GameState.resist_mult("aether")]
	GameState._gear_moved()
	var plain: Array = feel.call()
	var dull: Array = []
	for d: String in dishes:
		if dishes[d]["course"] == "feed":
			continue
		GameState.meals = {}
		GameState._gear_moved()
		GameState.health = 10.0
		GameState.mana = 5.0
		GameState.stamina = 5.0
		p.dots = [{"dps": 1.0, "t": 9.0, "kind": "poison", "src": null}]
		GameState.add_item(d, 1, true)
		GameState.eat(d)
		var it: Dictionary = GameData.items[d]
		var ok := true
		if it.has("buffs") or it.has("resist"):
			ok = feel.call() != plain and float(GameState.meals[it["course"]]["t"]) >= float(it["minutes"]) * 60.0
		if (it.get("now", {}) as Dictionary).has("health"):
			ok = ok and GameState.health > 20.0
		if (it.get("now", {}) as Dictionary).has("cure"):
			ok = ok and p.dots.is_empty()
		if it.has("over"):
			var h := GameState.health
			GameState.health = minf(h, 100.0)
			h = GameState.health
			GameState._digest(5.0)
			ok = ok and absf(GameState.health - h - 5.0 * float(it["over"]["health"][0])) < 0.2
		if not ok:
			dull.append(d)
	p.dots = []
	t.check(dull.is_empty(), "every dish does what it says %s" % [dull])
	GameState.meals = {}
	for d: String in ["phoenix_stew", "titan_roast", "sage_tea"]:
		GameState.add_item(d, 1, true)
		GameState.eat(d)
	t.check(GameState.meals.size() == 2 and GameState.meals["meal"]["id"] == "titan_roast", "one meal, one drink and one snack work at a time")
	var strong := GameState.max_health
	GameState._digest(60.0 * 90.0)
	t.check(GameState.meals.is_empty() and GameState.max_health < strong and feel.call() == plain, "and wear off")
	# fire and poison
	GameState.meals = {}
	var brand := func() -> float:
		GameState.health = 90.0
		p._dot_acc = 0.0
		p.dots = [{"dps": 20.0, "t": 1.0, "kind": "burn", "src": null}]
		for i in 70:
			p._tick_m23(1.0 / 60.0)
		return 90.0 - GameState.health
	var raw_: float = brand.call()
	GameState.add_item("frostcap_soup", 1, true)
	GameState.eat("frostcap_soup")
	GameState.meals["meal"]["over"] = {}
	var eased: float = brand.call()
	t.check(raw_ > 15.0 and eased < raw_ * 0.6, "Frostcap Soup takes the bite out of fire (%.0f instead of %.0f)" % [eased, raw_])
	# taming
	GameState.reset_state()
	var ewe := Creature.of("bell_ewe")
	ewe.setup("bell_ewe", 5)
	var wants: Array = []
	for sid: String in GameData.species:
		if GameData.species[sid]["diet"] == "herbivore":
			var fv := str(GameData.species[sid]["favorite_food"])
			if not GameData.items.has(fv):
				wants.append(sid)
	t.check(wants.is_empty() and ewe.taming_value("clover") > ewe.taming_value("carrot") and ewe.taming_value("grazers_mash") > ewe.taming_value("clover") * 2.0 and ewe.taming_value("raw_meat") < 5.0, "plant-eaters are tamed with plants: favorites count double, cooked feed more %s" % [wants])
	for k: String in ["saffron", "oats", "raw_meat"]:
		GameState.add_item(k, 3, true)
	var a1: String = ewe.best_food()
	GameState.add_item("clover", 1, true)
	var a2: String = ewe.best_food()
	GameState.add_item("golden_feed", 1, true)
	t.check([a1, a2, ewe.best_food()] == ["oats", "clover", "golden_feed"], "the right food is offered first, and never your saffron %s" % [[a1, a2, ewe.best_food()]])
	ewe.free()
	# in the shops and on the page
	var Trade := preload("res://scripts/npc/trade.gd")
	GameState.level = 12
	var spice: Array = (Trade.shelf("tilda_thwaite")["stock"] as Dictionary).keys().filter(func(id: String) -> bool: return GameData.items[id].get("ingredient", false))
	t.check(spice.size() >= 8 and spice.all(func(id: String) -> bool: return int(plants[id]["tier"]) <= 3) and Trade.plain_worth("saffron") > Trade.plain_worth("carrot") * 10.0, "grocers sell what grows in country you could walk yourself %s" % [spice])
	var menu: Control = t.main.hud.menu
	menu.branch = "food"
	menu.picked["craft"] = "saffron_rice"
	menu.open("craft")
	t.check(menu.cells.size() == dishes.size(), "the cook's page shows all %d dishes" % menu.cells.size())
	menu.branch = "all"
	menu.close()
	GameState.add_item("saffron", 1, true)
	GameState.add_item("sage_tea", 1, true)
	GameState.eat("sage_tea")
	GameState.save_game("slot3")
	GameState.reset_state()
	var gone := GameState.meals.is_empty() and GameState.pantry.is_empty()
	GameState.load_game("slot3")
	t.check(gone and GameState.pantry.has("saffron") and GameState.meals["drink"]["id"] == "sage_tea" and GameState.meal_bonus("spell_power") > 1.0, "what you ate and what you know survive a save")
	GameState.delete_save("slot3")
	GameState.reset_state()
	p.global_position = Vector3(60, GameData.height(60, 60) + 1.0, 60)
	await t.frames(10)


## Veins: what is in them, what breaks them, where they are.
func _mining() -> void:
	var M := preload("res://scripts/world/mining.gd")
	var HS := preload("res://scripts/world/harvestable.gd")
	var F := preload("res://scripts/world/forage.gd")
	GameState.reset_state()
	GameState.level = 5
	var vein := func(kind: String) -> StaticBody3D:
		var v := StaticBody3D.new()
		v.set_script(HS)
		v.setup("t_" + kind, kind, M.total(kind), 200.0, null)
		t.main.add_child(v)
		v.global_position = p.global_position + Vector3(2, 0, 2)
		return v
	var odd: Array = []
	for k: String in M.veins():
		for i: String in M.total(k):
			if not GameData.items.has(i):
				odd.append(i)
		if not t.main.streamer._defs.has(k):
			odd.append(k)
	t.check(odd.is_empty() and [M.power(""), M.power("stone_pick"), M.power("hunter_pick"), M.power("iron_pick"), M.power("elemental_pick"), M.power("aethersteel_pick"), M.power("iron_sword")] == [0, 1, 2, 2, 3, 4, 0], "picks go from soft rock to fallen stars %s" % [odd])
	var wrong: Array = []
	for pair: Array in [["ore", "", "stone_pick"], ["rich_ore", "stone_pick", "iron_pick"], ["drake_fossil", "stone_pick", "hunter_pick"], ["moonsilver_vein", "iron_pick", "elemental_pick"], ["fallen_star", "elemental_pick", "aethersteel_pick"]]:
		var v: StaticBody3D = vein.call(pair[0])
		var none: Dictionary = v.harvest(60.0, pair[1])
		var whole: bool = v.hp == 200.0
		var got := {}
		for i in 40:
			if v.hp > 0.0:
				var g: Dictionary = v.harvest(25.0, pair[2])
				for k: String in g:
					got[k] = int(got.get(k, 0)) + int(g[k])
		var first: String = M.total(pair[0]).keys()[0]
		if not none.is_empty() or not whole or int(got.get(first, 0)) < int(M.total(pair[0])[first]) - 1:
			wrong.append([pair, none, whole, got])
	t.check(wrong.is_empty(), "a vein does not give to a tool too soft for it, and gives all it has to the right one %s" % [wrong])
	var sums: Array = []
	for tool_: Array in [["", 8.0], ["stone_pick", 12.0], ["iron_pick", 22.0], ["aethersteel_pick", 36.0]]:
		var v: StaticBody3D = vein.call("rock")
		var n := GameState.count("stone")
		while v.hp > 0.0:
			v.harvest(tool_[1], tool_[0])
		sums.append(GameState.count("stone") - n)
	t.check(sums[0] >= 30 and sums[1] > sums[0] and sums[2] > sums[1] and sums[3] > sums[2], "any rock gives stone, and more to a better pick %s" % [sums])
	# magic
	var hard: Array = []
	for lv: int in [1, 9, 22]:
		GameState.level = lv
		hard.append(M.spell_power("stonebreak"))
	t.check(hard == [1, 2, 3] and M.spell_power("deepcall") == 4 and M.beast_power(5) == 1 and M.beast_power(40) == 4, "Stonebreak grows with you, Deepcall opens anything")
	var star: StaticBody3D = vein.call("fallen_star")
	star.global_position = p.global_position + Vector3(0, 0, -5)
	p._yaw = 0.0
	await t.frames(3)
	GameState.known["deepcall"] = true
	var cast := _cast("deepcall")
	t.check(cast and GameState.count("starmetal") >= 5 and GameState.senses.has("ore"), "Deepcall brings up a fallen star and shows the veins around (%d Starmetal)" % GameState.count("starmetal"))
	GameState.senses.erase("ore")
	# where
	var seen := {}
	var soon := {}
	for x in range(-5500, 5501, 110):
		for z in range(-5500, 5501, 110):
			var g: Dictionary = GameData.guild_at(x, z)
			if g.is_empty() or Vector2(x, z).length() > GameData.WORLD_RADIUS - 60.0:
				continue
			var y := GameData.height(x, z)
			var tier: int = F.tier_at(x, z, y, str(g.get("biome", "")))
			for d in 5:
				var k: String = M.turn("ore" if d < 3 else "rock", tier, F.country(g), y > 60.0, randf())
				seen[k] = int(seen.get(k, 0)) + 1
				if tier == 1:
					soon[k] = true
	t.check(seen.size() == 8 and not soon.has("moonsilver_vein") and not soon.has("rich_ore") and soon.has("streaked_rock") and int(seen["fallen_star"]) < int(seen["moonsilver_vein"]) and int(seen["moonsilver_vein"]) < int(seen["ore"]), "streaked rocks near home, rich veins farther out, the best at the edge of the world %s" % [seen])
	t.check(GameData.recipe_for("aethersteel")["needs"].has("moonsilver"), "aethersteel wants Moonsilver")
	# tempering
	GameState.reset_state()
	var pick := GameState.gain_gear("iron_pick", 1, 40.0)
	GameState.add_item("starmetal", 30, true)
	var cold := GameState.temper(pick)
	var fire := Node3D.new()
	fire.set_meta("station", "forge")
	fire.add_to_group("station")
	t.main.add_child(fire)
	fire.global_position = p.global_position + Vector3(1, 0, 0)
	var Smith := GameState.Smith
	var was: float = Smith.score(GameState.made[pick])
	var hot := GameState.temper(pick)
	var up: float = Smith.score(GameState.made[pick])
	var left := GameState.count("starmetal")
	GameState.temper(pick)
	GameState.temper(pick)
	var top := GameState.temper(pick)
	t.check(not cold and hot and up > was and left == 27 and GameState.quality(pick) == 4 and not top and (GameState.made[pick]["plus"] as Dictionary).size() == 3, "Starmetal at a forge makes a piece finer, up to Legendary")
	t.check(M.power(pick) == 3, "and a Legendary pick manages harder rock")
	fire.queue_free()
	GameState.reset_state()


## Magic for deeds: quests, guardians, explorer notes.
func _earned() -> void:
	GameState.reset_state()
	var ways := {}
	var bad: Array = []
	for id: String in GameData.spells:
		var e: Dictionary = GameData.spells[id].get("earned", {})
		var way: String = "start" if e.is_empty() and int(GameData.spells[id]["points"]) == 0 else ("points" if e.is_empty() else str(e.keys()[0]))
		ways[way] = int(ways.get(way, 0)) + 1
		if e.has("quest") and GameState.quest_def(e["quest"]).is_empty() or e.has("guardian") and not GameData.bosses.has(e["guardian"]):
			bad.append(id)
		if not e.is_empty() and (GameState.knows(id) or GameState.learn(id)):
			bad.append(id)
	t.check(bad.is_empty() and ways["start"] == 5 and ways["points"] >= 10 and ways["quest"] >= 14 and ways["guardian"] == 10, "spells come from the start, from points, from quests and from guardians %s %s" % [ways, bad])
	GameState.accept_quest(GameState.quest_def("first_steps"), "skyforge")
	GameState.add_item("thatch", 20, true)
	var key: String = GameState.active_quests.keys()[0]
	var says: String = t.main.hud.quest_reward(GameState.quest_def("first_steps"))
	t.check(GameState.turn_in(key) and GameState.knows("gather") and says.contains("Gathering Wind"), "the first quest teaches Gathering Wind, and says so (%s)" % says)
	GameState.earn_spell("guardian", "the_tempest_wyrm")
	t.check(GameState.knows("tempest") and not GameState.knows("great_wave") and GameState.engram_block("great_wave").contains("Hollow Mind"), "a guardian leaves its magic to whoever beats it")
	var who: String = GameData.notes_cfg["notes"][0]["guild"]
	for n: Dictionary in GameData.notes_cfg["notes"]:
		if n["guild"] == who:
			GameState.read_note(n["id"])
	t.check(GameState.knows("blink"), "one explorer's whole set of notes teaches Blink")
	GameState.known = {}
	GameState.save_game("slot3")
	GameState.reset_state()
	GameState.load_game("slot3")
	t.check(GameState.knows("gather") and GameState.knows("blink") and not GameState.knows("mend"), "deeds done before count in an old save")
	GameState.delete_save("slot3")
	GameState.reset_state()
	await t.frames(2)


## Everything can be found, made and finished (tests/audit.gd).
func _audit() -> void:
	var A := preload("res://tests/audit.gd")
	var bad: Array = A.run()
	t.check(bad.is_empty(), "audit: every item can be had, every recipe made, every quest finished (%d wrong) %s" % [bad.size(), bad.slice(0, 12)])
	p.global_position = Vector3(60, GameData.height(60, 60) + 1.0, 60)
	bad = A.craft_all(t, p)
	t.check(bad.is_empty(), "all %d recipes made at their station, worn or eaten (%d wrong) %s" % [GameData.recipes.size(), bad.size(), bad.slice(0, 12)])
	bad = A.finish_all()
	t.check(bad.is_empty(), "all %d guild quests run from the offer to the reward (%d wrong) %s" % [GameData.quests.size(), bad.size(), bad.slice(0, 12)])
	var S := preload("res://scripts/items/sources.gd")
	GameState.accept_quest(GameState.quest_def("skyforge_beetles"), "skyforge")
	t.check(preload("res://scripts/ui/compass.gd").quest_towns().size() == 1 and S.text("moonsilver").contains("Elemental Pick"), "the compass shows where a quest wants you, and the texts say where things are")
	# the drinks that hide you do so by themselves
	GameState.reset_state()
	var hare := _foe(p.global_position + Vector3(10, 0, 0))
	hare.set_physics_process(false)
	var plain := hare._player_dist()
	GameState.add_item("gloomcap_elixir", 1, true)
	GameState.eat("gloomcap_elixir")
	t.check(hare._player_dist() > plain * 1.9, "a Gloomcap Elixir hides you without any other veil")
	hare.queue_free()
	var menu: Control = t.main.hud.menu
	menu.branch = "food"
	menu.open("engrams")
	var tabs_ok: bool = menu.branch == "all" and not menu.cells.is_empty()
	for b: Array in menu.BRANCHES:
		if b[0] == "food":
			continue
		menu.branch = b[0]
		menu.open("engrams")
		tabs_ok = tabs_ok and menu.cells.size() == GameData.recipes.filter(func(r: Dictionary) -> bool: return not r.get("found", false) and (b[0] == "all" or str(r.get("branch", "")) == b[0])).size()
	menu.branch = "all"
	menu.close()
	t.check(tabs_ok, "every tab of the engrams page shows what it says")
	GameState.reset_state()


## The sliders of the settings: each moves what it says, both ways.
func _world_rules() -> void:
	var keep: Dictionary = Settings.values.duplicate()
	var real := Settings.path
	Settings.path = "user://rules_test.cfg"
	Settings.reset_rules()
	GameState.reset_state()
	p.global_position = Vector3(60, GameData.height(60, 60) + 1.0, 60)
	await t.frames(2)
	var Trade := preload("res://scripts/npc/trade.gd")
	var ewe := Creature.of("bell_ewe")
	ewe.setup("bell_ewe", 10)
	t.main.add_child(ewe)
	ewe.set_physics_process(false)
	ewe.global_position = p.global_position + Vector3(6, 0, 0)
	var pet := Creature.of("bell_ewe")
	pet.setup("bell_ewe", 10, {"species": "bell_ewe", "level": 10, "tamed": true, "maturity": 1.0, "points": {"hp": 2, "damage": 2, "speed": 2, "carry": 3}, "hp": 50.0})
	t.main.add_child(pet)
	pet.set_physics_process(false)
	pet.global_position = p.global_position + Vector3(9, 0, 0)
	var hut: Node = preload("res://scripts/player/building_system.gd").spawn_piece(t.main, "foundation", "stone", Transform3D(Basis(), p.global_position + Vector3(400, 0, 400)), Vector2i(9970, 9970), 0, "9970,9970,0,rules")
	# each returns a number that must grow in step with its slider (or shrink: -1)
	var tests := {
		"day_length": [-1, func() -> float: t.main.time_of_day = 0.5; return t.main.clock_rate()],
		"night_length": [-1, func() -> float: t.main.time_of_day = 0.05; return t.main.clock_rate()],
		"tame_hunger": [1, func() -> float: pet.food = 90.0; pet._eat_check = 9.0; pet._tick_hunger(1.0); return 90.0 - pet.food],
		"tame_time": [1, func() -> float: ewe.rules_moved(); return ewe.taming_needed],
		"breed_time": [-1, func() -> float: pet.gestation = 50.0; pet._tick_breeding(1.0); var d: float = 50.0 - pet.gestation; pet.gestation = -1.0; return d],
		"grow_time": [-1, func() -> float: pet.maturity = 0.5; pet._tick_breeding(1.0); var d: float = pet.maturity - 0.5; pet.maturity = 1.0; return d],
		"tame_regen": [1, func() -> float: pet.food = 90.0; pet.hp = 10.0; pet._calm_t = 60.0; pet._tick_healing(1.0); return pet.hp - 10.0],
		"tame_damage": [1, func() -> float: return pet.stat("damage")],
		"wild_health": [1, func() -> float: ewe.rules_moved(); return ewe.max_hp],
		"wild_damage": [1, func() -> float: return ewe.stat("damage")],
		"wild_regen": [1, func() -> float: ewe.hp = 10.0; ewe._calm_t = 60.0; ewe.target = null; ewe._tick_healing(1.0); return ewe.hp - 10.0],
		"raids": [1, func() -> float: t.main.keeper._tick = 99.0; t.main.keeper._raid_timer = 500.0; t.main.keeper._process(1.0); return 500.0 - t.main.keeper._raid_timer],
		"xp": [1, func() -> float: GameState.level = 40; GameState.xp = 0; GameState.gain_xp(100); return float(GameState.xp)],
		"harvest": [1, func() -> float: return GameState.walker_bonus("harvest")],
		"damage": [1, func() -> float: ewe.max_hp = 9000.0; ewe.hp = 9000.0; p._hit_creature(ewe, 10.0, 0.0); return 9000.0 - ewe.hp],
		"hunger": [1, func() -> float: GameState.food = 90.0; p._survival(1.0); return 90.0 - GameState.food],
		"regen": [1, func() -> float: GameState.food = 90.0; GameState.max_health = 500.0; GameState.health = 100.0; p._survival(1.0); return GameState.health - 100.0],
		"carry": [1, func() -> float: return GameState.max_carry()],
		"wear": [1, func() -> float: GameState.made["stone_pick"] = {"q": 0, "dur": 1.0}; GameState.wear_down("stone_pick", 0.01); return 1.0 - float(GameState.made["stone_pick"]["dur"])],
		"regrow": [1, func() -> float: return t.main.streamer.forage.minutes_back("carrot")],
		"prices": [1, func() -> float: return float(Trade.shelf_price("selwyn_thwaite", "storm_crystal") + Trade.shelf_price("selwyn_thwaite", "ember_scale"))],
		"decay": [1, func() -> float: hut.idle = 0.0; t.main.keeper._raid_timer = 500.0; t.main.keeper._tick = 0.0; t.main.keeper._process(0.0); return hut.idle],
		"mutation": [1, func() -> float:
			seed(77)                       # the same dice for all three
			var n := 0
			for i in 6000:
				n += int(int(Creature.inherit(pet, pet)["mutations"]) > 0)
			randomize()
			return float(n)],
		"wild_number": [1, func() -> float: return float(t.main.spawner.room())]}
	var keys: Array = []
	var wrong: Array = []
	for g: Dictionary in Settings.rule_groups():
		for r: Array in g["rules"]:
			keys.append(r[0])
			if not tests.has(r[0]) or str(r[5]).length() < 10 or float(r[2]) > 1.0 or float(r[3]) < 2.0:
				wrong.append("%s: not covered" % r[0])
				continue
			var plain: float = tests[r[0]][1].call()
			Settings.set_rule(r[0], 2.0)
			var twice: float = tests[r[0]][1].call()
			Settings.set_rule(r[0], 0.5)
			var half: float = tests[r[0]][1].call()
			Settings.set_rule(r[0], 1.0)
			var up: float = twice / plain if tests[r[0]][0] == 1 else plain / twice
			var down: float = plain / half if tests[r[0]][0] == 1 else half / plain
			var slack := 0.3 if r[0] == "mutation" else 0.06
			if absf(up - 2.0) > slack or absf(down - 2.0) > slack:
				wrong.append("%s: x2 gave %.2f, x0.5 gave 1/%.2f" % [r[0], up, down])
	ewe.rules_moved()
	t.check(wrong.is_empty() and keys.size() >= 20 and keys.size() == tests.size(), "%d world rules, each doubles and halves what it says %s" % [keys.size(), wrong])
	# hungry creatures: fewer feedings, as much food
	var feeds := func(h: float) -> Array:
		Settings.set_rule("tame_hunger", h)
		var c := Creature.of("bell_ewe")
		c.setup("bell_ewe", 10)
		t.main.add_child(c)
		c.set_physics_process(false)
		c.state = Creature.State.UNCONSCIOUS
		c.torpor = c.max_torpor
		GameState.inventory["oats"] = 200
		var n := 0
		while not c.tamed and n < 100:
			c.feed("oats")
			n += 1
		var used := 200 - GameState.count("oats")
		GameState.tames.erase(c)
		c.queue_free()
		return [n, used]
	var a: Array = feeds.call(1.0)
	var b: Array = feeds.call(3.0)
	var s_: Array = feeds.call(0.5)
	Settings.set_rule("tame_hunger", 1.0)
	t.check(b[0] < a[0] * 0.5 and s_[0] > a[0] * 1.7 and absi(b[1] - a[1]) <= 3 and absi(s_[1] - a[1]) <= 2, "a hungrier creature is won over in fewer feedings with as much food (feedings, pieces: x1 %s, x3 %s, x0.5 %s)" % [a, b, s_])
	# healing waits for the end of the fight
	ewe.hp = ewe.max_hp * 0.5
	ewe.take_damage(1.0, 0.0, null)
	var hurt := ewe.hp
	ewe.target = null
	for i in 9:
		ewe._tick_healing(1.0)
	var waits: bool = ewe.hp == hurt
	for i in 20:
		ewe._tick_healing(1.0)
	Settings.set_rule("wild_regen", 0.0)
	var healed := ewe.hp
	ewe._tick_healing(5.0)
	t.check(waits and healed > hurt and ewe.hp == healed, "wounds close ten seconds after the last blow, and never at 0")
	# no money machine
	Settings.set_rule("prices", 0.25)
	var shop: Dictionary = Trade.shop_of("tilda_thwaite")
	var cheap: bool = ["berries", "saffron", "aethersteel", "iron_sword"].all(func(id: String) -> bool: return Trade.offer(shop, id) < Trade.shelf_price("tilda_thwaite", id) or Trade.offer(shop, id) == 0)
	t.check(cheap, "nobody buys dearer than they sell, even at the lowest prices")
	# the page
	Settings.set_rule("prices", 1.0)
	Settings.set_rule("xp", 3.0)
	var hud: Node = t.main.hud
	hud.settings_tab = "world"
	hud.toggle_panel("settings")
	await t.frames(2)
	var sl: HSlider = hud.panel_body.find_child("Rule_xp", true, false).find_child("Slider", true, false) if hud.panel_body.find_child("Rule_xp", true, false) else null
	var all_: int = hud.panel_body.get_children().filter(func(c: Node) -> bool: return str(c.name).begins_with("Rule_")).size()
	var there: bool = sl != null and is_equal_approx(sl.value, 3.0) and all_ == keys.size()
	if sl:
		sl.value = 5.0
	Settings.values = {}
	Settings.load_settings()
	t.check(there and is_equal_approx(Settings.rule("xp"), 5.0), "the settings show all %d and remember them" % all_)
	hud.settings_tab = "game"
	hud.close_panel()
	Settings.host_rules = {"_": 1.0, "xp": 2.0}
	var guest: bool = Settings.rule("xp") == 2.0 and Settings.rule("harvest") == 1.0
	Settings.host_rules = {}
	t.check(guest, "guests play by the host's rules")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://rules_test.cfg"))
	Settings.path = real
	Settings.values = keep
	Settings.reset_rules()
	Settings.values = keep
	preload("res://scripts/player/building_system.gd").remove_piece(hut)
	GameState.tames.erase(pet)
	pet.queue_free()
	ewe.queue_free()
	t.main.time_of_day = 0.4
	GameState.reset_state()
	await t.frames(2)


## Near the Plaza live only gentle creatures, in it nobody hunts you, and tames
## leave you time to feed them.
func _easy_start() -> void:
	GameState.reset_state()
	var sp: Node = t.main.spawner
	var worst := {}
	var bare: Array = []
	var tod: float = t.main.time_of_day
	for hour: float in [0.5, 0.02]:
		t.main.time_of_day = hour
		for ring: Array in [[250.0, 16.0], [700.0, 24.0], [1300.0, 34.0], [2400.0, 999.0]]:
			for i in 160:
				var at := Vector3.RIGHT.rotated(Vector3.UP, i * 2.399) * float(ring[0])
				var g: Dictionary = GameData.guild_at(at.x, at.z)
				var id: String = sp.pick_species(g, at)
				if id == "":
					bare.append(at)
					continue
				worst[ring[0]] = maxf(float(worst.get(ring[0], 0.0)), float(GameData.species[id]["damage"]))
				if float(GameData.species[id]["damage"]) > float(ring[1]):
					bare.append(id)
	t.main.time_of_day = tod
	t.check(bare.is_empty() and float(worst[250.0]) <= 16.0 and float(worst[2400.0]) > 34.0, "gentle creatures near the Plaza, fierce ones far out, day and night %s %s" % [worst, bare.slice(0, 5)])
	var wolf := _foe(Vector3(30, GameData.height(30, 8) + 0.5, 8), "greycoat_wolf")
	wolf.set_physics_process(false)
	p.global_position = Vector3(26, GameData.height(26, 8) + 0.5, 8)
	wolf._calm_t = 60.0
	wolf.target = p
	wolf.state = Creature.State.CHASE
	wolf._attack_or_chase(5.0)
	var let_go: bool = wolf.target == null and wolf.state == Creature.State.WANDER and not wolf.bt_player_within(50.0)
	wolf._calm_t = 0.0
	t.check(let_go and wolf.bt_player_within(50.0), "nobody hunts you in the Plaza, unless you shoot from it")
	wolf.target = p
	GameState.health = 1.0
	p._respawn()
	await t.frames(2)
	t.check(GameState.health >= GameState.max_health * 0.79 and not is_instance_valid(wolf), "you wake in good shape, and what killed you is gone")
	var pet := Creature.of("bell_ewe")
	pet.setup("bell_ewe", 5, {"species": "bell_ewe", "level": 5, "tamed": true, "maturity": 1.0, "points": {"hp": 2, "damage": 1, "speed": 1, "carry": 0}})
	t.main.add_child(pet)
	pet.set_physics_process(false)
	pet.global_position = p.global_position + Vector3(900, 0, 0)
	var heard: Array = []
	var ear := func(text: String) -> void: heard.append(text)
	Events.message.connect(ear)
	var mins := 0.0
	while pet.state != Creature.State.DEAD and mins < 120.0:
		pet._tick_hunger(1.0)
		mins += 1.0 / 60.0
	Events.message.disconnect(ear)
	t.check(mins > 24.0 and mins < 60.0 and heard.any(func(m: String) -> bool: return m.contains("is starving. It eats plants")), "a creature left without food lasts %.0f minutes, and says so in time" % mins)
	pet.queue_free()
	p.global_position = Vector3(60, GameData.height(60, 60) + 1.0, 60)
	GameState.reset_state()
	await t.frames(3)


## In a crowd of tames E and the command keys do what you look at.
func _crowd() -> void:
	GameState.reset_state()
	p.global_position = Vector3(60, GameData.height(60, 60) + 0.2, 60)
	p._yaw = 0.0
	await t.frames(3)
	var here: Vector3 = p.global_position
	var fwd: Vector3 = (p._forward() * Vector3(1, 0, 1)).normalized()
	var side := Vector3(-fwd.z, 0, fwd.x)
	var kin: Array = []
	for off: Vector3 in [-fwd * 1.0, side * 1.1, -side * 1.2, fwd * 1.6 + side * 0.9, fwd * 6.0]:
		var c := Creature.of("bell_ewe")
		c.setup("bell_ewe", 3, {"species": "bell_ewe", "level": 3, "tamed": true, "maturity": 1.0, "points": {"hp": 1, "damage": 1, "speed": 0, "carry": 0}})
		t.main.add_child(c)
		c.set_physics_process(false)
		c.global_position = here + off
		GameState.tames.append(c)
		kin.append(c)
	var trough: Node3D = preload("res://scripts/player/building_system.gd").spawn_piece(t.main, "feeding_trough", "thatch", Transform3D(Basis(), here + fwd * 2.4), Vector2i(9971, 9971), 0, "9971,9971,0,crowd")
	var at_trough: bool = p.interact_target() == trough
	GameState.add_item("oats", 12, true)
	p.interact()
	t.check(at_trough and GameState.count("oats") == 0, "E fills the trough you look at, however many creatures crowd round you")
	t.check(p._nearest_tame(15.0) == kin[3], "a command goes to the creature in front of you, not to the one at your back")
	preload("res://scripts/player/building_system.gd").remove_piece(trough)
	await t.frames(2)
	kin[1].maturity = 0.4
	kin[1].wants_care = true
	p._yaw = atan2(-side.x, -side.z)
	await t.frames(3)
	var calls: bool = p.interact_target() == kin[1]
	p.interact()
	t.check(calls and not kin[1].wants_care and kin[1].imprint > 0.0, "a baby that calls for you comes first")
	for c: Creature in kin:
		GameState.tames.erase(c)
		c.queue_free()
	GameState.reset_state()
	await t.frames(3)


func _engrams() -> void:
	GameState.reset_state()
	var free_ := GameData.recipes.filter(func(r: Dictionary) -> bool: return int(r.get("points", 0)) == 0)
	t.check(free_.size() >= 8 and GameState.knows("fiber_chest") and not GameState.knows("wooden_club"), "you start knowing a few things (%d)" % free_.size())
	GameState.add_item("wood", 50, true)
	GameState.add_item("fiber", 50, true)
	GameState.add_item("stone", 50, true)
	t.check(not GameState.learn("wooden_club") and not GameState.craft("wooden_club"), "an unlearned engram can't be made")
	GameState.level = 2
	var pts := GameState.engram_points
	t.check(GameState.learn("wooden_club") and GameState.engram_points == pts - int(GameState.engram("wooden_club")["points"]) and GameState.craft("wooden_club"), "learned with points, then made")
	t.check(not GameState.learn("wooden_club") and not GameState.learn("iron_sword"), "not twice, and not above your level")
	GameState.level = 1
	pts = GameState.engram_points
	GameState.gain_xp(GameData.xp_for_level(1))
	t.check(GameState.level == 2 and GameState.engram_points == pts + GameState.points_for(2), "a level gives points (+%d)" % GameState.points_for(2))
	var total := 10
	for l in range(2, 41):
		total += GameState.points_for(l)
	var all_ := 0
	var groups := {}
	for r: Dictionary in GameData.recipes:
		if r.has("group") and groups.has(r["group"]):
			continue
		groups[r.get("group", "")] = true
		all_ += int(r.get("points", 0))
	for s: String in GameData.spells:
		all_ += int(GameData.spells[s]["points"])
	t.check(total > all_ * 0.3 and total < all_ * 0.8, "level 40 pays for a good part of all engrams, so you choose (%d of %d)" % [total, all_])


func _foe(at: Vector3, sp := "") -> Creature:
	var c := Creature.new()
	c.setup(sp if sp != "" else str(GameData.species.keys()[0]), 30)
	t.main.add_child(c)
	c.global_position = at
	c.max_hp = 100000.0
	c.hp = 100000.0
	c.calm_t = 600.0
	made.append(c)
	return c


func _ahead(d: float) -> Vector3:
	var f: Vector3 = p._forward()
	f.y = 0.0
	var at: Vector3 = p.global_position + f.normalized() * d
	return Vector3(at.x, GameData.height(at.x, at.z) + 0.2, at.z)


## Cast a spell right now, whatever it takes.
func _cast(id: String) -> bool:
	var m: Node = p.magic
	GameState.mana = 9999.0
	for r: String in Craft.def(id).get("reagents", {}):
		GameState.inventory[r] = maxi(GameState.count(r), 50)
	GameState.known[id] = true
	m.cds.clear()
	m.cancel()
	m.channel = {}
	if not m.start(id):
		return false
	m.casting["t"] = m.casting["total"]
	m._tick_cast(0.0)
	return m.last_error == ""


func _magic() -> void:
	var m: Node = p.magic
	GameState.reset_state()
	GameState.level = 30
	GameState.max_health = 100000.0
	GameState.health = 50000.0
	p._pitch = -0.12
	await t.frames(3)
	var missing: Array = []
	var tiers := {}
	for id: String in GameData.spells:
		if not m.has_method("_" + id) or preload("res://scripts/ui/item_icons.gd").glyph(id) == null:
			missing.append(id)
		tiers[GameData.spells[id]["tier"]] = int(tiers.get(GameData.spells[id]["tier"], 0)) + 1
	t.check(missing.is_empty() and GameData.spells.size() >= 40 and tiers.size() == 3, "every spell has an effect and an icon %s %s" % [tiers, missing])
	t.check(GameState.belt.size() == 5 and GameState.knows("kindle") and not GameState.knows("fly"), "five cantrips are known from the start")
	t.check(not m.start("fly"), "an unlearned spell can't be cast")
	GameState.mana = 0.0
	t.check(not m.start("kindle") and m.casting.is_empty(), "nor one there's no mana for")
	# casting takes its time, can break, and pays at the end
	GameState.known["bolt"] = true
	GameState.mana = 200.0
	var mana0 := GameState.mana
	t.check(m.start("bolt") and not m.casting.is_empty() and is_equal_approx(GameState.mana, mana0) and m.pace() < 0.6, "a sorcery takes time and slows you")
	var broke: int = m.broken
	m.jolted(GameState.max_health * 0.2)
	t.check(m.casting.is_empty() and m.broken == broke + 1 and is_equal_approx(GameState.mana, mana0), "a hard blow breaks it, and nothing is spent")
	m.start("bolt")
	for i in 90:
		await get_tree().physics_frame
		if m.casting.is_empty():
			break
	t.check(m.casting.is_empty() and GameState.mana < mana0 and m.cds.has("bolt") and int(GameState.mastery.get("bolt", 0)) == 1, "cast to the end: mana, cooldown, mastery")
	t.check(not m.start("bolt"), "it needs its rest first")
	# --- one after another
	var failed: Array = []
	var foe := _foe(_ahead(7.0))
	await t.frames(3)
	var hits := {}
	for id: String in ["kindle", "scorch_ray", "fireball", "conjure_water", "rime", "ice_lance", "winters_ring", "gust", "bolt", "chain_storm", "rootcage", "mana_dart", "sip", "drowse"]:
		foe.global_position = _ahead(7.0)
		foe.velocity = Vector3.ZERO
		foe.knock = Vector3.ZERO
		var hp := foe.hp
		var tor := foe.torpor
		if not _cast(id):
			failed.append(id + ": " + m.last_error)
			continue
		for i in 40:
			await get_tree().physics_frame
			if foe.hp < hp - 0.5 and (id != "drowse" or foe.torpor > tor):
				break
		if foe.hp >= hp and foe.torpor <= tor:
			failed.append(id + " did nothing")
		hits[id] = snappedf(hp - foe.hp, 0.1)
		foe.dots.clear()
		foe.torpor = 0.0
	t.check(failed.is_empty(), "attack spells hurt what you look at %s %s" % [hits, failed])
	foe.root_t = 0.0
	foe.slow_t = 0.0
	foe.set_meta("wet_until", 0)
	var other := _foe(foe.global_position + Vector3(3, 0, 0))
	await t.frames(2)
	foe.global_position = _ahead(7.0)
	other.global_position = foe.global_position + Vector3(2.5, 0, 0)
	var o0 := other.hp
	_cast("bolt")
	t.check(other.hp < o0, "lightning jumps to whoever stands near")
	m.soak(foe)
	t.check(m.wet(foe), "water soaks")
	m.burn(foe, 5.0)
	t.check(not m.wet(foe) and foe.dots.is_empty(), "fire on a wet thing only dries it")
	# weapon enchantments
	GameState.gain_gear("iron_sword", 0)
	GameState.equipped = "iron_sword"
	var edge_ok := true
	for id: String in ["burning_edge", "rimed_edge", "storm_edge", "leeching_edge"]:
		foe.global_position = _ahead(3.0)
		other.global_position = foe.global_position + Vector3(2.5, 0, 0)
		foe.dots.clear()
		foe.slow_t = 0.0
		o0 = other.hp
		GameState.health = 50000.0
		var before := [foe.dots.size(), foe.slow_t, other.hp, GameState.health]
		edge_ok = _cast(id) and str(GameState.enchants["weapon"]["id"]) == id and edge_ok
		m.edge(foe, 60.0)
		edge_ok = edge_ok and before != [foe.dots.size(), foe.slow_t, other.hp, GameState.health]
	t.check(edge_ok, "each of the four blades does its own thing to a hit")
	var shines := func() -> bool:
		return p.body.grip.find_children("*", "MeshInstance3D", true, false).any(func(x: Node) -> bool: return not x.is_queued_for_deletion() and (x as MeshInstance3D).material_overlay != null)
	var lit: bool = shines.call()
	GameState.enchants.erase("weapon")
	Events.gear_changed.emit()
	t.check(lit and not shines.call(), "an enchanted weapon shines until the spell runs out")
	GameState.gear = {}
	_cast("ironbark")
	t.check(GameState.armor() >= 60.0, "Ironbark is worth armor")
	# land and matter
	var trees := get_tree().get_nodes_in_group("harvestable").filter(func(h: Node) -> bool: return Craft.is_tree(h))
	var rocks := get_tree().get_nodes_in_group("harvestable").filter(func(h: Node) -> bool: return Craft.is_rock(h))
	var got_ok := true
	for pair: Array in [["timberfall", trees, "wood"], ["stonebreak", rocks, "stone"]]:
		if (pair[1] as Array).is_empty():
			got_ok = false
			continue
		var h: Node3D = pair[1][0]
		p.global_position = h.global_position + Vector3(4, 1, 0)
		p._yaw = atan2(p.global_position.x - h.global_position.x, p.global_position.z - h.global_position.z)
		await t.frames(4)
		var n0 := GameState.inventory.duplicate()
		got_ok = _cast(pair[0]) and GameState.inventory != n0 and got_ok
	t.check(got_ok, "Timberfall and Stonebreak bring in wood and stone from where you stand")
	# a bandit under Subdue changes sides
	var Bandit := load("res://scripts/creatures/bandit.gd")
	GameState.tames = []
	var band: Array = []
	for i in 5:
		var b: Creature = Creature.of("bandit_thug" if i < 4 else "bandit_king")
		b.setup("bandit_thug" if i < 4 else "bandit_king", 20)
		t.main.add_child(b)
		b.set_physics_process(false)
		b.global_position = p.global_position + Vector3(6 + i, 0, 0)
		band.append(b)
	m.channel = {"id": "subdue", "c": band[0], "t": 5.0, "tick": 0.0}
	for i in 60:
		m._tick_channel(0.1)
	t.check(band[0].tamed and band[0].nickname != "" and GameState.tames.has(band[0]) and band[0].state == Creature.State.FOLLOW and m.channel.is_empty(), "Subdue wins a bandit over: %s" % band[0].display_name())
	var bs: Dictionary = band[0].to_save()
	var again: Creature = Creature.of(str(bs["species"]))
	again.setup(str(bs["species"]), int(bs["level"]), bs)
	t.main.add_child(again)
	t.check(again.tamed and again.nickname == band[0].nickname and again.look_seed == band[0].look_seed and again.is_in_group("bandit"), "a sworn blade comes back from a save as themselves")
	again.queue_free()
	# one who gave up
	band[1]._give_up()
	band[1].global_position = p.global_position + Vector3(1.5, 0, 0)
	band[0].global_position = p.global_position + Vector3(30, 0, 0)
	GameState.coins = 0
	t.check(p.interact_target() == band[1] and p.interact_prompt().begins_with("Take on the bandit thug for"), "a beaten bandit can be hired (%s)" % p.interact_prompt())
	p.interact()
	t.check(not band[1].tamed, "not for nothing")
	GameState.coins = 1000
	p.interact()
	t.check(band[1].tamed and GameState.coins == 1000 - band[1].price(), "for %d tallies they are yours" % band[1].price())
	band[2].look_seed = band[0].look_seed
	t.check(band[2].recruit() and band[2].nickname != band[0].nickname and not band[3].recruit() and Bandit.sworn_count() == 3, "three will follow you, no more")
	t.check(not band[4].recruit(), "the Bandit King bows to nobody")
	var before_ := GameState.coins
	band[3].take_damage(1e6, 0.0, p)
	t.check(GameState.coins > before_, "a bandit's purse is yours (%d tallies)" % (GameState.coins - before_))
	for b: Creature in band:
		GameState.tames.erase(b)
		b.queue_free()
	m.channel = {}
	await t.frames(2)
	foe.global_position = p.global_position + Vector3(0, 0, 200)
	other.global_position = p.global_position + Vector3(0, 0, 204)
	p._pitch = -0.5
	for c: Creature in m.foes(p.global_position, 60.0):      # nothing wild in the line of sight
		c.global_position += Vector3(0, 0, 200)
	await t.frames(4)
	t.check(_cast("kindle") and GameState.near_station("campfire") and m.fires.size() == 1, "Kindle on the ground is a fire to cook at")
	GameState.stamina = 10.0
	t.check(_cast("conjure_water") and (m.fires.is_empty() or GameState.stamina > 10.0), "water puts it out, or quenches you")
	GameState.add_item("metal_ore", 9, true)
	var ing := GameState.count("metal_ingot")
	var ore0 := GameState.count("metal_ore")
	t.check(_cast("smelt") and GameState.count("metal_ingot") == ing + mini(ore0, 40) / 2, "Smith's Breath turns ore into ingots without a forge")
	GameState.gain_gear("hide_feet", 0)
	GameState.gear["feet"] = "hide_feet"
	GameState.made["hide_feet"]["dur"] = 0.1
	GameState.equipped = ""
	t.check(_cast("set_right") and GameState.durability("hide_feet") > 0.5, "Set Right mends gear")
	# the walker
	p.global_position = Vector3(60, GameData.height(60, 60) + 1.0, 60)
	await t.frames(10)
	var y0 := p.global_position.y
	t.check(_cast("fly") and m.flying, "Fly lifts you")
	for i in 30:
		await get_tree().physics_frame
	var up := p.global_position.y - y0
	var mana1 := GameState.mana
	await t.frames(20)
	t.check(up > 1.0 and GameState.mana < mana1, "and you stay up, on mana (%.1f m)" % up)
	m.start("fly")
	t.check(not m.flying and m.feather_t > 0.0, "cast again to come down softly")
	var from := p.global_position
	GameState.health = 100.0
	t.check(_cast("blink") and p.global_position.distance_to(from) > 3.0, "Blink (%.0f m)" % p.global_position.distance_to(from))
	t.check(_cast("mend") and GameState.health > 100.0, "Mend heals")
	var easy: Array = []
	for id: String in ["featherfall", "glowmote", "quicken", "rejuvenate", "veil", "stone_wall", "dread", "recall"]:
		if not _cast(id):
			easy.append(id + ": " + m.last_error)
	t.check(easy.is_empty() and GameState.companion_bonus("swift") > 1.2 and GameState.veil_t >= 0.0 and m.regen_t > 0.0 and t.main.get_node_or_null("StoneWall") != null, "the rest of the sorceries work %s" % [easy])
	# --- high magic
	await t.frames(5)
	p._pitch = -0.12
	await t.frames(3)
	foe.global_position = _ahead(9.0)
	foe.hp = 100000.0
	foe.root_t = 30.0
	await t.frames(2)
	var big: Array = []
	for id: String in ["falling_star", "tempest", "great_wave", "worldshake"]:
		foe.global_position = _ahead(9.0)
		foe.knock = Vector3.ZERO
		foe.root_t = 30.0
		var hp := foe.hp
		if not _cast(id):
			big.append(id + ": " + m.last_error)
			continue
		for i in 200:
			await get_tree().physics_frame
			if foe.hp < hp - 20.0:
				break
		if foe.hp >= hp - 20.0:
			big.append(id + " did nothing")
		for z: Dictionary in m.zones:
			if z["node"]:
				(z["node"] as Node).queue_free()
		m.zones.clear()
	t.check(big.is_empty(), "star, storm, wave and earthquake all land %s" % [big])
	foe.global_position = _ahead(9.0)
	foe.hp = 100000.0
	GameState.max_health = 100000.0
	GameState.health = 1000.0
	t.check(_cast("drain_life") and not m.channel.is_empty(), "Drain Life joins you")
	await t.frames(45)
	t.check(foe.hp < 100000.0 and GameState.health > 1000.0, "it runs from them to you (%.0f)" % (GameState.health - 1000.0))
	m.channel = {}
	foe.torpor = 0.0
	foe.global_position = _ahead(9.0)
	t.check(_cast("subdue") and not m.channel.is_empty(), "Subdue leans on a will")
	for i in 260:
		await get_tree().physics_frame
		if m.channel.is_empty():
			break
	t.check(foe.state == Creature.State.UNCONSCIOUS and foe.taming >= foe.taming_needed * 0.32, "it folds, a third of the way to tame")
	var x: Creature = other
	x.state = Creature.State.WANDER
	t.check(_cast("slow_time") and Creature.time_rate < 0.5 and x.time_mult() < 0.5, "Slow Time slows everything but you")
	m._tick_self(30.0)
	t.check(Creature.time_rate == 1.0, "and wears off")
	_cast("second_breath")
	GameState.health = 0.0
	var here := p.global_position
	p._respawn()
	t.check(GameState.health > 0.0 and p.global_position == here and not GameState.enchants.has("soul"), "Second Breath: death is refused once")
	m.casting = {}
	for c in made:
		if is_instance_valid(c):
			c.queue_free()
	made.clear()
	await t.frames(2)


func _menu() -> void:
	GameState.reset_state()
	var hud: Node = t.main.hud
	var menu: Control = hud.menu
	hud.close_panel()
	GameState.gain_gear("hide_chest", 1)
	GameState.gain_gear("fiber_chest", 0)
	GameState.add_item("berries", 5, true)
	GameState.add_item("wood", 40, true)
	hud.toggle_panel("inventory")
	await t.frames(2)
	t.check(menu.visible and hud.busy() and menu.cells.size() == 4 and menu.doll_body != null and menu.tab_row.get_child_count() >= 8, "the inventory page: what you carry, and you")
	menu.cells["hide_chest"].pressed.emit()
	for i in 3:                         # the page is drawn anew on drawn frames
		await t.get_tree().process_frame
	t.check(GameState.worn("chest") == "hide_chest" and menu.doll_body.get("worn") == null or menu.doll_body.worn.has("chest"), "a click puts it on, and the figure wears it")
	menu.show_tip(menu.cells["fiber_chest"], "fiber_chest")
	t.check(menu.tip != null and menu.tip.get_child_count() == 2, "hovering shows it beside what you wear")
	menu._drop("wood", false)
	menu._drop("wood", true)
	var sacks := get_tree().get_nodes_in_group("dropped_sack")
	t.check(GameState.count("wood") == 0 and sacks.size() == 1 and int(sacks[0].contents["wood"]) == 40, "dropped things wait in a sack")
	sacks[0].interact(p)
	t.check(GameState.count("wood") == 40, "and can be picked up again")
	GameState.set_quick(1, "berries")
	t.check(GameState.eat_quick(1) and GameState.count("berries") == 4, "food on a quick key")
	menu.filter = "food"
	menu.refresh()
	t.check(menu.cells.size() == 1 and menu.cells.has("berries"), "filters")
	menu.filter = "all"
	var orders := {}
	for s: String in menu.SORTS:
		menu.sort = s
		orders[str(menu._carried())] = true
	menu.sort = "type"
	t.check(orders.size() >= 3, "sorts (%d ways)" % orders.size())
	GameState.level = 2
	hud.toggle_panel("engrams")
	await t.frames(2)
	menu._pick("engrams", "wooden_club")
	await t.frames(1)
	var lb: Button = menu.body.find_child("Learn", true, false)
	t.check(menu.tab == "engrams" and menu.cells.size() == GameData.recipes.filter(func(r: Dictionary) -> bool: return not r.get("found", false)).size() and lb != null and not lb.disabled, "the engram page shows all %d (dishes are found, not learned)" % menu.cells.size())
	lb.pressed.emit()
	t.check(GameState.knows("wooden_club"), "and teaches one")
	hud.toggle_panel("spells")
	await t.frames(2)
	t.check(menu.cells.size() == GameData.spells.size(), "the spell page shows all %d" % GameData.spells.size())
	GameState.known["gust"] = true
	menu.place_spell(0, "gust")
	menu.place_spell(1, "gust")
	t.check(GameState.belt[1] == "gust" and GameState.belt.count("gust") == 1, "a spell has one place on the wheel")
	menu.step_tab(1)
	t.check(menu.tab == "engrams", "shoulder buttons turn the page")
	hud.toggle_panel("quests")
	t.check(hud.panel.visible and hud._panel_mode == "quests" and menu.visible, "the quest log is one of the tabs")
	menu.open("map")
	t.check(hud.world_map_open() and not hud.panel.visible, "so is the map")
	hud.close_panel()
	t.check(not menu.visible and not hud.world_map_open() and not hud.busy(), "closing it closes everything")
	hud.spells.set_wheel(true)
	hud.spells._aim = Vector2(60, 0)
	t.check(hud.spells.pointed() == 2, "the wheel points right at its third place")
	hud.spells.set_wheel(false)


func _people() -> void:
	var cuts := {}
	var beards := {}
	var widths := {}
	var sizes := {}
	var wrong: Array = []
	for f in DirAccess.get_files_at("res://data/towns"):
		if not f.ends_with(".json"):
			continue
		for q: Dictionary in GameData._load("towns/" + f)["people"]:
			var lk: Dictionary = q["look"]
			cuts[lk.get("cut", "?")] = true
			beards[lk.get("beard", "")] = true
			widths[lk.get("w", 1.0)] = true
			sizes[q["size"]] = true
			if not Wardrobe.HAIR.has(lk.get("cut", "?")) or not Wardrobe.BEARDS.has(lk.get("beard", "")):
				wrong.append(q["id"])
			if lk.has("beard") and (float(q["size"]) < 0.8 or str(lk["model"]).ends_with("feminine")):
				wrong.append(q["id"])
	t.check(wrong.is_empty() and cuts.size() >= 13 and beards.size() == Wardrobe.BEARDS.size() and widths.size() >= 6 and sizes.size() > 15, "residents differ: %d haircuts, %d beards, %d builds, %d heights %s" % [cuts.size(), beards.size(), widths.size(), sizes.size(), wrong])
	if not SB.available():
		return
	var empty: Array = []
	for model: String in ["character-medium", "character-feminine"]:
		for cut: String in Wardrobe.HAIR:
			var b: Node3D = SB.create({"model": model, "skin": "#c98a62", "hair": "#3b2416", "tunic": "#556677", "pants": "#333333", "cut": cut, "beard": "long" if model.ends_with("medium") else "", "w": 1.26})
			add_child(b)
			b.build(Color.WHITE)
			if (cut != "bald" and b.hair_node == null) or (model.ends_with("medium") and b.beard_node == null):
				empty.append(model + " " + cut)
			b.free()
	t.check(empty.is_empty(), "every haircut and beard grows on a head %s" % [empty])


func _save() -> void:
	GameState.reset_state()
	GameState.gain_gear("plate_chest", 4)
	GameState.equip("plate_chest")
	GameState.made["plate_chest"]["dur"] = 0.4
	GameState.known["bolt"] = true
	GameState.belt = ["bolt", "kindle"]
	GameState.mastery["bolt"] = 12
	GameState.engram_points = 7
	GameState.quick[2] = "berries"
	GameState.enchants["weapon"] = {"id": "rimed_edge", "t": 99.0}
	var slot := GameState.current_slot
	GameState.current_slot = "geartest"
	GameState.save_game()
	var path := ProjectSettings.globalize_path(GameState.save_path("geartest")) if GameState.has_method("save_path") else ""
	GameState.reset_state()
	var clean := GameState.gear.is_empty() and GameState.engram_points == 10
	GameState.load_game()
	t.check(clean and GameState.worn("chest") == "plate_chest" and GameState.quality("plate_chest") == 4 and is_equal_approx(GameState.durability("plate_chest"), 0.4)
		and GameState.knows("bolt") and GameState.belt == ["bolt", "kindle"] and Craft.rank("bolt") == 1 and GameState.engram_points == 7
		and GameState.quick[2] == "berries" and GameState.enchants.has("weapon"), "gear, engrams, spells and enchantments survive a save")
	GameState.current_slot = slot
	if path != "":
		DirAccess.remove_absolute(path)
	GameState.reset_state()
	GameState.level = 12
	GameState._old_save_engrams()
	t.check(GameState.knows("metal_ingot") and not GameState.knows("plate_chest") and GameState.engram_points > 100, "a save from before engrams keeps what its level could make, and gets its points")
	GameState.reset_state()
