class_name PartDeck
extends RefCounted
## The run's parts deck (Balatro-style, user decision): parts aren't bought per
## job. A run starts with the mode's starting deck (BalanceDef), the player holds a
## hand of `hand_size` part cards, and the parts used on a job go to the discard
## pile and are replaced from the draw pile. When the draw pile is empty the
## discard pile is shuffled back in. Cards are part ids. Headless; randomness
## comes from the run's seeded rng.

var draw_pile: Array[String] = []
var discard_pile: Array[String] = []
var hand: Array[String] = []
var rng: RandomNumberGenerator


func _init(p_rng: RandomNumberGenerator = null) -> void:
	rng = p_rng if p_rng != null else RandomNumberGenerator.new()


## New deck from `cards`, shuffled, with a fresh hand of `hand_size`.
func setup(cards: PackedStringArray, hand_size: int) -> void:
	draw_pile.assign(Array(cards))
	discard_pile.clear()
	hand.clear()
	_shuffle(draw_pile)
	refill(hand_size)


## Every card the player owns (hand + draw pile + discard pile).
func size() -> int:
	return draw_pile.size() + discard_pile.size() + hand.size()


func hand_count(id: String) -> int:
	return hand.count(id)


## Draws until the hand holds `hand_size` cards (or the whole deck is in hand).
func refill(hand_size: int) -> void:
	while hand.size() < hand_size:
		if not draw():
			return


## Draws one card into the hand, reshuffling the discard pile in when the draw
## pile is empty. False if there is nothing left to draw.
func draw() -> bool:
	if draw_pile.is_empty():
		if discard_pile.is_empty():
			return false
		draw_pile.append_array(discard_pile)
		discard_pile.clear()
		_shuffle(draw_pile)
	hand.append(draw_pile.pop_back())
	return true


## Moves one `id` card from the hand to the discard pile. False if not in hand.
func discard(id: String) -> bool:
	var i := hand.find(id)
	if i < 0:
		return false
	hand.remove_at(i)
	discard_pile.append(id)
	return true


## A card bought in the shop: shuffled into the draw pile.
func add_card(id: String) -> void:
	draw_pile.insert(rng.randi_range(0, draw_pile.size()), id)


## Every part type the player owns a card of (hand, draw and discard piles), sorted.
func card_types() -> Array[String]:
	var out: Array[String] = []
	for id: String in hand + draw_pile + discard_pile:
		if not out.has(id):
			out.append(id)
	out.sort()
	return out


## Hand counts as {id: count}, sorted by id (for the drawer).
func hand_counts() -> Dictionary:
	var ids: Array[String] = hand.duplicate()
	ids.sort()
	var out: Dictionary = {}
	for id: String in ids:
		out[id] = int(out.get(id, 0)) + 1
	return out


## Fisher-Yates with the run's rng (Array.shuffle() uses the global RNG).
func _shuffle(arr: Array[String]) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


## How many of `id` the player owns (hand, draw and discard piles).
func count(id: String) -> int:
	return draw_pile.count(id) + discard_pile.count(id) + hand.count(id)


## Puts a new card straight into the hand (bought parts are ready to use at once).
## The hand may then hold more than the hand size until parts are used.
func add_to_hand(id: String) -> void:
	hand.append(id)


## Destroys one `id` card for good (a part burnt out on a test): from the hand if
## there, else from the piles. False if the player owns none.
func destroy(id: String) -> bool:
	for pile: Array[String] in [hand, draw_pile, discard_pile]:
		var i := pile.find(id)
		if i >= 0:
			pile.remove_at(i)
			return true
	return false


## Brings one `id` card from the draw pile (else the discard pile) into the hand: a
## spare for a destroyed part. False if neither pile holds one.
func pull_to_hand(id: String) -> bool:
	for pile: Array[String] in [draw_pile, discard_pile]:
		var i := pile.find(id)
		if i >= 0:
			pile.remove_at(i)
			hand.append(id)
			return true
	return false
