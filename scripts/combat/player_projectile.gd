extends "res://scripts/ai/crossbow_bolt.gd"
## The player's bolt or arrow: the goblin's bolt, but it hurts enemies. The
## player (`shooter`) sets everything when firing and applies the hit
## (`land_shot`), so ripostes and hit feel work as in melee.

const EMPOWERED := Color(1.0, 0.85, 0.3)

var crit_multiplier: float = 2.0
var heavy: bool = false
var knockback: float = 0.0  ## px/s shove on the enemy hit (read like a Hitbox's)
var empowered: bool = false  ## fired with a weapon buff (Shard of Light): golden and bigger

func _ready() -> void:
	super()
	add_to_group(&"player_shots")
	if empowered:
		$Sprite.color = EMPOWERED
		$Sprite.scale = Vector2(1.4, 1.4)

func _on_area_entered(area: Area2D) -> void:
	# One hit per shot, and none once a wall has stopped it.
	if is_queued_for_deletion() or not (area is Hurtbox):
		return
	if area.owner == null or not area.owner.is_in_group(&"enemies"):
		return
	queue_free()
	shooter.land_shot(area, self)
