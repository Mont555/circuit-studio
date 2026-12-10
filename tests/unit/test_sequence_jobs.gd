extends GutTest
## Sequence jobs (Digital, clocked logic): D flip-flops and the counter in
## DigitalSolver, the tick-by-tick check, and the generated families.

const SAMPLES := 16

var balance: BalanceDef = load("res://data/balance.tres")
## Every board slot a sequence job, every family in every tier.
var seq_only: BalanceDef


func before_all() -> void:
	seq_only = balance.duplicate() as BalanceDef
	seq_only.sequence_share = PackedFloat32Array([1.0])
	seq_only.chip_share = PackedFloat32Array([0.0])
	var every := ",".join(JobGenerator.SEQUENCE_FAMILIES)
	seq_only.sequence_families = PackedStringArray([every, every, every])


func _gen(seed: int, b: BalanceDef) -> TimingJobGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var gen := TimingJobGenerator.new(b, rng)
	gen.timed_mode = "digital"
	return gen


func _toggle_spec(ticks: int) -> Dictionary:
	var rows: Array = []
	for r in ticks:
		rows.append([r % 2])
	return {"inputs": [], "clock": "CLK", "outputs": ["Y"], "rows": rows}


## Drawn: CLK into a D flip-flop whose /Q feeds back to D; Y on Q.
func _toggle_schematic(feedback: bool = true) -> Schematic:
	var sch := Schematic.new()
	sch.add_part_by_id("dff", Vector2i(10, 0))  # D (10,1) CLK (10,3) Q (14,1) /Q (14,3)
	var clk := sch.add_part_by_id("input", Vector2i(10, 3))
	clk.label = "CLK"
	var y := sch.add_part_by_id("output", Vector2i(14, 1))
	y.label = "Y"
	if feedback:
		sch.add_wire([Vector2i(14, 3), Vector2i(16, 3), Vector2i(16, 6), Vector2i(8, 6), Vector2i(8, 1), Vector2i(10, 1)])
	return sch


func test_drawn_toggle_flip_flop() -> void:
	var res := SpecChecker.check("sequence", _toggle_spec(6), Netlist.build(_toggle_schematic()))
	assert_true(res.passed, res.message)
	assert_eq(res.rows.size(), 6)


func test_without_feedback_the_flip_flop_holds_unknown() -> void:
	var res := SpecChecker.check("sequence", _toggle_spec(4), Netlist.build(_toggle_schematic(false)))
	assert_false(res.passed, "D floats: the flip-flop never toggles")


func test_wire_alone_fails_a_sequence() -> void:
	# CLK straight to Y: high while clocked, but Y is read with CLK low.
	var nl := Netlist.from_parts([["input", "CLK", 0], ["output", "Y", 0]])
	var res := SpecChecker.check("sequence", _toggle_spec(4), nl)
	assert_false(res.passed)
	assert_string_contains(res.message, "Tick 2")


func test_ripple_counter_counts_up() -> void:
	# The second flip-flop clocks on the first's /Q: a rise there is Q0 falling.
	var nl := Netlist.from_parts([["input", "CLK", 0], ["output", "Y", 2], ["output", "Z", 3],
		["dff", "", 4, 0, 2, 4], ["dff", "", 5, 4, 3, 5]])
	var rows: Array = []
	for r in 8:
		rows.append([r & 1, (r >> 1) & 1])
	var res := SpecChecker.check("sequence", {"inputs": [], "clock": "CLK", "outputs": ["Y", "Z"], "rows": rows}, nl)
	assert_true(res.passed, res.message)


func test_counter_steps_one_output_at_a_time() -> void:
	var nl := Netlist.from_parts([["input", "CLK", 0], ["output", "Y", 3], ["counter", "", 0, 2, 3, 4, 5]])
	var rows: Array = []
	for r in 8:
		rows.append([1 if r % 4 == 1 else 0])
	var res := SpecChecker.check("sequence", {"inputs": [], "clock": "CLK", "outputs": ["Y"], "rows": rows}, nl)
	assert_true(res.passed, res.message)


# --- Generated jobs -------------------------------------------------------------------

func _jobs(seed: int, b: BalanceDef = null) -> Array[JobDef]:
	var bal := b if b != null else seq_only
	var out: Array[JobDef] = []
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(seed + tier, bal)
		for i in SAMPLES:
			var job := gen.generate(tier, i % 4 == 0)
			assert_not_null(job)
			if job != null and job.spec_type == "sequence":
				out.append(job)
	return out


