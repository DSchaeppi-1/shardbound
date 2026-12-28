// River ribbon: like water.gdshader, but ripples scroll along UV.y (the
// downstream direction) and the banks (UV.x near 0 / 1) get a foam fringe.
// S33: the current runs faster and whiter where the bed drops (COLOR.r = the
// segment's slope from the streamer), stretched flow streaks show its
// direction, and foam rings rocks / banks the stream runs into (depth contact).
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_always, specular_schlick_ggx;

uniform vec3 shallow_color : source_color = vec3(0.25, 0.55, 0.55);
uniform vec3 deep_color : source_color = vec3(0.10, 0.32, 0.30);
uniform sampler2D wave_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D wave_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
uniform float flow_speed = 0.35;

varying float slope;

void vertex() {
	slope = COLOR.r;
}

float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

void fragment() {
	vec2 uv = UV;
	float rapid = smoothstep(0.15, 0.6, slope);             // 0 calm .. 1 white water
	float spd = flow_speed * (1.0 + rapid * 2.5);
	vec3 na = texture(wave_a, vec2(uv.x * 0.6, uv.y * 0.25 - TIME * spd * 0.25)).rgb;
	vec3 nb = texture(wave_b, vec2(uv.x * 1.3 + 0.37, uv.y * 0.55 - TIME * spd * 0.45)).rgb;
	NORMAL_MAP = normalize(na + nb - 1.0) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.7 + rapid * 0.5;
	float centre = 1.0 - abs(uv.x - 0.5) * 2.0;           // 0 at banks, 1 mid-stream
	float foam = (1.0 - smoothstep(0.0, 0.18, centre)) * (0.55 + 0.45 * sin(uv.y * 9.0 - TIME * 3.0));
	// Flow streaks: thin lanes of brighter water stretched downstream.
	float lane = floor(uv.x * 26.0);
	float streak = smoothstep(0.82, 1.0, fract(uv.y * 0.9 - TIME * spd * (0.7 + h21(vec2(lane, 3.0)) * 0.6) + h21(vec2(lane, 9.0))));
	streak *= step(0.55, h21(vec2(lane, 1.0))) * smoothstep(0.1, 0.4, centre);
	// Contact foam where the stream meets rocks and banks under the surface.
	float scene_z = texture(depth_tex, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(SCREEN_UV, scene_z) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, scene_z);
#endif
	vec4 vp = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	float thick = max(-vp.z / vp.w - (-VERTEX.z), 0.0);
	float contact = 1.0 - smoothstep(0.0, 0.35 + rapid * 0.4, thick);
	contact *= 0.6 + 0.4 * sin(TIME * 4.0 + uv.y * 20.0 + na.r * 6.0);
	foam = clamp(foam + contact * 0.8 + rapid * (0.35 + 0.4 * na.g), 0.0, 1.0);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	vec3 col = mix(shallow_color, deep_color, smoothstep(0.1, 0.8, centre));
	col += vec3(0.12, 0.14, 0.14) * streak;
	ALBEDO = mix(col, vec3(0.9), clamp(foam, 0.0, 0.8)) + fres * 0.08;
	ALPHA = clamp(mix(0.6, 0.9, centre) + foam * 0.25, 0.0, 1.0);
	ROUGHNESS = 0.07 + rapid * 0.2;
	SPECULAR = 0.6;
}
