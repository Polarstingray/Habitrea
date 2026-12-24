class_name Player
extends CharacterBody2D
## Grey-box player: 8-way move, dodge roll with i-frames, stamina.
## Numbers are placeholders from design doc §5. Roll timing is in physics
## ticks (60/sec) so i-frames are frame-accurate.

signal stamina_changed(value: float, max_value: float)
signal parried(source: Node)

@export var move_speed: float = 96.0  ## walk: 3 units/s, 1 unit = 32 px. Playtest 3: 128 -> 68 -> 96; beats goblins (84), not mutated goblins (100)
## Sprint (playtest 2): hold Space while moving. A tap (released before
## sprint_hold_frames) rolls instead, on release.
@export var sprint_speed: float = 5.0 * 32.0  ## the old walk speed
@export var sprint_cost: float = 4.0          ## stamina per second; pauses regen like any spend
@export var sprint_hold_frames: int = 10      ## Space held this long = sprint, shorter = roll
## Roll speed = roll_distance * 60 / roll_frames = 192 px/s, 1.2x sprint
## speed: the roll's real advantage is its i-frames, not ground covered.
@export var roll_distance: float = 2.4 * 32.0
@export var roll_frames: int = 24           ## whole roll duration (0.4 s)
@export var iframes: int = 11               ## invulnerable frames at roll start
@export var roll_cost: float = 4.0
var max_stamina: float = 20.0              ## from Stats (Stamina), see _apply_stats
@export var stamina_regen: float = 2.0      ## per sec
@export var regen_delay: float = 2.25        ## sec after use

@onready var health: Health = $Health
@onready var hurtbox: Hurtbox = $Hurtbox
@onready var attack_hitbox: Hitbox = $AttackHitbox
@onready var sprite: Polygon2D = $Sprite
var lock_on: Node2D  ## scripts/player/lock_on.gd, created in _ready

@export var stagger_frames: int = 15       ## hit reaction: control lost
@export var knockback_speed: float = 200.0
## Poise (playtest 4, D1): unguarded hits take poise_damage from a meter the
## size of the worn armor's poise (Inventory.poise()). While some is left the
## hit only does damage: no stagger, no knockback, nothing cancelled. The hit
## that empties it staggers as usual and refills it. It also refills after
## poise_reset_time with no hits.
@export var poise_reset_time: float = 3.0
const DEFAULT_POISE_DAMAGE := 10.0
var _poise_taken: float = 0.0
var _poise_timer: float = 0.0
var poise_max: float:
	get: return Inventory.poise()
var poise_left: float:
	get: return maxf(poise_max - _poise_taken, 0.0)
var _facing_mark: Polygon2D  ## small notch showing `_facing` (the square has no front)

@export var block_cost: float = 1.0        ## spent when the guard is raised
@export var block_reduction: float = 0.4   ## normal block: 40% less damage
@export var parry_reduction: float = 1.0   ## perfect block: 80-100% (design doc §5)
var parry_frames: int:                     ## perfect-block window after raising the guard; grows with Discipline
	get: return Stats.parry_frames()
@export var block_move_mult: float = 0.6  ## ~58 px/s at walk 96
@export var block_pushback: float = 80.0
## Riposte: first hit on an enemy you just parried. Per weapon; a shot in
## flight keeps the one it was fired with.
var crit_multiplier: float:
	get: return _shot_crit if _shot_crit > 0.0 else weapon.crit_multiplier
var _shot_crit: float = 0.0  ## set only while a shot lands

@export var iframe_alpha: float = 0.45     ## i-frame tell: see-through + afterimages
@export var ghost_every: int = 3           ## ticks between afterimages during i-frames

@export var buffer_frames: int = 8         ## input buffer: presses this close to the end of an action still fire

@export var use_mouse_aim: bool = true     ## attacks face the cursor (set false in tests)
## Attacks come from the weapon in hand (`weapon`, a weapon_def.gd from the
## Inventory autoload: Rusted Sword, Arming Sword, bare hands for an empty
## slot). Their frame data lives in data/items/*.tres.
@export_group("Debug smite")
## TESTING ONLY, remove before release: Q does a light swing that deals
## debug_damage and costs no stamina.
@export var debug_damage: float = 100.0
@export_group("")

var weapon: Resource  ## weapon_def.gd in hand; follows Inventory.weapon_changed
var stamina: float
## Item use (Health Shard on F, the hotbar item on G): the item is already
## spent when the use starts; its effect lands at its apply_frame.
var _use_tick: int = 0     ## ticks left in the current use; 0 = not using
var _using: Resource       ## consumable_def.gd being used
var using_item: bool:
	get: return _use_tick > 0
var _regen_timer: float = 0.0
var _roll_tick: int = 0
var _roll_dir: Vector2 = Vector2.ZERO
var _roll_speed: float = 0.0  ## this roll's speed and i-frames, set by the equip load when it starts
var _roll_iframes: int = 0
var _roll_frames: int = 0  ## this roll's length: roll_frames x the load tier's roll_time
var dead: bool = false
var _stagger_tick: int = 0
var _stagger_total: int = 1   ## length of the current stagger (knockback decays over it)
var _knockback: Vector2 = Vector2.ZERO
var _attack_tick: int = 0
var _attack_kind: StringName = &""  ## &"light" / &"heavy" while attacking
## E2 step 3, light combos: which hit of the chain is swinging (0 = first),
## and what a press during it has queued: &"light" (the next hit, chained
## early) or &"heavy" (once this hit recovers).
var _combo_step: int = 0
## E2: &"run" / &"roll" while a light attack is a running or roll attack.
var _attack_variant: StringName = &""
@export var run_attack_grace: int = 4    ## ticks after a sprint stops that a light press still runs
@export var roll_attack_window: int = 10  ## ticks after a roll ends that a light press is a roll attack
var _since_sprint: int = 999  ## ticks since the last sprinting tick
## E2: holding heavy past its wind-up charges it (melee weapons with
## can_charge_heavy): up to heavy_charge_frames more ticks, damage and shove
## growing to the weapon's charge multipliers. -1 = not holding.
@export var heavy_charge_frames: int = 36
var _heavy_hold: int = -1
## E2: kick (light while guarding). Low damage, a big shove, and a guard
## break: goblins reel for a long time and a crossbow goblin loses its aim;
## orcs and the king only get shoved.
@export_group("Kick")
@export var kick_cost: float = 3.0
@export var kick_damage: float = 1.0
@export var kick_knockback: float = 320.0
@export var kick_startup: int = 8
@export var kick_active: int = 4
@export var kick_recovery: int = 18
@export var kick_reach: float = 18.0      ## + 10 px tip, like a light swing
@export var kick_arc_deg: float = 35.0
@export_group("")
## E2: held by an orc's grab (it moves us and throws us); nothing else runs.
var _grab_by: Node2D = null
var _grab_tick: int = 0
var grabbed: bool:
	get: return _grab_by != null
