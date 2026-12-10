class_name PartArt
extends RefCounted
## Look of schematic parts, wires and pins in the 90s pre-rendered CGI style.
## Shared by the canvas, ghosts and the parts drawer. Presentation only.

const CELL := 16

enum Shape { BOX, AND, OR, XOR, NAND, NOR, NOT, INPUT, OUTPUT, BADGE, AXIAL, LED, BATTERY, OPAMP, TRANSISTOR, POT, GROUND, COIL, TRANSFORMER, MAINS, SEVEN_SEG, BAR_GRAPH, MCU, MOTOR, LDR, BEAD }
enum Mat { PLASTIC, CHROME, GLASS }

## Tube palettes: [edge, body, highlight].
const COPPER: Array[Color] = [Color("4a2108"), Color("c8742e"), Color("ffe2b0")]
const CHROME: Array[Color] = [Color("252a34"), Color("a9b4c6"), Color("ffffff")]
const GOLD: Array[Color] = [Color("5a3a00"), Color("e8b020"), Color("fff6c8")]
const DANGER: Array[Color] = [Color("4a0000"), Color("ff3030"), Color("ffd0d0")]

## Candy-plastic colour per gate (sim_type).
const GATE_COLORS := {
	"and": Color(0.86, 0.16, 0.2),
	"or": Color(0.16, 0.38, 0.92),
	"xor": Color(0.62, 0.22, 0.88),
	"nand": Color(0.98, 0.52, 0.1),
	"nor": Color(0.08, 0.7, 0.72),
	"xnor": Color(0.9, 0.25, 0.65),
	"not": Color(0.22, 0.78, 0.3),
	"buffer": Color(0.95, 0.74, 0.1),  # gold, so it never reads as a NOT
}

## Resistor colour code: digit -> band colour (black, brown, red, ... white).
const BAND_COLORS: Array[Color] = [
	Color("161616"), Color("7a3e12"), Color("d01818"), Color("f07010"), Color("f2d012"),
	Color("1f9a2c"), Color("1f4fd0"), Color("8a2ad0"), Color("8a8a8a"), Color("f4f4f4"),
]
const BAND_GOLD := Color("d8a628")

const GATE_SHAPES := {
	"and": Shape.AND, "or": Shape.OR, "xor": Shape.XOR, "nand": Shape.NAND,
	"nor": Shape.NOR, "xnor": Shape.XOR, "not": Shape.NOT, "buffer": Shape.NOT,
}

## Crisp at any canvas zoom (MSDF).
static func world_font() -> Font:
	return CgiFonts.world()


