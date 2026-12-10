extends GutTest

## Generated jobs: correct truth tables, fixed difficulty per tier, solvable within
## their rules, and the minimal solution reaches the target on a first try.

const SAMPLES := 60

var balance: BalanceDef


func test_xnor_and_buffer_in_the_gate_search() -> void:
	var full := 15
	assert_eq(JobGenerator.apply("xnor", 0b0011, 0b0101, full), 0b1001)
	assert_eq(JobGenerator.apply("buffer", 0b0011, 0, full), 0b0011)
	assert_has(JobGenerator.all_gates(), "xnor")
	# XNOR of two inputs: one XNOR gate, or XOR + NOT.
	var xnor := JobGenerator.apply("xnor", JobGenerator.input_func(0, 2), JobGenerator.input_func(1, 2), full)
	assert_eq(int(JobGenerator._sizes(2, ["xnor"])["size"][xnor]), 1)
	assert_eq(int(JobGenerator._sizes(2, ["not", "xor"])["size"][xnor]), 2)
	assert_eq(int(JobGenerator._sizes(2, ["buffer", "xor"])["size"][xnor]), int(JobGenerator._sizes(2, ["xor"])["size"][xnor]), "a buffer never helps")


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
				assert_lte(total, job.get_part_limit(balance), "boss fits Penny Pincher")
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
	# Tier 1 deals only EASY tables: about ten 2-input ones, so fewer than that.
	for i in 8:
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

## User decision: the board doesn't depend on the inventory: a Digital run starts
## with gates alone, yet its board deals 555 jobs too (their parts are bought).
func test_board_ignores_the_inventory() -> void:
	var run := RunState.new(balance, 21)
	var types := run.deck.card_types()
	var missing := false
	for t in 3:
		for k in 6:
			for job: JobDef in run.board:
				if job.spec_type == "truth_table":
					for id: String in job.reference_parts:
						if id != "mux":  # select jobs (a chip job) are truth tables too
							assert_has(JobGenerator.all_gates(), id)
				for id: String in job.reference_parts:
					missing = missing or not types.has(id)
			run.board_rerolled = false
			run._jobs.clear()
			run._deal_board()
		run.tier += 1
	assert_true(missing, "some jobs need parts the starting inventory lacks")


## Every family the board can deal has its own client text (job_flavor.tres), so a
## power supply never reads like a blinker; templates name the client and device.
func test_every_family_has_its_own_flavor() -> void:
	var flavor := load("res://data/job_flavor.tres") as JobFlavorDef
	var families: Array[String] = ["truth_table"]
	for table: PackedStringArray in [balance.analog_families, balance.timing_families, balance.digital_timing_families,
			balance.display_families, balance.hybrid_families, balance.sequence_families, balance.embedded_families,
			balance.chip_families]:
		for row: String in table:
			for f: String in row.split(","):
				if not families.has(f.strip_edges()):
					families.append(f.strip_edges())
	for family in families:
		var own := flavor.for_family(family)
		assert_false(own.is_empty(), "%s has client text" % family)
		if own.is_empty():
			continue
		assert_gt((own["devices"] as PackedStringArray).size(), 0, family)
		for t: String in own["templates"]:
			assert_true(t.contains("{client}") and t.contains("{device}"), "%s: %s" % [family, t])
			assert_false(t.contains("at {client}") or t.contains("a {device}"), "%s reads badly: %s" % [family, t])
