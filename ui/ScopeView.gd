class_name ScopeView
extends Control
## Oscilloscope strip in the spec panel for Timing jobs: one trace per waveform
## check (an LED's current or a probe's voltage over the test run), the on/off
## threshold dashed, the wanted delay window shaded, and a playhead that follows the
## canvas playback. Presentation only: Workbench hands it SpecResult.checks.

## Strip height: tall for one or two traces, shorter when there are more.
const STRIP_H_BIG := 50.0
const STRIP_H_SMALL := 40.0
## Top band of each strip with the name and the reading, above the trace.
const HEAD_H := 10.0
const GAP := 3.0
const BG := Color("06231f")
const GRID := Color(0.2, 0.75, 0.6, 0.18)
const TRACE := Color("6dffb0")
const TRACE_DIM := Color("2f8f62")
const THRESH := Color(1.0, 0.85, 0.3, 0.55)
const WINDOW := Color(1.0, 0.85, 0.3, 0.16)
const PLAYHEAD := Color(1.0, 1.0, 1.0, 0.55)
const BAD := Color("ff6a5a")

## The job's waveform checks (spec), and the latest results (SpecResult.checks).
var spec_checks: Array = []
var results: Array = []
## Seconds into the run the canvas is showing (-1 = no playhead).
var playhead: float = -1.0
## The battery voltage: voltage traces are drawn on a 0 V .. battery scale.
var supply: float = 0.0
var _font: Font


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = CgiFonts.ui(600)


func set_checks(p_spec: Array, p_results: Array, p_supply: float = 0.0) -> void:
	spec_checks = p_spec
	results = p_results
	supply = p_supply
	custom_minimum_size.y = maxf(spec_checks.size(), 1) * (strip_h() + GAP)
	queue_redraw()


func strip_h() -> float:
	return STRIP_H_BIG if spec_checks.size() <= 2 else STRIP_H_SMALL


func set_playhead(seconds: float) -> void:
	if not is_equal_approx(seconds, playhead):
		playhead = seconds
		queue_redraw()


func _draw() -> void:
	for i in spec_checks.size():
		var r := Rect2(0, i * (strip_h() + GAP), size.x, strip_h())
		var res: Dictionary = results[i] if i < results.size() else {}
		_draw_strip(r, spec_checks[i], res)


func _draw_strip(full: Rect2, c: Dictionary, res: Dictionary) -> void:
	draw_rect(full, BG)
	draw_rect(Rect2(full.position, Vector2(full.size.x, HEAD_H)), Color(0, 0, 0, 0.35))
	var r := Rect2(full.position + Vector2(0, HEAD_H), full.size - Vector2(0, HEAD_H))
	for k in range(1, 4):
		var x := r.position.x + r.size.x * k / 4.0
		draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), GRID, 1.0)
	draw_line(Vector2(r.position.x, r.get_center().y), Vector2(r.end.x, r.get_center().y), GRID, 1.0)
	var waves: Array = res.get("waves", [res.get("wave", PackedFloat64Array())])
	var wave: PackedFloat64Array = waves[0] if not waves.is_empty() else PackedFloat64Array()
	var dt := float(res.get("dt", 0.0))
	var span := wave.size() * dt
	if (c["kind"] == "delay" or c["kind"] == "coil") and span > 0.0:
		# Delay: the wanted window. Coil: while the SIG pulse is on.
		var t0 := float(c["t_min"] if c["kind"] == "delay" else c["t_on"])
		var t1 := float(c["t_max"] if c["kind"] == "delay" else c["t_off"])
		var x0 := r.position.x + r.size.x * clampf(t0 / span, 0.0, 1.0)
		var x1 := r.position.x + r.size.x * clampf(t1 / span, 0.0, 1.0)
		draw_rect(Rect2(x0, r.position.y, x1 - x0, r.size.y), WINDOW)
	if c["kind"] == "state" and span > 0.0:
		# The phases the LED must be lit in.
		for ph: Array in c["phases"]:
			if ph[2]:
				var x0 := r.position.x + r.size.x * clampf(float(ph[0]) / span, 0.0, 1.0)
				var x1 := r.position.x + r.size.x * clampf(float(ph[1]) / span, 0.0, 1.0)
				draw_rect(Rect2(x0, r.position.y, x1 - x0, r.size.y), WINDOW)
	if wave.size() >= 2:
		var thr := float(res.get("threshold", 0.0))
		# Several traces (an order check): one lane each, top to bottom, no threshold line.
		var lane_h := r.size.y / waves.size()
		for k in waves.size():
			var lane := Rect2(r.position.x, r.position.y + k * lane_h, r.size.x, lane_h)
			# Probe voltages on the battery's scale, so the whole curve shows its shape.
			var top := supply * 1.05 if c.has("probe") and supply > 0.0 else 0.0
			_trace(lane, waves[k], thr, waves.size() == 1, top)
		if playhead >= 0.0 and span > 0.0:
			var px := r.position.x + r.size.x * fposmod(playhead, span) / span
			draw_line(Vector2(px, r.position.y), Vector2(px, r.end.y), PLAYHEAD, 1.0)
	# Label (what it is) left, reading right.
	var name := BoardPanel.check_name(c)
	draw_string(_font, full.position + Vector2(3, 8), name, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color(0.75, 1.0, 0.9, 0.9))
	# The time the strip spans, dim in the middle of the header.
	if span > 0.0:
		var ts := "0-%s" % Units.seconds(span)
		var tw := _font.get_string_size(ts, HORIZONTAL_ALIGNMENT_LEFT, -1, 6).x
		draw_string(_font, Vector2(full.get_center().x - tw / 2.0, full.position.y + 8), ts, HORIZONTAL_ALIGNMENT_LEFT, -1, 6, Color(0.6, 0.9, 0.8, 0.5))
	if not res.is_empty():
		var txt := _reading(c, res)
		var col := TRACE if res.get("ok", false) else BAD
		var w := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
		draw_string(_font, Vector2(full.end.x - w - 3, full.position.y + 8), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, col)
	draw_rect(full, Color(0.3, 0.9, 0.7, 0.35), false, 1.0)


