class_name TimingJobGenerator
extends AnalogJobGenerator
## Analog mode's generator (user decision: everything analog in one mode): the
## steady-state families of AnalogJobGenerator (balance.analog_families) and timed
## jobs (spec_type "waveform", checked over time by TransientSolver;
## balance.timing_families) on one board: RC delays, 555 blinkers, delayed LEDs and
## alternating lights. Also digital timing, a D flip-flop halving a 555's rate
## (two_speed) and a counter chasing four LEDs (chaser), which no mode deals until
## Hybrid.
## Like the analog generator, difficulty is the fewest parts the spec needs, found by
## search over the resistor kit's series/parallel networks (AnalogJobGenerator) and
## every capacitor in the kit. The minimal build is stored on the job (meta
## "timing_reference") and `timing_readings` runs it, for the tests.
##
## The searches aim at a slightly narrower window than the spec (WINDOW_MARGIN), so
## the reference build passes despite the simulation's small time-step error.

const TIMING_FAMILIES := ["rc_delay", "blinker", "led_delay", "alternate", "two_speed", "chaser", "coil",
	"psu", "psu_zener"]
## Timed families without a 555, sized like the steady jobs (analog_parts_*).
const SMALL_FAMILIES := ["coil"]
## Power supplies: any size, the tier's difficulty window alone decides (their
## builds are few parts, but heavy ones).
const FREE_SIZE_FAMILIES := ["psu", "psu_zener"]
## The most smoothing capacitors a power supply's minimal build uses (in parallel).
const PSU_MAX_CAPS := 2
const WINDOW_MARGIN := 0.7
## Smallest R1 in an astable (ohms).
const MIN_R1 := 1000.0
const TIMER_ID := "timer555"
## Where a clocked job's fixed 555 sits: between the battery and the LEDs.
const TIMER_POS := Vector2i(5, 5)
const CAP_ID := "capacitor"
const DFF_ID := "dff"
const COUNTER_ID := "counter"
const COIL_ID := "inductor"
## The chaser's LEDs, in the order they light.
const CHASE_LEDS := ["LED1", "LED2", "LED3", "LED4"]


## Deal the steady jobs too (Analog: the steady analog families; Digital: truth
## tables); false = timed jobs only.
var with_steady := true
## "analog": timed families from balance.timing_families (RC delay, coil, power
## supplies). "digital" (user decision: the 555 is Digital's): from
## balance.digital_timing_families (555, flip-flop, counter jobs), dealt as a
## digital_timed_share of the board beside truth tables.
var timed_mode := "analog"


func _init(p_balance: BalanceDef, p_rng: RandomNumberGenerator, p_flavor: JobFlavorDef = null) -> void:
	super(p_balance, p_rng, p_flavor)


func _generate_any(tier: int, boss: bool) -> JobDef:
	var families: Array[String] = tier_families(tier)
	if timed_mode == "digital":
		# Chip jobs (SR latch, multiplexer, shift register): balance.chip_share.
		if with_steady and rng.randf() < balance.gen_chance(balance.chip_share, tier):
			var chip := _generate_chip(tier, boss)
			if chip != null:
				return chip
		# Sequence jobs (clocked logic, a CLK terminal): balance.sequence_share.
		if with_steady and rng.randf() < balance.gen_chance(balance.sequence_share, tier):
			var seq := _generate_sequence(tier, boss)
			if seq != null:
				return seq
		# Display jobs (7-segment, bar graph): balance.display_share of the board.
		if with_steady and rng.randf() < balance.gen_chance(balance.display_share, tier):
			var shown := _generate_display(tier, boss)
			if shown != null:
				return shown
		if with_steady and (families.is_empty() or rng.randf() >= balance.digital_timed_share):
			return _generate_truth_table(tier, boss)
		var timed := _generate_timed(families, tier, boss)
		return timed if timed != null or not with_steady else _generate_truth_table(tier, boss)
	if with_steady:
		families.append_array(super.tier_families(tier))
	if families.is_empty():
		return null
	for allow_repeat: bool in [false, true]:
		for attempt in 200:
			var family: String = families[rng.randi_range(0, families.size() - 1)]
			var job: JobDef
			if FREE_SIZE_FAMILIES.has(family):
				job = _try_timing(family, tier, boss, -1, allow_repeat)
			elif TIMING_FAMILIES.has(family) and not SMALL_FAMILIES.has(family):
				var want := balance.gen_value(balance.timing_boss_parts, tier) if boss else rng.randi_range(
					balance.gen_value(balance.timing_parts_min, tier), balance.gen_value(balance.timing_parts_max, tier))
				job = _try_timing(family, tier, boss, want, allow_repeat)
			elif SMALL_FAMILIES.has(family):
				# No 555: sized like the steady jobs (the tier's level window still applies).
				var want := balance.gen_value(balance.analog_boss_parts, tier) if boss else rng.randi_range(
					balance.gen_value(balance.analog_parts_min, tier), balance.gen_value(balance.analog_parts_max, tier))
				job = _try_timing(family, tier, boss, want, allow_repeat)
			else:
				var want := balance.gen_value(balance.analog_boss_parts, tier) if boss else rng.randi_range(
					balance.gen_value(balance.analog_parts_min, tier), balance.gen_value(balance.analog_parts_max, tier))
				job = _try_family(family, tier, boss, want, allow_repeat)
			if job != null:
				return job
	return null


