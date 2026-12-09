class_name PartView
extends Node2D
## One part drawn in the CGI style: shaded body (part.gdshader), chrome leads and
## pin studs behind it, printed label on top. Used on the canvas, for ghosts and
## in the parts drawer. Position is the part origin in pixels.

const PART_SHADER := preload("res://scenes/workbench/part.gdshader")
## Extra room around the body for drop shadows and shapes that overhang the pins.
const MARGIN := 0.75

var part: PlacedPart
## Print the part's name on it (off for the small drawer models).
var show_label: bool = true
var _rect := Rect2()
var _mat: ShaderMaterial
var _leads: _LeadLayer
var _label: _LabelLayer
var _home := Vector2.ZERO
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
	var st := PartArt.style(p.def)
	for key: String in st:
		_mat.set_shader_parameter(key, st[key])
	_mat.set_shader_parameter("rot", p.rotation)
	_mat.set_shader_parameter("mirrored", p.mirrored)
	_mat.set_shader_parameter("face_center", face)
	_mat.set_shader_parameter("face_half_h", maxf(size.y / 2.0, 0.5))
	if p.def.sim_type == "resistor":
		_mat.set_shader_parameter("bands", PartArt.resistor_bands(p.value))
	_leads.leads = PartArt.leads(p)
	_leads.queue_redraw()
	_label.visible = show_label
	_label.text = PartArt.label_text(p)
	_label.size = PartArt.label_size(p)
	var anchor := PartArt.label_anchor(p.def)
	_label.at = PartArt.xform(anchor["center"], p.rotation, p.mirrored) * PartArt.CELL
	_label.max_width = float(anchor["width"]) * PartArt.CELL
	_label.queue_redraw()
	queue_redraw()


## LED light: 0 dark, 1 full (from the analog solve); burnt = grey and dead.
func set_light(glow: float, burnt: bool) -> void:
	_mat.set_shader_parameter("glow", glow)
	_mat.set_shader_parameter("burnt", burnt)


## Tint (selection, cutter target) and hover wobble.
func set_look(tint: Color, wobble: float) -> void:
	_mat.set_shader_parameter("tint", tint)
	_mat.set_shader_parameter("wobble", wobble)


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


class _LabelLayer:
	extends Node2D
	var text: String = ""
	var size: int = 7
	var max_width: float = 0.0
	var at := Vector2.ZERO

	func _draw() -> void:
		PartArt.draw_label(self, at, text, size, max_width)
