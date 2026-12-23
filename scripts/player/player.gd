class_name Player
extends CharacterBody2D
## Grey-box player: 8-way move, dodge roll with i-frames, stamina.
## Numbers are placeholders from design doc §5. Roll timing is in physics
## ticks (60/sec) so i-frames are frame-accurate.

signal stamina_changed(value: float, max_value: float)
signal parried(source: Node)
signal boost_changed(active: bool)  ## Stamina Draught boost started / ran out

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

@export var block_cost: float = 1.0        ## spent when the guard is raised
@export var block_reduction: float = 0.4   ## normal block: 40% less damage
@export var parry_reduction: float = 1.0   ## perfect block: 80-100% (design doc §5)
var parry_frames: int:                     ## perfect-block window after raising the guard; grows with Discipline
	get: return Stats.parry_frames()
@export var block_move_mult: float = 0.6  ## ~58 px/s at walk 96
@export var block_pushback: float = 80.0
@export var crit_multiplier: float = 2.0  ## riposte: first hit on an enemy you just parried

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
var _boost_t: float = 0.0  ## Stamina Draught boost left, sec
var _boost_item: StringName = &""  ## the item whose boost is running
var _boost_regen_mult: float = 1.0
var _boost_delay_mult: float = 1.0
var boosted: bool:
	get: return _boost_t > 0.0
var _regen_timer: float = 0.0
var _roll_tick: int = 0
var _roll_dir: Vector2 = Vector2.ZERO
var _roll_speed: float = 0.0  ## this roll's speed and i-frames, set by the equip load when it starts
var _roll_iframes: int = 0
var dead: bool = false
var _stagger_tick: int = 0
var _stagger_total: int = 1   ## length of the current stagger (knockback decays over it)
var _knockback: Vector2 = Vector2.ZERO
var _attack_tick: int = 0
var _attack_kind: StringName = &""  ## &"light" / &"heavy" while attacking
var _swing: Line2D                  ## arc drawn during active frames
var _attack_shape: CollisionShape2D ## AttackHitbox's shape: a wedge matching the drawn arc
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
const GUARD_TINT := Color(0.6, 0.8, 1.0)
const HIT_NUMBER := Color(1.0, 0.35, 0.3)    ## damage numbers on the player
const BLOCK_NUMBER := Color(0.6, 0.8, 1.0)
const DamageNumber := preload("res://scripts/combat/damage_number.gd")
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
	_attack_shape = attack_hitbox.get_node("CollisionShape2D")
	_attack_shape.shape = ConvexPolygonShape2D.new()  # own shape (the scene shares the body circle)
	_swing = Line2D.new()
	_swing.width = 2.0
	_swing.default_color = Color(1, 1, 1, 0.85)
	_swing.visible = false
	add_child(_swing)
	_cache_move_keys()
	_build_dev_readout()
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
		if dir != Vector2.ZERO:
			_facing = dir.normalized()
		if attacking:
			_drop_guard()
			velocity = Vector2.ZERO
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
		else:
			_update_guard()
			var speed := walk * (block_move_mult if blocking else 1.0)
			sprinting = _space_hold >= sprint_hold_frames and dir != Vector2.ZERO \
					and not blocking and not _sprint_locked and stamina > 0.0 and equip_load.sprint
			if sprinting:
				speed = sprint_speed
				_sprint_ticks += 1
				_spend(sprint_cost * delta)
				if stamina <= 0.0:
					_sprint_locked = true
			velocity = dir * speed
			if _wants("dodge") and equip_load.roll <= 0.0:
				_clear_buffer()
				DamageNumber.spawn(global_position, "Too heavy", Color(0.9, 0.85, 0.7), false)
			elif _wants("dodge") and stamina >= roll_cost:
				_drop_guard()
				_clear_buffer()
				_start_roll(dir if dir != Vector2.ZERO else _facing)
			elif _wants("attack_heavy") and stamina >= weapon.heavy_cost:
				_drop_guard()
				_clear_buffer()
				_start_attack(&"heavy")
			elif _wants("debug_smite"):  # TESTING ONLY
				_drop_guard()
				_clear_buffer()
				_start_attack(&"debug")
			elif _wants("attack_light") and stamina >= weapon.light_cost:
				_drop_guard()
				_clear_buffer()
				_start_attack(&"light")
			elif _wants("use_shard") and _try_use(Inventory.shard_slot):
				pass
			elif _wants("use_hotbar") and _try_use(Inventory.selected_hotbar()):
				pass
			elif _wants("switch_weapon"):
				_clear_buffer()
				if Inventory.switch_weapon():
					DamageNumber.spawn(global_position, weapon.display_name, Color(0.9, 0.85, 0.7), false)
	if _buffer_tick > 0:
		_buffer_tick -= 1
	if not rolling:
		velocity += _enemy_push()
	move_and_slide()
	_regen(delta)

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
	if _dev_readout.visible:
		var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
		_dev_readout.text = "in %s  vel %s  stam %.1f  wpn %s\nstagger %d roll %d atk %d use %d  ts %.1f  phys %s\nhold %d sprintT %d  buf %s %d  parry %df  load %s" % [
			dir.snappedf(0.01), velocity.snappedf(1.0), stamina, weapon.id,
			_stagger_tick, _roll_tick, _attack_tick, _use_tick,
			Engine.time_scale, is_physics_processing(),
			_space_hold, _sprint_ticks, _buffered, _buffer_tick, parry_frames, Inventory.load_tier().id]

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

