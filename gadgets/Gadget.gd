class_name Gadget
extends RefCounted
## Base class for Gadget effects. Each Gadget is a GadgetDef (.tres) plus a script in
## res://gadgets/effects/ that overrides only the hooks it needs.
## Adding a Gadget must never require edits to Scorer.gd.

var def: GadgetDef
## Per-run state that persists between jobs (e.g. counters).
var state: Dictionary = {}


func get_id() -> String:
	return def.id if def != null else ""


## Reads a tunable number from the GadgetDef's params.
func param(key: String, default_value: Variant) -> Variant:
	return def.params.get(key, default_value) if def != null else default_value


# --- Hooks (override as needed) -------------------------------------------

func on_job_start(_run_state: Variant) -> void:
	pass


## True: a used part of this type goes back to the hand instead of the discard pile.
func keeps_part(_part_def: PartDef) -> bool:
	return false


func on_part_scored(_ctx: ScoreContext, _part: PlacedPart) -> void:
	pass


func on_score_final(_ctx: ScoreContext) -> void:
	pass


func on_job_end(_run_state: Variant) -> void:
	pass


func on_test_failed(_ctx: ScoreContext) -> void:
	pass


## Money this Gadget pays when a job ends (completed or failed), shown as a payout line.
# TODO(design): retriggers (Tesla's Notebook) only repeat scoring hooks, not money.
func job_end_money(_completed: bool) -> int:
	return 0


## Extra times the Gadget at `target_index` should trigger, granted by this Gadget
## sitting at `my_index` in the rack.
func retrigger_count(_target_index: int, _my_index: int) -> int:
	return 0


## Extra flash (bytes) this Gadget gives the microcontroller (Embedded).
func flash_bonus() -> int:
	return 0
