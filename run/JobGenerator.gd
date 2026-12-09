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
## Part types the player owns (RunState sets it from the deck): logic jobs are rated and
## solved with these gates only; analog families needing a missing part are skipped.
## Empty = every gate.
# TODO(design): rates by gate types, not copies (a job may want 2 NORs with 1 owned).
var owned_parts: Array[String] = []


func _init(p_balance: BalanceDef, p_rng: RandomNumberGenerator, p_flavor: JobFlavorDef = null) -> void:
	balance = p_balance
	rng = p_rng
	flavor = p_flavor if p_flavor != null else load("res://data/job_flavor.tres") as JobFlavorDef


func reset() -> void:
	_count = 0
	_used.clear()


## A new job for `tier`. Boss jobs get the Penny Pincher modifier and a fixed size.
## Avoids truth tables already used this run; if a tier's pool is used up (small
## tiers can run dry on long runs), repeats are allowed rather than failing.
func generate(tier: int, boss: bool) -> JobDef:
	for allow_repeat: bool in [false, true]:
		for attempt in 40:
			var job := _try(tier, boss, allow_repeat)
			if job != null:
				return job
	# A deck too narrow for this tier's sizes: fall back to every gate.
	if not owned_parts.is_empty():
		var owned := owned_parts
		owned_parts = []
		var fallback := generate(tier, boss)
		owned_parts = owned
		return fallback
	push_error("JobGenerator: no job found for tier %d" % tier)
	return null


func _try(tier: int, boss: bool, allow_repeat: bool = false) -> JobDef:
	var n := rng.randi_range(balance.gen_value(balance.gen_inputs_min, tier), balance.gen_value(balance.gen_inputs_max, tier))
	var gates := available_gates()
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
	_used[key] = true
	return _make_job(tier, boss, n, funcs, table, banned)


## Every logic gate part id, sorted.
static func all_gates() -> Array[String]:
	var out: Array[String] = []
	for d: PartDef in PartLibrary.all_defs():
		if d.category == "logic":
			out.append(d.id)
	out.sort()
	return out


## Gates a job is rated with: the owned ones if `owned_parts` is set, else all.
func available_gates() -> Array[String]:
	var out: Array[String] = []
	for id: String in all_gates():
		if owned_parts.is_empty() or owned_parts.has(id):
			out.append(id)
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
	var job := _new_job(tier, boss, flavor.templates)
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


## A blank job with id, tier, boss modifier, title and client text from the flavor
## lists (shared with AnalogJobGenerator).
func _new_job(tier: int, boss: bool, templates: PackedStringArray) -> JobDef:
	_count += 1
	var job := JobDef.new()
	job.id = "gen_t%d_%d" % [tier, _count]
	job.tier = tier
	job.is_boss = boss
	if boss:
		job.modifier = "penny_pincher"
	var device := flavor.devices[rng.randi_range(0, flavor.devices.size() - 1)]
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
		"not":
			return full & ~a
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
	var binary := gates.filter(func(g: String) -> bool: return g != "not")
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
