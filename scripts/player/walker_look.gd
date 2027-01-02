extends RefCounted
## The walker's created look (data/walker_creator.json) applied to the skinned
## body (skinned_body.gd): a face layer painted over the face of the UV sheet
## (new eyes in the chosen shape and colour, face tattoos), body shapes as mesh
## pushes in the bind pose (so every animation bends them), and the head shape
## as a scale on the head bone (the hair rides the bone, so it fits).

const FACE_RECT := Rect2(0.21, 0.12, 0.21, 0.21)   # UV area the face layer covers
const RES := 256                                    # face layer pixels
const TEX := 1024.0                                 # the base sheet's size
const EYES := [Vector2(287, 220), Vector2(356, 220)]   # painted eyes on the sheet (px)
static var _cfg: Dictionary = {}
static var _cache: Dictionary = {}


static func cfg() -> Dictionary:
	if _cfg.is_empty():
		_cfg = GameData._load("walker_creator.json")
	return _cfg


static func pick(list: String, i: int) -> Variant:
	var a: Array = cfg().get(list, [])
	return a[clampi(i, 0, a.size() - 1)] if not a.is_empty() else null


## Overall height scale of a look: the height slider times the body shape's nudge.
static func height(look: Dictionary) -> float:
	var b = pick("bodies", int(look.get("body", 3)) - 1)
	return float(look.get("h", 1.0)) * (float(b.get("h", 1.0)) if b is Dictionary else 1.0)


## A random created look (the creator's "Random" button; seeded for tests).
static func random(seed_v: int) -> Dictionary:
	var c := cfg()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var any := func(k: String) -> Variant:
		var a: Array = c.get(k, [])
		return a[rng.randi() % a.size()]
	var sex: Dictionary = any.call("sexes")
	var she := str(sex["id"]) == "fem"
	var hr: Array = c.get("height", [0.9, 1.1])
	return {"sex": sex["id"], "model": sex["model"], "head": rng.randi_range(1, 8), "eyes": rng.randi_range(1, 4),
		"eye_col": any.call("eye_cols"), "h": snappedf(rng.randf_range(float(hr[0]), float(hr[1])), 0.01),
		"body": rng.randi_range(1, 10), "cut": any.call("hair"), "beard": "" if she or rng.randf() < 0.4 else any.call("beards"),
		"hair": any.call("hairs"), "skin": any.call("skins"), "tattoo": rng.randi_range(0, 10) if rng.randf() < 0.6 else 0,
		"ink": any.call("inks"), "food": any.call("foods"), "pants": "#2e2622",
		"bust": snappedf(rng.randf_range(0.6, 1.4), 0.1), "waist": snappedf(rng.randf_range(0.7, 1.3), 0.1),
		"hips": snappedf(rng.randf_range(0.7, 1.4), 0.1), "thighs": snappedf(rng.randf_range(0.7, 1.3), 0.1)}


## Sheet pixel -> face layer pixel.
static func _lp(p: Vector2) -> Vector2:
	var x0 := FACE_RECT.position.x * TEX
	var y0 := FACE_RECT.position.y * TEX
	return Vector2((p.x - x0) / (FACE_RECT.size.x * TEX) * RES, (p.y - y0) / (FACE_RECT.size.y * TEX) * RES)


## The face layer for a look: the painted eyes covered in skin, the chosen eyes
## drawn in, tattoos in ink. Transparent elsewhere. Cached per look.
static func face_layer(look: Dictionary) -> ImageTexture:
	var she := str(look.get("model", "")).ends_with("feminine")
	var key := "%s|%s|%d|%s|%d|%s" % [str(look.get("hair", "")) if she else "", look.get("skin", ""), int(look.get("eyes", 0)), look.get("eye_col", ""), int(look.get("tattoo", 0)), look.get("ink", "")]
	if _cache.has(key):
		return _cache[key]
	var img := Image.create(RES, RES, false, Image.FORMAT_RGBA8)
	var skin := Color.html(str(look.get("skin", "#e0a47c")))
	img.fill(Color(skin.r, skin.g, skin.b, 0.0))      # not clear black: that showed as a dark ring round the eyes
	var k := RES / (FACE_RECT.size.x * TEX)          # layer px per sheet px
	var eye: Dictionary = pick("eyes", int(look.get("eyes", 1)) - 1)
	var iris := Color.html(str(look.get("eye_col", "#4a3020")))
	for side in 2:
		var c := _lp(EYES[side])
		if not she:
			_disc(img, c, 15.0 * k, skin)                                       # cover the painted eye
		_eye(img, c, eye, iris, -1.0 if side == 0 else 1.0, k)
	if she:
		_soft_features(img, skin, Color.html(str(look.get("hair", "#4a2218"))), k)
	var t := int(look.get("tattoo", 0))
	if t > 0:
		_tattoo(img, t, Color.html(str(look.get("ink", "#1c2a3a"))), k)
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


