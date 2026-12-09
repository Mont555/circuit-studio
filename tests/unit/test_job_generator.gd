extends GutTest
## Generated jobs: correct truth tables, fixed difficulty per tier, solvable within
## their rules, and the minimal solution reaches the target on a first try.

const SAMPLES := 60

var balance: BalanceDef


func before_all() -> void:
	balance = load("res://data/balance.tres") as BalanceDef


func _gen(seed: int) -> JobGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	return JobGenerator.new(balance, rng)


func _size_of(f: int, n: int, gates: Array[String]) -> int:
	var t := JobGenerator._sizes(n, gates)
	return (t["size"] as PackedInt32Array)[f]


func _tt(n: int, fn: Callable) -> int:
	var f := 0
	for r in 1 << n:
		var bits: Array = []
		for i in n:
			bits.append(JobGenerator.input_bit(r, i, n))
		if fn.call(bits):
			f |= 1 << r
	return f


func test_minimum_sizes_of_known_circuits() -> void:
	var all: Array[String] = ["and", "nand", "nor", "not", "or", "xor"]
	var no_xor: Array[String] = ["and", "nand", "nor", "not", "or"]
	var and_f := _tt(2, func(b: Array) -> bool: return b[0] == 1 and b[1] == 1)
	var xor_f := _tt(2, func(b: Array) -> bool: return b[0] != b[1])
	var xnor_f := _tt(2, func(b: Array) -> bool: return b[0] == b[1])
	var maj := _tt(3, func(b: Array) -> bool: return b[0] + b[1] + b[2] >= 2)
	var parity := _tt(3, func(b: Array) -> bool: return (b[0] + b[1] + b[2]) % 2 == 1)
	assert_eq(_size_of(and_f, 2, all), 1)
	assert_eq(_size_of(xor_f, 2, all), 1)
	assert_eq(_size_of(xor_f, 2, no_xor), 3, "XOR from basics: OR, NAND, AND")
	assert_eq(_size_of(xnor_f, 2, no_xor), 3, "Stairwell: AND, NOR, OR")
	assert_eq(_size_of(parity, 3, all), 2)
	assert_eq(_size_of(maj, 3, all), 4)


## Evaluates the job's reference parts? No: re-derives each output's minimum size
## from its truth table and checks it is the tier's difficulty.
func test_generated_jobs_have_the_tier_difficulty() -> void:
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(100 + tier)
		for i in SAMPLES:
			var boss := i % 4 == 0
			var job := gen.generate(tier, boss)
			assert_not_null(job, "tier %d job generated" % tier)
			var n: int = (job.spec["inputs"] as Array).size()
			var outs: int = (job.spec["outputs"] as Array).size()
			var gates := JobGenerator.all_gates()
			for b: String in job.banned_parts:
				gates.erase(b)
			var total := 0
			for k in outs:
				var f := 0
				var rows: Array = job.spec["rows"]
				for r in rows.size():
					if int(rows[r][n + k]) == 1:
						f |= 1 << r
				assert_true(JobGenerator.uses_all_inputs(f, n), "%s output %d uses every input" % [job.id, k])
				total += _size_of(f, n, gates)
			assert_eq(total, job.reference_parts.size(), "%s: reference is minimal" % job.id)
			if boss:
				assert_eq(total, balance.gen_value(balance.gen_boss_gates, tier))
				assert_lte(total, balance.penny_pincher_max_parts, "boss fits Penny Pincher")
				assert_eq(job.modifier, "penny_pincher")
			else:
				assert_between(total, balance.gen_value(balance.gen_gates_min, tier), balance.gen_value(balance.gen_gates_max, tier))
			for id: String in job.reference_parts:
				var def := PartLibrary.get_def(id)
				assert_true(job.allows_part(def), "%s may use %s" % [job.id, id])


func test_truth_table_rows_are_in_order() -> void:
	var job := _gen(7).generate(3, false)
	var n: int = (job.spec["inputs"] as Array).size()
	var rows: Array = job.spec["rows"]
	assert_eq(rows.size(), 1 << n)
	assert_eq(rows[1].slice(0, n), [0, 0, 1] if n == 3 else [0, 1])


