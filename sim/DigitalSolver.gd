class_name DigitalSolver
extends RefCounted
## Three-valued (0 / 1 / X) logic solver over a Netlist (GDD "Simulation §2").
##
## Every iteration recomputes each net from its drivers (input terminals, ground,
## rails, gate outputs) using the previous iteration's values as gate inputs.
## Repeats until nothing changes, or reports "oscillating" after MAX_ITERATIONS.

const LOW := 0
const HIGH := 1
const X := 2
const MAX_ITERATIONS := 100

const GATES := ["buffer", "not", "and", "nand", "or", "nor", "xor", "xnor"]


class Result:
	extends RefCounted
	var nets: PackedInt32Array = PackedInt32Array()
	var settled: bool = false
	var iterations: int = 0
	## Nets driven to 0 and 1 at the same time.
	var short_nets: Array[int] = []

	func value_of(net: int) -> int:
		if net < 0 or net >= nets.size():
			return DigitalSolver.X
		return nets[net]

	func has_short() -> bool:
		return not short_nets.is_empty()


static func is_gate(sim_type: String) -> bool:
	return sim_type in GATES


## inputs: terminal label -> 0/1 (or bool). Unlisted input terminals read as 0.
static func solve(netlist: Netlist, inputs: Dictionary = {}) -> Result:
	var result := Result.new()
	# Start from all-LOW (not X) so feedback loops such as a NOT ring actually oscillate.
	var nets := PackedInt32Array()
	nets.resize(netlist.net_count)
	nets.fill(LOW)
	var shorts: Array[int] = []
	for i in range(1, MAX_ITERATIONS + 1):
		shorts.clear()
		var next := _step(netlist, inputs, nets, shorts)
		result.iterations = i
		if next == nets:
			result.settled = true
			break
		nets = next
	result.nets = nets
	result.short_nets = shorts
	return result


static func eval_gate(sim_type: String, ins: Array[int]) -> int:
	if ins.is_empty():
		return X
	match sim_type:
		"buffer":
			return ins[0]
		"not":
			return _invert(ins[0])
		"and":
			return _and(ins)
		"nand":
			return _invert(_and(ins))
		"or":
			return _or(ins)
		"nor":
			return _invert(_or(ins))
		"xor":
			return _xor(ins)
		"xnor":
			return _invert(_xor(ins))
	return X


static func _step(netlist: Netlist, inputs: Dictionary, nets: PackedInt32Array, shorts: Array[int]) -> PackedInt32Array:
	var n := nets.size()
	var drive_low := PackedByteArray()
	var drive_high := PackedByteArray()
	var drive_x := PackedByteArray()
	drive_low.resize(n)
	drive_high.resize(n)
	drive_x.resize(n)
	drive_low.fill(0)
	drive_high.fill(0)
	drive_x.fill(0)

	for e: Dictionary in netlist.entries:
		var type: String = e["type"]
		var pins: Array[int] = e["pin_nets"]
		if pins.is_empty():
			continue
		var out_net := -1
		var v := X
		if type == "input":
			out_net = pins[0]
			v = _to_logic(inputs.get(e["label"], LOW))
		elif type == "ground":
			out_net = pins[0]
			v = LOW
		elif type == "rail":
			out_net = pins[0]
			v = HIGH
		elif is_gate(type):
			out_net = pins[pins.size() - 1]
			var ins: Array[int] = []
			for k in range(pins.size() - 1):
				ins.append(nets[pins[k]])
			v = eval_gate(type, ins)
		if out_net < 0:
			continue
		if v == LOW:
			drive_low[out_net] = 1
		elif v == HIGH:
			drive_high[out_net] = 1
		else:
			drive_x[out_net] = 1

	var next := PackedInt32Array()
	next.resize(n)
	for net in n:
		var lo := drive_low[net] == 1
		var hi := drive_high[net] == 1
		if lo and hi:
			next[net] = X
			shorts.append(net)
		elif drive_x[net] == 1 or (not lo and not hi):
			next[net] = X  # undriven, or a driver that is itself unknown
		elif lo:
			next[net] = LOW
		else:
			next[net] = HIGH
	return next


static func _to_logic(v: Variant) -> int:
	if v is bool:
		return HIGH if v else LOW
	return HIGH if int(v) != 0 else LOW


static func _invert(v: int) -> int:
	if v == X:
		return X
	return LOW if v == HIGH else HIGH


static func _and(ins: Array[int]) -> int:
	var unknown := false
	for v in ins:
		if v == LOW:
			return LOW
		if v == X:
			unknown = true
	return X if unknown else HIGH


static func _or(ins: Array[int]) -> int:
	var unknown := false
	for v in ins:
		if v == HIGH:
			return HIGH
		if v == X:
			unknown = true
	return X if unknown else LOW


static func _xor(ins: Array[int]) -> int:
	var parity := 0
	for v in ins:
		if v == X:
			return X
		parity ^= v
	return parity
