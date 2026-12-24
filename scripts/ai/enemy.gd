class_name Enemy
extends CharacterBody2D
## Shared enemy base (design doc §7). Owns the plumbing every enemy needs:
## group membership, player lookup, spawn/reset, death (reward, fade out),
## and the parry hook. Subclasses implement behaviour in `_think()` and may
## override `_on_death()`, `_on_reset()`, `_on_player_dead()` and `on_parried()`.
##
## Scene contract: a `Health` child, a `Hurtbox` child wired to it.

@export var reward: int = 10  ## currency on death ("small currency")
## Loot table: {"item": id from autoload/items.gd, "chance": 0 to 1}. Each
## entry is rolled on its own at death. Set in the enemy's .tscn.
@export var drops: Array[Dictionary] = []
## Optional: only notice the player while they stand inside this area
## (Area2D, mask = player). Lets a room have "sides" that each wake their
## own enemy. Once aware, the enemy keeps chasing as usual.
@export var aggro_zone: Area2D
## Optional: can't notice the player at all until they cross (touch) one of
## these Area2D lines (mask = player). Then noticing works as normal. Re-locks
## on reset. Hits still wake the enemy.
@export var aggro_lines: Array[Area2D] = []

## Skip the line-of-sight check when noticing (ambushers know where you are).
var knows_player: bool = false
var _lines_crossed: bool = false

@onready var health: Health = $Health
@onready var hurtbox: Hurtbox = $Hurtbox

var dead: bool = false
var _timer: float = 0.0        ## generic state timer, counts down each tick
var _player: Node2D
var _spawn_pos: Vector2
var _spawn_layer: int
var _dev_label: Label
## Navigation (playtest 1, C1): used to chase when there's no clear straight
## line to the target. The room bakes the navmesh (scripts/areas/room.gd).
var nav_agent: NavigationAgent2D
var _repath: float = 0.0
var _body_radius: float = 10.0
var _nav_map_set: bool = false
## Stuck recovery: chasing but barely moving (caught on a corner or another
## enemy) forces navmesh pathing for a moment even if the straight line
## looked clear.
var _last_pos: Vector2
var _stuck_t: float = 0.0
var _force_nav_t: float = 0.0
## Soft separation (playtest 2): bodies don't collide with each other, so
## overlapping enemies (and the player) push apart, heavier ones less.
@export var push_mass: float = 1.0          ## goblins 1, orcs 3, king 6
@export var separation_speed: float = 120.0 ## push at full overlap, px/s
## Playtest 3: an anchored body (the seated king) is never pushed; bodies
## in group `anchored` push others with all of the overlap instead.
var anchored: bool = false
const ANCHORED_MASS := 1e6
## Riposte (playtest 2): after the player parries this enemy, its stun is a
## crit window: the player's first hit in it deals x their crit_multiplier.
var _riposte_t: float = 0.0
var _crit_mark: Polygon2D
const CRIT_COLOR := Color(1.0, 0.82, 0.25)
## Hit reaction (playtest 4, E2): the player's hits shove the enemy back. The
## hit's `knockback` (weapon_def.gd, px/s) is divided by push_mass and fades
## out over KNOCK_TIME. 0 = immovable.
@export var knockback_mult: float = 1.0
const KNOCK_TIME := 0.15
var _knock_vel: Vector2 = Vector2.ZERO
var _knock_t: float = 0.0
@export var stuck_check_time: float = 0.3  ## moving <25% of the intended distance this long = stuck
@export var force_nav_time: float = 1.0

func _ready() -> void:
	add_to_group(&"enemies")
	_spawn_pos = global_position
	_spawn_layer = collision_layer
	health.died.connect(_die)
	hurtbox.hit_taken.connect(_flash_hit)
	hurtbox.hit_taken.connect(_knock_back)
	hurtbox.hit_taken.connect(_check_kick)
	_dev_label = Label.new()
	_dev_label.add_theme_font_size_override("font_size", 8)
	_dev_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.6))
	_dev_label.size = Vector2(120, 12)
	_dev_label.position = Vector2(-60, -52)
	_dev_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dev_label.z_index = 50
	add_child(_dev_label)
	DevMode.register(_dev_label)
	_setup_nav_agent()
	_build_crit_mark()
	if not hurtbox.damage_modifier.is_valid():
		hurtbox.damage_modifier = _riposte_modifier
	for line in aggro_lines:
		if line:
			line.body_entered.connect(_on_aggro_line_entered)
	# Killed since the last death / rest: stay dead when the room reloads.
	if _persists() and GameState.killed_enemies.has(GameState.encounter_id(self)):
		_set_dead_quiet.call_deferred()
	elif _persists() and GameState.enemy_states.has(GameState.encounter_id(self)):
		_restore_state.call_deferred(GameState.enemy_states[GameState.encounter_id(self)])

