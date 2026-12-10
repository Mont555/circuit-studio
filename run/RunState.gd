class_name RunState
extends RefCounted
## One run (GDD "Core loop"): job board -> job -> shop -> job board ... A tier is
## `jobs_per_tier` jobs: regular jobs, then the tier's boss job. Clearing the boss of
## `win_tier` wins; failing a boss, or not affording any job on the board, loses.
## Headless: the Workbench draws each phase and calls these methods.
## All randomness (board, shop stock, deck) comes from the run's seeded `rng`.
## Parts come from the run's deck (PartDeck): a hand of part cards, with the parts
## used on a job replaced from the deck afterwards (user decision).

enum Phase { BOARD, JOB, SHOP, LOST, WON }
## Game modes (user decision: one mode per side of electronics): Digital (truth
## tables, gates) and Analog (volts, resistors, LEDs, transistors, op-amps, and
## capacitors over time; unlocked by winning a Digital run, see Progress), then
## Hybrid (gates and analog parts together, unlocked by winning Analog), then
## Embedded (a microcontroller programmed in C with the electronics around it,
## unlocked by winning Hybrid).
const MODES: Array[String] = ["digital", "analog", "hybrid", "embedded"]
## Part categories each mode's drawer shows (ground/rail labels via MODE_LABELS).
## Gates are category "logic"; the clocked parts (555, D flip-flop, counter) are
## "timing", Digital's too (user decision: the 555 is Digital-only, and every digital
## part shows in the drawer, though the run starts with the gates alone).
const MODE_CATEGORIES := {"digital": ["logic", "timing"], "analog": ["analog"], "hybrid": ["logic", "timing", "analog"],
	"embedded": ["embedded", "analog"]}
## Parts of another category a mode's drawer also offers: the 555 in Digital sets
## its rate with resistors and a capacitor.
const MODE_EXTRA_PARTS := {"digital": ["capacitor", "resistor"], "analog": [],
	"hybrid": [], "embedded": []}
## Parts only ever supplied by a job: shown in the drawer like every part (greyed,
## never in hand), but never a card in a deck or the shop (user
## decision: Digital's clocked jobs come with their 555 on the canvas; Embedded jobs
## come with the microcontroller, whose flash grows with Gadgets instead).
const JOB_SUPPLIED_PARTS := ["timer555", "mcu"]
## The drawer's order (user decision: grouped, not alphabetical): gates from the
## simplest, the clocked chips, passive parts, then semiconductors. Parts not listed
## go last, by id.
const DRAWER_ORDER := ["and", "nand", "or", "nor", "xor", "xnor", "not", "buffer",
	"mcu", "timer555", "dff", "srlatch", "counter", "shiftreg", "mux",
	"resistor", "pot", "ldr", "thermistor", "capacitor", "inductor", "relay", "transformer",
	"diode", "zener", "led", "npn", "pnp", "mosfet", "opamp"]
## Digital needs no labels (user decision: constant 0/1 inputs were never used).
const MODE_LABELS := {"digital": [], "analog": ["ground"], "hybrid": ["ground"], "embedded": ["ground"]}

var balance: BalanceDef
var mode: String = "digital"
var rng := RandomNumberGenerator.new()
var session: JobSession
## The run's parts deck; the session limits placing to its hand.
var deck: PartDeck
var phase: Phase = Phase.BOARD
var tier: int = 1
## 0-based job slot within the tier; the last slot is the boss.
var job_in_tier: int = 0
## "broke" (no affordable job), "boss" (failed a boss job) or "burnt" (a part burnt
## out and the inventory has no spare to rebuild with) when LOST.
var lose_reason: String = ""
## The tutorial lesson being played (start_lesson), or null in a run.
var lesson: LessonDef

var gadgets: Array[Gadget] = []
var consumables: Array[ConsumableDef] = []
## Lab Coupon enhancements: part id -> extra chips per part (stacks).
var part_bonus: Dictionary = {}

var board: Array[JobDef] = []
var board_rerolled := false
## Shop offers; a bought offer becomes null (SOLD).
var shop_gadgets: Array[GadgetDef] = []
var shop_consumables: Array[ConsumableDef] = []
## Part cards for sale (added to the deck); a bought one becomes null (SOLD).
var shop_parts: Array[PartDef] = []
var shop_rerolls: int = 0
## Difficulty level (1..5) of the job just completed: sets the shop's Gadget
## rarity odds (balance.gadget_odds), rerolls included. A failed job counts as 1.
var shop_luck: int = 1

