extends GutTest
## TransientSolver (backward Euler steps of AnalogSolver), the capacitor and 555
## models, and Waveform measurement. Expected numbers are the textbook formulas the
## models follow: RC charging, and the 555 astable at thresholds 1/3 and 2/3 of the
## supply: high for ln2 (R1 + R2) C, low for ln2 R2 C.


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


## A 555 (part id 10) with its pins on the given nodes (Pin555 order).
func _timer(c: AnalogSolver.Circuit, dis: int, thr: int, trg: int, vcc: int, gnd: int, out: int) -> AnalogSolver.Element:
	var el := c.add("timer", dis, thr, 0.0, _def("timer555"), 10, trg)
	el.pins = PackedInt32Array([dis, thr, trg, vcc, gnd, out])
	return el


## The classic astable: R1 from + to DIS, R2 from DIS to the capacitor (THR and TRG),
## OUT through `r_load` to ground. Returns {"circuit", "cap", "out"}.
func _astable(r1: float, r2: float, cap: float, r_load: float = 1000.0) -> Dictionary:
	var c := _circuit()
	var dis := _node(c)
	var cn := _node(c)
	var out := _node(c)
	c.add("resistor", 0, dis, r1, _def("resistor"), 1)
	c.add("resistor", dis, cn, r2, _def("resistor"), 2)
	c.add("capacitor", cn, -1, cap, _def("capacitor"), 3)
	c.add("resistor", out, -1, r_load, _def("resistor"), 4)
	_timer(c, dis, cn, cn, 0, -1, out)
	return {"circuit": c, "cap": cn, "out": out}


func test_rc_charges_like_the_formula() -> void:
	var c := _circuit(9.0)
	var n := _node(c)
	c.add("resistor", 0, n, 10000.0, _def("resistor"), 1)
	c.add("capacitor", n, -1, 1e-4, _def("capacitor"), 2)  # tau = 1 s
	var tr := TransientSolver.run_circuit(c, 3.0, 0.001)
	assert_true(tr.solved)
	var v := tr.node_series(n)
	# Backward Euler at dt = tau / 1000 is within a fraction of a percent.
	assert_almost_eq(v[999], 9.0 * (1.0 - exp(-1.0)), 0.02, "63% after one tau")
	assert_almost_eq(v[2999], 9.0 * (1.0 - exp(-3.0)), 0.02)
	# Charging current starts at V / R and falls.
	assert_almost_eq(tr.current_series(2)[0], 9.0 / 10000.0, 2e-5)


func test_capacitor_is_open_in_a_dc_solve() -> void:
	var c := _circuit(9.0)
	var n := _node(c)
	c.add("resistor", 0, n, 1000.0, _def("resistor"), 1)
	c.add("capacitor", n, -1, 1e-4, _def("capacitor"), 2)
	var res := AnalogSolver.solve_circuit(c)
	assert_almost_eq(res.volts_at_node(n), 9.0, 1e-6, "no current: the far side sits at the battery")


func test_555_astable_frequency_and_duty() -> void:
	var a := _astable(1000.0, 10000.0, 4.7e-5)
	var tr := TransientSolver.run_circuit(a["circuit"], 5.0, 0.002)
	assert_true(tr.solved, tr.error)
	var m := Waveform.measure(tr.node_series(a["out"]), tr.dt, 4.5)
	var period := log(2.0) * (1000.0 + 2.0 * 10000.0) * 4.7e-5
	assert_gte(int(m["cycles"]), 4)
	assert_almost_eq(float(m["freq"]), 1.0 / period, 0.03 / period, "within 3%")
	assert_almost_eq(float(m["duty"]), 11000.0 / 21000.0, 0.02)
	# The capacitor swings between a third and two thirds of the battery.
	var v := tr.node_series(a["cap"])
	var lo := 9.0
	var hi := 0.0
	for i in range(v.size() / 2, v.size()):
		lo = minf(lo, v[i])
		hi = maxf(hi, v[i])
	assert_almost_eq(lo, 3.0, 0.15)
	assert_almost_eq(hi, 6.0, 0.15)


## A lopsided astable (R1 = 10 x R2) has a low phase only ~9 steps long at this dt.
## Flipping the latch for the whole step that crosses a threshold left the
## capacitor at ~3.2 V instead of 3 V and ran it ~6% fast; the step is now split at
## the crossing. Same RC times at two scales must agree with the formula.
func test_555_lopsided_astable_keeps_time_at_a_coarse_step() -> void:
	for cfg: Array in [[470000.0, 47000.0, 1e-6], [4700.0, 470.0, 1e-4], [1000000.0, 22000.0, 1e-6]]:
		var a := _astable(cfg[0], cfg[1], cfg[2])
		var period := log(2.0) * (float(cfg[0]) + 2.0 * float(cfg[1])) * float(cfg[2])
		var tr := TransientSolver.run_circuit(a["circuit"], period * 8.0, period / 100.0)
		assert_true(tr.solved, tr.error)
		var m := Waveform.measure(tr.node_series(a["out"]), tr.dt, 4.5)
		assert_almost_eq(float(m["freq"]), 1.0 / period, 0.02 / period, "%s within 2%%" % [cfg])
		var v := tr.node_series(a["cap"])
		var lo := 9.0
		for i in range(v.size() / 2, v.size()):
			lo = minf(lo, v[i])
		assert_almost_eq(lo, 3.0, 0.05, "%s: the capacitor falls to a third of the supply" % [cfg])