## Shader parameters for a part type.
static func style(def: PartDef) -> Dictionary:
	var body := def.get_body()
	var s := {
		"shape": Shape.BOX, "base_mat": Mat.PLASTIC, "top_mat": Mat.PLASTIC,
		"base_bevel": 0.2, "top_bevel": 0.5,
		"body_color": Color(0.78, 0.66, 0.45), "accent_color": Color.WHITE,
		"body_rect": Vector4(body.position.x, body.position.y, body.size.x, body.size.y),
		"bubble": -1,
	}
	var t := def.sim_type
	if GATE_SHAPES.has(t):
		s["shape"] = GATE_SHAPES[t]
		s["body_color"] = GATE_COLORS.get(t, Color.GRAY)
		if t == "xnor":
			s["bubble"] = 1  # XOR body with an output bubble
		elif t == "buffer":
			s["bubble"] = 0  # NOT's triangle without one
		s["base_bevel"] = 0.32
	elif t == "input":
		s["shape"] = Shape.INPUT
		s["base_mat"] = Mat.CHROME
		s["base_bevel"] = 0.18
		s["accent_color"] = Color(0.95, 0.12, 0.12)
		s["top_bevel"] = 0.52
	elif t == "output":
		s["shape"] = Shape.OUTPUT
		s["base_mat"] = Mat.CHROME
		s["base_bevel"] = 0.18
		s["top_mat"] = Mat.GLASS
		s["accent_color"] = Color(1.0, 0.68, 0.12)
		s["top_bevel"] = 0.58
	elif t == "display":
		# A black bezel with a smoked glass window; the shader lights its segments
		# (or bars) from the `segs` bitmask, one bit per pin.
		s["shape"] = Shape.SEVEN_SEG if def.id == "seven_seg" else Shape.BAR_GRAPH
		s["base_bevel"] = 0.3
		s["body_color"] = Color(0.1, 0.1, 0.12)
		s["top_mat"] = Mat.GLASS
		s["top_bevel"] = 0.12
		s["accent_color"] = Color(0.16, 0.05, 0.06)
		s["segs"] = 0
	elif t == "ground":
		# The schematic ground symbol as glossy raised green bars.
		s["shape"] = Shape.GROUND
		s["base_bevel"] = 0.12
		s["body_color"] = Color(0.16, 0.72, 0.36)
	elif def.is_label():
		s["shape"] = Shape.BADGE
		s["base_bevel"] = 0.15
		s["body_color"] = Color(0.12, 0.5, 0.28) if t == "ground" else Color(0.85, 0.3, 0.08)
	elif t == "output" or t == "probe":
		pass
	elif t == "resistor" or t == "diode":
		s["shape"] = Shape.AXIAL
		s["base_bevel"] = 0.42
		s["body_color"] = Color(0.86, 0.74, 0.55) if t == "resistor" else Color(0.13, 0.13, 0.15)
		s["bands"] = [Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]
		if t == "diode":
			s["bands"][0] = Vector4(0.82, 0.84, 0.88, 2.95)  # cathode stripe
	elif t == "zener":
		# Glass-orange axial body with a black cathode stripe.
		s["shape"] = Shape.AXIAL
		s["base_bevel"] = 0.42
		s["base_mat"] = Mat.GLASS
		s["body_color"] = Color(0.95, 0.42, 0.1)
		s["bands"] = [Vector4(0.08, 0.08, 0.09, 2.95), Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]
	elif t == "pot":
		# Blue trimmer block with a white knob; the knob's slot shows the wiper (dial).
		s["shape"] = Shape.POT
		s["base_bevel"] = 0.3
		s["body_color"] = Color(0.16, 0.36, 0.86)
		s["accent_color"] = Color(0.95, 0.95, 0.92)
		s["top_bevel"] = 0.24
	elif t == "led":
		s["shape"] = Shape.LED
		s["base_mat"] = Mat.CHROME
		s["base_bevel"] = 0.2
		s["top_mat"] = Mat.GLASS
		s["top_bevel"] = 0.66
		s["accent_color"] = Color(1.0, 0.12, 0.1)
	elif t == "battery":
		s["shape"] = Shape.BATTERY
		s["base_bevel"] = 0.45
		s["body_color"] = Color(0.12, 0.12, 0.14)
		s["top_mat"] = Mat.CHROME
	if t == "probe":
		s["shape"] = Shape.OUTPUT
		s["base_mat"] = Mat.CHROME
		s["base_bevel"] = 0.18
		s["top_mat"] = Mat.GLASS
		s["accent_color"] = Color(0.15, 0.85, 1.0)
		s["top_bevel"] = 0.58
	elif t == "source":
		# Signal terminal: an input-style dome in violet.
		s["shape"] = Shape.INPUT
		s["base_mat"] = Mat.CHROME
		s["base_bevel"] = 0.18
		s["accent_color"] = Color(0.72, 0.3, 1.0)
		s["top_bevel"] = 0.52
	elif t == "opamp":
		# Glossy indigo triangle; its inputs are labelled + and − (pin_tags).
		s["shape"] = Shape.OPAMP
		s["body_color"] = Color(0.3, 0.22, 0.82)
		s["base_bevel"] = 0.32
	elif t == "npn" or t == "pnp" or t == "nmos":
		# Glossy discs; pin letters are printed by the leads (pin_tags). Black NPN,
		# oxblood PNP, deep green MOSFET.
		s["shape"] = Shape.TRANSISTOR
		s["body_color"] = {"npn": Color(0.14, 0.15, 0.19), "pnp": Color(0.36, 0.08, 0.1),
			"nmos": Color(0.05, 0.24, 0.18)}[t]
		s["base_bevel"] = 0.55
	elif t == "ldr" or t == "thermistor":
		# Sensors: a round light cell (a zig-zag cadmium track under a glass window on
		# a ceramic disc), a glossy jade epoxy thermistor bead.
		if t == "ldr":
			s["shape"] = Shape.LDR
			s["base_bevel"] = 0.35
			s["body_color"] = Color(0.88, 0.84, 0.76)
			s["top_mat"] = Mat.GLASS
			s["top_bevel"] = 0.6
			s["accent_color"] = Color(1.0, 0.62, 0.18)
		else:
			s["shape"] = Shape.BEAD
			s["base_bevel"] = 0.6
			s["body_color"] = Color(0.1, 0.55, 0.36)
	elif t == "relay":
		# A glossy blue relay cube; pin names printed by the leads (pin_tags).
		s["base_bevel"] = 0.3
		s["body_color"] = Color(0.1, 0.32, 0.78)
	elif t == "motor":
		# The client's motor: a chrome can whose shaft hub spins while it runs (glow).
		s["shape"] = Shape.MOTOR
		s["base_mat"] = Mat.CHROME
		s["base_bevel"] = 0.5
		s["body_color"] = Color(0.66, 0.7, 0.78)
		s["top_bevel"] = 0.4
		s["accent_color"] = Color(0.9, 0.55, 0.2)
	elif t == "capacitor":
		# Glossy royal-blue electrolytic can lying on its side, a pale minus stripe at
		# pin 2 (the side that goes toward ground).
		s["shape"] = Shape.AXIAL
		s["base_bevel"] = 0.5
		s["body_color"] = Color(0.12, 0.3, 0.85)
		s["bands"] = [Vector4(0.82, 0.88, 0.96, 2.85), Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]
	elif t == "transformer":
		# Laminated steel core with a copper winding (bobbin) on each side.
		s["shape"] = Shape.TRANSFORMER
		s["base_bevel"] = 0.22
		s["body_color"] = Color(0.46, 0.5, 0.56)
		s["top_bevel"] = 0.4
		s["accent_color"] = Color(0.9, 0.5, 0.2)
	elif t == "mains":
		# A glossy black plug block with a raised red sine (danger: high-voltage AC).
		s["shape"] = Shape.MAINS
		s["base_bevel"] = 0.4
		s["body_color"] = Color(0.1, 0.1, 0.12)
		s["top_bevel"] = 0.14
		s["accent_color"] = Color(0.95, 0.16, 0.1)
	elif t == "inductor":
		# Copper coil: glossy wire turns (shaded in the shader).
		s["shape"] = Shape.COIL
		s["base_bevel"] = 0.55
		s["body_color"] = Color(0.9, 0.5, 0.2)
	elif t == "timer":
		# Glossy black DIP chip; pin names printed by the leads (pin_tags).
		s["base_bevel"] = 0.22
		s["body_color"] = Color(0.12, 0.12, 0.15)
	elif t in ["dff", "counter", "srlatch", "mux", "shiftreg"]:
		# Logic chips: glossy DIPs tinted navy (flip-flop), plum (counter), teal (latch),
		# olive (multiplexer) or indigo (shift register).
		s["base_bevel"] = 0.22
		s["body_color"] = {"dff": Color(0.1, 0.14, 0.32), "counter": Color(0.26, 0.1, 0.28),
			"srlatch": Color(0.04, 0.26, 0.3), "mux": Color(0.24, 0.26, 0.06), "shiftreg": Color(0.18, 0.12, 0.4)}[t]
	elif t == "mcu":
		# Microcontroller: a glossy black 6-pin DIP, a chrome leg per pin, a pin-1 notch
		# and dimple (it runs off the battery: no supply legs).
		s["shape"] = Shape.MCU
		s["base_bevel"] = 0.24
		s["body_color"] = Color(0.1, 0.1, 0.12)
	return s


