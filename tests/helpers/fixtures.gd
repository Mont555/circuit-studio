extends RefCounted
## Hand-built schematics shared by the unit tests.
## Gate pin layout: in1 (0,0), in2 (0,2), out (4,1). NOT: in (0,0), out (3,0).


static func terminal(sch: Schematic, type: String, pos: Vector2i, label: String) -> PlacedPart:
	var part := sch.add_part_by_id(type, pos)
	part.label = label
	part.fixed = true
	return part


## A at (0,0), B at (0,4) -> gate at (4,0) -> Y at (12,1). Same layout as the Doorbell job.
static func two_input_gate(gate_id: String) -> Schematic:
	var sch := Schematic.new()
	terminal(sch, "input", Vector2i(0, 0), "A")
	terminal(sch, "input", Vector2i(0, 4), "B")
	terminal(sch, "output", Vector2i(12, 1), "Y")
	sch.add_part_by_id(gate_id, Vector2i(4, 0))
	sch.add_wire([Vector2i(0, 0), Vector2i(4, 0)])
	sch.add_wire([Vector2i(0, 4), Vector2i(2, 4), Vector2i(2, 2), Vector2i(4, 2)])
	sch.add_wire([Vector2i(8, 1), Vector2i(12, 1)])
	return sch


## A (0,0) -> NOT at (4,0) -> Y (12,0)
static func not_gate() -> Schematic:
	var sch := Schematic.new()
	terminal(sch, "input", Vector2i(0, 0), "A")
	terminal(sch, "output", Vector2i(12, 0), "Y")
	sch.add_part_by_id("not", Vector2i(4, 0))
	sch.add_wire([Vector2i(0, 0), Vector2i(4, 0)])
	sch.add_wire([Vector2i(7, 0), Vector2i(12, 0)])
	return sch


## XOR built from four NANDs, with T-junction branches and corner joins.
static func xor_from_nands() -> Schematic:
	var sch := Schematic.new()
	terminal(sch, "input", Vector2i(0, 0), "A")
	terminal(sch, "input", Vector2i(0, 20), "B")
	terminal(sch, "output", Vector2i(40, 10), "Y")
	sch.add_part_by_id("nand", Vector2i(10, 8))   # N1: (10,8) (10,10) -> (14,9)
	sch.add_part_by_id("nand", Vector2i(20, 0))   # N2: (20,0) (20,2) -> (24,1)
	sch.add_part_by_id("nand", Vector2i(20, 18))  # N3: (20,18) (20,20) -> (24,19)
	sch.add_part_by_id("nand", Vector2i(30, 9))   # N4: (30,9) (30,11) -> (34,10)
	sch.add_wire([Vector2i(0, 0), Vector2i(20, 0)])                                   # A -> N2.in1
	sch.add_wire([Vector2i(5, 0), Vector2i(5, 8), Vector2i(10, 8)])                   # A (T) -> N1.in1
	sch.add_wire([Vector2i(0, 20), Vector2i(20, 20)])                                 # B -> N3.in2
	sch.add_wire([Vector2i(6, 20), Vector2i(6, 10), Vector2i(10, 10)])                # B (T) -> N1.in2
	sch.add_wire([Vector2i(14, 9), Vector2i(16, 9), Vector2i(16, 2), Vector2i(20, 2)])  # N1 -> N2.in2
	sch.add_wire([Vector2i(16, 9), Vector2i(16, 18), Vector2i(20, 18)])               # N1 (corner) -> N3.in1
	sch.add_wire([Vector2i(24, 1), Vector2i(27, 1), Vector2i(27, 9), Vector2i(30, 9)])  # N2 -> N4.in1
	sch.add_wire([Vector2i(24, 19), Vector2i(28, 19), Vector2i(28, 11), Vector2i(30, 11)])  # N3 -> N4.in2
	sch.add_wire([Vector2i(34, 10), Vector2i(40, 10)])                                # N4 -> Y
	return sch


## Sum = XOR(A,B), Carry = carry_gate(A,B). Has exactly one non-connecting wire crossing at (6,8).
static func half_adder(carry_gate: String = "and") -> Schematic:
	var sch := Schematic.new()
	terminal(sch, "input", Vector2i(0, 0), "A")
	terminal(sch, "input", Vector2i(0, 10), "B")
	terminal(sch, "output", Vector2i(20, 1), "S")
	terminal(sch, "output", Vector2i(20, 9), "C")
	sch.add_part_by_id("xor", Vector2i(10, 0))        # (10,0) (10,2) -> (14,1)
	sch.add_part_by_id(carry_gate, Vector2i(10, 8))   # (10,8) (10,10) -> (14,9)
	sch.add_wire([Vector2i(0, 0), Vector2i(10, 0)])
	sch.add_wire([Vector2i(4, 0), Vector2i(4, 8), Vector2i(10, 8)])
	sch.add_wire([Vector2i(0, 10), Vector2i(10, 10)])
	sch.add_wire([Vector2i(6, 10), Vector2i(6, 2), Vector2i(10, 2)])
	sch.add_wire([Vector2i(14, 1), Vector2i(20, 1)])
	sch.add_wire([Vector2i(14, 9), Vector2i(20, 9)])
	return sch


const HALF_ADDER_SPEC := {
	"inputs": ["A", "B"],
	"outputs": ["S", "C"],
	"rows": [[0, 0, 0, 0], [0, 1, 1, 0], [1, 0, 1, 0], [1, 1, 0, 1]],
}


## Inputs A and B both wired straight to Y.
static func shorted_inputs() -> Schematic:
	var sch := Schematic.new()
	terminal(sch, "input", Vector2i(0, 0), "A")
	terminal(sch, "input", Vector2i(0, 4), "B")
	terminal(sch, "output", Vector2i(10, 0), "Y")
	sch.add_wire([Vector2i(0, 0), Vector2i(10, 0)])
	sch.add_wire([Vector2i(0, 4), Vector2i(10, 4), Vector2i(10, 0)])
	return sch


## A NOT gate whose output feeds its own input.
static func ring_oscillator() -> Schematic:
	var sch := Schematic.new()
	sch.add_part_by_id("not", Vector2i(4, 0))
	sch.add_wire([Vector2i(7, 0), Vector2i(7, 3), Vector2i(4, 3), Vector2i(4, 0)])
	return sch


static func truth_spec(inputs: Array, outputs: Array, rows: Array) -> Dictionary:
	return {"inputs": inputs, "outputs": outputs, "rows": rows}
