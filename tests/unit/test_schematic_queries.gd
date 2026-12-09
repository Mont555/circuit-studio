extends GutTest

const F := preload("res://tests/helpers/fixtures.gd")


func test_part_at_and_pin_at() -> void:
	var sch := F.half_adder()
	var xor_part := sch.part_at(Vector2i(12, 1))
	assert_not_null(xor_part)
	assert_eq(xor_part.def.id, "xor")
	var hit := sch.pin_at(Vector2i(14, 1))
	assert_eq(hit["part"], xor_part)
	assert_eq(hit["pin"], 2)
	assert_true(sch.pin_at(Vector2i(13, 1)).is_empty())
	assert_null(sch.part_at(Vector2i(30, 30)))


func test_wire_at_finds_interior_points() -> void:
	var sch := F.half_adder()
	var w := sch.wire_at(Vector2i(4, 5))
	assert_not_null(w)
	assert_eq(w.points[0], Vector2i(4, 0))
	assert_true(sch.is_wire_point(Vector2i(7, 0)))
	assert_false(sch.is_wire_point(Vector2i(7, 5)))


func test_rect_queries_need_whole_items_inside() -> void:
	var sch := F.half_adder()
	var parts := sch.parts_in_rect(Rect2i(9, -1, 6, 4))
	assert_eq(parts.size(), 1)
	assert_eq(parts[0].def.id, "xor")
	var wires := sch.wires_in_rect(Rect2i(14, 0, 6, 10))
	assert_eq(wires.size(), 2)


func test_load_dict_restores_in_place() -> void:
	var sch := F.not_gate()
	var snap := sch.to_dict()
	sch.add_part_by_id("and", Vector2i(20, 20))
	sch.wires.clear()
	sch.load_dict(snap)
	assert_eq(sch.to_dict(), snap)
