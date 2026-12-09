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
	for id: String in job.reference_parts:
		parts.append(PlacedPart.new(PartLibrary.get_def(id)))
	for k in extra:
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
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(30 + tier)
		for i in 20:
			var job := gen.generate(tier, false)
			var lean := JobEconomy.total(JobEconomy.payout_breakdown(job, balance, _ctx(job).score, 2, 50))
			for k in range(1, 5):
				var padded := JobEconomy.total(JobEconomy.payout_breakdown(job, balance, _ctx(job, k).score, 2, 50))
				assert_lte(padded, lean, "%s + %d resistors" % [job.id, k])


func test_analog_run() -> void:
	var run := RunState.new(balance, 9, [], [], [], "analog")
	assert_eq(run.mode, "analog")
	for job: JobDef in run.board:
		assert_eq(job.spec_type, "analog")
	var ids: Array = RunState.drawer_parts("analog").map(func(d: PartDef) -> String: return d.id)
	assert_eq(ids, ["diode", "led", "npn", "opamp", "pot", "resistor", "zener", "ground"], "every analog part from the start (no unlock tiers)")
	for d: GadgetDef in run._gadget_pool:
		assert_ne(d.id, "logic_probe")
	run.start(5, "logic")
	for job: JobDef in run.board:
		assert_eq(job.spec_type, "truth_table")
	for d: GadgetDef in run._gadget_pool:
		assert_ne(d.id, "resistor_tin")


func test_analog_gadgets() -> void:
	var tin := (load("res://data/gadgets/resistor_tin.tres") as GadgetDef).instantiate()
	assert_true(tin.keeps_part(PartLibrary.get_def("resistor")))
	assert_false(tin.keeps_part(PartLibrary.get_def("led")))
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

# --- Transistor / op-amp families ----------------------------------------------------

func test_active_families_need_their_part() -> void:
	var gen := _gen(60)
	gen.owned_parts.assign(["led", "resistor"])
	var fams := gen.tier_families(3)
	for f: String in ["led_switch", "amplifier", "comparator"]:
		assert_false(fams.has(f), "%s needs a part the deck lacks" % f)
	gen.owned_parts.assign(["npn", "resistor"])
	fams = gen.tier_families(3)
	assert_true(fams.has("led_switch"))
	assert_false(fams.has("amplifier"))
	gen.owned_parts.clear()
	assert_true(gen.tier_families(3).has("comparator"), "no deck: every family")


func test_active_families_appear_and_use_a_signal() -> void:
	var gen := _gen(61)
	var seen := {"npn": 0, "amplifier": 0, "comparator": 0}
	for i in 120:
		var job := gen.generate(3, false)
		var first: Dictionary = job.spec["checks"][0]
		if first["kind"] == "power":
			continue  # power stages: test_power_jobs_*
		if job.reference_parts.has("npn"):
			seen["npn"] += 1
		elif job.reference_parts.has("opamp"):
			seen["comparator" if is_zero_approx(float(first["target"])) else "amplifier"] += 1
		else:
			continue
		assert_true(job.spec.has("signal"), "%s drives SIG" % job.id)
		var has_sig := false
		for fp: Dictionary in job.fixed_parts:
			if fp["part"] == "signal":
				has_sig = true
		assert_true(has_sig, "%s has a SIG terminal" % job.id)
	for k: String in seen:
		assert_gt(int(seen[k]), 0, "%s jobs generated (%s)" % [k, seen])


func test_led_switch_reference_needs_the_transistor() -> void:
	var gen := _gen(62)
	var found := 0
	for i in 80:
		var job := gen.generate(2, false)
		if not job.reference_parts.has("npn") or job.reference_parts.has("opamp"):  # LED switches only
			continue
		found += 1
		var rd := AnalogJobGenerator.reference_readings(job)
		var states: Array = rd["states"]
		assert_eq(states.size(), 2)
		assert_lt(float(states[0]["leds"]["LED"]), balance.analog_off_ma / 1000.0, "dark at SIG 0 V")
		var on := float(states[1]["leds"]["LED"])
		var check: Dictionary = job.spec["checks"][1]
		assert_between(on, float(check["min"]), float(check["max"]), "lit at SIG high")
	assert_gt(found, 0)


func test_starting_deck_deals_active_jobs() -> void:
	# The starting deck holds NPN and op-amp cards, so their jobs come from tier 1.
	var run := RunState.new(balance, 9, [], [], [], "analog")
	assert_true(run.deck.card_types().has("npn"))
	assert_true(run.deck.card_types().has("opamp"))
	var seen := 0
	for i in 15:
		run.board_rerolled = false
		run._deal_board()
		for job: JobDef in run.board:
			if job.spec.has("signal"):
				seen += 1
	assert_gt(seen, 0, "LED switch jobs dealt at tier 1")


# --- Zener families ----------------------------------------------------------------

func test_zener_families_need_the_zener() -> void:
	var gen := _gen(70)
	gen.owned_parts.assign(["led", "resistor"])
	assert_false(gen.tier_families(1).has("zener_ref"))
	assert_false(gen.tier_families(2).has("zener_led"))
	gen.owned_parts.assign(["zener", "resistor"])
	assert_true(gen.tier_families(1).has("zener_ref"))
	assert_true(gen.tier_families(2).has("zener_led"))


