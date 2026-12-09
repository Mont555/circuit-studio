class_name TimingJobGenerator
extends AnalogJobGenerator
## Random jobs for Timing mode (spec_type "waveform", checked over time by
## TransientSolver): RC delays, 555 blinkers, delayed LEDs and alternating lights, and
## from tier 2 digital timing: a D flip-flop halving a 555's rate (two_speed) and a
## counter chasing four LEDs (chaser).
## Like the analog generator, difficulty is the fewest parts the spec needs, found by
## search over the resistor kit's series/parallel networks (AnalogJobGenerator) and
## every capacitor in the kit. The minimal build is stored on the job (meta
## "timing_reference") and `timing_readings` runs it, for the tests.
##
## The searches aim at a slightly narrower window than the spec (WINDOW_MARGIN), so
## the reference build passes despite the simulation's small time-step error.

const TIMING_FAMILIES := ["rc_delay", "blinker", "led_delay", "alternate", "two_speed", "chaser"]
## Parts a family's minimal build needs beyond resistors (dealt only if all owned).
const TIMING_PARTS := {"rc_delay": ["capacitor"], "blinker": ["timer555", "capacitor"],
	"led_delay": ["timer555", "capacitor"], "alternate": ["timer555", "capacitor"],
	"two_speed": ["timer555", "capacitor", "dff"], "chaser": ["timer555", "capacitor", "counter"]}
const WINDOW_MARGIN := 0.7
## Smallest R1 in an astable (ohms).
const MIN_R1 := 1000.0
const TIMER_ID := "timer555"
const CAP_ID := "capacitor"
const DFF_ID := "dff"
const COUNTER_ID := "counter"
## The chaser's LEDs, in the order they light.
const CHASE_LEDS := ["LED1", "LED2", "LED3", "LED4"]


func _init(p_balance: BalanceDef, p_rng: RandomNumberGenerator, p_flavor: JobFlavorDef = null) -> void:
	super(p_balance, p_rng, p_flavor)


func generate(tier: int, boss: bool) -> JobDef:
	var families := tier_families(tier)
	for allow_repeat: bool in [false, true]:
		for attempt in 200:
			var want := balance.gen_value(balance.timing_boss_parts, tier) if boss else rng.randi_range(
				balance.gen_value(balance.timing_parts_min, tier), balance.gen_value(balance.timing_parts_max, tier))
			var family: String = families[rng.randi_range(0, families.size() - 1)]
			var job := _try_timing(family, tier, boss, want, allow_repeat)
			if job != null:
				return job
	push_error("TimingJobGenerator: no job found for tier %d" % tier)
	return null


## The tier's families (balance.timing_families) whose parts the player owns.
func tier_families(tier: int) -> Array[String]:
	var out: Array[String] = []
	var table := balance.timing_families
	for f: String in table[clampi(tier - 1, 0, table.size() - 1)].split(","):
		var family := f.strip_edges()
		var need: Array = TIMING_PARTS.get(family, [])
		if owned_parts.is_empty() or need.all(func(id: String) -> bool: return owned_parts.has(id)):
			out.append(family)
	return out


func _try_timing(family: String, tier: int, boss: bool, want: int, allow_repeat: bool) -> JobDef:
	var supplies := balance.timing_supplies
	var v := float(supplies[rng.randi_range(0, supplies.size() - 1)])
	var plan: Dictionary = {}
	match family:
		"rc_delay":
			plan = _plan_rc_delay(v, tier)
		"blinker":
			plan = _plan_blinker(v, tier)
		"led_delay":
			plan = _plan_led_delay(v, tier)
		"alternate":
			plan = _plan_alternate(v, tier)
		"two_speed":
			plan = _plan_two_speed(v, tier)
		"chaser":
			plan = _plan_chaser(v, tier)
	if plan.is_empty() or int(plan["parts"]) != want:
		return null
	var key := "%s|%s|%s" % [family, v, plan["key"]]
	if _used.has(key) and not allow_repeat:
		return null
	_used[key] = true
	return _make_timing_job(tier, boss, v, plan)


