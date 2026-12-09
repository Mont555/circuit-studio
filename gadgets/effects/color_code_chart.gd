extends Gadget
## Colour Code Chart: +N mult for each different resistor value in the circuit.


func on_score_final(ctx: ScoreContext) -> void:
	var values: Dictionary = {}
	for part: PlacedPart in ctx.scored_parts:
		if part.def.sim_type == "resistor":
			values[part.value] = true
	if not values.is_empty():
		ctx.add_mult(float(param("mult_per_value", 2.0)) * values.size())