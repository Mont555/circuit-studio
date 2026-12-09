class_name TestPips
extends Control
## Tests left on the job card: one marquee bulb per test, lit while unused.
## A test being used blows its bulb with a quick flash.

const SPACING := 11.0
const RADIUS := 3.0
const LIT := Color("ff4a3a")

var total: int = 3
var left: int = 3
var _flash := 0.0  # 1 -> 0 after a test is used
var _flash_index := -1


func _init() -> void:
	custom_minimum_size = Vector2(SPACING * 3.0, 12.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_counts(p_left: int, p_total: int) -> void:
	if p_left < left and p_total == total:
		_flash_index = p_left
		_flash = 1.0
	left = p_left
	total = p_total
	custom_minimum_size = Vector2(SPACING * total, 12.0)
	queue_redraw()


func _process(delta: float) -> void:
	if _flash > 0.0:
		_flash = maxf(_flash - delta * 2.5, 0.0)
		queue_redraw()


func _draw() -> void:
	var y := size.y / 2.0
	for i in total:
		var p := Vector2(size.x - SPACING * (total - i) + SPACING / 2.0, y)
		var on := 1.0 if i < left else 0.08
		if i == _flash_index and _flash > 0.0:
			on = maxf(on, _flash)
			draw_circle(p, RADIUS * (1.0 + 2.0 * (1.0 - _flash)), Color(1, 0.9, 0.6, 0.5 * _flash), true, -1.0, true)
		CgiFx.draw_bulb(self, p, LIT, on, RADIUS)
