class_name AnalogJobGenerator
extends JobGenerator
## Random analog jobs for Analog mode: light LEDs within a current window, hit target
## voltages with resistor dividers, switch an LED with a transistor, amplify or
## compare a signal with an op-amp, hold a reference voltage with a Zener while the
## signal swings. Like the logic generator, difficulty is the
## fewest parts the spec needs, found by search: every series/parallel network of up
## to 3 resistors from the kit (resistor.tres values) is listed with its resistance,
## and each job family solves for the resistance range that meets its spec.
## The minimal build is stored on the job (meta "analog_reference") for the tests.
##
## Families with a transistor, op-amp or Zener drive a "SIG" signal source through two
## levels and check the circuit at each (spec "signal", checks with "level").

const MAX_NET := 3
const LED_ID := "led"
const FAMILIES := ["led", "divider", "two_leds", "ladder", "led_divider", "led_switch", "amplifier",
	"comparator", "zener_ref", "zener_led", "heater", "power_buffer", "power_amp",
	"high_side", "motor_switch", "sensor_divider", "night_light", "heat_alarm", "relay_motor"]
## Families whose minimal build is checked against the spec (a solve per level)
## before the job is dealt: their windows come from formulas that a wrong guess
## (a base left floating, a relay not pulling in) would break.
const VERIFIED_FAMILIES := ["high_side", "motor_switch", "sensor_divider", "night_light", "heat_alarm", "relay_motor"]
## The client's motor (spec "power" checks read it like a LOAD).
const MOTOR_LABEL := "MOTOR"
## relay_motor: the mains and its motor, to the right of the battery side.
const MAINS_POS := Vector2i(28, 4)
const MAINS_MOTOR_POS := Vector2i(20, 14)
const SIGNAL_LABEL := "SIG"
## The fixed resistor power jobs deliver into (spec "power" checks read it).
const LOAD_LABEL := "LOAD"
## Canvas layout (grid cells).
const BATTERY_POS := Vector2i(0, 2)
const LED_POS := [Vector2i(12, 2), Vector2i(12, 8), Vector2i(12, 14), Vector2i(12, 20)]
const PROBE_X := 22
const SIGNAL_POS := Vector2i(4, 12)
const LOAD_POS := Vector2i(12, 12)

## k -> [[resistance, recipe], ...] sorted by resistance. A recipe is a float (one
## resistor) or ["s"|"p", recipe, recipe] (series / parallel).
static var _nets: Array = []
static var _net_r: Array = []  # k -> PackedFloat64Array of resistances (for bisection)

var _led: PartDef


func _init(p_balance: BalanceDef, p_rng: RandomNumberGenerator, p_flavor: JobFlavorDef = null) -> void:
	super(p_balance, p_rng, p_flavor)
	_led = PartLibrary.get_def(LED_ID)
	_build_networks()


func _generate_any(tier: int, boss: bool) -> JobDef:
	var families := tier_families(tier)
	for allow_repeat: bool in [false, true]:
		for attempt in 200:
			var want := balance.gen_value(balance.analog_boss_parts, tier) if boss else rng.randi_range(
				balance.gen_value(balance.analog_parts_min, tier), balance.gen_value(balance.analog_parts_max, tier))
			var family: String = families[rng.randi_range(0, families.size() - 1)]
			var job := _try_family(family, tier, boss, want, allow_repeat)
			if job != null:
				return job
	return null


## The tier's families (balance.analog_families). User decision: not filtered by the
## player's inventory (parts a job needs can be bought).
func tier_families(tier: int) -> Array[String]:
	var out: Array[String] = []
	for f: String in balance.analog_families[clampi(tier - 1, 0, balance.analog_families.size() - 1)].split(","):
		out.append(f.strip_edges())
	return out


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
		"led_switch":
			plan = _plan_led_switch(v, tier)
		"amplifier":
			plan = _plan_amplifier(v, tier)
		"comparator":
			plan = _plan_comparator(v)
		"zener_ref":
			plan = _plan_zener_ref(tier)
		"zener_led":
			var zr := _plan_zener_ref(tier)
			var zl := _plan_led(v, tier, "LED")
			if not zr.is_empty() and not zl.is_empty():
				plan = _combine(zr, zl)
		"heater":
			plan = _plan_heater(v, tier)
		"power_buffer":
			plan = _plan_power(v, tier, false)
		"power_amp":
			plan = _plan_power(v, tier, true)
		"high_side":
			plan = _plan_high_side(v, tier)
		"motor_switch":
			plan = _plan_motor_switch(v, tier)
		"sensor_divider":
			plan = _plan_sensor_divider(v, tier)
		"night_light":
			plan = _plan_sensor_switch(v, tier, "ldr")
		"heat_alarm":
			plan = _plan_sensor_switch(v, tier, "thermistor")
		"relay_motor":
			plan = _plan_relay_motor(v, tier)
	if plan.is_empty() or int(plan["parts"]) != want:
		return null
	var key := "%s|%s|%s" % [family, v, plan["key"]]
	if _used.has(key) and not allow_repeat:
		return null
	plan["family"] = family
	var job := _make_analog_job(tier, boss, v, plan)
	if not _in_window(job):
		return null
	if VERIFIED_FAMILIES.has(family) and not SpecChecker.check_analog(job.spec, reference_readings(job)).passed:
		return null
	_used[key] = true
	return job


