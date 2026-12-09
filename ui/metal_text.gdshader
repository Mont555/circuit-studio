// 90s CD-ROM title lettering: metallic gradient face (gold / chrome / ruby) with a
// bright horizon line and an optional specular glint sweeping across.
// Only glyphs drawn in pure white are recoloured, so a Label's outline and shadow
// (drawn in their own colours) pass through untouched. Coordinates are the
// node's local pixels; CgiFx.metal_text() keeps the uniforms in step with the label.
shader_type canvas_item;

uniform int style = 0;  // 0 gold, 1 chrome, 2 ruby, 3 pearl (soft, for body text)
uniform float top_y = 0.0;  // local y of the first line's cap tops
uniform float height = 16.0;  // cap height in px
uniform float line_height = 0.0;  // > 0: gradient repeats every line (wrapped text)
uniform float width = 100.0;  // text width in px (glint travel)
uniform float glint = 1.0;  // 0 disables the sweep
uniform float glint_period = 4.0;  // seconds between sweeps
uniform float glint_offset = 0.0;  // de-syncs several labels

varying vec4 vcol;
varying vec2 lp;

void vertex() {
	vcol = COLOR;
	lp = VERTEX;
}

vec3 ramp(float t) {
	if (style == 1) {
		// Chrome: sky above the horizon, dark ground below, warm bounce light at the bottom.
		if (t < 0.52) return mix(vec3(1.0), vec3(0.45, 0.68, 1.0), t / 0.52);
		if (t < 0.6) return mix(vec3(0.12, 0.08, 0.22), vec3(0.35, 0.22, 0.4), (t - 0.52) / 0.08);
		return mix(vec3(0.35, 0.22, 0.4), vec3(1.0, 0.86, 0.75), (t - 0.6) / 0.4);
	}
	if (style == 3) {
		// Pearl: bright and readable, cool sheen with a faint lavender base.
		if (t < 0.5) return mix(vec3(1.0), vec3(0.8, 0.93, 1.0), t / 0.5);
		if (t < 0.58) return mix(vec3(0.66, 0.76, 0.95), vec3(0.74, 0.8, 1.0), (t - 0.5) / 0.08);
		return mix(vec3(0.74, 0.8, 1.0), vec3(0.93, 0.84, 1.0), (t - 0.58) / 0.42);
	}
	if (style == 2) {
		if (t < 0.5) return mix(vec3(1.0, 0.85, 0.85), vec3(1.0, 0.25, 0.22), t / 0.5);
		if (t < 0.58) return mix(vec3(0.35, 0.0, 0.04), vec3(0.6, 0.04, 0.08), (t - 0.5) / 0.08);
		return mix(vec3(0.6, 0.04, 0.08), vec3(1.0, 0.5, 0.4), (t - 0.58) / 0.42);
	}
	if (t < 0.5) return mix(vec3(1.0, 0.98, 0.8), vec3(1.0, 0.76, 0.18), t / 0.5);
	if (t < 0.58) return mix(vec3(0.5, 0.24, 0.0), vec3(0.75, 0.42, 0.04), (t - 0.5) / 0.08);
	return mix(vec3(0.75, 0.42, 0.04), vec3(1.0, 0.85, 0.4), (t - 0.58) / 0.42);
}

void fragment() {
	float face = step(0.98, min(vcol.r, min(vcol.g, vcol.b)));
	if (face > 0.5) {
		float y = lp.y - top_y;
		if (line_height > 0.0) {
			y = y - floor((lp.y - top_y + (line_height - height) * 0.5) / line_height) * line_height;
		}
		float t = clamp(y / height, 0.0, 1.0);
		vec3 col = ramp(t);
		// Glint: a slanted band that crosses the text once per period.
		float phase = mod(TIME + glint_offset, glint_period) / 0.7;
		float x = lp.x - (lp.y - top_y) * 0.6;
		float c = mix(-height, width + height, phase);
		float band = exp(-pow((x - c) / (height * 0.28), 2.0)) * step(phase, 1.0) * glint;
		col = mix(col, vec3(1.0), clamp(band, 0.0, 1.0) * 0.9);
		COLOR = vec4(col, COLOR.a);
	}
}
