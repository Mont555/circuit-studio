class_name ResultPanel
extends Control
## End-of-job screen over the canvas: JOB COMPLETE (payout lines ring up one by
## one like a till) or JOB FAILED, and the end-of-run screen (RUN COMPLETE / GAME
## OVER with stats). Dims and blocks the canvas while open. Presentation only: it is
## handed the money lines (see JobEconomy).

## A money line was rung up; the Workbench rolls the top-bar money by `amount`.
signal line_revealed(amount: int)
signal next_pressed
signal restart_pressed

const PANEL_SIZE := Vector2(230, 190)
const LINE_DELAY := 0.4

var _panel: Panel
var _title: Label
var _subtitle: Label
var _lines: VBoxContainer
var _total: Label
var _button: Button
var _run: int = 0
var _restart := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

	_panel = Panel.new()
	_panel.size = PANEL_SIZE
	add_child(_panel)
	var col := VBoxContainer.new()
	col.position = Vector2(12, 10)
	col.size = PANEL_SIZE - Vector2(24, 20)
	col.add_theme_constant_override("separation", 4)
	_panel.add_child(col)

	_title = _metal(col, CgiFonts.display(900), 18, Color("1a0c04"), 3)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle = Label.new()
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.add_theme_font_size_override("font_size", 9)
	_subtitle.add_theme_color_override("font_color", Color("b8c8e8"))
	col.add_child(_subtitle)

	_lines = VBoxContainer.new()
	_lines.add_theme_constant_override("separation", 2)
	_lines.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_lines)

	_total = _metal(col, CgiFonts.display(900), 14, Color("1a0c04"), 2)
	_total.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	_button = Button.new()
	_button.focus_mode = Control.FOCUS_NONE
	_button.custom_minimum_size = Vector2(0, 26)
	_button.add_theme_font_override("font", CgiFonts.display(900))
	_button.add_theme_font_size_override("font_size", 12)
	_button.pressed.connect(_on_button)
	col.add_child(_button)
	CgiFx.juice_button(_button)
	resized.connect(_center_panel)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.01, 0.02, 0.06, 0.55))


func show_complete(lines: Array[Dictionary], button: String = "TO THE SHOP") -> void:
	_open("JOB COMPLETE", CgiFx.Metal.GOLD, "The client is delighted!", button, false)
	_ring_up(lines, _run)


func show_failed(lines: Array[Dictionary], subtitle: String = "All tests used. No payout.", button: String = "TO THE SHOP") -> void:
	_open("JOB FAILED", CgiFx.Metal.RUBY, subtitle, button, false)
	_ring_up(lines, _run)


## End of the run. `stats` are rows [label, value text].
func show_run_over(won: bool, subtitle: String, stats: Array) -> void:
	_open("RUN COMPLETE!" if won else "GAME OVER", CgiFx.Metal.GOLD if won else CgiFx.Metal.RUBY,
		subtitle, "NEW RUN", true)
	for row: Array in stats:
		_add_line(str(row[0]), str(row[1]))
	_total.text = ""
	_show_button()


func close() -> void:
	_run += 1
	visible = false


func _open(title: String, metal: CgiFx.Metal, subtitle: String, button: String, restart: bool) -> void:
	_run += 1
	_restart = restart
	for c: Node in _lines.get_children():
		c.queue_free()
	_title.text = title
	CgiFx.set_metal(_title, metal)
	_subtitle.text = subtitle
	_total.text = ""
	_button.text = button
	_button.visible = false
	visible = true
	queue_redraw()
	_center_panel()
	CgiFx.slide_in(_panel, Vector2(0, -size.y), 0.0, 0.5)
	CgiFx.glint_soon(_title, 0.45)
	CgiSfx.play(self, "jackpot" if metal == CgiFx.Metal.GOLD else "womp")


func _ring_up(lines: Array[Dictionary], run: int) -> void:
	await get_tree().create_timer(0.6).timeout
	var sum := 0
	for l: Dictionary in lines:
		if run != _run:
			return
		var amount: int = l["amount"]
		_add_line(str(l["label"]), "+$%d" % amount)
		sum += amount
		CgiSfx.play(self, "register")
		line_revealed.emit(amount)
		await get_tree().create_timer(LINE_DELAY).timeout
	if run != _run:
		return
	_total.text = "TOTAL  +$%d" % sum
	_total.pivot_offset = _total.size / 2.0
	_total.scale = Vector2(1.4, 1.4)
	var tw := _total.create_tween()
	tw.tween_property(_total, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_show_button()


func _add_line(label: String, value_text: String) -> void:
	var row := HBoxContainer.new()
	var caption := Label.new()
	caption.text = label
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.add_theme_font_size_override("font_size", 10)
	row.add_child(caption)
	var value := Label.new()
	value.text = value_text
	value.add_theme_font_override("font", CgiFonts.display(800))
	value.add_theme_font_size_override("font_size", 11)
	value.add_theme_color_override("font_color", Color("ffd84a"))
	value.add_theme_color_override("font_outline_color", Color("2a1400"))
	value.add_theme_constant_override("outline_size", 2)
	row.add_child(value)
	_lines.add_child(row)
	row.modulate.a = 0.0
	var tw := row.create_tween()
	tw.tween_property(row, "modulate:a", 1.0, 0.15)


func _show_button() -> void:
	_button.visible = true
	CgiFx.pop_button(_button)


func _on_button() -> void:
	if _restart:
		restart_pressed.emit()
	else:
		next_pressed.emit()


func _center_panel() -> void:
	_panel.position = ((size - PANEL_SIZE) / 2.0).round()


func _metal(parent: Control, font: Font, fs: int, outline: Color, outline_size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_outline_color", outline)
	l.add_theme_constant_override("outline_size", outline_size)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 2)
	parent.add_child(l)
	CgiFx.metal_text(l, CgiFx.Metal.GOLD)
	return l
