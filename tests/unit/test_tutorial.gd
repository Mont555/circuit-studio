extends GutTest
## Tutorial lessons (data/lessons/): each loads, uses only goal kinds and highlights
## the Workbench knows, and can be played start to finish through Tutorial the way
## a player would (place, wire, set values, write code, TEST) ending COMPLETE.

const GOALS := ["next", "tool", "place", "connect", "value", "wired", "spec", "code_open", "code", "test", "pass"]
const TOOLS := ["pointer", "stamp", "wire", "cutter", "probe"]

var balance: BalanceDef


func before_all() -> void:
	balance = load(Scorer.DEFAULT_BALANCE_PATH) as BalanceDef


func _lesson(id: String) -> LessonDef:
	for l: LessonDef in Catalog.lessons():
		if l.id == id:
			return l
	return null


func test_every_workshop_has_lessons() -> void:
	var lessons := Catalog.lessons()
	for mode: String in RunState.MODES:
		assert_true(lessons.any(func(l: LessonDef) -> bool: return l.mode == mode), "%s has a lesson" % mode)
	# Sorted by workshop, then order.
	for i in range(1, lessons.size()):
		var a := lessons[i - 1]
		var b := lessons[i]
		var ma := RunState.MODES.find(a.mode)
		var mb := RunState.MODES.find(b.mode)
		assert_true(ma < mb or (ma == mb and a.order < b.order), "%s before %s" % [a.id, b.id])


func test_lessons_are_well_formed() -> void:
	var ids: Dictionary = {}
	for l: LessonDef in Catalog.lessons():
		assert_false(ids.has(l.id), "unique id %s" % l.id)
		ids[l.id] = true
		assert_true(RunState.MODES.has(l.mode), "%s: mode" % l.id)
		assert_not_null(l.job, "%s: job" % l.id)
		assert_eq(l.job.get_fee(balance), 0, "%s: lessons are free" % l.id)
		assert_false(l.steps.is_empty(), "%s: steps" % l.id)
		assert_eq(str((l.steps.back()["goal"] as Dictionary)["kind"]), "pass", "%s ends on a pass" % l.id)
		var fixed_ids: Array[String] = []
		for fp: Dictionary in l.job.fixed_parts:
			fixed_ids.append(str(fp["part"]))
		for s: Dictionary in l.steps:
			assert_false(str(s.get("text", "")).is_empty(), "%s: step text" % l.id)
			var goal: Dictionary = s["goal"]
			assert_true(GOALS.has(str(goal["kind"])), "%s: goal %s" % [l.id, goal])
			if goal["kind"] == "tool":
				assert_true(TOOLS.has(str(goal["tool"])), "%s: tool %s" % [l.id, goal])
			if goal["kind"] in ["place", "value"]:
				var gdef := PartLibrary.get_def(str(goal["part"]))
				assert_true(gdef.is_label() or RunState.drawer_parts(l.mode).has(gdef),
					"%s: %s is in the drawer" % [l.id, goal["part"]])
			var h := str(s.get("highlight", ""))
			var bits := h.split(":")
			match bits[0]:
				"", "test", "spec", "code":
					pass
				"tool":
					assert_true(TOOLS.has(bits[1]) or bits[1] in ["gnd", "rail"], "%s: highlight %s" % [l.id, h])
				"drawer":
					assert_true(RunState.drawer_parts(l.mode).has(PartLibrary.get_def(bits[1])), "%s: highlight %s" % [l.id, h])
				"pin", "part":
					assert_true(fixed_ids.has(bits[1]), "%s: highlight %s is a job part" % [l.id, h])
				_:
					fail_test("%s: unknown highlight %s" % [l.id, h])


func test_start_lesson_is_free_and_deckless() -> void:
	var run := RunState.new(balance)
	var l := _lesson("digital_1")
	assert_true(run.start_lesson(l))
	assert_eq(run.phase, RunState.Phase.JOB)
	assert_eq(run.mode, "digital")
	assert_null(run.session.deck, "every part is free in a lesson")
	assert_eq(run.money, balance.start_money)
	# A new run takes the deck back.
	run.start(1, "digital")
	assert_null(run.lesson)
	assert_eq(run.session.deck, run.deck)


func test_next_never_skips_two_steps() -> void:
	var run := RunState.new(balance)
	var l := _lesson("digital_2")
	run.start_lesson(l)
	var t := Tutorial.new(l)
	assert_eq(t.step, 0)
	assert_true(t.update(run.session, {"next": true}))
	assert_eq(t.step, 1, "NEXT moves one step")
	assert_false(t.update(run.session, {"next": true}), "a place goal ignores NEXT")


