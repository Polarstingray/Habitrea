class_name DrunkGoblin
extends "res://scripts/ai/enemy.gd"
## Drunk Goblin (design doc §7): teaches basic timing.
## IDLE -> AWARE -> WINDUP (0.5s telegraph) -> LUNGE -> RECOVER (punish window).
## Every attack has a readable tell and a clean counter-window.
## Ambush lever puller (playtest 2): `go_pull_lever(lever)` sends it running
## to the lever (orange, ignores the player) and pulling it (GO_LEVER ->
## PULLING); hits stagger it and cancel the pull, then it heads back.
##
## Playtest 4, E2 (one new attack per goblin type):
##  - Follow-up sweep (`sweep_chance`, the Drunk Goblin): after a lunge, if the
##    player is still close, sometimes SWEEP_WINDUP (wide orange crouch, "!")
##    -> SWEEP (a spin hitting all around it) instead of recovering at once.
##    Punishes greed in the lunge's recovery; roll or step back.
##  - Leap opener (`can_leap`, the Mutated Goblin): the first time it has the
##    player 70-170 px away after noticing them, LEAP_WINDUP (crouch, a ring
##    where it will land) -> LEAP (commits to that spot, swells in the air,
##    hits don't stop it) -> LAND (a burst around it) -> RECOVER. Once per
##    awareness: losing the player (IDLE) or a reset re-arms it.

enum State { IDLE, AWARE, WINDUP, LUNGE, RECOVER, STAGGER, GO_LEVER, PULLING, SWEEP_WINDUP, SWEEP, LEAP_WINDUP, LEAP, LAND }

@export var sight_range: float = 160.0
@export var attack_range: float = 70.0
@export var chase_speed: float = 84.0  ## playtest 3: 60 -> 84, with walk 68 -> 96
@export var windup_time: float = 0.5       ## telegraph
@export var lunge_time: float = 0.25
@export var lunge_stop_distance: float = 28.0  ## lunge ends this far from the player: in hit range, outside overlap
@export var max_lunge_distance: float = 100.0
@export var recover_time: float = 1.0      ## punish window
@export var stagger_time: float = 0.35
@export var swings: int = 1                ## hits per lunge (>1 = multi-hit, e.g. Mutated Goblin)
@export var base_color: Color = Color(0.4, 0.7, 0.3)
@export var parry_stun_time: float = 1.0  ## opened up after being parried
@export var kick_stun_time: float = 0.9   ## E2: a kick staggers this long (a hit: stagger_time)
@export var lever_run_mult: float = 0.85  ## speed toward the ambush lever, x chase_speed (~72 px/s, the old 1.2 x 60)
@export var lever_reach: float = 14.0     ## pulls once this close to the lever
@export_group("Follow-up sweep")
@export var sweep_chance: float = 0.0     ## per lunge; 0 = never (the Drunk Goblin's scene sets it)
@export var sweep_trigger: float = 52.0   ## only if the player is this close when the lunge ends
@export var sweep_windup: float = 0.4
@export var sweep_time: float = 0.2
@export var sweep_radius: float = 30.0
@export var sweep_damage: float = 3.0
@export_group("Leap opener")
@export var can_leap: bool = false        ## the Mutated Goblin's scene sets it
@export var leap_min: float = 70.0
@export var leap_max: float = 170.0
@export var leap_windup: float = 0.5
@export var leap_time: float = 0.45
@export var land_time: float = 0.12
@export var land_radius: float = 26.0
@export var leap_damage: float = 5.0
@export var leap_poise: float = 20.0
## Playtest (after step 2): running at it or under it beat the leap. It now
## aims where the player is heading, locks in later, steers a little in the
## air, and answers a player who closes in during the crouch with its flurry.
@export var leap_commit: float = 0.2      ## share of the crouch left when the ring stops following
@export var leap_lead: float = 0.8        ## share of the player's velocity led over crouch + flight
@export var leap_lead_max: float = 80.0   ## px
@export var leap_air_steer: float = 40.0  ## px/s the landing spot drifts toward the player in the air
@export var leap_abort: float = 48.0      ## the player this close during the crouch: flurry instead
@export_group("")

@onready var hitbox: Hitbox = $Hitbox
@onready var sprite: Polygon2D = $Sprite
@onready var tell: Label = $Tell

var state: State = State.IDLE
var _dir: Vector2 = Vector2.DOWN
var _lunge_speed: float = 0.0
var _swing: int = 0
var _since_hit: float = 99.0  ## sec since our last landed hit (flurry spacing)
var _rearm: bool = false      ## a new swing window started; arm when spacing allows
var _lever: Node2D = null     ## ambush lever to pull (ambush_lever.gd), if sent to one
var rng := RandomNumberGenerator.new()  ## sweep rolls; tests seed or replace it
var _leap_used: bool = false
var _leap_from: Vector2
var _leap_to: Vector2
var _leap_mark: Polygon2D     ## ring on the floor where the leap lands
var _pvel: Vector2 = Vector2.ZERO  ## the player's smoothed velocity (leap lead)
var _hit_shape: CollisionShape2D
var _base_damage: float
var _base_poise: float
var _body_r: float = 9.0

