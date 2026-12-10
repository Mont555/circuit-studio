class_name JobGenerator
extends RefCounted
## Makes random truth-table jobs of a fixed difficulty (GDD: jobs differ every run).
##
## Difficulty = the fewest gates a job's truth table needs with the gates the job
## allows. For 2-3 inputs every function is small enough to search exhaustively:
## `_sizes()` finds the minimum gate-tree size of every truth table, then a job
## picks a random function whose minimum lies in the tier's range (balance.tres).
## So every job of a tier costs about the same work, and the generator always knows
## a minimal solution (`reference_parts`), which the balance test scores.
## Headless; all randomness comes from the rng passed in (the run's seeded rng).

## Gate trees above this size are not searched.
const MAX_GATES := 4
const INF := 99
const OUTPUT_NAMES: Array[String] = ["Y", "Z"]
const INPUT_NAMES: Array[String] = ["A", "B", "C"]
## Canvas layout of the job terminals (grid cells).
const OUTPUT_X := 22
const INPUT_GAP := 6

## "n|gate,gate,..." -> {"size": PackedInt32Array, "how": Array}
static var _cache: Dictionary = {}

var balance: BalanceDef
var flavor: JobFlavorDef
var rng: RandomNumberGenerator
var _count := 0
## Truth tables already used this run (so jobs don't repeat).
var _used: Dictionary = {}
## [min, max] difficulty level generate() is dealing at; empty = any.
var _level_window: Array = []


func _init(p_balance: BalanceDef, p_rng: RandomNumberGenerator, p_flavor: JobFlavorDef = null) -> void:
	balance = p_balance
	rng = p_rng
	flavor = p_flavor if p_flavor != null else load("res://data/job_flavor.tres") as JobFlavorDef


func reset() -> void:
	_count = 0
	_used.clear()


## A new job for `tier`, at a difficulty level in the tier's window
## (balance.difficulty_window; user decision: tier 1 easy, harder each tier after).
## If no job fits, the window widens a level at a time rather than failing. Boss jobs
## get the Penny Pincher modifier; one whose minimal build is over the usual Penny
## Pincher limit gets that build's size as its limit instead.
func generate(tier: int, boss: bool) -> JobDef:
	var w := balance.difficulty_window(tier, boss)
	var job: JobDef = null
	for widen in [0, 1, 4]:
		_level_window = [w[0] - widen, w[1] + widen]
		job = _generate_any(tier, boss)
		if job != null:
			break
	_level_window = []
	if job == null:
		push_error("%s: no job found for tier %d" % [get_script().get_global_name(), tier])
		return null
	if boss and job.part_limit < 0 and job.par_parts > balance.penny_pincher_max_parts:
		job.part_limit = job.par_parts
	return job


## True if `job` is in the difficulty window generate() is dealing at.
func _in_window(job: JobDef) -> bool:
	if _level_window.is_empty():
		return true
	var d := job.get_difficulty(balance)
	return d >= _level_window[0] and d <= _level_window[1]


## A job of any difficulty generate() accepts, or null. Avoids truth tables already
## used this run; if a tier's pool is used up (small tiers can run dry on long
## runs), repeats are allowed rather than failing.
func _generate_any(tier: int, boss: bool) -> JobDef:
	return _generate_truth_table(tier, boss)


## A truth-table job (subclasses that deal other jobs too call this directly).
func _generate_truth_table(tier: int, boss: bool) -> JobDef:
	for allow_repeat: bool in [false, true]:
		for attempt in 80:
			var job := _try(tier, boss, allow_repeat)
			if job != null:
				return job
	return null


func _try(tier: int, boss: bool, allow_repeat: bool = false) -> JobDef:
	var n := rng.randi_range(balance.gen_value(balance.gen_inputs_min, tier), balance.gen_value(balance.gen_inputs_max, tier))
	var gates := all_gates()
	var banned: Array[String] = []
	if not boss and gates.size() > 2 and rng.randf() < balance.gen_chance(balance.gen_ban_chance, tier):
		banned.append(gates[rng.randi_range(0, gates.size() - 1)])
		gates.erase(banned[0])
	var table := _sizes(n, gates)
	var size: PackedInt32Array = table["size"]
	var g := balance.gen_value(balance.gen_boss_gates, tier) if boss else rng.randi_range(
		balance.gen_value(balance.gen_gates_min, tier), balance.gen_value(balance.gen_gates_max, tier))
	var two := not boss and g >= 2 and rng.randf() < balance.gen_chance(balance.gen_two_output_chance, tier)

	var funcs: Array[int] = []
	if two:
		var first := rng.randi_range(1, g - 1)
		for want: int in [first, g - first]:
			var f := _pick(n, size, want, funcs)
			if f < 0:
				return null
			funcs.append(f)
	else:
		var f := _pick(n, size, g, funcs)
		if f < 0:
			return null
		funcs.append(f)
	var key := "%d|%s" % [n, ",".join(funcs.map(func(f: int) -> String: return str(f)))]
	if _used.has(key) and not allow_repeat:
		return null
	var job := _make_job(tier, boss, n, funcs, table, banned)
	if not _in_window(job):
		return null
	_used[key] = true
	return job


