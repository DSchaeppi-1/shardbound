extends RefCounted
## 2D portraits of a created walker for menus (HUD walker card, save slots, the
## creator's thumbnails): the real skinned body in its own little world, lit
## like a studio shot, rendered once into an image. Cached per look + framing.
##   var tex: Texture2D = await WalkerPortrait.render(self, look, 256, "head")

const SkinnedBody := preload("res://scripts/player/skinned_body.gd")
const WalkerLook := preload("res://scripts/player/walker_look.gd")
const CLOTH := Color(0.42, 0.36, 0.3)     # the creator's plain travelling tunic
static var _cache: Dictionary = {}


static func key(look: Dictionary, size: int, framing: String) -> String:
	return "%s|%d|%s" % [JSON.stringify(look, "", true), size, framing]


static func cached(look: Dictionary, size := 256, framing := "head") -> Texture2D:
	return _cache.get(key(look, size, framing))


## A lit stage with the walker on it, in its own world (so it never sees the
## game's sky or fog). `framing`: "head" (head and shoulders) or "full".
static func stage(host: Node, look: Dictionary, size: Vector2i, framing := "head", bg := Color(0, 0, 0, 0)) -> SubViewport:
	var vp := SubViewport.new()
	host.add_child(vp)
	if not (host is SubViewportContainer and host.stretch):
		vp.size = size
	vp.own_world_3d = true
	vp.transparent_bg = bg.a < 0.01
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR if bg.a >= 0.01 else Environment.BG_CLEAR_COLOR
	env.background_color = bg
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.66, 0.74)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var key_l := DirectionalLight3D.new()
	key_l.rotation_degrees = Vector3(-28, 32, 0)
	key_l.light_energy = 1.25
	key_l.light_color = Color(1.0, 0.95, 0.88)
	vp.add_child(key_l)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-12, 160, 0)
	rim.light_energy = 0.9
	rim.light_color = Color(0.6, 0.85, 1.0)
	vp.add_child(rim)
	var b := make_body(look)
	vp.add_child(b)
	b.build(CLOTH)
	var hs := WalkerLook.height(look)
	var cam := Camera3D.new()
	cam.name = "Cam"
	cam.fov = 30.0
	vp.add_child(cam)
	aim(cam, framing, hs)
	return vp


## The walker's body for a look; add it to the tree, then build(CLOTH).
static func make_body(look: Dictionary) -> Node3D:
	var body = SkinnedBody.new() if SkinnedBody.available() else load("res://scripts/player/riftwalker_body.gd").new()
	body.name = "Walker"
	if body is SkinnedBody:
		body.look = look.duplicate()
	body.scale = Vector3.ONE * WalkerLook.height(look)
	return body


## Point a stage camera: head and shoulders, or the whole figure.
static func aim(cam: Camera3D, framing: String, hs := 1.0, yaw := 0.0, zoom := 1.0) -> void:
	# head: head and shoulders; face: the face alone; figure: a tight full body (thumbnails); full: the stage
	var spec: Array = {"head": [1.42, 2.0, 0.06], "face": [1.5, 1.05, 0.04], "figure": [0.92, 3.9, 0.1]}.get(framing, [0.92, 4.9, 0.1])
	var tgt := Vector3(0, float(spec[0]) * hs, 0)
	var dist := float(spec[1]) * hs * zoom
	var dir := Vector3(sin(yaw), float(spec[2]), cos(yaw)).normalized()
	var pos := tgt + dir * dist
	cam.transform = Transform3D(Basis.looking_at(tgt - pos, Vector3.UP), pos)


## Render a portrait (await it). `host` is any node in the tree.
static func render(host: Node, look: Dictionary, size := 256, framing := "head") -> Texture2D:
	var k := key(look, size, framing)
	if _cache.has(k):
		return _cache[k]
	var dims := Vector2i(int(size * 0.55), size) if framing == "figure" else Vector2i(size, size)    # figures stand tall
	var vp := stage(host, look, dims, framing)
	var body = vp.get_node("Walker")
	if body.has_method("play"):
		body.play("idle", 0.0, 0.0)
	var tree := host.get_tree()
	for i in 3:
		await tree.process_frame
	if DisplayServer.get_name() != "headless":      # nothing is drawn headless (tests)
		await RenderingServer.frame_post_draw
	if not is_instance_valid(vp):          # the menu that asked was closed meanwhile
		return PlaceholderTexture2D.new()
	var img: Image = vp.get_texture().get_image() if DisplayServer.get_name() != "headless" else null
	vp.queue_free()
	var tex: Texture2D = ImageTexture.create_from_image(img) if img != null and not img.is_empty() else PlaceholderTexture2D.new()
	_cache[k] = tex
	return tex
