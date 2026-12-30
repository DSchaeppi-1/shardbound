extends StaticBody3D
## Guardian Cache: the glowing chest a defeated boss leaves behind. Contents are
## rolled from data/loot.json; press E to collect everything.

var boss_id := ""
var contents: Dictionary = {}   # item id -> count


## Rolls a boss's loot table. First kills add the boss trophy.
static func roll(bid: String, first_kill: bool, rng: RandomNumberGenerator) -> Dictionary:
	var out := {}
	var def: Dictionary = GameData.loot.get("default", {})
	var own: Dictionary = GameData.loot.get("bosses", {}).get(bid, {})
	for table: Dictionary in [def, own]:
		var g: Dictionary = table.get("guaranteed", {})
		for id in g:
			out[id] = int(out.get(id, 0)) + int(g[id])
	var pool: Array = def.get("pool", []) + own.get("pool", [])
	var total := 0.0
	for e: Dictionary in pool:
		total += float(e.get("weight", 1))
	for r in int(own.get("rolls", def.get("rolls", 0))):
		var pick := rng.randf() * total
		for e: Dictionary in pool:
			pick -= float(e.get("weight", 1))
			if pick <= 0.0:
				var n := rng.randi_range(int(e.get("min", 1)), int(e.get("max", 1)))
				out[e["item"]] = int(out.get(e["item"], 0)) + n
				break
	if first_kill and GameData.items.has(bid + "_trophy"):
		out[bid + "_trophy"] = 1
	return out


func setup(bid: String, items: Dictionary, tint: Color) -> void:
	boss_id = bid
	contents = items
	add_to_group("interactable")
	add_to_group("loot_cache")
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.3, 0.22, 0.15)
	var glow := StandardMaterial3D.new()
	glow.albedo_color = tint
	glow.emission_enabled = true
	glow.emission = tint
	glow.emission_energy_multiplier = 2.5
	var box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.8, 1.0, 1.2)
	box.mesh = bm
	box.material_override = wood
	box.position.y = 0.5
	add_child(box)
	var band := MeshInstance3D.new()
	var bb := BoxMesh.new()
	bb.size = Vector3(1.9, 0.15, 1.3)
	band.mesh = bb
	band.material_override = glow
	band.position.y = 0.85
	add_child(band)
	var l := OmniLight3D.new()
	l.light_color = tint
	l.light_energy = 3.0
	l.omni_range = 10.0
	l.position.y = 2.0
	add_child(l)
	var lab := Label3D.new()
	lab.text = "Guardian Cache\n[E] collect"
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.font_size = 40
	lab.pixel_size = 0.006
	lab.outline_size = 8
	lab.position.y = 2.2
	add_child(lab)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = bm.size
	cs.shape = shape
	cs.position.y = 0.5
	add_child(cs)
	FX.loot_pillar(self, "legendary" if contents.has(bid + "_trophy") else "epic")


func interact_label() -> String:
	return "Open the Guardian Cache"


func interact(_player: Node) -> void:
	var n := 0
	for id in contents:
		var m := 1.0 + (GameState.set_bonus("loot_bonus") if int(contents[id]) > 1 else 0.0)
		GameState.give(id, roundi(int(contents[id]) * m), 30.0)
		n += int(contents[id])
	Events.say("Guardian Cache: collected %d items" % n)
	FX.play("tame", global_position + Vector3.UP, 1.5)
	GameState.gain_coins(roundi(350.0 * (1.0 + GameState.set_bonus("loot_bonus"))), "of old coin")
	contents.clear()
	queue_free()
