class_name SpecChecker
extends RefCounted
## Checks a netlist against a job spec (GDD "Simulation §5").


static func check_job(job: JobDef, netlist: Netlist) -> SpecResult:
	return check(job.spec_type, job.spec, netlist)


static func check(spec_type: String, spec: Dictionary, netlist: Netlist) -> SpecResult:
	match spec_type:
		"truth_table":
			return _check_truth_table(spec, netlist)
		"analog":
			return check_analog(spec, analog_readings(spec, netlist))
		"waveform":
			return check_waveform(spec, waveform_readings(spec, netlist))
	var r := SpecResult.new()
	r.message = "Spec type '%s' is not supported yet." % spec_type
	return r


## spec: {"inputs": ["A", "B"], "outputs": ["Y"], "rows": [[a, b, y], ...]}
static func _check_truth_table(spec: Dictionary, netlist: Netlist) -> SpecResult:
	var result := SpecResult.new()
	var in_labels: Array = spec.get("inputs", [])
	var out_labels: Array = spec.get("outputs", [])
	var rows: Array = spec.get("rows", [])
	if rows.is_empty() or out_labels.is_empty():
		result.message = "This job has no truth table."
		return result

	var out_nets: Array[int] = []
	for label: Variant in out_labels:
		var e := netlist.find_terminal("output", str(label))
		if e.is_empty():
			result.message = "Output terminal %s is missing." % label
			return result
		var pin_nets: Array[int] = e["pin_nets"]
		out_nets.append(pin_nets[0])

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
			"resistor":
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


## "SIG at 5 V" for a check tied to a signal level, else "".
static func level_text(spec: Dictionary, check: Dictionary) -> String:
	if not check.has("level"):
		return ""
	var sig: Dictionary = spec.get("signal", {})
	var levels: Array = sig.get("levels", [])
	var i := int(check["level"])
	if i < 0 or i >= levels.size():
		return ""
	return "%s at %s" % [sig.get("label", "SIG"), Units.supply(float(levels[i]))]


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
			acc = minf(acc, clampf(1.0 - absf(p - (lo + hi) / 2.0) / ((hi - lo) / 2.0), 0.0, 1.0))
			if not entry["ok"] and first_bad == "":
				if p < 1e-6:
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
	return result

# --- Waveform (Timing) ------------------------------------------------------------

## An LED counts as lit above this current (amps).
const LED_ON_AMPS := 0.001


## What waveform checks read, from a time-step run of the schematic (TransientSolver):
## {"transient": TransientSolver.Result, "leds": {label: amps per step},
##  "probes": {label: volts per step}, "burnt": Array[int], "burnt_labels": [String]}
static func waveform_readings(spec: Dictionary, netlist: Netlist) -> Dictionary:
	var tr := TransientSolver.run(netlist, float(spec.get("duration", 4.0)), float(spec.get("dt", 0.005)))
	var leds: Dictionary = {}
	var probes: Dictionary = {}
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
		if tr.burnt.has(int(e["part_id"])):
			burnt_labels.append(label)
	var burnt: Array[int] = []
	for id: int in tr.burnt:
		burnt.append(id)
	return {"transient": tr, "leds": leds, "probes": probes, "burnt": burnt, "burnt_labels": burnt_labels}


## spec: {"supply": 9.0, "duration": s, "dt": s, "checks": [
##   {"kind": "blink", "led": "LED", "f_min": Hz, "f_max": Hz,
##    optional "duty_min": 0..1, "duty_max": 0..1},
##   {"kind": "delay", "led": "LED", "t_min": s, "t_max": s}   (comes on, stays on)
##   {"kind": "delay", "probe": "OUT", "volts": V, "t_min": s, "t_max": s}
##   {"kind": "order", "leds": ["LED1", ...]}   (each lights, first ones first)]}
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
	elif not result.burnt.is_empty():
		result.message = "Pop! A part burnt out. Add resistance."
	elif result.passed:
		result.message = "Right on time!"
	else:
		result.message = first_bad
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