var jobs_done: int = 0
var jobs_completed: int = 0
var best_score: int = 0

## Fixed job pool (tests); empty = jobs are generated (see JobGenerator).
var _jobs: Array[JobDef] = []
var _generator: JobGenerator
var _generator_mode: String = ""
var _all_gadgets: Array[GadgetDef] = []
## Gadgets this mode's shop stocks (GadgetDef.modes).
var _gadget_pool: Array[GadgetDef] = []
var _consumable_pool: Array[ConsumableDef] = []
var _done_ids: Dictionary = {}  # job id -> true


## Jobs are generated unless a fixed pool is passed (tests). Gadget and consumable
## pools default to everything in data/ (see Catalog).
func _init(p_balance: BalanceDef = null, p_seed: int = 0, jobs: Array[JobDef] = [],
		gadget_pool: Array[GadgetDef] = [], consumable_pool: Array[ConsumableDef] = [],
		p_mode: String = "digital") -> void:
	balance = p_balance if p_balance != null else load(Scorer.DEFAULT_BALANCE_PATH) as BalanceDef
	session = JobSession.new(balance)
	deck = PartDeck.new(rng)
	session.deck = deck
	_jobs = jobs
	_all_gadgets = gadget_pool if not gadget_pool.is_empty() else Catalog.gadgets()
	_consumable_pool = consumable_pool if not consumable_pool.is_empty() else Catalog.consumables()
	start(p_seed, p_mode)


var money: int:
	get:
		return session.money
	set(value):
		session.money = value


## The job generator a mode deals with.
static func new_generator(p_mode: String, p_balance: BalanceDef, p_rng: RandomNumberGenerator) -> JobGenerator:
	match p_mode:
		"analog":
			# Steady-state jobs and timed ones (capacitors, coils, power supplies).
			return TimingJobGenerator.new(p_balance, p_rng)
		"hybrid":
			# Crossover jobs: gates and analog parts together.
			return HybridJobGenerator.new(p_balance, p_rng)
		"embedded":
			# A microcontroller programmed in C, with resistors and transistors around it.
			return EmbeddedJobGenerator.new(p_balance, p_rng)
	# Digital: truth tables, displays, and timed 555 / flip-flop / counter jobs.
	var digital := TimingJobGenerator.new(p_balance, p_rng)
	digital.timed_mode = "digital"
	return digital


## Fresh run with `seed` (0 = random seed) in `p_mode` ("" = keep the current mode).
func start(seed: int = 0, p_mode: String = "") -> void:
	if p_mode != "":
		mode = p_mode
	lesson = null
	session.deck = deck
	session.blocked_parts.clear()
	if _generator == null or _generator_mode != mode:
		_generator_mode = mode
		_generator = new_generator(mode, balance, rng)
	_gadget_pool.assign(_all_gadgets.filter(func(d: GadgetDef) -> bool: return d.modes.is_empty() or d.modes.has(mode)))
	if seed != 0:
		rng.seed = seed
	else:
		rng.randomize()
	session.money = balance.start_money
	session.state = JobSession.State.IDLE
	tier = 1
	job_in_tier = 0
	lose_reason = ""
	gadgets.clear()
	consumables.clear()
	part_bonus.clear()
	session.gadgets = gadgets
	session.part_bonus = part_bonus
	shop_gadgets.clear()
	shop_consumables.clear()
	shop_luck = 1
	deck.setup(balance.start_deck(mode), balance.hand_size)
	# Parts are for sale from the start, on the job board too (user decision).
	shop_parts = _card_parts()
	jobs_done = 0
	jobs_completed = 0
	best_score = 0
	_done_ids.clear()
	_generator.reset()
	_open_board()


