class_name Player
extends CharacterBody2D
## Grey-box player: 8-way move, dodge roll with i-frames, stamina.
## Numbers are placeholders from design doc §5. Roll timing is in physics
## ticks (60/sec) so i-frames are frame-accurate.

signal stamina_changed(value: float, max_value: float)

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

@export var stagger_frames: int = 15       ## hit reaction: control lost
@export var knockback_speed: float = 200.0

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

func _physics_process(delta: float) -> void:
	if dead:
		return
	if _stagger_tick > 0:
		velocity = _knockback * (float(_stagger_tick) / stagger_frames)
		_stagger_tick -= 1
		move_and_slide()
		_regen(delta)
		return
	if rolling:
		_process_roll()
	else:
		var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
		if dir != Vector2.ZERO:
			_facing = dir.normalized()
		if attacking:
			velocity = Vector2.ZERO
			_process_attack()
		else:
			velocity = dir * move_speed
			if Input.is_action_just_pressed("dodge") and stamina >= roll_cost:
				_start_roll(dir if dir != Vector2.ZERO else _facing)
			elif Input.is_action_just_pressed("attack_light") and stamina >= light_cost:
				_start_attack()
	move_and_slide()
	_regen(delta)

func _start_roll(dir: Vector2) -> void:
	_spend(roll_cost)
	_roll_dir = dir.normalized()
	_roll_tick = roll_frames

func _process_roll() -> void:
	velocity = _roll_dir * (roll_distance * 60.0 / roll_frames)
	hurtbox.monitorable = (roll_frames - _roll_tick) >= iframes  # i-frames at start
	_roll_tick -= 1
	if _roll_tick == 0:
		hurtbox.monitorable = true

func _start_attack() -> void:
	if use_mouse_aim:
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

func _on_died() -> void:
	dead = true
	velocity = Vector2.ZERO
	_roll_tick = 0
	_attack_tick = 0
	attack_hitbox.active = false
	sprite.modulate = Color(1, 1, 1, 0.35)

## Called by the area after the death screen: full reset at `pos`.
func respawn(pos: Vector2) -> void:
	global_position = pos
	dead = false
	_stagger_tick = 0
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
