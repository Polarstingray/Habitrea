class_name DrunkGoblin
extends CharacterBody2D
## Drunk Goblin (design doc §7): teaches basic timing.
## IDLE -> AWARE -> WINDUP (0.5s telegraph) -> LUNGE -> RECOVER (punish window).
## Every attack has a readable tell and a clean counter-window.

enum State { IDLE, AWARE, WINDUP, LUNGE, RECOVER, STAGGER, DEAD }

@export var sight_range: float = 160.0
@export var attack_range: float = 70.0
@export var chase_speed: float = 60.0
@export var windup_time: float = 0.5       ## telegraph
@export var lunge_time: float = 0.25
@export var lunge_stop_distance: float = 28.0  ## lunge ends this far from the player: in hit range, outside overlap
@export var max_lunge_distance: float = 100.0
@export var recover_time: float = 1.0      ## punish window
@export var stagger_time: float = 0.35
@export var parry_stun_time: float = 1.0  ## opened up after being parried
@export var reward: int = 10               ## "small currency"

@onready var health: Health = $Health
@onready var hitbox: Hitbox = $Hitbox
@onready var sprite: Polygon2D = $Sprite
@onready var tell: Label = $Tell
@onready var hurtbox: Hurtbox = $Hurtbox

var state: State = State.IDLE
var _timer: float = 0.0
var _dir: Vector2 = Vector2.DOWN
var _player: Node2D
var _spawn_pos: Vector2
var _lunge_speed: float = 0.0

func _ready() -> void:
	add_to_group(&"enemies")
	_spawn_pos = global_position
	health.changed.connect(_on_damaged)
	health.died.connect(_on_died)
	hitbox.hit.connect(func(_t): hitbox.active = false)  # one hit per lunge
	_set_state(State.IDLE)

func _physics_process(delta: float) -> void:
	_player = get_tree().get_first_node_in_group(&"player")
	if _player == null or state == State.DEAD:
		return
	if _player.dead:
		if state != State.IDLE:
			_set_state(State.IDLE)
		return
	var to_player := _player.global_position - global_position
	_timer -= delta
	velocity = Vector2.ZERO
	match state:
		State.IDLE:
			if to_player.length() <= sight_range:
				_set_state(State.AWARE)
		State.AWARE:
			if to_player.length() > sight_range * 1.5:
				_set_state(State.IDLE)
			elif to_player.length() <= attack_range:
				_dir = to_player.normalized()
				_lunge_speed = clampf(to_player.length() - lunge_stop_distance, 24.0, max_lunge_distance) / lunge_time
				_set_state(State.WINDUP)
			else:
				velocity = to_player.normalized() * chase_speed
		State.WINDUP:
			# Tracks the player until the last moment, then commits.
			if _timer > windup_time * 0.3:
				_dir = to_player.normalized()
				_lunge_speed = clampf(to_player.length() - lunge_stop_distance, 24.0, max_lunge_distance) / lunge_time
			if _timer <= 0.0:
				_set_state(State.LUNGE)
		State.LUNGE:
			velocity = _dir * _lunge_speed
			if _timer <= 0.0:
				_set_state(State.RECOVER)
		State.RECOVER, State.STAGGER:
			if _timer <= 0.0:
				_set_state(State.AWARE)
	move_and_slide()

func _set_state(s: State) -> void:
	state = s
	hitbox.active = false
	tell.visible = false
	sprite.scale = Vector2.ONE
	sprite.color = Color(0.4, 0.7, 0.3)
	match s:
		State.WINDUP:
			_timer = windup_time
			tell.visible = true                   # "!" tell
			sprite.scale = Vector2(1.3, 0.8)      # crouch pose
			sprite.color = Color(1.0, 0.9, 0.2)   # yellow = wind-up
		State.LUNGE:
			_timer = lunge_time
			hitbox.position = _dir * 16.0
			hitbox.active = true
			sprite.color = Color(1.0, 0.25, 0.2)  # red = damaging
		State.RECOVER:
			_timer = recover_time
			sprite.color = Color(0.5, 0.5, 0.6)   # grey = vulnerable
		State.STAGGER:
			_timer = stagger_time
			sprite.color = Color.WHITE

## The player parried our attack: cancel it and leave us wide open.
func on_parried() -> void:
	if state == State.DEAD:
		return
	_set_state(State.STAGGER)
	_timer = parry_stun_time

func _on_damaged(_hp: float, _max: float) -> void:
	if state != State.DEAD and state != State.LUNGE:
		_set_state(State.STAGGER)

func _on_died() -> void:
	state = State.DEAD
	hitbox.active = false
	tell.visible = false
	GameState.currency += reward
	hurtbox.set_deferred("monitorable", false)
	set_deferred("collision_layer", 0)
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.4)
	tw.tween_callback(hide)

## Checkpoint rest / player respawn: enemies come back at their spawn.
func reset() -> void:
	global_position = _spawn_pos
	modulate.a = 1.0
	show()
	collision_layer = 4
	hurtbox.monitorable = true
	health.reset()
	_set_state(State.IDLE)