# --- Families ----------------------------------------------------------------------
# Plans as in AnalogJobGenerator, plus "duration" (seconds a test runs). Extra build
# entries: ["cap", a, b, farads], ["555", dis, thr, trg, vcc, gnd, out],
# ["dff", d, clk, q, qn], ["counter", clk, q0, q1, q2, q3]. Optional "fastest": the
# highest rate (Hz) any trace switches at, so the time step is fine enough for it.

## A random target in [lo, hi] and its window for `tier`: {"lo", "hi", "target"}.
func _window(lo: float, hi: float, snap: float, tier: int) -> Dictionary:
	var target := snappedf(rng.randf_range(lo, hi), snap)
	var f := balance.gen_float(balance.timing_time_tol, tier)
	return {"target": target, "lo": target * (1.0 - f), "hi": target * (1.0 + f)}


## The narrower window the searches aim at.
static func _inner(w: Dictionary) -> Array[float]:
	var mid := float(w["target"])
	return [mid - (mid - float(w["lo"])) * WINDOW_MARGIN, mid + (float(w["hi"]) - mid) * WINDOW_MARGIN]


## Fewest resistors + one capacitor whose RC lies in [lo, hi] seconds, the one
## nearest the middle: {"k": resistors, "recipe", "r", "cap"} or {}.
func _find_rc(lo: float, hi: float) -> Dictionary:
	var mid := (lo + hi) / 2.0
	for k in range(1, MAX_NET + 1):
		var best: Dictionary = {}
		var best_err := INF
		for c: float in PartLibrary.get_def(CAP_ID).values:
			for e: Array in _nets_in(k, lo / c, hi / c):
				var err := absf(float(e[0]) * c - mid)
				if err < best_err:
					best_err = err
					best = {"k": k, "recipe": e[1], "r": e[0], "cap": c}
		if not best.is_empty():
			return best
	return {}


## The networks of exactly k kit resistors in [lo, hi] ohms: [[r, recipe], ...].
static func _nets_in(k: int, lo: float, hi: float) -> Array:
	if hi < lo or hi <= 0.0:
		return []
	var rs: PackedFloat64Array = _net_r[k]
	var i := rs.bsearch(lo - 1e-9)
	var j := rs.bsearch(hi + 1e-9, false)
	return (_nets[k] as Array).slice(i, j)


## Fewest resistors for an LED lit at `drive` volts (across the resistor + LED),
## within balance.timing_led_ma_*, driven through `out_r` (the driving pin's own
## resistance): {"k", "recipe", "r"} or {}.
func _find_led_r(drive: float, out_r: float = AnalogSolver.TIMER_OUT_R) -> Dictionary:
	var led := PartLibrary.get_def(LED_ID)
	var extra := led.series_resistance + out_r
	var head := drive - led.forward_voltage
	if head <= 0.0:
		return {}
	return _find_range(head / (balance.timing_led_ma_max / 1000.0) - extra, head / (balance.timing_led_ma_min / 1000.0) - extra)


