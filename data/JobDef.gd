class_name JobDef
extends Resource
## One job (design-and-test round). Runs generate them (run/JobGenerator.gd); hand-made
## ones live in res://tests/fixtures/jobs/ for the tests.

@export var id: String = ""
@export var title: String = ""
@export_multiline var client_text: String = ""
@export var tier: int = 1
@export var is_boss: bool = false

## Pre-placed parts that can't be moved or deleted. Each entry:
## {"part": "input", "pos": Vector2i(0, 0), "rotation": 0, "mirror": false, "label": "A", "value": 0.0}
@export var fixed_parts: Array[Dictionary] = []

@export_enum("truth_table", "analog", "waveform", "sequence") var spec_type: String = "truth_table"
## analog: see SpecChecker.check_analog.
## truth_table: {"inputs": ["A", "B"], "outputs": ["Y"], "rows": [[0, 0, 0], [0, 1, 0], ...]}
## Each row lists the input values (in "inputs" order) then the expected outputs.
@export var spec: Dictionary = {}

## -1 means "use the tier table in balance.tres".
@export var base_chips: int = -1
@export var base_mult: int = -1
@export var par_parts: int = 2

## -1 means "use the tier table in balance.tres".
@export var fee: int = -1
@export var payout: int = -1
@export var target_score: int = -1

## Empty = all categories allowed.
@export var allowed_categories: PackedStringArray = PackedStringArray()
## Part ids that can't be used on this job (e.g. "xor" for "XOR from basics").
@export var banned_parts: PackedStringArray = PackedStringArray()
## Boss modifier id, e.g. "penny_pincher". Empty for regular jobs.
@export var modifier: String = ""
## Penny Pincher: most placed parts on this job (-1 = balance.penny_pincher_max_parts).
## Timed (waveform) bosses set it to their minimal build, which needs more than the default.
@export var part_limit: int = -1
## The intended lean build, as part ids (checked against the balance test's reference build).
@export var reference_parts: PackedStringArray = PackedStringArray()
## Embedded jobs: the token count of the shortest known sketch (the code par, like
## par_parts; 0 = no code), and a boss's most tokens allowed (-1 = no limit).
@export var par_tokens: int = 0
@export var token_limit: int = -1


func get_base_chips(balance: BalanceDef) -> int:
	return base_chips if base_chips >= 0 else balance.base_chips_for_tier(tier)


func get_base_mult(balance: BalanceDef) -> int:
	return base_mult if base_mult >= 0 else balance.base_mult_for_tier(tier)


## Whether `def` may be placed on this job (category filter and banned parts).
func allows_part(def: PartDef) -> bool:
	if banned_parts.has(def.id):
		return false
	return allowed_categories.is_empty() or def.is_label() or allowed_categories.has(def.category)


func get_fee(balance: BalanceDef) -> int:
	return fee if fee >= 0 else balance.fee_for_tier(tier)


## The full payout: the tier's pay plus the difficulty bonus (a boss doubles both).
## A hand-set `payout` is used as it is.
func get_payout(balance: BalanceDef) -> int:
	if payout >= 0:
		return int(payout * balance.boss_payout_multiplier) if is_boss else payout
	var base := balance.payout_for_tier(tier) + balance.difficulty_bonus(get_difficulty(balance))
	return int(base * balance.boss_payout_multiplier) if is_boss else base


## The part of get_payout that comes from the job's difficulty (0 for a hand-set payout).
func get_difficulty_bonus(balance: BalanceDef) -> int:
	if payout >= 0:
		return 0
	var bonus := balance.difficulty_bonus(get_difficulty(balance))
	return int(bonus * balance.boss_payout_multiplier) if is_boss else bonus


func get_target_score(balance: BalanceDef) -> int:
	return target_score if target_score >= 0 else balance.target_for_tier(tier)