# --- Families ----------------------------------------------------------------------
# Each plan: {"parts": int, "checks": Array (spec checks), "leds": [labels],
#  "probes": [labels], "build": [[type, a, b, value_or_recipe], ...] node names:
#  "+" battery +, "0" reference, "s" the signal source, anything else an inner node;
#  "key": String}. Optional: "signal": [levels] (volts), "active": [part ids beyond
#  resistors]. Build entries: ["r", a, b, recipe], ["led", a, k, label],
#  ["probe", node, "", label], ["npn", b, c, e], ["opamp", plus, minus, out],
#  ["zener", a, k, volts], ["load", a, b, ohms, label] (the fixed LOAD resistor;
#  the plan then has "load": ohms).

## A random LED current window for `tier`: {"lo": amps, "hi": amps, "center": amps}.
func _led_window(tier: int) -> Dictionary:
	var width := balance.gen_float(balance.analog_led_window_ma, tier) / 1000.0
	var c_lo := balance.analog_led_center_min_ma / 1000.0 + width / 2.0
	var c_hi := minf(balance.analog_led_center_max_ma / 1000.0, _led.max_current) - width / 2.0
	var center := snappedf(rng.randf_range(c_lo, maxf(c_lo, c_hi)), 0.0005)
	return {"lo": center - width / 2.0, "hi": center + width / 2.0, "center": center}


## An LED (labelled `label`) whose current must sit in a window.
func _plan_led(v: float, tier: int, label: String) -> Dictionary:
	var w := _led_window(tier)
	var lo: float = w["lo"]
	var hi: float = w["hi"]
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
		"key": "%s:%.4f" % [label, float(w["center"])], "lo": lo, "hi": hi}


## Two LEDs with different brightness windows (no overlap), so one shared resistor
## can't feed both: each needs its own network.
func _plan_two_leds(v: float, tier: int) -> Dictionary:
	var a := _plan_led(v, tier, "LED1")
	if a.is_empty():
		return {}
	# Wide windows (tier 1) rarely miss each other: draw LED2's a few times.
	for attempt in 8:
		var b := _plan_led(v, tier, "LED2")
		if not b.is_empty() and (float(a["hi"]) < float(b["lo"]) or float(b["hi"]) < float(a["lo"])):
			return _combine(a, b)
	return {}


static func _combine(a: Dictionary, b: Dictionary) -> Dictionary:
	var out := {"parts": int(a["parts"]) + int(b["parts"]), "checks": a["checks"] + b["checks"],
		"build": a["build"] + b["build"], "leds": a["leds"] + b["leds"], "probes": a["probes"] + b["probes"],
		"key": "%s|%s" % [a["key"], b["key"]]}
	var active: Array = a.get("active", []) + b.get("active", [])
	if not active.is_empty():
		out["active"] = active
	# At most one side drives the signal source.
	if a.has("signal") or b.has("signal"):
		out["signal"] = a.get("signal", b.get("signal"))
	return out

## A probe that must read a target voltage: two networks (top and bottom of a divider).
func _plan_divider(v: float, tier: int, labels: Array) -> Dictionary:
	var tol := balance.gen_float(balance.analog_volt_tol, tier)
	var target := snappedf(rng.randf_range(0.5 + tol, v - 0.5 - tol), 0.1)
	var d := _find_divider((target - tol) / v, (target + tol) / v)
	if d.is_empty():
		return {}
	var out: String = labels[0]
	return {"parts": d["parts"], "build": [["r", "+", "o1", d["top"]], ["r", "o1", "0", d["bottom"]], ["probe", "o1", "", out]],
		"checks": [{"kind": "voltage", "probe": out, "target": target, "tol": tol}],
		"leds": [], "probes": [out], "key": "%.2f" % target}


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


