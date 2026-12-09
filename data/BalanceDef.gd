class_name BalanceDef
extends Resource
## Every tunable balance number lives here (res://data/balance.tres), never in code.

@export_group("Run")
@export var start_money: int = 10
@export var tests_per_job: int = 3
@export var jobs_per_tier: int = 3
@export var tier_count: int = 10
## MVP: clearing this tier's boss wins the run.
# TODO(design): becomes tier_count once tiers 4-10 have jobs.
@export var win_tier: int = 3

@export_group("Parts deck")
## Part cards held at once; used parts are replaced from the deck after each job.
@export var hand_size: int = 8
## Per job: swap a part card in hand for a fresh draw.
@export var discards_per_job: int = 2
## Each mode's starting deck (part ids, repeats = copies).
@export var logic_start_deck: PackedStringArray = PackedStringArray()
@export var analog_start_deck: PackedStringArray = PackedStringArray()
@export var timing_start_deck: PackedStringArray = PackedStringArray()

@export_group("Tier table (index 0 = tier 1)")
@export var tier_fees: PackedInt32Array = PackedInt32Array()
@export var tier_payouts: PackedInt32Array = PackedInt32Array()
@export var tier_targets: PackedInt32Array = PackedInt32Array()
@export var boss_payout_multiplier: float = 2.0
## Default job base chips / base mult per tier (a JobDef can override with >= 0).
@export var tier_base_chips: PackedInt32Array = PackedInt32Array()
@export var tier_base_mult: PackedInt32Array = PackedInt32Array()

@export_group("Boss modifiers")
## The Penny Pincher: max placed parts.
@export var penny_pincher_max_parts: int = 3

@export_group("Job generator (index 0 = tier 1)")
## Inputs per generated job (random in [min, max]).
@export var gen_inputs_min: PackedInt32Array = PackedInt32Array()
@export var gen_inputs_max: PackedInt32Array = PackedInt32Array()
## Difficulty: the fewest gates the job's truth table needs (random in [min, max]).
@export var gen_gates_min: PackedInt32Array = PackedInt32Array()
@export var gen_gates_max: PackedInt32Array = PackedInt32Array()
## Boss jobs need exactly this many gates (keep <= penny_pincher_max_parts).
@export var gen_boss_gates: PackedInt32Array = PackedInt32Array()
## Chance a regular job has two outputs / bans one gate type.
@export var gen_two_output_chance: PackedFloat32Array = PackedFloat32Array()
@export var gen_ban_chance: PackedFloat32Array = PackedFloat32Array()
## par_parts = minimum gates + this.
@export var gen_par_slack: int = 0
## Job difficulty (JobDef.get_difficulty): effort above each step adds a level, so
## 4 steps give levels 1-5 (EASY, FAIR, TRICKY, HARD, EXPERT). Heavy parts count
## double in a job's effort.
@export var difficulty_steps: PackedInt32Array = PackedInt32Array([2, 3, 4, 6])
## Extra payout ($) per difficulty level 1..5 (EASY..EXPERT), added to the tier's
## payout before the boss multiplier.
@export var difficulty_payouts: PackedInt32Array = PackedInt32Array([0, 1, 2, 4, 6])
@export var difficulty_heavy_parts: PackedStringArray = PackedStringArray(["npn", "opamp", "zener", "pot"])

@export_group("Analog jobs (index 0 = tier 1)")
## Job families per tier, comma separated: led, divider, two_leds, ladder, led_divider,
## led_switch (needs an NPN), amplifier, comparator (need an op-amp).
@export var analog_families: PackedStringArray = PackedStringArray()
## Difficulty: the fewest parts the spec needs (random in [min, max]).
@export var analog_parts_min: PackedInt32Array = PackedInt32Array()
@export var analog_parts_max: PackedInt32Array = PackedInt32Array()
@export var analog_boss_parts: PackedInt32Array = PackedInt32Array()
## Battery voltages the generator picks from.
@export var analog_supplies: PackedFloat32Array = PackedFloat32Array()
## LED jobs: width of the allowed current window, in mA, and where its centre may sit.
@export var analog_led_window_ma: PackedFloat32Array = PackedFloat32Array()
@export var analog_led_center_min_ma: float = 5.0
@export var analog_led_center_max_ma: float = 20.0
## Voltage jobs: allowed error (± volts).
@export var analog_volt_tol: PackedFloat32Array = PackedFloat32Array()
## Signal source jobs (transistor / op-amp families): SIG's high level for the
## LED switch (volts), the most an LED may draw while "off" (mA), the smallest
## amplifier gain, the comparator's gap between its two SIG levels (volts) and its
## output tolerance (volts, around 0 V and the battery voltage).
@export var analog_signal_high: float = 5.0
@export var analog_off_ma: float = 0.5
@export var analog_gain_min: float = 1.5
@export var analog_comparator_gap: float = 2.0
@export var analog_comparator_tol: float = 0.5
## Zener reference jobs: how far SIG rises between its two levels (volts); the low
## level sits about 1 V above the breakdown voltage.
@export var analog_zener_swing: float = 3.0
## Power jobs: the fixed LOAD resistances (ohms) and, per tier, the power window
## as a fraction either side of the target (0.2 = target ±20%).
@export var analog_loads: PackedFloat32Array = PackedFloat32Array([22.0, 47.0, 100.0])
@export var analog_power_tol: PackedFloat32Array = PackedFloat32Array([0.3, 0.2, 0.15])
## Analog jobs' base chips / mult (analog parts score fewer chips than gates).
@export var analog_base_chips: PackedInt32Array = PackedInt32Array()
@export var analog_base_mult: PackedInt32Array = PackedInt32Array()