func _start_roll(dir: Vector2) -> void:
	_spend(roll_cost)
	_roll_dir = dir.normalized()
	_roll_tick = roll_frames
	var equip_load := Inventory.load_tier()
	_roll_speed = roll_distance * equip_load.roll * 60.0 / roll_frames
	_roll_iframes = iframes + equip_load.iframes

func _process_roll() -> void:
	velocity = _roll_dir * _roll_speed
	var elapsed := roll_frames - _roll_tick
	var invulnerable := elapsed < _roll_iframes  # i-frames at start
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

func _start_attack(kind: StringName) -> void:
	var locked_aim: Vector2 = lock_on.aim_direction()
	if locked_aim != Vector2.ZERO:
		_facing = locked_aim
	elif use_mouse_aim:
		var aim := get_global_mouse_position() - global_position
		if aim.length() > 1.0:
			_facing = aim.normalized()
	_attack_kind = kind
	var heavy := kind == &"heavy"
	var debug := kind == &"debug"  # TESTING ONLY: light swing, free, debug_damage
	if not debug:
		_spend(weapon.heavy_cost if heavy else weapon.light_cost)
	_attack_tick = _attack_total()
	attack_hitbox.damage = debug_damage if debug else Stats.weapon_damage(weapon, heavy)
	# Hitbox = the slash you see (playtest 2: swings that looked like hits
	# missed, the old hitbox was a 20 px circle under a 52 px arc).
	attack_hitbox.position = Vector2.ZERO
	attack_hitbox.scale = Vector2.ONE
	attack_hitbox.rotation = _facing.angle()
	var wedge := PackedVector2Array([Vector2.ZERO])
	wedge.append_array(_arc_points(heavy))
	(_attack_shape.shape as ConvexPolygonShape2D).points = wedge

## Outer edge of the slash, around +x (rotate by the facing angle). Shared by
## the hitbox wedge and the drawn arc so they always match.
func _arc_points(heavy: bool) -> PackedVector2Array:
	var r: float = (weapon.heavy_reach + 10.0 * weapon.heavy_size) if heavy else (weapon.light_reach + 10.0)
	var half := deg_to_rad(weapon.heavy_arc_deg if heavy else weapon.light_arc_deg)
	var pts := PackedVector2Array()
	for i in 9:
		pts.append(Vector2.from_angle(-half + 2.0 * half * i / 8.0) * r)
	return pts

func _attack_frames() -> Vector3i:  ## startup, active, recovery
	if _attack_kind == &"heavy":
		return Vector3i(weapon.heavy_startup, weapon.heavy_active, weapon.heavy_recovery)
	return Vector3i(weapon.light_startup, weapon.light_active, weapon.light_recovery)

func _attack_total() -> int:
	var f := _attack_frames()
	return f.x + f.y + f.z