## The fewest-part 555 astable blinking in [f_lo, f_hi] Hz (and, if d_lo > 0, on for
## d_lo..d_hi of each cycle), nearest the middle of the window(s):
## {"k1", "r1", "R1", "k2", "r2", "R2", "cap"} or {}.
## High lasts ln2 (R1 + R2) C, low ln2 R2 C. R1 is at least MIN_R1 (the discharge
## pin puts R1 straight across the battery for half of every cycle).
func _find_astable(f_lo: float, f_hi: float, d_lo: float, d_hi: float) -> Dictionary:
	var caps := PartLibrary.get_def(CAP_ID).values
	var f_mid := (f_lo + f_hi) / 2.0
	var d_mid := (d_lo + d_hi) / 2.0
	for total in range(2, 2 * MAX_NET + 1):
		var best: Dictionary = {}
		var best_err := INF
		for k1 in range(1, MAX_NET + 1):
			var k2 := total - k1
			if k2 < 1 or k2 > MAX_NET:
				continue
			for c: float in caps:
				var s_lo := 1.0 / (log(2.0) * c * f_hi)
				var s_hi := 1.0 / (log(2.0) * c * f_lo)
				for e: Array in _nets_in(k1, MIN_R1, s_hi):
					var r1: float = e[0]
					var lo := (s_lo - r1) / 2.0
					var hi := (s_hi - r1) / 2.0
					if d_lo > 0.0:
						lo = maxf(lo, r1 * (1.0 - d_hi) / (2.0 * d_hi - 1.0))
						hi = minf(hi, r1 * (1.0 - d_lo) / (2.0 * d_lo - 1.0))
					for e2: Array in _nets_in(k2, maxf(lo, 1.0), hi):
						var r2: float = e2[0]
						var f := 1.0 / (log(2.0) * (r1 + 2.0 * r2) * c)
						var err := absf(f - f_mid) / (f_hi - f_lo)
						if d_lo > 0.0:
							err = maxf(err, absf((r1 + r2) / (r1 + 2.0 * r2) - d_mid) / (d_hi - d_lo))
						if err < best_err:
							best_err = err
							best = {"k1": k1, "r1": e[1], "R1": r1, "k2": k2, "r2": e2[1], "R2": r2, "cap": c}
		if not best.is_empty():
			return best
	return {}


## OUT (an RC node: battery -> resistors -> OUT, capacitor to ground) must reach a
## voltage within a time window: t = RC ln(V / (V - X)).
func _plan_rc_delay(v: float, tier: int) -> Dictionary:
	var x := snappedf(v * rng.randf_range(0.4, 0.8), 0.5)
	var w := _window(balance.timing_delay_min, balance.timing_delay_max, 0.1, tier)
	var k := log(v / (v - x))
	var inner := _inner(w)
	var rc := _find_rc(inner[0] / k, inner[1] / k)
	if rc.is_empty():
		return {}
	return {"parts": int(rc["k"]) + 1, "active": [CAP_ID], "leds": [], "probes": ["OUT"],
		"build": [["r", "+", "o", rc["recipe"]], ["cap", "o", "0", rc["cap"]], ["probe", "o", "", "OUT"]],
		"checks": [{"kind": "delay", "probe": "OUT", "volts": x, "t_min": w["lo"], "t_max": w["hi"]}],
		"duration": float(w["hi"]) * balance.timing_delay_span, "key": "rc%.1f/%.1f" % [x, w["target"]]}


## LED blinks at a rate (tier 2+: and is on for a share of each cycle): a 555 astable
## with the LED on OUT through a resistor.
func _plan_blinker(v: float, tier: int) -> Dictionary:
	var w := _window(balance.timing_freq_min, balance.timing_freq_max, 0.05, tier)
	var dtol := balance.gen_float(balance.timing_duty_tol, tier)
	var duty: Dictionary = {}
	if dtol > 0.0:
		var d := snappedf(rng.randf_range(0.55 + dtol, 0.9 - dtol), 0.01)
		duty = {"target": d, "lo": d - dtol, "hi": d + dtol}
	var fi := _inner(w)
	var di: Array[float] = [0.0, 0.0]
	if not duty.is_empty():
		di = _inner(duty)
	var a := _find_astable(fi[0], fi[1], di[0], di[1])
	var led_r := _find_led_r(v - AnalogSolver.TIMER_HIGH_DROP)
	if a.is_empty() or led_r.is_empty():
		return {}
	var check := {"kind": "blink", "led": "LED", "f_min": w["lo"], "f_max": w["hi"]}
	if not duty.is_empty():
		check["duty_min"] = duty["lo"]
		check["duty_max"] = duty["hi"]
	var build := _astable_build(a)
	build.append_array([["r", "o", "a", led_r["recipe"]], ["led", "a", "0", "LED"]])
	return {"parts": 2 + int(a["k1"]) + int(a["k2"]) + int(led_r["k"]), "active": [TIMER_ID, CAP_ID],
		"leds": ["LED"], "probes": [], "build": build, "checks": [check],
		"duration": _blink_duration(a, float(w["lo"])), "key": "b%.2f/%s" % [w["target"], duty.get("target", 0)]}


