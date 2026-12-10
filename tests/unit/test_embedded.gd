extends GutTest
## Embedded mode: EmbeddedJobGenerator's microcontroller jobs, code par and token
## limits, flash capacity and its payout, and the mode in a run.

const SAMPLES := 10

var balance: BalanceDef = load("res://data/balance.tres")
## Every family in every tier, any difficulty: to reach each family's builds.
var every: BalanceDef


func before_all() -> void:
	every = balance.duplicate() as BalanceDef
	var all := ",".join(EmbeddedJobGenerator.EMBEDDED_FAMILIES)
	every.embedded_families = PackedStringArray([all, all, all])
	every.tier_difficulty_min = PackedInt32Array([1])
	every.tier_difficulty_max = PackedInt32Array([5])
	every.boss_difficulty_min = PackedInt32Array([1])
	every.boss_difficulty_max = PackedInt32Array([5])


func _gen(seed: int, b: BalanceDef = null) -> EmbeddedJobGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	return EmbeddedJobGenerator.new(b if b != null else balance, rng)


## Jobs are dealt once per seed and balance and shared (each runs its reference).
var _cache: Dictionary = {}


func _jobs(seed: int, b: BalanceDef = null) -> Array[JobDef]:
	var key := "%d|%s" % [seed, b != null]
	if not _cache.has(key):
		_cache[key] = _deal(seed, b)
	return _cache[key]


func _deal(seed: int, b: BalanceDef) -> Array[JobDef]:
	var out: Array[JobDef] = []
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(seed + tier, b)
		for i in SAMPLES:
			var job := gen.generate(tier, i % 4 == 0)
			assert_not_null(job, "tier %d job %d" % [tier, i])
			if job != null:
				out.append(job)
	return out


## The family a job was dealt from (its flavor family is not kept on the job).
static func _family(job: JobDef) -> String:
	var sketch := str(job.get_meta("embedded_sketch", ""))
	if job.spec_type == "waveform" and sketch.contains("heat"):
		return "thermostat"
	if sketch.contains("analogWrite"):
		return "dimmer"
	if job.spec_type == "waveform":
		return "traffic" if sketch.contains("digitalWrite(5") else "blink"
	if sketch.contains("analogRead"):
		return "sensor"
	if job.reference_parts.has("npn"):
		return "driver"
	return "switch_leds" if sketch.contains("digitalWrite(4") else "switch_led"


func test_every_job_comes_with_its_chip() -> void:
	for job: JobDef in _jobs(2):
		assert_true(job.uses_part("mcu"), job.id)
		assert_false(job.reference_parts.has("mcu"), "the chip comes with the job, not as a card")
		assert_gt(job.par_tokens, 0)
		assert_eq(CCompiler.compile(str(job.get_meta("embedded_sketch"))).size, job.par_tokens)


func test_reference_builds_meet_their_spec() -> void:
	var seen: Dictionary = {}
	for job: JobDef in _jobs(1, every):
		var res := EmbeddedJobGenerator.reference_result(job)
		assert_true(res.passed, "%s (%s): %s" % [job.id, _family(job), res.message])
		seen[_family(job)] = true
	for f: String in EmbeddedJobGenerator.EMBEDDED_FAMILIES:
		assert_true(seen.has(f), "%s dealt: %s" % [f, seen.keys()])


func test_jobs_fit_the_hand() -> void:
	for job: JobDef in _jobs(2):
		assert_lte(job.reference_parts.size(), balance.hand_size)


## A pin can't drive the LOAD (it would burn): the driver job needs its transistor.
func test_driver_needs_a_transistor() -> void:
	var chip := PartLibrary.get_def("mcu")
	var found := false
	for job: JobDef in _jobs(1, every):
		if _family(job) != "driver":
			continue
		found = true
		var load := 0.0
		for fp: Dictionary in job.fixed_parts:
			if fp.get("label", "") == AnalogJobGenerator.LOAD_LABEL:
				load = float(fp["value"])
		assert_gt(balance.embedded_supply / (load + AnalogSolver.DIGITAL_OUT_R), chip.max_current)
	assert_true(found)


## SIG's two levels sit on one side of half the battery: digitalRead reads them the
## same, so the sensor job takes analogRead.
func test_sensor_levels_need_analog_read() -> void:
	var found := false
	for job: JobDef in _jobs(1, every):
		if _family(job) != "sensor":
			continue
		found = true
		var half := balance.embedded_supply / 2.0
		var levels: Array = []
		for row: Array in job.spec["logic"]["rows"]:
			levels.append(float(row[1]))
		assert_eq(levels.min() < half, levels.max() < half, "%s: %s" % [job.id, levels])
	assert_true(found)