## Transistor switch: the LED must stay dark with SIG at 0 V and sit in a current
## window with SIG high. SIG is too weak to light the LED itself (internal
## resistance), so an NPN switches it: + -> R -> LED -> C, B on SIG, E to ground.
## Minimal build: the transistor (saturated) and the LED's resistor network.
func _plan_led_switch(v: float, tier: int) -> Dictionary:
	var npn := PartLibrary.get_def("npn")
	var sig := PartLibrary.get_def("signal")
	var high := balance.analog_signal_high
	var w := _led_window(tier)
	var lo: float = w["lo"]
	var hi: float = w["hi"]
	# The signal alone must not light the LED into its window.
	if (high - _led.forward_voltage) / (sig.series_resistance + _led.series_resistance) >= lo:
		return {}
	# The base must drive the transistor into saturation (straight from SIG).
	var ib := (high - npn.forward_voltage) / (sig.series_resistance + npn.series_resistance)
	if npn.gain * ib < hi:
		return {}
	# Saturated: I = (V - Vf - Vsat) / (R + Rs + Rsat)
	var head := v - _led.forward_voltage - npn.saturation_voltage
	if head <= 0.0:
		return {}
	var extra := _led.series_resistance + AnalogSolver.SAT_RESISTANCE
	var r := _find_range(head / hi - extra, head / lo - extra)
	if r.is_empty():
		return {}
	var off := balance.analog_off_ma / 1000.0
	return {"parts": int(r["k"]) + 1, "active": ["npn"], "signal": [0.0, high],
		"build": [["r", "+", "a", r["recipe"]], ["led", "a", "c", "LED"], ["npn", "s", "c", "0"]],
		"checks": [{"kind": "led", "led": "LED", "min": 0.0, "max": off, "level": 0, "off": true},
			{"kind": "led", "led": "LED", "min": lo, "max": hi, "level": 1}],
		"leds": ["LED"], "probes": [], "key": "%.4f" % float(w["center"])}


## Op-amp amplifier: OUT must read gain x SIG at two signal levels (so no fixed
## divider can fake it). Non-inverting: gain = 1 + Rf / Rg.
func _plan_amplifier(v: float, tier: int) -> Dictionary:
	var tol := balance.gen_float(balance.analog_volt_tol, tier)
	var s1 := snappedf(rng.randf_range(0.3, 1.0), 0.1)
	var s2 := 2.0 * s1
	var g_max := (v - 0.5) / s2
	if g_max < balance.analog_gain_min:
		return {}
	var g := snappedf(rng.randf_range(balance.analog_gain_min, g_max), 0.1)
	var t1 := snappedf(g * s1, 0.01)
	var t2 := snappedf(g * s2, 0.01)
	# The reference gain keeps 10% of the tolerance spare: the op-amp's finite gain
	# reads a hair under the ideal ratio, which mustn't fail a build on the edge.
	var inner := tol * 0.9
	var g_lo := maxf((t1 - inner) / s1, (t2 - inner) / s2)
	var g_hi := minf((t1 + inner) / s1, (t2 + inner) / s2)
	# The feedback divider hangs on the op-amp's output: keep its current in bounds.
	var op_limit := PartLibrary.get_def("opamp").max_current * 0.8
	if g_hi < g_lo or g_lo <= 1.0:
		return {}
	# Fewest resistors: Rf in [Rg (g_lo - 1), Rg (g_hi - 1)].
	for total in range(2, 2 * MAX_NET + 1):
		for kg in range(1, MAX_NET + 1):
			var kf := total - kg
			if kf < 1 or kf > MAX_NET:
				continue
			for entry: Array in _nets[kg]:
				var rg: float = entry[0]
				var rf := _find_k(kf, rg * (g_lo - 1.0), rg * (g_hi - 1.0))
				if not rf.is_empty() and t2 / (rg + float(rf["r"])) <= op_limit:
					return {"parts": total + 1, "active": ["opamp"], "signal": [s1, s2],
						"build": [["opamp", "s", "m", "o"], ["r", "o", "m", rf["recipe"]], ["r", "m", "0", entry[1]], ["probe", "o", "", "OUT"]],
						"checks": [{"kind": "voltage", "probe": "OUT", "target": t1, "tol": tol, "level": 0},
							{"kind": "voltage", "probe": "OUT", "target": t2, "tol": tol, "level": 1}],
						"leds": [], "probes": ["OUT"], "key": "%.1fx%.1f" % [s1, g]}
	return {}


## Op-amp comparator: OUT low with SIG below a threshold, high (the battery's
## voltage) above it. The threshold comes from a divider on the − input.
func _plan_comparator(v: float) -> Dictionary:
	var gap := balance.analog_comparator_gap
	var s_lo := snappedf(rng.randf_range(1.0, maxf(1.0, v - gap - 1.0)), 0.5)
	var s_hi := s_lo + gap
	if s_hi > v - 0.5:
		return {}
	# Threshold strictly between the levels, with some margin.
	var margin := gap / 4.0
	var d := _find_divider((s_lo + margin) / v, (s_hi - margin) / v)
	if d.is_empty():
		return {}
	var tol := balance.analog_comparator_tol
	return {"parts": int(d["parts"]) + 1, "active": ["opamp"], "signal": [s_lo, s_hi],
		"build": [["r", "+", "t", d["top"]], ["r", "t", "0", d["bottom"]], ["opamp", "s", "t", "o"], ["probe", "o", "", "OUT"]],
		"checks": [{"kind": "voltage", "probe": "OUT", "target": 0.0, "tol": tol, "level": 0},
			{"kind": "voltage", "probe": "OUT", "target": v, "tol": tol, "level": 1}],
		"leds": [], "probes": ["OUT"], "key": "%.1f" % s_lo}


## A random LOAD resistance from balance.analog_loads (ohms).
func _pick_load() -> float:
	var loads := balance.analog_loads
	return float(loads[rng.randi_range(0, loads.size() - 1)])


