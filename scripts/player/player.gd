class_name Player
extends CharacterBody2D
## Grey-box player: 8-way move, dodge roll with i-frames, stamina.
## Numbers are placeholders from design doc §5. Roll timing is in physics
## ticks (60/sec) so i-frames are frame-accurate.

signal stamina_changed(value: float, max_value: float)
signal parried(source: Node)

@export var move_speed: float = 5.0 * 32.0  ## 5 units/sec, 1 unit = 32 px
@export var roll_distance: float = 5.0 * 32.0
@export var roll_frames: int = 36           ## whole roll duration
@export var iframes: int = 11               ## invulnerable frames at roll start
@export var roll_cost: float = 5.0
@export var max_stamina: float = 20.0
@export var stamina_regen: float = 2.0      ## per sec
@export var regen_delay: float = 3.0        ## sec after use

@onready var health: Health = $Health
@onready var hurtbox: Hurtbox = $Hurtbox
@onready var attack_hitbox: Hitbox = $AttackHitbox
@onready var sprite: Polygon2D = $Sprite
var lock_on: Node2D  ## scripts/player/lock_on.gd, created in _ready

@export var stagger_frames: int = 15       ## hit reaction: control lost
@export var knockback_speed: float = 200.0

@export var block_cost: float = 1.0        ## spent when the guard is raised
@export var block_reduction: float = 0.4   ## normal block: 40% less damage
@export var parry_reduction: float = 1.0   ## perfect block: 80-100% (design doc §5)
@export var parry_frames: int = 8          ## perfect-block window after raising the guard
@export var block_move_mult: float = 0.5
@export var block_pushback: float = 80.0

@export var iframe_alpha: float = 0.45     ## i-frame tell: see-through + afterimages
@export var ghost_every: int = 3           ## ticks between afterimages during i-frames

@export var buffer_frames: int = 8         ## input buffer: presses this close to the end of an action still fire

@export var use_mouse_aim: bool = true     ## attacks face the cursor (set false in tests)
@export var light_cost: float = 3.0
@export var attack_startup: int = 6    ## placeholder frame data
@export var attack_active: int = 6
@export var attack_recovery: int = 12

var stamina: float
var _regen_timer: float = 0.0
var _roll_tick: int = 0
var _roll_dir: Vector2 = Vector2.ZERO
var dead: bool = false
var _stagger_tick: int = 0
var _knockback: Vector2 = Vector2.ZERO
var _attack_tick: int = 0
var _guard_tick: int = -1      ## physics ticks since guard was raised; -1 = down
var _hit_kind: StringName = &""  ## set by the damage modifier: parry / block / hit
var _buffered: StringName = &""   ## single-slot buffer, latest press wins
var _buffer_tick: int = 0
var _was_blocking: bool = false
const GUARD_TINT := Color(0.6, 0.8, 1.0)
var blocking: bool:
	get: return _guard_tick >= 0
var _facing: Vector2 = Vector2.DOWN
var attacking: bool:
	get: return _attack_tick > 0
var rolling: bool:
	get: return _roll_tick > 0

func _ready() -> void:
	add_to_group(&"player")
	stamina = max_stamina
	health.died.connect(_on_died)
	hurtbox.hit_taken.connect(_on_hit_taken)
	hurtbox.damage_modifier = _modify_damage
	attack_hitbox.hit.connect(func(_target): Feel.impact(&"land_hit"))
	lock_on = preload("res://scripts/player/lock_on.gd").new()
	lock_on.name = "LockOn"
	lock_on.player = self
	add_child(lock_on)

func _physics_process(delta: float) -> void:
	if dead:
		return
	if _stagger_tick > 0:
		_drop_guard()
		_clear_buffer()
		velocity = _knockback * (float(_stagger_tick) / stagger_frames)
		_stagger_tick -= 1
		move_and_slide()
		_regen(delta)
		return
	_record_buffer()
	if rolling:
		_drop_guard()
		_process_roll()
	else:
		var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
		if dir != Vector2.ZERO:
			_facing = dir.normalized()
		if attacking:
			_drop_guard()
			velocity = Vector2.ZERO
			_process_attack()
		else:
			_update_guard()
			velocity = dir * move_speed * (block_move_mult if blocking else 1.0)
			if _wants("dodge") and stamina >= roll_cost:
				_drop_guard()
				_clear_buffer()
				_start_roll(dir if dir != Vector2.ZERO else _facing)
			elif _wants("attack_light") and stamina >= light_cost:
				_drop_guard()
				_clear_buffer()
				_start_attack()
	if _buffer_tick > 0:
		_buffer_tick -= 1
	move_and_slide()
	_regen(delta)

## Remember the latest action press so it fires the moment the current
## action ends (roll / attack recovery) instead of being eaten.
func _record_buffer() -> void:
	for action: StringName in [&"dodge", &"attack_light", &"block"]:
		if Input.is_action_just_pressed(action):
			_buffered = action
			_buffer_tick = buffer_frames

func _wants(action: StringName) -> bool:
	return _buffered == action and _buffer_tick > 0

func _clear_buffer() -> void:
	_buffered = &""
	_buffer_tick = 0

func _drop_guard() -> void:
	if _guard_tick >= 0:
		_guard_tick = -1
		sprite.modulate = Color.WHITE
	_was_blocking = false

## Raise on press (costs stamina, opens the parry window), hold to keep up.
func _update_guard() -> void:
	if not Input.is_action_pressed("block"):
		_guard_tick = -1
	elif _guard_tick >= 0:
		_guard_tick += 1
	elif _wants("block") and stamina >= block_cost:
		_clear_buffer()
		_spend(block_cost)
		_guard_tick = 0
		sprite.modulate = GUARD_TINT
	if _was_blocking and not blocking:
		sprite.modulate = Color.WHITE
	_was_blocking = blocking

