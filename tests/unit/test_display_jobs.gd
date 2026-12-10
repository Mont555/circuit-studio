extends GutTest

## Display jobs (Digital): a 7-segment display or a bar graph is the job's output,
## one truth-table output per pin. Unwired segments are dark; +5V ties one on.

var balance: BalanceDef


func before_all() -> void:
	balance = load("res://data/balance.tres") as BalanceDef


## Bar graph "level": A B as a number 0-3 lights that many bars (bar 4 never).
func _bar_job(style: String = "level") -> JobDef:
	var job := JobDef.new()
	job.id = "bar_test"
	job.spec_type = "truth_table"
	var rows: Array = []
	for v in 4:
		var row: Array = [v >> 1, v & 1]
		for k in range(1, 5):
			var lit := v >= k if style == "level" else v + 1 >= k
			row.append(1 if lit else 0)
		rows.append(row)
	job.spec = {"inputs": ["A", "B"], "outputs": ["1", "2", "3", "4"], "rows": rows,
		"display": {"part": "bar_graph", "show": []}}
	job.fixed_parts = [
		{"part": "input", "pos": Vector2i(0, 0), "label": "A"},
		{"part": "input", "pos": Vector2i(0, 30), "label": "B"},
		{"part": "bar_graph", "pos": Vector2i(30, 0), "label": ""},
	]
	return job


## The minimal level build: bar 1 = A OR B, bar 2 = A, bar 3 = A AND B; bar 4 unwired.
## Bar graph pins, bar 1 on top: bar 1 (30,0), 2 (30,2), 3 (30,4), 4 (30,6).
func _wire_level(sch: Schematic) -> void:
	sch.add_part_by_id("and", Vector2i(10, 10))  # ins (10,10) (10,12), out (14,11)
	sch.add_part_by_id("or", Vector2i(10, 20))   # ins (10,20) (10,22), out (14,21)
	sch.add_wire([Vector2i(0, 0), Vector2i(2, 0), Vector2i(2, 20), Vector2i(10, 20)])
	sch.add_wire([Vector2i(2, 10), Vector2i(10, 10)])
	sch.add_wire([Vector2i(2, 2), Vector2i(30, 2)])
	sch.add_wire([Vector2i(0, 30), Vector2i(6, 30), Vector2i(6, 12), Vector2i(10, 12)])
	sch.add_wire([Vector2i(6, 22), Vector2i(10, 22)])
	sch.add_wire([Vector2i(14, 11), Vector2i(20, 11), Vector2i(20, 4), Vector2i(30, 4)])
	sch.add_wire([Vector2i(14, 21), Vector2i(24, 21), Vector2i(24, 0), Vector2i(30, 0)])


func test_bar_graph_level_passes_with_an_unwired_bar() -> void:
	var job := _bar_job()
	var sch := job.create_schematic()
	_wire_level(sch)
	var res := SpecChecker.check_job(job, Netlist.build(sch))
	assert_true(res.passed, res.message)
	assert_eq(res.accuracy, 1.0)


func test_unwired_display_reads_dark_not_unknown() -> void:
	var job := _bar_job()
	var res := SpecChecker.check_job(job, Netlist.build(job.create_schematic()))
	assert_false(res.passed)
	for row: Dictionary in res.rows:
		assert_eq(row["actual"], [0, 0, 0, 0], "every bar dark")
	# Row 0 wants every bar dark: right even with nothing wired.
	assert_true(res.rows[0]["ok"])


func test_plus_5v_ties_a_bar_on() -> void:
	# level_plus: bar 1 always lit, then the level shifted up a bar.
	var job := _bar_job("level_plus")
	var sch := job.create_schematic()
	# Bars 2..4 = A OR B, A, A AND B: the level build moved up one pin.
	sch.add_part_by_id("and", Vector2i(10, 10))
	sch.add_part_by_id("or", Vector2i(10, 20))
	sch.add_wire([Vector2i(0, 0), Vector2i(2, 0), Vector2i(2, 20), Vector2i(10, 20)])
	sch.add_wire([Vector2i(2, 10), Vector2i(10, 10)])
	sch.add_wire([Vector2i(2, 4), Vector2i(30, 4)])
	sch.add_wire([Vector2i(0, 30), Vector2i(6, 30), Vector2i(6, 12), Vector2i(10, 12)])
	sch.add_wire([Vector2i(6, 22), Vector2i(10, 22)])
	sch.add_wire([Vector2i(14, 11), Vector2i(18, 11), Vector2i(18, 6), Vector2i(30, 6)])
	sch.add_wire([Vector2i(14, 21), Vector2i(24, 21), Vector2i(24, 2), Vector2i(30, 2)])
	var without := SpecChecker.check_job(job, Netlist.build(sch))
	assert_false(without.passed, "bar 1 dark without the rail")
	sch.add_part_by_id("rail_5v", Vector2i(28, -2))
	sch.add_wire([Vector2i(28, -2), Vector2i(28, 0), Vector2i(30, 0)])
	var res := SpecChecker.check_job(job, Netlist.build(sch))
	assert_true(res.passed, res.message)


