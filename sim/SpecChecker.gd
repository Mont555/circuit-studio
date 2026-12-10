class_name SpecChecker
extends RefCounted
## Checks a netlist against a job spec (GDD "Simulation §5").


static func check_job(job: JobDef, netlist: Netlist) -> SpecResult:
	return check(job.spec_type, job.spec, netlist)


static func check(spec_type: String, spec: Dictionary, netlist: Netlist) -> SpecResult:
	match spec_type:
		"truth_table":
			return _check_truth_table(spec, netlist)
		"sequence":
			return _check_sequence(spec, netlist)
		"analog":
			return check_analog(spec, analog_readings(spec, netlist))
		"waveform":
			return check_waveform(spec, waveform_readings(spec, netlist))
	var r := SpecResult.new()
	r.message = "Spec type '%s' is not supported yet." % spec_type
	return r


## The net on display pin `pin_name` (sim_type "display": a 7-segment's "a".."g",
## a bar graph's "1".."4"), or -1 if no display has that pin. A job has at most one
## display.
static func display_net(netlist: Netlist, pin_name: String) -> int:
	for e: Dictionary in netlist.entries:
		if e["type"] != "display":
			continue
		var def: PartDef = e["def"]
		var i := def.pin_names.find(pin_name)
		if i >= 0:
			var pin_nets: Array[int] = e["pin_nets"]
			return pin_nets[i]
	return -1


## spec: {"inputs": ["A", "B"], "outputs": ["Y"], "rows": [[a, b, y], ...]}; a
## display job also has "display": {"part": id, "show": [what each row shows]} and
## the display's pin names as outputs.
static func _check_truth_table(spec: Dictionary, netlist: Netlist) -> SpecResult:
	var result := SpecResult.new()
	var in_labels: Array = spec.get("inputs", [])
	var out_labels: Array = spec.get("outputs", [])
	var rows: Array = spec.get("rows", [])
	if rows.is_empty() or out_labels.is_empty():
		result.message = "This job has no truth table."
		return result

	var out_nets: Array[int] = []
	# Display pins (7-segment, bar graph): a segment nothing drives is simply dark,
	# as on a real display, so it reads 0 instead of X.
	var dark_if_floating: Array[bool] = []
	for label: Variant in out_labels:
		var net := display_net(netlist, str(label))
		dark_if_floating.append(net >= 0)
		if net < 0:
			var e := netlist.find_terminal("output", str(label))
			if e.is_empty():
				result.message = "Output terminal %s is missing." % label
				return result
			var pin_nets: Array[int] = e["pin_nets"]
			net = pin_nets[0]
		out_nets.append(net)

	var ok_rows := 0
	var first_bad := -1
	for r in rows.size():
		var row: Array = rows[r]
		if row.size() != in_labels.size() + out_labels.size():
			push_error("SpecChecker: truth table row %d has the wrong length" % r)
			continue
		var inputs: Dictionary = {}
		for k in in_labels.size():
			inputs[str(in_labels[k])] = int(row[k])
		var sim := DigitalSolver.solve(netlist, inputs)

		# TODO(design): a short anywhere fails the row, even if outputs happen to be right.
		var ok := sim.settled and not sim.has_short()
		var expected: Array[int] = []
		var actual: Array[int] = []
		for k in out_labels.size():
			var want := int(row[in_labels.size() + k])
			var got := sim.value_of(out_nets[k])
			if got == DigitalSolver.X and dark_if_floating[k] and netlist.pins_on_net(out_nets[k]) <= 1:
				got = DigitalSolver.LOW
			expected.append(want)
			actual.append(got)
			if got != want:
				ok = false

		if not sim.settled:
			result.oscillating = true
		for net: int in sim.short_nets:
			if not result.short_nets.has(net):
				result.short_nets.append(net)
		if ok:
			ok_rows += 1
		elif first_bad < 0:
			first_bad = r
		result.rows.append({
			"inputs": inputs,
			"expected": expected,
			"actual": actual,
			"ok": ok,
			"settled": sim.settled,
			"short": sim.has_short(),
		})

	result.accuracy = float(ok_rows) / float(rows.size())
	result.passed = ok_rows == rows.size()
	if result.passed:
		result.message = "All %d rows match!" % rows.size()
	elif not result.short_nets.is_empty():
		result.message = "Short circuit! Two outputs are fighting over one wire."
	elif result.oscillating:
		result.message = "The circuit never settles: it's oscillating."
	else:
		result.message = "Row %d of the truth table is wrong." % (first_bad + 1)
	return result


