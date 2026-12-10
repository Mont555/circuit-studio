class_name Tutorial
extends RefCounted
## Headless lesson runner: walks a LessonDef's steps, moving on whenever the current
## step's goal is met (see LessonDef for the goal kinds). The Workbench calls
## update() after every edit, tool change, TEST and NEXT press, with the UI state
## it owns: {"tool": StringName, "code_open": bool, "next": bool, optional
## "spec_passed": bool (its live spec check, so the "spec" goal needn't run it again)}.

var lesson: LessonDef
var step: int = 0


func _init(p_lesson: LessonDef) -> void:
	lesson = p_lesson


func current() -> Dictionary:
	return lesson.steps[step] if step < lesson.steps.size() else {}


func is_done() -> bool:
	return step >= lesson.steps.size()


## Advances past every step whose goal is met now. True if the step changed.
## "next" counts for one step only: a NEXT press never skips two.
func update(session: JobSession, ui: Dictionary) -> bool:
	var moved := false
	var next_pressed: bool = ui.get("next", false)
	while not is_done():
		var goal: Dictionary = current().get("goal", {"kind": "next"})
		var used_next := str(goal.get("kind", "next")) == "next"
		var state := ui.duplicate()
		state["next"] = next_pressed
		if not goal_met(goal, session, state):
			break
		if used_next:
			next_pressed = false
		step += 1
		moved = true
	return moved


static func goal_met(goal: Dictionary, session: JobSession, ui: Dictionary) -> bool:
	var editor := session.editor
	match str(goal.get("kind", "next")):
		"next":
			return ui.get("next", false)
		"tool":
			return str(ui.get("tool", "")) == str(goal["tool"])
		"place":
			var n := 0
			for p: PlacedPart in editor.schematic.parts:
				if not p.fixed and p.def.id == str(goal["part"]):
					n += 1
			return n >= int(goal.get("count", 1))
		"connect":
			return _connected(editor, goal["a"], goal["b"])
		"value":
			for p: PlacedPart in editor.schematic.parts:
				if not p.fixed and p.def.id == str(goal["part"]) \
						and p.value >= float(goal["min"]) - 1e-9 and p.value <= float(goal["max"]) + 1e-9:
					return true
			return false
		"wired":
			return (editor.loose_pins()["fixed"] as Array).is_empty()
		"spec":
			# The Workbench passes its live check in, so a timed job isn't run twice.
			if ui.has("spec_passed"):
				return bool(ui["spec_passed"])
			return session.job != null and editor.netlist != null \
				and SpecChecker.check_job(session.job, editor.netlist).passed
		"code_open":
			return ui.get("code_open", false)
		"code":
			if session.job == null or session.code_problem() != "" or ui.get("code_open", false):
				return false
			# Optional words the sketch must use (the starter sketch builds but does nothing).
			for part: PlacedPart in editor.schematic.parts:
				if part.def.sim_type == "mcu":
					var all := true
					for word: String in goal.get("contains", []):
						all = all and part.code.contains(word)
					if all:
						return true
			return false
		"test":
			return session.tests_spent > 0 or session.is_over()
		"pass":
			return session.state == JobSession.State.COMPLETE
	return false


## True if some part matching end `a` and some matching `b` share a net at the pins.
static func _connected(editor: SchematicEditor, a: Dictionary, b: Dictionary) -> bool:
	var nl := editor.netlist if editor.netlist != null else Netlist.build(editor.schematic)
	for pa: PlacedPart in _matching(editor, a):
		var na := nl.net_of_pin(pa.id, int(a.get("pin", 0)))
		if na < 0:
			continue
		for pb: PlacedPart in _matching(editor, b):
			if pb != pa and nl.net_of_pin(pb.id, int(b.get("pin", 0))) == na:
				return true
	return false


static func _matching(editor: SchematicEditor, end: Dictionary) -> Array[PlacedPart]:
	var out: Array[PlacedPart] = []
	for p: PlacedPart in editor.schematic.parts:
		if p.def.id == str(end["part"]) and (not end.has("label") or p.label == str(end["label"])):
			out.append(p)
	return out
