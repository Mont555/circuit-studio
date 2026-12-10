// Early-90s "pre-rendered CGI" look for schematic parts: each symbol is a 2D
// signed-distance shape, extruded with a rounded bevel and lit with Phong
// shading (plastic, chrome or glass), plus a soft drop shadow.
// Everything is in grid cells relative to the part origin; light is fixed in
// screen space, so rotated parts stay lit from the top-left.
shader_type canvas_item;

// 0 generic box, 1 AND, 2 OR, 3 XOR, 4 NAND, 5 NOR, 6 NOT, 7 input, 8 output, 9 badge,
// 10 axial (resistor / diode / Zener), 11 LED, 12 battery, 13 op-amp, 14 transistor
// (TO-92), 15 potentiometer (trimmer), 16 ground symbol, 17 inductor (copper coil),
// 18 transformer (laminated core + two windings), 19 mains (plug block + sine plate),
// 20 7-segment display, 21 LED bar graph (both: bezel + glass window, lit by `segs`),
// 22 microcontroller dev board (board, black chip, chrome pin studs, glass power LED)
uniform int shape = 0;
uniform int rot = 0;
uniform bool mirrored = false;
// Part-local body rect (x, y, w, h) for generic shapes and badges.
uniform vec4 body_rect = vec4(-0.5, -0.5, 1.0, 1.0);
// Materials: 0 plastic, 1 chrome, 2 glass.
uniform int base_mat = 0;
uniform int top_mat = 0;
uniform float base_bevel = 0.3;
uniform float top_bevel = 0.5;
uniform vec3 body_color : source_color = vec3(0.8, 0.2, 0.2);
uniform vec3 accent_color : source_color = vec3(0.9, 0.1, 0.1);
// rgb = tint colour, a = amount (selection, cutter target).
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 0.0);
// Hover wobble: rotation in radians about face_center, set each frame by PartView
// (which turns the printed labels by the same angle).
uniform float wobble_angle = 0.0;
// Screen-space centre / half height of the body, in cells from the part origin.
uniform vec2 face_center = vec2(0.0);
uniform float face_half_h = 1.0;
// Axial parts: up to 4 painted bands, rgb = colour, a = local x of the band (0 = none).
uniform vec4 bands[4];
// LEDs: 0 = dark, 1 = full brightness (above 1 = overdriven); burnt = grey and dead.
uniform float glow = 0.0;
uniform bool burnt = false;
// Potentiometer: wiper position 0..1, turns the knob's slot from -135 to +135 degrees.
uniform float dial = 0.5;
// Gate output bubble: -1 the shape's own (NAND, NOR, NOT have one), 0 none (buffer),
// 1 added (XNOR).
uniform int bubble = -1;
// Displays: bit i lights the segment (a..g) or bar (1..4) on pin i.
uniform int segs = 0;

varying vec2 cell;

// Microcontroller (shape 22): a 6-pin DIP, in part-local cells. Legs at x 0 and 4,
// y 1, 3, 5; the body between them, its pin-1 notch at the top.
const vec2 MCU_BODY_C = vec2(2.0, 3.0);
const vec2 MCU_BODY_H = vec2(1.45, 2.85);
const float MCU_LEG_X = 0.36;

vec2 to_local(vec2 c) {
	// Inverse of PlacedPart.transform_offset: undo rotation, then mirror.
	vec2 o = c;
	for (int i = 0; i < rot; i++) {
		o = vec2(o.y, -o.x);
	}
	if (mirrored) {
		o.x = -o.x;
	}
	return o;
}

