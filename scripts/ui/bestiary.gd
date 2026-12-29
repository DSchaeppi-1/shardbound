extends RefCounted
## M20 Bestiary: a journal page per species you've met (GameState.species_seen,
## saved). Opened from the quest log (J). Each page has a live 3D portrait - the
## species' own skinned body turning slowly in a SubViewport - and what you've
## learned: temperament, diet, favourite food, where it lives, how many tamed.

const PORTRAIT := Vector2i(260, 220)


static func districts_of(sid: String) -> Array:
	var out: Array = []
	for g in GameData.guilds:
		if (g.get("creatures", []) as Array).has(sid):
			out.append(str(g["name"]))
	return out


static func tamed_count(sid: String) -> int:
	var n := 0
	for t in GameState.tames:
		if is_instance_valid(t) and t.species_id == sid:
			n += 1
	return n


## Fill `body` (the HUD panel body) with the bestiary, `sel` = selected species.
static func fill(hud: Node, body: Control, sel: String) -> void:
	var seen: Array = GameState.species_seen.filter(func(s): return GameData.species.has(s))
	hud.panel_body.add_child(hud._label("Species met: %d / %d" % [seen.size(), GameData.species.size()], 16, Color(1, 0.9, 0.5)))
	if seen.is_empty():
		hud.panel_body.add_child(hud._label("You haven't met any creatures yet. Walk out of the Plaza.", 14))
		return
	if sel == "" or not seen.has(sel):
		sel = seen[0]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	body.add_child(row)
	var list := VBoxContainer.new()
	list.custom_minimum_size = Vector2(190, 0)
	for sid in seen:
		var b := Button.new()
		b.text = str(GameData.species[sid].get("name", sid))
		b.toggle_mode = true
		b.button_pressed = sid == sel
		var sidc: String = sid
		b.pressed.connect(func(): hud.bestiary_sel = sidc; hud.toggle_panel("bestiary"); hud.toggle_panel("bestiary"))
		list.add_child(b)
	row.add_child(list)
	var page := VBoxContainer.new()
	page.custom_minimum_size = Vector2(380, 0)
	row.add_child(page)
	var d: Dictionary = GameData.species[sel]
	page.add_child(hud._label(str(d.get("name", sel)), 22, Color(1, 0.88, 0.55)))
	page.add_child(_portrait(sel))
	var facts := [
		["Temperament", str(d.get("temperament", "?")).capitalize()],
		["Diet", "%s - favourite: %s" % [str(d.get("diet", "?")).capitalize(), GameData.item_name(str(d.get("favorite_food", "?")))]],
		["Lives in", ", ".join(districts_of(sel)) if not districts_of(sel).is_empty() else "the wilds"],
		["Size", "%.1f" % float(d.get("size", 1.0))],
		["Rideable", "yes - craft a %s" % GameData.item_name("saddle_" + sel) if d.get("rideable", false) else "no"],
		["Yields", ", ".join((d.get("harvest", {}) as Dictionary).keys().map(func(k): return GameData.item_name(k)))],
		["Element", str(GameData.mana_cfg.get("elements", {}).get(str(d.get("element", "")), {}).get("name", "-"))],
		["Attacks", attacks_text(d)],
		["Ability", ability_text(d)],
		["Companion bonus", synergy_text(d)],
		["Tamed by you", str(tamed_count(sel))],
	]
	for f in facts:
		var l: Label = hud._label("%s:  %s" % [f[0], f[1]], 14)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.custom_minimum_size = Vector2(380, 0)
		page.add_child(l)
	if d.has("note"):   # M21 field note (docs/BESTIARY.md)
		var fn: Label = hud._label("\"%s\"" % str(d["note"]), 14, Color(0.85, 0.8, 0.68))
		fn.autowrap_mode = TextServer.AUTOWRAP_WORD
		fn.custom_minimum_size = Vector2(380, 0)
		page.add_child(fn)


