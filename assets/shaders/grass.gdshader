// Grass blades (MultiMesh). UV.y = 0 at the root, 1 at the tip. Per-blade
// colour comes from the MultiMesh instance colour (district ground tint).
// Blades shrink to nothing toward `fade_radius` so the streamed ring has no edge.
shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap;

uniform vec3 player_pos;
uniform float fade_radius = 40.0;
uniform float sway = 0.18;
uniform vec2 wind_dir = vec2(0.8, 0.6);
uniform vec3 tip_tint : source_color = vec3(1.3, 1.28, 0.8);

varying float tip;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float d = distance(origin.xz, player_pos.xz);
	float scale = 1.0 - smoothstep(fade_radius * 0.7, fade_radius, d);
	VERTEX *= scale;
	tip = UV.y;
	float gust = sin(TIME * 1.6 + origin.x * 0.15 + origin.z * 0.11) * 0.6 + sin(TIME * 4.1 + origin.x * 1.3) * 0.25;
	VERTEX.xz += normalize(wind_dir) * gust * sway * UV.y * UV.y;
}

void fragment() {
	vec3 base = COLOR.rgb * 0.55;
	float k = smoothstep(0.0, 1.0, tip);
	ALBEDO = mix(base, COLOR.rgb * tip_tint, k);
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
	// Self-shadow toward the root; sunlight glows through the thin tips.
	AO = mix(0.35, 1.0, k);
	AO_LIGHT_AFFECT = 0.7;
	BACKLIGHT = COLOR.rgb * vec3(0.6, 0.75, 0.3) * k;
}
