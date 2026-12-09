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
## Chance a regular job has two outputs / bans one unlocked gate type.
@export var gen_two_output_chance: PackedFloat32Array = PackedFloat32Array()
@export var gen_ban_chance: PackedFloat32Array = PackedFloat32Array()
## par_parts = minimum gates + this.
@export var gen_par_slack: int = 1

@export_group("Analog jobs (index 0 = tier 1)")
## Job families per tier, comma separated: led, divider, two_leds, ladder, led_divider.
@export var analog_families: PackedStringArray = PackedStringArray()
## Difficulty: the fewest resistors the spec needs (random in [min, max]).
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
## Analog jobs' base chips / mult (analog parts score fewer chips than gates).
@export var analog_base_chips: PackedInt32Array = PackedInt32Array()
@export var analog_base_mult: PackedInt32Array = PackedInt32Array()

@export_group("Scoring bonuses (mult)")
@export var bonus_under_budget: int = 2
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
@export var shop_consumable_offers: int = 2

@export_group("Slots")
@export var gadget_slots: int = 5
@export var consumable_slots: int = 2


func fee_for_tier(tier: int) -> int:
	return _lookup(tier_fees, tier)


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
