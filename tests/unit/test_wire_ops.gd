extends GutTest


func _pts(arr: Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	out.assign(arr)
	return out


func test_normalize_drops_duplicates_and_straight_corners() -> void:
	var w := Wire.new([Vector2i(0, 0), Vector2i(0, 0), Vector2i(3, 0), Vector2i(6, 0), Vector2i(6, 4)])
	w.normalize()
	assert_eq(w.points, _pts([Vector2i(0, 0), Vector2i(6, 0), Vector2i(6, 4)]))


func test_normalize_keeps_backtracks() -> void:
	# Doubling back is not a straight-through corner: dropping (5,0) would shorten the wire.
	var w := Wire.new([Vector2i(0, 0), Vector2i(5, 0), Vector2i(2, 0)])
	w.normalize()
	assert_eq(w.points.size(), 3)


func test_collapse_backtracks_on_request() -> void:
	var pts := Wire.normalized_points([Vector2i(0, 4), Vector2i(2, 4), Vector2i(2, 2), Vector2i(2, 5), Vector2i(6, 5)], true)
	assert_eq(pts, _pts([Vector2i(0, 4), Vector2i(2, 4), Vector2i(2, 5), Vector2i(6, 5)]))
	var back := Wire.normalized_points([Vector2i(0, 0), Vector2i(5, 0), Vector2i(0, 0)], true)
	assert_eq(back, _pts([Vector2i(0, 0)]))


func test_normalize_keeps_connectivity_at_dropped_corner() -> void:
	var sch := Schematic.new()
	sch.add_wire(Wire.normalized_points([Vector2i(0, 0), Vector2i(4, 0), Vector2i(8, 0)]))
	sch.add_wire([Vector2i(4, 0), Vector2i(4, 5)])
	var nl := Netlist.build(sch)
	assert_true(nl.are_connected(Vector2i(8, 0), Vector2i(4, 5)))


func test_segment_at_and_has_point_on() -> void:
	var w := Wire.new([Vector2i(0, 0), Vector2i(4, 0), Vector2i(4, 4)])
	assert_eq(w.segment_at(Vector2i(2, 0)), 0)
	assert_eq(w.segment_at(Vector2i(4, 2)), 1)
	assert_eq(w.segment_at(Vector2i(2, 2)), -1)
	assert_true(w.has_point_on(Vector2i(4, 4)))
	assert_false(w.has_point_on(Vector2i(5, 0)))


func test_split_at_segment() -> void:
	var w := Wire.new([Vector2i(0, 0), Vector2i(4, 0), Vector2i(4, 4), Vector2i(8, 4)])
	var halves := w.split_at_segment(1)
	assert_eq(halves[0], _pts([Vector2i(0, 0), Vector2i(4, 0)]))
	assert_eq(halves[1], _pts([Vector2i(4, 4), Vector2i(8, 4)]))


func test_part_bounds_follow_rotation() -> void:
	var and_def := PartLibrary.get_def("and")
	var p := PlacedPart.new(and_def, Vector2i(10, 10))
	assert_eq(p.get_bounds(), Rect2i(10, 10, 4, 2))
	p.rotation = 1  # (x, y) -> (-y, x)
	assert_eq(p.get_bounds(), Rect2i(8, 10, 2, 4))
	assert_true(p.contains_point(Vector2i(8, 14)))


func test_flat_parts_get_a_clickable_body() -> void:
	var not_part := PlacedPart.new(PartLibrary.get_def("not"), Vector2i(0, 0))
	assert_eq(not_part.get_bounds(), Rect2i(0, -1, 3, 2))
	var input := PlacedPart.new(PartLibrary.get_def("input"), Vector2i(5, 5))
	assert_eq(input.get_bounds(), Rect2i(3, 4, 2, 2))
