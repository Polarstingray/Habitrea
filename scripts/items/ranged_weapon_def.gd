extends "res://scripts/items/weapon_def.gd"
## A weapon that shoots (Crossbow, Hunting Bow). Ammo is unlimited.
## Light: `light_startup` ticks of aiming, then one shot at light_damage.
## Heavy: hold to charge. Damage and speed grow from the light shot's to the
## heavy's over `heavy_startup` ticks; releasing fires (never sooner than
## light_startup), and so does holding `hold_frames` past full charge.
## The reach, arc and step fields are unused, except by the debug smite.

@export var projectile_scene: PackedScene  ## scripts/combat/player_projectile.gd
@export var light_speed: float = 400.0     ## px/s
@export var heavy_speed: float = 520.0
## Drunk Goblins lose interest past 240 px: a longer range would let the
## player snipe them without waking them.
@export var projectile_range: float = 240.0
@export var hold_frames: int = 90
## Ticks to reload after every shot, 0 = none (bows). It starts by itself. A
## roll, a hit, an item or a weapon switch interrupts it, and it starts over.
@export var reload_frames: int = 0
@export var reload_move_mult: float = 0.4

func _init() -> void:
	super()
	can_block = false
	combo_hits = 1
	can_charge_heavy = false  # shots charge their own way

func is_ranged() -> bool:
	return true

func stat_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	lines.append("Light   %s dmg   %s stam   %.2fs" % [_n(Stats.weapon_damage(self, false)), _n(light_cost), (light_startup + light_active + light_recovery) / 60.0])
	lines.append("Heavy   %s dmg   %s stam   hold %.2fs" % [_n(Stats.weapon_damage(self, true)), _n(heavy_cost), heavy_startup / 60.0])
	if reload_frames > 0:
		lines.append("Reload  %.2fs" % (reload_frames / 60.0))
	lines.append("Range   %d px" % roundi(projectile_range))
	lines.append_array(_shared_lines())
	return lines
