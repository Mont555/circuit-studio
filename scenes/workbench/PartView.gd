class_name PartView
extends Node2D
## One part drawn in the CGI style: shaded body (part.gdshader), chrome leads and
## pin studs behind it, printed label on top. Used on the canvas, for ghosts and
## in the parts drawer. Position is the part origin in pixels.

const PART_SHADER := preload("res://scenes/workbench/part.gdshader")
## Extra room around the body for drop shadows and shapes that overhang the pins.
const MARGIN := 0.75
## Hover wobble: rocking speed (rad/s of the sine) and peak angle in radians.
const WOBBLE_SPEED := 18.0
const WOBBLE_ANGLE := 0.06

var part: PlacedPart
## Print the part's name on it (off for the small drawer models).
var show_label: bool = true
var _rect := Rect2()
var _mat: ShaderMaterial
var _leads: _LeadLayer
## Pin letters on the body (the NPN's B, C, E).
var _pin_tags: _PinTagLayer
var _label: _LabelLayer
var _home := Vector2.ZERO
var _wobble := 0.0
## Body centre in local pixels: the wobble pivot.
var _face_px := Vector2.ZERO
var _pop_tween: Tween
## Scale about the part's visual centre (drop-in animation); 1 = at rest.
var pop_scale: float = 1.0:
	set(v):
		pop_scale = v
		_place()


func _init() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = PART_SHADER
	material = _mat
	_leads = _LeadLayer.new()
	_leads.show_behind_parent = true
	add_child(_leads)
	_pin_tags = _PinTagLayer.new()
	add_child(_pin_tags)
	_label = _LabelLayer.new()
	add_child(_label)


## Draws `p` (a schematic part or a free-standing ghost). Call again after edits.
func setup(p: PlacedPart, pixel_position: bool = true) -> void:
	part = p
	var b := p.get_bounds()
	var rel := Vector2(b.position - p.pos)
	var size := Vector2(b.size)
	var m := Vector2(MARGIN, MARGIN)
	_rect = Rect2((rel - m) * PartArt.CELL, (size + m * 2.0) * PartArt.CELL)
	if pixel_position:
		_home = Vector2(p.pos * PartArt.CELL)
		_place()
	var face := rel + size / 2.0
	_face_px = face * PartArt.CELL
	var st := PartArt.style(p.def)
	for key: String in st:
		_mat.set_shader_parameter(key, st[key])
	_mat.set_shader_parameter("rot", p.rotation)
	_mat.set_shader_parameter("mirrored", p.mirrored)
	_mat.set_shader_parameter("face_center", face)
	_mat.set_shader_parameter("face_half_h", maxf(size.y / 2.0, 0.5))
	if p.def.sim_type == "resistor":
		_mat.set_shader_parameter("bands", PartArt.resistor_bands(p.value))
	elif p.def.sim_type == "pot":
		_mat.set_shader_parameter("dial", p.value)
	_leads.leads = PartArt.leads(p)
	_leads.queue_redraw()
	var tags: Array = []
	for tag: Array in PartArt.pin_tags(p.def):
		tags.append([PartArt.xform(tag[0], p.rotation, p.mirrored) * PartArt.CELL, tag[1], tag[2]])
	_pin_tags.tags = tags
	_pin_tags.visible = show_label
	_pin_tags.queue_redraw()
	_label.visible = show_label
	_label.text = PartArt.label_text(p)
	_label.size = PartArt.label_size(p)
	var anchor := PartArt.label_anchor(p.def)
	var at_cell := PartArt.xform(anchor["center"], p.rotation, p.mirrored)
	_label.at = at_cell * PartArt.CELL
	_label.max_width = float(anchor["width"]) * PartArt.CELL
	# A label beside the footprint (an axial part or pot turned upright) runs away
	# from it, so a long value such as "100mH" never lies across the body.
	_label.align = 0
	if at_cell.x < rel.x - 0.01:
		_label.align = -1
	elif at_cell.x > rel.x + size.x + 0.01:
		_label.align = 1
	_label.queue_redraw()
	queue_redraw()


## Display parts: bit i lights the segment / bar on pin i.
func set_segments(mask: int) -> void:
	_mat.set_shader_parameter("segs", mask)


## LED light: 0 dark, 1 full (from the analog solve); burnt = grey and dead.
func set_light(glow: float, burnt: bool) -> void:
	_mat.set_shader_parameter("glow", glow)
	_mat.set_shader_parameter("burnt", burnt)


## Tint (selection, cutter target) and hover wobble.
func set_look(tint: Color, wobble: float) -> void:
	_mat.set_shader_parameter("tint", tint)
	_wobble = wobble
	set_process(wobble > 0.0)
	if wobble <= 0.0:
		_apply_wobble(0.0)


