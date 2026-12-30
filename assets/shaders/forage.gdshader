shader_type spatial;
// Wild plants (scripts/world/forage.gd): vertex colors, COLOR.a = how much it shines, a little wind.
render_mode cull_disabled, diffuse_lambert_wrap;

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	float w = VERTEX.y * VERTEX.y * 0.05;
	VERTEX.x += sin(TIME * 1.7 + at.x * 0.8 + VERTEX.y * 2.0) * w;
	VERTEX.z += cos(TIME * 1.3 + at.z * 0.8 + VERTEX.y * 2.0) * w;
}

void fragment() {
	vec3 c = pow(COLOR.rgb, vec3(1.8));
	ALBEDO = c;
	ROUGHNESS = 0.75;
	SPECULAR = 0.25;
	EMISSION = c * (0.14 + COLOR.a * 0.7);         // a touch of light of its own, to be found in the shade
	BACKLIGHT = c * 0.35;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
