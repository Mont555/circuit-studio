extends GutTest
## AnalogSolver's Zener diode and potentiometer models. Hand-worked numbers use the
## part .tres values: Zener Vf 0.7 V, 5 Ω, 50 mA max; pot track 5 kΩ.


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


## + -> R -> K of a Zener (value vz), A to ground. Returns the solve and node K.
func _regulator(volts: float, r: float, vz: float) -> Dictionary:
	var c := _circuit(volts)
	var k := _node(c)
	c.add("resistor", 0, k, r, _def("resistor"), 1)
	c.add("zener", -1, k, vz, _def("zener"), 2)
	return {"res": AnalogSolver.solve_circuit(c), "k": k}


func test_zener_holds_its_breakdown_voltage() -> void:
	var s := _regulator(9.0, 1000.0, 4.7)
	var res: AnalogSolver.Result = s["res"]
	# I = (9 - 4.7) / (1000 + 5); Vk = 4.7 + 5 I.
	var i := 4.3 / 1005.0
	assert_almost_eq(res.volts_at_node(s["k"]), 4.7 + 5.0 * i, 1e-6)
	assert_almost_eq(res.current_of(2), -i, 1e-9, "reverse current flows K -> A")


func test_zener_off_below_breakdown() -> void:
	var s := _regulator(3.0, 1000.0, 4.7)
	var res: AnalogSolver.Result = s["res"]
	assert_almost_eq(res.volts_at_node(s["k"]), 3.0, 1e-6, "no current: K sits at the supply")
	assert_almost_eq(res.current_of(2), 0.0, 1e-12)


func test_zener_conducts_forward_like_a_diode() -> void:
	var c := _circuit(5.0)
	var a := _node(c)
	c.add("resistor", 0, a, 1000.0, _def("resistor"), 1)
	c.add("zener", a, -1, 4.7, _def("zener"), 2)
	var res := AnalogSolver.solve_circuit(c)
	assert_almost_eq(res.current_of(2), 4.3 / 1005.0, 1e-9)


func test_zener_burns_without_a_resistor() -> void:
	var s := _regulator(9.0, 10.0, 3.3)
	var res: AnalogSolver.Result = s["res"]
	assert_true(res.burnt.has(2), "(9 - 3.3) / 15 = 380 mA, over 50 mA")


## The Zener holds OUT at the same voltage while SIG swings: a divider can't.
func test_zener_reference_ignores_the_signal_level() -> void:
	var outs: Array[float] = []
	for sig: float in [6.0, 9.0]:
		var c := _circuit(9.0)
		var s := _node(c)
		c.add("source", s, -1, sig, _def("signal"), 1)
		c.add("zener", -1, s, 4.7, _def("zener"), 2)
		outs.append(AnalogSolver.solve_circuit(c).volts_at_node(s))
	assert_almost_eq(outs[0], 4.7, 0.01)
	assert_almost_eq(outs[1], 4.7, 0.01)


func _pot_divider(volts: float, wiper: float) -> Dictionary:
	var c := _circuit(volts)
	var w := _node(c)
	c.add("pot", -1, 0, wiper, _def("pot"), 1, w)  # A on ground, B on +
	return {"res": AnalogSolver.solve_circuit(c), "w": w}


func test_pot_divides_by_wiper_position() -> void:
	for wiper: float in [0.05, 0.25, 0.5, 0.95]:
		var s := _pot_divider(9.0, wiper)
		var res: AnalogSolver.Result = s["res"]
		assert_almost_eq(res.volts_at_node(s["w"]), 9.0 * wiper, 1e-6, "wiper %.2f" % wiper)


func test_pot_track_current() -> void:
	var s := _pot_divider(5.0, 0.3)
	var res: AnalogSolver.Result = s["res"]
	# 5 V across the whole 5 kΩ track, flowing B -> A: current A -> W is negative.
	assert_almost_eq(res.current_of(1), -0.001, 1e-9)


## Used as a variable resistor (A and W), the pot dims an LED.
func test_pot_as_rheostat_sets_led_current() -> void:
	var currents: Array[float] = []
	for wiper: float in [0.1, 0.3]:
		var c := _circuit(9.0)
		var w := _node(c)
		var b := _node(c)
		c.add("pot", 0, b, wiper, _def("pot"), 1, w)  # A on +, B left floating
		c.add("led", w, -1, 0.0, _def("led"), 2)
		currents.append(AnalogSolver.solve_circuit(c).current_of(2))
	# I = (9 - 2) / (5000 x wiper + 10)
	assert_almost_eq(currents[0], 7.0 / 510.0, 1e-6)
	assert_almost_eq(currents[1], 7.0 / 1510.0, 1e-6)
