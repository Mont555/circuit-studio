extends GutTest
## The Embedded mode's C subset: CCompiler (lex, parse, compile) and CMachine (run).

const CPS := 1000  # 1 µs a cycle in these tests


func _compile(src: String) -> CCompiler.Program:
	var prog := CCompiler.compile(src)
	assert_true(prog.ok, prog.error)
	return prog


func _run(src: String, ms: float = 1.0) -> CMachine:
	var m := CMachine.new(_compile(src), CPS)
	m.run_until(ms)
	assert_false(m.crashed, m.error)
	return m


## Runs setup() once with globals to read back.
func _globals(src: String) -> CMachine:
	return _run(src + "\nvoid loop() { delay(1000); }", 50.0)


func test_arithmetic_and_precedence() -> void:
	var m := _globals("int x; int y; int z;\nvoid setup() { x = 2 + 3 * 4 - (10 / 3) % 2; y = (1 + 2) * 3; z = 1 << 4 | 3 & 1; }")
	assert_eq(m.global_value("x"), 13)
	assert_eq(m.global_value("y"), 9)
	assert_eq(m.global_value("z"), 17)


func test_c_division_and_overflow() -> void:
	var m := _globals("int a; int b; int c; int d;\nvoid setup() { a = -7 / 2; b = -7 % 2; c = 2147483647; c = c + 1; d = ~0 >> 1; }")
	assert_eq(m.global_value("a"), -3)
	assert_eq(m.global_value("b"), -1)
	assert_eq(m.global_value("c"), -2147483648, "32-bit ints wrap")
	assert_eq(m.global_value("d"), -1, "arithmetic shift keeps the sign")


func test_numbers_comments_and_types() -> void:
	var m := _globals("""
// a comment
const int K = 0x1F; /* block
comment */ unsigned long b = 0b101;
bool f = 7;
byte n = 1000UL;
void setup() { }
""")
	assert_eq(m.global_value("K"), 31)
	assert_eq(m.global_value("b"), 5)
	assert_eq(m.global_value("f"), 1, "bool keeps 0 or 1")
	assert_eq(m.global_value("n"), 1000)


func test_functions_and_recursion() -> void:
	var m := _globals("""
int f; int g;
int fact(int n) { if (n <= 1) return 1; return n * fact(n - 1); }
int fib(int n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); }
void setup() { f = fact(10); g = fib(12); }
""")
	assert_eq(m.global_value("f"), 3628800)
	assert_eq(m.global_value("g"), 144)


func test_functions_can_be_called_before_they_are_defined() -> void:
	var m := _globals("int r;\nvoid setup() { r = twice(21); }\nint twice(int v) { return v * 2; }")
	assert_eq(m.global_value("r"), 42)


func test_loops_break_and_continue() -> void:
	var m := _globals("""
int s; int w; int d;
void setup() {
	for (int i = 0; i < 10; i++) { if (i == 7) break; if (i % 2) continue; s += i; }
	int k = 0;
	while (k < 5) { k++; if (k == 2) continue; w += k; }
	do { d++; } while (d < 3);
}
""")
	assert_eq(m.global_value("s"), 0 + 2 + 4 + 6)
	assert_eq(m.global_value("w"), 1 + 3 + 4 + 5)
	assert_eq(m.global_value("d"), 3)


func test_short_circuit() -> void:
	var m := _globals("""
int c; int a; int b;
int hit() { c++; return 1; }
void setup() { a = 0 && hit(); b = 1 || hit(); if (1 && hit()) c += 10; }
""")
	assert_eq(m.global_value("c"), 11, "only the last hit() runs")
	assert_eq(m.global_value("a"), 0)
	assert_eq(m.global_value("b"), 1)


func test_increment_and_compound_assignment() -> void:
	var m := _globals("int a = 5; int b; int c; int d = 3;\nvoid setup() { b = a++; c = --a; d *= 4; d -= 2; d <<= 1; }")
	assert_eq(m.global_value("a"), 5)
	assert_eq(m.global_value("b"), 5)
	assert_eq(m.global_value("c"), 5)
	assert_eq(m.global_value("d"), 20)


func test_block_scope_shadows() -> void:
	var m := _globals("int x = 1; int seen;\nvoid setup() { int x = 2; { int x = 3; } seen = x; }")
	assert_eq(m.global_value("seen"), 2)
	assert_eq(m.global_value("x"), 1)


# --- Pins and time ---------------------------------------------------------------------

