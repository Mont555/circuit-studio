extends GutTest

const F := preload("res://tests/helpers/fixtures.gd")


func test_half_adder_passes() -> void:
	var res := SpecChecker.check("truth_table", F.HALF_ADDER_SPEC, Netlist.build(F.half_adder()))
	assert_true(res.passed, res.message)
	assert_eq(res.accuracy, 1.0)
	assert_eq(res.rows.size(), 4)


func test_wrong_carry_gate_fails_with_partial_accuracy() -> void:
	var res := SpecChecker.check("truth_table", F.HALF_ADDER_SPEC, Netlist.build(F.half_adder("or")))
	assert_false(res.passed)
	assert_almost_eq(res.accuracy, 0.5, 0.0001)
	assert_false(res.rows[1]["ok"])
	assert_true(res.rows[3]["ok"])
	assert_eq(res.message, "Row 2 of the truth table is wrong.")


func test_doorbell_job_from_data() -> void:
	var job := load("res://tests/fixtures/jobs/t1_doorbell_and.tres") as JobDef
	assert_not_null(job)
	var sch := job.create_schematic()
	assert_eq(sch.parts.size(), 3)
	for part: PlacedPart in sch.parts:
		assert_true(part.fixed)
	assert_false(sch.remove_part(sch.parts[0]), "fixed parts can't be deleted")

	var empty := SpecChecker.check_job(job, Netlist.build(sch))
	assert_false(empty.passed, "an unwired job must fail")

	sch.add_part_by_id("and", Vector2i(4, 0))
	sch.add_wire([Vector2i(0, 0), Vector2i(4, 0)])
	sch.add_wire([Vector2i(0, 4), Vector2i(2, 4), Vector2i(2, 2), Vector2i(4, 2)])
	sch.add_wire([Vector2i(8, 1), Vector2i(12, 1)])
	var res := SpecChecker.check_job(job, Netlist.build(sch))
	assert_true(res.passed, res.message)


func test_short_fails_spec() -> void:
	var spec := F.truth_spec(["A", "B"], ["Y"], [[0, 0, 0], [1, 1, 1], [1, 0, 1]])
	var res := SpecChecker.check("truth_table", spec, Netlist.build(F.shorted_inputs()))
	assert_false(res.passed)
	assert_false(res.short_nets.is_empty())
	assert_almost_eq(res.accuracy, 2.0 / 3.0, 0.0001)
	assert_string_contains(res.message, "Short circuit")


func test_oscillation_fails_spec() -> void:
	var sch := F.ring_oscillator()
	F.terminal(sch, "output", Vector2i(7, 3), "Y")
	var res := SpecChecker.check("truth_table", F.truth_spec([], ["Y"], [[1]]), Netlist.build(sch))
	assert_false(res.passed)
	assert_true(res.oscillating)


func test_missing_output_terminal() -> void:
	var res := SpecChecker.check("truth_table", F.truth_spec(["A"], ["Q"], [[0, 1]]), Netlist.build(F.not_gate()))
	assert_false(res.passed)
	assert_string_contains(res.message, "Q")


func test_unsupported_spec_type_fails_cleanly() -> void:
	var res := SpecChecker.check("voltage", {}, Netlist.build(Schematic.new()))
	assert_false(res.passed)
