extends GutTest
## JobDef.get_difficulty: levels 1-5 from the minimal build's effort.

var bal: BalanceDef = load("res://data/balance.tres")


func _job(parts: Array, signal_: bool = false) -> JobDef:
	var j := JobDef.new()
	j.spec_type = "analog"
	j.reference_parts = PackedStringArray(parts)
	if signal_:
		j.spec = {"signal": {"label": "SIG", "levels": [1.0, 2.0]}}
	return j


func test_levels_rise_with_effort() -> void:
	assert_eq(_job(["resistor"]).get_difficulty(bal), 1)
	assert_eq(_job(["resistor", "resistor", "resistor", "resistor"]).get_difficulty(bal), 1, "analog scale")
	assert_eq(_job(["resistor", "resistor", "resistor", "resistor", "resistor"]).get_difficulty(bal), 2)
	# Same effort on the logic scale rates higher.
	var logic := _job(["and", "and", "and"])
	logic.spec_type = "truth_table"
	logic.spec = {"inputs": ["A", "B"], "outputs": ["Y"]}
	assert_eq(logic.get_difficulty(bal), 2)
	# Heavy parts count double, a signal adds one.
	assert_eq(_job(["npn"], true).effort(bal), 3)
	assert_eq(_job(["opamp", "npn", "resistor", "resistor", "resistor"], true).get_difficulty(bal), 5)


func test_level_is_always_in_range() -> void:
	assert_eq(_job([]).get_difficulty(bal), 1)
	var huge: Array = []
	huge.resize(30)
	huge.fill("opamp")
	assert_eq(_job(huge).get_difficulty(bal), 5)


func test_logic_counts_extra_inputs_and_outputs() -> void:
	var j := JobDef.new()
	j.spec_type = "truth_table"
	j.reference_parts = PackedStringArray(["and"])
	j.spec = {"inputs": ["A", "B"], "outputs": ["Y"]}
	var base := j.effort(bal)
	j.spec = {"inputs": ["A", "B", "C"], "outputs": ["Y", "Z"]}
	assert_eq(j.effort(bal), base + 2)


func test_later_tiers_are_harder_on_average() -> void:
	for mode: String in RunState.MODES:
		var avg: Array[float] = []
		for tier in range(1, 4):
			var rng := RandomNumberGenerator.new()
			rng.seed = 40 + tier
			var gen: JobGenerator = JobGenerator.new(bal, rng) if mode == "digital" else RunState.new_generator(mode, bal, rng)
			var sum := 0
			for i in 40:
				sum += gen.generate(tier, false).get_difficulty(bal)
			avg.append(sum / 40.0)
		assert_lt(avg[0], avg[1], "%s tier 1 < tier 2: %s" % [mode, avg])
		assert_lt(avg[1], avg[2], "%s tier 2 < tier 3: %s" % [mode, avg])


func test_harder_jobs_pay_more() -> void:
	var easy := _job(["resistor"])
	var expert := _job(["opamp", "npn", "resistor", "resistor", "resistor"], true)
	easy.tier = 2
	expert.tier = 2
	var base := bal.payout_for_tier(2)
	assert_eq(easy.get_payout(bal), base + bal.difficulty_bonus(1))
	assert_eq(expert.get_payout(bal), base + bal.difficulty_bonus(5))
	assert_gt(expert.get_payout(bal), easy.get_payout(bal))
	for level in range(2, 6):
		assert_gte(bal.difficulty_bonus(level), bal.difficulty_bonus(level - 1), "bonus never drops with level")


func test_boss_doubles_the_bonus_and_breakdown_shows_it() -> void:
	var job := _job(["opamp", "npn", "resistor", "resistor", "resistor"], true)
	job.tier = 3
	job.is_boss = true
	var bonus := job.get_difficulty_bonus(bal)
	assert_eq(bonus, int(bal.difficulty_bonus(5) * bal.boss_payout_multiplier))
	var lines := JobEconomy.payout_breakdown(job, bal, 0, 0, 0)
	var by_id := {}
	for l: Dictionary in lines:
		by_id[l["id"]] = l["amount"]
	assert_eq(by_id.get("difficulty", 0), bonus)
	assert_eq(by_id["payout"] + by_id["difficulty"], job.get_payout(bal))


func test_hand_set_payout_has_no_bonus() -> void:
	var job := _job(["opamp", "npn", "resistor", "resistor", "resistor"], true)
	job.payout = 7
	assert_eq(job.get_payout(bal), 7)
	assert_eq(job.get_difficulty_bonus(bal), 0)
