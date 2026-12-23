extends "res://scripts/items/item_def.gd"
## A necklace (rings later). `modifiers` go on the Stats modifier stack while
## it's equipped: Inventory adds and removes them. Weighs nothing.

const STAT_NAMES := {
	&"max_hp": "Max HP", &"max_stamina": "Max stamina", &"strength_bonus": "Strength bonus",
	&"equip_load": "Equip load", &"parry_frames": "Parry window",
}

## {"stat": &"max_hp" (an attribute or a Stats.DERIVED key), "add": 0.0, "mult": 1.1}
@export var modifiers: Array[Dictionary] = []

func _init() -> void:
	category = Category.ACCESSORY

func stat_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	for m in modifiers:
		var stat: StringName = m.stat
		var stat_name: String = STAT_NAMES.get(stat, Stats.ATTRIBUTES.get(stat, String(stat)))
		var add: float = m.get("add", 0.0)
		var mult: float = m.get("mult", 1.0)
		if not is_zero_approx(add):
			lines.append("%s %s%s" % [stat_name, "+" if add > 0.0 else "", String.num(add, 2)])
		if not is_equal_approx(mult, 1.0):
			lines.append("%s %+d%%" % [stat_name, roundi((mult - 1.0) * 100.0)])
	return lines