static func _blend(img: Image, x: int, y: int, col: Color, a: float) -> void:
	if x < 0 or y < 0 or x >= RES or y >= RES or a <= 0.0:
		return
	var o := img.get_pixel(x, y)
	var na := a + o.a * (1.0 - a)
	if na <= 0.0:
		return
	var rgb := (Color(col.r, col.g, col.b) * a + Color(o.r, o.g, o.b) * o.a * (1.0 - a)) / na
	img.set_pixel(x, y, Color(rgb.r, rgb.g, rgb.b, na))


static func _disc(img: Image, c: Vector2, r: float, col: Color, a := 1.0) -> void:
	for y in range(int(c.y - r - 2), int(c.y + r + 3)):
		for x in range(int(c.x - r - 2), int(c.x + r + 3)):
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
			_blend(img, x, y, col, a * clampf(r - d + 0.5, 0.0, 1.0))


## An ellipse eye: sclera, iris + pupil + glint, a heavy upper lid with a
## flick at the outer corner. side: -1 = left (outer corner toward -x).
static func _eye(img: Image, c: Vector2, e: Dictionary, iris: Color, side: float, k: float) -> void:
	var w := float(e.get("w", 14)) * k * 0.5
	var h := float(e.get("h", 12)) * k * 0.5
	var tilt := float(e.get("tilt", 0.0)) * k
	var lid := float(e.get("lid", 0.3))
	var sclera := Color(0.97, 0.95, 0.92)
	var lidc := Color(0.12, 0.07, 0.06)
	var ir := minf(h * 0.95, w * 0.62)
	for y in range(int(c.y - h - 6), int(c.y + h + 6)):
		for x in range(int(c.x - w - 6), int(c.x + w + 6)):
			var px := Vector2(x + 0.5, y + 0.5) - c
			var u := px.x / w * side                       # +1 = outer corner
			var py := px.y + tilt * u                      # outer corner lifted
			var q := Vector2(px.x / w, py / h)
			var inside := 1.0 - q.length()
			if inside > -0.08:
				var a := clampf(inside * w * 0.9 + 0.5, 0.0, 1.0)
				_blend(img, x, y, sclera, a)
				var ip := Vector2(px.x, py + h * 0.08)
				var di := ip.length()
				if di < ir + 0.8:
					var ia := clampf(ir - di + 0.5, 0.0, 1.0) * a
					var col := iris.lerp(iris.darkened(0.45), clampf(di / ir, 0.0, 1.0))
					if di < ir * 0.45:
						col = Color(0.05, 0.03, 0.03)
					_blend(img, x, y, col, ia)
				# upper lid: a band hugging the top of the ellipse
				var top := -sqrt(maxf(0.0, 1.0 - q.x * q.x)) * h
				var band := (1.6 + lid * 2.6) * k
				if py < top + band * (0.6 + lid) and py > top - band and inside > -0.15:
					_blend(img, x, y, lidc, clampf(1.0 - absf(py - top) / band, 0.0, 1.0))
			# outer-corner flick
			if u > 0.85 and u < 1.35 and absf(py + h * 0.45 + (u - 0.85) * h * 0.6) < 1.1 * k:
				_blend(img, x, y, lidc, 0.9)
	_disc(img, c + Vector2(-ir * 0.35, -h * 0.35), maxf(1.2, ir * 0.22), Color(1, 1, 1), 0.95)   # glint