## Heater: the battery must deliver a power window into the fixed LOAD resistor,
## through a resistor network: P = I² RL with I = V / (R + RL).
func _plan_heater(v: float, tier: int) -> Dictionary:
	var rl := _pick_load()
	var f := balance.gen_float(balance.analog_power_tol, tier)
	# Well under the LOAD straight across the battery (which needs no parts).
	var pc := snappedf(rng.randf_range(0.1, 0.5) * v * v / rl, 0.001)
	var lo := pc * (1.0 - f)
	var hi := pc * (1.0 + f)
	var r := _find_range(v / sqrt(hi / rl) - rl, v / sqrt(lo / rl) - rl)
	if r.is_empty():
		return {}
	return {"parts": r["k"], "load": rl,
		"build": [["r", "+", "h", r["recipe"]], ["load", "h", "0", rl, LOAD_LABEL]],
		"checks": [{"kind": "power", "load": LOAD_LABEL, "min": lo, "max": hi}],
		"leds": [], "probes": [], "key": "h%d/%.3f" % [roundi(rl), pc]}


## Power stage: the LOAD must get (gain x SIG)² / RL at both signal levels. That
## current is past the op-amp's output limit, so an NPN emitter follower inside the
## op-amp's feedback loop carries it (collector on +, emitter on LOAD). With `gain`,
## a feedback divider sets the gain (non-inverting: 1 + Rf / Rg); without, it's a
## unity-gain buffer (op-amp − straight to the emitter).
func _plan_power(v: float, tier: int, gain: bool) -> Dictionary:
	var rl := _pick_load()
	var f := balance.gen_float(balance.analog_power_tol, tier)
	var op_limit := PartLibrary.get_def("opamp").max_current
	var npn := PartLibrary.get_def("npn")
	# Headroom: the emitter sits a Vbe (and the base resistor's drop) under the
	# op-amp's output, which can't pass the battery.
	var v_top := v - 1.5
	var s1 := snappedf(rng.randf_range(0.5, 2.5), 0.1)
	var s2 := 2.0 * s1
	var g := 1.0
	if gain:
		var g_max := v_top / s2
		if g_max < balance.analog_gain_min:
			return {}
		g = snappedf(rng.randf_range(balance.analog_gain_min, g_max), 0.1)
	var t1 := g * s1
	var t2 := g * s2
	var i2 := t2 / rl
	if t2 > v_top or i2 < op_limit * 1.5 or i2 > npn.max_current * 0.8:
		return {}
	var checks: Array = []
	var levels := [t1, t2]
	for k in 2:
		var pc: float = levels[k] * levels[k] / rl
		checks.append({"kind": "power", "load": LOAD_LABEL, "min": pc * (1.0 - f), "max": pc * (1.0 + f), "level": k})
	var plan := {"load": rl, "active": ["opamp", "npn"], "signal": [s1, s2], "checks": checks,
		"leds": [], "probes": [], "key": "p%d/%.1fx%.1f" % [roundi(rl), s1, g]}
	if not gain:
		plan["parts"] = 2
		plan["build"] = [["opamp", "s", "e", "b"], ["npn", "b", "+", "e"], ["load", "e", "0", rl, LOAD_LABEL]]
		return plan
	# Gain window from the power window (load volts = sqrt(P RL)), 10% of it spare.
	var g_lo := g * sqrt(1.0 - f * 0.9)
	var g_hi := g * sqrt(1.0 + f * 0.9)
	if g_lo <= 1.0:
		return {}
	for total in range(2, 2 * MAX_NET + 1):
		for kg in range(1, MAX_NET + 1):
			var kf := total - kg
			if kf < 1 or kf > MAX_NET:
				continue
			for entry: Array in _nets[kg]:
				var rg: float = entry[0]
				var rf := _find_k(kf, rg * (g_lo - 1.0), rg * (g_hi - 1.0))
				if not rf.is_empty():
					plan["parts"] = 2 + total
					plan["build"] = [["opamp", "s", "m", "b"], ["npn", "b", "+", "e"], ["r", "e", "m", rf["recipe"]],
						["r", "m", "0", entry[1]], ["load", "e", "0", rl, LOAD_LABEL]]
					return plan
	return {}


## Zener reference: OUT must hold the Zener's voltage at both signal levels, which a
## divider can't (its output scales with SIG). SIG's internal resistance limits the
## current, so the minimal build is one Zener from SIG (K) to ground (A).
func _plan_zener_ref(tier: int) -> Dictionary:
	var zener := PartLibrary.get_def("zener")
	var vz: float = zener.values[rng.randi_range(0, zener.values.size() - 1)]
	var tol := balance.gen_float(balance.analog_volt_tol, tier)
	var s1 := ceilf((vz + 1.0) * 2.0) / 2.0
	var s2 := s1 + balance.analog_zener_swing
	return {"parts": 1, "active": ["zener"], "signal": [s1, s2],
		"build": [["zener", "0", "s", vz], ["probe", "s", "", "OUT"]],
		"checks": [{"kind": "voltage", "probe": "OUT", "target": vz, "tol": tol, "level": 0},
			{"kind": "voltage", "probe": "OUT", "target": vz, "tol": tol, "level": 1}],
		"leds": [], "probes": ["OUT"], "key": "z%.1f" % vz}