## A timed job from `families`, or null.
func _generate_timed(families: Array[String], tier: int, boss: bool) -> JobDef:
	if families.is_empty():
		return null
	for allow_repeat: bool in [false, true]:
		for attempt in 200:
			var family: String = families[rng.randi_range(0, families.size() - 1)]
			var want := -1
			if not FREE_SIZE_FAMILIES.has(family):
				var small := SMALL_FAMILIES.has(family)
				want = balance.gen_value(balance.analog_boss_parts if small else balance.timing_boss_parts, tier) if boss \
					else rng.randi_range(balance.gen_value(balance.analog_parts_min if small else balance.timing_parts_min, tier),
						balance.gen_value(balance.analog_parts_max if small else balance.timing_parts_max, tier))
			var job := _try_timing(family, tier, boss, want, allow_repeat)
			if job != null:
				return job
	return null


## The tier's timed families (balance.timing_families, or digital_timing_families
## in Digital), whatever the player owns (user decision).
func tier_families(tier: int) -> Array[String]:
	var out: Array[String] = []
	var table := balance.digital_timing_families if timed_mode == "digital" else balance.timing_families
	for f: String in table[clampi(tier - 1, 0, table.size() - 1)].split(","):
		out.append(f.strip_edges())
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
		"coil":
			plan = _plan_coil(v, tier)
		"psu":
			plan = _plan_psu(tier)
		"psu_zener":
			plan = _plan_psu_zener(tier)
	if plan.is_empty() or (want >= 0 and int(plan["parts"]) != want):
		return null
	var key := "%s|%s|%s" % [family, v, plan["key"]]
	if _used.has(key) and not allow_repeat:
		return null
	plan["family"] = family
	var job := _make_timing_job(tier, boss, v, plan)
	if not _in_window(job):
		return null
	_used[key] = true
	return job


# --- Families ----------------------------------------------------------------------
# Plans as in AnalogJobGenerator, plus "duration" (seconds a test runs). Extra build
# entries: ["cap", a, b, farads], ["555", dis, thr, trg, vcc, gnd, out],
# ["dff", d, clk, q, qn], ["counter", clk, q0, q1, q2, q3]. Optional "fastest": the
# highest rate (Hz) any trace switches at, so the time step is fine enough for it.
# Coil and power supply entries: ["coil", a, b, henries], ["diode", a, k],
# ["npn", b, c, e], ["xfmr", p1, p2, s1, s2, secondary volts], ["zener", a, k, volts],
# ["load", a, b, ohms, label]; node "s" is SIG, "L" the mains line. Optional "dt"
# (fixed time step), "mains" (true: mains instead of the battery) with "scale".
# Power supply families: _plan_psu, _plan_psu_zener (and their "dc" checks).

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