## LED comes on after a delay and stays on: the 555 as a level switch on an RC node
## (TRG and THR together): OUT drops when the capacitor reaches 2/3 of the battery,
## t = RC ln 3, and sinks the LED (battery -> resistor -> LED -> OUT).
func _plan_led_delay(v: float, tier: int) -> Dictionary:
	var w := _window(balance.timing_delay_min, balance.timing_delay_max, 0.1, tier)
	var inner := _inner(w)
	var rc := _find_rc(inner[0] / log(3.0), inner[1] / log(3.0))
	var led_r := _find_led_r(v)
	if rc.is_empty() or led_r.is_empty():
		return {}
	var build: Array = [["555", "0", "c", "c", "+", "0", "o"], ["r", "+", "c", rc["recipe"]], ["cap", "c", "0", rc["cap"]],
		["r", "+", "a", led_r["recipe"]], ["led", "a", "o", "LED"]]
	return {"parts": 2 + int(rc["k"]) + int(led_r["k"]), "active": [TIMER_ID, CAP_ID], "leds": ["LED"], "probes": [],
		"build": build, "checks": [{"kind": "delay", "led": "LED", "t_min": w["lo"], "t_max": w["hi"]}],
		"duration": float(w["hi"]) * balance.timing_delay_span, "key": "d%.1f" % w["target"]}


## Two LEDs blink in turn at a rate: one lit while OUT is high (sourced), the other
## while it's low (sunk from the battery).
func _plan_alternate(v: float, tier: int) -> Dictionary:
	var w := _window(balance.timing_freq_min, balance.timing_freq_max, 0.05, tier)
	var fi := _inner(w)
	var a := _find_astable(fi[0], fi[1], 0.0, 0.0)
	var r_hi := _find_led_r(v - AnalogSolver.TIMER_HIGH_DROP)
	var r_lo := _find_led_r(v)
	if a.is_empty() or r_hi.is_empty() or r_lo.is_empty():
		return {}
	var build := _astable_build(a)
	build.append_array([["r", "o", "a1", r_hi["recipe"]], ["led", "a1", "0", "LED1"],
		["r", "+", "a2", r_lo["recipe"]], ["led", "a2", "o", "LED2"]])
	var checks: Array = []
	for label: String in ["LED1", "LED2"]:
		checks.append({"kind": "blink", "led": label, "f_min": w["lo"], "f_max": w["hi"]})
	return {"parts": 2 + int(a["k1"]) + int(a["k2"]) + int(r_hi["k"]) + int(r_lo["k"]), "active": [TIMER_ID, CAP_ID],
		"leds": ["LED1", "LED2"], "probes": [], "build": build, "checks": checks,
		"duration": _blink_duration(a, float(w["lo"])), "key": "a%.2f" % w["target"]}


