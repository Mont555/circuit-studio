class_name RunState
extends RefCounted
## One run (GDD "Core loop"): job board -> job -> shop -> job board ... A tier is
## `jobs_per_tier` jobs: regular jobs, then the tier's boss job. Clearing the boss of
## `win_tier` wins; failing a boss, or not affording any job on the board, loses.
## Headless: the Workbench draws each phase and calls these methods.
## All randomness (board, shop stock) comes from the run's seeded `rng`.

enum Phase { BOARD, JOB, SHOP, LOST, WON }
## Game modes: Logic (truth tables, gates) and Analog (volts, resistors, LEDs;
## unlocked by winning a Logic run, see Progress).
const MODES: Array[String] = ["logic", "analog"]
## Part categories each mode's drawer shows (ground/rail labels via MODE_LABELS).
const MODE_CATEGORIES := {"logic": ["logic"], "analog": ["analog"]}
const MODE_LABELS := {"logic": ["ground", "rail_5v"], "analog": ["ground"]}

var balance: BalanceDef
var mode: String = "logic"
var rng := RandomNumberGenerator.new()
var session: JobSession
var phase: Phase = Phase.BOARD
var tier: int = 1
## 0-based job slot within the tier; the last slot is the boss.
var job_in_tier: int = 0
## "broke" (no affordable job) or "boss" (failed a boss job) when LOST.
var lose_reason: String = ""

var gadgets: Array[Gadget] = []
var consumables: Array[ConsumableDef] = []
## Lab Coupon enhancements: part id -> extra chips per part (stacks).
var part_bonus: Dictionary = {}

var board: Array[JobDef] = []
var board_rerolled := false
## Shop offers; a bought offer becomes null (SOLD).
var shop_gadgets: Array[GadgetDef] = []
var shop_consumables: Array[ConsumableDef] = []
var shop_rerolls: int = 0

var jobs_done: int = 0
var jobs_completed: int = 0
var best_score: int = 0

## Fixed job pool (tests); empty = jobs are generated (see JobGenerator).
var _jobs: Array[JobDef] = []
var _generator: JobGenerator
var _all_gadgets: Array[GadgetDef] = []
## Gadgets this mode's shop stocks (GadgetDef.modes).
var _gadget_pool: Array[GadgetDef] = []
var _consumable_pool: Array[ConsumableDef] = []
var _done_ids: Dictionary = {}  # job id -> true


## Jobs are generated unless a fixed pool is passed (tests). Gadget and consumable
## pools default to everything in data/ (see Catalog).
func _init(p_balance: BalanceDef = null, p_seed: int = 0, jobs: Array[JobDef] = [],
		gadget_pool: Array[GadgetDef] = [], consumable_pool: Array[ConsumableDef] = [],
		p_mode: String = "logic") -> void:
	balance = p_balance if p_balance != null else load(Scorer.DEFAULT_BALANCE_PATH) as BalanceDef
	session = JobSession.new(balance)
	_jobs = jobs
	_all_gadgets = gadget_pool if not gadget_pool.is_empty() else Catalog.gadgets()
	_consumable_pool = consumable_pool if not consumable_pool.is_empty() else Catalog.consumables()
	start(p_seed, p_mode)


var money: int:
	get:
		return session.money
	set(value):
		session.money = value


## Fresh run with `seed` (0 = random seed) in `p_mode` ("" = keep the current mode).
func start(seed: int = 0, p_mode: String = "") -> void:
	if p_mode != "":
		mode = p_mode
	if _generator == null or (_generator is AnalogJobGenerator) != (mode == "analog"):
		_generator = AnalogJobGenerator.new(balance, rng) if mode == "analog" else JobGenerator.new(balance, rng)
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
	jobs_done = 0
	jobs_completed = 0
	best_score = 0
	_done_ids.clear()
	_generator.reset()
	_open_board()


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


func can_accept(index: int) -> bool:
	return (phase == Phase.BOARD and index >= 0 and index < board.size()
			and session.can_afford_fee(board[index]))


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
func _check_broke() -> void:
	for j: JobDef in board:
		if session.can_afford_fee(j):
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

## Call once the session is COMPLETE or FAILED: wins, loses, or moves on to the shop.
func finish_job() -> void:
	if phase != Phase.JOB or not session.is_over():
		return
	var job := session.job
	var completed := session.state == JobSession.State.COMPLETE
	for g: Gadget in gadgets:
		g.on_job_end(self)
	jobs_done += 1
	best_score = maxi(best_score, session.best_score)
	_done_ids[job.id] = true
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
	# TODO(design): rarity weights; every Gadget is equally likely for now.
	for i in mini(balance.shop_gadget_offers, deck.size()):
		shop_gadgets.append(deck[i])
	shop_consumables.clear()
	for i in balance.shop_consumable_offers:
		if not _consumable_pool.is_empty():
			shop_consumables.append(_make_offer(_consumable_pool[rng.randi_range(0, _consumable_pool.size() - 1)]))


## Parts this mode's drawer offers at `p_tier` (scored parts, then ground/rail labels).
static func drawer_parts(p_mode: String, p_tier: int) -> Array[PartDef]:
	var out: Array[PartDef] = []
	var cats: Array = MODE_CATEGORIES.get(p_mode, ["logic"])
	for d: PartDef in PartLibrary.all_defs():
		if cats.has(d.category) and d.unlock_tier <= p_tier:
			out.append(d)
	out.sort_custom(func(a: PartDef, b: PartDef) -> bool: return a.id < b.id)
	for id: String in MODE_LABELS.get(p_mode, []):
		out.append(PartLibrary.get_def(id))
	return out


## A coupon names one part type, rolled from this mode's parts unlocked at this tier.
func _make_offer(def: ConsumableDef) -> ConsumableDef:
	if def.effect != "coupon":
		return def
	var gates: Array[PartDef] = []
	for d: PartDef in drawer_parts(mode, tier):
		if not d.is_label():
			gates.append(d)
	if gates.is_empty():
		return def
	gates.sort_custom(func(a: PartDef, b: PartDef) -> bool: return a.id < b.id)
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
