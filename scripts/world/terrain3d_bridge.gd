extends RefCounted
## Optional: when the Terrain3D GDExtension is installed and
## res://assets/terrain/heightmap.exr exists (tools/bake_heightmap.gd), build
## the ground with Terrain3D (GPU clipmap LOD, its own collision) and tell the
## streamer to stream scatter only.
##
## UNVERIFIED against a live Terrain3D 1.1 install - written from its documented
## API (Terrain3D.data.import_images, vertex_spacing). Every call is guarded, and
## on any failure the built-in streamed terrain is kept.

const HEIGHTMAP := "res://assets/terrain/heightmap.exr"
const SPACING := 2.0


static func try_attach(parent: Node, streamer: Node) -> bool:
	if not ClassDB.class_exists("Terrain3D") or not FileAccess.file_exists(HEIGHTMAP):
		return false
	var img := Image.load_from_file(ProjectSettings.globalize_path(HEIGHTMAP))
	if img == null or img.is_empty():
		return false
	var t: Node3D = ClassDB.instantiate("Terrain3D")
	t.name = "Terrain3D"
	if "vertex_spacing" in t:
		t.set("vertex_spacing", SPACING)
	parent.add_child(t)
	var data = t.get("data")
	if data == null or not data.has_method("import_images"):
		push_warning("Terrain3D: no data.import_images - keeping built-in terrain")
		t.queue_free()
		return false
	# Image is centred on the world origin; Terrain3D positions are in world units.
	var half := img.get_width() * SPACING * 0.5
	data.import_images([img, null, null], Vector3(-half, 0, -half), 0.0, 1.0)
	var regions := int(data.call("get_region_count")) if data.has_method("get_region_count") else 1
	if regions <= 0:
		push_warning("Terrain3D import produced no regions - keeping built-in terrain")
		t.queue_free()
		return false
	streamer.build_ground = false
	print("Terrain3D active: %d regions" % regions)
	return true
