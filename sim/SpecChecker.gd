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
			return check_analog(spec, readings_of(netlist))
	# TODO(design): waveform specs (milestone 6).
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
##  "burnt": Array[int] part ids, "burnt_labels": Array[String]}
static func readings_of(netlist: Netlist) -> Dictionary:
	var res := AnalogSolver.solve(netlist)
	var probes: Dictionary = {}
	var leds: Dictionary = {}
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
		if res.burnt.has(int(e["part_id"])):
			burnt_labels.append(label)
	var burnt: Array[int] = []
	for id: int in res.burnt:
		burnt.append(id)
	return {"result": res, "probes": probes, "leds": leds, "burnt": burnt, "burnt_labels": burnt_labels}


## spec: {"supply": 9.0, "checks": [
##   {"kind": "voltage", "probe": "OUT", "target": 4.5, "tol": 0.2},
##   {"kind": "led", "led": "LED", "min": 0.005, "max": 0.02}]}   (amps)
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
	result.short = res != null and res.has_short()
	if res != null:
		result.short_nets = res.short_nets.duplicate()

	var probes: Dictionary = readings.get("probes", {})
	var leds: Dictionary = readings.get("leds", {})
	var acc := 1.0
	var ok_count := 0
	var first_bad := ""
	for c: Dictionary in checks:
		var entry := {"kind": c["kind"], "ok": false}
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
		else:
			var label := str(c["led"])
			var i := float(leds.get(label, 0.0))
			var lo := float(c["min"])
			var hi := float(c["max"])
			entry.merge({"label": label, "value": i, "min": lo, "max": hi})
			entry["ok"] = i >= lo - 1e-9 and i <= hi + 1e-9
			var mid := (lo + hi) / 2.0
			acc = minf(acc, clampf(1.0 - absf(i - mid) / ((hi - lo) / 2.0), 0.0, 1.0))
			if not entry["ok"] and first_bad == "":
				if i < 1e-6:
					first_bad = "%s stays dark: no current." % label
				else:
					first_bad = "%s gets %s, wants %s." % [label, Units.milliamps(i), Units.ma_range(lo, hi)]
		if entry["ok"]:
			ok_count += 1
		result.checks.append(entry)

	result.passed = ok_count == checks.size() and not result.short and result.burnt.is_empty()
	result.accuracy = acc if result.passed else 0.5 * ok_count / checks.size()
	if result.short:
		result.message = "Short circuit! Battery + meets -."
	elif not result.burnt.is_empty():
		result.message = "Pop! LED burnt out. Add resistance."
	elif result.passed:
		result.message = "Every reading is in spec!"
	else:
		result.message = first_bad
	return result