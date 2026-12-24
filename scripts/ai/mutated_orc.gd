extends "res://scripts/ai/enemy.gd"
## Mutated Orc (design doc §7): tests attack pattern recognition.
## Picks a move by distance once aware:
##  - close  -> CLOSE HEAVY: raises the club (tall pose, "!"), slams. Parryable;
##              an unguarded hit staggers 0.5s and knocks back hard. 1s punish.
##  - middle -> LUNGE COMBO: crouch ("!"), then 3 re-aimed lunges. Not
##              parryable: roll out of it. 1s punish after the last lunge.
##  - far    -> STAMPEDE: snorts steam (puffs + "!!"), then charges straight
##              until a wall or time runs out. Not parryable: dodge it. Punish after,
##              unless it ends in slam range: then a quick follow-up slam.
## Anti-bait (playtest 1): no move runs a third time in a row while another
## move is valid at that range (a third stampede becomes chasing in).
## Heavy enemy: hits never stagger it (only a parried slam does), so the
## punish windows are the way in. No class_name, so headless runs can load it.
## The design doc lists a 3s wind-up; these wind-ups are shorter starting points.
##  - close  -> GRAB (playtest 4, E2; `grab_chance` of close moves): arms
##              spread wide ("!"), then a short reach. Can't be blocked or
##              parried: roll through it or step out of reach. Caught = held
##              `grab_hold`, then thrown for big damage (always staggers).
##              A miss leaves it open (grab_whiff_recover).

enum State { IDLE, AWARE, HEAVY_WINDUP, SLAM, COMBO_WINDUP, LUNGE, COMBO_GAP, STEAM, STAMPEDE, RECOVER, STAGGER, GRAB_WINDUP, GRAB, GRAB_HOLD }

@export var sight_range: float = 260.0
@export var chase_speed: float = 60.0
@export var heavy_range: float = 56.0      ## nearer than this: close heavy
@export var combo_range: float = 130.0     ## nearer than this: lunge combo
@export var stampede_min: float = 150.0    ## at least this far: stampede (if off cooldown)
@export var stampede_cooldown: float = 4.0
@export var base_color: Color = Color(0.35, 0.45, 0.35)
@export var parry_stun_time: float = 1.5

@export_group("Close heavy")
@export var heavy_windup: float = 0.8
@export var slam_time: float = 0.15
@export var slam_damage: float = 8.0
@export var slam_stagger_frames: int = 30  ## 0.5s
@export var slam_knockback: float = 260.0
@export var slam_poise: float = 40.0  ## playtest 4, D1: more than a full Guard set, always staggers
@export var heavy_recover: float = 0.75

@export_group("Lunge combo")
@export var combo_windup: float = 0.65
@export var combo_lunges: int = 3
@export var lunge_time: float = 0.2
@export var combo_gap: float = 0.3         ## re-aim pause between lunges
@export var lunge_damage: float = 4.0
@export var lunge_poise: float = 20.0
@export var lunge_stop_distance: float = 30.0
@export var max_lunge_distance: float = 110.0
@export var combo_recover: float = 0.8
@export var blocked_lunge_recover: float = 0.3  ## a lunge stopped by a wall ends the combo

@export_group("Stampede")
@export var steam_time: float = 1.5        ## snorting-steam tell
@export var steam_lock_time: float = 0.3   ## stops tracking this long before charging
@export var stampede_speed: float = 300.0
@export var stampede_max_time: float = 1.2
@export var stampede_damage: float = 6.0
@export var stampede_knockback: float = 320.0
@export var stampede_poise: float = 40.0
@export var stampede_recover: float = 0.9
## Playtest 2: the charge bends toward the player, gently (no sharp turns,
## never back toward someone already passed).
@export var stampede_turn_deg: float = 40.0  ## max turn per second
## Anti-bait: a stampede that ends with the player in slam range goes
## straight into a quick slam (this wind-up) instead of the punish window.
@export var followup_windup: float = 0.45
@export_group("Grab")
@export var can_grab: bool = true
@export_range(0.0, 1.0) var grab_chance: float = 0.35  ## of close-range moves, when allowed
@export var grab_windup: float = 0.5
@export var grab_time: float = 0.15        ## the reach: catches during this window
@export var grab_reach: float = 34.0       ## centre to centre
@export var grab_cone_deg: float = 60.0    ## half-angle in front
@export var grab_step: float = 90.0        ## px/s forward during the reach
@export var grab_hold: float = 1.0
@export var grab_damage: float = 10.0
@export var grab_knockback: float = 300.0
@export var grab_stagger_frames: int = 36
@export var grab_whiff_recover: float = 0.9
@export_group("")