var _since_roll: int = 999    ## ticks since the last roll ended
var _combo_next: StringName = &""
var _swing: Line2D                  ## arc drawn during active frames
var _attack_shape: CollisionShape2D ## AttackHitbox's shape: a wedge matching the drawn arc
## Ranged weapons (ranged_weapon_def.gd).
var _charge_tick: int = -1          ## ticks a heavy shot has been held; -1 = not charging
var _unloaded: Dictionary = {}      ## ids of weapons that were fired and not reloaded yet
var _reload_tick: int = 0           ## ticks left in the current reload; 0 = not reloading
var _aim_line: Line2D
var _reload_bar: Line2D             ## fills up over the player's head
const RELOAD_BAR := 20.0            ## its full length, px
const MOVE_ACTIONS: Array[StringName] = [&"move_left", &"move_right", &"move_up", &"move_down"]
var _move_keys: Dictionary = {}     ## action -> physical keycodes bound to it
var _dev_readout: Label             ## F3: live player state (stuck-input hunting)
var _guard_tick: int = -1      ## physics ticks since guard was raised; -1 = down
var _hit_kind: StringName = &""  ## set by the damage modifier: parry / block / hit
var _buffered: StringName = &""   ## single-slot buffer, latest press wins
var _buffer_tick: int = 0
var _was_blocking: bool = false
var _space_hold: int = -1       ## ticks Space has been held; -1 = up
var _sprint_locked: bool = false  ## ran dry: no sprint until Space is pressed again
var sprinting: bool = false
var _sprint_ticks: int = 0      ## ticks this hold actually sprinted (playtest 3)
var _drop_frame: int = -1       ## physics frame of the last drop_input()
const SWING := Color(1, 1, 1, 0.85)
const EMPOWERED_SWING := Color(1.0, 0.85, 0.3, 0.95)
const GUARD_TINT := Color(0.6, 0.8, 1.0)
const HIT_NUMBER := Color(1.0, 0.35, 0.3)    ## damage numbers on the player
const BLOCK_NUMBER := Color(0.6, 0.8, 1.0)
const DamageNumber := preload("res://scripts/combat/damage_number.gd")
const WeaponDef := preload("res://scripts/items/weapon_def.gd")
const ConsumableDef := preload("res://scripts/items/consumable_def.gd")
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
	_apply_stats()
	Stats.changed.connect(_apply_stats)
	health.died.connect(_on_died)
	hurtbox.hit_taken.connect(_on_hit_taken)
	hurtbox.damage_modifier = _modify_damage
	attack_hitbox.hit.connect(_on_attack_landed)
	attack_hitbox.needs_line_of_sight = true  # no hitting through walls or around racks
	_attack_shape = attack_hitbox.get_node("CollisionShape2D")
	_attack_shape.shape = ConvexPolygonShape2D.new()  # own shape (the scene shares the body circle)
	_swing = Line2D.new()
	_swing.width = 2.0
	_swing.default_color = SWING
	_swing.visible = false
	add_child(_swing)
	_aim_line = Line2D.new()
	_aim_line.visible = false
	add_child(_aim_line)
	_reload_bar = Line2D.new()
	_reload_bar.width = 3.0
	_reload_bar.default_color = Color(0.9, 0.85, 0.7)
	_reload_bar.visible = false
	add_child(_reload_bar)
	_cache_move_keys()
	_build_dev_readout()
	_facing_mark = Polygon2D.new()
	_facing_mark.polygon = PackedVector2Array([Vector2(11, -4), Vector2(16, 0), Vector2(11, 4)])
	_facing_mark.color = Color(0.95, 0.95, 0.85, 0.9)
	add_child(_facing_mark)
	weapon = Inventory.active_weapon()
	Inventory.weapon_changed.connect(_on_weapon_changed)
	lock_on = preload("res://scripts/player/lock_on.gd").new()
	lock_on.name = "LockOn"
	lock_on.player = self
	add_child(lock_on)

## Max HP and stamina follow Stats live, keeping the same share of each bar.
func _apply_stats() -> void:
	health.set_max_hp(Stats.max_hp())
	var new_max := Stats.max_stamina()
	if not is_equal_approx(new_max, max_stamina):
		stamina *= new_max / max_stamina
		max_stamina = new_max
		stamina_changed.emit(stamina, max_stamina)

