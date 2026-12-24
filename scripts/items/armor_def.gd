extends "res://scripts/items/item_def.gd"
## A piece of armor (design doc §6, §8). Worn pieces' `defense` adds up, to
## at most Inventory.ABSORB_CAP, and cuts every hit that way, after block
## and parry. `weight` counts toward the equip load (Inventory.load_tier).
## `poise` (playtest 4, D1) adds up into the player's poise meter: hits take
## poise first and only stagger once it runs out (Inventory.poise()).

enum Slot { HEAD, CHEST, LEGS, FEET }
const SLOT_NAMES := ["Head", "Chest", "Legs", "Feet"]

@export var slot: Slot = Slot.HEAD
@export_range(0.0, 1.0) var defense: float = 0.05  ## share of damage absorbed: 0.05 = 5%
@export var weight: float = 2.0
@export var poise: float = 0.0

func _init() -> void:
	category = Category.ARMOR

func stat_lines() -> PackedStringArray:
	return PackedStringArray([
		"Slot   %s" % SLOT_NAMES[slot],
		"Absorbs %s%% of damage" % String.num(defense * 100.0, 1),
		"Poise  %s" % String.num(poise, 1),
		"Weight %s" % String.num(weight, 1),
	])
