extends Gadget
## Wire Stripper: +N chips per wire corner.


func on_score_final(ctx: ScoreContext) -> void:
	var corners := 0
	for wire: Wire in ctx.schematic.wires:
		corners += maxi(wire.points.size() - 2, 0)
	if corners > 0:
		ctx.add_chips(corners * float(param("chips_per_corner", 10.0)))