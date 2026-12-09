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
const TYPES := ["resistor", "led", "diode", "zener", "battery", "source", "npn", "opamp", "pot",
	"capacitor", "timer", "dff", "counter"]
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
	## Capacitors: the voltage (a − b) at the end of the previous time step.
	var v_prev: float = 0.0
	## Digital chips: CLK level at the last step (-1 = not seen yet: no edge on the first).
	var clk: int = -1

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
				if el.type == "battery" and (int(net_node[net]) == el.a or int(net_node[net]) == el.b):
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
		if e["type"] == "battery":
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
		var el := circuit.add(type, nodes[0], nodes[1] if nodes.size() > 1 else -1, value, def, int(e["part_id"]),
			nodes[2] if nodes.size() > 2 else -1)
		el.pins = PackedInt32Array(nodes)
	return {"circuit": circuit, "net_node": net_node}


## Solves the circuit. dt = 0: a DC solve (every part's state starts fresh,
## capacitors are open). dt > 0: one time step of TransientSolver: parts keep their
## state from the last step and capacitors use their v_prev (the caller updates it).
static func solve_circuit(circuit: Circuit, dt: float = 0.0) -> Result:
	var r := Result.new()
	var batteries: Array[Element] = []
	var opamps: Array[Element] = []
	for el: Element in circuit.elements:
		if el.type == "battery":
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
	var rail := batteries[0].value

	var x := PackedFloat64Array()
	if dt <= 0.0:
		for el: Element in circuit.elements:
			el.on = false
			el.mode = 0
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
				"npn":
					if _update_npn(el, x):
						changed = true
				"opamp":
					if _update_opamp(el, x, rail):
						changed = true
				"timer":
					if _update_timer(el, x):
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
			"battery":
				i = -x[n + batteries.find(el)]
				var limit := el.def.max_current if el.def != null and el.def.max_current > 0.0 else 1.0
				if absf(i) > limit:
					r.error = "short"
			"source":
				i = (el.value - _v(x, el.a)) / maxf(el.def.series_resistance, 1e-6)
			"npn":
				i = _collector_current(el, x)
				if el.def.max_current > 0.0 and i > el.def.max_current:
					r.burnt[el.part_id] = true
			"opamp":
				i = -x[n + batteries.size() + opamps.find(el)]
				# Its output stage can only source or sink so much.
				if el.def.max_current > 0.0 and absf(i) > el.def.max_current:
					r.burnt[el.part_id] = true
			"capacitor":
				i = el.value / dt * (vd - el.v_prev) if dt > 0.0 else 0.0
			"timer":
				i = _timer_out_current(el, x)
				if el.def.max_current > 0.0 and absf(i) > el.def.max_current:
					r.burnt[el.part_id] = true
			"dff", "counter":
				# The part's current: what its high output sources (Q, or the lit step).
				for k: int in _digital_outputs(el):
					var io := _digital_current(el, k, x, rail)
					if el.def.max_current > 0.0 and absf(io) > el.def.max_current:
						r.burnt[el.part_id] = true
					if _digital_high(el, k):
						i = io
		if el.part_id >= 0:
			r.currents[el.part_id] = i
	# Clock edges last: the new states show from the next step.
	if dt > 0.0:
		_clock_digital(circuit, x, rail)
	return r


static func _v(x: PackedFloat64Array, node: int) -> float:
	return 0.0 if node < 0 else x[node]


static func _diode_current(el: Element, vd: float) -> float:
	return (vd - el.def.forward_voltage) / maxf(el.def.series_resistance, 1e-6)


## NPN state change after a solve; true if the state changed.
static func _update_npn(el: Element, x: PackedFloat64Array) -> bool:
	var vbe := _v(x, el.a) - _v(x, el.c)
	var vce := _v(x, el.b) - _v(x, el.c)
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


static func _collector_current(el: Element, x: PackedFloat64Array) -> float:
	match el.mode:
		Mode.ACTIVE:
			return el.def.gain * _diode_current(el, _v(x, el.a) - _v(x, el.c))
		Mode.SATURATED:
			return _saturated_current(el, _v(x, el.b) - _v(x, el.c))
	return 0.0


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
			"battery":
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
			"npn":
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
			"timer":
				var p := el.pins
				var go := 1.0 / TIMER_OUT_R
				if el.mode == 1:
					_stamp_drop(a, size, p[Pin555.VCC], p[Pin555.OUT], go, TIMER_HIGH_DROP)
				else:
					_stamp_g(a, p[Pin555.OUT], p[Pin555.GND], go)
					_stamp_g(a, p[Pin555.DIS], p[Pin555.GND], 1.0 / TIMER_DIS_R)
			"dff", "counter":
				# Each output: the battery voltage or 0 V behind DIGITAL_OUT_R (Norton).
				var gd := 1.0 / DIGITAL_OUT_R
				for k: int in _digital_outputs(el):
					var node := el.pins[k]
					_stamp_g(a, node, -1, gd)
					if node >= 0 and _digital_high(el, k):
						a[node][size] += gd * rail
	return _gauss(a, size)


## Pin indexes of a digital chip's outputs.
static func _digital_outputs(el: Element) -> Array[int]:
	if el.type == "dff":
		return [PinFF.Q, PinFF.QN]
	var out: Array[int] = []
	for k in COUNTER_STEPS:
		out.append(1 + k)
	return out


## True if output pin `k` is driven high in the chip's present state.
static func _digital_high(el: Element, k: int) -> bool:
	if el.type == "dff":
		return (el.mode == 1) == (k == PinFF.Q)
	return k - 1 == el.mode


## Current out of output pin `k` (negative = sinking).
static func _digital_current(el: Element, k: int, x: PackedFloat64Array, rail: float) -> float:
	var v := _v(x, el.pins[k])
	return ((rail if _digital_high(el, k) else 0.0) - v) / DIGITAL_OUT_R


## After a time step: rising CLK edges clock the digital chips (D -> Q, counter + 1).
static func _clock_digital(circuit: Circuit, x: PackedFloat64Array, rail: float) -> void:
	for el: Element in circuit.elements:
		if el.type != "dff" and el.type != "counter":
			continue
		var clk_pin := PinFF.CLK if el.type == "dff" else 0
		var level := 1 if _v(x, el.pins[clk_pin]) > rail / 2.0 else 0
		if el.clk == 0 and level == 1:
			if el.type == "dff":
				el.mode = 1 if _v(x, el.pins[PinFF.D]) > rail / 2.0 else 0
			else:
				el.mode = (el.mode + 1) % COUNTER_STEPS
		el.clk = level


## 555 latch after a solve; true if it changed. TRG under 1/3 of the supply sets it,
## THR over 2/3 resets it; an unpowered chip is reset.
static func _update_timer(el: Element, x: PackedFloat64Array) -> bool:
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
## (active) or a small drop (saturated).
static func _stamp_npn(a: Array[PackedFloat64Array], size: int, el: Element) -> void:
	var g := 1.0 / maxf(el.def.series_resistance, 1e-6)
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
