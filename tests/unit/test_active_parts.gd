extends GutTest
## AnalogSolver's NPN transistor, op-amp and signal source models, and analog specs
## checked at several signal levels. Hand-worked numbers use the part .tres values:
## NPN Vbe 0.7 V, base 100 Ω, gain 100, Vce(sat) 0.2 V (+ 1 Ω); SIG internal 10 kΩ.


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


## + -> Rc -> collector; SIG (volts) -> base; emitter to ground. NPN is part 3.
func _switch(rc: float, sig_volts: float) -> Dictionary:
	var c := _circuit()
	var col := _node(c)
	var base := _node(c)
	c.add("resistor", 0, col, rc, _def("resistor"), 1)
	c.add("source", base, -1, sig_volts, _def("signal"), 2)
	c.add("npn", base, col, 0.0, _def("npn"), 3, -1)
	return {"res": AnalogSolver.solve_circuit(c), "col": col}


func test_npn_saturates_when_driven_hard() -> void:
	var s := _switch(1000.0, 5.0)
	var res: AnalogSolver.Result = s["res"]
	# Base current 4.3 V / 10.1k = 0.43 mA could carry 43 mA; the 1k allows 8.8 mA.
	assert_almost_eq(res.current_of(3), 8.8 / 1001.0, 1e-5)
	assert_almost_eq(res.volts_at_node(s["col"]), 0.2 + 8.8 / 1001.0, 1e-4)


func test_npn_active_amplifies_base_current() -> void:
	var s := _switch(100.0, 1.0)
	var res: AnalogSolver.Result = s["res"]
	var ib := 0.3 / 10100.0
	assert_almost_eq(res.current_of(3), 100.0 * ib, 1e-6)
	assert_almost_eq(res.volts_at_node(s["col"]), 9.0 - 100.0 * 100.0 * ib, 1e-4)


func test_npn_off_without_base_drive() -> void:
	var s := _switch(1000.0, 0.0)
	var res: AnalogSolver.Result = s["res"]
	assert_almost_eq(res.current_of(3), 0.0, 1e-9)
	assert_almost_eq(res.volts_at_node(s["col"]), 9.0, 1e-4)


func test_npn_burns_over_its_collector_limit() -> void:
	var c := _circuit()
	var col := _node(c)
	var base := _node(c)
	c.add("resistor", 0, col, 10.0, _def("resistor"), 1)
	c.add("resistor", 0, base, 100.0, _def("resistor"), 2)
	c.add("npn", base, col, 0.0, _def("npn"), 3, -1)
	var res := AnalogSolver.solve_circuit(c)
	assert_almost_eq(res.current_of(3), 8.8 / 11.0, 1e-4)
	assert_true(res.burnt.has(3))


## SIG (volts) on +; feedback Rf out -> −, Rg − -> ground. Op-amp is part 2.
func _non_inverting(sig_volts: float, rf: float, rg: float) -> Dictionary:
	var c := _circuit()
	var s := _node(c)
	var m := _node(c)
	var o := _node(c)
	c.add("source", s, -1, sig_volts, _def("signal"), 1)
	c.add("opamp", s, m, 0.0, _def("opamp"), 2, o)
	c.add("resistor", o, m, rf, _def("resistor"), 3)
	c.add("resistor", m, -1, rg, _def("resistor"), 4)
	return {"res": AnalogSolver.solve_circuit(c), "out": o}


func test_opamp_non_inverting_gain() -> void:
	var s := _non_inverting(1.0, 2000.0, 1000.0)
	assert_almost_eq((s["res"] as AnalogSolver.Result).volts_at_node(s["out"]), 3.0, 1e-3)


func test_opamp_output_clamps_to_the_battery() -> void:
	var s := _non_inverting(2.0, 10000.0, 1000.0)  # wants 22 V from a 9 V battery
	assert_almost_eq((s["res"] as AnalogSolver.Result).volts_at_node(s["out"]), 9.0, 1e-6)


## SIG on +, a 1k/1k divider (4.5 V) on −: a comparator.
func _comparator(sig_volts: float) -> float:
	var c := _circuit()
	var s := _node(c)
	var t := _node(c)
	var o := _node(c)
	c.add("source", s, -1, sig_volts, _def("signal"), 1)
	c.add("resistor", 0, t, 1000.0, _def("resistor"), 2)
	c.add("resistor", t, -1, 1000.0, _def("resistor"), 3)
	c.add("opamp", s, t, 0.0, _def("opamp"), 4, o)
	return AnalogSolver.solve_circuit(c).volts_at_node(o)


func test_opamp_comparator_swings_rail_to_rail() -> void:
	assert_almost_eq(_comparator(6.0), 9.0, 1e-6)
	assert_almost_eq(_comparator(3.0), 0.0, 1e-6)


func test_signal_source_has_internal_resistance() -> void:
	var c := _circuit()
	var s := _node(c)
	c.add("source", s, -1, 5.0, _def("signal"), 1)
	c.add("resistor", s, -1, 10000.0, _def("resistor"), 2)
	var res := AnalogSolver.solve_circuit(c)
	assert_almost_eq(res.volts_at_node(s), 2.5, 1e-4)
	assert_almost_eq(res.current_of(1), 2.5e-4, 1e-7)