## A tutorial lesson instead of a run: its job opens at once in the lesson's mode,
## with every part of the mode free and unlimited (no deck), no Gadgets and no fee
## (the lesson's job sets fee 0). The Workbench takes it back to the lesson list at
## the end: finish_job does nothing in a lesson.
func start_lesson(p_lesson: LessonDef) -> bool:
	mode = p_lesson.mode
	lesson = p_lesson
	tier = 1
	job_in_tier = 0
	lose_reason = ""
	gadgets.clear()
	consumables.clear()
	part_bonus.clear()
	session.gadgets = gadgets
	session.part_bonus = part_bonus
	session.money = balance.start_money
	session.deck = null
	session.blocked_parts.assign(JOB_SUPPLIED_PARTS)
	if not session.start(p_lesson.job):
		return false
	phase = Phase.JOB
	return true


func is_over() -> bool:
	return phase == Phase.LOST or phase == Phase.WON


func is_boss_slot() -> bool:
	return job_in_tier >= balance.jobs_per_tier - 1


## 1-based job number within the tier, for the HUD.
func job_number() -> int:
	return job_in_tier + 1


# --- Job board -------------------------------------------------------------------

func can_reroll_board() -> bool:
	return (phase == Phase.BOARD and not is_boss_slot() and not board_rerolled
			and money >= balance.board_reroll_cost)


func reroll_board() -> bool:
	if not can_reroll_board():
		return false
	money -= balance.board_reroll_cost
	board_rerolled = true
	_deal_board()
	_check_broke()
	return true


## A board job can be taken when its fee is affordable and the inventory holds its
## parts (user decision: no accepting a job you lack the parts for).
func can_accept(index: int) -> bool:
	return (phase == Phase.BOARD and index >= 0 and index < board.size()
			and session.can_afford_fee(board[index]) and owns_parts_for(board[index]))


## True if the job can be taken now, buying any parts it lacks first.
func can_take(index: int) -> bool:
	if phase != Phase.BOARD or index < 0 or index >= board.size():
		return false
	var cost := cost_to_take(board[index])
	return cost >= 0 and money >= cost


## Price of the parts the inventory lacks for a board job (0 if it has them all).
func missing_parts_cost(job: JobDef) -> int:
	var cost := cost_to_take(job)
	return cost - job.get_fee(balance) if cost >= 0 else -1


## The job's button (user decision): buys the parts it lacks, straight into the hand,
## then accepts it. Buys nothing unless it can afford the parts and the fee together.
func take_job(index: int) -> bool:
	if not can_take(index):
		return false
	var missing := missing_parts(board[index])
	for id: String in missing:
		var k := shop_parts.find_custom(func(d: PartDef) -> bool: return d != null and d.id == id)
		for n in int(missing[id]):
			if not buy_part(k):
				return false
	return accept(index)


## Parts the inventory lacks for the jobs on the board (only while choosing a job):
## {id: {"count": most any one job still needs, "jobs": [titles needing it]}}. The
## parts shop highlights them (user decision).
func board_needs() -> Dictionary:
	var out: Dictionary = {}
	if phase != Phase.BOARD:
		return out
	for job: JobDef in board:
		var missing := missing_parts(job)
		for id: String in missing:
			var entry: Dictionary = out.get(id, {"count": 0, "jobs": []})
			entry["count"] = maxi(int(entry["count"]), int(missing[id]))
			(entry["jobs"] as Array).append(job.title)
			out[id] = entry
	return out


## What taking a board job costs right now: its fee plus the shop price of the parts
## the inventory lacks for it. -1 if a missing part isn't for sale.
func cost_to_take(job: JobDef) -> int:
	var cost := job.get_fee(balance)
	var missing := missing_parts(job)
	for id: String in missing:
		var k := shop_parts.find_custom(func(d: PartDef) -> bool: return d != null and d.id == id)
		if k < 0:
			return -1
		cost += shop_parts[k].price * int(missing[id])
	return cost


## Pays the fee and opens the job.
func accept(index: int) -> bool:
	if not can_accept(index):
		return false
	var job := board[index]
	if not session.start(job):
		return false
	session.gadgets = gadgets
	for g: Gadget in gadgets:
		g.on_job_start(self)
	phase = Phase.JOB
	return true


func current_job() -> JobDef:
	return session.job


func _open_board() -> void:
	phase = Phase.BOARD
	board_rerolled = false
	_deal_board()
	_check_broke()


