class_name ShopPanel
extends Control
## The shop between jobs: Gadget and consumable offers with BUY buttons, the
## player's rack with SELL buttons, a reroll whose price rises each use, and the
## way back to the job board. Presentation only: it reads RunState and emits.

signal buy_gadget(index: int)
signal buy_consumable(index: int)
signal sell_gadget(index: int)
signal reroll_pressed
signal done_pressed

const CARD_SIZE := Vector2(94, 160)

var _col: VBoxContainer
var _header: Label
var _offers: HBoxContainer
var _sell_row: HFlowContainer
var _sell_caption: Label
var _reroll: Button
var _done: Button


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_col = VBoxContainer.new()
	_col.add_theme_constant_override("separation", 6)
	add_child(_col)
	_header = CgiFx.metal_label(_col, "PARTS & GADGETS SHOP", CgiFonts.display(900), 16, CgiFx.Metal.GOLD, Color("1a0c04"), 3)
	_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_offers = HBoxContainer.new()
	_offers.alignment = BoxContainer.ALIGNMENT_CENTER
	_offers.add_theme_constant_override("separation", 5)
	_col.add_child(_offers)
	_sell_caption = Label.new()
	_sell_caption.text = "YOUR RACK  ·  sell for half price"
	_sell_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sell_caption.add_theme_font_size_override("font_size", 8)
	_sell_caption.add_theme_color_override("font_color", Color("b8c8e8"))
	_col.add_child(_sell_caption)
	_sell_row = HFlowContainer.new()
	_sell_row.alignment = FlowContainer.ALIGNMENT_CENTER
	_sell_row.add_theme_constant_override("h_separation", 4)
	_sell_row.add_theme_constant_override("v_separation", 3)
	_sell_row.custom_minimum_size = Vector2(400, 0)
	_col.add_child(_sell_row)
	var bottom := HBoxContainer.new()
	bottom.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.add_theme_constant_override("separation", 10)
	_col.add_child(bottom)
	_reroll = _button(bottom, "", 9)
	_reroll.custom_minimum_size = Vector2(120, 26)
	_reroll.pressed.connect(func() -> void: reroll_pressed.emit())
	_done = _button(bottom, "TO JOB BOARD", 11)
	_done.custom_minimum_size = Vector2(150, 26)
	_done.add_theme_font_override("font", CgiFonts.display(900))
	CgiTheme.apply_candy(_done, Color("ffe07a"), Color("b06a08"))
	_done.pressed.connect(func() -> void: done_pressed.emit())
	resized.connect(_layout)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.01, 0.02, 0.06, 0.55))


func open(run: RunState) -> void:
	visible = true
	queue_redraw()
	refresh(run)
	var k := 0
	for c: Node in _offers.get_children():
		CgiFx.pop_in(c as Control, 0.07 * k)
		k += 1
	CgiFx.glint_soon(_header, 0.35)
	CgiFx.pop_button(_done)


func close() -> void:
	visible = false


## Rebuilds the offers and rack from the run (after a buy, sell or reroll).
func refresh(run: RunState) -> void:
	for c: Node in _offers.get_children() + _sell_row.get_children():
		c.get_parent().remove_child(c)
		c.queue_free()
	for i in run.shop_gadgets.size():
		var def := run.shop_gadgets[i]
		if def == null:
			_offers.add_child(_sold_card())
			continue
		var c := CgiTheme.rarity_colors(def.rarity)
		var full := run.gadgets.size() >= run.balance.gadget_slots
		var caption := "RACK FULL" if full else ("BUY  $%d" % def.price)
		_offers.add_child(_offer_card(def.display_name, def.rarity.to_upper(), def.description, c,
			caption, run.can_buy_gadget(i), func() -> void: buy_gadget.emit(i)))
	for i in run.shop_consumables.size():
		var def := run.shop_consumables[i]
		if def == null:
			_offers.add_child(_sold_card())
			continue
		var full := run.consumables.size() >= run.balance.consumable_slots
		var caption := "SLOTS FULL" if full else ("BUY  $%d" % def.price)
		_offers.add_child(_offer_card(def.display_name, "CONSUMABLE", def.description,
			[Color("ffb34a"), Color("a0400a")], caption, run.can_buy_consumable(i),
			func() -> void: buy_consumable.emit(i)))
	for i in run.gadgets.size():
		var g := run.gadgets[i]
		var b := _button(_sell_row, "SELL %s  $%d" % [g.def.display_name, run.sell_value(g)], 7)
		b.custom_minimum_size = Vector2(0, 20)
		b.tooltip_text = g.def.description
		b.pressed.connect(func() -> void: sell_gadget.emit(i))
	_sell_caption.visible = not run.gadgets.is_empty()
	_reroll.text = "REROLL  $%d" % run.shop_reroll_cost()
	_reroll.disabled = not run.can_reroll_shop()
	_layout()


func _offer_card(title: String, tag: String, desc: String, colors: Array, caption: String,
		can_buy: bool, on_buy: Callable) -> Control:
	var card := Panel.new()
	card.custom_minimum_size = CARD_SIZE
	var col := VBoxContainer.new()
	col.position = Vector2(6, 6)
	col.size = CARD_SIZE - Vector2(12, 12)
	col.add_theme_constant_override("separation", 3)
	card.add_child(col)
	# Glossy name plate in the offer's colour (rarity for Gadgets).
	var plate := Button.new()
	plate.text = title
	plate.focus_mode = Control.FOCUS_NONE
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.custom_minimum_size = Vector2(0, 30)
	plate.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	plate.add_theme_font_size_override("font_size", 8)
	CgiTheme.apply_candy(plate, colors[0], colors[1])
	col.add_child(plate)
	var tag_label := Label.new()
	tag_label.text = tag
	tag_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag_label.add_theme_font_size_override("font_size", 6)
	tag_label.add_theme_color_override("font_color", (colors[0] as Color).lightened(0.3))
	col.add_child(tag_label)
	var d := Label.new()
	d.text = desc
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size = Vector2(CARD_SIZE.x - 12, 0)
	d.size_flags_vertical = Control.SIZE_EXPAND_FILL
	d.add_theme_font_size_override("font_size", 8)
	d.add_theme_color_override("font_color", Color("dce8ff"))
	col.add_child(d)
	var buy := _button(col, caption, 9)
	buy.custom_minimum_size = Vector2(0, 24)
	buy.disabled = not can_buy
	buy.pressed.connect(on_buy)
	return card


func _sold_card() -> Control:
	var card := Panel.new()
	card.custom_minimum_size = CARD_SIZE
	card.add_theme_stylebox_override("panel", CgiTheme.inset_box())
	var l := CgiFx.metal_label(card, "SOLD", CgiFonts.display(900), 16, CgiFx.Metal.RUBY, Color("2a0008"), 3, false)
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.rotation = -0.2
	l.pivot_offset = CARD_SIZE / 2.0
	return card


func _button(parent: Control, text: String, font_size: int) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", font_size)
	parent.add_child(b)
	CgiFx.juice_button(b)
	return b


func _layout() -> void:
	# Pin the column to the panel: a Control never shrinks back by itself, so a
	# momentarily wide row (e.g. while old cards were still attached) would leave
	# it oversized and push the centred content right.
	var h := _col.get_combined_minimum_size().y
	_col.position = Vector2(0, ((size.y - h) / 2.0)).round()
	_col.size = Vector2(size.x, h)