## Zener jobs at tiers 1 and 2: SIG swings, OUT holds the breakdown voltage.
func _zener_jobs(tier: int, seed: int) -> Array[JobDef]:
	var gen := _gen(seed)
	var out: Array[JobDef] = []
	for i in 150:
		var job := gen.generate(tier, false)
		if job.reference_parts.has("zener"):
			out.append(job)
	return out


func test_zener_jobs_appear_and_hold_their_voltage() -> void:
	for tier: int in [1, 2]:
		var jobs := _zener_jobs(tier, 71 + tier)
		assert_gt(jobs.size(), 0, "Zener jobs at tier %d" % tier)
		for job: JobDef in jobs:
			assert_true(job.spec.has("signal"), "%s drives SIG" % job.id)
			var rd := AnalogJobGenerator.reference_readings(job)
			assert_true(SpecChecker.check_analog(job.spec, rd).passed, "%s: reference passes" % job.id)
			var levels: Array = job.spec["signal"]["levels"]
			assert_gt(float(levels[1]), float(levels[0]))
			if tier == 2:
				assert_true(job.spec["checks"].any(func(c: Dictionary) -> bool: return c["kind"] == "led"), "%s also lights an LED" % job.id)


func test_divider_cannot_fake_a_zener_reference() -> void:
	var jobs := _zener_jobs(1, 75)
	assert_gt(jobs.size(), 0)
	var sig_r := PartLibrary.get_def("signal").series_resistance
	for job: JobDef in jobs:
		var levels: Array = job.spec["signal"]["levels"]
		var target := float(job.spec["checks"][0]["target"])
		# A resistor from SIG to ground tuned to the low level: V = SIG x R / (R + Rsig).
		var s0 := float(levels[0])
		var r := sig_r * target / (s0 - target)
		var fake := job.duplicate()
		fake.set_meta("analog_reference", [["r", "s", "0", r], ["probe", "s", "", "OUT"]])
		var res := SpecChecker.check_analog(job.spec, AnalogJobGenerator.reference_readings(fake))
		assert_false(res.passed, "%s: a divider drifts with SIG" % job.id)


# --- Power families ------------------------------------------------------------------

func _power_jobs(tier: int, seed: int, n: int = 150) -> Array[JobDef]:
	var gen := _gen(seed)
	var out: Array[JobDef] = []
	for i in n:
		var job := gen.generate(tier, false)
		if job.spec["checks"].any(func(c: Dictionary) -> bool: return c["kind"] == "power"):
			out.append(job)
	return out


func _load_of(job: JobDef) -> Dictionary:
	for fp: Dictionary in job.fixed_parts:
		if fp.get("label", "") == AnalogJobGenerator.LOAD_LABEL:
			return fp
	return {}


func test_power_jobs_appear_at_every_tier_and_pass() -> void:
	for tier in range(1, 4):
		var jobs := _power_jobs(tier, 80 + tier)
		assert_gt(jobs.size(), 0, "power jobs at tier %d" % tier)
		for job: JobDef in jobs:
			var load := _load_of(job)
			assert_false(load.is_empty(), "%s has a fixed LOAD" % job.id)
			assert_eq(load.get("part", ""), "resistor")
			var res := SpecChecker.check_analog(job.spec, AnalogJobGenerator.reference_readings(job))
			assert_true(res.passed, "%s %s: %s" % [job.id, job.spec, res.message])


func test_power_stages_need_the_transistor() -> void:
	var jobs: Array[JobDef] = []
	jobs.append_array(_power_jobs(2, 90))
	jobs.append_array(_power_jobs(3, 91))
	var stages := 0
	for job: JobDef in jobs:
		if not job.reference_parts.has("opamp"):
			continue
		stages += 1
		assert_true(job.reference_parts.has("npn"), "%s: an NPN carries the load current" % job.id)
		# The same circuit without the transistor (op-amp output straight on the
		# emitter node, feedback kept) overloads the op-amp.
		var no_npn: Array = []
		for b: Array in job.get_meta("analog_reference"):
			if b[0] == "npn":
				continue
			var entry := b.duplicate()
			if entry[0] == "opamp":
				entry[3] = "e"
			no_npn.append(entry)
		var fake := job.duplicate()
		fake.set_meta("analog_reference", no_npn)
		var res := SpecChecker.check_analog(job.spec, AnalogJobGenerator.reference_readings(fake))
		assert_false(res.passed, "%s: op-amp alone" % job.id)
		assert_false(res.burnt.is_empty(), "%s: the op-amp overheats" % job.id)
	assert_gt(stages, 0, "power buffer / power amp jobs generated")


func test_power_stage_families_need_both_parts() -> void:
	var gen := _gen(92)
	gen.owned_parts.assign(["opamp", "resistor"])
	assert_false(gen.tier_families(2).has("power_buffer"))
	assert_false(gen.tier_families(3).has("power_amp"))
	gen.owned_parts.assign(["opamp", "npn", "resistor"])
	assert_true(gen.tier_families(2).has("power_buffer"))
	assert_true(gen.tier_families(3).has("power_amp"))
