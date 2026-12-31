extends RefCounted
## Procedural 32x32 item icons: silhouette by item type (gem for resources,
## fruit/meat for food, pick/blade for tools, saddle arc, star for sigils and
## trophies), colour from items.json "icon_color" or a stable hash of the id.
## Things with a picture in the icon sheet (data/icon_atlas.json) use that instead.
## Equipment with a painted icon (assets/icons/equipment/<id>.png) uses that first.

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
	if it.get("type", "") == "saddle":        # leathers, from tan to oxblood
		return Color.from_hsv(0.015 + 0.085 * h, 0.42 + 0.25 * fposmod(h * 7.0, 1.0), 0.5 + 0.32 * fposmod(h * 13.0, 1.0))
	return Color.from_hsv(h, 0.55, 0.85)


static func kind_for(id: String) -> String:
	if id.ends_with("_sigil") or id.ends_with("_trophy"):
		return "star"
	return str(GameData.items.get(id, {}).get("type", "resource"))


static var _sheet: Image = null
static var _places: Dictionary = {}


static func _place(id: String) -> int:
	if _places.is_empty():
		_places = GameData._load("icon_atlas.json")
	return int(_places["icons"].get(id, -1))


## A white picture from the sheet, to be tinted by whoever shows it; null if there is none.
static func glyph(id: String) -> Texture2D:
	var key := "glyph|" + id
	if not _cache.has(key):
		var i := _place(id)
		if i < 0:
			return null
		var t := AtlasTexture.new()
		t.atlas = load("res://assets/ui/icons.png")
		var n := int(_places["size"])
		t.region = Rect2(i % int(_places["columns"]) * n, i / int(_places["columns"]) * n, n, n)
		_cache[key] = t
	return _cache[key]


static func _kindly(id: String) -> String:
	if _place(id) >= 0:
		return id
	for k: String in ["sigil", "trophy", "saddle"]:
		if id.ends_with(k) or id.begins_with(k):
			return k
	return ""


## The picture in the item's colour: lit from above, dark outline.
static func _drawn(place: String, c: Color) -> ImageTexture:
	if _sheet == null:
		_sheet = (load("res://assets/ui/icons.png") as Texture2D).get_image()
		if _sheet.is_compressed():
			_sheet.decompress()
		_sheet.convert(Image.FORMAT_RGBA8)
	var i := _place(place)
	var n := int(_places["size"])
	var cut := _sheet.get_region(Rect2i(i % int(_places["columns"]) * n, i / int(_places["columns"]) * n, n, n))
	cut.resize(64, 64, Image.INTERPOLATE_LANCZOS)
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var a := cut.get_pixel(x, y).a
			var edge := a
			for o: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 2)]:
				var q := Vector2i(x, y) - o
				if q.x >= 0 and q.y >= 0 and q.x < 64 and q.y < 64:
					edge = maxf(edge, cut.get_pixelv(q).a)
			var lit := c.lightened(0.28 * (1.0 - y / 40.0)) if y < 40 else c.darkened(0.3 * (y - 40) / 24.0)
			img.set_pixel(x, y, Color(lit * a + Color(0.04, 0.04, 0.06) * (1.0 - a), maxf(a, edge * 0.85)))
	return ImageTexture.create_from_image(img)


static var _gear_sheet: Image = null
static var _gear: Dictionary = {}


## A picture of the thing itself (tools/bake_item_icons.gd), for all gear.
static func _photo(id: String) -> ImageTexture:
	if _gear.is_empty():
		_gear = GameData._load("gear_icons.json")
	var i := int((_gear.get("icons", {}) as Dictionary).get(id, -1))
	if i < 0:
		return null
	if _gear_sheet == null:
		_gear_sheet = (load("res://assets/ui/gear_icons.png") as Texture2D).get_image()
		if _gear_sheet.is_compressed():
			_gear_sheet.decompress()
	var n := int(_gear["size"])
	var cut := _gear_sheet.get_region(Rect2i(i % int(_gear["columns"]) * n, i / int(_gear["columns"]) * n, n, n))
	cut.generate_mipmaps()
	return ImageTexture.create_from_image(cut)


## Painted icon from the art pipeline (tools/art_pipeline/import_art.py), if there is one.
static func _painted(id: String) -> ImageTexture:
	var path := "res://assets/icons/equipment/%s.png" % id
	if not ResourceLoader.exists(path):
		return null
	var img := (load(path) as Texture2D).get_image()
	if img.is_compressed():
		img.decompress()
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func icon(id: String) -> ImageTexture:
	id = id.get_slice("#", 0)
	if _cache.has(id):
		return _cache[id]
	var painted := _painted(id)
	if painted:
		_cache[id] = painted
		return painted
	var photo := _photo(id)
	if photo:
		_cache[id] = photo
		return photo
	if GameData.items.get(id, {}).get("type", "") == "book":
		var page := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
		page.fill(Color(0, 0, 0, 0))
		_book(page, color_for(id))
		_cache[id] = ImageTexture.create_from_image(page)
		return _cache[id]
	var place := _kindly(id)
	if place != "":
		_cache[id] = _drawn(place, color_for(id))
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


static func _book(img: Image, c: Color) -> void:
	_shape(img, Color(0.92, 0.88, 0.74), func(p: Vector2): return Rect2(8, 5, 19, 23).has_point(p))
	_shape(img, c, func(p: Vector2): return Rect2(5, 3, 19, 23).has_point(p))
	_shape(img, Color(0.95, 0.8, 0.4), func(p: Vector2): return Rect2(10, 8, 10, 3).has_point(p))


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