## Boss slot: the tier's boss. Otherwise `board_size` regular jobs of the tier,
## preferring ones not done yet this run.
func _deal_board() -> void:
	board.clear()
	if _jobs.is_empty():
		# User decision: what the board deals doesn't depend on the inventory; a job
		# needing parts the player lacks is what the shop's parts are for.
		for i in 1 if is_boss_slot() else balance.board_size:
			var job := _generator.generate(tier, is_boss_slot())
			if job != null:
				board.append(job)
		return
	var pool := _tier_jobs(is_boss_slot())
	var fresh := pool.filter(func(j: JobDef) -> bool: return not _done_ids.has(j.id))
	# TODO(design): when a tier runs out of fresh jobs, repeats are dealt.
	var deck: Array = fresh if fresh.size() >= mini(balance.board_size, pool.size()) else pool
	deck = deck.duplicate()
	_shuffle(deck)
	var count := 1 if is_boss_slot() else balance.board_size
	for i in mini(count, deck.size()):
		board.append(deck[i])


func _tier_jobs(boss: bool) -> Array[JobDef]:
	var out: Array[JobDef] = []
	for j: JobDef in _jobs:
		if j.tier == tier and j.is_boss == boss:
			out.append(j)
	return out


## GDD: the run is over if no offered job can be afforded, counting a reroll.
## Lost ("broke") when no board job can be taken, not even after buying its missing
## parts, and a board reroll can't help either.
func _check_broke() -> void:
	for j: JobDef in board:
		var cost := cost_to_take(j)
		if cost >= 0 and money >= cost:
			return
	if can_reroll_board():
		var cheapest := balance.fee_for_tier(tier) if _jobs.is_empty() else -1
		for j: JobDef in _tier_jobs(false):
			var fee := j.get_fee(balance)
			cheapest = fee if cheapest < 0 else mini(cheapest, fee)
		if cheapest >= 0 and money - balance.board_reroll_cost >= cheapest:
			return
	phase = Phase.LOST
	lose_reason = "broke"


# --- End of a job ---------------------------------------------------------------

## Call after each TEST: a burnt-out part with no spare left in the inventory ends
## the run (user decision), unless the job is over anyway.
func after_test() -> void:
	if phase == Phase.JOB and session.out_of_parts and not session.is_over():
		phase = Phase.LOST
		lose_reason = "burnt"


## Call once the session is COMPLETE or FAILED: wins, loses, or moves on to the shop.
func finish_job() -> void:
	if phase != Phase.JOB or not session.is_over() or lesson != null:
		return
	var job := session.job
	var completed := session.state == JobSession.State.COMPLETE
	for g: Gadget in gadgets:
		g.on_job_end(self)
	_replace_used_cards()
	jobs_done += 1
	best_score = maxi(best_score, session.best_score)
	_done_ids[job.id] = true
	shop_luck = job.get_difficulty(balance) if completed else 1
	if completed:
		jobs_completed += 1
	if job.is_boss and not completed:
		phase = Phase.LOST
		lose_reason = "boss"
		return
	if job.is_boss and tier >= balance.win_tier:
		phase = Phase.WON
		return
	# TODO(design): a failed regular job still uses up its slot in the tier.
	if is_boss_slot():
		tier += 1
		job_in_tier = 0
	else:
		job_in_tier += 1
	_open_shop()


## The parts used on the job leave the hand (unless a Gadget keeps them) and the
## hand is refilled from the deck.
# TODO(design): parts used on a failed job are used up too.
func _replace_used_cards() -> void:
	for id: String in session.used_part_ids():
		var def := PartLibrary.get_def(id)
		if not gadgets.any(func(g: Gadget) -> bool: return g.keeps_part(def)):
			deck.discard(id)
	deck.refill(balance.hand_size)


# --- Parts deck -----------------------------------------------------------------

## A card in hand that isn't on the canvas can be swapped for a fresh draw while
## designing, `discards_per_job` times per job.
func can_discard(id: String) -> bool:
	var def := PartLibrary.get_def(id)
	return (phase == Phase.JOB and session.state == JobSession.State.DESIGN and session.discards_left > 0
			and def != null and session.available(def) > 0)


func discard_card(id: String) -> bool:
	if not can_discard(id):
		return false
	deck.discard(id)
	deck.draw()
	session.discards_left -= 1
	return true


