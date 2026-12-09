class_name TallyLog
extends Control
## Slot-machine test read-out: an LCD readout ringed with marquee bulbs, above a
## counter window showing CHIPS x MULT and the score.
## play() runs a test result as a show: rows print with ticks, each scoring line
## rolls the counters with a climbing ding, the score spins up, and then either a
## jackpot (chasing lights, rainbow text) or a slump (bulbs die, text droops
## and greys, sad trombone). Presentation only: it is handed finished numbers.

## A scoring line (index into play()'s events) just appeared.
signal event_shown(index: int)
## play()'s show is over (jackpot, short or slump has played out).
signal finished

const GOOD := "#7dffa0"
const BAD := "#ff5a5a"
const CHIPS_COLOR := Color("5ec8ff")
const MULT_COLOR := Color("ff5a5a")
const GLOOM := Color(0.62, 0.68, 0.85)
const LOG_FONT_SIZE := 11
## Lines too wide for the log shrink down to this size so they stay on one line.
const LOG_MIN_FONT_SIZE := 6
## Log padding: left, top, right, bottom (clears the bulb rail).
const LOG_PADDING := Vector4(12, 12, 12, 6)
## Room kept for the scrollbar when fitting a line.
const SCROLLBAR_ROOM := 8.0

var readout: RichTextLabel
var _chips_label: Label
var _mult_label: Label
var _score: Label
var _target_label: Label
var _reel: PanelContainer
var _marquee: _Marquee
var _droop := FxDroop.new()
var _run: int = 0
var _tweens: Array[Tween] = []
static var _TAGS := RegEx.create_from_string("\\[[^\\]]*\\]")


func _ready() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override("separation", 3)
	add_child(box)

	readout = RichTextLabel.new()
	readout.bbcode_enabled = true
	readout.scroll_active = true
	readout.scroll_following = true
	readout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	readout.add_theme_stylebox_override("normal", CgiTheme.inset_box(LOG_PADDING))
	readout.add_theme_font_size_override("normal_font_size", LOG_FONT_SIZE)
	readout.add_theme_font_size_override("mono_font_size", LOG_FONT_SIZE)
	readout.add_theme_font_size_override("bold_font_size", LOG_FONT_SIZE - 1)
	readout.install_effect(_droop)
	box.add_child(readout)

	_reel = PanelContainer.new()
	_reel.add_theme_stylebox_override("panel", CgiTheme.inset_box(Vector4(14, 4, 14, 12)))
	box.add_child(_reel)
	var reel_col := VBoxContainer.new()
	reel_col.add_theme_constant_override("separation", 0)
	_reel.add_child(reel_col)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 5)
	reel_col.add_child(row)
	_chips_label = _counter(row, CHIPS_COLOR)
	var x := _counter(row, Color("d8e4ff"))
	x.text = "x"
	_mult_label = _counter(row, MULT_COLOR)
	_score = Label.new()
	_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_score.add_theme_font_override("font", CgiFonts.display(900))
	_score.add_theme_font_size_override("font_size", 18)
	_score.add_theme_color_override("font_outline_color", Color("140a20"))
	_score.add_theme_constant_override("outline_size", 3)
	reel_col.add_child(_score)
	CgiFx.metal_text(_score, CgiFx.Metal.CHROME)
	_target_label = Label.new()
	_target_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_target_label.add_theme_font_override("font", CgiFonts.ui(700))
	_target_label.add_theme_font_size_override("font_size", 8)
	_target_label.add_theme_color_override("font_color", Color("9fb4d8"))
	reel_col.add_child(_target_label)

	_marquee = _Marquee.new()
	_marquee.set_anchors_preset(Control.PRESET_FULL_RECT)
	_marquee.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_marquee)

	resized.connect(_on_resized)
	_reset_counters()


## Shows a plain message (job loaded, hints), typed on.
func show_message(text: String) -> void:
	_run += 1
	_reset_look()
	_reset_counters()
	readout.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Setting `text` to its current value is a no-op, which would keep lines appended
	# since (e.g. the last tally) when the same message comes twice: clear first.
	readout.text = ""
	readout.clear()
	readout.text = text
	CgiFx.type_on(readout)


