// What a window throws on the floor and through the air: its own picture, out of focus.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
uniform sampler2D pic : source_color, filter_linear_mipmap;
uniform float day : hint_range(0.0, 1.0) = 1.0;
uniform float strength = 0.6;
uniform float blur = 3.0;

void fragment() {
	vec3 c = textureLod(pic, UV, blur).rgb;
	vec2 e = smoothstep(vec2(0.0), vec2(0.22, 0.14), UV) * smoothstep(vec2(0.0), vec2(0.22, 0.14), 1.0 - UV);
	ALBEDO = c * c * 1.6;
	ALPHA = e.x * e.y * strength * day;
}
