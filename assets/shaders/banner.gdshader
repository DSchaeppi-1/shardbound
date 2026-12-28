// Cloth banner: hangs from its top edge (UV.y = 0) and ripples in the wind,
// more toward the free bottom edge. Two-sided, faintly translucent in sunlight.
shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform vec3 albedo : source_color = vec3(0.8, 0.2, 0.2);
uniform vec3 trim : source_color = vec3(0.95, 0.85, 0.5);
uniform float wave = 0.18;
uniform float speed = 2.2;

void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	float free = UV.y;
	float ph = TIME * speed + o.x * 0.3 + o.z * 0.2;
	VERTEX.z += (sin(ph + UV.y * 5.0 + UV.x * 2.0) * 0.7 + sin(ph * 1.7 + UV.y * 9.0) * 0.3) * wave * free;
	VERTEX.x += sin(ph * 0.8 + UV.y * 3.0) * wave * 0.25 * free;
}

void fragment() {
	float border = step(UV.x, 0.06) + step(0.94, UV.x) + step(0.9, UV.y) * step(UV.y, 0.95);
	vec3 c = mix(albedo, trim, clamp(border, 0.0, 1.0));
	float weave = sin(UV.x * 400.0) * sin(UV.y * 600.0) * 0.04;
	ALBEDO = c * (0.9 + weave);
	ROUGHNESS = 0.9;
	BACKLIGHT = c * 0.45;
	// Swallow-tail cut at the bottom.
	if (UV.y > 0.95 - abs(UV.x - 0.5) * 0.3 && UV.y > 0.86) {
		if (UV.y > 1.0 - abs(UV.x - 0.5) * 0.4) discard;
	}
}
