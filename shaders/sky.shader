shader_type sky;

// Atmospheric procedural sky: a warm horizon, a deep zenith, a soft sun disc
// and slow drifting cloud layers. Everything is computed per-pixel, so the sky
// stays crisp at any resolution and needs no textures.

uniform vec3 zenith_color = vec3(0.10, 0.18, 0.34);
uniform vec3 horizon_color = vec3(0.78, 0.68, 0.54);
uniform vec3 ground_color = vec3(0.10, 0.09, 0.08);
uniform vec3 sun_color = vec3(1.0, 0.86, 0.62);
uniform float sun_size : hint_range(0.0005, 0.02) = 0.0022;
uniform float sun_glow : hint_range(0.0, 4.0) = 1.1;
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.46;
uniform float cloud_speed : hint_range(0.0, 0.02) = 0.0035;
uniform float haze : hint_range(0.0, 1.0) = 0.45;
uniform float exposure : hint_range(0.2, 3.0) = 1.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 6; i++) {
		v += a * noise2(p);
		p = p * 2.03 + vec2(11.7, 5.1);
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float up = clamp(d.y, -1.0, 1.0);

	// Base gradient. A pow curve keeps the horizon band narrow and natural.
	float t = pow(clamp(up, 0.0, 1.0), 0.42);
	vec3 col = mix(horizon_color, zenith_color, t);

	// Ground hemisphere, slightly warmer than the zenith.
	float g = pow(clamp(-up, 0.0, 1.0), 0.35);
	col = mix(col, ground_color, step(0.0, -up) * g);

	// Horizon haze — a glowing band that also hides the far plane seam.
	float band = exp(-abs(up) * 9.0);
	col += horizon_color * band * haze * 0.35;

	// Sun.
	vec3 sun_dir = -normalize(LIGHT0_DIRECTION);
	float cos_sun = clamp(dot(d, sun_dir), 0.0, 1.0);
	float disc = smoothstep(1.0 - sun_size, 1.0, cos_sun);
	float glow = pow(cos_sun, 220.0) * 0.55 + pow(cos_sun, 18.0) * 0.16;
	col += sun_color * (disc * 3.0 + glow * sun_glow);

	// Clouds: project the view direction onto a virtual plane above the camera.
	if (d.y > 0.015) {
		vec2 plane = d.xz / (d.y + 0.12);
		vec2 wind = vec2(TIME * cloud_speed, TIME * cloud_speed * 0.37);
		float base = fbm(plane * 0.55 + wind);
		float detail = fbm(plane * 1.9 - wind * 2.0);
		float mask = smoothstep(0.62 - cloud_cover * 0.34, 0.92, base * 0.72 + detail * 0.28);
		mask *= smoothstep(0.015, 0.18, d.y);
		vec3 lit = mix(vec3(0.56, 0.60, 0.70), sun_color, pow(cos_sun, 4.0) * 0.75);
		col = mix(col, lit, mask * 0.72);
	}

	COLOR = col * exposure;
}