## Colour bands for a resistor's value (2 digits, multiplier, gold tolerance), as
## shader `bands` (rgb, a = local x).
static func resistor_bands(ohms: float) -> Array:
	if ohms <= 0.0:
		return [Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]
	var exp10 := floori(log(ohms) / log(10.0) + 1e-9) - 1
	var digits := roundi(ohms / pow(10.0, exp10))
	if digits >= 100:
		digits /= 10
		exp10 += 1
	var cols: Array[Color] = [BAND_COLORS[digits / 10], BAND_COLORS[digits % 10], BAND_COLORS[clampi(exp10, 0, 9)], BAND_GOLD]
	var xs: Array[float] = [1.15, 1.55, 1.95, 2.8]
	var out: Array = []
	for i in 4:
		out.append(Vector4(cols[i].r, cols[i].g, cols[i].b, xs[i]))
	return out


## Text printed on the part.
static func label_text(part: PlacedPart) -> String:
	if part.def.sim_type == "ground" or part.def.sim_type == "display":
		return ""  # the symbol (or the lit display) says it
	if part.def.is_label():
		return part.def.net_label
	if part.label != "":
		# A job's fixed LOAD resistor shows its value too: "LOAD 22".
		if part.def.sim_type == "resistor" or part.def.sim_type == "motor":
			return "%s %s" % [part.label, Units.ohms(part.value)]
		return part.label
	if part.def.values.size() > 0:
		match part.def.sim_type:
			"resistor":
				return Units.ohms(part.value)
			"zener":
				return "%.1fV" % part.value
			"pot":
				return "%d%%" % roundi(part.value * 100.0)
			"capacitor":
				return Units.farads(part.value)
			"inductor":
				return Units.henries(part.value)
			"transformer":
				return "%sV AC" % Units.num(part.value)
		return str(part.value)
	if part.def.sim_type in ["diode", "opamp", "npn", "pnp", "nmos"]:
		return ""
	if part.def.sim_type in ["timer", "dff", "counter", "mcu", "srlatch", "mux", "shiftreg", "relay", "ldr", "thermistor"]:
		return part.def.get_short_name()
	if part.def.sim_type == "buffer":
		return "BUF"  # fits its small triangle
	return part.def.id.to_upper()


