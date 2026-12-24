class_name CrossbowGoblin
extends "res://scripts/ai/enemy.gd"
## Crossbow Goblin (design doc §7): forces positioning.
## IDLE -> AWARE (keeps its distance) -> CHARGE (0.4s) -> AIM (1s, line tracks
## the player, locks for the last moments) -> fires one bolt -> RECOVER
## (punish window). Counter: block/roll the bolt, then close in and punish.
## Never shoots without line of sight (playtest 1, C2): with a wall in the way
## it REPOSITIONs to a spot 120-210 px from the player that can see them, and
## a lost line during CHARGE/AIM cancels the shot. Cornered (backing away gets
## it nowhere for `stuck_time`), it shoots anyway (C3).

enum State { IDLE, AWARE, CHARGE, AIM, RECOVER, STAGGER, REPOSITION }

const BOLT_SCENE := preload("res://scenes/enemies/crossbow_bolt.tscn")

@export var sight_range: float = 260.0
@export var shoot_range: float = 220.0
@export var min_distance: float = 90.0     ## closer than this and it backs away
@export var move_speed: float = 76.0  ## playtest 3: 55 -> 76
@export var charge_time: float = 0.4
@export var aim_time: float = 1.0
@export var aim_lock_time: float = 0.25    ## aim stops tracking this long before the shot
@export var recover_time: float = 1.2      ## punish window
@export var stagger_time: float = 0.35
@export var aim_line_length: float = 240.0
@export var stuck_time: float = 0.5        ## backing off this long without gaining ~4 px: shoot anyway
@export var reposition_rings: Array[float] = [120.0, 170.0, 210.0]
@export var reposition_samples: int = 12   ## candidate points per ring
## REPOSITION wants a lane this wide (each side of the centre line) clear
## of walls, so a small step by the player doesn't break the shot at once.
@export var shot_margin: float = 14.0
## Playtest 4: aim where the player will be if they keep moving the same way
## (velocity when the aim locks, solved for the bolt's real flight time).
## Stopping, turning or rolling during the lock still dodges. 1 = full lead,
## lower = partial, 0 = aim straight at the player (the old behaviour).
@export var lead_factor: float = 1.0
@export var max_lead: float = 110.0  ## px: a roll or sprint can't drag the aim too far off
const BOLT_SPEED := 260.0  ## crossbow_bolt.gd `speed`

@onready var sprite: Polygon2D = $Sprite
@onready var tell: Label = $Tell
@onready var aim_line: Line2D = $AimLine

var state: State = State.IDLE
var _aim_dir: Vector2 = Vector2.DOWN
var _backing: bool = false
var _back_t: float = 0.0
var _back_from: float = 0.0       ## distance to the player when this back-off window began
var _spot: Vector2                ## REPOSITION target
var _has_spot: bool = false
var _spot_t: float = 0.0          ## re-pick the spot when this runs out

func _ready() -> void:
	super._ready()
	health.changed.connect(_on_damaged)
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
	var dist := to_player.length()
	if state != State.AWARE:
		_backing = false
	match state:
		State.IDLE:
			if _can_notice(dist, sight_range):
				_set_state(State.AWARE)
		State.AWARE:
			if dist > sight_range * 1.5:
				_set_state(State.IDLE)
			elif not has_line_of_sight():
				_backing = false
				_set_state(State.REPOSITION)
			elif dist < min_distance:
				velocity = -to_player.normalized() * move_speed  # keep its distance
				if not _backing:
					_backing = true
					_back_t = 0.0
					_back_from = dist
				_back_t += delta
				if _back_t >= stuck_time:
					if dist - _back_from < 4.0:
						_start_charge(to_player)  # cornered or chased: shoot anyway
					else:
						_back_t = 0.0
						_back_from = dist
			elif dist <= shoot_range:
				_start_charge(to_player)
			else:
				_backing = false
				velocity = chase_velocity(move_speed)
		State.REPOSITION:
			if dist > sight_range * 1.5:
				_set_state(State.IDLE)
			elif dist <= shoot_range and (_wide_clear(global_position, _player.global_position) \
					or (_has_spot and global_position.distance_to(_spot) < 8.0 and has_line_of_sight())):
				_set_state(State.AWARE)  # comfortable shot from here (or got to the spot)
			else:
				_spot_t -= delta
				if _spot_t <= 0.0:
					_spot_t = 0.5
					_has_spot = _pick_spot()
				velocity = move_toward_point(_spot, move_speed) if _has_spot else chase_velocity(move_speed)
		State.CHARGE:
			if not has_line_of_sight():
				_set_state(State.AWARE)  # lost the shot: no bolts into walls
				return
			_aim_dir = to_player.normalized()
			_update_aim_line()
			if _timer <= 0.0:
				_set_state(State.AIM)
		State.AIM:
			if not has_line_of_sight():
				_set_state(State.AWARE)
				return
			if _timer > aim_lock_time:
				_aim_dir = _lead_dir(to_player, _timer)  # tracks, then commits
			_update_aim_line()
			if _timer <= 0.0:
				_fire()
				_set_state(State.RECOVER)
		State.RECOVER, State.STAGGER:
			if _timer <= 0.0:
				_set_state(State.AWARE)

## Toward where the player will be when a bolt fired in `until_fire` seconds
## reaches them (lead_factor of it, at most max_lead px off).
func _lead_dir(to_player: Vector2, until_fire: float) -> Vector2:
	var v: Vector2 = _player.velocity if _player is CharacterBody2D else Vector2.ZERO
	var aim := to_player
	for i in 3:  # intercept: the flight time depends on where we aim
		var t := maxf(until_fire, 0.0) + aim.length() / BOLT_SPEED
		aim = to_player + (v * t * lead_factor).limit_length(max_lead)
	return aim.normalized() if aim.length() > 1.0 else to_player.normalized()

func _start_charge(to_player: Vector2) -> void:
	_backing = false
	_aim_dir = to_player.normalized()
	_set_state(State.CHARGE)

## Nearest reachable point in the firing band that can see the player.
func _pick_spot() -> bool:
	var map := get_world_2d().navigation_map
	var target := _player.global_position
	var candidates: Array[Vector2] = []
	for r in reposition_rings:
		for i in reposition_samples:
			var p := target + Vector2.from_angle(TAU * i / reposition_samples) * r
			if NavigationServer2D.map_get_closest_point(map, p).distance_to(p) > 2.0:
				continue  # off the navmesh (inside or too close to a wall)
			if _wide_clear(p, target):
				candidates.append(p)
	candidates.sort_custom(func(a, b): return a.distance_squared_to(global_position) < b.distance_squared_to(global_position))
	for p in candidates.slice(0, 5):
		var path := NavigationServer2D.map_get_path(map, global_position, p, true)
		if not path.is_empty() and path[path.size() - 1].distance_to(p) < 4.0:
			_spot = p
			return true
	return false

## True if the line from `from` to `to`, and lines from `shot_margin` to
## each side of `from` converging on `to`, all miss the walls: the shooter
## stands well clear of the corner, while a player hugging a wall still counts.
func _wide_clear(from: Vector2, to: Vector2) -> bool:
	var space := get_world_2d().direct_space_state
	var side := (to - from).orthogonal().normalized() * shot_margin
	for off in [Vector2.ZERO, side, -side]:
		var q := PhysicsRayQueryParameters2D.create(from + off, to, 1)
		q.exclude = [get_rid()]
		if not space.intersect_ray(q).is_empty():
			return false
	return true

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
		State.REPOSITION:
			_spot_t = 0.0
			_has_spot = false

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
