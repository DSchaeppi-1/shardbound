// Tiny flock bird: the wing vertices (|x| > 0.05) flap; phase per instance.
shader_type spatial;
render_mode cull_disabled, unshaded;

uniform vec3 color : source_color = vec3(0.08, 0.08, 0.1);

void vertex() {
	float phase = float(INSTANCE_ID) * 1.7;
	float flap = sin(TIME * 9.0 + phase) * 0.55;
	float w = clamp(abs(VERTEX.x) - 0.05, 0.0, 1.0);
	VERTEX.y += flap * w;
}

void fragment() {
	ALBEDO = color;
}
