extends Gadget
## Hoarder's Drawer: +N mult for every M parts placed.


func on_score_final(ctx: ScoreContext) -> void:
	var per := int(param("parts_per_step", 3))
	var steps := ctx.part_count / per if per > 0 else 0
	if steps > 0:
		ctx.add_mult(steps * float(param("mult_per_step", 1.0)))