@export_group("Timing jobs (TimingJobGenerator)")
## Families per tier (comma-separated, see TimingJobGenerator.TIMING_FAMILIES).
@export var timing_families: PackedStringArray = PackedStringArray()
## Parts in the minimal build per tier (difficulty), regular jobs and boss.
@export var timing_parts_min: PackedInt32Array = PackedInt32Array()
@export var timing_parts_max: PackedInt32Array = PackedInt32Array()
@export var timing_boss_parts: PackedInt32Array = PackedInt32Array()
@export var timing_supplies: PackedFloat32Array = PackedFloat32Array()
## Blink rates (Hz) and delays (s) jobs ask for.
@export var timing_freq_min: float = 0.5
@export var timing_freq_max: float = 3.0
@export var timing_delay_min: float = 0.5
@export var timing_delay_max: float = 3.0
## Delay tests run this many times the window's end, so the scope shows the curve
## level off (and late circuits still get a reading).
@export var timing_delay_span: float = 2.5
## Per tier: the rate / delay window as a fraction either side of the target.
@export var timing_time_tol: PackedFloat32Array = PackedFloat32Array()
## Per tier: the on-time (duty) window either side of the target (0 = not checked).
@export var timing_duty_tol: PackedFloat32Array = PackedFloat32Array()
## LED current the reference build aims for when lit (mA).
@export var timing_led_ma_min: float = 5.0
@export var timing_led_ma_max: float = 15.0
## Whole blink cycles a test runs for (after the first), and steps per test run.
@export var timing_cycles: float = 4.0
@export var timing_steps: int = 800
## Finer steps for fast traces: at least this many per cycle of the fastest one,
## up to timing_max_steps per test run.
@export var timing_steps_per_period: float = 100.0
@export var timing_max_steps: int = 4000
## Digital timing: two_speed's fast LED rate and the chaser's step rate (Hz),
## and the chaser's whole cycles per test run (each is four steps).
@export var timing_digital_freq_min: float = 1.0
@export var timing_digital_freq_max: float = 2.5
@export var timing_chase_freq_min: float = 2.0
@export var timing_chase_freq_max: float = 4.0
@export var timing_chase_cycles: float = 2.0
@export var timing_base_chips: PackedInt32Array = PackedInt32Array()
@export var timing_base_mult: PackedInt32Array = PackedInt32Array()

@export_group("Scoring bonuses (mult)")
@export var bonus_under_budget: int = 4
@export var bonus_way_under_budget: int = 4
@export var bonus_precise: int = 3
@export var precise_threshold: float = 0.98
@export var bonus_first_try: int = 2
@export var bonus_tidy: int = 1
## Tidy only counts with at least this many placed parts (tiny circuits can't cross wires).
@export var tidy_min_parts: int = 3

@export_group("Economy")
@export var overscore_step: float = 0.25
@export var overscore_max: int = 5
@export var unused_test_bonus: int = 1
@export var interest_per: int = 5
@export var interest_max: int = 5
@export var board_reroll_cost: int = 1
@export var shop_reroll_base: int = 2
@export var shop_reroll_step: int = 1

@export_group("Board and shop")
@export var board_size: int = 3
@export var shop_gadget_offers: int = 2
## Gadget rarity odds per shop slot, indexed by the difficulty level (1..5) of the
## job just completed (a failed job counts as level 1). Weights, not percentages.
@export var gadget_common_odds: PackedInt32Array = PackedInt32Array([70, 60, 50, 40, 30])
@export var gadget_uncommon_odds: PackedInt32Array = PackedInt32Array([25, 30, 35, 40, 40])
@export var gadget_rare_odds: PackedInt32Array = PackedInt32Array([5, 10, 15, 20, 30])
@export var shop_consumable_offers: int = 2

@export_group("Slots")
@export var gadget_slots: int = 5
@export var consumable_slots: int = 2


## The starting deck for a game mode ("logic" / "analog" / "timing").
func start_deck(mode: String) -> PackedStringArray:
	match mode:
		"analog":
			return analog_start_deck
		"timing":
			return timing_start_deck
	return logic_start_deck


func fee_for_tier(tier: int) -> int:
	return _lookup(tier_fees, tier)


## Extra payout for a difficulty level 1..5.
func difficulty_bonus(level: int) -> int:
	if difficulty_payouts.is_empty():
		return 0
	return difficulty_payouts[clampi(level, 1, difficulty_payouts.size()) - 1]


func payout_for_tier(tier: int) -> int:
	return _lookup(tier_payouts, tier)


func target_for_tier(tier: int) -> int:
	return _lookup(tier_targets, tier)


func base_chips_for_tier(tier: int) -> int:
	return _lookup(tier_base_chips, tier)


func base_mult_for_tier(tier: int) -> int:
	return _lookup(tier_base_mult, tier)


func gen_value(table: PackedInt32Array, tier: int) -> int:
	return _lookup(table, tier)


func gen_float(table: PackedFloat32Array, tier: int) -> float:
	return gen_chance(table, tier)


func gen_chance(table: PackedFloat32Array, tier: int) -> float:
	if table.is_empty():
		return 0.0
	return table[clampi(tier - 1, 0, table.size() - 1)]


# TODO(design): Endless mode beyond the table just reuses the last tier's numbers for now.
func _lookup(table: PackedInt32Array, tier: int) -> int:
	if table.is_empty():
		return 0
	return table[clampi(tier - 1, 0, table.size() - 1)]


## Rarity weights for a shop after a job of difficulty `level` (1..5):
## {"common": w, "uncommon": w, "rare": w}.
func gadget_odds(level: int) -> Dictionary:
	return {"common": _lookup(gadget_common_odds, level), "uncommon": _lookup(gadget_uncommon_odds, level),
		"rare": _lookup(gadget_rare_odds, level)}
