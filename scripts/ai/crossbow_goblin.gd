class_name CrossbowGoblin
extends "res://scripts/ai/enemy.gd"
## Crossbow Goblin (design doc §7): forces positioning.
## IDLE -> AWARE (keeps its distance) -> CHARGE (0.4s) -> AIM (1s, line tracks
## the player, locks for the last moments) -> fires one bolt -> RECOVER
## (punish window). Counter: block/roll the bolt, then close in and punish.

enum State { IDLE, AWARE, CHARGE, AIM, RECOVER, STAGGER }

const BOLT_SCENE := preload("res://scenes/enemies/crossbow_bolt.tscn")

@export var sight_range: float = 260.0
@export var shoot_range: float = 220.0
@export var min_distance: float = 90.0     ## closer than this and it backs away
@export var move_speed: float = 55.0
@export var charge_time: float = 0.4
@export var aim_time: float = 1.0
@export var aim_lock_time: float = 0.25    ## aim stops tracking this long before the shot
@export var recover_time: float = 1.2      ## punish window
@export var stagger_time: float = 0.35
@export var aim_line_length: float = 240.0

@onready var sprite: Polygon2D = $Sprite
@onready var tell: Label = $Tell
@onready var aim_line: Line2D = $AimLine

var state: State = State.IDLE
var _aim_dir: Vector2 = Vector2.DOWN

func _ready() -> void:
	super._ready()
	health.changed.connect(_on_damaged)
	_set_state(State.IDLE)

func _debug_text() -> String:
	return "%s [%s]" % [name, State.keys()[state]]

func _on_player_dead() -> void:
	if state != State.IDLE:
		_set_state(State.IDLE)

func _think(_delta: float, to_player: Vector2) -> void:
	var dist := to_player.length()
	match state:
		State.IDLE:
			if _can_notice(dist, sight_range):
				_set_state(State.AWARE)
		State.AWARE:
			if dist > sight_range * 1.5:
				_set_state(State.IDLE)
			elif dist < min_distance:
				velocity = -to_player.normalized() * move_speed  # keep its distance
			elif dist <= shoot_range:
				_aim_dir = to_player.normalized()
				_set_state(State.CHARGE)
			else:
				velocity = to_player.normalized() * move_speed
		State.CHARGE:
			_aim_dir = to_player.normalized()
			_update_aim_line()
			if _timer <= 0.0:
				_set_state(State.AIM)
		State.AIM:
			if _timer > aim_lock_time:
				_aim_dir = to_player.normalized()  # tracks, then commits
			_update_aim_line()
			if _timer <= 0.0:
				_fire()
				_set_state(State.RECOVER)
		State.RECOVER, State.STAGGER:
			if _timer <= 0.0:
				_set_state(State.AWARE)

func _set_state(s: State) -> void:
	state = s
	tell.visible = false
	aim_line.visible = false
	sprite.scale = Vector2.ONE
	sprite.color = Color(0.55, 0.65, 0.3)
	match s:
		State.CHARGE:
			_timer = charge_time
			tell.visible = true                    # "!" tell
			sprite.scale = Vector2(1.2, 0.85)
			sprite.color = Color(1.0, 0.9, 0.2)    # yellow = charging
			aim_line.visible = true
		State.AIM:
			_timer = aim_time
			sprite.color = Color(1.0, 0.55, 0.2)   # orange = aiming
			aim_line.visible = true
		State.RECOVER:
			_timer = recover_time
			sprite.color = Color(0.5, 0.5, 0.6)    # grey = vulnerable
		State.STAGGER:
			_timer = stagger_time
			sprite.color = Color.WHITE

## The aim line is the readable telegraph: thin while tracking, thick and
## red once locked (shape change, not only colour).
func _update_aim_line() -> void:
	var locked := state == State.AIM and _timer <= aim_lock_time
	aim_line.points = PackedVector2Array([_aim_dir * 12.0, _aim_dir * aim_line_length])
	aim_line.width = 3.0 if locked else 1.0
	aim_line.default_color = Color(1.0, 0.2, 0.2, 0.9) if locked else Color(1.0, 0.8, 0.3, 0.5)

func _fire() -> void:
	var bolt := BOLT_SCENE.instantiate()
	bolt.direction = _aim_dir
	bolt.shooter = self
	bolt.position = global_position + _aim_dir * 14.0
	get_parent().add_child(bolt, true)

func _on_damaged(_hp: float, _max: float) -> void:
	if not dead and state != State.RECOVER:
		_set_state(State.STAGGER)  # getting hit interrupts charge/aim

func _on_death() -> void:
	tell.visible = false
	aim_line.visible = false

func _on_reset() -> void:
	get_tree().call_group(&"bolts", &"queue_free")
	_set_state(State.IDLE)
