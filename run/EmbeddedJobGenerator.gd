class_name EmbeddedJobGenerator
extends HybridJobGenerator
## Embedded mode (user decision: unlocked by winning Hybrid): every job comes with a
## microcontroller on the canvas (fixed, "build": true, like Digital's 555) that the
## player programs in C (CCompiler) and wires to the client's LEDs, switches and
## loads with resistors and transistors from the deck.
##
## Families:
## - blink: the LED blinks at a rate (and, from balance.embedded_duty_tier, an on
##   share) in a window. Timed (waveform spec).
## - switch_led / switch_leds: one or two LEDs, each lit in a current window by a
##   function of switches A and B (spec "logic" rows, as in Hybrid).
## - sensor: a function of switch A and "SIG is high"; SIG's two levels sit on the
##   same side of half the battery, so digitalRead can't tell them apart: analogRead.
## - traffic: three lights (RED, AMBER, GREEN) take turns, each for its own time:
##   the order, and RED's and GREEN's rate and on share. Timed.
## - dimmer: switch A off = the LED dimmed to a PWM level of its full current, on =
##   full: one resistor can't give both, so analogWrite does.
## - thermostat: SIG (a temperature sensor) steps cold, mid, hot, mid, cold; the HEAT
##   LED comes on when cold, goes off when hot and holds its state at mid, so the
##   sketch must remember (a global). Timed, SIG on a schedule, a "state" check.
## - driver: a function of A and B switches a LOAD a pin can't drive (it burns): a
##   base resistor and an NPN.
## Every job keeps the sketch that solves it (meta "embedded_sketch"); its tokens are
## the job's code par (JobDef.par_tokens) and count toward difficulty
## (balance.embedded_tokens_per_effort, own scale embedded_difficulty_steps). Each
## job is checked against its own reference build before it is dealt.
# TODO(design): par sketches are hand-written per family, not searched: a shorter
# sketch (e.g. millis() arithmetic for a blink) beats par, which only scores more.

const EMBEDDED_FAMILIES: Array[String] = ["blink", "switch_led", "switch_leds", "sensor", "traffic", "driver", "dimmer", "thermostat"]
const MCU_ID := "mcu"
const MCU_POS := Vector2i(12, 6)
## The reference wiring: switches on P0 and P1, outputs on P3, P4, P5.
const OUT_PINS: Array[int] = [3, 4, 5]
const E_LED_POS := [Vector2i(24, 4), Vector2i(24, 9), Vector2i(24, 14)]
const TRAFFIC_LABELS: Array[String] = ["RED", "AMBER", "GREEN"]
## A C condition for every function of two inputs that uses both: `%s` = A's and
## B's readings. Bit r of the key = the output with A = r >> 1, B = r & 1 (the rows'
## order, JobGenerator.input_bit).
const EXPRS := {8: "%s && %s", 14: "%s || %s", 6: "%s != %s", 9: "%s == %s",
	7: "!(%s && %s)", 1: "!(%s || %s)", 4: "%s > %s", 2: "%s < %s", 13: "%s >= %s", 11: "%s <= %s"}


func _generate_any(tier: int, boss: bool) -> JobDef:
	var families := tier_families(tier)
	for allow_repeat: bool in [false, true]:
		for attempt in 200:
			var family: String = families[rng.randi_range(0, families.size() - 1)]
			var job := _try_embedded(family, tier, boss, allow_repeat)
			if job != null:
				return job
	return null


## The tier's families (balance.embedded_families).
func tier_families(tier: int) -> Array[String]:
	var out: Array[String] = []
	var table := balance.embedded_families
	for f: String in table[clampi(tier - 1, 0, table.size() - 1)].split(","):
		out.append(f.strip_edges())
	return out


func _try_embedded(family: String, tier: int, boss: bool, allow_repeat: bool) -> JobDef:
	var v := balance.embedded_supply
	var plan: Dictionary = {}
	match family:
		"blink":
			plan = _plan_blink(v, tier)
		"switch_led":
			plan = _plan_switch_leds(v, tier, 1)
		"switch_leds":
			plan = _plan_switch_leds(v, tier, 2)
		"sensor":
			plan = _plan_sensor(v, tier)
		"traffic":
			plan = _plan_traffic(v, tier)
		"driver":
			plan = _plan_driver(v, tier)
		"dimmer":
			plan = _plan_dimmer(v, tier)
		"thermostat":
			plan = _plan_thermostat(v, tier)
	if plan.is_empty() or (plan["parts"] as Array).size() > balance.hand_size:
		return null
	var key := "%s|%s" % [family, plan["key"]]
	if _used.has(key) and not allow_repeat:
		return null
	plan["family"] = family
	var job := _make_embedded_job(tier, boss, v, plan)
	if job == null or not _in_window(job):
		return null
	# Last (it runs the circuit): the reference build must meet its own spec.
	var res := reference_result(job)
	if not res.passed:
		push_error("EmbeddedJobGenerator: %s's own build fails: %s %s" % [family, res.message, job.get_meta("embedded_sketch")])
		return null
	_used[key] = true
	return job


