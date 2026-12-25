// Water: two scrolling procedural normal maps, depth-faded colour and a foam
// line where the surface meets the terrain (DEPTH_TEXTURE), fresnel sky tint.
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_always, specular_schlick_ggx;

uniform vec3 shallow_color : source_color = vec3(0.25, 0.55, 0.55);
uniform vec3 deep_color : source_color = vec3(0.10, 0.32, 0.30);
uniform sampler2D wave_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D wave_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float wave_scale = 0.06;
uniform float wave_speed = 0.02;
uniform float depth_fade = 3.5;
uniform float foam_width = 0.35;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;

varying vec3 w_pos;

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(w_pos.x * 0.35 + TIME * 1.3) * 0.04 + cos(w_pos.z * 0.29 + TIME * 1.1) * 0.04;
}

void fragment() {
	vec2 uv = w_pos.xz * wave_scale;
	vec3 na = texture(wave_a, uv + vec2(TIME * wave_speed, TIME * wave_speed * 0.4)).rgb;
	vec3 nb = texture(wave_b, uv * 1.7 - vec2(TIME * wave_speed * 0.6, -TIME * wave_speed)).rgb;
	NORMAL_MAP = normalize(na + nb - 1.0) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.6;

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

	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	vec3 col = mix(shallow_color, deep_color, deep);
	float foam = 1.0 - smoothstep(0.0, foam_width, thickness);
	foam *= 0.45 + 0.25 * sin(TIME * 2.0 + w_pos.x * 1.7 + w_pos.z * 1.3);
	ALBEDO = mix(col, vec3(0.9), clamp(foam, 0.0, 1.0)) + fres * 0.08;
	ALPHA = clamp(mix(0.55, 0.92, deep) + foam * 0.3, 0.0, 1.0);
	ROUGHNESS = 0.06;
	METALLIC = 0.0;
	SPECULAR = 0.6;
}
