class_name Netlist
extends RefCounted
## Electrical connectivity extracted from a Schematic (GDD "Simulation §1").
##
## Rules:
## - Every wire point (end or corner) and every pin is a node.
## - Consecutive wire points are joined (one segment).
## - A pin or wire point lying on the interior of a segment joins that segment (T-junction).
## - Two segments that merely cross are NOT connected.
## - All ground symbols join one net "GND"; rails join the net of the same name.

## One entry per placed part: {"part_id": int, "type": String, "def": PartDef,
## "value": float, "label": String, "pin_nets": Array[int]}
var entries: Array[Dictionary] = []
var net_count: int = 0
## net id -> global label name ("GND", "+5V")
var net_names: Dictionary = {}
var gnd_net: int = -1
## Grid points where 3+ wire ends / pins meet: draw a junction dot.
var junctions: Array[Vector2i] = []
## Grid points where two wires cross without connecting.
var crossings: Array[Vector2i] = []

var _point_net: Dictionary = {}  # Vector2i -> net id
var _entry_index: Dictionary = {}  # part id -> index in entries
var _net_pin_count: PackedInt32Array = PackedInt32Array()

## Global labels are joined through virtual nodes far outside any real canvas.
const _LABEL_ORIGIN := Vector2i(-1000000, -1000000)


static func build(schematic: Schematic) -> Netlist:
	var nl := Netlist.new()
	nl._build(schematic)
	return nl


## A netlist straight from parts, no drawing (the job generators' reference builds):
## each part [part id, label, net per pin...]; nets are numbered from 0.
static func from_parts(parts: Array) -> Netlist:
	var nl := Netlist.new()
	var next_id := 0
	for p: Array in parts:
		var def := PartLibrary.get_def(str(p[0]))
		var pin_nets: Array[int] = []
		for k in range(2, p.size()):
			pin_nets.append(int(p[k]))
			nl.net_count = maxi(nl.net_count, int(p[k]) + 1)
		nl.entries.append({"type": def.sim_type, "def": def, "label": str(p[1]), "value": 0.0,
			"part_id": next_id, "pin_nets": pin_nets})
		nl._entry_index[next_id] = nl.entries.size() - 1
		next_id += 1
	nl._net_pin_count.resize(nl.net_count)
	nl._net_pin_count.fill(0)
	for e: Dictionary in nl.entries:
		for net: int in e["pin_nets"]:
			nl._net_pin_count[net] += 1
	return nl


# --- Queries ---------------------------------------------------------------

func net_of_point(p: Vector2i) -> int:
	return int(_point_net.get(p, -1))


func are_connected(a: Vector2i, b: Vector2i) -> bool:
	var na := net_of_point(a)
	return na >= 0 and na == net_of_point(b)


func entry_for_part(part_id: int) -> Dictionary:
	var i := int(_entry_index.get(part_id, -1))
	return entries[i] if i >= 0 else {}


func net_of_pin(part_id: int, pin: int) -> int:
	var e := entry_for_part(part_id)
	if e.is_empty():
		return -1
	var nets: Array[int] = e["pin_nets"]
	return nets[pin] if pin < nets.size() else -1


## First entry with the given sim type and terminal label, or {}.
func find_terminal(type: String, label: String) -> Dictionary:
	for e: Dictionary in entries:
		if e["type"] == type and e["label"] == label:
			return e
	return {}


func pins_on_net(net: int) -> int:
	return _net_pin_count[net] if net >= 0 and net < _net_pin_count.size() else 0


## Pins whose net reaches no other pin: [{"part_id": int, "pin": int}, ...]
func get_loose_pins() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e: Dictionary in entries:
		var nets: Array[int] = e["pin_nets"]
		for i in nets.size():
			if pins_on_net(nets[i]) <= 1:
				out.append({"part_id": e["part_id"], "pin": i})
	return out


# --- Build -----------------------------------------------------------------