# --- Pieces ---------------------------------------------------------------------------

## The chip entry of a build: P0, P1 on the given input nodes, P2..P5 on "p2".."p5".
static func _chip(sketch: String, in0: String = "p0", in1: String = "p1") -> Array:
	return ["mcu", sketch, in0, in1, "p2", "p3", "p4", "p5"]


## An LED `label` from pin node `pin` through a resistor network, its current in a
## window (lit: (V - Vf) / (R + LED R + the pin's 50 ohms)). Adds build and parts;
## returns the window, or {} if no network fits.
func _pin_led(pin: String, label: String, v: float, tier: int, plan: Dictionary) -> Dictionary:
	var w := _led_window(tier)
	var head := v - _led.forward_voltage
	var extra := _led.series_resistance + AnalogSolver.DIGITAL_OUT_R
	var r := _find_range(head / float(w["hi"]) - extra, head / float(w["lo"]) - extra)
	if r.is_empty():
		return {}
	var mid := "x" + label
	(plan["build"] as Array).append(["r", pin, mid, r["recipe"]])
	(plan["build"] as Array).append(["led", mid, "0", label])
	for i in _recipe_count(r["recipe"]):
		(plan["parts"] as Array).append("resistor")
	(plan["leds"] as Array).append(label)
	return w


## Checks: LED `label` in window `w` in the rows where `f` is 1, dark in the others.
func _row_led_checks(f: int, label: String, w: Dictionary, plan: Dictionary) -> void:
	var off := balance.analog_off_ma / 1000.0
	for row in 4:
		if (f >> row) & 1 == 1:
			(plan["checks"] as Array).append({"kind": "led", "led": label, "min": w["lo"], "max": w["hi"], "level": row})
		else:
			(plan["checks"] as Array).append({"kind": "led", "led": label, "min": 0.0, "max": off, "level": row, "off": true})


func _random_expr_func(avoid: Array[int] = []) -> int:
	var options: Array[int] = []
	for f: int in EXPRS:
		if not avoid.has(f):
			options.append(f)
	return options[rng.randi_range(0, options.size() - 1)]


static func _write(pin: int, value: String) -> String:
	return "\tdigitalWrite(%d, %s);\n" % [pin, value]


static func _sketch(body: String) -> String:
	return "void loop() {\n%s}\n" % body


# --- Families -------------------------------------------------------------------------

func _plan_switch_leds(v: float, tier: int, count: int) -> Dictionary:
	var plan := _new_plan(LOGIC_INPUTS, _logic_rows(v))
	var used: Array[int] = []
	var body := ""
	for k in count:
		var f := _random_expr_func(used)
		used.append(f)
		var label := "LED" if count == 1 else H_LED_LABELS[k]
		var w := _pin_led("p%d" % OUT_PINS[k], label, v, tier, plan)
		if w.is_empty():
			return {}
		_row_led_checks(f, label, w, plan)
		body += _write(OUT_PINS[k], str(EXPRS[f]) % ["digitalRead(0)", "digitalRead(1)"])
		plan["key"] = str(plan["key"]) + "|%d%.4f" % [f, float(w["center"])]
	plan["sketch"] = _sketch(body)
	(plan["build"] as Array).append(_chip(plan["sketch"], "in:A", "in:B"))
	return plan