func test_jobs_do_not_repeat_within_a_run() -> void:
	var gen := _gen(5)
	var seen: Dictionary = {}
	for i in 12:
		var job := gen.generate(1, false)
		var key := str(job.spec["rows"])
		assert_false(seen.has(key), "repeat at %d" % i)
		seen[key] = true


func test_same_seed_same_jobs() -> void:
	var a := _gen(42).generate(2, false)
	var b := _gen(42).generate(2, false)
	assert_eq(a.spec, b.spec)
	assert_eq(a.client_text, b.client_text)


## Worst case for scoring: the minimal build, wires crossing (no Tidy), first test.
func _reference_ctx(job: JobDef, extra: Array[String] = []) -> ScoreContext:
	var ctx := ScoreContext.new()
	ctx.job = job
	ctx.passed = true
	ctx.accuracy = 1.0
	ctx.test_number = 1
	ctx.crossings = 1
	var parts: Array[PlacedPart] = []
	for id: String in Array(job.reference_parts) + extra:
		parts.append(PlacedPart.new(PartLibrary.get_def(id)))
	ctx.set_parts(parts)
	return Scorer.tally(ctx, [], balance)


func test_minimal_build_reaches_target_first_try() -> void:
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(200 + tier)
		for i in SAMPLES:
			var job := gen.generate(tier, i % 4 == 0)
			var ctx := _reference_ctx(job)
			assert_gte(ctx.score, job.get_target_score(balance),
				"%s (%s): %d vs target %d" % [job.id, ",".join(job.reference_parts), ctx.score, job.get_target_score(balance)])


func test_padding_never_earns_more_money() -> void:
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(300 + tier)
		for i in 20:
			var job := gen.generate(tier, false)
			var lean := _reference_ctx(job)
			var lean_money := JobEconomy.total(JobEconomy.payout_breakdown(job, balance, lean.score, 2, 50))
			for pad_id: String in ["nand", "nor", "xor"]:
				var def := PartLibrary.get_def(pad_id)
				if not job.allows_part(def):
					continue
				for k in range(1, 5):
					var extra: Array[String] = []
					for j in k:
						extra.append(pad_id)
					var padded := _reference_ctx(job, extra)
					var padded_money := JobEconomy.total(JobEconomy.payout_breakdown(job, balance, padded.score, 2, 50))
					assert_lte(padded_money, lean_money, "%s + %d %s" % [job.id, k, pad_id])


func test_run_deals_generated_jobs() -> void:
	var run := RunState.new(balance, 11)
	assert_eq(run.board.size(), balance.board_size)
	for job: JobDef in run.board:
		assert_true(job.id.begins_with("gen_t1_"))
	assert_true(run.reroll_board())
	assert_eq(run.board.size(), balance.board_size)

func test_jobs_are_rated_with_owned_parts_only() -> void:
	var owned: Array[String] = ["and", "not", "or"]
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(400 + tier)
		gen.owned_parts = owned
		assert_eq(gen.available_gates(), owned, "XOR/NAND/NOR left out")
		for i in 10:
			var job := gen.generate(tier, i % 4 == 0)
			assert_not_null(job)
			for id: String in job.reference_parts:
				assert_true(owned.has(id), "%s: %s is owned" % [job.id, id])


func test_narrow_deck_falls_back_to_all_gates() -> void:
	var gen := _gen(500)
	gen.owned_parts.assign(["and"])
	assert_not_null(gen.generate(3, false), "AND alone can't make tier 3 jobs: fall back")
	assert_eq(gen.owned_parts.size(), 1, "owned set restored")
	assert_eq(gen.owned_parts[0], "and")


func test_run_board_jobs_fit_the_deck() -> void:
	var run := RunState.new(balance, 21)
	var types := run.deck.card_types()
	assert_false(types.has("xor"), "starting deck has no XOR")
	for t in 3:
		for job: JobDef in run.board:
			for id: String in job.reference_parts:
				assert_true(types.has(id), "%s: %s is in the deck" % [job.id, id])
		run.tier += 1
		run._deal_board()
