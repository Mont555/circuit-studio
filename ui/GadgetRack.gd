class_name GadgetRack
extends Panel
## The shelf above the canvas: Gadget sockets (drag a Gadget to reorder; they
## trigger left to right) and consumable slots (click to use). Presentation only:
## the Workbench hands it the run's lists and applies the signals to RunState.

signal moved(from: int, to: int)
signal consumable_pressed(index: int)

const GADGET_W := 56.0
const CONSUMABLE_W := 46.0
const SLOT_H := 22.0

var _gadget_row: HBoxContainer
var _consumable_row: HBoxContainer
var _cards: Array[Control] = []


func _ready() -> void:
	var row := HBoxContainer.new()
	row.position = Vector2(5, 4)
	row.add_theme_constant_override("separation", 3)
	add_child(row)
	_gadget_row = HBoxContainer.new()
	_gadget_row.add_theme_constant_override("separation", 3)
	row.add_child(_gadget_row)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(8, 0)
	row.add_child(gap)
	_consumable_row = HBoxContainer.new()
	_consumable_row.add_theme_constant_override("separation", 3)
	row.add_child(_consumable_row)


## Rebuilds the sockets. `usable[i]` says whether consumable i can be used now;
## `draggable` allows reordering (not while a test is being tallied).
func show_items(gadgets: Array[Gadget], gadget_slots: int, consumables: Array[ConsumableDef],
		consumable_slots: int, usable: Array[bool], draggable: bool) -> void:
	for c: Node in _gadget_row.get_children() + _consumable_row.get_children():
		c.queue_free()
	_cards.clear()
	for i in gadget_slots:
		if i < gadgets.size():
			var card := _GadgetCard.new()
			card.rack = self
			card.index = i
			card.draggable = draggable
			card.gadget_id = gadgets[i].get_id()
			_dress_gadget(card, gadgets[i].def)
			_gadget_row.add_child(card)
			_cards.append(card)
		else:
			_gadget_row.add_child(_empty_socket(GADGET_W, "GADGET"))
	for i in consumable_slots:
		if i < consumables.size():
			var b := Button.new()
			b.focus_mode = Control.FOCUS_NONE
			b.custom_minimum_size = Vector2(CONSUMABLE_W, SLOT_H)
			b.text = consumables[i].display_name.to_upper()
			b.add_theme_font_size_override("font_size", 6)
			b.tooltip_text = "%s\n%s\nClick to use it now (it's used up)." % [consumables[i].display_name, consumables[i].description]
			b.disabled = i >= usable.size() or not usable[i]
			CgiTheme.apply_candy(b, Color("ffb34a"), Color("a0400a"))
			b.pressed.connect(func() -> void: consumable_pressed.emit(i))
			_consumable_row.add_child(b)
			CgiFx.juice_button(b)
		else:
			_consumable_row.add_child(_empty_socket(CONSUMABLE_W, "ITEM"))


## Flash a Gadget when it triggers in the tally.
func pulse(gadget_id: String) -> void:
	for card: Control in _cards:
		if is_instance_valid(card) and (card as _GadgetCard).gadget_id == gadget_id:
			card.pivot_offset = card.size / 2.0
			card.scale = Vector2(1.18, 1.18)
			card.modulate = Color(1.6, 1.6, 1.6)
			var tw := card.create_tween().set_parallel()
			tw.tween_property(card, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.tween_property(card, "modulate", Color.WHITE, 0.35)


func _dress_gadget(card: Button, def: GadgetDef) -> void:
	card.focus_mode = Control.FOCUS_NONE
	card.custom_minimum_size = Vector2(GADGET_W, SLOT_H)
	card.text = def.display_name
	card.clip_text = true
	card.add_theme_font_size_override("font_size", 6)
	card.tooltip_text = "%s  (%s)\n%s" % [def.display_name, def.rarity, def.description]
	var c := CgiTheme.rarity_colors(def.rarity)
	CgiTheme.apply_candy(card, c[0], c[1])


func _empty_socket(w: float, caption: String) -> Control:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(w, SLOT_H)
	p.add_theme_stylebox_override("panel", CgiTheme.inset_box(Vector4(2, 2, 2, 2)))
	var l := Label.new()
	l.text = caption
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 6)
	l.add_theme_color_override("font_color", Color(0.55, 0.8, 1.0, 0.35))
	p.add_child(l)
	return p


func _on_dropped(from: int, to: int) -> void:
	if from != to:
		moved.emit(from, to)


## A Gadget in the rack; drag it onto another socket to swap order.
class _GadgetCard:
	extends Button

	var rack: GadgetRack
	var index: int = 0
	var gadget_id: String = ""
	var draggable := true

	func _get_drag_data(_at_position: Vector2) -> Variant:
		if not draggable:
			return null
		var preview := Button.new()
		preview.text = text
		preview.size = size
		preview.add_theme_font_size_override("font_size", 6)
		preview.modulate = Color(1, 1, 1, 0.8)
		for s: String in ["normal"]:
			preview.add_theme_stylebox_override(s, get_theme_stylebox(s))
		set_drag_preview(preview)
		return {"rack_index": index}

	func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
		return draggable and data is Dictionary and (data as Dictionary).has("rack_index")

	func _drop_data(_at_position: Vector2, data: Variant) -> void:
		rack._on_dropped(int((data as Dictionary)["rack_index"]), index)
