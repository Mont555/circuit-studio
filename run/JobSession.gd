class_name JobSession
extends RefCounted
## One job from accept to result (GDD "One job, step by step"): pay the fee,
## design, up to `tests_per_job` TESTs, then COMPLETE (payout) or FAILED.
## Headless; the Workbench draws it.
##
## Parts deck (user decision, replaces paying for parts): placed parts are free but
## limited to the part cards in the run's hand (`deck`); RunState replaces the used
## cards after the job. No deck (tests, balance checks) = unlimited parts.

enum State { IDLE, DESIGN, COMPLETE, FAILED }

var balance: BalanceDef
var editor := SchematicEditor.new()
var job: JobDef
var money: int = 0
var state: State = State.IDLE
var best_score: int = 0
## The run's Gadget rack, left to right (RunState keeps it in step).
var gadgets: Array = []
## The run's parts deck; null = unlimited parts.
var deck: PartDeck
## Discards left this job (swap a card in hand for a fresh draw).
var discards_left: int = 0
## Tests that used up a try (Rewire makes a test free).
var tests_spent: int = 0
## Rewire consumable: the next test doesn't use up a try.
var rewire_armed := false
## Lab Coupon enhancements for the run (part id -> extra chips); RunState owns it.
var part_bonus: Dictionary = {}
## Money lines paid at the end of the job (see JobEconomy), empty until then.
var last_payout: Array[Dictionary] = []


func _init(p_balance: BalanceDef = null, p_money: int = -1) -> void:
	balance = p_balance if p_balance != null else load(Scorer.DEFAULT_BALANCE_PATH) as BalanceDef
	money = p_money if p_money >= 0 else balance.start_money
	# A method Callable holds no strong ref, so this is not a reference cycle.
	editor.can_place = Callable(self, "can_place")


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
	discards_left = balance.discards_per_job
	last_payout.clear()
	return true


## Placed copies of a (non-fixed) part type on the canvas.
func placed_of(id: String) -> int:
	var n := 0
	for part: PlacedPart in editor.schematic.parts:
		if not part.fixed and part.def.id == id:
			n += 1
	return n


## Copies of `def` that can still be placed: hand cards minus placed ones.
## -1 = unlimited (labels, or no deck).
func available(def: PartDef) -> int:
	if deck == null or def.is_label():
		return -1
	return deck.hand_count(def.id) - placed_of(def.id)


func can_place(def: PartDef) -> bool:
	return available(def) != 0


## More copies of some part on the canvas than cards in hand (e.g. after undo
## brings back a part whose card was discarded).
func over_hand() -> bool:
	if deck == null:
		return false
	for part: PlacedPart in editor.schematic.parts:
		if not part.fixed and available(part.def) < 0 and not part.def.is_label():
			return true
	return false


## Part ids used on the canvas (one entry per placed part), for the deck.
func used_part_ids() -> Array[String]:
	var out: Array[String] = []
	for part: PlacedPart in editor.schematic.parts:
		if not part.fixed and not part.def.is_label():
			out.append(part.def.id)
	return out


func tests_left() -> int:
	return maxi(balance.tests_per_job - tests_spent, 0)


## Placed (scored) parts on the canvas.
func placed_count() -> int:
	return editor.schematic.scored_parts().size()


## Max placed parts for this job (boss modifier), or -1 for no limit.
func part_limit() -> int:
	if job != null and job.modifier == "penny_pincher":
		return job.get_part_limit(balance)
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
	return (state == State.DESIGN and tests_left() > 0 and editor.can_test() and not over_hand()
			and not over_part_limit())


## Runs a TEST: scores, and ends the job on a target hit or when the last test is
## used. Returns null if a test isn't allowed now.
func test() -> ScoreContext:
	if not can_test():
		return null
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