## High-side switch: the LED is lit while SIG sits at 0 V and dark while SIG is at
## the battery's voltage. A PNP does it in one: emitter on +, base on SIG (whose own
## resistance limits the base current), collector -> resistor -> LED -> ground.
## TODO(design): an NPN shunting the LED (resistor from +, NPN across the LED) passes
## with as many parts; it wastes current while the LED is off, which no check sees.
func _plan_high_side(v: float, tier: int) -> Dictionary:
	var pnp := PartLibrary.get_def("pnp")
	var sig := PartLibrary.get_def("signal")
	var w := _led_window(tier)
	var lo: float = w["lo"]
	var hi: float = w["hi"]
	var ib := (v - pnp.forward_voltage) / (sig.series_resistance + pnp.series_resistance)
	if pnp.gain * ib < hi * 1.2:
		return {}
	var head := v - _led.forward_voltage - pnp.saturation_voltage
	if head <= 0.0:
		return {}
	var extra := _led.series_resistance + AnalogSolver.SAT_RESISTANCE
	var r := _find_range(head / hi - extra, head / lo - extra)
	if r.is_empty():
		return {}
	var off := balance.analog_off_ma / 1000.0
	return {"parts": int(r["k"]) + 1, "active": ["pnp"], "signal": [0.0, v],
		"build": [["pnp", "s", "c", "+"], ["r", "c", "a", r["recipe"]], ["led", "a", "0", "LED"]],
		"checks": [{"kind": "led", "led": "LED", "min": lo, "max": hi, "level": 0},
			{"kind": "led", "led": "LED", "min": 0.0, "max": off, "level": 1, "off": true}],
		"leds": ["LED"], "probes": [], "key": "hs%.4f" % float(w["center"])}


## Motor switch: SIG runs the client's MOTOR, which draws more than an NPN takes. A
## MOSFET switches it: gate on SIG (it draws nothing), drain on the motor, source to
## ground. The power window comes off the simulated build.
func _plan_motor_switch(v: float, tier: int) -> Dictionary:
	var fet := PartLibrary.get_def("mosfet")
	var npn := PartLibrary.get_def("npn")
	var bat := PartLibrary.get_def("battery")
	var fits: Array[float] = []
	for rm: float in balance.motor_ohms:
		var amps := v / (rm + fet.series_resistance)
		if amps > npn.max_current * 1.1 and amps < bat.max_current * 0.9 and amps < fet.max_current:
			fits.append(rm)
	if fits.is_empty() or balance.analog_signal_high <= fet.forward_voltage + 0.5:
		return {}
	var rm := fits[rng.randi_range(0, fits.size() - 1)]
	var amps := v / (rm + fet.series_resistance)
	var p := amps * amps * rm
	var f := balance.gen_float(balance.analog_power_tol, tier)
	return {"parts": 1, "active": ["mosfet"], "signal": [0.0, balance.analog_signal_high], "motor": rm,
		"build": [["mosfet", "s", "m", "0"], ["motor", "+", "m", rm, MOTOR_LABEL]],
		"checks": [{"kind": "power", "load": MOTOR_LABEL, "min": 0.0, "max": balance.hybrid_off_watts, "level": 0, "off": true},
			{"kind": "power", "load": MOTOR_LABEL, "min": p * (1.0 - f), "max": p * (1.0 + f), "level": 1}],
		"leds": [], "probes": [], "key": "m%d" % roundi(rm)}


## The surroundings a sensor reads, as a spec signal: LIGHT (BRIGHT then DARK) for an
## LDR, HEAT (COLD then HOT) for a thermistor. Level 0 is the one the client's
## device rests at.
func _env_signal(kind: String) -> Dictionary:
	var lo := balance.sensor_levels[0]
	var hi := balance.sensor_levels[1]
	if kind == "ldr":
		return {"label": "LIGHT", "levels": [hi, lo], "names": ["BRIGHT", "DARK"]}
	return {"label": "HEAT", "levels": [lo, hi], "names": ["COLD", "HOT"]}


