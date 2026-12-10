class_name AnalogSolver
extends RefCounted
## DC solver for analog circuits (GDD "Simulation §3"): Modified Nodal Analysis with
## the battery's − terminal as the 0 V reference, Gaussian elimination with partial
## pivoting. Diodes and LEDs are a fixed forward voltage plus a small series
## resistance when forward-biased, open otherwise. NPN transistors and op-amps are
## piecewise-linear too (simplified models, see below). Every part's state is
## iterated until no state changes. Headless, no Nodes.
##
## - NPN (pins B, C, E): off; active (base-emitter = a diode, collector current =
##   gain x base current); or saturated (collector-emitter = saturation_voltage
##   through SAT_RESISTANCE), when the base drives more than the collector can take.
## - Op-amp (pins +, −, OUT): an ideal amplifier, output = gain x (V+ − V−) clamped
##   to 0 V .. the battery voltage (single supply, rail-to-rail); inputs draw nothing;
##   it burns out past max_current at its output (it needs a transistor for power).
## - Zener diode (pins A, K): forward, a diode; reverse, it conducts once K is the
##   breakdown voltage (the part value) above A, through its series resistance.
## - Potentiometer (pins A, B, W): the track (series_resistance) split at the wiper:
##   A-W = R x value, W-B = R x (1 - value).
## - Signal source (one pin, a job terminal): a voltage behind an internal resistance,
##   referenced to the battery's − terminal. SpecChecker sets its voltage per state.
##
## - Capacitor (pins 1, 2; value in farads): open in a DC solve. In a time step
##   (dt > 0, see TransientSolver) it is a backward-Euler companion: conductance C/dt
##   in parallel with a current source holding last step's voltage (v_prev).
## - Inductor (pins 1, 2; value in henries): its winding (series_resistance) in a DC
##   solve. In a time step, the winding in series with the inductance, backward
##   Euler: v = R i + L (i − i_prev) / dt, so i = g v + g (L/dt) i_prev with
##   g = 1 / (R + L/dt): a conductance plus a source holding last step's current.
## - Mains (pins L, N; value = RMS volts): a supply like the battery, N the reference.
##   TransientSolver sets its volts to the sine at each step's time; a DC solve sees
##   its RMS volts.
## - Transformer (pins P1, P2, S1, S2; value = secondary RMS volts at the primary's
##   rated primary_voltage): ideal windings, turns ratio k = value / primary_voltage,
##   the secondary's EMF k (V_P1 − V_P2) behind its winding resistance
##   (series_resistance); the primary draws k times the secondary current. Burns past
##   max_current (secondary). The secondary is isolated: the player grounds one side.
##   TODO(design): no magnetising inductance, so it passes DC too (no job feeds it any).
## - NPN transistors burn out past max_voltage collector-emitter (a coil's switch-off
##   spike, see TransientSolver).
## - 555 timer (pins DIS, THR, TRG, VCC, GND, OUT): an SR latch on two comparators.
##   TRG below 1/3 of its supply (VCC − GND) sets it, THR above 2/3 resets it (TRG
##   wins). Set: OUT sources from VCC, TIMER_HIGH_DROP below it, through
##   TIMER_OUT_R. Reset: OUT sinks to GND through TIMER_OUT_R and DIS discharges to
##   GND through TIMER_DIS_R. Inputs draw nothing; it burns out past max_current at
##   OUT. The latch keeps its state between time steps (it is what makes it a timer).
## - Digital chips (D flip-flop: D, CLK, Q, /Q; counter: CLK, Q0..Q3), powered from
##   the battery without supply pins, like the logic gates. Inputs draw nothing and read
##   high above half the battery. Outputs drive the battery voltage (high) or 0 V (low)
##   through DIGITAL_OUT_R; they burn out past max_current. On a rising CLK edge,
##   checked after each time step, the flip-flop copies D to Q and the counter steps
##   to the next output (Q0, Q1, Q2, Q3, Q0...); the new state shows from the next
##   step. Both start at 0 (Q low, Q0 high); in a DC solve they stay there.
##
## - PNP (pins B, C, E): the NPN with every polarity turned round: on while the base
##   sits a diode drop under the emitter, collector current flows E -> C.
## - N-MOSFET (pins G, D, S): a switch worked by voltage: off until gate-source passes
##   its threshold (forward_voltage), then drain-source is series_resistance. The
##   gate draws nothing. Burns past max_current, or past max_voltage drain-source.
## - LDR / thermistor (2 pins): a resistance that falls with the light / heat on it
##   (sensor_ohms). How much there is (0..1) comes from `source_volts` by SENSOR_ENV
##   ("LIGHT", "HEAT"): every sensor of a kind sees the same; unset, the part value.
## - Relay (pins A1, A2, COM, NO): the coil is series_resistance A1-A2; while it
##   carries pull_in_current (either way) the contact joins COM and NO through
##   RELAY_CONTACT_R. The contact burns (welds) past max_current.
##   TODO(design): the coil has no inductance, so it never kicks its transistor.
## - Motor (2 pins, the client's): a load of its value in ohms.
## - SR latch (S, R, Q, /Q) and shift register (D, CLK, Q0..Q3): digital chips like
##   the flip-flop. The latch follows S (set) and R (reset, wins) as it settles; the
##   shift register clocks on rising CLK edges after each time step (Q0 takes D).
##   The multiplexer (D0, D1, S, Y) is a gate: Y = D1 while S is high, else D0.
##
## Ground symbols join the reference (the battery's − terminal), so the player can
## use them instead of wiring back to the battery.

const MAX_ITERATIONS := 40
## Tiny leak from every node to the reference, so floating nets don't make the
## matrix singular (they just read the voltage of whatever they hang from).
const GMIN := 1e-12
const PIVOT_EPS := 1e-18
## Collector-emitter resistance of a saturated transistor.
const SAT_RESISTANCE := 1.0
## Part types the solver understands.
## Supplies: an ideal voltage source, its pin 1 the reference. Mains is one whose
## volts TransientSolver sets to its sine each step.
const SUPPLIES := ["battery", "mains"]
const TYPES := ["resistor", "led", "diode", "zener", "battery", "source", "npn", "opamp", "pot",
	"capacitor", "inductor", "timer", "dff", "counter", "mains", "transformer",
	"and", "nand", "or", "nor", "xor", "xnor", "not", "buffer", "mcu",
	"pnp", "nmos", "ldr", "thermistor", "relay", "motor", "srlatch", "shiftreg", "mux"]