const BLINK := """
void setup() { pinMode(3, OUTPUT); }
void loop() {
	digitalWrite(3, HIGH);
	delay(500);
	digitalWrite(3, LOW);
	delay(500);
}
"""


func test_blink_keeps_time() -> void:
	var m := CMachine.new(_compile(BLINK), CPS)
	assert_false(m.pin_output[3], "pins start as inputs")
	m.run_until(250.0)
	assert_eq(m.pin_level[3], 255)
	m.run_until(750.0)
	assert_eq(m.pin_level[3], 0)
	m.run_until(1250.0)
	assert_eq(m.pin_level[3], 255)
	assert_true(m.pin_output[3])
	assert_almost_eq(m.time_ms(), 1500.0, 1.0, "run_until stops inside a delay, where the delay ends")


func test_digital_read_follows_the_pin() -> void:
	var m := CMachine.new(_compile("void loop() { digitalWrite(1, digitalRead(0)); }"), CPS)
	m.pin_volts[0] = 5.0
	m.run_until(1.0)
	assert_eq(m.pin_level[1], 255)
	m.pin_volts[0] = 1.0
	m.run_until(2.0)
	assert_eq(m.pin_level[1], 0)


func test_analog_read_and_write() -> void:
	var m := CMachine.new(_compile("void loop() { analogWrite(P2, analogRead(P0) / 4); }"), CPS)
	m.pin_volts[0] = 2.5
	m.run_until(1.0)
	assert_eq(m.pin_level[2], 128)
	assert_almost_eq(m.pin_duty(2), 128.0 / 255.0, 0.001)
	assert_eq(m.pin_duty(0), -1.0, "an input has no duty")


func test_millis() -> void:
	var m := _run("int t;\nvoid loop() { delay(30); t = millis(); }", 100.0)
	assert_between(m.global_value("t"), 60, 100)


func test_busy_loop_burns_time_instead_of_hanging() -> void:
	var m := _run("void loop() { while (1) { } }", 1000.0)
	assert_almost_eq(m.time_ms(), 1000.0, 0.01)


func test_empty_loop_still_moves_the_clock() -> void:
	var m := _run("void loop() { }", 5.0)
	assert_almost_eq(m.time_ms(), 5.0, 0.01)


# --- Errors ----------------------------------------------------------------------------

func _error(src: String) -> String:
	var prog := CCompiler.compile(src)
	assert_false(prog.ok, "should not compile: %s" % src)
	return prog.error


func test_compile_errors_name_the_line() -> void:
	assert_string_contains(_error("void loop() {\n\tint a = 1\n\ta = 2;\n}"), "line 2: missing ';' at the end of the line")
	assert_string_contains(_error("void loop() {\n\tfoo = 1;\n}"), "line 2: unknown name 'foo'")
	assert_string_contains(_error("void setup() { }"), "needs void loop()")
	assert_string_contains(_error("void loop() { delay(); }"), "delay() takes 1 value(s), not 0")
	assert_string_contains(_error("const int K = 1;\nvoid loop() { K = 2; }"), "line 2: K is const")
	assert_string_contains(_error("#if X\nvoid loop() { }"), "only #define")
	assert_string_contains(_error("void loop() { break; }"), "break outside a loop")
	assert_string_contains(_error("void loop() { HIGH = 0; }"), "HIGH is a constant")
	assert_string_contains(_error("void loop() { int a; int a; }"), "already declared")
	assert_string_contains(_error("void f() { return 1; }\nvoid loop() { }"), "void function can't return a value")
	assert_string_contains(_error("void loop() { x(); }"), "unknown function x()")
	assert_string_contains(_error("void loop() {"), "expected '}' but found the end")


func test_a_broken_program_never_runs() -> void:
	var m := CMachine.new(CCompiler.compile("void loop() { oops }"), CPS)
	m.run_until(10.0)
	assert_eq(m.cycles, 0)


func test_runtime_crashes_name_the_line() -> void:
	var m := CMachine.new(_compile("int z;\nvoid loop() {\n\tint a = 1 / z;\n}"), CPS)
	m.run_until(10.0)
	assert_true(m.crashed)
	assert_eq(m.error, "line 3: division by zero")
	m = CMachine.new(_compile("int f(int n) { return f(n + 1); }\nvoid loop() { f(0); }"), CPS)
	m.run_until(10.0)
	assert_true(m.crashed)
	assert_string_contains(m.error, "stack overflow")
	m = CMachine.new(_compile("void loop() { digitalWrite(9, HIGH); }"), CPS)
	m.run_until(10.0)
	assert_string_contains(m.error, "pin 9 doesn't exist")


