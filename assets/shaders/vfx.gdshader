// Shared spell VFX surface (scripts/fx/vfx.gd). One material per mode, shared
// by every effect of that kind; each instance animates through `life` (0 -> 1)
// and takes its own `tint`, so effects batch and nothing ticks in GDScript.
// Modes: 0 shell (fresnel + rune bands, wards, flashes), 1 ring band on the
// ground (novas, shockwaves), 2 beam (columns of light, streaming upward),
// 3 soft disc (ground glow, scorch light), 4 streak (lightning, trails),
// 5 fire (a filled, churning fireball core).
// Every mode erodes through scrolling noise as it dies, so nothing just fades.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform int mode = 0;
uniform sampler2D noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float scroll = 1.0;
uniform float bands = 6.0;          // rune bands (shell) / streaks (beam)
uniform float softness = 0.35;
uniform float depth_fade = 0.6;     // metres: soft where it meets the world
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;

instance uniform vec4 tint : source_color = vec4(1.0, 0.6, 0.2, 1.0);
instance uniform float life = 0.0;
instance uniform float energy = 2.0;
instance uniform float seed = 0.0;

varying vec3 lp;

void vertex() {
	lp = VERTEX;
}

// Colour over the pattern: white-hot where it is strongest, the tint, then a
// deeper tint at the edges (reads as heat / power rather than flat colour).
vec3 ramp(float k) {
	vec3 deep = tint.rgb * vec3(0.55, 0.45, 0.7);
	vec3 c = mix(deep, tint.rgb, smoothstep(0.0, 0.5, k));
	return mix(c, mix(tint.rgb, vec3(1.0), 0.6), smoothstep(0.85, 1.0, k) * 0.7);
}

void fragment() {
	float t = TIME * scroll + seed * 7.0;
	float n = texture(noise, UV * vec2(2.0, 1.0) + vec2(seed, -t * 0.35)).r;
	float n2 = texture(noise, UV * vec2(4.0, 2.0) - vec2(t * 0.21, seed)).r;
	float nn = n * 0.65 + n2 * 0.35;
	float k = 0.0;
	if (mode == 0) {
		float fres = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.2);
		float band = smoothstep(0.88, 1.0, sin((UV.y + t * 0.08) * bands * 6.2831) * 0.5 + 0.5);
		float rune = step(0.62, n2) * band;
		k = fres * 0.8 + rune * 0.7 + nn * 0.12 * (1.0 - life);
	} else if (mode == 1) {
		// UV.x around the torus, UV.y across the band: brightest on the leading edge.
		float across = abs(UV.y - 0.5) * 2.0;
		k = pow(1.0 - across, 3.0) * (0.45 + 0.75 * nn);
	} else if (mode == 2) {
		float streak = smoothstep(0.45, 1.0, texture(noise, vec2(UV.x * bands * 0.5, UV.y * 0.6 - t * 1.4)).r);
		float fres = pow(1.0 - abs(dot(NORMAL, VIEW)), 1.6);
		k = fres * 0.75 + streak * 0.7;
		k *= smoothstep(0.0, 0.08, UV.y) * smoothstep(1.0, 0.75, UV.y);
	} else if (mode == 3) {
		float r = length(UV - 0.5) * 2.0;
		k = pow(clamp(1.0 - r, 0.0, 1.0), 2.2) * (0.35 + 0.45 * nn);
	} else if (mode == 4) {
		float across = abs(UV.y - 0.5) * 2.0;
		k = pow(1.0 - across, 2.0) * (0.8 + 0.4 * n2);
	} else {
		// Filled fireball: brightest facing you, churning, ragged at the rim.
		float face = pow(abs(dot(NORMAL, VIEW)), 1.4);
		float churn = texture(noise, UV * vec2(3.0, 1.5) + vec2(-t * 0.25, -t * 0.6)).r;
		k = face * (0.35 + 0.9 * churn) + churn * 0.15;
	}
	// Erode through the noise as it dies: holes open first where noise is low.
	float erode = smoothstep(life - softness * 0.5, life + softness * 0.5, nn * 0.9 + 0.1);
	float a = clamp(k, 0.0, 1.0) * erode * tint.a;
	// Soft against the world (no hard intersection lines with ground or bodies).
	float depth = texture(depth_tex, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec4 world = INV_PROJECTION_MATRIX * vec4(vec3(SCREEN_UV, depth) * 2.0 - 1.0, 1.0);
#else
	vec4 world = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
#endif
	float scene_z = -world.z / world.w;
	float frag_z = -VERTEX.z;
	a *= clamp((scene_z - frag_z) / max(depth_fade, 0.001), 0.0, 1.0);
	ALBEDO = ramp(k) * energy;
	ALPHA = a;
}