func test_reference_build_meets_spec() -> void:
	var jobs := _jobs(10)
	assert_gt(jobs.size(), 0)
	for job: JobDef in jobs:
		var nl := Netlist.from_parts(job.get_meta("sequence_reference"))
		var res := SpecChecker.check_job(job, nl)
		assert_true(res.passed, "%s %s: %s" % [job.id, job.spec, res.message])
		assert_lte(job.reference_parts.size(), balance.hand_size)
		assert_eq(job.get_difficulty(balance), JobDef.level_of(job.effort(balance), balance.sequence_difficulty_steps))


## A wire can't fake it: some two ticks with the same inputs want different outputs.
func test_jobs_need_memory() -> void:
	for job: JobDef in _jobs(20):
		var ins: int = (job.spec["inputs"] as Array).size()
		var seen: Dictionary = {}
		var stateful := false
		for row: Array in job.spec["rows"]:
			var key := str(row.slice(0, ins))
			if seen.has(key) and seen[key] != str(row.slice(ins)):
				stateful = true
			seen[key] = str(row.slice(ins))
		assert_true(stateful, "%s %s" % [job.id, job.spec])
		assert_true(job.reference_parts.has("dff") or job.reference_parts.has("counter") or job.reference_parts.has("shiftreg"), job.id)


func test_every_family_appears() -> void:
	var seen: Dictionary = {}
	for job: JobDef in _jobs(30):
		var ids := Array(job.reference_parts)
		var outs: int = (job.spec["outputs"] as Array).size()
		var with_a := (job.spec["inputs"] as Array).size() > 0
		var dffs := ids.count("dff")
		var family := ""
		if ids.has("shiftreg"):
			family = "shift4"
		elif ids.has("counter"):
			family = "steps" if outs == 1 else "steps2"
		elif dffs == 1 and ids.size() == 1:
			family = "delay" if with_a else "toggle"
		elif dffs == 1:
			family = "toggle_enable" if ids.has("xor") and job.spec["rows"][0][1] == 0 and _is_toggle_enable(job) else "edge"
		elif dffs == 2 and ids.size() == 2:
			family = "shift2" if with_a else "count2"
		elif dffs == 2 and ids.count("xor") == 2:
			family = "count_enable"
		else:
			family = "pattern"
		seen[family] = true
	for f: String in JobGenerator.SEQUENCE_FAMILIES:
		assert_true(seen.has(f), "%s dealt: %s" % [f, seen.keys()])


## T flip-flop rows: Y flips after each tick with A high.
static func _is_toggle_enable(job: JobDef) -> bool:
	var rows: Array = job.spec["rows"]
	var held := 0
	for row: Array in rows:
		if int(row[1]) != held:
			return false
		held ^= int(row[0])
	return true


func _ctx(job: JobDef, extra: int = 0) -> ScoreContext:
	var ctx := ScoreContext.new()
	ctx.job = job
	ctx.passed = true
	ctx.accuracy = 1.0
	ctx.test_number = 1
	ctx.crossings = 1
	var parts: Array[PlacedPart] = []
	for id: String in job.reference_parts:
		parts.append(PlacedPart.new(PartLibrary.get_def(id)))
	for k in extra:
		parts.append(PlacedPart.new(PartLibrary.get_def("and")))
	ctx.set_parts(parts)
	return Scorer.tally(ctx, [], balance)


func test_minimal_build_reaches_target_first_try() -> void:
	for job: JobDef in _jobs(40, balance_copy_all_tiers()):
		assert_gte(_ctx(job).score, job.get_target_score(balance), "%s (%s)" % [job.id, ",".join(job.reference_parts)])


func test_padding_never_earns_more_money() -> void:
	for job: JobDef in _jobs(50):
		var lean := JobEconomy.total(JobEconomy.payout_breakdown(job, balance, _ctx(job).score, 2, 50))
		for k in range(1, 4):
			var padded := JobEconomy.total(JobEconomy.payout_breakdown(job, balance, _ctx(job, k).score, 2, 50))
			assert_lte(padded, lean, "%s + %d gates" % [job.id, k])


## The real tiers' families (not every family everywhere).
func balance_copy_all_tiers() -> BalanceDef:
	var b := balance.duplicate() as BalanceDef
	b.sequence_share = PackedFloat32Array([1.0])
	b.chip_share = PackedFloat32Array([0.0])
	return b


func test_digital_board_deals_sequence_jobs() -> void:
	var kinds: Dictionary = {}
	for seed in range(1, 40):
		var run := RunState.new(balance, seed, [], [], [], "digital")
		for job: JobDef in run.board:
			kinds[job.spec_type] = true
	assert_true(kinds.has("sequence"), "Digital boards deal sequence jobs: %s" % [kinds.keys()])