func _physics_process(delta: float) -> void:
	# Hitstop: physics still ticks with delta == 0. Skip it so tick-counted
	# roll / attack / stagger / buffer frames freeze too, instead of running out.
	if dead:
		return
	_unstick_move_actions()
	_track_space()
	if Input.is_action_just_pressed("cycle_hotbar") and not get_tree().paused:
		Inventory.cycle_hotbar()
	if delta == 0.0:
		_record_buffer()  # but don't eat presses made during the freeze
		return
	if grabbed:
		_process_grabbed()
		return
	if _stagger_tick > 0:
		_drop_guard()
		# Playtest 3: a roll released in the stagger's last buffer_frames
		# ticks survives it; anything else pressed while reeling is dropped.
		if _buffered == &"dodge" and _buffer_tick > 0:
			_buffer_tick -= 1
		else:
			_clear_buffer()
		velocity = _knockback * (float(_stagger_tick) / _stagger_total)
		_stagger_tick -= 1
		move_and_slide()
		_regen(delta)
		return
	_record_buffer()
	if rolling:
		_drop_guard()
		_process_roll()
	else:
		var equip_load := Inventory.load_tier()
		var walk: float = move_speed * equip_load.walk
		var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
		# An attack keeps the facing it committed to (playtest 4: steering
		# mid-swing turned the drawn slash away from the hitbox).
		if not attacking:
			_update_facing(dir)
		if attacking:
			_drop_guard()
			velocity = Vector2.ZERO
			if _is_shot():
				_process_shot(dir)
			else:
				velocity = dir * walk * weapon.attack_move  # D3: slow down, don't stop
				_process_attack()
		elif using_item:
			_drop_guard()
			velocity = dir * walk * _using.move_mult
			_process_use()
		elif InventoryMenu.is_open:
			# Menu open (it doesn't pause): walk only, like Dark Souls. The
			# mouse is busy with the menu, so nothing else fires.
			_drop_guard()
			_clear_buffer()
			velocity = dir * walk
		elif _unloaded.has(weapon.id):
			_drop_guard()
			sprinting = false
			velocity = dir * walk * weapon.reload_move_mult
			_process_reload(dir)
		else:
			_update_guard()
			var speed := walk * (block_move_mult if blocking else 1.0)
			sprinting = _space_hold >= sprint_hold_frames and dir != Vector2.ZERO \
					and not blocking and not _sprint_locked and stamina > 0.0 and equip_load.sprint
			if sprinting:
				_since_sprint = 0
				speed = sprint_speed * equip_load.sprint_mult
				_sprint_ticks += 1
				_spend(sprint_cost * delta)
				if stamina <= 0.0:
					_sprint_locked = true
			velocity = dir * speed
			if _wants("dodge"):
				_try_roll(dir)
			elif _wants("attack_heavy") and stamina >= weapon.heavy_cost:
				_drop_guard()
				_clear_buffer()
				_start_attack(&"heavy")
			elif blocking and _wants("attack_light") and stamina >= kick_cost:
				_drop_guard()
				_clear_buffer()
				_start_attack(&"kick")
			elif _wants("debug_smite"):  # TESTING ONLY
				_drop_guard()
				_clear_buffer()
				_start_attack(&"debug")
			elif _wants("attack_light") and stamina >= _light_cost(_light_variant()):
				_drop_guard()
				_clear_buffer()
				_start_attack(&"light", 0, _light_variant())
			elif _wants("use_shard") and _try_use(Inventory.shard_slot):
				pass
			elif _wants("use_hotbar") and _try_use(Inventory.selected_hotbar()):
				pass
			elif _wants("switch_weapon"):
				_switch_weapon()
	if _buffer_tick > 0:
		_buffer_tick -= 1
	_since_sprint = mini(_since_sprint + 1, 999)
	_since_roll = mini(_since_roll + 1, 999)
	if not rolling:
		velocity += _enemy_push()
	var before_move := global_position
	move_and_slide()
	_footsteps(before_move)
	_regen(delta)

## E3: a footstep every STEP_PX walked or run (not rolling: the roll has its own sound).
const STEP_PX := 26.0
var _step_dist: float = 0.0

func _footsteps(from: Vector2) -> void:
	if rolling or dead:
		_step_dist = 0.0
		return
	_step_dist += global_position.distance_to(from)
	if _step_dist >= STEP_PX:
		_step_dist = fmod(_step_dist, STEP_PX)
		Sfx.play(&"step")

## Playtest 4, D2: locked on = facing the target, walking or backing up,
## except when sprinting (that's how you run away). Settings toggle.
func _update_facing(dir: Vector2) -> void:
	var locked: Vector2 = lock_on.aim_direction()
	if locked != Vector2.ZERO and Settings.lock_face_target and not sprinting:
		_facing = locked
	elif dir != Vector2.ZERO:
		_facing = dir.normalized()

func _switch_weapon() -> void:
	_clear_buffer()
	if Inventory.switch_weapon():
		DamageNumber.spawn(global_position, weapon.display_name, Color(0.9, 0.85, 0.7), false)

## Playtest 2: once, after a room change, `move_down` stayed pressed with the
## key up (a missed release), so the player kept running down. Release any
## move action whose keys aren't physically held.
func _cache_move_keys() -> void:
	for a in MOVE_ACTIONS:
		var keys: Array[Key] = []
		for e in InputMap.action_get_events(a):
			if e is InputEventKey:
				keys.append(e.physical_keycode if e.physical_keycode != KEY_NONE else e.keycode)
		_move_keys[a] = keys

func _unstick_move_actions() -> void:
	for a: StringName in MOVE_ACTIONS:
		var keys: Array = _move_keys.get(a, [])
		if keys.is_empty() or not Input.is_action_pressed(a):
			continue
		var held := false
		for k in keys:
			if Input.is_physical_key_pressed(k):
				held = true
				break
		if not held:
			Input.action_release(a)

func _build_dev_readout() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 99
	add_child(layer)
	_dev_readout = Label.new()
	_dev_readout.add_theme_font_size_override("font_size", 8)
	_dev_readout.add_theme_color_override("font_color", Color(1.0, 0.75, 0.5))
	_dev_readout.position = Vector2(4, 296)
	layer.add_child(_dev_readout)
	DevMode.register(_dev_readout)

func _process(_delta: float) -> void:
	_facing_mark.rotation = _facing.angle()
	if _dev_readout.visible:
		var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
		_dev_readout.text = "in %s  vel %s  stam %.1f  wpn %s\nstagger %d roll %d atk %d use %d  ts %.1f  phys %s\nhold %d sprintT %d  buf %s %d  parry %df  load %s  charge %d reload %d  poise %.0f/%.0f  combo %d %s %s" % [
			dir.snappedf(0.01), velocity.snappedf(1.0), stamina, weapon.id,
			_stagger_tick, _roll_tick, _attack_tick, _use_tick,
			Engine.time_scale, is_physics_processing(),
			_space_hold, _sprint_ticks, _buffered, _buffer_tick, parry_frames, Inventory.load_tier().id, _charge_tick, _reload_tick, poise_left, poise_max, _combo_step, _combo_next, _attack_variant]

## Soft separation (playtest 2): overlapping enemies nudge the player out
## (the same rule as enemy.gd's, seen from the player's side).
func _enemy_push() -> Vector2:
	var push := Vector2.ZERO
	for e in get_tree().get_nodes_in_group(&"enemies"):
		if not (e is CharacterBody2D) or e.dead or not e.has_method(&"push_from"):
			continue
		# The enemy's share is 1/(1+m); the player's is m/(1+m), the other way.
		push -= e.push_from(global_position, 10.0, 1.0) * e.push_mass
	for e in get_tree().get_nodes_in_group(&"anchored"):  # seated king: all the push is ours
		if e.dead or e.is_in_group(&"enemies"):
			continue
		push -= e.push_from(global_position, 10.0, 1.0, 0.0)
	return push

## Remember the latest action press so it fires the moment the current
## action ends (roll / attack recovery) instead of being eaten.
func _record_buffer() -> void:
	# Shift+LMB also matches attack_light; heavy comes later so it wins.
	# Dodge isn't here: Space rolls on a short release (_track_space).
	if InventoryMenu.is_open or _input_dropped():
		return
	for action: StringName in [&"attack_light", &"attack_heavy", &"block", &"use_shard", &"use_hotbar", &"switch_weapon", &"debug_smite"]:
		if Input.is_action_just_pressed(action):
			_buffered = action
			_buffer_tick = buffer_frames