func test_progress_remembers_lessons() -> void:
	Progress.use_path("user://test_progress_lessons.cfg")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_progress_lessons.cfg"))
	assert_false(Progress.lesson_done("digital_1"))
	Progress.record_lesson("digital_1")
	assert_true(Progress.lesson_done("digital_1"))
	assert_false(Progress.lesson_done("digital_2"))
	Progress.use_path(Progress.PATH)


# --- Playing each lesson -----------------------------------------------------------

## Plays the lesson: after each action (an editor edit or a UI change), the tutorial
## updates; NEXT is pressed whenever a step waits for it. Returns the tutorial.
func _play(id: String, actions: Array[Callable]) -> Dictionary:
	var l := _lesson(id)
	var run := RunState.new(balance)
	assert_true(run.start_lesson(l), "%s starts" % id)
	var t := Tutorial.new(l)
	var ui := {"tool": &"pointer", "code_open": false}
	_advance(t, run.session, ui)
	for a: Callable in actions:
		a.call(run.session, ui)
		_advance(t, run.session, ui)
	return {"tutorial": t, "session": run.session}


func _advance(t: Tutorial, s: JobSession, ui: Dictionary) -> void:
	t.update(s, ui)
	var guard := 0
	while not t.is_done() and str((t.current()["goal"] as Dictionary)["kind"]) == "next" and guard < 20:
		var pressed := ui.duplicate()
		pressed["next"] = true
		t.update(s, pressed)
		guard += 1


func _assert_finished(r: Dictionary, id: String) -> void:
	var t: Tutorial = r["tutorial"]
	var s: JobSession = r["session"]
	if not t.is_done():
		var live := SpecChecker.check_job(s.job, s.editor.netlist)
		gut.p("%s: spec says %s; loose %s" % [id, live.message, s.editor.loose_pins()])
	assert_true(t.is_done(), "%s: stuck at step %d: %s" % [id, t.step, t.current().get("text", "")])
	assert_eq(s.state, JobSession.State.COMPLETE, "%s: job complete" % id)


static func _place(id: String, at: Vector2i) -> Callable:
	return func(s: JobSession, _ui: Dictionary) -> void:
		s.editor.place_part(PartLibrary.get_def(id), at)


static func _wire(points: Array) -> Callable:
	return func(s: JobSession, _ui: Dictionary) -> void:
		s.editor.add_wire(points)


static func _tool(name: StringName) -> Callable:
	return func(_s: JobSession, ui: Dictionary) -> void:
		ui["tool"] = name


## Steps the resistor at `at` to `ohms`.
static func _value(at: Vector2i, ohms: float) -> Callable:
	return func(s: JobSession, _ui: Dictionary) -> void:
		var part := _part_at(s, at)
		assert(part != null, "no part at %s" % at)
		for i in 20:
			if absf(part.value - ohms) <= absf(ohms) * 1e-6:
				return
			s.editor.cycle_value(part)


static func _test() -> Callable:
	return func(s: JobSession, _ui: Dictionary) -> void:
		s.test()


func test_play_digital_1() -> void:
	var r := _play("digital_1", [
		_place("and", Vector2i(6, 0)), _tool(&"wire"),
		_wire([Vector2i(0, 0), Vector2i(6, 0)]),
		_wire([Vector2i(0, 4), Vector2i(3, 4), Vector2i(3, 2), Vector2i(6, 2)]),
		_wire([Vector2i(10, 1), Vector2i(14, 1)]),
		_test()])
	_assert_finished(r, "digital_1")


func test_play_digital_2() -> void:
	var r := _play("digital_2", [
		_place("not", Vector2i(3, 6)), _place("and", Vector2i(9, 0)), _tool(&"wire"),
		_wire([Vector2i(0, 0), Vector2i(9, 0)]),
		_wire([Vector2i(0, 6), Vector2i(3, 6)]),
		_wire([Vector2i(6, 6), Vector2i(7, 6), Vector2i(7, 2), Vector2i(9, 2)]),
		_wire([Vector2i(13, 1), Vector2i(16, 1)]),
		_test()])
	_assert_finished(r, "digital_2")


func test_play_analog_1() -> void:
	var r := _play("analog_1", [
		_place("resistor", Vector2i(4, 2)), _tool(&"wire"),
		_wire([Vector2i(0, 2), Vector2i(4, 2)]),
		_wire([Vector2i(8, 2), Vector2i(12, 2)]),
		_wire([Vector2i(16, 2), Vector2i(16, 8), Vector2i(0, 8), Vector2i(0, 6)]),
		_tool(&"pointer"), _value(Vector2i(4, 2), 1000.0),
		_test()])
	_assert_finished(r, "analog_1")