float sd_box(vec2 p, vec2 c, vec2 h, float r) {
	vec2 q = abs(p - c) - h + vec2(r);
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

float sd_circle(vec2 p, vec2 c, float r) {
	return length(p - c) - r;
}

// Smooth intersection: max(a, b) with corners rounded over about k cells.
float smax(float a, float b, float k) {
	float h = clamp(0.5 - 0.5 * (b - a) / k, 0.0, 1.0);
	return mix(b, a, h) + k * h * (1.0 - h);
}

// D-shaped AND body: flat back at x=back, semicircle from x=join.
// One continuous distance (a strip with a round right cap, cut flat at the back),
// so there is no internal seam where the straight part meets the arc.
float sd_and(vec2 p, float back, float join, float r) {
	float cap = p.x <= join ? abs(p.y - 1.0) - r : length(p - vec2(join, 1.0)) - r;
	return max(back - p.x, cap);
}

// Shield-shaped OR body: two front arcs meeting at (3.4, 1), concave back.
float sd_or(vec2 p) {
	float front = max(length(p - vec2(0.8, 2.95)) - 3.25, length(p - vec2(0.8, -0.95)) - 3.25);
	return max(front, 2.3125 - length(p - vec2(-1.1125, 1.0)));
}

float sd_base(vec2 p) {
	vec2 bc = body_rect.xy + body_rect.zw * 0.5;
	vec2 bh = body_rect.zw * 0.5;
	if (shape == 1) {
		return sd_and(p, 0.7, 2.1, 1.35);
	} else if (shape == 2) {
		return sd_or(p);
	} else if (shape == 3) {
		float arc = max(abs(length(p - vec2(-1.1125, 1.0)) - 2.3125) - 0.08, abs(p.y - 1.0) - 1.25);
		float xo = min(sd_or(p - vec2(0.3, 0.0)), arc);
		return bubble == 1 ? min(xo, sd_circle(p, vec2(3.82, 1.0), 0.2)) : xo;
	} else if (shape == 4) {
		return min(sd_and(p, 0.7, 1.75, 1.35), sd_circle(p, vec2(3.33, 1.0), 0.22));
	} else if (shape == 5) {
		vec2 q = vec2(0.8 + (p.x - 0.8) * (2.6 / 2.3), p.y);
		return min(sd_or(q) * 0.9, sd_circle(p, vec2(3.33, 1.0), 0.22));
	} else if (shape == 6) {
		vec2 tip = vec2(2.25, 0.0);
		float tri = max(0.55 - p.x, max(dot(p - tip, normalize(vec2(0.75, -1.65))), dot(p - tip, normalize(vec2(0.75, 1.65)))));
		return bubble == 0 ? tri : min(tri, sd_circle(p, vec2(2.47, 0.0), 0.2));
	} else if (shape == 7) {
		return sd_box(p, vec2(-1.0, 0.0), vec2(0.82), 0.3);
	} else if (shape == 8) {
		return sd_box(p, vec2(1.0, 0.0), vec2(0.82), 0.3);
	} else if (shape == 9) {
		return sd_box(p, bc, bh - vec2(0.08), 0.25);
	} else if (shape == 10) {
		return sd_box(p, vec2(2.0, 0.0), vec2(1.35, 0.46), 0.42);
	} else if (shape == 11) {
		return sd_box(p, vec2(2.0, 0.0), vec2(0.95, 0.78), 0.25);
	} else if (shape == 12) {
		return sd_box(p, vec2(0.0, 2.1), vec2(0.82, 1.8), 0.4);
	} else if (shape == 13) {
		// Op-amp triangle: flat back at x = 0.7, tip at (3.5, 1).
		vec2 tip = vec2(3.5, 1.0);
		return max(0.7 - p.x, max(dot(p - tip, normalize(vec2(1.75, -2.8))), dot(p - tip, normalize(vec2(1.75, 2.8)))));
	} else if (shape == 14) {
		// Transistor (TO-92 package): a glossy disc with its right side cut flat.
		return smax(sd_circle(p, vec2(2.0, 2.0), 1.5), p.x - 3.0, 0.16);
	} else if (shape == 15) {
		// Trimmer pot: a square block between the end pins.
		return sd_box(p, vec2(2.0, 0.0), vec2(1.25, 0.95), 0.22);
	} else if (shape == 16) {
		// Ground: three bars, shorter going down; the pin's lead is the stem.
		float d = sd_box(p, vec2(0.0, 1.0), vec2(0.86, 0.12), 0.08);
		d = min(d, sd_box(p, vec2(0.0, 1.38), vec2(0.56, 0.12), 0.08));
		return min(d, sd_box(p, vec2(0.0, 1.74), vec2(0.26, 0.12), 0.08));
	} else if (shape == 17) {
		// Coil: an axial body a little fatter than a resistor (turns shaded in fragment()).
		return sd_box(p, vec2(2.0, 0.0), vec2(1.45, 0.55), 0.5);
	} else if (shape == 18) {
		// Transformer: the laminated steel core block.
		return sd_box(p, vec2(2.0, 2.0), vec2(1.78, 1.78), 0.18);
	} else if (shape == 19) {
		// Mains: a tall plug block on the body rect.
		return sd_box(p, bc, bh - vec2(0.12), 0.32);
	} else if (shape == 24) {
		// LDR: a round ceramic disc between the leads.
		return sd_circle(p, vec2(2.0, 0.0), 1.05);
	} else if (shape == 25) {
		// Thermistor: an egg-shaped epoxy bead.
		return sd_box(p, vec2(2.0, 0.0), vec2(0.8, 0.62), 0.58);
	} else if (shape == 23) {
		// Motor: a round chrome can on the body rect.
		return sd_circle(p, bc, min(bh.x, bh.y) - 0.2);
	} else if (shape == 22) {
		// Microcontroller: the DIP's black body, a half-round pin-1 notch in its top end.
		float notch = 0.3 - length(p - vec2(MCU_BODY_C.x, MCU_BODY_C.y - MCU_BODY_H.y));
		return smax(sd_box(p, MCU_BODY_C, MCU_BODY_H, 0.16), notch, 0.05);
	}
	return sd_box(p, bc, bh - vec2(0.12), 0.2);
}

// Potentiometer knob's screwdriver slot, turned to the wiper angle (dial).
float sd_pot_slot(vec2 p) {
	vec2 q = p - vec2(2.0, 0.0);
	float ang = mix(-2.356, 2.356, clamp(dial, 0.0, 1.0));
	vec2 r = vec2(q.x * cos(ang) + q.y * sin(ang), -q.x * sin(ang) + q.y * cos(ang));
	return sd_box(r, vec2(0.0), vec2(0.09, 0.48), 0.03);
}

// Mains: a raised sine wave (the AC symbol) across the top of the block.
float sd_sine(vec2 p) {
	vec2 q = p - vec2(0.0, 1.35);
	float wave = abs(q.y - 0.26 * sin(q.x * 4.6)) - 0.1;
	return max(wave, abs(q.x) - 0.6);
}

// Second layer: domes on terminals.
float sd_top(vec2 p) {
	if (shape == 7) {
		return sd_circle(p, vec2(-1.0, 0.0), 0.52);
	} else if (shape == 8) {
		return sd_circle(p, vec2(1.0, 0.0), 0.58);
	} else if (shape == 11) {
		return sd_circle(p, vec2(2.0, 0.0), 0.66);
	} else if (shape == 12) {
		return sd_box(p, vec2(0.0, 0.25), vec2(0.36, 0.2), 0.12);
	} else if (shape == 15) {
		// Pot knob; its slot is shaded in fragment() (sd_pot_slot).
		return sd_circle(p, vec2(2.0, 0.0), 0.66);
	} else if (shape == 18) {
		// Primary and secondary windings: copper bobbins on each side of the core.
		return min(sd_box(p, vec2(1.0, 2.0), vec2(0.55, 1.45), 0.3), sd_box(p, vec2(3.0, 2.0), vec2(0.55, 1.45), 0.3));
	} else if (shape == 19) {
		return sd_sine(p);
	} else if (shape == 24) {
		// LDR: the glass window over its light-sensitive track.
		return sd_circle(p, vec2(2.0, 0.0), 0.8);
	} else if (shape == 23) {
		// Motor: the copper shaft hub in the middle of the can.
		return sd_circle(p, body_rect.xy + body_rect.zw * 0.5, 0.62);
	} else if (shape == 20 || shape == 21) {
		// Smoked glass window in the bezel, right of the pin letters.
		return sd_box(p, vec2(2.9, 3.0), vec2(1.8, 3.55), 0.22);
	}
	return 1000.0;
}

// 7-segment geometry: one segment (pin i: a..g) of a slightly italic digit.
float sd_segment(vec2 p, int i) {
	vec2 q = vec2(p.x + (p.y - 3.0) * 0.12, p.y);
	float l = 2.05;
	float r = 3.85;
	float top = 0.35;
	float mid = 3.0;
	float bot = 5.65;
	float w = 0.21;
	float gap = 0.2;
	vec2 c;
	vec2 h;
	if (i == 0 || i == 3 || i == 6) {
		float y = i == 0 ? top : (i == 3 ? bot : mid);
		c = vec2((l + r) * 0.5, y);
		h = vec2((r - l) * 0.5 - gap, w);
	} else {
		float x = (i == 1 || i == 2) ? r : l;
		bool upper = i == 1 || i == 5;
		c = vec2(x, upper ? (top + mid) * 0.5 : (mid + bot) * 0.5);
		h = vec2(w, (upper ? mid - top : bot - mid) * 0.5 - gap);
	}
	return sd_box(q, c, h, w * 0.95);
}

// Bar graph: bar i (pin i: 1..4) beside its pin, bar 1 at the top (user decision).
float sd_bar(vec2 p, int i) {
	return sd_box(p, vec2(2.95, 2.0 * float(i)), vec2(1.45, 0.55), 0.14);
}

// Lit colour of a bar: green, green, amber, red from bar 1 (top) to bar 4.
vec3 bar_color(int i) {
	return i < 2 ? vec3(0.25, 1.0, 0.35) : (i == 2 ? vec3(1.0, 0.75, 0.15) : vec3(1.0, 0.2, 0.15));
}

// Display segments / bars: dim when off, glowing when lit (with a halo on the glass).
vec4 display_light(vec2 lp, float aa) {
	int count = shape == 20 ? 7 : 4;
	vec3 col = vec3(0.0);
	float alpha = 0.0;
	float halo = 0.0;
	vec3 halo_col = vec3(0.0);
	for (int i = 0; i < 7; i++) {
		if (i >= count) {
			break;
		}
		float d = shape == 20 ? sd_segment(lp, i) : sd_bar(lp, i);
		bool on = ((segs >> i) & 1) == 1;
		vec3 lit = shape == 20 ? vec3(1.0, 0.16, 0.1) : bar_color(i);
		float cov = clamp(0.5 - d / aa, 0.0, 1.0);
		if (cov > 0.0) {
			// Lit: hot core fading to the colour at the edge; off: a dim ghost.
			// (Bars are wide: a gentler core, or they wash out to white.)
			float core = clamp(-d * 3.5, 0.0, shape == 20 ? 0.6 : 0.22);
			vec3 c = on ? mix(lit, vec3(1.0, 0.92, 0.85), core) : lit * 0.16;
			col = mix(col, c, cov);
			alpha = max(alpha, cov);
		}
		if (on) {
			float g = exp(-max(d, 0.0) * 5.0) * 0.55;
			if (g > halo) {
				halo = g;
				halo_col = lit;
			}
		}
	}
	vec4 o = vec4(halo_col, halo);
	return vec4(mix(o.rgb, col, alpha), max(o.a, alpha));
}

// Extra layer (microcontroller only): 2 = the chrome legs, drawn under the body.
float sd_extra(vec2 p, int layer) {
	if (shape != 22) {
		return 1000.0;
	}
	// The DIP's chrome legs: three a side, one per pin (y 1, 3, 5).
	float y = clamp(floor(p.y / 2.0) * 2.0 + 1.0, 1.0, 5.0);
	float x = p.x < 2.0 ? MCU_LEG_X : 4.0 - MCU_LEG_X;
	return sd_box(p, vec2(x, y), vec2(0.3, 0.17), 0.07);
}

float sdl(int layer, vec2 c) {
	vec2 p = to_local(c);
	return layer == 0 ? sd_base(p) : (layer == 1 ? sd_top(p) : sd_extra(p, layer));
}

// Classic ray-traced chrome: sky above the horizon, brown floor below.
vec3 env_chrome(vec3 n, vec2 c) {
	vec3 r = reflect(vec3(0.0, 0.0, -1.0), n);
	float t = -r.y * 1.6 - 0.35 * (c.y - face_center.y) / face_half_h + 0.05;
	vec3 sky = mix(vec3(0.97, 0.98, 1.0), vec3(0.28, 0.42, 0.78), clamp(t, 0.0, 1.0));
	vec3 ground = mix(vec3(0.58, 0.45, 0.32), vec3(0.1, 0.08, 0.08), clamp(-t * 2.0, 0.0, 1.0));
	return t >= 0.0 ? sky : ground;
}

vec4 shade(int layer, vec2 c, float d, float aa, float bevel, int mat, vec3 color) {
	float cov = clamp(0.5 - d / aa, 0.0, 1.0);
	if (cov <= 0.0) {
		return vec4(0.0);
	}
	float e = 0.02;
	vec2 g = vec2(sdl(layer, c + vec2(e, 0.0)) - sdl(layer, c - vec2(e, 0.0)),
			sdl(layer, c + vec2(0.0, e)) - sdl(layer, c - vec2(0.0, e)));
	vec2 n2 = length(g) > 0.000001 ? normalize(g) : vec2(0.0);
	// Quarter-circle bevel profile: steep at the rim, flat on top.
	float u = 1.0 - clamp(-d / bevel, 0.0, 1.0);
	float slope = min(u / sqrt(max(1.0 - u * u, 0.001)), 5.0);
	vec3 n = normalize(vec3(n2 * slope, 1.0));
	vec3 l = normalize(vec3(-0.55, -0.75, 0.9));
	vec3 h = normalize(l + vec3(0.0, 0.0, 1.0));
	float diff = max(dot(n, l), 0.0);
	vec3 col;
	if (mat == 1) {
		float spec = pow(max(dot(n, h), 0.0), 40.0);
		col = env_chrome(n, c) * (0.55 + 0.45 * diff) + vec3(spec);
	} else if (mat == 2) {
		float spec = pow(max(dot(n, h), 0.0), 90.0);
		col = color * (0.8 + 0.6 * diff) + vec3(spec * 1.2);
	} else {
		float spec = pow(max(dot(n, h), 0.0), 60.0);
		col = color * (0.22 + 0.9 * diff) + vec3(spec * 0.9);
	}
	return vec4(col, cov);
}

void vertex() {
	cell = VERTEX / 16.0;
	if (wobble_angle != 0.0) {
		float a = wobble_angle;
		vec2 pivot = face_center * 16.0;
		vec2 d = VERTEX - pivot;
		VERTEX = pivot + vec2(d.x * cos(a) - d.y * sin(a), d.x * sin(a) + d.y * cos(a));
	}
}

void fragment() {
	vec4 vc = COLOR;
	vec2 c = cell;
	float d0 = sdl(0, c);
	float d1 = sdl(1, c);
	float aa0 = max(fwidth(d0), 0.0001);
	float aa1 = max(fwidth(d1), 0.0001);

	vec2 shadow_offset = vec2(0.16, 0.26);
	float ds = min(sdl(0, c - shadow_offset), sdl(1, c - shadow_offset));
	if (shape == 22) {
		ds = min(ds, sdl(2, c - shadow_offset));
	}
	vec4 o = vec4(0.0, 0.0, 0.0, 0.5 * (1.0 - smoothstep(-0.1, 0.3, ds)));

	// Per-pixel body colour: resistor colour bands, battery copper top.
	vec2 lp = to_local(c);
	vec3 base_col = body_color;
	if (shape == 10) {
		for (int i = 0; i < 4; i++) {
			if (bands[i].a > 0.0 && abs(lp.x - bands[i].a) < 0.11) {
				base_col = bands[i].rgb;
			}
		}
	} else if (shape == 12 && lp.y < 1.25) {
		base_col = vec3(0.86, 0.5, 0.16);
	} else if (shape == 17) {
		// Copper wire turns: bright wire, dark gaps between the turns.
		float turn = abs(fract((lp.x - 2.0) * 4.2) - 0.5);
		base_col *= mix(0.45, 1.0, smoothstep(0.08, 0.22, turn));
	} else if (shape == 18) {
		// Core laminations: thin dark seams across the steel.
		float seam = abs(fract(lp.y * 3.0) - 0.5);
		base_col *= mix(0.7, 1.0, smoothstep(0.42, 0.34, seam));
	}
	vec3 top_col = burnt ? vec3(0.22, 0.2, 0.2) : accent_color * (0.55 + 0.45 * clamp(glow, 0.0, 1.0));

	// LED light halo, under the body.
	if (shape == 11 && !burnt && glow > 0.02) {
		float r = length(lp - vec2(2.0, 0.0));
		float halo = clamp(glow, 0.0, 1.5) * 0.55 * exp(-r * r * 0.9);
		o = vec4(mix(o.rgb, accent_color + vec3(0.25), halo), max(o.a, halo));
	}

	if (shape == 22) {
		// The DIP's chrome legs go under its body; a dimple marks pin 1.
		float d2 = sdl(2, c);
		vec4 s2 = shade(2, c, d2, max(fwidth(d2), 0.0001), 0.12, 1, vec3(1.0));
		o = vec4(mix(o.rgb, s2.rgb, s2.a), s2.a + o.a * (1.0 - s2.a));
		float dimple = length(lp - vec2(MCU_BODY_C.x - MCU_BODY_H.x + 0.75, MCU_BODY_C.y - MCU_BODY_H.y + 0.45)) - 0.15;
		base_col *= mix(0.35, 1.0, smoothstep(-0.03, 0.03, dimple));
	}
	vec4 b = shade(0, c, d0, aa0, base_bevel, base_mat, base_col);
	o = vec4(mix(o.rgb, b.rgb, b.a), b.a + o.a * (1.0 - b.a));
	vec4 t = shade(1, c, d1, aa1, top_bevel, top_mat, top_col);
	if (shape == 11 && !burnt) {
		// Lit LED: hot white core.
		float core = clamp(glow, 0.0, 1.5) * exp(-pow(length(lp - vec2(2.0, 0.0)), 2.0) * 6.0);
		t.rgb += vec3(core) * 0.9 + accent_color * clamp(glow, 0.0, 1.0) * 0.35;
	}
	if (shape == 15) {
		// Pot slot: a dark groove in the knob's own grey, with a lit lower lip.
		float sl = sd_pot_slot(lp);
		t.rgb *= mix(0.35, 1.0, smoothstep(-0.02, 0.03, sl));
		float lip = smoothstep(0.05, 0.0, abs(sd_pot_slot(lp - vec2(0.0, 0.05)) - 0.0)) * step(0.0, sl);
		t.rgb += vec3(0.18) * lip;
	}
	if (shape == 24) {
		// LDR track: a zig-zag of dark cadmium lines across the window.
		vec2 q = lp - vec2(2.0, 0.0);
		float zig = abs(fract(q.y * 2.6 + abs(q.x) * 0.9) - 0.5);
		t.rgb *= mix(0.32, 1.0, smoothstep(0.12, 0.2, zig));
	}
	if (shape == 23) {
		// Motor hub: a slot that spins while the motor runs (glow = how hard).
		vec2 q = lp - (body_rect.xy + body_rect.zw * 0.5);
		float ang = TIME * 14.0 * clamp(glow, 0.0, 1.0);
		vec2 r = vec2(q.x * cos(ang) + q.y * sin(ang), -q.x * sin(ang) + q.y * cos(ang));
		float slot = sd_box(r, vec2(0.0), vec2(0.08, 0.46), 0.03);
		t.rgb *= mix(0.3, 1.0, smoothstep(-0.02, 0.03, slot));
	}
	if (shape == 18) {
		// Copper winding turns on the bobbins.
		float turn = abs(fract(lp.y * 4.0) - 0.5);
		t.rgb *= mix(0.55, 1.0, smoothstep(0.06, 0.2, turn));
	}
	o = vec4(mix(o.rgb, t.rgb, t.a), t.a + o.a * (1.0 - t.a));
	if ((shape == 20 || shape == 21) && t.a > 0.0) {
		// Segments shine through the glass window.
		vec4 dl = display_light(lp, max(length(fwidth(lp)), 0.0001));
		o.rgb = mix(o.rgb, dl.rgb, dl.a * t.a);
	}

	o.rgb = mix(o.rgb, tint.rgb, tint.a);
	COLOR = o * vc;
}