@onready var hitbox: Hitbox = $Hitbox
@onready var sprite: Polygon2D = $Sprite
@onready var tell: Label = $Tell

var state: State = State.IDLE
var _dir: Vector2 = Vector2.DOWN
var _lunge_speed: float = 0.0
var _lunges_left: int = 0
var _cooldown: float = 0.0
var _puff_timer: float = 0.0
var _last_move: StringName = &""  ## heavy / combo / stampede
var _repeats: int = 0             ## how many times in a row _last_move ran
var _lunge_from: Vector2          ## where the current lunge started
var _holding: bool = false        ## the player is in our grab

func _ready() -> void:
	super._ready()
	hitbox.hit.connect(func(_t): hitbox.active = false)  # one hit per swing/lunge/charge
	_set_state(State.IDLE)

func _is_aware() -> bool:
	return state != State.IDLE

func _restore_aware() -> void:
	_set_state(State.AWARE)

func _debug_text() -> String:
	return "%s [%s]" % [name, State.keys()[state]]

func _on_player_dead() -> void:
	_release_player()
	if state != State.IDLE:
		_set_state(State.IDLE)

func _think(delta: float, to_player: Vector2) -> void:
	var dist := to_player.length()
	var dir := to_player / dist if dist > 0.001 else _dir
	_cooldown -= delta
	match state:
		State.IDLE:
			if _can_notice(dist, sight_range):
				_set_state(State.AWARE)
		State.AWARE:
			if dist > sight_range * 1.5:
				_set_state(State.IDLE)
			elif not has_line_of_sight():
				velocity = chase_velocity(chase_speed)  # no attacking into walls
			elif dist < heavy_range:
				# Heavy and combo are both valid this close: alternate after two repeats.
				if can_grab and _allowed(&"grab") and randf() < grab_chance:
					_note_move(&"grab")
					_dir = dir
					_set_state(State.GRAB_WINDUP)
				elif _allowed(&"heavy") or not _clear_path_to(_player.global_position, lunge_stop_distance):
					_start_heavy(dir)
				else:
					_start_combo(dir, dist)
			elif not _clear_path_to(_player.global_position, lunge_stop_distance):
				# Playtest 2: the thin sight ray can see past a corner the body
				# can't pass; lunging there just hits the wall. Go around.
				velocity = chase_velocity(chase_speed)
			elif dist < combo_range:
				_start_combo(dir, dist)  # the only move at this range
			elif dist >= stampede_min and _cooldown <= 0.0 and _allowed(&"stampede"):
				_note_move(&"stampede")
				_dir = dir
				_set_state(State.STEAM)
			else:
				velocity = chase_velocity(chase_speed)
		State.HEAVY_WINDUP:
			if _timer > heavy_windup * 0.3:
				_dir = dir  # tracks, then commits to the slam direction
			if _timer <= 0.0:
				_set_state(State.SLAM)
		State.SLAM:
			if _timer <= 0.0:
				_set_state(State.RECOVER, heavy_recover)
		State.COMBO_WINDUP:
			if _timer > combo_windup * 0.3:
				_aim(dir, dist)
			if _timer <= 0.0:
				_set_state(State.LUNGE)
		State.LUNGE:
			velocity = _dir * _lunge_speed
			if _timer <= 0.0:
				_lunges_left -= 1
				var planned := _lunge_speed * lunge_time
				if global_position.distance_to(_lunge_from) < planned * 0.25:
					# Walled: stop the combo and path around instead of re-lunging.
					_force_nav_t = force_nav_time
					_set_state(State.RECOVER, blocked_lunge_recover)
				elif _lunges_left > 0:
					_set_state(State.COMBO_GAP)
				else:
					_set_state(State.RECOVER, combo_recover)
		State.COMBO_GAP:
			_aim(dir, dist)
			if _timer <= 0.0:
				_set_state(State.LUNGE)
		State.STEAM:
			if _timer > steam_lock_time:
				_dir = dir
			_puff_timer -= delta
			if _puff_timer <= 0.0:
				_puff_timer = 0.15
				_puff()
			if _timer <= 0.0:
				_set_state(State.STAMPEDE)
		State.STAMPEDE:
			if _dir.dot(dir) > 0.2:  # player still ahead: bend toward them a little
				var max_turn := deg_to_rad(stampede_turn_deg) * delta
				_dir = _dir.rotated(clampf(_dir.angle_to(dir), -max_turn, max_turn))
				hitbox.position = _dir * 14.0
			velocity = _dir * stampede_speed
			# Ends on hitting a wall (after the first few ticks) or when time runs out.
			var ran := stampede_max_time - _timer
			if _timer <= 0.0 or (ran > 0.1 and get_slide_collision_count() > 0):
				if dist < heavy_range:
					_start_heavy(dir, followup_windup)  # dodged up close: no free punish
				else:
					_set_state(State.RECOVER, stampede_recover)
		State.RECOVER, State.STAGGER:
			if _timer <= 0.0:
				_set_state(State.AWARE)
		State.GRAB_WINDUP:
			if _timer > grab_windup * 0.3:
				_dir = dir  # tracks, then commits
			if _timer <= 0.0:
				_set_state(State.GRAB)
		State.GRAB:
			velocity = _dir * grab_step
			if _in_grab_reach(to_player) and _player.grab(self, ceili((grab_hold + 0.5) * 60.0)):
				_set_state(State.GRAB_HOLD)
			elif _timer <= 0.0:
				_set_state(State.RECOVER, grab_whiff_recover)
		State.GRAB_HOLD:
			_player.global_position = global_position + _dir * (_body_radius + 12.0)
			if _timer <= 0.0:
				_throw()
				_set_state(State.RECOVER, heavy_recover)