func test_555_output_high_sits_below_the_supply() -> void:
	var a := _astable(1000.0, 10000.0, 4.7e-5, 1e6)
	var tr := TransientSolver.run_circuit(a["circuit"], 0.05, 0.001)
	# Starts set (empty capacitor below 1/3): high output, almost no load current.
	assert_almost_eq(tr.node_series(a["out"])[10], 9.0 - AnalogSolver.TIMER_HIGH_DROP, 0.01)


func test_555_burns_driving_a_dead_short() -> void:
	var a := _astable(1000.0, 10000.0, 4.7e-5, 1.0)
	var tr := TransientSolver.run_circuit(a["circuit"], 0.05, 0.001)
	assert_true(tr.burnt.has(10), "7.3 V into 11 ohms is far past 200 mA")


func test_waveform_measure() -> void:
	# 10 steps on, 30 off, repeated; starting off. dt = 0.01 s: 2.5 Hz, 25% duty.
	var s := PackedFloat64Array()
	for k in 5:
		for i in 30:
			s.append(0.0)
		for i in 10:
			s.append(1.0)
	var m := Waveform.measure(s, 0.01, 0.5)
	assert_almost_eq(float(m["first_on"]), 0.31, 1e-9)
	assert_eq(int(m["rises"]), 5)
	assert_almost_eq(float(m["freq"]), 2.5, 1e-9)
	assert_almost_eq(float(m["duty"]), 0.25, 1e-9)
	assert_true(m["on_at_end"])
	var flat := Waveform.measure(PackedFloat64Array([0.0, 0.0, 0.0]), 0.01, 0.5)
	assert_eq(float(flat["first_on"]), -1.0)
	assert_eq(float(flat["freq"]), 0.0)


## The same astable drawn as a schematic, with an LED on OUT: it blinks.
func test_schematic_led_blinks() -> void:
	var sch := Schematic.new()
	var bat := sch.add_part(_def("battery"), Vector2i(0, 0))
	bat.value = 9.0
	var t := sch.add_part(_def("timer555"), Vector2i(20, 0))
	var r1 := sch.add_part(_def("resistor"), Vector2i(4, -6))
	r1.value = 1000.0
	var r2 := sch.add_part(_def("resistor"), Vector2i(12, -3))
	r2.value = 10000.0
	var cap := sch.add_part(_def("capacitor"), Vector2i(12, 10))
	cap.value = 4.7e-5
	var rl := sch.add_part(_def("resistor"), Vector2i(30, 3))
	rl.value = 470.0
	var led := sch.add_part(_def("led"), Vector2i(36, 3))
	led.label = "LED"
	var dis := t.get_pin_position(0)
	var thr := t.get_pin_position(1)
	var trg := t.get_pin_position(2)
	var gnd_y := 14
	# + to VCC and R1; R1 -> DIS; R2 from DIS to THR = TRG = capacitor. No wire runs
	# through a pin it shouldn't touch.
	sch.add_wire([bat.get_pin_position(0), Vector2i(0, -8), Vector2i(22, -8), t.get_pin_position(3)])
	sch.add_wire([r1.get_pin_position(0), Vector2i(4, -8)])
	sch.add_wire([r1.get_pin_position(1), Vector2i(10, -6), Vector2i(10, dis.y), dis])
	sch.add_wire([Vector2i(10, -3), r2.get_pin_position(0)])
	sch.add_wire([r2.get_pin_position(1), Vector2i(18, -3), Vector2i(18, thr.y), thr])
	sch.add_wire([Vector2i(18, thr.y), Vector2i(18, trg.y), trg])
	sch.add_wire([Vector2i(18, trg.y), Vector2i(18, 8), Vector2i(12, 8), cap.get_pin_position(0)])
	# Ground: battery −, capacitor, 555 GND, LED cathode.
	sch.add_wire([bat.get_pin_position(1), Vector2i(0, gnd_y), Vector2i(40, gnd_y), Vector2i(40, 3), led.get_pin_position(1)])
	sch.add_wire([cap.get_pin_position(1), Vector2i(16, gnd_y)])
	sch.add_wire([t.get_pin_position(4), Vector2i(22, gnd_y)])
	# OUT -> 470 -> LED.
	sch.add_wire([t.get_pin_position(5), rl.get_pin_position(0)])
	sch.add_wire([rl.get_pin_position(1), led.get_pin_position(0)])
	var tr := TransientSolver.run(Netlist.build(sch), 5.0, 0.002)
	assert_true(tr.solved, tr.error)
	var m := Waveform.measure(tr.current_series(led.id), tr.dt, 0.001)
	var period := log(2.0) * 21000.0 * 4.7e-5
	assert_almost_eq(float(m["freq"]), 1.0 / period, 0.03 / period, "LED blinks at the 555's rate")
	assert_true(tr.burnt.is_empty())
	# A frame reads like a DC result (for the canvas and the Probe).
	var f := tr.frame(10)
	assert_true(f.solved)
	assert_gt(f.current_of(led.id), 0.005, "lit in the first (long) high")