## Sensor divider: OUT must read one voltage at each level of the surroundings. The
## sensor and one resistor divide the battery: the sensor on the bottom (an LDR, OUT
## rises as it darkens) or the top (a thermistor, OUT rises as it warms).
func _plan_sensor_divider(v: float, tier: int) -> Dictionary:
	var kind: String = ["ldr", "thermistor"][rng.randi_range(0, 1)]
	var sensor := PartLibrary.get_def(kind)
	var env := _env_signal(kind)
	var tol := balance.gen_float(balance.analog_volt_tol, tier)
	var kit: Array = _nets[1]
	var r: float = kit[rng.randi_range(0, kit.size() - 1)][0]
	var targets: Array[float] = []
	for amount: Variant in env["levels"]:
		var rs := AnalogSolver.sensor_ohms(sensor, float(amount))
		var out := v * rs / (r + rs) if kind == "ldr" else v * r / (r + rs)
		targets.append(snappedf(out, 0.01))
	# Both readings well inside the battery and far enough apart to tell.
	if targets[0] < 0.5 or targets[1] > v - 0.5 or targets[1] - targets[0] < 4.0 * tol:
		return {}
	var build: Array = [["probe", "o", "", "OUT"]]
	if kind == "ldr":
		build.append_array([["r", "+", "o", r], [kind, "o", "0"]])
	else:
		build.append_array([[kind, "+", "o"], ["r", "o", "0", r]])
	return {"parts": 2, "active": [kind], "env": env,
		"build": build,
		"checks": [{"kind": "voltage", "probe": "OUT", "target": targets[0], "tol": tol, "level": 0},
			{"kind": "voltage", "probe": "OUT", "target": targets[1], "tol": tol, "level": 1}],
		"leds": [], "probes": ["OUT"], "key": "%s%d" % [kind, roundi(r)]}


## Night light (LDR) / heat alarm (thermistor): the LED dark at rest, lit in a
## current window when it gets dark / hot. The sensor and a bias resistor divide the
## battery into an NPN's base (the sensor on the bottom for dark, on top for hot), so
## the base sits under a diode drop at rest and drives the transistor into
## saturation at the other level; the LED has its own resistor on the collector.
func _plan_sensor_switch(v: float, tier: int, kind: String) -> Dictionary:
	var npn := PartLibrary.get_def("npn")
	var sensor := PartLibrary.get_def(kind)
	var env := _env_signal(kind)
	var w := _led_window(tier)
	var lo: float = w["lo"]
	var hi: float = w["hi"]
	var head := v - _led.forward_voltage - npn.saturation_voltage
	if head <= 0.0:
		return {}
	var extra := _led.series_resistance + AnalogSolver.SAT_RESISTANCE
	var led_r := _find_range(head / hi - extra, head / lo - extra)
	if led_r.is_empty():
		return {}
	var rest := AnalogSolver.sensor_ohms(sensor, float(env["levels"][0]))
	var act := AnalogSolver.sensor_ohms(sensor, float(env["levels"][1]))
	var bias: Dictionary = {}
	for k in range(1, MAX_NET + 1):
		var fits: Array = []
		for e: Array in _nets[k]:
			var rb: float = e[0]
			# Base node's Thevenin voltage and resistance with the sensor at `rs`.
			var at := func(rs: float) -> Array[float]:
				var bottom := rs if kind == "ldr" else rb
				var top := rb if kind == "ldr" else rs
				return [v * bottom / (top + bottom), top * bottom / (top + bottom)]
			var off: Array[float] = at.call(rest)
			var on: Array[float] = at.call(act)
			var ib := (on[0] - npn.forward_voltage) / (on[1] + npn.series_resistance)
			if off[0] < npn.forward_voltage - 0.1 and npn.gain * ib >= hi * balance.sensor_drive_margin:
				fits.append(e)
		if not fits.is_empty():
			var pick: Array = fits[rng.randi_range(0, fits.size() - 1)]
			bias = {"k": k, "recipe": pick[1]}
			break
	if bias.is_empty():
		return {}
	var build: Array = [["r", "+", "a", led_r["recipe"]], ["led", "a", "c", "LED"], ["npn", "b", "c", "0"]]
	if kind == "ldr":
		build.append_array([["r", "+", "b", bias["recipe"]], [kind, "b", "0"]])
	else:
		build.append_array([[kind, "+", "b"], ["r", "b", "0", bias["recipe"]]])
	var off_ma := balance.analog_off_ma / 1000.0
	return {"parts": int(led_r["k"]) + int(bias["k"]) + 2, "active": ["npn", kind], "env": env, "build": build,
		"checks": [{"kind": "led", "led": "LED", "min": 0.0, "max": off_ma, "level": 0, "off": true},
			{"kind": "led", "led": "LED", "min": lo, "max": hi, "level": 1}],
		"leds": ["LED"], "probes": [], "key": "%s%.4f" % [kind, float(w["center"])]}


