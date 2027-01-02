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
uniform float bald = 0.0;      // 1: no painted scalp (brows stay); 0.5: only the crown is bare
uniform float stubble = 0.0;
uniform float soft_face = 0.0;  // the sheet paints a beard shadow on everybody: 0.5 takes it off, 1 also the brows, nose and mouth (walker_look.gd draws others)
uniform float flash = 0.0;     // hit flash
uniform float bare = 0.0;      // 1: the painted outfit gives way to linen underwear (undershirt and shorts)
uniform vec3 linen : source_color = vec3(0.80, 0.76, 0.66);
uniform sampler2D face_tex : source_color, filter_linear_mipmap, repeat_disable;   // created eyes / tattoos (walker_look.gd)
uniform vec4 face_rect = vec4(0.21, 0.12, 0.21, 0.21);     // UV x, y, w, h the face layer covers
uniform float face_on = 0.0;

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
	float shoe = step(0.62, UV.x) * step(UV.y, 0.51) * m.g;                   // the shoes' patch, marked as hair
	c = mix(c, mix(pants_col * 0.75, skin_col, bare), shoe);
	float face = step(0.17, UV.y) * step(0.256, UV.x) * step(UV.x, 0.374);
	float crown = step(UV.x, 0.62) * step(UV.y, bald > 0.75 ? 0.32 : 0.11) * step(0.25, bald) * (1.0 - face);
	c = mix(c, skin_col, crown);
	float jaw = m.r * smoothstep(0.235, 0.26, UV.y) * (1.0 - smoothstep(0.30, 0.34, UV.y)) * step(0.2, UV.x) * step(UV.x, 0.43);
	c = mix(c, hair_col, jaw * stubble);
	if (soft_face > 0.25) {
		float below = step(0.2, UV.x) * step(UV.x, 0.43) * step(0.195, UV.y) * (1.0 - smoothstep(0.36, 0.42, UV.y));
		float brow = step(0.258, UV.x) * step(UV.x, 0.37) * step(0.1785, UV.y) * step(UV.y, 0.232);
		float mouth = step(0.24, UV.x) * step(UV.x, 0.385) * step(0.226, UV.y) * step(UV.y, 0.3) * (1.0 - m.g);
		c = mix(c, skin_col * 1.03, max(below * m.r, step(0.75, soft_face) * max(brow, mouth)));
	}
	c = mix(c, tunic_col * l / lum(REF_TUNIC), m.b);
	c = mix(c, pants_col * l / lum(REF_PANTS), m.a);
	float body = bare * step(0.468, UV.y);     // the lower half of the sheet is the painted outfit
	float legs = step(0.59, UV.x) * step(0.735, UV.y);                       // the trousers' patch, waist at its top
	float torso = step(0.085, UV.x) * step(UV.x, 0.545) * step(0.468, UV.y);
	float cloth = max(legs * step(UV.y, 0.86), torso);
	float weave = 0.94 + 0.06 * sin(UV.x * 900.0) * sin(UV.y * 900.0);
	c = mix(c, mix(skin_col, linen * weave, cloth), body);
	if (face_on > 0.5) {
		vec2 fuv = (UV - face_rect.xy) / face_rect.zw;
		if (fuv.x >= 0.0 && fuv.y >= 0.0 && fuv.x <= 1.0 && fuv.y <= 1.0) {
			vec4 f = texture(face_tex, fuv);
			c = mix(c, f.rgb, f.a);
		}
	}
	ALBEDO = mix(min(c, vec3(1.0)), vec3(1.0, 0.85, 0.8), flash);
	ROUGHNESS = 0.78;
	SPECULAR = 0.35;
	RIM = 0.35;
	RIM_TINT = 0.4;
	SSS_STRENGTH = 0.12 * max(m.r, body);
}
