// Build-mode ghost: a translucent hologram of the piece - bright fresnel rim,
// slow upward scanlines and a gentle pulse; green when it can be placed, red
// when not. Unshaded, additive-ish over the scene, never casts or writes depth.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

uniform vec4 tint : source_color = vec4(0.3, 1.0, 0.4, 1.0);
uniform float pop = 0.0;          // 1 right after snapping to a new slot

varying vec3 w_pos;

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float rim = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.5);
	float scan = smoothstep(0.75, 1.0, sin((w_pos.y - TIME * 0.6) * 18.0) * 0.5 + 0.5);
	float pulse = 0.8 + 0.2 * sin(TIME * 4.0);
	float a = (0.10 + rim * 0.75 + scan * 0.12) * pulse + pop * 0.35;
	ALBEDO = tint.rgb * a * 1.6;
}
