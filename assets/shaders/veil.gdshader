shader_type spatial;
// M23 Shadow Veil: a rippling dusk-violet rim and drifting smoke bands over a
// veiled creature and its rider. Used as material_overlay (drawn on top).
render_mode unshaded, blend_add, depth_draw_never, cull_back;

uniform vec3 rim_color : source_color = vec3(0.55, 0.3, 0.95);
uniform vec3 band_color : source_color = vec3(0.25, 0.1, 0.45);

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void fragment() {
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.5);
	float t = TIME * 0.6;
	float n = noise(wpos * 2.2 + vec3(0.0, -t * 2.0, t));
	float bands = smoothstep(0.55, 0.9, noise(wpos * vec3(0.8, 3.0, 0.8) + vec3(t, -t * 1.5, 0.0)));
	float pulse = 0.75 + 0.25 * sin(TIME * 3.0 + wpos.y * 2.0);
	ALBEDO = rim_color * fres * (0.6 + n) * pulse * 1.6 + band_color * bands * 0.5;
}
