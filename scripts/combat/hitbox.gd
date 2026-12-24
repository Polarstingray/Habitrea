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
## Poise taken from the player per hit (playtest 4, D1). The player staggers
## only once their armor's poise meter runs out.
@export var poise_damage: float = 10.0
## Only hit a target the owner can see past world walls (layer 1). The player's
## swings use it (playtest 4: hitting the armory orc from behind a weapon rack).
@export var needs_line_of_sight: bool = false
## Playtest 4, E2: the player's kick. Enemies react in on_kicked().
@export var guard_break: bool = false
const LOS_SPREAD := 6.0  ## side rays this far either side of the target's centre: an exposed edge still counts
var active: bool = false:
	set(v):
		# E3: an enemy's attack coming out whooshes (the player's swings play their own).
		if v and not active and owner and owner.is_in_group(&"enemies") and owner is Node2D:
			Sfx.play(&"swing_enemy", (owner as Node2D).global_position)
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
		# No friendly fire (playtest 1 follow-up): enemies never hurt each other.
		if _is_enemy(owner) and _is_enemy(area.owner):
			return
		if needs_line_of_sight and not can_see(area.global_position):
			return
		(area as Hurtbox).take_hit(damage, owner, parryable, self)
		hit.emit(area)

func _is_enemy(n: Node) -> bool:
	return n != null and n.is_in_group(&"enemies")

## A clear world-layer line from the owner to `target`, or to a point
## LOS_SPREAD to either side of it.
func can_see(target: Vector2) -> bool:
	var from: Vector2 = owner.global_position if owner is Node2D else global_position
	var side := (target - from).orthogonal().normalized() * LOS_SPREAD
	var space := get_world_2d().direct_space_state
	for t in [target, target + side, target - side]:
		var q := PhysicsRayQueryParameters2D.create(from, t, 1)
		if owner is CollisionObject2D:
			q.exclude = [(owner as CollisionObject2D).get_rid()]
		if space.intersect_ray(q).is_empty():
			return true
	return false
