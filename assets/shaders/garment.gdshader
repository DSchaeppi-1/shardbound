// Clothing cut from the character's own mesh (wardrobe.gd). COLOR.r is 1 on the
// garment's edge and 0 inside, which makes the hem; UV is the body's.
shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform vec3 base : source_color = vec3(0.5, 0.4, 0.3);
uniform vec3 trim : source_color = vec3(0.3, 0.2, 0.15);
uniform vec3 glow : source_color = vec3(0.0);
uniform float metal = 0.0;
uniform float rough = 0.85;
uniform float detail = 8.0;
uniform float bump = 0.6;
uniform sampler2D bump_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

void fragment() {
	float hem = smoothstep(0.45, 0.6, COLOR.r);
	vec3 n = texture(bump_tex, UV * detail).rgb;
	float worn = 0.86 + 0.28 * n.r;
	ALBEDO = mix(base * worn, trim, hem);
	NORMAL_MAP = n;
	NORMAL_MAP_DEPTH = bump * (1.0 - hem * 0.6);
	METALLIC = metal * (1.0 - hem * 0.3);
	ROUGHNESS = mix(rough, rough * 0.8, hem);
	SPECULAR = 0.4;
	EMISSION = glow * hem * 1.6;
	if (!FRONT_FACING) {
		ALBEDO *= 0.35;
	}
}
