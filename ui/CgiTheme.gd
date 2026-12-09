class_name CgiTheme
extends RefCounted
## Early-90s CD-ROM UI theme, generated in code: bevelled gunmetal panels, glossy
## "candy" buttons, dark glass insets. Images are tiny 9-patches built once.

const PANEL_TOP := Color("67738f")
const PANEL_BOTTOM := Color("262c40")
const TEXT := Color("e6f3ff")
## Phosphor cyan of the dark-glass read-outs.
const LCD := Color("8ff4ff")
const LCD_GLOW := Color(0.2, 0.9, 1.0, 0.25)

static var _theme: Theme


static func get_theme() -> Theme:
	if _theme == null:
		_theme = _build()
	return _theme


## Glossy red TEST button styles.
static func apply_test_button(b: Button) -> void:
	b.add_theme_stylebox_override("normal", _button_box(Color("ff5a4a"), Color("9a0c18")))
	b.add_theme_stylebox_override("hover", _button_box(Color("ff8070"), Color("b81a24")))
	b.add_theme_stylebox_override("pressed", _button_box(Color("c0202a"), Color("ff6a5a"), 0.15))
	b.add_theme_stylebox_override("disabled", _button_box(Color("8a6a6e"), Color("4a3236"), 0.15))
	b.add_theme_font_override("font", CgiFonts.display(900))
	b.add_theme_font_size_override("font_size", 16)
	b.add_theme_constant_override("outline_size", 4)
	b.add_theme_color_override("font_outline_color", Color("4a0008"))


## Candy button styles in any colour pair (e.g. Gadget rarity cards).
static func apply_candy(b: Button, top: Color, bottom: Color) -> void:
	b.add_theme_stylebox_override("normal", _button_box(top, bottom))
	b.add_theme_stylebox_override("hover", _button_box(top.lightened(0.25), bottom.lightened(0.15)))
	b.add_theme_stylebox_override("pressed", _button_box(bottom, top, 0.15))
	b.add_theme_stylebox_override("disabled", _button_box(top.darkened(0.45), bottom.darkened(0.45), 0.12))


## Gadget rarity colours (top, bottom of the candy gradient).
static func rarity_colors(rarity: String) -> Array[Color]:
	match rarity:
		"uncommon":
			return [Color("6ee68a"), Color("10703a")]
		"rare":
			return [Color("d48cff"), Color("5a1690")]
	return [Color("54b8e6"), Color("173f86")]


static func _build() -> Theme:
	var t := Theme.new()
	t.default_font = CgiFonts.ui()
	t.default_font_size = 10

	var panel := _panel_box()
	t.set_stylebox("panel", "Panel", panel)
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "PopupMenu", panel)
	t.set_stylebox("panel", "TooltipPanel", panel)

	var normal := _button_box(Color("54b8e6"), Color("173f86"))
	var hover := _button_box(Color("86d6f6"), Color("2560a8"))
	var gold := _button_box(Color("ffe07a"), Color("b06a08"))
	var gold_hover := _button_box(Color("fff0a8"), Color("c88010"))
	var disabled := _button_box(Color("7d8390"), Color("3c414c"), 0.12)
	for type: String in ["Button", "OptionButton"]:
		t.set_stylebox("normal", type, normal)
		t.set_stylebox("hover", type, hover)
		t.set_stylebox("pressed", type, gold)
		t.set_stylebox("hover_pressed", type, gold_hover)
		t.set_stylebox("disabled", type, disabled)
		t.set_stylebox("focus", type, StyleBoxEmpty.new())
		t.set_font("font", type, CgiFonts.ui(800))
		t.set_color("font_color", type, Color.WHITE)
		t.set_color("font_hover_color", type, Color.WHITE)
		t.set_color("font_pressed_color", type, Color.WHITE)
		t.set_color("font_hover_pressed_color", type, Color.WHITE)
		t.set_color("font_disabled_color", type, Color("b8bcc6"))
		t.set_color("font_outline_color", type, Color("08142a"))
		t.set_constant("outline_size", type, 2)

	t.set_stylebox("hover", "PopupMenu", hover)
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)

	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.7))
	t.set_constant("shadow_offset_x", "Label", 1)
	t.set_constant("shadow_offset_y", "Label", 1)
	t.set_color("font_color", "TooltipLabel", TEXT)

	# Dark-glass LCD read-outs: monospace phosphor text with a faint glow.
	var inset := _inset_box()
	t.set_stylebox("normal", "RichTextLabel", inset)
	t.set_color("default_color", "RichTextLabel", LCD)
	t.set_font("normal_font", "RichTextLabel", CgiFonts.mono())
	t.set_font("mono_font", "RichTextLabel", CgiFonts.mono())
	t.set_font("bold_font", "RichTextLabel", CgiFonts.ui(800))
	t.set_font_size("normal_font_size", "RichTextLabel", 11)
	t.set_font_size("mono_font_size", "RichTextLabel", 11)
	t.set_font_size("bold_font_size", "RichTextLabel", 10)
	t.set_color("font_shadow_color", "RichTextLabel", LCD_GLOW)
	t.set_constant("shadow_offset_x", "RichTextLabel", 0)
	t.set_constant("shadow_offset_y", "RichTextLabel", 0)
	t.set_constant("shadow_outline_size", "RichTextLabel", 3)
	return t


