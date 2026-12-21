class_name Hurtbox
extends Area2D
## Receives hits. Forwards damage to a sibling/assigned Health node.
## Layer: hurtbox. Mask: none needed (Hitboxes detect Hurtboxes).

@export var health: Health

func take_hit(amount: float, _source: Node = null) -> void:
	if health:
		health.damage(amount)