## Every logic gate part id, sorted.
static func all_gates() -> Array[String]:
	var out: Array[String] = []
	for d: PartDef in PartLibrary.all_defs():
		if d.category == "logic":
			out.append(d.id)
	out.sort()
	return out



## A random function (bitmask over the truth table rows) with minimum size `want`
## that uses every input, isn't constant, and isn't in `avoid`. -1 if none.
func _pick(n: int, size: PackedInt32Array, want: int, avoid: Array[int]) -> int:
	var options: Array[int] = []
	for f in size.size():
		if size[f] == want and not avoid.has(f) and uses_all_inputs(f, n):
			options.append(f)
	if options.is_empty():
		return -1
	return options[rng.randi_range(0, options.size() - 1)]


func _make_job(tier: int, boss: bool, n: int, funcs: Array[int], table: Dictionary, banned: Array[String]) -> JobDef:
	var job := _new_job(tier, boss, flavor.templates, "truth_table")
	job.banned_parts = PackedStringArray(banned)

	# Terminals: inputs down the left edge, outputs on the right.
	var ins: Array = []
	var outs: Array = []
	var fixed: Array[Dictionary] = []
	for i in n:
		ins.append(INPUT_NAMES[i])
		fixed.append({"part": "input", "pos": Vector2i(0, i * INPUT_GAP), "label": INPUT_NAMES[i]})
	var bottom := (n - 1) * INPUT_GAP
	for k in funcs.size():
		outs.append(OUTPUT_NAMES[k])
		var y := bottom / 2 if funcs.size() == 1 else (1 if k == 0 else bottom - 1)
		fixed.append({"part": "output", "pos": Vector2i(OUTPUT_X, y), "label": OUTPUT_NAMES[k]})
	job.fixed_parts = fixed

	var rows: Array = []
	for r in 1 << n:
		var row: Array = []
		for i in n:
			row.append(input_bit(r, i, n))
		for f: int in funcs:
			row.append((f >> r) & 1)
		rows.append(row)
	job.spec = {"inputs": ins, "outputs": outs, "rows": rows}

	var parts: Array[String] = []
	var size: PackedInt32Array = table["size"]
	var total := 0
	for f: int in funcs:
		_collect(f, table, parts)
		total += size[f]
	job.reference_parts = PackedStringArray(parts)
	job.par_parts = total + balance.gen_par_slack
	return job


# --- Display jobs ------------------------------------------------------------------
# The inputs pick what a 7-segment display or a bar graph shows; each display pin is
# one output of the truth table. A segment that is never lit stays unwired (dark),
# one that is always lit is tied to the +5V rail (free); segments with the same
# pattern share one gate. So the minimal build = the sum of the minimal gates of
# each distinct pattern that is neither always off nor always on.

## Lit segments per digit (6 with its top bar, 7 without f, 9 with its tail).
const DIGIT_SEGMENTS := {0: "abcdef", 1: "bc", 2: "abdeg", 3: "abcdg", 4: "bcfg",
	5: "acdfg", 6: "acdefg", 7: "abc", 8: "abcdefg", 9: "abcdfg"}
const SEGMENT_NAMES: Array[String] = ["a", "b", "c", "d", "e", "f", "g"]
const BAR_NAMES: Array[String] = ["1", "2", "3", "4"]
## Bar graph styles: level = as many bars as the input's value (0-3); level_plus =
## value + 1 bars; dot = only bar number `value` (none at 0); dot_plus = bar value + 1.
const BAR_STYLES: Array[String] = ["level", "level_plus", "dot", "dot_plus"]
const DISPLAY_FAMILIES: Array[String] = ["digits", "bars"]


## A display job (balance.display_families) in the difficulty window, or null.
func _generate_display(tier: int, boss: bool) -> JobDef:
	var families: Array[String] = []
	if not balance.display_families.is_empty():
		for f: String in balance.display_families[clampi(tier - 1, 0, balance.display_families.size() - 1)].split(","):
			families.append(f.strip_edges())
	if families.is_empty():
		return null
	for allow_repeat: bool in [false, true]:
		for attempt in 120:
			var job := _try_display(families[rng.randi_range(0, families.size() - 1)], tier, boss, allow_repeat)
			if job != null:
				return job
	return null