## Placed enemies only: ambush spawns have no owner (and the ambush itself
## remembers being cleared).
func _persists() -> bool:
	return owner != null

## The player is leaving the room (GameState.travel): remember where we
## are, our HP and whether we'd noticed them.
func remember_state() -> void:
	if dead or not _persists():
		return
	GameState.enemy_states[GameState.encounter_id(self)] = {
		"pos": global_position, "hp": health.hp, "aware": _is_aware()}

## Back in the room: pick up where we were. Mid-attack enemies come back
## simply aware (no half-finished swing); unaware ones idle.
func _restore_state(d: Dictionary) -> void:
	global_position = d.pos
	health.hp = minf(d.hp, health.max_hp)
	if d.aware:
		_lines_crossed = true
		_restore_aware()

## Subclasses: true once they've noticed the player.
func _is_aware() -> bool:
	return false

## Subclasses: go straight to their aware/chasing state.
func _restore_aware() -> void:
	pass

func _on_aggro_line_entered(body: Node2D) -> void:
	if body.is_in_group(&"player"):
		_lines_crossed = true

## Already dead on load: no reward, no fade, just gone until reset().
func _set_dead_quiet() -> void:
	dead = true
	velocity = Vector2.ZERO
	_on_death()
	hurtbox.monitorable = false
	collision_layer = 0
	hide()

## Hit flash on every landed hit. Uses the Sprite's modulate, which the
## subclasses leave alone (they tell attacks with `sprite.color`/`scale`).
func _flash_hit(amount: float, _source: Node) -> void:
	var s := get_node_or_null("Sprite") as CanvasItem
	if s == null or amount <= 0.0:
		return
	s.modulate = Color(3, 3, 3)
	s.create_tween().tween_property(s, "modulate", Color.WHITE, 0.12)

## Shoved away from whoever hit us, harder for light enemies. Only hits that
## carry a knockback (the player's swings and shots) do it.
func _knock_back(amount: float, source: Node) -> void:
	var hb = hurtbox.last_hitbox  # untyped: a Hitbox or the player's shot
	if amount <= 0.0 or dead or anchored or not (source is Node2D) or hb == null:
		return
	var kb: float = hb.get("knockback") if hb.get("knockback") != null else 0.0
	if kb <= 0.0:
		return
	var away := global_position - (source as Node2D).global_position
	if away.length_squared() < 0.01:
		return
	_knock_vel = away.normalized() * kb * knockback_mult / maxf(push_mass, 0.01)
	_knock_t = KNOCK_TIME

## Playtest 4, E2: the player's kick (a guard-break hit) lands. After the
## hit's own damage reaction, so a subclass can lengthen its stagger.
func _check_kick(_amount: float, _source: Node) -> void:
	var hb = hurtbox.last_hitbox
	if not dead and hb != null and hb.get("guard_break") == true:
		on_kicked()

## Kicked. Default: only the shove (orcs, the king). Goblins reel.
func on_kicked() -> void:
	pass

## Text for the dev-mode label above the enemy. Override to add state info.
func _debug_text() -> String:
	return String(name)

func _physics_process(delta: float) -> void:
	if _dev_label.visible:
		_dev_label.text = _debug_text()
	# Hitstop (Feel) sets time_scale to 0, but physics still ticks with
	# delta == 0. Skip the tick: AI that divides by delta would go NaN and
	# vanish (the Mutated Goblin flurry did), and timers should freeze anyway.
	if delta == 0.0:
		return
	if _riposte_t > 0.0:
		_riposte_t -= delta
		_crit_mark.visible = _riposte_t > 0.0 and not dead
		_crit_mark.scale = Vector2.ONE * (1.0 + 0.25 * sin(_riposte_t * 18.0))
	_player = get_tree().get_first_node_in_group(&"player")
	if _player == null or dead:
		return
	if _player.dead:
		_on_player_dead()
		return
	_timer -= delta
	velocity = Vector2.ZERO
	_think(delta, _player.global_position - global_position)
	if _knock_t > 0.0:
		velocity += _knock_vel * (_knock_t / KNOCK_TIME)  # linear fade: slides speed * KNOCK_TIME / 2
		_knock_t -= delta
	velocity += _separation()
	move_and_slide()