## Shows the job's target under the score.
func set_target(target: int) -> void:
	_target_label.text = "TARGET %d" % target


## Plays a test result. `t`: {test_number, passed, message, rows: [{text, ok}],
## events: [{text, color, chips, mult}], chips, mult, score, target}.
func play(t: Dictionary) -> void:
	_run += 1
	var run := _run
	_reset_look()
	_reset_counters()
	set_target(int(t["target"]))
	readout.clear()
	readout.autowrap_mode = TextServer.AUTOWRAP_OFF  # _line() fits every line instead
	CgiFx.stop_type_on(readout)
	var passed: bool = t["passed"]
	_marquee.mode = _Marquee.Mode.SPIN
	if passed:
		_line("[b]TEST %d[/b]   [color=#ffd84a][pulse freq=2.0 color=#ffffff ease=-2.0]PASS[/pulse][/color]" % int(t["test_number"]), false)
	else:
		_line("[b]TEST %d[/b]   [shake rate=18 level=8][color=%s]FAIL[/color][/shake]" % [int(t["test_number"]), BAD], true)
		if str(t["message"]) != "":
			_line(str(t["message"]), true)

	for r: Dictionary in t["rows"]:
		if not await _wait(0.08, run):
			return
		if r["ok"]:
			_line("[color=%s]%s  OK[/color]" % [GOOD, r["text"]], not passed)
			CgiSfx.play(self, "tick", 1.0)
		else:
			_line("[shake rate=20 level=6][color=%s]%s  X[/color][/shake]" % [BAD, r["text"]], true)
			CgiSfx.play(self, "buzz")

	if not passed:
		_fail_show()
		return

	# Scoring lines: each one rolls the counters and rings a ding a little higher.
	var chips := 0.0
	var mult := 0.0
	var step := 0
	for i in (t["events"] as Array).size():
		var ev: Dictionary = t["events"][i]
		if not await _wait(0.24, run):
			return
		event_shown.emit(i)
		_line("[color=%s]%s[/color]" % [ev["color"], ev["text"]], false)
		_roll_counters(chips, mult, float(ev["chips"]), float(ev["mult"]))
		CgiSfx.play(self, "ding", minf(1.0 + step * 0.07, 2.0))
		chips = float(ev["chips"])
		mult = float(ev["mult"])
		step += 1
	_set_counters(float(t["chips"]), float(t["mult"]))

	# Spin the score up like a payout meter.
	if not await _wait(0.3, run):
		return
	var score: int = t["score"]
	const STEPS := 20
	for k in range(1, STEPS + 1):
		_score.text = str(roundi(score * ease(float(k) / STEPS, 0.4)))
		CgiSfx.play(self, "tick", 1.0 + k * 0.04, -14.0)
		if not await _wait(0.045, run):
			return
	_score.text = str(score)
	_pop(_score, 1.35)
	CgiFx.glint_soon(_score, 0.05)

	var target: int = t["target"]
	if score >= target:
		_jackpot_show()
	else:
		_line("[color=#ffb030]Short of target %d[/color]" % target, false)
		_marquee.blink(Color("ffb030"))
		CgiSfx.play(self, "womp")
		_later(1.4, func() -> void:
			_marquee.mode = _Marquee.Mode.IDLE
			finished.emit())


func _jackpot_show() -> void:
	CgiFx.set_metal(_score, CgiFx.Metal.GOLD)
	readout.append_text("\n")
	readout.push_paragraph(HORIZONTAL_ALIGNMENT_CENTER)
	readout.push_font(CgiFonts.display(900), 13)
	readout.append_text("[rainbow freq=0.6 sat=0.7 val=1.0][wave amp=30.0 freq=7.0]TARGET MET![/wave][/rainbow]")
	readout.pop()
	readout.pop()
	_marquee.mode = _Marquee.Mode.CHASE
	_pop(self, 1.06)
	CgiSfx.play(self, "jackpot")
	_later(1.3, finished.emit)
	_later(3.5, func() -> void: _marquee.mode = _Marquee.Mode.IDLE)


