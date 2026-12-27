// River ribbon: like water.gdshader, but ripples scroll along UV.y (the
// downstream direction) and the banks (UV.x near 0 / 1) get a foam fringe.
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_always, specular_schlick_ggx;

uniform vec3 shallow_color : source_color = vec3(0.25, 0.55, 0.55);
uniform vec3 deep_color : source_color = vec3(0.10, 0.32, 0.30);
uniform sampler2D wave_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D wave_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float flow_speed = 0.35;

void fragment() {
	vec2 uv = UV;
	vec3 na = texture(wave_a, vec2(uv.x * 0.6, uv.y * 0.25 - TIME * flow_speed * 0.25)).rgb;
	vec3 nb = texture(wave_b, vec2(uv.x * 1.3 + 0.37, uv.y * 0.55 - TIME * flow_speed * 0.45)).rgb;
	NORMAL_MAP = normalize(na + nb - 1.0) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.7;
	float centre = 1.0 - abs(uv.x - 0.5) * 2.0;           // 0 at banks, 1 mid-stream
	float foam = (1.0 - smoothstep(0.0, 0.18, centre)) * (0.55 + 0.45 * sin(uv.y * 9.0 - TIME * 3.0));
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	vec3 col = mix(shallow_color, deep_color, smoothstep(0.1, 0.8, centre));
	ALBEDO = mix(col, vec3(0.9), clamp(foam, 0.0, 0.7)) + fres * 0.08;
	ALPHA = clamp(mix(0.6, 0.9, centre) + foam * 0.25, 0.0, 1.0);
	ROUGHNESS = 0.07;
	SPECULAR = 0.6;
}