## Brows, lashes, nose and lips of the feminine build, in place of the painted ones.
static func _soft_features(img: Image, skin: Color, hair: Color, k: float) -> void:
	var mid := 321.5
	var brow := hair.darkened(0.3) if hair.get_luminance() > 0.12 else hair
	var lip := skin.lerp(Color(0.72, 0.2, 0.24), 0.55)
	for s: float in [-1.0, 1.0]:
		var pts := [Vector2(19, 203), Vector2(29, 198.5), Vector2(40, 196.5), Vector2(49, 199), Vector2(55, 203)]
		for i in 4:
			_line(img, _lp(Vector2(mid + s * pts[i].x, pts[i].y)), _lp(Vector2(mid + s * pts[i + 1].x, pts[i + 1].y)), [4.6, 4.4, 3.4, 2.2][i] * k, brow, 0.95)
		var e: Vector2 = EYES[0 if s < 0 else 1]
		for i in 3:                                # lashes at the outer corner
			_line(img, _lp(e + Vector2(s * (7.0 + i * 1.6), -4.0 + i * 1.8)), _lp(e + Vector2(s * (11.5 + i * 1.9), -8.5 + i * 2.6)), 1.3 * k, Color(0.1, 0.06, 0.05), 0.9)
		_line(img, _lp(Vector2(mid + s * 3.0, 244.5)), _lp(Vector2(mid + s * 5.5, 243)), 2.2 * k, skin.darkened(0.28), 0.6)
		_line(img, _lp(Vector2(mid, 258.5)), _lp(Vector2(mid + s * 4.0, 256.6)), 3.0 * k, lip, 0.95)      # upper lip
		_line(img, _lp(Vector2(mid + s * 4.0, 256.8)), _lp(Vector2(mid + s * 12.0, 259.6)), 2.2 * k, lip, 0.95)
		_line(img, _lp(Vector2(mid, 263.2)), _lp(Vector2(mid + s * 6.5, 261.8)), 4.2 * k, lip.lightened(0.12), 0.95)
	_line(img, _lp(Vector2(mid - 10.5, 259.8)), _lp(Vector2(mid + 10.5, 259.8)), 1.1 * k, lip.darkened(0.4), 0.85)


static func _line(img: Image, a: Vector2, b: Vector2, wdt: float, col: Color, alpha := 0.88) -> void:
	var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2.ONE * (wdt + 2)
	var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2.ONE * (wdt + 2)
	var ab := b - a
	var l2 := maxf(ab.length_squared(), 0.0001)
	for y in range(int(lo.y), int(hi.y) + 1):
		for x in range(int(lo.x), int(hi.x) + 1):
			var p := Vector2(x + 0.5, y + 0.5)
			var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
			var d := p.distance_to(a + ab * t)
			_blend(img, x, y, col, alpha * clampf(wdt * 0.5 - d + 0.5, 0.0, 1.0))


static func _arc(img: Image, c: Vector2, r: float, a0: float, a1: float, wdt: float, col: Color) -> void:
	var n := 16
	for i in n:
		var t0 := lerpf(a0, a1, float(i) / n)
		var t1 := lerpf(a0, a1, float(i + 1) / n)
		_line(img, c + Vector2(cos(t0), sin(t0)) * r, c + Vector2(cos(t1), sin(t1)) * r, wdt, col)


