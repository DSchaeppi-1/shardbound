// Loot pillar: an open cylinder of light rising from a reward, soft at its
// silhouette edges, fading with height, shimmering upward. Additive, unshaded,
// no depth writes, so it reads from far away through dusk and fog.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled;

uniform vec4 tint : source_color = vec4(1.0, 0.8, 0.3, 1.0);
uniform float strength = 1.0;

varying float h;

void vertex() {
	h = UV.y;   // 0 top .. 1 bottom on CylinderMesh
}

void fragment() {
	float edge = pow(abs(dot(NORMAL, VIEW)), 1.6);              // bright core, soft rim
	float rise = 1.0 - h;                                        // 0 bottom .. 1 top
	float fade = (1.0 - smoothstep(0.0, 1.0, rise)) * smoothstep(0.0, 0.03, rise);
	float shimmer = 0.75 + 0.25 * sin(rise * 60.0 - TIME * 5.0);
	ALBEDO = tint.rgb * edge * fade * shimmer * strength * 2.0;
}
