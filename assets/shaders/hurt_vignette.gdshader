// Red screen-edge flash, strongest on the side the hit came from.
shader_type canvas_item;

uniform float strength = 0.0;
uniform vec2 dir = vec2(0.0, 1.0);   // screen space, y down

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float edge = smoothstep(0.55, 1.15, length(p));
	float side = clamp(dot(normalize(p + 1e-4), normalize(dir)) * 0.5 + 0.5, 0.0, 1.0);
	float a = edge * mix(0.35, 1.0, side * side) * strength;
	COLOR = vec4(0.75, 0.05, 0.03, a * 0.85);
}
