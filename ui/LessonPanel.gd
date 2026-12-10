class_name LessonPanel
extends Control
## Tutorial lesson list over the canvas (from the workshop select's TUTORIAL card):
## one box per workshop with its lessons (Catalog.lessons), a workshop's lessons
## locked like the workshop itself (Progress). Finished lessons are marked DONE.
## Presentation only.

signal lesson_chosen(lesson: LessonDef)
signal back_pressed

const BOX_W := 180.0
const MODE_COLORS := {"digital": Color("5ee87a"), "analog": Color("6ad8ff"), "hybrid": Color("d08aff"),
	"embedded": Color("ffc05a")}

var _col: VBoxContainer
var _grid: GridContainer
## Scrolls the workshop boxes when the canvas is too short for them all.
var _scroll: ScrollContainer


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_col = VBoxContainer.new()
	_col.add_theme_constant_override("separation", 8)
	add_child(_col)
	var header := CgiFx.metal_label(_col, "TUTORIAL", CgiFonts.display(900), 18, CgiFx.Metal.GOLD, Color("1a0c04"), 3)
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_col.add_child(_scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(center)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	center.add_child(_grid)
	var back_row := CenterContainer.new()
	_col.add_child(back_row)
	var back := Button.new()
	back.text = "BACK"
	back.focus_mode = Control.FOCUS_NONE
	back.custom_minimum_size = Vector2(90, 24)
	back.add_theme_font_override("font", CgiFonts.display(900))
	back.add_theme_font_size_override("font_size", 10)
	back.pressed.connect(func() -> void: back_pressed.emit())
	back_row.add_child(back)
	CgiFx.juice_button(back)
	resized.connect(_layout)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.01, 0.02, 0.06, 0.6))


func open() -> void:
	for c: Node in _grid.get_children():
		_grid.remove_child(c)
		c.queue_free()
	var lessons := Catalog.lessons()
	for mode: String in RunState.MODES:
		var mine := lessons.filter(func(l: LessonDef) -> bool: return l.mode == mode)
		if not mine.is_empty():
			_grid.add_child(_mode_box(mode, mine))
	_scroll.scroll_vertical = 0
	visible = true
	queue_redraw()
	_layout()
	_layout.call_deferred()  # the new boxes measure next frame
	var k := 0
	for c: Node in _grid.get_children():
		CgiFx.pop_in(c as Control, 0.08 * k)
		k += 1


func close() -> void:
	visible = false


func _mode_box(mode: String, lessons: Array) -> Control:
	var unlocked := Progress.is_unlocked(mode)
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", CgiTheme.get_theme().get_stylebox("panel", "Panel"))
	box.custom_minimum_size = Vector2(BOX_W, 0)
	box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	box.add_child(col)
	var title := CgiFx.metal_label(col, mode.to_upper(), CgiFonts.display(900), 13,
		CgiFx.Metal.GOLD if unlocked else CgiFx.Metal.CHROME, Color("1a0c04"), 2)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var color: Color = MODE_COLORS.get(mode, Color.WHITE)
	var n := 1
	for l: LessonDef in lessons:
		var done := Progress.lesson_done(l.id)
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(BOX_W - 16.0, 22)
		b.add_theme_font_size_override("font_size", 9)
		b.text = "%d. %s%s" % [n, l.title, "  · DONE" if done else ""]
		b.tooltip_text = l.summary
		b.disabled = not unlocked
		if unlocked:
			CgiTheme.apply_candy(b, color, color.darkened(0.65))
		b.pressed.connect(func() -> void: lesson_chosen.emit(l))
		col.add_child(b)
		CgiFx.juice_button(b)
		n += 1
	if not unlocked:
		var lock := Label.new()
		lock.text = "Win a %s run to unlock" % str(Progress.UNLOCKED_BY.get(mode, "")).capitalize()
		lock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lock.add_theme_font_size_override("font_size", 8)
		lock.add_theme_color_override("font_color", Color("ff8a6a"))
		col.add_child(lock)
	return box


func _layout() -> void:
	if _grid == null:
		return
	# Every workshop side by side when the canvas is wide enough, else two by two.
	_grid.columns = 4 if size.x >= 4.0 * (BOX_W + 10.0) + 20.0 else 2
	# The boxes scroll if they don't fit between the header and BACK.
	var others := 0.0
	for c: Node in _col.get_children():
		if c != _scroll:
			others += (c as Control).get_combined_minimum_size().y + 8.0
	_scroll.custom_minimum_size = Vector2(size.x, minf(_grid.get_combined_minimum_size().y, maxf(size.y - others - 16.0, 60.0)))
	var h := _col.get_combined_minimum_size().y
	_col.position = Vector2(0, ((size.y - h) / 2.0)).round()
	_col.size = Vector2(size.x, h)
