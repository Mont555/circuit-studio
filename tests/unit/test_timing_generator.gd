extends GutTest
## Generated timed jobs (Analog mode's waveform jobs): the stored minimal build passes
## its waveform spec when run through the transient solver, part counts per tier,
## bosses' Penny Pincher limit, the minimal build reaches the target first try,
## padding never pays. Plus SpecChecker's waveform checks on a drawn schematic.
## The digital timing families (two_speed, chaser) are dealt by no mode until Hybrid:
## their tests use a balance that deals every family at any difficulty.

const SAMPLES := 16

var balance: BalanceDef
var all_families: BalanceDef


func before_all() -> void:
	balance = load("res://data/balance.tres") as BalanceDef
	all_families = balance.duplicate() as BalanceDef
	var every := ",".join(TimingJobGenerator.TIMING_FAMILIES)
	all_families.timing_families = PackedStringArray([every, every, every])
	all_families.tier_difficulty_min = PackedInt32Array()
	all_families.tier_difficulty_max = PackedInt32Array()
	all_families.boss_difficulty_min = PackedInt32Array()
	all_families.boss_difficulty_max = PackedInt32Array()
	all_families.timing_parts_min = PackedInt32Array([2])
	all_families.timing_parts_max = PackedInt32Array([7])


## A generator of timed jobs only (no steady-state analog families).
func _gen(seed: int, b: BalanceDef = null) -> TimingJobGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var gen := TimingJobGenerator.new(b if b != null else balance, rng)
	gen.with_steady = false
	return gen


func test_reference_build_meets_spec() -> void:
	for b: BalanceDef in [balance, all_families]:
		for tier in range(1, b.win_tier + 1):
			var gen := _gen(30 + tier, b)
			for i in SAMPLES:
				var boss := i % 4 == 0
				var job := gen.generate(tier, boss)
				assert_not_null(job)
				if job == null:
					continue
				assert_eq(job.spec_type, "waveform")
				var res := SpecChecker.check_waveform(job.spec, TimingJobGenerator.timing_readings(job))
				assert_true(res.passed, "%s %s: %s %s" % [job.id, job.spec, res.message, job.get_meta("timing_reference")])
				# The build's size counts the 555 that comes with the job (a fixed part).
				var cards := job.reference_parts.size()
				var n := cards + (1 if job.uses_part("timer555") else 0)
				# Coil jobs have no 555: sized like the steady jobs.
				var small := job.reference_parts.has("inductor")
				if job.reference_parts.has("transformer"):
					continue  # power supplies: any size (FREE_SIZE_FAMILIES)
				if boss:
					assert_eq(n, b.gen_value(b.analog_boss_parts if small else b.timing_boss_parts, tier))
					assert_eq(job.get_part_limit(b), cards, "Penny Pincher: not one placed part spare")
				elif small:
					assert_between(n, b.gen_value(b.analog_parts_min, tier), b.gen_value(b.analog_parts_max, tier))
				else:
					assert_between(n, b.gen_value(b.timing_parts_min, tier), b.gen_value(b.timing_parts_max, tier))


func test_every_family_appears() -> void:
	var seen: Dictionary = {}
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(60 + tier, all_families)
		for i in 40:
			var job := gen.generate(tier, false)
			var build: Array = job.get_meta("timing_reference")
			var has_555 := build.any(func(b: Array) -> bool: return b[0] == "555")
			var leds: Array = job.spec["checks"].filter(func(c: Dictionary) -> bool: return c.has("led"))
			var kind: String = job.spec["checks"][0]["kind"]
			if build.any(func(b: Array) -> bool: return b[0] == "xfmr"):
				seen["psu_zener" if build.any(func(b: Array) -> bool: return b[0] == "zener") else "psu"] = true
			elif build.any(func(b: Array) -> bool: return b[0] == "coil"):
				seen["coil"] = true
			elif build.any(func(b: Array) -> bool: return b[0] == "dff"):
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
	for b: BalanceDef in [balance, all_families]:
		for tier in range(1, balance.win_tier + 1):
			var gen := _gen(80 + tier, b)
			for i in SAMPLES:
				var job := gen.generate(tier, i % 4 == 0)
				assert_gte(_ctx(job).score, job.get_target_score(balance), "%s (%d parts)" % [job.id, job.reference_parts.size()])


