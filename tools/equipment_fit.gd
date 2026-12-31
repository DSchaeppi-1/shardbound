extends SceneTree
## Measures the code-built model of every roster item (scripts/items/armory.gd)
## and writes its bounding box, so art-pipeline models can be fitted to the
## same grip, length and facing. Used by tools/art_pipeline/import_art.py.
##   godot --headless --path . --script tools/equipment_fit.gd -- out.json

func _init() -> void:
	await process_frame
	var GD: Node = root.get_node("GameData")   # autoloads exist at runtime, not as names in a --script file
	var Armory: GDScript = load("res://scripts/items/armory.gd")
	var out := "user://equipment_fit.json"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	var roster: Dictionary = GD._load("equipment.json")["items"]
	var res := {}
	for rid: String in roster:
		var gid: String = str(roster[rid].get("same_as", rid))
		var entry := {"game_id": gid, "known": GD.items.has(gid), "has_glb": Armory.has_model(gid)}
		var n: Node3D = null
		if not Armory.has_model(gid):
			n = Armory.node(gid)
		if n is MeshInstance3D and (n as MeshInstance3D).mesh:
			var bb: AABB = (n as MeshInstance3D).mesh.get_aabb()
			entry["pos"] = [bb.position.x, bb.position.y, bb.position.z]
			entry["size"] = [bb.size.x, bb.size.y, bb.size.z]
		if n:
			n.free()
		res[rid] = entry
	var f := FileAccess.open(out, FileAccess.WRITE)
	f.store_string(JSON.stringify(res, " "))
	f.close()
	print("measured %d items -> %s" % [res.size(), out])
	quit()