## Where the name sits on the drawn shape and how wide it may be, in part-local
## cells (before rotation/mirroring): {"center": Vector2, "width": float}.
## The shapes are not symmetric in their bounds (e.g. OR's concave back), so
## each one has its own visual centre.
static func label_anchor(def: PartDef) -> Dictionary:
	if def.sim_type == "counter":
		# Between Q0 and Q1, clear of the CLK tag on the left.
		return {"center": Vector2(1.9, 2.0), "width": 2.4}
	if def.sim_type == "shiftreg":
		# Below the D and CLK tags on the left.
		return {"center": Vector2(1.9, 5.5), "width": 2.4}
	if def.sim_type == "mux":
		return {"center": Vector2(2.0, 1.9), "width": 1.5}
	if def.sim_type == "relay":
		return {"center": Vector2(2.0, 2.0), "width": 1.6}
	if def.sim_type == "motor":
		return {"center": Vector2(2.0, 2.45), "width": 3.6}
	match int(style(def)["shape"]):
		Shape.AND:
			return {"center": Vector2(1.95, 1.0), "width": 2.2}
		Shape.NAND:
			return {"center": Vector2(1.9, 1.0), "width": 2.1}
		Shape.OR:
			return {"center": Vector2(2.15, 1.0), "width": 1.8}
		Shape.XOR:
			return {"center": Vector2(2.45, 1.0), "width": 1.7}
		Shape.NOR:
			return {"center": Vector2(1.95, 1.0), "width": 1.5}
		Shape.NOT:
			return {"center": Vector2(1.05, 0.0), "width": 0.9}
		Shape.INPUT:
			return {"center": Vector2(-1.0, 0.0), "width": 0.9}
		Shape.OUTPUT:
			return {"center": Vector2(1.0, 0.0), "width": 0.9}
		Shape.AXIAL, Shape.BEAD:
			return {"center": Vector2(2.0, -0.95), "width": 2.6}
		Shape.LDR:
			return {"center": Vector2(2.0, -1.5), "width": 2.6}
		Shape.LED:
			return {"center": Vector2(2.0, 1.05), "width": 2.2}
		Shape.BATTERY:
			return {"center": Vector2(0.0, 2.7), "width": 1.5}
		Shape.OPAMP:
			return {"center": Vector2(2.1, 1.0), "width": 1.2}
		Shape.TRANSISTOR:
			return {"center": Vector2(2.1, 2.0), "width": 1.9}
		Shape.POT:
			return {"center": Vector2(2.0, -1.45), "width": 2.6}
		Shape.COIL:
			return {"center": Vector2(2.0, -1.05), "width": 2.6}
		Shape.MCU:
			return {"center": Vector2(2.0, 2.0), "width": 2.2}
		Shape.TRANSFORMER:
			return {"center": Vector2(2.0, 4.55), "width": 3.6}
		Shape.MAINS:
			# Between the sine (ends ~1.8) and the N tag (3.45), which matters when it lies on its side.
			return {"center": Vector2(0.0, 2.45), "width": 1.3}
	var body := def.get_body()
	return {"center": Vector2(body.position) + Vector2(body.size) / 2.0, "width": body.size.x * 0.85}