## Sensors and the environment amount (0..1, a `source_volts` key) each one reads.
const SENSOR_ENV := {"ldr": "LIGHT", "thermistor": "HEAT"}
## A closed relay contact's resistance.
const RELAY_CONTACT_R := 0.05
## Logic gates (inputs first, output last in `pins`), powered from the battery like
## the digital chips: inputs draw nothing and read high above half the battery; the
## output drives the battery voltage or 0 V through DIGITAL_OUT_R and burns past the
## gate's max_current. Re-evaluated every iteration, so chains of gates settle.
const GATES := ["and", "nand", "or", "nor", "xor", "xnor", "not", "buffer", "mux"]
## Smallest resistance either side of a potentiometer wiper.
const POT_MIN_R := 1.0
## 555 internals (see the header): output resistance, how far below VCC a high
## output sits, and the discharge transistor's resistance.
const TIMER_OUT_R := 10.0
const TIMER_HIGH_DROP := 1.7
const TIMER_DIS_R := 10.0
## 555 pin indexes (PartDef pin order).
enum Pin555 { DIS, THR, TRG, VCC, GND, OUT }
## Digital chip outputs.
const DIGITAL_OUT_R := 50.0
## Microcontroller (pins P0..P5, powered from the battery like the gates): runs its
## C sketch on a CMachine. Output pins drive their duty (digitalWrite 0/1,
## analogWrite 0..255) of the battery voltage through DIGITAL_OUT_R and burn past
## max_current; inputs draw nothing. A DC solve runs it from power-on for MCU_DC_MS
## with the pins it reads, iterating like the gates; a time run steps it with the
## circuit (TransientSolver).
## A DC solve with PWM pins (analogWrite) solves each stretch of the PWM cycle with
## the pins fully high or low and averages the results by time, so an LED dimmed to
## 25% carries a quarter of its full current (not the current at 25% of the volts,
## which is under its forward voltage).
## TODO(design): in a time run PWM is still its average voltage, not a square wave.
const MCU_DC_MS := 10.0
const MCU_DEFAULT_HZ := 100000.0
const MAX_CACHED_SKETCHES := 64
static var _sketches: Dictionary = {}
## Counter steps (one output high at a time).
const COUNTER_STEPS := 4
enum PinFF { D, CLK, Q, QN }

## NPN states.
enum Mode { OFF, ACTIVE, SATURATED }
## Op-amp output states.
enum Out { LINEAR, HIGH, LOW }
## Zener states.
enum Zener { OFF, FORWARD, REVERSE }


## One part between nodes a, b (and c for three-pin parts); -1 = reference.
## Pins in PartDef order: npn a = B, b = C, c = E; op-amp a = +, b = −, c = OUT;
## source a = OUT; pot a = A, b = B, c = W.
class Element:
	var type: String
	var a: int
	var b: int
	var c: int = -1
	var value: float  # ohms (resistor), volts (battery, source, zener), wiper 0..1 (pot)
	var part_id: int = -1
	var def: PartDef
	var on: bool = false  # diodes / LEDs
	var mode: int = 0  # npn Mode, op-amp Out, zener Zener, 555 latch (1 = set)
	## Every pin's node, for parts with more than three pins (the 555: Pin555 order).
	var pins: PackedInt32Array = PackedInt32Array()
	## Inductors: the current (a -> b) at the end of the previous time step.
	var i_prev: float = 0.0
	## Capacitors: the voltage (a − b) at the end of the previous time step.
	var v_prev: float = 0.0
	## Digital chips: CLK level at the last step (-1 = not seen yet: no edge on the first).
	var clk: int = -1
	## 555: keep the latch as it is during this solve (TransientSolver uses it to find
	## where in a step a threshold is crossed).
	var hold: bool = false
	## Microcontrollers: the chip running its sketch, and its clock (ms) in a time run.
	var chip: CMachine
	var chip_ms: float = 0.0
	## Microcontrollers in a DC solve with PWM: the point of the PWM cycle (0..1) being
	## solved, every PWM pin fully high while its duty is past it (-1: pins drive
	## their average, as in a time run).
	var pwm_t: float = -1.0

	func _init(p_type: String, p_a: int, p_b: int, p_value: float, p_def: PartDef = null, p_part_id: int = -1, p_c: int = -1) -> void:
		type = p_type
		a = p_a
		b = p_b
		c = p_c
		value = p_value
		def = p_def
		part_id = p_part_id


## A circuit independent of the schematic (the generator builds these directly).
class Circuit:
	var node_count: int = 0
	var elements: Array[Element] = []

	func add(type: String, a: int, b: int, value: float, def: PartDef = null, part_id: int = -1, c: int = -1) -> Element:
		var e := Element.new(type, a, b, value, def, part_id, c)
		elements.append(e)
		return e


class Result:
	## False when there is nothing to solve (no battery) or the matrix is singular.
	var solved: bool = false
	## "", "no_battery", "short" (battery + and − joined, or far too much current),
	## "conflict" (batteries fighting: singular matrix).
	var error: String = ""
	## Node voltages relative to the battery's − terminal.
	var node_volts: PackedFloat64Array = PackedFloat64Array()
	## part id -> current in amps through the part from pin 0 to pin 1
	## (batteries, sources, op-amps: current delivered out; NPN: collector current).
	var currents: Dictionary = {}
	## part id -> true for LEDs / diodes / transistors over max_current.
	var burnt: Dictionary = {}
	## Netlist path only: net id -> node index (-1 = reference).
	var net_node: Dictionary = {}
	## part id -> a microcontroller's compile error or crash ("line 3: ...").
	var chip_errors: Dictionary = {}
	## Netlist nets that carry a short (for the red wire effect).
	var short_nets: Array[int] = []

	func volts_at_node(node: int) -> float:
		if not solved or node < 0 or node >= node_volts.size():
			return 0.0
		return node_volts[node]

	## Voltage of a netlist net (0 for the reference or unknown nets).
	func volts_of_net(net: int) -> float:
		return volts_at_node(int(net_node.get(net, -1)))

	func current_of(part_id: int) -> float:
		return float(currents.get(part_id, 0.0))

	func has_short() -> bool:
		return error == "short" or error == "conflict"


