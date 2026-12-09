extends Gadget
## Grandpa's Resistor Tin: one part type (params.part) costs nothing to place.


func modify_part_cost(part_def: PartDef, cost: int) -> int:
	return 0 if part_def.id == str(param("part", "resistor")) else cost