func test_play_analog_2() -> void:
	var r := _play("analog_2", [
		_place("resistor", Vector2i(4, 2)), _place("resistor", Vector2i(12, 8)), _tool(&"wire"),
		_wire([Vector2i(0, 2), Vector2i(4, 2)]),
		_wire([Vector2i(8, 2), Vector2i(22, 2), Vector2i(22, 5)]),
		_wire([Vector2i(10, 2), Vector2i(10, 8), Vector2i(12, 8)]),
		_wire([Vector2i(16, 8), Vector2i(16, 10), Vector2i(0, 10), Vector2i(0, 6)]),
		_tool(&"probe"), _tool(&"pointer"),
		_value(Vector2i(4, 2), 220.0), _value(Vector2i(12, 8), 100.0),
		_test()])
	_assert_finished(r, "analog_2")


func test_play_hybrid_1() -> void:
	var r := _play("hybrid_1", [
		_place("and", Vector2i(8, 10)), _place("resistor", Vector2i(16, 11)), _tool(&"wire"),
		_wire([Vector2i(3, 10), Vector2i(8, 10)]),
		_wire([Vector2i(3, 16), Vector2i(6, 16), Vector2i(6, 12), Vector2i(8, 12)]),
		_wire([Vector2i(12, 11), Vector2i(16, 11)]),
		_wire([Vector2i(20, 11), Vector2i(22, 11), Vector2i(22, 4), Vector2i(24, 4)]),
		_wire([Vector2i(28, 4), Vector2i(30, 4), Vector2i(30, 20), Vector2i(0, 20), Vector2i(0, 6)]),
		_tool(&"pointer"), _value(Vector2i(16, 11), 330.0),
		_test()])
	_assert_finished(r, "hybrid_1")


func test_play_embedded_1() -> void:
	var sketch := "void loop() {\n\tdigitalWrite(3, HIGH);\n\tdelay(500);\n\tdigitalWrite(3, LOW);\n\tdelay(500);\n}\n"
	var open := func(_s: JobSession, ui: Dictionary) -> void:
		ui["code_open"] = true
	var write := func(s: JobSession, ui: Dictionary) -> void:
		ui["code_open"] = false
		for p: PlacedPart in s.editor.schematic.parts:
			if p.def.id == "mcu":
				s.editor.set_code(p, sketch)
	var r := _play("embedded_1", [
		open, write,
		_place("resistor", Vector2i(18, 7)), _tool(&"wire"),
		_wire([Vector2i(16, 7), Vector2i(18, 7)]),
		_wire([Vector2i(22, 7), Vector2i(22, 4), Vector2i(24, 4)]),
		_wire([Vector2i(28, 4), Vector2i(30, 4), Vector2i(30, 14), Vector2i(0, 14), Vector2i(0, 6)]),
		_tool(&"pointer"), _value(Vector2i(18, 7), 220.0),
		_test()])
	_assert_finished(r, "embedded_1")


func test_starter_sketch_does_not_pass_the_code_step() -> void:
	var l := _lesson("embedded_1")
	var run := RunState.new(balance)
	run.start_lesson(l)
	var t := Tutorial.new(l)
	t.update(run.session, {"next": true})
	t.update(run.session, {"code_open": true})
	assert_eq(str((t.current()["goal"] as Dictionary)["kind"]), "code")
	for p: PlacedPart in run.session.editor.schematic.parts:
		if p.def.id == "mcu":
			run.session.editor.set_code(p, "void setup() {\n}\n\nvoid loop() {\n}\n")
	assert_false(t.update(run.session, {"code_open": false}), "an empty loop isn't the lesson's code")


## A ground symbol (or the +5V rail) right on a pin: pins on one point connect.
static func _gnd(at: Vector2i, id: String = "ground") -> Callable:
	return _place(id, at)


func test_play_digital_3() -> void:
	var r := _play("digital_3", [
		_place("xor", Vector2i(6, 0)), _place("nor", Vector2i(6, 6)), _tool(&"wire"),
		_wire([Vector2i(0, 0), Vector2i(6, 0)]),
		_wire([Vector2i(3, 0), Vector2i(3, 6), Vector2i(6, 6)]),
		_wire([Vector2i(0, 6), Vector2i(2, 6), Vector2i(2, 8), Vector2i(6, 8)]),
		_wire([Vector2i(2, 6), Vector2i(2, 2), Vector2i(6, 2)]),
		_wire([Vector2i(10, 1), Vector2i(16, 1)]),
		_wire([Vector2i(10, 7), Vector2i(16, 7)]),
		_test()])
	_assert_finished(r, "digital_3")


