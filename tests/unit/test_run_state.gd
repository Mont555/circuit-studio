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


## Accepts the first board offer and plays its reference build (ignoring the hand:
## deck rules have their own tests).
func _play_reference(run: RunState, index: int = 0) -> void:
	assert_true(run.accept(index))
	run.session.deck = null
	R.build_into(run.session.editor, run.current_job().id)
	run.session.test()
	run.session.deck = run.deck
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


func test_shop_coupons_name_a_gate() -> void:
	var run := _coupon_run()
	_play_reference(run)
	run.money = 1000
	for i in 8:
		for c: ConsumableDef in run.shop_consumables:
			var def := PartLibrary.get_def(c.part_id)
			assert_not_null(def)
			assert_eq(def.category, "logic")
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

# --- Parts deck ----------------------------------------------------------------

func test_new_run_deals_a_hand_from_the_start_deck() -> void:
	var run := _run()
	assert_eq(run.deck.size(), balance.logic_start_deck.size())
	assert_eq(run.deck.hand.size(), balance.hand_size)
	for id: String in run.deck.hand:
		assert_true(balance.logic_start_deck.has(id))
	run.start(3, "analog")
	assert_eq(run.deck.size(), balance.analog_start_deck.size())
	assert_true(run.deck.hand.has("resistor"))


func test_session_limits_parts_to_the_hand() -> void:
	var run := _run()
	run.accept(0)
	var def := PartLibrary.get_def(run.deck.hand[0])
	var held := run.deck.hand_count(def.id)
	for i in held:
		assert_not_null(run.session.editor.place_part(def, Vector2i(40, 6 * i)))
	assert_null(run.session.editor.place_part(def, Vector2i(60, 0)), "no card left")


## Places one hand card on the canvas, fails the job and moves on.
func _use_one_card_and_finish(run: RunState, id: String) -> void:
	assert_not_null(run.session.editor.place_part(PartLibrary.get_def(id), Vector2i(40, 40)))
	run.session.state = JobSession.State.FAILED
	run.finish_job()


func test_used_parts_are_replaced_after_a_job() -> void:
	var run := _run()
	run.accept(0)
	var id := run.deck.hand[0]
	var before := run.deck.draw_pile.size()
	_use_one_card_and_finish(run, id)
	assert_eq(run.phase, RunState.Phase.SHOP)
	assert_eq(run.deck.discard_pile.size(), 1, "the used card is discarded")
	assert_eq(run.deck.discard_pile[0], id)
	assert_eq(run.deck.hand.size(), balance.hand_size, "and a new one drawn")
	assert_eq(run.deck.draw_pile.size(), before - 1)


func test_resistor_tin_keeps_used_resistors_in_hand() -> void:
	var run := RunState.new(balance, 3, [], [], [], "analog")
	run.gadgets.append((load("res://data/gadgets/resistor_tin.tres") as GadgetDef).instantiate())
	run.accept(0)
	var resistors := run.deck.hand_count("resistor")
	_use_one_card_and_finish(run, "resistor")
	assert_eq(run.deck.hand_count("resistor"), resistors)
	assert_true(run.deck.discard_pile.is_empty())


func test_discard_swaps_a_card_for_a_draw() -> void:
	var run := _run()
	assert_false(run.discard_card(run.deck.hand[0]), "only during a job")
	run.accept(0)
	var id := run.deck.hand[0]
	assert_true(run.discard_card(id))
	assert_eq(run.deck.hand.size(), balance.hand_size)
	assert_eq(run.deck.discard_pile.size(), 1)
	assert_eq(run.session.discards_left, balance.discards_per_job - 1)
	run.session.discards_left = 0
	assert_false(run.discard_card(run.deck.hand[0]), "no swaps left")


func test_cannot_discard_a_card_on_the_canvas() -> void:
	var run := _run()
	run.accept(0)
	var def := PartLibrary.get_def(run.deck.hand[0])
	for i in run.deck.hand_count(def.id):
		run.session.editor.place_part(def, Vector2i(40, 6 * i))
	assert_false(run.can_discard(def.id))


