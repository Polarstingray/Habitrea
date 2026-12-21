class_name Enemy
extends CharacterBody2D
## Shared enemy base (design doc §7). Owns the plumbing every enemy needs:
## group membership, player lookup, spawn/reset, death (reward, fade out),
## and the parry hook. Subclasses implement behaviour in `_think()` and may
## override `_on_death()`, `_on_reset()`, `_on_player_dead()` and `on_parried()`.
##
## Scene contract: a `Health` child, a `Hurtbox` child wired to it.

@export var reward: int = 10  ## currency on death ("small currency")
## Optional: only notice the player while they stand inside this area
## (Area2D, mask = player). Lets a room have "sides" that each wake their
## own enemy. Once aware, the enemy keeps chasing as usual.
@export var aggro_zone: Area2D

@onready var health: Health = $Health
@onready var hurtbox: Hurtbox = $Hurtbox

var dead: bool = false
var _timer: float = 0.0        ## generic state timer, counts down each tick
var _player: Node2D
var _spawn_pos: Vector2
var _spawn_layer: int
var _dev_label: Label

func _ready() -> void:
	add_to_group(&"enemies")
	_spawn_pos = global_position
	_spawn_layer = collision_layer
	health.died.connect(_die)
	hurtbox.hit_taken.connect(_flash_hit)
	_dev_label = Label.new()
	_dev_label.add_theme_font_size_override("font_size", 8)
	_dev_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.6))
	_dev_label.size = Vector2(120, 12)
	_dev_label.position = Vector2(-60, -52)
	_dev_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dev_label.z_index = 50
	_dev_label.visible = DevMode.enabled
	add_child(_dev_label)
	DevMode.toggled.connect(func(on: bool): _dev_label.visible = on)

## Hit flash on every landed hit. Uses the Sprite's modulate, which the
## subclasses leave alone (they tell attacks with `sprite.color`/`scale`).
func _flash_hit(amount: float, _source: Node) -> void:
	var s := get_node_or_null("Sprite") as CanvasItem
	if s == null or amount <= 0.0:
		return
	s.modulate = Color(3, 3, 3)
	s.create_tween().tween_property(s, "modulate", Color.WHITE, 0.12)

## Text for the dev-mode label above the enemy. Override to add state info.
func _debug_text() -> String:
	return String(name)

func _physics_process(delta: float) -> void:
	if _dev_label.visible:
		_dev_label.text = _debug_text()
	# Hitstop (Feel) sets time_scale to 0, but physics still ticks with
	# delta == 0. Skip the tick: AI that divides by delta would go NaN and
	# vanish (the Mutated Goblin flurry did), and timers should freeze anyway.
	if delta == 0.0:
		return
	_player = get_tree().get_first_node_in_group(&"player")
	if _player == null or dead:
		return
	if _player.dead:
		_on_player_dead()
		return
	_timer -= delta
	velocity = Vector2.ZERO
	_think(delta, _player.global_position - global_position)
	move_and_slide()

## Subclasses call this from IDLE before becoming aware.
func _can_notice(dist: float, sight: float) -> bool:
	if dist > sight:
		return false
	return aggro_zone == null or aggro_zone.overlaps_body(_player)

## Per-tick behaviour. Set `velocity` here; the base calls move_and_slide().
## `to_player` is the vector from this enemy to the player.
func _think(_delta: float, _to_player: Vector2) -> void:
	pass

## The player died or is respawning: stand down (e.g. return to idle).
func _on_player_dead() -> void:
	pass

## The player parried one of our attacks. Default: nothing.
func on_parried() -> void:
	pass

## Called at the start of death, before the fade, to cancel attacks/telegraphs.
func _on_death() -> void:
	pass

## Called at the end of `reset()` so subclasses can restore their state.
func _on_reset() -> void:
	pass

func _die() -> void:
	dead = true
	velocity = Vector2.ZERO
	_on_death()
	GameState.currency += reward
	hurtbox.set_deferred("monitorable", false)
	set_deferred("collision_layer", 0)
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.4)
	tw.tween_callback(hide)

## Checkpoint rest / player respawn: enemies come back at their spawn.
func reset() -> void:
	dead = false
	global_position = _spawn_pos
	modulate.a = 1.0
	show()
	collision_layer = _spawn_layer
	hurtbox.monitorable = true
	health.reset()
	_on_reset()