func _ready() -> void:
	super._ready()
	rng.randomize()
	_hit_shape = hitbox.get_node("CollisionShape2D")
	_base_damage = hitbox.damage
	_base_poise = hitbox.poise_damage
	if _hit_shape.shape is CircleShape2D:
		_body_r = (_hit_shape.shape as CircleShape2D).radius
	if can_leap:
		_build_leap_mark()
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

## Ambush: run to `lever` and pull it (that shuts the gates).
func go_pull_lever(lever: Node2D) -> void:
	_lever = lever
	_set_state(State.GO_LEVER)

func _lever_wanted() -> bool:
	return is_instance_valid(_lever) and not _lever.broken and not _lever.is_pulled

## After a stagger / recovery: back to the lever if it still needs pulling.
func _resume() -> void:
	if _lever_wanted():
		_set_state(State.GO_LEVER)
	else:
		_lever = null
		_set_state(State.AWARE)

func _think(delta: float, to_player: Vector2) -> void:
	match state:
		State.GO_LEVER:
			if not _lever_wanted():
				_resume()
			elif global_position.distance_to(_lever.global_position) <= lever_reach:
				_set_state(State.PULLING)
				_lever.start_pull()
			else:
				velocity = move_toward_point(_lever.global_position, chase_speed * lever_run_mult)
		State.PULLING:
			if not is_instance_valid(_lever) or _lever.is_pulled or _lever.broken:
				_lever = null
				_set_state(State.AWARE)
		State.IDLE:
			if _can_notice(to_player.length(), sight_range):
				_set_state(State.AWARE)
		State.AWARE:
			if to_player.length() > sight_range * 1.5:
				_set_state(State.IDLE)
			elif _wants_leap(to_player):
				_set_state(State.LEAP_WINDUP)
			elif to_player.length() <= attack_range and has_line_of_sight() \
					and _clear_path_to(_player.global_position, lunge_stop_distance):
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
				if sweep_chance > 0.0 and to_player.length() <= sweep_trigger and rng.randf() < sweep_chance:
					_set_state(State.SWEEP_WINDUP)
				else:
					_set_state(State.RECOVER)
		State.SWEEP_WINDUP:
			if _timer <= 0.0:
				_set_state(State.SWEEP)
		State.SWEEP:
			sprite.rotation += delta * TAU / sweep_time  # one full spin
			if _timer <= 0.0:
				_set_state(State.RECOVER)
		State.LEAP_WINDUP:
			_track_player_velocity(delta)
			if to_player.length() < leap_abort:
				# Ran in on the crouch: pounce with the flurry from here.
				_dir = to_player.normalized()
				_lunge_speed = clampf(to_player.length() - lunge_stop_distance, 24.0, max_lunge_distance) / lunge_time
				_set_state(State.LUNGE)
				return
			# Aims where the player is heading until the last `leap_commit`, then the ring stays put.
			if _timer > leap_windup * leap_commit:
				_aim_leap(_leap_target(to_player, _timer + leap_time))
			_leap_mark.global_position = _leap_to
			if _timer <= 0.0:
				_set_state(State.LEAP)
		State.LEAP:
			var t := 1.0 - _timer / leap_time
			# A little steering toward the player; a roll still clears the ring.
			var want := _player.global_position - _leap_to
			_leap_to += want.limit_length(leap_air_steer * delta)
			_leap_mark.global_position = _leap_to
			velocity = (_leap_to - global_position) / maxf(_timer, delta)
			sprite.scale = Vector2.ONE * (1.0 + 0.4 * sin(clampf(t, 0.0, 1.0) * PI))
			if _timer <= 0.0:
				_set_state(State.LAND)
		State.LAND:
			if _timer <= 0.0:
				_set_state(State.RECOVER)
		State.RECOVER, State.STAGGER:
			if _timer <= 0.0:
				_resume()

