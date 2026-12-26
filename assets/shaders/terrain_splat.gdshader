// Terrain splat: biome-tinted ground, triplanar rock on slopes, snow on peaks.
// Textures are Poly Haven CC0 1K sets (see assets/CREDITS.md).
// Vertex colour carries the per-biome tint from GameData.ground_color().
shader_type spatial;
render_mode blend_mix, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D ground_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ground_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D snow_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D snow_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

uniform float ground_scale = 0.18;   // repeats per metre
uniform float rock_scale = 0.08;
uniform float snow_scale = 0.12;
uniform float tint_strength = 0.75;
uniform float slope_start = 0.18;    // 1 - normal.y where rock begins
uniform float slope_end = 0.42;
uniform float snow_height = 120.0;
uniform float snow_fade = 30.0;
uniform vec3 rock_tint : source_color = vec3(0.62, 0.60, 0.57);
uniform float wetness : hint_range(0.0, 1.0) = 0.0;   // weather: darker, glossier ground

varying vec3 w_pos;
varying vec3 w_nrm;

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// Two-scale sample hides tiling at distance.
vec3 sample2(sampler2D t, vec2 uv) {
	return mix(texture(t, uv).rgb, texture(t, uv * 0.23 + 0.37).rgb, 0.35);
}

vec3 triplanar(sampler2D t, vec3 p, vec3 bw) {
	return texture(t, p.zy).rgb * bw.x + texture(t, p.xz).rgb * bw.y + texture(t, p.xy).rgb * bw.z;
}

void fragment() {
	vec3 bw = pow(abs(w_nrm), vec3(4.0));
	bw /= (bw.x + bw.y + bw.z);
	float slope = 1.0 - w_nrm.y;
	float rock_w = smoothstep(slope_start, slope_end, slope);
	float snow_w = clamp((w_pos.y - snow_height) / snow_fade, 0.0, 1.0) * (1.0 - rock_w * 0.6);

	vec2 guv = w_pos.xz * ground_scale;
	vec3 g = sample2(ground_albedo, guv);
	float gl = dot(g, vec3(0.299, 0.587, 0.114));
	vec3 tinted = mix(g, vec3(gl) * COLOR.rgb * 1.55, tint_strength);
	vec3 r = triplanar(rock_albedo, w_pos * rock_scale, bw) * rock_tint * 1.4;
	vec3 s = sample2(snow_albedo, w_pos.xz * snow_scale);

	vec3 col = mix(tinted, r, rock_w);
	col = mix(col, s, snow_w);
	float wet = wetness * (1.0 - snow_w);
	ALBEDO = col * mix(1.0, 0.62, wet);

	vec3 gn = texture(ground_normal, guv).rgb;
	vec3 rn = texture(rock_normal, w_pos.xz * rock_scale).rgb;
	vec3 sn = texture(snow_normal, w_pos.xz * snow_scale).rgb;
	NORMAL_MAP = mix(mix(gn, rn, rock_w), sn, snow_w);
	NORMAL_MAP_DEPTH = 1.0;
	ROUGHNESS = mix(mix(mix(0.95, 0.85, rock_w), 0.6, snow_w), 0.25, wet);
	SPECULAR = 0.3;
}
