extends GutTest

const F := preload("res://tests/helpers/fixtures.gd")

var balance: BalanceDef


func before_all() -> void:
	balance = load("res://data/balance.tres") as BalanceDef


func _job(base_chips: int = 20, base_mult: int = 2, par: int = 2) -> JobDef:
	var job := JobDef.new()
	job.base_chips = base_chips
	job.base_mult = base_mult
	job.par_parts = par
	return job


func _ctx(job: JobDef, resistors: int, accuracy: float, test_number: int, crossings: int) -> ScoreContext:
	var ctx := ScoreContext.new()
	ctx.job = job
	ctx.passed = true
	ctx.accuracy = accuracy
	ctx.test_number = test_number
	ctx.crossings = crossings
	var parts: Array[PlacedPart] = []
	for i in resistors:
		parts.append(PlacedPart.new(PartLibrary.get_def("resistor")))
	ctx.set_parts(parts)
	return ctx


func _gadget(id: String) -> Gadget:
	return (load("res://data/gadgets/%s.tres" % id) as GadgetDef).instantiate()


# The GDD worked example ("Light an LED from 9V") lists only Way under budget and
# First try. Accuracy 0.9 keeps Precise out; 1 part is below tidy_min_parts.
func test_gdd_example_lean_scores_200() -> void:
	var ctx := Scorer.tally(_ctx(_job(), 1, 0.9, 1, 0), [], balance)
	assert_eq(ctx.chips, 25.0)
	assert_eq(ctx.mult, 8.0)
	assert_eq(ctx.score, 200)


# The GDD padded layout (4 parts, par 2) scored 160; parts over par now score no
# chips (user decision), so: (20 + 10) x (2 + 2 first try) = 120; tidy +1 -> 150.
func test_gdd_example_padded_scores_less() -> void:
	var ctx := Scorer.tally(_ctx(_job(), 4, 0.9, 1, 1), [], balance)
	assert_eq(ctx.score, 120)
	var tidy := Scorer.tally(_ctx(_job(), 4, 0.9, 1, 0), [], balance)
	assert_eq(tidy.score, 150)


func test_tidy_needs_min_parts() -> void:
	# par 2, second test, accuracy 0.5, no crossings
	var two := Scorer.tally(_ctx(_job(), 2, 0.5, 2, 0), [], balance)
	assert_eq(two.score, 30 * 6, "2 parts: under budget (+4), no tidy")
	var three := Scorer.tally(_ctx(_job(), 3, 0.5, 2, 0), [], balance)
	assert_eq(three.score, 30 * 3, "3 parts: over par (no chips for the 3rd), tidy")


func test_all_bonuses() -> void:
	# 1 part: (20 + 5) x (2 + 4 way-under + 3 precise + 2 first try) = 275 (too small for Tidy)
	var ctx := Scorer.tally(_ctx(_job(), 1, 1.0, 1, 0), [], balance)
	assert_eq(ctx.score, 275)
	# 3 parts, par 6: (20 + 15) x (2 + 4 + 3 + 2 + 1 tidy) = 420
	var big := Scorer.tally(_ctx(_job(20, 2, 6), 3, 1.0, 1, 0), [], balance)
	assert_eq(big.score, 420)


func test_under_budget_not_way_under() -> void:
	# par 4, 3 parts: under budget (+4) but not way under. (20+15) x (2+4) = 210
	var ctx := Scorer.tally(_ctx(_job(20, 2, 4), 3, 0.5, 2, 1), [], balance)
	assert_eq(ctx.score, 210)


func test_failed_test_scores_zero() -> void:
	var ctx := _ctx(_job(), 1, 1.0, 1, 0)
	ctx.passed = false
	assert_eq(Scorer.tally(ctx, [], balance).score, 0)


func test_tally_events_are_logged_in_order() -> void:
	var ctx := Scorer.tally(_ctx(_job(), 1, 0.9, 1, 1), [], balance)
	var kinds: Array = []
	var sources: Array = []
	for e: Dictionary in ctx.events:
		kinds.append(e["kind"])
		sources.append(e["source"])
	assert_eq(kinds, ["base", "chips", "mult", "mult"])
	assert_eq(sources[2], "way_under_budget")
	assert_eq(sources[3], "first_try")


func test_gadget_order_matters() -> void:
	# 3 resistors, par 2 (the 3rd scores no chips), second test, no tidy: chips 30, mult 2.
	# Hoarder then Minimalist: (2 + 1) x 3 = 9 -> 270
	# Minimalist then Hoarder: 2 x 3 + 1 = 7 -> 210
	var a := Scorer.tally(_ctx(_job(), 3, 0.9, 2, 1), [_gadget("hoarders_drawer"), _gadget("minimalist")], balance)
	var b := Scorer.tally(_ctx(_job(), 3, 0.9, 2, 1), [_gadget("minimalist"), _gadget("hoarders_drawer")], balance)
	assert_eq(a.score, 270)
	assert_eq(b.score, 210)


func test_minimalist_needs_few_parts() -> void:
	var ctx := Scorer.tally(_ctx(_job(), 5, 0.9, 2, 1), [_gadget("minimalist")], balance)
	assert_eq(ctx.xmult, 1.0)
	assert_eq(ctx.score, 30 * 2, "5 parts, par 2: only 2 score chips")


func test_teslas_notebook_retriggers_left_neighbour() -> void:
	# 1 resistor, second test, no tidy: chips 25, mult 2 + 4 = 6; Minimalist x3 twice -> 54
	var ctx := Scorer.tally(_ctx(_job(), 1, 0.9, 2, 1), [_gadget("minimalist"), _gadget("teslas_notebook")], balance)
	assert_eq(ctx.mult, 54.0)
	assert_eq(ctx.score, 25 * 54)
	# Tesla on the left has nothing to retrigger.
	var ctx2 := Scorer.tally(_ctx(_job(), 1, 0.9, 2, 1), [_gadget("teslas_notebook"), _gadget("minimalist")], balance)
	assert_eq(ctx2.mult, 18.0)


func test_score_end_to_end_from_schematic() -> void:
	# Half adder: XOR (+12) + AND (+5) = 2 placed parts, 1 crossing.
	# (20 + 17) x (2 + 4 under budget + 3 precise + 2 first try) = 37 x 11 = 407
	var sch := F.half_adder()
	var nl := Netlist.build(sch)
	var res := SpecChecker.check("truth_table", F.HALF_ADDER_SPEC, nl)
	var ctx := Scorer.score(_job(), sch, nl, res, 1, [], balance)
	assert_eq(ctx.part_count, 2, "fixed terminals don't count")
	assert_eq(ctx.crossings, 1)
	assert_eq(ctx.score, 407)


func test_labels_are_free_and_uncounted() -> void:
	var sch := Schematic.new()
	sch.add_part_by_id("ground", Vector2i(0, 0))
	sch.add_part_by_id("rail_5v", Vector2i(4, 0))
	sch.add_part_by_id("resistor", Vector2i(8, 0))
	assert_eq(sch.scored_parts().size(), 1)


func test_balance_tier_table() -> void:
	assert_eq(balance.fee_for_tier(1), 2)
	assert_eq(balance.target_for_tier(3), 1000)
	assert_eq(balance.payout_for_tier(10), 30)
	assert_eq(balance.target_for_tier(99), 400000, "endless reuses the last tier")
	var boss := JobDef.new()
	boss.tier = 2
	boss.is_boss = true
	assert_eq(boss.get_payout(balance), 16, "boss jobs pay double")
