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
## Playtest 4, E2: a player who gets right up close (within shove_range,
## while it's backing off, repositioning or lining up a shot) is shoved away:
## a short "!" brace, then a burst around it that knocks them back and
## staggers. Parryable. Not out of its post-shot RECOVER (the punish window).
## A kick (guard break) knocks it out of its aim and reels it longer.

enum State { IDLE, AWARE, CHARGE, AIM, RECOVER, STAGGER, REPOSITION, SHOVE_WINDUP, SHOVE }

const BOLT_SCENE := preload("res://scenes/enemies/crossbow_bolt.tscn")

@export var sight_range: float = 260.0
@export var shoot_range: float = 220.0
@export var min_distance: float = 90.0     ## closer than this and it backs away
@export var move_speed: float = 76.0  ## playtest 3: 55 -> 76
@export var charge_time: float = 0.4
@export var aim_time: float = 1.0
@export var aim_lock_time: float = 0.18    ## aim stops tracking this long before the shot (playtest 4: 0.25 -> 0.18, roll on the thick line)
@export var recover_time: float = 1.2      ## punish window
@export var stagger_time: float = 0.35
@export var aim_line_length: float = 240.0
@export var stuck_time: float = 0.5        ## backing off this long without gaining ~4 px: shoot anyway
@export var reposition_rings: Array[float] = [120.0, 170.0, 210.0]
@export var reposition_samples: int = 12   ## candidate points per ring
## REPOSITION wants a lane this wide (each side of the centre line) clear
## of walls, so a small step by the player doesn't break the shot at once.
@export var shot_margin: float = 14.0
## Playtest 4 aim (rework after the C2 playtest). The aim line turns toward
## its target at most `turn_rate`, so a roll or a sudden turn can't snap it,
## and freezes for `aim_lock_time` before the shot: the thick line is the
## shot, and rolling on it is the sure dodge. Each shot is one of two kinds:
##  - lead: aims where the player will be when the bolt arrives (smoothed
##    velocity x the locked window + the bolt's flight, not the whole
##    windup, so a sudden stop is off by a few dozen px, not 110), clipped at the
##    first wall in the player's way, and aimed straight at them if the goblin
##    can't see the led point (no bolts into hallway walls).
##  - direct (`direct_shot_chance` of shots): aims at the player, so stopping
##    on the line doesn't beat every shot either.
@export var lead_factor: float = 1.0       ## 1 = full lead, 0 = never lead
@export var max_lead: float = 120.0        ## px: enough for a walker at the edge of shoot range
@export var turn_rate: float = 2.5         ## rad/s the aim line can turn
@export var vel_smoothing: float = 0.25    ## s: the player's velocity is averaged over about this long
@export_range(0.0, 1.0) var direct_shot_chance: float = 0.33
const PLAYER_RADIUS := 10.0
@export var bolt_speed: float = 520.0      ## px/s. Playtest 4: 260 -> 520, the player's light crossbow shot
@export_group("Shove")
@export var shove_range: float = 30.0      ## centre to centre: bodies about touching
@export var shove_windup: float = 0.3
@export var shove_time: float = 0.1
@export var shove_radius: float = 26.0
@export var shove_damage: float = 2.0
@export var shove_knockback: float = 300.0
@export var shove_stagger_frames: int = 20
@export var shove_poise: float = 15.0
@export var shove_cooldown: float = 2.0
@export var shove_recover: float = 0.4     ## then back to keeping its distance
@export var parry_stun_time: float = 1.0
@export var kick_stun_time: float = 0.9
@export_group("")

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
var _vel_avg: Vector2 = Vector2.ZERO  ## the player's smoothed velocity
var _direct_shot: bool = false    ## this shot aims at the player, not ahead
var rng := RandomNumberGenerator.new()
var _shove_cd: float = 0.0
var hitbox: Hitbox  ## the shove's burst, built in _ready (the scene has none)

func _ready() -> void:
	_build_shove_hitbox()  # before super: its first _set_state switches it off
	super._ready()
	health.changed.connect(_on_damaged)
	rng.randomize()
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
	var v: Vector2 = _player.velocity if _player is CharacterBody2D else Vector2.ZERO
	_vel_avg = _vel_avg.lerp(v, 1.0 - exp(-delta / maxf(vel_smoothing, 0.001)))
	if state != State.AWARE:
		_backing = false
	_shove_cd -= delta
	if dist < shove_range and _shove_cd <= 0.0 and state in [State.AWARE, State.REPOSITION, State.CHARGE, State.AIM]:
		_set_state(State.SHOVE_WINDUP)
		return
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
			_turn_aim(to_player, delta)
			_update_aim_line()
			if _timer <= 0.0:
				_set_state(State.AIM)
		State.AIM:
			if not has_line_of_sight():
				_set_state(State.AWARE)
				return
			if _timer > aim_lock_time:
				_turn_aim(to_player, delta)  # tracks, then commits
			_update_aim_line()
			if _timer <= 0.0:
				_fire()
				_set_state(State.RECOVER)
		State.RECOVER, State.STAGGER:
			if _timer <= 0.0:
				_set_state(State.AWARE)
		State.SHOVE_WINDUP:
			if _timer <= 0.0:
				_set_state(State.SHOVE)
		State.SHOVE:
			if _timer <= 0.0:
				_set_state(State.RECOVER)
				_timer = shove_recover