func _try_display(family: String, tier: int, boss: bool, allow_repeat: bool) -> JobDef:
	var n := balance.gen_value(balance.display_boss_inputs if boss else balance.display_inputs, tier)
	n = clampi(n, 2, 3) if n > 0 else 2
	var rows := 1 << n
	var part := "seven_seg"
	var pins: Array[String] = SEGMENT_NAMES
	var show: Array = []
	var lit: Array[String] = []  # per row: the pin names lit
	if family == "digits":
		var pool: Array = DIGIT_SEGMENTS.keys()
		for r in rows:
			var d: int = pool.pop_at(rng.randi_range(0, pool.size() - 1))
			show.append(str(d))
			lit.append(DIGIT_SEGMENTS[d])
	elif family == "bars":
		if n != 2:
			return null  # four bars show values 0-3 (TODO(design): a longer bar graph)
		part = "bar_graph"
		pins = BAR_NAMES
		var style := BAR_STYLES[rng.randi_range(0, BAR_STYLES.size() - 1)]
		show.append(style)
		for v in rows:
			var on := ""
			for k in range(1, pins.size() + 1):
				var want := false
				match style:
					"level": want = v >= k
					"level_plus": want = v + 1 >= k
					"dot": want = v == k
					"dot_plus": want = v + 1 == k
				if want:
					on += str(k)
			lit.append(on)
	else:
		return null
	var key := "%s|%d|%s" % [family, n, ",".join(show)]
	if _used.has(key) and not allow_repeat:
		return null

	# One truth-table function (bitmask over rows) per display pin.
	var funcs: Array[int] = []
	for p: String in pins:
		var f := 0
		for r in rows:
			if (lit[r] as String).contains(p):
				f |= 1 << r
		funcs.append(f)
	var table := _sizes(n, all_gates())
	var size: PackedInt32Array = table["size"]
	var full := (1 << rows) - 1
	var parts: Array[String] = []
	var total := 0
	var seen: Dictionary = {}
	for f: int in funcs:
		if f == 0 or f == full or seen.has(f):
			continue
		seen[f] = true
		if size[f] >= INF:
			return null
		total += size[f]
		_collect(f, table, parts)
	# Something to build, and no bigger than a hand can hold.
	if total < 1 or total > balance.hand_size:
		return null

	var job := _new_job(tier, boss, flavor.templates, family)
	var fixed: Array[Dictionary] = []
	var ins: Array = []
	for i in n:
		ins.append(INPUT_NAMES[i])
		fixed.append({"part": "input", "pos": Vector2i(0, i * INPUT_GAP), "label": INPUT_NAMES[i]})
	# Display pins run down its left edge, rows 0..6: centre it on the inputs.
	fixed.append({"part": part, "pos": Vector2i(OUTPUT_X, (n - 1) * INPUT_GAP / 2 - 3), "label": ""})
	job.fixed_parts = fixed
	var spec_rows: Array = []
	for r in rows:
		var row: Array = []
		for i in n:
			row.append(input_bit(r, i, n))
		for f: int in funcs:
			row.append((f >> r) & 1)
		spec_rows.append(row)
	job.spec = {"inputs": ins, "outputs": Array(pins), "rows": spec_rows,
		"display": {"part": part, "show": show if family == "digits" else []}}
	job.reference_parts = PackedStringArray(parts)
	job.par_parts = total + balance.gen_par_slack
	if not _in_window(job):
		return null
	_used[key] = true
	return job


# --- Sequence jobs (clocked logic) ---------------------------------------------------
# A CLK terminal ticks once per row (SpecChecker._check_sequence: inputs set, outputs
# read, then CLK rises); flip-flops start low and the counter on Q0. Each family
# knows its minimal build, kept as a part list for Netlist.from_parts (net 0 = CLK,
# 1 = A, 2 = Y, 3 = Z, 4+ inside) in job meta "sequence_reference"; the generator
# checks the build against the spec before dealing the job.
# TODO(design): minimal builds are known per family, not searched; a cleverer build
# only scores more.

const SEQUENCE_FAMILIES: Array[String] = ["toggle", "delay", "steps", "toggle_enable", "edge",
	"count2", "shift2", "steps2", "pattern", "count_enable", "shift4"]
