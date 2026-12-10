extends GutTest
## User decision: a part a TEST pushes past its limit is destroyed. It leaves the
## canvas and its card leaves the inventory for good; a spare is brought into the
## hand to rebuild with, and with no spare anywhere in the inventory the run ends.

var balance: BalanceDef = load("res://data/balance.tres")


## An analog job: a fixed 9 V battery (+ at (0,2), − at (0,6)) and an OUT probe.
func _job() -> JobDef:
	var job := JobDef.new()
	job.id = "burn_test"
	job.title = "Burn test"
	job.tier = 1
	job.spec_type = "analog"
	job.spec = {"supply": 9.0, "checks": [{"kind": "voltage", "probe": "OUT", "target": 9.0, "tol": 0.5}]}
	job.fixed_parts = [{"part": "battery", "pos": Vector2i(0, 2), "label": "9V", "value": 9.0},
		{"part": "probe", "pos": Vector2i(10, 2), "label": "OUT"}]
	return job


## A session on `_job` with a deck: `hand` in hand, `piles` in the draw pile.
func _session(hand: Array[String], piles: Array[String]) -> JobSession:
	var s := JobSession.new(balance, 1000)
	s.deck = PartDeck.new()
	s.deck.hand = hand
	s.deck.draw_pile = piles
	assert_true(s.start(_job()))
	return s


## An LED straight across the battery, no resistor: it burns.
func _burn_an_led(s: JobSession) -> PlacedPart:
	var led := s.editor.place_part(PartLibrary.get_def("led"), Vector2i(4, 2))
	assert_not_null(led, "placed from the hand")
	s.editor.add_wire([Vector2i(0, 2), Vector2i(4, 2)])
	s.editor.add_wire([Vector2i(8, 2), Vector2i(10, 2)])
	s.editor.add_wire([Vector2i(8, 2), Vector2i(8, 6), Vector2i(0, 6)])
	return led


func test_burnt_part_is_destroyed_and_a_spare_comes_to_hand() -> void:
	var hand: Array[String] = ["led"]
	var piles: Array[String] = ["led", "resistor"]
	var s := _session(hand, piles)
	var led := _burn_an_led(s)
	var ctx := s.test()
	assert_false(ctx.passed)
	assert_true(ctx.spec_result.burnt.has(led.id), "the LED burns")
	assert_null(s.editor.schematic.get_part(led.id), "destroyed: off the canvas")
	assert_eq(s.last_destroyed.size(), 1)
	assert_eq(s.last_destroyed[0]["id"], "led")
	assert_eq(s.deck.count("led"), 1, "one LED card gone for good")
	assert_eq(s.deck.hand_count("led"), 1, "the spare is in hand")
	assert_eq(s.available(PartLibrary.get_def("led")), 1, "and can be placed")
	assert_false(s.out_of_parts)
	assert_false(s.editor.can_undo(), "no undoing the burnt part back")
	assert_eq(s.editor.schematic.wires.size(), 3, "its wires stay for the replacement")


func test_no_spare_left_ends_the_run() -> void:
	var hand: Array[String] = ["led"]
	var piles: Array[String] = ["resistor"]
	var s := _session(hand, piles)
	_burn_an_led(s)
	s.test()
	assert_eq(s.deck.count("led"), 0)
	assert_true(s.out_of_parts, "no LED left to rebuild with")
	var run := RunState.new(balance, 3, [], [], [], "analog")
	run.accept(0)
	run.session.out_of_parts = true
	run.after_test()
	assert_eq(run.phase, RunState.Phase.LOST)
	assert_eq(run.lose_reason, "burnt")


func test_a_spare_already_in_hand_is_enough() -> void:
	var hand: Array[String] = ["led", "led"]
	var piles: Array[String] = []
	var s := _session(hand, piles)
	_burn_an_led(s)
	s.test()
	assert_eq(s.deck.count("led"), 1)
	assert_false(s.out_of_parts, "the second LED in hand replaces it")


func test_fixed_parts_are_not_destroyed() -> void:
	var s := _session([] as Array[String], [] as Array[String])
	var job := _job()
	job.fixed_parts.append({"part": "led", "pos": Vector2i(4, 2), "label": "LED"})
	s.start(job)
	s.editor.add_wire([Vector2i(0, 2), Vector2i(4, 2)])
	s.editor.add_wire([Vector2i(8, 2), Vector2i(10, 2)])
	s.editor.add_wire([Vector2i(8, 2), Vector2i(8, 6), Vector2i(0, 6)])
	var ctx := s.test()
	assert_not_null(ctx, "testable")
	if ctx == null:
		return
	assert_false(ctx.spec_result.burnt.is_empty(), "the client's LED burns")
	assert_true(s.last_destroyed.is_empty(), "but stays: it isn't the player's card")
	assert_false(s.out_of_parts)


func test_failed_job_doesnt_end_the_run_for_lack_of_spares() -> void:
	var hand: Array[String] = ["led"]
	var piles: Array[String] = []
	var s := _session(hand, piles)
	_burn_an_led(s)
	s.tests_spent = balance.tests_per_job - 1  # the last test
	s.test()
	assert_true(s.is_over(), "the job failed")
	var run := RunState.new(balance, 3, [], [], [], "analog")
	run.accept(0)
	run.session = s
	run.after_test()
	assert_eq(run.phase, RunState.Phase.JOB, "the run goes on to the result screen")
