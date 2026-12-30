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
	_engrams()
	await _magic()
	await _menu()
	_people()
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
	GameState.gain_gear("hide_chest", 3)
	t.check(GameState.count("hide_chest") == 1 and is_equal_approx(GameState.armor(), plain * 1.5), "a finer piece replaces the one you had, and protects better")
	GameState.gain_gear("hide_chest", 1)
	t.check(GameState.quality("hide_chest") == 3, "a poorer one doesn't")
	p.invuln = 0.0
	p.ward_t = 0.0
	p.ward_hp = 0.0
	GameState.health = GameState.max_health
	var h0 := GameState.health
	p.take_damage(20.0, 0.0, null)
	t.check(absf((h0 - GameState.health) - 20.0 * GameState.armor_mult()) < 0.6 and GameState.durability("hide_chest") < 1.0, "a hit is weakened by armor and wears it (lost %.1f of 20)" % (h0 - GameState.health))
	GameState.made["hide_chest"]["dur"] = 0.0
	t.check(is_equal_approx(GameState.armor(), plain * 0.75) and not GameState.repair("hide_chest"), "worn out it is half as good; repairs cost materials")
	for k: String in GameState.repair_cost("hide_chest"):
		GameState.add_item(k, 50, true)
	t.check(GameState.repair("hide_chest") and is_equal_approx(GameState.armor(), plain * 1.5), "repaired as good as new")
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
		odds[GameState.roll_quality(0)] += 1
	t.check(odds[0] > 2200 and odds[1] > odds[2] and odds[2] > odds[3] and odds[3] > odds[4], "finer work is rarer %s" % [odds])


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
	for r: Dictionary in GameData.recipes:
		all_ += int(r.get("points", 0))
	for s: String in GameData.spells:
		all_ += int(GameData.spells[s]["points"])
	t.check(total > all_ * 0.55 and total < all_ * 1.15, "level 40 pays for most engrams, not all (%d of %d)" % [total, all_])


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
	# a bandit can be held and hurt, never tamed
	var thug: Creature = load("res://scripts/creatures/bandit.gd").new()
	t.main.add_child(thug)
	thug.setup("bandit_thug", 20)
	thug.set_physics_process(false)
	thug.global_position = p.global_position + Vector3(6, 0, 0)
	var thug_hp := thug.hp
	m.channel = {"id": "subdue", "c": thug, "t": 5.0, "tick": 0.0}
	m._tick_channel(0.1)
	t.check(thug.hp < thug_hp and thug.root_t > 0.0 and thug.state != Creature.State.UNCONSCIOUS and is_finite(thug.torpor), "Subdue holds and hurts a bandit, who is never tamed")
	m.channel = {}
	thug.queue_free()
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
	await t.frames(3)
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
	t.check(menu.tab == "engrams" and menu.cells.size() == GameData.recipes.size() and lb != null and not lb.disabled, "the engram page shows all %d" % GameData.recipes.size())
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
