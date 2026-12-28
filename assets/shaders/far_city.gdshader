// Far city skyline impostors (MultiMesh of unit boxes scaled to building size):
// simplified facade (plaster tint, window grid, random lit windows at night),
// discarded within `near_cut` m of the camera where real buildings stream in.
shader_type spatial;
render_mode cull_back, diffuse_burley;

uniform float near_cut = 240.0;
uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform vec3 haze : source_color = vec3(0.55, 0.64, 0.78);

varying vec3 lp;
varying vec3 ln;
varying vec3 w_pos;
varying vec3 bsize;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

void vertex() {
	bsize = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	lp = VERTEX * bsize;
	ln = NORMAL;
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Cull whole towers (by their centre) inside the streamed radius, so no
	// box is sliced into floating pieces at the boundary.
	vec3 origin = MODEL_MATRIX[3].xyz;
	if (distance(origin.xz, CAMERA_POSITION_WORLD.xz) < near_cut) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec3 base = COLOR.rgb * 0.48;
	if (abs(ln.y) > 0.5) {
		ALBEDO = base * 0.6;
	} else {
		bool sx = abs(ln.x) > 0.5;
		float u = (sx ? lp.z : lp.x) + 50.0;
		float y = lp.y + bsize.y * 0.5;
		float fu = fract(u / 3.0);
		float fy = fract(y / 3.5);
		bool win = fu > 0.25 && fu < 0.75 && fy > 0.3 && fy < 0.82 && y > 1.0 && y < bsize.y - 0.8;
		vec3 c = base;
		if (win) {
			c = vec3(0.1, 0.13, 0.18);
			float lit = step(hash(floor(vec2(u / 3.0, y / 3.5)) + w_pos.xz * 0.01), 0.42) * night;
			EMISSION = vec3(1.0, 0.6, 0.28) * lit * 0.5;
		}
		ALBEDO = c;
	}
	ROUGHNESS = 0.85;
	FOG = vec4(haze, smoothstep(200.0, 4000.0, distance(cam, w_pos)) * 0.65);
}
