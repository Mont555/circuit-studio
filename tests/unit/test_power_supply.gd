extends GutTest
## Mains, transformers and the power supply jobs: the transformer's ratio and
## winding resistance, the mains sine over time, a half-wave supply smoothing with
## more capacitance, a schematic drawn on the canvas matching the generator's own
## run of the same build, the "dc" check, and the generated psu / psu_zener jobs
## (their minimal builds pass; without a diode, smoothing or the Zener they fail).

var balance: BalanceDef = load("res://data/balance.tres")


func _def(id: String) -> PartDef:
	return PartLibrary.get_def(id)


func _spec(check: Dictionary = {}) -> Dictionary:
	var dt := 1.0 / (_def("mains").frequency * balance.psu_steps_per_cycle)
	var checks: Array = [] if check.is_empty() else [check]
	return {"supply": 20.0, "mains": {"volts": 230.0, "hz": _def("mains").frequency}, "duration": 0.4, "dt": dt,
		"checks": checks}


## Runs a TimingJobGenerator build on the mains.
func _run(build: Array) -> Dictionary:
	var job := JobDef.new()
	job.spec = _spec()
	job.set_meta("timing_reference", build)
	return TimingJobGenerator.timing_readings(job)


func _half_wave(vs: float, caps: int, farads: float, load: float) -> Array:
	var b: Array = [["xfmr", "L", "0", "a", "0", vs], ["diode", "a", "o"]]
	for i in caps:
		b.append(["cap", "o", "0", farads])
	b.append(["load", "o", "0", load, "LOAD"])
	b.append(["probe", "o", "", "OUT"])
	return b


func _dc(readings: Dictionary) -> Dictionary:
	var c := {"kind": "dc", "probe": "OUT", "target": 0.0, "tol": INF, "ripple": INF, "t_from": balance.psu_settle}
	return SpecChecker.dc_measure(c, readings["probes"]["OUT"], float(_spec()["dt"]))


func test_transformer_steps_down_with_its_winding_resistance() -> void:
	# A DC solve sees the mains at its RMS volts: the secondary gives its rated volts.
	var c := AnalogSolver.Circuit.new()
	c.node_count = 2
	c.add("mains", 0, -1, 230.0, _def("mains"), 0)
	var xf := c.add("transformer", 0, -1, 12.0, _def("transformer"), 1, 1)
	xf.pins = PackedInt32Array([0, -1, 1, -1])
	c.add("resistor", 1, -1, 110.0, _def("resistor"), 2)
	var r := AnalogSolver.solve_circuit(c)
	assert_true(r.solved, r.error)
	var rw := _def("transformer").series_resistance
	assert_almost_eq(r.current_of(1), 12.0 / (110.0 + rw), 1e-6, "secondary current")
	assert_almost_eq(r.volts_at_node(1), 12.0 * 110.0 / (110.0 + rw), 1e-6)
	# The mains supplies the same power: the primary draws the current scaled down.
	assert_almost_eq(r.current_of(0), 12.0 / 230.0 * 12.0 / (110.0 + rw), 1e-6, "primary current")


func test_mains_is_a_sine() -> void:
	var c := AnalogSolver.Circuit.new()
	c.node_count = 1
	c.add("mains", 0, -1, 230.0, _def("mains"), 0)
	c.add("resistor", 0, -1, 10000.0, _def("resistor"), 1)
	var dt := 0.0005
	var tr := TransientSolver.run_circuit(c, 0.04, dt)
	var v := tr.node_series(0)
	var peak := 0.0
	for x: float in v:
		peak = maxf(peak, absf(x))
	assert_almost_eq(peak, 230.0 * sqrt(2.0), 0.5, "peak = RMS x sqrt 2")
	assert_almost_eq(v[9], 230.0 * sqrt(2.0) * sin(TAU * 50.0 * 0.005), 1e-6, "a quarter cycle in")
	assert_lt(v[29], 0.0, "negative in the second half")


func test_half_wave_supply_smooths_with_more_capacitance() -> void:
	var bare := _dc(_run(_half_wave(12.0, 0, 0.0, 1000.0)))
	var one := _dc(_run(_half_wave(12.0, 1, 0.00047, 1000.0)))
	var two := _dc(_run(_half_wave(12.0, 2, 0.00047, 1000.0)))
	var peak := 12.0 * sqrt(2.0) - 0.7
	assert_gt(float(bare["ripple"]), peak * 0.9, "no smoothing: pulses")
	assert_almost_eq(float(one["value"]), peak, 1.5, "smoothed near the peak")
	assert_lt(float(one["ripple"]), 0.1 * peak)
	assert_lt(float(two["ripple"]), float(one["ripple"]) * 0.65, "twice the capacitance, about half the ripple")


