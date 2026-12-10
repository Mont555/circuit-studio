class_name PartDef
extends Resource
## Static definition of one part type. One .tres per part lives in res://data/parts/.

@export var id: String = ""
@export var display_name: String = ""
## Name on buttons, the board and messages (empty = the id in capitals).
@export var short_name: String = ""
## "logic" (gates), "analog", "timing" (logic chips: 555, D flip-flop, counter, SR
## latch, multiplexer, shift register; Digital shows them), "io" (job terminals and
## the client's devices: battery, motor...) or "label" (ground / power rails).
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
## Parts are owned as cards in the run's deck (PartDeck); `price` is the shop price of one card.
@export var price: int = 0
## Values the player can own for value parts (ohms, farads, henries). Empty for other parts.
@export var values: PackedFloat64Array = PackedFloat64Array()
## Analog model (AnalogSolver): diodes and LEDs conduct once forward_voltage is
## reached, through series_resistance; past max_current they burn out (0 = never).
## NPN transistors: the base-emitter junction is such a diode; the collector current
## is `gain` x base current until the transistor saturates at `saturation_voltage`;
## max_current limits the collector. Op-amps: `gain` is the open-loop gain and
## max_current the most its output can drive.
## Signal sources: series_resistance is the internal resistance.
## Zener diodes: forward like a diode; reverse, they conduct once the breakdown
## voltage (the part's value, from `values`) is reached, through series_resistance.
## Potentiometers: series_resistance is the whole track; the value is the wiper
## position (0..1 from pin A to pin B).
## Capacitors: the value is the capacitance in farads. 555 timers: max_current is
## the most OUT can source or sink (the model's internals are AnalogSolver constants).
## D flip-flops and counters: max_current is the most any output can source or sink.
## Inductors: the value is the inductance in henries; series_resistance is the
## winding, max_current what the winding takes.
## PNP transistors: as the NPN, every polarity turned round (current flows E -> C).
## N-MOSFETs: on while gate-source passes forward_voltage (the threshold), then
## drain-source is series_resistance; the gate draws nothing.
## Motors: a resistive load of the part's value (ohms).
@export var forward_voltage: float = 0.0
@export var series_resistance: float = 0.0
@export var max_current: float = 0.0
@export var gain: float = 0.0
@export var saturation_voltage: float = 0.0
## NPN transistors: the most collector-emitter voltage they survive (0 = no limit). A
## coil switched off with no flyback path spikes far past it (TransientSolver).
@export var max_voltage: float = 0.0
## Transformers: the primary's rated RMS volts (the value is the secondary's RMS volts
## at it, so the turns ratio is value / primary_voltage).
@export var primary_voltage: float = 0.0
## Mains: the frequency (Hz) of its sine; the value is its RMS volts.
@export var frequency: float = 0.0
## Light and heat sensors (LDR, thermistor): series_resistance is the resistance in
## the dark / cold, low_resistance in full light / heat; in between it slides
## geometrically with the amount of light or heat (0..1, AnalogSolver.sensor_ohms).
@export var low_resistance: float = 0.0
## Relays: the coil current (amps) that pulls the contact closed. The coil is
## series_resistance; max_current is what the contact carries before it welds (burns).
@export var pull_in_current: float = 0.0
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


## "RESISTOR", "555": the part's name on buttons and in messages.
func get_short_name() -> String:
	return short_name if short_name != "" else id.to_upper()
