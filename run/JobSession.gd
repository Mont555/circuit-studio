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
## Parts never placeable whatever the deck says (a lesson, with no deck, blocks the
## parts only jobs supply: RunState.JOB_SUPPLIED_PARTS).
var blocked_parts: Array[String] = []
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
## Parts the last TEST burnt out and destroyed (user decision): {"part_id", "id",
## "center" (grid point), "part" (the removed PlacedPart, for the burn animation)}. Their cards are gone from the deck for good.
var last_destroyed: Array[Dictionary] = []
## A destroyed part has no spare left anywhere in the inventory: the run is over
## (RunState.after_test), since the circuit can't be finished.
var out_of_parts := false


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
	last_destroyed.clear()
	out_of_parts = false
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
	if blocked_parts.has(def.id):
		return 0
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
			and not over_part_limit() and code_problem() == "")


# --- Embedded: the microcontroller's code --------------------------------------------

## The sketches on the canvas, compiled: {"chips": count, "tokens", "flash", "ram",
## "error": the first compile error ("" if every one builds)}.
func code_stats() -> Dictionary:
	var out := {"chips": 0, "tokens": 0, "flash": 0, "ram": 0, "error": ""}
	for part: PlacedPart in editor.schematic.parts:
		if part.def == null or part.def.sim_type != "mcu":
			continue
		var prog := CCompiler.compile(part.code)
		out["chips"] = int(out["chips"]) + 1
		out["tokens"] = int(out["tokens"]) + prog.size
		out["flash"] = maxi(int(out["flash"]), prog.flash_bytes)
		out["ram"] = maxi(int(out["ram"]), prog.ram_bytes)
		if not prog.ok and out["error"] == "":
			out["error"] = "no code yet" if part.code.strip_edges() == "" else prog.error
	return out


## The chip's flash in bytes: balance.embedded_flash_bytes plus what Gadgets add.
func flash_capacity() -> int:
	var bytes := balance.embedded_flash_bytes
	for g: Variant in gadgets:
		if g is Gadget:
			bytes += (g as Gadget).flash_bonus()
	return bytes


## Most tokens allowed (a boss's token_limit), or -1.
func token_limit() -> int:
	return job.token_limit if job != null and job.token_limit > 0 else -1


## Why the code can't be tested ("" if it can): it won't compile, won't fit the
## flash, or (a boss) is over the token limit.
func code_problem() -> String:
	var stats := code_stats()
	if int(stats["chips"]) == 0:
		return ""
	if stats["error"] != "":
		return "MCU: %s" % stats["error"]
	if int(stats["flash"]) > flash_capacity():
		return "MCU: program is %d B, flash holds %d B" % [stats["flash"], flash_capacity()]
	var limit := token_limit()
	if limit > 0 and int(stats["tokens"]) > limit:
		return "Code limit: %d tokens max (%d now)" % [limit, stats["tokens"]]
	return ""


## Bytes of flash left free (for the payout), or -1 without a chip.
func free_flash() -> int:
	var stats := code_stats()
	if int(stats["chips"]) == 0:
		return -1
	return maxi(flash_capacity() - int(stats["flash"]), 0)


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
	_destroy_burnt(ctx.spec_result)
	if ctx.passed and ctx.score >= target():
		last_payout = JobEconomy.payout_breakdown(job, balance, ctx.score, tests_left(), money, gadgets, free_flash())
		money += JobEconomy.total(last_payout)
		state = State.COMPLETE
	elif tests_left() == 0:
		last_payout = JobEconomy.failure_breakdown(balance, money, gadgets)
		money += JobEconomy.total(last_payout)
		state = State.FAILED
	return ctx


## User decision: a part pushed past its limit on a test is destroyed. It leaves
## the canvas and its card leaves the deck; a spare of the same part is brought
## from the inventory into the hand to rebuild with. If the inventory has none,
## `out_of_parts` (the run ends while the job still needs the part).
# TODO(design): fixed job parts (the client's LEDs, LOAD) burn but aren't destroyed.
func _destroy_burnt(res: SpecResult) -> void:
	last_destroyed.clear()
	if res == null or res.burnt.is_empty():
		return
	var ids: Array[int] = []
	ids.assign(res.burnt)
	var lost: Dictionary = {}  # part id -> copies destroyed
	for part: PlacedPart in editor.destroy_parts(ids):
		last_destroyed.append({"part_id": part.id, "id": part.def.id, "center": part.get_bounds().get_center(),
			"part": part})
		lost[part.def.id] = int(lost.get(part.def.id, 0)) + 1
		if deck != null:
			deck.destroy(part.def.id)
	if deck == null:
		return
	for id: String in lost:
		var def := PartLibrary.get_def(id)
		while available(def) < int(lost[id]):
			if not deck.pull_to_hand(id):
				out_of_parts = true
				break


func is_over() -> bool:
	return state == State.COMPLETE or state == State.FAILED

