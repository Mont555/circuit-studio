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
@export var digital_start_deck: PackedStringArray = PackedStringArray()
@export var analog_start_deck: PackedStringArray = PackedStringArray()
@export var hybrid_start_deck: PackedStringArray = PackedStringArray()
@export var embedded_start_deck: PackedStringArray = PackedStringArray()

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
## The same steps for Analog mode's steady (spec "analog") and timed ("waveform") jobs (their builds run bigger, so each kind
## has its own scale; empty = difficulty_steps).
@export var analog_difficulty_steps: PackedInt32Array = PackedInt32Array()
@export var timing_difficulty_steps: PackedInt32Array = PackedInt32Array()
## The difficulty levels (1..5) generated jobs are dealt at, per tier (user decision:
## tier 1 easy, harder each tier after), regular jobs and bosses. The generators
## deal only jobs in the window, if they can find one.
@export var tier_difficulty_min: PackedInt32Array = PackedInt32Array()
@export var tier_difficulty_max: PackedInt32Array = PackedInt32Array()
@export var boss_difficulty_min: PackedInt32Array = PackedInt32Array()
@export var boss_difficulty_max: PackedInt32Array = PackedInt32Array()
## Extra payout ($) per difficulty level 1..5 (EASY..EXPERT), added to the tier's
## payout before the boss multiplier.
@export var difficulty_payouts: PackedInt32Array = PackedInt32Array([0, 1, 2, 4, 6])
@export var difficulty_heavy_parts: PackedStringArray = PackedStringArray(["npn", "opamp", "zener", "pot"])

@export_group("Analog jobs (index 0 = tier 1)")
## Job families per tier, comma separated: led, divider, two_leds, ladder, led_divider,
## led_switch (needs an NPN), amplifier, comparator (need an op-amp), zener_ref,
## zener_led, heater, power_buffer, power_amp, high_side (PNP), motor_switch (MOSFET),
## sensor_divider (LDR or thermistor), night_light (LDR + NPN), heat_alarm
## (thermistor + NPN), relay_motor (relay + NPN, a mains motor).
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
## motor_switch: the client's battery motors (ohms). Only those drawing more than an
## NPN takes and less than the battery gives are dealt.
@export var motor_ohms: PackedFloat32Array = PackedFloat32Array([6.0, 8.0, 10.0, 12.0, 15.0, 22.0])
## relay_motor: the client's mains motors (ohms).
@export var mains_motor_ohms: PackedFloat32Array = PackedFloat32Array([150.0, 230.0, 330.0, 470.0])
## Sensor jobs: the two amounts of light / heat (0..1) the job is checked at.
@export var sensor_levels: PackedFloat32Array = PackedFloat32Array([0.2, 0.8])
## Night light / heat alarm: the base must get this many times the current the LED
## needs / gain to saturate the transistor.
@export var sensor_drive_margin: float = 1.5
## Analog jobs' base chips / mult (analog parts score fewer chips than gates).
@export var analog_base_chips: PackedInt32Array = PackedInt32Array()
@export var analog_base_mult: PackedInt32Array = PackedInt32Array()

@export_group("Hybrid jobs (HybridJobGenerator, index 0 = tier 1)")
## Job families per tier, comma separated (HybridJobGenerator.HYBRID_FAMILIES):
## logic_led, logic_leds, logic_driver (NPN), threshold (op-amp comparator).
@export var hybrid_families: PackedStringArray = PackedStringArray()
## Battery voltages hybrid jobs run on (the gates' logic level too).
@export var hybrid_supplies: PackedFloat32Array = PackedFloat32Array()
## Most gates in one function's minimal tree, per tier.
@export var hybrid_gates_max: PackedInt32Array = PackedInt32Array()
## logic_driver: base current must be this many times what the LOAD needs / gain.
@export var hybrid_drive_margin: float = 1.5
## logic_driver: watts the LOAD may get while it should be off.
@export var hybrid_off_watts: float = 0.001
## threshold: volts between SIG's two levels, and how far under half the battery
## the higher one stays (so a gate can't read SIG on its own).
@export var hybrid_threshold_gap: float = 1.0
@export var hybrid_threshold_margin: float = 0.5
## Base chips / mult per tier.
@export var hybrid_base_chips: PackedInt32Array = PackedInt32Array()
@export var hybrid_base_mult: PackedInt32Array = PackedInt32Array()
## Difficulty steps (JobDef.get_difficulty kind "hybrid").
@export var hybrid_difficulty_steps: PackedInt32Array = PackedInt32Array()

