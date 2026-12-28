// Skin glow pass (M19): chained as next_pass on a creature's body material.
// Samples the skin's glow mask with the same object-space triplanar mapping
// StandardMaterial3D uses (uv1_scale, blend sharpness 1), so the glowing cracks
// / veins / spots sit exactly on the painted markings. Additive, unshaded.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;

uniform sampler2D glow_mask : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 uv_scale = vec3(1.0);
uniform vec3 glow_color : source_color = vec3(1.0, 0.5, 0.1);
uniform float energy = 1.5;
uniform float pulse = 0.15;

varying vec3 tri_pos;
varying vec3 tri_w;

void vertex() {
	tri_w = abs(NORMAL);
	tri_w /= dot(tri_w, vec3(1.0));
	tri_pos = VERTEX * uv_scale * vec3(1.0, -1.0, 1.0);
}

void fragment() {
	vec3 m = texture(glow_mask, tri_pos.xy).rgb * tri_w.z
		+ texture(glow_mask, tri_pos.zy * vec2(-1.0, 1.0)).rgb * tri_w.x
		+ texture(glow_mask, tri_pos.xz * vec2(1.0, -1.0)).rgb * tri_w.y;
	float p = 1.0 - pulse + pulse * sin(TIME * 2.3 + tri_pos.x * 3.0);
	ALBEDO = m * glow_color * energy * p;
}
