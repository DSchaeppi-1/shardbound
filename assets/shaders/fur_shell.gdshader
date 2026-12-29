// Fur shell: one of N offset copies of the creature body (chained with
// next_pass on the body material). Each shell pushes the surface out along the
// normal; a strand survives in a shell while its height reaches it, tapering
// to a point. S38 rewrite for the smooth baked bodies (which have no UVs):
// - strands are cells of an object-space 3D grid seen across the normal, so
//   the hair stands on any mesh;
// - colour comes from the skin's own pattern texture (triplanar, same scale),
//   so stripes and spots carry into the coat, with dark roots and pale tips;
// - strands are combed (tips swept back and down) and clumped (neighbouring
//   strands share a height, so the coat reads as locks, not velvet);
// - an optional mane makes the coat longer over the neck and shoulders.
// Collapsed (no pixels) beyond max_dist so only nearby creatures pay for it.
shader_type spatial;
render_mode cull_back, diffuse_lambert_wrap, specular_disabled;

uniform float shell_t = 0.5;          // 0 = skin .. 1 = tips
uniform float fur_len = 0.06;         // object-space length
uniform float density = 72.0;         // strands per object unit
uniform vec3 fur_color : source_color = vec3(0.5, 0.4, 0.3);
uniform sampler2D skin_tex : source_color, filter_linear_mipmap;
uniform bool use_skin = false;
uniform vec3 skin_scale = vec3(1.0);
uniform float tip_light = 0.25;       // pale tips (+) or dark tips (-)
uniform float clump = 0.6;
uniform float mane = 0.0;             // extra length over neck / shoulders (x)
uniform vec3 comb = vec3(0.0, -0.6, -1.0);
uniform float max_dist = 28.0;

varying vec3 o_pos;
varying vec3 o_nrm;
varying float len_k;

float h31(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

void vertex() {
	o_pos = VERTEX;
	o_nrm = NORMAL;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = distance(wp, CAMERA_POSITION_WORLD);
	// Mane: longer over the front-top of the body (neck, shoulders).
	float mk = smoothstep(0.9, 1.4, VERTEX.y) * smoothstep(-0.1, 0.5, VERTEX.z);
	len_k = 1.0 + mane * mk;
	float len = fur_len * len_k * shell_t;
	VERTEX += NORMAL * len;
	VERTEX += normalize(comb) * len * shell_t * 0.55;   // combed back and down
	if (d > max_dist) {
		VERTEX = vec3(0.0);
	}
}

vec3 tri_tex(vec3 p, vec3 n) {
	vec3 w = abs(n);
	w = pow(w, vec3(4.0));
	w /= (w.x + w.y + w.z);
	vec3 sp = p * skin_scale;
	return texture(skin_tex, sp.zy).rgb * w.x + texture(skin_tex, sp.xz).rgb * w.y + texture(skin_tex, sp.xy).rgb * w.z;
}

void fragment() {
	vec3 g = o_pos * density;
	vec3 id = floor(g);
	vec3 f = fract(g) - 0.5;
	// Clumps: strands share most of their height with a coarser cell.
	float hc = h31(floor(o_pos * density * 0.25));
	float h = 0.3 + 0.7 * mix(h31(id), hc, clump);
	if (shell_t > h) {
		discard;
	}
	vec3 jitter = vec3(h31(id + 7.1), h31(id + 3.7), h31(id + 5.3)) - 0.5;
	vec3 q = f - jitter * 0.8;
	vec3 n = normalize(o_nrm);
	float r = length(q - n * dot(q, n));          // distance across the strand
	float sw = 0.55 + 0.25 * h31(id + 9.2);         // strand width varies
	if (r > sw * (1.0 - shell_t / h) + 0.06) {
		discard;
	}
	vec3 base = use_skin ? tri_tex(o_pos, n) * fur_color : fur_color;
	float t = shell_t / h;
	float ao = mix(0.38, 1.0, t);
	vec3 col = base * ao * (0.88 + 0.24 * h31(id + 1.3));
	col = mix(col, col * (1.0 + tip_light) + vec3(max(tip_light, 0.0) * 0.08), smoothstep(0.6, 1.0, t));
	ALBEDO = col * COLOR.rgb;     // baked AO + countershading from the smooth body
	ROUGHNESS = 0.92;
	BACKLIGHT = base * 0.3 * shell_t;
}