## Digital timing: LED1 blinks at the 555's rate, LED2 at half of it. The minimal
## build feeds the 555 into a D flip-flop with /Q back to D (each clock flips Q).
func _plan_two_speed(v: float, tier: int) -> Dictionary:
	var w := _window(balance.timing_digital_freq_min, balance.timing_digital_freq_max, 0.05, tier)
	var fi := _inner(w)
	var a := _find_astable(fi[0], fi[1], 0.0, 0.0)
	var r_fast := _find_led_r(v - AnalogSolver.TIMER_HIGH_DROP)
	var r_slow := _find_led_r(v, AnalogSolver.DIGITAL_OUT_R)
	if a.is_empty() or r_fast.is_empty() or r_slow.is_empty():
		return {}
	var build := _astable_build(a)
	build.append_array([["r", "o", "a1", r_fast["recipe"]], ["led", "a1", "0", "LED1"],
		["dff", "n", "o", "q", "n"], ["r", "q", "a2", r_slow["recipe"]], ["led", "a2", "0", "LED2"]])
	var checks: Array = [{"kind": "blink", "led": "LED1", "f_min": w["lo"], "f_max": w["hi"]},
		{"kind": "blink", "led": "LED2", "f_min": float(w["lo"]) / 2.0, "f_max": float(w["hi"]) / 2.0}]
	return {"parts": 3 + int(a["k1"]) + int(a["k2"]) + int(r_fast["k"]) + int(r_slow["k"]),
		"active": [TIMER_ID, CAP_ID, DFF_ID], "leds": ["LED1", "LED2"], "probes": [], "build": build, "checks": checks,
		"duration": _blink_duration(a, float(w["lo"]) / 2.0), "fastest": w["hi"], "key": "s%.2f" % w["target"]}


## Digital timing: four LEDs light one after another, stepping at a rate. The
## minimal build clocks a counter from the 555; the LEDs share one cathode resistor,
## since only one counter output is high at a time.
func _plan_chaser(v: float, tier: int) -> Dictionary:
	var w := _window(balance.timing_chase_freq_min, balance.timing_chase_freq_max, 0.1, tier)
	var fi := _inner(w)
	var a := _find_astable(fi[0], fi[1], 0.0, 0.0)
	var r := _find_led_r(v, AnalogSolver.DIGITAL_OUT_R)
	if a.is_empty() or r.is_empty():
		return {}
	var build := _astable_build(a)
	build.append(["counter", "o", "q0", "q1", "q2", "q3"])
	for k in CHASE_LEDS.size():
		build.append(["led", "q%d" % k, "k", CHASE_LEDS[k]])
	build.append(["r", "k", "0", r["recipe"]])
	var steps := float(AnalogSolver.COUNTER_STEPS)
	# Each LED blinks at a quarter of the step rate; checked on the first, and the
	# order on all four.
	var checks: Array = [{"kind": "blink", "led": CHASE_LEDS[0], "f_min": float(w["lo"]) / steps, "f_max": float(w["hi"]) / steps},
		{"kind": "order", "leds": CHASE_LEDS.duplicate()}]
	return {"parts": 3 + int(a["k1"]) + int(a["k2"]) + int(r["k"]), "active": [TIMER_ID, CAP_ID, COUNTER_ID],
		"leds": CHASE_LEDS.duplicate(), "probes": [], "build": build, "checks": checks,
		"duration": _blink_duration(a, float(w["lo"]) / steps, balance.timing_chase_cycles),
		"fastest": w["hi"], "key": "c%.1f" % w["target"]}


## The astable: R1 battery -> DIS, R2 DIS -> capacitor (THR and TRG), OUT on "o".
static func _astable_build(a: Dictionary) -> Array:
	return [["555", "d", "c", "c", "+", "0", "o"], ["r", "+", "d", a["r1"]], ["r", "d", "c", a["r2"]],
		["cap", "c", "0", a["cap"]]]


## Long enough for the first (longer) high plus balance.timing_cycles whole cycles at
## the slowest rate the spec allows, with a little spare.
func _blink_duration(a: Dictionary, f_lo: float, cycles: float = -1.0) -> float:
	var first_high := log(3.0) * (float(a["R1"]) + float(a["R2"])) * float(a["cap"])
	return first_high * 1.1 + ((balance.timing_cycles if cycles < 0.0 else cycles) + 1.0) / f_lo


