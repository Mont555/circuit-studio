extends GutTest

const F := preload("res://tests/helpers/fixtures.gd")


func _same(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if a[i] != b[i]:
			return false
	return true


func test_crossing_wires_stay_separate() -> void:
	var sch := Schematic.new()
	sch.add_wire([Vector2i(0, 5), Vector2i(10, 5)])
	sch.add_wire([Vector2i(5, 0), Vector2i(5, 10)])
	var nl := Netlist.build(sch)
	assert_false(nl.are_connected(Vector2i(0, 5), Vector2i(5, 0)), "crossing wires must not connect")
	assert_eq(nl.crossings.size(), 1)
	assert_eq(nl.crossings[0], Vector2i(5, 5))
	assert_eq(nl.junctions.size(), 0, "no junction dot at a plain crossing")


func test_wire_ending_on_wire_middle_joins_it() -> void:
	var sch := Schematic.new()
	sch.add_wire([Vector2i(0, 5), Vector2i(10, 5)])
	sch.add_wire([Vector2i(5, 5), Vector2i(5, 10)])
	var nl := Netlist.build(sch)
	assert_true(nl.are_connected(Vector2i(0, 5), Vector2i(5, 10)))
	assert_true(nl.are_connected(Vector2i(10, 5), Vector2i(5, 10)))
	assert_eq(nl.crossings.size(), 0)
	assert_true(_same(nl.junctions, [Vector2i(5, 5)]), "T-junction gets a dot")


func test_l_shaped_wire_connects_its_ends() -> void:
	var sch := Schematic.new()
	sch.add_wire(Wire.l_route(Vector2i(0, 0), Vector2i(5, 5)))
	var nl := Netlist.build(sch)
	assert_true(nl.are_connected(Vector2i(0, 0), Vector2i(5, 5)))
	assert_eq(nl.junctions.size(), 0, "a corner is not a junction")


func test_l_route_shapes() -> void:
	assert_true(_same(Wire.l_route(Vector2i(0, 0), Vector2i(3, 2)), [Vector2i(0, 0), Vector2i(3, 0), Vector2i(3, 2)]), str(Wire.l_route(Vector2i(0, 0), Vector2i(3, 2))))
	assert_true(_same(Wire.l_route(Vector2i(0, 0), Vector2i(3, 2), false), [Vector2i(0, 0), Vector2i(0, 2), Vector2i(3, 2)]), str(Wire.l_route(Vector2i(0, 0), Vector2i(3, 2), false)))
	assert_true(_same(Wire.l_route(Vector2i(0, 0), Vector2i(3, 0)), [Vector2i(0, 0), Vector2i(3, 0)]), str(Wire.l_route(Vector2i(0, 0), Vector2i(3, 0))))


func test_pin_on_wire_middle_connects() -> void:
	var sch := Schematic.new()
	var probe := F.terminal(sch, "output", Vector2i(3, 0), "Y")
	sch.add_wire([Vector2i(0, 0), Vector2i(6, 0)])
	var nl := Netlist.build(sch)
	assert_eq(nl.net_of_pin(probe.id, 0), nl.net_of_point(Vector2i(0, 0)))


func test_separate_wires_are_separate_nets() -> void:
	var sch := Schematic.new()
	sch.add_wire([Vector2i(0, 0), Vector2i(4, 0)])
	sch.add_wire([Vector2i(0, 2), Vector2i(4, 2)])
	var nl := Netlist.build(sch)
	assert_eq(nl.net_count, 2)
	assert_false(nl.are_connected(Vector2i(0, 0), Vector2i(0, 2)))


func test_ground_symbols_join_one_net() -> void:
	var sch := Schematic.new()
	var g1 := sch.add_part_by_id("ground", Vector2i(0, 10))
	var g2 := sch.add_part_by_id("ground", Vector2i(50, 30))
	var nl := Netlist.build(sch)
	assert_eq(nl.net_of_pin(g1.id, 0), nl.net_of_pin(g2.id, 0))
	assert_eq(nl.gnd_net, nl.net_of_pin(g1.id, 0))
	assert_eq(nl.net_names[nl.gnd_net], "GND")


func test_rails_join_by_name_and_stay_apart_from_ground() -> void:
	var sch := Schematic.new()
	var r1 := sch.add_part_by_id("rail_5v", Vector2i(0, 0))
	var r2 := sch.add_part_by_id("rail_5v", Vector2i(20, 20))
	var g := sch.add_part_by_id("ground", Vector2i(10, 10))
	var nl := Netlist.build(sch)
	assert_eq(nl.net_of_pin(r1.id, 0), nl.net_of_pin(r2.id, 0))
	assert_ne(nl.net_of_pin(r1.id, 0), nl.net_of_pin(g.id, 0))
	assert_eq(nl.net_names[nl.net_of_pin(r1.id, 0)], "+5V")


func test_rotation_and_mirror_move_pins() -> void:
	var def := PartLibrary.get_def("and")
	var rotated := PlacedPart.new(def, Vector2i(10, 10), 1)
	assert_true(_same(rotated.get_pin_positions(), [Vector2i(10, 10), Vector2i(8, 10), Vector2i(9, 14)]), str(rotated.get_pin_positions()))
	var mirrored := PlacedPart.new(def, Vector2i(10, 10), 0, true)
	assert_true(_same(mirrored.get_pin_positions(), [Vector2i(10, 10), Vector2i(10, 12), Vector2i(6, 11)]), str(mirrored.get_pin_positions()))
	var full_turn := PlacedPart.new(def, Vector2i(10, 10), 4)
	assert_true(_same(full_turn.get_pin_positions(), PlacedPart.new(def, Vector2i(10, 10)).get_pin_positions()))


func test_entries_map_every_pin_to_a_net() -> void:
	var sch := F.two_input_gate("and")
	var nl := Netlist.build(sch)
	assert_eq(nl.entries.size(), 4)
	var gate := nl.entries[3]
	assert_eq(gate["type"], "and")
	var gate_nets: Array[int] = gate["pin_nets"]
	assert_eq(gate_nets.size(), 3)
	assert_eq(gate_nets[0], nl.net_of_pin(nl.find_terminal("input", "A")["part_id"], 0))
	assert_eq(gate_nets[1], nl.net_of_pin(nl.find_terminal("input", "B")["part_id"], 0))
	assert_eq(gate_nets[2], nl.net_of_pin(nl.find_terminal("output", "Y")["part_id"], 0))
	assert_eq(nl.get_loose_pins().size(), 0)


func test_loose_pins_are_reported() -> void:
	var sch := Schematic.new()
	sch.add_part_by_id("and", Vector2i(0, 0))
	var nl := Netlist.build(sch)
	assert_eq(nl.get_loose_pins().size(), 3)


func test_half_adder_crossing_does_not_connect() -> void:
	var nl := Netlist.build(F.half_adder())
	assert_eq(nl.crossings.size(), 1)
	assert_eq(nl.crossings[0], Vector2i(6, 8))
	assert_false(nl.are_connected(Vector2i(0, 0), Vector2i(0, 10)), "A and B must stay separate")
	assert_true(nl.junctions.has(Vector2i(4, 0)))
	assert_true(nl.junctions.has(Vector2i(6, 10)))