## A chip on the given nodes (pin order), part id `id`.
func _chip(c: AnalogSolver.Circuit, type: String, part: String, nodes: Array, id: int) -> AnalogSolver.Element:
	var el := c.add(type, nodes[0], nodes[1], 0.0, _def(part), id, nodes[2])
	el.pins = PackedInt32Array(nodes)
	return el


func test_flip_flop_divides_by_two() -> void:
	var a := _astable(1000.0, 10000.0, 4.7e-5, 1e5)
	var c: AnalogSolver.Circuit = a["circuit"]
	var q := _node(c)
	var qn := _node(c)
	var led_a := _node(c)
	# /Q back to D: each clock flips Q. Q -> 470 -> LED.
	_chip(c, "dff", "dff", [qn, a["out"], q, qn], 20)
	c.add("resistor", q, led_a, 470.0, _def("resistor"), 21)
	c.add("led", led_a, -1, 0.0, _def("led"), 22)
	var tr := TransientSolver.run_circuit(c, 8.0, 0.002)
	assert_true(tr.solved, tr.error)
	var clock := Waveform.measure(tr.node_series(a["out"]), tr.dt, 4.5)
	var half := Waveform.measure(tr.current_series(22), tr.dt, SpecChecker.LED_ON_AMPS)
	assert_almost_eq(float(half["freq"]), float(clock["freq"]) / 2.0, 0.02 * float(clock["freq"]))
	assert_almost_eq(float(half["duty"]), 0.5, 0.03, "a divided clock is on half the time")
	assert_almost_eq(_max(tr.node_series(q)), 9.0 - 50.0 * 7.0 / 530.0, 0.05, "Q drives the battery voltage behind 50 ohms")
	assert_true(tr.burnt.is_empty(), str(tr.burnt))


func _max(s: PackedFloat64Array) -> float:
	var m := -INF
	for v: float in s:
		m = maxf(m, v)
	return m


func test_counter_steps_through_its_outputs() -> void:
	var a := _astable(1000.0, 10000.0, 4.7e-5, 1e5)
	var c: AnalogSolver.Circuit = a["circuit"]
	var outs: Array = []
	for k in 4:
		outs.append(_node(c))
	_chip(c, "counter", "counter", [a["out"]] + outs, 30)
	var k_node := _node(c)
	# Four LEDs share one cathode resistor: only one output is high at a time.
	for k in 4:
		c.add("led", outs[k], k_node, 0.0, _def("led"), 31 + k)
	c.add("resistor", k_node, -1, 470.0, _def("resistor"), 35)
	var tr := TransientSolver.run_circuit(c, 8.0, 0.002)
	assert_true(tr.solved, tr.error)
	var firsts: Array[float] = []
	for k in 4:
		var m := Waveform.measure(tr.current_series(31 + k), tr.dt, SpecChecker.LED_ON_AMPS)
		firsts.append(float(m["first_on"]))
		assert_almost_eq(float(m["duty"]), 0.25, 0.04, "LED %d lit a quarter of the time" % k)
	assert_eq(firsts[0], tr.dt, "Q0 is high from the start")
	for k in range(1, 4):
		assert_gt(firsts[k], firsts[k - 1], "LEDs light in order")
	# Never two at once.
	for i in tr.steps:
		var lit := 0
		for k in 4:
			if tr.current_series(31 + k)[i] > SpecChecker.LED_ON_AMPS:
				lit += 1
		assert_lte(lit, 1)
		if lit > 1:
			break


func test_digital_outputs_burn_into_a_short() -> void:
	var c := _circuit(9.0)
	var d := _node(c)
	var qn := _node(c)
	_chip(c, "dff", "dff", [d, d, -1, qn], 40)  # Q shorted to ground: Q low, /Q high
	c.add("resistor", qn, -1, 1.0, _def("resistor"), 41)
	var res := AnalogSolver.solve_circuit(c)
	assert_true(res.burnt.has(40), "9 V into 51 ohms is 176 mA")
