// Procedural building facade for the guild cities. One shared material:
// each building passes its size, tint and seed as instance uniforms.
// Plaster walls (CC0 Poly Haven texture), a window bay grid per 3.5 m floor
// with frames and mullions, ledges between floors, corner pilasters, a
// ground-floor shopfront and a cornice. Glass is glossy (SSR / sky reflections);
// at night a random subset of windows glows warm (`night` from main.gd).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D wall_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wall_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform float floor_h = 3.5;
uniform float bay_w = 3.0;
uniform vec3 glass_day : source_color = vec3(0.10, 0.14, 0.2);
uniform vec3 frame_col : source_color = vec3(0.86, 0.82, 0.74);

instance uniform vec3 size = vec3(10.0, 10.0, 10.0);
instance uniform vec3 tint : source_color = vec3(0.8, 0.75, 0.7);
instance uniform float seed = 0.0;

varying vec3 lp;
varying vec3 ln;
varying vec3 wp;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

void vertex() {
	lp = VERTEX;
	ln = NORMAL;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 half_s = size * 0.5;
	float y = lp.y + half_s.y;
	bool side_x = abs(ln.x) > 0.5;
	float u = side_x ? (lp.z + half_s.z) : (lp.x + half_s.x);
	float facade_w = side_x ? size.z : size.x;
	// Plaster: world-space planar mapping on the facade plane.
	vec2 tuv = vec2(side_x ? wp.z : wp.x, wp.y) * 0.22;
	vec3 plaster = texture(wall_albedo, tuv).rgb;
	vec3 nmap = texture(wall_normal, tuv).rgb;
	vec3 wall = plaster * tint * 1.25;
	float rough = 0.85;
	float metal = 0.0;
	vec3 emit = vec3(0.0);
	float ao = 1.0;

	if (abs(ln.y) > 0.5) {
		// Flat roof / underside: darker gravelled concrete.
		ALBEDO = plaster * tint * 0.7;
		ROUGHNESS = 0.95;
		NORMAL_MAP = nmap;
	} else {
		float bays = max(1.0, round((facade_w - 1.2) / bay_w));
		float bw = (facade_w - 1.2) / bays;
		float uu = u - 0.6;
		float fu = fract(uu / bw);
		float bay = floor(uu / bw);
		float fl = floor(y / floor_h);
		float fy = fract(y / floor_h);
		bool corner = uu < 0.0 || uu > facade_w - 1.2;
		bool top = y > size.y - 0.7;
		// Window rectangle (ground floor: tall shopfront).
		vec2 lo = fl < 0.5 ? vec2(0.1, 0.06) : vec2(0.24, 0.3);
		vec2 hi = fl < 0.5 ? vec2(0.9, 0.72) : vec2(0.76, 0.84);
		bool in_win = !corner && !top && fu > lo.x && fu < hi.x && fy > lo.y && fy < hi.y && y > 0.4;
		if (in_win) {
			vec2 wuv = vec2((fu - lo.x) / (hi.x - lo.x), (fy - lo.y) / (hi.y - lo.y));
			float fw = 0.07;
			bool frame = wuv.x < fw || wuv.x > 1.0 - fw || wuv.y < fw * 1.4 || wuv.y > 1.0 - fw;
			bool mull = abs(wuv.x - 0.5) < fw * 0.4 || (fl > 0.5 && abs(wuv.y - 0.62) < fw * 0.5);
			float rnd = hash(vec2(bay + seed * 17.0, fl + seed * 3.0 + (side_x ? 50.0 : 0.0)));
			if (frame || mull) {
				wall = frame_col * mix(vec3(1.0), tint, 0.3);
				rough = 0.6;
			} else {
				// Glass: dark, glossy, faint interior gradient; random blinds.
				float blind = step(0.75, rnd) * step(1.0 - 0.45 * rnd, wuv.y);
				wall = mix(glass_day * (0.7 + 0.6 * wuv.y), vec3(0.55, 0.5, 0.42), blind);
				rough = mix(0.06, 0.7, blind);
				metal = mix(0.5, 0.0, blind);
				float lit = step(rnd, 0.45) * night;
				vec3 warm = mix(vec3(1.0, 0.55, 0.22), vec3(1.0, 0.78, 0.5), hash(vec2(rnd, fl)));
				emit = warm * lit * (0.35 + 0.45 * hash(vec2(fl, bay))) * (0.6 + 0.4 * wuv.y);
				if (lit > 0.0) wall = mix(wall, warm * 0.25, 0.6);
				emit += vec3(0.05, 0.045, 0.035) * (1.0 - night) * step(rnd, 0.3);   // daytime interior hint
			}
			// Sill shadow just under the top of the window.
			ao *= mix(0.65, 1.0, smoothstep(0.0, 0.12, 1.0 - wuv.y));
		} else {
			// Ledge between floors and the cornice: lighter stone band, normal tilt.
			float ledge = (fl > 0.5 && fy < 0.07) ? 1.0 : 0.0;
			if (top) ledge = 1.0;
			if (ledge > 0.5) {
				wall = mix(wall, frame_col * 0.95, 0.75);
				nmap = vec3(0.5, top ? 0.25 : 0.7, 1.0);
				rough = 0.7;
			}
			if (corner) {
				wall *= 1.08;    // pilaster
				nmap = mix(nmap, vec3(uu < 0.0 ? 0.25 : 0.75, 0.5, 1.0), 0.5);
			}
			// Shadow under each ledge.
			if (fl > 0.5 && fy > 0.07 && fy < 0.16) ao *= mix(0.72, 1.0, (fy - 0.07) / 0.09);
			if (y > size.y - 1.1 && !top) ao *= 0.8;
		}
		ao *= mix(0.6, 1.0, smoothstep(0.0, 1.2, y));    // grime / contact at the street
		ALBEDO = wall * ao;
		ROUGHNESS = rough;
		METALLIC = metal;
		NORMAL_MAP = nmap;
		NORMAL_MAP_DEPTH = 0.8;
		EMISSION = emit;
		AO = ao;
	}
}
