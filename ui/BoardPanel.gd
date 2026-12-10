class_name BoardPanel
extends Control
## The job board over the canvas: the tier's offers as cards (spec, fee, pay,
## target, boss modifier) with ACCEPT buttons, plus a once-per-visit reroll.
## Presentation only: it reads RunState and emits what the player picked.

signal accept_pressed(index: int)
signal reroll_pressed
## BUY PARTS: open the parts shop from the board.
signal parts_pressed

const CARD_SIZE := Vector2(130, 224)
const MODIFIER_TEXT := {
	"penny_pincher": "PENNY PINCHER\nMax %d placed parts",
}

var _header: Label
var _sub: Label
var _cards: HBoxContainer
var _reroll: Button
var _parts: Button
## Backdrop strength, 0..1 (faded in on open).
var _dim: float = 1.0
var _col: VBoxContainer


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_col = VBoxContainer.new()
	_col.add_theme_constant_override("separation", 6)
	_col.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(_col)
	_header = CgiFx.metal_label(_col, "JOB BOARD", CgiFonts.display(900), 18, CgiFx.Metal.GOLD, Color("1a0c04"), 3)
	_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Hug the text: the glint sweeps the label's width, so a full-width label
	# would spend the shine on empty space (the logo is text-wide too).
	_header.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_sub = Label.new()
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub.add_theme_font_size_override("font_size", 9)
	_col.add_child(_sub)
	_cards = HBoxContainer.new()
	_cards.alignment = BoxContainer.ALIGNMENT_CENTER
	_cards.add_theme_constant_override("separation", 8)
	_col.add_child(_cards)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 10)
	_col.add_child(buttons)
	_reroll = Button.new()
	_reroll.focus_mode = Control.FOCUS_NONE
	_reroll.custom_minimum_size = Vector2(130, 22)
	_reroll.add_theme_font_size_override("font_size", 9)
	_reroll.pressed.connect(func() -> void: reroll_pressed.emit())
	buttons.add_child(_reroll)
	CgiFx.juice_button(_reroll)
	# Short of parts for a job? Buy them here before accepting.
	_parts = Button.new()
	_parts.text = "BUY PARTS"
	_parts.focus_mode = Control.FOCUS_NONE
	_parts.custom_minimum_size = Vector2(130, 22)
	_parts.add_theme_font_size_override("font_size", 9)
	_parts.tooltip_text = "Short of parts for a job (NEEDS)? Buy them here: they go straight into your hand."
	CgiTheme.apply_candy(_parts, Color("7ad0ff"), Color("1a4c9a"))
	_parts.pressed.connect(func() -> void: parts_pressed.emit())
	buttons.add_child(_parts)
	CgiFx.juice_button(_parts)
	resized.connect(_layout)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.01, 0.02, 0.06, 0.55 * _dim))


func open(run: RunState, animate: bool = true) -> void:
	var boss := run.is_boss_slot()
	_header.text = "BOSS JOB" if boss else "JOB BOARD"
	CgiFx.set_metal(_header, CgiFx.Metal.RUBY if boss else CgiFx.Metal.GOLD)
	_sub.text = "Tier %d  ·  Job %d of %d  ·  pick a job  ·  %d parts in hand" % [
		run.tier, run.job_number(), run.balance.jobs_per_tier, run.deck.hand.size()]
	for c: Node in _cards.get_children():
		_cards.remove_child(c)
		c.queue_free()
	for i in run.board.size():
		_cards.add_child(_card(run, i))
	_reroll.visible = not boss
	_reroll.text = "REROLL BOARD  $%d" % run.balance.board_reroll_cost if not run.board_rerolled else "REROLLED"
	_reroll.disabled = not run.can_reroll_board()
	visible = true
	queue_redraw()
	_layout()
	if animate:
		var items: Array[Control] = [_sub, _reroll, _parts]
		for c: Node in _cards.get_children():
			items.append(c as Control)
		CgiFx.open_show(self, _header, items, func(v: float) -> void:
			_dim = v
			queue_redraw())


