class_name Hitbox
extends Area2D
## Deals damage while `active`. Toggle `active` from the attack's active
## frames (design doc §11: frame-accurate active windows).
## Layer: hitbox. Mask: hurtbox.

signal hit(target: Hurtbox)

@export var damage: float = 3.0
@export var parryable: bool = true  ## false = a perfect block only counts as a normal block
@export var stagger_frames: int = 0  ## hit reaction length on the target; 0 = target's default
@export var knockback: float = 0.0   ## knockback speed on the target; 0 = target's default
## Friendly fire (playtest 1, E8): enemy attacks hurt other enemies too, on
## purpose (an orc's stampede flattens a goblin in its way). Set false on an
## enemy's hitbox to opt out. Only matters when both owners are enemies.
@export var hurts_enemies: bool = true
var active: bool = false:
	set(v):
		active = v
		set_deferred("monitoring", v)

func _ready() -> void:
	add_to_group(&"hitboxes")  # debug overlay
	monitoring = false
	area_entered.connect(_on_area_entered)

func _on_area_entered(area: Area2D) -> void:
	# Never hit our own body: a hitbox overlapping its owner's hurtbox would
	# self-damage and trip one-hit-per-swing shutoffs.
	if active and area is Hurtbox and area.owner != owner:
		if not hurts_enemies and _is_enemy(owner) and _is_enemy(area.owner):
			return
		(area as Hurtbox).take_hit(damage, owner, parryable, self)
		hit.emit(area)

func _is_enemy(n: Node) -> bool:
	return n != null and n.is_in_group(&"enemies")
