class_name CgiFx
extends RefCounted
## Presentation-only effects in the 90s CGI style: metallic title lettering,
## springy candy buttons with a specular sweep, slide-in panels, the big
## PASS/FAIL banner, camera shake and type-on read-outs. Never touches game state.

enum Metal { GOLD, CHROME, RUBY, PEARL }

const METAL_SHADER := preload("res://ui/metal_text.gdshader")
const SHINE_SHADER := preload("res://ui/button_shine.gdshader")
const HOVER_SCALE := 1.06
const PRESS_SCALE := 0.92
const POP_SCALE := 1.18
## Fraction of the cap height the glyph face spans (both bundled display fonts).
const CAP_RATIO := 0.72
## Seconds between glints on metallic text.
const GLINT_PERIOD := 4.0


# --- Text ---------------------------------------------------------------------------

## Gives a Label or RichTextLabel a metallic face. Text drawn in pure white gets
## the metal (font_color / default_color is forced to white); outlines, shadows and
## [color]-tagged text keep their own colours. Wrapped text gets it per line.
## A RichTextLabel needs a stylebox that draws nothing white (e.g. StyleBoxEmpty).
static func metal_text(l: Control, metal: Metal, glint: bool = true, glint_offset: float = 0.0) -> void:
	var m := ShaderMaterial.new()
	m.shader = METAL_SHADER
	m.set_shader_parameter("style", int(metal))
	m.set_shader_parameter("glint", 1.0 if glint else 0.0)
	m.set_shader_parameter("glint_offset", glint_offset)
	m.set_shader_parameter("glint_period", GLINT_PERIOD)
	l.material = m
	var rich := l is RichTextLabel
	l.add_theme_color_override("default_color" if rich else "font_color", Color.WHITE)
	var fit := func() -> void:
		var font := l.get_theme_font("normal_font" if rich else "font")
		var fs := l.get_theme_font_size("normal_font_size" if rich else "font_size")
		var top := 0.0
		var line_h := font.get_height(fs)
		if rich:
			var sb := l.get_theme_stylebox("normal")
			top = sb.get_margin(SIDE_TOP) if sb != null else 0.0
			line_h += l.get_theme_constant("line_separation")
		else:
			line_h += l.get_theme_constant("line_spacing")
			if (l as Label).vertical_alignment == VERTICAL_ALIGNMENT_CENTER and (l as Label).get_line_count() <= 1:
				top = (l.size.y - font.get_height(fs)) / 2.0
		var cap := fs * CAP_RATIO
		m.set_shader_parameter("top_y", top + font.get_ascent(fs) - cap)
		m.set_shader_parameter("height", cap)
		m.set_shader_parameter("line_height", line_h)
		m.set_shader_parameter("width", l.size.x)
	l.resized.connect(fit)
	l.tree_entered.connect(fit)
	fit.call()


## A new Label with metallic lettering, a dark outline and a drop shadow.
static func metal_label(parent: Control, text: String, font: Font, size: int, metal: Metal,
		outline: Color, outline_size: int, glint: bool = true) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", outline)
	l.add_theme_constant_override("outline_size", outline_size)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 2)
	parent.add_child(l)
	metal_text(l, metal, glint)
	return l


## Card deal: fades in from 80% scale with a springy overshoot. Safe inside
## containers (only scale and modulate are animated, never position).
static func pop_in(c: Control, delay: float = 0.0) -> void:
	c.modulate.a = 0.0
	c.scale = Vector2(0.8, 0.8)
	var tw := c.create_tween().set_parallel()
	tw.tween_callback(func() -> void: c.pivot_offset = c.size / 2.0).set_delay(delay)
	tw.tween_property(c, "modulate:a", 1.0, 0.18).set_delay(delay)
	tw.tween_property(c, "scale", Vector2.ONE, 0.4).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Panel opening show (shop, job board): the backdrop fades in through `set_dim`
