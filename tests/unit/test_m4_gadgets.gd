extends GutTest

const F := preload("res://tests/helpers/fixtures.gd")

var balance: BalanceDef


func before_all() -> void:
	balance = load("res://data/balance.tres") as BalanceDef


func _gadget(id: String) -> Gadget:
	return (load("res://data/gadgets/%s.tres" % id) as GadgetDef).instantiate()


func _score(sch: Schematic, gadgets: Array) -> ScoreContext:
	var job := JobDef.new()
	job.tier = 1
	job.spec = F.HALF_ADDER_SPEC
	var nl := Netlist.build(sch)
	return Scorer.score(job, sch, nl, SpecChecker.check_job(job, nl), 1, gadgets, balance)


func test_bench_supply_pays_at_end_of_every_job() -> void:
	var g := _gadget("bench_supply")
	var job := load("res://tests/fixtures/jobs/t1_doorbell_and.tres") as JobDef
	var won := JobEconomy.payout_breakdown(job, balance, 150, 0, 0, [g])
	var ids: Array = won.map(func(l: Dictionary) -> String: return l["id"])
	assert_has(ids, "gadget:bench_supply")
	assert_lt(ids.find("gadget:bench_supply"), ids.find("interest"), "paid before interest is worked out")
	var lost := JobEconomy.failure_breakdown(balance, 0, [g])
	assert_eq(lost.size(), 1)
	assert_eq(lost[0]["amount"], 3)


func test_bench_supply_counts_toward_interest() -> void:
	var g := _gadget("bench_supply")
	var lines := JobEconomy.failure_breakdown(balance, 2, [g])
	assert_eq(JobEconomy.total(lines), 3 + 1, "$2 + $3 = $5 -> $1 interest")


func test_wire_stripper_adds_chips_per_corner() -> void:
	var sch := F.half_adder()
	var corners := 0
	for w: Wire in sch.wires:
		corners += w.points.size() - 2
	var plain := _score(sch, [])
	var stripped := _score(sch, [_gadget("wire_stripper")])
	assert_gt(corners, 0)
	assert_eq(stripped.chips, plain.chips + 10.0 * corners)


func test_logic_probe_only_logic_gates() -> void:
	var sch := F.half_adder()
	var plain := _score(sch, [])
	var probed := _score(sch, [_gadget("logic_probe")])
	assert_eq(probed.mult, plain.mult + 3.0)
	sch.add_part_by_id("resistor", Vector2i(40, 40))
	var mixed_plain := _score(sch, [])
	var mixed := _score(sch, [_gadget("logic_probe")])
	assert_eq(mixed.mult, mixed_plain.mult, "a resistor turns it off")


func test_job_tier_sets_base_numbers() -> void:
	var job := JobDef.new()
	job.tier = 3
	assert_eq(job.get_base_chips(balance), balance.base_chips_for_tier(3))
	assert_eq(job.get_base_mult(balance), balance.base_mult_for_tier(3))
	job.base_chips = 7
	assert_eq(job.get_base_chips(balance), 7, "a job can override")