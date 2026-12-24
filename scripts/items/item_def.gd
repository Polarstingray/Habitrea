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

const STAT_NAMES := {
	&"max_hp": "Max HP", &"max_stamina": "Max stamina", &"strength_bonus": "Strength bonus",
	&"equip_load": "Equip load", &"parry_frames": "Parry window", &"stamina_regen": "Stamina regen",
	&"stamina_delay": "Stamina regen delay", &"weapon_power": "Weapon damage",
}

## One line per change in `mods`, a list of Stats modifiers:
## {"stat": &"max_hp" (an attribute or a Stats.DERIVED key), "add": 0.0, "mult": 1.1}
static func modifier_lines(mods: Array[Dictionary]) -> PackedStringArray:
	var lines := PackedStringArray()
	for m in mods:
		var stat: StringName = m.stat
		var stat_name: String = STAT_NAMES.get(stat, Stats.ATTRIBUTES.get(stat, String(stat)))
		var add: float = m.get("add", 0.0)
		var mult: float = m.get("mult", 1.0)
		if not is_zero_approx(add):
			var num := str(roundi(add)) if is_equal_approx(add, roundf(add)) else String.num(add, 2)
			lines.append("%s %s%s" % [stat_name, "+" if add > 0.0 else "", num])
		if not is_equal_approx(mult, 1.0):
			lines.append("%s %+d%%" % [stat_name, roundi((mult - 1.0) * 100.0)])
	return lines

## Stat block for the inventory's detail panel, one entry per line.
func stat_lines() -> PackedStringArray:
	return PackedStringArray()
