// Fake volumetric sun shafts for forest canopies. Each MultiMesh instance is a
// unit quad that the vertex shader stretches along the direction toward the
// sun (from its ground point up through the canopy) and turns to face the
// camera around that axis. Additive, soft-edged, flickering; main.gd drives
// sun_dir and strength (daylight, overcast, biome).
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 sun_dir = vec3(0.3, -0.8, 0.3);   // direction the light travels
uniform float strength : hint_range(0.0, 2.0) = 1.0;
uniform float width = 3.2;
uniform float shaft_len = 28.0;
uniform vec3 tint : source_color = vec3(1.0, 0.88, 0.62);

varying float along;
varying float fade;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 axis = normalize(-sun_dir);
	vec3 to_cam = CAMERA_POSITION_WORLD - origin;
	vec3 side = normalize(cross(axis, to_cam));
	float w = width * (0.7 + 0.6 * hash(origin.xz));
	float t = VERTEX.y + 0.5;                 // 0 at the ground .. 1 at the canopy
	vec3 world = origin + side * VERTEX.x * w * mix(1.0, 1.6, t) + axis * t * shaft_len;
	along = t;
	// Fade with distance and when looking straight down the shaft.
	float d = length(to_cam);
	fade = (1.0 - smoothstep(60.0, 120.0, d)) * smoothstep(2.0, 8.0, d);
	fade *= 1.0 - pow(abs(dot(normalize(to_cam), axis)), 6.0);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
	UV = vec2(VERTEX.x + 0.5, t);
}

void fragment() {
	float edge = smoothstep(0.0, 0.35, UV.x) * smoothstep(1.0, 0.65, UV.x);
	float base = smoothstep(0.0, 0.18, along) * (1.0 - smoothstep(0.55, 1.0, along));   // soft at ground and canopy
	float flicker = 0.75 + 0.25 * sin(TIME * 0.7 + UV.x * 9.0 + along * 4.0);
	float a = edge * base * flicker * fade * strength * 0.32;
	ALBEDO = tint;          // additive: the blend multiplies by ALPHA once
	ALPHA = a;
}