## Space: tap = roll (fires on release, through the buffer), hold = sprint.
## Tracked every tick, hitstop and stagger included, so a hold isn't lost.
## Playtest 3: a release rolls unless the hold really sprinted for
## sprint_hold_frames ticks, so holding Space while standing, attacking,
## staggered or frozen in hitstop no longer eats the roll.
func _track_space() -> void:
	if _input_dropped():
		return
	if Input.is_action_just_pressed("dodge"):
		_space_hold = 0
		_sprint_ticks = 0
		_sprint_locked = false
	elif _space_hold >= 0 and Input.is_action_pressed("dodge"):
		_space_hold += 1
	if _space_hold >= 0 and not Input.is_action_pressed("dodge"):
		if _sprint_ticks < sprint_hold_frames:
			_buffered = &"dodge"
			_buffer_tick = buffer_frames
		_space_hold = -1
	if _space_hold < sprint_hold_frames:
		sprinting = false

## Forget buffered presses and a held Space, and ignore presses made up to now.
## Pausing menus call this on closing: a quick click or Space on their last
## button would otherwise still count as just pressed.
func drop_input() -> void:
	_clear_buffer()
	_space_hold = -1
	_sprint_ticks = 0
	sprinting = false
	_drop_frame = Engine.get_physics_frames()
	if _charge_tick >= 0:
		_end_attack()  # the button was let go in the menu: don't loose the shot

func _input_dropped() -> bool:
	return _drop_frame >= 0 and Engine.get_physics_frames() <= _drop_frame + 1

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
## Not with a weapon that can't block (bows).
func _update_guard() -> void:
	if not Input.is_action_pressed("block") or not weapon.can_block:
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

## Damage multiplier for an incoming hit: the guard first, then armor.
func _modify_damage(_amount: float, _source: Node, parryable: bool) -> float:
	return _guard_multiplier(parryable) * (1.0 - Inventory.absorption())

func _guard_multiplier(parryable: bool) -> float:
	if not blocking:
		_hit_kind = &"hit"
		hurtbox.number_color = HIT_NUMBER
		return 1.0
	hurtbox.number_color = BLOCK_NUMBER
	if parryable and _guard_tick < parry_frames:
		_hit_kind = &"parry"
		return 1.0 - parry_reduction
	_hit_kind = &"block"
	return 1.0 - block_reduction

## A roll was asked for: do it if the load and stamina allow. Cancels a held
## shot (it isn't fired) or a reload.
func _try_roll(dir: Vector2) -> void:
	if Inventory.load_tier().roll <= 0.0:
		_clear_buffer()
		DamageNumber.spawn(global_position, "Too heavy", Color(0.9, 0.85, 0.7), false)
	elif stamina >= roll_cost + Inventory.load_tier().roll_cost:
		_drop_guard()
		_clear_buffer()
		if _charge_tick >= 0:
			_end_attack()
		_cancel_reload()
		_start_roll(dir if dir != Vector2.ZERO else _standing_roll_dir())

## No move input: roll toward the locked target (locking on = facing it,
## playtest 4), else the way the player faces.
func _standing_roll_dir() -> Vector2:
	var locked: Vector2 = lock_on.aim_direction()
	return locked if locked != Vector2.ZERO else _facing

func _start_roll(dir: Vector2) -> void:
	var equip_load := Inventory.load_tier()
	_spend(roll_cost + equip_load.roll_cost)
	_roll_dir = dir.normalized()
	_roll_frames = roundi(roll_frames * equip_load.roll_time)
	_roll_tick = _roll_frames
	_roll_speed = roll_distance * equip_load.roll * 60.0 / _roll_frames
	_roll_iframes = iframes + equip_load.iframes
	Sfx.play(&"roll")

func _process_roll() -> void:
	velocity = _roll_dir * _roll_speed
	var elapsed := _roll_frames - _roll_tick
	var invulnerable := elapsed < _roll_iframes  # i-frames at start
	hurtbox.monitorable = not invulnerable
	# Visible i-frame tell (not color-only): see-through + afterimage trail,
	# snapping back to solid the tick vulnerability returns.
	sprite.modulate.a = iframe_alpha if invulnerable else 1.0
	if invulnerable and elapsed % ghost_every == 0:
		_spawn_ghost()
	_roll_tick -= 1
	if _roll_tick == 0:
		_since_roll = 0
		hurtbox.monitorable = true
		sprite.modulate.a = 1.0

func _spawn_ghost() -> void:
	# Placeholder art (E3): copy the current frame; the plain square otherwise.
	var ghost: CanvasItem = sprite.make_ghost(get_parent()) if sprite.has_method("make_ghost") else null
	if ghost == null:
		var square := Polygon2D.new()
		square.polygon = sprite.polygon
		square.color = sprite.color
		get_parent().add_child(square)
		square.global_transform = sprite.global_transform
		ghost = square
	ghost.modulate = Color(1, 1, 1, 0.5)
	ghost.z_index = -1 + sprite.z_index
	var tw := ghost.create_tween()
	tw.tween_property(ghost, "modulate:a", 0.0, 0.2)
	tw.tween_callback(ghost.queue_free)

## Face the locked target, else the cursor.
func _update_aim() -> void:
	var locked_aim: Vector2 = lock_on.aim_direction()
	if locked_aim != Vector2.ZERO:
		_facing = locked_aim
	elif use_mouse_aim:
		var aim := get_global_mouse_position() - global_position
		if aim.length() > 1.0:
			_facing = aim.normalized()

## E2: what a light press starting now would be: a running attack (sprinting
## or just stopped), a roll attack (a roll just ended), else &"".
func _light_variant() -> StringName:
	if weapon.is_ranged():
		return &""
	if _since_sprint <= run_attack_grace:
		return &"run"
	if _since_roll <= roll_attack_window:
		return &"roll"
	return &""

func _light_cost(variant: StringName) -> float:
	return weapon.light_cost * (weapon.run_cost_mult if variant == &"run" else 1.0)