## Flyback coil (user decision: what inductors are for): a relay coil switched from
## SIG. While the SIG pulse is on the coil must draw a current window, after it the
## coil must let go, and nothing may burn. SIG is too weak to drive the coil (its
## internal resistance), so an NPN switches it; switching a coil off spikes the
## transistor past its max_voltage (TransientSolver's kick look) unless a flyback
## diode across the coil carries the current on. Minimal build: + -> resistors ->
## coil -> collector, the diode across the coil (anode at the collector), B on SIG,
## E to ground. The coil's value hardly matters (it only sets a ms-quick rise).
func _plan_coil(v: float, tier: int) -> Dictionary:
	var npn := PartLibrary.get_def("npn")
	var sig := PartLibrary.get_def("signal")
	var coil := PartLibrary.get_def(COIL_ID)
	var high := balance.analog_signal_high
	var width := balance.gen_float(balance.coil_window_ma, tier) / 1000.0
	var center := snappedf(rng.randf_range(balance.coil_ma_min / 1000.0 + width / 2.0,
		balance.coil_ma_max / 1000.0 - width / 2.0), 0.0005)
	var lo := center - width / 2.0
	var hi := center + width / 2.0
	# SIG straight into the base must saturate the transistor at the top of the window.
	var ib := (high - npn.forward_voltage) / (sig.series_resistance + npn.series_resistance)
	if npn.gain * ib < hi:
		return {}
	# Saturated: I = (V - Vsat) / (R + winding + Rsat). Without a resistor it must
	# draw too much, so the resistor network is needed.
	var head := v - npn.saturation_voltage
	var extra := coil.series_resistance + AnalogSolver.SAT_RESISTANCE
	if head / extra <= hi:
		return {}
	var r := _find_range(head / hi - extra, head / lo - extra)
	if r.is_empty():
		return {}
	var henries: float = coil.values[rng.randi_range(0, coil.values.size() - 1)]
	var t_on := balance.coil_pulse_on
	var t_off := snappedf(t_on + rng.randf_range(balance.coil_hold_min, balance.coil_hold_max), 0.1)
	return {"parts": int(r["k"]) + 3, "active": ["npn", COIL_ID, "diode"], "signal": [0.0, high],
		"pulse": [t_on, t_off], "leds": [], "probes": [],
		"build": [["r", "+", "a", r["recipe"]], ["coil", "a", "c", henries], ["diode", "c", "a"], ["npn", "s", "c", "0"]],
		"checks": [{"kind": "coil", "min": lo, "max": hi, "off_max": balance.analog_off_ma / 1000.0,
			"t_on": t_on, "t_off": t_off}],
		"duration": t_off + balance.coil_tail, "key": "coil%.4f/%.1f" % [center, t_off]}


## Power supply (user decision: with a transformer, on 50 Hz mains): the job's MAINS
## feeds a transformer the player places; a diode rectifies its secondary and
## capacitors in parallel smooth it into the fixed LOAD. OUT must average a voltage
## and ripple less than a limit once settled. Minimal build: transformer (P1 on L,
## P2 on N, S2 grounded), S1 -> diode -> OUT, `m` capacitors OUT -> ground. The
## targets are read off the simulated minimal build; with m > 1 the job is only
## dealt if m − 1 of the biggest capacitor can't pass.
## TODO(design): a bridge rectifier halves the ripple but costs three more diodes
## than a second capacitor does, so it is never the minimal build; it still passes.
func _plan_psu(tier: int) -> Dictionary:
	var xf := PartLibrary.get_def("transformer")
	var cap := PartLibrary.get_def(CAP_ID)
	var counts: Array[int] = []
	for m in range(1, PSU_MAX_CAPS + 1):
		if _level_fits(_effort_of(["transformer", "diode"]) + m):
			counts.append(m)
	if counts.is_empty():
		return {}
	var m := counts[rng.randi_range(0, counts.size() - 1)]
	var vs: float = xf.values[rng.randi_range(0, xf.values.size() - 1)]
	var load := float(balance.psu_loads[rng.randi_range(0, balance.psu_loads.size() - 1)])
	var cmax: float = cap.values[cap.values.size() - 1]
	var c: float = cmax if m > 1 else cap.values[rng.randi_range(0, cap.values.size() - 1)]
	# Skip capacitors far too small before simulating: ripple ~ I / (f C).
	var hz := PartLibrary.get_def("mains").frequency
	if _psu_peak(vs) / load / (hz * c * m) > balance.psu_ripple_share * _psu_peak(vs):
		return {}
	var check := _psu_check(_psu_build(vs, m, c, load, {}), tier, 0.0)
	if check.is_empty():
		return {}
	if m > 1 and _psu_passes(_psu_build(vs, m - 1, cmax, load, {}), check):
		return {}
	var active: Array[String] = ["transformer", "diode"]
	for i in m:
		active.append(CAP_ID)
	return _psu_plan(_psu_build(vs, m, c, load, {}), check, active, vs, load, "psu%s/%d/%s/%d" % [vs, m, c, load])


