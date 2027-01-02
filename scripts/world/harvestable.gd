extends StaticBody3D
## A tree, bush, rock, ore vein or crystal. Hitting it yields resources scaled by
## the equipped tool; when its HP runs out it disappears until it respawns.

var scatter_id := ""
var kind := ""
var yields: Dictionary = {}
var hp := 100.0
var streamer: Node
const Mining := preload("res://scripts/world/mining.gd")
var full := 100.0                  # hp of the whole node
var mined := false                 # a vein: `yields` is all there is in it, dealt out as it breaks
var _owed := {}
var visual_refs: Array = []   # [[MultiMesh, instance index], ...]
var visuals_hidden := false
var spent := false                 # used up: still in the tree until its chunk goes, but nothing can find or hit it
## Experience for using one up, by hand, tool or spell (a beast that does it for you learns it, not you).
const XP := {"bush": 1, "berry_bush": 2, "narco_bush": 2, "mushroom": 2, "rock": 3, "ore": 6, "crystal": 8}


func xp_worth() -> int:
	return int(XP.get(kind, 5 if mined else 3))


func setup(id: String, k: String, y: Dictionary, h: float, s: Node) -> void:
	scatter_id = id
	kind = k
	yields = y
	hp = h
	full = maxf(h, 1.0)
	mined = Mining.is_vein(k)
	streamer = s
	add_to_group("harvestable")


## Returns the items granted for one hit. `can`: how hard a rock it breaks, for
## magic and beasts (-1: as hard as the tool does).
func harvest(damage: float, tool_id: String, extra_mult: float = 1.0, can := -1, by_beast := false) -> Dictionary:
	if spent:
		return {}
	if mined:
		can = Mining.power(tool_id) if can < 0 else can
		if can < Mining.hard(kind):
			Mining.refuse(kind, global_position + Vector3.UP)
			return {}
	var tool: Dictionary = GameData.items.get(tool_id, {})
	var mults: Dictionary = tool.get("harvest", {})
	var bonus := GameState.walker_bonus("harvest")
	var got := {}
	for item in yields:
		var m := float(mults.get(item, 1.0)) * bonus * GameState.companion_bonus("harvest_" + item) * extra_mult
		var n := int(round(float(yields[item]) * m * randf_range(0.7, 1.3)))
		if mined:
			if not mults.has(item) and Mining.hard(kind) > 0:
				m *= 1.0 + 0.15 * (can - Mining.hard(kind))
			var due := float(_owed.get(item, randf() * 0.6)) + float(yields[item]) * m * minf(damage, hp) / full
			n = int(due)
			_owed[item] = due - n
		if n > 0:
			got[item] = n
			GameState.add_item(item, n, true)
	hp -= damage
	if hp <= 0.0 and not by_beast:
		GameState.gain_xp(xp_worth())
	Sound.play("harvest_wood" if kind.begins_with("tree") or kind.ends_with("bush") or kind == "mushroom" else "harvest_stone", global_position + Vector3.UP, randf_range(0.9, 1.1))
	FX.play("hit", global_position + Vector3.UP, 0.6)
	_feedback(hp > 0.0)
	if hp <= 0.0:
		wither()
	return got


## Picked by hand: everything on it at once, the same soft way as the small
## plants (forage.gd): no blow, no sparks, no swaying of a bush that is gone.
func pick() -> Dictionary:
	if spent:
		return {}
	var bonus := GameState.walker_bonus("harvest")
	var got := {}
	for item: String in yields:
		got[item] = maxi(1, roundi(float(yields[item]) * bonus * GameState.companion_bonus("harvest_" + item) * randf_range(0.7, 1.3)))
	hp = 0.0
	wither()
	for item: String in got:
		GameState.add_item(item, got[item], true)
	GameState.gain_xp(xp_worth())
	return got


## Used up (or eaten): gone until it grows back. The body is not freed: whoever
## still holds it this frame (the E prompt, a grazing beast, a spell) would be
## left with a dead object. It leaves every list and every collision layer
## instead, and goes with its chunk.
func wither() -> void:
	if spent:
		return
	spent = true
	remove_from_group("harvestable")
	collision_layer = 0
	collision_mask = 0
	if streamer:
		streamer.harvested[scatter_id] = Time.get_unix_time_from_system()
	visuals_hidden = true
	for ref in visual_refs:
		var mm: MultiMesh = ref[0]
		if is_instance_valid(mm):
			var was := mm.get_instance_transform(ref[1])       # a speck where it stood, not a flat zero matrix
			mm.set_instance_transform(ref[1], Transform3D(Basis().scaled(Vector3.ONE * 0.001), was.origin + Vector3.DOWN * 2.0))


var shakes := 0                     # tests


func is_woody() -> bool:
	return kind.begins_with("tree") or kind.ends_with("bush") or kind == "mushroom"


## Hit reaction: the visual sways away from the hitter and settles; trees and
## bushes shed leaves from the crown, rocks / ore spit chips.
func _feedback(sway := true) -> void:
	var pl := get_tree().get_first_node_in_group("player") as Node3D
	var away := Vector3.FORWARD
	if pl:
		away = global_position - pl.global_position
		away.y = 0.0
		away = away.normalized() if away.length() > 0.01 else Vector3.FORWARD
	var axis := Vector3.UP.cross(away).normalized()
	var top := 1.5
	var crown_r := 0.6
	for ref in visual_refs:
		var mm: MultiMesh = ref[0]
		if not is_instance_valid(mm):
			continue
		var i: int = ref[1]
		var base: Transform3D = get_meta("base_%d" % i, mm.get_instance_transform(i))
		set_meta("base_%d" % i, base)
		var bb: AABB = mm.mesh.get_aabb()
		top = maxf(top, bb.end.y * base.basis.get_scale().y)
		crown_r = maxf(crown_r, maxf(bb.size.x, bb.size.z) * 0.5 * base.basis.get_scale().x)
		if not sway:
			continue                   # the last blow: it is gone, only the leaves fall
		var amp := 0.09 if is_woody() else 0.025
		var tw := create_tween()
		tw.tween_method(func(t: float) -> void:
			if is_instance_valid(mm) and not visuals_hidden:
				var a := sin(t * TAU * 2.5) * amp * (1.0 - t) * (1.0 - t)
				mm.set_instance_transform(i, Transform3D(Basis(axis, a) * base.basis, base.origin)), 0.0, 1.0, 0.6)
	shakes += 1
	if is_woody():
		# From a ring just under the crown, so they fall into view instead of
		# being born inside the canopy mesh.
		FX.debris(global_position + Vector3.UP * top * 0.5, "leaves", clampf(top / 5.0, 0.4, 2.5), crown_r * 0.85)
	else:
		FX.debris(global_position + Vector3.UP * minf(top * 0.6, 1.2), "chips", clampf(top / 2.0, 0.5, 2.0))
