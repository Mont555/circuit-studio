class_name JobEconomy
extends RefCounted
## Money rules at the end of a job (GDD "Economy and money"). Pure functions;
## every number comes from BalanceDef / JobDef.
## A breakdown is an Array of lines {"id": String, "label": String, "amount": int}.


## Lines paid when a job is completed with `score`. `money` is what the player
## holds before these lines (interest is worked out on money after the others).
static func payout_breakdown(job: JobDef, balance: BalanceDef, score: int, tests_left: int, money: int,
		gadgets: Array = [], free_flash: int = -1) -> Array[Dictionary]:
	var lines: Array[Dictionary] = []
	var bonus := job.get_difficulty_bonus(balance)
	lines.append(_line("payout", "Job payout", job.get_payout(balance) - bonus))
	if bonus > 0:
		lines.append(_line("difficulty", "Difficulty: %s" % JobDef.difficulty_name(job.get_difficulty(balance)), bonus))
	var over := overscore_bonus(score, job.get_target_score(balance), balance)
	if over > 0:
		lines.append(_line("overscore", "Overscore", over))
	var unused := maxi(tests_left, 0) * balance.unused_test_bonus
	if unused > 0:
		lines.append(_line("unused_tests", "Unused tests x%d" % tests_left, unused))
	# Embedded: flash the program left free (-1 = no chip on the job).
	var flash := flash_bonus(free_flash, balance)
	if flash > 0:
		lines.append(_line("free_flash", "Free flash %d B" % free_flash, flash))
	_add_gadget_money(lines, gadgets, true)
	_add_interest(lines, balance, money + total(lines))
	return lines


## Lines paid when a job is failed: interest only (no payout).
# TODO(design): GDD grants interest "at the end of a job"; we also pay it on failure.
static func failure_breakdown(balance: BalanceDef, money: int, gadgets: Array = []) -> Array[Dictionary]:
	var lines: Array[Dictionary] = []
	_add_gadget_money(lines, gadgets, false)
	_add_interest(lines, balance, money + total(lines))
	return lines


## +$1 per full `overscore_step` (25%) the score beats the target, capped.
static func overscore_bonus(score: int, target: int, balance: BalanceDef) -> int:
	if target <= 0 or score <= target or balance.overscore_step <= 0.0:
		return 0
	var steps := floori((float(score) / target - 1.0) / balance.overscore_step + 0.000001)
	return clampi(steps, 0, balance.overscore_max)


## +$1 per `interest_per` dollars held, capped.
# TODO(design): interest is worked out on money after the job's payout.
static func interest(money: int, balance: BalanceDef) -> int:
	if balance.interest_per <= 0 or money <= 0:
		return 0
	return mini(money / balance.interest_per, balance.interest_max)


static func total(lines: Array[Dictionary]) -> int:
	var sum := 0
	for l: Dictionary in lines:
		sum += int(l["amount"])
	return sum


## One line per Gadget that pays money at the end of a job (e.g. Bench Supply).
static func _add_gadget_money(lines: Array[Dictionary], gadgets: Array, completed: bool) -> void:
	for g: Gadget in gadgets:
		var amount := g.job_end_money(completed)
		if amount != 0:
			lines.append(_line("gadget:%s" % g.get_id(), g.def.display_name if g.def != null else g.get_id(), amount))


static func _add_interest(lines: Array[Dictionary], balance: BalanceDef, money: int) -> void:
	var i := interest(money, balance)
	if i > 0:
		lines.append(_line("interest", "Interest", i))


static func _line(id: String, label: String, amount: int) -> Dictionary:
	return {"id": id, "label": label, "amount": amount}


## balance.embedded_flash_bonus per balance.embedded_flash_bonus_bytes left free.
static func flash_bonus(free_flash: int, balance: BalanceDef) -> int:
	if free_flash <= 0 or balance.embedded_flash_bonus_bytes <= 0:
		return 0
	return free_flash / balance.embedded_flash_bonus_bytes * balance.embedded_flash_bonus
