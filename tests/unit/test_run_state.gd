extends GutTest

const R := preload("res://tests/helpers/reference_builds.gd")

var balance: BalanceDef


func before_all() -> void:
	balance = load("res://data/balance.tres") as BalanceDef


## Runs over the hand-made fixture jobs, so _play_reference can build them.
func _run(seed: int = 1234) -> RunState:
	return RunState.new(balance, seed, Catalog.jobs("res://tests/fixtures/jobs/"))


func _index_of(run: RunState, job_id: String) -> int:
	for i in run.board.size():
		if run.board[i].id == job_id:
			return i
	return -1


## Accepts the first board offer and plays its reference build.
func _play_reference(run: RunState, index: int = 0) -> void:
	assert_true(run.accept(index))
	R.build_into(run.session.editor, run.current_job().id)
	run.session.test()
	run.finish_job()


func test_new_run_opens_tier_1_board() -> void:
	var run := _run()
	assert_eq(run.phase, RunState.Phase.BOARD)
	assert_eq(run.money, balance.start_money)
	assert_eq(run.tier, 1)
	assert_eq(run.board.size(), balance.board_size)
	for job: JobDef in run.board:
		assert_eq(job.tier, 1)
		assert_false(job.is_boss)


func test_same_seed_same_board() -> void:
	var a := _run(77)
	var b := _run(77)
	for i in a.board.size():
		assert_eq(a.board[i].id, b.board[i].id)


func test_board_reroll_costs_once_per_visit() -> void:
	var run := _run()
	assert_true(run.reroll_board())
	assert_eq(run.money, balance.start_money - balance.board_reroll_cost)
	assert_false(run.can_reroll_board(), "only one reroll per visit")


func test_accept_pays_fee_and_opens_job() -> void:
	var run := _run()
	var fee := run.board[0].get_fee(balance)
	assert_true(run.accept(0))
	assert_eq(run.phase, RunState.Phase.JOB)
	assert_eq(run.money, balance.start_money - fee)


func test_completed_job_goes_to_shop_then_next_slot() -> void:
	var run := _run()
	_play_reference(run)
	assert_eq(run.phase, RunState.Phase.SHOP)
	assert_eq(run.jobs_completed, 1)
	assert_eq(run.shop_gadgets.size(), balance.shop_gadget_offers)
	assert_eq(run.shop_consumables.size(), balance.shop_consumable_offers)
	run.leave_shop()
	assert_eq(run.phase, RunState.Phase.BOARD)
	assert_eq(run.job_number(), 2)
	assert_eq(run.board.size(), balance.board_size)


func test_done_jobs_are_not_dealt_again() -> void:
	var run := _run()
	var first := run.board[0].id
	_play_reference(run)
	run.leave_shop()
	for job: JobDef in run.board:
		assert_ne(job.id, first)


func test_third_slot_is_the_boss_and_clearing_it_raises_the_tier() -> void:
	var run := _run()
	run.money = 100
	for i in 2:
		_play_reference(run)
		run.leave_shop()
	assert_true(run.is_boss_slot())
	assert_eq(run.board.size(), 1)
	assert_true(run.board[0].is_boss)
	assert_false(run.can_reroll_board(), "no reroll on the boss board")
	_play_reference(run)
	assert_eq(run.phase, RunState.Phase.SHOP)
	assert_eq(run.tier, 2)
	assert_eq(run.job_number(), 1)


func test_failing_a_boss_loses_the_run() -> void:
	var run := _run()
	run.money = 100
	for i in 2:
		_play_reference(run)
		run.leave_shop()
	assert_true(run.accept(0))
	var s := run.session
	# Wrong circuit: an OR gate wired like the doorbell into the vault lock's Y.
	s.editor.place_part(PartLibrary.get_def("or"), Vector2i(8, 0))
	s.editor.add_wire([Vector2i(0, 0), Vector2i(8, 0)])
	s.editor.add_wire([Vector2i(0, 4), Vector2i(6, 4), Vector2i(6, 2), Vector2i(8, 2)])
	s.editor.add_wire([Vector2i(12, 1), Vector2i(14, 1)])
	for i in balance.tests_per_job:
		s.test()
	assert_eq(s.state, JobSession.State.FAILED)
	run.finish_job()
	assert_eq(run.phase, RunState.Phase.LOST)
	assert_eq(run.lose_reason, "boss")


func test_clearing_the_win_tier_boss_wins() -> void:
	var run := _run()
	run.money = 500
	for t in balance.win_tier:
		for i in balance.jobs_per_tier:
			assert_eq(run.phase, RunState.Phase.BOARD, "tier %d job %d" % [run.tier, run.job_number()])
			_play_reference(run)
			if run.phase == RunState.Phase.SHOP:
				run.leave_shop()
	assert_eq(run.phase, RunState.Phase.WON)
	assert_eq(run.jobs_completed, balance.win_tier * balance.jobs_per_tier)


func test_broke_when_no_offer_is_affordable() -> void:
	var run := _run()
	_play_reference(run)
	run.money = 0
	run.leave_shop()
	assert_eq(run.phase, RunState.Phase.LOST)
	assert_eq(run.lose_reason, "broke")


