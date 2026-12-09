extends GutTest

const F := preload("res://tests/helpers/fixtures.gd")


func test_round_trip_through_json() -> void:
	var sch := F.half_adder()
	var r := sch.add_part_by_id("resistor", Vector2i(30, 30), 3, true)
	r.value = 1000.0
	var text := JSON.stringify(sch.to_dict())
	var copy := Schematic.from_dict(JSON.parse_string(text))

	assert_eq(copy.parts.size(), sch.parts.size())
	assert_eq(copy.wires.size(), sch.wires.size())
	for i in sch.parts.size():
		var a := sch.parts[i]
		var b := copy.parts[i]
		assert_eq(b.id, a.id)
		assert_eq(b.def, a.def)
		assert_eq(b.pos, a.pos)
		assert_eq(b.rotation, a.rotation)
		assert_eq(b.mirrored, a.mirrored)
		assert_eq(b.value, a.value)
		assert_eq(b.label, a.label)
		assert_eq(b.fixed, a.fixed)
	for i in sch.wires.size():
		assert_eq(copy.wires[i].points, sch.wires[i].points)


func test_round_trip_keeps_behaviour() -> void:
	var copy := Schematic.from_dict(JSON.parse_string(JSON.stringify(F.half_adder().to_dict())))
	var res := SpecChecker.check("truth_table", F.HALF_ADDER_SPEC, Netlist.build(copy))
	assert_true(res.passed, res.message)


func test_new_ids_dont_collide_after_load() -> void:
	var sch := F.not_gate()
	var copy := Schematic.from_dict(sch.to_dict())
	var used: Dictionary = {}
	for p: PlacedPart in copy.parts:
		used[p.id] = true
	for w: Wire in copy.wires:
		used[w.id] = true
	var fresh := copy.add_part_by_id("and", Vector2i(50, 50))
	assert_false(used.has(fresh.id))