## A small 3D stage: the species' body (skin, fur, extras) on a turntable.
static func _portrait(sid: String) -> Control:
	var box := SubViewportContainer.new()
	box.name = "Portrait"
	box.stretch = true
	box.custom_minimum_size = Vector2(PORTRAIT)
	var vp := SubViewport.new()
	vp.size = PORTRAIT
	vp.own_world_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	box.add_child(vp)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.07, 0.08, 0.11)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.58, 0.65)
	e.ambient_light_energy = 0.6
	env.environment = e
	vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.7, 0.6, 0)
	sun.light_energy = 1.6
	vp.add_child(sun)
	var d: Dictionary = GameData.species[sid]
	var turn := Node3D.new()
	turn.name = "Turntable"
	vp.add_child(turn)
	var body := CreatureBody.new()
	var c: Array = d.get("color", [0.5, 0.5, 0.5])
	var a: Array = d.get("accent", [0.8, 0.8, 0.8])
	body.leg_mult = float(d.get("leg_scale", 1.0))
	body._carnivore = str(d.get("diet", "")) == "carnivore"
	body.fierce = preload("res://scripts/creatures/creature_body.gd").fierceness(d)
	body.night_eyes = str(d.get("active", "any")) == "night" and body.fierce > 0.3
	body.shape = d.get("shape", {})
	body.setup(str(d.get("body", "quad")), Color(c[0], c[1], c[2]), Color(a[0], a[1], a[2]), 1.0)
	body.add_extras(d.get("extras", []))
	body.apply_skin(d.get("skin", {}), 1.0)
	if float(d.get("fur", 0.0)) > 0.0:
		body.add_fur(float(d["fur"]))
	turn.add_child(body)
	preload("res://scripts/creatures/smooth_body.gd").attach(body, sid)   # same smooth skin as in the world
	var cam := Camera3D.new()
	cam.fov = 40.0
	cam.position = Vector3(0, 1.3, 3.9) * clampf(1.0 + (body.leg_mult - 1.0) * 0.5, 1.0, 1.6)
	vp.add_child(cam)
	cam.look_at_from_position(cam.position, Vector3(0, 0.9 * clampf(body.leg_mult, 1.0, 2.0), 0), Vector3.UP)
	var tw := turn.create_tween().set_loops()
	tw.tween_property(turn, "rotation:y", TAU, 12.0).from(0.0)
	return box



## M23: "Bite, Claw Rake, Tail Slam".
static func attacks_text(d: Dictionary) -> String:
	var names: Array = []
	for m in d.get("moves", []):
		names.append(str(GameData.move_def(str(m)).get("name", m)))
	return ", ".join(names) if not names.is_empty() else "Bite"


## "Fire Breath (25 mana, N) - a cone of flame ..."
static func ability_text(d: Dictionary) -> String:
	var a := GameData.ability_def(str(d.get("ability", "")))
	if a.is_empty():
		return "-"
	var cost := "%d mana" % int(a.get("mana", 0)) if int(a.get("mana", 0)) > 0 else "free"
	if a.has("drain"):
		cost += " + %.0f/s" % float(a["drain"])
	return "%s (%s, N) - %s" % [a.get("name", ""), cost, a.get("desc", "")]


## "+60% fibre, +50% carry weight (ridden or following)".
static func synergy_text(d: Dictionary) -> String:
	var names: Dictionary = GameData.combat_cfg.get("synergy_names", {})
	var parts: Array = []
	var syn: Dictionary = d.get("synergy", {})
	for k in syn:
		var v := float(syn[k])
		var label := str(names.get(k, ""))
		if label == "" and str(k).begins_with("loot_"):
			label = GameData.item_name(str(k).substr(5)) + " from kills"
		elif label == "" and str(k).begins_with("harvest_"):
			label = GameData.item_name(str(k).substr(8))
		parts.append("%s%d%% %s" % ["+" if v >= 1.0 else "-", int(round(absf(v - 1.0) * 100.0)), label if label != "" else k])
	return (", ".join(parts) + " (ridden or following)") if not parts.is_empty() else "-"