const CLOCK_LABEL := "CLK"
## Edge family variants: output from A now and P (A one tick ago).
const EDGE_KINDS: Array[String] = ["rising", "falling", "held", "changed"]
## Pattern family variants: output from P1, P2 (A one and two ticks ago), or with A.
const PATTERN_KINDS: Array[String] = ["both", "first", "either", "three"]


## A sequence job (balance.sequence_families) in the difficulty window, or null.
func _generate_sequence(tier: int, boss: bool) -> JobDef:
	var families: Array[String] = []
	if not balance.sequence_families.is_empty():
		for f: String in balance.sequence_families[clampi(tier - 1, 0, balance.sequence_families.size() - 1)].split(","):
			families.append(f.strip_edges())
	if families.is_empty():
		return null
	for allow_repeat: bool in [false, true]:
		for attempt in 150:
			var job := _try_sequence(families[rng.randi_range(0, families.size() - 1)], tier, boss, allow_repeat)
			if job != null:
				return job
	return null


## A random 0/1 input sequence of `n` ticks.
func _random_bits(n: int) -> Array[int]:
	var out: Array[int] = []
	for i in n:
		out.append(rng.randi_range(0, 1))
	return out


## A's value `back` ticks before tick r (0 before the first).
static func _past(a: Array[int], r: int, back: int) -> int:
	return a[r - back] if r - back >= 0 else 0