func _start_attack(kind: StringName, combo_step: int = 0, variant: StringName = &"") -> void:
	_attack_variant = variant if kind == &"light" else &""
	# A running attack goes along the run (sprinting faces the run, not the
	# target or the cursor); everything else aims as usual.
	if _attack_variant != &"run":
		_update_aim()
	_attack_kind = kind
	_combo_step = combo_step
	_combo_next = &""
	var heavy := kind == &"heavy"
	var debug := kind == &"debug"  # TESTING ONLY: light swing, free, debug_damage
	var kick := kind == &"kick"
	_heavy_hold = -1
	if not debug:
		_spend(kick_cost if kick else (weapon.heavy_cost if heavy else _light_cost(_attack_variant)))
	_attack_tick = _attack_total()
	if _is_shot():
		_charge_tick = 0 if heavy else -1
		return
	attack_hitbox.damage = debug_damage if debug else (kick_damage if kick else Stats.weapon_damage(weapon, heavy))
	attack_hitbox.knockback = kick_knockback if kick else (weapon.heavy_knockback if heavy else weapon.light_knockback)  # shoves the enemy (E2)
	attack_hitbox.guard_break = kick
	if _is_finisher():
		attack_hitbox.damage *= weapon.finisher_damage_mult
		attack_hitbox.knockback *= weapon.finisher_knockback_mult
	elif _attack_variant == &"run":
		attack_hitbox.damage *= weapon.run_damage_mult
		attack_hitbox.knockback *= weapon.run_knockback_mult
	elif _attack_variant == &"roll":
		attack_hitbox.damage *= weapon.roll_damage_mult
	# Hitbox = the slash you see (playtest 2: swings that looked like hits
	# missed, the old hitbox was a 20 px circle under a 52 px arc).
	attack_hitbox.position = Vector2.ZERO
	attack_hitbox.scale = Vector2.ONE
	attack_hitbox.rotation = _facing.angle()
	var outline := PackedVector2Array() if _is_thrust() else PackedVector2Array([Vector2.ZERO])
	outline.append_array(_swing_points(heavy))
	(_attack_shape.shape as ConvexPolygonShape2D).points = outline

func _is_thrust() -> bool:
	if _attack_kind == &"kick":
		return false
	return weapon.hitbox_shape == WeaponDef.HitboxShape.THRUST

## What the swing draws, and the hitbox's outer edge.
func _swing_points(heavy: bool) -> PackedVector2Array:
	return _thrust_points(heavy) if _is_thrust() else _arc_points(heavy)

## The swing in progress is the last hit of a light combo (E2 step 3).
func _is_finisher() -> bool:
	return _attack_kind == &"light" and weapon.has_finisher() and _combo_step >= weapon.combo_hits - 1

## Outer edge of the swing, px: the weapon's reach plus the 10 px blade tip.
func _swing_reach(heavy: bool) -> float:
	if heavy:
		return weapon.heavy_reach + 10.0 * weapon.heavy_size
	if _attack_kind == &"kick":
		return kick_reach + 10.0
	return weapon.light_reach + 10.0 + (weapon.finisher_reach_bonus if _is_finisher() else 0.0)

## A blade outline along +x, from the player's centre to a point at full reach.
func _thrust_points(heavy: bool) -> PackedVector2Array:
	var r := _swing_reach(heavy)
	var half: float = weapon.thrust_width / 2.0
	return PackedVector2Array([Vector2(0, -half), Vector2(r - half, -half), Vector2(r, 0), Vector2(r - half, half), Vector2(0, half)])

## Outer edge of the slash, around +x (rotate by the facing angle). Shared by
## the hitbox wedge and the drawn arc so they always match.
func _arc_points(heavy: bool) -> PackedVector2Array:
	var r := _swing_reach(heavy)
	var half := deg_to_rad(weapon.heavy_arc_deg if heavy else (kick_arc_deg if _attack_kind == &"kick" else (weapon.finisher_arc_deg if _is_finisher() else weapon.light_arc_deg)))
	var pts := PackedVector2Array()
	for i in 9:
		pts.append(Vector2.from_angle(-half + 2.0 * half * i / 8.0) * r)
	return pts

func _attack_frames() -> Vector3i:  ## startup, active, recovery
	if _attack_kind == &"kick":
		return Vector3i(kick_startup, kick_active, kick_recovery)
	if _attack_kind == &"heavy":
		return Vector3i(weapon.heavy_startup, weapon.heavy_active, weapon.heavy_recovery)
	if _is_finisher():
		return Vector3i(weapon.light_startup + weapon.finisher_startup_bonus, weapon.light_active,
				weapon.light_recovery + weapon.finisher_recovery_bonus)
	if _attack_variant == &"run":
		return Vector3i(weapon.light_startup + weapon.run_startup_bonus, weapon.light_active,
				weapon.light_recovery + weapon.run_recovery_bonus)
	if _attack_variant == &"roll":
		return Vector3i(maxi(weapon.light_startup - weapon.roll_startup_cut, 2), weapon.light_active, weapon.light_recovery)
	return Vector3i(weapon.light_startup, weapon.light_active, weapon.light_recovery)

func _attack_total() -> int:
	var f := _attack_frames()
	return f.x + f.y + f.z

func _process_attack() -> void:
	var f := _attack_frames()
	var elapsed := _attack_total() - _attack_tick
	var in_active := elapsed >= f.x and elapsed < f.x + f.y
	if elapsed < f.x and _attack_variant != &"run":
		_track_lock_target()
	if elapsed == f.x - 1 and _holds_heavy_charge():
		return  # charging: the wind-up's last tick waits for the release
	if elapsed == f.x and _heavy_hold > 0:
		_apply_heavy_charge()
	if elapsed == f.x:
		Sfx.play(&"swing_heavy" if _attack_kind == &"heavy" else &"swing_light")
	attack_hitbox.active = in_active
	if elapsed < f.x:
		_lunge_step(f.x)
	if _attack_kind == &"heavy":
		if elapsed < f.x:
			# Wind-up tell: swell up as the swing charges (shape, not color).
			sprite.scale = Vector2.ONE * (1.0 + 0.2 * float(elapsed) / f.x)
		else:
			sprite.scale = Vector2.ONE
		if in_active:
			velocity += _facing * weapon.heavy_step
	elif in_active and _is_finisher():
		velocity += _facing * weapon.finisher_step
	if _attack_variant == &"run" and elapsed < f.x + f.y:
		# Sliding on the sprint's momentum, fading out; stops at an enemy's body.
		var slide: float = weapon.run_slide * (1.0 - float(elapsed) / (f.x + f.y))
		velocity += _facing * minf(slide, _lunge_room() * 60.0)
	_queue_combo(elapsed >= f.x)
	_show_swing(in_active, float(elapsed - f.x + 1) / f.y)
	_attack_tick -= 1
	if _combo_next == &"light" and _attack_tick <= mini(weapon.combo_cancel, f.z - 1):
		_chain_combo()
	if _attack_tick == 0:
		var next := _combo_next
		_end_attack()
		if next == &"heavy" and stamina >= weapon.heavy_cost:
			_start_attack(&"heavy")