## The player is in front of us, close enough, and not in a roll's i-frames
## (the player checks those too).
func _in_grab_reach(to_player: Vector2) -> bool:
	var reach := grab_reach * (float(get(&"reach_mult")) if get(&"reach_mult") != null else 1.0)
	return to_player.length() <= reach and absf(_dir.angle_to(to_player)) <= deg_to_rad(grab_cone_deg)

## Let go and hit: the hitbox carries the throw's stagger and shove, poise
## can't hold it, guard was dropped by the grab, and it can't be parried.
func _throw() -> void:
	_release_player()
	hitbox.damage = grab_damage
	hitbox.poise_damage = 999.0
	hitbox.parryable = false
	hitbox.stagger_frames = grab_stagger_frames
	hitbox.knockback = grab_knockback
	_player.hurtbox.take_hit(grab_damage, self, false, hitbox)

func _release_player() -> void:
	if _holding and is_instance_valid(_player) and _player.get(&"_grab_by") == self:
		_player.release_grab()
	_holding = false

func _start_heavy(dir: Vector2, windup: float = 0.0) -> void:
	_note_move(&"heavy")
	_dir = dir
	_set_state(State.HEAVY_WINDUP, windup)

func _start_combo(dir: Vector2, dist: float) -> void:
	_note_move(&"combo")
	_aim(dir, dist)
	_set_state(State.COMBO_WINDUP)

## False if `move` already ran twice in a row.
func _allowed(move: StringName) -> bool:
	return not (_last_move == move and _repeats >= 2)

func _note_move(move: StringName) -> void:
	if move == _last_move:
		_repeats += 1
	else:
		_last_move = move
		_repeats = 1

## Point the next lunge at the player, stopping just inside hit range.
func _aim(dir: Vector2, dist: float) -> void:
	_dir = dir
	_lunge_speed = clampf(dist - lunge_stop_distance, 24.0, max_lunge_distance) / lunge_time

