extends Area2D
## Crossbow bolt: flies straight, damages the first player hurtbox it touches,
## vanishes on walls. A parry destroys it (the player calls `on_parried`).
## Layer: hitbox. Mask: hurtbox + world.

@export var speed: float = 260.0
@export var damage: float = 4.0
@export var parryable: bool = true
@export var poise_damage: float = 6.0  ## playtest 4, D1 (the player reads it off the source)
@export var lifetime: float = 3.0

var direction: Vector2 = Vector2.RIGHT
var shooter: Node

func _ready() -> void:
	add_to_group(&"bolts")
	rotation = direction.angle()
	Sfx.play(&"enemy_shot", global_position)
	area_entered.connect(_on_area_entered)
	body_entered.connect(func(_b): queue_free())

func _physics_process(delta: float) -> void:
	position += direction * speed * delta
	lifetime -= delta
	if lifetime <= 0.0:
		queue_free()

func _on_area_entered(area: Area2D) -> void:
	if not (area is Hurtbox):
		return
	var target := area.owner
	if target == shooter or (target and target.is_in_group(&"enemies")):
		return  # bolts only hurt the player
	(area as Hurtbox).take_hit(damage, self, parryable)
	queue_free()

func on_parried() -> void:
	queue_free()
