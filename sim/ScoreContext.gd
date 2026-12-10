class_name ScoreContext
extends RefCounted
## Everything the scoring pipeline reads and changes. Gadget hooks receive this.

var job: JobDef
var schematic: Schematic
var netlist: Netlist
var spec_result: SpecResult

var passed: bool = false
var accuracy: float = 0.0
## 1 = first test of this job.
var test_number: int = 1
var crossings: int = 0
## Embedded: tokens in the microcontrollers' sketches (-1 = no chip on the canvas).
var code_tokens: int = -1

## Placed parts that score (no fixed parts, no ground/rail labels).
var scored_parts: Array[PlacedPart] = []
var part_count: int = 0
## sim_type -> count, e.g. {"resistor": 2, "and": 1}
var part_counts: Dictionary = {}
## Run enhancements (Lab Coupons): part id -> extra chips per part.
var part_bonus: Dictionary = {}

var chips: float = 0.0
var mult: float = 0.0
## Product of every X multiplier applied (display only; already folded into mult).
var xmult: float = 1.0
var score: int = 0

## Ordered log for the animated tally:
## {"kind": "base"|"chips"|"mult"|"xmult", "source": String, "amount": float, "chips": float, "mult": float}
var events: Array[Dictionary] = []
## Set by the Scorer while a Gadget hook runs, so events credit the right Gadget.
var current_source: String = ""
## Seeded per run; chaotic Gadgets must use this, never randf().
var rng: RandomNumberGenerator


func set_parts(parts: Array[PlacedPart]) -> void:
	scored_parts = parts
	part_count = parts.size()
	part_counts.clear()
	for part: PlacedPart in parts:
		var t := part.def.sim_type
		part_counts[t] = int(part_counts.get(t, 0)) + 1


func count_of(sim_type: String) -> int:
	return int(part_counts.get(sim_type, 0))


func add_chips(amount: float, source: String = "") -> void:
	chips += amount
	_log("chips", amount, source)


func add_mult(amount: float, source: String = "") -> void:
	mult += amount
	_log("mult", amount, source)


func mul_mult(factor: float, source: String = "") -> void:
	mult *= factor
	xmult *= factor
	_log("xmult", factor, source)


func _log(kind: String, amount: float, source: String) -> void:
	events.append({
		"kind": kind,
		"source": source if source != "" else current_source,
		"amount": amount,
		"chips": chips,
		"mult": mult,
	})
