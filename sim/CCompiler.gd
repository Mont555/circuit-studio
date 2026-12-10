class_name CCompiler
extends RefCounted
## A small Arduino-style C subset for the Embedded mode's microcontroller (user
## decision): lexes, parses and compiles a sketch (optional setup(), required loop())
## to bytecode that CMachine runs. Node-free (sim/). Only the first error is reported,
## with its line, e.g. "line 4: expected ';'".
##
## Supported: int / long / short / byte / unsigned (all 32-bit ints), bool, void,
## const; globals and locals with block scope; functions with parameters and
## recursion; if / else, while, do-while, for, break, continue, return;
## = += -= *= /= %= &= |= ^= <<= >>=, ++ / --, ?:, || && | ^ & == != < <= > >=
## << >> + - * / %, unary ! - ~ +; decimal, 0x and 0b numbers; // and /* */ comments.
## Built-ins: pinMode, digitalWrite, digitalRead, analogRead, analogWrite, delay,
## millis; constants HIGH LOW INPUT OUTPUT and P0..P5.
## Also: #define NAME value (object-like macros), arrays (int / bool, a constant
## size or a { } list; out-of-range indexes crash with the line), 'c' characters.
## TODO(design): no text strings (nothing to print them to: no Serial).

enum Op { PUSH, POP, DUP, LOAD, STORE, GLOAD, GSTORE, BIN, UN, BOOL, JMP, JZ, JNZ, CALL, RET, BUILTIN,
	AREAD, AWRITE, GAREAD, GAWRITE }

const KEYWORDS := ["int", "long", "short", "byte", "unsigned", "bool", "boolean", "void", "const",
	"if", "else", "while", "do", "for", "return", "break", "continue", "true", "false"]
const TYPE_WORDS := ["int", "long", "short", "byte", "unsigned", "bool", "boolean", "void"]
## Longest first, so "<<=" wins over "<<" and "<".
const OPERATORS := ["<<=", ">>=", "++", "--", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=",
	"==", "!=", "<=", ">=", "&&", "||", "<<", ">>",
	"+", "-", "*", "/", "%", "=", "<", ">", "!", "~", "&", "|", "^", "?", ":",
	"(", ")", "{", "}", ";", ",", "[", "]"]