## Float version of PlacedPart.transform_offset (mirror, then quarter turns clockwise).
static func xform(v: Vector2, rot: int, mirror: bool) -> Vector2:
	var o := v
	if mirror:
		o.x = -o.x
	for i in posmod(rot, 4):
		o = Vector2(-o.y, o.x)
	return o


static func label_size(part: PlacedPart) -> int:
	var t := part.def.sim_type
	if t == "input" or t == "output":
		return 10
	if part.def.is_label():
		return 6
	return 7


## Chrome leads from each pin into the body, in pixels relative to the part origin:
## [[from, to], ...]. A pin on the body edge gets a lead pointing inwards.
static func leads(part: PlacedPart) -> Array:
	var out: Array = []
	if part.def == null:
		return out
	# Pick each lead's direction on the unrotated part, then turn it with the part:
	# rotated, a gate's input pins sit on corners of its bounds, where "which edge"
	# is ambiguous and the leads used to point at each other.
	var b := part.def.get_body()
	var center := Vector2(b.position) + Vector2(b.size) / 2.0
	for offset: Vector2i in part.def.pin_offsets:
		var dir := Vector2i.ZERO
		if offset.x == b.position.x or offset.x == b.end.x:
			dir = Vector2i(int(signf(center.x - offset.x)), 0)
		elif offset.y == b.position.y or offset.y == b.end.y:
			dir = Vector2i(0, int(signf(center.y - offset.y)))
		var from := Vector2(PlacedPart.transform_offset(offset, part.rotation, part.mirrored)) * CELL
		var step := Vector2(PlacedPart.transform_offset(dir, part.rotation, part.mirrored)) * CELL
		out.append([from, from + step])
	return out


## A shaded tube along an axis-aligned polyline (wires, leads).
static func draw_tube(ci: CanvasItem, pts: Array, width: float, palette: Array[Color], shadow: bool = true, alpha: float = 1.0) -> void:
	if pts.size() < 2:
		return
	var pv := PackedVector2Array()
	for p: Vector2 in pts:
		pv.append(p)
	if shadow:
		var sh := PackedVector2Array()
		for p: Vector2 in pv:
			sh.append(p + Vector2(1.5, 2.5))
		_poly_with_corners(ci, sh, Color(0, 0, 0, 0.35 * alpha), width)
	_poly_with_corners(ci, pv, Color(palette[0], alpha), width)
	_poly_with_corners(ci, pv, Color(palette[1], alpha), width * 0.6)
	_draw_highlight(ci, pv, width, palette[2], alpha)


## The light streak along a tube, on its upper / left side (any direction).
static func _draw_highlight(ci: CanvasItem, pv: PackedVector2Array, width: float, col: Color, alpha: float) -> void:
	var hw := maxf(width * 0.22, 0.8)
	for i in pv.size() - 1:
		var a := pv[i]
		var b := pv[i + 1]
		var d := (b - a).normalized()
		var n := Vector2(-d.y, d.x)
		if n.y > 0.0 or (is_zero_approx(n.y) and n.x > 0.0):
			n = -n
		var off := n * width * 0.18
		ci.draw_line(a + off, b + off, Color(col, 0.85 * alpha), hw, true)


