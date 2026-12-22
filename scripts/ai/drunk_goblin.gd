class_name DrunkGoblin
extends "res://scripts/ai/enemy.gd"
## Drunk Goblin (design doc §7): teaches basic timing.
## IDLE -> AWARE -> WINDUP (0.5s telegraph) -> LUNGE -> RECOVER (punish window).
## Every attack has a readable tell and a clean counter-window.

enum State { IDLE, AWARE, WINDUP, LUNGE, RECOVER, STAGGER }

@export var sight_range: float = 160.0
@export var attack_range: float = 70.0
@export var chase_speed: float = 60.0
@export var windup_time: float = 0.5       ## telegraph
@export var lunge_time: float = 0.25
@export var lunge_stop_distance: float = 28.0  ## lunge ends this far from the player: in hit range, outside overlap
@export var max_lunge_distance: float = 100.0
@export var recover_time: float = 1.0      ## punish window
@export var stagger_time: float = 0.35
@export var swings: int = 1                ## hits per lunge (>1 = multi-hit, e.g. Mutated Goblin)
@export var base_color: Color = Color(0.4, 0.7, 0.3)
@export var parry_stun_time: float = 1.0  ## opened up after being parried

@onready var hitbox: Hitbox = $Hitbox
@onready var sprite: Polygon2D = $Sprite
@onready var tell: Label = $Tell

var state: State = State.IDLE
var _dir: Vector2 = Vector2.DOWN
var _lunge_speed: float = 0.0
var _swing: int = 0
var _since_hit: float = 99.0  ## sec since our last landed hit (flurry spacing)
var _rearm: bool = false      ## a new swing window started; arm when spacing allows

func _ready() -> void:
	super._ready()
	health.changed.connect(_on_damaged)
	hitbox.hit.connect(func(_t):  # one hit per lunge / per flurry swing
		hitbox.active = false
		_since_hit = 0.0)
	_set_state(State.IDLE)

func _is_aware() -> bool:
	return state != State.IDLE

func _restore_aware() -> void:
	_set_state(State.AWARE)

func _debug_text() -> String:
	return "%s [%s]" % [name, State.keys()[state]]

func _on_player_dead() -> void:
	if state != State.IDLE:
		_set_state(State.IDLE)

func _think(delta: float, to_player: Vector2) -> void:
	match state:
		State.IDLE:
			if _can_notice(to_player.length(), sight_range):
				_set_state(State.AWARE)
		State.AWARE:
			if to_player.length() > sight_range * 1.5:
				_set_state(State.IDLE)
			elif to_player.length() <= attack_range and has_line_of_sight():
				_dir = to_player.normalized()
				_lunge_speed = clampf(to_player.length() - lunge_stop_distance, 24.0, max_lunge_distance) / lunge_time
				_set_state(State.WINDUP)
			else:
				velocity = chase_velocity(chase_speed)
		State.WINDUP:
			# Tracks the player until the last moment, then commits.
			if _timer > windup_time * 0.3:
				_dir = to_player.normalized()
				_lunge_speed = clampf(to_player.length() - lunge_stop_distance, 24.0, max_lunge_distance) / lunge_time
			if _timer <= 0.0:
				_set_state(State.LUNGE)
		State.LUNGE:
			velocity = _dir * _lunge_speed
			if swings > 1:
				# Flurry: keeps pressing the player, stopping just inside hit range.
				_dir = to_player.normalized()
				hitbox.position = _dir * 16.0
				var gap := to_player.length() - lunge_stop_distance
				velocity = _dir * minf(max_lunge_distance / lunge_time, maxf(gap, 0.0) / maxf(delta, 0.001))
			# Multi-hit: re-arm the hitbox at the start of each swing window, but
			# never sooner than one window after the last hit, so every hit of a
			# flurry reads as its own swing (playtest 1: "very fast").
			var window := lunge_time / swings
			var swing := mini(int((lunge_time - _timer) / window), swings - 1)
			_since_hit += delta
			if swing != _swing:
				_swing = swing
				_rearm = true
			if _rearm and _since_hit >= window:
				_rearm = false
				hitbox.active = true
			if _timer <= 0.0:
				_set_state(State.RECOVER)
		State.RECOVER, State.STAGGER:
			if _timer <= 0.0:
				_set_state(State.AWARE)

func _set_state(s: State) -> void:
	state = s
	hitbox.active = false
	tell.visible = false
	sprite.scale = Vector2.ONE
	sprite.color = base_color
	match s:
		State.WINDUP:
			_timer = windup_time
			tell.visible = true                   # "!" tell
			sprite.scale = Vector2(1.3, 0.8)      # crouch pose
			sprite.color = Color(1.0, 0.9, 0.2)   # yellow = wind-up
		State.LUNGE:
			_timer = lunge_time
			_swing = 0
			_rearm = false
			_since_hit = 99.0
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
	_set_state(State.STAGGER)
	_timer = parry_stun_time

func _on_damaged(_hp: float, _max: float) -> void:
	if not dead and state != State.LUNGE:
		_set_state(State.STAGGER)

func _on_death() -> void:
	hitbox.active = false
	tell.visible = false

func _on_reset() -> void:
	_set_state(State.IDLE)