func _ctx(job: JobDef, tokens: int, extra_parts: int = 0) -> ScoreContext:
	var ctx := ScoreContext.new()
	ctx.job = job
	ctx.passed = true
	ctx.accuracy = 1.0
	ctx.test_number = 1
	ctx.crossings = 1
	ctx.code_tokens = tokens
	var parts: Array[PlacedPart] = []
	for id: String in job.reference_parts:
		parts.append(PlacedPart.new(PartLibrary.get_def(id)))
	for k in extra_parts:
		parts.append(PlacedPart.new(PartLibrary.get_def("resistor")))
	ctx.set_parts(parts)
	return Scorer.tally(ctx, [], balance)


func test_minimal_build_reaches_target_first_try() -> void:
	for job: JobDef in _jobs(2):
		assert_gte(_ctx(job, job.par_tokens).score, job.get_target_score(balance),
			"%s (%s, %d tokens)" % [job.id, ",".join(job.reference_parts), job.par_tokens])


func test_padding_and_long_code_never_earn_more() -> void:
	for job: JobDef in _jobs(2):
		var lean := _ctx(job, job.par_tokens).score
		assert_lt(_ctx(job, job.par_tokens + 1).score, lean, "code over par loses Lean code")
		for k in range(1, 3):
			assert_lte(_ctx(job, job.par_tokens, k).score, lean, "%s + %d parts" % [job.id, k])


func test_lean_code_event() -> void:
	var job := _jobs(2)[0]
	var events: Array = _ctx(job, job.par_tokens).events.map(func(e: Dictionary) -> String: return str(e["source"]))
	assert_has(events, "lean_code")


func test_bosses_limit_parts_and_tokens() -> void:
	for job: JobDef in _jobs(2):
		if job.is_boss:
			assert_eq(job.part_limit, job.par_parts)
			assert_eq(job.token_limit, job.par_tokens)


func test_difficulty_counts_the_code() -> void:
	var job := _jobs(2)[0]
	var without := job.duplicate() as JobDef
	without.par_tokens = 0
	assert_gt(job.effort(balance), without.effort(balance))


# --- The job session: code, flash, limits -------------------------------------------

func _session(job: JobDef, gadgets: Array = []) -> JobSession:
	var s := JobSession.new(balance)
	s.money = 100
	s.start(job)
	s.gadgets = gadgets
	return s


func _chip(s: JobSession) -> PlacedPart:
	for p: PlacedPart in s.editor.schematic.parts:
		if p.def.id == "mcu":
			return p
	return null


func test_code_must_build_and_fit_before_a_test() -> void:
	var job := _jobs(2)[1]
	var s := _session(job)
	assert_string_contains(s.code_problem(), "no code yet")
	s.editor.set_code(_chip(s), "void loop() { digitalWrite(3, HIGH) }")
	assert_string_contains(s.code_problem(), "expected ';'")
	s.editor.set_code(_chip(s), str(job.get_meta("embedded_sketch")))
	assert_eq(s.code_problem(), "")
	# A program bigger than the flash won't upload.
	var big := "void loop() {\n" + "\tdelay(100000);\n".repeat(30) + "}\n"
	assert_gt(CCompiler.compile(big).flash_bytes, balance.embedded_flash_bytes)
	s.editor.set_code(_chip(s), big)
	assert_string_contains(s.code_problem(), "flash holds %d B" % balance.embedded_flash_bytes)
	assert_false(s.can_test())


func test_flash_expansion_adds_bytes() -> void:
	var def: GadgetDef = load("res://data/gadgets/flash_expansion.tres")
	var g: Gadget = def.instantiate()
	var s := _session(_jobs(2)[0], [g])
	assert_eq(s.flash_capacity(), balance.embedded_flash_bytes + int(def.params["bytes"]))


func test_boss_token_limit_blocks_long_code() -> void:
	var gen := _gen(130)
	var job := gen.generate(1, true)
	var s := _session(job)
	s.editor.set_code(_chip(s), str(job.get_meta("embedded_sketch")))
	assert_eq(s.code_problem(), "")
	s.editor.set_code(_chip(s), str(job.get_meta("embedded_sketch")) + "\nint spare;\n")
	assert_string_contains(s.code_problem(), "Code limit")


func test_free_flash_pays() -> void:
	var job := _jobs(2)[0]
	var free := balance.embedded_flash_bonus_bytes * 3 + 5
	var lines := JobEconomy.payout_breakdown(job, balance, job.get_target_score(balance), 0, 0, [], free)
	var flash := lines.filter(func(l: Dictionary) -> bool: return l["id"] == "free_flash")
	assert_eq(flash.size(), 1)
	assert_eq(int(flash[0]["amount"]), 3 * balance.embedded_flash_bonus)
	var none := JobEconomy.payout_breakdown(job, balance, job.get_target_score(balance), 0, 0)
	assert_true(none.all(func(l: Dictionary) -> bool: return l["id"] != "free_flash"), "no chip, no line")