# --- Sequence (clocked logic) -------------------------------------------------------

## spec: {"inputs": ["A"], "clock": "CLK", "outputs": ["Y"], "rows": [[a, y], ...]}.
## Each row is one tick of the clock: the inputs are set (CLK low) and the outputs
## read, then CLK rises and the flip-flops / counters clock (DigitalSolver.settle).
## Chips start at power-on (Q low, counter on Q0), so row 1 reads that state.
## Result rows are like a truth table's, so the spec panel reads them the same way.
static func _check_sequence(spec: Dictionary, netlist: Netlist) -> SpecResult:
	var result := SpecResult.new()
	var in_labels: Array = spec.get("inputs", [])
	var out_labels: Array = spec.get("outputs", [])
	var rows: Array = spec.get("rows", [])
	var clock := str(spec.get("clock", "CLK"))
	if rows.is_empty() or out_labels.is_empty():
		result.message = "This job has no sequence."
		return result
	var out_nets: Array[int] = []
	for label: Variant in out_labels:
		var e := netlist.find_terminal("output", str(label))
		if e.is_empty():
			result.message = "Output terminal %s is missing." % label
			return result
		var pin_nets: Array[int] = e["pin_nets"]
		out_nets.append(pin_nets[0])

	# Power on: every input low.
	var s := DigitalSolver.settle(netlist, {}, {}, null)
	var state: Dictionary = s["state"]
	var last: DigitalSolver.Result = s["result"]
	var ok_rows := 0
	var first_bad := -1
	for r in rows.size():
		var row: Array = rows[r]
		if row.size() != in_labels.size() + out_labels.size():
			push_error("SpecChecker: sequence row %d has the wrong length" % r)
			continue
		# A job with no clock ("clock": "", SR latch jobs) just steps its inputs.
		var inputs: Dictionary = {clock: 0} if clock != "" else {}
		for k in in_labels.size():
			inputs[str(in_labels[k])] = int(row[k])
		s = DigitalSolver.settle(netlist, inputs, state, last)
		state = s["state"]
		last = s["result"]
		var ok := last.settled and not last.has_short()
		var expected: Array[int] = []
		var actual: Array[int] = []
		for k in out_labels.size():
			var want := int(row[in_labels.size() + k])
			var got := last.value_of(out_nets[k])
			expected.append(want)
			actual.append(got)
			if got != want:
				ok = false
		if not last.settled:
			result.oscillating = true
		for net: int in last.short_nets:
			if not result.short_nets.has(net):
				result.short_nets.append(net)
		if ok:
			ok_rows += 1
		elif first_bad < 0:
			first_bad = r
		var shown := inputs.duplicate()
		shown.erase(clock)
		result.rows.append({"inputs": shown, "expected": expected, "actual": actual, "ok": ok,
			"settled": last.settled, "short": last.has_short()})
		# The tick: CLK rises.
		if clock != "":
			inputs[clock] = 1
			s = DigitalSolver.settle(netlist, inputs, state, last)
			state = s["state"]
			last = s["result"]

	result.accuracy = float(ok_rows) / float(rows.size())
	result.passed = ok_rows == rows.size()
	if result.passed:
		result.message = "All %d ticks match!" % rows.size()
	elif not result.short_nets.is_empty():
		result.message = "Short circuit! Two outputs are fighting over one wire."
	elif result.oscillating:
		result.message = "The circuit never settles: it's oscillating."
	else:
		result.message = "Tick %d of the sequence is wrong." % (first_bad + 1)
	return result


# --- Analog ------------------------------------------------------------------------

## What the analog checks read, from a solved schematic:
## {"result": AnalogSolver.Result, "probes": {label: volts}, "leds": {label: amps},
##  "loads": {label: watts} (labelled resistors, e.g. a job's LOAD),
##  "burnt": Array[int] part ids, "burnt_labels": Array[String]}
## `source_volts` sets signal sources by label (see AnalogSolver.solve).
static func readings_of(netlist: Netlist, source_volts: Dictionary = {}) -> Dictionary:
	var res := AnalogSolver.solve(netlist, source_volts)
	var probes: Dictionary = {}
	var leds: Dictionary = {}
	var loads: Dictionary = {}
	var burnt_labels: Array[String] = []
	for e: Dictionary in netlist.entries:
		var label: String = e["label"]
		var pins: Array[int] = e["pin_nets"]
		match e["type"]:
			"probe":
				probes[label] = res.volts_of_net(pins[0])
			"led":
				if label != "":
					leds[label] = res.current_of(int(e["part_id"]))
			"resistor", "motor":
				# Labelled loads: a job's LOAD resistor, the client's MOTOR.
				if label != "":
					var i := res.current_of(int(e["part_id"]))
					loads[label] = i * i * float(e["value"])
		if res.burnt.has(int(e["part_id"])):
			burnt_labels.append(label)
	var burnt: Array[int] = []
	for id: int in res.burnt:
		burnt.append(id)
	return {"result": res, "probes": probes, "leds": leds, "loads": loads, "burnt": burnt, "burnt_labels": burnt_labels}


