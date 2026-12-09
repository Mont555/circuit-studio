extends Gadget
## Grandpa's Resistor Tin: used parts of one type (params.part) go back into the
## hand after a job instead of the discard pile.


func keeps_part(part_def: PartDef) -> bool:
	return part_def.id == str(param("part", "resistor"))