## SIG at two levels on one side of half the battery and switch A; the LED follows a
## function of A and "SIG is high" (analogRead past the middle of the two levels).
func _plan_sensor(v: float, tier: int) -> Dictionary:
	var gap := balance.embedded_sensor_gap
	var half := v / 2.0
	var s_lo := 0.0
	if rng.randi_range(0, 1) == 0:
		s_lo = snappedf(rng.randf_range(0.5, maxf(0.5, half - 0.25 - gap)), 0.5)
	else:
		s_lo = snappedf(rng.randf_range(half + 0.25, maxf(half + 0.25, v - 0.5 - gap)), 0.5)
	var s_hi := s_lo + gap
	if (s_lo < half) != (s_hi < half) or s_hi > v - 0.25:
		return {}
	var rows: Array = []
	for r in 4:
		rows.append([v * JobGenerator.input_bit(r, 0, 2), s_hi if JobGenerator.input_bit(r, 1, 2) == 1 else s_lo])
	var plan := _new_plan(["A", SIGNAL_LABEL], rows)
	plan["analog_inputs"] = [SIGNAL_LABEL]
	var f := _random_expr_func()
	var w := _pin_led("p3", "LED", v, tier, plan)
	if w.is_empty():
		return {}
	_row_led_checks(f, "LED", w, plan)
	var counts := roundi((s_lo + s_hi) / 2.0 / v * 1023.0)
	plan["sketch"] = _sketch(_write(3, str(EXPRS[f]) % ["digitalRead(0)", "(analogRead(1) > %d)" % counts]))
	(plan["build"] as Array).append(_chip(plan["sketch"], "in:A", "in:" + SIGNAL_LABEL))
	plan["key"] = "%.1f|%d|%.4f" % [s_lo, f, float(w["center"])]
	return plan


## A function of A and B switches the LOAD through a base resistor and an NPN (a pin
## alone would burn).
func _plan_driver(v: float, tier: int) -> Dictionary:
	var npn := PartLibrary.get_def("npn")
	var chip := PartLibrary.get_def(MCU_ID)
	var load := _pick_load()
	var ic := (v - npn.saturation_voltage) / (load + AnalogSolver.SAT_RESISTANCE)
	if v / (load + AnalogSolver.DIGITAL_OUT_R) <= chip.max_current or ic > npn.max_current:
		return {}
	var base_extra := AnalogSolver.DIGITAL_OUT_R + npn.series_resistance
	var head := v - npn.forward_voltage
	var r := _find_range(head / chip.max_current - base_extra,
		head * npn.gain / (ic * balance.hybrid_drive_margin) - base_extra)
	if r.is_empty():
		return {}
	var f := _random_expr_func()
	var plan := _new_plan(LOGIC_INPUTS, _logic_rows(v))
	var build: Array = plan["build"]
	build.append(["r", "p3", "b", r["recipe"]])
	for i in _recipe_count(r["recipe"]):
		(plan["parts"] as Array).append("resistor")
	build.append(["npn", "b", "c", "0"])
	(plan["parts"] as Array).append("npn")
	build.append(["load", "+", "c", load, LOAD_LABEL])
	plan["load"] = load
	var p := ic * ic * load
	var tol := balance.gen_float(balance.analog_power_tol, tier)
	for row in 4:
		if (f >> row) & 1 == 1:
			(plan["checks"] as Array).append({"kind": "power", "load": LOAD_LABEL, "min": p * (1.0 - tol),
				"max": p * (1.0 + tol), "level": row})
		else:
			(plan["checks"] as Array).append({"kind": "power", "load": LOAD_LABEL, "min": 0.0,
				"max": balance.hybrid_off_watts, "level": row, "off": true})
	plan["sketch"] = _sketch(_write(3, str(EXPRS[f]) % ["digitalRead(0)", "digitalRead(1)"]))
	build.append(_chip(plan["sketch"], "in:A", "in:B"))
	plan["key"] = "%d|%s" % [f, load]
	return plan


## The LED blinks at a rate (and from embedded_duty_tier an on share) in a window.
func _plan_blink(v: float, tier: int) -> Dictionary:
	var rates := balance.embedded_blink_rates
	var f := float(rates[rng.randi_range(0, rates.size() - 1)])
	var duty := 0.5
	var check := {"kind": "blink", "led": "LED", "f_min": f * (1.0 - balance.embedded_blink_tol),
		"f_max": f * (1.0 + balance.embedded_blink_tol)}
	if tier >= balance.embedded_duty_tier:
		var choices := balance.embedded_duty_choices
		duty = float(choices[rng.randi_range(0, choices.size() - 1)])
		check["duty_min"] = duty - balance.embedded_duty_tol
		check["duty_max"] = duty + balance.embedded_duty_tol
	var period := roundi(1000.0 / f)
	var on := roundi(period * duty)
	var plan := _new_plan([], [])
	if _pin_led("p3", "LED", v, tier, plan).is_empty():
		return {}
	plan["checks"] = [check]
	plan["sketch"] = _sketch(_write(3, "HIGH") + "\tdelay(%d);\n" % on + _write(3, "LOW") + "\tdelay(%d);\n" % (period - on))
	(plan["build"] as Array).append(_chip(plan["sketch"]))
	plan["timed"] = true
	plan["slowest"] = f * (1.0 - balance.embedded_blink_tol)
	plan["fastest"] = f / minf(duty, 1.0 - duty) / 2.0
	plan["key"] = "%s|%s" % [f, duty]
	return plan