func _build(schematic: Schematic) -> void:
	var uf := UnionFind.new()

	# 1. Wire segments.
	var seg_a: Array[Vector2i] = []
	var seg_b: Array[Vector2i] = []
	var seg_ends: Dictionary = {}  # point -> number of segment ends there
	for wire: Wire in schematic.wires:
		var pts := wire.points
		for p: Vector2i in pts:
			uf.add(p)
		for i in range(pts.size() - 1):
			var a: Vector2i = pts[i]
			var b: Vector2i = pts[i + 1]
			if a == b:
				continue
			if a.x != b.x and a.y != b.y:
				push_warning("Netlist: diagonal wire segment %s-%s; only its ends connect." % [a, b])
			uf.union(a, b)
			seg_a.append(a)
			seg_b.append(b)
			seg_ends[a] = int(seg_ends.get(a, 0)) + 1
			seg_ends[b] = int(seg_ends.get(b, 0)) + 1

	# 2. Pins.
	var pin_at: Dictionary = {}  # point -> number of pins there
	var part_pins: Array = []  # parallel to schematic.parts: Array[Vector2i] each
	for part: PlacedPart in schematic.parts:
		var pins := part.get_pin_positions()
		part_pins.append(pins)
		for p: Vector2i in pins:
			uf.add(p)
			pin_at[p] = int(pin_at.get(p, 0)) + 1

	var attach: Dictionary = {}  # set of points that can connect
	for p: Vector2i in seg_ends:
		attach[p] = true
	for p: Vector2i in pin_at:
		attach[p] = true

	# 3. Points on a segment's interior split and join it.
	var split_ends: Dictionary = {}
	for s in seg_a.size():
		for p: Vector2i in attach:
			if _strictly_inside(seg_a[s], seg_b[s], p):
				uf.union(seg_a[s], p)
				split_ends[p] = int(split_ends.get(p, 0)) + 2

	# 4. Crossings (no connection).
	for i in seg_a.size():
		for j in range(i + 1, seg_a.size()):
			var hit := _cross(seg_a[i], seg_b[i], seg_a[j], seg_b[j])
			if not hit.is_empty() and not attach.has(hit[0]):
				crossings.append(hit[0])

	# 5. Global labels (GND, rails).
	var label_keys: Dictionary = {}  # name -> virtual node
	for k in schematic.parts.size():
		var part := schematic.parts[k]
		if part.def == null or not part.def.is_label() or part.def.net_label == "":
			continue
		var label_name := part.def.net_label
		if not label_keys.has(label_name):
			label_keys[label_name] = _LABEL_ORIGIN - Vector2i(label_keys.size(), 0)
		for p: Vector2i in part_pins[k]:
			uf.union(label_keys[label_name], p)

	# 6. Net ids: pins first (deterministic), then every other point.
	var root_net: Dictionary = {}
	for k in schematic.parts.size():
		var part := schematic.parts[k]
		var pin_nets: Array[int] = []
		for p: Vector2i in part_pins[k]:
			pin_nets.append(_net_id(root_net, uf.find(p)))
		_entry_index[part.id] = entries.size()
		entries.append({
			"part_id": part.id,
			"type": part.def.sim_type if part.def != null else "",
			"def": part.def,
			"value": part.value,
			"label": part.label,
			"code": part.code,
			"pin_nets": pin_nets,
		})
	var virtual_nodes: Dictionary = {}
	for name_key: String in label_keys:
		virtual_nodes[label_keys[name_key]] = true
	for p: Vector2i in uf.parent.keys():
		var net := _net_id(root_net, uf.find(p))
		if not virtual_nodes.has(p):
			_point_net[p] = net
	for label_name: String in label_keys:
		var net := _net_id(root_net, uf.find(label_keys[label_name]))
		net_names[net] = label_name
		if label_name == "GND":
			gnd_net = net
	net_count = root_net.size()

	_net_pin_count.resize(net_count)
	_net_pin_count.fill(0)
	for e: Dictionary in entries:
		for net: int in e["pin_nets"]:
			_net_pin_count[net] += 1

	# 7. Junction dots.
	for p: Vector2i in attach:
		var ends := int(seg_ends.get(p, 0)) + int(pin_at.get(p, 0)) + int(split_ends.get(p, 0))
		if ends >= 3:
			junctions.append(p)


static func _net_id(root_net: Dictionary, root: Vector2i) -> int:
	if not root_net.has(root):
		root_net[root] = root_net.size()
	return int(root_net[root])


static func _strictly_inside(a: Vector2i, b: Vector2i, p: Vector2i) -> bool:
	if a.x == b.x and p.x == a.x:
		return p.y > mini(a.y, b.y) and p.y < maxi(a.y, b.y)
	if a.y == b.y and p.y == a.y:
		return p.x > mini(a.x, b.x) and p.x < maxi(a.x, b.x)
	return false


## Interior crossing point of a horizontal and a vertical segment, as a 0- or 1-element array.
static func _cross(a1: Vector2i, b1: Vector2i, a2: Vector2i, b2: Vector2i) -> Array[Vector2i]:
	var h1 := a1.y == b1.y and a1.x != b1.x
	var v1 := a1.x == b1.x and a1.y != b1.y
	var h2 := a2.y == b2.y and a2.x != b2.x
	var v2 := a2.x == b2.x and a2.y != b2.y
	if h1 and v2:
		return _cross_hv(a1, b1, a2, b2)
	if v1 and h2:
		return _cross_hv(a2, b2, a1, b1)
	var none: Array[Vector2i] = []
	return none


static func _cross_hv(ha: Vector2i, hb: Vector2i, va: Vector2i, vb: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var x := va.x
	var y := ha.y
	if x > mini(ha.x, hb.x) and x < maxi(ha.x, hb.x) and y > mini(va.y, vb.y) and y < maxi(va.y, vb.y):
		out.append(Vector2i(x, y))
	return out


class UnionFind:
	extends RefCounted
	var parent: Dictionary = {}  # Vector2i -> Vector2i

	func add(k: Vector2i) -> void:
		if not parent.has(k):
			parent[k] = k

	func find(k: Vector2i) -> Vector2i:
		add(k)
		var root: Vector2i = k
		while parent[root] != root:
			root = parent[root]
		var cur: Vector2i = k
		while parent[cur] != root:
			var nxt: Vector2i = parent[cur]
			parent[cur] = root
			cur = nxt
		return root

	func union(a: Vector2i, b: Vector2i) -> void:
		var ra := find(a)
		var rb := find(b)
		if ra != rb:
			parent[rb] = ra
