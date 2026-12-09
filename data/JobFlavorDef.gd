class_name JobFlavorDef
extends Resource
## Story pieces for generated jobs (res://data/job_flavor.tres). Text only, no balance.

@export var clients: PackedStringArray = PackedStringArray()
@export var devices: PackedStringArray = PackedStringArray()
## Client text templates with {client} and {device}.
@export var templates: PackedStringArray = PackedStringArray()
## Analog jobs (voltages and LEDs).
@export var analog_templates: PackedStringArray = PackedStringArray()
## Timing jobs (blinking and delays).
@export var timing_templates: PackedStringArray = PackedStringArray()
## Appended to boss jobs.
@export var boss_line: String = ""