## A real schematic: SIG -> op-amp buffer (− wired to OUT) -> OUT probe.
func _buffer_schematic() -> Schematic:
	var sch := Schematic.new()
	var bat := sch.add_part_by_id("battery", Vector2i(0, 0))
	bat.value = 9.0
	bat.fixed = true
	sch.add_part_by_id("ground", Vector2i(0, 4))
	var sig := sch.add_part_by_id("signal", Vector2i(10, 10))
	sig.label = "SIG"
	sig.fixed = true
	sch.add_part_by_id("opamp", Vector2i(10, 10))
	sch.add_wire([Vector2i(10, 12), Vector2i(10, 14), Vector2i(16, 14), Vector2i(16, 11), Vector2i(14, 11)])
	var probe := sch.add_part_by_id("probe", Vector2i(14, 11))
	probe.label = "OUT"
	return sch


func _spec(t0: float, t1: float) -> Dictionary:
	return {"supply": 9.0, "signal": {"label": "SIG", "levels": [1.0, 2.5]}, "checks": [
		{"kind": "voltage", "probe": "OUT", "target": t0, "tol": 0.05, "level": 0},
		{"kind": "voltage", "probe": "OUT", "target": t1, "tol": 0.05, "level": 1}]}


func test_spec_is_checked_at_each_signal_level() -> void:
	var nl := Netlist.build(_buffer_schematic())
	var ok := SpecChecker.check("analog", _spec(1.0, 2.5), nl)
	assert_true(ok.passed, ok.message)
	assert_eq(ok.checks.size(), 2)
	assert_almost_eq(float(ok.checks[0]["value"]), 1.0, 1e-3)
	assert_almost_eq(float(ok.checks[1]["value"]), 2.5, 1e-3)
	var bad := SpecChecker.check("analog", _spec(1.0, 3.0), nl)
	assert_false(bad.passed)
	assert_true(bad.message.begins_with("With SIG at 2.5 V"), bad.message)


func test_readings_show_the_last_level_on_the_canvas() -> void:
	var nl := Netlist.build(_buffer_schematic())
	var rd := SpecChecker.analog_readings(_spec(1.0, 2.5), nl)
	assert_eq((rd["states"] as Array).size(), 2)
	assert_almost_eq(float(rd["probes"]["OUT"]), 2.5, 1e-3)


# --- Op-amp output limit and power checks ------------------------------------------

## Op-amp follower (+ on SIG, − on OUT) driving a 47 Ω load straight from its output.
func test_opamp_burns_driving_a_heavy_load() -> void:
	var c := _circuit(9.0)
	var s := _node(c)
	var out := _node(c)
	c.add("source", s, -1, 3.0, _def("signal"), 1)
	c.add("opamp", s, out, 0.0, _def("opamp"), 2, out)
	c.add("resistor", out, -1, 47.0, _def("resistor"), 3)
	var res := AnalogSolver.solve_circuit(c)
	assert_true(res.burnt.has(2), "3 V / 47 Ω = 64 mA, over the op-amp's 20 mA")


## The same load through an NPN emitter follower inside the loop: the op-amp only
## supplies base current, the load gets SIG's voltage.
func test_npn_power_stage_drives_the_load() -> void:
	var c := _circuit(9.0)
	var s := _node(c)
	var b := _node(c)
	var e := _node(c)
	c.add("source", s, -1, 3.0, _def("signal"), 1)
	c.add("opamp", s, e, 0.0, _def("opamp"), 2, b)
	c.add("npn", b, 0, 0.0, _def("npn"), 3, e)
	c.add("resistor", e, -1, 47.0, _def("resistor"), 4)
	var res := AnalogSolver.solve_circuit(c)
	assert_true(res.burnt.is_empty(), "nothing burns: %s" % res.burnt)
	assert_almost_eq(res.volts_at_node(e), 3.0, 0.001)
	assert_lt(absf(res.current_of(2)), 0.002, "the op-amp only feeds the base")


func test_power_check_reads_the_load() -> void:
	var sch := Schematic.new()
	var bat := sch.add_part(_def("battery"), Vector2i(0, 0))
	bat.value = 10.0
	bat.fixed = true
	var r := sch.add_part(_def("resistor"), Vector2i(4, 0))
	r.value = 100.0
	var load := sch.add_part(_def("resistor"), Vector2i(10, 0))
	load.value = 100.0
	load.label = "LOAD"
	load.fixed = true
	sch.add_wire([bat.get_pin_position(0), r.get_pin_position(0)])
	sch.add_wire([r.get_pin_position(1), load.get_pin_position(0)])
	sch.add_wire([load.get_pin_position(1), Vector2i(14, 4), bat.get_pin_position(1)])
	var spec := {"supply": 10.0, "checks": [{"kind": "power", "load": "LOAD", "min": 0.2, "max": 0.3}]}
	var res := SpecChecker.check("analog", spec, Netlist.build(sch))
	# 10 V over 200 Ω = 50 mA: 0.05² x 100 = 250 mW.
	assert_true(res.passed, res.message)
	assert_almost_eq(float(res.checks[0]["value"]), 0.25, 1e-6)
	spec["checks"][0]["min"] = 0.4
	spec["checks"][0]["max"] = 0.5
	res = SpecChecker.check("analog", spec, Netlist.build(sch))
	assert_false(res.passed)
	assert_string_contains(res.message, "LOAD gets 250 mW")
