class_name SpecResult
extends RefCounted
## Outcome of checking a circuit against a job's spec.

var passed: bool = false
## 0..1, how close to the exact target. Feeds the Precise bonus.
var accuracy: float = 0.0
## Short human-readable reason, shown by Professor Ohm.
var message: String = ""
## Truth tables: one entry per row:
## {"inputs": Dictionary, "expected": Array[int], "actual": Array[int], "ok": bool, "settled": bool, "short": bool}
var rows: Array[Dictionary] = []
var short_nets: Array[int] = []
## Analog specs: one entry per check, in spec order:
## {"kind": "voltage"|"led", "label": String, "value": float, "ok": bool,
##  "target": float, "tol": float} (voltage) or {"min": float, "max": float} (led, amps).
var checks: Array[Dictionary] = []
## Analog specs: the solve (node voltages, part currents) for the Probe and effects.
var analog: AnalogSolver.Result
## Analog specs solved in several states (signal levels, hybrid input rows): the solve
## of each, in order (`analog` is the last).
var analog_states: Array[AnalogSolver.Result] = []
## Analog: part ids of LEDs / diodes that burnt out.
var burnt: Array[int] = []
## Waveform specs: the time-step run (its last step is also in `analog`).
var transient: TransientSolver.Result
## Analog: the battery is shorted.
var short: bool = false
var oscillating: bool = false
