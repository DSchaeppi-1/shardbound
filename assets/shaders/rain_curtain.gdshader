// Distant rain curtain (an approaching front): a tall card of falling grey
// streaks, soft at the sides and top, fading into the ground haze. Always
// faces the camera around Y. `amount` 0..1 = how close / heavy the front is.
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;   // grey on grey fog would vanish

uniform float amount = 0.0;
uniform vec3 tint : source_color = vec3(0.26, 0.28, 0.33);

float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

void vertex() {
	// Y-axis billboard.
	vec3 fwd = normalize(vec3(INV_VIEW_MATRIX[2].x, 0.0, INV_VIEW_MATRIX[2].z));
	vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), fwd));
	vec3 c = MODEL_MATRIX[3].xyz;
	vec3 sc = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), 1.0);
	vec3 wp = c + right * VERTEX.x * sc.x + vec3(0.0, 1.0, 0.0) * VERTEX.y * sc.y;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wp, 1.0);
}

void fragment() {
	vec2 uv = UV;
	float cols = 90.0;
	float lane = floor(uv.x * cols);
	float streak = smoothstep(0.55, 1.0, fract(uv.y * 3.0 + TIME * (1.6 + h(vec2(lane, 1.0))) + h(vec2(lane, 7.0))));
	float body = 0.55 + 0.45 * streak;
	float side = smoothstep(0.0, 0.25, uv.x) * smoothstep(1.0, 0.75, uv.x);
	float top = smoothstep(0.0, 0.3, uv.y);                   // fades into the cloud base
	float ground = smoothstep(1.0, 0.85, uv.y) * 0.6 + 0.4;
	ALBEDO = tint * (0.9 + 0.15 * streak);
	ALPHA = clamp(body * side * top * ground * amount * 0.7, 0.0, 1.0);
}