func test_reset_starts_over() -> void:
	var m := CMachine.new(_compile(BLINK), CPS)
	m.run_until(250.0)
	m.reset()
	assert_eq(m.cycles, 0)
	assert_false(m.pin_output[3])


# --- Code size -------------------------------------------------------------------------

func test_code_size_counts_tokens_not_spacing_or_comments() -> void:
	assert_eq(_compile("void loop() { }").size, 6)
	assert_eq(_compile("void loop() { digitalWrite(3, HIGH); }").size, 6 + 7)
	var long_names := _compile("// says what it does\nint ledPinNumber = 3;\nvoid loop() {\n\tdigitalWrite(ledPinNumber, HIGH);\n}")
	var short_names := _compile("int p=3;void loop(){digitalWrite(p,HIGH);}")
	assert_eq(long_names.size, short_names.size, "names, spacing and comments cost nothing")
	assert_eq(long_names.flash_bytes, short_names.flash_bytes)


# --- Program memory (user decision: flash is the chip's limit, free bytes pay) ---------

func test_flash_counts_the_compiled_code() -> void:
	# Entry: CALL loop (4), POP (1), JMP (3); loop: PUSH 0 (2), RET (1).
	assert_eq(_compile("void loop() { }").flash_bytes, 11)
	# + setup(): CALL (4) POP (1) at the entry, PUSH 0 RET (3) in its body.
	assert_eq(_compile("void setup() { }\nvoid loop() { }").flash_bytes, 19)
	var prog := _compile("void loop() { digitalWrite(3, HIGH); }")
	var total := 0
	for k in prog.ops.size():
		total += CCompiler.instruction_bytes(prog.ops[k], prog.arg_a[k])
	assert_eq(prog.flash_bytes, total)
	assert_eq(prog.flash_bytes, 11 + 2 + 2 + 2 + 1, "two small PUSHes, BUILTIN, POP")


func test_small_constants_make_smaller_programs() -> void:
	var small := _compile("void loop() { delay(200); }")
	var big := _compile("void loop() { delay(2000); }")
	var huge := _compile("void loop() { delay(200000); }")
	assert_eq(big.flash_bytes - small.flash_bytes, 1)
	assert_eq(huge.flash_bytes - small.flash_bytes, 3)
	assert_eq(small.size, big.size, "the same tokens")


## Tokens and flash measure different things, so they can disagree.
func test_tokens_and_flash_disagree() -> void:
	# x++ is fewer tokens than x = x + 1 but the same code.
	var plus := _compile("int x;\nvoid loop() { x = x + 1; }")
	var inc := _compile("int x;\nvoid loop() { x++; }")
	assert_lt(inc.size, plus.size)
	assert_eq(inc.flash_bytes, plus.flash_bytes)
	# A helper called once costs tokens and flash; called four times it saves both.
	var once_inline := _compile("void loop() { digitalWrite(3, HIGH); delay(100); }")
	var once_helper := _compile("void f(int t) { digitalWrite(3, HIGH); delay(t); }\nvoid loop() { f(100); }")
	assert_gt(once_helper.size, once_inline.size)
	assert_gt(once_helper.flash_bytes, once_inline.flash_bytes)
	var inline := _compile("void loop() { digitalWrite(3, HIGH); delay(100); digitalWrite(3, LOW); delay(100); digitalWrite(3, HIGH); delay(300); digitalWrite(3, LOW); delay(300); }")
	var helper := _compile("void f(int t) { digitalWrite(3, HIGH); delay(t); digitalWrite(3, LOW); delay(t); }\nvoid loop() { f(100); f(300); }")
	assert_lt(helper.size, inline.size)
	assert_lt(helper.flash_bytes, inline.flash_bytes)
	var m1 := CMachine.new(inline, CPS)
	var m2 := CMachine.new(helper, CPS)
	for t: float in [50.0, 150.0, 300.0, 600.0]:
		m1.run_until(t)
		m2.run_until(t)
		assert_eq(m1.pin_level[3], m2.pin_level[3], "same blink at %d ms" % t)


func test_ram_counts_global_variables() -> void:
	assert_eq(_compile("void loop() { int a = 1; }").ram_bytes, 0, "locals live on the stack")
	assert_eq(_compile("int a; bool b; const int K = 3;\nvoid loop() { }").ram_bytes, 8, "constants take no RAM")


# --- #define, characters, arrays -------------------------------------------------------

