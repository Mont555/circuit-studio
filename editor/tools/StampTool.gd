class_name StampTool
extends EditorTool
## Stamp (S): places copies of the part picked in the drawer until right-click/Esc.

var def: PartDef
var rotation: int = 0
var mirrored: bool = false


func get_tool_name() -> StringName:
	return &"stamp"


func set_part(p_def: PartDef) -> void:
	def = p_def
	rotation = 0
	mirrored = false


func press(p: Vector2i, button: int, _shift: bool = false) -> void:
	hover = p
	if button == MOUSE_BUTTON_LEFT and def != null:
		editor.place_part(def, p, rotation, mirrored)
	elif button == MOUSE_BUTTON_RIGHT:
		tool_requested.emit(&"pointer")


func key(keycode: int) -> bool:
	match keycode:
		KEY_R:
			rotation = posmod(rotation + 1, 4)
			return true
		KEY_F:
			# Same on-screen flip as SchematicEditor._apply_transform.
			mirrored = not mirrored
			rotation = posmod(-rotation, 4)
			return true
		KEY_ESCAPE:
			tool_requested.emit(&"pointer")
			return true
	return false


## A ghost PlacedPart at the cursor (not in the schematic).
func preview() -> Dictionary:
	if def == null:
		return {}
	return {"ghost": PlacedPart.new(def, hover, rotation, mirrored)}
