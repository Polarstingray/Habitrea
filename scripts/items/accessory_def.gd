extends "res://scripts/items/item_def.gd"
## A necklace (rings later). `modifiers` go on the Stats modifier stack while
## it's equipped: Inventory adds and removes them. Weighs nothing.

## See item_def.gd modifier_lines() for the format.
@export var modifiers: Array[Dictionary] = []

func _init() -> void:
	category = Category.ACCESSORY

func stat_lines() -> PackedStringArray:
	return modifier_lines(modifiers)
