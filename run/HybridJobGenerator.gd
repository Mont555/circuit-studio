class_name HybridJobGenerator
extends AnalogJobGenerator
## Hybrid mode (user decision: unlocked by winning an Analog run): crossover jobs where
## logic gates meet analog parts. The client's switches A and B (signal sources at
## 0 V or the battery) go through a truth table, and the circuit is solved in each row
## (spec "logic", SpecChecker.input_rows); checks with "level" = row are read there.
##
## Families:
## - logic_led: a gate function of A and B lights an LED in a current window (the
##   gate's 50 ohm output and a resistor set the current; straight from a gate it
##   burns), dark in the other rows. The LED may hang from the gate (sourced) or sink
##   into it (lit when the output is low), whichever needs fewer gates.
## - logic_leds: two such LEDs, two functions.
## - logic_driver: the function switches a fixed LOAD that draws more than a gate can
##   give (it burns): a base resistor and an NPN do the work.
## - threshold: an analog SIG (both levels under half the battery, so a gate reads it
##   as 0 either way) and switch A: an op-amp comparator on a divider turns SIG into
##   logic, then a gate function of A and that lights the LED.
## Difficulty: the fewest parts, as in Analog (gates by exhaustive search,
## JobGenerator._sizes; resistors over every kit network); own scale,
## balance.hybrid_difficulty_steps.
# TODO(design): an NPN inverter (one resistor) can stand in for the threshold job's
# comparator and divider, beating par; fine for now (fewer parts only scores more).

const HYBRID_FAMILIES: Array[String] = ["logic_led", "logic_leds", "logic_driver", "threshold"]
const LOGIC_INPUTS: Array[String] = ["A", "B"]
## Canvas layout (grid cells): switches down the left under the battery, the client's
## LEDs / LOAD on the right with room for gates between.
const H_INPUT_POS := [Vector2i(3, 10), Vector2i(3, 16)]
const H_LED_POS := [Vector2i(24, 4), Vector2i(24, 14)]
const H_LOAD_POS := Vector2i(24, 9)
const H_LED_LABELS: Array[String] = ["LED1", "LED2"]


func _generate_any(tier: int, boss: bool) -> JobDef:
	var families := tier_families(tier)
	for allow_repeat: bool in [false, true]:
		for attempt in 300:
			var family: String = families[rng.randi_range(0, families.size() - 1)]
			var job := _try_hybrid(family, tier, boss, allow_repeat)
			if job != null:
				return job
	return null


## The tier's families (balance.hybrid_families).
func tier_families(tier: int) -> Array[String]:
	var out: Array[String] = []
	var table := balance.hybrid_families
	for f: String in table[clampi(tier - 1, 0, table.size() - 1)].split(","):
		out.append(f.strip_edges())
	return out


func _try_hybrid(family: String, tier: int, boss: bool, allow_repeat: bool) -> JobDef:
	var supplies := balance.hybrid_supplies
	var v := float(supplies[rng.randi_range(0, supplies.size() - 1)])
	var plan: Dictionary = {}
	match family:
		"logic_led":
			plan = _plan_logic_leds(v, tier, 1)
		"logic_leds":
			plan = _plan_logic_leds(v, tier, 2)
		"logic_driver":
			plan = _plan_logic_driver(v, tier)
		"threshold":
			plan = _plan_threshold(v, tier)
	if plan.is_empty() or (plan["parts"] as Array).size() > balance.hand_size:
		return null
	var key := "%s|%s|%s" % [family, v, plan["key"]]
	if _used.has(key) and not allow_repeat:
		return null
	plan["family"] = family
	var job := _make_hybrid_job(tier, boss, v, plan)
	if not _in_window(job):
		return null
	_used[key] = true
	return job


# --- Families ----------------------------------------------------------------------
# Each plan: {"inputs": [labels], "analog_inputs": [labels shown in volts],
#  "rows": [[volts per input], ...], "funcs": the function value per row is read
#  from these, "checks", "leds": [labels], "load": ohms (optional), "build" (as in
#  AnalogJobGenerator, plus ["gate", op, in nodes..., out]), "parts": [part ids],
#  "key"}. Input L sits on node "in:L".

## The four rows of two logic inputs (A the most significant), in volts.
static func _logic_rows(v: float) -> Array:
	var rows: Array = []
	for r in 4:
		rows.append([v * JobGenerator.input_bit(r, 0, 2), v * JobGenerator.input_bit(r, 1, 2)])
	return rows


## A random 2-input function using both inputs whose minimal gate tree is 1..max
## gates (balance.hybrid_gates_max), not in `avoid`; -1 if none.
func _random_func(table: Dictionary, tier: int, avoid: Array[int]) -> int:
	var size: PackedInt32Array = table["size"]
	var g := rng.randi_range(1, balance.gen_value(balance.hybrid_gates_max, tier))
	var options: Array[int] = []
	for f in size.size():
		if size[f] == g and not avoid.has(f) and JobGenerator.uses_all_inputs(f, 2):
			options.append(f)
	if options.is_empty():
		return -1
	return options[rng.randi_range(0, options.size() - 1)]


