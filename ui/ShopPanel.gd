class_name ShopPanel
extends Control
## The shop between jobs: Gadget and consumable offers with BUY buttons, every part
## of the mode for the inventory (never sells out), the player's rack with SELL buttons, a reroll whose price
## rises each use, and the way back to the job board. Presentation only: it reads
## RunState and emits.

signal buy_gadget(index: int)
signal buy_consumable(index: int)
signal buy_part(index: int)
signal sell_gadget(index: int)
signal reroll_pressed
signal done_pressed

const CARD_SIZE := Vector2(94, 140)

var _col: VBoxContainer
var _header: Label
var _odds: RichTextLabel
var _offers: HBoxContainer
var _parts_caption: Label
var _parts_row: HFlowContainer
var _sell_row: HFlowContainer
var _sell_caption: Label
var _reroll: Button
var _done: Button
## Opened from the job board: only the parts for sale.
var parts_only: bool = false
## Backdrop strength, 0..1 (faded in on open).
var _dim: float = 1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_col = VBoxContainer.new()
	_col.add_theme_constant_override("separation", 6)
	add_child(_col)
	_header = CgiFx.metal_label(_col, "PARTS & GADGETS SHOP", CgiFonts.display(900), 16, CgiFx.Metal.GOLD, Color("1a0c04"), 3)
	_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Hug the text: the glint sweeps the label's width, so a full-width label
	# would spend the shine on empty space (the logo is text-wide too).
	_header.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# Gadget rarity odds, boosted by the difficulty of the job just completed.
	_odds = RichTextLabel.new()
	_odds.bbcode_enabled = true
	_odds.fit_content = true
	_odds.scroll_active = false
	_odds.autowrap_mode = TextServer.AUTOWRAP_OFF
	_odds.custom_minimum_size = Vector2(440, 0)
	_odds.add_theme_font_size_override("normal_font_size", 8)
	_odds.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	_col.add_child(_odds)
	_offers = HBoxContainer.new()
	_offers.alignment = BoxContainer.ALIGNMENT_CENTER
	_offers.add_theme_constant_override("separation", 5)
	_col.add_child(_offers)
	_parts_caption = Label.new()
	_parts_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_parts_caption.add_theme_font_size_override("font_size", 8)
	_parts_caption.add_theme_color_override("font_color", Color("b8c8e8"))
	_col.add_child(_parts_caption)
	_parts_row = HFlowContainer.new()
	_parts_row.alignment = FlowContainer.ALIGNMENT_CENTER
	_parts_row.add_theme_constant_override("h_separation", 5)
	_parts_row.add_theme_constant_override("v_separation", 4)
	_parts_row.custom_minimum_size = Vector2(440, 0)
	_col.add_child(_parts_row)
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
	# Flow rows settle a frame later: re-fit when the column's height changes.
	_col.minimum_size_changed.connect(_layout, CONNECT_DEFERRED)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.01, 0.02, 0.06, 0.55 * _dim))


## `p_parts_only`: opened from the job board, just the parts (BACK returns there).
## Opening show (user decision): the backdrop dims in, the sign pops and glints,
## then every card and button spawns in at once.
func open(run: RunState, p_parts_only: bool = false) -> void:
	parts_only = p_parts_only
	visible = true
	refresh(run)
	var items: Array[Control] = [_parts_caption, _done]
	for c: Node in _offers.get_children() + _parts_row.get_children():
		items.append(c as Control)
	for c: Control in [_sell_caption, _sell_row, _reroll]:
		if c.visible:
			items.append(c)
	CgiFx.open_show(self, _header, items, func(v: float) -> void:
		_dim = v
		queue_redraw())


func close() -> void:
	visible = false


## Rebuilds the offers and rack from the run (after a buy, sell or reroll).
func refresh(run: RunState) -> void:
	_odds.text = odds_text(run)
	for c: Node in _offers.get_children() + _parts_row.get_children() + _sell_row.get_children():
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
	# Every part of the mode, added to the inventory when bought; it never sells out.
	# Parts a board job still needs before it can be accepted glow gold (user decision).
	var needs := run.board_needs()
	_parts_caption.text = "PARTS  ·  straight into your hand"
	if not needs.is_empty():
		_parts_caption.text += "  ·  GOLD = needed to unlock a job"
	_parts_caption.visible = not run.shop_parts.is_empty()
	for i in run.shop_parts.size():
		var part := run.shop_parts[i]
		var need: Dictionary = needs.get(part.id, {})
		# "RESISTOR" over "BUY  $1" (user decision: no owned count here); a needed
		# part says how many: "XNOR" over "NEED 1 · $2".
		var price := "NEED %d  ·  $%d" % [int(need["count"]), part.price] if not need.is_empty() else "BUY  $%d" % part.price
		var pb := _button(_parts_row, "%s\n%s" % [part.get_short_name(), price], 9)
		pb.custom_minimum_size = Vector2(112, 36)
		pb.disabled = not run.can_buy_part(i)
		pb.tooltip_text = "%s: %d chips when scored." % [part.display_name, part.chips]
		if need.is_empty():
			CgiTheme.apply_candy(pb, Color("7ad0ff"), Color("1a4c9a"))
		else:
			pb.tooltip_text += "\nNeeded for: %s" % ", ".join(need["jobs"])
			CgiTheme.apply_candy(pb, Color("ffd84a"), Color("a0600a"))
		pb.pressed.connect(func() -> void: buy_part.emit(i))
	for i in run.gadgets.size():
		var g := run.gadgets[i]
		var b := _button(_sell_row, "SELL %s  $%d" % [g.def.display_name, run.sell_value(g)], 7)
		b.custom_minimum_size = Vector2(0, 20)
		b.tooltip_text = g.def.description
		b.pressed.connect(func() -> void: sell_gadget.emit(i))
	_sell_caption.visible = not run.gadgets.is_empty() and not parts_only
	_reroll.text = "REROLL  $%d" % run.shop_reroll_cost()
	_reroll.disabled = not run.can_reroll_shop()
	for n: Control in [_odds, _offers, _sell_row, _reroll]:
		n.visible = not parts_only
	_header.text = "PARTS SHOP" if parts_only else "PARTS & GADGETS SHOP"
	_done.text = "BACK TO BOARD" if parts_only else "TO JOB BOARD"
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
	# A short window scales the whole shop down so it never runs over the drawer.
	var h := _col.get_combined_minimum_size().y
	var s := minf(1.0, (size.y - 8.0) / maxf(h, 1.0))
	_col.scale = Vector2(s, s)
	_col.size = Vector2(size.x / s, h)
	_col.position = Vector2(0, (size.y - h * s) / 2.0).round()


## "GADGET ODDS after a HARD job: COMMON 40% · UNCOMMON 40% · RARE 20%", in rarity colours.
static func odds_text(run: RunState) -> String:
	var odds := run.balance.gadget_odds(run.shop_luck)
	var total := 0
	for r: String in odds:
		total += int(odds[r])
	var parts: Array[String] = []
	for r: String in odds:
		var pct := roundi(100.0 * int(odds[r]) / maxf(total, 1.0))
		parts.append("[color=#%s]%s %d%%[/color]" % [CgiTheme.rarity_colors(r)[0].to_html(false), r.to_upper(), pct])
	var lvl := run.shop_luck
	var why := "[color=#%s]after a %s job[/color]" % [DifficultyPips.color_of(lvl).to_html(false), JobDef.difficulty_name(lvl)]
	return "[center][color=#b8c8e8]GADGET ODDS %s:[/color]  %s[/center]" % [why, "  ·  ".join(parts)]
