class_name JobSession
extends RefCounted
## One job from accept to result (GDD "One job, step by step"): pay the fee,
## design (parts cost money while on the canvas), up to `tests_per_job` TESTs,
## then COMPLETE (payout) or FAILED. Headless; the Workbench draws it.
##
## Part money: a placed part's price is pending until a TEST, when it is charged
## and the part counts as paid. Removing a part before that refunds it for free
## (it simply stops being pending).
# TODO(design): parts removed after a test are not refunded (the Recycler Gadget will).

enum State { IDLE, DESIGN, COMPLETE, FAILED }

var balance: BalanceDef
var editor := SchematicEditor.new()
var job: JobDef
var money: int = 0
var state: State = State.IDLE
var best_score: int = 0
## The run's Gadget rack, left to right (RunState keeps it in step).
var gadgets: Array = []
## Tests that used up a try (Rewire makes a test free).
var tests_spent: int = 0
## Rewire consumable: the next test doesn't use up a try.
var rewire_armed := false
## Lab Coupon enhancements for the run (part id -> extra chips); RunState owns it.
var part_bonus: Dictionary = {}
## Money lines paid at the end of the job (see JobEconomy), empty until then.
var last_payout: Array[Dictionary] = []
var _paid_part_ids: Dictionary = {}  # part id -> true


func _init(p_balance: BalanceDef = null, p_money: int = -1) -> void:
	balance = p_balance if p_balance != null else load(Scorer.DEFAULT_BALANCE_PATH) as BalanceDef
	money = p_money if p_money >= 0 else balance.start_money
	editor.changed.connect(_forget_removed_parts)


func can_afford_fee(p_job: JobDef) -> bool:
	return money >= p_job.get_fee(balance)


## Pays the fee and opens the job. Returns false (and changes nothing) if broke.
func start(p_job: JobDef) -> bool:
	if not can_afford_fee(p_job):
		return false
	money -= p_job.get_fee(balance)
	job = p_job
	editor.load_job(job)
	state = State.DESIGN
	best_score = 0
	tests_spent = 0
	rewire_armed = false

	last_payout.clear()
	_paid_part_ids.clear()
	return true


## A part's price after Gadgets (e.g. Grandpa's Resistor Tin).
func part_cost(def: PartDef) -> int:
	var cost := def.price
	for g: Gadget in gadgets:
		cost = g.modify_part_cost(def, cost)
	return maxi(cost, 0)


## Price of placed parts not yet charged.
func pending_cost() -> int:
	var cost := 0
	for part: PlacedPart in editor.schematic.parts:
		if not part.fixed and not _paid_part_ids.has(part.id):
			cost += part_cost(part.def)
	return cost


## Money as the player sees it: parts on the canvas are already spent.
func display_money() -> int:
	return money - pending_cost()


func can_afford_parts() -> bool:
	return display_money() >= 0


func tests_left() -> int:
	return maxi(balance.tests_per_job - tests_spent, 0)


## Placed (scored) parts on the canvas.
func placed_count() -> int:
	return editor.schematic.scored_parts().size()


## Max placed parts for this job (boss modifier), or -1 for no limit.
func part_limit() -> int:
	if job != null and job.modifier == "penny_pincher":
		return balance.penny_pincher_max_parts
	return -1


func over_part_limit() -> bool:
	var limit := part_limit()
	return limit >= 0 and placed_count() > limit


## The Datasheet hint: the reference build as "1x XOR, 1x AND".
func hint_text() -> String:
	if job == null or job.reference_parts.is_empty():
		return "No datasheet for this job."
	var counts: Dictionary = {}
	var order: Array[String] = []
	for id: String in job.reference_parts:
		if not counts.has(id):
			order.append(id)
		counts[id] = int(counts.get(id, 0)) + 1
	var bits: Array[String] = []
	for id: String in order:
		bits.append("%dx %s" % [counts[id], id.to_upper()])
	return "Reference build: " + ", ".join(bits)


func target() -> int:
	return job.get_target_score(balance) if job != null else 0


func can_test() -> bool:
	return (state == State.DESIGN and tests_left() > 0 and editor.can_test() and can_afford_parts()
			and not over_part_limit())


## Runs a TEST: charges pending parts, scores, and ends the job on a target hit
## or when the last test is used. Returns null if a test isn't allowed now.
func test() -> ScoreContext:
	if not can_test():
		return null
	money -= pending_cost()
	for part: PlacedPart in editor.schematic.parts:
		if not part.fixed:
			_paid_part_ids[part.id] = true
	var ctx := editor.run_test(gadgets, balance, part_bonus)
	if rewire_armed:
		rewire_armed = false
	else:
		tests_spent += 1
	best_score = maxi(best_score, ctx.score)
	if ctx.passed and ctx.score >= target():
		last_payout = JobEconomy.payout_breakdown(job, balance, ctx.score, tests_left(), money, gadgets)
		money += JobEconomy.total(last_payout)
		state = State.COMPLETE
	elif tests_left() == 0:
		last_payout = JobEconomy.failure_breakdown(balance, money, gadgets)
		money += JobEconomy.total(last_payout)
		state = State.FAILED
	return ctx


func is_over() -> bool:
	return state == State.COMPLETE or state == State.FAILED


## A paid part that leaves the canvas loses its paid status: undo can rewind the
## schematic's id counter, and a new part must not inherit a paid id.
# TODO(design): so a paid part brought back by undo/redo is charged again.
func _forget_removed_parts() -> void:
	for id: int in _paid_part_ids.keys():
		if editor.schematic.get_part(id) == null:
			_paid_part_ids.erase(id)
