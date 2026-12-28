extends RefCounted
## Procedural creature skins (M19). A species' `skin` in creatures.json:
##   {"pattern": "stripes", "base": [r,g,b], "marking": [r,g,b], "glow": [r,g,b],
##    "glow_energy": 1.5, "scale": 1.0, "coverage": 0.5, "wet": 0.0}
## pattern: stripes | rosettes | bands | plates | mottled | cracks | veins | filigree
## `glow` lights the markings themselves (cracks, veins, glowing spots) - use it on
## sparse patterns only; on mottled / bands it would light half the body.
## Textures are small (128 px), seamless, cached per spec and mapped triplanar in
## object space by the material that surface_detail already set up, so flashes,
## dissolves, fur and tints keep working. Original patterns, made in code.

const RES := 128
static var _cache: Dictionary = {}
static var built := 0


static func _col(a, fallback: Color) -> Color:
	if a is Array and a.size() >= 3:
		return Color(float(a[0]), float(a[1]), float(a[2]))
	return fallback


static func _noise(kind: int, freq: float, seed_v: int, ret: int = FastNoiseLite.RETURN_DISTANCE) -> Image:
	var n := FastNoiseLite.new()
	n.noise_type = kind
	n.frequency = freq
	n.seed = seed_v
	n.cellular_return_type = ret
	n.fractal_octaves = 3
	return n.get_seamless_image(RES, RES)


## 0..1 marking mask at pixel (x, y) for a pattern; warp = a low-frequency image.
static func _mask(pattern: String, x: int, y: int, warp: Image, cell: Image, cover: float) -> float:
	var w := warp.get_pixel(x, y).r
	var u := float(x) / RES
	var v := float(y) / RES
	match pattern:
		"stripes":   # broken diagonal tiger stripes
			var t := sin((u * 2.0 + v) * TAU * 3.0 + w * 7.0)
			return smoothstep(1.0 - cover * 1.2, 1.0 - cover * 0.9, t * 0.5 + 0.5) * smoothstep(0.25, 0.45, w)
		"bands":     # even barring across the body
			var b := sin(v * TAU * 4.0 + w * 2.5)
			return smoothstep(0.55 - cover * 0.6, 0.75 - cover * 0.6, b * 0.5 + 0.5)
		"rosettes":  # rings around darker centres
			var c := cell.get_pixel(x, y).r
			var ring := 1.0 - absf(c - 0.22) * 9.0
			return clampf(maxf(ring, smoothstep(0.12, 0.05, c) * 0.6), 0.0, 1.0) * cover * 1.6
		"plates":    # grooves between scutes / armour plates
			var e := cell.get_pixel(x, y).r
			return smoothstep(0.08, 0.02, e)
		"mottled":   # lichen / camouflage blotches
			return smoothstep(0.58 - cover * 0.3, 0.66 - cover * 0.3, w)
		"cracks":    # thin bright fissures (ember glow)
			var k := cell.get_pixel(x, y).r
			return smoothstep(0.06, 0.015, k)
		"veins":     # branching thin lines
			var vn := cell.get_pixel(x, y).r
			return smoothstep(0.05, 0.012, vn) * smoothstep(0.3, 0.5, w)
		"filigree":  # fine curling lines (gold work)
			var f := sin(u * TAU * 6.0 + sin(v * TAU * 3.0 + w * 4.0) * 2.0)
			return smoothstep(0.92, 0.985, f * 0.5 + 0.5)
	return 0.0


## {"albedo": ImageTexture, "emission": ImageTexture or null, "base": Color}
static func build(spec: Dictionary, base_fallback: Color) -> Dictionary:
	var key := JSON.stringify(spec) + str(base_fallback)
	if _cache.has(key):
		return _cache[key]
	var pattern := str(spec.get("pattern", "mottled"))
	var base := _col(spec.get("base"), base_fallback)
	var mark := _col(spec.get("marking"), base.darkened(0.55))
	var has_glow: bool = spec.has("glow")
	var glow := _col(spec.get("glow"), Color.BLACK)
	var cover := float(spec.get("coverage", 0.5))
	var seed_v := int(hash(key)) & 0xffff
	var warp := _noise(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.02, seed_v)
	var ret := FastNoiseLite.RETURN_DISTANCE2_SUB if pattern in ["plates", "cracks", "veins"] else FastNoiseLite.RETURN_DISTANCE
	var cell := _noise(FastNoiseLite.TYPE_CELLULAR, 0.045 if pattern != "plates" else 0.03, seed_v + 1, ret)
	var img := Image.create(RES, RES, false, Image.FORMAT_RGB8)
	var em: Image = Image.create(RES, RES, false, Image.FORMAT_RGB8) if has_glow else null
	for y in RES:
		for x in RES:
			var m := clampf(_mask(pattern, x, y, warp, cell, cover), 0.0, 1.0)
			var tone := 0.9 + 0.2 * warp.get_pixel((x * 3) % RES, (y * 3) % RES).r   # subtle value noise
			img.set_pixel(x, y, base.lerp(mark, m) * tone)
			if em:
				em.set_pixel(x, y, glow * m)
	img.generate_mipmaps()
	var out := {"albedo": ImageTexture.create_from_image(img), "emission": null, "base": base}
	if em:
		em.generate_mipmaps()
		out["emission"] = ImageTexture.create_from_image(em)
	_cache[key] = out
	built += 1
	return out


## Put a skin on a body material (keeps normal map / triplanar from surface_detail).
static func apply(m: StandardMaterial3D, spec: Dictionary, base_fallback: Color, size: float) -> Color:
	var sk := build(spec, base_fallback)
	m.albedo_texture = sk["albedo"]
	m.albedo_color = Color.WHITE
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * float(spec.get("scale", 1.0)) * 1.4 / maxf(size, 0.5)
	if sk["emission"]:
		# StandardMaterial3D's emission texture is not applied with triplanar
		# mapping here (the whole body lit up), so the glow is its own pass.
		var g := ShaderMaterial.new()
		g.shader = preload("res://assets/shaders/skin_glow.gdshader")
		g.set_shader_parameter("glow_mask", sk["emission"])
		g.set_shader_parameter("uv_scale", m.uv1_scale)
		g.set_shader_parameter("glow_color", Color.WHITE)
		g.set_shader_parameter("energy", float(spec.get("glow_energy", 1.5)))
		m.next_pass = g
	var wet := float(spec.get("wet", 0.0))
	if wet > 0.0:
		m.roughness = lerpf(m.roughness, 0.18, wet)
		m.specular = 0.5 + wet * 0.4
	return sk["base"]
