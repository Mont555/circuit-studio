class_name GadgetDef
extends Resource
## A Gadget (the game's Jokers). Pairs data with a small effect script extending Gadget.

@export var id: String = ""
@export var display_name: String = ""
@export_enum("common", "uncommon", "rare") var rarity: String = "common"
@export var price: int = 4
@export_multiline var description: String = ""
## Script extending res://gadgets/Gadget.gd that implements the hooks.
@export var effect_script: GDScript
## Game modes whose shop stocks this Gadget ("logic", "analog"); empty = every mode.
@export var modes: PackedStringArray = PackedStringArray()
## Tunable numbers the effect script reads (keeps balance out of code).
@export var params: Dictionary = {}


func instantiate() -> Gadget:
	var gadget: Gadget = effect_script.new() if effect_script != null else Gadget.new()
	gadget.def = self
	return gadget