func _set_state(s: State, time: float = 0.0) -> void:
	if s != State.GRAB_HOLD:
		_release_player()  # dying, reset or anything else lets go
	state = s
	hitbox.active = false
	tell.visible = false
	sprite.scale = Vector2.ONE
	sprite.color = base_color
	match s:
		State.HEAVY_WINDUP:
			_timer = time if time > 0.0 else heavy_windup
			_show_tell("!")
			sprite.scale = Vector2(0.8, 1.4)       # club raised overhead
			sprite.color = Color(1.0, 0.9, 0.2)    # yellow = wind-up
		State.SLAM:
			_timer = slam_time
			sprite.scale = Vector2(1.35, 0.75)     # club comes down
			sprite.color = Color(1.0, 0.25, 0.2)   # red = damaging
			_arm(slam_damage, true, slam_stagger_frames, slam_knockback, 26.0, 1.6, slam_poise)
		State.COMBO_WINDUP:
			_timer = combo_windup
			_lunges_left = combo_lunges
			_show_tell("!")
			sprite.scale = Vector2(1.3, 0.8)       # crouch, like the goblins' lunge
			sprite.color = Color(1.0, 0.9, 0.2)
		State.LUNGE:
			_timer = lunge_time
			_lunge_from = global_position
			sprite.color = Color(1.0, 0.25, 0.2)
			_arm(lunge_damage, false, 0, 0.0, 18.0, 1.0, lunge_poise)
		State.COMBO_GAP:
			_timer = combo_gap
			sprite.scale = Vector2(1.2, 0.85)
			sprite.color = Color(1.0, 0.6, 0.2)    # orange = more coming
		State.STEAM:
			_timer = steam_time
			_puff_timer = 0.0
			_show_tell("!!")
			sprite.scale = Vector2(1.15, 0.9)      # head down, pawing
			sprite.color = Color(1.0, 0.9, 0.2)
		State.STAMPEDE:
			_timer = stampede_max_time
			_cooldown = stampede_cooldown
			sprite.scale = Vector2(1.2, 0.9)
			sprite.color = Color(1.0, 0.25, 0.2)
			_arm(stampede_damage, false, 24, stampede_knockback, 14.0, 1.2, stampede_poise)
		State.RECOVER:
			_timer = time
			sprite.color = Color(0.5, 0.5, 0.6)    # grey = vulnerable
		State.STAGGER:
			_timer = time
			sprite.color = Color.WHITE
		State.GRAB_WINDUP:
			_timer = grab_windup
			_show_tell("!")
			sprite.scale = Vector2(1.5, 0.8)       # arms spread wide
			sprite.color = Color(1.0, 0.9, 0.2)
		State.GRAB:
			_timer = grab_time
			sprite.scale = Vector2(1.3, 0.9)
			sprite.color = Color(1.0, 0.25, 0.2)
		State.GRAB_HOLD:
			_timer = grab_hold
			_holding = true
			sprite.scale = Vector2(1.15, 1.15)     # squeezing
			sprite.color = Color(1.0, 0.25, 0.2)

func _show_tell(text: String) -> void:
	tell.text = text
	tell.visible = true

## Configure the single hitbox for the current move and switch it on.
func _arm(damage: float, parryable: bool, stagger: int, push: float, reach: float, size: float, poise: float = 10.0) -> void:
	hitbox.damage = damage
	hitbox.poise_damage = poise
	hitbox.parryable = parryable
	hitbox.stagger_frames = stagger
	hitbox.knockback = push
	hitbox.position = _dir * reach
	hitbox.scale = Vector2.ONE * size
	hitbox.active = true

## Snorting steam: a grey puff that drifts up from the head and fades.
func _puff() -> void:
	var p := Polygon2D.new()
	var pts := PackedVector2Array()
	for i in 8:
		pts.append(Vector2.from_angle(TAU * i / 8.0) * 3.5)
	p.polygon = pts
	p.color = Color(0.9, 0.9, 0.9, 0.85)
	p.z_index = 5
	get_parent().add_child(p)
	p.global_position = global_position + Vector2(randf_range(-9.0, 9.0), -20.0)
	var tw := p.create_tween().set_parallel()
	tw.tween_property(p, "position:y", p.position.y - 16.0, 0.6)
	tw.tween_property(p, "scale", Vector2(2.0, 2.0), 0.6)
	tw.tween_property(p, "modulate:a", 0.0, 0.6)
	tw.chain().tween_callback(p.queue_free)

## Only the slam is parryable: a parry leaves it wide open.
func on_parried() -> void:
	_set_state(State.STAGGER, parry_stun_time)

func _on_death() -> void:
	_release_player()
	hitbox.active = false
	tell.visible = false

func _on_reset() -> void:
	_cooldown = 0.0
	_last_move = &""
	_repeats = 0
	_set_state(State.IDLE)