func close() -> void:
	visible = false


func _card(run: RunState, index: int) -> Control:
	var job := run.board[index]
	var bal := run.balance
	var card := Panel.new()
	card.custom_minimum_size = CARD_SIZE
	var col := VBoxContainer.new()
	col.position = Vector2(7, 6)
	col.size = CARD_SIZE - Vector2(14, 12)
	col.add_theme_constant_override("separation", 3)
	card.add_child(col)

	var title := CgiFx.metal_label(col, job.title, CgiFonts.ui(800), 10, CgiFx.Metal.RUBY if job.is_boss else CgiFx.Metal.CHROME, Color("0a0c22"), 2, false)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.custom_minimum_size = Vector2(CARD_SIZE.x - 14, 0)
	var pips := DifficultyPips.new()
	pips.level = job.get_difficulty(bal)
	pips.tooltip_text = "Difficulty: how much circuit the job needs"
	col.add_child(pips)

	var client := Label.new()
	client.text = job.client_text
	client.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	client.custom_minimum_size = Vector2(CARD_SIZE.x - 14, 0)
	client.size_flags_vertical = Control.SIZE_EXPAND_FILL
	client.add_theme_font_size_override("font_size", 7)
	client.add_theme_color_override("font_color", Color("c8d8f0"))
	col.add_child(client)

	var facts := RichTextLabel.new()
	facts.bbcode_enabled = true
	facts.fit_content = true
	facts.scroll_active = false
	facts.custom_minimum_size = Vector2(CARD_SIZE.x - 14, 0)
	facts.add_theme_stylebox_override("normal", CgiTheme.inset_box(Vector4(5, 3, 5, 3)))
	facts.add_theme_font_size_override("normal_font_size", 8)
	facts.add_theme_font_size_override("bold_font_size", 8)
	var gold := "[color=#ffd84a]%s[/color]"
	var lines: Array[String] = []
	if job.spec.has("logic"):
		lines.append("%s  %s" % [supply_name(job.spec), supply_value(job.spec)])
		for o: Dictionary in hybrid_outputs(job.spec):
			lines.append(hybrid_output_text(job.spec, o))
	elif job.spec_type == "analog" or job.spec_type == "waveform":
		lines.append("%s  %s" % [supply_name(job.spec), supply_value(job.spec)])
		for c: Dictionary in job.spec["checks"]:
			lines.append(check_text(c, job.spec))
	else:
		lines.append("SPEC  %s" % _spec_summary(job))
	lines.append(("FEE  " + gold + "    PAY  " + gold) % ["$%d" % job.get_fee(bal), "$%d" % job.get_payout(bal)])
	lines.append(("TARGET  " + gold) % str(job.get_target_score(bal)))
	if job.par_tokens > 0:
		# Embedded: the code par (lean code at or under it earns a mult).
		lines.append(("CODE PAR  " + gold) % ("%d TOKENS" % job.par_tokens))
	# Parts the hand is short of for the known minimal build (other builds may exist).
	var missing := run.missing_parts(job)
	if not missing.is_empty():
		var need: Array[String] = []
		for id: String in missing:
			need.append("%d %s" % [missing[id], PartLibrary.get_def(id).get_short_name()])
		lines.append("[color=#ffb040]NEEDS %s[/color]" % ", ".join(need))
	if not job.banned_parts.is_empty():
		lines.append("[color=#ffb040]No %s[/color]" % ", ".join(Array(job.banned_parts).map(func(s: String) -> String: return PartLibrary.get_def(s).get_short_name())))
	if job.modifier != "":
		var mod: String = MODIFIER_TEXT.get(job.modifier, job.modifier.to_upper())
		if job.modifier == "penny_pincher":
			mod = mod % job.get_part_limit(bal)
			if job.token_limit > 0:
				mod += "\nMax %d code tokens" % job.token_limit
		lines.append("[color=#ff5a5a][b]%s[/b][/color]" % mod)
	facts.text = "\n".join(lines)
	col.add_child(facts)

	var accept := Button.new()
	accept.focus_mode = Control.FOCUS_NONE
	accept.custom_minimum_size = Vector2(0, 24)
	# Short of parts: the button buys them and accepts in one go (user decision).
	accept.text = "ACCEPT"
	if not missing.is_empty():
		var parts_cost := run.missing_parts_cost(job)
		if run.can_take(index):
			accept.text = "BUY $%d & ACCEPT" % parts_cost
			accept.tooltip_text = "Buys the parts this job NEEDS ($%d, straight into your hand), then pays the fee." % parts_cost
		else:
			accept.text = "CAN'T AFFORD"
			accept.tooltip_text = "The fee plus the parts this job NEEDS cost more than you have."
	elif not run.can_take(index):
		accept.text = "CAN'T AFFORD"
	accept.disabled = not run.can_take(index)
	accept.add_theme_font_override("font", CgiFonts.display(900))
	accept.add_theme_font_size_override("font_size", 10)
	if job.is_boss:
		CgiTheme.apply_candy(accept, Color("ff5a4a"), Color("9a0c18"))
	accept.pressed.connect(func() -> void: accept_pressed.emit(index))
	col.add_child(accept)
	CgiFx.juice_button(accept)
	return card


