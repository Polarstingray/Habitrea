extends "res://scripts/items/item_def.gd"
## A weapon and its moveset. Frame data is in physics ticks (60/sec),
## placeholders to tune by playtest. Light: fast punish, low commitment.
## Heavy: slow, telegraphed, big hit. Reach = slash radius minus 10 px; the
## hitbox is the drawn arc (playtest 2).

## SLASH: a wide arc. THRUST: a thin stab, `thrust_width` px across, straight
## along the aim (the arc angles are unused).
enum HitboxShape { SLASH, THRUST }
@export var hitbox_shape: HitboxShape = HitboxShape.SLASH
@export var thrust_width: float = 10.0
const DEFAULT_CRIT := 2.0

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
@export_group("Movement")
## Playtest 4, D3: share of walk speed kept while swinging (you slow down to
## swing, you don't stop in place). Shots stay rooted.
@export var attack_move: float = 0.3
## Step-in during the startup, px (the estoc's thrust carries the body into
## the stab). Stops at walls and at an enemy's body.
@export var light_lunge: float = 0.0
@export var heavy_lunge: float = 0.0
@export_group("Charged heavy")
## Playtest 4, E2: hold heavy past its wind-up to charge it, up to the
## player's heavy_charge_frames; damage and shove grow to these at full.
@export var can_charge_heavy: bool = true
@export var charge_damage_mult: float = 1.6
@export var charge_knockback_mult: float = 1.4
@export_group("Light combo")
## Playtest 4, E2 step 3: light presses from a light hit's first active frame
## on chain into the next hit, up to combo_hits (1 = no combo). A queued hit
## cuts combo_cancel ticks off the current recovery. Hits alternate their
## sweep direction; the last one of a chain of 3+ is the finisher.
@export var combo_hits: int = 3
@export var combo_cancel: int = 6
@export var finisher_damage_mult: float = 1.5
@export var finisher_knockback_mult: float = 1.6
@export var finisher_reach_bonus: float = 6.0   ## px added to light_reach
@export var finisher_arc_deg: float = 35.0      ## half-angle (slashes)
@export var finisher_startup_bonus: int = 5
@export var finisher_recovery_bonus: int = 8
@export var finisher_step: float = 60.0         ## px/sec forward drift during its active frames
@export var finisher_lunge_mult: float = 1.0    ## x light_lunge (the estoc's long thrust)
@export_group("Running and roll attacks")
## Playtest 4, E2: a light press while sprinting (or just after) is a running
## attack: along the run, sliding on the momentum, stronger and slower. A
## light press just after a roll is a quick roll attack with a step-in. Both
## count as hit 1 of the combo.
@export var run_damage_mult: float = 1.3
@export var run_knockback_mult: float = 1.5
@export var run_cost_mult: float = 1.5
@export var run_startup_bonus: int = 2
@export var run_recovery_bonus: int = 8
@export var run_slide: float = 150.0          ## px/sec forward at the start, fading out by the end of the active frames
@export var roll_damage_mult: float = 1.2
@export var roll_startup_cut: int = 2         ## ticks off light_startup (never under 2)
@export var roll_lunge: float = 10.0          ## px step-in during the startup, added to light_lunge
@export_group("Hit reaction")
## Playtest 4, E2: how hard a hit shoves the enemy back, px/s on a goblin
## (push_mass 1); orcs take a third, the seated king none. It decays over
## Enemy.KNOCK_TIME, so a goblin slides about speed * 0.075 px.
@export var light_knockback: float = 120.0
@export var heavy_knockback: float = 220.0
@export_group("")
## False for bows: no guard (and no parry) while it's the weapon in hand.
@export var can_block: bool = true
## Riposte: damage multiplier of the first hit on an enemy you just parried.
@export var crit_multiplier: float = DEFAULT_CRIT
## How much of the Strength bonus this weapon gets: damage = base * (1 + str_scaling * bonus).
@export var str_scaling: float = 0.5
## Counts toward the equip load in either weapon slot, in hand or not.
@export var weight: float = 3.0

func _init() -> void:
	category = Category.WEAPON

## The last hit of a chain of 3 or more is the stronger finisher.
func has_finisher() -> bool:
	return combo_hits >= 3

## True for weapons that shoot (ranged_weapon_def.gd).
func is_ranged() -> bool:
	return false

## Damage is shown after Strength scaling.
func stat_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	lines.append("Light   %s dmg   %s stam   %.2fs" % [_n(Stats.weapon_damage(self, false)), _n(light_cost), (light_startup + light_active + light_recovery) / 60.0])
	lines.append("Heavy   %s dmg   %s stam   %.2fs" % [_n(Stats.weapon_damage(self, true)), _n(heavy_cost), (heavy_startup + heavy_active + heavy_recovery) / 60.0])
	lines.append("Reach   %d / %d px" % [roundi(light_reach + 10.0), roundi(heavy_reach + 10.0 * heavy_size)])
	if combo_hits > 1:
		var line := "Combo   %d hits" % combo_hits
		if has_finisher():
			line += ", finisher x%s" % _n(finisher_damage_mult)
		lines.append(line)
	lines.append("Run / roll attack x%s / x%s" % [_n(run_damage_mult), _n(roll_damage_mult)])
	if can_charge_heavy:
		lines.append("Charged heavy up to x%s" % _n(charge_damage_mult))
	lines.append_array(_shared_lines())
	return lines

func _shared_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	if not is_equal_approx(crit_multiplier, DEFAULT_CRIT):
		lines.append("Riposte x%s" % _n(crit_multiplier))
	lines.append("Strength scaling %d%%" % roundi(str_scaling * 100.0))
	lines.append("Weight %s" % _n(weight))
	if not can_block:
		lines.append("Can't block")
	return lines

static func _n(v: float) -> String:
	return str(int(v)) if is_equal_approx(v, roundf(v)) else "%.1f" % v
