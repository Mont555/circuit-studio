class_name FxDroop
extends RichTextEffect
## [droop]...[/droop]: letters slump down unevenly and lose their colour as `sag`
## goes 0 -> 1 (tweened by TallyLog when a test fails).

var bbcode := "droop"
var sag: float = 0.0
const DROP_PX := 5.0
const TILT := 0.35
const GLOOM := Color(0.42, 0.47, 0.62)


func _process_custom_fx(fx: CharFXTransform) -> bool:
	if sag <= 0.0:
		return true
	var i := float(fx.range.x)
	var h := absf(fmod(sin(i * 12.9898) * 43758.5453, 1.0))  # fixed per-letter spread
	var k := sag * (0.35 + 0.65 * h)
	fx.offset += Vector2(0.0, k * DROP_PX)
	fx.transform = fx.transform * Transform2D((h - 0.5) * TILT * sag, Vector2.ZERO)
	fx.color = Color(fx.color.lerp(GLOOM, 0.7 * sag), fx.color.a)
	return true
