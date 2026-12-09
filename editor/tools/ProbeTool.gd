class_name ProbeTool
extends EditorTool
## Probe (P), analog jobs: hover a wire or pin to read its voltage, a part to read the
## current through it. The reading itself is drawn by the canvas from the latest
## analog solve; this tool only says what is under the cursor.


func get_tool_name() -> StringName:
	return &"probe"


## {"probe": {"point": Vector2i, "net": int, "part": PlacedPart or null}}
func preview() -> Dictionary:
	var sch := editor.schematic
	var nl := editor.netlist
	var net := -1
	var part: PlacedPart = null
	if nl != null:
		net = nl.net_of_point(hover)
		if net < 0:
			var wire := sch.wire_at(hover)
			if wire != null and not wire.points.is_empty():
				net = nl.net_of_point(wire.points[0])
	if net < 0:
		part = sch.part_at(hover)
	return {"probe": {"point": hover, "net": net, "part": part}, "target": net >= 0}