func test_schematic_supply_matches_the_reference_run() -> void:
	var sch := Schematic.new()
	var mains := sch.add_part(_def("mains"), Vector2i(0, 0))
	mains.value = 230.0
	mains.label = "MAINS"
	var xf := sch.add_part(_def("transformer"), Vector2i(4, 0))
	xf.value = 12.0
	sch.add_part(_def("diode"), Vector2i(10, 1))
	var cap := sch.add_part(_def("capacitor"), Vector2i(14, 4))
	cap.value = 0.00047
	var load := sch.add_part(_def("resistor"), Vector2i(20, 4))
	load.value = 1000.0
	load.label = "LOAD"
	var probe := sch.add_part(_def("probe"), Vector2i(26, 1))
	probe.label = "OUT"
	sch.add_wire([Vector2i(0, 0), Vector2i(2, 0), Vector2i(2, 1), Vector2i(4, 1)])  # L -> P1
	sch.add_wire([Vector2i(0, 4), Vector2i(4, 4), Vector2i(4, 3)])  # N -> P2
	sch.add_wire([Vector2i(8, 1), Vector2i(10, 1)])  # S1 -> diode
	sch.add_wire([Vector2i(0, 4), Vector2i(0, 8), Vector2i(30, 8)])  # ground rail
	sch.add_wire([Vector2i(8, 3), Vector2i(9, 3), Vector2i(9, 8)])  # S2 -> ground
	sch.add_wire([Vector2i(14, 1), Vector2i(26, 1)])  # OUT
	sch.add_wire([Vector2i(14, 1), Vector2i(14, 4)])  # OUT -> capacitor
	sch.add_wire([Vector2i(20, 1), Vector2i(20, 4)])  # OUT -> LOAD
	sch.add_wire([Vector2i(18, 4), Vector2i(18, 8)])
	sch.add_wire([Vector2i(24, 4), Vector2i(24, 8)])
	var drawn := _dc(SpecChecker.waveform_readings(_spec(), Netlist.build(sch)))
	var ref := _dc(_run(_half_wave(12.0, 1, 0.00047, 1000.0)))
	assert_almost_eq(float(drawn["value"]), float(ref["value"]), 0.01)
	assert_almost_eq(float(drawn["ripple"]), float(ref["ripple"]), 0.01)


func test_dc_check_messages() -> void:
	var c := {"kind": "dc", "probe": "OUT", "target": 12.0, "tol": 0.5, "ripple": 0.4, "t_from": 0.1}
	var trace := PackedFloat64Array()
	for k in 100:
		trace.append(0.0 if k < 9 else (12.0 if k % 2 == 0 else 11.8))
	var m := SpecChecker.dc_measure(c, trace, 0.01)
	assert_true(m["ok"], m["message"])
	assert_almost_eq(float(m["ripple"]), 0.2, 1e-9, "only after t_from")
	c["target"] = 9.0
	assert_string_contains(SpecChecker.dc_measure(c, trace, 0.01)["message"], "averages")
	c["target"] = 12.0
	c["ripple"] = 0.1
	assert_string_contains(SpecChecker.dc_measure(c, trace, 0.01)["message"], "ripples")


## A generator's jobs of `family` at `tier`: up to `count`.
func _jobs(family: String, tier: int, count: int) -> Array[JobDef]:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11 + tier
	var gen := TimingJobGenerator.new(balance, rng)
	var out: Array[JobDef] = []
	for i in 120:
		var job: JobDef = gen._try_timing(family, tier, false, -1, true)
		if job != null:
			out.append(job)
			if out.size() >= count:
				break
	return out


func _check(job: JobDef, build: Array) -> SpecResult:
	job.set_meta("timing_reference", build)
	return SpecChecker.check_waveform(job.spec, TimingJobGenerator.timing_readings(job))


func test_generated_power_supplies_need_their_parts() -> void:
	var jobs := _jobs("psu", 1, 4)
	jobs.append_array(_jobs("psu", 3, 3))
	assert_gt(jobs.size(), 3, "power supply jobs generated")
	for job: JobDef in jobs:
		assert_true(job.spec.has("mains"))
		assert_eq(job.fixed_parts[0]["part"], "mains")
		assert_true(job.reference_parts.has("transformer"))
		var build: Array = job.get_meta("timing_reference")
		var ok := _check(job, build)
		assert_true(ok.passed, "%s: %s %s" % [job.id, ok.message, build])
		var caps := build.filter(func(b: Array) -> bool: return b[0] == "cap")
		var fewer := build.duplicate()
		fewer.erase(caps[0])
		assert_false(_check(job, fewer).passed, "%s passes with a capacitor less" % job.id)
		assert_false(_check(job, build.filter(func(b: Array) -> bool: return b[0] != "diode")).passed, "no diode")
		job.set_meta("timing_reference", build)


func test_generated_regulated_supplies_need_the_zener() -> void:
	var jobs := _jobs("psu_zener", 3, 3)
	assert_gt(jobs.size(), 0, "regulated supply jobs generated")
	for job: JobDef in jobs:
		assert_true(job.reference_parts.has("zener"))
		var build: Array = job.get_meta("timing_reference")
		var ok := _check(job, build)
		assert_true(ok.passed, "%s: %s %s" % [job.id, ok.message, build])
		assert_false(_check(job, build.filter(func(b: Array) -> bool: return b[0] != "zener")).passed, "no Zener")


func test_power_supply_levels() -> void:
	for job: JobDef in _jobs("psu", 1, 3):
		var caps := job.reference_parts.count("capacitor")
		assert_eq(job.get_difficulty(balance), caps, "one level per capacitor")
	for job: JobDef in _jobs("psu_zener", 3, 2):
		assert_gte(job.get_difficulty(balance), 4)


func test_power_supplies_are_dealt_in_analog_runs() -> void:
	var seen := false
	for seed in range(1, 60):
		var rng := RandomNumberGenerator.new()
		rng.seed = seed
		var gen := TimingJobGenerator.new(balance, rng)
		var job := gen.generate(1, false)
		if job != null and job.spec.has("mains"):
			seen = true
			assert_eq(job.get_difficulty(balance), 1, "tier 1: EASY")
			break
	assert_true(seen, "a power supply in tier 1")