## (0..1), the metal sign pops and glints, then every item spawns in at once with
## one pop sound.
static func open_show(panel: Control, header: Control, items: Array[Control], set_dim: Callable) -> void:
	set_dim.call(0.0)
	panel.create_tween().tween_method(set_dim, 0.0, 1.0, 0.22)
	pop_in(header, 0.0)
	glint_soon(header, 0.3)
	for c: Control in items:
		pop_in(c, 0.12)
	panel.get_tree().create_timer(0.12).timeout.connect(func() -> void:
		if panel.visible:
			CgiSfx.play(panel, "pop"))


## Sets the metal of a label already set up by metal_text().
static func set_metal(l: Control, metal: Metal) -> void:
	(l.material as ShaderMaterial).set_shader_parameter("style", int(metal))


## Fires the label's glint `delay` seconds from now (the shader sweeps on TIME).
static func glint_soon(l: Control, delay: float = 0.0) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	(l.material as ShaderMaterial).set_shader_parameter("glint_offset", GLINT_PERIOD - fmod(now + delay, GLINT_PERIOD))


## Reveals rich text left to right like a terminal print-out.
static func type_on(r: RichTextLabel, chars_per_sec: float = 220.0) -> void:
	_kill(r, "_fx_type")
	var n := maxi(r.get_total_character_count(), 1)
	r.visible_ratio = 0.0
	var tw := r.create_tween()
	tw.tween_property(r, "visible_ratio", 1.0, clampf(n / chars_per_sec, 0.2, 1.2))
	r.set_meta("_fx_type", tw)


## Cancels type_on() and shows all the text.
static func stop_type_on(r: RichTextLabel) -> void:
	_kill(r, "_fx_type")
	r.visible_ratio = 1.0


## Text swap flourish: fades and slides the control in from the left.
static func swoosh_in(c: Control, from_x: float = -10.0) -> void:
	_kill(c, "_fx_swoosh")
	var home: Vector2 = c.get_meta("_fx_home", c.position)
	c.set_meta("_fx_home", home)
	c.position = home + Vector2(from_x, 0)
	c.modulate.a = 0.0
	var tw := c.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "position", home, 0.3)
	tw.tween_property(c, "modulate:a", 1.0, 0.2)
	c.set_meta("_fx_swoosh", tw)


# --- Buttons ------------------------------------------------------------------------

## Springy hover/press scaling plus a specular glint across the button on hover.
## Call after the button's own children are added (the glint draws over them).
static func juice_button(b: Button, radius: float = 6.0) -> void:
	var shine := ColorRect.new()
	shine.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shine.set_anchors_preset(Control.PRESET_FULL_RECT)
	var m := ShaderMaterial.new()
	m.shader = SHINE_SHADER
	m.set_shader_parameter("radius", radius)
	shine.material = m
	b.add_child(shine)
	b.set_meta("_fx_shine", m)
	var fit := func() -> void:
		b.pivot_offset = b.size / 2.0
		m.set_shader_parameter("rect_size", b.size)
	b.resized.connect(fit)
	fit.call()
	b.mouse_entered.connect(func() -> void:
		if b.disabled:
			return
		b.z_index = 1
		_scale_to(b, HOVER_SCALE, 0.18)
		sweep(b))
	b.mouse_exited.connect(func() -> void:
		b.z_index = 0
		_scale_to(b, 1.0, 0.2))
	b.button_down.connect(func() -> void: _scale_to(b, PRESS_SCALE, 0.06))
	b.button_up.connect(func() -> void: _scale_to(b, HOVER_SCALE if b.is_hovered() else 1.0, 0.3))


## Runs the glint across a juiced button once.
static func sweep(b: Button, duration: float = 0.45) -> void:
	if not b.has_meta("_fx_shine"):
		return
	var m: ShaderMaterial = b.get_meta("_fx_shine")
	_kill(b, "_fx_sweep")
	var tw := b.create_tween()
	tw.tween_method(func(v: float) -> void: m.set_shader_parameter("progress", v), 0.0, 1.0, duration)
	b.set_meta("_fx_sweep", tw)


