extends GutTest

const DOORBELL := preload("res://tests/fixtures/jobs/t1_doorbell_and.tres")


func _def(id: String) -> PartDef:
	return PartLibrary.get_def(id)


func _session(money: int = 10) -> JobSession:
	return JobSession.new(load("res://data/balance.tres") as BalanceDef, money)


## Doorbell layout (see fixtures.two_input_gate) with `gate` in the middle.
func _build(s: JobSession, gate: String) -> PlacedPart:
	var part := s.editor.place_part(_def(gate), Vector2i(4, 0))
	s.editor.add_wire([Vector2i(0, 0), Vector2i(4, 0)])
	s.editor.add_wire([Vector2i(0, 4), Vector2i(2, 4), Vector2i(2, 2), Vector2i(4, 2)])
	s.editor.add_wire([Vector2i(8, 1), Vector2i(12, 1)])
	return part


func test_start_pays_fee() -> void:
	var s := _session(10)
	assert_true(s.start(DOORBELL))
	assert_eq(s.money, 8)
	assert_eq(s.state, JobSession.State.DESIGN)
	assert_eq(s.tests_left(), 3)


func test_start_refused_when_broke() -> void:
	var s := _session(1)
	assert_false(s.start(DOORBELL))
	assert_eq(s.money, 1)
	assert_eq(s.state, JobSession.State.IDLE)


func test_placed_parts_are_pending_and_refunded_on_removal() -> void:
	var s := _session(10)
	s.start(DOORBELL)
	var part := s.editor.place_part(_def("and"), Vector2i(4, 0))
	assert_eq(s.pending_cost(), 2)
	assert_eq(s.display_money(), 6)
	s.editor.delete_part(part)
	assert_eq(s.pending_cost(), 0)
	assert_eq(s.display_money(), 8)


func test_cannot_test_with_unaffordable_parts() -> void:
	var s := _session(4)
	s.start(DOORBELL)  # $2 left
	_build(s, "and")
	assert_true(s.can_test(), "AND costs exactly $2")
	s.editor.place_part(_def("or"), Vector2i(4, 8))
	assert_false(s.can_afford_parts())
	assert_false(s.can_test())
	assert_null(s.test())


func test_passing_doorbell_completes_with_payout() -> void:
	var s := _session(10)
	s.start(DOORBELL)
	_build(s, "and")
	var ctx := s.test()
	assert_not_null(ctx)
	assert_eq(ctx.score, 275, "(20 + 5) x (2 + way under 4 + precise 3 + first try 2)")
	assert_eq(s.state, JobSession.State.COMPLETE)
	# $10 - $2 fee - $2 AND = $6, then payout 6 + overscore 3 (83% over) + unused 2
	# = $17 held, + interest 3.
	assert_eq(JobEconomy.total(s.last_payout), 14)
	assert_eq(s.money, 20)
	assert_false(s.can_test(), "no tests after the job is over")


func test_test_charges_parts_only_once() -> void:
	var s := _session(10)
	s.start(DOORBELL)
	_build(s, "or")  # wrong gate: fails, job continues
	s.test()
	assert_eq(s.money, 6)
	assert_eq(s.pending_cost(), 0)
	s.test()
	assert_eq(s.money, 6, "re-testing the same parts costs nothing")
	assert_eq(s.tests_left(), 1)


func test_three_failed_tests_fail_the_job() -> void:
	var s := _session(10)
	s.start(DOORBELL)
	_build(s, "or")
	for i in 3:
		s.test()
	assert_eq(s.state, JobSession.State.FAILED)
	assert_eq(s.tests_left(), 0)
	# $6 left, failure pays interest only: +1.
	assert_eq(s.money, 7)
	assert_null(s.test())


func test_new_part_does_not_inherit_paid_id_after_undo() -> void:
	var s := _session(10)
	s.start(DOORBELL)
	s.editor.place_part(_def("or"), Vector2i(4, 8))
	assert_null(s.test(), "job pins unwired: TEST refused")
	assert_eq(s.money, 8, "and nothing charged")
	_build(s, "or")
	s.test()
	assert_eq(s.money, 4, "two ORs charged")
	s.editor.undo()  # wire
	s.editor.undo()  # wire
	s.editor.undo()  # wire
	s.editor.undo()  # second OR removed
	var again := s.editor.place_part(_def("and"), Vector2i(4, 0))
	assert_eq(s.pending_cost(), again.def.price, "a part re-using an id is not free")
