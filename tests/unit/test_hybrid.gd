extends GutTest
## Hybrid mode: logic gates as AnalogSolver parts, input rows (spec "logic"), and
## HybridJobGenerator's crossover jobs.

const SAMPLES := 16

var balance: BalanceDef = load("res://data/balance.tres")


func _gen(seed: int) -> HybridJobGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	return HybridJobGenerator.new(balance, rng)


## Battery (5 V) apart, switches A and B straight onto an AND gate's inputs, then
## gate -> R -> LED -> ground.
func _and_led(ohms: float) -> Schematic:
	var sch := Schematic.new()
	var bat := sch.add_part_by_id("battery", Vector2i(0, 0))
	bat.value = 5.0
	bat.fixed = true
	sch.add_part_by_id("ground", Vector2i(0, 4))
	for k in 2:
		var s := sch.add_part_by_id("signal", Vector2i(10, 10 + 2 * k))
		s.label = ["A", "B"][k]
		s.value = 5.0
	sch.add_part_by_id("and", Vector2i(10, 10))
	var x := 14
	if ohms > 0.0:
		var r := sch.add_part_by_id("resistor", Vector2i(14, 11))
		r.value = ohms
		x = 18
	var led := sch.add_part_by_id("led", Vector2i(x, 11))
	led.label = "LED"
	sch.add_part_by_id("ground", Vector2i(x + 4, 11))
	return sch


func _and_spec() -> Dictionary:
	var checks: Array = []
	for row in 4:
		if row == 3:
			checks.append({"kind": "led", "led": "LED", "min": 0.008, "max": 0.012, "level": row})
		else:
			checks.append({"kind": "led", "led": "LED", "min": 0.0, "max": 0.0005, "level": row, "off": true})
	return {"supply": 5.0, "checks": checks,
		"logic": {"inputs": ["A", "B"], "rows": [[0.0, 0.0], [0.0, 5.0], [5.0, 0.0], [5.0, 5.0]], "analog": []}}


func test_gate_drives_an_led_through_a_resistor() -> void:
	var nl := Netlist.build(_and_led(240.0))
	var res := SpecChecker.check("analog", _and_spec(), nl)
	assert_true(res.passed, res.message)
	# (5 V - 2 V) / (240 + LED 10 + gate 50 ohms) = 10 mA, only with A and B high.
	var rd := SpecChecker.analog_readings(_and_spec(), nl)
	assert_almost_eq(float(rd["states"][3]["leds"]["LED"]), 0.010, 1e-4)
	assert_almost_eq(float(rd["states"][1]["leds"]["LED"]), 0.0, 1e-6)


func test_gate_burns_without_a_resistor() -> void:
	var nl := Netlist.build(_and_led(0.0))
	var res := SpecChecker.check("analog", _and_spec(), nl)
	assert_false(res.passed)
	assert_false(res.burnt.is_empty(), "60 ohms from a gate: 50 mA, past its 25 mA")


func test_wrong_row_names_the_inputs() -> void:
	var spec := _and_spec()
	(spec["checks"] as Array)[1] = {"kind": "led", "led": "LED", "min": 0.008, "max": 0.012, "level": 1}
	var res := SpecChecker.check("analog", spec, Netlist.build(_and_led(240.0)))
	assert_false(res.passed)
	assert_string_contains(res.message, "A=0 B=1")


func test_gate_chain_settles() -> void:
	# NOT -> NOT -> NOT from a high input: low out, every iteration of the solve.
	var c := AnalogSolver.Circuit.new()
	c.node_count = 5
	c.add("battery", 0, -1, 5.0, PartLibrary.get_def("battery"), 0)
	c.add("source", 1, -1, 5.0, PartLibrary.get_def("signal"), 1)
	for k in 3:
		var g := c.add("not", 1 + k, 2 + k, 0.0, PartLibrary.get_def("not"), 2 + k)
		g.pins = PackedInt32Array([1 + k, 2 + k])
	var res := AnalogSolver.solve_circuit(c)
	assert_true(res.solved)
	assert_almost_eq(res.volts_at_node(2), 0.0, 1e-6)
	assert_almost_eq(res.volts_at_node(3), 5.0, 1e-6)
	assert_almost_eq(res.volts_at_node(4), 0.0, 1e-6)


## Gates run off the battery without supply pins: with one on the canvas the
## battery's + is in use, so an LED hung off a gate doesn't leave TEST blocked.
func test_battery_plus_powers_the_gates() -> void:
	var job := JobDef.new()
	job.spec_type = "analog"
	job.spec = _and_spec()
	job.fixed_parts = [{"part": "battery", "pos": Vector2i(0, 0), "label": "5V", "value": 5.0},
		{"part": "signal", "pos": Vector2i(10, 10), "label": "A", "value": 5.0},
		{"part": "signal", "pos": Vector2i(10, 12), "label": "B", "value": 5.0},
		{"part": "led", "pos": Vector2i(18, 11), "label": "LED"}]
	var editor := SchematicEditor.new(job)
	var sch := editor.schematic
	sch.add_part_by_id("ground", Vector2i(0, 4))
	sch.add_part_by_id("resistor", Vector2i(14, 11)).value = 240.0
	sch.add_part_by_id("ground", Vector2i(22, 11))
	editor._refresh()
	assert_false(editor.can_test(), "no gate yet: the battery's + is loose")
	sch.add_part_by_id("and", Vector2i(10, 10))
	editor._refresh()
	assert_true(editor.can_test(), "the AND gate draws on the battery")
	assert_true(SpecChecker.check_job(job, editor.netlist).passed)