## What the trace measured: "1.37 Hz  62%", "ON 1.42 s", "NEVER".
static func _reading(c: Dictionary, res: Dictionary) -> String:
	if c["kind"] == "blink":
		var f := float(res.get("freq", 0.0))
		if f <= 0.0:
			return "NO BLINK"
		var t := Units.hertz(f)
		if c.has("duty_min"):
			t += "  " + Units.percent(float(res.get("duty", 0.0)))
		return t
	if c["kind"] == "state":
		return "OK" if res.get("ok", false) else "WRONG"
	if c["kind"] == "order":
		return "OK" if res.get("ok", false) else "WRONG"
	if c["kind"] == "dc":
		return "%s  ~%s" % [Units.volts(float(res.get("value", 0.0))), Units.volts(float(res.get("ripple", 0.0)))]
	if c["kind"] == "coil":
		if (res.get("wave", PackedFloat64Array()) as PackedFloat64Array).is_empty():
			return "NO COIL"
		if float(res.get("off", 0.0)) > float(c["off_max"]) + 1e-9:
			return "STUCK ON"
		return Units.milliamps(float(res.get("value", 0.0)))
	var on := float(res.get("first_on", -1.0))
	return "NEVER" if on < 0.0 else "AT " + Units.seconds(on)


func _dashed(a: Vector2, b: Vector2, col: Color) -> void:
	var len := a.distance_to(b)
	var d := (b - a).normalized()
	var t := 0.0
	while t < len:
		draw_line(a + d * t, a + d * minf(t + 3.0, len), col, 1.0)
		t += 6.0


## One trace in `r`, scaled to its peak (at least twice the threshold).
func _trace(r: Rect2, wave: PackedFloat64Array, thr: float, show_threshold: bool, top: float = 0.0) -> void:
	if top <= 0.0:
		top = thr * 2.0
		for v: float in wave:
			top = maxf(top, v)
		top *= 1.1
	if show_threshold:
		var ty := r.end.y - r.size.y * clampf(thr / top, 0.0, 1.0)
		_dashed(Vector2(r.position.x, ty), Vector2(r.end.x, ty), THRESH)
	# One point per pixel column at most.
	var cols := maxi(int(r.size.x), 2)
	var pts := PackedVector2Array()
	var n := wave.size()
	if n < 2:
		return
	for px in cols:
		var i := mini(int(float(px) / (cols - 1) * (n - 1)), n - 1)
		pts.append(Vector2(r.position.x + px, r.end.y - 1.0 - (r.size.y - 2.0) * clampf(wave[i] / top, 0.0, 1.0)))
	draw_polyline(pts, TRACE_DIM, 3.0, true)
	draw_polyline(pts, TRACE, 1.0, true)
