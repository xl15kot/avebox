shader_type canvas_item;
render_mode unshaded;

// Menu / pause backdrop. Deep vertical gradient, a faint warm accent on the
// left where the navigation lives, a cool rim light on the right and a subtle
// animated grain to keep large flat areas from banding.

uniform vec4 top_color : hint_color = vec4(0.045, 0.052, 0.071, 1.0);
uniform vec4 bottom_color : hint_color = vec4(0.008, 0.009, 0.014, 1.0);
uniform vec4 accent : hint_color = vec4(0.93, 0.68, 0.32, 1.0);
uniform vec4 rim : hint_color = vec4(0.35, 0.55, 0.85, 1.0);
uniform float opacity : hint_range(0.0, 1.0) = 1.0;
uniform float vignette : hint_range(0.0, 2.0) = 0.85;
uniform float grain : hint_range(0.0, 0.08) = 0.012;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec3 col = mix(top_color.rgb, bottom_color.rgb, UV.y);
	vec2 uv = UV * 2.0 - 1.0;

	// Vignette.
	col *= clamp(1.0 - dot(uv, uv) * vignette * 0.34, 0.0, 1.0);

	// Warm accent from the left, cool rim from the right.
	col += accent.rgb * 0.055 * smoothstep(0.48, 0.0, UV.x);
	col += rim.rgb * 0.035 * smoothstep(0.62, 1.0, UV.x);

	// Faint horizontal rule behind the wordmark.
	float line = smoothstep(0.0035, 0.0, abs(UV.y - 0.30));
	col += accent.rgb * line * 0.10;

	col += (hash12(UV * 1920.0 + fract(TIME)) - 0.5) * grain;

	float a = opacity;
	if (opacity < 0.999) {
		a = min(1.0, a + smoothstep(0.62, 0.04, UV.x) * 0.34);
	}
	COLOR = vec4(col, a);
}