## Solves the schematic's netlist. `source_volts` sets signal sources by label
## (unset ones use their part value).
static func solve(netlist: Netlist, source_volts: Dictionary = {}) -> Result:
	var built := build_circuit(netlist, source_volts)
	if built.is_empty():
		var none := Result.new()
		none.error = "no_battery"
		return none
	var circuit: Circuit = built["circuit"]
	var result := solve_circuit(circuit)
	finish_result(result, circuit, built["net_node"])
	return result


## Sets a netlist solve's net map and, after a short, the nets to glow red.
static func finish_result(result: Result, circuit: Circuit, net_node: Dictionary) -> void:
	result.net_node = net_node
	if result.has_short():
		for net: int in net_node:
			# A battery shorted on itself: its nets glow red.
			for el: Element in circuit.elements:
				if el.type in SUPPLIES and (int(net_node[net]) == el.a or int(net_node[net]) == el.b):
					if not result.short_nets.has(net):
						result.short_nets.append(net)


## The netlist as a Circuit: {"circuit": Circuit, "net_node": {net id: node}}, or {}
## without a battery. `source_volts` sets signal sources by label.
static func build_circuit(netlist: Netlist, source_volts: Dictionary = {}) -> Dictionary:
	var circuit := Circuit.new()
	var net_node: Dictionary = {}
	# Reference: the first battery's − terminal; ground symbols join it.
	var ref_net := -1
	for e: Dictionary in netlist.entries:
		if SUPPLIES.has(e["type"]):
			var pins: Array[int] = e["pin_nets"]
			ref_net = pins[1]
			break
	if ref_net < 0:
		return {}
	net_node[ref_net] = -1
	if netlist.gnd_net >= 0:
		net_node[netlist.gnd_net] = -1
	for e: Dictionary in netlist.entries:
		var type: String = e["type"]
		if not TYPES.has(type):
			continue
		var pins: Array[int] = e["pin_nets"]
		var nodes: Array[int] = []
		for net: int in pins:
			if not net_node.has(net):
				net_node[net] = circuit.node_count
				circuit.node_count += 1
			nodes.append(int(net_node[net]))
		var def: PartDef = e["def"]
		var value := float(e["value"])
		if type == "source":
			value = float(source_volts.get(str(e["label"]), value))
		elif SENSOR_ENV.has(type):
			value = float(source_volts.get(SENSOR_ENV[type], value))
		var el := circuit.add(type, nodes[0], nodes[1] if nodes.size() > 1 else -1, value, def, int(e["part_id"]),
			nodes[2] if nodes.size() > 2 else -1)
		el.pins = PackedInt32Array(nodes)
		if type == "mcu":
			attach_chip(el, str(e.get("code", "")))
	return {"circuit": circuit, "net_node": net_node}


## Solves the circuit. dt = 0: a DC solve (every part's state starts fresh,
## capacitors are open). dt > 0: one time step of TransientSolver: parts keep their
## state from the last step and capacitors use their v_prev (the caller updates it).
static func solve_circuit(circuit: Circuit, dt: float = 0.0) -> Result:
	var r := Result.new()
	var batteries: Array[Element] = []
	var opamps: Array[Element] = []
	for el: Element in circuit.elements:
		if el.type in SUPPLIES:
			batteries.append(el)
		elif el.type == "opamp":
			opamps.append(el)
	if batteries.is_empty():
		r.error = "no_battery"
		return r
	for bat: Element in batteries:
		if bat.a == bat.b:
			r.error = "short"
			return r
	# Op-amps swing from 0 V to the (first) battery's voltage.
	# TODO(design): one supply per circuit; op-amps take the first battery's voltage.
	var rail := 0.0
	for bat: Element in batteries:
		if bat.type == "battery":
			rail = bat.value
			break

	var x := PackedFloat64Array()
	for el: Element in circuit.elements:
		if el.chip != null:
			el.chip.supply_volts = rail
	if dt <= 0.0:
		for el: Element in circuit.elements:
			el.on = false
			el.mode = 0
			if el.chip != null:
				el.pwm_t = -1.0
				_update_mcu(el, x)
	r = _iterate(circuit, batteries, opamps, rail, dt)
	if dt <= 0.0 and r.solved:
		var cuts := _pwm_cuts(circuit)
		if not cuts.is_empty():
			r = _pwm_average(circuit, cuts, r, batteries, opamps, rail)
	return r


