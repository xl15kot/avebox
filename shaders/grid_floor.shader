shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Large tiled floor for the arena / sandbox. Procedural grid, subtle checker
// and per-cell noise keep the huge plane from looking flat without textures.

uniform vec3 base_color = vec3(0.20, 0.22, 0.25);
uniform vec3 line_color = vec3(0.48, 0.52, 0.58);
uniform vec3 accent_color = vec3(0.90, 0.62, 0.26);
uniform float cells = 120.0;
uniform float line_width = 0.011;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.82;
uniform float accent_step = 8.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 uv = UV * cells;
	vec2 g = abs(fract(uv) - 0.5);
	float line = 1.0 - smoothstep(0.5 - line_width * cells, 0.5, max(g.x, g.y));
	float cell = hash21(floor(uv));
	vec3 col = base_color * (0.86 + cell * 0.22);
	col = mix(col, line_color, line * 0.55);
	// A warm accent every few metres, like painted service markings.
	vec2 av = floor(uv);
	float acc = step(0.5, fract(av.x / accent_step)) * step(0.5, fract(av.y / accent_step));
	acc *= (1.0 - smoothstep(0.0, 0.06, min(g.x, g.y)));
	col = mix(col, accent_color, acc * 0.18);
	ALBEDO = col;
	ROUGHNESS = roughness_value;
	METALLIC = 0.05;
	SPECULAR = 0.4;
}
