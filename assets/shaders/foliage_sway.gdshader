// Wind sway for leaf canopies and bushes (works per MultiMesh instance:
// MODEL_MATRIX is the instance transform). Phase varies with world position
// so neighbouring trees don't move in lockstep; a faster flutter rides on top.
shader_type spatial;
render_mode cull_back, diffuse_burley;

uniform vec3 albedo : source_color = vec3(0.16, 0.42, 0.12);
uniform float roughness = 0.9;
uniform float sway = 0.12;       // metres
uniform float speed = 1.1;
uniform vec2 wind_dir = vec2(0.8, 0.6);

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float phase = origin.x * 0.07 + origin.z * 0.09;
	float t = TIME * speed + phase;
	float main_s = sin(t) * 0.7 + sin(t * 0.37 + 1.3) * 0.3;
	float flutter = sin(TIME * 6.0 + VERTEX.x * 3.0 + VERTEX.z * 2.0 + phase * 5.0) * 0.15;
	float up = clamp(VERTEX.y * 0.5 + 0.5, 0.0, 1.0);   // anchored low, freer high
	VERTEX.xz += normalize(wind_dir) * (main_s + flutter) * sway * up;
}

void fragment() {
	ALBEDO = albedo * (0.85 + 0.15 * COLOR.r);
	ROUGHNESS = roughness;
}
