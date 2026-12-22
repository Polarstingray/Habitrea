extends Node2D
## Hard lock-on (design doc §6). R toggles; Tab switches to the enemy nearest
## the cursor (or the next nearest, without mouse aim). While locked, the
## player's attacks aim at the target instead of the mouse.
## Auto-switch: when the target dies, the lock jumps to the nearest enemy in
## range (or releases if none). It breaks if the target gets past `break_range`.
## The reticle is a shape (corner brackets), not a color-only cue.
##
## Created by the player at runtime; targets anything in the "enemies" group
## that has a living `Health` child (enemies and the training dummy).

signal target_changed(target: Node2D)

@export var lock_range: float = 220.0   ## px from the player to acquire
@export var break_range: float = 300.0  ## px from the player to lose the lock
## Set by a room (e.g. a boss arena) to widen both ranges while the player is
## there; 0 = the normal ranges.
var range_override: float = 0.0
@export var reticle_size: float = 16.0  ## half-width of the bracket box
@export var reticle_color: Color = Color(1.0, 0.95, 0.6)

var player: Node2D
var target: Node2D = null

var _pulse: float = 0.0

func _ready() -> void:
	top_level = true  # follows the target, not the player
	z_index = 40
	visible = false

func _physics_process(_delta: float) -> void:
	if player == null:
		return
	if player.dead:
		release()
		return
	if Input.is_action_just_pressed("lock_on"):
		if target:
			release()
		else:
			_set_target(_pick(_candidates()))
	elif Input.is_action_just_pressed("lock_switch") and target:
		var others := _candidates().filter(func(e): return e != target)
		if not others.is_empty():
			_set_target(_pick(others))

	if target and not _targetable(target):
		# Auto-switch on kill (or the target vanished, e.g. a room change).
		_set_target(_nearest(_candidates()))
	elif target and player.global_position.distance_to(target.global_position) > maxf(break_range, range_override):
		release()

func _process(delta: float) -> void:
	if target and is_instance_valid(target):
		global_position = target.global_position
		_pulse = fmod(_pulse + delta * 4.0, TAU)
		queue_redraw()

## Direction from the player to the target, or ZERO when not locked.
func aim_direction() -> Vector2:
	if target == null or not is_instance_valid(target):
		return Vector2.ZERO
	return (target.global_position - player.global_position).normalized()

func release() -> void:
	_set_target(null)

func _set_target(t: Node2D) -> void:
	if t == target:
		return
	target = t
	visible = t != null
	if t:
		global_position = t.global_position
	target_changed.emit(t)

func _candidates() -> Array:
	return get_tree().get_nodes_in_group(&"enemies").filter(func(e):
		return _targetable(e) \
			and player.global_position.distance_to(e.global_position) <= maxf(lock_range, range_override))

func _targetable(e: Node) -> bool:
	if not is_instance_valid(e) or not e.is_inside_tree() or not (e is Node2D):
		return false
	if not e.visible or e.get("dead") == true:
		return false
	var h := e.get_node_or_null("Health")
	return h != null and h.hp > 0.0

## Prefer the enemy closest to where the player is pointing.
func _pick(list: Array) -> Node2D:
	if list.is_empty():
		return null
	if not player.use_mouse_aim:
		return _nearest(list)
	var mouse := get_global_mouse_position()
	var best: Node2D = null
	var best_d := INF
	for e: Node2D in list:
		var d := e.global_position.distance_squared_to(mouse)
		if d < best_d:
			best_d = d
			best = e
	return best

func _nearest(list: Array) -> Node2D:
	var best: Node2D = null
	var best_d := INF
	for e: Node2D in list:
		var d := e.global_position.distance_squared_to(player.global_position)
		if d < best_d:
			best_d = d
			best = e
	return best

func _draw() -> void:
	# Four corner brackets that breathe in and out slightly.
	var s := reticle_size + sin(_pulse) * 1.5
	var arm := 5.0
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var p: Vector2 = corner * s
		draw_line(p, p - Vector2(corner.x * arm, 0), reticle_color, 1.5)
		draw_line(p, p - Vector2(0, corner.y * arm), reticle_color, 1.5)
