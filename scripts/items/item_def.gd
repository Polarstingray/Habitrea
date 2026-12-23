extends Resource
## One kind of item (design doc §8). Each definition is a .tres in
## data/items/ and is registered in the `Items` autoload. Weapons, armor,
## accessories and consumables extend this (weapon_def.gd, armor_def.gd...).
## Not a class_name on purpose: headless tests can't see new class names
## until the editor refreshes its cache. Load it with preload instead.

enum Category { WEAPON, ARMOR, ACCESSORY, CONSUMABLE, KEY }
const CATEGORY_NAMES := ["Weapon", "Armor", "Accessory", "Consumable", "Key Item"]

@export var id: StringName
@export var display_name: String = ""
@export var category: Category = Category.CONSUMABLE
@export_multiline var description: String = ""  ## flavor text in the inventory
@export var icon_color: Color = Color.WHITE
## Placeholder art until real icons exist: one polygon about ±10 px around
## the origin. Drawn in the inventory, the HUD and on world pickups.
@export var icon_points: PackedVector2Array = PackedVector2Array([Vector2(-6, -6), Vector2(6, -6), Vector2(6, 6), Vector2(-6, 6)])
@export var discardable: bool = true
@export var hidden: bool = false  ## never listed (fists: what an empty weapon slot swings)

func category_name() -> String:
	return CATEGORY_NAMES[category]

## Stat block for the inventory's detail panel, one entry per line.
func stat_lines() -> PackedStringArray:
	return PackedStringArray()
