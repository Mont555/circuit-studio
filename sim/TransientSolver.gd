class_name TransientSolver
extends RefCounted
## Time-based simulation (GDD "Simulation §4"): steps an analog circuit in fixed time
## increments with backward Euler. Each step is an AnalogSolver solve with dt > 0, in
## which capacitors and inductors become a conductance plus a source and parts
## (diodes, transistors, the 555 latch) keep their state from the step before.
## Everything starts at rest: capacitors empty, inductors without current, the 555
## reset. Signal sources can follow a schedule (volts from given times on).
##
## Coil kicks: switching a coil's current off makes a spike within microseconds, far
## faster than a time step. So when the circuit has an inductor, each step first
## solves a KICK_DT look from the step's start state: with no path for the coil's
## current (no flyback diode) the spike shows there, and whatever it burns (a
## transistor past its max_voltage) is recorded as burnt and as `kicked`. The look
## itself changes nothing.
##
## Headless, no Nodes.

## The switching instant the kick look solves (a transistor turns off in about this).
const KICK_DT := 1e-6


## Every step's node voltages and part currents.
class Result:
	## False without a battery, or if a step's matrix was singular.
	var solved: bool = false
	## "", "no_battery", "short", "conflict" (as AnalogSolver.Result.error).
	var error: String = ""
	var dt: float = 0.0
	## Step i is at time (i + 1) * dt.
	var steps: int = 0
	## Per step: node voltages (AnalogSolver node order).
	var node_volts: Array[PackedFloat64Array] = []
	## part id -> PackedFloat64Array, one current per step (AnalogSolver conventions).
	var currents: Dictionary = {}
	## part id -> true: burnt out at some step.
	var burnt: Dictionary = {}
	## part id -> true: burnt by a coil's switch-off spike (also in burnt).
	var kicked: Dictionary = {}
	## Netlist path only: net id -> node index (-1 = reference).
	var net_node: Dictionary = {}
	var short_nets: Array[int] = []
	## part id -> a microcontroller's compile error or crash.
	var chip_errors: Dictionary = {}

	func time_of(step: int) -> float:
		return (step + 1) * dt

	func has_short() -> bool:
		return error == "short" or error == "conflict"

	## A part's current over time (empty if unknown).
	func current_series(part_id: int) -> PackedFloat64Array:
		return currents.get(part_id, PackedFloat64Array())

	## A node's voltage over time (all zeros for the reference).
	func node_series(node: int) -> PackedFloat64Array:
		var out := PackedFloat64Array()
		out.resize(steps)
		out.fill(0.0)
		if node >= 0:
			for i in steps:
				out[i] = node_volts[i][node]
		return out

	func net_series(net: int) -> PackedFloat64Array:
		return node_series(int(net_node.get(net, -1)))

	## One step as an AnalogSolver.Result (for the canvas and the Probe).
	func frame(step: int) -> AnalogSolver.Result:
		var r := AnalogSolver.Result.new()
		r.error = error
		r.net_node = net_node
		r.short_nets = short_nets
		r.burnt = burnt
		if steps == 0:
			return r
		var i := clampi(step, 0, steps - 1)
		r.solved = true
		r.node_volts = node_volts[i]
		for id: int in currents:
			r.currents[id] = (currents[id] as PackedFloat64Array)[i]
		return r

	## The step showing at `seconds` into the run, looping (for the canvas playback).
	func step_at(seconds: float) -> int:
		if steps == 0 or dt <= 0.0:
			return 0
		return int(fposmod(seconds, steps * dt) / dt) % steps


## Runs the schematic for `duration` seconds in steps of `dt`. `schedule` drives
## signal sources by label: {label: [[seconds, volts], ...]} in time order.
static func run(netlist: Netlist, duration: float, dt: float, source_volts: Dictionary = {},
		schedule: Dictionary = {}) -> Result:
	var built := AnalogSolver.build_circuit(netlist, source_volts)
	if built.is_empty():
		var none := Result.new()
		none.error = "no_battery"
		return none
	var circuit: AnalogSolver.Circuit = built["circuit"]
	var sources: Array = []
	for e: Dictionary in netlist.entries:
		if e["type"] != "source" or not schedule.has(str(e["label"])):
			continue
		for el: AnalogSolver.Element in circuit.elements:
			if el.part_id == int(e["part_id"]):
				sources.append([el, schedule[str(e["label"])]])
	var result := run_circuit(circuit, duration, dt, sources)
	result.net_node = built["net_node"]
	if result.has_short():
		var dc := AnalogSolver.Result.new()
		dc.error = result.error
		AnalogSolver.finish_result(dc, circuit, result.net_node)
		result.short_nets = dc.short_nets
	return result