func _set_state(s: State) -> void:
	if state == State.PULLING and s != State.PULLING and is_instance_valid(_lever):
		_lever.cancel_pull()  # interrupted: the handle springs back
	state = s
	hitbox.active = false
	hitbox.damage = _base_damage
	hitbox.poise_damage = _base_poise
	_hit_shape.scale = Vector2.ONE
	tell.visible = false
	sprite.scale = Vector2.ONE
	sprite.rotation = 0.0
	sprite.color = base_color
	if _leap_mark:
		_leap_mark.visible = s == State.LEAP_WINDUP or s == State.LEAP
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
		State.SWEEP_WINDUP:
			_timer = sweep_windup
			tell.visible = true
			sprite.scale = Vector2(1.5, 0.7)      # wide: about to spin
			sprite.color = Color(1.0, 0.7, 0.15)  # orange-yellow: a different wind-up from the lunge
		State.SWEEP:
			_timer = sweep_time
			_arm_burst(sweep_radius, sweep_damage, _base_poise)
			sprite.scale = Vector2(1.5, 0.8)
			sprite.color = Color(1.0, 0.25, 0.2)
		State.LEAP_WINDUP:
			_timer = leap_windup
			_leap_used = true
			_pvel = _player.velocity if _player is CharacterBody2D else Vector2.ZERO
			_aim_leap(_leap_target(_player.global_position - global_position, leap_windup + leap_time) if _player else Vector2.ZERO)
			tell.visible = true
			sprite.scale = Vector2(1.25, 0.65)    # deep crouch
			sprite.color = Color(1.0, 0.9, 0.2)
		State.LEAP:
			_timer = leap_time
			_leap_from = global_position
			sprite.color = Color(1.0, 0.6, 0.25)  # in the air: not damaging yet
		State.LAND:
			_timer = land_time
			_arm_burst(land_radius, leap_damage, leap_poise)
			sprite.scale = Vector2(1.3, 1.3)
			sprite.color = Color(1.0, 0.25, 0.2)
		State.IDLE:
			_leap_used = false  # lost the player: the next sighting opens with a leap again
		State.GO_LEVER:
			sprite.color = Color(1.0, 0.55, 0.15)  # orange = going for the lever
		State.PULLING:
			sprite.color = Color(1.0, 0.55, 0.15)
			sprite.scale = Vector2(0.9, 1.15)     # reaching up for the handle

## Hit everything within `radius` (the hitbox grown around the body).
func _arm_burst(radius: float, damage: float, poise: float) -> void:
	hitbox.position = Vector2.ZERO
	_hit_shape.scale = Vector2.ONE * (radius / _body_r)
	hitbox.damage = damage
	hitbox.poise_damage = poise
	hitbox.active = true

## Leap opener: once per awareness, at mid range, with a clear straight line.
func _wants_leap(to_player: Vector2) -> bool:
	if not can_leap or _leap_used or _player == null:
		return false
	var d := to_player.length()
	if d < leap_min:
		_leap_used = true  # already too close: no opener this time
		return false
	return d <= leap_max and has_line_of_sight() and _clear_path_to(_player.global_position, lunge_stop_distance)

func _track_player_velocity(delta: float) -> void:
	if _player is CharacterBody2D:
		_pvel = _pvel.lerp((_player as CharacterBody2D).velocity, 1.0 - exp(-delta / 0.15))

## Where to land, relative to us: the player plus their (smoothed) velocity
## over `ahead` seconds, scaled by leap_lead and capped at leap_lead_max.
func _leap_target(to_player: Vector2, ahead: float) -> Vector2:
	return to_player + (_pvel * ahead * leap_lead).limit_length(leap_lead_max)

## Land on the player's spot (at most leap_max away), short of any wall.
func _aim_leap(to_player: Vector2) -> void:
	var target := global_position + to_player.limit_length(leap_max)
	var q := PhysicsRayQueryParameters2D.create(global_position, target, 1)
	var hit := get_world_2d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		target = hit.position - to_player.normalized() * (_body_r + 2.0)
	_leap_to = target

func _build_leap_mark() -> void:
	_leap_mark = Polygon2D.new()
	_leap_mark.top_level = true  # stays on the floor where it lands, not on us
	_leap_mark.z_index = -1
	_leap_mark.color = Color(1.0, 0.35, 0.2, 0.35)
	var pts := PackedVector2Array()
	for i in 16:
		pts.append(Vector2.from_angle(i * TAU / 16) * land_radius)
	_leap_mark.polygon = pts
	_leap_mark.visible = false
	add_child(_leap_mark)

## The player parried our attack: cancel it and leave us wide open.
func on_parried() -> void:
	_set_state(State.STAGGER)
	_timer = parry_stun_time

## E2: a kick in a wind-up (or while idle, chasing, recovering) reels it for
## longer than a hit. Committed attacks shrug it off like any hit.
func on_kicked() -> void:
	if state not in [State.LUNGE, State.SWEEP, State.LEAP, State.LAND]:
		_set_state(State.STAGGER)
		_timer = kick_stun_time

## Committed attacks (lunge, sweep, leap, landing) don't stop for hits; wind-ups do.
func _on_damaged(_hp: float, _max: float) -> void:
	if not dead and state not in [State.LUNGE, State.SWEEP, State.LEAP, State.LAND]:
		_set_state(State.STAGGER)

func _on_death() -> void:
	hitbox.active = false
	tell.visible = false
	if _leap_mark:
		_leap_mark.visible = false
	if state == State.PULLING and is_instance_valid(_lever):
		_lever.cancel_pull()
	_lever = null

func _on_reset() -> void:
	_lever = null
	_set_state(State.IDLE)