## Repeats the glint every `period` seconds while the button is enabled (e.g. TEST).
static func idle_shine(b: Button, period: float = 3.0) -> void:
	var tw := b.create_tween().set_loops()
	tw.tween_interval(period)
	tw.tween_callback(func() -> void:
		if not b.disabled and not b.is_hovered():
			sweep(b, 0.6))


## Quick elastic pop (e.g. a tool becoming selected from the keyboard).
static func pop_button(b: Button) -> void:
	b.scale = Vector2(POP_SCALE, POP_SCALE)
	_scale_to(b, HOVER_SCALE if b.is_hovered() else 1.0, 0.45, Tween.TRANS_ELASTIC)


static func _scale_to(b: Control, s: float, duration: float, trans: Tween.TransitionType = Tween.TRANS_BACK) -> void:
	if not b.is_inside_tree():
		b.scale = Vector2(s, s)
		return
	_kill(b, "_fx_scale")
	var tw := b.create_tween().set_trans(trans).set_ease(Tween.EASE_OUT)
	tw.tween_property(b, "scale", Vector2(s, s), duration)
	b.set_meta("_fx_scale", tw)


# --- Drawing ------------------------------------------------------------------------

## A marquee light bulb: soft glow, glass bulb lit by `on` (0..1), specular dot.
static func draw_bulb(ci: CanvasItem, p: Vector2, col: Color, on: float, radius: float = 1.7) -> void:
	var k := radius / 1.7
	ci.draw_circle(p, 3.4 * k, Color(col, 0.3 * on * on), true, -1.0, true)
	ci.draw_circle(p, radius, Color("2a2010").lerp(col, clampf(on, 0.0, 1.0)), true, -1.0, true)
	ci.draw_circle(p - Vector2(0.5, 0.5) * k, 0.6 * k, Color(1, 1, 1, 0.85 * on), true, -1.0, true)


# --- Screen -------------------------------------------------------------------------

## Slides a free-positioned control in from `offset` after `delay` seconds.
static func slide_in(c: Control, offset: Vector2, delay: float, duration: float = 0.55) -> void:
	var home := c.position
	c.position = home + offset
	var tw := c.create_tween()
	tw.tween_interval(delay)
	tw.tween_property(c, "position", home, duration).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Big metallic word that slams in over `center`, hangs, then lifts away.
static func banner(l: Label, text: String, metal: Metal, center: Vector2) -> void:
	_kill(l, "_fx_banner")
	l.text = text
	set_metal(l, metal)
	l.reset_size()
	l.position = center - l.size / 2.0
	l.pivot_offset = l.size / 2.0
	l.scale = Vector2(2.6, 2.6)
	l.modulate.a = 0.0
	l.visible = true
	glint_soon(l, 0.3)
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(l, "modulate:a", 1.0, 0.12)
	tw.tween_interval(0.9)
	tw.tween_property(l, "scale", Vector2(1.3, 1.3), 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.3)
	tw.tween_callback(l.hide)
	l.set_meta("_fx_banner", tw)


## Short decaying shake of a camera's offset (fixed pattern, no RNG).
static func shake(cam: Camera2D, strength: float = 4.0) -> void:
	_kill(cam, "_fx_shake")
	var tw := cam.create_tween()
	for k: Vector2 in [Vector2(1, 0.3), Vector2(-0.8, -0.5), Vector2(0.6, 0.6), Vector2(-0.4, -0.2), Vector2(0.2, 0.1)]:
		tw.tween_property(cam, "offset", k * strength / cam.zoom.x, 0.045)
	tw.tween_property(cam, "offset", Vector2.ZERO, 0.06)
	cam.set_meta("_fx_shake", tw)


static func _kill(o: Object, key: String) -> void:
	if not o.has_meta(key):
		return
	var tw: Tween = o.get_meta(key)
	if tw != null and tw.is_valid():
		tw.kill()
