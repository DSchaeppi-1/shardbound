extends StaticBody3D
## A tree, bush, rock, ore vein or crystal. Hitting it yields resources scaled by
## the equipped tool; when its HP runs out it disappears until it respawns.

var scatter_id := ""
var kind := ""
var yields: Dictionary = {}
var hp := 100.0
var streamer: Node
var visual_refs: Array = []   # [[MultiMesh, instance index], ...]
var visuals_hidden := false


func setup(id: String, k: String, y: Dictionary, h: float, s: Node) -> void:
	scatter_id = id
	kind = k
	yields = y
	hp = h
	streamer = s
	add_to_group("harvestable")


## Returns the items granted for one hit.
func harvest(damage: float, tool_id: String) -> Dictionary:
	var tool: Dictionary = GameData.items.get(tool_id, {})
	var mults: Dictionary = tool.get("harvest", {})
	var bonus := GameState.walker_bonus("harvest")
	var got := {}
	for item in yields:
		var m := float(mults.get(item, 1.0)) * bonus
		var n := int(round(float(yields[item]) * m * randf_range(0.7, 1.3)))
		if n > 0:
			got[item] = n
			GameState.add_item(item, n, true)
	hp -= damage
	Sound.play("harvest_wood" if kind.begins_with("tree") or kind.ends_with("bush") or kind == "mushroom" else "harvest_stone", global_position + Vector3.UP, randf_range(0.9, 1.1))
	FX.play("hit", global_position + Vector3.UP, 0.6)
	if hp <= 0.0:
		if streamer:
			streamer.harvested[scatter_id] = Time.get_unix_time_from_system()
		visuals_hidden = true
		for ref in visual_refs:
			var mm: MultiMesh = ref[0]
			if is_instance_valid(mm):
				mm.set_instance_transform(ref[1], Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))
		queue_free()
	return got
