class_name TutorialPanel
extends Control
## The running lesson's step box (bottom left of the canvas) and a pulsing gold frame
## around what the step points at. Covers the whole UI but lets every click through
## except on its box. The Workbench owns the Tutorial and calls show_step; it gives
## `target_rect` (highlight key -> screen Rect2, empty Rect2 = nothing to frame),
## asked again every frame since the canvas pans and zooms. Presentation only.

signal next_pressed

const MARGIN := 8.0
const GOLD := Color("ffd84a")

## Screen area of the canvas: the box sits in its bottom-left corner.
var area := Rect2(0, 0, 640, 480)
## Left edge of something docked on the canvas's right (the code editor) that the box
## keeps clear of when there is room; INF = nothing.
var avoid_x := INF
var target_rect: Callable

var _box: PanelContainer
var _head: Label
var _count: Label
var _text: RichTextLabel
var _next: Button
var _highlight := ""
var _t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	_head = CgiFx.metal_label(head, "", CgiFonts.display(900), 11, CgiFx.Metal.GOLD, Color("1a0c04"), 2)
	_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_head.clip_text = true
	_count = Label.new()
	_count.add_theme_font_size_override("font_size", 8)
	_count.add_theme_color_override("font_color", Color("9ab8e0"))
	_count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_count)
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.fit_content = true
	_text.scroll_active = false
	_text.add_theme_font_size_override("normal_font_size", 9)
	_text.add_theme_color_override("default_color", Color("e8f0ff"))
	col.add_child(_text)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(row)
	_next = Button.new()
	_next.text = "NEXT"
	_next.focus_mode = Control.FOCUS_NONE
	_next.custom_minimum_size = Vector2(70, 20)
	_next.add_theme_font_override("font", CgiFonts.display(900))
	_next.add_theme_font_size_override("font_size", 9)
	_next.tooltip_text = "Next step (Enter)"
	CgiTheme.apply_candy(_next, Color("7dffa0"), Color("1a7a40"))
	_next.pressed.connect(func() -> void: next_pressed.emit())
	row.add_child(_next)
	CgiFx.juice_button(_next)


## Shows step `index` of `lesson` (hides the box once every step is done).
func show_step(lesson: LessonDef, index: int) -> void:
	if index >= lesson.steps.size():
		close()
		return
	var step: Dictionary = lesson.steps[index]
	var changed := not visible or _text.text != str(step.get("text", ""))
	visible = true
	_head.text = lesson.title.to_upper()
	_count.text = "STEP %d/%d" % [index + 1, lesson.steps.size()]
	_text.text = str(step.get("text", ""))
	_next.visible = str((step.get("goal", {}) as Dictionary).get("kind", "next")) == "next"
	_highlight = str(step.get("highlight", ""))
	_layout()
	if changed:
		CgiFx.type_on(_text)
		CgiFx.pop_in(_box)


func close() -> void:
	visible = false
	_highlight = ""


## The NEXT button is up (Enter presses it).
func waits_for_next() -> bool:
	return visible and _next.visible


func set_area(r: Rect2) -> void:
	area = r
	_layout()


func set_avoid(x: float) -> void:
	if x != avoid_x:
		avoid_x = x
		_layout()


func _layout() -> void:
	if _box == null:
		return
	var w := clampf(area.size.x * 0.5, 220.0, 330.0)
	# Beside the code editor if it leaves room for a readable box.
	var room := avoid_x - area.position.x - 2.0 * MARGIN
	if room < w and room >= 180.0:
		w = room
	_text.custom_minimum_size.x = w - 16.0
	_box.size = Vector2(w, 0)
	_box.reset_size.call_deferred()
	_place.call_deferred(w)


func _place(w: float) -> void:
	var h := _box.get_combined_minimum_size().y
	_box.size = Vector2(w, h)
	_box.position = Vector2(area.position.x + MARGIN, area.end.y - h - MARGIN).round()


func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	queue_redraw()


func _draw() -> void:
	if _highlight == "" or not target_rect.is_valid():
		return
	var r: Rect2 = target_rect.call(_highlight)
	if r.size == Vector2.ZERO:
		return
	var pulse := 0.5 + 0.5 * sin(_t * 6.0)
	var grow := 3.0 + 2.0 * pulse
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(5)
	sb.border_color = Color(GOLD, 0.55 + 0.45 * pulse)
	sb.shadow_color = Color(GOLD, 0.35 * pulse)
	sb.shadow_size = 6
	draw_style_box(sb, r.grow(grow))
