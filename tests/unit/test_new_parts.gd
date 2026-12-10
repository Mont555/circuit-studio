extends GutTest
## The parts added after the mode split: PNP, N-MOSFET, LDR and thermistor, relay,
## the client's motor (AnalogSolver), the SR latch, multiplexer and shift register
## (DigitalSolver, and AnalogSolver for Hybrid), and the job families built on them.

var balance: BalanceDef = load("res://data/balance.tres")


func _def(id: String) -> PartDef:
	return PartLibrary.get_def(id)


## A circuit with a battery: + is node 0, − the reference.
func _circuit(volts: float = 9.0) -> AnalogSolver.Circuit:
	var c := AnalogSolver.Circuit.new()
	c.node_count = 1
	c.add("battery", 0, -1, volts, _def("battery"), 0)
	return c


func _node(c: AnalogSolver.Circuit) -> int:
	c.node_count += 1
	return c.node_count - 1


# --- PNP -------------------------------------------------------------------------

## + -> PNP (E) ; B on a signal source at `sig` volts; C -> 470 -> LED -> ground.
func _high_side(sig: float) -> AnalogSolver.Result:
	var c := _circuit(9.0)
	var b := _node(c)
	var col := _node(c)
	var a := _node(c)
	c.add("source", b, -1, sig, _def("signal"), 1)
	c.add("pnp", b, col, 0.0, _def("pnp"), 2, 0)
	c.add("resistor", col, a, 470.0, _def("resistor"), 3)
	c.add("led", a, -1, 0.0, _def("led"), 4)
	return AnalogSolver.solve_circuit(c)


func test_pnp_switches_the_high_side() -> void:
	var on := _high_side(0.0)
	# Saturated: (9 - 0.2 - 2) / (470 + 10 + 1).
	assert_almost_eq(on.current_of(4), 6.8 / 481.0, 1e-5, "base pulled low: the LED is lit")
	assert_gt(on.current_of(2), 0.0, "collector current flows E -> C")
	var off := _high_side(9.0)
	assert_almost_eq(off.current_of(4), 0.0, 1e-9, "base at the emitter: off")


func test_pnp_burns_past_its_current() -> void:
	var c := _circuit(9.0)
	var col := _node(c)
	c.add("pnp", -1, col, 0.0, _def("pnp"), 1, 0)  # base straight to ground
	c.add("resistor", col, -1, 10.0, _def("resistor"), 2)
	var res := AnalogSolver.solve_circuit(c)
	assert_true(res.burnt.has(1), "(9 - 0.2) / 11 is far past 500 mA")


# --- MOSFET ------------------------------------------------------------------------

## + -> motor (ohms) -> D; S to ground; G on a signal source at `gate` volts. `id`: the
## switch part (mosfet or npn).
func _motor(volts: float, ohms: float, gate: float, id: String = "mosfet") -> AnalogSolver.Result:
	var c := _circuit(volts)
	var g := _node(c)
	var d := _node(c)
	c.add("source", g, -1, gate, _def("signal"), 1)
	c.add(_def(id).sim_type, g, d, 0.0, _def(id), 2, -1)
	c.add("motor", 0, d, ohms, _def("motor"), 3)
	return AnalogSolver.solve_circuit(c)


func test_mosfet_switches_on_its_gate_voltage() -> void:
	var on := _motor(9.0, 12.0, 5.0)
	assert_almost_eq(on.current_of(3), 9.0 / 12.2, 1e-6, "on: the motor gets the battery through 0.2 ohm")
	assert_true(on.burnt.is_empty())
	var off := _motor(9.0, 12.0, 0.0)
	assert_almost_eq(off.current_of(3), 0.0, 1e-6)
	var under := _motor(9.0, 12.0, 1.5)
	assert_almost_eq(under.current_of(3), 0.0, 1e-6, "under its 2 V threshold it stays off")


func test_an_npn_cannot_drive_the_motor() -> void:
	var res := _motor(9.0, 12.0, 5.0, "npn")
	# The signal's base current only lets ~43 mA through: far from the motor's 740 mA.
	assert_lt(res.current_of(3), 0.1)


func test_mosfet_burns_past_its_voltage() -> void:
	var c := AnalogSolver.Circuit.new()
	c.node_count = 2
	c.add("battery", 0, -1, 100.0, _def("battery"), 0)
	c.add("nmos", -1, 1, 0.0, _def("mosfet"), 1, -1)  # gate grounded: off
	c.add("motor", 0, 1, 1000.0, _def("motor"), 2)
	var res := AnalogSolver.solve_circuit(c)
	assert_true(res.burnt.has(1), "100 V across an off MOSFET rated 60 V")


