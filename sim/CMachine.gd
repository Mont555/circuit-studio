class_name CMachine
extends RefCounted
## Runs a CCompiler.Program: the Embedded mode's microcontroller. Every instruction
## costs one clock cycle and delay(ms) skips its cycles, so run_until(t) stops at a
## time and resumes from there: a TransientSolver step can run the chip, read its
## pins, and go on. A busy loop (while (1) {}) just burns time, it never hangs the
## game. Node-free (sim/).
##
## Pins 0..PIN_COUNT-1 start as inputs. digitalWrite / analogWrite make a pin an
## output (pinMode does too, or turns it back into an input); the host reads
## pin_output / pin_level and sets pin_volts for the reads.
## TODO(design): writes make a pin an output without pinMode, for shorter sketches.

const PIN_COUNT := 6
const MAX_DEPTH := 64
const Op := CCompiler.Op

var program: CCompiler.Program
var cycles_per_ms: int
var cycles := 0
var pc := 0
var stack: Array[int] = []
var locals: Array[int] = []
## Return pc and caller's locals base, two entries per call.
var frames: Array[int] = []
var globals: Array[int] = []
var _base := 0
## Per pin: driven by the chip, and its level 0..255 (digital HIGH = 255).
var pin_output: Array[bool] = []
var pin_level: Array[int] = []
## Per pin: the volts outside, set by the host before running (reads use them).
var pin_volts: Array[float] = []
var supply_volts := 5.0
var crashed := false
var error := ""
var error_line := 0


func _init(p_program: CCompiler.Program, p_cycles_per_ms: int) -> void:
	program = p_program
	cycles_per_ms = maxi(p_cycles_per_ms, 1)
	reset()


## Power-on: code from the start, globals 0, every pin an input at 0 V.
func reset() -> void:
	cycles = 0
	pc = 0
	_base = 0
	stack.clear()
	locals.clear()
	frames.clear()
	globals.clear()
	globals.resize(program.globals)
	globals.fill(0)
	pin_output.clear()
	pin_level.clear()
	pin_volts.clear()
	for p in PIN_COUNT:
		pin_output.append(false)
		pin_level.append(0)
		pin_volts.append(0.0)
	crashed = false
	error = ""
	error_line = 0


func time_ms() -> float:
	return float(cycles) / cycles_per_ms


func global_value(name: String) -> int:
	return globals[program.global_slots[name]] if program.global_slots.has(name) else 0


## Output duty 0..1 of a pin the chip drives, or -1 for an input.
func pin_duty(pin: int) -> float:
	return pin_level[pin] / 255.0 if pin_output[pin] else -1.0


func _crash(msg: String) -> void:
	crashed = true
	error_line = program.lines[maxi(pc - 1, 0)]
	error = "line %d: %s" % [error_line, msg] if error_line > 0 else msg


## Runs until the chip's clock reaches t_ms (or it crashes).
func run_until(t_ms: float) -> void:
	if not program.ok or crashed:
		return
	var target := int(round(t_ms * cycles_per_ms))
	var ops := program.ops
	var arg_a := program.arg_a
	while cycles < target and not crashed:
		var op := ops[pc]
		var arg: int = arg_a[pc]
		pc += 1
		cycles += 1
		match op:
			Op.PUSH:
				stack.push_back(arg)
			Op.POP:
				stack.pop_back()
			Op.DUP:
				stack.push_back(stack.back())
			Op.LOAD:
				stack.push_back(locals[_base + arg])
			Op.STORE:
				locals[_base + arg] = stack.pop_back()
			Op.GLOAD:
				stack.push_back(globals[arg])
			Op.GSTORE:
				globals[arg] = stack.pop_back()
			Op.BIN:
				var r: int = stack.pop_back()
				var l: int = stack.pop_back()
				stack.push_back(_bin(arg, l, r))
			Op.UN:
				var v: int = stack.pop_back()
				match arg:
					CCompiler.Un.NEG:
						v = CCompiler.wrap32(-v)
					CCompiler.Un.NOT:
						v = 1 if v == 0 else 0
					CCompiler.Un.BNOT:
						v = CCompiler.wrap32(~v)
				stack.push_back(v)
			Op.BOOL:
				stack[-1] = 1 if stack[-1] != 0 else 0
			Op.JMP:
				pc = arg
			Op.JZ:
				if stack.pop_back() == 0:
					pc = arg
			Op.JNZ:
				if stack.pop_back() != 0:
					pc = arg
			Op.CALL:
				if frames.size() >= MAX_DEPTH * 2:
					_crash("stack overflow: calls nested too deep")
					break
				var argc: int = program.arg_b[pc - 1]
				var base := locals.size()
				locals.resize(base + program.func_locals[arg])
				for k in range(argc - 1, -1, -1):
					locals[base + k] = stack.pop_back()
				frames.push_back(pc)
				frames.push_back(_base)
				_base = base
				pc = program.func_entry[arg]
			Op.RET:
				var v: int = stack.pop_back()
				locals.resize(_base)
				_base = frames.pop_back()
				pc = frames.pop_back()
				stack.push_back(v)
			Op.BUILTIN:
				_builtin(arg, program.arg_b[pc - 1])
			Op.AREAD, Op.GAREAD:
				# Element read: index on the stack; arg = the array's first slot.
				var i: int = stack.pop_back()
				if _in_bounds(i, program.arg_b[pc - 1]):
					stack.push_back(globals[arg + i] if op == Op.GAREAD else locals[_base + arg + i])
			Op.AWRITE, Op.GAWRITE:
				# Element write: index, value on the stack; leaves the value.
				var v: int = stack.pop_back()
				var i: int = stack.pop_back()
				if _in_bounds(i, program.arg_b[pc - 1]):
					if op == Op.GAWRITE:
						globals[arg + i] = v
					else:
						locals[_base + arg + i] = v
					stack.push_back(v)


