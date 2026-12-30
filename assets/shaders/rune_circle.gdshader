shader_type spatial;
// The circle under a caster: rings and runes that draw themselves as the spell is spoken.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 col : source_color = vec4(1.0, 0.8, 0.4, 1.0);
uniform float progress = 0.0;    // 0..1 of the casting time
uniform float rings = 1.0;       // 1 cantrip, 2 sorcery, 3 high magic

float ring(float r, float at, float w) { return smoothstep(w, 0.0, abs(r - at)); }

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x) / TAU + 0.5;
	float drawn = step(a, progress);
	float v = ring(r, 0.94, 0.02) * drawn;
	for (float k = 1.0; k <= rings; k += 1.0) {
		float at = 0.94 - 0.19 * k;
		float spin = fract(a + TIME * 0.05 * (mod(k, 2.0) * 2.0 - 1.0));
		float n = 8.0 + 4.0 * k;
		float cell = floor(spin * n);
		vec2 q = vec2(fract(spin * n) - 0.5, (r - at - 0.095) * 9.0);
		float h = fract(sin(cell * 91.7 + k * 13.1) * 4375.5);
		float rune = step(abs(q.x + q.y * (h - 0.5)), 0.05) + step(abs(q.y - (h - 0.5) * 0.7), 0.09) * step(abs(q.x), 0.26);
		rune += step(abs(q.x - 0.2 * sign(h - 0.5)), 0.04) * step(abs(q.y), 0.3);
		v += min(rune, 1.0) * step(abs(q.y), 0.6) * step((k - 1.0) / rings, progress) * 0.8;
		v += ring(r, at, 0.012) * step(fract(a + 0.25 * k), progress);
	}
	v += (1.0 - smoothstep(0.0, 1.0, r)) * 0.18 * progress;
	ALBEDO = col.rgb * col.rgb * (0.9 + 0.6 * progress);
	ALPHA = clamp(v, 0.0, 1.0) * col.a * step(r, 1.0);
}
