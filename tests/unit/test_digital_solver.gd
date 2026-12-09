extends GutTest

const F := preload("res://tests/helpers/fixtures.gd")

const TABLES := {
	"and": [[0, 0, 0], [0, 1, 0], [1, 0, 0], [1, 1, 1]],
	"or": [[0, 0, 0], [0, 1, 1], [1, 0, 1], [1, 1, 1]],
	"nand": [[0, 0, 1], [0, 1, 1], [1, 0, 1], [1, 1, 0]],
	"nor": [[0, 0, 1], [0, 1, 0], [1, 0, 0], [1, 1, 0]],
	"xor": [[0, 0, 0], [0, 1, 1], [1, 0, 1], [1, 1, 0]],
}


func _y(sch: Schematic, inputs: Dictionary) -> int:
	var nl := Netlist.build(sch)
	var res := DigitalSolver.solve(nl, inputs)
	assert_true(res.settled, "circuit should settle")
	var y: Dictionary = nl.find_terminal("output", "Y")
	var nets: Array[int] = y["pin_nets"]
	return res.value_of(nets[0])


func test_two_input_gate_truth_tables() -> void:
	for gate: String in TABLES:
		var sch := F.two_input_gate(gate)
		for row: Array in TABLES[gate]:
			assert_eq(_y(sch, {"A": row[0], "B": row[1]}), row[2], "%s(%d,%d)" % [gate, row[0], row[1]])


func test_not_gate() -> void:
	var sch := F.not_gate()
	assert_eq(_y(sch, {"A": 0}), DigitalSolver.HIGH)
	assert_eq(_y(sch, {"A": 1}), DigitalSolver.LOW)


func test_xor_from_nands() -> void:
	var sch := F.xor_from_nands()
	for row: Array in TABLES["xor"]:
		assert_eq(_y(sch, {"A": row[0], "B": row[1]}), row[2], "nand-xor(%d,%d)" % [row[0], row[1]])


func test_bool_inputs_accepted() -> void:
	assert_eq(_y(F.two_input_gate("and"), {"A": true, "B": true}), DigitalSolver.HIGH)


func test_floating_gate_input_gives_x() -> void:
	var sch := Schematic.new()
	F.terminal(sch, "output", Vector2i(12, 1), "Y")
	sch.add_part_by_id("and", Vector2i(4, 0))
	sch.add_wire([Vector2i(8, 1), Vector2i(12, 1)])
	assert_eq(_y(sch, {}), DigitalSolver.X)


func test_floating_input_still_resolves_when_other_input_dominates() -> void:
	var sch := Schematic.new()
	F.terminal(sch, "input", Vector2i(0, 0), "A")
	F.terminal(sch, "output", Vector2i(12, 1), "Y")
	sch.add_part_by_id("and", Vector2i(4, 0))
	sch.add_wire([Vector2i(0, 0), Vector2i(4, 0)])
	sch.add_wire([Vector2i(8, 1), Vector2i(12, 1)])
	assert_eq(_y(sch, {"A": 0}), DigitalSolver.LOW, "0 AND X = 0")
	assert_eq(_y(sch, {"A": 1}), DigitalSolver.X, "1 AND X = X")


func test_ground_and_rail_drive_levels() -> void:
	var sch := Schematic.new()
	F.terminal(sch, "output", Vector2i(12, 1), "Y")
	sch.add_part_by_id("rail_5v", Vector2i(0, 0))
	sch.add_part_by_id("ground", Vector2i(0, 4))
	sch.add_part_by_id("or", Vector2i(4, 0))
	sch.add_wire([Vector2i(0, 0), Vector2i(4, 0)])
	sch.add_wire([Vector2i(0, 4), Vector2i(2, 4), Vector2i(2, 2), Vector2i(4, 2)])
	sch.add_wire([Vector2i(8, 1), Vector2i(12, 1)])
	assert_eq(_y(sch, {}), DigitalSolver.HIGH)


func test_short_circuit_gives_x_and_reports_net() -> void:
	var nl := Netlist.build(F.shorted_inputs())
	var res := DigitalSolver.solve(nl, {"A": 1, "B": 0})
	var y_nets: Array[int] = nl.find_terminal("output", "Y")["pin_nets"]
	var y_net := y_nets[0]
	assert_eq(res.value_of(y_net), DigitalSolver.X)
	assert_true(res.has_short())
	assert_true(res.short_nets.has(y_net))

	var agree := DigitalSolver.solve(nl, {"A": 1, "B": 1})
	assert_eq(agree.value_of(y_net), DigitalSolver.HIGH, "drivers that agree are not a short")
	assert_false(agree.has_short())


func test_ring_oscillator_does_not_settle() -> void:
	var nl := Netlist.build(F.ring_oscillator())
	var res := DigitalSolver.solve(nl, {})
	assert_false(res.settled)
	assert_eq(res.iterations, DigitalSolver.MAX_ITERATIONS)


func test_eval_gate_x_rules() -> void:
	var L := DigitalSolver.LOW
	var H := DigitalSolver.HIGH
	var X := DigitalSolver.X
	assert_eq(DigitalSolver.eval_gate("or", _ints([X, H])), H)
	assert_eq(DigitalSolver.eval_gate("or", _ints([X, L])), X)
	assert_eq(DigitalSolver.eval_gate("nand", _ints([L, X])), H)
	assert_eq(DigitalSolver.eval_gate("xor", _ints([X, H])), X)
	assert_eq(DigitalSolver.eval_gate("not", _ints([X])), X)


func _ints(a: Array) -> Array[int]:
	var out: Array[int] = []
	out.assign(a)
	return out
