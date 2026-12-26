extends RefCounted
## Procedural 32x32 item icons: silhouette by item type (gem for resources,
## fruit/meat for food, pick/blade for tools, saddle arc, star for sigils and
## trophies), colour from items.json "icon_color" or a stable hash of the id.

const SIZE := 32
static var _cache: Dictionary = {}


static func color_for(id: String) -> Color:
	var it: Dictionary = GameData.items.get(id, {})
	if it.has("icon_color"):
		var c: Array = it["icon_color"]
		return Color(c[0], c[1], c[2])
	var named := {"wood": Color(0.6, 0.42, 0.25), "thatch": Color(0.82, 0.72, 0.4), "fiber": Color(0.55, 0.75, 0.35),
		"stone": Color(0.6, 0.6, 0.62), "flint": Color(0.4, 0.42, 0.48), "metal_ore": Color(0.62, 0.45, 0.35),
		"metal_ingot": Color(0.75, 0.78, 0.85), "aether_shard": Color(0.4, 0.85, 1.0), "aethersteel": Color(0.45, 0.9, 1.0),
		"hide": Color(0.62, 0.45, 0.3), "berries": Color(0.65, 0.2, 0.45), "raw_meat": Color(0.85, 0.35, 0.35),
		"cooked_meat": Color(0.65, 0.38, 0.22), "kibble": Color(0.9, 0.7, 0.35), "narcoberry": Color(0.45, 0.3, 0.75),
		"ember_scale": Color(1.0, 0.45, 0.15), "storm_crystal": Color(0.75, 0.8, 1.0), "glowdust": Color(0.9, 1.0, 0.5),
		"spores": Color(0.7, 0.5, 0.7), "chitin": Color(0.45, 0.4, 0.3), "feather": Color(0.9, 0.9, 0.95), "thorn": Color(0.4, 0.6, 0.3)}
	if named.has(id):
		return named[id]
	var h := float(hash(id) % 997) / 997.0
	return Color.from_hsv(h, 0.55, 0.85)


static func kind_for(id: String) -> String:
	if id.ends_with("_sigil") or id.ends_with("_trophy"):
		return "star"
	return str(GameData.items.get(id, {}).get("type", "resource"))


static func icon(id: String) -> ImageTexture:
	if _cache.has(id):
		return _cache[id]
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := color_for(id)
	match kind_for(id):
		"food": _food(img, c)
		"tool": _tool(img, c)
		"saddle": _saddle(img, c)
		"star": _star(img, c)
		_: _gem(img, c)
	var tex := ImageTexture.create_from_image(img)
	_cache[id] = tex
	return tex


static func _px(img: Image, x: int, y: int, c: Color) -> void:
	if x >= 0 and y >= 0 and x < SIZE and y < SIZE:
		img.set_pixel(x, y, c)


## Filled shape from a signed test; adds a 1 px dark outline and a light rim top-left.
static func _shape(img: Image, c: Color, inside: Callable) -> void:
	for y in SIZE:
		for x in SIZE:
			var p := Vector2(x + 0.5, y + 0.5)
			if bool(inside.call(p)):
				var shade: float = 1.0 - (p.y / SIZE) * 0.45
				if not bool(inside.call(p + Vector2(2, 2))):
					shade -= 0.25   # darker bottom-right rim
				var hi: bool = not bool(inside.call(p - Vector2(2, 2)))
				_px(img, x, y, (c * shade).lightened(0.35 if hi else 0.0))
			elif bool(inside.call(p + Vector2(1, 0))) or bool(inside.call(p - Vector2(1, 0))) or bool(inside.call(p + Vector2(0, 1))) or bool(inside.call(p - Vector2(0, 1))):
				_px(img, x, y, Color(0.05, 0.05, 0.07, 0.95))


static func _gem(img: Image, c: Color) -> void:
	_shape(img, c, func(p: Vector2): return absf(p.x - 16.0) / 11.0 + absf(p.y - 17.0) / 13.0 <= 1.0)


static func _food(img: Image, c: Color) -> void:
	_shape(img, c, func(p: Vector2): return p.distance_to(Vector2(16, 18)) <= 10.5 or (absf(p.x - 17.5) < 1.6 and p.y > 4.0 and p.y < 10.0))


static func _tool(img: Image, c: Color) -> void:
	var handle := Color(0.55, 0.4, 0.25)
	_shape(img, handle, func(p: Vector2): return absf((p.x - p.y)) < 2.4 and p.x > 6.0 and p.x < 27.0)
	_shape(img, c, func(p: Vector2): return Rect2(14, 3, 15, 7).has_point(p) and absf((p.x - 21.0) * 0.5 + (p.y - 6.5)) < 5.0)


static func _saddle(img: Image, c: Color) -> void:
	_shape(img, c, func(p: Vector2):
		var d := p.distance_to(Vector2(16, 26))
		return d <= 13.0 and d >= 6.5 and p.y <= 26.0)


static func _star(img: Image, c: Color) -> void:
	_shape(img, c, func(p: Vector2):
		var v := p - Vector2(16, 16.5)
		var a := atan2(v.y, v.x)
		var r := 12.5 * (0.55 + 0.45 * absf(cos(a * 2.5)))
		return v.length() <= r)
