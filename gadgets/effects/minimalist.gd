extends Gadget
## Minimalist: xN mult if M or fewer parts are placed.


func on_score_final(ctx: ScoreContext) -> void:
	if ctx.part_count <= int(param("max_parts", 4)):
		ctx.mul_mult(float(param("xmult", 3.0)))