func test_play_digital_4() -> void:
	var r := _play("digital_4", [
		_gnd(Vector2i(22, 0), "rail_5v"),
		_place("or", Vector2i(8, 0)), _place("and", Vector2i(8, 8)), _tool(&"wire"),
		_wire([Vector2i(0, 0), Vector2i(8, 0)]),
		_wire([Vector2i(4, 0), Vector2i(4, 8), Vector2i(8, 8)]),
		_wire([Vector2i(4, 4), Vector2i(22, 4)]),
		_wire([Vector2i(0, 6), Vector2i(2, 6), Vector2i(2, 2), Vector2i(8, 2)]),
		_wire([Vector2i(2, 6), Vector2i(2, 10), Vector2i(8, 10)]),
		_wire([Vector2i(12, 1), Vector2i(16, 1), Vector2i(16, 2), Vector2i(22, 2)]),
		_wire([Vector2i(12, 9), Vector2i(18, 9), Vector2i(18, 6), Vector2i(22, 6)]),
		_test()])
	_assert_finished(r, "digital_4")


func test_play_digital_5() -> void:
	var r := _play("digital_5", [
		_place("dff", Vector2i(6, 0)), _tool(&"wire"),
		_wire([Vector2i(0, 0), Vector2i(3, 0), Vector2i(3, 3), Vector2i(6, 3)]),
		_wire([Vector2i(10, 3), Vector2i(12, 3), Vector2i(12, -2), Vector2i(4, -2), Vector2i(4, 1), Vector2i(6, 1)]),
		_wire([Vector2i(10, 1), Vector2i(16, 1), Vector2i(16, 0), Vector2i(22, 0)]),
		_test()])
	_assert_finished(r, "digital_5")


func test_play_digital_6() -> void:
	var r := _play("digital_6", [
		_place("counter", Vector2i(6, 0)), _tool(&"wire"),
		_wire([Vector2i(0, 0), Vector2i(3, 0), Vector2i(3, 4), Vector2i(6, 4)]),
		_wire([Vector2i(10, 7), Vector2i(18, 7)]),
		_test()])
	_assert_finished(r, "digital_6")


func test_play_digital_7() -> void:
	# 555 at (14, 6): DIS (14,7) THR (14,9) TRG (14,11) VCC (16,6) GND (16,12) OUT (18,9).
	var r := _play("digital_7", [
		_place("resistor", Vector2i(10, 4)), _place("resistor", Vector2i(8, 7)),
		_place("capacitor", Vector2i(6, 11)), _place("resistor", Vector2i(18, 9)), _tool(&"wire"),
		_wire([Vector2i(0, 2), Vector2i(16, 2), Vector2i(16, 6)]),  # + to VCC
		_wire([Vector2i(10, 2), Vector2i(10, 4)]),  # + to R1
		_wire([Vector2i(14, 4), Vector2i(14, 7)]),  # R1 to DIS
		_wire([Vector2i(12, 7), Vector2i(14, 7)]),  # R2 to DIS
		_wire([Vector2i(8, 7), Vector2i(8, 9), Vector2i(14, 9)]),  # R2 to THR
		_wire([Vector2i(14, 11), Vector2i(12, 11), Vector2i(12, 9)]),  # TRG to THR
		_wire([Vector2i(10, 11), Vector2i(12, 11)]),  # C to TRG
		_wire([Vector2i(22, 9), Vector2i(24, 9)]),  # R3 to LED
		_gnd(Vector2i(6, 11)), _gnd(Vector2i(16, 12)), _gnd(Vector2i(28, 9)), _gnd(Vector2i(0, 6)),
		_tool(&"pointer"),
		_value(Vector2i(10, 4), 1000.0), _value(Vector2i(8, 7), 470000.0),
		_value(Vector2i(6, 11), 1e-06), _value(Vector2i(18, 9), 1000.0),
		_test()])
	_assert_finished(r, "digital_7")


func test_play_analog_3() -> void:
	var r := _play("analog_3", [
		_place("pot", Vector2i(6, 2)), _tool(&"wire"),
		_wire([Vector2i(0, 2), Vector2i(6, 2)]),
		_gnd(Vector2i(10, 2)), _gnd(Vector2i(0, 6)),
		_wire([Vector2i(8, 4), Vector2i(8, 5), Vector2i(22, 5)]),
		_tool(&"pointer"), _until_pass(Vector2i(6, 2)),
		_test()])
	_assert_finished(r, "analog_3")