## Regulated power supply: as _plan_psu with one capacitor, then a series resistor
## and a Zener (cathode on OUT) hold OUT at the Zener's voltage with far less ripple.
## Only dealt if no plain supply (any transformer, PSU_MAX_CAPS of the biggest
## capacitor) passes.
func _plan_psu_zener(tier: int) -> Dictionary:
	var xf := PartLibrary.get_def("transformer")
	var cap := PartLibrary.get_def(CAP_ID)
	var zd := PartLibrary.get_def("zener")
	var vz: float = zd.values[rng.randi_range(0, zd.values.size() - 1)]
	var load := float(balance.psu_loads[rng.randi_range(0, balance.psu_loads.size() - 1)])
	var fits: Array[float] = []
	for value: float in xf.values:
		if _psu_peak(value) >= vz + 3.0:
			fits.append(value)
	if fits.is_empty():
		return {}
	var vs: float = fits[rng.randi_range(0, fits.size() - 1)]
	var c: float = cap.values[rng.randi_range(0, cap.values.size() - 1)]
	# The series resistor: the Zener's share of the current in its window, from the
	# capacitor's rough level.
	var drop := 0.9 * _psu_peak(vs) - vz
	var il := vz / load
	var r := _find_range(drop / (il + balance.psu_zener_ma_max / 1000.0), drop / (il + balance.psu_zener_ma_min / 1000.0))
	if r.is_empty():
		return {}
	var active: Array[String] = ["transformer", "diode", CAP_ID, "zener"]
	if not _level_fits(_effort_of(active) + int(r["k"])):
		return {}
	var reg := {"recipe": r["recipe"], "vz": vz}
	var check := _psu_check(_psu_build(vs, 1, c, load, reg), tier, vz)
	if check.is_empty():
		return {}
	var cmax: float = cap.values[cap.values.size() - 1]
	for value: float in xf.values:
		if absf(_psu_peak(value) - float(check["target"])) < float(check["tol"]) + 3.0:
			if _psu_passes(_psu_build(value, PSU_MAX_CAPS, cmax, load, {}), check):
				return {}
	return _psu_plan(_psu_build(vs, 1, c, load, reg), check, active, vs, load,
		"psuz%s/%s/%s/%d/%s" % [vs, vz, c, load, r["recipe"]])


## A power supply build: transformer on the mains, S2 grounded, S1 -> diode -> "u",
## `m` capacitors "u" -> ground; regulated (reg {"recipe", "vz"}): resistors "u" ->
## "o" and a Zener "o" -> ground; else "u" is OUT. LOAD and the OUT probe on "o".
static func _psu_build(vs: float, m: int, c: float, load: float, reg: Dictionary) -> Array:
	var out := "o" if not reg.is_empty() else "u"
	var build: Array = [["xfmr", "L", "0", "a", "0", vs], ["diode", "a", "u"]]
	for i in m:
		build.append(["cap", "u", "0", c])
	if not reg.is_empty():
		build.append(["r", "u", "o", reg["recipe"]])
		build.append(["zener", "0", "o", float(reg["vz"])])
	build.append(["load", out, "0", load, LOAD_LABEL])
	build.append(["probe", out, "", "OUT"])
	return build


## The dc check the minimal build `build` sets: its settled average (snapped) as the
## target and its ripple (with psu_ripple_margin) as the limit; {} if it burns
## something, the ripple is too big a share of the average, or (vz > 0) the Zener
## isn't holding OUT near vz.
func _psu_check(build: Array, tier: int, vz: float) -> Dictionary:
	var dm := _psu_measure(build)
	if dm["burnt"]:
		return {}
	var avg := float(dm["value"])
	if avg <= 0.5 or (vz > 0.0 and absf(avg - vz) > 0.4):
		return {}
	var ripple := maxf(ceilf(float(dm["ripple"]) * balance.psu_ripple_margin * 20.0) / 20.0, 0.05)
	if ripple > balance.psu_ripple_share * avg:
		return {}
	return {"kind": "dc", "probe": "OUT", "target": snappedf(avg, 0.1), "tol": balance.gen_float(balance.psu_volt_tol, tier),
		"ripple": ripple, "t_from": balance.psu_settle}


func _psu_passes(build: Array, check: Dictionary) -> bool:
	var dm := _psu_measure(build)
	if dm["burnt"]:
		return false
	return absf(float(dm["value"]) - float(check["target"])) <= float(check["tol"]) + 1e-9 \
		and float(dm["ripple"]) <= float(check["ripple"]) + 1e-9


## Simulated power supply builds: "build|duration|dt|settle" -> {"value", "ripple",
## "burnt"}. Shared by every generator (the same build always runs the same).
static var _psu_cache: Dictionary = {}


