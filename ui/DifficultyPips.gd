class_name DifficultyPips
extends Control
## A job's difficulty: five glossy pips (filled up to the level, in its colour)
## and its name, e.g. "TRICKY". Presentation only; the level comes from
## JobDef.get_difficulty.

const COLORS: Array[Color] = [Color("5aff7a"), Color("b8f04a"), Color("ffd84a"), Color("ff9a3a"), Color("ff4a4a")]
const PIP_R := 3.5
const PIP_GAP := 9.0

## 1..5.
var level: int = 1:
	set(v):
		level = clampi(v, 1, 5)
		queue_redraw()
## Font size of the name.
var font_size: int = 8


static func name_of(p_level: int) -> String:
	return JobDef.difficulty_name(p_level)


static func color_of(p_level: int) -> Color:
	return COLORS[clampi(p_level, 1, 5) - 1]


func _init() -> void:
	custom_minimum_size = Vector2(5 * PIP_GAP + 60, 12)
	mouse_filter = Control.MOUSE_FILTER_PASS


func _draw() -> void:
	var col := color_of(level)
	var y := size.y / 2.0
	for i in 5:
		var c := Vector2(PIP_R + 1.0 + i * PIP_GAP, y)
		draw_circle(c + Vector2(0.6, 0.9), PIP_R, Color(0, 0, 0, 0.45), true, -1.0, true)
		if i < level:
			draw_circle(c, PIP_R, col.darkened(0.45), true, -1.0, true)
			draw_circle(c - Vector2(0.3, 0.3), PIP_R * 0.78, col, true, -1.0, true)
			draw_circle(c - Vector2(1.1, 1.2), PIP_R * 0.3, Color(1, 1, 1, 0.85), true, -1.0, true)
		else:
			draw_circle(c, PIP_R, Color("1a2040"), true, -1.0, true)
			draw_arc(c, PIP_R - 0.5, 0.0, TAU, 16, Color("4a5a80"), 1.0, true)
	var font := CgiFonts.ui(800)
	var x := 5 * PIP_GAP + 4.0
	var base := y + font.get_ascent(font_size) / 2.0 - 1.0
	draw_string(font, Vector2(x + 0.7, base + 0.9), name_of(level), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0, 0, 0, 0.7))
	draw_string(font, Vector2(x, base), name_of(level), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)