func test_play_analog_4() -> void:
	var r := _play("analog_4", [
		_place("zener", Vector2i(4, 6)), _place("resistor", Vector2i(4, 2)), _tool(&"wire"),
		_wire([Vector2i(0, 2), Vector2i(4, 2)]),
		_wire([Vector2i(8, 6), Vector2i(8, 2)]),
		_wire([Vector2i(8, 2), Vector2i(22, 2), Vector2i(22, 5)]),
		_gnd(Vector2i(4, 6)), _gnd(Vector2i(0, 6)),
		_tool(&"pointer"), _value(Vector2i(4, 2), 470.0), _value(Vector2i(4, 6), 4.7),
		_test()])
	_assert_finished(r, "analog_4")


func test_play_analog_5() -> void:
	# NPN at (14, 8): B (14,10), C (16,8), E (16,12).
	var r := _play("analog_5", [
		_place("npn", Vector2i(14, 8)), _place("resistor", Vector2i(4, 2)), _tool(&"wire"),
		_wire([Vector2i(0, 2), Vector2i(4, 2)]),
		_wire([Vector2i(8, 2), Vector2i(12, 2)]),
		_wire([Vector2i(16, 2), Vector2i(16, 8)]),
		_wire([Vector2i(4, 12), Vector2i(10, 12), Vector2i(10, 10), Vector2i(14, 10)]),
		_gnd(Vector2i(16, 12)), _gnd(Vector2i(0, 6)),
		_tool(&"pointer"), _value(Vector2i(4, 2), 470.0),
		_test()])
	_assert_finished(r, "analog_5")


func test_play_analog_6() -> void:
	# Op-amp at (14, 10): + (14,10), - (14,12), OUT (18,11). Divider R1 (4,2)-(8,2), R2 (8,2)-(12,2).
	var r := _play("analog_6", [
		_place("opamp", Vector2i(14, 10)), _place("resistor", Vector2i(4, 2)), _place("resistor", Vector2i(8, 2)),
		_tool(&"wire"),
		_wire([Vector2i(0, 2), Vector2i(4, 2)]),
		_gnd(Vector2i(12, 2)), _gnd(Vector2i(0, 6)),
		_wire([Vector2i(4, 12), Vector2i(4, 10), Vector2i(14, 10)]),
		_wire([Vector2i(8, 2), Vector2i(8, 14), Vector2i(14, 14), Vector2i(14, 12)]),
		_wire([Vector2i(18, 11), Vector2i(22, 11), Vector2i(22, 5)]),
		_tool(&"pointer"), _value(Vector2i(4, 2), 1000.0), _value(Vector2i(8, 2), 1000.0),
		_test()])
	_assert_finished(r, "analog_6")


func test_play_analog_7() -> void:
	var r := _play("analog_7", [
		_place("capacitor", Vector2i(8, 2)), _place("resistor", Vector2i(4, 2)), _tool(&"wire"),
		_wire([Vector2i(0, 2), Vector2i(4, 2)]),
		_gnd(Vector2i(12, 2)), _gnd(Vector2i(0, 6)),
		_wire([Vector2i(8, 2), Vector2i(8, 5), Vector2i(22, 5)]),
		_tool(&"pointer"), _value(Vector2i(4, 2), 1000000.0), _value(Vector2i(8, 2), 2.2e-06),
		_test()])
	_assert_finished(r, "analog_7")


func test_play_analog_8() -> void:
	# R (4,2)-(8,2), coil (8,2)-(12,2), diode A (12,5) K (16,5), NPN at (14,8): B (14,10) C (16,8) E (16,12).
	var r := _play("analog_8", [
		_place("inductor", Vector2i(8, 2)), _place("npn", Vector2i(14, 8)), _place("diode", Vector2i(12, 5)),
		_place("resistor", Vector2i(4, 2)), _tool(&"wire"),
		_wire([Vector2i(0, 2), Vector2i(4, 2)]),
		_wire([Vector2i(12, 5), Vector2i(12, 2)]),
		_wire([Vector2i(16, 5), Vector2i(16, 0), Vector2i(8, 0), Vector2i(8, 2)]),
		_wire([Vector2i(16, 8), Vector2i(12, 8), Vector2i(12, 5)]),
		_wire([Vector2i(4, 12), Vector2i(10, 12), Vector2i(10, 10), Vector2i(14, 10)]),
		_gnd(Vector2i(16, 12)), _gnd(Vector2i(0, 6)),
		_tool(&"pointer"), _value(Vector2i(4, 2), 470.0), _value(Vector2i(8, 2), 0.1),
		_test()])
	_assert_finished(r, "analog_8")


