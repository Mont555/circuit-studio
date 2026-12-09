extends GutTest
## Generated Timing jobs: the stored minimal build passes its waveform spec when run
## through the transient solver, part counts per tier, bosses' Penny Pincher limit,
## the minimal build reaches the target first try, padding never pays, the Timing
## run and its unlock. Plus SpecChecker's waveform checks on a drawn schematic.

const SAMPLES := 16

var balance: BalanceDef


func before_all() -> void:
	balance = load("res://data/balance.tres") as BalanceDef


func _gen(seed: int) -> TimingJobGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	return TimingJobGenerator.new(balance, rng)


func test_reference_build_meets_spec() -> void:
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(30 + tier)
		for i in SAMPLES:
			var boss := i % 4 == 0
			var job := gen.generate(tier, boss)
			assert_not_null(job)
			if job == null:
				continue
			assert_eq(job.spec_type, "waveform")
			var res := SpecChecker.check_waveform(job.spec, TimingJobGenerator.timing_readings(job))
			assert_true(res.passed, "%s %s: %s" % [job.id, job.spec, res.message])
			var n := job.reference_parts.size()
			if boss:
				assert_eq(n, balance.gen_value(balance.timing_boss_parts, tier))
				assert_eq(job.get_part_limit(balance), n, "Penny Pincher: not one part spare")
			else:
				assert_between(n, balance.gen_value(balance.timing_parts_min, tier), balance.gen_value(balance.timing_parts_max, tier))


func test_every_family_appears() -> void:
	var seen: Dictionary = {}
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(60 + tier)
		for i in 40:
			var job := gen.generate(tier, false)
			var build: Array = job.get_meta("timing_reference")
			var has_555 := build.any(func(b: Array) -> bool: return b[0] == "555")
			var leds: Array = job.spec["checks"].filter(func(c: Dictionary) -> bool: return c.has("led"))
			var kind: String = job.spec["checks"][0]["kind"]
			if build.any(func(b: Array) -> bool: return b[0] == "dff"):
				seen["two_speed"] = true
			elif build.any(func(b: Array) -> bool: return b[0] == "counter"):
				seen["chaser"] = true
			elif not has_555:
				seen["rc_delay"] = true
			elif kind == "delay":
				seen["led_delay"] = true
			elif leds.size() == 2:
				seen["alternate"] = true
			else:
				seen["blinker"] = true
	assert_eq(seen.size(), TimingJobGenerator.TIMING_FAMILIES.size(), str(seen.keys()))


func test_families_need_owned_parts() -> void:
	var gen := _gen(1)
	gen.owned_parts.assign(["resistor", "capacitor", "led"])
	assert_eq(gen.tier_families(1), ["rc_delay"] as Array[String], "no 555, no blinkers")


func _ctx(job: JobDef, extra: int = 0) -> ScoreContext:
	var ctx := ScoreContext.new()
	ctx.job = job
	ctx.passed = true
	ctx.accuracy = 0.5
	ctx.test_number = 1
	ctx.crossings = 1
	var parts: Array[PlacedPart] = []
	for id: String in job.reference_parts:
		parts.append(PlacedPart.new(PartLibrary.get_def(id)))
	for k in extra:
		parts.append(PlacedPart.new(PartLibrary.get_def("resistor")))
	ctx.set_parts(parts)
	return Scorer.tally(ctx, [], balance)


func test_minimal_build_reaches_target_first_try() -> void:
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(80 + tier)
		for i in SAMPLES:
			var job := gen.generate(tier, i % 4 == 0)
			assert_gte(_ctx(job).score, job.get_target_score(balance), "%s (%d parts)" % [job.id, job.reference_parts.size()])


func test_padding_never_earns_more_money() -> void:
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(90 + tier)
		for i in 10:
			var job := gen.generate(tier, false)
			var lean := JobEconomy.total(JobEconomy.payout_breakdown(job, balance, _ctx(job).score, 2, 50))
			for k in range(1, 4):
				var padded := JobEconomy.total(JobEconomy.payout_breakdown(job, balance, _ctx(job, k).score, 2, 50))
				assert_lte(padded, lean, "%s + %d resistors" % [job.id, k])


func test_timing_run() -> void:
	var run := RunState.new(balance, 9, [], [], [], "timing")
	assert_eq(run.mode, "timing")
	for job: JobDef in run.board:
		assert_eq(job.spec_type, "waveform")
	var ids: Array = RunState.drawer_parts("timing").map(func(d: PartDef) -> String: return d.id)
	assert_has(ids, "capacitor")
	assert_has(ids, "timer555")
	assert_has(ids, "dff", "every Timing part from tier 1, like Analog")
	assert_has(ids, "counter")
	assert_has(run.deck.card_types(), "dff", "in the starting deck")
	assert_has(run.deck.card_types(), "counter")
	assert_has(ids, "resistor")
	assert_does_not_have(RunState.drawer_parts("analog").map(func(d: PartDef) -> String: return d.id), "timer555")
	for d: GadgetDef in run._gadget_pool:
		assert_ne(d.id, "logic_probe")
	assert_true(run._gadget_pool.any(func(d: GadgetDef) -> bool: return d.id == "resistor_tin"))


