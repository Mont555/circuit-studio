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


## A deck whose hand is exactly `hand` (draw pile empty).
func _deck(hand: Array[String]) -> PartDeck:
	var d := PartDeck.new()
	d.hand.assign(hand)
	return d


func test_parts_are_free_and_limited_to_the_hand() -> void:
	var s := _session(10)
	s.deck = _deck(["and", "or"])
	s.start(DOORBELL)
	var part := s.editor.place_part(_def("and"), Vector2i(4, 0))
	assert_not_null(part)
	assert_eq(s.money, 8, "only the fee is paid")
	assert_eq(s.available(_def("and")), 0)
	assert_null(s.editor.place_part(_def("and"), Vector2i(4, 8)), "no AND card left")
	assert_null(s.editor.place_part(_def("nand"), Vector2i(4, 8)), "no NAND card in hand")
	assert_eq(s.available(_def("ground")), -1, "labels are unlimited")
	s.editor.delete_part(part)
	assert_eq(s.available(_def("and")), 1, "removing a part frees its card")
	assert_true(s.used_part_ids().is_empty())


func test_no_deck_means_unlimited_parts() -> void:
	var s := _session(10)
	s.start(DOORBELL)
	assert_not_null(s.editor.place_part(_def("xor"), Vector2i(4, 0)))
	assert_not_null(s.editor.place_part(_def("xor"), Vector2i(4, 8)))


func test_cannot_test_with_more_parts_than_cards() -> void:
	var s := _session(10)
	s.deck = _deck(["and"])
	s.start(DOORBELL)
	_build(s, "and")
	assert_true(s.can_test())
	s.deck.hand.clear()  # e.g. the card was swapped away and undo brought the part back
	assert_true(s.over_hand())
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
	# $10 - $2 fee = $8 (parts are free), then payout 6 + overscore 3 (83% over)
	# + unused 2 = $19 held, + interest 3.
	assert_eq(JobEconomy.total(s.last_payout), 14)
	assert_eq(s.money, 22)
	assert_false(s.can_test(), "no tests after the job is over")


func test_tests_cost_nothing() -> void:
	var s := _session(10)
	s.start(DOORBELL)
	_build(s, "or")  # wrong gate: fails, job continues
	s.test()
	s.test()
	assert_eq(s.money, 8)
	assert_eq(s.tests_left(), 1)


func test_three_failed_tests_fail_the_job() -> void:
	var s := _session(10)
	s.start(DOORBELL)
	_build(s, "or")
	for i in 3:
		s.test()
	assert_eq(s.state, JobSession.State.FAILED)
	assert_eq(s.tests_left(), 0)
	# $8 left, failure pays interest only: +1.
	assert_eq(s.money, 9)
	assert_null(s.test())
