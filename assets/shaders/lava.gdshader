// Lava: slow two-layer flowing noise, glowing cracks, dark crust.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D flow_noise : filter_linear_mipmap, repeat_enable;
uniform vec3 crust : source_color = vec3(0.08, 0.04, 0.03);
uniform vec3 glow : source_color = vec3(1.0, 0.35, 0.05);
uniform float glow_energy = 2.2;

varying vec3 w_pos;

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(w_pos.x * 0.2 + TIME * 0.4) * 0.06;
}

void fragment() {
	vec2 uv = w_pos.xz * 0.04;
	float a = texture(flow_noise, uv + vec2(TIME * 0.006, TIME * 0.004)).r;
	float b = texture(flow_noise, uv * 2.3 - vec2(TIME * 0.009, -TIME * 0.005)).r;
	float heat = smoothstep(0.55, 0.8, a * 0.6 + b * 0.5);
	ALBEDO = mix(crust, glow * 0.6, heat);
	EMISSION = glow * heat * glow_energy * (0.8 + 0.2 * sin(TIME * 1.5 + a * 6.0));
	ROUGHNESS = mix(0.95, 0.4, heat);
}