# --- The mode -------------------------------------------------------------------------

func test_embedded_run() -> void:
	var run := RunState.new(balance, 7, [], [], [], "embedded")
	assert_eq(run.mode, "embedded")
	for job: JobDef in run.board:
		assert_gt(job.par_tokens, 0, "Embedded deals chip jobs")
	var ids: Array = RunState.drawer_parts("embedded").map(func(d: PartDef) -> String: return d.id)
	for id: String in ["mcu", "resistor", "npn", "led", "ground"]:
		assert_has(ids, id)
	assert_false(run.shop_parts.has(PartLibrary.get_def("mcu")), "the chip comes with the job")
	assert_false(balance.start_deck("embedded").has("mcu"))
	assert_true(run._gadget_pool.any(func(d: GadgetDef) -> bool: return d.id == "flash_expansion"))


func test_embedded_unlocks_by_winning_hybrid() -> void:
	assert_eq(Progress.UNLOCKED_BY["embedded"], "hybrid")


func test_chip_crash_explains_the_failed_test() -> void:
	var job := _jobs(2)[0]
	var tr := TransientSolver.Result.new()
	tr.chip_errors = {3: "line 2: division by zero"}
	assert_eq(SpecChecker.chip_error({"transient": tr}), "line 2: division by zero")
	assert_eq(SpecChecker.chip_error({}), "")
	assert_not_null(job)


# --- Dimmer and thermostat ------------------------------------------------------------

## A job dealt from `family` (every family on offer, any difficulty).
func _job_of(family: String) -> JobDef:
	var b := every.duplicate() as BalanceDef
	b.embedded_families = PackedStringArray([family, family, family])
	return _gen(200, b).generate(2, false)


## The job's reference build with another sketch on the chip.
static func _with_sketch(job: JobDef, sketch: String) -> SpecResult:
	var copy := job.duplicate(true) as JobDef
	var key := "timing_reference" if job.spec_type == "waveform" else "analog_reference"
	var build: Array = (job.get_meta(key) as Array).duplicate(true)
	for b: Array in build:
		if b[0] == "mcu":
			b[1] = sketch
	copy.set_meta(key, build)
	return EmbeddedJobGenerator.reference_result(copy)


func test_dimmer_needs_pwm() -> void:
	var job := _job_of("dimmer")
	assert_not_null(job)
	assert_true(EmbeddedJobGenerator.reference_result(job).passed)
	# Pin on or off with the switch: full when it should be dim.
	var plain := _with_sketch(job, "void loop() { digitalWrite(3, HIGH); }")
	assert_false(plain.passed, "a plain digitalWrite can't dim")
	assert_gt(int(job.spec.get("code_effort", 0)), 0)


func test_thermostat_needs_memory() -> void:
	var job := _job_of("thermostat")
	assert_not_null(job)
	assert_true(EmbeddedJobGenerator.reference_result(job).passed)
	var sig: Dictionary = job.spec["signal"]
	assert_eq((sig["steps"] as Array).size(), 5, "cold, mid, hot, mid, cold")
	# A sketch without memory: on below the middle reading, so mid is always the same.
	var mid_counts := roundi(float(sig["levels"][1]) / balance.embedded_supply * 1023.0)
	for cut: int in [mid_counts - 100, mid_counts + 100]:
		var r := _with_sketch(job, "void loop() { digitalWrite(3, analogRead(0) < %d); }" % cut)
		assert_false(r.passed, "no memory, cut at %d: %s" % [cut, r.message])
	# The fixed SIG part starts at the first step.
	var has_sig := job.fixed_parts.any(func(fp: Dictionary) -> bool: return fp["part"] == "signal")
	assert_true(has_sig)


## The state check reads each phase after its settle time.
func test_state_check() -> void:
	var c := {"kind": "state", "led": "L", "phases": [[0.0, 0.2, true], [0.2, 0.4, false]], "settle": 0.05}
	var on_off := PackedFloat64Array()
	for k in 40:
		on_off.append(0.01 if k < 21 else 0.0)  # steps of 0.01 s; turns off a step late
	var e := SpecChecker._state_entry(c, {"leds": {"L": on_off}}, 0.01)
	assert_true(e["ok"], e["message"])
	var stuck := PackedFloat64Array()
	stuck.resize(40)
	stuck.fill(0.01)
	var bad := SpecChecker._state_entry(c, {"leds": {"L": stuck}}, 0.01)
	assert_false(bad["ok"])
	assert_string_contains(bad["message"], "wants OFF")