func _process_attack() -> void:
	var f := _attack_frames()
	var elapsed := _attack_total() - _attack_tick
	var in_active := elapsed >= f.x and elapsed < f.x + f.y
	attack_hitbox.active = in_active
	if _attack_kind == &"heavy":
		if elapsed < f.x:
			# Wind-up tell: swell up as the swing charges (shape, not color).
			sprite.scale = Vector2.ONE * (1.0 + 0.2 * float(elapsed) / f.x)
		else:
			sprite.scale = Vector2.ONE
		if in_active:
			velocity = _facing * weapon.heavy_step
	_show_swing(in_active)
	_attack_tick -= 1
	if _attack_tick == 0:
		_end_attack()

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
	_using = def
	_use_tick = def.use_frames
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
			DamageNumber.spawn(global_position, "+%d" % roundi(health.hp - before), Color(0.5, 1.0, 0.55), true)
			sprite.modulate = Color(1.6, 2.4, 1.6)
			create_tween().tween_property(sprite, "modulate", Color.WHITE, 0.25)
		ConsumableDef.Effect.STAMINA_BOOST:
			set_boost(def.duration, def.id)
			_regen_timer = minf(_regen_timer, regen_delay * _boost_delay_mult)
			DamageNumber.spawn(global_position, "Stamina+", Color(0.55, 1.0, 0.75), true)

## Ends an item use (finished, or cut short by a hit).
func _end_use() -> void:
	_use_tick = 0
	_using = null
	sprite.scale = Vector2.ONE

func _on_weapon_changed(def: Resource) -> void:
	weapon = def

func _on_attack_landed(_target: Hurtbox) -> void:
	Feel.impact(&"heavy_hit" if _attack_kind == &"heavy" else &"land_hit")

## Cancel or finish an attack: hitbox off, visuals reset.
func _end_attack() -> void:
	_attack_tick = 0
	_attack_kind = &""
	attack_hitbox.active = false
	sprite.scale = Vector2.ONE
	_swing.visible = false

## Placeholder slash: an arc in front of the player while the hitbox is live.
func _show_swing(on: bool) -> void:
	if on and not _swing.visible:
		var heavy := _attack_kind == &"heavy"
		_swing.width = 4.0 if heavy else 2.0
		_swing.points = _arc_points(heavy)
		_swing.rotation = _facing.angle()
	_swing.visible = on

func _spend(amount: float) -> void:
	stamina = max(stamina - amount, 0.0)
	_regen_timer = regen_delay * (_boost_delay_mult if boosted else 1.0)
	stamina_changed.emit(stamina, max_stamina)

func _regen(delta: float) -> void:
	if _boost_t > 0.0:
		_boost_t -= delta
		if _boost_t <= 0.0:
			set_boost(0.0)
	if _regen_timer > 0.0:
		_regen_timer -= delta
	elif stamina < max_stamina:
		stamina = min(stamina + stamina_regen * Inventory.load_tier().regen * (_boost_regen_mult if boosted else 1.0) * delta, max_stamina)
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
	# A hit before an item's effect lands wastes it (it was spent on use).
	_roll_tick = 0
	_end_attack()
	_end_use()
	hurtbox.set_deferred("monitorable", true)
	# Heavy enemy attacks can stagger longer / knock back harder (Hitbox exports).
	var hb = hurtbox.last_hitbox  # untyped: Hitbox exports, null for bolts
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
	Feel.impact(&"death")
	velocity = Vector2.ZERO
	_roll_tick = 0
	_end_attack()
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
	_end_use()
	_drop_guard()
	_regen_timer = 0.0
	hurtbox.monitorable = true
	sprite.modulate = Color.WHITE
	health.reset()
	stamina = max_stamina
	stamina_changed.emit(stamina, max_stamina)
	set_boost(0.0)

## Stamina boost from `item` with `t` seconds left (a draught, or carried
## through a door). t = 0 ends it.
func set_boost(t: float, item: StringName = &"") -> void:
	var was := boosted
	_boost_t = maxf(t, 0.0)
	var def := Items.get_def(item) if item != &"" else null
	if boosted and def != null:
		_boost_item = item
		_boost_regen_mult = def.power
		_boost_delay_mult = def.delay_mult
	elif not boosted:
		_boost_item = &""
		_boost_regen_mult = 1.0
		_boost_delay_mult = 1.0
	if boosted != was:
		boost_changed.emit(boosted)

## Checkpoint rest: full heal and stamina.
func rest() -> void:
	health.reset()
	stamina = max_stamina
	stamina_changed.emit(stamina, max_stamina)
