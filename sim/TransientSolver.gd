class_name TransientSolver
extends RefCounted
## Time-based simulation (GDD "Simulation §4"): steps an analog circuit in fixed time
## increments with backward Euler. Each step is an AnalogSolver solve with dt > 0, in
## which capacitors become a conductance plus a source and parts (diodes, transistors,
## the 555 latch) keep their state from the step before. Everything starts at rest:
## capacitors empty, the 555 reset. Headless, no Nodes.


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
	## Netlist path only: net id -> node index (-1 = reference).
	var net_node: Dictionary = {}
	var short_nets: Array[int] = []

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


## Runs the schematic for `duration` seconds in steps of `dt`.
static func run(netlist: Netlist, duration: float, dt: float, source_volts: Dictionary = {}) -> Result:
	var built := AnalogSolver.build_circuit(netlist, source_volts)
	if built.is_empty():
		var none := Result.new()
		none.error = "no_battery"
		return none
	var circuit: AnalogSolver.Circuit = built["circuit"]
	var result := run_circuit(circuit, duration, dt)
	result.net_node = built["net_node"]
	if result.has_short():
		var dc := AnalogSolver.Result.new()
		dc.error = result.error
		AnalogSolver.finish_result(dc, circuit, result.net_node)
		result.short_nets = dc.short_nets
	return result


## Runs a circuit (the generator's reference builds use this directly).
static func run_circuit(circuit: AnalogSolver.Circuit, duration: float, dt: float) -> Result:
	var result := Result.new()
	result.dt = dt
	var n := maxi(int(ceil(duration / dt - 1e-9)), 1)
	for el: AnalogSolver.Element in circuit.elements:
		el.on = false
		el.mode = 0
		el.v_prev = 0.0
		el.clk = -1
	# Plain Arrays while running: packed arrays read out of a Dictionary are copies.
	var series: Dictionary = {}
	for i in n:
		var r := AnalogSolver.solve_circuit(circuit, dt)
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
		for el: AnalogSolver.Element in circuit.elements:
			if el.type == "capacitor":
				el.v_prev = r.volts_at_node(el.a) - r.volts_at_node(el.b)
		result.steps = i + 1
	for id: int in series:
		result.currents[id] = PackedFloat64Array(series[id])
	result.solved = result.error == "" and result.steps > 0
	if result.error == "" and result.steps == 0:
		result.error = "no_battery"
	return result
