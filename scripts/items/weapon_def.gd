extends "res://scripts/items/item_def.gd"
## A weapon and its moveset. Frame data is in physics ticks (60/sec),
## placeholders to tune by playtest. Light: fast punish, low commitment.
## Heavy: slow, telegraphed, big hit. Reach = slash radius minus 10 px; the
## hitbox is the drawn arc (playtest 2).

@export_group("Light attack")
@export var light_cost: float = 3.0
@export var light_damage: float = 3.0
@export var light_startup: int = 6
@export var light_active: int = 4
@export var light_recovery: int = 14
@export var light_reach: float = 24.0
@export var light_arc_deg: float = 55.0  ## half-angle of the slash
@export_group("Heavy attack")
@export var heavy_cost: float = 5.0
@export var heavy_damage: float = 6.0
@export var heavy_startup: int = 24      ## the player's own tell (swells up)
@export var heavy_active: int = 6
@export var heavy_recovery: int = 26
@export var heavy_reach: float = 28.0
@export var heavy_size: float = 1.4      ## arc radius scale (outer edge = reach + 10 * size)
@export var heavy_arc_deg: float = 75.0
@export var heavy_step: float = 90.0     ## px/sec forward drift during active frames
@export_group("")
## False for bows: no guard (and no parry) while it's the weapon in hand.
@export var can_block: bool = true
## How much of the Strength bonus this weapon gets: damage = base * (1 + str_scaling * bonus).
@export var str_scaling: float = 0.5
## Counts toward the equip load in either weapon slot, in hand or not.
@export var weight: float = 3.0

func _init() -> void:
	category = Category.WEAPON

## Damage is shown after Strength scaling.
func stat_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	lines.append("Light   %s dmg   %s stam   %.2fs" % [_n(Stats.weapon_damage(self, false)), _n(light_cost), (light_startup + light_active + light_recovery) / 60.0])
	lines.append("Heavy   %s dmg   %s stam   %.2fs" % [_n(Stats.weapon_damage(self, true)), _n(heavy_cost), (heavy_startup + heavy_active + heavy_recovery) / 60.0])
	lines.append("Reach   %d / %d px" % [roundi(light_reach + 10.0), roundi(heavy_reach + 10.0 * heavy_size)])
	lines.append("Strength scaling %d%%" % roundi(str_scaling * 100.0))
	lines.append("Weight %s" % _n(weight))
	if not can_block:
		lines.append("Can't block")
	return lines

static func _n(v: float) -> String:
	return str(int(v)) if is_equal_approx(v, roundf(v)) else "%.1f" % v