## E2: still holding heavy at the end of its wind-up: hold there, charging,
## until the release or heavy_charge_frames. True while it holds.
func _holds_heavy_charge() -> bool:
	if _attack_kind != &"heavy" or not weapon.can_charge_heavy or _input_dropped():
		return false
	if _heavy_hold >= heavy_charge_frames or not Input.is_action_pressed("attack_heavy"):
		return false
	_heavy_hold = maxi(_heavy_hold, 0) + 1
	var c := float(_heavy_hold) / heavy_charge_frames
	# Keeps swelling past the normal wind-up, with a pulse that quickens.
	sprite.scale = Vector2.ONE * (1.2 + 0.12 * c + 0.03 * sin(_heavy_hold * (0.3 + 0.5 * c)))
	if _heavy_hold == heavy_charge_frames:
		sprite.modulate = Color(2.2, 2.0, 1.4)  # fully charged: a bright flash
		create_tween().tween_property(sprite, "modulate", Color.WHITE, 0.15)
	return true

## The charge's damage and shove, on the first active frame.
func _apply_heavy_charge() -> void:
	var c := float(_heavy_hold) / heavy_charge_frames
	attack_hitbox.damage = Stats.weapon_damage(weapon, true) * lerpf(1.0, weapon.charge_damage_mult, c)
	attack_hitbox.knockback = weapon.heavy_knockback * lerpf(1.0, weapon.charge_knockback_mult, c)

## E2 step 3: during a light hit, from its first active frame, a light press
## queues the next hit of the chain and a heavy press a heavy once it
## recovers (the plain buffer only keeps presses for buffer_frames, too short
## for a whole recovery). The latest press wins. Presses in the last hit of a
## chain go through the plain buffer.
func _queue_combo(open: bool) -> void:
	if _attack_kind != &"light" or not open or _combo_step + 1 >= weapon.combo_hits:
		return
	if _wants("attack_heavy"):
		_combo_next = &"heavy"
		_clear_buffer()
	elif _wants("attack_light"):
		_combo_next = &"light"
		_clear_buffer()

## Start the queued hit, the current one's recovery cut short. Out of stamina,
## the chain stops and this hit recovers in full.
func _chain_combo() -> void:
	_combo_next = &""
	if stamina < weapon.light_cost:
		return
	attack_hitbox.active = false
	_swing.visible = false
	sprite.scale = Vector2.ONE
	_start_attack(&"light", _combo_step + 1)

## D3: one tick of the weapon's step-in (light_lunge / heavy_lunge px spread
## over the startup), cut short so the body stops at an enemy's.
func _lunge_step(startup: int) -> void:
	var total: float = weapon.heavy_lunge if _attack_kind == &"heavy" else (weapon.light_lunge if _attack_kind == &"light" else 0.0)
	if _is_finisher():
		total *= weapon.finisher_lunge_mult
	elif _attack_variant == &"roll":
		total += weapon.roll_lunge
	if total <= 0.0 or startup <= 0:
		return
	var step := minf(total / startup, _lunge_room())
	if step > 0.0:
		velocity += _facing * step * 60.0

## Px the player can still step along `_facing` before touching an enemy's body.
func _lunge_room() -> float:
	var room := INF
	for e in get_tree().get_nodes_in_group(&"enemies"):
		if not (e is Node2D) or e.get("dead"):
			continue
		var r: float = 10.0 + float(e.get("_body_radius") if e.get("_body_radius") != null else 10.0)
		var to: Vector2 = (e as Node2D).global_position - global_position
		var along := to.dot(_facing)
		if along <= 0.0 or absf(to.cross(_facing)) >= r:
			continue
		room = minf(room, maxf(along - r, 0.0))
	return room

## Wind-up: keep turning toward the locked target (it moves during a 24-tick
## heavy startup), then commit at the first active frame, like enemy wind-ups.
func _track_lock_target() -> void:
	var locked: Vector2 = lock_on.aim_direction()
	if locked != Vector2.ZERO:
		_facing = locked
		attack_hitbox.rotation = _facing.angle()

## The attack in progress is a shot, not a swing (the debug smite always swings).
func _is_shot() -> bool:
	return weapon.is_ranged() and _attack_kind in [&"light", &"heavy"]

## One tick of a shot. A heavy is held first: the player is rooted and aims,
## and may roll out of it (the stamina is spent, the bolt isn't). Once the
## shot is loosed, the recovery can't be cancelled.
func _process_shot(dir: Vector2) -> void:
	var f := _attack_frames()
	if _charge_tick >= 0:
		if InventoryMenu.is_open:
			_end_attack()
			return
		if _wants("dodge"):
			_try_roll(dir)
			if rolling:
				return
		_update_aim()
		_charge_tick += 1
		var charge := minf(float(_charge_tick) / f.x, 1.0)
		_show_aim_line(charge)
		sprite.scale = Vector2.ONE * (1.0 + 0.2 * charge)
		# Shift may come up before the mouse button, so either action counts.
		var held := Input.is_action_pressed("attack_heavy") or Input.is_action_pressed("attack_light")
		if (not held and _charge_tick >= weapon.light_startup) or _charge_tick >= f.x + weapon.hold_frames:
			_charge_tick = -1
			_aim_line.visible = false
			sprite.scale = Vector2.ONE
			_fire(charge)
			_attack_tick = f.y + f.z
		return
	var elapsed := _attack_total() - _attack_tick
	if _attack_kind == &"light" and elapsed <= f.x:
		_update_aim()
		if elapsed == f.x:
			_fire(0.0)
	_attack_tick -= 1
	if _attack_tick == 0:
		_end_attack()

## Loose the projectile. `charge` 0 = the light shot, 1 = the full heavy.
func _fire(charge: float) -> void:
	var shot := (weapon.projectile_scene as PackedScene).instantiate()
	shot.shooter = self
	shot.direction = _facing
	shot.speed = lerpf(weapon.light_speed, weapon.heavy_speed, charge)
	shot.lifetime = weapon.projectile_range / shot.speed
	shot.damage = lerpf(Stats.weapon_damage(weapon, false), Stats.weapon_damage(weapon, true), charge)
	shot.crit_multiplier = weapon.crit_multiplier
	shot.heavy = _attack_kind == &"heavy"
	shot.knockback = lerpf(weapon.light_knockback, weapon.heavy_knockback, charge)
	shot.empowered = Stats.derived(&"weapon_power") > 1.0
	# From inside the body, so an enemy or wall touching the player isn't skipped.
	shot.position = global_position + _facing * 4.0
	get_parent().add_child(shot, true)
	Sfx.play(&"shot_crossbow" if weapon.reload_frames > 0 else &"shot_bow")
	if weapon.reload_frames > 0:
		_unloaded[weapon.id] = true

