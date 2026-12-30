extends Node3D
## Pictures of every weapon, tool, piece of armor, shield, charm and bundle of
## arrows for the menus, taken of the very models the game shows. Run after
## changing armory.gd, makes.json, wardrobe.gd or armor_looks.json (needs a
## display; xvfb-run does):
##   godot --path . --rendering-driver opengl3 res://tools/bake_item_icons.tscn
## Writes assets/ui/gear_icons.png and data/gear_icons.json.

const SIZE := 128
const COLUMNS := 16
const Armory := preload("res://scripts/items/armory.gd")
const SB := preload("res://scripts/player/skinned_body.gd")


func _ready() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(SIZE * 2, SIZE * 2)            # drawn twice as large, then shrunk
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.position = Vector3(0, 0, 6)
	vp.add_child(cam)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.8, 0.92)
	env.ambient_light_energy = 0.75
	var pm := ProceduralSkyMaterial.new()
	pm.sky_top_color = Color(0.85, 0.9, 1.0)
	pm.sky_horizon_color = Color(0.95, 0.93, 0.9)
	pm.ground_horizon_color = Color(0.5, 0.48, 0.46)
	pm.ground_bottom_color = Color(0.2, 0.18, 0.17)
	env.sky = Sky.new()
	env.sky.sky_material = pm
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	for l: Array in [[Vector3(-0.8, -0.6, 0), 1.5, Color(1, 0.96, 0.9)], [Vector3(-0.2, 2.4, 0), 0.9, Color(0.7, 0.8, 1.0)]]:
		var d := DirectionalLight3D.new()
		d.rotation = l[0]
		d.light_energy = l[1]
		d.light_color = l[2]
		vp.add_child(d)
	var ids: Array = GameData.items.keys().filter(func(k: String) -> bool:
		return not k.contains("#") and GameData.items[k].get("type", "") in ["tool", "armor", "ammo"] and k not in ["torch", "focus_orb"])
	var rows := ceili(ids.size() / float(COLUMNS))
	var sheet := Image.create(COLUMNS * SIZE, rows * SIZE, false, Image.FORMAT_RGBA8)
	var places := {}
	for i in ids.size():
		var id: String = ids[i]
		var it: Dictionary = GameData.items[id]
		var hold := Node3D.new()
		vp.add_child(hold)
		var box := AABB()
		if it.get("type", "") == "armor" and it.get("slot", "") != "offhand":
			box = _worn(hold, id, it)
		else:
			var n: Node3D = Armory.node(id)
			if n == null:
				hold.queue_free()
				continue
			n.basis = Basis.IDENTITY
			hold.add_child(n)
			var stand := Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0))      # +Z up, +Y to us
			var kind := str(it.get("class", ""))
			if kind in ["bow", "longbow"]:
				stand = Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0))
			var tilt := Vector3(0.25, 0.35, -0.72)
			if str(it.get("slot", "")) == "offhand":
				tilt = Vector3(0.2, 0.4, -0.12)
			hold.basis = Basis.from_euler(tilt) * stand
			box = _bounds(hold)
		cam.size = maxf(box.size.x, box.size.y) * 1.06
		cam.position = Vector3(box.get_center().x, box.get_center().y, 6)
		# the longest things would be hairlines: come closer and let the butt of the shaft go
		if it.get("type", "") == "tool" and str(it.get("class", "")) in ["spear", "staff", "halberd", "glaive", "scythe", "javelin"]:
			cam.size *= 0.62
			cam.position += Vector3(box.size.x, box.size.y, 0) * 0.19
		for f in 2:
			await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		img.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(img, Rect2i(0, 0, SIZE, SIZE), Vector2i(i % COLUMNS, i / COLUMNS) * SIZE)
		places[id] = i
		hold.queue_free()
	sheet.save_png("res://assets/ui/gear_icons.png")
	var f := FileAccess.open("res://data/gear_icons.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"_doc": "Where each piece is in assets/ui/gear_icons.png (tools/bake_item_icons.gd).", "size": SIZE, "columns": COLUMNS, "icons": places}, "", false) + "\n")
	f.close()
	print("baked %d icons" % places.size())
	get_tree().quit()


## Only the piece itself: worn by a body that is not drawn.
func _worn(hold: Node3D, id: String, it: Dictionary) -> AABB:
	var b: Node3D = SB.new()
	b.look = {"model": "character-medium", "skin": "#e0a47c", "hair": "#4a2218", "cut": "bald"}
	hold.add_child(b)
	b.build(Color.WHITE)
	b.wear({str(it["slot"]): id})
	b.anim.stop()
	b.skel.reset_bone_poses()
	b.mesh_node.mesh = null
	if it["slot"] == "hands":                 # one glove, fingers up
		hold.basis = Basis.from_euler(Vector3(0.0, 0.5, 0.0)) * Basis(Vector3(0, 0, 1), PI * 0.5)
	else:
		hold.rotation.y = 0.45
	var box := AABB()
	var first := true
	for m: Node in b.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var bb := _tight(mi, it["slot"] == "hands")
		if bb.size == Vector3.ZERO:
			continue
		box = bb if first else box.merge(bb)
		first = false
	return box


func _bounds(n: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		var bb := _tight(m as MeshInstance3D)
		box = bb if first else box.merge(bb)
		first = false
	return box


static func _tight(mi: MeshInstance3D, upper := false) -> AABB:
	var box := AABB()
	var first := true
	for s in mi.mesh.get_surface_count():
		var a := mi.mesh.surface_get_arrays(s)
		var pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var used: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(pos.size()))
		for i in used:
			var v := mi.global_transform * pos[i]
			if upper and v.y < 0.0:
				continue
			if first:
				box = AABB(v, Vector3.ZERO)
				first = false
			else:
				box = box.expand(v)
	return box
