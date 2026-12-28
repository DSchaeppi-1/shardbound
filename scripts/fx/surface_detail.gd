extends RefCounted
## Shared procedural surface detail for primitive-built characters: tileable
## noise normal maps (scales, chitin, feathers, fabric, leather, skin pores),
## applied triplanar to StandardMaterial3D so flashes, tints and dissolves keep
## working. Textures are generated once and cached (NoiseTexture2D builds on
## a worker thread).

static var _cache: Dictionary = {}


static func normal_tex(kind: String) -> NoiseTexture2D:
	if _cache.has(kind):
		return _cache[kind]
	var n := FastNoiseLite.new()
	var t := NoiseTexture2D.new()
	t.width = 256
	t.height = 256
	t.seamless = true
	t.as_normal_map = true
	match kind:
		"scales":
			n.noise_type = FastNoiseLite.TYPE_CELLULAR
			n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
			n.frequency = 0.06
			t.bump_strength = 6.0
		"chitin":
			n.noise_type = FastNoiseLite.TYPE_CELLULAR
			n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
			n.frequency = 0.025
			t.bump_strength = 4.0
		"feathers":
			n.noise_type = FastNoiseLite.TYPE_SIMPLEX
			n.frequency = 0.03
			n.fractal_octaves = 3
			t.bump_strength = 3.0
		"fabric":
			n.noise_type = FastNoiseLite.TYPE_VALUE
			n.frequency = 0.5
			n.fractal_octaves = 1
			t.bump_strength = 2.0
		"leather":
			n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
			n.frequency = 0.09
			n.fractal_octaves = 4
			t.bump_strength = 3.5
		_:   # skin / fur: fine pores
			n.noise_type = FastNoiseLite.TYPE_SIMPLEX
			n.frequency = 0.15
			n.fractal_octaves = 2
			t.bump_strength = 1.5
	t.noise = n
	_cache[kind] = t
	return t


## Add detail to a material in place. scale = repeats per metre (triplanar, object space).
static func apply(m: StandardMaterial3D, kind: String, scale: float = 1.5) -> void:
	m.normal_enabled = true
	m.normal_texture = normal_tex(kind)
	m.normal_scale = {"scales": 0.9, "chitin": 0.6, "feathers": 0.5, "fabric": 0.35, "leather": 0.6}.get(kind, 0.3)
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * scale
	m.rim_enabled = true
	m.rim = 0.12 if kind in ["fabric", "skin"] else 0.3
	m.rim_tint = 0.65
	match kind:
		"chitin":
			m.roughness = 0.3
			m.clearcoat_enabled = true
			m.clearcoat = 0.6
			m.clearcoat_roughness = 0.25
		"skin":
			m.subsurf_scatter_enabled = true
			m.subsurf_scatter_strength = 0.35
		"scales", "feathers":
			m.subsurf_scatter_enabled = true
			m.subsurf_scatter_strength = 0.15