func _make_timing_job(tier: int, boss: bool, v: float, plan: Dictionary) -> JobDef:
	var job := _make_analog_job(tier, boss, v, plan)
	if not flavor.timing_templates.is_empty():
		var redo := _new_job(tier, boss, flavor.timing_templates)
		job.id = redo.id
		job.title = redo.title
		job.client_text = redo.client_text
	job.spec_type = "waveform"
	var duration := snappedf(float(plan["duration"]), 0.1)
	job.spec["duration"] = duration
	# timing_steps over the run, finer if a fast trace needs it (timing_steps_per_period
	# for each cycle of the fastest), but never more than timing_max_steps.
	var dt := duration / balance.timing_steps
	if plan.has("fastest"):
		dt = minf(dt, 1.0 / (float(plan["fastest"]) * balance.timing_steps_per_period))
	job.spec["dt"] = maxf(dt, duration / balance.timing_max_steps)
	job.base_chips = balance.gen_value(balance.timing_base_chips, tier)
	job.base_mult = balance.gen_value(balance.timing_base_mult, tier)
	# _make_analog_job counts resistors and plan "active"; capacitors and the 555
	# are in "active".
	job.remove_meta("analog_reference")
	job.set_meta("timing_reference", plan["build"])
	if boss:
		# Penny Pincher in Timing: not one part more than the minimal build.
		job.part_limit = job.par_parts
	return job


## Runs the job's stored minimal build like SpecChecker.waveform_readings.
static func timing_readings(job: JobDef) -> Dictionary:
	var build: Array = job.get_meta("timing_reference", [])
	var circuit := AnalogSolver.Circuit.new()
	var nodes := {"0": -1}
	var node := func(name: String) -> int:
		if not nodes.has(name):
			nodes[name] = circuit.node_count
			circuit.node_count += 1
		return nodes[name]
	circuit.add("battery", node.call("+"), -1, float(job.spec["supply"]), PartLibrary.get_def("battery"), 0)
	var res_def := PartLibrary.get_def("resistor")
	var led_ids: Dictionary = {}
	var probes: Dictionary = {}
	var next_id := 1
	for b: Array in build:
		match b[0]:
			"r":
				next_id = _add_recipe(circuit, res_def, b[3], node.call(b[1]), node.call(b[2]), next_id)
			"led":
				led_ids[b[3]] = next_id
				circuit.add("led", node.call(b[1]), node.call(b[2]), 0.0, PartLibrary.get_def(LED_ID), next_id)
				next_id += 1
			"cap":
				circuit.add("capacitor", node.call(b[1]), node.call(b[2]), float(b[3]), PartLibrary.get_def(CAP_ID), next_id)
				next_id += 1
			"555":
				var pins := PackedInt32Array()
				for k in range(1, 7):
					pins.append(node.call(b[k]))
				var el := circuit.add("timer", pins[0], pins[1], 0.0, PartLibrary.get_def(TIMER_ID), next_id, pins[2])
				el.pins = pins
				next_id += 1
			"dff", "counter":
				var chip_pins := PackedInt32Array()
				for k in range(1, b.size()):
					chip_pins.append(node.call(b[k]))
				var chip := circuit.add(b[0], chip_pins[0], chip_pins[1], 0.0, PartLibrary.get_def(b[0]), next_id, chip_pins[2])
				chip.pins = chip_pins
				next_id += 1
			"probe":
				probes[b[3]] = node.call(b[1])
	var tr := TransientSolver.run_circuit(circuit, float(job.spec["duration"]), float(job.spec["dt"]))
	var readings := {"transient": tr, "leds": {}, "probes": {}, "burnt": []}
	for label: String in led_ids:
		readings["leds"][label] = tr.current_series(led_ids[label])
	for label: String in probes:
		readings["probes"][label] = tr.node_series(probes[label])
	var burnt: Array[int] = []
	for id: int in tr.burnt:
		burnt.append(id)
	readings["burnt"] = burnt
	return readings