## Push away from overlapping living enemies and the player (not while they
## roll: rolls pass through). Split by mass: a goblin moves off an orc.
func _separation() -> Vector2:
	var push := Vector2.ZERO
	if anchored:
		return push
	for other in get_tree().get_nodes_in_group(&"enemies"):
		if other == self or not (other is CharacterBody2D) or other.dead:
			continue
		push += push_from(other.global_position, other._body_radius, other.push_mass)
	for other in get_tree().get_nodes_in_group(&"anchored"):
		if other == self or other.dead or other.is_in_group(&"enemies"):
			continue
		push += push_from(other.global_position, other._body_radius, ANCHORED_MASS)
	if not _player.dead and not _player.rolling:
		push += push_from(_player.global_position, 10.0, 1.0)
	return push

## Velocity pushing this body away from a body at `pos` (radius `r`, mass
## `m`) if they overlap (with a 2 px skin). Also used by the player.
func push_from(pos: Vector2, r: float, m: float, mass: float = push_mass) -> Vector2:
	var d := global_position - pos
	var min_d := _body_radius + r + 2.0
	var dist := d.length()
	if dist >= min_d:
		return Vector2.ZERO
	var dir := d / dist if dist > 0.01 else Vector2.RIGHT.rotated(float(get_instance_id() % 628) / 100.0)
	return dir * ((min_d - dist) / min_d) * separation_speed * (m / (m + mass))

## Subclasses call this from IDLE before becoming aware.
## Range, then aggro line / zone, then line of sight: never notice the
## player through a wall. Once aware, walls don't matter (no LOS to keep aggro).
func _can_notice(dist: float, sight: float) -> bool:
	if dist > sight:
		return false
	if not aggro_lines.is_empty() and not _lines_crossed:
		return false
	if aggro_zone != null and not aggro_zone.overlaps_body(_player):
		return false
	return knows_player or has_line_of_sight()

## True if no wall (physics layer 1, gates included) blocks the straight
## line from this enemy to the player.
func has_line_of_sight() -> bool:
	var query := PhysicsRayQueryParameters2D.create(global_position, _player.global_position, 1)
	query.exclude = [get_rid()]
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()

func _setup_nav_agent() -> void:
	var body := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if body and body.shape is CircleShape2D:
		_body_radius = (body.shape as CircleShape2D).radius
	nav_agent = NavigationAgent2D.new()
	nav_agent.radius = _body_radius
	nav_agent.path_desired_distance = 8.0
	nav_agent.target_desired_distance = 8.0
	nav_agent.avoidance_enabled = false
	add_child(nav_agent)

## Chase velocity toward the player: straight at them when the body can
## travel there unobstructed, otherwise along the navmesh around walls.
func chase_velocity(speed: float) -> Vector2:
	return move_toward_point(_player.global_position, speed)

## Velocity toward `target`, pathing around walls when needed.
func move_toward_point(target: Vector2, speed: float) -> Vector2:
	var to := target - global_position
	if to.length() < 1.0:
		return Vector2.ZERO
	var dt := get_physics_process_delta_time()
	_use_room_nav_map()
	_check_stuck(speed, dt)
	if _force_nav_t <= 0.0 and _clear_path_to(target):
		return to.normalized() * speed
	_repath -= dt
	if _repath <= 0.0 or nav_agent.target_position.distance_to(target) > 32.0:
		_repath = 0.25
		nav_agent.target_position = target
	var next := nav_agent.get_next_path_position()
	if nav_agent.is_navigation_finished() or next.distance_to(global_position) < 0.5:
		return to.normalized() * speed  # no navmesh yet (first frames) or no path
	return (next - global_position).normalized() * speed

## Rooms bake their navmesh after their children are ready, so pick this
## body's map (sized to its radius) on first use.
func _use_room_nav_map() -> void:
	if _nav_map_set:
		return
	_nav_map_set = true
	var room := get_tree().current_scene
	if room and room.has_method(&"nav_map_for"):
		var map: RID = room.nav_map_for(_body_radius)
		if map.is_valid():
			nav_agent.set_navigation_map(map)

func _check_stuck(speed: float, dt: float) -> void:
	_force_nav_t = maxf(_force_nav_t - dt, 0.0)
	var moved := global_position.distance_to(_last_pos)
	_last_pos = global_position
	if moved > speed * dt * 4.0:
		_stuck_t = 0.0  # first call after a pause (or a knockback): no data
	elif moved < speed * dt * 0.25:
		_stuck_t += dt
		if _stuck_t >= stuck_check_time:
			_stuck_t = 0.0
			_force_nav_t = force_nav_time
			_repath = 0.0
	else:
		_stuck_t = 0.0

