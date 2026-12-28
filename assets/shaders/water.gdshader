// Water: two scrolling procedural normal maps, depth-faded colour and a foam
// line where the surface meets the terrain (DEPTH_TEXTURE), fresnel sky tint.
// S31: animated shoreline foam bands that roll in towards the bank, and
// caustic light patterns projected onto the shallow bed (bed position is
// rebuilt from the depth buffer), scaled by daylight (`caustic_light`).
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_always, specular_schlick_ggx;

uniform vec3 shallow_color : source_color = vec3(0.25, 0.55, 0.55);
uniform vec3 deep_color : source_color = vec3(0.10, 0.32, 0.30);
uniform sampler2D wave_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D wave_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float wave_scale = 0.06;
uniform float wave_speed = 0.02;
uniform float depth_fade = 3.5;
uniform float foam_width = 0.3;
uniform float murk = 0.0;            // 0 clear lake .. 1 opaque marsh (rough, dull, no caustics)
uniform float caustic_light = 1.0;
uniform float caustic_scale = 0.55;
uniform float caustic_depth = 3.0;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;

varying vec3 w_pos;

// Caustic web: edge distance (F2 - F1) of an animated Voronoi cell field,
// so bright lines meet in a net like light focused by a rippled surface.
vec2 cell_hash(vec2 c) {
	return fract(sin(vec2(dot(c, vec2(127.1, 311.7)), dot(c, vec2(269.5, 183.3)))) * 43758.5453);
}

float caustic(vec2 p, float t) {
	vec2 ip = floor(p);
	vec2 fp = fract(p);
	float f1 = 9.0;
	float f2 = 9.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 h = cell_hash(ip + g);
			vec2 o = 0.5 + 0.4 * sin(vec2(t, t * 0.8) + 6.2831 * h);
			float d = length(g + o - fp);
			f2 = d < f1 ? f1 : min(f2, d);
			f1 = min(f1, d);
		}
	}
	float e = 1.0 - clamp((f2 - f1) / 0.22, 0.0, 1.0);
	return e * e * e;
}

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(w_pos.x * 0.35 + TIME * 1.3) * 0.04 + cos(w_pos.z * 0.29 + TIME * 1.1) * 0.04;
}

void fragment() {
	vec2 uv = w_pos.xz * wave_scale;
	vec3 na = texture(wave_a, uv + vec2(TIME * wave_speed, TIME * wave_speed * 0.4)).rgb;
	vec3 nb = texture(wave_b, uv * 1.7 - vec2(TIME * wave_speed * 0.6, -TIME * wave_speed)).rgb;
	NORMAL_MAP = normalize(na + nb - 1.0) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = mix(0.6, 0.25, murk);

	// Water thickness from the scene depth behind the surface.
	float scene_z = texture(depth_tex, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(SCREEN_UV, scene_z) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, scene_z);
#endif
	vec4 view_pos = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	float scene_dist = -view_pos.z / view_pos.w;
	float thickness = max(scene_dist - (-VERTEX.z), 0.0);
	float deep = clamp(thickness / depth_fade, 0.0, 1.0);
	vec3 bed_w = (INV_VIEW_MATRIX * vec4(view_pos.xyz / view_pos.w, 1.0)).xyz;

	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	vec3 col = mix(shallow_color, deep_color, max(deep, murk));
	// Contact foam right at the bank plus bands that roll in from ~1.6 m of
	// water thickness, broken up by the wave normals so they never look ruled.
	float brk = na.r * 0.6 + nb.g * 0.4;
	float contact = 1.0 - smoothstep(0.0, foam_width, thickness);
	float band_zone = 1.0 - smoothstep(0.3, 2.2, thickness);
	float band = sin(thickness * 7.0 - TIME * 1.6 + brk * 4.0);
	band = smoothstep(0.72, 0.95, band) * band_zone * smoothstep(0.35, 0.6, brk + 0.15);
	// Capped so a marsh that is shallow everywhere doesn't turn white.
	float foam = clamp(contact * (0.45 + 0.25 * brk) + band * 0.45, 0.0, 0.7) * (1.0 - murk * 0.75);   // still marsh water barely foams
	// Caustics on the bed, strongest in shallow water, refracted by the waves.
	vec2 cp = bed_w.xz * caustic_scale + (na.rg - 0.5) * 0.6;
	float cau = caustic(cp, TIME * 0.9) * 0.65 + caustic(cp * 1.7 + 3.1, TIME * 1.3) * 0.35;
	// Peak between ~0.4 m and caustic_depth: in a marsh that is a few cm deep
	// everywhere they would just wash the surface out.
	float shallow = (1.0 - murk) * smoothstep(0.1, 0.5, thickness) * (1.0 - smoothstep(0.6, caustic_depth, thickness));
	vec3 cau_col = vec3(0.85, 0.97, 0.9) * cau * shallow * caustic_light * (1.0 - foam);
	ALBEDO = mix(col, vec3(0.92), foam) + fres * 0.08 + cau_col * 0.4;
	EMISSION = cau_col * 0.2;
	ALPHA = clamp(mix(mix(0.5, 0.97, murk), 0.95, deep) + foam * 0.35, 0.0, 1.0);   // murk hides the pale bed
	ROUGHNESS = mix(0.06, 0.75, murk);   // murky water: the bright sky was mirrored white at grazing angles
	METALLIC = 0.0;
	SPECULAR = mix(0.6, 0.04, murk);
}