## RED, AMBER, GREEN take turns, each on for its own time.
func _plan_traffic(v: float, tier: int) -> Dictionary:
	var steps := balance.embedded_step_ms
	var ms: Array[int] = []
	for k in 3:
		ms.append(int(steps[rng.randi_range(0, steps.size() - 1)]))
	var period := ms[0] + ms[1] + ms[2]
	var f := 1000.0 / period
	var plan := _new_plan([], [])
	var body := ""
	for k in 3:
		if _pin_led("p%d" % OUT_PINS[k], TRAFFIC_LABELS[k], v, tier, plan).is_empty():
			return {}
		body += _write(OUT_PINS[k], "HIGH") + "\tdelay(%d);\n" % ms[k] + _write(OUT_PINS[k], "LOW")
	var checks: Array = [{"kind": "order", "leds": TRAFFIC_LABELS.duplicate()}]
	for k: int in [0, 2]:
		var c := {"kind": "blink", "led": TRAFFIC_LABELS[k], "f_min": f * (1.0 - balance.embedded_blink_tol),
			"f_max": f * (1.0 + balance.embedded_blink_tol)}
		if tier >= balance.embedded_duty_tier:
			var d := float(ms[k]) / period
			c["duty_min"] = d - balance.embedded_duty_tol
			c["duty_max"] = d + balance.embedded_duty_tol
		checks.append(c)
	plan["checks"] = checks
	plan["sketch"] = _sketch(body)
	(plan["build"] as Array).append(_chip(plan["sketch"]))
	plan["timed"] = true
	plan["slowest"] = f * (1.0 - balance.embedded_blink_tol)
	plan["fastest"] = 1000.0 / mini(ms[0], mini(ms[1], ms[2])) / 2.0
	plan["key"] = "%d,%d,%d" % [ms[0], ms[1], ms[2]]
	return plan



## Switch A off: the LED at a PWM level of its full current; on: full. One resistor
## sets the full current, analogWrite the dim share.
func _plan_dimmer(v: float, tier: int) -> Dictionary:
	var levels := balance.embedded_dim_levels
	var level := int(levels[rng.randi_range(0, levels.size() - 1)])
	var share := level / 255.0
	var plan := _new_plan(["A"], [[0.0], [v]])
	var w := _pin_led("p3", "LED", v, tier, plan)
	if w.is_empty():
		return {}
	var lo := float(w["lo"])
	var hi := float(w["hi"])
	# The dim window: the full window scaled by the share, at least embedded_dim_tol wide.
	var mid := (lo + hi) / 2.0 * share
	var half := maxf((hi - lo) / 2.0 * share, mid * balance.embedded_dim_tol)
	if mid + half >= lo:
		return {}  # dim and full must not overlap
	(plan["checks"] as Array).append({"kind": "led", "led": "LED", "min": mid - half, "max": mid + half, "level": 0})
	(plan["checks"] as Array).append({"kind": "led", "led": "LED", "min": lo, "max": hi, "level": 1})
	plan["sketch"] = _sketch("\tanalogWrite(3, %d + digitalRead(0) * %d);\n" % [level, 255 - level])
	(plan["build"] as Array).append(_chip(plan["sketch"], "in:A"))
	plan["key"] = "%d|%.4f" % [level, float(w["center"])]
	plan["code_effort"] = 2  # PWM
	return plan


## SIG steps cold, mid, hot, mid, cold (embedded_thermo_phase each); HEAT is on, on,
## off, off, on: at mid it keeps what it was doing.
func _plan_thermostat(v: float, tier: int) -> Dictionary:
	var cold := snappedf(rng.randf_range(0.1, 0.25) * v, 0.5)
	var hot := snappedf(rng.randf_range(0.75, 0.9) * v, 0.5)
	var mid := snappedf(rng.randf_range(0.4, 0.6) * v, 0.5)
	if not (cold < mid - 0.5 and mid < hot - 0.5 and cold > 0.0 and hot < v):
		return {}
	var plan := _new_plan([], [])
	var w := _pin_led("p3", "HEAT", v, tier, plan)
	if w.is_empty():
		return {}
	var ph := balance.embedded_thermo_phase
	var sig := [cold, mid, hot, mid, cold]
	var want := [true, true, false, false, true]
	var steps: Array = []
	var phases: Array = []
	for k in sig.size():
		steps.append([k * ph, sig[k]])
		phases.append([k * ph, (k + 1) * ph, want[k]])
	var dt := ph / balance.embedded_thermo_steps
	plan["checks"] = [{"kind": "state", "led": "HEAT", "phases": phases, "settle": dt * balance.embedded_thermo_settle_steps,
		"text": "COLD ON\nHOT OFF\nMID HOLDS"}]
	var lo_counts := roundi((cold + mid) / 2.0 / v * 1023.0)
	var hi_counts := roundi((mid + hot) / 2.0 / v * 1023.0)
	plan["sketch"] = "int heat;\n" + _sketch("\tint t = analogRead(0);\n\tif (t < %d) heat = 1;\n\tif (t > %d) heat = 0;\n" % [lo_counts, hi_counts] + _write(3, "heat"))
	(plan["build"] as Array).append(_chip(plan["sketch"], "s"))
	plan["timed"] = true
	plan["signal"] = {"label": SIGNAL_LABEL, "levels": [cold, mid, hot], "steps": steps}
	plan["duration"] = sig.size() * ph
	plan["dt"] = dt
	plan["key"] = "%.1f,%.1f,%.1f|%.4f" % [cold, mid, hot, float(w["center"])]
	plan["code_effort"] = 2  # it must remember its state
	return plan