func test_timing_unlocks_by_winning_analog() -> void:
	Progress.use_path("user://test_progress.cfg")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_progress.cfg"))
	Progress.debug_override = false
	assert_false(Progress.is_unlocked("timing"))
	Progress.record_win("logic")
	assert_false(Progress.is_unlocked("timing"), "Logic opens Analog only")
	assert_eq(Progress.record_win("analog"), ["timing"] as Array[String])
	assert_true(Progress.is_unlocked("timing"))
	Progress.debug_override = null
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_progress.cfg"))
	Progress.use_path(Progress.PATH)


func _wave_readings(led_amps: Array, dt: float) -> Dictionary:
	var c := AnalogSolver.Circuit.new()
	c.node_count = 1
	c.add("battery", 0, -1, 9.0, PartLibrary.get_def("battery"), 0)
	var tr := TransientSolver.run_circuit(c, dt * led_amps.size(), dt)
	return {"transient": tr, "leds": {"LED": PackedFloat64Array(led_amps)}, "probes": {}, "burnt": []}


func test_waveform_checks() -> void:
	# 0.1 s on, 0.3 s off: 2.5 Hz, 25% on.
	var amps: Array = []
	for k in 6:
		for i in 30:
			amps.append(0.0)
		for i in 10:
			amps.append(0.01)
	var r := _wave_readings(amps, 0.01)
	var spec := {"supply": 9.0, "checks": [{"kind": "blink", "led": "LED", "f_min": 2.0, "f_max": 3.0}]}
	var res := SpecChecker.check_waveform(spec, r)
	assert_true(res.passed, res.message)
	assert_almost_eq(res.accuracy, 1.0, 1e-6, "dead centre")
	spec["checks"][0]["f_min"] = 3.0
	spec["checks"][0]["f_max"] = 4.0
	res = SpecChecker.check_waveform(spec, r)
	assert_false(res.passed)
	assert_eq(res.message, "LED blinks at 2.5 Hz, wants 3-4 Hz.")
	spec["checks"] = [{"kind": "blink", "led": "LED", "f_min": 2.0, "f_max": 3.0, "duty_min": 0.5, "duty_max": 0.7}]
	res = SpecChecker.check_waveform(spec, r)
	assert_false(res.passed)
	assert_eq(res.message, "LED is on 25% of the time, wants 50%-70%.")
	# Comes on after 0.31 s but doesn't stay on.
	spec["checks"] = [{"kind": "delay", "led": "LED", "t_min": 0.2, "t_max": 0.4}]
	res = SpecChecker.check_waveform(spec, r)
	assert_false(res.passed)
	assert_eq(res.message, "LED comes on but doesn't stay on.")
	var steady: Array = []
	for i in 100:
		steady.append(0.0 if i < 30 else 0.01)
	res = SpecChecker.check_waveform(spec, _wave_readings(steady, 0.01))
	assert_true(res.passed, res.message)
	assert_eq(res.checks[0]["wave"].size(), 100, "the trace rides along for the scope")


func test_digital_families_need_the_chips() -> void:
	var gen := _gen(2)
	gen.owned_parts.assign(["resistor", "capacitor", "timer555", "led"])
	assert_does_not_have(gen.tier_families(2), "two_speed")
	assert_does_not_have(gen.tier_families(2), "chaser")
	gen.owned_parts.append("counter")
	assert_has(gen.tier_families(2), "chaser")


func test_order_check() -> void:
	var on := func(start: int) -> PackedFloat64Array:
		var w := PackedFloat64Array()
		for i in 50:
			w.append(0.01 if i >= start else 0.0)
		return w
	var c := AnalogSolver.Circuit.new()
	c.node_count = 1
	c.add("battery", 0, -1, 9.0, PartLibrary.get_def("battery"), 0)
	var tr := TransientSolver.run_circuit(c, 0.5, 0.01)
	var spec := {"supply": 9.0, "checks": [{"kind": "order", "leds": ["LED1", "LED2", "LED3"]}]}
	var r := {"transient": tr, "leds": {"LED1": on.call(0), "LED2": on.call(10), "LED3": on.call(20)}, "probes": {}, "burnt": []}
	assert_true(SpecChecker.check_waveform(spec, r).passed)
	r["leds"]["LED3"] = on.call(5)
	var res := SpecChecker.check_waveform(spec, r)
	assert_false(res.passed)
	assert_eq(res.message, "The LEDs light out of order: LED3 too soon.")
	assert_eq((res.checks[0]["waves"] as Array).size(), 3, "every trace for the scope")
