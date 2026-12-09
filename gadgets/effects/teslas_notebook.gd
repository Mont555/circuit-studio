extends Gadget
## Tesla's Notebook: retrigger the Gadget to its left.


func retrigger_count(target_index: int, my_index: int) -> int:
	return int(param("retriggers", 1)) if target_index == my_index - 1 else 0