## Ten face tattoos, symmetric unless noted, in sheet pixels mapped to the layer.
static func _tattoo(img: Image, t: int, ink: Color, k: float) -> void:
	var L := func(p: Vector2) -> Vector2: return _lp(p)
	var mid := 321.5
	match t:
		1:   # cheek lines: three slanted strokes under each eye
			for s: float in [-1.0, 1.0]:
				for i in 3:
					var x := mid + s * (40.0 + i * 6.0)
					_line(img, L.call(Vector2(x, 238)), L.call(Vector2(x + s * 4.0, 256)), 2.2 * k, ink)
		2:   # brow rune: a diamond and a bar between the brows
			var c := L.call(Vector2(mid, 186)) as Vector2
			var r := 7.0 * k
			_line(img, c + Vector2(0, -r), c + Vector2(r, 0), 2.0 * k, ink)
			_line(img, c + Vector2(r, 0), c + Vector2(0, r), 2.0 * k, ink)
			_line(img, c + Vector2(0, r), c + Vector2(-r, 0), 2.0 * k, ink)
			_line(img, c + Vector2(-r, 0), c + Vector2(0, -r), 2.0 * k, ink)
			_line(img, L.call(Vector2(mid, 160)), L.call(Vector2(mid, 176)), 2.0 * k, ink)
		3:   # tear marks: drops falling from the outer corners
			for s: float in [-1.0, 1.0]:
				var e: Vector2 = EYES[0 if s < 0 else 1]
				for i in 3:
					_disc(img, L.call(e + Vector2(s * 10.0, 16.0 + i * 8.0)), (2.6 - i * 0.5) * k, ink, 0.9)
		4:   # jaw tribal: hooked bands along the jaw
			for s: float in [-1.0, 1.0]:
				_arc(img, L.call(Vector2(mid + s * 30.0, 262)), 26.0 * k, PI * 0.15 if s > 0 else PI * 0.55, PI * 0.45 if s > 0 else PI * 0.85, 3.0 * k, ink)
				_line(img, L.call(Vector2(mid + s * 52.0, 262)), L.call(Vector2(mid + s * 44.0, 250)), 2.5 * k, ink)
		5:   # forehead sun: a disc and rays
			var c := L.call(Vector2(mid, 168)) as Vector2
			_disc(img, c, 5.0 * k, ink, 0.85)
			for i in 8:
				var a := TAU * i / 8.0
				_line(img, c + Vector2(cos(a), sin(a)) * 8.0 * k, c + Vector2(cos(a), sin(a)) * 13.0 * k, 1.8 * k, ink)
		6:   # eye slash: one scar-line through the left eye (asymmetric)
			_line(img, L.call(EYES[0] + Vector2(-10, -24)), L.call(EYES[0] + Vector2(8, 22)), 3.0 * k, ink)
		7:   # chin dots: a fan of dots on the chin
			for i in 5:
				_disc(img, L.call(Vector2(mid - 12.0 + i * 6.0, 276.0 + absf(i - 2.0) * -2.0)), 2.2 * k, ink, 0.9)
		8:   # temple vines: curling stems at both temples
			for s: float in [-1.0, 1.0]:
				var base := Vector2(mid + s * 68.0, 230)
				_arc(img, L.call(base + Vector2(0, -22)), 14.0 * k, PI * 0.5 + s * 0.4, PI * 1.5 + s * 0.4, 2.2 * k, ink)
				_disc(img, L.call(base + Vector2(-s * 4.0, -40)), 3.0 * k, ink, 0.85)
		9:   # warpaint: a broad band across both eyes
			for y in range(int(_lp(Vector2(0, 208)).y), int(_lp(Vector2(0, 233)).y)):
				_line(img, Vector2(_lp(Vector2(258, 0)).x, y), Vector2(_lp(Vector2(385, 0)).x, y), 1.4, ink, 0.55)
		10:  # guild sigil: a ring with a bar on the left cheek
			var c := L.call(Vector2(mid - 44.0, 252)) as Vector2
			_arc(img, c, 6.0 * k, 0.0, TAU, 2.0 * k, ink)
			_line(img, c + Vector2(0, -9.0 * k), c + Vector2(0, 9.0 * k), 1.8 * k, ink)


# ------------------------------------------------------------------ body shapes

## The parts of a feminine figure with a slider of their own ("figure" in
## walker_creator.json): a look holds each as a scale, 1 = as the body shape has it.
const FIGURE := ["bust", "waist", "hips", "thighs"]


## The body shape of a look with its own scales worked in.
static func body_of(look: Dictionary) -> Dictionary:
	var b: Dictionary = (pick("bodies", int(look.get("body", 3)) - 1) as Dictionary).duplicate(true)
	if not str(look.get("model", "")).ends_with("feminine"):
		b.erase("fem")
		return b
	var f: Dictionary = b.get("fem", {})
	var base: Dictionary = cfg().get("figure", {})
	var out := {}
	for k: String in FIGURE:
		out[k] = float(base.get(k, 1.0)) * float(f.get(k, 1.0)) * clampf(float(look.get(k, 1.0)), 0.0, 2.0)
	b["fem"] = out
	return b


## The same surface with the triangles over the chest cut finer, or there is
## nothing there to shape (the model has two rings of corners between collar
## and waist).
static func _finer(a: Array, per: int, inside: Callable) -> Array:
	var pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var nor: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
	var wts: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var out := PackedInt32Array()
	var mids := {}
	var mid := func(i: int, j: int) -> int:
		var key := Vector2i(mini(i, j), maxi(i, j))
		if mids.has(key):
			return mids[key]
		pos.append((pos[i] + pos[j]) * 0.5)
		nor.append((nor[i] + nor[j]).normalized())
		uv.append((uv[i] + uv[j]) * 0.5)
		var w := {}
		for q: int in [i, j]:
			for n in per:
				w[bones[q * per + n]] = float(w.get(bones[q * per + n], 0.0)) + wts[q * per + n] * 0.5
		var ks := w.keys()
		ks.sort_custom(func(x: int, y: int) -> bool: return w[x] > w[y])
		var sum := 0.0
		for n in mini(per, ks.size()):
			sum += w[ks[n]]
		for n in per:
			bones.append(ks[n] if n < ks.size() else 0)
			wts.append(w[ks[n]] / sum if n < ks.size() else 0.0)
		mids[key] = pos.size() - 1
		return pos.size() - 1
	for t in range(0, idx.size(), 3):
		var i := idx[t]
		var j := idx[t + 1]
		var k := idx[t + 2]
		if not (inside.call(pos[i]) or inside.call(pos[j]) or inside.call(pos[k])):
			out.append_array([i, j, k])
			continue
		var ij: int = mid.call(i, j)
		var jk: int = mid.call(j, k)
		var ki: int = mid.call(k, i)
		out.append_array([i, ij, ki, ij, j, jk, ki, jk, k, ij, jk, ki])
	var r: Array = []
	r.resize(Mesh.ARRAY_MAX)
	r[Mesh.ARRAY_VERTEX] = pos
	r[Mesh.ARRAY_NORMAL] = nor
	r[Mesh.ARRAY_TEX_UV] = uv
	r[Mesh.ARRAY_BONES] = bones
	r[Mesh.ARRAY_WEIGHTS] = wts
	r[Mesh.ARRAY_INDEX] = out
	return r