# --- Job ----------------------------------------------------------------------------

func _make_embedded_job(tier: int, boss: bool, v: float, plan: Dictionary) -> JobDef:
	var job: JobDef
	if plan.get("timed", false):
		job = _new_job(tier, boss, flavor.timing_templates if not flavor.timing_templates.is_empty() else flavor.templates,
			str(plan["family"]))
		job.spec_type = "waveform"
		if plan.has("duration"):
			# A fixed run (the thermostat's SIG schedule).
			job.spec = {"supply": v, "checks": plan["checks"], "duration": float(plan["duration"]), "dt": float(plan["dt"])}
		else:
			# The first cycles plus balance.timing_cycles whole ones at the slowest rate allowed.
			var duration := snappedf((balance.timing_cycles + 2.0) / float(plan["slowest"]), 0.1)
			job.spec = {"supply": v, "checks": plan["checks"], "duration": duration,
				"dt": minf(duration / balance.embedded_steps, 1.0 / (float(plan["fastest"]) * 2.0 * balance.embedded_steps_per_phase))}
			job.spec["dt"] = maxf(float(job.spec["dt"]), duration / balance.timing_max_steps)
		var fixed: Array[Dictionary] = [{"part": "battery", "pos": BATTERY_POS, "label": "%dV" % roundi(v), "value": v}]
		if plan.has("signal"):
			# SIG follows its schedule (SpecChecker.signal_schedule); it starts at the first step.
			job.spec["signal"] = plan["signal"]
			var steps: Array = plan["signal"]["steps"]
			fixed.append({"part": "signal", "pos": H_INPUT_POS[0], "label": SIGNAL_LABEL, "value": float(steps[0][1])})
		var leds: Array = plan["leds"]
		for i in leds.size():
			fixed.append({"part": "led", "pos": E_LED_POS[i] if leds.size() > 2 else H_LED_POS[i], "label": leds[i]})
		job.fixed_parts = fixed
		var parts: Array[String] = []
		for id: String in plan["parts"]:
			parts.append(id)
		parts.sort()
		job.reference_parts = PackedStringArray(parts)
		job.par_parts = parts.size() + balance.gen_par_slack
		job.set_meta("timing_reference", plan["build"])
	else:
		job = _make_hybrid_job(tier, boss, v, plan)
	if plan.has("code_effort"):
		job.spec["code_effort"] = int(plan["code_effort"])
	job.base_chips = balance.gen_value(balance.embedded_base_chips, tier)
	job.base_mult = balance.gen_value(balance.embedded_base_mult, tier)
	# The chip comes with the job: the player wires and programs it (work, not a card).
	job.fixed_parts.append({"part": MCU_ID, "pos": MCU_POS, "label": "", "build": true})
	var sketch: String = plan["sketch"]
	var prog := CCompiler.compile(sketch)
	if not prog.ok:
		push_error("EmbeddedJobGenerator: %s's sketch doesn't compile: %s" % [plan["family"], prog.error])
		return null
	job.par_tokens = prog.size
	job.set_meta("embedded_sketch", sketch)
	if boss:
		# Penny Pincher in Embedded: no part and no token more than the reference.
		job.part_limit = job.par_parts
		job.token_limit = job.par_tokens
	return job


## The job's reference build (chip running its sketch) checked against its spec.
static func reference_result(job: JobDef) -> SpecResult:
	if job.spec_type == "waveform":
		return SpecChecker.check_waveform(job.spec, TimingJobGenerator.timing_readings(job))
	return SpecChecker.check_analog(job.spec, AnalogJobGenerator.reference_readings(job))
