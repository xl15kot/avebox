shader_type canvas_item;
render_mode unshaded;
// Фон меню/паузы: мягкий вертикальный градиент, угловая виньетка
// и слабый акцент у левого края (под текстовым меню).

uniform vec4 top_color : hint_color = vec4(0.055, 0.060, 0.075, 1.0);
uniform vec4 bottom_color : hint_color = vec4(0.012, 0.012, 0.019, 1.0);
uniform vec4 accent : hint_color = vec4(0.62, 0.68, 0.80, 1.0);
uniform float vignette : hint_range(0.0, 2.0) = 0.9;
// Для меню с 3D-фоном можно приоткрыть подложку. У паузы остаётся 1.0.
uniform float opacity : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec3 col = mix(top_color.rgb, bottom_color.rgb, UV.y);

	// угловая виньетка
	vec2 uv = UV * 2.0 - 1.0;
	col *= clamp(1.0 - dot(uv, uv) * vignette * 0.35, 0.0, 1.0);

	// лёгкое свечение у левого края
	col += accent.rgb * 0.05 * smoothstep(0.35, 0.0, UV.x);

	// Слева подпись должна читаться лучше, справа 3D-фон виден сильнее.
	float a = opacity;
	if (opacity < 0.999) {
		a = min(1.0, a + smoothstep(0.62, 0.05, UV.x) * 0.32);
	}
	COLOR = vec4(col, a);
}
