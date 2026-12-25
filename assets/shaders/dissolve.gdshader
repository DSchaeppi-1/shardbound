// Death dissolve: noise threshold eats the mesh away with a glowing edge.
shader_type spatial;
render_mode cull_disabled;

uniform vec3 albedo : source_color = vec3(0.5);
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec3 edge_color : source_color = vec3(1.0, 0.55, 0.2);
uniform float edge_width = 0.08;
uniform sampler2D noise_tex : filter_linear, repeat_enable;

varying vec3 l_pos;

void vertex() {
	l_pos = VERTEX;
}

void fragment() {
	// Triplanar-ish noise lookup in object space so every part dissolves coherently.
	float n = texture(noise_tex, l_pos.xy * 0.9 + l_pos.z * 0.37).r * 0.6 + texture(noise_tex, l_pos.zy * 1.7).r * 0.4;
	float cut = progress * 1.15 - 0.05;
	if (n < cut) {
		discard;
	}
	float edge = 1.0 - smoothstep(cut, cut + edge_width, n);
	ALBEDO = albedo;
	EMISSION = edge_color * edge * 4.0 * step(0.001, progress);
	ROUGHNESS = 0.8;
}