## Board cards say in words when an output is on (rows as "AB" bits).
func test_when_text_reads_like_words() -> void:
	var ab := ["A", "B"]
	var cases := {
		["11"]: "A AND B ARE ON",
		["00"]: "A AND B ARE OFF",
		["10"]: "A IS ON AND B IS OFF",
		["01", "10", "11"]: "A OR B IS ON",
		["00", "01", "10"]: "A OR B IS OFF",
		["00", "01", "11"]: "A IS OFF OR B IS ON",
		["01", "10"]: "A AND B DIFFER",
		["00", "11"]: "A AND B MATCH",
	}
	for rows: Array in cases:
		var typed: Array[String] = []
		typed.assign(rows)
		assert_eq(BoardPanel.when_text(ab, typed), cases[rows], str(rows))
	var sig: Array[String] = ["11"]
	assert_eq(BoardPanel.when_text(["A", "SIG"], sig, ["SIG"]), "A IS ON AND SIG IS HIGH")
	var sig_or: Array[String] = ["01", "10", "11"]
	assert_eq(BoardPanel.when_text(["A", "SIG"], sig_or, ["SIG"]), "A IS ON OR SIG IS HIGH")


# --- Generator ---------------------------------------------------------------------

func _jobs(seed: int) -> Array[JobDef]:
	var out: Array[JobDef] = []
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(seed + tier)
		for i in SAMPLES:
			var job := gen.generate(tier, i % 4 == 0)
			assert_not_null(job, "tier %d" % tier)
			if job != null:
				out.append(job)
	return out


func test_reference_build_meets_spec() -> void:
	for job: JobDef in _jobs(10):
		var res := SpecChecker.check_analog(job.spec, AnalogJobGenerator.reference_readings(job))
		assert_true(res.passed, "%s %s: %s %s" % [job.id, job.spec, res.message, job.get_meta("analog_reference")])
		assert_lte(job.reference_parts.size(), balance.hand_size, "fits in a hand")
		assert_true(job.spec.has("logic"))
		assert_eq(job.get_difficulty(balance), JobDef.level_of(job.effort(balance), balance.hybrid_difficulty_steps))


func test_every_family_appears() -> void:
	var seen: Dictionary = {}
	for job: JobDef in _jobs(20):
		var ins: Array = job.spec["logic"]["inputs"]
		if ins.has("SIG"):
			seen["threshold"] = true
		elif job.reference_parts.has("npn"):
			seen["logic_driver"] = true
		elif (job.spec["checks"] as Array).any(func(c: Dictionary) -> bool: return c.get("led", "") == "LED2"):
			seen["logic_leds"] = true
		else:
			seen["logic_led"] = true
	for f: String in HybridJobGenerator.HYBRID_FAMILIES:
		assert_true(seen.has(f), "%s dealt: %s" % [f, seen.keys()])


## A gate alone can't light the LED (it burns) or drive the LOAD; in threshold jobs
## SIG never reaches a gate's logic level on its own.
func test_jobs_need_both_sides() -> void:
	for job: JobDef in _jobs(30):
		var ids := Array(job.reference_parts)
		assert_true(ids.any(func(id: String) -> bool: return PartLibrary.get_def(id).category == "logic"), "%s has gates" % job.id)
		assert_true(ids.has("resistor"), "%s has a resistor" % job.id)
		var logic: Dictionary = job.spec["logic"]
		if (logic["analog"] as Array).has("SIG"):
			var k: int = (logic["inputs"] as Array).find("SIG")
			for row: Array in logic["rows"]:
				assert_lt(float(row[k]), float(job.spec["supply"]) / 2.0, "SIG stays under a gate's threshold")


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
	for job: JobDef in _jobs(40):
		assert_gte(_ctx(job).score, job.get_target_score(balance), "%s (%s)" % [job.id, ",".join(job.reference_parts)])


func test_padding_never_earns_more_money() -> void:
	for job: JobDef in _jobs(50):
		var lean := JobEconomy.total(JobEconomy.payout_breakdown(job, balance, _ctx(job).score, 2, 50))
		for k in range(1, 4):
			var padded := JobEconomy.total(JobEconomy.payout_breakdown(job, balance, _ctx(job, k).score, 2, 50))
			assert_lte(padded, lean, "%s + %d resistors" % [job.id, k])


# --- Run -----------------------------------------------------------------------------

func test_hybrid_run() -> void:
	var run := RunState.new(balance, 9, [], [], [], "hybrid")
	assert_eq(run.mode, "hybrid")
	for job: JobDef in run.board:
		assert_true(job.spec.has("logic"), "Hybrid deals crossover jobs")
	var ids: Array = RunState.drawer_parts("hybrid").map(func(d: PartDef) -> String: return d.id)
	for id: String in ["and", "xor", "not", "resistor", "npn", "opamp", "ground"]:
		assert_has(ids, id)
	# User decision: every part of both sides shows (greyed when not in hand).
	for id: String in ["timer555", "dff", "counter", "capacitor", "zener"]:
		assert_has(ids, id)
	assert_true(run._gadget_pool.any(func(d: GadgetDef) -> bool: return d.id == "resistor_tin"))
	assert_false(run._gadget_pool.any(func(d: GadgetDef) -> bool: return d.id == "logic_probe"))


func test_hybrid_unlocks_with_an_analog_win() -> void:
	Progress.use_path("user://test_progress_hybrid.cfg")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_progress_hybrid.cfg"))
	Progress.debug_override = false
	assert_false(Progress.is_unlocked("hybrid"))
	assert_eq(Progress.record_win("digital"), ["analog"] as Array[String])
	assert_false(Progress.is_unlocked("hybrid"))
	assert_eq(Progress.record_win("analog"), ["hybrid"] as Array[String])
	assert_true(Progress.is_unlocked("hybrid"))
	Progress.debug_override = null
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_progress_hybrid.cfg"))
	Progress.use_path(Progress.PATH)
