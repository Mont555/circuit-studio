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

@export_enum("truth_table", "analog", "waveform") var spec_type: String = "truth_table"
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
## The intended lean build, as part ids (checked against the balance test's reference build).
@export var reference_parts: PackedStringArray = PackedStringArray()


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


func get_payout(balance: BalanceDef) -> int:
	var base := payout if payout >= 0 else balance.payout_for_tier(tier)
	return int(base * balance.boss_payout_multiplier) if is_boss else base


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