func _fail_show() -> void:
	_chips_label.text = "--"
	_mult_label.text = "--"
	_score.text = "0"
	CgiFx.set_metal(_score, CgiFx.Metal.RUBY)
	CgiSfx.play(self, "sad")
	_marquee.mode = _Marquee.Mode.DARK
	var tw := _tween()
	tw.set_parallel()
	tw.tween_property(_marquee, "lit_fraction", 0.0, 1.5)
	tw.tween_property(_droop, "sag", 1.0, 1.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(readout, "modulate", GLOOM, 1.7)
	tw.tween_property(_reel, "modulate", GLOOM, 1.7)
	tw.tween_property(_score, "rotation", -0.14, 1.2).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT).set_delay(0.4)
	_later(1.9, finished.emit)


# --- Helpers -------------------------------------------------------------------------

## Appends one log line, shrinking its font if needed so it never wraps.
func _line(bb: String, droop: bool) -> void:
	if readout.get_parsed_text() != "":
		readout.append_text("\n")
	var fs := _fit_size(bb)
	if fs < LOG_FONT_SIZE:
		bb = "[font_size=%d]%s[/font_size]" % [fs, bb]
	readout.append_text("[droop]%s[/droop]" % bb if droop else bb)


func _fit_size(bb: String) -> int:
	var plain := _TAGS.sub(bb, "", true)
	var font := readout.get_theme_font("normal_font")
	var room := readout.size.x - LOG_PADDING.x - LOG_PADDING.z - SCROLLBAR_ROOM
	var width := font.get_string_size(plain, HORIZONTAL_ALIGNMENT_LEFT, -1, LOG_FONT_SIZE).x
	if room <= 0.0 or width <= room:
		return LOG_FONT_SIZE
	return maxi(LOG_MIN_FONT_SIZE, floori(LOG_FONT_SIZE * room / width))


func _counter(parent: Control, col: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", CgiFonts.display(800))
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color("06101c"))
	l.add_theme_constant_override("outline_size", 2)
	parent.add_child(l)
	return l


func _reset_counters() -> void:
	_chips_label.text = "0"
	_mult_label.text = "0"
	_score.text = "----"
	CgiFx.set_metal(_score, CgiFx.Metal.CHROME)


func _set_counters(chips: float, mult: float) -> void:
	_chips_label.text = _num(chips)
	_mult_label.text = _num(mult)


func _roll_counters(c0: float, m0: float, c1: float, m1: float) -> void:
	var tw := _tween()
	tw.tween_method(func(k: float) -> void: _set_counters(lerpf(c0, c1, k), lerpf(m0, m1, k)), 0.0, 1.0, 0.16)
	if c1 != c0:
		_pop(_chips_label, 1.4)
	if m1 != m0:
		_pop(_mult_label, 1.4)


static func _num(v: float) -> String:
	return str(roundi(v)) if absf(v - roundf(v)) < 0.05 else "%.1f" % v