## Runs a circuit (the generator's reference builds use this directly). `sources`:
## [[source Element, [[seconds, volts], ...]], ...], each source at the volts of the
## last entry at or before the end of a step.
static func run_circuit(circuit: AnalogSolver.Circuit, duration: float, dt: float, sources: Array = []) -> Result:
	var result := Result.new()
	result.dt = dt
	var n := maxi(int(ceil(duration / dt - 1e-9)), 1)
	var has_coil := false
	# Mains: [element, RMS volts]; its volts follow the sine.
	var mains: Array = []
	for el: AnalogSolver.Element in circuit.elements:
		el.on = false
		el.mode = 0
		el.v_prev = 0.0
		el.i_prev = 0.0
		el.clk = -1
		el.chip_ms = 0.0
		if el.chip != null:
			el.chip.reset()
		has_coil = has_coil or el.type == "inductor"
		if el.type == "mains":
			mains.append([el, el.value])
	# Plain Arrays while running: packed arrays read out of a Dictionary are copies.
	var series: Dictionary = {}
	var prev := PackedFloat64Array()
	prev.resize(circuit.node_count)
	prev.fill(0.0)
	# The kick look only matters when a coil carries current and something switches:
	# a source changed, or a part changed state in the step before.
	var switched := true
	for i in n:
		var moved := _set_sources(sources, (i + 1) * dt)
		_set_mains(mains, (i + 1) * dt)
		if has_coil and (moved or switched or not mains.is_empty()) and _coil_carries(circuit):
			for id: int in _kick_look(circuit):
				result.burnt[id] = true
				result.kicked[id] = true
		var before := _switch_states(circuit) if has_coil else PackedInt32Array()
		var r := _step(circuit, dt, prev)
		switched = has_coil and _switch_states(circuit) != before
		if r.error != "":
			result.error = r.error
			break
		for id: int in r.burnt:
			result.burnt[id] = true
		result.node_volts.append(r.node_volts)
		for id: int in r.currents:
			if not series.has(id):
				series[id] = []
			(series[id] as Array).append(float(r.currents[id]))
		prev = r.node_volts
		result.steps = i + 1
	_restore_mains(mains)
	for el: AnalogSolver.Element in circuit.elements:
		var err := AnalogSolver.chip_error(el)
		if err != "":
			result.chip_errors[el.part_id] = err
	for id: int in series:
		result.currents[id] = PackedFloat64Array(series[id])
	result.solved = result.error == "" and result.steps > 0
	if result.error == "" and result.steps == 0:
		result.error = "no_battery"
	return result


## One time step of `dt` from node voltages `prev`. If a 555 latch flips in it, the
## step is split where its threshold is crossed (linearly between the step's ends):
## the old latch state up to the crossing, the new one after. Flipping for the whole
## step instead ends each phase up to a step early, and the error carries into the
## next phase: a lopsided astable (R1 >> R2, a low phase of a few steps) then ran
## several percent fast.
## Ends with capacitors and inductors advanced to the step's end.
static func _step(circuit: AnalogSolver.Circuit, dt: float, prev: PackedFloat64Array) -> AnalogSolver.Result:
	var saved := _save_state(circuit)
	var r := AnalogSolver.solve_circuit(circuit, dt)
	if r.error != "" or not _latch_flipped(circuit, saved):
		if r.error == "":
			_advance_state(circuit, r, dt)
		return r
	# Where would the old latch state cross its threshold?
	_restore_state(circuit, saved)
	_hold_timers(circuit, true)
	var held := AnalogSolver.solve_circuit(circuit, dt)
	var f := 1.0 if held.error != "" else _crossing_fraction(circuit, prev, held.node_volts)
	_restore_state(circuit, saved)
	if f <= 1e-6 or f >= 1.0 - 1e-6:
		_hold_timers(circuit, false)
		var whole := AnalogSolver.solve_circuit(circuit, dt)
		if whole.error == "":
			_advance_state(circuit, whole, dt)
		return whole
	var first := AnalogSolver.solve_circuit(circuit, f * dt)
	_hold_timers(circuit, false)
	if first.error != "":
		return first
	_advance_state(circuit, first, f * dt)
	var rest := AnalogSolver.solve_circuit(circuit, (1.0 - f) * dt)
	if rest.error == "":
		_advance_state(circuit, rest, (1.0 - f) * dt)
	for id: int in first.burnt:
		rest.burnt[id] = true
	return rest


## The coil-kick look: a KICK_DT solve from the step's start state (sources already
## at the step's values), then everything put back. Returns the part ids it burns.
static func _kick_look(circuit: AnalogSolver.Circuit) -> Array[int]:
	var saved := _save_state(circuit)
	var r := AnalogSolver.solve_circuit(circuit, KICK_DT)
	_restore_state(circuit, saved)
	var out: Array[int] = []
	if r.error == "":
		for id: int in r.burnt:
			out.append(id)
	return out


## Each scheduled source at its volts for time `t`. True if any changed.
static func _set_sources(sources: Array, t: float) -> bool:
	var moved := false
	for s: Array in sources:
		var el: AnalogSolver.Element = s[0]
		var was := el.value
		for point: Array in s[1]:
			if float(point[0]) <= t + 1e-9:
				el.value = float(point[1])
		moved = moved or el.value != was
	return moved


