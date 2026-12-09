extends GutTest
## Balance safety net: every job has a hand-wired reference build that obeys the
## job's rules and reaches its target on the first test with no Gadgets, and padding
## the build with extra parts never earns more money than the lean build.

const R := preload("res://tests/helpers/reference_builds.gd")
const PAD_PARTS: Array[String] = ["nand", "nor", "xor", "and"]

var balance: BalanceDef


func before_all() -> void:
	balance = load("res://data/balance.tres") as BalanceDef


## Plenty of money so fees and part prices never block, and interest is capped equally.
func _run_job(job: JobDef, pad_part: String = "", pad: int = 0) -> JobSession:
	var s := JobSession.new(balance, 100)
	assert_true(s.start(job))
	R.build_into(s.editor, job.id)
	if pad > 0:
		R.pad(s.editor, pad_part, pad)
	s.test()
	return s


func test_every_job_has_a_reference_build() -> void:
	var jobs := Catalog.jobs("res://tests/fixtures/jobs/")
	assert_gt(jobs.size(), 9, "~10+ jobs for the MVP")
	for job: JobDef in jobs:
		assert_true(R.has_build(job.id), "%s has a reference build" % job.id)


func test_every_tier_has_a_board_and_a_boss() -> void:
	for t in range(1, balance.win_tier + 1):
		var regular := 0
		var bosses := 0
		for job: JobDef in Catalog.jobs("res://tests/fixtures/jobs/"):
			if job.tier == t:
				if job.is_boss:
					bosses += 1
				else:
					regular += 1
		assert_gte(regular, balance.board_size, "tier %d fills the job board" % t)
		assert_eq(bosses, 1, "tier %d has one boss" % t)


func test_reference_builds_obey_job_rules() -> void:
	for job: JobDef in Catalog.jobs("res://tests/fixtures/jobs/"):
		if not R.has_build(job.id):
			continue
		var ids: Array[String] = []
		for p: Array in R.BUILDS[job.id]["parts"]:
			var def := PartLibrary.get_def(p[0])
			ids.append(def.id)
			assert_true(job.allows_part(def), "%s may use %s" % [job.id, def.id])
			assert_lte(def.unlock_tier, job.tier, "%s: %s is unlocked by tier %d" % [job.id, def.id, job.tier])
		var listed: Array[String] = []
		listed.assign(Array(job.reference_parts))
		ids.sort()
		listed.sort()
		assert_eq(ids, listed, "%s: reference_parts match the build" % job.id)
		if job.modifier == "penny_pincher":
			assert_lte(ids.size(), balance.penny_pincher_max_parts, "%s fits Penny Pincher" % job.id)


func test_reference_builds_pass_and_reach_target_first_try() -> void:
	for job: JobDef in Catalog.jobs("res://tests/fixtures/jobs/"):
		if not R.has_build(job.id):
			continue
		var s := _run_job(job)
		var ctx := s.editor.last_result
		assert_true(ctx != null and ctx.passed, "%s reference passes the spec (%s)" % [job.id, ctx.spec_result.message if ctx != null else "no test"])
		assert_eq(s.state, JobSession.State.COMPLETE,
			"%s: reference scores %d vs target %d" % [job.id, ctx.score, s.target()])


func test_padding_never_beats_the_lean_build_on_money() -> void:
	for job: JobDef in Catalog.jobs("res://tests/fixtures/jobs/"):
		if not R.has_build(job.id) or job.modifier == "penny_pincher":
			continue
		var lean := _run_job(job)
		var lean_score := lean.editor.last_result.score
		for part_id: String in PAD_PARTS:
			var def := PartLibrary.get_def(part_id)
			if not job.allows_part(def) or def.unlock_tier > job.tier:
				continue
			for k in range(1, 5):
				var padded := _run_job(job, part_id, k)
				var score := padded.editor.last_result.score
				assert_lte(padded.money, lean.money,
					"%s + %d %s: $%d vs lean $%d" % [job.id, k, part_id, padded.money, lean.money])
				assert_lte(score, lean_score * 2,
					"%s + %d %s: score %d vs lean %d" % [job.id, k, part_id, score, lean_score])


## Prints the reference scores (gut -glog=2 to see them); handy when retuning.
func test_report_reference_scores() -> void:
	for job: JobDef in Catalog.jobs("res://tests/fixtures/jobs/"):
		if R.has_build(job.id):
			var s := _run_job(job)
			gut.p("%-22s tier %d  score %5d / %5d" % [job.id, job.tier, s.editor.last_result.score, s.target()])
	pass_test("report")