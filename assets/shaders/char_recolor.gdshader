// Skinned characters (scripts/player/skinned_body.gd): the Kenney CC0 base skin
// recoloured per character at runtime. The mask (tools/make_walker_skins.py)
// marks skin / hair / tunic / trousers texels; each family takes its target
// colour scaled by the texel's brightness relative to the family's reference,
// so the painted shading and folds survive.
shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D base_tex : source_color, filter_linear_mipmap;
uniform sampler2D mask_tex : filter_linear_mipmap;
uniform vec3 skin_col : source_color = vec3(0.89, 0.66, 0.51);
uniform vec3 hair_col : source_color = vec3(0.29, 0.13, 0.09);
uniform vec3 tunic_col : source_color = vec3(0.5, 0.3, 0.15);
uniform vec3 pants_col : source_color = vec3(0.18, 0.15, 0.13);
uniform float flash = 0.0;     // hit flash

const vec3 REF_SKIN = vec3(0.961, 0.549, 0.416);
const vec3 REF_HAIR = vec3(0.569, 0.361, 0.286);
const vec3 REF_TUNIC = vec3(0.471, 0.522, 0.376);
const vec3 REF_PANTS = vec3(0.769, 0.561, 0.361);

float lum(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

void fragment() {
	vec3 b = texture(base_tex, UV).rgb;
	vec4 m = texture(mask_tex, UV);
	float l = lum(b);
	vec3 c = b;
	c = mix(c, skin_col * l / lum(REF_SKIN), m.r);
	c = mix(c, hair_col * l / lum(REF_HAIR), m.g);
	c = mix(c, tunic_col * l / lum(REF_TUNIC), m.b);
	c = mix(c, pants_col * l / lum(REF_PANTS), m.a);
	ALBEDO = mix(min(c, vec3(1.0)), vec3(1.0, 0.85, 0.8), flash);
	ROUGHNESS = 0.78;
	SPECULAR = 0.35;
	RIM = 0.35;
	RIM_TINT = 0.4;
	SSS_STRENGTH = 0.12 * m.r;
}