## True if the inventory holds every part of the job's known minimal build: needed
## to accept it (user decision). Cards still in the draw pile count; swaps dig for them.
func owns_parts_for(job: JobDef) -> bool:
	return missing_parts(job).is_empty()


## Parts the inventory (hand, draw and discard piles) is short of for the job's
## known minimal build: {id: how many more}, sorted by id. Empty when it has them
## all (or no build is known). The board shows them as NEEDS; BUY PARTS fixes it.
func missing_parts(job: JobDef) -> Dictionary:
	var need: Dictionary = {}
	for id: String in job.reference_parts:
		need[id] = int(need.get(id, 0)) + 1
	var ids := need.keys()
	ids.sort()
	var out: Dictionary = {}
	for id: String in ids:
		var short := int(need[id]) - deck.count(id)
		if short > 0:
			out[id] = short
	return out


# --- Shop -----------------------------------------------------------------------

func _open_shop() -> void:
	phase = Phase.SHOP
	shop_rerolls = 0
	_stock_shop()


func _stock_shop() -> void:
	shop_gadgets.clear()
	var owned: Dictionary = {}
	for g: Gadget in gadgets:
		owned[g.get_id()] = true
	var deck: Array = _gadget_pool.filter(func(d: GadgetDef) -> bool: return not owned.has(d.id))
	_shuffle(deck)
	# Each slot rolls a rarity (odds from the last job's difficulty), then takes a
	# Gadget of that rarity; rarities with nothing left are skipped.
	var odds := balance.gadget_odds(shop_luck)
	for i in mini(balance.shop_gadget_offers, deck.size()):
		var total := 0
		for r: String in odds:
			if deck.any(func(d: GadgetDef) -> bool: return d.rarity == r):
				total += int(odds[r])
		var pick := ""
		var roll := rng.randi_range(1, maxi(total, 1))
		for r: String in odds:
			if not deck.any(func(d: GadgetDef) -> bool: return d.rarity == r):
				continue
			roll -= int(odds[r])
			if roll <= 0:
				pick = r
				break
		var k: int = deck.find_custom(func(d: GadgetDef) -> bool: return d.rarity == pick)
		if k < 0:
			k = 0
		shop_gadgets.append(deck[k])
		deck.remove_at(k)
	shop_consumables.clear()
	for i in balance.shop_consumable_offers:
		if not _consumable_pool.is_empty():
			shop_consumables.append(_make_offer(_consumable_pool[rng.randi_range(0, _consumable_pool.size() - 1)]))
	# Every part of this mode is for sale, every visit (user decision).
	shop_parts = _card_parts()


## Part cards this mode offers (no labels), sorted by id.
# TODO(design): every part is equally likely; no way to remove cards from the deck yet.
func _card_parts() -> Array[PartDef]:
	var out: Array[PartDef] = []
	for d: PartDef in drawer_parts(mode):
		if not d.is_label() and not JOB_SUPPLIED_PARTS.has(d.id):
			out.append(d)
	return out


## Parts this mode's drawer offers (scored parts, then ground/rail labels).
static func drawer_parts(p_mode: String) -> Array[PartDef]:
	var out: Array[PartDef] = []
	var cats: Array = MODE_CATEGORIES.get(p_mode, ["logic"])
	var extra: Array = MODE_EXTRA_PARTS.get(p_mode, [])
	for d: PartDef in PartLibrary.all_defs():
		if cats.has(d.category) or extra.has(d.id):
			out.append(d)
	out.sort_custom(drawer_before)
	for id: String in MODE_LABELS.get(p_mode, []):
		out.append(PartLibrary.get_def(id))
	return out


## Drawer order: true if `a` goes before `b` (DRAWER_ORDER, then by id).
static func drawer_before(a: PartDef, b: PartDef) -> bool:
	var ra := DRAWER_ORDER.find(a.id)
	var rb := DRAWER_ORDER.find(b.id)
	ra = DRAWER_ORDER.size() if ra < 0 else ra
	rb = DRAWER_ORDER.size() if rb < 0 else rb
	return ra < rb if ra != rb else a.id < b.id


