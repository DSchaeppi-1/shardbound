// Enchantment overlay (Player.shine, M27): laid over a weapon's meshes or the
// walker's body as material_overlay. One material per school, all animated in
// the shader. style: 0 ember (flames licking up), 1 tide (frost glitter and a
// cold rim), 2 storm (crackling arcs that flicker), 3 gloom (dark smoke
// drifting off), 4 root (slow bark veins), 5 aether (rune bands rising).
shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never, shadows_disabled;

uniform vec4 col : source_color = vec4(1.0, 0.5, 0.2, 1.0);
uniform int style = 0;
uniform float grow = 0.012;
uniform float strength = 1.0;
uniform float scale = 6.0;          // pattern size in object units
uniform sampler2D noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform bool world_space = false;   // weapons: the pattern lives in the world (flames rise, whatever the blade's size)

varying vec3 op;

void vertex() {
	VERTEX += NORMAL * grow;
	op = world_space ? (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz : VERTEX;
}

void fragment() {
	float fres = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.0);
	vec2 q = vec2(op.x + op.z, op.y) * scale;
	float t = TIME;
	float k = 0.0;
	if (style == 0) {
		float a = texture(noise, q * 0.12 + vec2(0.0, -t * 0.9)).r;
		float b = texture(noise, q * 0.25 + vec2(t * 0.15, -t * 1.6)).r;
		k = smoothstep(0.45, 0.85, a * 0.6 + b * 0.5) * 1.2 + fres * 0.5;
	} else if (style == 1) {
		float g = texture(noise, q * 0.6).r;
		float tw = 0.5 + 0.5 * sin(t * 5.0 + g * 40.0);
		k = step(0.78, g) * tw * 1.4 + fres * 0.8;
	} else if (style == 2) {
		float arc = abs(texture(noise, q * 0.18 + vec2(t * 2.3, floor(t * 12.0) * 0.37)).r - 0.5);
		float flick = step(0.35, fract(sin(floor(t * 14.0)) * 43758.5));
		k = smoothstep(0.04, 0.0, arc) * 1.6 * flick + fres * 0.45;
	} else if (style == 3) {
		float s = texture(noise, q * 0.1 + vec2(t * 0.1, -t * 0.35)).r;
		k = smoothstep(0.5, 0.9, s) * 0.9 + fres * 0.6;
	} else if (style == 4) {
		float v = abs(texture(noise, q * 0.08 + vec2(0.0, -t * 0.05)).r - 0.5);
		k = smoothstep(0.05, 0.0, v) * (0.7 + 0.3 * sin(t * 1.5)) + fres * 0.3;
	} else {
		float band = smoothstep(0.85, 1.0, sin((op.y * scale * 0.6 - t * 1.2) * 3.14159) * 0.5 + 0.5);
		float g = texture(noise, q * 0.3).r;
		k = band * step(0.45, g) * 1.2 + fres * 0.55;
	}
	ALBEDO = mix(col.rgb, vec3(1.0), clamp(k - 0.9, 0.0, 0.5)) * (1.0 + k);
	ALPHA = clamp(k, 0.0, 1.0) * col.a * strength;
}