func test_buy_part_card_adds_it_to_the_inventory() -> void:
	var run := _run()
	_play_reference(run)
	run.money = 50
	# Every part of the mode is for sale (no labels such as ground).
	var ids: Array = run.shop_parts.map(func(d: PartDef) -> String: return d.id)
	var mode_parts: Array = RunState.drawer_parts("logic").filter(func(d: PartDef) -> bool: return not d.is_label()) \
		.map(func(d: PartDef) -> String: return d.id)
	assert_eq(ids, mode_parts)
	var def := run.shop_parts[0]
	var cards := run.deck.size()
	assert_true(run.buy_part(0))
	assert_eq(run.money, 50 - def.price)
	assert_eq(run.deck.size(), cards + 1)
	assert_eq(run.deck.count(def.id), balance.logic_start_deck.count(def.id) + 1)
	assert_true(run.buy_part(0), "parts never sell out")
	assert_eq(run.deck.count(def.id), balance.logic_start_deck.count(def.id) + 2)
	run.money = 0
	assert_false(run.buy_part(0), "but they cost money")


func test_hand_covers_reference_build() -> void:
	var run := _run()
	var job := JobDef.new()
	job.reference_parts = PackedStringArray(["and", "and"])
	run.deck.hand.assign(["and", "or"])
	assert_false(run.hand_covers(job))
	run.deck.hand.append("and")
	assert_true(run.hand_covers(job))


func test_missing_parts_lists_what_the_hand_is_short_of() -> void:
	var run := _run()
	var job := JobDef.new()
	job.reference_parts = PackedStringArray(["xor", "and", "and", "not"])
	run.deck.hand.assign(["and", "or"])
	assert_eq(run.missing_parts(job), {"and": 1, "not": 1, "xor": 1})
	run.deck.hand.assign(["and", "and", "not", "xor"])
	assert_true(run.missing_parts(job).is_empty())


# --- Gadget rarity odds -----------------------------------------------------------

func _rare_share(level: int) -> float:
	var run := _run(77)
	run.money = 100000
	run._open_shop()
	run.shop_luck = level
	var rare := 0
	var seen := 0
	for i in 400:
		run._stock_shop()
		for d: GadgetDef in run.shop_gadgets:
			seen += 1
			if d.rarity != "common":
				rare += 1
	return float(rare) / seen


func test_harder_jobs_give_better_gadget_odds() -> void:
	for lvl in range(2, 6):
		var lo := balance.gadget_odds(lvl - 1)
		var hi := balance.gadget_odds(lvl)
		assert_gte(int(hi["rare"]), int(lo["rare"]), "rare odds never drop at level %d" % lvl)
		assert_lte(int(hi["common"]), int(lo["common"]), "common odds never rise at level %d" % lvl)
	assert_gt(_rare_share(5), _rare_share(1) + 0.05, "an EXPERT job stocks more uncommon/rare Gadgets")


func test_shop_luck_follows_the_completed_job() -> void:
	var run := _run()
	var lvl := run.board[0].get_difficulty(balance)
	_play_reference(run)
	assert_eq(run.phase, RunState.Phase.SHOP)
	assert_eq(run.shop_luck, lvl)


func test_shop_offers_stay_distinct_with_odds() -> void:
	var run := _run(5)
	run._open_shop()
	run.shop_luck = 5
	for i in 50:
		run._stock_shop()
		var ids := run.shop_gadgets.map(func(d: GadgetDef) -> String: return d.id)
		assert_eq(ids.size(), mini(balance.shop_gadget_offers, run._gadget_pool.size()))
		assert_eq(ids.size(), _id_set(ids).size(), "no Gadget offered twice: %s" % [ids])


func _id_set(arr: Array) -> Dictionary:
	var d := {}
	for x: Variant in arr:
		d[x] = true
	return d


func test_parts_can_be_bought_from_the_job_board() -> void:
	var run := _run()
	assert_eq(run.phase, RunState.Phase.BOARD)
	assert_false(run.shop_parts.is_empty(), "for sale from the first board")
	run.money = 20
	var def := run.shop_parts[0]
	var have := run.deck.count(def.id)
	assert_true(run.buy_part(0))
	assert_eq(run.deck.count(def.id), have + 1)
	assert_true(run.accept(0))
	assert_false(run.buy_part(0), "not during a job")


func test_buying_what_a_job_needs_covers_it() -> void:
	# Find a board job the starting hand is short for, then buy exactly what it NEEDS.
	for seed in range(1, 40):
		var run := RunState.new(balance, seed, [], [], [], "timing")
		for job: JobDef in run.board:
			var missing := run.missing_parts(job)
			if missing.is_empty():
				continue
			run.money = 100
			var hand := run.deck.hand.size()
			for id: String in missing:
				var k := run.shop_parts.find_custom(func(d: PartDef) -> bool: return d.id == id)
				for n in int(missing[id]):
					assert_true(run.buy_part(k))
			assert_true(run.missing_parts(job).is_empty(), "bought parts are in hand at once")
			assert_gt(run.deck.hand.size(), hand)
			return
	fail_test("no board job was short of parts")
