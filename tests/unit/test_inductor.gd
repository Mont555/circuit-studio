extends GutTest
## Inductors (AnalogSolver / TransientSolver) and the flyback coil jobs: the winding
## in a DC solve, the RL rise over time, the switch-off kick that burns an
## unprotected transistor (and the flyback diode that saves it), the coil check and
## the generated coil jobs.

var balance: BalanceDef = load("res://data/balance.tres")


func _def(id: String) -> PartDef:
	return PartLibrary.get_def(id)


## Battery (9 V) -> R -> inductor -> ground. {"circuit", "coil": part id, "r": ohms}.
func _rl(r: float, henries: float) -> Dictionary:
	var c := AnalogSolver.Circuit.new()
	c.node_count = 2
	c.add("battery", 0, -1, 9.0, _def("battery"), 0)
	c.add("resistor", 0, 1, r, _def("resistor"), 1)
	c.add("inductor", 1, -1, henries, _def("inductor"), 2)
	return {"circuit": c, "coil": 2}


## SIG switches an NPN that drives a coil: + -> 220 R -> coil -> collector, with a
## flyback diode across the coil if `diode`. SIG: 0 V, 5 V from 0.05 s, 0 V from
## 0.3 s. {"circuit", "sources", "coil", "npn"}.
func _switched_coil(diode: bool) -> Dictionary:
	var c := AnalogSolver.Circuit.new()
	c.node_count = 4  # 0 = +, 1 = coil top, 2 = collector, 3 = SIG
	c.add("battery", 0, -1, 9.0, _def("battery"), 0)
	c.add("resistor", 0, 1, 220.0, _def("resistor"), 1)
	c.add("inductor", 1, 2, 0.1, _def("inductor"), 2)
	c.add("npn", 3, 2, 0.0, _def("npn"), 3, -1)
	var sig := c.add("source", 3, -1, 0.0, _def("signal"), 4)
	if diode:
		c.add("diode", 2, 1, 0.0, _def("diode"), 5)
	return {"circuit": c, "sources": [[sig, [[0.0, 0.0], [0.05, 5.0], [0.3, 0.0]]]], "coil": 2, "npn": 3}


func test_dc_inductor_is_its_winding() -> void:
	var rl := _rl(100.0, 1.0)
	var res := AnalogSolver.solve_circuit(rl["circuit"])
	var winding := _def("inductor").series_resistance
	assert_almost_eq(res.current_of(rl["coil"]), 9.0 / (100.0 + winding), 1e-6)


func test_rl_current_rises_with_the_time_constant() -> void:
	var rl := _rl(100.0, 1.0)
	var total := 100.0 + _def("inductor").series_resistance
	var tau := 1.0 / total
	var dt := tau / 200.0
	var tr := TransientSolver.run_circuit(rl["circuit"], tau * 6.0, dt)
	assert_true(tr.solved, tr.error)
	var i := tr.current_series(rl["coil"])
	var final := 9.0 / total
	assert_almost_eq(i[0], final * (1.0 - exp(-dt / tau)), final * 0.01, "starts from nothing")
	assert_almost_eq(i[199], final * (1.0 - exp(-1.0)), final * 0.01, "63% after one time constant")
	assert_almost_eq(i[i.size() - 1], final, final * 0.01, "then levels off")


func test_switching_a_coil_off_without_a_flyback_diode_burns_the_transistor() -> void:
	var s := _switched_coil(false)
	var tr := TransientSolver.run_circuit(s["circuit"], 0.5, 0.002, s["sources"])
	assert_true(tr.kicked.has(s["npn"]), "the switch-off spike")
	assert_true(tr.burnt.has(s["npn"]))
	# Before the switch-off nothing burnt: the spike did it.
	var s2 := _switched_coil(false)
	var early := TransientSolver.run_circuit(s2["circuit"], 0.25, 0.002, s2["sources"])
	assert_true(early.burnt.is_empty(), "switching on is harmless")


func test_flyback_diode_saves_the_transistor() -> void:
	var s := _switched_coil(true)
	var tr := TransientSolver.run_circuit(s["circuit"], 0.5, 0.002, s["sources"])
	assert_true(tr.burnt.is_empty(), "the diode carries the coil's current on")
	var i := tr.current_series(s["coil"])
	var on := (9.0 - _def("npn").saturation_voltage) / (220.0 + _def("inductor").series_resistance + AnalogSolver.SAT_RESISTANCE)
	assert_almost_eq(i[int(0.25 / 0.002)], on, on * 0.02, "pulled in while SIG is high")
	assert_lt(absf(i[i.size() - 1]), 0.0005, "and let go after")


func test_units_henries() -> void:
	assert_eq(Units.henries(0.047), "47mH")
	assert_eq(Units.henries(1.0), "1H")


func test_coil_check_messages() -> void:
	var c := {"kind": "coil", "min": 0.02, "max": 0.03, "off_max": 0.0005, "t_on": 0.1, "t_off": 0.5}
	assert_eq(SpecChecker.coil_measure(c, PackedFloat64Array(), 0.01)["message"], "There's no coil: place an inductor.")
	var wave := PackedFloat64Array()
	for k in 80:
		var t := (k + 1) * 0.01
		wave.append(0.025 if t >= 0.1 else 0.0)  # never lets go
	var m := SpecChecker.coil_measure(c, wave, 0.01)
	assert_false(m["ok"])
	assert_string_contains(m["message"], "stays on")
	for k in wave.size():
		if (k + 1) * 0.01 >= 0.5:
			wave[k] = 0.0
	m = SpecChecker.coil_measure(c, wave, 0.01)
	assert_true(m["ok"], m["message"])
	assert_almost_eq(float(m["value"]), 0.025, 1e-9)


## Generated coil jobs: the reference passes, and without its flyback diode it fails
## with the flyback hint.
func test_generated_coil_jobs_need_the_flyback_diode() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var gen := TimingJobGenerator.new(balance, rng)
	var found := 0
	for i in 200:
		var job: JobDef = gen._try_timing("coil", 2 + i % 2, false, 4 + i % 3, true)
		if job == null:
			continue
		found += 1
		assert_true(job.reference_parts.has("inductor") and job.reference_parts.has("diode"))
		assert_eq(job.spec_type, "waveform")
		var ok := SpecChecker.check_waveform(job.spec, TimingJobGenerator.timing_readings(job))
		assert_true(ok.passed, "%s: %s" % [job.id, ok.message])
		var build: Array = job.get_meta("timing_reference")
		job.set_meta("timing_reference", build.filter(func(b: Array) -> bool: return b[0] != "diode"))
		var bad := SpecChecker.check_waveform(job.spec, TimingJobGenerator.timing_readings(job))
		assert_false(bad.passed, "%s passes without its diode" % job.id)
		assert_string_contains(bad.message, "flyback")
		if found >= 6:
			break
	assert_gt(found, 0, "coil jobs generated")


func test_coil_jobs_are_dealt_in_analog_runs() -> void:
	var seen := false
	for seed in range(1, 80):
		var rng := RandomNumberGenerator.new()
		rng.seed = seed
		var gen := TimingJobGenerator.new(balance, rng)
		var job := gen.generate(2 + seed % 2, false)
		if job != null and (job.spec["checks"] as Array).any(func(c: Dictionary) -> bool: return c["kind"] == "coil"):
			seen = true
			assert_true((job.spec["signal"] as Dictionary).has("pulse"), "SIG pulses")
			assert_true(job.fixed_parts.any(func(fp: Dictionary) -> bool: return fp["part"] == "signal"), "a SIG terminal")
			break
	assert_true(seen, "a coil job in tiers 2-3")