func test_padding_never_earns_more_money() -> void:
	for b: BalanceDef in [balance, all_families]:
		for tier in range(1, balance.win_tier + 1):
			var gen := _gen(90 + tier, b)
			for i in 10:
				var job := gen.generate(tier, false)
				var lean := JobEconomy.total(JobEconomy.payout_breakdown(job, balance, _ctx(job).score, 2, 50))
				for k in range(1, 4):
					var padded := JobEconomy.total(JobEconomy.payout_breakdown(job, balance, _ctx(job, k).score, 2, 50))
					assert_lte(padded, lean, "%s + %d resistors" % [job.id, k])


## User decision: the 555 (and the flip-flop and counter) are Digital's.
func test_analog_mode_deals_no_555_or_chip_jobs() -> void:
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(40 + tier)
		gen.with_steady = true
		for i in 8:
			var job := gen.generate(tier, i % 4 == 0)
			for id: String in job.reference_parts:
				assert_false(id in ["timer555", "dff", "counter"], "%s uses %s" % [job.id, id])


## A Digital generator (truth tables + timed jobs).
func _digital(seed: int) -> TimingJobGenerator:
	var gen := _gen(seed)
	gen.with_steady = true
	gen.timed_mode = "digital"
	return gen


## User decision: Digital's clocked jobs come with the 555 on the canvas. It is part
## of the build (difficulty) but not a card: NEEDS, par and Penny Pincher leave it
## out, and it scores no chips; the minimal build still reaches the target.
func test_clocked_jobs_come_with_their_555() -> void:
	for tier in range(1, balance.win_tier + 1):
		var gen := _digital(70 + tier)
		gen.with_steady = false
		for i in 16:
			var boss := i % 4 == 0
			var job := gen.generate(tier, boss)
			assert_not_null(job)
			if job == null:
				continue
			var timers: Array = job.fixed_parts.filter(func(fp: Dictionary) -> bool: return fp["part"] == "timer555")
			assert_eq(timers.size(), 1, "%s has its 555 on the canvas" % job.id)
			assert_false(job.reference_parts.has("timer555"))
			assert_eq(job.par_parts, job.reference_parts.size())
			assert_eq(job.get_difficulty(balance), JobDef.level_of(job.effort(balance), balance.timing_difficulty_steps),
				"still on the 555 jobs' scale")
			var sch := job.create_schematic()
			assert_true(sch.parts.any(func(p: PlacedPart) -> bool: return p.def.id == "timer555" and p.fixed))
			assert_gte(_ctx(job).score, job.get_target_score(balance), "%s (%s)" % [job.id, ",".join(job.reference_parts)])
			if boss:
				assert_eq(job.get_part_limit(balance), job.reference_parts.size())


func test_digital_deals_truth_tables_and_timed_jobs() -> void:
	var gen := _digital(51)
	assert_eq(gen.tier_families(1), ["blinker", "led_delay"])
	assert_has(gen.tier_families(2), "two_speed")
	assert_has(gen.tier_families(3), "chaser")
	var kinds: Dictionary = {}
	for i in 30:
		var job := gen.generate(1, false)
		kinds[job.spec_type] = true
		if job.spec_type == "waveform":
			assert_true(job.uses_part("timer555"))
			assert_false(job.reference_parts.has("timer555"), "the 555 comes with the job, not as a card")
			var res := SpecChecker.check_waveform(job.spec, TimingJobGenerator.timing_readings(job))
			assert_true(res.passed, "%s: %s" % [job.id, res.message])
	assert_true(kinds.has("truth_table") and kinds.has("waveform"), "truth tables and timed jobs on one board: %s" % [kinds.keys()])
	for kind: String in kinds:
		assert_has(["truth_table", "waveform", "sequence"], kind, "Digital deals only its own kinds")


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
