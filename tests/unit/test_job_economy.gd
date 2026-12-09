extends GutTest

const DOORBELL := preload("res://tests/fixtures/jobs/t1_doorbell_and.tres")


func _balance() -> BalanceDef:
	return load("res://data/balance.tres") as BalanceDef


func test_overscore_counts_full_quarter_steps() -> void:
	var b := _balance()
	assert_eq(JobEconomy.overscore_bonus(150, 150, b), 0, "exactly on target")
	assert_eq(JobEconomy.overscore_bonus(187, 150, b), 0, "under 25% over")
	assert_eq(JobEconomy.overscore_bonus(188, 150, b), 1, "25.3% over")
	assert_eq(JobEconomy.overscore_bonus(300, 150, b), 4, "100% over")
	assert_eq(JobEconomy.overscore_bonus(100, 150, b), 0, "below target")


func test_overscore_is_capped() -> void:
	assert_eq(JobEconomy.overscore_bonus(100000, 150, _balance()), 5)


func test_interest_per_five_dollars_capped() -> void:
	var b := _balance()
	assert_eq(JobEconomy.interest(4, b), 0)
	assert_eq(JobEconomy.interest(5, b), 1)
	assert_eq(JobEconomy.interest(14, b), 2)
	assert_eq(JobEconomy.interest(100, b), 5)
	assert_eq(JobEconomy.interest(-3, b), 0)


func test_payout_breakdown_lines() -> void:
	# Doorbell (tier 1: pays $6, target 150), score 200, 2 tests left, $6 held.
	var lines := JobEconomy.payout_breakdown(DOORBELL, _balance(), 200, 2, 6)
	var ids: Array = lines.map(func(l: Dictionary) -> String: return l["id"])
	assert_eq(ids, ["payout", "overscore", "unused_tests", "interest"])
	assert_eq(int(lines[0]["amount"]), 6)
	assert_eq(int(lines[1]["amount"]), 1)
	assert_eq(int(lines[2]["amount"]), 2)
	# Interest on 6 + 6 + 1 + 2 = 15 -> 3.
	assert_eq(int(lines[3]["amount"]), 3)
	assert_eq(JobEconomy.total(lines), 12)


func test_payout_skips_empty_lines() -> void:
	var lines := JobEconomy.payout_breakdown(DOORBELL, _balance(), 150, 0, 0)
	assert_eq(lines.size(), 2, "payout + interest only")
	assert_eq(JobEconomy.total(lines), 6 + 1)


func test_failure_pays_only_interest() -> void:
	var lines := JobEconomy.failure_breakdown(_balance(), 12)
	assert_eq(lines.size(), 1)
	assert_eq(lines[0]["id"], "interest")
	assert_eq(JobEconomy.total(lines), 2)
	assert_eq(JobEconomy.failure_breakdown(_balance(), 3).size(), 0)
