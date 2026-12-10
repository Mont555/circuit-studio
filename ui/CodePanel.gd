class_name CodePanel
extends Control
## The microcontroller's code editor (Embedded mode), docked on the right of the
## canvas so the circuit stays in view. Compiles as you type: the status line shows
## the first error (its line tinted) or the program's size: tokens (the job's code
## par), flash and RAM bytes. Closing hands the sketch back (`closed`); the
## Workbench saves it as one undoable edit. Presentation only.

signal closed(part_id: int, code: String)

const WIDTH := 430.0
const MARGIN := 8.0
const KEYWORD := Color("d98cff")
const TYPE := Color("7ad0ff")
const BUILTIN := Color("6ff0c0")
const CONSTANT := Color("ffcf5a")
const NUMBER := Color("ffb36b")
const COMMENT := Color("7f8fb0")
const ERROR_LINE := Color(0.85, 0.15, 0.2, 0.28)
const GOOD := Color("7dffa0")
const BAD := Color("ff6b6b")

var part_id := -1
var program: CCompiler.Program
var _box: PanelContainer
var _title: Label
var _code: CodeEdit
var _status: Label
var _error_line := -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # the canvas beside it stays live
	visible = false
	_box = PanelContainer.new()
	_box.mouse_filter = Control.MOUSE_FILTER_STOP
	_box.add_theme_stylebox_override("panel", CgiTheme.get_theme().get_stylebox("panel", "Panel"))
	add_child(_box)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	_box.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	_title = CgiFx.metal_label(head, "MCU CODE", CgiFonts.display(900), 14, CgiFx.Metal.CHROME, Color("0a1020"), 2)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var done := Button.new()
	done.text = "DONE"
	done.focus_mode = Control.FOCUS_NONE
	done.custom_minimum_size = Vector2(70, 20)
	done.add_theme_font_size_override("font_size", 9)
	done.tooltip_text = "Save the code and close (Esc)"
	CgiTheme.apply_candy(done, Color("7dffa0"), Color("1a7a40"))
	done.pressed.connect(close)
	head.add_child(done)
	CgiFx.juice_button(done)
	_code = CodeEdit.new()
	_code.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_code.gutters_draw_line_numbers = true
	_code.auto_brace_completion_enabled = true
	_code.indent_automatic = true
	_code.indent_use_spaces = false
	_code.indent_size = 4
	_code.scroll_smooth = true
	_code.add_theme_font_override("font", CgiFonts.mono())
	_code.add_theme_font_size_override("font_size", 11)
	_code.add_theme_color_override("background_color", Color("0b1222"))
	_code.add_theme_color_override("font_color", CgiTheme.TEXT)
	_code.add_theme_color_override("caret_color", CgiTheme.LCD)
	_code.add_theme_color_override("line_number_color", Color("4d5f86"))
	_code.add_theme_color_override("current_line_color", Color(0.3, 0.6, 1.0, 0.08))
	_code.add_theme_color_override("selection_color", Color(0.3, 0.6, 1.0, 0.35))
	_code.syntax_highlighter = highlighter()
	_code.text_changed.connect(_recompile)
	_code.gui_input.connect(_on_code_input)
	col.add_child(_code)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 9)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_status)
	resized.connect(_layout)


## C colouring in the panel's palette (keywords, types, built-ins, numbers, comments).
static func highlighter() -> CodeHighlighter:
	var h := CodeHighlighter.new()
	h.number_color = NUMBER
	h.symbol_color = Color("b8c8e8")
	h.function_color = CgiTheme.TEXT
	h.member_variable_color = CgiTheme.TEXT
	for w: String in CCompiler.KEYWORDS:
		h.add_keyword_color(w, TYPE if CCompiler.TYPE_WORDS.has(w) or w == "const" else KEYWORD)
	for w: String in CCompiler.BUILTIN_IDS:
		h.add_keyword_color(w, BUILTIN)
	for w: String in CCompiler.CONSTANTS:
		h.add_keyword_color(w, CONSTANT)
	h.add_color_region("//", "", COMMENT, true)
	h.add_color_region("/*", "*/", COMMENT)
	# #define lines, and 'c' characters (numbers to the chip).
	h.add_color_region("#", "", KEYWORD, true)
	h.add_color_region("'", "'", NUMBER)
	return h


func open(p_part_id: int, code: String) -> void:
	part_id = p_part_id
	_code.text = code
	_code.clear_undo_history()
	_recompile()
	visible = true
	_layout()
	_code.grab_focus()
	_code.set_caret_line(0)
	CgiFx.slide_in(_box, Vector2(40, 0), 0.0, 0.3)


## Saves (via `closed`) and hides.
func close() -> void:
	if not visible:
		return
	visible = false
	_code.release_focus()
	closed.emit(part_id, _code.text)


func is_open() -> bool:
	return visible


## The editor box on screen (the tutorial frames it).
func box_rect() -> Rect2:
	return _box.get_global_rect() if visible else Rect2()


func text() -> String:
	return _code.text


func _on_code_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
		close()
		_code.accept_event()


func _recompile() -> void:
	program = CCompiler.compile(_code.text)
	if _error_line >= 0 and _error_line < _code.get_line_count():
		_code.set_line_background_color(_error_line, Color(0, 0, 0, 0))
	_error_line = -1
	_status.text = status_text(program)
	_status.add_theme_color_override("font_color", GOOD if program.ok else BAD)
	if not program.ok and program.error_line > 0:
		_error_line = program.error_line - 1
		if _error_line < _code.get_line_count():
			_code.set_line_background_color(_error_line, ERROR_LINE)


## "OK  ·  42 TOKENS  ·  61 B FLASH  ·  4 B RAM", or the error.
static func status_text(prog: CCompiler.Program) -> String:
	if not prog.ok:
		return prog.error.to_upper()
	return "OK  ·  %d TOKENS  ·  %d B FLASH  ·  %d B RAM" % [prog.size, prog.flash_bytes, prog.ram_bytes]


func _layout() -> void:
	var w := minf(WIDTH, size.x * 0.6)
	# Wrapped labels measure their height at this width; without it they measure
	# at zero width (a word a line) and the box grows off screen.
	var inner := maxf(w - 24.0, 60.0)
	_status.custom_minimum_size.x = inner
	_box.position = Vector2(size.x - w - MARGIN, MARGIN)
	_box.size = Vector2(w, size.y - 2.0 * MARGIN)
	# The labels re-measure next frame: size again then, or the box keeps the old
	# (taller) minimum.
	_fit_box.call_deferred(Vector2(w, size.y - 2.0 * MARGIN))


func _fit_box(box_size: Vector2) -> void:
	_box.size = box_size