func _try_sequence(family: String, tier: int, boss: bool, allow_repeat: bool) -> JobDef:
	var n := balance.gen_value(balance.sequence_rows, tier)
	var a := _random_bits(n)
	var uses_a := true
	var outs: Array = []  # per output: Array[int] per tick
	var parts: Array = []  # [part id, label, nets...] beyond the terminals
	var variant := ""
	match family:
		"toggle":
			uses_a = false
			var inv := rng.randi_range(0, 1) == 1
			variant = str(inv)
			var y: Array[int] = []
			for r in n:
				y.append((r % 2) ^ int(inv))
			outs.append(y)
			parts.append(["dff", "", 2, 0, 4, 2] if inv else ["dff", "", 4, 0, 2, 4])
		"delay":
			var inv := rng.randi_range(0, 1) == 1
			variant = str(inv)
			var y: Array[int] = []
			for r in n:
				y.append(_past(a, r, 1) ^ int(inv))
			outs.append(y)
			parts.append(["dff", "", 1, 0, 4, 2] if inv else ["dff", "", 1, 0, 2, 4])
		"toggle_enable":
			var y: Array[int] = []
			var held := 0
			for r in n:
				y.append(held)
				held ^= a[r]
			outs.append(y)
			parts.append(["xor", "", 1, 2, 4])
			parts.append(["dff", "", 4, 0, 2, 5])
		"edge":
			variant = EDGE_KINDS[rng.randi_range(0, EDGE_KINDS.size() - 1)]
			var y: Array[int] = []
			for r in n:
				var now := a[r]
				var p := _past(a, r, 1)
				match variant:
					"rising":
						y.append(now & (1 - p))
					"falling":
						y.append((1 - now) & p)
					"held":
						y.append(now & p)
					_:
						y.append(now ^ p)
			outs.append(y)
			parts.append(["dff", "", 1, 0, 4, 5])  # Q = P (net 4), /Q = not P (net 5)
			match variant:
				"rising":
					parts.append(["and", "", 1, 5, 2])
				"falling":
					parts.append(["nor", "", 1, 5, 2])
				"held":
					parts.append(["and", "", 1, 4, 2])
				_:
					parts.append(["xor", "", 1, 4, 2])
		"count2":
			# A 2-bit count, up or down: Y the low bit, Z the high bit. Ripple: the
			# second flip-flop clocks on the first's /Q (up) or Q (down).
			uses_a = false
			var down := rng.randi_range(0, 1) == 1
			variant = str(down)
			var y: Array[int] = []
			var z: Array[int] = []
			for r in n:
				var c := (4 - r % 4) % 4 if down else r % 4
				y.append(c & 1)
				z.append((c >> 1) & 1)
			outs.append(y)
			outs.append(z)
			parts.append(["dff", "", 4, 0, 2, 4])
			parts.append(["dff", "", 5, 2 if down else 4, 3, 5])
		"shift2":
			var y: Array[int] = []
			var z: Array[int] = []
			for r in n:
				y.append(_past(a, r, 1))
				z.append(_past(a, r, 2))
			outs.append(y)
			outs.append(z)
			parts.append(["dff", "", 1, 0, 2, 4])
			parts.append(["dff", "", 2, 0, 3, 5])
		"pattern":
			variant = PATTERN_KINDS[rng.randi_range(0, PATTERN_KINDS.size() - 1)]
			var y: Array[int] = []
			for r in n:
				var p1 := _past(a, r, 1)
				var p2 := _past(a, r, 2)
				match variant:
					"both":
						y.append(p1 & p2)
					"first":
						y.append(p1 & (1 - p2))
					"either":
						y.append(p1 | p2)
					_:
						y.append(a[r] & p1 & p2)
			outs.append(y)
			parts.append(["dff", "", 1, 0, 4, 5])  # P1 = 4, not P1 = 5
			parts.append(["dff", "", 4, 0, 6, 7])  # P2 = 6, not P2 = 7
			match variant:
				"both":
					parts.append(["and", "", 4, 6, 2])
				"first":
					parts.append(["and", "", 4, 7, 2])
				"either":
					parts.append(["or", "", 4, 6, 2])
				_:
					parts.append(["and", "", 4, 6, 8])
					parts.append(["and", "", 1, 8, 2])
		"count_enable":
			# A 2-bit counter that only counts on ticks with A high (synchronous).
			var y: Array[int] = []
			var z: Array[int] = []
			var c := 0
			for r in n:
				y.append(c & 1)
				z.append((c >> 1) & 1)
				c = (c + a[r]) % 4
			outs.append(y)
			outs.append(z)
			parts.append(["xor", "", 1, 2, 4])  # D0 = A xor Q0
			parts.append(["dff", "", 4, 0, 2, 5])
			parts.append(["and", "", 1, 2, 6])  # carry = A and Q0
			parts.append(["xor", "", 6, 3, 7])  # D1 = carry xor Q1
			parts.append(["dff", "", 7, 0, 3, 8])
		"shift4":
			# A long delay: Y is A from 3 or 4 ticks back (and Z, sometimes, another
			# tap): one shift register, where flip-flops would need a chain.
			var k := rng.randi_range(3, 4)
			var taps: Array[int] = [k]
			if rng.randf() < 0.5:
				var other: Array[int] = [1, 2, 3, 4]
				other.erase(k)
				taps.append(other[rng.randi_range(0, other.size() - 1)])
			variant = str(taps)
			var q_nets := [4, 5, 6, 7]
			for t in taps.size():
				var y: Array[int] = []
				for r in n:
					y.append(_past(a, r, taps[t]))
				outs.append(y)
				q_nets[taps[t] - 1] = 2 + t
			parts.append(["shiftreg", "", 1, 0, q_nets[0], q_nets[1], q_nets[2], q_nets[3]])
		"steps", "steps2":
			# The counter steps Q0..Q3; each output is on at some steps: one step is a
			# counter pin, two neighbours an OR, all but one a NOT.
			uses_a = false
			var sets: Array = []
			var count := 1 if family == "steps" else 2
			var options: Array = [[0], [1], [2], [3], [0, 1], [1, 2], [2, 3], [0, 3], [0, 1, 2], [0, 1, 3], [0, 2, 3], [1, 2, 3]]
			while sets.size() < count:
				var pick: Array = options[rng.randi_range(0, options.size() - 1)]
				if not sets.has(pick):
					sets.append(pick)
			variant = str(sets)
			var q_nets := [4, 5, 6, 7]
			var gates: Array = []
			for k in sets.size():
				var on: Array = sets[k]
				var out_net := 2 + k
				if on.size() == 1:
					q_nets[int(on[0])] = out_net
				elif on.size() == 2:
					gates.append(["or", "", -1 - int(on[0]), -1 - int(on[1]), out_net])
				else:
					var missing := 0
					for s in 4:
						if not on.has(s):
							missing = s
					gates.append(["not", "", -1 - missing, out_net])
			# Two outputs on the same single step can't share a pin: skip.
			var direct: Array = []
			for on: Array in sets:
				if on.size() == 1:
					if direct.has(on[0]):
						return null
					direct.append(on[0])
			parts.append(["counter", "", 0, q_nets[0], q_nets[1], q_nets[2], q_nets[3]])
			for g: Array in gates:
				for k in range(2, g.size() - 1):
					if int(g[k]) < 0:
						g[k] = q_nets[-1 - int(g[k])]
				parts.append(g)
			for on: Array in sets:
				var y: Array[int] = []
				for r in n:
					y.append(1 if on.has(r % 4) else 0)
				outs.append(y)
		_:
			return null

	# Clocked for real: the outputs can't be read off the inputs of the same tick.
	var seen: Dictionary = {}
	var stateful := false
	for r in n:
		var key_in := a[r] if uses_a else 0
		var got := []
		for o: Array in outs:
			got.append(o[r])
		if seen.has(key_in) and seen[key_in] != got:
			stateful = true
		seen[key_in] = got
	if not stateful:
		return null
	# A sequence that shows the behaviour: every output both on and off, and with A,
	# A both high and low.
	for o: Array in outs:
		if not o.has(0) or not o.has(1):
			return null
	if uses_a and (not a.has(0) or not a.has(1)):
		return null
	var key := "%s|%s|%s" % [family, variant, a if uses_a else n]
	if _used.has(key) and not allow_repeat:
		return null

	var ins: Array = ["A"] if uses_a else []
	var out_names: Array = OUTPUT_NAMES.slice(0, outs.size())
	var rows: Array = []
	for r in n:
		var row: Array = []
		if uses_a:
			row.append(a[r])
		for o: Array in outs:
			row.append(o[r])
		rows.append(row)
	var job := _new_job(tier, boss, flavor.templates, family)
	job.spec_type = "sequence"
	job.spec = {"inputs": ins, "clock": CLOCK_LABEL, "outputs": out_names, "rows": rows}
	var fixed: Array[Dictionary] = []
	var terminals: Array = [["input", CLOCK_LABEL, 0]]
	if uses_a:
		fixed.append({"part": "input", "pos": Vector2i(0, 0), "label": "A"})
		terminals.append(["input", "A", 1])
	fixed.append({"part": "input", "pos": Vector2i(0, INPUT_GAP if uses_a else 0), "label": CLOCK_LABEL})
	for k in out_names.size():
		fixed.append({"part": "output", "pos": Vector2i(OUTPUT_X, k * INPUT_GAP), "label": out_names[k]})
		terminals.append(["output", out_names[k], 2 + k])
	job.fixed_parts = fixed
	var ids: Array[String] = []
	for p: Array in parts:
		ids.append(str(p[0]))
	ids.sort()
	job.reference_parts = PackedStringArray(ids)
	job.par_parts = ids.size() + balance.gen_par_slack
	if ids.size() > balance.hand_size or not _in_window(job):
		return null
	var build: Array = terminals + parts
	job.set_meta("sequence_reference", build)
	var res := SpecChecker.check("sequence", job.spec, Netlist.from_parts(build))
	if not res.passed:
		push_error("JobGenerator: %s's own build fails: %s %s" % [family, res.message, job.spec])
		return null
	_used[key] = true
	return job