const ASSIGN_OPS := ["=", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<=", ">>="]
const CONSTANTS := {"HIGH": 1, "LOW": 0, "INPUT": 0, "OUTPUT": 1,
	"P0": 0, "P1": 1, "P2": 2, "P3": 3, "P4": 4, "P5": 5}
## Built-in name -> argument count; the id CMachine sees is the index in BUILTIN_IDS.
const BUILTINS := {"pinMode": 2, "digitalWrite": 2, "digitalRead": 1, "analogRead": 1,
	"analogWrite": 2, "delay": 1, "millis": 0}
const BUILTIN_IDS := ["pinMode", "digitalWrite", "digitalRead", "analogRead", "analogWrite", "delay", "millis"]
## Binary operator codes (Op.BIN's argument), C precedence levels low to high.
const BIN_OPS := ["+", "-", "*", "/", "%", "<", "<=", ">", ">=", "==", "!=", "&", "|", "^", "<<", ">>"]
const LEVELS := [["||"], ["&&"], ["|"], ["^"], ["&"], ["==", "!="], ["<", "<=", ">", ">="],
	["<<", ">>"], ["+", "-"], ["*", "/", "%"]]
enum Un { NEG, NOT, BNOT }


## A compiled sketch. Code is three parallel arrays (op, argument, second argument)
## plus the source line of each instruction, for runtime errors.
class Program:
	extends RefCounted
	var ops := PackedInt32Array()
	var arg_a := PackedInt64Array()
	var arg_b := PackedInt32Array()
	var lines := PackedInt32Array()
	var globals := 0
	## Global name -> slot (tests and the debugger read variables by name).
	var global_slots := {}
	var func_names: Array[String] = []
	var func_entry := PackedInt32Array()
	var func_locals := PackedInt32Array()
	## Code size: tokens in the source (comments and spacing are free).
	var size := 0
	## Program memory (user decision: the chip's flash is a limit, free bytes pay a
	## bonus): the compiled code's bytes, see CCompiler.instruction_bytes.
	var flash_bytes := 0
	## RAM for global variables, 4 bytes each (locals live on the stack; constants
	## are built into the code, as a real compiler does).
	var ram_bytes := 0
	var error := ""
	var error_line := 0

	var ok: bool:
		get:
			return error == ""


var _toks: Array[Dictionary] = []
var _i := 0
var _prog := Program.new()
# Compiler state
var _globals := {}
var _functions := {}
var _scopes: Array[Dictionary] = []
var _nlocals := 0
var _max_locals := 0
var _loops: Array[Dictionary] = []
var _ret_type := "void"
## #define NAME value: name -> its tokens. Code size counts source tokens: a macro's
## tokens once on its #define line, then one per use.
var _macros := {}
var _src_tokens := 0


const RAM_BYTES_PER_VAR := 4
## The longest array a sketch may declare (the chip has little RAM).
const MAX_ARRAY := 64


## The chip's instruction set, in bytes: one opcode byte (the operator of BIN / UN is
## part of it), plus its operands. Numbers 0..255 fit in one byte, -32768..32767 in
## two, anything else four, so small constants make smaller programs. Variable
## slots are one byte, jump and call addresses two (a call also stores its
## argument count). This is the chip's encoding, not a balance number.
static func instruction_bytes(op: int, arg: int) -> int:
	match op:
		Op.PUSH:
			if arg >= 0 and arg <= 255:
				return 2
			return 3 if arg >= -32768 and arg <= 32767 else 5
		Op.AREAD, Op.AWRITE, Op.GAREAD, Op.GAWRITE:
			return 3  # base slot and length
		Op.LOAD, Op.STORE, Op.GLOAD, Op.GSTORE, Op.BUILTIN:
			return 2
		Op.JMP, Op.JZ, Op.JNZ:
			return 3
		Op.CALL:
			return 4
	return 1  # POP DUP BIN UN BOOL RET


static func compile(source: String) -> Program:
	var c := CCompiler.new()
	if c._lex(source):
		c._prog.size = c._src_tokens
		var tree := c._parse_program()
		if c._prog.ok:
			c._compile_program(tree["globals"], tree["functions"])
		if c._prog.ok:
			for g: Dictionary in c._globals.values():
				if not g["const"]:
					c._prog.ram_bytes += maxi(int(g.get("len", 0)), 1) * RAM_BYTES_PER_VAR
			for k in c._prog.ops.size():
				c._prog.flash_bytes += instruction_bytes(c._prog.ops[k], c._prog.arg_a[k])
	if not c._prog.ok:
		c._prog.ops = PackedInt32Array()
	return c._prog


func _fail(msg: String, line: int) -> bool:
	if _prog.error == "":
		_prog.error = "line %d: %s" % [line, msg]
		_prog.error_line = line
	_i = maxi(_toks.size() - 1, 0)  # jump to the end: parsing unwinds
	return false


# --- Lexer ----------------------------------------------------------------------------

static func _is_digit(c: String) -> bool:
	return c >= "0" and c <= "9"


static func _is_letter(c: String) -> bool:
	return (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or c == "_"


func _lex(src: String) -> bool:
	var i := 0
	var line := 1
	var n := src.length()
	while i < n:
		var c := src[i]
		if c == "\n":
			line += 1
			i += 1
		elif c == " " or c == "\t" or c == "\r":
			i += 1
		elif src.substr(i, 2) == "//":
			while i < n and src[i] != "\n":
				i += 1
		elif src.substr(i, 2) == "/*":
			var end := src.find("*/", i + 2)
			if end < 0:
				return _fail("a /* comment is never closed", line)
			line += src.substr(i, end - i).count("\n")
			i = end + 2
		elif c == "#":
			var end := src.find("\n", i)
			if end < 0:
				end = n
			var text := src.substr(i + 1, end - i - 1)
			var cpos := text.find("//")
			if cpos >= 0:
				text = text.left(cpos)
			if not _define(text.strip_edges(), line):
				return false
			i = end
		elif c == "'":
			# A character: its code ('A' = 65, '\n' = 10).
			var j := i + 1
			var v := 0
			if j < n and src[j] == "\\":
				var escapes := {"n": 10, "t": 9, "r": 13, "0": 0, "\\": 92, "'": 39, "\"": 34}
				if j + 1 >= n or not escapes.has(src[j + 1]):
					return _fail("unknown escape '\\%s'" % (src[j + 1] if j + 1 < n else ""), line)
				v = escapes[src[j + 1]]
				j += 2
			elif j < n and src[j] != "'" and src[j] != "\n":
				v = src.unicode_at(j)
				j += 1
			else:
				return _fail("'' is empty: a character goes between the quotes", line)
			if j >= n or src[j] != "'":
				return _fail("a character is one letter between ' quotes", line)
			_toks.append({"t": "num", "v": v, "line": line})
			_src_tokens += 1
			i = j + 1
		elif c == "\"":
			return _fail("text strings aren't supported: there's nothing to print them to", line)
		elif _is_digit(c):
			var j := i
			while j < n and (_is_digit(src[j]) or _is_letter(src[j])):
				j += 1
			var text := src.substr(i, j - i).to_lower()
			while text.length() > 1 and (text.ends_with("u") or text.ends_with("l")):
				text = text.left(-1)
			var v := 0
			if text.begins_with("0x") and text.length() > 2 and text.substr(2).is_valid_hex_number():
				v = text.hex_to_int()
			elif text.begins_with("0b") and text.length() > 2 and text.substr(2).replace("0", "").replace("1", "") == "":
				v = text.bin_to_int()
			elif text.is_valid_int():
				v = text.to_int()
			else:
				return _fail("'%s' isn't a number" % src.substr(i, j - i), line)
			_toks.append({"t": "num", "v": v, "line": line})
			_src_tokens += 1
			i = j
		elif _is_letter(c):
			var j := i
			while j < n and (_is_letter(src[j]) or _is_digit(src[j])):
				j += 1
			var word := src.substr(i, j - i)
			_src_tokens += 1
			if _macros.has(word):
				for t: Dictionary in _macros[word]:
					_toks.append({"t": t["t"], "v": t["v"], "line": line})
			else:
				_toks.append({"t": "kw" if KEYWORDS.has(word) else "id", "v": word, "line": line})
			i = j
		else:
			var found := ""
			for op: String in OPERATORS:
				if src.substr(i, op.length()) == op:
					found = op
					break
			if found == "":
				return _fail("unexpected '%s'" % c, line)
			_toks.append({"t": "op", "v": found, "line": line})
			_src_tokens += 1
			i += found.length()
	_toks.append({"t": "eof", "v": "", "line": line})
	return true


## A # line (without the #): "define NAME value" stores NAME's tokens; the value is
## lexed now, so it may use macros defined before it. Code size: "#define NAME" is
## two tokens, plus the value's.
func _define(body: String, line: int) -> bool:
	if body.begins_with("include"):
		return _fail("#include isn't needed: the built-ins are always there", line)
	if not body.begins_with("define") or body.length() <= 6 or not (body[6] == " " or body[6] == "\t"):
		return _fail("only #define NAME value is supported", line)
	var rest := body.substr(7).strip_edges(true, false)
	var j := 0
	while j < rest.length() and (_is_letter(rest[j]) or (j > 0 and _is_digit(rest[j]))):
		j += 1
	if j == 0:
		return _fail("#define needs a name", line)
	var name := rest.left(j)
	if j < rest.length() and rest[j] == "(":
		return _fail("#define with ( ) (a macro function) isn't supported: write a function", line)
	if KEYWORDS.has(name) or BUILTINS.has(name):
		return _fail("%s can't be redefined" % name, line)
	var sub := CCompiler.new()
	sub._macros = _macros
	if not sub._lex(rest.substr(j)):
		var msg := sub._prog.error
		return _fail(msg.substr(msg.find(": ") + 2) if msg.find(": ") >= 0 else msg, line)
	_macros[name] = sub._toks.slice(0, sub._toks.size() - 1)
	_src_tokens += 2 + sub._src_tokens
	return true


# --- Parser ---------------------------------------------------------------------------

func _peek(o: int = 0) -> Dictionary:
	return _toks[mini(_i + o, _toks.size() - 1)]


func _next() -> Dictionary:
	var t := _peek()
	if _i < _toks.size() - 1:
		_i += 1
	return t


func _eof() -> bool:
	return _peek()["t"] == "eof"


func _line() -> int:
	return int(_peek()["line"])


## Keywords and operators are matched by text; identifiers and numbers never are.
func _at(v: String) -> bool:
	var t := _peek()
	return (t["t"] == "op" or t["t"] == "kw") and t["v"] == v


func _accept(v: String) -> bool:
	if _at(v):
		_next()
		return true
	return false


func _expect(v: String) -> bool:
	if _accept(v):
		return true
	var t := _peek()
	# A missing ';' or ')' belongs at the end of the line before, where the player
	# left it out, not on the line where the next token turned up.
	var prev_line := int(_toks[_i - 1]["line"]) if _i > 0 else int(t["line"])
	if prev_line < int(t["line"]):
		return _fail("missing '%s' at the end of the line" % v, prev_line)
	var got := "the end" if t["t"] == "eof" else "'%s'" % str(t["v"])
	return _fail("expected '%s' but found %s" % [v, got], int(t["line"]))


func _expect_ident() -> String:
	var t := _peek()
	if t["t"] != "id":
		_fail("expected a name but found %s" % ("the end" if t["t"] == "eof" else "'%s'" % str(t["v"])), int(t["line"]))
		return ""
	_next()
	return str(t["v"])


func _is_type_start() -> bool:
	var t := _peek()
	return t["t"] == "kw" and (t["v"] == "const" or TYPE_WORDS.has(t["v"]))


## {"type": "int" / "bool" / "void", "const": bool}, or {} if no type is here.
func _parse_type() -> Dictionary:
	var is_const := _accept("const")
	var t := _peek()
	if not (t["t"] == "kw" and TYPE_WORDS.has(t["v"])):
		if is_const:
			_fail("expected a type after const", int(t["line"]))
		return {}
	var word := str(_next()["v"])
	if word == "unsigned" and _peek()["t"] == "kw" and ["int", "long", "short", "byte"].has(_peek()["v"]):
		_next()
	var ty := "int"
	if word == "bool" or word == "boolean":
		ty = "bool"
	elif word == "void":
		ty = "void"
	return {"type": ty, "const": is_const}


func _parse_program() -> Dictionary:
	var globals: Array = []
	var functions: Array = []
	while not _eof():
		var line := _line()
		var ty := _parse_type()
		if ty.is_empty():
			_fail("expected a type such as int or void", line)
			break
		var name := _expect_ident()
		if _accept("("):
			functions.append(_parse_function(ty, name, line))
		else:
			globals.append_array(_decl_list(ty, name, line))
	return {"globals": globals, "functions": functions}


func _parse_function(ty: Dictionary, name: String, line: int) -> Dictionary:
	var params: Array = []
	if _at("void") and _peek(1)["v"] == ")":
		_next()
	if not _at(")"):
		while true:
			var pline := _line()
			var pty := _parse_type()
			if pty.is_empty():
				_fail("expected a parameter type", pline)
				break
			params.append({"name": _expect_ident(), "type": pty["type"], "line": pline})
			if _at("["):
				_fail("arrays can't be passed to functions: make the array a global", pline)
				break
			if not _accept(","):
				break
	_expect(")")
	var body_line := _line()
	_expect("{")
	return {"name": name, "type": ty["type"], "params": params, "line": line, "body": _block_rest(body_line)}


## The rest of "type name [= expr], name2 [= expr];" after the first name.
func _decl_list(ty: Dictionary, first: String, line: int) -> Array:
	var vars: Array = []
	var name := first
	var vline := line
	while true:
		var init: Dictionary = {}
		# An array: name[size] or name[] = {a, b, ...}; "size" an expression the
		# compiler works out (a number, a const or a #define).
		var is_array := false
		var size_e: Dictionary = {}
		var items: Array = []
		if _accept("["):
			is_array = true
			if not _at("]"):
				size_e = _expr()
			_expect("]")
		if _accept("="):
			if is_array:
				_expect("{")
				while not _at("}") and not _eof():
					items.append(_expr())
					if not _accept(","):
						break
				_expect("}")
			else:
				init = _expr()
		vars.append({"name": name, "type": ty["type"], "const": ty["const"], "init": init, "line": vline,
			"array": is_array, "size": size_e, "items": items})
		if not _accept(","):
			break
		vline = _line()
		name = _expect_ident()
	_expect(";")
	return vars


func _block_rest(line: int) -> Dictionary:
	var body: Array = []
	while not _at("}") and not _eof():
		body.append(_statement())
	_expect("}")
	return {"k": "block", "body": body, "line": line}


func _statement() -> Dictionary:
	var line := _line()
	if _accept("{"):
		return _block_rest(line)
	if _accept(";"):
		return {"k": "empty", "line": line}
	if _accept("if"):
		_expect("(")
		var cond := _expr()
		_expect(")")
		var then := _statement()
		var other: Dictionary = {}
		if _accept("else"):
			other = _statement()
		return {"k": "if", "cond": cond, "then": then, "else": other, "line": line}
	if _accept("while"):
		_expect("(")
		var cond := _expr()
		_expect(")")
		return {"k": "while", "cond": cond, "body": _statement(), "line": line}
	if _accept("do"):
		var body := _statement()
		_expect("while")
		_expect("(")
		var cond := _expr()
		_expect(")")
		_expect(";")
		return {"k": "do", "cond": cond, "body": body, "line": line}
	if _accept("for"):
		_expect("(")
		var init: Dictionary = {}
		if _is_type_start():
			var ty := _parse_type()
			var dline := _line()
			init = {"k": "decl", "vars": _decl_list(ty, _expect_ident(), dline), "line": line}
		elif not _accept(";"):
			init = {"k": "expr", "e": _expr(), "line": line}
			_expect(";")
		var cond: Dictionary = {}
		if not _at(";"):
			cond = _expr()
		_expect(";")
		var step: Dictionary = {}
		if not _at(")"):
			step = _expr()
		_expect(")")
		return {"k": "for", "init": init, "cond": cond, "step": step, "body": _statement(), "line": line}
	if _accept("return"):
		var value: Dictionary = {}
		if not _at(";"):
			value = _expr()
		_expect(";")
		return {"k": "return", "value": value, "line": line}
	if _accept("break"):
		_expect(";")
		return {"k": "break", "line": line}
	if _accept("continue"):
		_expect(";")
		return {"k": "continue", "line": line}
	if _is_type_start():
		var ty := _parse_type()
		var dline := _line()
		return {"k": "decl", "vars": _decl_list(ty, _expect_ident(), dline), "line": line}
	var e := _expr()
	_expect(";")
	return {"k": "expr", "e": e, "line": line}


func _expr() -> Dictionary:
	var left := _ternary()
	var t := _peek()
	if t["t"] == "op" and ASSIGN_OPS.has(t["v"]):
		_next()
		if left.get("k") != "name" and left.get("k") != "index":
			_fail("only a variable can be assigned to", int(t["line"]))
			return left
		return {"k": "assign", "op": t["v"], "name": left["n"], "index": left.get("i", {}), "value": _expr(), "line": t["line"]}
	return left


func _ternary() -> Dictionary:
	var cond := _binary(0)
	var line := _line()
	if _accept("?"):
		var a := _expr()
		_expect(":")
		return {"k": "cond", "c": cond, "a": a, "b": _ternary(), "line": line}
	return cond


func _binary(level: int) -> Dictionary:
	if level >= LEVELS.size():
		return _unary()
	var left := _binary(level + 1)
	while _peek()["t"] == "op" and (LEVELS[level] as Array).has(_peek()["v"]):
		var t := _next()
		left = {"k": "bin", "op": t["v"], "a": left, "b": _binary(level + 1), "line": t["line"]}
	return left


func _unary() -> Dictionary:
	var t := _peek()
	if t["t"] == "op" and ["!", "-", "~", "+"].has(t["v"]):
		_next()
		return {"k": "un", "op": t["v"], "a": _unary(), "line": t["line"]}
	if t["t"] == "op" and (t["v"] == "++" or t["v"] == "--"):
		_next()
		var a := _unary()
		if a.get("k") != "name" and a.get("k") != "index":
			_fail("%s needs a variable" % t["v"], int(t["line"]))
			return a
		return {"k": "incdec", "op": t["v"], "prefix": true, "name": a["n"], "index": a.get("i", {}), "line": t["line"]}
	return _postfix()


func _postfix() -> Dictionary:
	var e := _primary()
	while _peek()["t"] == "op" and (_peek()["v"] == "++" or _peek()["v"] == "--"):
		var t := _next()
		if e.get("k") != "name" and e.get("k") != "index":
			_fail("%s needs a variable" % t["v"], int(t["line"]))
			return e
		e = {"k": "incdec", "op": t["v"], "prefix": false, "name": e["n"], "index": e.get("i", {}), "line": t["line"]}
	return e


func _primary() -> Dictionary:
	var t := _peek()
	var line := int(t["line"])
	if t["t"] == "num":
		_next()
		return {"k": "num", "v": t["v"], "line": line}
	if _accept("true"):
		return {"k": "num", "v": 1, "line": line}
	if _accept("false"):
		return {"k": "num", "v": 0, "line": line}
	if t["t"] == "id":
		_next()
		if _accept("("):
			var args: Array = []
			if not _at(")"):
				while true:
					args.append(_expr())
					if not _accept(","):
						break
			_expect(")")
			return {"k": "call", "name": t["v"], "args": args, "line": line}
		if _accept("["):
			var idx := _expr()
			_expect("]")
			return {"k": "index", "n": t["v"], "i": idx, "line": line}
		return {"k": "name", "n": t["v"], "line": line}
	if _accept("("):
		var e := _expr()
		_expect(")")
		return e
	_fail("expected a value but found %s" % ("the end" if t["t"] == "eof" else "'%s'" % str(t["v"])), line)
	return {"k": "num", "v": 0, "line": line}


# --- Code generation ------------------------------------------------------------------

static func wrap32(v: int) -> int:
	v = v & 0xFFFFFFFF
	return v - 0x100000000 if v >= 0x80000000 else v


func _emit(op: int, a: int = 0, b: int = 0, line: int = 0) -> int:
	_prog.ops.append(op)
	_prog.arg_a.append(a)
	_prog.arg_b.append(b)
	_prog.lines.append(line)
	return _prog.ops.size() - 1


func _here() -> int:
	return _prog.ops.size()


func _patch(at: int, target: int) -> void:
	_prog.arg_a[at] = target


func _compile_program(globals: Array, functions: Array) -> void:
	for f: Dictionary in functions:
		var name: String = f["name"]
		if _functions.has(name) or BUILTINS.has(name):
			_fail("%s() is already defined" % name, int(f["line"]))
			return
		f["index"] = _prog.func_names.size()
		_functions[name] = f
		_prog.func_names.append(name)
		_prog.func_entry.append(0)
		_prog.func_locals.append(0)
	if not _functions.has("loop"):
		_fail("a sketch needs void loop() { ... }", 1)
		return
	for f: String in ["setup", "loop"]:
		if _functions.has(f) and (_functions[f]["params"] as Array).size() > 0:
			_fail("%s() takes no parameters" % f, int(_functions[f]["line"]))
			return
	# Globals, initialised in order before setup().
	for v: Dictionary in globals:
		var name: String = v["name"]
		if v["type"] == "void":
			_fail("a variable can't be void", int(v["line"]))
			return
		if _globals.has(name) or _functions.has(name) or CONSTANTS.has(name):
			_fail("'%s' is already used" % name, int(v["line"]))
			return
		if v.get("array", false):
			var len := _array_len(v)
			if len < 0:
				return
			_compile_array_init(v, _prog.globals, len, true)
			_globals[name] = {"slot": _prog.globals, "type": v["type"], "const": v["const"], "len": len}
			_prog.global_slots[name] = _prog.globals
			_prog.globals += len
			continue
		if v["const"] and (v["init"] as Dictionary).is_empty():
			_fail("const %s needs a value" % name, int(v["line"]))
			return
		_compile_init(v)
		_globals[name] = {"slot": _prog.globals, "type": v["type"], "const": v["const"], "len": 0}
		if v["const"]:
			var known: Variant = _const_eval(v["init"])
			if known != null:
				_globals[name]["value"] = known
		_prog.global_slots[name] = _prog.globals
		_emit(Op.GSTORE, _prog.globals, 0, int(v["line"]))
		_prog.globals += 1
	# Entry: setup() once, then loop() forever.
	if _functions.has("setup"):
		_emit(Op.CALL, _functions["setup"]["index"], 0)
		_emit(Op.POP)
	var top := _here()
	_emit(Op.CALL, _functions["loop"]["index"], 0)
	_emit(Op.POP)
	_emit(Op.JMP, top)
	for f: Dictionary in functions:
		_compile_function(f)
		if not _prog.ok:
			return


func _compile_init(v: Dictionary) -> void:
	var init: Dictionary = v["init"]
	if init.is_empty():
		_emit(Op.PUSH, 0, 0, int(v["line"]))
	else:
		_cexpr(init)
		if v["type"] == "bool":
			_emit(Op.BOOL)


func _compile_function(f: Dictionary) -> void:
	var idx: int = f["index"]
	_prog.func_entry[idx] = _here()
	_ret_type = f["type"]
	_scopes = [{}]
	_nlocals = 0
	for p: Dictionary in f["params"]:
		if p["type"] == "void":
			_fail("a parameter can't be void", int(p["line"]))
			return
		if (_scopes[0] as Dictionary).has(p["name"]):
			_fail("parameter '%s' is listed twice" % p["name"], int(p["line"]))
			return
		_scopes[0][p["name"]] = {"slot": _nlocals, "type": p["type"], "const": false}
		_nlocals += 1
	_max_locals = _nlocals
	_cstmt(f["body"])
	_emit(Op.PUSH, 0)
	_emit(Op.RET)
	_prog.func_locals[idx] = _max_locals


func _cstmt(s: Dictionary) -> void:
	if not _prog.ok or s.is_empty():
		return
	var line: int = s.get("line", 0)
	match s["k"]:
		"block":
			_scopes.append({})
			var saved := _nlocals
			for b: Dictionary in s["body"]:
				_cstmt(b)
			_scopes.pop_back()
			_nlocals = saved
		"empty":
			pass
		"decl":
			for v: Dictionary in s["vars"]:
				if v["type"] == "void":
					_fail("a variable can't be void", int(v["line"]))
					return
				if (_scopes.back() as Dictionary).has(v["name"]):
					_fail("'%s' is already declared here" % v["name"], int(v["line"]))
					return
				if v.get("array", false):
					var len := _array_len(v)
					if len < 0:
						return
					var base := _nlocals
					_nlocals += len
					_max_locals = maxi(_max_locals, _nlocals)
					_compile_array_init(v, base, len, false)
					_scopes.back()[v["name"]] = {"slot": base, "type": v["type"], "const": v["const"], "len": len}
					continue
				if v["const"] and (v["init"] as Dictionary).is_empty():
					_fail("const %s needs a value" % v["name"], int(v["line"]))
					return
				_compile_init(v)
				var slot := _nlocals
				_nlocals += 1
				_max_locals = maxi(_max_locals, _nlocals)
				_scopes.back()[v["name"]] = {"slot": slot, "type": v["type"], "const": v["const"], "len": 0}
				if v["const"]:
					var known: Variant = _const_eval(v["init"])
					if known != null:
						_scopes.back()[v["name"]]["value"] = known
				_emit(Op.STORE, slot, 0, int(v["line"]))
		"expr":
			_cexpr(s["e"])
			_emit(Op.POP)
		"if":
			_cexpr(s["cond"])
			var jz := _emit(Op.JZ, 0, 0, line)
			_cstmt(s["then"])
			if (s["else"] as Dictionary).is_empty():
				_patch(jz, _here())
			else:
				var jmp := _emit(Op.JMP)
				_patch(jz, _here())
				_cstmt(s["else"])
				_patch(jmp, _here())
		"while":
			var top := _here()
			_cexpr(s["cond"])
			var jz := _emit(Op.JZ, 0, 0, line)
			_loop_body(s["body"], top, top)
			_patch(jz, _here())
			_end_loop(_here())
		"do":
			var top := _here()
			_loops.append({"breaks": [], "conts": []})
			_cstmt(s["body"])
			var cont := _here()
			_cexpr(s["cond"])
			_emit(Op.JNZ, top, 0, line)
			for at: int in _loops.back()["conts"]:
				_patch(at, cont)
			_end_loop(_here())
		"for":
			_scopes.append({})
			var saved := _nlocals
			_cstmt(s["init"])
			var top := _here()
			var jz := -1
			if not (s["cond"] as Dictionary).is_empty():
				_cexpr(s["cond"])
				jz = _emit(Op.JZ, 0, 0, line)
			_loops.append({"breaks": [], "conts": []})
			_cstmt(s["body"])
			var cont := _here()
			if not (s["step"] as Dictionary).is_empty():
				_cexpr(s["step"])
				_emit(Op.POP)
			_emit(Op.JMP, top)
			for at: int in _loops.back()["conts"]:
				_patch(at, cont)
			if jz >= 0:
				_patch(jz, _here())
			_end_loop(_here())
			_scopes.pop_back()
			_nlocals = saved
		"return":
			var value: Dictionary = s["value"]
			if value.is_empty():
				_emit(Op.PUSH, 0, 0, line)
			else:
				if _ret_type == "void":
					_fail("a void function can't return a value", line)
					return
				_cexpr(value)
				if _ret_type == "bool":
					_emit(Op.BOOL)
			_emit(Op.RET, 0, 0, line)
		"break", "continue":
			if _loops.is_empty():
				_fail("%s outside a loop" % s["k"], line)
				return
			var at := _emit(Op.JMP, 0, 0, line)
			_loops.back()["breaks" if s["k"] == "break" else "conts"].append(at)


## A while loop's body: continue jumps back to the condition.
func _loop_body(body: Dictionary, _top: int, cont: int) -> void:
	_loops.append({"breaks": [], "conts": []})
	_cstmt(body)
	_emit(Op.JMP, cont)
	for at: int in _loops.back()["conts"]:
		_patch(at, cont)


func _end_loop(end: int) -> void:
	for at: int in _loops.back()["breaks"]:
		_patch(at, end)
	_loops.pop_back()


## {"slot", "type", "const", "global": bool}, or {} (and an error) if unknown.
func _resolve(name: String, line: int) -> Dictionary:
	for k in range(_scopes.size() - 1, -1, -1):
		if (_scopes[k] as Dictionary).has(name):
			var v: Dictionary = (_scopes[k][name] as Dictionary).duplicate()
			v["global"] = false
			return v
	if _globals.has(name):
		var v: Dictionary = (_globals[name] as Dictionary).duplicate()
		v["global"] = true
		return v
	return {}


func _load(v: Dictionary, line: int) -> void:
	_emit(Op.GLOAD if v["global"] else Op.LOAD, v["slot"], 0, line)


func _store(v: Dictionary, line: int) -> void:
	_emit(Op.GSTORE if v["global"] else Op.STORE, v["slot"], 0, line)


func _writable(name: String, line: int) -> Dictionary:
	var v := _resolve(name, line)
	if v.is_empty():
		if CONSTANTS.has(name):
			_fail("%s is a constant: it can't change" % name, line)
		else:
			_fail("unknown name '%s'" % name, line)
		return {}
	if v["const"]:
		_fail("%s is const: it can't change" % name, line)
		return {}
	return v


func _cexpr(e: Dictionary) -> void:
	if not _prog.ok:
		return
	var line: int = e.get("line", 0)
	match e["k"]:
		"num":
			_emit(Op.PUSH, wrap32(int(e["v"])), 0, line)
		"name":
			var name: String = e["n"]
			var v := _resolve(name, line)
			if not v.is_empty() and int(v.get("len", 0)) > 0:
				_fail("%s is an array: pick one with %s[i]" % [name, name], line)
			elif not v.is_empty():
				_load(v, line)
			elif CONSTANTS.has(name):
				_emit(Op.PUSH, CONSTANTS[name], 0, line)
			elif _functions.has(name) or BUILTINS.has(name):
				_fail("%s is a function: call it with ()" % name, line)
			else:
				_fail("unknown name '%s'" % name, line)
		"index":
			var v := _array_var(e["n"], line)
			if v.is_empty():
				return
			_cexpr(e["i"])
			_emit(Op.GAREAD if v["global"] else Op.AREAD, v["slot"], v["len"], line)
		"assign":
			var v := _writable(e["name"], line)
			if v.is_empty():
				return
			var op: String = e["op"]
			if not (e.get("index", {}) as Dictionary).is_empty():
				# name[i] = value: index, value -> AWRITE (leaves the value).
				if not _is_array(v, e["name"], line):
					return
				_cexpr(e["index"])
				if op != "=":
					_emit(Op.DUP)
					_emit(Op.GAREAD if v["global"] else Op.AREAD, v["slot"], v["len"], line)
					_cexpr(e["value"])
					_emit(Op.BIN, BIN_OPS.find(op.left(-1)), 0, line)
				else:
					_cexpr(e["value"])
				if v["type"] == "bool":
					_emit(Op.BOOL)
				_emit(Op.GAWRITE if v["global"] else Op.AWRITE, v["slot"], v["len"], line)
				return
			if int(v.get("len", 0)) > 0:
				_fail("%s is an array: set one with %s[i] = ..." % [e["name"], e["name"]], line)
				return
			if op != "=":
				_load(v, line)
				_cexpr(e["value"])
				_emit(Op.BIN, BIN_OPS.find(op.left(-1)), 0, line)
			else:
				_cexpr(e["value"])
			if v["type"] == "bool":
				_emit(Op.BOOL)
			_emit(Op.DUP)
			_store(v, line)
		"incdec":
			var v := _writable(e["name"], line)
			if v.is_empty():
				return
			var bin := BIN_OPS.find("+" if e["op"] == "++" else "-")
			if not (e.get("index", {}) as Dictionary).is_empty():
				# a[i]++: the new value is written back; postfix gives it back undone.
				if not _is_array(v, e["name"], line):
					return
				_cexpr(e["index"])
				_emit(Op.DUP)
				_emit(Op.GAREAD if v["global"] else Op.AREAD, v["slot"], v["len"], line)
				_emit(Op.PUSH, 1)
				_emit(Op.BIN, bin, 0, line)
				if v["type"] == "bool":
					_emit(Op.BOOL)
				_emit(Op.GAWRITE if v["global"] else Op.AWRITE, v["slot"], v["len"], line)
				if not e["prefix"]:
					_emit(Op.PUSH, 1)
					_emit(Op.BIN, BIN_OPS.find("-" if e["op"] == "++" else "+"), 0, line)
				return
			if int(v.get("len", 0)) > 0:
				_fail("%s is an array: pick one with %s[i]" % [e["name"], e["name"]], line)
				return
			_load(v, line)
			if not e["prefix"]:
				_emit(Op.DUP)
			_emit(Op.PUSH, 1)
			_emit(Op.BIN, bin, 0, line)
			if v["type"] == "bool":
				_emit(Op.BOOL)
			if e["prefix"]:
				_emit(Op.DUP)
			_store(v, line)
		"un":
			_cexpr(e["a"])
			match e["op"]:
				"-":
					_emit(Op.UN, Un.NEG, 0, line)
				"!":
					_emit(Op.UN, Un.NOT, 0, line)
				"~":
					_emit(Op.UN, Un.BNOT, 0, line)
		"bin":
			var op: String = e["op"]
			if op == "&&" or op == "||":
				_cexpr(e["a"])
				var short := _emit(Op.JZ if op == "&&" else Op.JNZ, 0, 0, line)
				_cexpr(e["b"])
				_emit(Op.BOOL)
				var jmp := _emit(Op.JMP)
				_patch(short, _here())
				_emit(Op.PUSH, 0 if op == "&&" else 1)
				_patch(jmp, _here())
			else:
				_cexpr(e["a"])
				_cexpr(e["b"])
				_emit(Op.BIN, BIN_OPS.find(op), 0, line)
		"cond":
			_cexpr(e["c"])
			var jz := _emit(Op.JZ, 0, 0, line)
			_cexpr(e["a"])
			var jmp := _emit(Op.JMP)
			_patch(jz, _here())
			_cexpr(e["b"])
			_patch(jmp, _here())
		"call":
			var name: String = e["name"]
			var args: Array = e["args"]
			if BUILTINS.has(name):
				if args.size() != int(BUILTINS[name]):
					_fail("%s() takes %d value(s), not %d" % [name, BUILTINS[name], args.size()], line)
					return
				for a: Dictionary in args:
					_cexpr(a)
				_emit(Op.BUILTIN, BUILTIN_IDS.find(name), args.size(), line)
			elif _functions.has(name):
				var f: Dictionary = _functions[name]
				var params: Array = f["params"]
				if args.size() != params.size():
					_fail("%s() takes %d value(s), not %d" % [name, params.size(), args.size()], line)
					return
				for k in args.size():
					_cexpr(args[k])
					if params[k]["type"] == "bool":
						_emit(Op.BOOL)
				_emit(Op.CALL, f["index"], args.size(), line)
			else:
				_fail("unknown function %s()" % name, line)


# --- Arrays and constants ---------------------------------------------------------------

## An array variable to read, {} (and an error) if `name` isn't one.
func _array_var(name: String, line: int) -> Dictionary:
	var v := _resolve(name, line)
	if v.is_empty():
		_fail("unknown name '%s'" % name, line)
		return {}
	return v if _is_array(v, name, line) else {}


func _is_array(v: Dictionary, name: String, line: int) -> bool:
	if int(v.get("len", 0)) <= 0:
		_fail("%s isn't an array: it has no [ ]" % name, line)
		return false
	return true


## An array declaration's length: its [size] (worked out now), else its { } count.
## -1 (and an error) if it has neither or doesn't fit.
func _array_len(v: Dictionary) -> int:
	var line := int(v["line"])
	var items: Array = v["items"]
	var len := items.size()
	if not (v["size"] as Dictionary).is_empty():
		var known: Variant = _const_eval(v["size"])
		if known == null:
			_fail("%s[...]'s size must be a number, a const or a #define" % v["name"], line)
			return -1
		len = int(known)
		if items.size() > len:
			_fail("%s[%d] can't hold %d values" % [v["name"], len, items.size()], line)
			return -1
	if len <= 0:
		_fail("%s needs a size: %s[4] or %s[] = {1, 2}" % [v["name"], v["name"], v["name"]], line)
		return -1
	if len > MAX_ARRAY:
		_fail("%s[%d] is too big (%d at most)" % [v["name"], len, MAX_ARRAY], line)
		return -1
	if v["type"] == "void":
		_fail("a variable can't be void", line)
		return -1
	return len


## Stores each element's start value (its { } value, else 0) into slots base.. .
func _compile_array_init(v: Dictionary, base: int, len: int, global: bool) -> void:
	var items: Array = v["items"]
	var line := int(v["line"])
	for k in len:
		if k < items.size():
			_cexpr(items[k])
			if v["type"] == "bool":
				_emit(Op.BOOL)
		else:
			_emit(Op.PUSH, 0, 0, line)
		_emit(Op.GSTORE if global else Op.STORE, base + k, 0, line)


## The value of a constant expression (numbers, consts, HIGH etc. and arithmetic on
## them), or null if it needs the running program.
func _const_eval(e: Dictionary) -> Variant:
	match str(e.get("k", "")):
		"num":
			return wrap32(int(e["v"]))
		"name":
			var name: String = e["n"]
			for k in range(_scopes.size() - 1, -1, -1):
				if (_scopes[k] as Dictionary).has(name):
					return (_scopes[k][name] as Dictionary).get("value", null)
			if _globals.has(name):
				return (_globals[name] as Dictionary).get("value", null)
			return CONSTANTS.get(name, null)
		"un":
			var a: Variant = _const_eval(e["a"])
			if a == null:
				return null
			match str(e["op"]):
				"-":
					return wrap32(-int(a))
				"~":
					return wrap32(~int(a))
				"!":
					return 1 if int(a) == 0 else 0
			return a
		"bin":
			var a: Variant = _const_eval(e["a"])
			var b: Variant = _const_eval(e["b"])
			if a == null or b == null:
				return null
			var op: String = e["op"]
			if (op == "/" or op == "%") and int(b) == 0:
				return null
			match op:
				"+": return wrap32(int(a) + int(b))
				"-": return wrap32(int(a) - int(b))
				"*": return wrap32(int(a) * int(b))
				"/": return wrap32(int(a) / int(b))
				"%": return wrap32(int(a) % int(b))
				"<<": return wrap32(int(a) << (int(b) & 31))
				">>": return wrap32(int(a) >> (int(b) & 31))
				"&": return int(a) & int(b)
				"|": return int(a) | int(b)
	return null