func test_define_expands_and_costs_its_tokens_once() -> void:
	var m := _run("#define LED 3\n#define TWICE (LED * 2)\nint x;\nvoid setup() { x = TWICE; digitalWrite(LED, HIGH); }\nvoid loop() {}")
	assert_eq(m.global_value("x"), 6)
	assert_true(m.pin_output[3])
	# "#define NAME value" = 2 + the value's tokens; each use is one token.
	var plain := _compile("void loop() { digitalWrite(3, HIGH); }")
	var macro := _compile("#define LED 3\nvoid loop() { digitalWrite(LED, HIGH); }")
	assert_eq(macro.size, plain.size + 3)


func test_define_errors() -> void:
	assert_string_contains(_compile_err("#define F(x) x\nvoid loop() {}"), "macro function")
	assert_string_contains(_compile_err("#include <Arduino.h>\nvoid loop() {}"), "#include isn't needed")
	assert_string_contains(_compile_err("#pragma once\nvoid loop() {}"), "only #define")
	assert_string_contains(_compile_err("#define int 3\nvoid loop() {}"), "can't be redefined")


func test_character_literals() -> void:
	var m := _run("int a; int n; int q;\nvoid setup() { a = 'A'; n = '\\n'; q = '\\''; }\nvoid loop() {}")
	assert_eq(m.global_value("a"), 65)
	assert_eq(m.global_value("n"), 10)
	assert_eq(m.global_value("q"), 39)
	assert_string_contains(_compile_err("void loop() { int s = \"hi\"; }"), "text strings")


func test_arrays() -> void:
	var m := _run("#define N 4\nint a[N] = {5, 6};\nint s;\nvoid setup() {\n\tfor (int i = 0; i < N; i++) s += a[i];\n\ta[3] = 9;\n\ta[1] += 10;\n\ta[0]++;\n}\nvoid loop() {}")
	assert_eq(m.global_value("s"), 11)
	assert_eq(m.globals.slice(0, 4), [6, 16, 0, 9])
	assert_eq(m.program.ram_bytes, 5 * CCompiler.RAM_BYTES_PER_VAR, "four elements and s")


func test_array_increments_give_the_right_value() -> void:
	var m := _run("int a[2];\nint p; int q;\nvoid setup() { p = a[0]++; q = ++a[1]; }\nvoid loop() {}")
	assert_eq(m.global_value("p"), 0, "postfix gives the old value")
	assert_eq(m.global_value("q"), 1, "prefix gives the new one")


func test_local_and_const_arrays() -> void:
	var m := _run("const int pat[] = {1, 0, 1, 1};\nconst int L = 2;\nint out;\nvoid setup() {\n\tint b[L * 2];\n\tfor (int i = 0; i < 4; i++) b[i] = pat[i] * (i + 1);\n\tout = b[0] + b[1] + b[2] + b[3];\n}\nvoid loop() {}")
	assert_eq(m.global_value("out"), 1 + 0 + 3 + 4)
	assert_eq(m.program.ram_bytes, CCompiler.RAM_BYTES_PER_VAR, "const arrays live in flash")


func test_array_index_out_of_range_crashes_with_its_line() -> void:
	var m := CMachine.new(_compile("int t;\nvoid loop() {\n\tint b[3];\n\tb[t] = t;\n\tt++;\n}"), CPS)
	m.run_until(1.0)
	assert_true(m.crashed)
	assert_eq(m.error_line, 4)
	assert_string_contains(m.error, "index 3 is outside the array (0-2)")


func test_array_errors() -> void:
	assert_string_contains(_compile_err("int a[3];\nvoid loop() { a = 1; }"), "is an array")
	assert_string_contains(_compile_err("int a[3];\nvoid loop() { int x = a; }"), "is an array")
	assert_string_contains(_compile_err("int x;\nvoid loop() { x[1] = 2; }"), "isn't an array")
	assert_string_contains(_compile_err("int n;\nint a[n];\nvoid loop() {}"), "size must be")
	assert_string_contains(_compile_err("int a[];\nvoid loop() {}"), "needs a size")
	assert_string_contains(_compile_err("int a[2] = {1, 2, 3};\nvoid loop() {}"), "can't hold 3")
	assert_string_contains(_compile_err("const int c[2] = {1, 2};\nvoid loop() { c[0] = 3; }"), "is const")
	assert_string_contains(_compile_err("void f(int a[]) {}\nvoid loop() {}"), "can't be passed")
	assert_string_contains(_compile_err("int a[1000];\nvoid loop() {}"), "too big")


func _compile_err(src: String) -> String:
	var p := CCompiler.compile(src)
	assert_false(p.ok, "should not compile: " + src)
	return p.error
