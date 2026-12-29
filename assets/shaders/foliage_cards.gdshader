// Card-based tree crowns: alpha-cut leaf-cluster cards (assets/textures/foliage/
// leaf_card.png, drawn by tools/make_leaf_card.py) whose normals point out from
// the crown centre, so the whole crown shades like one soft rounded mass while
// the silhouette breaks up into leaves - the stylised-tree look.
// Wind sway matches foliage_sway.gdshader (same phase) so cards move with the core.
shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform sampler2D leaf_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 albedo : source_color = vec3(0.16, 0.42, 0.12);
uniform float roughness = 0.8;
uniform float sway = 0.12;
uniform float speed = 1.1;
uniform vec2 wind_dir = vec2(0.8, 0.6);
uniform vec3 backlight_col : source_color = vec3(0.45, 0.6, 0.15);
uniform float alpha_cut = 0.45;

varying float tree_rnd;
varying float card_rnd;

float hash3(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	tree_rnd = hash3(floor(origin * 0.5));
	card_rnd = COLOR.g;
	float phase = origin.x * 0.07 + origin.z * 0.09;
	float t = TIME * speed + phase;
	float main_s = sin(t) * 0.7 + sin(t * 0.37 + 1.3) * 0.3;
	float flutter = sin(TIME * 7.0 + card_rnd * 40.0 + phase * 5.0) * 0.3 * (1.0 - UV.y);
	float up = clamp(VERTEX.y * 0.5 + 0.5, 0.0, 1.0);
	VERTEX.xz += normalize(wind_dir) * (main_s * sway * up + flutter * 0.08);
}

void fragment() {
	vec4 tx = texture(leaf_tex, UV);
	// Per tree + per card hue shifts: warm sunlit tips, cooler deep leaves.
	vec3 tint = albedo * mix(vec3(0.85, 1.06, 0.8), vec3(1.2, 1.0, 0.7), tree_rnd);
	tint *= mix(0.82, 1.18, card_rnd);
	float ao = mix(0.35, 1.0, COLOR.r);
	ALBEDO = tx.rgb * 1.6 * tint * ao;
	ALPHA = tx.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	ROUGHNESS = roughness;
	SPECULAR = 0.3;
	BACKLIGHT = backlight_col * mix(0.5, 1.0, COLOR.r);
	RIM = 0.35;
	RIM_TINT = 0.7;
}