# --- Chip jobs (SR latch, multiplexer, shift register) -------------------------------
# Dealt as balance.chip_share of Digital's board, from balance.chip_families: latch
# (an SR latch: S sets, R resets, no clock), shift4 (a sequence family, above) and
# select (a multiplexer truth table). Each has a one-chip minimal build, checked
# against the spec before the job is dealt.

const CHIP_FAMILIES: Array[String] = ["latch", "shift4", "select"]


## A chip job (balance.chip_families) in the difficulty window, or null.
func _generate_chip(tier: int, boss: bool) -> JobDef:
	var families: Array[String] = []
	if not balance.chip_families.is_empty():
		for f: String in balance.chip_families[clampi(tier - 1, 0, balance.chip_families.size() - 1)].split(","):
			if f.strip_edges() != "":
				families.append(f.strip_edges())
	if families.is_empty():
		return null
	for allow_repeat: bool in [false, true]:
		for attempt in 120:
			var family := families[rng.randi_range(0, families.size() - 1)]
			var job: JobDef
			match family:
				"latch":
					job = _try_latch(tier, boss, allow_repeat)
				"select":
					job = _try_select(tier, boss, allow_repeat)
				_:
					job = _try_sequence(family, tier, boss, allow_repeat)
			if job != null:
				return job
	return null