## The feminine figure, in the bind pose and by place alone (not by bone), so
## waist, hips and thighs run into each other without a step. f = body_of()["fem"].
static func _figure(pos: PackedVector3Array, f: Dictionary, box: AABB) -> void:
	var H := box.size.y
	for i in pos.size():
		var p := pos[i]
		var up := (p.y - box.position.y) / H
		if absf(p.x) > H * 0.15 or up < 0.2 or up > 0.84:
			continue                                     # arms, head, shins
		# waist: in, both ways
		var wa := float(f["waist"]) * exp(-pow((up - 0.605) / 0.042, 2.0))
		p.x *= 1.0 - 0.15 * wa
		p.z = 0.09 + (p.z - 0.09) * (1.0 - 0.1 * wa)
		# hips: out to the sides, and a little behind
		var hi := float(f["hips"]) * exp(-pow((up - 0.485) / 0.052, 2.0))
		p.x *= 1.0 + 0.15 * hi
		if p.z < 0.06:
			p.z -= H * 0.016 * hi * clampf((0.06 - p.z) / 0.12, 0.0, 1.0)
		# thighs: round their own middle, the inside less, so they do not run into each other
		var th := float(f["thighs"]) * smoothstep(0.24, 0.38, up) * (1.0 - smoothstep(0.43, 0.5, up))
		if th > 0.0:
			var s := signf(p.x) if absf(p.x) > 0.001 else 1.0
			var mid := Vector2(s * 0.19, 0.05)
			var o := Vector2(p.x, p.z) - mid
			o.x *= 1.0 + 0.13 * th * (1.0 if o.x * s > 0.0 else 0.35)
			o.y *= 1.0 + 0.13 * th
			p.x = mid.x + o.x
			p.z = mid.y + o.y
		# bust: two soft rounds, fuller below
		var bu := float(f["bust"])
		if bu > 0.0 and p.z > 0.0 and up > 0.6:
			for s: float in [-1.0, 1.0]:
				var dy := (up - 0.702) / (0.062 if up < 0.702 else 0.085)
				var dx := (p.x - s * 0.118) / 0.165
				var q := 1.0 - dx * dx - dy * dy
				if q > 0.0:
					p.z += H * 0.031 * bu * pow(q, 0.85)
		pos[i] = p


