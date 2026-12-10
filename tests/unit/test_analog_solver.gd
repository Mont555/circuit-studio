extends GutTest
## AnalogSolver (MNA + diode iteration) and the analog spec checks, on real schematics.
## Battery at the origin: + at (0,0), - at (0,4). Parts join where their pins meet.


func _battery(sch: Schematic, volts: float = 9.0) -> PlacedPart:
	var b := sch.add_part_by_id("battery", Vector2i(0, 0))
	b.value = volts
	b.fixed = true
	sch.add_part_by_id("ground", Vector2i(0, 4))
	return b


func _resistor(sch: Schematic, pos: Vector2i, ohms: float, rot: int = 0) -> PlacedPart:
	var r := sch.add_part_by_id("resistor", pos, rot)
	r.value = ohms
	return r


## + -> R1 -> OUT -> R2 -> ground.
func _divider(r1: float, r2: float, volts: float = 9.0) -> Schematic:
	var sch := Schematic.new()
	_battery(sch, volts)
	_resistor(sch, Vector2i(0, 0), r1)
	_resistor(sch, Vector2i(4, 0), r2, 1)
	sch.add_part_by_id("ground", Vector2i(4, 4))
	var probe := sch.add_part_by_id("probe", Vector2i(4, 0))
	probe.label = "OUT"
	return sch


## + -> R -> LED -> ground (no resistor if ohms <= 0).
func _led_circuit(ohms: float, reversed: bool = false) -> Dictionary:
	var sch := Schematic.new()
	_battery(sch)
	var x := 0
	if ohms > 0.0:
		_resistor(sch, Vector2i(0, 0), ohms)
		x = 4
	var led := sch.add_part_by_id("led", Vector2i(x + 4, 0) if reversed else Vector2i(x, 0), 2 if reversed else 0)
	led.label = "LED"
	sch.add_part_by_id("ground", Vector2i(x + 4, 0) if not reversed else Vector2i(x, 0))
	return {"sch": sch, "led": led}


func test_voltage_divider() -> void:
	var res := AnalogSolver.solve(Netlist.build(_divider(1000, 1000)))
	assert_true(res.solved)
	var nl := Netlist.build(_divider(1000, 2200))
	var r := SpecChecker.readings_of(nl)
	assert_almost_eq(float(r["probes"]["OUT"]), 9.0 * 2200.0 / 3200.0, 1e-4)


func test_led_current_with_resistor() -> void:
	var c := _led_circuit(470)
	var nl := Netlist.build(c["sch"])
	var res := AnalogSolver.solve(nl)
	var led: PlacedPart = c["led"]
	assert_almost_eq(res.current_of(led.id), (9.0 - 2.0) / 480.0, 1e-4)
	assert_true(res.burnt.is_empty())


func test_led_without_resistor_burns_out() -> void:
	var c := _led_circuit(0)
	var res := AnalogSolver.solve(Netlist.build(c["sch"]))
	assert_true(res.burnt.has((c["led"] as PlacedPart).id))


func test_reversed_led_stays_dark() -> void:
	var c := _led_circuit(470, true)
	var res := AnalogSolver.solve(Netlist.build(c["sch"]))
	assert_almost_eq(res.current_of((c["led"] as PlacedPart).id), 0.0, 1e-9)


func test_wire_across_battery_is_a_short() -> void:
	var sch := Schematic.new()
	_battery(sch)
	sch.add_wire([Vector2i(0, 0), Vector2i(-2, 0), Vector2i(-2, 4), Vector2i(0, 4)])
	var res := AnalogSolver.solve(Netlist.build(sch))
	assert_eq(res.error, "short")
	assert_false(res.short_nets.is_empty())


func test_diode_drops_forward_voltage() -> void:
	var sch := Schematic.new()
	_battery(sch)
	sch.add_part_by_id("diode", Vector2i(0, 0))
	_resistor(sch, Vector2i(4, 0), 1000, 1)
	sch.add_part_by_id("ground", Vector2i(4, 4))
	var probe := sch.add_part_by_id("probe", Vector2i(4, 0))
	probe.label = "OUT"
	var r := SpecChecker.readings_of(Netlist.build(sch))
	assert_almost_eq(float(r["probes"]["OUT"]), (9.0 - 0.7) * 1000.0 / 1001.0, 1e-4)


func test_floating_probe_reads_zero() -> void:
	var sch := Schematic.new()
	_battery(sch)
	var probe := sch.add_part_by_id("probe", Vector2i(10, 0))
	probe.label = "OUT"
	var r := SpecChecker.readings_of(Netlist.build(sch))
	assert_almost_eq(float(r["probes"]["OUT"]), 0.0, 1e-4)


func test_no_battery() -> void:
	var sch := Schematic.new()
	_resistor(sch, Vector2i(0, 0), 100)
	assert_eq(AnalogSolver.solve(Netlist.build(sch)).error, "no_battery")


func test_series_and_parallel_circuit() -> void:
	# Two LEDs in series from 9V through 220R: (9 - 4) / (220 + 20).
	var sch := Schematic.new()
	_battery(sch)
	_resistor(sch, Vector2i(0, 0), 220)
	sch.add_part_by_id("led", Vector2i(4, 0))
	var led2 := sch.add_part_by_id("led", Vector2i(8, 0))
	sch.add_part_by_id("ground", Vector2i(12, 0))
	var res := AnalogSolver.solve(Netlist.build(sch))
	assert_almost_eq(res.current_of(led2.id), 5.0 / 240.0, 1e-4)


func _spec(checks: Array) -> Dictionary:
	return {"supply": 9.0, "checks": checks}


func test_voltage_spec() -> void:
	var nl := Netlist.build(_divider(1000, 1000))
	var ok := SpecChecker.check("analog", _spec([{"kind": "voltage", "probe": "OUT", "target": 4.5, "tol": 0.2}]), nl)
	assert_true(ok.passed)
	assert_almost_eq(ok.accuracy, 1.0, 1e-4)
	var bad := SpecChecker.check("analog", _spec([{"kind": "voltage", "probe": "OUT", "target": 3.0, "tol": 0.2}]), nl)
	assert_false(bad.passed)
	assert_string_contains(bad.message, "OUT reads 4.50 V")


func test_led_spec_and_burnout() -> void:
	var spec := _spec([{"kind": "led", "led": "LED", "min": 0.005, "max": 0.02}])
	var good := SpecChecker.check("analog", spec, Netlist.build(_led_circuit(470)["sch"]))
	assert_true(good.passed, good.message)
	var dark := SpecChecker.check("analog", spec, Netlist.build(_led_circuit(10000)["sch"]))
	assert_false(dark.passed)
	var burnt := SpecChecker.check("analog", spec, Netlist.build(_led_circuit(0)["sch"]))
	assert_false(burnt.passed)
	assert_false(burnt.burnt.is_empty())
	assert_string_contains(burnt.message, "burnt")


func test_units() -> void:
	assert_eq(Units.ohms(2200), "2.2k")
	assert_eq(Units.ohms(10000), "10k")
	assert_eq(Units.ohms(470), "470")
	assert_eq(Units.ohms(470000), "470k")
	assert_eq(Units.ohms(1000000), "1M")
	assert_eq(Units.milliamps(0.0125), "12.5 mA")