## Pin letters printed on a part's body next to where each lead enters, in
## part-local cells (before rotation / mirroring), one per pin in pin order: the
## NPN's B, C, E and the op-amp's + and − inputs. Each tag is [cells, text, font px].
static func pin_tags(def: PartDef) -> Array:
	var spots: Array[Vector2] = []
	var size := 8
	match def.sim_type:
		"display":
			# Pin letters just inside the bezel, beside each pin.
			for o: Vector2i in def.pin_offsets:
				spots.append(Vector2(0.55, o.y))
			size = 6
		"npn", "nmos":
			spots = [Vector2(1.05, 2.0), Vector2(2.0, 1.0), Vector2(2.0, 3.0)]
		"pnp":
			# Emitter on top (toward +), collector below.
			spots = [Vector2(1.05, 2.0), Vector2(2.0, 3.0), Vector2(2.0, 1.0)]
		"srlatch":
			spots = [Vector2(0.6, 1.0), Vector2(0.6, 3.0), Vector2(3.4, 1.0), Vector2(3.4, 3.0)]
			size = 6
		"mux":
			spots = [Vector2(0.75, 1.0), Vector2(0.75, 3.0), Vector2(2.0, 3.35), Vector2(3.4, 2.0)]
			size = 6
		"shiftreg":
			spots = [Vector2(0.6, 1.0), Vector2(0.75, 3.0), Vector2(3.35, 1.0), Vector2(3.35, 3.0), Vector2(3.35, 5.0), Vector2(3.35, 7.0)]
			size = 6
		"relay":
			spots = [Vector2(0.75, 1.0), Vector2(0.75, 3.0), Vector2(3.1, 1.0), Vector2(3.3, 3.0)]
			size = 6
		"opamp":
			spots = [Vector2(1.2, 0.0), Vector2(1.2, 2.0)]  # inputs only
			size = 12  # + and − are small glyphs in this font
		"timer":
			spots = [Vector2(0.75, 1.0), Vector2(0.75, 3.0), Vector2(0.75, 5.0), Vector2(2.0, 0.7), Vector2(2.0, 5.3), Vector2(3.2, 3.0)]
			size = 6
		"dff":
			spots = [Vector2(0.6, 1.0), Vector2(0.75, 3.0), Vector2(3.4, 1.0), Vector2(3.4, 3.0)]
			size = 6
		"counter":
			spots = [Vector2(0.75, 4.0), Vector2(3.35, 1.0), Vector2(3.35, 3.0), Vector2(3.35, 5.0), Vector2(3.35, 7.0)]
			size = 6
		"mcu":
			# Inside the body, by each pin's leg.
			spots = [Vector2(1.2, 1.0), Vector2(1.2, 3.0), Vector2(1.2, 5.0),
				Vector2(2.8, 1.0), Vector2(2.8, 3.0), Vector2(2.8, 5.0)]
			size = 6
		"transformer":
			spots = [Vector2(1.0, 1.0), Vector2(1.0, 3.0), Vector2(3.0, 1.0), Vector2(3.0, 3.0)]
			size = 6
		"mains":
			spots = [Vector2(0.0, 0.55), Vector2(0.0, 3.45)]
			size = 6
	var out: Array = []
	for i in mini(spots.size(), def.pin_names.size()):
		# A real minus sign (the data uses "-", which reads as a short dash).
		out.append([spots[i], def.pin_names[i].replace("-", "−"), size])
	return out


static func _poly_with_corners(ci: CanvasItem, pv: PackedVector2Array, col: Color, width: float) -> void:
	ci.draw_polyline(pv, col, width, true)
	for i in range(1, pv.size() - 1):
		ci.draw_rect(Rect2(pv[i] - Vector2(width, width) / 2.0, Vector2(width, width)), col)


## A shiny ball (junction dots, pin studs).
static func draw_ball(ci: CanvasItem, c: Vector2, r: float, palette: Array[Color], alpha: float = 1.0) -> void:
	ci.draw_circle(c + Vector2(1.0, 1.5), r, Color(0, 0, 0, 0.3 * alpha), true, -1.0, true)
	ci.draw_circle(c, r, Color(palette[0], alpha), true, -1.0, true)
	ci.draw_circle(c - Vector2(0.15, 0.15) * r, r * 0.78, Color(palette[1], alpha), true, -1.0, true)
	ci.draw_circle(c - Vector2(0.35, 0.38) * r, r * 0.32, Color(palette[2], alpha), true, -1.0, true)


## Text with a drop shadow, centred on `at` using the font's real metrics.
## Shrinks the font (down to 4 px) so the text fits in `max_width` pixels.
## align: 0 centred on at; 1 starts at at (runs right); -1 ends at at (runs left).
static func draw_label(ci: CanvasItem, at: Vector2, text: String, size: int, max_width: float = 0.0, col: Color = Color.WHITE, align: int = 0) -> void:
	var font := world_font()
	var fs := size
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	if max_width > 0.0 and width > max_width:
		fs = maxi(4, floori(size * max_width / width))
		width = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var baseline := at.y + (font.get_ascent(fs) - font.get_descent(fs)) / 2.0
	var base := Vector2(at.x - width / 2.0 * (1 - align), baseline)
	ci.draw_string(font, base + Vector2(0.7, 0.9), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0, 0, 0, 0.75 * col.a))
	ci.draw_string(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