func _pop(c: Control, amount: float) -> void:
	c.pivot_offset = c.size / 2.0
	c.scale = Vector2(amount, amount)
	var tw := _tween()
	tw.tween_property(c, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _reset_look() -> void:
	for tw: Tween in _tweens:
		if tw.is_valid():
			tw.kill()
	_tweens.clear()
	_droop.sag = 0.0
	readout.modulate = Color.WHITE
	_reel.modulate = Color.WHITE
	_score.rotation = 0.0
	scale = Vector2.ONE
	_marquee.mode = _Marquee.Mode.IDLE
	_marquee.lit_fraction = 1.0


func _tween() -> Tween:
	var tw := create_tween()
	_tweens.append(tw)
	return tw


## Waits, then reports whether this show is still the current one.
func _wait(seconds: float, run: int) -> bool:
	await get_tree().create_timer(seconds).timeout
	return run == _run and is_inside_tree()


func _later(seconds: float, f: Callable) -> void:
	var run := _run
	var tw := _tween()
	tw.tween_interval(seconds)
	tw.tween_callback(func() -> void:
		if run == _run:
			f.call())


func _on_resized() -> void:
	pivot_offset = size / 2.0
	_score.pivot_offset = _score.size / 2.0


# --- Marquee bulbs -------------------------------------------------------------------

class _Marquee:
	extends Control
	enum Mode { IDLE, SPIN, CHASE, BLINK, DARK }
	const SPACING := 10.0
	const RAIL_WIDTH := 9.0
	## Outer corner radius; layers are concentric with it. Matches the inset box
	## corners underneath so their dark corners don't poke out past the rail.
	const RAIL_RADIUS := 4.0
	const GOLD := Color("ffd040")
	const RED := Color("ff4a3a")

	var mode: Mode = Mode.IDLE:
		set(v):
			mode = v
			_t = 0.0
	## DARK mode: share of bulbs (from the start of the ring) still lit.
	var lit_fraction: float = 1.0
	var _blink_color := GOLD
	var _t := 0.0
	var _rail: Array[StyleBoxFlat] = []  # [outer edge, brass body, highlight, inner groove]

	func _init() -> void:
		# Brass rail the bulbs are mounted on, built from nested rounded outlines.
		for spec: Array in [[0.0, RAIL_WIDTH, Color("6a4a14")], [1.0, RAIL_WIDTH - 2.0, Color("9a7026")],
				[1.5, 1.0, Color(1.0, 0.9, 0.55, 0.75)], [RAIL_WIDTH - 1.0, 1.0, Color("5a3c10")]]:
			var sb := StyleBoxFlat.new()
			sb.draw_center = false
			sb.set_border_width_all(int(spec[1]))
			sb.border_color = spec[2]
			sb.set_corner_radius_all(maxi(roundi(RAIL_RADIUS - float(spec[0])), 1))
			sb.anti_aliasing = true
			sb.set_meta("inset", spec[0])
			_rail.append(sb)

	func blink(col: Color) -> void:
		_blink_color = col
		mode = Mode.BLINK

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _draw() -> void:
		for sb: StyleBoxFlat in _rail:
			draw_style_box(sb, Rect2(Vector2.ZERO, size).grow(-float(sb.get_meta("inset"))))
		var pts := _ring()
		var n := pts.size()
		for i in n:
			var on := 0.0
			var col := GOLD
			match mode:
				Mode.IDLE:
					on = 0.22 + 0.14 * sin(_t * 2.0 + i * 0.7)
				Mode.SPIN:
					var head := fmod(_t * 40.0, float(n))
					var dist := fposmod(head - i, float(n))
					on = 0.15 + 0.85 * exp(-dist / 3.0)
				Mode.CHASE:
					on = 1.0 if (i + int(_t * 14.0)) % 3 != 0 else 0.25
					col = GOLD if i % 2 == 0 else RED
				Mode.BLINK:
					on = 1.0 if int(_t * 7.0) % 2 == 0 else 0.15
					col = _blink_color
				Mode.DARK:
					on = 0.3 if float(i) / n < lit_fraction else 0.04
					col = Color("8a9ab8")
			_bulb(pts[i], col, on)

	func _bulb(p: Vector2, col: Color, on: float) -> void:
		CgiFx.draw_bulb(self, p, col, on)

	## Bulb centres clockwise around the rail, starting top-left. Straight runs sit
	## mid-rail; each corner bulb sits mid-way across the rounded corner along the
	## diagonal (between the outer arc and the inner corner), so it looks centred.
	func _ring() -> PackedVector2Array:
		var w := size.x
		var h := size.y
		var mid := RAIL_WIDTH / 2.0
		var outer := RAIL_RADIUS * (1.0 - 1.0 / sqrt(2.0))
		var inner_r := maxf(RAIL_RADIUS - RAIL_WIDTH, 0.0)
		var inner := RAIL_WIDTH + inner_r * (1.0 - 1.0 / sqrt(2.0))
		var c := (outer + inner) / 2.0
		var corners: Array[Vector2] = [Vector2(c, c), Vector2(w - c, c), Vector2(w - c, h - c), Vector2(c, h - c)]
		var out := PackedVector2Array()
		for e in 4:
			var a := corners[e]
			var b := corners[(e + 1) % 4]
			out.append(a)
			var count := maxi(roundi(a.distance_to(b) / SPACING), 1)
			for k in range(1, count):
				var p := a.lerp(b, float(k) / count)
				match e:
					0: p.y = mid
					1: p.x = w - mid
					2: p.y = h - mid
					3: p.x = mid
				out.append(p)
		return out