# Godot turns processing on at ready when _process exists: only wobbling parts run it.
func _ready() -> void:
	set_process(_wobble > 0.0)


func _process(_delta: float) -> void:
	_apply_wobble(sin(Time.get_ticks_msec() / 1000.0 * WOBBLE_SPEED) * WOBBLE_ANGLE * _wobble)


## Rocks the body (in the shader) and its printed labels by `angle` radians about
## the body's centre, so the labels move with the part.
func _apply_wobble(angle: float) -> void:
	_mat.set_shader_parameter("wobble_angle", angle)
	for layer: Node2D in [_pin_tags, _label]:
		layer.rotation = angle
		layer.position = _face_px - _face_px.rotated(angle)


## Drops the part onto the board: starts big and transparent ("closer to the
## camera"), then settles with a small overshoot. Call once it is in the tree.
func drop_in(delay: float = 0.0) -> void:
	if _pop_tween != null and _pop_tween.is_valid():
		_pop_tween.kill()
	pop_scale = 1.35
	modulate.a = 0.0
	_pop_tween = create_tween()
	if delay > 0.0:
		_pop_tween.tween_interval(delay)
	_pop_tween.tween_property(self, "pop_scale", 1.0, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_pop_tween.parallel().tween_property(self, "modulate:a", 1.0, 0.12)


## Burn-out (overcurrent on a test), played on a stand-in copy of the part: it
## heats orange and rattles (to POP), jolts as it blows, chars black, then either
## crumbles away (destroyed) or fades off the greyed part beneath (a fixed job
## part). Frees itself at the end.
const BURN_POP := 0.35
const BURN_CHAR := 0.8
const BURN_END := 1.4
const HOT := Color(1.0, 0.42, 0.08)
const CHAR := Color(0.07, 0.05, 0.04)

func burn(destroyed: bool) -> void:
	if _pop_tween != null and _pop_tween.is_valid():
		_pop_tween.kill()
	var t := create_tween()
	_pop_tween = t
	# Heat: glows orange while it rattles harder and harder.
	t.tween_method(func(k: float) -> void:
		_mat.set_shader_parameter("tint", Color(HOT, 0.8 * k))
		_apply_wobble(sin(k * 70.0) * 0.12 * k), 0.0, 1.0, BURN_POP)
	# Blows: a jolt, then chars black.
	t.tween_callback(func() -> void:
		_apply_wobble(0.0)
		pop_scale = 1.18)
	t.tween_property(self, "pop_scale", 1.0, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.parallel().tween_method(func(k: float) -> void:
		_mat.set_shader_parameter("tint", Color(HOT.lerp(CHAR, k), 0.8 + 0.1 * k)), 0.0, 1.0, BURN_CHAR - BURN_POP)
	# Gone: crumbles (shrinks, sinks) and fades; a fixed part just fades off its grey self.
	if destroyed:
		t.tween_property(self, "pop_scale", 0.6, BURN_END - BURN_CHAR).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		t.parallel().tween_property(self, "modulate:a", 0.0, BURN_END - BURN_CHAR).set_ease(Tween.EASE_IN)
	else:
		t.tween_property(self, "modulate:a", 0.0, BURN_END - BURN_CHAR)
	t.tween_callback(queue_free)


## Quick bounce when the part scores during the tally.
func pulse() -> void:
	if _pop_tween != null and _pop_tween.is_valid():
		_pop_tween.kill()
	modulate.a = 1.0
	_pop_tween = create_tween()
	_pop_tween.tween_property(self, "pop_scale", 1.22, 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_pop_tween.tween_property(self, "pop_scale", 1.0, 0.3).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func _place() -> void:
	scale = Vector2(pop_scale, pop_scale)
	position = _home + _rect.get_center() * (1.0 - pop_scale)


## Bounding rect in local pixels, for fitting the view into a button.
func get_rect() -> Rect2:
	return _rect


func _draw() -> void:
	draw_rect(_rect, Color.WHITE)


class _LeadLayer:
	extends Node2D
	var leads: Array = []

	func _draw() -> void:
		for lead: Array in leads:
			PartArt.draw_tube(self, lead, 3.0, PartArt.CHROME, false)
		for lead: Array in leads:
			PartArt.draw_ball(self, lead[0], 2.4, PartArt.CHROME)


class _PinTagLayer:
	extends Node2D
	var tags: Array = []  # [position px, text, font px]

	func _draw() -> void:
		for tag: Array in tags:
			PartArt.draw_label(self, tag[0], tag[1], tag[2])


class _LabelLayer:
	extends Node2D
	var text: String = ""
	var size: int = 7
	var max_width: float = 0.0
	var at := Vector2.ZERO
	var align: int = 0

	func _draw() -> void:
		PartArt.draw_label(self, at, text, size, max_width, Color.WHITE, align)