func test_display_pins_never_block_a_test() -> void:
	var editor := SchematicEditor.new(_bar_job())
	assert_false(editor.can_test(), "the inputs still need wiring")
	_wire_level(editor.schematic)
	editor._refresh()
	assert_true(editor.can_test(), "bar 4 is unwired, and that's fine")
	var loose: Array = editor.loose_pins()["fixed"]
	assert_eq(loose.size(), 0)


func test_display_jobs_use_their_own_difficulty_scale() -> void:
	var job := _bar_job()
	job.reference_parts = PackedStringArray(["and", "or"])
	job.par_parts = 2
	# Four outputs would add 3 effort on the plain logic scale; a display adds none.
	assert_eq(job.effort(balance), 2)
	assert_eq(job.get_difficulty(balance), JobDef.level_of(2, balance.display_difficulty_steps))


# --- Generated display jobs -------------------------------------------------------

## Digital's generator dealing only display jobs.
func _gen(seed: int) -> TimingJobGenerator:
	var b := balance.duplicate() as BalanceDef
	b.display_share = PackedFloat32Array([1.0, 1.0, 1.0])
	b.sequence_share = PackedFloat32Array([0.0])  # sequence jobs are rolled first
	b.chip_share = PackedFloat32Array([0.0])  # chip jobs before those
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var gen := TimingJobGenerator.new(b, rng)
	gen.timed_mode = "digital"
	return gen


## Rows as truth-table functions, one per display pin.
func _funcs(job: JobDef) -> Array[int]:
	var n: int = (job.spec["inputs"] as Array).size()
	var out: Array[int] = []
	for k in (job.spec["outputs"] as Array).size():
		var f := 0
		var rows: Array = job.spec["rows"]
		for r in rows.size():
			if int(rows[r][n + k]) == 1:
				f |= 1 << r
		out.append(f)
	return out


func test_generated_display_jobs_fit_their_tier() -> void:
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(300 + tier)
		for i in 24:
			var boss := i % 4 == 0
			var job := gen.generate(tier, boss)
			assert_not_null(job)
			if job == null:
				continue
			assert_true(job.spec.has("display"), "%s is a display job" % job.id)
			var w := balance.difficulty_window(tier, boss)
			# generate() may widen the window a level when nothing fits.
			assert_between(job.get_difficulty(balance), w[0] - 1, w[1] + 1, "%s level" % job.id)
			assert_lte(job.par_parts, balance.hand_size, "%s fits a hand" % job.id)
			# The reference is minimal: each distinct pattern's minimal gates.
			var n: int = (job.spec["inputs"] as Array).size()
			var t := JobGenerator._sizes(n, JobGenerator.all_gates())
			var full := (1 << (1 << n)) - 1
			var seen: Dictionary = {}
			var total := 0
			for f: int in _funcs(job):
				if f != 0 and f != full and not seen.has(f):
					seen[f] = true
					total += (t["size"] as PackedInt32Array)[f]
			assert_eq(total, job.reference_parts.size(), "%s reference is minimal" % job.id)
			assert_eq(job.par_parts, total)
			if boss:
				assert_lte(job.par_parts, job.get_part_limit(balance), "boss fits Penny Pincher")


func test_digits_light_the_right_segments() -> void:
	var gen := _gen(11)
	var found := 0
	for i in 40:
		var job := gen.generate(2, false)
		if job == null or str((job.spec["display"] as Dictionary)["part"]) != "seven_seg":
			continue
		found += 1
		var show: Array = (job.spec["display"] as Dictionary)["show"]
		var rows: Array = job.spec["rows"]
		assert_eq(show.size(), rows.size())
		for r in rows.size():
			var segs: String = JobGenerator.DIGIT_SEGMENTS[int(show[r])]
			for k in 7:
				var want := 1 if segs.contains(JobGenerator.SEGMENT_NAMES[k]) else 0
				assert_eq(int(rows[r][2 + k]), want, "%s row %d segment %s" % [job.id, r, JobGenerator.SEGMENT_NAMES[k]])
	assert_gt(found, 0, "some 7-segment jobs dealt")


## Worst case for scoring: the minimal build, wires crossing, first test.
func test_minimal_display_build_reaches_target_first_try() -> void:
	for tier in range(1, balance.win_tier + 1):
		var gen := _gen(400 + tier)
		for i in 24:
			var job := gen.generate(tier, i % 4 == 0)
			var ctx := ScoreContext.new()
			ctx.job = job
			ctx.passed = true
			ctx.accuracy = 1.0
			ctx.test_number = 1
			ctx.crossings = 1
			var parts: Array[PlacedPart] = []
			for id: String in job.reference_parts:
				parts.append(PlacedPart.new(PartLibrary.get_def(id)))
			ctx.set_parts(parts)
			ctx = Scorer.tally(ctx, [], balance)
			assert_gte(ctx.score, job.get_target_score(balance),
				"%s (%s): %d vs target %d" % [job.id, ",".join(job.reference_parts), ctx.score, job.get_target_score(balance)])