func test_play_analog_9() -> void:
	# Transformer at (6, 2): P1 (6,3) P2 (6,5) S1 (10,3) S2 (10,5); diode (10,3)-(14,3);
	# capacitors (14,3)-(18,3) and (14,7)-(18,7); LOAD (12,12)-(16,12).
	var r := _play("analog_9", [
		_place("transformer", Vector2i(6, 2)), _place("diode", Vector2i(10, 3)),
		_place("capacitor", Vector2i(14, 3)), _place("capacitor", Vector2i(14, 7)), _tool(&"wire"),
		_wire([Vector2i(0, 2), Vector2i(3, 2), Vector2i(3, 3), Vector2i(6, 3)]),
		_gnd(Vector2i(0, 6)), _gnd(Vector2i(6, 5)), _gnd(Vector2i(10, 5)),
		_gnd(Vector2i(18, 3)), _gnd(Vector2i(18, 7)), _gnd(Vector2i(16, 12)),
		_wire([Vector2i(14, 3), Vector2i(14, 7)]),
		_wire([Vector2i(14, 7), Vector2i(14, 10), Vector2i(12, 10), Vector2i(12, 12)]),
		_wire([Vector2i(14, 3), Vector2i(14, 0), Vector2i(22, 0), Vector2i(22, 5)]),
		_tool(&"pointer"), _value(Vector2i(6, 2), 12.0),
		_value(Vector2i(14, 3), 0.001), _value(Vector2i(14, 7), 0.001),
		_test()])
	_assert_finished(r, "analog_9")


## Steps the value part at `at` until the live spec passes (a pot's wiper).
static func _until_pass(at: Vector2i) -> Callable:
	return func(s: JobSession, _ui: Dictionary) -> void:
		var part := _part_at(s, at)
		for i in part.def.values.size():
			if SpecChecker.check_job(s.job, s.editor.netlist).passed:
				return
			s.editor.cycle_value(part)


## The (non-label) part placed at `at`: part_at would also find a neighbour or a
## ground symbol sharing a pin there.
static func _part_at(s: JobSession, at: Vector2i) -> PlacedPart:
	for p: PlacedPart in s.editor.schematic.parts:
		if p.pos == at and not p.def.is_label():
			return p
	return null


# --- Lessons for the parts added after the mode split -------------------------------

## Opens the chip's code, types `sketch`, closes it.
static func _code(sketch: String) -> Array[Callable]:
	var open := func(_s: JobSession, ui: Dictionary) -> void:
		ui["code_open"] = true
	var write := func(s: JobSession, ui: Dictionary) -> void:
		ui["code_open"] = false
		for p: PlacedPart in s.editor.schematic.parts:
			if p.def.id == "mcu":
				s.editor.set_code(p, sketch)
	return [open, write]


func test_play_analog_10() -> void:
	# PNP at (14, 2): B (14,4), C (16,6), E (16,2). LED resistor (16,8)-(20,8).
	var r := _play("analog_10", [
		_place("pnp", Vector2i(14, 2)), _place("resistor", Vector2i(16, 8)), _tool(&"wire"),
		_wire([Vector2i(0, 2), Vector2i(16, 2)]),
		_wire([Vector2i(16, 6), Vector2i(16, 8)]),
		_wire([Vector2i(4, 12), Vector2i(10, 12), Vector2i(10, 4), Vector2i(14, 4)]),
		_gnd(Vector2i(24, 8)), _gnd(Vector2i(0, 6)),
		_tool(&"pointer"), _value(Vector2i(16, 8), 470.0),
		_test()])
	_assert_finished(r, "analog_10")


func test_play_analog_11() -> void:
	# MOSFET at (14, 6): G (14,8), D (16,6), S (16,10). Motor (12,2)-(16,2).
	var r := _play("analog_11", [
		_place("mosfet", Vector2i(14, 6)), _tool(&"wire"),
		_wire([Vector2i(0, 2), Vector2i(12, 2)]),
		_wire([Vector2i(16, 2), Vector2i(16, 6)]),
		_wire([Vector2i(4, 12), Vector2i(10, 12), Vector2i(10, 8), Vector2i(14, 8)]),
		_gnd(Vector2i(16, 10)), _gnd(Vector2i(0, 6)),
		_test()])
	_assert_finished(r, "analog_11")


