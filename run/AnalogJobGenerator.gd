class_name AnalogJobGenerator
extends JobGenerator
## Random analog jobs for Analog mode: light LEDs within a current window, hit target
## voltages with resistor dividers. Like the logic generator, difficulty is the fewest
## resistors the spec needs, found by search: every series/parallel network of up to
## 3 resistors from the kit (resistor.tres values) is listed with its resistance, and
## each job family solves for the resistance range that meets its spec.
## The minimal build is stored on the job (meta "analog_reference") for the tests.

const MAX_NET := 3
const LED_ID := "led"
const FAMILIES := ["led", "divider", "two_leds", "ladder", "led_divider"]
## Canvas layout (grid cells).
const BATTERY_POS := Vector2i(0, 2)
const LED_POS := [Vector2i(12, 2), Vector2i(12, 8)]
const PROBE_X := 22

## k -> [[resistance, recipe], ...] sorted by resistance. A recipe is a float (one
## resistor) or ["s"|"p", recipe, recipe] (series / parallel).
static var _nets: Array = []
static var _net_r: Array = []  # k -> PackedFloat64Array of resistances (for bisection)

var _led: PartDef


func _init(p_balance: BalanceDef, p_rng: RandomNumberGenerator, p_flavor: JobFlavorDef = null) -> void:
	super(p_balance, p_rng, p_flavor)
	_led = PartLibrary.get_def(LED_ID)
	_build_networks()


func generate(tier: int, boss: bool) -> JobDef:
	var families := Array(balance.analog_families[clampi(tier - 1, 0, balance.analog_families.size() - 1)].split(","))
	for allow_repeat: bool in [false, true]:
		for attempt in 200:
			var want := balance.gen_value(balance.analog_boss_parts, tier) if boss else rng.randi_range(
				balance.gen_value(balance.analog_parts_min, tier), balance.gen_value(balance.analog_parts_max, tier))
			var family: String = families[rng.randi_range(0, families.size() - 1)].strip_edges()
			var job := _try_family(family, tier, boss, want, allow_repeat)
			if job != null:
				return job
	push_error("AnalogJobGenerator: no job found for tier %d" % tier)
	return null


## One attempt: random spec of `family`; returns null unless it needs exactly `want` parts.
func _try_family(family: String, tier: int, boss: bool, want: int, allow_repeat: bool) -> JobDef:
	var supplies := balance.analog_supplies
	var v := float(supplies[rng.randi_range(0, supplies.size() - 1)])
	var plan: Dictionary = {}
	match family:
		"led":
			plan = _plan_led(v, tier, "LED")
		"two_leds":
			plan = _plan_two_leds(v, tier)
		"divider":
			plan = _plan_divider(v, tier, ["OUT"])
		"ladder":
			plan = _plan_ladder(v, tier)
		"led_divider":
			var a := _plan_led(v, tier, "LED")
			var b := _plan_divider(v, tier, ["OUT"])
			if not a.is_empty() and not b.is_empty():
				plan = _combine(a, b)
	if plan.is_empty() or int(plan["parts"]) != want:
		return null
	var key := "%s|%s|%s" % [family, v, plan["key"]]
	if _used.has(key) and not allow_repeat:
		return null
	_used[key] = true
	return _make_analog_job(tier, boss, v, plan)


# --- Families ----------------------------------------------------------------------
# Each plan: {"parts": int, "checks": Array (spec checks), "leds": [labels],
#  "probes": [labels], "build": [[type, a, b, value_or_recipe], ...] node names:
#  "+" battery +, "0" reference, anything else an inner node; "key": String}

## An LED (labelled `label`) whose current must sit in a window.
func _plan_led(v: float, tier: int, label: String) -> Dictionary:
	var width := balance.gen_float(balance.analog_led_window_ma, tier) / 1000.0
	var c_lo := balance.analog_led_center_min_ma / 1000.0 + width / 2.0
	var c_hi := minf(balance.analog_led_center_max_ma / 1000.0, _led.max_current) - width / 2.0
	var center := snappedf(rng.randf_range(c_lo, maxf(c_lo, c_hi)), 0.0005)
	var lo := center - width / 2.0
	var hi := center + width / 2.0
	var vf := _led.forward_voltage
	if v <= vf:
		return {}
	# I = (V - Vf) / (R + Rs)
	var r := _find_range((v - vf) / hi - _led.series_resistance, (v - vf) / lo - _led.series_resistance)
	if r.is_empty():
		return {}
	var node := "a_" + label
	return {"parts": r["k"], "build": [["r", "+", node, r["recipe"]], ["led", node, "0", label]],
		"checks": [{"kind": "led", "led": label, "min": lo, "max": hi}], "leds": [label], "probes": [],
		"key": "%s:%.4f" % [label, center], "lo": lo, "hi": hi}


