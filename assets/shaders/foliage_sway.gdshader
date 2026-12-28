// Foliage: wind sway for leaf canopies and bushes (per MultiMesh instance:
// MODEL_MATRIX is the instance transform; phase varies with world position so
// neighbouring trees don't move in lockstep, with a faster flutter on top).
// Shading: per-tree hue jitter, leaf-cluster noise in albedo and normal,
// baked crown occlusion (vertex colour red), translucent backlight and rim.
shader_type spatial;
render_mode cull_back, diffuse_burley;

uniform vec3 albedo : source_color = vec3(0.16, 0.42, 0.12);
uniform float roughness = 0.85;
uniform float sway = 0.12;       // metres
uniform float speed = 1.1;
uniform vec2 wind_dir = vec2(0.8, 0.6);
uniform float hue_jitter = 0.18;
uniform vec3 backlight_col : source_color = vec3(0.35, 0.5, 0.12);

varying vec3 w_pos;
varying float tree_rnd;

float hash3(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float vnoise(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), u.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), u.x), u.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), u.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), u.x), u.y), u.z);
}

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	tree_rnd = hash3(floor(origin * 0.5));
	float phase = origin.x * 0.07 + origin.z * 0.09;
	float t = TIME * speed + phase;
	float main_s = sin(t) * 0.7 + sin(t * 0.37 + 1.3) * 0.3;
	float flutter = sin(TIME * 6.0 + VERTEX.x * 3.0 + VERTEX.z * 2.0 + phase * 5.0) * 0.15;
	float up = clamp(VERTEX.y * 0.5 + 0.5, 0.0, 1.0);   // anchored low, freer high
	VERTEX.xz += normalize(wind_dir) * (main_s + flutter) * sway * up;
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Leaf clusters: two octaves of 3D noise drive brightness and bumps.
	float n1 = vnoise(w_pos * 2.2);
	float n2 = vnoise(w_pos * 6.5);
	float leaf = n1 * 0.65 + n2 * 0.35;
	vec3 tint = albedo * mix(vec3(0.88, 1.08, 0.82), vec3(1.15, 0.96, 0.78), tree_rnd) ;
	tint = mix(albedo, tint, hue_jitter / 0.18);
	float ao = mix(0.45, 1.0, COLOR.r);
	ALBEDO = tint * ao * (0.7 + 0.55 * leaf);
	vec3 bump = vec3(vnoise(w_pos * 6.5 + 3.1), vnoise(w_pos * 6.5 + 7.7), 1.0);
	NORMAL_MAP = vec3(bump.xy * 0.8 + 0.1, 1.0);
	NORMAL_MAP_DEPTH = 1.6;
	ROUGHNESS = roughness;
	SPECULAR = 0.25;
	BACKLIGHT = backlight_col * ao;
	RIM = 0.25;
	RIM_TINT = 0.6;
}
