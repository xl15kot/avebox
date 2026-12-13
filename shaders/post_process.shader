shader_type canvas_item;
render_mode unshaded;

// Cinematic post-processing pass for the game viewport.
//
// The game renders into a Viewport; this shader receives that texture and
// applies FXAA, a soft sharpen, exposure/contrast/saturation grading, a subtle
// split-tone, vignette, animated grain and — for the optional retro presets —
// ordered dithering with explicit colour depth. No CRT scanlines.

uniform sampler2D scene_tex : hint_albedo;
uniform vec2 scene_size = vec2(1280.0, 720.0);

uniform float exposure : hint_range(0.25, 3.0) = 1.0;
uniform float contrast : hint_range(0.5, 1.8) = 1.06;
uniform float saturation : hint_range(0.0, 2.0) = 1.08;
uniform vec3 lift_color = vec3(0.015, 0.012, 0.022);
uniform vec3 gain_color = vec3(1.02, 1.0, 0.97);
uniform float temperature : hint_range(-0.3, 0.3) = 0.015;
uniform float vignette : hint_range(0.0, 1.2) = 0.32;
uniform float grain : hint_range(0.0, 0.15) = 0.018;
uniform float sharpen : hint_range(0.0, 2.0) = 0.45;
uniform float chromatic : hint_range(0.0, 2.0) = 0.25;
uniform float color_depth : hint_range(2.0, 64.0) = 64.0;
uniform float dither_strength : hint_range(0.0, 2.0) = 0.0;
uniform float fade : hint_range(0.0, 1.0) = 0.0;
uniform vec3 fade_color = vec3(0.0, 0.0, 0.0);

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float bayer2(vec2 a) {
	a = floor(a);
	return fract(a.x * 0.5 + a.y * a.y * 0.75);
}

// Compact order-4 Bayer matrix (values 0..15).
float bayer4(vec2 p) {
	return bayer2(p * 0.5) * 0.25 + bayer2(p);
}

vec3 grade(vec3 c) {
	c *= exposure;
	// Gentle S-curve in linear-ish space.
	c = (c - 0.5) * contrast + 0.5;
	// Split tone: cool shadows, warm highlights.
	c += lift_color * (1.0 - smoothstep(0.0, 0.55, c));
	c *= gain_color;
	// Temperature (simple channel bias).
	c.r += temperature * 0.14;
	c.b -= temperature * 0.12;
	// Saturation.
	float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
	c = mix(vec3(luma), c, saturation);
	return c;
}

void fragment() {
	vec2 uv = UV;
	vec2 px = 1.0 / scene_size;

	// --- FXAA (edge-aware luma blend) -------------------------------------
	vec3 rgb_m = texture(scene_tex, uv).rgb;
	vec3 rgb_n = texture(scene_tex, uv + vec2(0.0, -px.y)).rgb;
	vec3 rgb_s = texture(scene_tex, uv + vec2(0.0,  px.y)).rgb;
	vec3 rgb_e = texture(scene_tex, uv + vec2( px.x, 0.0)).rgb;
	vec3 rgb_w = texture(scene_tex, uv + vec2(-px.x, 0.0)).rgb;

	vec3 luma = vec3(0.299, 0.587, 0.114);
	float lm = dot(rgb_m, luma);
	float ln = dot(rgb_n, luma);
	float ls = dot(rgb_s, luma);
	float le = dot(rgb_e, luma);
	float lw = dot(rgb_w, luma);
	float lmin = min(lm, min(min(ln, ls), min(le, lw)));
	float lmax = max(lm, max(max(ln, ls), max(le, lw)));
	float edge = smoothstep(0.035, 0.22, lmax - lmin);
	vec2 dir = normalize(vec2(-(ln - ls), (le - lw)) + vec2(1e-5));
	vec2 off = dir * px * 1.15;
	vec3 rgb_a = texture(scene_tex, uv + off).rgb;
	vec3 rgb_b = texture(scene_tex, uv - off).rgb;
	vec3 col = mix(rgb_m, (rgb_a + rgb_b) * 0.5, edge * 0.72);

	// --- Chromatic aberration, strongest at the frame edges ---------------
	vec2 cen = uv - vec2(0.5);
	float ca = chromatic * 0.0016 * dot(cen, cen);
	col.r = mix(col.r, texture(scene_tex, uv + cen * ca).r, 0.55);
	col.b = mix(col.b, texture(scene_tex, uv - cen * ca).b, 0.55);

	// --- Sharpen (unsharp mask) ------------------------------------------
	vec3 blur = (texture(scene_tex, uv + vec2(px.x, 0.0)).rgb
			+ texture(scene_tex, uv - vec2(px.x, 0.0)).rgb
			+ texture(scene_tex, uv + vec2(0.0, px.y)).rgb
			+ texture(scene_tex, uv - vec2(0.0, px.y)).rgb) * 0.25;
	col += (col - blur) * sharpen;

	// --- Grade -----------------------------------------------------------
	col = grade(col);

	// --- Vignette --------------------------------------------------------
	float v = 1.0 - dot(cen, cen) * vignette * 1.85;
	col *= clamp(v, 0.0, 1.0);

	// --- Film grain ------------------------------------------------------
	float g = hash12(uv * scene_size + fract(TIME) * 137.0) - 0.5;
	col += g * grain;

	// --- Optional retro colour depth + ordered dither ---------------------
	if (color_depth < 63.5) {
		float steps = pow(2.0, color_depth);
		float d = (bayer4(uv * scene_size) - 0.5) * dither_strength / steps;
		col = floor((col + d) * steps + 0.5) / steps;
	}

	// --- Fade to black (menu transitions / death) ------------------------
	col = mix(col, fade_color, fade);

	COLOR = vec4(max(col, vec3(0.0)), 1.0);
}