## Two LEDs with different brightness windows (no overlap), so one shared resistor
## can't feed both: each needs its own network.
func _plan_two_leds(v: float, tier: int) -> Dictionary:
	var a := _plan_led(v, tier, "LED1")
	var b := _plan_led(v, tier, "LED2")
	if a.is_empty() or b.is_empty() or not (float(a["hi"]) < float(b["lo"]) or float(b["hi"]) < float(a["lo"])):
		return {}
	return _combine(a, b)


static func _combine(a: Dictionary, b: Dictionary) -> Dictionary:
	return {"parts": int(a["parts"]) + int(b["parts"]), "checks": a["checks"] + b["checks"],
		"build": a["build"] + b["build"], "leds": a["leds"] + b["leds"], "probes": a["probes"] + b["probes"],
		"key": "%s|%s" % [a["key"], b["key"]]}

## A probe that must read a target voltage: two networks (top and bottom of a divider).
func _plan_divider(v: float, tier: int, labels: Array) -> Dictionary:
	var tol := balance.gen_float(balance.analog_volt_tol, tier)
	var target := snappedf(rng.randf_range(0.5 + tol, v - 0.5 - tol), 0.1)
	var lo := (target - tol) / v
	var hi := (target + tol) / v
	for total in range(2, 2 * MAX_NET + 1):
		for ka in range(1, MAX_NET + 1):
			var kb := total - ka
			if kb < 1 or kb > MAX_NET:
				continue
			for entry: Array in _nets[ka]:
				var ra: float = entry[0]
				# Vout / V = Rb / (Ra + Rb)  =>  Rb in [Ra*lo/(1-lo), Ra*hi/(1-hi)]
				var r := _find_k(kb, ra * lo / (1.0 - lo), ra * hi / (1.0 - hi))
				if not r.is_empty():
					var out: String = labels[0]
					return {"parts": total, "build": [["r", "+", "o1", entry[1]], ["r", "o1", "0", r["recipe"]], ["probe", "o1", "", out]],
						"checks": [{"kind": "voltage", "probe": out, "target": target, "tol": tol}],
						"leds": [], "probes": [out], "key": "%.2f" % target}
	return {}


## Two probes on a three-resistor ladder: + -> Ra -> HI -> Rb -> LO -> Rc -> 0.
func _plan_ladder(v: float, tier: int) -> Dictionary:
	var tol := balance.gen_float(balance.analog_volt_tol, tier)
	var vals: Array = _nets[1]
	var ra: float = vals[rng.randi_range(0, vals.size() - 1)][0]
	var rb: float = vals[rng.randi_range(0, vals.size() - 1)][0]
	var rc: float = vals[rng.randi_range(0, vals.size() - 1)][0]
	var total := ra + rb + rc
	var hi := snappedf(v * (rb + rc) / total, 0.01)
	var lo := snappedf(v * rc / total, 0.01)
	if hi > v - 0.5 or lo < 0.5 or hi - lo < 1.0:
		return {}
	return {"parts": 3, "build": [["r", "+", "h", ra], ["r", "h", "l", rb], ["r", "l", "0", rc], ["probe", "h", "", "HI"], ["probe", "l", "", "LO"]],
		"checks": [{"kind": "voltage", "probe": "HI", "target": hi, "tol": tol}, {"kind": "voltage", "probe": "LO", "target": lo, "tol": tol}],
		"leds": [], "probes": ["HI", "LO"], "key": "%.2f/%.2f" % [hi, lo]}


# --- Job ---------------------------------------------------------------------------

func _make_analog_job(tier: int, boss: bool, v: float, plan: Dictionary) -> JobDef:
	var job := _new_job(tier, boss, flavor.analog_templates if not flavor.analog_templates.is_empty() else flavor.templates)
	job.spec_type = "analog"
	job.spec = {"supply": v, "checks": plan["checks"]}
	job.base_chips = balance.gen_value(balance.analog_base_chips, tier)
	job.base_mult = balance.gen_value(balance.analog_base_mult, tier)
	var fixed: Array[Dictionary] = [{"part": "battery", "pos": BATTERY_POS, "label": "%dV" % roundi(v), "value": v}]
	var leds: Array = plan["leds"]
	for i in leds.size():
		fixed.append({"part": "led", "pos": LED_POS[i], "label": leds[i]})
	var probes: Array = plan["probes"]
	for i in probes.size():
		var y := 5 if probes.size() == 1 and leds.is_empty() else (8 if probes.size() == 1 else 3 + 5 * i)
		fixed.append({"part": "probe", "pos": Vector2i(PROBE_X, y), "label": probes[i]})
	job.fixed_parts = fixed
	var parts: Array[String] = []
	for b: Array in plan["build"]:
		if b[0] == "r":
			for i in _recipe_count(b[3]):
				parts.append("resistor")
	job.reference_parts = PackedStringArray(parts)
	job.par_parts = parts.size() + balance.gen_par_slack
	job.set_meta("analog_reference", plan["build"])
	return job


