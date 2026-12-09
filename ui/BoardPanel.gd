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
	if job.spec_type == "analog" or job.spec_type == "waveform":
		lines.append("BATTERY  %s" % Units.supply(float(job.spec["supply"])))
		for c: Dictionary in job.spec["checks"]:
			lines.append(check_text(c, job.spec))
	else:
		lines.append("SPEC  %s" % _spec_summary(job))
	lines.append(("FEE  " + gold + "    PAY  " + gold) % ["$%d" % job.get_fee(bal), "$%d" % job.get_payout(bal)])
	lines.append(("TARGET  " + gold) % str(job.get_target_score(bal)))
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
		lines.append("[color=#ff5a5a][b]%s[/b][/color]" % mod)
	facts.text = "\n".join(lines)
	col.add_child(facts)

	var accept := Button.new()
	accept.focus_mode = Control.FOCUS_NONE
	accept.custom_minimum_size = Vector2(0, 24)
	accept.text = "ACCEPT" if run.can_accept(index) else "CAN'T AFFORD"
	accept.disabled = not run.can_accept(index)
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


## What a check measures: the probe, LED or load label.
static func check_name(c: Dictionary) -> String:
	match str(c["kind"]):
		"voltage":
			return str(c["probe"])
		"power":
			return str(c["load"])
		"delay":
			return str(c["led"]) if c.has("led") else str(c["probe"])
		"order":
			return "ORDER"
	return str(c["led"])


## Power checks of 1 W and up are written in watts (shorter than "1085 mW").
static func power_in_watts(c: Dictionary) -> bool:
	return c["kind"] == "power" and (float(c["min"]) + float(c["max"])) / 2.0 >= 1.0


## The wanted value as centre ± spread with its unit: "3.3 ±0.15 V", "10 ±3 mA",
## "271 ±41 mW", "1.08 ±0.16 W", or "OFF" for an LED that must stay dark.
## Timing: "1.2 ±0.2 Hz" (+ "70 ±7% ON"), "ON AT 1.5 ±0.2 s", "5 V AT 1.5 ±0.2 s".
static func want_text(c: Dictionary) -> String:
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
	if job.spec_type != "truth_table":
		return job.spec_type
	var ins: Array = job.spec.get("inputs", [])
	var outs: Array = job.spec.get("outputs", [])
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
