class_name Hurtbox
extends Area2D
## Receives hits. Forwards damage to an assigned Health node and reports
## the hit (with its source) so owners can react: flash, stagger, knockback.
## Layer: hurtbox. Mask: none needed (Hitboxes detect Hurtboxes).

signal hit_taken(amount: float, source: Node)

@export var health: Health

func take_hit(amount: float, source: Node = null) -> void:
	if health:
		health.damage(amount)
	hit_taken.emit(amount, source)
