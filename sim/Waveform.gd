class_name Waveform
extends RefCounted
## Reads a sampled signal (an LED's current, a node's voltage) as on/off over time
## and measures it: when it first comes on, how fast it blinks and what share of
## each cycle it is on. Headless.
##
## The first "on" stretch is not a full cycle (a 555 starts with an empty capacitor,
## so its first high lasts longer), so blink rate and duty cycle come from whole
## cycles between rising edges after it.


## samples[i] is the value at time (i + 1) * dt; "on" means above `threshold`.
## {"first_on": seconds (-1 = never), "on_at_end": bool, "rises": int,
##  "freq": Hz (0 = fewer than two rising edges), "duty": 0..1 of each cycle on,
##  "cycles": whole cycles measured}
static func measure(samples: PackedFloat64Array, dt: float, threshold: float) -> Dictionary:
	var out := {"first_on": -1.0, "on_at_end": false, "rises": 0, "freq": 0.0, "duty": 0.0, "cycles": 0}
	var n := samples.size()
	if n == 0 or dt <= 0.0:
		return out
	var rises: Array[int] = []
	var was := false
	var on_steps := PackedInt32Array()  # running count of "on" steps, for duty
	on_steps.resize(n + 1)
	on_steps[0] = 0
	for i in n:
		var on := samples[i] > threshold
		on_steps[i + 1] = on_steps[i] + (1 if on else 0)
		if on and float(out["first_on"]) < 0.0:
			out["first_on"] = (i + 1) * dt
		if on and not was and i > 0:
			rises.append(i)
		was = on
	out["on_at_end"] = was
	out["rises"] = rises.size()
	if rises.size() >= 2:
		var first := rises[0]
		var last := rises.back() as int
		var cycles := rises.size() - 1
		out["cycles"] = cycles
		out["freq"] = cycles / ((last - first) * dt)
		out["duty"] = float(on_steps[last] - on_steps[first]) / float(last - first)
	return out