## Solves the job's stored minimal build and returns SpecChecker.check_analog readings.
static func reference_readings(job: JobDef) -> Dictionary:
	var build: Array = job.get_meta("analog_reference", [])
	var circuit := AnalogSolver.Circuit.new()
	var nodes := {"0": -1}
	var node := func(name: String) -> int:
		if not nodes.has(name):
			nodes[name] = circuit.node_count
			circuit.node_count += 1
		return nodes[name]
	var bat := PartLibrary.get_def("battery")
	circuit.add("battery", node.call("+"), -1, float(job.spec["supply"]), bat, 0)
	var led_def := PartLibrary.get_def(LED_ID)
	var res_def := PartLibrary.get_def("resistor")
	var probes: Dictionary = {}
	var led_ids: Dictionary = {}
	var next_id := 1
	for b: Array in build:
		match b[0]:
			"r":
				next_id = _add_recipe(circuit, res_def, b[3], node.call(b[1]), node.call(b[2]), next_id)
			"led":
				led_ids[b[3]] = next_id
				circuit.add("led", node.call(b[1]), node.call(b[2]), 0.0, led_def, next_id)
				next_id += 1
			"probe":
				probes[b[3]] = node.call(b[1])
	var res := AnalogSolver.solve_circuit(circuit)
	var readings := {"result": res, "probes": {}, "leds": {}, "burnt": res.burnt.keys()}
	for label: String in probes:
		readings["probes"][label] = res.volts_at_node(probes[label])
	for label: String in led_ids:
		readings["leds"][label] = res.current_of(led_ids[label])
	return readings


static func _add_recipe(circuit: AnalogSolver.Circuit, def: PartDef, recipe: Variant, a: int, b: int, next_id: int) -> int:
	if recipe is float or recipe is int:
		circuit.add("resistor", a, b, float(recipe), def, next_id)
		return next_id + 1
	var rec: Array = recipe
	if rec[0] == "p":
		next_id = _add_recipe(circuit, def, rec[1], a, b, next_id)
		return _add_recipe(circuit, def, rec[2], a, b, next_id)
	var mid := circuit.node_count
	circuit.node_count += 1
	next_id = _add_recipe(circuit, def, rec[1], a, mid, next_id)
	return _add_recipe(circuit, def, rec[2], mid, b, next_id)


static func _recipe_count(recipe: Variant) -> int:
	if recipe is float or recipe is int:
		return 1
	var rec: Array = recipe
	return _recipe_count(rec[1]) + _recipe_count(rec[2])


## Human-readable recipe, e.g. "1k + (220 || 470)".
static func recipe_text(recipe: Variant) -> String:
	if recipe is float or recipe is int:
		return Units.ohms(float(recipe))
	var rec: Array = recipe
	return "(%s %s %s)" % [recipe_text(rec[1]), "+" if rec[0] == "s" else "||", recipe_text(rec[2])]


# --- Resistor networks ---------------------------------------------------------------

## Fewest resistors whose network lies in [lo, hi] ohms: {"k": int, "recipe": Variant} or {}.
func _find_range(lo: float, hi: float) -> Dictionary:
	if hi <= 0.0:
		return {}
	for k in range(1, MAX_NET + 1):
		var r := _find_k(k, maxf(lo, 0.0), hi)
		if not r.is_empty():
			return r
	return {}


## A network of exactly k resistors in [lo, hi], or {}.
static func _find_k(k: int, lo: float, hi: float) -> Dictionary:
	if hi < lo:
		return {}
	var rs: PackedFloat64Array = _net_r[k]
	var i := rs.bsearch(lo - 1e-9)
	if i < rs.size() and rs[i] <= hi + 1e-9:
		return {"k": k, "recipe": (_nets[k] as Array)[i][1]}
	return {}


static func _build_networks() -> void:
	if not _nets.is_empty():
		return
	var kit := PartLibrary.get_def("resistor").values
	_nets = [[], [], [], []]
	var seen: Dictionary = {}
	for v: float in kit:
		_offer_net(1, v, v, seen)
	var n1: Array = _nets[1].duplicate()
	for i in n1.size():
		for j in range(i, n1.size()):
			var a: float = n1[i][0]
			var b: float = n1[j][0]
			_offer_net(2, a + b, ["s", n1[i][1], n1[j][1]], seen)
			_offer_net(2, a * b / (a + b), ["p", n1[i][1], n1[j][1]], seen)
	var n2: Array = _nets[2].duplicate()
	for e: Array in n2:
		for f: Array in n1:
			var a: float = e[0]
			var b: float = f[0]
			_offer_net(3, a + b, ["s", e[1], f[1]], seen)
			_offer_net(3, a * b / (a + b), ["p", e[1], f[1]], seen)
	_net_r = [PackedFloat64Array()]
	for k in range(1, MAX_NET + 1):
		var list: Array = _nets[k]
		list.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
		var rs := PackedFloat64Array()
		for e: Array in list:
			rs.append(e[0])
		_net_r.append(rs)


## Keeps a resistance only at the fewest resistors that make it.
static func _offer_net(k: int, r: float, recipe: Variant, seen: Dictionary) -> void:
	var key := snappedf(r, 0.001)
	if seen.has(key):
		return
	seen[key] = true
	(_nets[k] as Array).append([r, recipe])
