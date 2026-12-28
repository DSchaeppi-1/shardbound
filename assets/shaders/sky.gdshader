// Procedural sky: day / sunset / night gradient, sun disc + halo, drifting fbm
// clouds and twinkling stars. main.gd drives `day` (0 night .. 1 noon) and
// `sunset` (0..1 near the horizon crossings); the sun direction is LIGHT0.
shader_type sky;
render_mode use_debanding;

uniform float day = 1.0;
uniform float sunset = 0.0;
uniform vec3 zenith_day : source_color = vec3(0.09, 0.27, 0.72);
uniform vec3 horizon_day : source_color = vec3(0.62, 0.76, 0.93);
uniform vec3 zenith_night : source_color = vec3(0.012, 0.022, 0.07);
uniform vec3 horizon_night : source_color = vec3(0.06, 0.08, 0.15);
uniform vec3 sunset_color : source_color = vec3(1.0, 0.45, 0.2);
uniform vec3 ground_color : source_color = vec3(0.28, 0.27, 0.25);
uniform float cloud_cover = 0.45;
uniform float cloud_speed = 0.004;
uniform float overcast : hint_range(0.0, 1.0) = 0.0;   // weather: grey sky, heavy clouds
// Night: LIGHT0 is the moon (main.gd mirrors it above the horizon). moon = how
// much of the night it is (0 day .. 1), moon_phase 0 new .. 0.5 full .. 1.
uniform float moon = 0.0;
// Approaching weather front: the sky darkens low on that side first.
uniform vec3 front_dir = vec3(1.0, 0.0, 0.0);
uniform float front = 0.0;
uniform float moon_phase = 0.5;
uniform float moon_size = 0.028;     // angular radius (rad)

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0, a = 0.5;
	for (int k = 0; k < 5; k++) { v += a * noise(p); p *= 2.03; a *= 0.5; }
	return v;
}