## SR latch job: switches S and R step by step (no clock), Y lights once S is pressed
## and stays lit until R is (or the other way round: the latch's /Q).
func _try_latch(tier: int, boss: bool, allow_repeat: bool) -> JobDef:
	var n := balance.gen_value(balance.sequence_rows, tier)
	var inv := rng.randi_range(0, 1) == 1
	var rows: Array = []
	var held := 0
	var seen_idle: Dictionary = {}  # output seen while S = R = 0
	for r in n:
		var pick := rng.randi_range(0, 4)
		var sv := 1 if pick == 0 or pick == 1 else 0
		var rv := 1 if pick == 2 else 0
		if rv == 1:
			held = 0
		elif sv == 1:
			held = 1
		var y := held ^ int(inv)
		if sv == 0 and rv == 0:
			seen_idle[y] = true
		rows.append([sv, rv, y])
	# It must remember: with S and R both off, Y is seen both ways.
	if seen_idle.size() < 2:
		return null
	var key := "latch|%s|%s" % [inv, rows]
	if _used.has(key) and not allow_repeat:
		return null
	var job := _new_job(tier, boss, flavor.templates, "latch")
	job.spec_type = "sequence"
	job.spec = {"inputs": ["S", "R"], "clock": "", "outputs": ["Y"], "rows": rows}
	job.fixed_parts = [{"part": "input", "pos": Vector2i(0, 0), "label": "S"},
		{"part": "input", "pos": Vector2i(0, INPUT_GAP), "label": "R"},
		{"part": "output", "pos": Vector2i(OUTPUT_X, INPUT_GAP / 2), "label": "Y"}]
	job.reference_parts = PackedStringArray(["srlatch"])
	job.par_parts = 1 + balance.gen_par_slack
	if not _in_window(job):
		return null
	var build: Array = [["input", "S", 0], ["input", "R", 1], ["output", "Y", 2],
		["srlatch", "", 0, 1, 3 if inv else 2, 2 if inv else 3]]
	job.set_meta("sequence_reference", build)
	var res := SpecChecker.check("sequence", job.spec, Netlist.from_parts(build))
	if not res.passed:
		push_error("JobGenerator: latch's own build fails: %s %s" % [res.message, job.spec])
		return null
	_used[key] = true
	return job


## Selector job: a 3-input truth table where one input picks which of the other two
## reaches Y (maybe one of them, or Y, upside down). One multiplexer (and a NOT)
## does it; gates alone take more (only dealt if they do).
func _try_select(tier: int, boss: bool, allow_repeat: bool) -> JobDef:
	var n := 3
	var order: Array[int] = [0, 1, 2]
	for i in range(2, 0, -1):
		var j := rng.randi_range(0, i)
		var t := order[i]
		order[i] = order[j]
		order[j] = t
	var d0 := order[0]
	var d1 := order[1]
	var sel := order[2]
	# 0: plain, 1: D0 inverted, 2: D1 inverted, 3: Y inverted.
	var twist := rng.randi_range(0, 3)
	var f := 0
	for r in 1 << n:
		var a0 := input_bit(r, d0, n) ^ int(twist == 1)
		var a1 := input_bit(r, d1, n) ^ int(twist == 2)
		var y := (a1 if input_bit(r, sel, n) == 1 else a0) ^ int(twist == 3)
		f |= y << r
	var key := "select|%d" % f
	if _used.has(key) and not allow_repeat:
		return null
	var parts: Array[String] = ["mux"]
	# Nets: inputs A, B, C = 0, 1, 2; Y = 3; inside 4+.
	var mux_ins := [d0, d1, sel]
	var build: Array = []
	for i in n:
		build.append(["input", INPUT_NAMES[i], i])
	build.append(["output", "Y", 3])
	var mux_out := 3
	if twist == 1 or twist == 2:
		build.append(["not", "", mux_ins[twist - 1], 4])
		mux_ins[twist - 1] = 4
		parts.append("not")
	elif twist == 3:
		mux_out = 5
		build.append(["not", "", 5, 3])
		parts.append("not")
	build.append(["mux", "", mux_ins[0], mux_ins[1], mux_ins[2], mux_out])
	# Gates alone must take more parts, or the chip isn't the point.
	var size: PackedInt32Array = _sizes(n, all_gates())["size"]
	if size[f] <= parts.size():
		return null
	var job := _new_job(tier, boss, flavor.templates, "select")
	var fixed: Array[Dictionary] = []
	var rows: Array = []
	for i in n:
		fixed.append({"part": "input", "pos": Vector2i(0, i * INPUT_GAP), "label": INPUT_NAMES[i]})
	fixed.append({"part": "output", "pos": Vector2i(OUTPUT_X, (n - 1) * INPUT_GAP / 2), "label": "Y"})
	for r in 1 << n:
		rows.append([input_bit(r, 0, n), input_bit(r, 1, n), input_bit(r, 2, n), (f >> r) & 1])
	job.fixed_parts = fixed
	job.spec = {"inputs": ["A", "B", "C"], "outputs": ["Y"], "rows": rows}
	parts.sort()
	job.reference_parts = PackedStringArray(parts)
	job.par_parts = parts.size() + balance.gen_par_slack
	if not _in_window(job):
		return null
	var res := SpecChecker.check("truth_table", job.spec, Netlist.from_parts(build))
	if not res.passed:
		push_error("JobGenerator: select's own build fails: %s %s" % [res.message, job.spec])
		return null
	job.set_meta("chip_reference", build)
	_used[key] = true
	return job


