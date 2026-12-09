extends GutTest
## PartDeck: the run's part cards (draw pile, hand, discard pile).


func _deck(seed: int = 1) -> PartDeck:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	return PartDeck.new(rng)


func _cards(ids: Array) -> PackedStringArray:
	return PackedStringArray(ids)


func test_setup_deals_a_hand() -> void:
	var d := _deck()
	d.setup(_cards(["and", "and", "or", "or", "not", "not"]), 4)
	assert_eq(d.hand.size(), 4)
	assert_eq(d.draw_pile.size(), 2)
	assert_eq(d.size(), 6)


func test_small_deck_is_all_in_hand() -> void:
	var d := _deck()
	d.setup(_cards(["and", "or"]), 8)
	assert_eq(d.hand.size(), 2)
	assert_false(d.draw(), "nothing left to draw")


func test_discard_and_refill() -> void:
	var d := _deck()
	d.setup(_cards(["and", "and", "and", "or", "or", "or"]), 3)
	var first := d.hand[0]
	assert_true(d.discard(first))
	assert_eq(d.hand.size(), 2)
	assert_eq(d.discard_pile.size(), 1)
	assert_eq(d.discard_pile[0], first)
	d.refill(3)
	assert_eq(d.hand.size(), 3)
	assert_eq(d.size(), 6, "cards are never lost")
	assert_false(d.discard("xor"), "not in hand")


func test_empty_draw_pile_reshuffles_discards() -> void:
	var d := _deck()
	d.setup(_cards(["and", "or", "not"]), 2)
	assert_eq(d.draw_pile.size(), 1)
	d.discard(d.hand[0])
	d.discard(d.hand[0])
	d.refill(2)  # draws the last card, then reshuffles the 2 discards
	assert_eq(d.hand.size(), 2)
	assert_eq(d.discard_pile.size(), 0)
	assert_eq(d.size(), 3)


func test_add_card_goes_to_draw_pile() -> void:
	var d := _deck()
	d.setup(_cards(["and", "or"]), 1)
	d.add_card("xor")
	assert_eq(d.draw_pile.count("xor"), 1)
	assert_eq(d.size(), 3)


func test_same_seed_same_hand() -> void:
	var ids := _cards(["and", "and", "or", "or", "not", "not", "nand", "nor"])
	var a := _deck(7)
	var b := _deck(7)
	a.setup(ids, 4)
	b.setup(ids, 4)
	assert_eq(a.hand, b.hand)


func test_hand_counts() -> void:
	var d := _deck()
	d.hand.assign(["or", "and", "or"])
	assert_eq_deep(d.hand_counts(), {"and": 1, "or": 2})
	assert_eq(d.hand_count("or"), 2)