## A shot reached `target` (called by player_projectile.gd).
func land_shot(target: Hurtbox, shot: Node) -> void:
	_shot_crit = shot.crit_multiplier
	target.take_hit(shot.damage, self, true, shot)  # the shot as the "hitbox": enemies read its knockback
	_shot_crit = 0.0
	Feel.impact(&"heavy_hit" if shot.heavy else &"land_hit")

## Same language as the Crossbow Goblin's line: thin while charging, thick at
## full charge (shape change, not only color). Stops at walls.
func _show_aim_line(charge: float) -> void:
	var reach: float = weapon.projectile_range
	var query := PhysicsRayQueryParameters2D.create(global_position, global_position + _facing * reach, 1)
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		reach = global_position.distance_to(hit.position)
	_aim_line.points = PackedVector2Array([_facing * minf(12.0, reach), _facing * reach])
	_aim_line.width = 3.0 if charge >= 1.0 else 1.0
	_aim_line.default_color = Color(0.6, 0.9, 1.0, 0.9) if charge >= 1.0 else Color(0.8, 0.9, 1.0, 0.45)
	_aim_line.visible = true

## Reloading: slowed, no attack and no sprint. Rolling, using an item or
## switching weapon gives the reload up; it starts over once the player is free.
func _process_reload(dir: Vector2) -> void:
	if _wants("dodge"):
		_try_roll(dir)
	elif _wants("use_shard"):
		_try_use(Inventory.shard_slot)
	elif _wants("use_hotbar"):
		_try_use(Inventory.selected_hotbar())
	elif _wants("switch_weapon"):
		_switch_weapon()
	if rolling or using_item or not _unloaded.has(weapon.id):
		return
	if _reload_tick == 0:
		_reload_tick = weapon.reload_frames
	_reload_tick -= 1
	var done: float = 1.0 - float(_reload_tick) / weapon.reload_frames
	_reload_bar.points = PackedVector2Array([Vector2(-RELOAD_BAR / 2.0, -18), Vector2(RELOAD_BAR * (done - 0.5), -18)])
	_reload_bar.visible = true
	if _reload_tick == 0:
		_unloaded.erase(weapon.id)
		_cancel_reload()
		Sfx.play(&"reload")

## Stop the reload in progress. The weapon stays unloaded if it was.
func _cancel_reload() -> void:
	_reload_tick = 0
	_reload_bar.visible = false

## Rest or respawn: nothing in the air, every weapon loaded.
func _reset_ranged() -> void:
	if _charge_tick >= 0:
		_end_attack()
	_cancel_reload()
	_unloaded.clear()
	get_tree().call_group(&"player_shots", &"queue_free")

## Start using `id` (spends it). A heal at full HP does nothing.
func _try_use(id: StringName) -> bool:
	var def := Items.get_def(id) if id != &"" else null
	if def == null or not Inventory.can_use(id):
		return false
	if def.effect == ConsumableDef.Effect.HEAL and health.hp >= health.max_hp:
		return false
	Inventory.consume(id)
	_drop_guard()
	_clear_buffer()
	_cancel_reload()
	_using = def
	_use_tick = def.use_frames
	Sfx.play(&"use_item")
	return true

## Item use in progress. Shape tell (not color-only): a heal shrinks the
## player slightly (drawing on the shard), a draught tips them back. The
## effect lands at apply_frame; a hit before it wastes the item.
func _process_use() -> void:
	var elapsed: int = _using.use_frames - _use_tick
	var apply: int = _using.apply_frame
	var t := float(elapsed) / apply
	if elapsed < apply:
		match _using.effect:
			ConsumableDef.Effect.HEAL:
				sprite.scale = Vector2.ONE * (1.0 - 0.15 * t)
			_:
				sprite.scale = Vector2(1.0 - 0.1 * t, 1.0 + 0.1 * t)
	elif elapsed == apply:
		sprite.scale = Vector2.ONE
		_apply_item(_using)
	_use_tick -= 1
	if _use_tick == 0:
		_end_use()

func _apply_item(def: Resource) -> void:
	match def.effect:
		ConsumableDef.Effect.HEAL:
			var before := health.hp
			health.heal(def.power)
			Sfx.play(&"heal")
			DamageNumber.spawn(global_position, "+%d" % roundi(health.hp - before), Color(0.5, 1.0, 0.55), true)
			sprite.modulate = Color(1.6, 2.4, 1.6)
			create_tween().tween_property(sprite, "modulate", Color.WHITE, 0.25)
		ConsumableDef.Effect.STAT_BUFF:
			Stats.apply_item_buff(def)
			_regen_timer = minf(_regen_timer, regen_delay * Stats.derived(&"stamina_delay"))
			DamageNumber.spawn(global_position, def.display_name, def.icon_color, true)
		ConsumableDef.Effect.CURRENCY:
			GameState.currency += roundi(def.power)
			DamageNumber.spawn(global_position, "+%d currency" % roundi(def.power), def.icon_color, true)

## Ends an item use (finished, or cut short by a hit).
## E2: an orc's grab caught us (it checks our i-frames first). Everything
## stops; the orc holds us in place and throws us (release_grab + a hit).
## False if we can't be grabbed right now.
func grab(by: Node2D, max_ticks: int) -> bool:
	if dead or grabbed or not hurtbox.monitorable:
		return false
	_grab_by = by
	_grab_tick = max_ticks
	_drop_guard()
	_clear_buffer()
	_end_attack()
	_cancel_reload()
	_end_use()
	_roll_tick = 0
	_stagger_tick = 0
	sprite.modulate.a = 1.0
	sprinting = false
	return true

func release_grab() -> void:
	_grab_by = null
	_grab_tick = 0
	sprite.scale = Vector2.ONE

## Held: no input, no movement of our own (the orc places us). Lets go by
## itself if the orc is gone or holds past its time.
func _process_grabbed() -> void:
	_drop_guard()
	_clear_buffer()
	velocity = Vector2.ZERO
	sprite.scale = Vector2(0.85, 1.15)
	_grab_tick -= 1
	if _grab_tick <= 0 or not is_instance_valid(_grab_by) or _grab_by.get("dead"):
		release_grab()
	_regen(get_physics_process_delta_time())

func _end_use() -> void:
	_use_tick = 0
	_using = null
	sprite.scale = Vector2.ONE