# --- Sensors -----------------------------------------------------------------------

func test_sensor_resistance_slides_with_the_amount() -> void:
	var ldr := _def("ldr")
	assert_almost_eq(AnalogSolver.sensor_ohms(ldr, 0.0), ldr.series_resistance, 1e-6, "dark")
	assert_almost_eq(AnalogSolver.sensor_ohms(ldr, 1.0), ldr.low_resistance, 1e-6, "full light")
	assert_almost_eq(AnalogSolver.sensor_ohms(ldr, 0.5), sqrt(ldr.series_resistance * ldr.low_resistance), 1e-3)
	assert_lt(AnalogSolver.sensor_ohms(_def("thermistor"), 0.8), AnalogSolver.sensor_ohms(_def("thermistor"), 0.2),
		"an NTC thermistor drops as it warms")


## Battery + (net 0) -> 10k (net 2) -> sensor -> − (net 1): every sensor reads the
## LIGHT / HEAT amount by name.
func test_sensors_read_the_surroundings() -> void:
	for id: String in ["ldr", "thermistor"]:
		var nl := Netlist.from_parts([["battery", "", 0, 1], ["resistor", "", 0, 2], [id, "", 2, 1]])
		nl.entries[0]["value"] = 9.0
		nl.entries[1]["value"] = 10000.0
		var env: String = AnalogSolver.SENSOR_ENV[id]
		var lo := AnalogSolver.solve(nl, {env: 0.2})
		var hi := AnalogSolver.solve(nl, {env: 0.8})
		var r_lo := AnalogSolver.sensor_ohms(_def(id), 0.2)
		assert_almost_eq(lo.volts_of_net(2), 9.0 * r_lo / (10000.0 + r_lo), 1e-6, id)
		assert_lt(hi.volts_of_net(2), lo.volts_of_net(2), "%s: more %s, less resistance" % [id, env])


# --- Relay -------------------------------------------------------------------------

## + -> series ohms -> coil (A1 A2) -> ground; contact COM on +, NO -> motor -> ground.
func _relay(series: float) -> AnalogSolver.Result:
	var c := _circuit(9.0)
	var a1 := _node(c)
	var no := _node(c)
	c.add("resistor", 0, a1, series, _def("resistor"), 1)
	var rel := c.add("relay", a1, -1, 0.0, _def("relay"), 2, 0)
	rel.pins = PackedInt32Array([a1, -1, 0, no])
	c.add("motor", no, -1, 100.0, _def("motor"), 3)
	return AnalogSolver.solve_circuit(c)


func test_relay_closes_on_its_pull_in_current() -> void:
	var on := _relay(10.0)  # 9 / 160 = 56 mA through the coil
	assert_almost_eq(on.current_of(3), 9.0 / 100.05, 1e-4, "contact closed: the motor runs")
	var off := _relay(1000.0)  # 9 / 1150 = 7.8 mA: under its 20 mA
	assert_almost_eq(off.current_of(3), 0.0, 1e-9, "too little coil current: open")


# --- Logic chips ---------------------------------------------------------------------

func test_mux_picks_an_input() -> void:
	var nl := Netlist.from_parts([["input", "A", 0], ["input", "B", 1], ["input", "S", 2], ["output", "Y", 3],
		["mux", "", 0, 1, 2, 3]])
	for r in 8:
		var a := (r >> 2) & 1
		var b := (r >> 1) & 1
		var s := r & 1
		var res := DigitalSolver.solve(nl, {"A": a, "B": b, "S": s})
		assert_eq(res.value_of(3), b if s == 1 else a, "A=%d B=%d S=%d" % [a, b, s])
	var unknown := DigitalSolver.solve(Netlist.from_parts([["input", "A", 0], ["mux", "", 0, 0, 1, 2]]), {"A": 1})
	assert_eq(unknown.value_of(2), DigitalSolver.HIGH, "a floating S doesn't matter when both inputs agree")


func test_sr_latch_remembers() -> void:
	# Rows: S, R, Y (Q) / Z (/Q). Set, hold, reset, hold, set, both (R wins).
	var rows := [[1, 0, 1, 0], [0, 0, 1, 0], [0, 1, 0, 1], [0, 0, 0, 1], [1, 0, 1, 0], [1, 1, 0, 1]]
	var spec := {"inputs": ["S", "R"], "clock": "", "outputs": ["Y", "Z"], "rows": rows}
	var nl := Netlist.from_parts([["input", "S", 0], ["input", "R", 1], ["output", "Y", 2], ["output", "Z", 3],
		["srlatch", "", 0, 1, 2, 3]])
	var res := SpecChecker.check("sequence", spec, nl)
	assert_true(res.passed, res.message)


