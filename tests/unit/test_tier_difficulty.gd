extends GutTest
## User decision: tier 1 deals easy jobs and every tier after is harder. Each mode's
## generator deals regular jobs and bosses inside the tier's difficulty window
## (balance.difficulty_window), from the mode's starting deck.

const SAMPLES := 12

var balance: BalanceDef = load("res://data/balance.tres")


func _gen(mode: String, seed: int) -> JobGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var gen: JobGenerator
	match mode:
		"analog", "analog_timed":
			var timing := TimingJobGenerator.new(balance, rng)  # Analog mode: steady and timed jobs
			timing.with_steady = mode == "analog"
			gen = timing
		"hybrid", "embedded":
			gen = RunState.new_generator(mode, balance, rng)
		_:
			# Digital: truth tables and timed jobs; "digital_timed": the timed ones alone.
			var digital := TimingJobGenerator.new(balance, rng)
			digital.timed_mode = "digital"
			digital.with_steady = mode == "digital"
			gen = digital
	return gen


func test_jobs_are_dealt_at_their_tier_difficulty() -> void:
	# "analog_timed": the timed families alone, so each fits its windows on its own.
	var modes: Array = RunState.MODES.duplicate()
	modes.append_array(["analog_timed", "digital_timed"])
	for mode: String in modes:
		for tier in range(1, balance.win_tier + 1):
			for boss: bool in [false, true]:
				var w := balance.difficulty_window(tier, boss)
				var gen := _gen(mode, 700 + tier * 10 + (1 if boss else 0))
				for i in SAMPLES:
					var job := gen.generate(tier, boss)
					assert_not_null(job)
					if job == null:
						continue
					var d := job.get_difficulty(balance)
					assert_between(d, w[0], w[1], "%s tier %d %s: %s is %s" % [
						mode, tier, "boss" if boss else "job", job.id, JobDef.difficulty_name(d)])


func test_tier_one_is_easy_and_windows_rise() -> void:
	assert_eq(balance.difficulty_window(1, false), [1, 1], "tier 1 jobs are EASY")
	for tier in range(2, balance.win_tier + 1):
		var before := balance.difficulty_window(tier - 1, false)
		var now := balance.difficulty_window(tier, false)
		assert_gt(now[0], before[0], "tier %d starts harder" % tier)
		assert_gte(now[1], before[1])
		assert_gte(balance.difficulty_window(tier, true)[1], now[1], "the boss is at least the tier's hardest")