func test_play_analog_12() -> void:
	# LED resistor (4,2)-(8,2); NPN at (14, 8): B (14,10) C (16,8) E (16,12);
	# base resistor (8,10)-(12,10); LDR (12,14)-(16,14).
	var r := _play("analog_12", [
		_place("ldr", Vector2i(12, 14)), _place("npn", Vector2i(14, 8)),
		_place("resistor", Vector2i(4, 2)), _place("resistor", Vector2i(8, 10)), _tool(&"wire"),
		_wire([Vector2i(0, 2), Vector2i(4, 2)]),
		_wire([Vector2i(8, 2), Vector2i(12, 2)]),
		_wire([Vector2i(16, 2), Vector2i(16, 8)]),
		_wire([Vector2i(2, 2), Vector2i(2, 10), Vector2i(8, 10)]),
		_wire([Vector2i(12, 10), Vector2i(14, 10)]),
		_wire([Vector2i(12, 10), Vector2i(12, 14)]),
		_gnd(Vector2i(16, 14)), _gnd(Vector2i(16, 12)), _gnd(Vector2i(0, 6)),
		_tool(&"pointer"), _value(Vector2i(4, 2), 470.0), _value(Vector2i(8, 10), 47000.0),
		_test()])
	_assert_finished(r, "analog_12")


func test_play_analog_13() -> void:
	# NPN at (14, 8): B (14,10) C (16,8) E (16,12). Relay at (18, 2): A1 (18,3) A2 (18,5)
	# COM (22,3) NO (22,5). MAINS L (28,4) N (28,8); motor (20,14)-(24,14).
	var r := _play("analog_13", [
		_place("relay", Vector2i(18, 2)), _place("npn", Vector2i(14, 8)), _tool(&"wire"),
		_wire([Vector2i(0, 2), Vector2i(14, 2), Vector2i(14, 3), Vector2i(18, 3)]),
		_wire([Vector2i(18, 5), Vector2i(16, 5), Vector2i(16, 8)]),
		_wire([Vector2i(4, 12), Vector2i(10, 12), Vector2i(10, 10), Vector2i(14, 10)]),
		_gnd(Vector2i(16, 12)), _gnd(Vector2i(0, 6)),
		_wire([Vector2i(22, 3), Vector2i(28, 3), Vector2i(28, 4)]),
		_wire([Vector2i(22, 5), Vector2i(22, 10), Vector2i(20, 10), Vector2i(20, 14)]),
		_wire([Vector2i(24, 14), Vector2i(30, 14), Vector2i(30, 8), Vector2i(28, 8)]),
		_test()])
	_assert_finished(r, "analog_13")


func test_play_digital_8() -> void:
	# SR latch at (6, 0): S (6,1) R (6,3) Q (10,1) /Q (10,3).
	var r := _play("digital_8", [
		_place("srlatch", Vector2i(6, 0)), _tool(&"wire"),
		_wire([Vector2i(0, 1), Vector2i(6, 1)]),
		_wire([Vector2i(0, 3), Vector2i(6, 3)]),
		_wire([Vector2i(10, 1), Vector2i(16, 1)]),
		_test()])
	_assert_finished(r, "digital_8")


func test_play_digital_9() -> void:
	# Mux at (6, 0): D0 (6,1) D1 (6,3) S (8,4) Y (10,2).
	var r := _play("digital_9", [
		_place("mux", Vector2i(6, 0)), _tool(&"wire"),
		_wire([Vector2i(0, 1), Vector2i(6, 1)]),
		_wire([Vector2i(0, 3), Vector2i(6, 3)]),
		_wire([Vector2i(0, 6), Vector2i(8, 6), Vector2i(8, 4)]),
		_wire([Vector2i(10, 2), Vector2i(16, 2)]),
		_test()])
	_assert_finished(r, "digital_9")


func test_play_digital_10() -> void:
	# Shift register at (6, 0): D (6,1) CLK (6,3) Q0 (10,1) Q1 (10,3) Q2 (10,5) Q3 (10,7).
	var r := _play("digital_10", [
		_place("shiftreg", Vector2i(6, 0)), _tool(&"wire"),
		_wire([Vector2i(0, 1), Vector2i(6, 1)]),
		_wire([Vector2i(0, 3), Vector2i(6, 3)]),
		_wire([Vector2i(10, 5), Vector2i(16, 5)]),
		_test()])
	_assert_finished(r, "digital_10")


func test_play_hybrid_2() -> void:
	# OR at (8, 10): out (12,11); base resistor (12,11)-(16,11); NPN at (16, 9): B (16,11)
	# C (18,9) E (18,13); LOAD (14,2)-(18,2).
	var r := _play("hybrid_2", [
		_place("or", Vector2i(8, 10)), _place("npn", Vector2i(16, 9)), _place("resistor", Vector2i(12, 11)),
		_tool(&"wire"),
		_wire([Vector2i(3, 10), Vector2i(8, 10)]),
		_wire([Vector2i(3, 16), Vector2i(6, 16), Vector2i(6, 12), Vector2i(8, 12)]),
		_wire([Vector2i(0, 2), Vector2i(14, 2)]),
		_wire([Vector2i(18, 2), Vector2i(18, 9)]),
		_gnd(Vector2i(18, 13)), _gnd(Vector2i(0, 6)),
		_tool(&"pointer"), _value(Vector2i(12, 11), 1000.0),
		_test()])
	_assert_finished(r, "hybrid_2")