## True if any inductor carries current.
static func _coil_carries(circuit: AnalogSolver.Circuit) -> bool:
	for el: AnalogSolver.Element in circuit.elements:
		if el.type == "inductor" and absf(el.i_prev) > 1e-9:
			return true
	return false


## Every part's switching state (diode on, transistor / latch mode), to spot a change.
static func _switch_states(circuit: AnalogSolver.Circuit) -> PackedInt32Array:
	var out := PackedInt32Array()
	for el: AnalogSolver.Element in circuit.elements:
		out.append((1 if el.on else 0) + 2 * el.mode)
	return out


## Capacitors keep the voltage, inductors the current, they reached in a solve of
## length dt (the inductor's current depends on it).
static func _advance_state(circuit: AnalogSolver.Circuit, r: AnalogSolver.Result, dt: float) -> void:
	for el: AnalogSolver.Element in circuit.elements:
		var vd := r.volts_at_node(el.a) - r.volts_at_node(el.b)
		if el.type == "capacitor":
			el.v_prev = vd
		elif el.chip != null:
			AnalogSolver.advance_chip(el, r, dt)
		elif el.type == "inductor":
			var gl := AnalogSolver._inductor_g(el, dt)
			el.i_prev = gl[0] * vd + gl[1]


## The state parts carry between steps: [on, mode, v_prev, clk, i_prev] per element.
static func _save_state(circuit: AnalogSolver.Circuit) -> Array:
	var out: Array = []
	for el: AnalogSolver.Element in circuit.elements:
		out.append([el.on, el.mode, el.v_prev, el.clk, el.i_prev])
	return out


static func _restore_state(circuit: AnalogSolver.Circuit, saved: Array) -> void:
	for i in circuit.elements.size():
		var el := circuit.elements[i]
		var s: Array = saved[i]
		el.on = s[0]
		el.mode = s[1]
		el.v_prev = s[2]
		el.clk = s[3]
		el.i_prev = s[4]


static func _hold_timers(circuit: AnalogSolver.Circuit, hold: bool) -> void:
	for el: AnalogSolver.Element in circuit.elements:
		el.hold = hold


static func _latch_flipped(circuit: AnalogSolver.Circuit, saved: Array) -> bool:
	for i in circuit.elements.size():
		var el := circuit.elements[i]
		if el.type == "timer" and el.mode != int((saved[i] as Array)[1]):
			return true
	return false


## The earliest share of the step (0..1) at which a 555 crosses the threshold that
## flips it, from its pin voltages at the step's start (`v0`) and end (`v1`, solved
## with the latch held); 1 if none does. Set: TRG falls under 1/3 of the supply;
## reset: THR rises over 2/3.
static func _crossing_fraction(circuit: AnalogSolver.Circuit, v0: PackedFloat64Array, v1: PackedFloat64Array) -> float:
	var best := 1.0
	for el: AnalogSolver.Element in circuit.elements:
		if el.type != "timer":
			continue
		var p := el.pins
		var supply := _at(v1, p[AnalogSolver.Pin555.VCC]) - _at(v1, p[AnalogSolver.Pin555.GND])
		if supply < 1.0:
			continue
		var g0: float
		var g1: float
		if el.mode == 0:
			# Distance above the set threshold (TRG − supply/3), from the GND pin.
			g0 = _at(v0, p[AnalogSolver.Pin555.TRG]) - _at(v0, p[AnalogSolver.Pin555.GND]) - supply / 3.0
			g1 = _at(v1, p[AnalogSolver.Pin555.TRG]) - _at(v1, p[AnalogSolver.Pin555.GND]) - supply / 3.0
		else:
			# Distance below the reset threshold (2/3 supply − THR).
			g0 = supply * 2.0 / 3.0 - (_at(v0, p[AnalogSolver.Pin555.THR]) - _at(v0, p[AnalogSolver.Pin555.GND]))
			g1 = supply * 2.0 / 3.0 - (_at(v1, p[AnalogSolver.Pin555.THR]) - _at(v1, p[AnalogSolver.Pin555.GND]))
		if g0 > 0.0 and g1 <= 0.0:
			best = minf(best, g0 / (g0 - g1))
	return best


static func _at(v: PackedFloat64Array, node: int) -> float:
	return 0.0 if node < 0 or node >= v.size() else v[node]


## Each mains supply at its sine for time `t` (RMS volts x sqrt 2 at the peaks).
static func _set_mains(mains: Array, t: float) -> void:
	for m: Array in mains:
		var el: AnalogSolver.Element = m[0]
		el.value = float(m[1]) * sqrt(2.0) * sin(TAU * el.def.frequency * t)


## Puts the mains supplies back to their RMS volts after a run.
static func _restore_mains(mains: Array) -> void:
	for m: Array in mains:
		(m[0] as AnalogSolver.Element).value = float(m[1])