## The analog readings a spec needs. A spec with a "signal" source is solved once per
## signal level (see combine_states); otherwise once.
static func analog_readings(spec: Dictionary, netlist: Netlist) -> Dictionary:
	var rows := input_rows(spec)
	if not rows.is_empty():
		var row_states: Array = []
		for row: Dictionary in rows:
			row_states.append(readings_of(netlist, row))
		return combine_states(row_states)
	var sig: Dictionary = spec.get("signal", {})
	var levels: Array = sig.get("levels", [])
	if levels.is_empty():
		return readings_of(netlist)
	var states: Array = []
	for lv: Variant in levels:
		states.append(readings_of(netlist, {str(sig["label"]): float(lv)}))
	return combine_states(states)


## Readings solved at each signal level -> one readings dict: the per-level readings
## in "states", the last level's readings at the top (the canvas shows that one),
## and the parts burnt at any level.
static func combine_states(states: Array) -> Dictionary:
	var out: Dictionary = (states.back() as Dictionary).duplicate()
	var burnt: Array[int] = []
	var labels: Array[String] = []
	for s: Dictionary in states:
		for id: int in s["burnt"]:
			if not burnt.has(id):
				burnt.append(id)
		for label: String in s.get("burnt_labels", []):
			if not labels.has(label):
				labels.append(label)
	out["burnt"] = burnt
	out["burnt_labels"] = labels
	out["states"] = states
	return out


