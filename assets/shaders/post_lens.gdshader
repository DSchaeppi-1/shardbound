// Screen post-process (below the HUD layer): subtle vignette, chromatic
// fringing toward the frame edges, light sharpening to counter TAA softness and
// a gentle split-tone (cool shadows, warm highlights). Strengths are uniforms.
shader_type canvas_item;

uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float vignette = 0.32;
uniform float aberration = 0.0016;
uniform float sharpen = 0.35;
uniform float split_tone = 0.06;
uniform float speed_fx = 0.0;        // sprinting / fast mount: faint wind streaks at the edges

float h11(float x) { return fract(sin(x * 127.1) * 43758.5453); }

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 c = uv - 0.5;
	float r2 = dot(c, c);
	vec2 off = c * aberration * (r2 * 4.0);
	vec3 col;
	col.r = texture(screen, uv + off).r;
	col.g = texture(screen, uv).g;
	col.b = texture(screen, uv - off).b;
	// Unsharp mask (4 taps).
	vec2 px = SCREEN_PIXEL_SIZE;
	vec3 blur = (texture(screen, uv + vec2(px.x, 0)).rgb + texture(screen, uv - vec2(px.x, 0)).rgb +
		texture(screen, uv + vec2(0, px.y)).rgb + texture(screen, uv - vec2(0, px.y)).rgb) * 0.25;
	col += (col - blur) * sharpen;
	float l = dot(col, vec3(0.299, 0.587, 0.114));
	col += mix(vec3(-0.4, 0.0, 0.6), vec3(0.5, 0.15, -0.45), smoothstep(0.15, 0.75, l)) * split_tone * 0.25;
	col *= 1.0 - vignette * smoothstep(0.12, 0.55, r2 * 1.6);
	if (speed_fx > 0.01) {
		// Thin radial streaks rushing outward, only toward the frame edges.
		float ang = atan(c.y, c.x);
		float lane = floor(ang * 38.0);
		float rr = sqrt(r2);
		float dash = fract(rr * 3.0 - TIME * (2.2 + h11(lane) * 2.0) + h11(lane + 3.1));
		float streak = step(0.72, h11(lane + 9.7)) * smoothstep(0.0, 0.15, dash) * (1.0 - smoothstep(0.15, 0.5, dash));
		float edge = smoothstep(0.28, 0.62, rr);
		col += vec3(0.9, 0.95, 1.0) * streak * edge * speed_fx * 0.15;
		col *= 1.0 - speed_fx * 0.08 * smoothstep(0.2, 0.6, r2 * 1.6);   // tunnel a touch
	}
	COLOR = vec4(max(col, vec3(0.0)), 1.0);
}
