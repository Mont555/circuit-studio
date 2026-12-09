extends Gadget
## Logic Probe: +N mult if every placed part is a logic gate.


func on_score_final(ctx: ScoreContext) -> void:
	if ctx.scored_parts.is_empty():
		return
	for part: PlacedPart in ctx.scored_parts:
		if part.def.category != "logic":
			return
	ctx.add_mult(float(param("mult", 3.0)))