## One analog check as text: "OUT  4.50 V ±0.20", "LED  8.0-14.0 mA", with the
## signal level it applies to: "LED  OFF  (SIG at 0 V)".
static func check_text(c: Dictionary, spec: Dictionary = {}) -> String:
	var text := "%s  %s" % [check_name(c), _nobreak(want_text(c))]
	var levels: Array = (spec.get("signal", {}) as Dictionary).get("levels", [])
	if c.has("level") and int(c["level"]) < levels.size():
		text += "  [color=#c890ff]%s[/color]" % _nobreak("@ SIG %s V" % Units.num(float(levels[int(c["level"])])))
	return text


## Hybrid specs (spec "logic"): each output (LED or LOAD) once, in check order:
## {"name": label, "on": a check with its window (or {} if never on),
##  "checks": {row: index into spec checks}}.
static func hybrid_outputs(spec: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var by_name: Dictionary = {}
	var checks: Array = spec.get("checks", [])
	for i in checks.size():
		var c: Dictionary = checks[i]
		var name := check_name(c)
		if not by_name.has(name):
			by_name[name] = {"name": name, "on": {}, "checks": {}}
			out.append(by_name[name])
		var o: Dictionary = by_name[name]
		(o["checks"] as Dictionary)[int(c.get("level", 0))] = i
		if not c.get("off", false) and (o["on"] as Dictionary).is_empty():
			o["on"] = c
	return out


## A hybrid row's inputs as bits, "01" (an analog input reads 1 at its higher level).
static func row_bits(spec: Dictionary, r: int) -> String:
	var logic: Dictionary = spec.get("logic", {})
	var rows: Array = logic.get("rows", [])
	var bits := ""
	for k in (logic.get("inputs", []) as Array).size():
		var top := 0.0
		for row: Array in rows:
			top = maxf(top, float(row[k]))
		bits += "1" if top > 0.0 and is_equal_approx(float((rows[r] as Array)[k]), top) else "0"
	return bits


## "LED  10 ±3 mA" and, under it, when the output must be on in words:
## "ON WHEN A AND B ARE ON".
static func hybrid_output_text(spec: Dictionary, o: Dictionary) -> String:
	var on: Dictionary = o["on"]
	if on.is_empty():
		return "%s  OFF" % o["name"]
	var rows: Array[String] = []
	var checks: Array = spec["checks"]
	for r: int in o["checks"]:
		if not (checks[int(o["checks"][r])] as Dictionary).get("off", false):
			rows.append(row_bits(spec, r))
	return "%s  %s\n[color=#c890ff]ON WHEN %s[/color]" % [o["name"], _nobreak(want_text(on)),
		when_text((spec["logic"] as Dictionary).get("inputs", []), rows, (spec["logic"] as Dictionary).get("analog", []))]


## The rows an output is on in (bits, as row_bits gives them) as words for two
## inputs: "A AND B ARE ON", "A OR B IS ON", "A AND B DIFFER", "A IS ON AND B IS
## OFF"... An analog input (SIG) is HIGH or LOW instead of ON or OFF.
static func when_text(ins: Array, rows: Array[String], analog: Array = []) -> String:
	if ins.size() != 2 or rows.is_empty():
		return " OR ".join(rows)
	var word := func(k: int, bit: String) -> String:
		if analog.has(ins[k]):
			return "HIGH" if bit == "1" else "LOW"
		return "ON" if bit == "1" else "OFF"
	var a := str(ins[0])
	var b := str(ins[1])
	var both_logic := not analog.has(a) and not analog.has(b)
	match rows.size():
		1:
			var r := rows[0]
			if both_logic and r[0] == r[1]:
				return "%s AND %s ARE %s" % [a, b, word.call(0, r[0])]
			return "%s IS %s AND %s IS %s" % [a, word.call(0, r[0]), b, word.call(1, r[1])]
		3:
			# On in every row but one: either input away from that row's value.
			var off_row := ""
			for bits: String in ["00", "01", "10", "11"]:
				if not rows.has(bits):
					off_row = bits
			var x := "1" if off_row[0] == "0" else "0"
			var y := "1" if off_row[1] == "0" else "0"
			if both_logic and x == y:
				return "%s OR %s IS %s" % [a, b, word.call(0, x)]
			return "%s IS %s OR %s IS %s" % [a, word.call(0, x), b, word.call(1, y)]
		2:
			if rows.has("01") and rows.has("10"):
				return "%s AND %s DIFFER" % [a, b] if both_logic else "%s IS %s AND %s IS %s, OR %s IS %s AND %s IS %s" % [
					a, word.call(0, "1"), b, word.call(1, "0"), a, word.call(0, "0"), b, word.call(1, "1")]
			if rows.has("00") and rows.has("11"):
				return "%s AND %s MATCH" % [a, b] if both_logic else "%s IS %s AND %s IS %s, OR %s IS %s AND %s IS %s" % [
					a, word.call(0, "1"), b, word.call(1, "1"), a, word.call(0, "0"), b, word.call(1, "0")]
			# The two rows share one input's value: only that input matters.
			if rows[0][0] == rows[1][0]:
				return "%s IS %s" % [a, word.call(0, rows[0][0])]
			return "%s IS %s" % [b, word.call(1, rows[0][1])]
	return "ALWAYS"


## What powers a job: "BATTERY" or "MAINS".
static func supply_name(spec: Dictionary) -> String:
	return "MAINS" if spec.has("mains") else "BATTERY"


## "9 V" for a battery, "230 V 50 Hz" for mains.
static func supply_value(spec: Dictionary) -> String:
	if spec.has("mains"):
		var m: Dictionary = spec["mains"]
		return "%s V %s Hz" % [Units.num(float(m["volts"])), Units.num(float(m["hz"]))]
	return Units.supply(float(spec.get("supply", 0.0)))


## What a check measures: the probe, LED or load label.
static func check_name(c: Dictionary) -> String:
	match str(c["kind"]):
		"dc":
			return str(c["probe"])
		"voltage":
			return str(c["probe"])
		"power":
			return str(c["load"])
		"delay":
			return str(c["led"]) if c.has("led") else str(c["probe"])
		"order":
			return "ORDER"
		"coil":
			return "COIL"
	return str(c["led"])


## Power checks of 1 W and up are written in watts (shorter than "1085 mW").
static func power_in_watts(c: Dictionary) -> bool:
	return c["kind"] == "power" and (float(c["min"]) + float(c["max"])) / 2.0 >= 1.0


## The wanted value as centre ± spread with its unit: "3.3 ±0.15 V", "10 ±3 mA",
## "271 ±41 mW", "1.08 ±0.16 W", or "OFF" for an LED that must stay dark.
## Timing: "1.2 ±0.2 Hz" (+ "70 ±7% ON"), "ON AT 1.5 ±0.2 s", "5 V AT 1.5 ±0.2 s".
static func want_text(c: Dictionary) -> String:
	if c["kind"] == "dc":
		return "%s ±%s V\nRIPPLE < %s V" % [Units.num(float(c["target"])), Units.num(float(c["tol"])), Units.num(float(c["ripple"]), 2)]
	if c["kind"] == "state":
		# A thermostat's ON/OFF per SIG step: "ON OFF" in order.
		if c.has("text"):
			return str(c["text"])
		return " ".join((c["phases"] as Array).map(func(ph: Array) -> String: return "ON" if ph[2] else "OFF"))
	if c["kind"] == "order":
		return "-".join(range(1, (c["leds"] as Array).size() + 1).map(func(k: int) -> String: return str(k)))
	if c["kind"] == "blink":
		var f := _spread(float(c["f_min"]), float(c["f_max"]), " Hz", 2)
		if c.has("duty_min"):
			f += "\n%s ON" % _spread(float(c["duty_min"]) * 100.0, float(c["duty_max"]) * 100.0, "%", 0)
		return f
	if c["kind"] == "delay":
		var what := "ON" if c.has("led") else "%s V" % Units.num(float(c["volts"]))
		return "%s AT %s" % [what, _spread(float(c["t_min"]), float(c["t_max"]), " s", 2)]
	if c["kind"] == "voltage":
		return "%s ±%s V" % [Units.num(float(c["target"])), Units.num(float(c["tol"]))]
	if c.get("off", false):
		return "OFF"
	var mid := (float(c["min"]) + float(c["max"])) / 2.0
	var spread := float(c["max"]) - mid
	if c["kind"] == "power":
		if power_in_watts(c):
			return "%s ±%s W" % [Units.num(mid, 2), Units.num(spread, 2)]
		return "%s ±%s mW" % [Units.num(mid * 1000.0, 0), Units.num(spread * 1000.0, 0)]
	return "%s ±%s mA" % [Units.num(mid * 1000.0, 1), Units.num(spread * 1000.0, 1)]


static func _nobreak(s: String) -> String:
	return s.replace(" ", String.chr(0xA0))


## "A B > Y" from the truth table's terminals.
static func _spec_summary(job: JobDef) -> String:
	var ins: Array = job.spec.get("inputs", [])
	var outs: Array = job.spec.get("outputs", [])
	if job.spec_type == "sequence":
		# "CLK A > Y  ·  8 TICKS": clocked logic, one row per tick.
		var terms := [str(job.spec.get("clock", "CLK"))] + ins
		return "%s  >  %s\n%d TICKS, FLIP-FLOPS" % [" ".join(terms), " ".join(outs), (job.spec.get("rows", []) as Array).size()]
	if job.spec_type != "truth_table":
		return job.spec_type
	if job.spec.has("display"):
		# "A B > 7-SEG": the display, not its seven pin names.
		var def := PartLibrary.get_def(str((job.spec["display"] as Dictionary).get("part", "")))
		return "%s  >  %s" % [" ".join(ins), def.get_short_name() if def != null else "DISPLAY"]
	return "%s  >  %s" % [" ".join(ins), " ".join(outs)]


func _layout() -> void:
	# Pin the column to the panel: a Control never shrinks back by itself, so a
	# momentarily wide row (e.g. while old cards were still attached) would leave
	# it oversized and push the centred content right.
	var h := _col.get_combined_minimum_size().y
	_col.position = Vector2(0, ((size.y - h) / 2.0)).round()
	_col.size = Vector2(size.x, h)


## "1.2 ±0.2 Hz" from a window.
static func _spread(lo: float, hi: float, unit: String, digits: int) -> String:
	var mid := (lo + hi) / 2.0
	return "%s ±%s%s" % [Units.num(mid, digits), Units.num(hi - mid, digits), unit]