## A blank job with id, tier, boss modifier, title and client text from the flavor
## lists (shared with AnalogJobGenerator): the family's own devices and templates
## (JobFlavorDef.families), else `templates` and the general devices.
func _new_job(tier: int, boss: bool, templates: PackedStringArray, family: String = "") -> JobDef:
	_count += 1
	var job := JobDef.new()
	job.id = "gen_t%d_%d" % [tier, _count]
	job.tier = tier
	job.is_boss = boss
	if boss:
		job.modifier = "penny_pincher"
	var devices := flavor.devices
	var own := flavor.for_family(family)
	if not own.is_empty():
		devices = own.get("devices", devices)
		templates = own.get("templates", templates)
	var device := devices[rng.randi_range(0, devices.size() - 1)]
	var client := flavor.clients[rng.randi_range(0, flavor.clients.size() - 1)]
	job.title = device.capitalize()
	var text := templates[rng.randi_range(0, templates.size() - 1)]
	# "The bakery" mid-sentence reads "the bakery".
	var mid := "the " + client.substr(4) if client.begins_with("The ") else client
	job.client_text = (client + text.substr(8) if text.begins_with("{client}") else text) \
		.replace("{client}", mid).replace("{device}", device)
	if boss and flavor.boss_line != "":
		job.client_text += " " + flavor.boss_line
	return job


## Value of input `i` (0 = A, the most significant) in truth-table row `r`.
static func input_bit(r: int, i: int, n: int) -> int:
	return (r >> (n - 1 - i)) & 1


static func input_func(i: int, n: int) -> int:
	var f := 0
	for r in 1 << n:
		if input_bit(r, i, n) == 1:
			f |= 1 << r
	return f


static func uses_all_inputs(f: int, n: int) -> bool:
	var rows := 1 << n
	if f == 0 or f == (1 << rows) - 1:
		return false
	for i in n:
		var flip := 1 << (n - 1 - i)
		var depends := false
		for r in rows:
			if ((f >> r) & 1) != ((f >> (r ^ flip)) & 1):
				depends = true
				break
		if not depends:
			return false
	return true


## Gate part ids of a minimal tree for `f` (with repeats), appended to `out`.
static func _collect(f: int, table: Dictionary, out: Array[String]) -> void:
	var how: Array = table["how"]
	var step: Array = how[f]
	if step.is_empty():
		return  # an input
	out.append(str(step[0]))
	_collect(int(step[1]), table, out)
	if step.size() > 2:
		_collect(int(step[2]), table, out)


static func apply(op: String, a: int, b: int, full: int) -> int:
	match op:
		"and":
			return a & b
		"or":
			return a | b
		"nand":
			return full & ~(a & b)
		"nor":
			return full & ~(a | b)
		"xor":
			return a ^ b
		"xnor":
			return full & ~(a ^ b)
		"not":
			return full & ~a
		"buffer":
			return a
	return 0


## Minimum gate-tree size of every n-input truth table using `gates`, with one
## minimal construction per function: how[f] = [] (input), [op, a] or [op, a, b].
static func _sizes(n: int, gates: Array[String]) -> Dictionary:
	var key := "%d|%s" % [n, ",".join(gates)]
	if _cache.has(key):
		return _cache[key]
	var rows := 1 << n
	var count := 1 << rows
	var full := count - 1
	var size := PackedInt32Array()
	size.resize(count)
	size.fill(INF)
	var how: Array = []
	how.resize(count)
	for i in n:
		var f := input_func(i, n)
		size[f] = 0
		how[f] = []
	# A buffer passes its input on: it never makes a build smaller, so it isn't searched.
	var binary := gates.filter(func(g: String) -> bool: return g != "not" and g != "buffer")
	var has_not := gates.has("not")
	# Grow by total size: everything of size s is built from strictly smaller parts.
	for s in range(1, MAX_GATES + 1):
		var found: Array[int] = []
		for f in count:
			if size[f] < s:
				found.append(f)
		for a: int in found:
			if has_not and size[a] == s - 1:
				_offer(size, how, apply("not", a, 0, full), s, ["not", a])
			for b: int in found:
				if b < a or size[a] + size[b] != s - 1:
					continue
				for op: String in binary:
					_offer(size, how, apply(op, a, b, full), s, [op, a, b])
	var table := {"size": size, "how": how}
	_cache[key] = table
	return table


static func _offer(size: PackedInt32Array, how: Array, f: int, s: int, step: Array) -> void:
	if s < size[f]:
		size[f] = s
		how[f] = step