## Solves until every switching part (diodes, transistors, op-amps, gates, chips)
## holds still, then measures currents and burns.
static func _iterate(circuit: Circuit, batteries: Array[Element], opamps: Array[Element], rail: float, dt: float) -> Result:
	var r := Result.new()
	var x := PackedFloat64Array()
	for iteration in MAX_ITERATIONS:
		x = _solve_linear(circuit, batteries, opamps, rail, dt)
		if x.is_empty():
			r.error = "conflict"
			return r
		var changed := false
		for el: Element in circuit.elements:
			match el.type:
				"led", "diode":
					var vd := _v(x, el.a) - _v(x, el.b)
					if not el.on and vd > el.def.forward_voltage + 1e-9:
						el.on = true
						changed = true
					elif el.on and _diode_current(el, vd) < 0.0:
						el.on = false
						changed = true
				"zener":
					if _update_zener(el, x):
						changed = true
				"npn", "pnp":
					if _update_npn(el, x):
						changed = true
				"nmos":
					if _update_nmos(el, x):
						changed = true
				"relay":
					if _update_relay(el, x):
						changed = true
				"srlatch":
					if _update_latch(el, x, rail):
						changed = true
				"opamp":
					if _update_opamp(el, x, rail):
						changed = true
				"timer":
					if _update_timer(el, x):
						changed = true
				"mcu":
					# A time run steps the chip after each step (TransientSolver).
					if dt <= 0.0 and el.chip != null and el.pwm_t < 0.0 and _update_mcu(el, x):
						changed = true
				_:
					if GATES.has(el.type) and _update_gate(el, x, rail):
						changed = true
		if not changed:
			break

	var n := circuit.node_count
	r.solved = true
	r.node_volts = x.slice(0, n)
	for el: Element in circuit.elements:
		var vd := _v(x, el.a) - _v(x, el.b)
		var i := 0.0
		match el.type:
			"resistor":
				i = vd / maxf(el.value, 1e-6)
			"ldr", "thermistor", "motor":
				i = vd / _ohms(el)
			"nmos":
				# Drain -> source (pins G, D, S = a, b, c).
				var vds := _v(x, el.b) - _v(x, el.c)
				i = vds / maxf(el.def.series_resistance, 1e-6) if el.mode == 1 else 0.0
				if el.def.max_current > 0.0 and absf(i) > el.def.max_current:
					r.burnt[el.part_id] = true
				if el.def.max_voltage > 0.0 and vds > el.def.max_voltage:
					r.burnt[el.part_id] = true
			"relay":
				# The part's current: what flows through its contact (COM -> NO).
				if el.mode == 1:
					i = (_v(x, el.pins[2]) - _v(x, el.pins[3])) / RELAY_CONTACT_R
				if el.def.max_current > 0.0 and absf(i) > el.def.max_current:
					r.burnt[el.part_id] = true
			"led", "diode":
				i = _diode_current(el, vd) if el.on else 0.0
				if el.def.max_current > 0.0 and i > el.def.max_current:
					r.burnt[el.part_id] = true
			"zener":
				i = _zener_current(el, vd)
				if el.def.max_current > 0.0 and absf(i) > el.def.max_current:
					r.burnt[el.part_id] = true
			"pot":
				i = (_v(x, el.a) - _v(x, el.c)) / _pot_sides(el)[0]
			"battery", "mains":
				i = -x[n + batteries.find(el)]
				var limit := el.def.max_current if el.def != null and el.def.max_current > 0.0 else 1.0
				if absf(i) > limit:
					r.error = "short"
			"source":
				i = (el.value - _v(x, el.a)) / maxf(el.def.series_resistance, 1e-6)
			"npn", "pnp":
				i = _collector_current(el, x)
				if el.def.max_current > 0.0 and i > el.def.max_current:
					r.burnt[el.part_id] = true
				# Collector-emitter breakdown (pins B, C, E = a, b, c).
				if el.def.max_voltage > 0.0 and _pol(el) * (_v(x, el.b) - _v(x, el.c)) > el.def.max_voltage:
					r.burnt[el.part_id] = true
			"opamp":
				i = -x[n + batteries.size() + opamps.find(el)]
				# Its output stage can only source or sink so much.
				if el.def.max_current > 0.0 and absf(i) > el.def.max_current:
					r.burnt[el.part_id] = true
			"capacitor":
				i = el.value / dt * (vd - el.v_prev) if dt > 0.0 else 0.0
			"transformer":
				i = _secondary_current(el, x)
				if el.def.max_current > 0.0 and absf(i) > el.def.max_current:
					r.burnt[el.part_id] = true
			"inductor":
				var gl := _inductor_g(el, dt)
				i = gl[0] * vd + gl[1]
				if el.def.max_current > 0.0 and absf(i) > el.def.max_current:
					r.burnt[el.part_id] = true
			"timer":
				i = _timer_out_current(el, x)
				if el.def.max_current > 0.0 and absf(i) > el.def.max_current:
					r.burnt[el.part_id] = true
			"mcu":
				# The part's current: what its output pins source in all.
				if el.chip != null:
					for k in el.pins.size():
						if not el.chip.pin_output[k]:
							continue
						var io := _mcu_pin_current(el, k, x, rail)
						if el.def.max_current > 0.0 and absf(io) > el.def.max_current:
							r.burnt[el.part_id] = true
						i += io
					var err := chip_error(el)
					if err != "":
						r.chip_errors[el.part_id] = err
			"dff", "counter", "srlatch", "shiftreg":
				# The part's current: what its high output sources (Q, or the lit step).
				for k: int in _digital_outputs(el):
					var io := _digital_current(el, k, x, rail)
					if el.def.max_current > 0.0 and absf(io) > el.def.max_current:
						r.burnt[el.part_id] = true
					if _digital_high(el, k) and i == 0.0:
						i = io
			_:
				if GATES.has(el.type):
					# What the output sources (negative: sinks).
					i = _gate_current(el, x, rail)
					if el.def.max_current > 0.0 and absf(i) > el.def.max_current:
						r.burnt[el.part_id] = true
		if el.part_id >= 0:
			r.currents[el.part_id] = i
	# Clock edges last: the new states show from the next step.
	if dt > 0.0:
		_clock_digital(circuit, x, rail)
	return r


static func _v(x: PackedFloat64Array, node: int) -> float:
	return 0.0 if node < 0 else x[node]


## A transformer's secondary-to-primary turns ratio.
static func _turns(el: Element) -> float:
	return el.value / el.def.primary_voltage if el.def.primary_voltage > 0.0 else 0.0


## The current a transformer's secondary delivers out of S1 (amps).
static func _secondary_current(el: Element, x: PackedFloat64Array) -> float:
	var p := el.pins
	var vp := _v(x, p[0]) - _v(x, p[1])
	var vs := _v(x, p[2]) - _v(x, p[3])
	return (_turns(el) * vp - vs) / maxf(el.def.series_resistance, 1e-3)


## An inductor's companion model: [g, held current] with i = g v + held (a -> b).
## DC (dt = 0): just the winding.
static func _inductor_g(el: Element, dt: float) -> Array[float]:
	var r := maxf(el.def.series_resistance, 1e-3)
	if dt <= 0.0:
		return [1.0 / r, 0.0]
	var l_dt := el.value / dt
	var g := 1.0 / (r + l_dt)
	return [g, g * l_dt * el.i_prev]


static func _diode_current(el: Element, vd: float) -> float:
	return (vd - el.def.forward_voltage) / maxf(el.def.series_resistance, 1e-6)


