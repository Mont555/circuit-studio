// Canvas backdrop: deep teal-to-purple "3D studio floor" with glowing grid dots,
// faint major lines every 4 cells and a lit border. Coordinates in grid cells.
shader_type canvas_item;

uniform vec2 origin_cells = vec2(0.0);
uniform vec2 size_cells = vec2(64.0, 48.0);
// 1 = boss job: blueprint blue with white lines (GDD).
uniform float blueprint : hint_range(0.0, 1.0) = 0.0;

varying vec2 cell;

void vertex() {
	cell = VERTEX / 16.0;
}

void fragment() {
	vec2 uv = (cell - origin_cells) / size_cells;
	vec3 col = mix(vec3(0.03, 0.15, 0.23), vec3(0.14, 0.05, 0.22), uv.y + 0.25 * uv.x);
	col = mix(col, mix(vec3(0.1, 0.34, 0.72), vec3(0.06, 0.2, 0.52), uv.y + 0.25 * uv.x), blueprint);
	float v = length(uv - 0.5) * 1.3;
	col *= 1.0 - 0.4 * v * v;

	float dd = length(abs(fract(cell + 0.5) - 0.5));
	float dot_aa = fwidth(dd) * 1.5;
	float dot_mask = 1.0 - smoothstep(0.05, 0.05 + dot_aa, dd);

	vec2 g = abs(fract(cell / 4.0 + 0.5) - 0.5) * 4.0;
	float lw = min(g.x, g.y);
	float line_mask = 1.0 - smoothstep(0.0, fwidth(lw) * 1.2, lw);

	vec3 line_col = mix(vec3(0.2, 0.65, 0.9), vec3(0.9, 0.95, 1.0), blueprint);
	col += line_col * line_mask * mix(0.16, 0.3, blueprint) + vec3(0.55, 0.9, 1.0) * dot_mask * 0.42;

	vec2 e = min(cell - origin_cells, origin_cells + size_cells - cell);
	col += vec3(0.3, 0.8, 1.0) * (1.0 - smoothstep(0.0, 0.5, min(e.x, e.y))) * 0.6;
	COLOR = vec4(col, 1.0);
}