## A build's settled average and ripple at OUT (dc_measure), and whether it burns.
func _psu_measure(build: Array) -> Dictionary:
	var key := "%s|%s|%s|%s" % [var_to_str(build), balance.psu_duration, _psu_dt(), balance.psu_settle]
	if _psu_cache.has(key):
		return _psu_cache[key]
	var rd := _psu_run(build)
	var probe := {"kind": "dc", "probe": "OUT", "target": 0.0, "tol": INF, "ripple": INF, "t_from": balance.psu_settle}
	var dm := SpecChecker.dc_measure(probe, (rd["probes"] as Dictionary).get("OUT", PackedFloat64Array()), _psu_dt())
	var out := {"value": dm["value"], "ripple": dm["ripple"], "burnt": not (rd["burnt"] as Array).is_empty()}
	_psu_cache[key] = out
	return out


func _psu_plan(build: Array, check: Dictionary, active: Array[String], vs: float, load: float, key: String) -> Dictionary:
	var parts := active.size()
	for b: Array in build:
		if b[0] == "r":
			parts += _recipe_count(b[3])
	return {"parts": parts, "active": active, "mains": true, "scale": ceilf(_psu_peak(vs) + 1.0),
		"leds": [], "probes": ["OUT"], "load": load, "build": build, "checks": [check],
		"duration": balance.psu_duration, "dt": _psu_dt(), "key": key}


## Runs a power supply build on the mains (like timing_readings).
func _psu_run(build: Array) -> Dictionary:
	var job := JobDef.new()
	job.spec = {"supply": 0.0, "mains": {"volts": balance.mains_volts, "hz": PartLibrary.get_def("mains").frequency},
		"duration": balance.psu_duration, "dt": _psu_dt()}
	job.set_meta("timing_reference", build)
	return timing_readings(job)


func _psu_dt() -> float:
	return 1.0 / (PartLibrary.get_def("mains").frequency * balance.psu_steps_per_cycle)


## A secondary's peak volts less one diode drop (at the mains' rated volts).
func _psu_peak(vs: float) -> float:
	var xf := PartLibrary.get_def("transformer")
	return vs * balance.mains_volts / xf.primary_voltage * sqrt(2.0) - PartLibrary.get_def("diode").forward_voltage


## Difficulty effort of a minimal build's parts (JobDef.effort, without resistors).
func _effort_of(parts: Array) -> int:
	var e := 0
	for id: String in parts:
		e += 2 if balance.difficulty_heavy_parts.has(id) else 1
	return e


