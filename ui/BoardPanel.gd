class_name BoardPanel
extends Control
## The job board over the canvas: the tier's offers as cards (spec, fee, pay,
## target, boss modifier) with ACCEPT buttons, plus a once-per-visit reroll.
## Presentation only: it reads RunState and emits what the player picked.

signal accept_pressed(index: int)
signal reroll_pressed

const CARD_SIZE := Vector2(130, 224)
const MODIFIER_TEXT := {
	"penny_pincher": "PENNY PINCHER\nMax %d placed parts",
}

var _header: Label
var _sub: Label
var _cards: HBoxContainer
var _reroll: Button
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
	_sub = Label.new()
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub.add_theme_font_size_override("font_size", 9)
	_col.add_child(_sub)
	_cards = HBoxContainer.new()
	_cards.alignment = BoxContainer.ALIGNMENT_CENTER
	_cards.add_theme_constant_override("separation", 8)
	_col.add_child(_cards)
	_reroll = Button.new()
	_reroll.focus_mode = Control.FOCUS_NONE
	_reroll.custom_minimum_size = Vector2(130, 22)
	_reroll.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_reroll.add_theme_font_size_override("font_size", 9)
	_reroll.pressed.connect(func() -> void: reroll_pressed.emit())
	_col.add_child(_reroll)
	CgiFx.juice_button(_reroll)
	resized.connect(_layout)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.01, 0.02, 0.06, 0.55))


func open(run: RunState, animate: bool = true) -> void:
	var boss := run.is_boss_slot()
	_header.text = "BOSS JOB" if boss else "JOB BOARD"
	CgiFx.set_metal(_header, CgiFx.Metal.RUBY if boss else CgiFx.Metal.GOLD)
	_sub.text = "Tier %d  ·  Job %d of %d  ·  pick a job" % [run.tier, run.job_number(), run.balance.jobs_per_tier]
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
		var k := 0
		for c: Node in _cards.get_children():
			CgiFx.pop_in(c as Control, 0.09 * k)
			k += 1
		CgiFx.glint_soon(_header, 0.4)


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
	if job.spec_type == "analog":
		lines.append("BATTERY  %s" % Units.supply(float(job.spec["supply"])))
		for c: Dictionary in job.spec["checks"]:
			lines.append(check_text(c))
	else:
		lines.append("SPEC  %s" % _spec_summary(job))
	lines.append(("FEE  " + gold + "    PAY  " + gold) % ["$%d" % job.get_fee(bal), "$%d" % job.get_payout(bal)])
	lines.append(("TARGET  " + gold) % str(job.get_target_score(bal)))
	if not job.banned_parts.is_empty():
		lines.append("[color=#ffb040]No %s[/color]" % ", ".join(Array(job.banned_parts).map(func(s: String) -> String: return s.to_upper())))
	if job.modifier != "":
		var mod: String = MODIFIER_TEXT.get(job.modifier, job.modifier.to_upper())
		if job.modifier == "penny_pincher":
			mod = mod % bal.penny_pincher_max_parts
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


## One analog check as text: "OUT  4.50 V ±0.20" or "LED  8.0-14.0 mA".
static func check_text(c: Dictionary) -> String:
	if c["kind"] == "voltage":
		return "%s  %s ±%.2f" % [c["probe"], Units.volts(float(c["target"])), float(c["tol"])]
	return "%s  %s" % [c["led"], Units.ma_range(float(c["min"]), float(c["max"]))]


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