func test_play_hybrid_3() -> void:
	# Divider R1 (4,2)-(8,2), R2 (8,2)-(12,2); op-amp at (14, 10): + (14,10) - (14,12)
	# OUT (18,11); AND at (20, 11): in (20,11) (20,13) out (24,12); LED resistor (24,12)-(28,12).
	var r := _play("hybrid_3", [
		_place("opamp", Vector2i(14, 10)), _place("resistor", Vector2i(4, 2)), _place("resistor", Vector2i(8, 2)),
		_place("and", Vector2i(20, 11)), _place("resistor", Vector2i(24, 12)), _tool(&"wire"),
		_wire([Vector2i(0, 2), Vector2i(4, 2)]),
		_gnd(Vector2i(12, 2)), _gnd(Vector2i(0, 6)),
		_wire([Vector2i(4, 12), Vector2i(4, 10), Vector2i(14, 10)]),
		_wire([Vector2i(8, 2), Vector2i(8, 14), Vector2i(14, 14), Vector2i(14, 12)]),
		_wire([Vector2i(18, 11), Vector2i(20, 11)]),
		_wire([Vector2i(3, 18), Vector2i(18, 18), Vector2i(18, 13), Vector2i(20, 13)]),
		_wire([Vector2i(28, 12), Vector2i(30, 12)]),
		_gnd(Vector2i(34, 12)),
		_tool(&"pointer"), _value(Vector2i(4, 2), 1000.0), _value(Vector2i(8, 2), 1000.0),
		_value(Vector2i(24, 12), 470.0),
		_test()])
	_assert_finished(r, "hybrid_3")


## Embedded lessons: chip at (12, 6), P0 (12,7) P1 (12,9) P3 (16,7); LED (24,4)-(28,4).
func _play_embedded(id: String, sketch: String, inputs: Array[Callable]) -> void:
	var actions: Array[Callable] = _code(sketch)
	actions.append_array([_place("resistor", Vector2i(18, 7)), _tool(&"wire")])
	actions.append_array(inputs)
	actions.append_array([
		_wire([Vector2i(16, 7), Vector2i(18, 7)]),
		_wire([Vector2i(22, 7), Vector2i(22, 4), Vector2i(24, 4)]),
		_gnd(Vector2i(28, 4)), _gnd(Vector2i(0, 6)),
		_tool(&"pointer"), _value(Vector2i(18, 7), 220.0),
		_test()])
	_assert_finished(_play(id, actions), id)


func test_play_embedded_2() -> void:
	_play_embedded("embedded_2", "void loop() {\n\tdigitalWrite(3, digitalRead(0) || digitalRead(1));\n}\n", [
		_wire([Vector2i(6, 7), Vector2i(12, 7)]),
		_wire([Vector2i(6, 11), Vector2i(10, 11), Vector2i(10, 9), Vector2i(12, 9)])])


func test_play_embedded_3() -> void:
	_play_embedded("embedded_3", "void loop() {\n\tdigitalWrite(3, analogRead(1) > 767);\n}\n", [
		_wire([Vector2i(6, 9), Vector2i(12, 9)])])


func test_play_embedded_4() -> void:
	_play_embedded("embedded_4", "void loop() {\n\tanalogWrite(3, 64 + digitalRead(0) * 191);\n}\n", [
		_wire([Vector2i(6, 7), Vector2i(12, 7)])])


## The analogRead lesson's point: digitalRead can't tell its two levels apart.
func test_analog_read_lesson_needs_analog_read() -> void:
	var l := _lesson("embedded_3")
	var run := RunState.new(balance)
	run.start_lesson(l)
	var s := run.session
	for p: PlacedPart in s.editor.schematic.parts:
		if p.def.id == "mcu":
			s.editor.set_code(p, "void loop() {\n\tdigitalWrite(3, digitalRead(1));\n}\n")
	s.editor.place_part(PartLibrary.get_def("resistor"), Vector2i(18, 7))
	for pts: Array in [[Vector2i(6, 9), Vector2i(12, 9)], [Vector2i(16, 7), Vector2i(18, 7)],
			[Vector2i(22, 7), Vector2i(22, 4), Vector2i(24, 4)]]:
		s.editor.add_wire(pts)
	s.editor.place_part(PartLibrary.get_def("ground"), Vector2i(28, 4))
	assert_false(SpecChecker.check_job(s.job, s.editor.netlist).passed)