## True if a job of this effort (steady-job scale, as JobDef.get_difficulty uses for
## timed jobs without a 555) is in the difficulty window generate() deals at.
func _level_fits(effort: int) -> bool:
	if _level_window.is_empty():
		return true
	return JobDef.level_of(effort, balance.difficulty_steps_for("analog")) >= _level_window[0] \
		and JobDef.level_of(effort, balance.difficulty_steps_for("analog")) <= _level_window[1]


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
	# A family with its own flavor already got it in _make_analog_job.
	if not flavor.timing_templates.is_empty() and flavor.for_family(str(plan.get("family", ""))).is_empty():
		var redo := _new_job(tier, boss, flavor.timing_templates)
		job.id = redo.id
		job.title = redo.title
		job.client_text = redo.client_text
	job.spec_type = "waveform"
	if plan.has("pulse"):
		# SIG off, on from pulse[0], off again from pulse[1] (SpecChecker.signal_schedule).
		(job.spec["signal"] as Dictionary)["pulse"] = plan["pulse"]
	# A fixed time step (power supplies) keeps its exact duration: whole mains cycles.
	var duration := float(plan["duration"]) if plan.has("dt") else snappedf(float(plan["duration"]), 0.1)
	job.spec["duration"] = duration
	if plan.has("dt"):
		job.spec["dt"] = float(plan["dt"])
	# timing_steps over the run, finer if a fast trace needs it (timing_steps_per_period
	# for each cycle of the fastest), but never more than timing_max_steps.
	var dt := duration / balance.timing_steps
	if plan.has("fastest"):
		dt = minf(dt, 1.0 / (float(plan["fastest"]) * balance.timing_steps_per_period))
	if not plan.has("dt"):
		job.spec["dt"] = maxf(dt, duration / balance.timing_max_steps)
	job.base_chips = balance.gen_value(balance.timing_base_chips, tier)
	job.base_mult = balance.gen_value(balance.timing_base_mult, tier)
	# _make_analog_job counts resistors and plan "active"; capacitors and the 555
	# are in "active".
	job.remove_meta("analog_reference")
	job.set_meta("timing_reference", plan["build"])
	if job.reference_parts.has(TIMER_ID):
		# User decision: Digital's clocked jobs come with the 555 on the canvas, so
		# they read as chip jobs (not Analog's RC jobs); the player wires it and picks
		# its resistors and capacitor. It is still part of the work ("build": true,
		# JobDef.effort), but not a card to own, place or count against par.
		var parts := Array(job.reference_parts)
		parts.erase(TIMER_ID)
		job.reference_parts = PackedStringArray(parts)
		job.par_parts = parts.size() + balance.gen_par_slack
		job.fixed_parts.append({"part": TIMER_ID, "pos": TIMER_POS, "label": "", "build": true})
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
	if job.spec.has("mains"):
		# Power supplies: mains between "L" and the reference.
		circuit.add("mains", node.call("L"), -1, float(job.spec["mains"]["volts"]), PartLibrary.get_def("mains"), 0)
	else:
		circuit.add("battery", node.call("+"), -1, float(job.spec["supply"]), PartLibrary.get_def("battery"), 0)
	var res_def := PartLibrary.get_def("resistor")
	var led_ids: Dictionary = {}
	var probes: Dictionary = {}
	var coil_id := -1
	var next_id := 1
	# A pulsed signal source on node "s", following the spec's schedule.
	var sources: Array = []
	var schedule := SpecChecker.signal_schedule(job.spec)
	if not schedule.is_empty():
		var src := circuit.add("source", node.call("s"), -1, 0.0, PartLibrary.get_def("signal"), next_id)
		sources.append([src, schedule.values()[0]])
		next_id += 1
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
			"coil":
				coil_id = next_id
				circuit.add("inductor", node.call(b[1]), node.call(b[2]), float(b[3]), PartLibrary.get_def(COIL_ID), next_id)
				next_id += 1
			"diode":
				circuit.add("diode", node.call(b[1]), node.call(b[2]), 0.0, PartLibrary.get_def("diode"), next_id)
				next_id += 1
			"xfmr":
				var xp := PackedInt32Array([node.call(b[1]), node.call(b[2]), node.call(b[3]), node.call(b[4])])
				var xf := circuit.add("transformer", xp[0], xp[1], float(b[5]), PartLibrary.get_def("transformer"), next_id, xp[2])
				xf.pins = xp
				next_id += 1
			"zener":
				circuit.add("zener", node.call(b[1]), node.call(b[2]), float(b[3]), PartLibrary.get_def("zener"), next_id)
				next_id += 1
			"load":
				circuit.add("resistor", node.call(b[1]), node.call(b[2]), float(b[3]), res_def, next_id)
				next_id += 1
			"npn":
				circuit.add("npn", node.call(b[1]), node.call(b[2]), 0.0, PartLibrary.get_def("npn"), next_id, node.call(b[3]))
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
			"mcu":
				# ["mcu", sketch, P0 node .. P5 node]
				var mcu_pins := PackedInt32Array()
				for k in range(2, b.size()):
					mcu_pins.append(node.call(b[k]))
				var mcu := circuit.add("mcu", mcu_pins[0], mcu_pins[1], 0.0, PartLibrary.get_def("mcu"), next_id)
				mcu.pins = mcu_pins
				AnalogSolver.attach_chip(mcu, str(b[1]))
				next_id += 1
			"probe":
				probes[b[3]] = node.call(b[1])
	var tr := TransientSolver.run_circuit(circuit, float(job.spec["duration"]), float(job.spec["dt"]), sources)
	var readings := {"transient": tr, "leds": {}, "probes": {}, "burnt": [], "coil": PackedFloat64Array(), "kicked": []}
	for label: String in led_ids:
		readings["leds"][label] = tr.current_series(led_ids[label])
	for label: String in probes:
		readings["probes"][label] = tr.node_series(probes[label])
	if coil_id >= 0:
		var wave := tr.current_series(coil_id)
		for k in wave.size():
			wave[k] = absf(wave[k])
		readings["coil"] = wave
	var burnt: Array[int] = []
	for id: int in tr.burnt:
		burnt.append(id)
	readings["burnt"] = burnt
	var kicked: Array[int] = []
	for id: int in tr.kicked:
		kicked.append(id)
	readings["kicked"] = kicked
	return readings
