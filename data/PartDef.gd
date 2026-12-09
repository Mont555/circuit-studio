class_name PartDef
extends Resource
## Static definition of one part type. One .tres per part lives in res://data/parts/.

@export var id: String = ""
@export var display_name: String = ""
## "logic", "analog", "timing", "io" (job terminals) or "label" (ground / power rails).
## Game modes show their own drawer categories (RunState.drawer_parts).
@export var category: String = "logic"
## Simulator behaviour: "input", "output", "ground", "rail", "and", "or", "not",
## "nand", "nor", "xor", "xnor", "buffer", "resistor", "led", ...
@export var sim_type: String = ""
## Pin positions relative to the part origin, in grid cells, before rotation/mirroring.
## Convention for gates: inputs first, the output is always the LAST pin.
@export var pin_offsets: Array[Vector2i] = []
@export var pin_names: PackedStringArray = PackedStringArray()
@export var chips: int = 0
@export var price: int = 0
## First tier this part appears in the drawer (GDD parts catalogue).
# TODO(design): GDD part packs / owned bins later; for now unlocked parts are unlimited.
@export var unlock_tier: int = 1
## Values the player can own for value parts (ohms, farads). Empty for other parts.
@export var values: PackedFloat64Array = PackedFloat64Array()
## Analog model (AnalogSolver): diodes and LEDs conduct once forward_voltage is
## reached, through series_resistance; past max_current they burn out (0 = never).
@export var forward_voltage: float = 0.0
@export var series_resistance: float = 0.0
@export var max_current: float = 0.0
## For global labels only: the net they join ("GND", "+5V").
@export var net_label: String = ""
@export var symbol_texture: Texture2D
## Body footprint in part-local grid units (before rotation/mirroring), used for
## clicking and drawing. A zero-size rect means "the bounding box of the pins".
@export var body: Rect2i = Rect2i()


## Ground and rail symbols: free, not counted as parts, join a named net.
func is_label() -> bool:
	return category == "label"


## Local body rect: `body` if set, else the pin bounding box grown so it is never flat.
func get_body() -> Rect2i:
	if body.size != Vector2i.ZERO:
		return body
	if pin_offsets.is_empty():
		return Rect2i(-1, -1, 2, 2)
	var r := Rect2i(pin_offsets[0], Vector2i.ZERO)
	for p: Vector2i in pin_offsets:
		r = r.expand(p)
	if r.size.x == 0:
		r = r.grow_individual(1, 0, 1, 0)
	if r.size.y == 0:
		r = r.grow_individual(0, 1, 0, 1)
	return r


func pin_count() -> int:
	return pin_offsets.size()