## NPN state change after a solve; true if the state changed.
static func _update_npn(el: Element, x: PackedFloat64Array) -> bool:
	var vbe := _pol(el) * (_v(x, el.a) - _v(x, el.c))
	var vce := _pol(el) * (_v(x, el.b) - _v(x, el.c))
	var ib := _diode_current(el, vbe)
	var before := el.mode
	match el.mode:
		Mode.OFF:
			if vbe > el.def.forward_voltage + 1e-9:
				el.mode = Mode.ACTIVE
		Mode.ACTIVE:
			if ib < 0.0:
				el.mode = Mode.OFF
			elif vce < el.def.saturation_voltage - 1e-9:
				el.mode = Mode.SATURATED
		Mode.SATURATED:
			if ib < 0.0:
				el.mode = Mode.OFF
			elif _saturated_current(el, vce) > el.def.gain * ib + 1e-12:
				# The base can't supply what the collector would take: out of saturation.
				el.mode = Mode.ACTIVE
	return el.mode != before


static func _saturated_current(el: Element, vce: float) -> float:
	return (vce - el.def.saturation_voltage) / SAT_RESISTANCE


## Collector current, C -> E for an NPN and E -> C for a PNP.
static func _collector_current(el: Element, x: PackedFloat64Array) -> float:
	var s := _pol(el)
	match el.mode:
		Mode.ACTIVE:
			return el.def.gain * _diode_current(el, s * (_v(x, el.a) - _v(x, el.c)))
		Mode.SATURATED:
			return _saturated_current(el, s * (_v(x, el.b) - _v(x, el.c)))
	return 0.0


## 1 for an NPN, -1 for a PNP (its voltages and currents turned round).
static func _pol(el: Element) -> float:
	return -1.0 if el.type == "pnp" else 1.0


## MOSFET after a solve: on while gate-source passes the threshold. True if it changed.
static func _update_nmos(el: Element, x: PackedFloat64Array) -> bool:
	var on := 1 if _v(x, el.a) - _v(x, el.c) > el.def.forward_voltage + 1e-9 else 0
	if on == el.mode:
		return false
	el.mode = on
	return true


## Relay after a solve: the contact closes while the coil carries its pull-in
## current. True if it changed.
static func _update_relay(el: Element, x: PackedFloat64Array) -> bool:
	var coil := (_v(x, el.pins[0]) - _v(x, el.pins[1])) / maxf(el.def.series_resistance, 1e-6)
	var closed := 1 if absf(coil) >= el.def.pull_in_current - 1e-12 else 0
	if closed == el.mode:
		return false
	el.mode = closed
	return true


## SR latch after a solve: R high resets it, else S high sets it, else it holds.
static func _update_latch(el: Element, x: PackedFloat64Array, rail: float) -> bool:
	var before := el.mode
	if _v(x, el.pins[1]) > rail / 2.0:
		el.mode = 0
	elif _v(x, el.pins[0]) > rail / 2.0:
		el.mode = 1
	return el.mode != before


## A sensor's resistance for an amount of light / heat (0..1): from series_resistance
## (none) down to low_resistance (full), evenly on a log scale.
static func sensor_ohms(def: PartDef, amount: float) -> float:
	var hi := maxf(def.series_resistance, 1.0)
	var lo := clampf(def.low_resistance, 1.0, hi)
	return hi * pow(lo / hi, clampf(amount, 0.0, 1.0))


## Resistance of a sensor or motor element.
static func _ohms(el: Element) -> float:
	if SENSOR_ENV.has(el.type):
		return sensor_ohms(el.def, el.value)
	return maxf(el.value, 1e-3)


## Op-amp output state change after a solve; true if the state changed.
static func _update_opamp(el: Element, x: PackedFloat64Array, rail: float) -> bool:
	var drive := el.def.gain * (_v(x, el.a) - _v(x, el.b))
	var out := _v(x, el.c)
	var before := el.mode
	match el.mode:
		Out.LINEAR:
			if out > rail + 1e-9:
				el.mode = Out.HIGH
			elif out < -1e-9:
				el.mode = Out.LOW
		Out.HIGH:
			if drive < rail:
				el.mode = Out.LINEAR
		Out.LOW:
			if drive > 0.0:
				el.mode = Out.LINEAR
	return el.mode != before