## Turn the aim line toward this shot's target, at most turn_rate.
func _turn_aim(to_player: Vector2, delta: float) -> void:
	var want := _shot_point(to_player)
	if want.length() < 1.0:
		return
	var turn := _aim_dir.angle_to(want)
	_aim_dir = _aim_dir.rotated(clampf(turn, -turn_rate * delta, turn_rate * delta)).normalized()

## Where this shot wants to go, relative to the goblin.
func _shot_point(to_player: Vector2) -> Vector2:
	if _direct_shot or lead_factor <= 0.0:
		return to_player
	var space := get_world_2d().direct_space_state
	var player_pos := global_position + to_player
	var aim := to_player
	for i in 4:  # intercept: the flight time depends on where we aim
		var t := aim_lock_time + aim.length() / bolt_speed  # the aim freezes, then the bolt flies
		aim = to_player + (_vel_avg * t * lead_factor).limit_length(max_lead)
	var lead := aim - to_player
	if lead.length() > 1.0:
		# the player can't walk through walls: stop the prediction at the first one
		var q := PhysicsRayQueryParameters2D.create(player_pos, player_pos + lead + lead.normalized() * PLAYER_RADIUS, 1)
		q.exclude = [_player.get_rid()] if _player is CollisionObject2D else []
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var reach := maxf(player_pos.distance_to(hit.position) - PLAYER_RADIUS, 0.0)
			aim = to_player + lead.normalized() * minf(reach, lead.length())
	# can't see the led point (a hallway corner, a doorframe): aim at the player
	var los := PhysicsRayQueryParameters2D.create(global_position, global_position + aim, 1)
	los.exclude = [get_rid()]
	if not space.intersect_ray(los).is_empty():
		return to_player
	return aim

func _start_charge(to_player: Vector2) -> void:
	_backing = false
	_aim_dir = to_player.normalized()
	_direct_shot = rng.randf() < direct_shot_chance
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
	hitbox.active = false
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
		State.AIM:
			_timer = aim_time
			sprite.color = Color(1.0, 0.55, 0.2)   # orange = aiming
		State.RECOVER:
			_timer = recover_time
			sprite.color = Color(0.5, 0.5, 0.6)    # grey = vulnerable
		State.STAGGER:
			_timer = stagger_time
			sprite.color = Color.WHITE
		State.REPOSITION:
			_spot_t = 0.0
			_has_spot = false
		State.SHOVE_WINDUP:
			_timer = shove_windup
			_shove_cd = shove_cooldown
			tell.visible = true                    # "!" tell
			sprite.scale = Vector2(0.85, 1.2)      # braces, crossbow pulled in
			sprite.color = Color(1.0, 0.9, 0.2)    # yellow = wind-up
		State.SHOVE:
			_timer = shove_time
			sprite.scale = Vector2(1.3, 0.85)
			sprite.color = Color(1.0, 0.25, 0.2)   # red = damaging
			hitbox.active = true

## The shove: a circle around the body, layers like every enemy hitbox.
func _build_shove_hitbox() -> void:
	hitbox = Hitbox.new()
	hitbox.name = "ShoveHitbox"
	hitbox.collision_layer = 8
	hitbox.collision_mask = 16
	hitbox.damage = shove_damage
	hitbox.knockback = shove_knockback
	hitbox.stagger_frames = shove_stagger_frames
	hitbox.poise_damage = shove_poise
	hitbox.parryable = true
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = shove_radius
	shape.shape = circle
	hitbox.add_child(shape)
	add_child(hitbox)
	hitbox.owner = self  # the hitbox skips its owner's own hurtbox
	hitbox.hit.connect(func(_t): hitbox.active = false)  # one hit per shove

## Parried shove: wide open, like the goblins.
func on_parried() -> void:
	_set_state(State.STAGGER)
	_timer = parry_stun_time

## E2: a kick breaks its aim (or brace) and reels it longer than a hit.
func on_kicked() -> void:
	_set_state(State.STAGGER)
	_timer = kick_stun_time

## The aim line: thin while tracking, thick and red once locked. Playtest 4:
## shown only in dev mode (F3); the player reads the "!" and the goblin's
## colour (yellow charging, orange aiming) instead.
func _update_aim_line() -> void:
	aim_line.visible = DevMode.enabled
	var locked := state == State.AIM and _timer <= aim_lock_time
	aim_line.points = PackedVector2Array([_aim_dir * 12.0, _aim_dir * aim_line_length])
	aim_line.width = 3.0 if locked else 1.0
	aim_line.default_color = Color(1.0, 0.2, 0.2, 0.9) if locked else Color(1.0, 0.8, 0.3, 0.5)

func _fire() -> void:
	var bolt := BOLT_SCENE.instantiate()
	bolt.direction = _aim_dir
	bolt.shooter = self
	bolt.speed = bolt_speed
	bolt.position = global_position + _aim_dir * 14.0
	get_parent().add_child(bolt, true)

func _on_damaged(_hp: float, _max: float) -> void:
	if not dead and state != State.RECOVER:
		_set_state(State.STAGGER)  # getting hit interrupts charge/aim

func _on_death() -> void:
	hitbox.active = false
	tell.visible = false
	aim_line.visible = false

func _on_reset() -> void:
	_shove_cd = 0.0
	get_tree().call_group(&"bolts", &"queue_free")
	_set_state(State.IDLE)
