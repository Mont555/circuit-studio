class_name JobFlavorDef
extends Resource
## Story pieces for generated jobs (res://data/job_flavor.tres). Text only, no balance.

@export var clients: PackedStringArray = PackedStringArray()
## Fallback devices, for a family with no entry in `families`.
@export var devices: PackedStringArray = PackedStringArray()
## Fallback client text templates with {client} and {device} (truth tables).
@export var templates: PackedStringArray = PackedStringArray()
## Fallback for analog jobs (voltages and LEDs).
@export var analog_templates: PackedStringArray = PackedStringArray()
## Fallback for timed jobs.
@export var timing_templates: PackedStringArray = PackedStringArray()
## Per job family, so the story matches what the job asks for (a power supply is no
## "heartbeat", a blinker no heater): key = family ids, comma-separated when they
## share text ("led,two_leds"); value = {"devices": PackedStringArray,
## "templates": PackedStringArray}. Write templates so any client and device fits:
## singular devices, no "a {device}", no "at {client}" (people need "'s").
@export var families: Dictionary = {}
## Appended to boss jobs.
@export var boss_line: String = ""


## {"devices", "templates"} for `family`, or {} when it has no entry.
func for_family(family: String) -> Dictionary:
	for key: String in families:
		for f: String in key.split(","):
			if f.strip_edges() == family:
				return families[key]
	return {}
