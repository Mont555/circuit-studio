extends GutTest
## Generated analog jobs: the stored minimal build meets the spec, difficulty per tier,
## it reaches the target first try, padding never pays, and Analog mode runs.

const SAMPLES := 40

var balance: BalanceDef


func before_all() -> void:
	balance = load("res://data/balance.tres") as BalanceDef


func _gen(seed: int) -> AnalogJobGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	return AnalogJobGenerator.new(balance, rng)


func test_reference_build_meets_spec() -> void:
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(10 + tier)
		for i in SAMPLES:
			var boss := i % 4 == 0
			var job := gen.generate(tier, boss)
			assert_not_null(job)
			if job == null:
				continue
			assert_eq(job.spec_type, "analog")
			var res := SpecChecker.check_analog(job.spec, AnalogJobGenerator.reference_readings(job))
			assert_true(res.passed, "%s %s: %s" % [job.id, job.spec, res.message])
			var n := job.reference_parts.size()
			if boss:
				assert_eq(n, balance.gen_value(balance.analog_boss_parts, tier))
				assert_lte(n, balance.penny_pincher_max_parts)
			else:
				assert_between(n, balance.gen_value(balance.analog_parts_min, tier), balance.gen_value(balance.analog_parts_max, tier))


func test_every_family_appears() -> void:
	var seen: Dictionary = {}
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(50 + tier)
		for i in 30:
			var job := gen.generate(tier, false)
			var kinds: Array = []
			for c: Dictionary in job.spec["checks"]:
				kinds.append("%s:%s" % [c["kind"], c.get("probe", c.get("led", ""))])
			seen[",".join(kinds)] = true
	for k: String in ["led:LED", "voltage:OUT", "led:LED1,led:LED2", "voltage:HI,voltage:LO", "led:LED,voltage:OUT"]:
		assert_true(seen.has(k), "family %s generated (seen %s)" % [k, seen.keys()])


func test_one_resistor_cannot_solve_a_two_resistor_led_job() -> void:
	# The search's claim, checked by brute force on single resistors.
	var gen := _gen(3)
	var checked := 0
	for i in 60:
		var job := gen.generate(2, false)
		var checks: Array = job.spec["checks"]
		if checks.size() != 1 or checks[0]["kind"] != "led" or job.reference_parts.size() != 2:
			continue
		checked += 1
		var led := PartLibrary.get_def("led")
		var v := float(job.spec["supply"])
		for r: float in PartLibrary.get_def("resistor").values:
			var i_led := (v - led.forward_voltage) / (r + led.series_resistance)
			assert_false(i_led >= float(checks[0]["min"]) and i_led <= float(checks[0]["max"]), "%s solvable with one %s" % [job.id, r])
	assert_gt(checked, 0)


func _ctx(job: JobDef, extra: int = 0) -> ScoreContext:
	var ctx := ScoreContext.new()
	ctx.job = job
	ctx.passed = true
	ctx.accuracy = 0.5
	ctx.test_number = 1
	ctx.crossings = 1
	var parts: Array[PlacedPart] = []
	for k in job.reference_parts.size() + extra:
		parts.append(PlacedPart.new(PartLibrary.get_def("resistor")))
	ctx.set_parts(parts)
	return Scorer.tally(ctx, [], balance)


func test_minimal_build_reaches_target_first_try() -> void:
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(20 + tier)
		for i in SAMPLES:
			var job := gen.generate(tier, i % 4 == 0)
			var ctx := _ctx(job)
			assert_gte(ctx.score, job.get_target_score(balance), "%s (%d parts): %d" % [job.id, job.reference_parts.size(), ctx.score])


func test_padding_never_earns_more_money() -> void:
	var price := PartLibrary.get_def("resistor").price
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(30 + tier)
		for i in 20:
			var job := gen.generate(tier, false)
			var lean := JobEconomy.total(JobEconomy.payout_breakdown(job, balance, _ctx(job).score, 2, 50))
			for k in range(1, 5):
				var padded := JobEconomy.total(JobEconomy.payout_breakdown(job, balance, _ctx(job, k).score, 2, 50)) - k * price
				assert_lte(padded, lean, "%s + %d resistors" % [job.id, k])


func test_analog_run() -> void:
	var run := RunState.new(balance, 9, [], [], [], "analog")
	assert_eq(run.mode, "analog")
	for job: JobDef in run.board:
		assert_eq(job.spec_type, "analog")
	var ids: Array = RunState.drawer_parts("analog", 1).map(func(d: PartDef) -> String: return d.id)
	assert_eq(ids, ["led", "resistor", "ground"])
	assert_true(RunState.drawer_parts("analog", 2).any(func(d: PartDef) -> bool: return d.id == "diode"))
	for d: GadgetDef in run._gadget_pool:
		assert_ne(d.id, "logic_probe")
	run.start(5, "logic")
	for job: JobDef in run.board:
		assert_eq(job.spec_type, "truth_table")
	for d: GadgetDef in run._gadget_pool:
		assert_ne(d.id, "resistor_tin")


func test_analog_gadgets() -> void:
	var tin := (load("res://data/gadgets/resistor_tin.tres") as GadgetDef).instantiate()
	assert_eq(tin.modify_part_cost(PartLibrary.get_def("resistor"), 1), 0)
	assert_eq(tin.modify_part_cost(PartLibrary.get_def("led"), 1), 1)
	var chart := (load("res://data/gadgets/color_code_chart.tres") as GadgetDef).instantiate()
	var ctx := ScoreContext.new()
	var parts: Array[PlacedPart] = []
	for v: float in [220.0, 220.0, 1000.0]:
		var p := PlacedPart.new(PartLibrary.get_def("resistor"))
		p.value = v
		parts.append(p)
	ctx.set_parts(parts)
	chart.on_score_final(ctx)
	assert_eq(ctx.mult, 4.0)


func test_progress_unlocks_analog_after_a_logic_win() -> void:
	Progress.use_path("user://test_progress.cfg")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_progress.cfg"))
	Progress.debug_override = false
	assert_false(Progress.is_unlocked("analog"))
	assert_true(Progress.is_unlocked("logic"))
	assert_eq(Progress.record_win("logic"), ["analog"] as Array[String])
	assert_true(Progress.is_unlocked("analog"))
	Progress.debug_override = true
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_progress.cfg"))
	assert_true(Progress.is_debug_unlock("analog"))
	Progress.debug_override = null
	Progress.use_path(Progress.PATH)