func _bin(op: int, l: int, r: int) -> int:
	match CCompiler.BIN_OPS[op]:
		"+":
			return CCompiler.wrap32(l + r)
		"-":
			return CCompiler.wrap32(l - r)
		"*":
			return CCompiler.wrap32(l * r)
		"/", "%":
			if r == 0:
				_crash("division by zero")
				return 0
			# GDScript's int / and % truncate toward zero, as C does.
			return CCompiler.wrap32(l / r if CCompiler.BIN_OPS[op] == "/" else l % r)
		"<":
			return int(l < r)
		"<=":
			return int(l <= r)
		">":
			return int(l > r)
		">=":
			return int(l >= r)
		"==":
			return int(l == r)
		"!=":
			return int(l != r)
		"&":
			return CCompiler.wrap32(l & r)
		"|":
			return CCompiler.wrap32(l | r)
		"^":
			return CCompiler.wrap32(l ^ r)
		"<<":
			return CCompiler.wrap32(l << (r & 31))
		">>":
			return CCompiler.wrap32(l >> (r & 31))
	return 0


func _pin(p: int) -> bool:
	if p < 0 or p >= PIN_COUNT:
		_crash("pin %d doesn't exist (pins 0-%d)" % [p, PIN_COUNT - 1])
		return false
	return true


func _builtin(id: int, argc: int) -> void:
	var args: Array[int] = []
	args.resize(argc)
	for k in range(argc - 1, -1, -1):
		args[k] = stack.pop_back()
	var result := 0
	match CCompiler.BUILTIN_IDS[id]:
		"pinMode":
			if _pin(args[0]):
				pin_output[args[0]] = args[1] != 0
		"digitalWrite":
			if _pin(args[0]):
				pin_output[args[0]] = true
				pin_level[args[0]] = 255 if args[1] != 0 else 0
		"analogWrite":
			if _pin(args[0]):
				pin_output[args[0]] = true
				pin_level[args[0]] = clampi(args[1], 0, 255)
		"digitalRead":
			if _pin(args[0]):
				if pin_output[args[0]]:
					result = int(pin_level[args[0]] >= 128)
				else:
					result = int(pin_volts[args[0]] > supply_volts * 0.5)
		"analogRead":
			if _pin(args[0]):
				var v := pin_volts[args[0]]
				if pin_output[args[0]]:
					v = pin_level[args[0]] / 255.0 * supply_volts
				result = roundi(clampf(v / maxf(supply_volts, 0.001), 0.0, 1.0) * 1023.0)
		"delay":
			cycles += maxi(args[0], 0) * cycles_per_ms
		"millis":
			result = cycles / cycles_per_ms
	stack.push_back(result)


## True if `i` is inside an array of `len`; crashes otherwise (C would read or
## overwrite whatever is next: the game names the line instead).
func _in_bounds(i: int, len: int) -> bool:
	if i < 0 or i >= len:
		_crash("index %d is outside the array (0-%d)" % [i, len - 1])
		return false
	return true