## Relay motor: SIG switches the client's MAINS motor. Nothing on the battery side
## may touch the mains (a transistor there burns at the mains' volts), so a relay
## does: its coil is driven from the battery by an NPN on SIG (SIG alone can't pull
## it in), its contact closes the motor's mains loop. The power window comes off the
## simulated build.
func _plan_relay_motor(v: float, tier: int) -> Dictionary:
	var relay := PartLibrary.get_def("relay")
	var npn := PartLibrary.get_def("npn")
	var sig := PartLibrary.get_def("signal")
	# The transistor must give the coil its pull-in current: as much as the base allows,
	# as much as the coil lets through.
	var ib := (balance.analog_signal_high - npn.forward_voltage) / (sig.series_resistance + npn.series_resistance)
	var coil := minf(npn.gain * ib, (v - npn.saturation_voltage) / relay.series_resistance)
	if coil < relay.pull_in_current * 1.2:
		return {}
	var rm: float = balance.mains_motor_ohms[rng.randi_range(0, balance.mains_motor_ohms.size() - 1)]
	var amps := balance.mains_volts / (rm + AnalogSolver.RELAY_CONTACT_R)
	if amps > relay.max_current * 0.8:
		return {}
	var p := amps * amps * rm
	var f := balance.gen_float(balance.analog_power_tol, tier)
	return {"parts": 2, "active": ["npn", "relay"], "signal": [0.0, balance.analog_signal_high], "motor": rm,
		"aux_mains": balance.mains_volts,
		"build": [["npn", "s", "k", "0"], ["relay", "+", "k", "L", "m"], ["motor", "m", "N", rm, MOTOR_LABEL]],
		"checks": [{"kind": "power", "load": MOTOR_LABEL, "min": 0.0, "max": balance.hybrid_off_watts, "level": 0, "off": true},
			{"kind": "power", "load": MOTOR_LABEL, "min": p * (1.0 - f), "max": p * (1.0 + f), "level": 1}],
		"leds": [], "probes": [], "key": "rm%d" % roundi(rm)}


## Fewest-resistor divider with Vout / V in [lo, hi]:
## {"parts": int, "top": recipe, "bottom": recipe} or {}.
static func _find_divider(lo: float, hi: float) -> Dictionary:
	if lo <= 0.0 or hi >= 1.0 or hi < lo:
		return {}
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
					return {"parts": total, "top": entry[1], "bottom": r["recipe"]}
	return {}


# --- Job ---------------------------------------------------------------------------

func _make_analog_job(tier: int, boss: bool, v: float, plan: Dictionary) -> JobDef:
	var job := _new_job(tier, boss, flavor.analog_templates if not flavor.analog_templates.is_empty() else flavor.templates,
		str(plan.get("family", "")))
	job.spec_type = "analog"
	job.spec = {"supply": v, "checks": plan["checks"]}
	job.base_chips = balance.gen_value(balance.analog_base_chips, tier)
	job.base_mult = balance.gen_value(balance.analog_base_mult, tier)
	var fixed: Array[Dictionary] = [{"part": "battery", "pos": BATTERY_POS, "label": "%dV" % roundi(v), "value": v}]
	if plan.get("mains", false):
		# Power supplies: mains instead of the battery; "supply" only scales the scope.
		var hz := PartLibrary.get_def("mains").frequency
		job.spec["mains"] = {"volts": balance.mains_volts, "hz": hz}
		job.spec["supply"] = float(plan["scale"])
		fixed = [{"part": "mains", "pos": BATTERY_POS, "label": "MAINS", "value": balance.mains_volts}]
	var levels: Array = plan.get("signal", [])
	if not levels.is_empty():
		job.spec["signal"] = {"label": SIGNAL_LABEL, "levels": levels}
		fixed.append({"part": "signal", "pos": SIGNAL_POS, "label": SIGNAL_LABEL, "value": float(levels.back())})
	if plan.has("env"):
		# The surroundings a sensor reads: no part on the canvas, every sensor sees it.
		var env: Dictionary = (plan["env"] as Dictionary).duplicate(true)
		env["env"] = true
		job.spec["signal"] = env
	if plan.has("aux_mains"):
		# A second supply on the client's side (relay jobs): the mains and its motor.
		job.spec["aux_mains"] = float(plan["aux_mains"])
		fixed.append({"part": "mains", "pos": MAINS_POS, "label": "MAINS", "value": float(plan["aux_mains"])})
		fixed.append({"part": "motor", "pos": MAINS_MOTOR_POS, "label": MOTOR_LABEL, "value": float(plan["motor"])})
	elif plan.has("motor"):
		fixed.append({"part": "motor", "pos": LOAD_POS, "label": MOTOR_LABEL, "value": float(plan["motor"])})
	var leds: Array = plan["leds"]
	for i in leds.size():
		fixed.append({"part": "led", "pos": LED_POS[i], "label": leds[i]})
	if plan.has("load"):
		fixed.append({"part": "resistor", "pos": LOAD_POS, "label": LOAD_LABEL, "value": float(plan["load"])})
	var probes: Array = plan["probes"]
	for i in probes.size():
		var y := 5 if probes.size() == 1 and leds.is_empty() else (8 if probes.size() == 1 else 3 + 5 * i)
		fixed.append({"part": "probe", "pos": Vector2i(PROBE_X, y), "label": probes[i]})
	job.fixed_parts = fixed
	var parts: Array[String] = []
	for id: String in plan.get("active", []):
		parts.append(id)
	for b: Array in plan["build"]:
		if b[0] == "r":
			for i in _recipe_count(b[3]):
				parts.append("resistor")
	job.reference_parts = PackedStringArray(parts)
	job.par_parts = parts.size() + balance.gen_par_slack
	job.set_meta("analog_reference", plan["build"])
	return job