## A fresh schematic containing only this job's fixed parts.
func create_schematic() -> Schematic:
	var sch := Schematic.new()
	for fp: Dictionary in fixed_parts:
		var def := PartLibrary.get_def(str(fp.get("part", "")))
		if def == null:
			push_error("JobDef %s: bad fixed part %s" % [id, fp])
			continue
		var part := sch.add_part(def, fp.get("pos", Vector2i.ZERO), int(fp.get("rotation", 0)), bool(fp.get("mirror", false)))
		part.label = str(fp.get("label", ""))
		part.value = float(fp.get("value", 0.0))
		part.fixed = true
	return sch


## How much work the job is: its minimal build's parts (balance.difficulty_heavy_parts
## count double: transistors, op-amps...), +1 for a signal source the circuit must
## handle at two levels, and for logic +1 per input past two and per extra output.
## Falls back to par_parts for hand-made jobs without a known minimal build.
func effort(balance: BalanceDef) -> int:
	var e := 0
	if reference_parts.is_empty():
		e = maxi(par_parts, 1)
	for id: String in reference_parts:
		e += 2 if balance.difficulty_heavy_parts.has(id) else 1
	# A fixed part the player still has to wire up as part of the build (the 555 of
	# Digital's clocked jobs) is work too.
	for fp: Dictionary in fixed_parts:
		if fp.get("build", false):
			var id := str(fp.get("part", ""))
			e += 2 if balance.difficulty_heavy_parts.has(id) else 1
	# Code is work too (Embedded): a point per balance.embedded_tokens_per_effort par tokens.
	if par_tokens > 0:
		e += ceili(float(par_tokens) / maxi(balance.embedded_tokens_per_effort, 1))
		# ... and every extra thing the code must get right: an analog level to read, an
		# on share to hit.
		e += ((spec.get("logic", {}) as Dictionary).get("analog", []) as Array).size()
		for c: Variant in spec.get("checks", []):
			if c is Dictionary and (c as Dictionary).has("duty_min"):
				e += 1
		# ... and what the family's code must do beyond reading and writing pins (PWM,
		# remembering a state): spec "code_effort", set by EmbeddedJobGenerator.
		e += int(spec.get("code_effort", 0))
	if spec.has("signal"):
		e += 1
	if spec_type == "truth_table":
		e += maxi((spec.get("inputs", []) as Array).size() - 2, 0)
		# A display's segments are one output device: its jobs have their own scale.
		if not spec.has("display"):
			e += maxi((spec.get("outputs", []) as Array).size() - 1, 0)
	return e


## True if the minimal build uses `id`: a card in reference_parts, or a fixed part
## that belongs to the build (the 555 of a clocked job).
func uses_part(id: String) -> bool:
	if reference_parts.has(id):
		return true
	for fp: Dictionary in fixed_parts:
		if fp.get("build", false) and str(fp.get("part", "")) == id:
			return true
	return false


## Difficulty 1 (easy) .. 5 (expert): effort against balance.difficulty_steps.
## Timed jobs without a 555 (coil, power supplies) are small builds: they use the
## steady jobs' scale. Display jobs (7-segment, bar graph) have their own.
func get_difficulty(balance: BalanceDef) -> int:
	var kind := spec_type
	if par_tokens > 0:
		return level_of(effort(balance), balance.difficulty_steps_for("embedded"))
	if spec_type == "waveform" and not uses_part("timer555"):
		kind = "analog"
	elif spec.has("logic"):
		kind = "hybrid"
	elif spec.has("display"):
		kind = "display"
	return level_of(effort(balance), balance.difficulty_steps_for(kind))


## Difficulty 1..5 of an effort against a scale's steps.
static func level_of(effort_value: int, steps: PackedInt32Array) -> int:
	var d := 1
	for step: int in steps:
		if effort_value > step:
			d += 1
	return clampi(d, 1, 5)


const DIFFICULTY_NAMES: Array[String] = ["EASY", "FAIR", "TRICKY", "HARD", "EXPERT"]


static func difficulty_name(level: int) -> String:
	return DIFFICULTY_NAMES[clampi(level, 1, 5) - 1]


## The Penny Pincher part limit for this job.
func get_part_limit(balance: BalanceDef) -> int:
	return part_limit if part_limit >= 0 else balance.penny_pincher_max_parts
