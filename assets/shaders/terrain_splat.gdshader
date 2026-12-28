// Terrain splat: four ground layers chosen per biome (vertex alpha from
// GameData.ground_layer: 0 volcanic stony ash, 1/3 grass, 2/3 city / plaza
// cobbles, 1 swamp mud), forest-floor patches breaking up the grass,
// triplanar rock on slopes and snow on peaks. Vertex colour carries a soft
// per-district tint. Textures are Poly Haven CC0 1K sets (assets/CREDITS.md).
shader_type spatial;
render_mode blend_mix, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D ground_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;   // forest floor patches
uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ash_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ash_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D paving_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D paving_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D snow_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

uniform float ground_scale = 0.2;    // repeats per metre
uniform float paving_scale = 0.28;
uniform float rock_scale = 0.08;
uniform float snow_scale = 0.12;
uniform float tint_strength = 0.35;
uniform float slope_start = 0.2;     // 1 - normal.y where rock begins
uniform float slope_end = 0.45;
uniform float snow_height = 120.0;
uniform float snow_fade = 30.0;
uniform vec3 rock_tint : source_color = vec3(0.7, 0.67, 0.63);
uniform float wetness : hint_range(0.0, 1.0) = 0.0;   // weather: darker, glossier ground

varying vec3 w_pos;
varying vec3 w_nrm;

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

// Two-scale sample hides tiling at distance.
vec3 sample2(sampler2D t, vec2 uv) {
	return mix(texture(t, uv).rgb, texture(t, uv * 0.27 + 0.37).rgb, 0.35);
}

vec3 triplanar(sampler2D t, vec3 p, vec3 bw) {
	return texture(t, p.zy).rgb * bw.x + texture(t, p.xz).rgb * bw.y + texture(t, p.xy).rgb * bw.z;
}

void fragment() {
	vec3 bw = pow(abs(w_nrm), vec3(4.0));
	bw /= (bw.x + bw.y + bw.z);
	float slope = 1.0 - w_nrm.y;
	float macro = vnoise(w_pos.xz * 0.02) * 0.6 + vnoise(w_pos.xz * 0.07) * 0.4;
	float rock_w = smoothstep(slope_start, slope_end, slope + (macro - 0.5) * 0.08);
	float snow_w = clamp((w_pos.y - snow_height) / snow_fade, 0.0, 1.0) * (1.0 - rock_w * 0.6);

	float a = COLOR.a * 3.0;
	// Order ash - grass - paving - mud keeps the common borders (plaza / city
	// next to grassland) from blending through an unrelated layer.
	float w_ash = clamp(1.0 - abs(a - 0.0), 0.0, 1.0);
	float w_grass = clamp(1.0 - abs(a - 1.0), 0.0, 1.0);
	float w_pave = clamp(1.0 - abs(a - 2.0), 0.0, 1.0);
	float w_mud = clamp(1.0 - abs(a - 3.0), 0.0, 1.0);

	vec2 guv = w_pos.xz * ground_scale;
	vec3 col = vec3(0.0);
	vec3 nm = vec3(0.0);
	float rough = 0.0;
	if (w_grass > 0.0) {
		float patches = smoothstep(0.42, 0.62, macro);
		vec3 gr = mix(sample2(grass_albedo, guv), sample2(ground_albedo, guv * 0.9), patches * 0.7);
		float gl = dot(gr, vec3(0.299, 0.587, 0.114));
		float clum = max(dot(COLOR.rgb, vec3(0.333)), 0.05);
		vec3 hue = COLOR.rgb / clum;
		hue = mix(vec3(1.0), hue, 1.25);                   // push the district hue
		gr = mix(gr, vec3(gl) * hue * 0.8, 0.7 * (1.0 - patches * 0.5)) * 0.66;   // lush, district-tinted grass
		col += gr * w_grass;
		nm += texture(grass_normal, guv).rgb * w_grass;
		rough += 0.92 * w_grass;
	}
	if (w_mud > 0.0) {
		col += sample2(mud_albedo, guv * 0.8) * w_mud;
		nm += texture(mud_normal, guv * 0.8).rgb * w_mud;
		rough += 0.55 * w_mud;     // damp
	}
	if (w_ash > 0.0) {
		vec3 ash = sample2(ash_albedo, guv * 0.7);
		ash = mix(vec3(dot(ash, vec3(0.299, 0.587, 0.114))), ash, 0.35) * vec3(0.62, 0.52, 0.48);   // charred, less red
		col += ash * w_ash;
		nm += texture(ash_normal, guv * 0.7).rgb * w_ash;
		rough += 0.9 * w_ash;
	}
	if (w_pave > 0.0) {
		vec2 puv = w_pos.xz * paving_scale;
		col += texture(paving_albedo, puv).rgb * w_pave;
		nm += texture(paving_normal, puv).rgb * w_pave;
		rough += 0.75 * w_pave;
	}
	float lum = max(dot(COLOR.rgb, vec3(0.333)), 0.05);
	col = mix(col, col * (COLOR.rgb / lum), tint_strength * (1.0 - w_grass) * (1.0 - w_ash * 0.6));
	col *= 0.88 + 0.24 * macro;                       // break up repetition

	vec3 r = triplanar(rock_albedo, w_pos * rock_scale, bw) * rock_tint * 1.3;
	vec3 s = sample2(snow_albedo, w_pos.xz * snow_scale);
	col = mix(col, r, rock_w);
	col = mix(col, s, snow_w);
	float wet = wetness * (1.0 - snow_w);
	// Puddles: in rain, flat low-frequency hollows fill with standing water
	// (dark, mirror-smooth, flat normal -> SSR reflects the sky), with ripples.
	float hollow = smoothstep(0.5, 0.6, vnoise(w_pos.xz * 0.11) * 0.7 + vnoise(w_pos.xz * 0.37) * 0.3);
	float puddle = hollow * smoothstep(0.25, 0.75, wetness) * (1.0 - smoothstep(0.03, 0.09, slope)) * (1.0 - snow_w) * (1.0 - rock_w);
	vec2 cell = floor(w_pos.xz * 1.6);
	vec2 fc = fract(w_pos.xz * 1.6) - 0.5;
	float ph = fract(TIME * 1.3 + hash(cell) * 7.0);
	float ring = (1.0 - smoothstep(0.0, 0.05, abs(length(fc) - ph * 0.5))) * (1.0 - ph) * step(0.55, hash(cell + 3.1));
	ALBEDO = mix(col * mix(1.0, 0.62, wet), col * 0.28, puddle);

	vec3 rn = texture(rock_normal, w_pos.xz * rock_scale).rgb;
	NORMAL_MAP = mix(mix(nm, rn, rock_w), vec3(0.5, 0.5, 1.0), snow_w * 0.7);
	NORMAL_MAP = mix(NORMAL_MAP, vec3(0.5 + fc.x * ring * 0.6, 0.5 + fc.y * ring * 0.6, 1.0), puddle);
	NORMAL_MAP_DEPTH = 1.2;
	ROUGHNESS = mix(mix(mix(mix(rough, 0.85, rock_w), 0.6, snow_w), 0.2, wet), 0.03, puddle);
	METALLIC = puddle * 0.15;
	SPECULAR = 0.35;
}
