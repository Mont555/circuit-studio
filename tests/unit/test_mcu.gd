extends GutTest
## The Embedded mode's microcontroller as a circuit part: AnalogSolver (DC) and
## TransientSolver (time) run its sketch; pins drive through 50 ohms and burn.

const BLINK := "void loop() { digitalWrite(3, HIGH); delay(100); digitalWrite(3, LOW); delay(100); }"


## Battery (5 V) apart; switch A on P0; P3 -> R -> LED -> ground.
func _chip_led(code: String, ohms: float = 240.0) -> Schematic:
	var sch := Schematic.new()
	var bat := sch.add_part_by_id("battery", Vector2i(0, 0))
	bat.value = 5.0
	bat.fixed = true
	sch.add_part_by_id("ground", Vector2i(0, 4))
	var a := sch.add_part_by_id("signal", Vector2i(10, 11))
	a.label = "A"
	a.value = 0.0
	var chip := sch.add_part_by_id("mcu", Vector2i(10, 10))  # P0 (10,11) .. P3 (14,11)
	chip.code = code
	var x := 14
	if ohms > 0.0:
		var r := sch.add_part_by_id("resistor", Vector2i(14, 11))
		r.value = ohms
		x = 18
	var led := sch.add_part_by_id("led", Vector2i(x, 11))
	led.label = "LED"
	sch.add_part_by_id("ground", Vector2i(x + 4, 11))
	return sch


func _led_id(sch: Schematic) -> int:
	for p: PlacedPart in sch.parts:
		if p.def.id == "led":
			return p.id
	return -1


func _chip_id(sch: Schematic) -> int:
	for p: PlacedPart in sch.parts:
		if p.def.id == "mcu":
			return p.id
	return -1


func test_pin_drives_an_led() -> void:
	var sch := _chip_led("void loop() { digitalWrite(3, HIGH); }")
	var r := AnalogSolver.solve(Netlist.build(sch))
	assert_true(r.solved, r.error)
	# (5 V - 2 V) / (240 + LED 10 + pin 50 ohms) = 10 mA.
	assert_almost_eq(r.current_of(_led_id(sch)), 0.010, 1e-4)
	assert_false(r.burnt.has(_chip_id(sch)))


func test_chip_reads_its_input_pin() -> void:
	var sch := _chip_led("void loop() { digitalWrite(3, digitalRead(0)); }")
	var nl := Netlist.build(sch)
	assert_almost_eq(AnalogSolver.solve(nl, {"A": 5.0}).current_of(_led_id(sch)), 0.010, 1e-4)
	assert_almost_eq(AnalogSolver.solve(nl, {"A": 0.0}).current_of(_led_id(sch)), 0.0, 1e-6)


func test_analog_read_sees_the_voltage() -> void:
	# LED on above 2 V on P0.
	var sch := _chip_led("void loop() { digitalWrite(3, analogRead(0) > 409); }")
	var nl := Netlist.build(sch)
	assert_gt(AnalogSolver.solve(nl, {"A": 3.0}).current_of(_led_id(sch)), 0.005)
	assert_almost_eq(AnalogSolver.solve(nl, {"A": 1.0}).current_of(_led_id(sch)), 0.0, 1e-6)


func test_pwm_dims_the_led() -> void:
	var full := _chip_led("void loop() { analogWrite(3, 255); }")
	var half := _chip_led("void loop() { analogWrite(3, 200); }")
	var i_full := AnalogSolver.solve(Netlist.build(full)).current_of(_led_id(full))
	var i_half := AnalogSolver.solve(Netlist.build(half)).current_of(_led_id(half))
	assert_between(i_half, 0.001, i_full - 0.001)


## PWM is a square wave: the LED carries its full current for the duty's share of
## the cycle, so its average is the duty times the full current (at 25% the average
## voltage, 1.25 V, would be under its forward voltage and leave it dark).
func test_pwm_averages_the_current_not_the_volts() -> void:
	for level: int in [64, 128, 191]:
		var sch := _chip_led("void loop() { analogWrite(3, %d); }" % level)
		var i := AnalogSolver.solve(Netlist.build(sch)).current_of(_led_id(sch))
		assert_almost_eq(i, 0.010 * level / 255.0, 1e-5, "analogWrite %d" % level)


## Two pins at different duties: each LED gets its own share.
func test_pwm_pins_dim_independently() -> void:
	var sch := _chip_led("void loop() { analogWrite(3, 64); analogWrite(4, 191); }")
	var chip: PlacedPart
	for p: PlacedPart in sch.parts:
		if p.def.id == "mcu":
			chip = p
	var p4 := chip.get_pin_position(4)
	var r := sch.add_part_by_id("resistor", p4)
	r.value = 240.0
	var led2 := sch.add_part_by_id("led", p4 + Vector2i(4, 0))
	led2.label = "LED2"
	sch.add_part_by_id("ground", p4 + Vector2i(8, 0))
	var res := AnalogSolver.solve(Netlist.build(sch))
	assert_almost_eq(res.current_of(_led_id(sch)), 0.010 * 64 / 255.0, 1e-5)
	assert_almost_eq(res.current_of(led2.id), 0.010 * 191 / 255.0, 1e-5)
	assert_false(res.burnt.has(chip.id))


