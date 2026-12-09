extends RefCounted
## Hand-wired reference solutions, one per job (the "intended lean build").
## Used by test_job_balance.gd to prove every job is solvable within its rules and
## reaches its target. Gate pins: in1 (x,y), in2 (x,y+2), out (x+4,y+1); NOT: in (x,y), out (x+3,y).

## job id -> {"parts": [[part_id, Vector2i], ...], "wires": [[Vector2i, ...], ...]}
const BUILDS := {
	"t1_doorbell_and": {"parts": [["and", Vector2i(4, 0)]], "wires": [
		[Vector2i(0, 0), Vector2i(4, 0)],
		[Vector2i(0, 4), Vector2i(2, 4), Vector2i(2, 2), Vector2i(4, 2)],
		[Vector2i(8, 1), Vector2i(12, 1)]]},
	"t1_either_switch": {"parts": [["or", Vector2i(4, 0)]], "wires": [
		[Vector2i(0, 0), Vector2i(4, 0)],
		[Vector2i(0, 4), Vector2i(2, 4), Vector2i(2, 2), Vector2i(4, 2)],
		[Vector2i(8, 1), Vector2i(12, 1)]]},
	"t1_quiet_hours": {"parts": [["nor", Vector2i(4, 0)]], "wires": [
		[Vector2i(0, 0), Vector2i(4, 0)],
		[Vector2i(0, 4), Vector2i(2, 4), Vector2i(2, 2), Vector2i(4, 2)],
		[Vector2i(8, 1), Vector2i(12, 1)]]},
	"t1_night_light": {"parts": [["not", Vector2i(4, 0)]], "wires": [
		[Vector2i(0, 0), Vector2i(4, 0)],
		[Vector2i(7, 0), Vector2i(12, 0)]]},
	"t1_boss_vault_lock": {"parts": [["not", Vector2i(3, 4)], ["and", Vector2i(8, 0)]], "wires": [
		[Vector2i(0, 0), Vector2i(8, 0)],
		[Vector2i(0, 4), Vector2i(3, 4)],
		[Vector2i(6, 4), Vector2i(7, 4), Vector2i(7, 2), Vector2i(8, 2)],
		[Vector2i(12, 1), Vector2i(14, 1)]]},

	"t2_inverter_chain": {"parts": [["nand", Vector2i(4, 0)]], "wires": [
		[Vector2i(0, 0), Vector2i(4, 0)],
		[Vector2i(2, 0), Vector2i(2, 2), Vector2i(4, 2)],
		[Vector2i(8, 1), Vector2i(12, 1)]]},
	# XOR = AND(OR(A,B), NAND(A,B)). One crossing at (5,6).
	"t2_xor_from_basics": {"parts": [["or", Vector2i(8, 0)], ["nand", Vector2i(8, 6)], ["and", Vector2i(15, 3)]], "wires": [
		[Vector2i(0, 0), Vector2i(8, 0)],
		[Vector2i(3, 0), Vector2i(3, 6), Vector2i(8, 6)],
		[Vector2i(0, 8), Vector2i(8, 8)],
		[Vector2i(5, 8), Vector2i(5, 2), Vector2i(8, 2)],
		[Vector2i(12, 1), Vector2i(13, 1), Vector2i(13, 3), Vector2i(15, 3)],
		[Vector2i(12, 7), Vector2i(13, 7), Vector2i(13, 5), Vector2i(15, 5)],
		[Vector2i(19, 4), Vector2i(20, 4)]]},
	"t2_one_or_other": {"parts": [["xor", Vector2i(4, 0)]], "wires": [
		[Vector2i(0, 0), Vector2i(4, 0)],
		[Vector2i(0, 4), Vector2i(2, 4), Vector2i(2, 2), Vector2i(4, 2)],
		[Vector2i(8, 1), Vector2i(12, 1)]]},
	"t2_safe_alarm": {"parts": [["and", Vector2i(4, 0)], ["or", Vector2i(11, 2)]], "wires": [
		[Vector2i(0, 0), Vector2i(4, 0)],
		[Vector2i(0, 4), Vector2i(2, 4), Vector2i(2, 2), Vector2i(4, 2)],
		[Vector2i(8, 1), Vector2i(9, 1), Vector2i(9, 2), Vector2i(11, 2)],
		[Vector2i(0, 8), Vector2i(10, 8), Vector2i(10, 4), Vector2i(11, 4)],
		[Vector2i(15, 3), Vector2i(16, 3)]]},
	# XNOR = OR(AND(A,B), NOR(A,B)); same wiring as XOR from basics.
	"t2_boss_stairwell": {"parts": [["and", Vector2i(8, 0)], ["nor", Vector2i(8, 6)], ["or", Vector2i(15, 3)]], "wires": [
		[Vector2i(0, 0), Vector2i(8, 0)],
		[Vector2i(3, 0), Vector2i(3, 6), Vector2i(8, 6)],
		[Vector2i(0, 8), Vector2i(8, 8)],
		[Vector2i(5, 8), Vector2i(5, 2), Vector2i(8, 2)],
		[Vector2i(12, 1), Vector2i(13, 1), Vector2i(13, 3), Vector2i(15, 3)],
		[Vector2i(12, 7), Vector2i(13, 7), Vector2i(13, 5), Vector2i(15, 5)],
		[Vector2i(19, 4), Vector2i(20, 4)]]},

	"t3_half_adder": {"parts": [["xor", Vector2i(10, 0)], ["and", Vector2i(10, 8)]], "wires": [
		[Vector2i(0, 0), Vector2i(10, 0)],
		[Vector2i(4, 0), Vector2i(4, 8), Vector2i(10, 8)],
		[Vector2i(0, 10), Vector2i(10, 10)],
		[Vector2i(6, 10), Vector2i(6, 2), Vector2i(10, 2)],
		[Vector2i(14, 1), Vector2i(20, 1)],
		[Vector2i(14, 9), Vector2i(20, 9)]]},
	# Y = AB + C(A+B). One crossing at (3,5).
	"t3_majority_vote": {"parts": [["and", Vector2i(5, 0)], ["or", Vector2i(5, 5)], ["and", Vector2i(11, 7)], ["or", Vector2i(17, 3)]], "wires": [
		[Vector2i(0, 0), Vector2i(5, 0)],
		[Vector2i(2, 0), Vector2i(2, 5), Vector2i(5, 5)],
		[Vector2i(0, 6), Vector2i(3, 6), Vector2i(3, 7), Vector2i(5, 7)],
		[Vector2i(3, 6), Vector2i(3, 2), Vector2i(5, 2)],
		[Vector2i(0, 12), Vector2i(10, 12), Vector2i(10, 9), Vector2i(11, 9)],
		[Vector2i(9, 6), Vector2i(10, 6), Vector2i(10, 7), Vector2i(11, 7)],
		[Vector2i(9, 1), Vector2i(16, 1), Vector2i(16, 3), Vector2i(17, 3)],
		[Vector2i(15, 8), Vector2i(16, 8), Vector2i(16, 5), Vector2i(17, 5)],
		[Vector2i(21, 4), Vector2i(23, 4)]]},
	# Y = A.~S + B.S, no crossings.
	"t3_channel_select": {"parts": [["not", Vector2i(5, 3)], ["and", Vector2i(11, 0)], ["and", Vector2i(11, 8)], ["or", Vector2i(17, 4)]], "wires": [
		[Vector2i(0, 0), Vector2i(11, 0)],
		[Vector2i(0, 5), Vector2i(3, 5), Vector2i(3, 3), Vector2i(5, 3)],
		[Vector2i(3, 5), Vector2i(3, 8), Vector2i(11, 8)],
		[Vector2i(8, 3), Vector2i(9, 3), Vector2i(9, 2), Vector2i(11, 2)],
		[Vector2i(0, 10), Vector2i(11, 10)],
		[Vector2i(15, 1), Vector2i(16, 1), Vector2i(16, 4), Vector2i(17, 4)],
		[Vector2i(15, 9), Vector2i(16, 9), Vector2i(16, 6), Vector2i(17, 6)],
		[Vector2i(21, 5), Vector2i(23, 5)]]},
	"t3_parity_check": {"parts": [["xor", Vector2i(4, 0)], ["xor", Vector2i(10, 1)]], "wires": [
		[Vector2i(0, 0), Vector2i(4, 0)],
		[Vector2i(0, 4), Vector2i(2, 4), Vector2i(2, 2), Vector2i(4, 2)],
		[Vector2i(8, 1), Vector2i(10, 1)],
		[Vector2i(0, 8), Vector2i(9, 8), Vector2i(9, 3), Vector2i(10, 3)],
		[Vector2i(14, 2), Vector2i(16, 2)]]},
	# D = A xor B, Bo = ~A.B. One crossing at (9,8).
	"t3_boss_subtractor": {"parts": [["xor", Vector2i(10, 0)], ["not", Vector2i(5, 8)], ["and", Vector2i(10, 8)]], "wires": [
		[Vector2i(0, 0), Vector2i(10, 0)],
		[Vector2i(3, 0), Vector2i(3, 8), Vector2i(5, 8)],
		[Vector2i(8, 8), Vector2i(10, 8)],
		[Vector2i(0, 10), Vector2i(10, 10)],
		[Vector2i(9, 10), Vector2i(9, 2), Vector2i(10, 2)],
		[Vector2i(14, 1), Vector2i(20, 1)],
		[Vector2i(14, 9), Vector2i(20, 9)]]},
}


static func has_build(job_id: String) -> bool:
	return BUILDS.has(job_id)


## Places the reference parts and wires into `editor` (which has the job loaded),
## through the same editing calls the player uses.
static func build_into(editor: SchematicEditor, job_id: String) -> void:
	var b: Dictionary = BUILDS[job_id]
	for p: Array in b["parts"]:
		editor.place_part(PartLibrary.get_def(p[0]), p[1])
	for w: Array in b["wires"]:
		editor.add_wire(w)


## Extra parts parked far from the circuit (unconnected), for padding tests.
static func pad(editor: SchematicEditor, part_id: String, count: int) -> void:
	for i in count:
		editor.place_part(PartLibrary.get_def(part_id), Vector2i(40 + 6 * i, 30))