@export_group("Embedded jobs (EmbeddedJobGenerator, index 0 = tier 1)")
## Job families per tier, comma separated (EmbeddedJobGenerator.EMBEDDED_FAMILIES).
@export var embedded_families: PackedStringArray = PackedStringArray()
## Battery voltage the microcontroller jobs run on.
@export var embedded_supply: float = 5.0
## Blink rates the client asks for (Hz), and the window around one (share of it).
@export var embedded_blink_rates: PackedFloat32Array = PackedFloat32Array()
@export var embedded_blink_tol: float = 0.15
## From this tier on, blink jobs also set the duty cycle (on share), within +/- tol.
@export var embedded_duty_tier: int = 2
@export var embedded_duty_choices: PackedFloat32Array = PackedFloat32Array()
@export var embedded_duty_tol: float = 0.1
## Traffic jobs: how long each light stays on (ms), picked per light.
@export var embedded_step_ms: PackedInt32Array = PackedInt32Array()
## Sensor jobs: SIG's two levels are this far apart (V) and on the same side of half
## the battery (so digitalRead can't tell them apart: it takes analogRead).
@export var embedded_sensor_gap: float = 1.0
## Dimmer jobs: the LED's dim level is analogWrite(pin, one of these) of its full
## current (switch A off), full with A on.
@export var embedded_dim_levels: PackedInt32Array = PackedInt32Array([64, 96])
## Dimmer jobs: the dim window's spread, as a share of its centre.
@export var embedded_dim_tol: float = 0.3
## Thermostat jobs: how long SIG sits at each step (s; cold, mid, hot, mid, cold),
## time steps per phase, and the steps the LED gets to settle after SIG moves.
@export var embedded_thermo_phase: float = 0.3
@export var embedded_thermo_steps: int = 12
@export var embedded_thermo_settle_steps: int = 2
## Timed jobs: time steps over the run, and at least this many per shortest phase
## (a light's on or off time; the chip changes only between steps).
@export var embedded_steps: int = 300
@export var embedded_steps_per_phase: float = 10.0
## Code size counts toward difficulty: one effort point per this many par tokens.
@export var embedded_tokens_per_effort: int = 15
## The chip's flash (bytes) at the start of a run; Gadgets add to it. A program
## bigger than this won't upload (no TEST).
@export var embedded_flash_bytes: int = 128
## Payout: embedded_flash_bonus dollars per embedded_flash_bonus_bytes left free.
@export var embedded_flash_bonus_bytes: int = 32
@export var embedded_flash_bonus: int = 1
## Mult for code at or under the job's token par (like bonus_under_budget for parts).
@export var bonus_lean_code: int = 3
## Base chips / mult per tier.
@export var embedded_base_chips: PackedInt32Array = PackedInt32Array()
@export var embedded_base_mult: PackedInt32Array = PackedInt32Array()
## Difficulty steps (JobDef.get_difficulty kind "embedded").
@export var embedded_difficulty_steps: PackedInt32Array = PackedInt32Array()

@export_group("Timing jobs (TimingJobGenerator)")
## Analog's timed families per tier (comma-separated, see
## TimingJobGenerator.TIMING_FAMILIES): RC delay, coil, power supplies.
@export var timing_families: PackedStringArray = PackedStringArray()
## Digital's timed families per tier (the 555, flip-flop and counter jobs), and the
## share of Digital's board they get once the deck holds their parts (the rest are
## truth tables).
@export var digital_timing_families: PackedStringArray = PackedStringArray()
@export var digital_timed_share: float = 0.4

@export_group("Sequence jobs (Digital: clocked logic, index 0 = tier 1)")
## Chance per tier that a Digital board slot is a sequence job (rolled first).
@export var sequence_share: PackedFloat32Array = PackedFloat32Array()
## Families per tier, comma separated (JobGenerator.SEQUENCE_FAMILIES).
@export var sequence_families: PackedStringArray = PackedStringArray()
## Clock ticks (spec rows) per job.
@export var sequence_rows: PackedInt32Array = PackedInt32Array()
## Chance per tier that a Digital board slot is a chip job (SR latch, multiplexer,
## shift register; rolled before sequence jobs), and its families per tier, comma
## separated (JobGenerator.CHIP_FAMILIES: latch, shift4, select).
@export var chip_share: PackedFloat32Array = PackedFloat32Array()
@export var chip_families: PackedStringArray = PackedStringArray()
## Difficulty steps (JobDef.get_difficulty kind "sequence").
@export var sequence_difficulty_steps: PackedInt32Array = PackedInt32Array()