func test_buy_and_sell_gadget() -> void:
	var run := _run()
	_play_reference(run)
	run.money = 50
	var def := run.shop_gadgets[0]
	assert_true(run.buy_gadget(0))
	assert_eq(run.money, 50 - def.price)
	assert_null(run.shop_gadgets[0], "sold out")
	assert_false(run.buy_gadget(0))
	assert_eq(run.gadgets.size(), 1)
	assert_true(run.sell_gadget(0))
	assert_eq(run.money, 50 - def.price + def.price / 2, "sells for half")
	assert_true(run.gadgets.is_empty())


func test_shop_never_offers_owned_gadgets() -> void:
	var run := _run()
	_play_reference(run)
	run.money = 1000
	run.buy_gadget(0)
	var owned := run.gadgets[0].get_id()
	for i in 10:
		run.reroll_shop()
		for d: GadgetDef in run.shop_gadgets:
			assert_ne(d.id, owned)


func test_shop_reroll_cost_rises() -> void:
	var run := _run()
	_play_reference(run)
	run.money = 100
	assert_eq(run.shop_reroll_cost(), balance.shop_reroll_base)
	run.reroll_shop()
	assert_eq(run.shop_reroll_cost(), balance.shop_reroll_base + balance.shop_reroll_step)
	assert_eq(run.money, 100 - balance.shop_reroll_base)


func test_gadget_slots_are_limited() -> void:
	var run := _run()
	_play_reference(run)
	run.money = 1000
	for i in balance.gadget_slots:
		run.gadgets.append((Catalog.gadgets()[0]).instantiate())
	assert_false(run.can_buy_gadget(0))


func test_rack_reorder() -> void:
	var run := _run()
	var pool := Catalog.gadgets()
	run.gadgets.append(pool[0].instantiate())
	run.gadgets.append(pool[1].instantiate())
	assert_true(run.move_gadget(0, 1))
	assert_eq(run.gadgets[0].get_id(), pool[1].id)
	assert_eq(run.session.gadgets, run.gadgets, "the session scores with the same rack")


func test_rewire_consumable_arms_the_session() -> void:
	var run := _run()
	run.consumables.append(load("res://data/consumables/rewire.tres") as ConsumableDef)
	assert_false(run.use_consumable(0), "only during a job")
	run.accept(0)
	assert_true(run.use_consumable(0))
	assert_true(run.consumables.is_empty())
	assert_true(run.session.rewire_armed)
	assert_false(run.can_use_consumable(0))


func test_rewired_test_does_not_use_a_try() -> void:
	var s := JobSession.new(balance, 100)
	s.start(load("res://tests/fixtures/jobs/t1_doorbell_and.tres") as JobDef)
	R.build_into(s.editor, "t1_either_switch")  # same layout, wrong gate
	s.rewire_armed = true
	s.test()
	assert_eq(s.tests_left(), balance.tests_per_job, "the rewired test was free")
	assert_false(s.rewire_armed)
	s.test()
	assert_eq(s.tests_left(), balance.tests_per_job - 1)
	assert_eq(s.editor.tests_used, 2, "still counts as a test (no first-try bonus after)")

func _coupon_run() -> RunState:
	var pool: Array[ConsumableDef] = [load("res://data/consumables/lab_coupon.tres") as ConsumableDef]
	return RunState.new(balance, 99, Catalog.jobs("res://tests/fixtures/jobs/"), [], pool)


func test_shop_coupons_name_an_unlocked_gate() -> void:
	var run := _coupon_run()
	_play_reference(run)
	run.money = 1000
	for i in 8:
		for c: ConsumableDef in run.shop_consumables:
			var def := PartLibrary.get_def(c.part_id)
			assert_not_null(def)
			assert_eq(def.category, "logic")
			assert_lte(def.unlock_tier, run.tier, "no XOR coupons in tier 1")
			assert_string_contains(c.display_name, c.part_id.to_upper())
		run.reroll_shop()


func test_coupon_enhances_part_for_the_run_and_stacks() -> void:
	var run := _coupon_run()
	_play_reference(run)
	run.money = 100
	var c := run.shop_consumables[0]
	assert_true(run.buy_consumable(0))
	assert_true(run.can_use_consumable(0), "usable in the shop")
	assert_true(run.use_consumable(0))
	assert_eq(run.part_bonus[c.part_id], c.amount)
	run.consumables.append(c)
	run.use_consumable(0)
	assert_eq(run.part_bonus[c.part_id], 2 * c.amount, "coupons stack")
	assert_true(run.session.part_bonus.has(c.part_id), "the session scores with the run's bonuses")


func test_coupon_bonus_adds_chips_when_scoring() -> void:
	var job := load("res://tests/fixtures/jobs/t1_doorbell_and.tres") as JobDef
	var plain := JobSession.new(balance, 100)
	plain.start(job)
	R.build_into(plain.editor, job.id)
	var boosted := JobSession.new(balance, 100)
	boosted.part_bonus = {"and": 10}
	boosted.start(job)
	R.build_into(boosted.editor, job.id)
	var a := plain.test()
	var b := boosted.test()
	assert_eq(b.chips, a.chips + 10.0)

func test_penny_pincher_blocks_test_over_limit() -> void:
	var s := JobSession.new(balance, 100)
	s.start(load("res://tests/fixtures/jobs/t1_boss_vault_lock.tres") as JobDef)
	R.build_into(s.editor, "t1_boss_vault_lock")
	assert_true(s.can_test())
	R.pad(s.editor, "nand", 2)
	assert_true(s.over_part_limit())
	assert_false(s.can_test())