class_name EditorTool
extends RefCounted
## Base class for workbench tools (GDD "Tools"). Tools get grid points, not pixels,
## so they can be driven headless from tests. The canvas reads preview() to draw.

## Ask the workbench to switch tool (e.g. the stamp disarming back to the pointer).
signal tool_requested(tool_name: StringName)

var editor: SchematicEditor
## Grid point under the cursor.
var hover: Vector2i = Vector2i.ZERO


func _init(p_editor: SchematicEditor = null) -> void:
	editor = p_editor


func get_tool_name() -> StringName:
	return &""


func activate() -> void:
	pass


func deactivate() -> void:
	pass


func press(_p: Vector2i, _button: int, _shift: bool = false) -> void:
	pass


func motion(p: Vector2i) -> void:
	hover = p


func release(_p: Vector2i, _button: int) -> void:
	pass


## Returns true if the key was used.
func key(_keycode: int) -> bool:
	return false


## What the canvas should draw for this tool. Keys depend on the tool.
func preview() -> Dictionary:
	return {}
