class_name Hurtbox
extends Area2D
## Receives hits. Forwards damage to an assigned Health node and reports
## the hit (with its source) so owners can react: flash, stagger, knockback.
## Layer: hurtbox. Mask: none needed (Hitboxes detect Hurtboxes).

signal hit_taken(amount: float, source: Node)

@export var health: Health
## Optional owner hook: func(amount, source, parryable) -> float multiplier
## applied to incoming damage (used for block/parry).
var damage_modifier: Callable = Callable()

func _ready() -> void:
	add_to_group(&"hurtboxes")  # debug overlay

func take_hit(amount: float, source: Node = null, parryable: bool = true) -> void:
	if damage_modifier.is_valid():
		amount *= float(damage_modifier.call(amount, source, parryable))
	if health and amount > 0.0:
		health.damage(amount)
	hit_taken.emit(amount, source)