void sky() {
	vec3 d = EYEDIR;
	float h = clamp(d.y, -1.0, 1.0);
	vec3 sun_dir = LIGHT0_DIRECTION;
	float sun_dot = max(dot(d, sun_dir), 0.0);

	vec3 zen = mix(zenith_night, zenith_day, day);
	vec3 hor = mix(horizon_night, horizon_day, day);
	// Sunset glow hugs the horizon on the sun's side.
	float side = pow(sun_dot, 3.0) * 0.7 + 0.3;
	hor = mix(hor, sunset_color, sunset * side * (1.0 - smoothstep(0.0, 0.35, h)));
	// Rayleigh-ish falloff: bright milky band at the horizon, deep blue overhead.
	vec3 col = mix(hor, zen, pow(smoothstep(0.0, 1.0, h), 0.42));
	col += hor * 0.25 * exp(-max(h, 0.0) * 14.0) * day;            // horizon haze band
	vec3 grey = vec3(0.42, 0.44, 0.48) * (0.25 + 0.75 * day);
	col = mix(col, grey, overcast * 0.75);
	if (h < 0.0) {
		col = mix(hor, ground_color * (0.15 + 0.85 * day), smoothstep(0.0, -0.15, h));
	}

	// Sun disc, tight corona and wide Mie glow (warmer near the horizon).
	if (LIGHT0_ENABLED) {
		float disc = smoothstep(0.99955, 0.99985, sun_dot);
		vec3 sc = LIGHT0_COLOR;
		float sunk = 1.0 - moon;
		col += sc * disc * 30.0 * sunk;
		col += sc * (pow(sun_dot, 300.0) * 1.6 + pow(sun_dot, 24.0) * 0.35 + pow(sun_dot, 4.0) * 0.12 * day) * (1.0 - overcast * 0.7) * sunk;
		if (moon > 0.0) {
			// Moon disc: a lit sphere seen face-on, the terminator set by the phase.
			vec3 t = normalize(cross(sun_dir, vec3(0.0, 1.0, 0.0)) + vec3(1e-4, 0.0, 0.0));
			vec3 b = cross(t, sun_dir);
			vec2 lp = vec2(dot(d, t), dot(d, b)) / moon_size;
			float r2 = dot(lp, lp);
			float lum = 0.5 - 0.5 * cos(moon_phase * 6.2831);          // 0 new .. 1 full
			if (dot(d, sun_dir) > 0.0 && r2 < 1.0) {
				vec3 n = vec3(lp, sqrt(1.0 - r2));
				vec3 sl = vec3(sin(moon_phase * 6.2831), 0.0, -cos(moon_phase * 6.2831));
				float lit = smoothstep(-0.04, 0.12, dot(n, sl));
				float maria = 0.72 + 0.28 * smoothstep(0.35, 0.7, noise(lp * 2.6 + 3.0) * 0.6 + noise(lp * 6.0) * 0.4);
				vec3 mc = vec3(0.92, 0.94, 1.0) * maria;
				float edge = smoothstep(1.0, 0.92, r2);
				col = mix(col, mc * (lit * 1.6 + 0.035), edge * moon * (1.0 - overcast * 0.85));
			}
			// Soft halo, brighter near full.
			col += vec3(0.55, 0.62, 0.8) * (pow(sun_dot, 900.0) * 0.5 + pow(sun_dot, 60.0) * 0.09) * moon * (0.25 + 0.75 * lum) * (1.0 - overcast * 0.8);
		}
	}

	// Clouds on a dome projection, lit toward the sun, darker bellies.
	if (h > 0.0) {
		vec2 uv = d.xz / (h + 0.15) * 1.6 + vec2(TIME * cloud_speed, TIME * cloud_speed * 0.6);
		float cover = clamp(cloud_cover + overcast * 0.45, 0.0, 0.98);
		float dens = fbm(uv);
		float c = smoothstep(1.0 - cover, 1.0 - cover + 0.35, dens);
		// Self-shadow: sample again a step toward the sun.
		vec2 to_sun = normalize(sun_dir.xz + vec2(1e-4)) * 0.12;
		float dens2 = fbm(uv + to_sun);
		float shade = clamp(1.0 - (dens2 - dens) * 3.5, 0.45, 1.25);
		vec3 lit = mix(vec3(0.12, 0.13, 0.18), vec3(1.05, 1.02, 0.98), day) * (1.0 - overcast * 0.55);
		vec3 belly = mix(lit * 0.55, vec3(0.55, 0.6, 0.72) * day + 0.05, 0.5);
		vec3 cc = mix(belly, lit, clamp(shade - 0.45, 0.0, 1.0));
		cc = mix(cc, sunset_color * 1.3, sunset * 0.6);
		cc += LIGHT0_COLOR * pow(sun_dot, 12.0) * 0.6 * (1.0 - c) * day;   // silver lining
		// High wispy cirrus.
		float ci = smoothstep(0.55, 0.85, fbm(uv * vec2(0.35, 2.2) * 0.6 + 11.0)) * 0.35 * (1.0 - overcast);
		col = mix(col, lit * 0.95, ci * smoothstep(0.05, 0.4, h) * day);
		col = mix(col, cc, c * smoothstep(0.0, 0.12, h) * 0.9);

		// Stars fade in at night, hidden by clouds.
		vec2 sp = d.xz / (h + 0.05) * 90.0;
		float star = step(0.9975, hash(floor(sp))) * (0.6 + 0.4 * sin(TIME * 3.0 + hash(floor(sp) + 7.0) * 40.0));
		col += vec3(star) * (1.0 - day) * (1.0 - c) * smoothstep(0.05, 0.3, h);
	}
	if (front > 0.0) {
		vec2 fd = normalize(front_dir.xz + vec2(1e-4));
		float toward = max(dot(normalize(d.xz + vec2(1e-4)), fd), 0.0);
		float band = (1.0 - smoothstep(0.1, 0.85, h)) * smoothstep(-0.08, 0.04, h);
		float k = pow(toward, 2.0) * band * front;
		col = mix(col, vec3(0.16, 0.17, 0.21) * (0.35 + 0.65 * day), clamp(k * 1.1, 0.0, 0.9));
	}
	COLOR = col;
}