## Builds and solves G·v = i. Returns node voltages, then battery currents, then
## op-amp output currents; or empty if singular.
static func _solve_linear(circuit: Circuit, batteries: Array[Element], opamps: Array[Element], rail: float, dt: float = 0.0) -> PackedFloat64Array:
	var n := circuit.node_count
	var size := n + batteries.size() + opamps.size()
	var a: Array[PackedFloat64Array] = []
	for i in size:
		var row := PackedFloat64Array()
		row.resize(size + 1)  # last column = right-hand side
		row.fill(0.0)
		if i < n:
			row[i] = GMIN
		a.append(row)
	for el: Element in circuit.elements:
		match el.type:
			"resistor":
				_stamp_g(a, el.a, el.b, 1.0 / maxf(el.value, 1e-6))
			"ldr", "thermistor", "motor":
				_stamp_g(a, el.a, el.b, 1.0 / _ohms(el))
			"nmos":
				if el.mode == 1:
					_stamp_g(a, el.b, el.c, 1.0 / maxf(el.def.series_resistance, 1e-6))
			"relay":
				_stamp_g(a, el.pins[0], el.pins[1], 1.0 / maxf(el.def.series_resistance, 1e-6))
				if el.mode == 1:
					_stamp_g(a, el.pins[2], el.pins[3], 1.0 / RELAY_CONTACT_R)
			"led", "diode":
				if el.on:
					_stamp_drop(a, size, el.a, el.b, 1.0 / maxf(el.def.series_resistance, 1e-6), el.def.forward_voltage)
			"zener":
				var gz := 1.0 / maxf(el.def.series_resistance, 1e-6)
				if el.mode == Zener.FORWARD:
					_stamp_drop(a, size, el.a, el.b, gz, el.def.forward_voltage)
				elif el.mode == Zener.REVERSE:
					_stamp_drop(a, size, el.b, el.a, gz, el.value)
			"pot":
				var sides := _pot_sides(el)
				_stamp_g(a, el.a, el.c, 1.0 / sides[0])
				_stamp_g(a, el.c, el.b, 1.0 / sides[1])
			"battery", "mains":
				var k := n + batteries.find(el)
				if el.a >= 0:
					a[el.a][k] += 1.0
					a[k][el.a] += 1.0
				if el.b >= 0:
					a[el.b][k] -= 1.0
					a[k][el.b] -= 1.0
				a[k][size] = el.value
			"source":
				# Norton: the voltage behind its internal resistance.
				var g := 1.0 / maxf(el.def.series_resistance, 1e-6)
				_stamp_g(a, el.a, -1, g)
				if el.a >= 0:
					a[el.a][size] += g * el.value
			"npn", "pnp":
				if el.mode != Mode.OFF:
					_stamp_npn(a, size, el)
			"opamp":
				# Output = a voltage source to the reference: Vout − gain (V+ − V−) = 0,
				# or pinned to a rail.
				var k := n + batteries.size() + opamps.find(el)
				if el.c >= 0:
					a[el.c][k] += 1.0
					a[k][el.c] += 1.0
				match el.mode:
					Out.LINEAR:
						if el.a >= 0:
							a[k][el.a] -= el.def.gain
						if el.b >= 0:
							a[k][el.b] += el.def.gain
					Out.HIGH:
						a[k][size] = rail
			"capacitor":
				if dt > 0.0:
					# Backward Euler: i = C/dt (v − v_prev), a conductance plus a source.
					var gc := el.value / dt
					_stamp_g(a, el.a, el.b, gc)
					if el.a >= 0:
						a[el.a][size] += gc * el.v_prev
					if el.b >= 0:
						a[el.b][size] -= gc * el.v_prev
			"transformer":
				# Ideal windings with the secondary's resistance r: the secondary is an EMF
				# k Vp behind r, Is = g (k Vp − Vs) out of S1; the primary draws k Is.
				var p := el.pins
				var k := _turns(el)
				var gt := 1.0 / maxf(el.def.series_resistance, 1e-3)
				_stamp_g(a, p[2], p[3], gt)
				_stamp_vccs(a, p[3], p[2], p[0], p[1], gt * k)
				_stamp_vccs(a, p[0], p[1], p[0], p[1], gt * k * k)
				_stamp_vccs(a, p[0], p[1], p[2], p[3], -gt * k)
			"inductor":
				# Norton: conductance g, and the held current g (L/dt) i_prev from a to b.
				var gl := _inductor_g(el, dt)
				_stamp_g(a, el.a, el.b, gl[0])
				if el.a >= 0:
					a[el.a][size] -= gl[1]
				if el.b >= 0:
					a[el.b][size] += gl[1]
			"timer":
				var p := el.pins
				var go := 1.0 / TIMER_OUT_R
				if el.mode == 1:
					_stamp_drop(a, size, p[Pin555.VCC], p[Pin555.OUT], go, TIMER_HIGH_DROP)
				else:
					_stamp_g(a, p[Pin555.OUT], p[Pin555.GND], go)
					_stamp_g(a, p[Pin555.DIS], p[Pin555.GND], 1.0 / TIMER_DIS_R)
			"mcu":
				# Each output pin: its duty of the battery voltage behind DIGITAL_OUT_R.
				# Inputs draw nothing.
				if el.chip != null:
					var gm := 1.0 / DIGITAL_OUT_R
					for k in el.pins.size():
						var node := el.pins[k]
						if not el.chip.pin_output[k]:
							continue
						_stamp_g(a, node, -1, gm)
						if node >= 0:
							a[node][size] += gm * rail * _pin_drive(el, k)
			"dff", "counter", "srlatch", "shiftreg":
				# Each output: the battery voltage or 0 V behind DIGITAL_OUT_R (Norton).
				var gd := 1.0 / DIGITAL_OUT_R
				for k: int in _digital_outputs(el):
					var node := el.pins[k]
					_stamp_g(a, node, -1, gd)
					if node >= 0 and _digital_high(el, k):
						a[node][size] += gd * rail
			_:
				if GATES.has(el.type):
					# Output (last pin): the battery voltage or 0 V behind DIGITAL_OUT_R.
					var out := _gate_out(el)
					_stamp_g(a, out, -1, 1.0 / DIGITAL_OUT_R)
					if out >= 0 and el.mode == 1:
						a[out][size] += rail / DIGITAL_OUT_R
	return _gauss(a, size)


## Gives a microcontroller element its chip, running `code` (compiled once per
## distinct sketch). The chip's clock is its PartDef frequency (instructions a second).
static func attach_chip(el: Element, code: String) -> void:
	if not _sketches.has(code):
		if _sketches.size() >= MAX_CACHED_SKETCHES:
			_sketches.clear()
		_sketches[code] = CCompiler.compile(code)
	var hz := el.def.frequency if el.def != null and el.def.frequency > 0.0 else MCU_DEFAULT_HZ
	el.chip = CMachine.new(_sketches[code], maxi(roundi(hz / 1000.0), 1))


## The chip's compile error or crash, "" if it runs.
static func chip_error(el: Element) -> String:
	if el.chip == null:
		return ""
	if not el.chip.program.ok:
		return el.chip.program.error
	return el.chip.error if el.chip.crashed else ""


## DC solve: the chip from power-on for MCU_DC_MS, its pins reading `x` (all 0 V if
## empty). True if its outputs came out different.
static func _update_mcu(el: Element, x: PackedFloat64Array) -> bool:
	var chip := el.chip
	var before := _mcu_outputs(chip)
	var supply := chip.supply_volts
	chip.reset()
	chip.supply_volts = supply
	for k in el.pins.size():
		chip.pin_volts[k] = _v(x, el.pins[k]) if not x.is_empty() else 0.0
	chip.run_until(MCU_DC_MS)
	return _mcu_outputs(chip) != before


## Per pin: -1 for an input, else its level 0..255.
static func _mcu_outputs(chip: CMachine) -> PackedInt32Array:
	var out := PackedInt32Array()
	for k in CMachine.PIN_COUNT:
		out.append(chip.pin_level[k] if chip.pin_output[k] else -1)
	return out