## Appends the gates of a minimal tree for `f` to build/parts; returns its output node.
## `in_nodes`: input function -> node. Repeated subtrees are built again (as the
## search counts them).
static func _gate_tree(f: int, table: Dictionary, in_nodes: Dictionary, build: Array, parts: Array, tag: String) -> String:
	if in_nodes.has(f):
		return in_nodes[f]
	var step: Array = (table["how"] as Array)[f]
	var ins: Array = [_gate_tree(int(step[1]), table, in_nodes, build, parts, tag + "a")]
	if step.size() > 2:
		ins.append(_gate_tree(int(step[2]), table, in_nodes, build, parts, tag + "b"))
	var out := "g" + tag
	build.append(["gate", step[0]] + ins + [out])
	parts.append(str(step[0]))
	return out


## Gate function `f` (of the inputs in `in_nodes`) lighting LED `label` in a current
## window from the battery `v`. Sourced from the gate, or sunk into it (the gate
## then computes NOT f) if that takes fewer gates. Adds build, parts and checks; false
## if no resistor network fits.
func _gate_led(f: int, table: Dictionary, in_nodes: Dictionary, label: String, v: float, tier: int,
		plan: Dictionary) -> bool:
	var size: PackedInt32Array = table["size"]
	var full := size.size() - 1
	var sink := size[full & ~f] < size[f]
	var w := _led_window(tier)
	var lo: float = w["lo"]
	var hi: float = w["hi"]
	# Lit: (V - Vf) / (R + LED's R + the gate's output R).
	var head := v - _led.forward_voltage
	var extra := _led.series_resistance + AnalogSolver.DIGITAL_OUT_R
	var r := _find_range(head / hi - extra, head / lo - extra)
	if r.is_empty():
		return false
	var build: Array = plan["build"]
	var parts: Array = plan["parts"]
	var out := _gate_tree(full & ~f if sink else f, table, in_nodes, build, parts, label)
	var mid := "x" + label
	if sink:
		build.append(["r", "+", mid, r["recipe"]])
		build.append(["led", mid, out, label])
	else:
		build.append(["r", out, mid, r["recipe"]])
		build.append(["led", mid, "0", label])
	for i in _recipe_count(r["recipe"]):
		parts.append("resistor")
	var off := balance.analog_off_ma / 1000.0
	for row in 4:
		if (f >> row) & 1 == 1:
			(plan["checks"] as Array).append({"kind": "led", "led": label, "min": lo, "max": hi, "level": row})
		else:
			(plan["checks"] as Array).append({"kind": "led", "led": label, "min": 0.0, "max": off, "level": row, "off": true})
	plan["key"] = str(plan["key"]) + "|%d%s%.4f" % [f, "s" if sink else "", float(w["center"])]
	(plan["leds"] as Array).append(label)
	return true


static func _new_plan(inputs: Array, rows: Array) -> Dictionary:
	return {"inputs": inputs, "analog_inputs": [], "rows": rows, "checks": [], "leds": [],
		"build": [], "parts": [], "key": ""}


func _plan_logic_leds(v: float, tier: int, count: int) -> Dictionary:
	var table := JobGenerator._sizes(2, JobGenerator.all_gates())
	var plan := _new_plan(LOGIC_INPUTS, _logic_rows(v))
	var in_nodes := {JobGenerator.input_func(0, 2): "in:A", JobGenerator.input_func(1, 2): "in:B"}
	var used: Array[int] = []
	for k in count:
		var f := _random_func(table, tier, used)
		if f < 0:
			return {}
		used.append(f)
		var label := "LED" if count == 1 else H_LED_LABELS[k]
		if not _gate_led(f, table, in_nodes, label, v, tier, plan):
			return {}
	return plan