func test_shift_register_delays_by_its_taps() -> void:
	var a: Array[int] = [1, 0, 1, 1, 0, 0, 1, 0]
	var rows: Array = []
	for r in a.size():
		rows.append([a[r], a[r - 1] if r >= 1 else 0, a[r - 4] if r >= 4 else 0])
	var spec := {"inputs": ["A"], "clock": "CLK", "outputs": ["Y", "Z"], "rows": rows}
	var nl := Netlist.from_parts([["input", "CLK", 0], ["input", "A", 1], ["output", "Y", 2], ["output", "Z", 3],
		["shiftreg", "", 1, 0, 2, 4, 5, 3]])
	var res := SpecChecker.check("sequence", spec, nl)
	assert_true(res.passed, res.message)


## Hybrid: the chips run off the battery like the gates.
func test_chips_in_the_analog_solver() -> void:
	var c := _circuit(5.0)
	var a := _node(c)
	var b := _node(c)
	var s := _node(c)
	var y := _node(c)
	c.add("source", a, -1, 0.0, _def("signal"), 1)
	c.add("source", b, -1, 5.0, _def("signal"), 2)
	c.add("source", s, -1, 5.0, _def("signal"), 3)
	var mux := c.add("mux", a, y, 0.0, _def("mux"), 4)
	mux.pins = PackedInt32Array([a, b, s, y])
	var q := _node(c)
	var qn := _node(c)
	var latch := c.add("srlatch", b, -1, 0.0, _def("srlatch"), 5, q)
	latch.pins = PackedInt32Array([b, a, q, qn])  # S high, R low: set
	var res := AnalogSolver.solve_circuit(c)
	assert_almost_eq(res.volts_at_node(y), 5.0, 0.01, "S high picks D1 (5 V)")
	assert_almost_eq(res.volts_at_node(q), 5.0, 0.01, "the latch is set")
	assert_almost_eq(res.volts_at_node(qn), 0.0, 0.01)


func test_chips_power_off_the_battery() -> void:
	var ed := SchematicEditor.new()
	ed.load_job(_lesson_free_job())
	ed.place_part(_def("srlatch"), Vector2i(10, 10))
	var loose: Array = ed.loose_pins()["fixed"]
	assert_true(loose.all(func(lp: Dictionary) -> bool: return int(lp["pin"]) != 0),
		"with a chip on the canvas the battery's + counts as used")


func _lesson_free_job() -> JobDef:
	var job := JobDef.new()
	job.spec_type = "analog"
	job.fixed_parts = [{"part": "battery", "pos": Vector2i(0, 0), "label": "5V", "value": 5.0}]
	return job


# --- Job families --------------------------------------------------------------------

## Jobs of an analog family at `tier`, from many tries at every size.
func _analog_jobs(family: String, tier: int, seed: int, want_jobs: int = 6) -> Array[JobDef]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var gen := AnalogJobGenerator.new(balance, rng)
	var out: Array[JobDef] = []
	for attempt in 400:
		for want in range(1, 8):
			var job := gen._try_family(family, tier, false, want, true)
			if job != null:
				out.append(job)
		if out.size() >= want_jobs:
			break
	return out


func test_new_analog_families_pass_with_their_own_builds() -> void:
	for family: String in AnalogJobGenerator.VERIFIED_FAMILIES:
		for tier in [1, 2, 3]:
			var jobs := _analog_jobs(family, tier, 500 + tier)
			assert_gt(jobs.size(), 0, "%s jobs at tier %d" % [family, tier])
			for job: JobDef in jobs:
				var res := SpecChecker.check_analog(job.spec, AnalogJobGenerator.reference_readings(job))
				assert_true(res.passed, "%s %s: %s" % [family, job.spec, res.message])
				assert_eq(job.par_parts, job.reference_parts.size())


func test_sensor_jobs_read_the_room_not_a_signal() -> void:
	for family: String in ["sensor_divider", "night_light", "heat_alarm"]:
		for job: JobDef in _analog_jobs(family, 2, 31):
			assert_true(SpecChecker.is_env(job.spec), "%s reads LIGHT or HEAT" % family)
			assert_false(job.fixed_parts.any(func(fp: Dictionary) -> bool: return fp["part"] == "signal"),
				"%s has no SIG terminal" % family)
			var sensor := "ldr" if str(job.spec["signal"]["label"]) == "LIGHT" else "thermistor"
			assert_true(job.reference_parts.has(sensor), "%s: the player places the %s" % [family, sensor])
			assert_eq(SpecChecker.level_name(job.spec, 0).split(" ").size(), 2, "named levels")


