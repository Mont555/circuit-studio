class_name ConsumableDef
extends Resource
## A one-use item held in a consumable slot and used from the workbench.
## The effect is a rule of the run (see RunState.use_consumable), named by `effect`.

@export var id: String = ""
@export var display_name: String = ""
@export var price: int = 2
@export_multiline var description: String = ""
## "rewire": the next test doesn't use up a try.
## "coupon" (Lab Coupon): every `part_id` part gives +`amount` chips for the rest of the run.
@export_enum("rewire", "coupon") var effect: String = "rewire"
## Coupon: extra chips per enhanced part.
@export var amount: int = 0
## Coupon: the enhanced part type, rolled when the shop stocks it (empty in the .tres).
@export var part_id: String = ""