class_name Scorer
extends RefCounted
## Score = Chips x Mult (GDD "Scoring").
##
## Order: base chips/mult -> each part adds chips, plus Lab Coupon bonus (on_part_scored hooks) ->
## efficiency bonuses add mult -> Gadgets run left to right (on_score_final).
## Gadgets change the running mult directly, so rack order matters (like Joker order).
## Scorer never names a specific Gadget: all Gadget behaviour lives in hook scripts.

const DEFAULT_BALANCE_PATH := "res://data/balance.tres"


static func score(job: JobDef, schematic: Schematic, netlist: Netlist, spec_result: SpecResult,
		test_number: int, gadgets: Array = [], balance: BalanceDef = null,
		part_bonus: Dictionary = {}) -> ScoreContext:
	var ctx := ScoreContext.new()
	ctx.part_bonus = part_bonus
	ctx.job = job
	ctx.schematic = schematic
	ctx.netlist = netlist
	ctx.spec_result = spec_result
	ctx.passed = spec_result.passed
	ctx.accuracy = spec_result.accuracy
	ctx.test_number = test_number
	ctx.crossings = netlist.crossings.size()
	ctx.set_parts(schematic.scored_parts())
	ctx.code_tokens = code_tokens(schematic)
	return tally(ctx, gadgets, balance)


## Runs the pipeline on a pre-filled context. Separate from score() so tests can
## set accuracy / crossings directly.
static func tally(ctx: ScoreContext, gadgets: Array = [], balance: BalanceDef = null) -> ScoreContext:
	if balance == null:
		balance = load(DEFAULT_BALANCE_PATH) as BalanceDef
	ctx.events.clear()
	if not ctx.passed:
		ctx.score = 0
		return ctx

	var job := ctx.job
	ctx.chips = job.get_base_chips(balance)
	ctx.mult = job.get_base_mult(balance)
	ctx.xmult = 1.0
	ctx.events.append({"kind": "base", "source": "job", "amount": 0.0, "chips": ctx.chips, "mult": ctx.mult})

	# Parts beyond the job's par score no chips (user decision: padding must never
	# outscore the lean build now that parts are free deck cards). Gadgets still see
	# every part, so part-count Gadgets keep rewarding padding.
	# TODO(design): "beyond par" = the last placed ones.
	var scored := 0
	for part: PlacedPart in ctx.scored_parts:
		scored += 1
		if job.par_parts <= 0 or scored <= job.par_parts:
			ctx.add_chips(part.def.chips + int(ctx.part_bonus.get(part.def.id, 0)), "part:%d" % part.id)
		_run_hook(ctx, gadgets, &"on_part_scored", [ctx, part])

	# Efficiency bonuses.
	# TODO(design): a job with par_parts <= 0 gives no budget bonus.
	if job.par_parts > 0:
		if ctx.part_count <= job.par_parts / 2.0:
			ctx.add_mult(balance.bonus_way_under_budget, "way_under_budget")
		elif ctx.part_count <= job.par_parts:
			ctx.add_mult(balance.bonus_under_budget, "under_budget")
	# Lean code (Embedded): the sketch at or under the job's token par. Longer code
	# never earns more (like padding parts).
	if job.par_tokens > 0 and ctx.code_tokens >= 0 and ctx.code_tokens <= job.par_tokens:
		ctx.add_mult(balance.bonus_lean_code, "lean_code")
	if ctx.accuracy >= balance.precise_threshold:
		ctx.add_mult(balance.bonus_precise, "precise")
	if ctx.test_number == 1:
		ctx.add_mult(balance.bonus_first_try, "first_try")
	if ctx.crossings == 0 and ctx.part_count >= balance.tidy_min_parts:
		ctx.add_mult(balance.bonus_tidy, "tidy")

	_run_hook(ctx, gadgets, &"on_score_final", [ctx])

	ctx.score = floori(ctx.chips * ctx.mult)
	return ctx


## Calls `hook` on every Gadget left to right, repeating a Gadget once per retrigger
## that other Gadgets grant it (e.g. Tesla's Notebook).
static func _run_hook(ctx: ScoreContext, gadgets: Array, hook: StringName, args: Array) -> void:
	for i in gadgets.size():
		var gadget: Gadget = gadgets[i]
		var times := 1
		for j in gadgets.size():
			var other: Gadget = gadgets[j]
			times += other.retrigger_count(i, j)
		ctx.current_source = "gadget:%s" % gadget.get_id()
		for t in times:
			gadget.callv(hook, args)
	ctx.current_source = ""


## Tokens in every microcontroller's sketch on the canvas (-1 if there is none).
static func code_tokens(schematic: Schematic) -> int:
	var total := -1
	for part: PlacedPart in schematic.parts:
		if part.def != null and part.def.sim_type == "mcu":
			total = maxi(total, 0) + CCompiler.compile(part.code).size
	return total