## A coupon names one part type, rolled from this mode's parts.
func _make_offer(def: ConsumableDef) -> ConsumableDef:
	if def.effect != "coupon":
		return def
	var gates := _card_parts()
	if gates.is_empty():
		return def
	var part := gates[rng.randi_range(0, gates.size() - 1)]
	var offer := def.duplicate() as ConsumableDef
	offer.part_id = part.id
	offer.display_name = "%s Coupon" % part.id.to_upper()
	offer.description = def.description % [part.id.to_upper(), def.amount]
	return offer


func shop_reroll_cost() -> int:
	return balance.shop_reroll_base + balance.shop_reroll_step * shop_rerolls


func can_reroll_shop() -> bool:
	return phase == Phase.SHOP and money >= shop_reroll_cost()


func reroll_shop() -> bool:
	if not can_reroll_shop():
		return false
	money -= shop_reroll_cost()
	shop_rerolls += 1
	_stock_shop()
	return true


func can_buy_gadget(index: int) -> bool:
	if phase != Phase.SHOP or index < 0 or index >= shop_gadgets.size():
		return false
	var def := shop_gadgets[index]
	return def != null and money >= def.price and gadgets.size() < balance.gadget_slots


func buy_gadget(index: int) -> bool:
	if not can_buy_gadget(index):
		return false
	var def := shop_gadgets[index]
	money -= def.price
	gadgets.append(def.instantiate())
	shop_gadgets[index] = null
	return true


## GDD: selling returns half the price (rounded down).
func sell_value(g: Gadget) -> int:
	return g.def.price / 2 if g.def != null else 0


func sell_gadget(index: int) -> bool:
	if phase != Phase.SHOP or index < 0 or index >= gadgets.size():
		return false
	money += sell_value(gadgets[index])
	gadgets.remove_at(index)
	return true


## Rack order matters (Gadgets trigger left to right).
func move_gadget(from: int, to: int) -> bool:
	if from < 0 or from >= gadgets.size() or to < 0 or to >= gadgets.size() or from == to:
		return false
	if phase == Phase.JOB and session.is_over():
		return false
	var g := gadgets[from]
	gadgets.remove_at(from)
	gadgets.insert(to, g)
	return true


func can_buy_consumable(index: int) -> bool:
	if phase != Phase.SHOP or index < 0 or index >= shop_consumables.size():
		return false
	var def := shop_consumables[index]
	return def != null and money >= def.price and consumables.size() < balance.consumable_slots


func buy_consumable(index: int) -> bool:
	if not can_buy_consumable(index):
		return false
	var def := shop_consumables[index]
	money -= def.price
	consumables.append(def)
	shop_consumables[index] = null
	return true


func can_buy_part(index: int) -> bool:
	if (phase != Phase.SHOP and phase != Phase.BOARD) or index < 0 or index >= shop_parts.size():
		return false
	var def := shop_parts[index]
	return def != null and money >= def.price


## Adds one of the part to the inventory, straight into the hand so it is ready for
## the next job (user decision: buy what a job on the board NEEDS). Parts never sell
## out: buy as many as you can afford.
func buy_part(index: int) -> bool:
	if not can_buy_part(index):
		return false
	var def := shop_parts[index]
	money -= def.price
	deck.add_to_hand(def.id)
	if phase == Phase.BOARD:
		_check_broke()  # spent on parts no job can use
	return true


func leave_shop() -> void:
	if phase == Phase.SHOP:
		_open_board()


# --- Consumables ----------------------------------------------------------------

func can_use_consumable(index: int) -> bool:
	if index < 0 or index >= consumables.size():
		return false
	var designing := phase == Phase.JOB and session.state == JobSession.State.DESIGN
	match consumables[index].effect:
		"rewire":
			return designing and not session.rewire_armed
		"coupon":
			# Usable while designing or in the shop.
			return (designing or phase == Phase.SHOP) and consumables[index].part_id != ""
	return false


func use_consumable(index: int) -> bool:
	if not can_use_consumable(index):
		return false
	match consumables[index].effect:
		"rewire":
			session.rewire_armed = true
		"coupon":
			var c := consumables[index]
			part_bonus[c.part_id] = int(part_bonus.get(c.part_id, 0)) + c.amount
	consumables.remove_at(index)
	return true


# --- Helpers --------------------------------------------------------------------

## Fisher-Yates with the run's rng (Array.shuffle() uses the global RNG).
func _shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