func test_pin_burns_without_a_resistor() -> void:
	# (5 - 2) / (10 + 50) = 50 mA, past the pin's 20 mA.
	var sch := _chip_led("void loop() { digitalWrite(3, HIGH); }", 0.0)
	var r := AnalogSolver.solve(Netlist.build(sch))
	assert_true(r.burnt.has(_chip_id(sch)))


func test_idle_chip_draws_nothing() -> void:
	var sch := _chip_led("void loop() { }")
	var r := AnalogSolver.solve(Netlist.build(sch))
	assert_almost_eq(r.current_of(_led_id(sch)), 0.0, 1e-6)
	assert_almost_eq(r.current_of(_chip_id(sch)), 0.0, 1e-9)


func test_errors_are_reported_by_part() -> void:
	var sch := _chip_led("void loop() { digitalWrite(3, HIGH) }")
	var r := AnalogSolver.solve(Netlist.build(sch))
	assert_string_contains(str(r.chip_errors.get(_chip_id(sch), "")), "line 1: expected ';'")
	assert_almost_eq(r.current_of(_led_id(sch)), 0.0, 1e-6, "a sketch that won't compile never runs")
	sch = _chip_led("int z;\nvoid loop() { z = 1 / z; }")
	var t := TransientSolver.run(Netlist.build(sch), 0.01, 0.001)
	assert_eq(str(t.chip_errors.get(_chip_id(sch), "")), "line 2: division by zero")


func test_chip_blinks_over_time() -> void:
	var sch := _chip_led(BLINK)
	var t := TransientSolver.run(Netlist.build(sch), 0.4, 0.005)
	assert_true(t.solved, t.error)
	var leds := t.current_series(_led_id(sch))
	# Steps are 5 ms; the chip's change shows from the next step.
	for at: Array in [[0.05, true], [0.15, false], [0.25, true], [0.35, false]]:
		var step := roundi(float(at[0]) / 0.005) - 1
		assert_eq(leds[step] > 0.005, at[1], "LED at %.2f s" % at[0])
	var wave := Waveform.measure(leds, 0.005, 0.001)
	assert_almost_eq(float(wave["freq"]), 5.0, 0.2, "100 ms on, 100 ms off = 5 Hz")


func test_a_time_run_starts_the_chip_over() -> void:
	var nl := Netlist.build(_chip_led(BLINK))
	var a := TransientSolver.run(nl, 0.15, 0.005)
	var b := TransientSolver.run(nl, 0.15, 0.005)
	assert_eq(a.current_series(_led_id(_chip_led(BLINK))).size(), b.current_series(_led_id(_chip_led(BLINK))).size())
	assert_eq(a.node_volts, b.node_volts)


func test_code_is_saved_with_the_part() -> void:
	var p := PlacedPart.new(PartLibrary.get_def("mcu"))
	p.code = BLINK
	assert_eq(PlacedPart.from_dict(p.to_dict()).code, BLINK)


func test_unused_chip_pins_never_block_a_test() -> void:
	# P1, P2, P4 and P5 are unwired, and nothing is wired to the battery's +.
	var sch := _chip_led("void loop() { digitalWrite(3, HIGH); }")
	var editor := SchematicEditor.new()
	editor.schematic = sch
	var loose := editor.loose_pins()
	var parts: Array = ((loose["fixed"] as Array) + (loose["placed"] as Array)).map(
		func(lp: Dictionary) -> String: return sch.get_part(int(lp["part_id"])).def.id)
	assert_does_not_have(parts, "mcu", "unused chip pins are idle, not loose")
	assert_does_not_have(parts, "battery", "the chip runs off the battery")


func test_code_edits_are_undoable() -> void:
	var editor := SchematicEditor.new()
	var chip := editor.schematic.add_part_by_id("mcu", Vector2i(10, 10))
	assert_true(editor.set_code(chip, BLINK))
	assert_eq(editor.schematic.get_part(chip.id).code, BLINK)
	assert_false(editor.set_code(chip, BLINK), "the same code is no edit")
	assert_true(editor.undo())
	assert_eq(editor.schematic.get_part(chip.id).code, "")
	assert_true(editor.redo())
	assert_eq(editor.schematic.get_part(chip.id).code, BLINK)


func test_clicking_a_selected_chip_opens_its_code() -> void:
	var editor := SchematicEditor.new()
	var chip := editor.schematic.add_part_by_id("mcu", Vector2i(10, 10))
	var asked: Array[int] = []
	editor.code_requested.connect(func(id: int) -> void: asked.append(id))
	var p := PointerTool.new(editor)
	var at := Vector2i(12, 13)
	p.press(at, MOUSE_BUTTON_LEFT)  # first click selects
	p.release(at, MOUSE_BUTTON_LEFT)
	assert_eq(asked.size(), 0)
	p.press(at, MOUSE_BUTTON_LEFT)  # a click on the selected chip opens it
	p.release(at, MOUSE_BUTTON_LEFT)
	assert_eq(asked, [chip.id])
	p.press(at, MOUSE_BUTTON_LEFT)  # dragging it moves it instead
	p.release(at + Vector2i(2, 0), MOUSE_BUTTON_LEFT)
	assert_eq(asked.size(), 1)
	assert_eq(editor.schematic.get_part(chip.id).pos, Vector2i(12, 10))