## Hybrid specs: "logic": {"inputs": [labels], "rows": [[volts per input], ...],
## "analog": [labels whose row value is shown in volts, not as a bit]}. The inputs
## are signal sources; each row is one state the circuit is solved in, and checks
## with "level" = a row index are read in that row (like the signal levels).
## Returns one {label: volts} per row, or [] for a spec without "logic".
static func input_rows(spec: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var logic: Dictionary = spec.get("logic", {})
	var ins: Array = logic.get("inputs", [])
	for row: Array in logic.get("rows", []):
		var d: Dictionary = {}
		for k in mini(ins.size(), row.size()):
			d[str(ins[k])] = float(row[k])
		out.append(d)
	return out


## A hybrid row as text: "A=1 B=0", analog inputs in volts ("SIG 2 V").
static func row_text(spec: Dictionary, r: int) -> String:
	var logic: Dictionary = spec.get("logic", {})
	var ins: Array = logic.get("inputs", [])
	var rows: Array = logic.get("rows", [])
	if r < 0 or r >= rows.size():
		return ""
	var analog: Array = logic.get("analog", [])
	var parts: PackedStringArray = []
	for k in ins.size():
		var v := float((rows[r] as Array)[k])
		if analog.has(ins[k]):
			parts.append("%s %s" % [ins[k], Units.supply(v)])
		else:
			parts.append("%s=%d" % [ins[k], 1 if v > 0.0 else 0])
	return " ".join(parts)


## "SIG at 5 V" for a check tied to a signal level, else "".
static func level_text(spec: Dictionary, check: Dictionary) -> String:
	if not check.has("level"):
		return ""
	if spec.has("logic"):
		return row_text(spec, int(check["level"]))
	var name := level_name(spec, int(check["level"]))
	if name == "" or is_env(spec):
		return name
	var sig: Dictionary = spec.get("signal", {})
	return "%s at %s" % [sig.get("label", "SIG"), name.trim_prefix(str(sig.get("label", "SIG")) + " ")]


## True if the spec's "signal" is the surroundings a sensor reads (LIGHT, HEAT), not
## a signal source: {"label": "LIGHT", "levels": [amounts 0..1], "env": true,
## "names": ["BRIGHT", "DARK"]}. Its levels go to AnalogSolver by label.
static func is_env(spec: Dictionary) -> bool:
	return bool((spec.get("signal", {}) as Dictionary).get("env", false))


## A signal level as shown: "SIG 5 V", or for the surroundings "LIGHT DARK"; "" if
## there is no such level.
static func level_name(spec: Dictionary, i: int) -> String:
	var sig: Dictionary = spec.get("signal", {})
	var levels: Array = sig.get("levels", [])
	if i < 0 or i >= levels.size():
		return ""
	var names: Array = sig.get("names", [])
	if i < names.size():
		return "%s %s" % [sig.get("label", "SIG"), names[i]]
	return "%s %s" % [sig.get("label", "SIG"), Units.supply(float(levels[i]))]


## spec: {"supply": 9.0, "checks": [
##   {"kind": "voltage", "probe": "OUT", "target": 4.5, "tol": 0.2},
##   {"kind": "led", "led": "LED", "min": 0.005, "max": 0.02},   (amps)
##   {"kind": "power", "load": "LOAD", "min": 0.04, "max": 0.06}]}   (watts)
## Optional signal source: "signal": {"label": "SIG", "levels": [0.0, 5.0]} (volts);
## a check with "level": i is read with the signal at levels[i].
static func check_analog(spec: Dictionary, readings: Dictionary) -> SpecResult:
	var result := SpecResult.new()
	var res: AnalogSolver.Result = readings.get("result", null)
	result.analog = res
	result.burnt.assign(readings.get("burnt", []))
	var checks: Array = spec.get("checks", [])
	if checks.is_empty():
		result.message = "This job has no analog spec."
		return result
	if res != null and res.error == "no_battery":
		result.message = "There is no battery."
		return result
	var states: Array = readings.get("states", [readings])
	for s: Dictionary in states:
		var sres: AnalogSolver.Result = s.get("result", null)
		if sres != null:
			result.analog_states.append(sres)
		if sres != null and sres.has_short() and not result.short:
			result.short = true
			result.short_nets = sres.short_nets.duplicate()

	var acc := 1.0
	var ok_count := 0
	var first_bad := ""
	for c: Dictionary in checks:
		var rd: Dictionary = readings
		if c.has("level") and int(c["level"]) < states.size():
			rd = states[int(c["level"])]
		var probes: Dictionary = rd.get("probes", {})
		var leds: Dictionary = rd.get("leds", {})
		var when := level_text(spec, c)
		var before_bad := first_bad
		var entry := {"kind": c["kind"], "ok": false}
		if c.has("level"):
			entry["level"] = int(c["level"])
		if c["kind"] == "voltage":
			var label := str(c["probe"])
			var v := float(probes.get(label, 0.0))
			var target := float(c["target"])
			var tol := float(c["tol"])
			entry.merge({"label": label, "value": v, "target": target, "tol": tol})
			entry["ok"] = absf(v - target) <= tol + 1e-9
			acc = minf(acc, clampf(1.0 - absf(v - target) / tol, 0.0, 1.0))
			if not entry["ok"] and first_bad == "":
				first_bad = "%s reads %s, wants %s." % [label, Units.volts(v), Units.volts(target)]
		elif c["kind"] == "power":
			var label := str(c["load"])
			var p := float((rd.get("loads", {}) as Dictionary).get(label, 0.0))
			var lo := float(c["min"])
			var hi := float(c["max"])
			entry.merge({"label": label, "value": p, "min": lo, "max": hi})
			entry["ok"] = p >= lo - 1e-12 and p <= hi + 1e-12
			# An "off" check (no power wanted) has no centre to aim for.
			if not c.get("off", false):
				acc = minf(acc, clampf(1.0 - absf(p - (lo + hi) / 2.0) / ((hi - lo) / 2.0), 0.0, 1.0))
			if not entry["ok"] and first_bad == "":
				if c.get("off", false):
					first_bad = "%s should be off, gets %s." % [label, Units.milliwatts(p)]
				elif p < 1e-6:
					first_bad = "%s gets no power." % label
				else:
					first_bad = "%s gets %s, wants %s." % [label, Units.milliwatts(p), Units.mw_range(lo, hi)]
		else:
			var label := str(c["led"])
			var i := float(leds.get(label, 0.0))
			var lo := float(c["min"])
			var hi := float(c["max"])
			entry.merge({"label": label, "value": i, "min": lo, "max": hi})
			entry["ok"] = i >= lo - 1e-9 and i <= hi + 1e-9
			# An "off" check (LED must stay dark) has no centre to aim for.
			if not c.get("off", false):
				var mid := (lo + hi) / 2.0
				acc = minf(acc, clampf(1.0 - absf(i - mid) / ((hi - lo) / 2.0), 0.0, 1.0))
			if not entry["ok"] and first_bad == "":
				if c.get("off", false):
					first_bad = "%s should stay dark, gets %s." % [label, Units.milliamps(i)]
				elif i < 1e-6:
					first_bad = "%s stays dark: no current." % label
				else:
					first_bad = "%s gets %s, wants %s." % [label, Units.milliamps(i), Units.ma_range(lo, hi)]
		if first_bad != before_bad and when != "":
			first_bad = "With %s: %s" % [when, first_bad]
		if entry["ok"]:
			ok_count += 1
		result.checks.append(entry)

	result.passed = ok_count == checks.size() and not result.short and result.burnt.is_empty()
	result.accuracy = acc if result.passed else 0.5 * ok_count / checks.size()
	if result.short:
		result.message = "Short circuit! Battery + meets -."
	elif not result.burnt.is_empty():
		result.message = "Pop! A part burnt out. Add resistance."
	elif result.passed:
		result.message = "Every reading is in spec!"
	else:
		result.message = first_bad
		var crash := chip_error(readings)
		if crash != "":
			result.message = "MCU: %s" % crash
	return result

# --- Waveform (Timing) ------------------------------------------------------------

## An LED counts as lit above this current (amps).
const LED_ON_AMPS := 0.001


## What waveform checks read, from a time-step run of the schematic (TransientSolver):
## {"transient": TransientSolver.Result, "leds": {label: amps per step},
##  "probes": {label: volts per step}, "burnt": Array[int], "burnt_labels": [String]}
## Also "coil": the current (amps, size only) per step of the inductor that carries
## the most, empty without one; "kicked": part ids a coil's switch-off spike burnt.
static func waveform_readings(spec: Dictionary, netlist: Netlist) -> Dictionary:
	var tr := TransientSolver.run(netlist, float(spec.get("duration", 4.0)), float(spec.get("dt", 0.005)), {},
		signal_schedule(spec))
	var leds: Dictionary = {}
	var probes: Dictionary = {}
	var coil := PackedFloat64Array()
	var coil_peak := -1.0
	var burnt_labels: Array[String] = []
	for e: Dictionary in netlist.entries:
		var label: String = e["label"]
		var pins: Array[int] = e["pin_nets"]
		match e["type"]:
			"probe":
				probes[label] = tr.net_series(pins[0])
			"led":
				if label != "":
					leds[label] = tr.current_series(int(e["part_id"]))
			"inductor":
				var wave := tr.current_series(int(e["part_id"]))
				var peak := 0.0
				for k in wave.size():
					wave[k] = absf(wave[k])
					peak = maxf(peak, wave[k])
				if peak > coil_peak:
					coil_peak = peak
					coil = wave
		if tr.burnt.has(int(e["part_id"])):
			burnt_labels.append(label)
	var burnt: Array[int] = []
	for id: int in tr.burnt:
		burnt.append(id)
	var kicked: Array[int] = []
	for id: int in tr.kicked:
		kicked.append(id)
	return {"transient": tr, "leds": leds, "probes": probes, "coil": coil, "burnt": burnt,
		"burnt_labels": burnt_labels, "kicked": kicked}


## A timed job's signal source as a TransientSolver schedule: spec "signal" with a
## "pulse" [on, off] (seconds) sits at levels[0], levels[1] from `on`, levels[0]
## again from `off`. {} without one.
static func signal_schedule(spec: Dictionary) -> Dictionary:
	var sig: Dictionary = spec.get("signal", {})
	# "steps": [[t, volts], ...] (from each time on), as TransientSolver takes it.
	if sig.has("steps"):
		return {str(sig.get("label", "SIG")): (sig["steps"] as Array).duplicate(true)}
	var pulse: Array = sig.get("pulse", [])
	var levels: Array = sig.get("levels", [])
	if pulse.size() < 2 or levels.size() < 2:
		return {}
	var lo := float(levels[0])
	return {str(sig.get("label", "SIG")): [[0.0, lo], [float(pulse[0]), float(levels[1])], [float(pulse[1]), lo]]}


## A coil check against the coil's current per step: on = its average over the last
## quarter of the SIG pulse, off = its most over the last quarter after the pulse.
## {"ok", "value" (on amps), "off" (amps), "message"}.
static func coil_measure(c: Dictionary, wave: PackedFloat64Array, dt: float) -> Dictionary:
	if wave.is_empty() or dt <= 0.0:
		return {"ok": false, "value": 0.0, "off": 0.0, "message": "There's no coil: place an inductor."}
	var t_on := float(c["t_on"])
	var t_off := float(c["t_off"])
	var t_end := wave.size() * dt
	var on_sum := 0.0
	var on_n := 0
	var off := 0.0
	for k in wave.size():
		var t := (k + 1) * dt
		if t >= t_off - 0.25 * (t_off - t_on) and t < t_off:
			on_sum += wave[k]
			on_n += 1
		elif t >= t_end - 0.25 * (t_end - t_off):
			off = maxf(off, wave[k])
	var on := on_sum / maxi(on_n, 1)
	var lo := float(c["min"])
	var hi := float(c["max"])
	var message := ""
	if on < lo - 1e-9 or on > hi + 1e-9:
		message = "COIL draws %s while SIG is high, wants %s-%s mA." % [Units.milliamps(on), Units.num(lo * 1000.0, 1), Units.num(hi * 1000.0, 1)]
	elif off > float(c["off_max"]) + 1e-9:
		message = "The coil stays on after SIG drops (%s)." % Units.milliamps(off)
	return {"ok": message == "", "value": on, "off": off, "message": message}


## A power-supply check against a probe's volts per step, from t_from (s) on, once
## the smoothing capacitor has charged: the average must be target ± tol and the
## ripple (highest − lowest) at most "ripple". {"ok", "value" (average), "ripple",
## "message"}.
static func dc_measure(c: Dictionary, trace: PackedFloat64Array, dt: float) -> Dictionary:
	var probe := str(c["probe"])
	var t_from := float(c["t_from"])
	var total := 0.0
	var count := 0
	var lo := INF
	var hi := -INF
	for k in trace.size():
		if (k + 1) * dt < t_from - 1e-9:
			continue
		total += trace[k]
		count += 1
		lo = minf(lo, trace[k])
		hi = maxf(hi, trace[k])
	if count == 0:
		return {"ok": false, "value": 0.0, "ripple": 0.0, "message": "%s reads nothing." % probe}
	var avg := total / count
	var ripple := hi - lo
	var target := float(c["target"])
	var tol := float(c["tol"])
	var message := ""
	if absf(avg - target) > tol + 1e-9:
		message = "%s averages %s, wants %s ±%s." % [probe, Units.volts(avg), Units.volts(target), Units.num(tol)]
	elif ripple > float(c["ripple"]) + 1e-9:
		message = "%s ripples %s, wants under %s. Smooth it more." % [probe, Units.volts(ripple), Units.volts(float(c["ripple"]))]
	return {"ok": message == "", "value": avg, "ripple": ripple, "message": message}


## spec: {"supply": 9.0, "duration": s, "dt": s, "checks": [
##   {"kind": "dc", "probe": "OUT", "target": V, "tol": V, "ripple": V, "t_from": s}
##     (power supplies: OUT's average and ripple once settled; see dc_measure)
##   {"kind": "blink", "led": "LED", "f_min": Hz, "f_max": Hz,
##    optional "duty_min": 0..1, "duty_max": 0..1},
##   {"kind": "delay", "led": "LED", "t_min": s, "t_max": s}   (comes on, stays on)
##   {"kind": "delay", "probe": "OUT", "volts": V, "t_min": s, "t_max": s}
##   {"kind": "order", "leds": ["LED1", ...]}   (each lights, first ones first)
##   {"kind": "state", "led": "HEAT", "phases": [[t0, t1, on], ...], "settle": s,
##    optional "text": what the spec panel shows as wanted}
##     (the LED is lit, or dark, all through each phase after its first `settle`
##     seconds; with a SIG "steps" schedule: a thermostat holding its state)
##   {"kind": "coil", "min": A, "max": A, "off_max": A, "t_on": s, "t_off": s}
##     (the placed inductor draws min..max while the SIG pulse is on, and drops
##     under off_max after it; see coil_measure)]}
## Each entry in result.checks also carries the trace for the scope: "wave"
## (PackedFloat64Array), "dt" and "threshold".
static func check_waveform(spec: Dictionary, readings: Dictionary) -> SpecResult:
	var result := SpecResult.new()
	var tr: TransientSolver.Result = readings.get("transient", null)
	result.transient = tr
	result.burnt.assign(readings.get("burnt", []))
	var checks: Array = spec.get("checks", [])
	if checks.is_empty():
		result.message = "This job has no waveform spec."
		return result
	if tr == null or tr.error == "no_battery":
		result.message = "There is no battery."
		return result
	result.analog = tr.frame(tr.steps - 1)
	if tr.has_short():
		result.short = true
		result.short_nets = tr.short_nets.duplicate()
	var acc := 1.0
	var ok_count := 0
	var first_bad := ""
	for c: Dictionary in checks:
		if c["kind"] == "dc":
			var probe := str(c["probe"])
			var trace: PackedFloat64Array = (readings.get("probes", {}) as Dictionary).get(probe, PackedFloat64Array())
			var dm := dc_measure(c, trace, tr.dt)
			if dm["ok"]:
				ok_count += 1
			elif first_bad == "":
				first_bad = dm["message"]
			var target := float(c["target"])
			acc = minf(acc, _closeness(float(dm["value"]), target - float(c["tol"]), target + float(c["tol"])))
			result.checks.append({"kind": "dc", "label": probe, "ok": dm["ok"], "wave": trace, "dt": tr.dt,
				"threshold": target, "value": dm["value"], "ripple": dm["ripple"], "message": dm["message"]})
			continue
		if c["kind"] == "coil":
			var wave: PackedFloat64Array = readings.get("coil", PackedFloat64Array())
			var cm := coil_measure(c, wave, tr.dt)
			if cm["ok"]:
				ok_count += 1
			elif first_bad == "":
				first_bad = cm["message"]
			acc = minf(acc, _closeness(float(cm["value"]), float(c["min"]), float(c["max"])))
			result.checks.append({"kind": "coil", "label": "COIL", "ok": cm["ok"], "wave": wave, "dt": tr.dt,
				"threshold": float(c["min"]), "value": cm["value"], "off": cm["off"], "message": cm["message"]})
			continue
		if c["kind"] == "state":
			var se := _state_entry(c, readings, tr.dt)
			if se["ok"]:
				ok_count += 1
			elif first_bad == "":
				first_bad = se["message"]
			acc = minf(acc, float(se["value"]))
			result.checks.append(se)
			continue
		if c["kind"] == "order":
			var oe := _order_entry(c, readings, tr.dt)
			if oe["ok"]:
				ok_count += 1
			elif first_bad == "":
				first_bad = oe["message"]
			result.checks.append(oe)
			continue
		var is_led := c.has("led")
		var label := str(c["led"] if is_led else c["probe"])
		var wave: PackedFloat64Array = (readings.get("leds" if is_led else "probes", {}) as Dictionary).get(label, PackedFloat64Array())
		var threshold := LED_ON_AMPS if is_led else float(c.get("volts", 0.0))
		var m := Waveform.measure(wave, tr.dt, threshold)
		var entry := {"kind": c["kind"], "label": label, "ok": false, "wave": wave, "dt": tr.dt, "threshold": threshold,
			"first_on": m["first_on"], "freq": m["freq"], "duty": m["duty"]}
		var bad := ""
		if c["kind"] == "blink":
			var f := float(m["freq"])
			var lo := float(c["f_min"])
			var hi := float(c["f_max"])
			entry["value"] = f
			var ok := f >= lo - 1e-9 and f <= hi + 1e-9
			acc = minf(acc, _closeness(f, lo, hi))
			if not ok:
				bad = "%s doesn't blink." % label if f <= 0.0 else "%s blinks at %s, wants %s-%s Hz." % [
					label, Units.hertz(f), Units.num(lo), Units.num(hi)]
			if c.has("duty_min"):
				var d := float(m["duty"])
				var dlo := float(c["duty_min"])
				var dhi := float(c["duty_max"])
				var dok := d >= dlo - 1e-9 and d <= dhi + 1e-9
				acc = minf(acc, _closeness(d, dlo, dhi))
				if ok and not dok:
					bad = "%s is on %s of the time, wants %s-%s." % [label, Units.percent(d), Units.percent(dlo), Units.percent(dhi)]
				ok = ok and dok
			entry["ok"] = ok
		else:
			var t := float(m["first_on"])
			var lo := float(c["t_min"])
			var hi := float(c["t_max"])
			entry["value"] = t
			# Stays on: lit at the end, having come on only once.
			var stays: bool = m["on_at_end"] and int(m["rises"]) <= 1
			entry["ok"] = t >= lo - 1e-9 and t <= hi + 1e-9 and stays
			acc = minf(acc, _closeness(t, lo, hi))
			if not entry["ok"]:
				var what := "comes on" if is_led else "reaches %s" % Units.volts(threshold)
				if t < 0.0:
					bad = "%s never comes on." % label if is_led else "%s never reaches %s." % [label, Units.volts(threshold)]
				elif not stays:
					bad = "%s comes on but doesn't stay on." % label if is_led else "%s doesn't stay above %s." % [label, Units.volts(threshold)]
				else:
					bad = "%s %s after %s, wants %s-%s s." % [label, what, Units.seconds(t), Units.num(lo), Units.num(hi)]
		if entry["ok"]:
			ok_count += 1
		elif first_bad == "":
			first_bad = bad
		result.checks.append(entry)
	result.passed = ok_count == checks.size() and not result.short and result.burnt.is_empty()
	result.accuracy = acc if result.passed else 0.5 * ok_count / checks.size()
	if result.short:
		result.message = "Short circuit! Battery + meets -."
	elif not (readings.get("kicked", []) as Array).is_empty():
		result.message = "Zap! Switching the coil off spiked the transistor. Give the coil a flyback diode."
	elif not result.burnt.is_empty():
		result.message = "Pop! A part burnt out. Add resistance."
	elif result.passed:
		result.message = "Right on time!"
	else:
		result.message = first_bad
		var crash := chip_error(readings)
		if crash != "":
			result.message = "MCU: %s" % crash
	return result


## 1 at the window's centre, 0 at its edges (and outside).
static func _closeness(x: float, lo: float, hi: float) -> float:
	if hi <= lo:
		return 1.0 if is_equal_approx(x, lo) else 0.0
	return clampf(1.0 - absf(x - (lo + hi) / 2.0) / ((hi - lo) / 2.0), 0.0, 1.0)


## An "order" check: every LED lights, each first coming on after the one before.
## The entry carries every trace ("waves") for the scope.
static func _order_entry(c: Dictionary, readings: Dictionary, dt: float) -> Dictionary:
	var leds: Array = c["leds"]
	var waves: Array = []
	var last := -INF
	var message := ""
	for label: Variant in leds:
		var wave: PackedFloat64Array = (readings.get("leds", {}) as Dictionary).get(str(label), PackedFloat64Array())
		waves.append(wave)
		var t := float(Waveform.measure(wave, dt, LED_ON_AMPS)["first_on"])
		if message != "":
			continue
		if t < 0.0:
			message = "%s never lights." % label
		elif t <= last:
			message = "The LEDs light out of order: %s too soon." % label
		last = t
	return {"kind": "order", "label": "ORDER", "ok": message == "", "message": message, "waves": waves,
		"dt": dt, "threshold": LED_ON_AMPS, "value": 0.0}


## The first microcontroller crash in a check's readings ("" if none): a transient
## run, a DC solve, or any of a spec's states.
static func chip_error(readings: Dictionary) -> String:
	var results: Array = [readings.get("transient", null), readings.get("result", null)]
	for s: Variant in readings.get("states", []):
		if s is Dictionary:
			results.append((s as Dictionary).get("result", null))
	for r: Variant in results:
		var errors: Dictionary = {}
		if r is TransientSolver.Result:
			errors = (r as TransientSolver.Result).chip_errors
		elif r is AnalogSolver.Result:
			errors = (r as AnalogSolver.Result).chip_errors
		for id: Variant in errors:
			return str(errors[id])
	return ""


## A "state" check: the LED lit (or dark) in every step of each phase after its
## settle time. "value" = the share of those steps that are right.
static func _state_entry(c: Dictionary, readings: Dictionary, dt: float) -> Dictionary:
	var label := str(c["led"])
	var wave: PackedFloat64Array = (readings.get("leds", {}) as Dictionary).get(label, PackedFloat64Array())
	var settle := float(c.get("settle", 0.0))
	var right := 0
	var total := 0
	var message := ""
	for ph: Array in c["phases"]:
		var want: bool = ph[2]
		var t0 := float(ph[0]) + settle
		var t1 := float(ph[1])
		for k in wave.size():
			var t := k * dt
			if t < t0 - 1e-9 or t >= t1 - 1e-9:
				continue
			total += 1
			if (wave[k] > LED_ON_AMPS) == want:
				right += 1
			elif message == "":
				message = "%s is %s at %s, wants %s." % [label, "dark" if want else "lit", Units.seconds(t), "ON" if want else "OFF"]
	if wave.is_empty():
		message = "There is no %s LED." % label
	return {"kind": "state", "label": label, "ok": message == "", "message": message, "wave": wave, "dt": dt,
		"threshold": LED_ON_AMPS, "value": float(right) / maxi(total, 1)}