## Solves the job's stored minimal build and returns SpecChecker.check_analog
## readings (one solve per signal level, like SpecChecker.analog_readings).
static func reference_readings(job: JobDef) -> Dictionary:
	# Hybrid jobs: one solve per input row; input labelled L sits on node "in:L".
	var rows := SpecChecker.input_rows(job.spec)
	if not rows.is_empty():
		var row_states: Array = []
		for row: Dictionary in rows:
			var inputs: Dictionary = {}
			for label: String in row:
				inputs["in:" + label] = row[label]
			row_states.append(_reference_readings_at(job, 0.0, inputs))
		return SpecChecker.combine_states(row_states)
	var sig: Dictionary = job.spec.get("signal", {})
	var levels: Array = sig.get("levels", [])
	if levels.is_empty():
		return _reference_readings_at(job, 0.0)
	var states: Array = []
	for lv: Variant in levels:
		states.append(_reference_readings_at(job, float(lv)))
	return SpecChecker.combine_states(states)


## `inputs`: extra signal sources, node name -> volts (hybrid jobs' A, B, SIG).
static func _reference_readings_at(job: JobDef, signal_volts: float, inputs: Dictionary = {}) -> Dictionary:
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
	var loads: Dictionary = {}  # label -> [part id, ohms]
	var next_id := 1
	var env := SpecChecker.is_env(job.spec)
	if job.spec.has("signal") and not env:
		circuit.add("source", node.call("s"), -1, signal_volts, PartLibrary.get_def("signal"), next_id)
		next_id += 1
	if job.spec.has("aux_mains"):
		# The client's mains: its own loop between "L" and "N", not the battery's ground.
		circuit.add("mains", node.call("L"), node.call("N"), float(job.spec["aux_mains"]), PartLibrary.get_def("mains"), next_id)
		next_id += 1
	for name: String in inputs:
		circuit.add("source", node.call(name), -1, float(inputs[name]), PartLibrary.get_def("signal"), next_id)
		next_id += 1
	for b: Array in build:
		match b[0]:
			"gate":
				# ["gate", op, input nodes..., output node]
				var gate_pins := PackedInt32Array()
				for k in range(2, b.size()):
					gate_pins.append(node.call(b[k]))
				var gate := circuit.add(str(b[1]), gate_pins[0], gate_pins[gate_pins.size() - 1], 0.0,
					PartLibrary.get_def(str(b[1])), next_id)
				gate.pins = gate_pins
				next_id += 1
			"r":
				next_id = _add_recipe(circuit, res_def, b[3], node.call(b[1]), node.call(b[2]), next_id)
			"led":
				led_ids[b[3]] = next_id
				circuit.add("led", node.call(b[1]), node.call(b[2]), 0.0, led_def, next_id)
				next_id += 1
			"zener":
				circuit.add("zener", node.call(b[1]), node.call(b[2]), float(b[3]), PartLibrary.get_def("zener"), next_id)
				next_id += 1
			"npn", "opamp", "pnp", "mosfet":
				var tdef := PartLibrary.get_def(str(b[0]))
				circuit.add(tdef.sim_type, node.call(b[1]), node.call(b[2]), 0.0, tdef, next_id, node.call(b[3]))
				next_id += 1
			"ldr", "thermistor":
				# The sensor reads the level being solved (the spec's env signal).
				circuit.add(str(b[0]), node.call(b[1]), node.call(b[2]), signal_volts, PartLibrary.get_def(str(b[0])), next_id)
				next_id += 1
			"relay":
				var rp := PackedInt32Array([node.call(b[1]), node.call(b[2]), node.call(b[3]), node.call(b[4])])
				var rel := circuit.add("relay", rp[0], rp[1], 0.0, PartLibrary.get_def("relay"), next_id, rp[2])
				rel.pins = rp
				next_id += 1
			"motor":
				loads[b[4]] = [next_id, float(b[3])]
				circuit.add("motor", node.call(b[1]), node.call(b[2]), float(b[3]), PartLibrary.get_def("motor"), next_id)
				next_id += 1
			"load":
				loads[b[4]] = [next_id, float(b[3])]
				circuit.add("resistor", node.call(b[1]), node.call(b[2]), float(b[3]), res_def, next_id)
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
	var res := AnalogSolver.solve_circuit(circuit)
	var burnt: Array[int] = []
	for id: int in res.burnt:
		burnt.append(id)
	var readings := {"result": res, "probes": {}, "leds": {}, "loads": {}, "burnt": burnt}
	for label: String in probes:
		readings["probes"][label] = res.volts_at_node(probes[label])
	for label: String in led_ids:
		readings["leds"][label] = res.current_of(led_ids[label])
	for label: String in loads:
		var i := res.current_of(int(loads[label][0]))
		readings["loads"][label] = i * i * float(loads[label][1])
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
		return {"k": k, "recipe": (_nets[k] as Array)[i][1], "r": rs[i]}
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
