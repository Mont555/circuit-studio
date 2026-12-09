class_name AnalogSolver
extends RefCounted
## DC solver for analog circuits (GDD "Simulation §3"): Modified Nodal Analysis with
## the battery's − terminal as the 0 V reference, Gaussian elimination with partial
## pivoting. Diodes and LEDs are a fixed forward voltage plus a small series
## resistance when forward-biased, open otherwise; their on/off states are iterated
## until they stop changing. Headless, no Nodes.
##
## Ground symbols join the reference (the battery's − terminal), so the player can
## use them instead of wiring back to the battery.

const MAX_ITERATIONS := 20
## Tiny leak from every node to the reference, so floating nets don't make the
## matrix singular (they just read the voltage of whatever they hang from).
const GMIN := 1e-12
const PIVOT_EPS := 1e-18
## Two-terminal types the solver understands.
const TYPES := ["resistor", "led", "diode", "battery"]


## One two-terminal part between nodes a and b (-1 = reference).
class Element:
	var type: String
	var a: int
	var b: int
	var value: float  # ohms (resistor), volts (battery)
	var part_id: int = -1
	var def: PartDef
	var on: bool = false  # diodes / LEDs

	func _init(p_type: String, p_a: int, p_b: int, p_value: float, p_def: PartDef = null, p_part_id: int = -1) -> void:
		type = p_type
		a = p_a
		b = p_b
		value = p_value
		def = p_def
		part_id = p_part_id


## A circuit independent of the schematic (the generator builds these directly).
class Circuit:
	var node_count: int = 0
	var elements: Array[Element] = []

	func add(type: String, a: int, b: int, value: float, def: PartDef = null, part_id: int = -1) -> Element:
		var e := Element.new(type, a, b, value, def, part_id)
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
	## (batteries: current delivered out of +).
	var currents: Dictionary = {}
	## part id -> true for LEDs / diodes over max_current.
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


## Solves the schematic's netlist.
static func solve(netlist: Netlist) -> Result:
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
		var none := Result.new()
		none.error = "no_battery"
		return none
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
		circuit.add(type, nodes[0], nodes[1], float(e["value"]), def, int(e["part_id"]))
	var result := solve_circuit(circuit)
	result.net_node = net_node
	if result.has_short():
		for net: int in net_node:
			# A battery shorted on itself: its nets glow red.
			for el: Element in circuit.elements:
				if el.type == "battery" and (int(net_node[net]) == el.a or int(net_node[net]) == el.b):
					if not result.short_nets.has(net):
						result.short_nets.append(net)
	return result


static func solve_circuit(circuit: Circuit) -> Result:
	var r := Result.new()
	var batteries: Array[Element] = []
	for el: Element in circuit.elements:
		if el.type == "battery":
			batteries.append(el)
	if batteries.is_empty():
		r.error = "no_battery"
		return r
	for bat: Element in batteries:
		if bat.a == bat.b:
			r.error = "short"
			return r

	var x := PackedFloat64Array()
	for el: Element in circuit.elements:
		el.on = false
	for iteration in MAX_ITERATIONS:
		x = _solve_linear(circuit, batteries)
		if x.is_empty():
			r.error = "conflict"
			return r
		var changed := false
		for el: Element in circuit.elements:
			if el.type != "led" and el.type != "diode":
				continue
			var vd := _v(x, el.a) - _v(x, el.b)
			if not el.on and vd > el.def.forward_voltage + 1e-9:
				el.on = true
				changed = true
			elif el.on and _diode_current(el, vd) < 0.0:
				el.on = false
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
			"battery":
				i = -x[n + batteries.find(el)]
				var limit := el.def.max_current if el.def != null and el.def.max_current > 0.0 else 1.0
				if absf(i) > limit:
					r.error = "short"
		if el.part_id >= 0:
			r.currents[el.part_id] = i
	return r


static func _v(x: PackedFloat64Array, node: int) -> float:
	return 0.0 if node < 0 else x[node]


static func _diode_current(el: Element, vd: float) -> float:
	return (vd - el.def.forward_voltage) / maxf(el.def.series_resistance, 1e-6)


## Builds and solves G·v = i. Returns node voltages then battery currents, or empty
## if singular.
static func _solve_linear(circuit: Circuit, batteries: Array[Element]) -> PackedFloat64Array:
	var n := circuit.node_count
	var size := n + batteries.size()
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
					var g := 1.0 / maxf(el.def.series_resistance, 1e-6)
					_stamp_g(a, el.a, el.b, g)
					# Norton: forward voltage drop as a current source a <- b.
					var src := g * el.def.forward_voltage
					if el.a >= 0:
						a[el.a][size] += src
					if el.b >= 0:
						a[el.b][size] -= src
			"battery":
				var k := n + batteries.find(el)
				if el.a >= 0:
					a[el.a][k] += 1.0
					a[k][el.a] += 1.0
				if el.b >= 0:
					a[el.b][k] -= 1.0
					a[k][el.b] -= 1.0
				a[k][size] = el.value
	return _gauss(a, size)


static func _stamp_g(a: Array[PackedFloat64Array], p: int, q: int, g: float) -> void:
	if p >= 0:
		a[p][p] += g
	if q >= 0:
		a[q][q] += g
	if p >= 0 and q >= 0:
		a[p][q] -= g
		a[q][p] -= g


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