## Bevelled gunmetal plate.
static func _panel_box() -> StyleBoxTexture:
	var tex := _render_box(24, 32, 3.0, PANEL_TOP, PANEL_BOTTOM, Color("0a0d16"), 0.0, 0.55, false)
	return _nine(tex, 6, Vector4(4, 3, 4, 3))


## Candy button: vertical gradient, bevel and a glossy highlight on the top half.
static func _button_box(top: Color, bottom: Color, gloss: float = 0.5) -> StyleBoxTexture:
	var tex := _render_box(28, 28, 6.0, top, bottom, Color("0a1a30"), gloss, 0.45, false)
	return _nine(tex, 9, Vector4(5, 3, 5, 4))


## Dark glass inset for read-outs; `content` = left, top, right, bottom padding.
static func inset_box(content: Vector4 = Vector4(6, 5, 6, 5)) -> StyleBoxTexture:
	var tex := _render_box(24, 24, 4.0, Color("061420"), Color("0f2c40"), Color(0, 0, 0, 0.9), 0.0, 0.5, true)
	return _nine(tex, 6, content)


static func _inset_box() -> StyleBoxTexture:
	return inset_box()


static func _nine(tex: Texture2D, margin: int, content: Vector4) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	sb.texture_margin_left = margin
	sb.texture_margin_right = margin
	sb.texture_margin_top = margin
	sb.texture_margin_bottom = margin
	sb.content_margin_left = content.x
	sb.content_margin_top = content.y
	sb.content_margin_right = content.z
	sb.content_margin_bottom = content.w
	return sb


static func _rr_sdf(p: Vector2, half: Vector2, r: float) -> float:
	var q := p.abs() - half + Vector2(r, r)
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - r


## Software-rendered rounded box: gradient fill, lit bevel (top-left light),
## 1 px outline, optional gloss. `inset` flips the bevel to look pressed in.
static func _render_box(w: int, h: int, radius: float, top: Color, bottom: Color, outline: Color,
		gloss: float, bevel: float, inset: bool) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var c := Vector2(w, h) / 2.0
	var half := c - Vector2(0.5, 0.5)
	for y in h:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5) - c
			var d := _rr_sdf(p, half, radius)
			var a := clampf(0.5 - d, 0.0, 1.0)
			if a <= 0.0:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var t := float(y) / float(h - 1)
			var col := top.lerp(bottom, t)
			var edge := clampf(1.0 + d / 3.0, 0.0, 1.0)
			if edge > 0.0:
				var g := Vector2(_rr_sdf(p + Vector2(0.5, 0), half, radius) - _rr_sdf(p - Vector2(0.5, 0), half, radius),
						_rr_sdf(p + Vector2(0, 0.5), half, radius) - _rr_sdf(p - Vector2(0, 0.5), half, radius))
				var n := g.normalized() if g.length() > 0.0001 else Vector2.ZERO
				var lit := -(n.x * 0.6 + n.y * 0.8)
				if inset:
					lit = -lit
				col = col.lerp(Color.WHITE if lit > 0.0 else Color.BLACK, absf(lit) * edge * bevel)
			if gloss > 0.0 and t < 0.48 and d < -2.0:
				col = col.lerp(Color.WHITE, gloss * pow(1.0 - t / 0.48, 0.7) * 0.8)
			col = col.lerp(Color(outline, 1.0), clampf(1.0 + d, 0.0, 1.0) * outline.a)
			col.a = a
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)