## Current out of an output pin (negative = sinking).
static func _mcu_pin_current(el: Element, k: int, x: PackedFloat64Array, rail: float) -> float:
	return (rail * _pin_drive(el, k) - _v(x, el.pins[k])) / DIGITAL_OUT_R


## Time run: the chip's pins read the step's volts, then it runs to the step's end.
static func advance_chip(el: Element, r: Result, dt: float) -> void:
	for k in el.pins.size():
		el.chip.pin_volts[k] = r.volts_at_node(el.pins[k])
	el.chip_ms += dt * 1000.0
	el.chip.run_until(el.chip_ms)


## A logic gate's output node (its last pin).
static func _gate_out(el: Element) -> int:
	return el.pins[el.pins.size() - 1] if not el.pins.is_empty() else -1


## Re-evaluates a gate from its input voltages (high above half the battery); true
## if its output flipped.
static func _update_gate(el: Element, x: PackedFloat64Array, rail: float) -> bool:
	var ins: Array[int] = []
	var n := el.pins.size() - 1
	for k in n:
		ins.append(1 if _v(x, el.pins[k]) > rail / 2.0 else 0)
	var out := 1 if DigitalSolver.eval_gate(el.type, ins) == 1 else 0
	if out == el.mode:
		return false
	el.mode = out
	return true


## Current out of a gate's output (negative = sinking).
static func _gate_current(el: Element, x: PackedFloat64Array, rail: float) -> float:
	return ((rail if el.mode == 1 else 0.0) - _v(x, _gate_out(el))) / DIGITAL_OUT_R


## Pin indexes of a digital chip's outputs.
static func _digital_outputs(el: Element) -> Array[int]:
	if el.type == "dff" or el.type == "srlatch":
		return [PinFF.Q, PinFF.QN]
	var out: Array[int] = []
	if el.type == "shiftreg":
		for k in DigitalSolver.SHIFT_BITS:
			out.append(2 + k)
		return out
	for k in COUNTER_STEPS:
		out.append(1 + k)
	return out


## True if output pin `k` is driven high in the chip's present state.
static func _digital_high(el: Element, k: int) -> bool:
	if el.type == "dff" or el.type == "srlatch":
		return (el.mode == 1) == (k == PinFF.Q)
	if el.type == "shiftreg":
		return (el.mode >> (k - 2)) & 1 == 1
	return k - 1 == el.mode


## Current out of output pin `k` (negative = sinking).
static func _digital_current(el: Element, k: int, x: PackedFloat64Array, rail: float) -> float:
	var v := _v(x, el.pins[k])
	return ((rail if _digital_high(el, k) else 0.0) - v) / DIGITAL_OUT_R


## After a time step: rising CLK edges clock the digital chips (D -> Q, counter + 1).
static func _clock_digital(circuit: Circuit, x: PackedFloat64Array, rail: float) -> void:
	for el: Element in circuit.elements:
		if el.type != "dff" and el.type != "counter" and el.type != "shiftreg":
			continue
		var clk_pin := 0 if el.type == "counter" else PinFF.CLK
		var level := 1 if _v(x, el.pins[clk_pin]) > rail / 2.0 else 0
		if el.clk == 0 and level == 1:
			var d := 1 if _v(x, el.pins[PinFF.D]) > rail / 2.0 else 0
			if el.type == "dff":
				el.mode = d
			elif el.type == "shiftreg":
				el.mode = ((el.mode << 1) | d) & ((1 << DigitalSolver.SHIFT_BITS) - 1)
			else:
				el.mode = (el.mode + 1) % COUNTER_STEPS
		el.clk = level


## 555 latch after a solve; true if it changed. TRG under 1/3 of the supply sets it,
## THR over 2/3 resets it; an unpowered chip is reset.
static func _update_timer(el: Element, x: PackedFloat64Array) -> bool:
	if el.hold:
		return false
	var p := el.pins
	var gnd := _v(x, p[Pin555.GND])
	var supply := _v(x, p[Pin555.VCC]) - gnd
	var before := el.mode
	if supply < 1.0:
		el.mode = 0
	elif _v(x, p[Pin555.TRG]) - gnd < supply / 3.0:
		el.mode = 1
	elif _v(x, p[Pin555.THR]) - gnd > supply * 2.0 / 3.0:
		el.mode = 0
	return el.mode != before


## Current out of the 555's OUT pin (negative = sinking).
static func _timer_out_current(el: Element, x: PackedFloat64Array) -> float:
	var p := el.pins
	var out := _v(x, p[Pin555.OUT])
	if el.mode == 1:
		return (_v(x, p[Pin555.VCC]) - out - TIMER_HIGH_DROP) / TIMER_OUT_R
	return -(out - _v(x, p[Pin555.GND])) / TIMER_OUT_R


static func _stamp_g(a: Array[PackedFloat64Array], p: int, q: int, g: float) -> void:
	if p >= 0:
		a[p][p] += g
	if q >= 0:
		a[q][q] += g
	if p >= 0 and q >= 0:
		a[p][q] -= g
		a[q][p] -= g


## A fixed voltage drop `drop` (p -> q) behind conductance g: current g (Vp − Vq − drop).
static func _stamp_drop(a: Array[PackedFloat64Array], size: int, p: int, q: int, g: float, drop: float) -> void:
	_stamp_g(a, p, q, g)
	# Norton: the drop as a current source q <- p.
	if p >= 0:
		a[p][size] += g * drop
	if q >= 0:
		a[q][size] -= g * drop