## A gate function switching the fixed LOAD through a base resistor and an NPN.
func _plan_logic_driver(v: float, tier: int) -> Dictionary:
	var npn := PartLibrary.get_def("npn")
	var gate_def := PartLibrary.get_def("and")
	var load := _pick_load()
	# Saturated: Ic = (V - Vsat) / (LOAD + Rsat), and the gate alone can't drive it.
	var ic := (v - npn.saturation_voltage) / (load + AnalogSolver.SAT_RESISTANCE)
	if v / (load + AnalogSolver.DIGITAL_OUT_R) <= gate_def.max_current or ic > npn.max_current:
		return {}
	# Base: Ib = (V - Vbe) / (Rb + gate R + base R); at most the gate's limit, and
	# enough (with balance.hybrid_drive_margin) to saturate.
	var base_extra := AnalogSolver.DIGITAL_OUT_R + npn.series_resistance
	var head := v - npn.forward_voltage
	var r := _find_range(head / gate_def.max_current - base_extra,
		head * npn.gain / (ic * balance.hybrid_drive_margin) - base_extra)
	if r.is_empty():
		return {}
	var table := JobGenerator._sizes(2, JobGenerator.all_gates())
	var f := _random_func(table, tier, [])
	if f < 0:
		return {}
	var plan := _new_plan(LOGIC_INPUTS, _logic_rows(v))
	var in_nodes := {JobGenerator.input_func(0, 2): "in:A", JobGenerator.input_func(1, 2): "in:B"}
	var build: Array = plan["build"]
	var parts: Array = plan["parts"]
	var out := _gate_tree(f, table, in_nodes, build, parts, "")
	build.append(["r", out, "b", r["recipe"]])
	for i in _recipe_count(r["recipe"]):
		parts.append("resistor")
	build.append(["npn", "b", "c", "0"])
	parts.append("npn")
	build.append(["load", "+", "c", load, LOAD_LABEL])
	plan["load"] = load
	var p := ic * ic * load
	var tol := balance.gen_float(balance.analog_power_tol, tier)
	var off := balance.hybrid_off_watts
	for row in 4:
		if (f >> row) & 1 == 1:
			(plan["checks"] as Array).append({"kind": "power", "load": LOAD_LABEL, "min": p * (1.0 - tol),
				"max": p * (1.0 + tol), "level": row})
		else:
			(plan["checks"] as Array).append({"kind": "power", "load": LOAD_LABEL, "min": 0.0, "max": off,
				"level": row, "off": true})
	plan["key"] = "%d|%s" % [f, load]
	return plan


## SIG at two levels under half the battery and switch A: a comparator (op-amp on a
## divider) makes SIG logic, a gate function of A and it lights the LED.
func _plan_threshold(v: float, tier: int) -> Dictionary:
	var gap := balance.hybrid_threshold_gap
	var top := v / 2.0 - balance.hybrid_threshold_margin
	var s_lo := snappedf(rng.randf_range(0.5, maxf(0.5, top - gap)), 0.5)
	var s_hi := s_lo + gap
	if s_hi > top:
		return {}
	var margin := gap / 4.0
	var d := _find_divider((s_lo + margin) / v, (s_hi - margin) / v)
	if d.is_empty():
		return {}
	var table := JobGenerator._sizes(2, JobGenerator.all_gates())
	var f := _random_func(table, tier, [])
	if f < 0:
		return {}
	# Rows: A (logic) and SIG (low / high level); f reads SIG high as 1.
	var rows: Array = []
	for r in 4:
		rows.append([v * JobGenerator.input_bit(r, 0, 2), s_hi if JobGenerator.input_bit(r, 1, 2) == 1 else s_lo])
	var plan := _new_plan(["A", SIGNAL_LABEL], rows)
	plan["analog_inputs"] = [SIGNAL_LABEL]
	var build: Array = plan["build"]
	var parts: Array = plan["parts"]
	build.append(["r", "+", "t", d["top"]])
	build.append(["r", "t", "0", d["bottom"]])
	for i in int(d["parts"]):
		parts.append("resistor")
	build.append(["opamp", "in:" + SIGNAL_LABEL, "t", "o"])
	parts.append("opamp")
	var in_nodes := {JobGenerator.input_func(0, 2): "in:A", JobGenerator.input_func(1, 2): "o"}
	if not _gate_led(f, table, in_nodes, "LED", v, tier, plan):
		return {}
	plan["key"] = "%.1f|%s" % [s_lo, plan["key"]]
	return plan


# --- Job ---------------------------------------------------------------------------

func _make_hybrid_job(tier: int, boss: bool, v: float, plan: Dictionary) -> JobDef:
	var job := _new_job(tier, boss, flavor.analog_templates if not flavor.analog_templates.is_empty() else flavor.templates,
		str(plan.get("family", "")))
	job.spec_type = "analog"
	var ins: Array = plan["inputs"]
	var rows: Array = plan["rows"]
	job.spec = {"supply": v, "checks": plan["checks"],
		"logic": {"inputs": ins, "rows": rows, "analog": plan["analog_inputs"]}}
	job.base_chips = balance.gen_value(balance.hybrid_base_chips, tier)
	job.base_mult = balance.gen_value(balance.hybrid_base_mult, tier)
	var fixed: Array[Dictionary] = [{"part": "battery", "pos": BATTERY_POS, "label": "%dV" % roundi(v), "value": v}]
	for i in ins.size():
		var top := 0.0
		for row: Array in rows:
			top = maxf(top, float(row[i]))
		fixed.append({"part": "signal", "pos": H_INPUT_POS[i], "label": str(ins[i]), "value": top})
	var leds: Array = plan["leds"]
	for i in leds.size():
		fixed.append({"part": "led", "pos": H_LED_POS[i], "label": leds[i]})
	if plan.has("load"):
		fixed.append({"part": "resistor", "pos": H_LOAD_POS, "label": LOAD_LABEL, "value": float(plan["load"])})
	job.fixed_parts = fixed
	var parts: Array[String] = []
	for id: String in plan["parts"]:
		parts.append(id)
	parts.sort()
	job.reference_parts = PackedStringArray(parts)
	job.par_parts = parts.size() + balance.gen_par_slack
	job.set_meta("analog_reference", plan["build"])
	return job