## True if this enemy's body could slide straight to `target` without
## touching a wall (a thin ray would let it clip corners and stick).
## `stop_short`: the sweep ends this far before `target`. Attack checks pass
## their lunge's stop distance: the body only has to fit where the lunge ends,
## not on top of the player (playtest 4: a player near a wall was never
## attacked, because a goblin-sized body didn't fit at their centre).
func _clear_path_to(target: Vector2, stop_short: float = 0.0) -> bool:
	var motion := target - global_position
	if stop_short > 0.0:
		var length := motion.length() - stop_short
		if length <= 0.0:
			return true
		motion = motion.normalized() * length
	var circle := CircleShape2D.new()
	circle.radius = _body_radius
	var q := PhysicsShapeQueryParameters2D.new()
	q.shape = circle
	q.transform = Transform2D(0.0, global_position)
	q.motion = motion
	q.collision_mask = 1
	q.exclude = [get_rid()]
	var r := get_world_2d().direct_space_state.cast_motion(q)
	return r.size() == 2 and r[0] >= 1.0

## The player parried us: open the crit window for as long as the parry
## stun lasts (subclasses' `parry_stun_time`, else 1 s).
func open_riposte() -> void:
	if dead:
		return
	var t = get(&"parry_stun_time")
	_riposte_t = float(t) if t != null else 1.0
	_crit_mark.visible = true

## Hurtbox damage modifier: the first player hit in the window crits.
func _riposte_modifier(_amount: float, source: Node, _parryable: bool) -> float:
	if _riposte_t > 0.0 and source != null and source.is_in_group(&"player"):
		_riposte_t = 0.0
		_crit_mark.visible = false
		hurtbox.number_color = CRIT_COLOR
		hurtbox.number_prefix = "CRIT "
		hurtbox.number_big = true
		Feel.impact(&"crit")
		var mult = source.get(&"crit_multiplier")
		return float(mult) if mult != null else 2.0
	hurtbox.number_color = Color.WHITE
	return 1.0

## Pulsing gold diamond over the head while the crit window is open
## (shape + color, so it reads without color alone).
func _build_crit_mark() -> void:
	_crit_mark = Polygon2D.new()
	_crit_mark.polygon = PackedVector2Array([Vector2(0, -5), Vector2(4, 0), Vector2(0, 5), Vector2(-4, 0)])
	_crit_mark.color = CRIT_COLOR
	_crit_mark.position = Vector2(0, -30 - _body_radius)
	_crit_mark.z_index = 40
	_crit_mark.visible = false
	add_child(_crit_mark)

## Per-tick behaviour. Set `velocity` here; the base calls move_and_slide().
## `to_player` is the vector from this enemy to the player.
func _think(_delta: float, _to_player: Vector2) -> void:
	pass

## The player died or is respawning: stand down (e.g. return to idle).
func _on_player_dead() -> void:
	pass

## The player parried one of our attacks. Default: nothing.
func on_parried() -> void:
	pass

## Called at the start of death, before the fade, to cancel attacks/telegraphs.
func _on_death() -> void:
	pass

## Called at the end of `reset()` so subclasses can restore their state.
func _on_reset() -> void:
	pass

func _die() -> void:
	dead = true
	Sfx.play(&"enemy_death", global_position)
	velocity = Vector2.ZERO
	_riposte_t = 0.0
	_crit_mark.visible = false
	_on_death()
	GameState.currency += reward
	var loot := roll_drops()
	for i in loot.size():
		GameState.drop_item(loot[i], global_position + Vector2(12.0 * i, 0))
	if _persists():
		GameState.killed_enemies[GameState.encounter_id(self)] = true
	hurtbox.set_deferred("monitorable", false)
	set_deferred("collision_layer", 0)
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.4)
	tw.tween_callback(hide)

## The items this death drops, usually none.
func roll_drops() -> Array[StringName]:
	var out: Array[StringName] = []
	for d in drops:
		if randf() < d.chance:
			out.append(StringName(d.item))
	return out

## Checkpoint rest / player respawn: enemies come back at their spawn.
func reset() -> void:
	dead = false
	global_position = _spawn_pos
	modulate.a = 1.0
	show()
	collision_layer = _spawn_layer
	hurtbox.monitorable = true
	health.reset()
	_lines_crossed = false
	_knock_t = 0.0
	_on_reset()