func _on_weapon_changed(def: Resource) -> void:
	_cancel_reload()
	# Swapped in the menu mid-attack: a shot can't carry over to another weapon.
	if attacking and (weapon.is_ranged() or def.is_ranged()):
		_end_attack()
	_combo_next = &""  # a chain doesn't carry over to another weapon
	weapon = def

func _on_attack_landed(_target: Hurtbox) -> void:
	Feel.impact(&"heavy_hit" if _attack_kind == &"heavy" else &"land_hit")

## Cancel or finish an attack: hitbox off, visuals reset.
func _end_attack() -> void:
	_attack_tick = 0
	_attack_kind = &""
	_combo_step = 0
	_combo_next = &""
	_attack_variant = &""
	_heavy_hold = -1
	attack_hitbox.guard_break = false
	_charge_tick = -1
	_aim_line.visible = false
	attack_hitbox.active = false
	sprite.scale = Vector2.ONE
	_swing.visible = false

## Placeholder slash: an arc in front of the player while the hitbox is live.
## A slash draws itself across the active frames (`progress` 0-1), so the
## sweep direction reads; combo hits alternate it (E2 step 3). The hitbox is
## the whole arc from the first active frame.
func _show_swing(on: bool, progress: float = 1.0) -> void:
	if on:
		var heavy := _attack_kind == &"heavy"
		# A weapon buff (Shard of Light) shows as a thicker, golden slash.
		var empowered := Stats.derived(&"weapon_power") > 1.0
		_swing.width = (4.0 if heavy else (3.0 if _is_finisher() or _attack_variant == &"run" else 2.0)) + (2.0 if empowered else 0.0)
		_swing.default_color = EMPOWERED_SWING if empowered else SWING
		var pts := _swing_points(heavy)
		if not _is_thrust():
			if _combo_step % 2 == 1:
				pts.reverse()
			var n := clampi(ceili(pts.size() * clampf(progress, 0.0, 1.0)), 2, pts.size())
			pts = pts.slice(0, n)
		_swing.points = pts
		_swing.rotation = _facing.angle()
	_swing.visible = on

func _spend(amount: float) -> void:
	stamina = max(stamina - amount, 0.0)
	_regen_timer = regen_delay * Stats.derived(&"stamina_delay")
	stamina_changed.emit(stamina, max_stamina)

func _regen(delta: float) -> void:
	if _poise_timer > 0.0:
		_poise_timer -= delta
		if _poise_timer <= 0.0:
			_poise_taken = 0.0
	if _regen_timer > 0.0:
		_regen_timer -= delta
	elif stamina < max_stamina:
		stamina = min(stamina + stamina_regen * Inventory.load_tier().regen * Stats.derived(&"stamina_regen") * delta, max_stamina)
		stamina_changed.emit(stamina, max_stamina)

func _on_hit_taken(_amount: float, source: Node) -> void:
	if dead:
		return
	if _hit_kind == &"parry" or _hit_kind == &"block":
		_on_guarded(_hit_kind == &"parry", source)
		_hit_kind = &""
		return
	_hit_kind = &""
	var hb = hurtbox.last_hitbox  # untyped: Hitbox exports, null for bolts
	if _poise_holds(hb, source):
		Feel.impact(&"poise_hit")
		sprite.modulate = Color(2.2, 1.7, 1.2)  # warm flash, no knockback: the armor took it
		create_tween().tween_property(sprite, "modulate", Color.WHITE, 0.2)
		return
	_drop_guard()
	Feel.impact(&"take_hit")
	# Hit reaction: cancel actions, lose control briefly, get knocked back, flash.
	# A hit before an item's effect lands wastes it (it was spent on use).
	_roll_tick = 0
	_since_roll = 999  # no roll or running attack out of a stagger / respawn
	_since_sprint = 999
	_end_attack()
	_cancel_reload()
	_end_use()
	hurtbox.set_deferred("monitorable", true)
	# Heavy enemy attacks can stagger longer / knock back harder (Hitbox exports).
	var stagger: int = hb.stagger_frames if hb and hb.stagger_frames > 0 else stagger_frames
	var push: float = hb.knockback if hb and hb.knockback > 0.0 else knockback_speed
	_stagger_tick = stagger
	_stagger_total = stagger
	var away := -_facing
	if source is Node2D:
		away = (global_position - (source as Node2D).global_position).normalized()
	_knockback = away * push
	sprite.modulate = Color(3, 3, 3)
	create_tween().tween_property(sprite, "modulate", Color.WHITE, 0.2)

## D1: take this hit's poise damage. True if poise is left (no stagger); the
## hit that empties the meter staggers and refills it.
func _poise_holds(hb, source: Node) -> bool:
	var dmg := DEFAULT_POISE_DAMAGE
	if hb and hb.get("poise_damage") != null:
		dmg = hb.poise_damage
	elif source and source.get("poise_damage") != null:
		dmg = source.poise_damage  # bolts hit without a Hitbox
	_poise_timer = poise_reset_time
	_poise_taken += dmg
	if _poise_taken < poise_max:
		return true
	_poise_taken = 0.0
	return false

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
		if source and source.has_method("open_riposte"):
			source.open_riposte()
		parried.emit(source)
		DamageNumber.spawn(global_position, "PARRY", Color(0.6, 0.9, 1.0), true)
		sprite.modulate = Color(1.5, 2.0, 3.0)
	else:
		sprite.modulate = Color(1.2, 1.4, 2.0)
	create_tween().tween_property(sprite, "modulate", GUARD_TINT, 0.15)

func _on_died() -> void:
	dead = true
	Stats.clear_item_buffs()
	Feel.impact(&"death")
	velocity = Vector2.ZERO
	_roll_tick = 0
	_since_roll = 999  # no roll or running attack out of a stagger / respawn
	release_grab()
	_since_sprint = 999
	_end_attack()
	_cancel_reload()
	_end_use()
	_drop_guard()
	_clear_buffer()
	lock_on.release()
	sprite.modulate = Color(1, 1, 1, 0.35)

## Called by the area after the death screen: full reset at `pos`.
func respawn(pos: Vector2) -> void:
	global_position = pos
	dead = false
	_stagger_tick = 0
	release_grab()
	_end_use()
	_reset_ranged()
	_drop_guard()
	_regen_timer = 0.0
	hurtbox.monitorable = true
	sprite.modulate = Color.WHITE
	health.reset()
	stamina = max_stamina
	stamina_changed.emit(stamina, max_stamina)
	_poise_taken = 0.0

## Checkpoint rest: full heal and stamina.
func rest() -> void:
	_reset_ranged()
	health.reset()
	stamina = max_stamina
	stamina_changed.emit(stamina, max_stamina)