## A conducting NPN: base-emitter diode, plus the collector as a current source
## (active) or a small drop (saturated). A PNP is the same turned round.
static func _stamp_npn(a: Array[PackedFloat64Array], size: int, el: Element) -> void:
	var g := 1.0 / maxf(el.def.series_resistance, 1e-6)
	if el.type == "pnp":
		_stamp_drop(a, size, el.c, el.a, g, el.def.forward_voltage)
		if el.mode == Mode.ACTIVE:
			# Collector current gain x Ib = gm (Ve − Vb − Vf), flowing E -> C.
			var gp := el.def.gain * g
			_stamp_vccs(a, el.c, el.b, el.c, el.a, gp)
			if el.c >= 0:
				a[el.c][size] += gp * el.def.forward_voltage
			if el.b >= 0:
				a[el.b][size] -= gp * el.def.forward_voltage
		else:
			_stamp_drop(a, size, el.c, el.b, 1.0 / SAT_RESISTANCE, el.def.saturation_voltage)
		return
	_stamp_drop(a, size, el.a, el.c, g, el.def.forward_voltage)
	if el.mode == Mode.ACTIVE:
		# Collector current gain x Ib = gm (Vb − Ve − Vf), flowing C -> E.
		var gm := el.def.gain * g
		_stamp_vccs(a, el.b, el.c, el.a, el.c, gm)
		if el.b >= 0:
			a[el.b][size] += gm * el.def.forward_voltage
		if el.c >= 0:
			a[el.c][size] -= gm * el.def.forward_voltage
	else:
		_stamp_drop(a, size, el.b, el.c, 1.0 / SAT_RESISTANCE, el.def.saturation_voltage)


## Current gm (V[cp] − V[cn]) flowing from node p to node q.
static func _stamp_vccs(a: Array[PackedFloat64Array], p: int, q: int, cp: int, cn: int, gm: float) -> void:
	for pair: Array in [[p, 1.0], [q, -1.0]]:
		var row: int = pair[0]
		if row < 0:
			continue
		var s: float = pair[1]
		if cp >= 0:
			a[row][cp] += s * gm
		if cn >= 0:
			a[row][cn] -= s * gm


## Gaussian elimination with partial pivoting on an augmented matrix.
static func _gauss(a: Array[PackedFloat64Array], size: int) -> PackedFloat64Array:
	for col in size:
		var best := col
		for row in range(col + 1, size):
			if absf(a[row][col]) > absf(a[best][col]):
				best = row
		if absf(a[best][col]) < PIVOT_EPS:
			return PackedFloat64Array()
		if best != col:
			var tmp := a[col]
			a[col] = a[best]
			a[best] = tmp
		var pivot_row := a[col]
		for row in range(col + 1, size):
			var r := a[row]
			var f := r[col] / pivot_row[col]
			if f == 0.0:
				continue
			for c in range(col, size + 1):
				r[c] -= f * pivot_row[c]
			a[row] = r
	var x := PackedFloat64Array()
	x.resize(size)
	for row in range(size - 1, -1, -1):
		var r := a[row]
		var sum := r[size]
		for c in range(row + 1, size):
			sum -= r[c] * x[c]
		x[row] = sum / r[row]
	return x


## Zener state change after a solve; true if the state changed.
static func _update_zener(el: Element, x: PackedFloat64Array) -> bool:
	var vd := _v(x, el.a) - _v(x, el.b)
	var before := el.mode
	match el.mode:
		Zener.OFF:
			if vd > el.def.forward_voltage + 1e-9:
				el.mode = Zener.FORWARD
			elif -vd > el.value + 1e-9:
				el.mode = Zener.REVERSE
		Zener.FORWARD:
			if _diode_current(el, vd) < 0.0:
				el.mode = Zener.OFF
		Zener.REVERSE:
			if -vd - el.value < 0.0:
				el.mode = Zener.OFF
	return el.mode != before


## Current A -> K (negative while it conducts in breakdown).
static func _zener_current(el: Element, vd: float) -> float:
	var rs := maxf(el.def.series_resistance, 1e-6)
	match el.mode:
		Zener.FORWARD:
			return (vd - el.def.forward_voltage) / rs
		Zener.REVERSE:
			return -(-vd - el.value) / rs
	return 0.0


## [A-W, W-B] resistances of a potentiometer.
static func _pot_sides(el: Element) -> Array[float]:
	var track := el.def.series_resistance
	var w := clampf(el.value, 0.0, 1.0)
	return [maxf(track * w, POT_MIN_R), maxf(track * (1.0 - w), POT_MIN_R)]


## What output pin `k` drives, as a share of the battery: its duty, or in a PWM
## stretch of a DC solve fully high (1) or low (0).
static func _pin_drive(el: Element, k: int) -> float:
	var duty := el.chip.pin_duty(k)
	if el.pwm_t < 0.0:
		return duty
	return 1.0 if duty > el.pwm_t else 0.0


## The PWM duties strictly between 0 and 1 of every chip's output pins, sorted: the
## points where the cycle's stretches change (every pin's PWM starts high together).
static func _pwm_cuts(circuit: Circuit) -> Array[float]:
	var cuts: Array[float] = []
	for el: Element in circuit.elements:
		if el.chip == null:
			continue
		for k in el.pins.size():
			var d := el.chip.pin_duty(k)
			if d > 0.0 and d < 1.0 and not cuts.has(d):
				cuts.append(d)
	cuts.sort()
	return cuts


## A DC solve of a circuit with PWM pins: one solve per stretch of the cycle (pins
## fully high or low, the chips as they are), averaged by the stretch's length.
## Burns and shorts in any stretch count.
static func _pwm_average(circuit: Circuit, cuts: Array[float], first: Result, batteries: Array[Element],
		opamps: Array[Element], rail: float) -> Result:
	var bounds: Array[float] = [0.0]
	bounds.append_array(cuts)
	bounds.append(1.0)
	var out := Result.new()
	out.solved = true
	out.chip_errors = first.chip_errors
	for s in bounds.size() - 1:
		var w := bounds[s + 1] - bounds[s]
		for el: Element in circuit.elements:
			if el.chip != null:
				el.pwm_t = (bounds[s] + bounds[s + 1]) / 2.0
		var r := _iterate(circuit, batteries, opamps, rail, 0.0)
		if not r.solved:
			out = r
			break
		if r.error != "":
			out.error = r.error
		if out.node_volts.is_empty():
			out.node_volts.resize(r.node_volts.size())
			out.node_volts.fill(0.0)
		for i in r.node_volts.size():
			out.node_volts[i] += w * r.node_volts[i]
		for id: int in r.currents:
			out.currents[id] = float(out.currents.get(id, 0.0)) + w * float(r.currents[id])
		for id: int in r.burnt:
			out.burnt[id] = true
	for el: Element in circuit.elements:
		el.pwm_t = -1.0
	return out