## A body shape (walker_creator.json "bodies") as pushes along soft normals in
## the bind pose: overall girth, shoulders, hips, arm and leg thickness, belly.
static func shaped_body(src: Mesh, skin: Skin, b: Dictionary) -> Mesh:
	var key := "body|%d|%s" % [src.get_rid().get_id(), JSON.stringify(b)]
	if _cache.has(key):
		return _cache[key]
	var a: Array = src.surface_get_arrays(0)
	var fem: Dictionary = b.get("fem", {})
	var full := src.get_aabb()
	if not fem.is_empty():
		var chest := func(p: Vector3) -> bool:
			var u := (p.y - full.position.y) / full.size.y
			return u > 0.61 and u < 0.8 and absf(p.x) < full.size.y * 0.1 and p.z > 0.0
		var n_per := (a[Mesh.ARRAY_BONES] as PackedInt32Array).size() / (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		for i in 2:
			a = _finer(a, n_per, chest)
	var pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var nor: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
	var wts: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / pos.size()
	var box := src.get_aabb()
	var soft := {}
	for i in pos.size():
		var kk := pos[i].snapped(Vector3.ONE * 0.002)
		soft[kk] = soft.get(kk, Vector3.ZERO) + nor[i]
	var H := box.size.y
	var girth := (float(b.get("w", 1.0)) - 1.0) * H * 0.16
	var brawn := 1.0 if fem.is_empty() else 0.45       # shoulders and arms of a slighter frame
	if not fem.is_empty():
		girth *= 0.45 if girth < 0.0 else 0.7
	for i in pos.size():
		var g := 0.0
		var sh := 0.0
		var hp := 0.0
		var ar := 0.0
		var lg := 0.0
		for j in per:
			var bn := str(skin.get_bind_name(bones[i * per + j]))
			var wt := wts[i * per + j]
			var gw := 0.5
			if bn in ["Hips", "Spine", "Chest", "UpperChest"]:
				gw = 1.0
			elif bn.contains("Hand") or bn.ends_with("Foot") or bn.ends_with("Toes"):
				gw = 0.12
			elif bn == "Head":
				gw = 0.1
			elif bn == "Neck" or bn.ends_with("ForeArm") or (bn.ends_with("Leg") and not bn.ends_with("UpLeg")):
				gw = 0.35
			g += gw * wt
			if bn in ["UpperChest", "LeftShoulder", "RightShoulder"] or bn.ends_with("Arm") and not bn.ends_with("ForeArm"):
				sh += wt
			if bn == "Hips" or bn.ends_with("UpLeg"):
				hp += wt
			if bn.ends_with("Arm"):
				ar += wt
			if bn.ends_with("Leg"):
				lg += wt
		var n := (soft[pos[i].snapped(Vector3.ONE * 0.002)] as Vector3).normalized()
		var up := (pos[i].y - box.position.y) / H
		var push := girth * g
		push += float(b.get("shoulders", 0.0)) * brawn * H * 0.5 * sh * exp(-pow((up - 0.76) / 0.08, 2.0))
		push += (float(b.get("hips", 0.0)) if fem.is_empty() else 0.0) * H * 0.5 * hp * exp(-pow((up - 0.5) / 0.07, 2.0))
		push += float(b.get("arms", 0.0)) * brawn * H * 0.4 * ar
		push += float(b.get("legs", 0.0)) * H * 0.4 * lg * (1.0 if up < 0.48 else 0.0)
		push += float(b.get("belly", 0.0)) * H * 0.6 * maxf(0.0, n.z) * exp(-pow((up - 0.56) / 0.07, 2.0))
		pos[i] += n * push
	if not fem.is_empty():
		_figure(pos, fem, box)
		_smooth(pos, nor, a[Mesh.ARRAY_INDEX], H)
		a[Mesh.ARRAY_NORMAL] = nor
	a[Mesh.ARRAY_VERTEX] = pos
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if per == 8 else 0)
	_cache[key] = out
	return out


## Normals of a shaped body, one for every place (the two sides of a seam share it).
static func _smooth(pos: PackedVector3Array, nor: PackedVector3Array, idx: PackedInt32Array, top: float) -> void:
	var sum := {}
	var at := PackedVector3Array()
	at.resize(pos.size())
	for i in pos.size():
		at[i] = pos[i].snapped(Vector3.ONE * 0.002)
	for t in range(0, idx.size(), 3):
		var n := (pos[idx[t + 2]] - pos[idx[t]]).cross(pos[idx[t + 1]] - pos[idx[t]])
		for j in 3:
			sum[at[idx[t + j]]] = sum.get(at[idx[t + j]], Vector3.ZERO) + n
	for i in pos.size():
		if absf(pos[i].x) > top * 0.15 or pos[i].y < top * 0.22 or pos[i].y > top * 0.79:
			continue                       # untouched by _figure: as the model has it
		var n: Vector3 = sum.get(at[i], Vector3.ZERO)
		if n.length_squared() > 1e-12:
			nor[i] = n.normalized()


# ------------------------------------------------------------------ head shape

## Scales the head bone after the animation has posed it (a SkeletonModifier3D,
## so the clips never undo it); hair and beards hang on the bone and follow.
class HeadShape extends SkeletonModifier3D:
	var bone := "Head"
	var scale_v := Vector3.ONE

	func _process_modification() -> void:
		var sk := get_skeleton()
		if sk == null or scale_v == Vector3.ONE:
			return
		var bi := sk.find_bone(bone)
		if bi < 0:
			return
		sk.set_bone_pose_scale(bi, sk.get_bone_pose_scale(bi) * scale_v)
