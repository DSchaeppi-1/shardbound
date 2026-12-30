extends RefCounted
## Veins: what is in a rock, what it takes to break it and what they look like.
## The numbers are in data/mining.json.

static var _doc := {}
static var _last_said := 0
const BEAST := 0.14                # a beast that shatters a node picks up this much of it


static func doc() -> Dictionary:
	if _doc.is_empty():
		_doc = GameData._load("mining.json")
	return _doc


static func veins() -> Dictionary:
	return doc()["veins"]


static func is_vein(kind: String) -> bool:
	return veins().has(kind)


## More than plain rock: what ore senses show and what gets a name in the world.
static func is_ore(kind: String) -> bool:
	return veins().has(kind) and int(veins()[kind]["hard"]) > 0


static func hard(kind: String) -> int:
	return int(veins().get(kind, {}).get("hard", 0))


static func total(kind: String) -> Dictionary:
	return veins().get(kind, {}).get("total", {})


static func title(kind: String) -> String:
	return str(veins().get(kind, {}).get("name", kind.capitalize()))


static func color(kind: String) -> Color:
	var v := str(veins().get(kind, {}).get("vein", ""))
	return Color.html(str(doc()["colors"][v][0])) if v != "" else (Color(0.4, 0.85, 1.0) if kind == "crystal" else Color(0.7, 0.7, 0.72))


## How hard a rock this tool breaks (0 = bare hands, anything that is no tool).
static func power(tool_id: String) -> int:
	var it: Dictionary = GameData.items.get(tool_id, {})
	if tool_id == "" or not (it.get("harvest", {}) as Dictionary).has("stone"):
		return 0
	if str(it.get("held", "")) != "pick":
		return int(doc()["tools"]["other"])
	var base := GameState.base_of(tool_id)
	var tier := str(it.get("tier", {"stone_pick": "primitive", "iron_pick": "iron"}.get(base, "primitive")))
	return int(doc()["tools"]["pick"].get(tier, 1)) + int(GameState.quality(tool_id) >= 4 and GameState.is_gear(tool_id))


static func spell_power(id: String) -> int:
	var p := 0
	for step: Array in doc()["spells"].get(id, []):
		if GameState.level >= int(step[0]):
			p = int(step[1])
	return p


## A beast's own strength does for a tool.
static func beast_power(level: int) -> int:
	return 1 + int(level >= 10) + int(level >= 22) + int(level >= 34)


static func needs(kind: String) -> String:
	return str(doc()["needs"][hard(kind)])


## What a rock, ore or crystal of the scatter really is. `dice` 0..1 is its own,
## so that nothing else in the chunk moves.
static func turn(kind: String, tier: int, country: String, high: bool, dice: float) -> String:
	for w: Dictionary in doc()["becomes"].get(kind, []):
		var there := str(w.get("in", ""))
		if tier < int(w["tier"]) or (there == "heights" and not high) or (there != "" and there != "heights" and there != country):
			continue
		if dice < float(w["share"]):
			return str(w["to"])
		dice -= float(w["share"])
	return kind


## In the shape of terrain_streamer.gd's RESOURCE_DEFS, on top of what is there.
static func defs(base: Dictionary) -> Dictionary:
	var out := base.duplicate(true)
	for k: String in veins():
		var v: Dictionary = veins()[k]
		var d: Dictionary = out.get(k, {"hp": v.get("hp", 200), "scale": v.get("scale", [1.0, 1.5]), "mesh": ["ore_rock"], "mat": [v.get("stone", "rock")]})
		d["yield"] = v["total"]
		if v.has("bits"):
			d["mesh"].append("vein_" + str(v["bits"]))
			d["mat"].append("vein_" + str(v["vein"]))
		out[k] = d
	return out


## Not a scratch: say why, now and then.
static func refuse(kind: String, at: Vector3) -> void:
	Sound.play("harvest_stone", at, 1.9, -3.0)
	FX.play("hit", at, 0.35)
	if Time.get_ticks_msec() - _last_said < 2500:
		return
	_last_said = Time.get_ticks_msec()
	Events.say("Not a scratch. %s takes %s, or stronger magic" % [title(kind), needs(kind)])


# ------------------------------------------------------------------ looks

static func make_looks(meshes: Dictionary, mats: Dictionary, rock: Callable) -> void:
	for b: String in ["small", "nuggets", "scales", "shards"]:
		meshes["vein_" + b] = _bits(b)
	for c: String in doc()["colors"]:
		var col := Color.html(str(doc()["colors"][c][0]))
		var shine := float(doc()["colors"][c][1])
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.metallic = 0.65 if shine < 0.6 else 0.2
		m.roughness = 0.32
		if shine > 0.0:
			m.emission_enabled = true
			m.emission = col
			m.emission_energy_multiplier = shine * 0.6
		mats["vein_" + c] = m
	mats["rock_dark"] = rock.call(Color(0.36, 0.38, 0.45))
	mats["star_rock"] = rock.call(Color(0.12, 0.13, 0.18))


## Lumps, plates or crystals sitting in the face of the boulder (lumpy_crown
## 1.15 x 0.7 in terrain_streamer.gd).
static func _bits(form: String) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(form)
	var n: int = {"small": 9, "nuggets": 20, "scales": 26, "shards": 13}[form]
	for i in n:
		var a := rng.randf() * TAU
		var up := rng.randf_range(0.12, 0.98)
		var out := Vector3(cos(a) * sqrt(1.0 - up * up), up, sin(a) * sqrt(1.0 - up * up))
		var at := Vector3(out.x * 1.1, out.y * 0.68, out.z * 1.1)
		var dir := (out + Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(0.0, 0.4), rng.randf_range(-0.3, 0.3))).normalized()
		match form:
			"small": _gem(st, at, dir, rng.randf_range(0.08, 0.13), 0.12, 5, rng)
			"nuggets": _gem(st, at, dir, rng.randf_range(0.11, 0.21), rng.randf_range(0.14, 0.24), 5, rng)
			"scales": _gem(st, at, dir.lerp(Vector3(-out.z, 0.35, out.x), 0.55).normalized(), rng.randf_range(0.13, 0.2), rng.randf_range(0.3, 0.42), 3, rng)
			"shards": _gem(st, at * 0.9, dir, rng.randf_range(0.1, 0.17), rng.randf_range(0.45, 0.95), 6, rng)
	st.generate_normals()
	st.index()
	return st.commit()


static func _gem(st: SurfaceTool, at: Vector3, dir: Vector3, r: float, l: float, sides: int, rng: RandomNumberGenerator) -> void:
	var x := dir.cross(Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT).normalized()
	var y := dir.cross(x)
	var off := rng.randf() * TAU
	for i in sides:
		var a := off + TAU * i / sides
		var b := off + TAU * (i + 1) / sides
		var p := at + (x * cos(a) + y * sin(a)) * r - dir * 0.08
		var q := at + (x * cos(b) + y * sin(b)) * r - dir * 0.08
		var p2 := p + dir * l * 0.62 + (at - p) * 0.12
		var q2 := q + dir * l * 0.62 + (at - q) * 0.12
		var tip := at + dir * l
		for v: Vector3 in [p, q2, q, p, p2, q2, p2, tip, q2]:
			st.set_smooth_group(-1)
			st.add_vertex(v)
