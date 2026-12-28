// Fur shell: one of N offset copies of a creature part (chained with
// next_pass on the body material). Each shell pushes the surface out along the
// normal; strands are cells of the UV grid whose random height reaches this
// shell, tapering to a point, darker at the roots. Collapsed (no pixels) beyond
// max_dist so only nearby creatures pay for it.
shader_type spatial;
render_mode cull_back, diffuse_lambert_wrap, specular_disabled;

uniform float shell_t = 0.5;          // 0 = skin .. 1 = tips
uniform float fur_len = 0.06;         // object-space length
uniform float density = 60.0;         // strands per UV unit (v); u is doubled
uniform vec3 fur_color : source_color = vec3(0.5, 0.4, 0.3);
uniform float max_dist = 28.0;

float h21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = distance(wp, CAMERA_POSITION_WORLD);
	float len = fur_len * shell_t;
	VERTEX += NORMAL * len;
	VERTEX.y -= len * shell_t * 0.35;   // tips droop a little
	if (d > max_dist) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	vec2 g = UV * vec2(density * 2.0, density);
	vec2 id = floor(g);
	vec2 f = fract(g) - 0.5;
	float h = 0.35 + 0.65 * h21(id);              // this strand's height
	if (shell_t > h) {
		discard;
	}
	vec2 jitter = vec2(h21(id + 7.1), h21(id + 3.7)) - 0.5;
	float r = length(f - jitter * 0.3);
	if (r > 0.5 * (1.0 - shell_t / h) + 0.04) {
		discard;
	}
	float ao = mix(0.45, 1.05, shell_t / h);
	ALBEDO = fur_color * ao * (0.9 + 0.2 * h21(id + 1.3));
	ROUGHNESS = 0.95;
	BACKLIGHT = fur_color * 0.25 * shell_t;
}