## Damage multiplier for an incoming hit, decided by the current guard state.
func _modify_damage(_amount: float, _source: Node, parryable: bool) -> float:
	if not blocking:
		_hit_kind = &"hit"
		return 1.0
	if parryable and _guard_tick < parry_frames:
		_hit_kind = &"parry"
		return 1.0 - parry_reduction
	_hit_kind = &"block"
	return 1.0 - block_reduction

func _start_roll(dir: Vector2) -> void:
	_spend(roll_cost)
	_roll_dir = dir.normalized()
	_roll_tick = roll_frames

func _process_roll() -> void:
	velocity = _roll_dir * (roll_distance * 60.0 / roll_frames)
	var elapsed := roll_frames - _roll_tick
	var invulnerable := elapsed < iframes  # i-frames at start
	hurtbox.monitorable = not invulnerable
	# Visible i-frame tell (not color-only): see-through + afterimage trail,
	# snapping back to solid the tick vulnerability returns.
	sprite.modulate.a = iframe_alpha if invulnerable else 1.0
	if invulnerable and elapsed % ghost_every == 0:
		_spawn_ghost()
	_roll_tick -= 1
	if _roll_tick == 0:
		hurtbox.monitorable = true
		sprite.modulate.a = 1.0

func _spawn_ghost() -> void:
	var ghost := Polygon2D.new()
	ghost.polygon = sprite.polygon
	ghost.color = sprite.color
	ghost.modulate = Color(1, 1, 1, 0.5)
	ghost.z_index = -1 + sprite.z_index
	get_parent().add_child(ghost)
	ghost.global_transform = sprite.global_transform
	var tw := ghost.create_tween()
	tw.tween_property(ghost, "modulate:a", 0.0, 0.2)
	tw.tween_callback(ghost.queue_free)

func _start_attack() -> void:
	var locked_aim: Vector2 = lock_on.aim_direction()
	if locked_aim != Vector2.ZERO:
		_facing = locked_aim
	elif use_mouse_aim:
		var aim := get_global_mouse_position() - global_position
		if aim.length() > 1.0:
			_facing = aim.normalized()
	_spend(light_cost)
	_attack_tick = attack_startup + attack_active + attack_recovery
	attack_hitbox.position = _facing * 24.0

func _process_attack() -> void:
	var elapsed := (attack_startup + attack_active + attack_recovery) - _attack_tick
	attack_hitbox.active = elapsed >= attack_startup and elapsed < attack_startup + attack_active
	_attack_tick -= 1
	if _attack_tick == 0:
		attack_hitbox.active = false

func _spend(amount: float) -> void:
	stamina = max(stamina - amount, 0.0)
	_regen_timer = regen_delay
	stamina_changed.emit(stamina, max_stamina)

func _regen(delta: float) -> void:
	if _regen_timer > 0.0:
		_regen_timer -= delta
	elif stamina < max_stamina:
		stamina = min(stamina + stamina_regen * delta, max_stamina)
		stamina_changed.emit(stamina, max_stamina)

func _on_hit_taken(_amount: float, source: Node) -> void:
	if dead:
		return
	if _hit_kind == &"parry" or _hit_kind == &"block":
		_on_guarded(_hit_kind == &"parry", source)
		_hit_kind = &""
		return
	_hit_kind = &""
	_drop_guard()
	Feel.impact(&"take_hit")
	# Hit reaction: cancel actions, lose control briefly, get knocked back, flash.
	_roll_tick = 0
	_attack_tick = 0
	attack_hitbox.active = false
	hurtbox.set_deferred("monitorable", true)
	_stagger_tick = stagger_frames
	var away := -_facing
	if source is Node2D:
		away = (global_position - (source as Node2D).global_position).normalized()
	_knockback = away * knockback_speed
	sprite.modulate = Color(3, 3, 3)
	create_tween().tween_property(sprite, "modulate", Color.WHITE, 0.2)

## A hit absorbed by the guard: no stagger, just feedback and a small push.
func _on_guarded(perfect: bool, source: Node) -> void:
	if source is Node2D:
		var away := (global_position - (source as Node2D).global_position).normalized()
		velocity = away * block_pushback
		move_and_slide()
	Feel.impact(&"parry" if perfect else &"block")
	if perfect:
		if source and source.has_method("on_parried"):
			source.on_parried()
		parried.emit(source)
		sprite.modulate = Color(1.5, 2.0, 3.0)
	else:
		sprite.modulate = Color(1.2, 1.4, 2.0)
	create_tween().tween_property(sprite, "modulate", GUARD_TINT, 0.15)

func _on_died() -> void:
	dead = true
	Feel.impact(&"death")
	velocity = Vector2.ZERO
	_roll_tick = 0
	_attack_tick = 0
	_drop_guard()
	_clear_buffer()
	attack_hitbox.active = false
	lock_on.release()
	sprite.modulate = Color(1, 1, 1, 0.35)

## Called by the area after the death screen: full reset at `pos`.
func respawn(pos: Vector2) -> void:
	global_position = pos
	dead = false
	_stagger_tick = 0
	_drop_guard()
	_regen_timer = 0.0
	hurtbox.monitorable = true
	sprite.modulate = Color.WHITE
	health.reset()
	stamina = max_stamina
	stamina_changed.emit(stamina, max_stamina)

## Checkpoint rest: full heal and stamina.
func rest() -> void:
	health.reset()
	stamina = max_stamina
	stamina_changed.emit(stamina, max_stamina)
