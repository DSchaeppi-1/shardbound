// Leaded windows: from inside they burn by day, from the street they glow by night.
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
uniform sampler2D pic : source_color, filter_linear_mipmap_anisotropic;
uniform float day : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec3 c = texture(pic, UV).rgb;
	float inside = FRONT_FACING ? 1.0 : 0.0;
	ALBEDO = c * mix(mix(1.7, 0.55, day), mix(0.5, 1.75, day), inside);
}
