class_name Hitbox
extends Area2D
## Deals damage while `active`. Toggle `active` from the attack's active
## frames (design doc §11: frame-accurate active windows).
## Layer: hitbox. Mask: hurtbox.

signal hit(target: Hurtbox)

@export var damage: float = 3.0
var active: bool = false:
	set(v):
		active = v
		set_deferred("monitoring", v)

func _ready() -> void:
	monitoring = false
	area_entered.connect(_on_area_entered)

func _on_area_entered(area: Area2D) -> void:
	# Never hit our own body: a hitbox overlapping its owner's hurtbox would
	# self-damage and trip one-hit-per-swing shutoffs.
	if active and area is Hurtbox and area.owner != owner:
		(area as Hurtbox).take_hit(damage, owner)
		hit.emit(area)
