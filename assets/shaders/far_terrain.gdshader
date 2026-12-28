// Far terrain: the coarse whole-world backdrop beyond the streamed chunks,
// rising into a mountain ring past the world edge. Vertex colour = biome tint.
// Fragments inside `near_cut` metres of the camera are discarded so the real
// chunks always win; slopes go to rock, peaks to snow. Fog does the rest.
shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform float near_cut = 230.0;
uniform float snow_line = 340.0;
uniform vec3 rock : source_color = vec3(0.3, 0.29, 0.28);
uniform vec3 snow : source_color = vec3(0.92, 0.94, 0.98);
uniform vec3 haze : source_color = vec3(0.5, 0.6, 0.76);   // own aerial perspective (overrides scene fog)
uniform float haze_max = 0.72;

varying vec3 w_pos;
varying vec3 w_nrm;

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

void fragment() {
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	if (distance(cam.xz, w_pos.xz) < near_cut) discard;
	float slope = 1.0 - w_nrm.y;
	vec3 col = mix(COLOR.rgb, vec3(dot(COLOR.rgb, vec3(0.333))), 0.35) * 0.7;
	col = mix(col, rock, smoothstep(0.25, 0.5, slope));
	float sn = smoothstep(snow_line - 40.0, snow_line + 40.0, w_pos.y + (hash(floor(w_pos.xz / 30.0)) - 0.5) * 40.0);
	col = mix(col, snow, sn * (1.0 - smoothstep(0.55, 0.8, slope) * 0.6));
	ALBEDO = col;
	ROUGHNESS = 0.95;
	float d = distance(cam, w_pos);
	FOG = vec4(haze, smoothstep(150.0, 4200.0, d) * haze_max);
}
