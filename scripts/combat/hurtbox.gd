class_name Hurtbox
extends Area2D
## Receives hits. Forwards damage to an assigned Health node and reports
## the hit (with its source) so owners can react: flash, stagger, knockback.
## Layer: hurtbox. Mask: none needed (Hitboxes detect Hurtboxes).

signal hit_taken(amount: float, source: Node)

const DamageNumber := preload("res://scripts/combat/damage_number.gd")
const BIG_HIT := 6.0  ## damage at or above this shows a larger number

@export var health: Health
## Optional owner hook: func(amount, source, parryable) -> float multiplier
## applied to incoming damage (used for block/parry).
var damage_modifier: Callable = Callable()
## Color of the floating damage number. Owners may change it per hit
## (the player's damage modifier tints blocked hits).
var number_color: Color = Color.WHITE
## The Hitbox that delivered the current hit (null for bolts etc.), readable
## by `hit_taken` listeners for per-hit stagger/knockback.
var last_hitbox: Area2D = null
## One-shot extras for the next number (e.g. "CRIT " from a riposte); reset after use.
var number_prefix: String = ""
var number_big: bool = false

func _ready() -> void:
	add_to_group(&"hurtboxes")  # debug overlay

func take_hit(amount: float, source: Node = null, parryable: bool = true, hitbox: Area2D = null) -> void:
	last_hitbox = hitbox
	if damage_modifier.is_valid():
		amount *= float(damage_modifier.call(amount, source, parryable))
	if health and amount > 0.0:
		health.damage(amount)
	if amount > 0.0:
		DamageNumber.spawn(global_position, number_prefix + DamageNumber.format(amount), number_color, number_big or amount >= BIG_HIT)
	number_prefix = ""
	number_big = false
	hit_taken.emit(amount, source)