@export_group("Display jobs (Digital: 7-segment, bar graph)")
## Chance per tier that a Digital board slot is a display job (rolled before the
## timed / truth table split).
@export var display_share: PackedFloat32Array = PackedFloat32Array()
## Display families per tier (comma-separated: digits, bars).
@export var display_families: PackedStringArray = PackedStringArray()
## Inputs per tier for display jobs, regular and boss. TODO(design): the user asked
## for 3-input decoder bosses, but those need 14-21 gates and a hand holds
## `hand_size` cards; kept at 2 until the hand rules allow such builds.
@export var display_inputs: PackedInt32Array = PackedInt32Array()
@export var display_boss_inputs: PackedInt32Array = PackedInt32Array()
## Display jobs' own difficulty scale (their builds run bigger than plain tables).
@export var display_difficulty_steps: PackedInt32Array = PackedInt32Array()

@export_group("Timing jobs, parts")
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
## Coil jobs (flyback): SIG switches high at coil_pulse_on (s), stays high for
## coil_hold_min..max (s), and the run goes on coil_tail (s) after it drops.
@export var coil_pulse_on: float = 0.3
@export var coil_hold_min: float = 0.6
@export var coil_hold_max: float = 1.2
@export var coil_tail: float = 0.8
## The coil current (mA) a job asks for: a window of coil_window_ma (per tier) whose
## centre lies in coil_ma_min..coil_ma_max (SIG alone can't saturate the transistor
## much past 40 mA).
@export var coil_window_ma: PackedFloat32Array = PackedFloat32Array([12.0, 12.0, 8.0])
@export var coil_ma_min: float = 15.0
@export var coil_ma_max: float = 34.0
## Power supply jobs (mains -> transformer -> diode -> capacitor -> LOAD): the mains'
## RMS volts, the LOAD resistors jobs fix (ohms), time steps per mains cycle, how
## long a test runs and when the output counts as settled (s; whole cycles after).
@export var mains_volts: float = 230.0
@export var psu_loads: PackedFloat32Array = PackedFloat32Array([470.0, 1000.0, 2200.0])
@export var psu_steps_per_cycle: int = 20
@export var psu_duration: float = 0.36
@export var psu_settle: float = 0.26
## Per tier: the average's window either side of the target (volts).
@export var psu_volt_tol: PackedFloat32Array = PackedFloat32Array([0.8, 0.6, 0.5])
## The ripple allowed: the minimal build's ripple times this; and at most this share
## of the average (so the smoothing capacitor matters).
@export var psu_ripple_margin: float = 1.25
@export var psu_ripple_share: float = 0.3
## Regulated supplies: the Zener current (mA) the series resistor aims for.
@export var psu_zener_ma_min: float = 5.0
@export var psu_zener_ma_max: float = 20.0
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


## The starting deck for a game mode ("digital" / "analog").
func start_deck(mode: String) -> PackedStringArray:
	match mode:
		"analog":
			return analog_start_deck
		"hybrid":
			return hybrid_start_deck
		"embedded":
			return embedded_start_deck
	return digital_start_deck


func fee_for_tier(tier: int) -> int:
	return _lookup(tier_fees, tier)


## The difficulty steps for a job's spec type (truth_table, analog, waveform).
func difficulty_steps_for(spec_type: String) -> PackedInt32Array:
	match spec_type:
		"analog":
			if not analog_difficulty_steps.is_empty():
				return analog_difficulty_steps
		"waveform":
			if not timing_difficulty_steps.is_empty():
				return timing_difficulty_steps
		"hybrid":
			if not hybrid_difficulty_steps.is_empty():
				return hybrid_difficulty_steps
		"embedded":
			if not embedded_difficulty_steps.is_empty():
				return embedded_difficulty_steps
		"sequence":
			if not sequence_difficulty_steps.is_empty():
				return sequence_difficulty_steps
		"display":
			if not display_difficulty_steps.is_empty():
				return display_difficulty_steps
	return difficulty_steps


## The difficulty levels a tier deals: [min, max] (1..5 when unset).
func difficulty_window(tier: int, boss: bool) -> Array[int]:
	var lo := boss_difficulty_min if boss else tier_difficulty_min
	var hi := boss_difficulty_max if boss else tier_difficulty_max
	return [_lookup(lo, tier) if not lo.is_empty() else 1, _lookup(hi, tier) if not hi.is_empty() else 5]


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