func test_motor_jobs_come_with_the_motor() -> void:
	for family: String in ["motor_switch", "relay_motor"]:
		for job: JobDef in _analog_jobs(family, 2, 41):
			var motors := job.fixed_parts.filter(func(fp: Dictionary) -> bool: return fp["part"] == "motor")
			assert_eq(motors.size(), 1, "%s: one motor" % family)
			assert_gt(float(motors[0]["value"]), 0.0)
			var mains := job.fixed_parts.any(func(fp: Dictionary) -> bool: return fp["part"] == "mains")
			assert_eq(mains, family == "relay_motor", "%s: mains only for the relay job" % family)
	for job: JobDef in _analog_jobs("relay_motor", 2, 42, 1):
		assert_eq(Array(job.reference_parts), ["npn", "relay"])
		assert_gt(float(job.spec["aux_mains"]), 0.0)


## The relay job's point: a transistor straight in the mains loop burns.
func test_relay_job_needs_the_relay() -> void:
	var job: JobDef = _analog_jobs("relay_motor", 2, 43, 1)[0]
	# A copy of the job wired the wrong way: the motor's N side into an NPN on SIG.
	var wrong := job.duplicate() as JobDef
	var motor := 0.0
	for b: Array in job.get_meta("analog_reference"):
		if b[0] == "motor":
			motor = float(b[3])
	var build: Array = [["npn", "s", "N", "0"], ["motor", "L", "N", motor, "MOTOR"]]
	wrong.set_meta("analog_reference", build)
	var res := SpecChecker.check_analog(wrong.spec, AnalogJobGenerator.reference_readings(wrong))
	assert_false(res.passed, "an NPN can't switch the mains motor")


func test_chip_families_pass_with_their_own_builds() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var gen := JobGenerator.new(balance, rng)
	var found := {"latch": 0, "shift4": 0, "select": 0}
	for i in 300:
		var latch := gen._try_latch(1, false, true)
		var shift := gen._try_sequence("shift4", 1, false, true)
		var sel := gen._try_select(2, false, true)
		for job: JobDef in [latch, shift, sel]:
			if job == null:
				continue
			var fam := "latch" if job.reference_parts.has("srlatch") else ("shift4" if job.reference_parts.has("shiftreg") else "select")
			found[fam] += 1
			var build: Array = job.get_meta("chip_reference", job.get_meta("sequence_reference", []))
			var res := SpecChecker.check_job(job, Netlist.from_parts(build))
			assert_true(res.passed, "%s: %s" % [fam, res.message])
	for f: String in found:
		assert_gt(int(found[f]), 0, "%s jobs dealt (%s)" % [f, found])


func test_select_jobs_beat_gates_with_the_mux() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 78
	var gen := JobGenerator.new(balance, rng)
	var sizes: PackedInt32Array = JobGenerator._sizes(3, JobGenerator.all_gates())["size"]
	var seen := 0
	for i in 200:
		var job := gen._try_select(2, false, true)
		if job == null:
			continue
		seen += 1
		assert_true(job.reference_parts.has("mux"))
		var f := 0
		var rows: Array = job.spec["rows"]
		for r in rows.size():
			f |= int(rows[r][3]) << r
		assert_gt(sizes[f], job.par_parts, "gates alone need more parts than the mux build")
	assert_gt(seen, 0)


func test_latch_jobs_have_no_clock() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 79
	var gen := JobGenerator.new(balance, rng)
	for i in 50:
		var job := gen._try_latch(1, false, true)
		if job == null:
			continue
		assert_eq(str(job.spec["clock"]), "")
		assert_false(job.fixed_parts.any(func(fp: Dictionary) -> bool: return fp["label"] == "CLK"))


func test_digital_board_deals_chip_jobs() -> void:
	var b := balance.duplicate() as BalanceDef
	b.chip_share = PackedFloat32Array([1.0])
	var seen: Dictionary = {}
	for tier in [1, 2, 3]:
		var rng := RandomNumberGenerator.new()
		rng.seed = 90 + tier
		var gen := TimingJobGenerator.new(b, rng)
		gen.timed_mode = "digital"
		for i in 20:
			var job := gen.generate(tier, false)
			for id: String in ["srlatch", "shiftreg", "mux"]:
				if job.reference_parts.has(id):
					seen[id] = true
	for id: String in ["srlatch", "shiftreg", "mux"]:
		assert_true(seen.has(id), "%s jobs on the Digital board (%s)" % [id, seen.keys()])
