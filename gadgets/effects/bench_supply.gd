extends Gadget
## Bench Supply: +$N at the end of every job.


func job_end_money(_completed: bool) -> int:
	return int(param("money", 3))