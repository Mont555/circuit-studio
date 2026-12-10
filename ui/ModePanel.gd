class_name ModePanel
extends Control
## Mode select over the canvas at the start of a run: Digital, Analog once a Digital run
## has been won, Hybrid once an Analog run has (Progress), and under them the
## TUTORIAL card that opens the lesson list. Presentation only.

signal mode_chosen(mode: String)
## The TUTORIAL card's button: open the lesson list (LessonPanel).
signal tutorial_chosen

const CARD_SIZE := Vector2(150, 230)
const INFO := {
	"digital": ["DIGITAL", "Logic gates for truth tables; the 555, flip-flops and counters for clocked jobs.", ["and", "timer555"]],
	"analog": ["ANALOG", "Resistors, transistors, op-amps, coils and transformers. Hit the volts, the milliamps and the supply.", ["resistor", "transformer"]],
	"hybrid": ["HYBRID", "Gates meet analog: logic that lights LEDs, switches loads through transistors and reads sensors with comparators.", ["xor", "npn"]],
	"embedded": ["EMBEDDED", "Program a microcontroller in C, then wire it up: blink patterns, switches, sensors, traffic lights and loads.", ["mcu", "resistor"]],
}

var _col: VBoxContainer
var _cards: HBoxContainer


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_col = VBoxContainer.new()
	_col.add_theme_constant_override("separation", 8)
	add_child(_col)
	var header := CgiFx.metal_label(_col, "CHOOSE A WORKSHOP", CgiFonts.display(900), 18, CgiFx.Metal.GOLD, Color("1a0c04"), 3)
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cards = HBoxContainer.new()
	_cards.alignment = BoxContainer.ALIGNMENT_CENTER
	_cards.add_theme_constant_override("separation", 12)
	_col.add_child(_cards)
	_col.add_child(_tutorial_card())
	resized.connect(_layout)


## A strip under the workshop cards (it doesn't widen their row): lessons that teach
## each workshop's tools on a guided job.
func _tutorial_card() -> Control:
	var row := CenterContainer.new()
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", CgiTheme.get_theme().get_stylebox("panel", "Panel"))
	row.add_child(card)
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)
	var title := CgiFx.metal_label(box, "TUTORIAL", CgiFonts.display(900), 14, CgiFx.Metal.GOLD, Color("1a0c04"), 3)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var text := Label.new()
	text.text = "New here? Guided lessons walk you through each workshop's tools on a real job."
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size = Vector2(190, 0)
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text.add_theme_font_size_override("font_size", 8)
	text.add_theme_color_override("font_color", Color("c8d8f0"))
	box.add_child(text)
	var go := Button.new()
	go.focus_mode = Control.FOCUS_NONE
	go.custom_minimum_size = Vector2(80, 26)
	go.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	go.add_theme_font_override("font", CgiFonts.display(900))
	go.add_theme_font_size_override("font_size", 11)
	go.text = "LESSONS"
	CgiTheme.apply_candy(go, Color("ff9ad8"), Color("9a1a6a"))
	go.pressed.connect(func() -> void: tutorial_chosen.emit())
	box.add_child(go)
	CgiFx.juice_button(go)
	return row


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.01, 0.02, 0.06, 0.6))


func open() -> void:
	for c: Node in _cards.get_children():
		_cards.remove_child(c)
		c.queue_free()
	for mode: String in RunState.MODES:
		_cards.add_child(_card(mode))
	visible = true
	queue_redraw()
	_layout()
	var k := 0
	for c: Node in _cards.get_children():
		CgiFx.pop_in(c as Control, 0.1 * k)
		k += 1


func close() -> void:
	visible = false


func _card(mode: String) -> Control:
	var info: Array = INFO[mode]
	var unlocked := Progress.is_unlocked(mode)
	var card := Panel.new()
	card.custom_minimum_size = CARD_SIZE
	var col := VBoxContainer.new()
	col.position = Vector2(8, 8)
	col.size = CARD_SIZE - Vector2(16, 16)
	col.add_theme_constant_override("separation", 6)
	card.add_child(col)
	var title := CgiFx.metal_label(col, info[0], CgiFonts.display(900), 16,
		CgiFx.Metal.GOLD if unlocked else CgiFx.Metal.CHROME, Color("1a0c04"), 3)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# Two part models as the card's art.
	var art := Control.new()
	art.custom_minimum_size = Vector2(0, 64)
	col.add_child(art)
	var x := 2.0
	for id: String in info[2]:
		var view := PartView.new()
		view.show_label = false
		var part := PlacedPart.new(PartLibrary.get_def(id))
		if id == "resistor":
			part.value = 4700.0
		view.setup(part)
		var r := view.get_rect()
		var s := minf(60.0 / r.size.x, 50.0 / r.size.y)
		view.scale = Vector2(s, s)
		view.position = Vector2(x + 33.0, 32.0) - r.get_center() * s
		art.add_child(view)
		if id == "led":
			view.set_light(1.0, false)
		x += 66.0
	if not unlocked:
		art.modulate = Color(0.45, 0.45, 0.5)

	var text := Label.new()
	text.text = info[1]
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size = Vector2(CARD_SIZE.x - 16, 0)
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text.add_theme_font_size_override("font_size", 8)
	text.add_theme_color_override("font_color", Color("c8d8f0"))
	col.add_child(text)
	if Progress.is_debug_unlock(mode):
		var note := Label.new()
		note.text = "Unlocked for testing (debug build)"
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.custom_minimum_size = Vector2(CARD_SIZE.x - 16, 0)
		note.add_theme_font_size_override("font_size", 7)
		note.add_theme_color_override("font_color", Color("ffb040"))
		col.add_child(note)
	elif not unlocked:
		var lock := Label.new()
		lock.text = "Win a %s run to unlock" % str(Progress.UNLOCKED_BY.get(mode, "")).capitalize()
		lock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lock.add_theme_font_size_override("font_size", 8)
		lock.add_theme_color_override("font_color", Color("ff8a6a"))
		col.add_child(lock)

	var start := Button.new()
	start.focus_mode = Control.FOCUS_NONE
	start.custom_minimum_size = Vector2(0, 26)
	start.add_theme_font_override("font", CgiFonts.display(900))
	start.add_theme_font_size_override("font_size", 11)
	start.text = "START" if unlocked else "LOCKED"
	start.disabled = not unlocked
	if unlocked:
		if mode == "hybrid":
			CgiTheme.apply_candy(start, Color("d08aff"), Color("5a1a9a"))
		elif mode == "embedded":
			CgiTheme.apply_candy(start, Color("ffc05a"), Color("8a4a0a"))
		elif mode == "digital":
			CgiTheme.apply_candy(start, Color("5ee87a"), Color("117a2c"))
		else:
			CgiTheme.apply_candy(start, Color("6ad8ff"), Color("0c4a9a"))
	start.pressed.connect(func() -> void: mode_chosen.emit(mode))
	col.add_child(start)
	CgiFx.juice_button(start)
	return card


func _layout() -> void:
	var h := _col.get_combined_minimum_size().y
	_col.position = Vector2(0, ((size.y - h) / 2.0)).round()
	_col.size = Vector2(size.x, h)
