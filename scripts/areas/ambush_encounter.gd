extends Area2D
## Goblin Gang Ambush trigger (design doc §7). Walking into this area (any of
## its CollisionShape2D children, e.g. one line at each end of a corridor)
## closes the gate(s) and spawns the gang from the Marker2D children of
## `spawns`, one every `spawn_delay` seconds, already alert. Both `gate` and
## the optional `exit_gate` are open until triggered, shut during the fight,
## and reopen when every goblin is dead.
## Clearing is remembered (`GameState.cleared_encounters`) until the player
## dies or rests; then the ambush re-arms. Layer: none. Mask: player.
## Optional `lever` (scripts/areas/ambush_lever.gd): the goblins pull it to
## shut the gates; once cleared the player can break it for good, and from
## then on the ambush still spawns but the gates stay open.

signal started
signal finished

@export var enemy_scenes: Array[PackedScene] = []
@export var spawns: Node           ## parent of Marker2D spawn points
@export var gate: StaticBody2D       ## shut while the fight runs
@export var exit_gate: StaticBody2D  ## optional second gate, same behavior
@export var lever: Area2D            ## optional ambush_lever.gd
@export var spawn_delay: float = 0.4
@export var alert_range: float = 600.0

var _triggered: bool = false
var _alive: int = 0
var _all_spawned: bool = false
var _spawned: Array[Node] = []
var _run_id: int = 0  ## bumped on re-arm so a spawn loop in progress stops

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	GameState.world_reset.connect(_rearm)
	_triggered = GameState.is_cleared(self)  # already beaten: stay quiet
	_set_gates(false)
	if lever:
		lever.set_breakable(_triggered)

## Death or rest while this room is loaded: remove the gang (dead or alive,
## so `enemies.reset` can't revive them in place) and arm the trigger again.
func _rearm() -> void:
	_run_id += 1
	for e in _spawned:
		if is_instance_valid(e):
			e.queue_free()
	_spawned.clear()
	_alive = 0
	_all_spawned = false
	_triggered = false
	_set_gates(false)
	if lever:
		lever.rearm()

func _on_body_entered(body: Node2D) -> void:
	if _triggered or not body.is_in_group(&"player") or body.dead:
		return
	_triggered = true
	started.emit()
	_run.call_deferred()  # physics objects can't be added mid-query

func _run() -> void:
	var run_id := _run_id
	if not _lever_broken():
		_shut_gates_after_pull(run_id)
	var points := spawns.get_children().filter(func(n): return n is Marker2D)
	for i in enemy_scenes.size():
		var e: Node2D = enemy_scenes[i].instantiate()
		e.position = (points[i % points.size()] as Marker2D).global_position
		if "sight_range" in e:
			e.sight_range = alert_range  # ambushers know where you are
		if "knows_player" in e:
			e.knows_player = true  # no line-of-sight check either
		get_parent().add_child(e, true)  # readable names (DrunkGoblin2, not @CharacterBody2D@3)
		_spawned.append(e)
		_alive += 1
		e.health.died.connect(_on_enemy_died)
		await get_tree().create_timer(spawn_delay).timeout
		if run_id != _run_id or not is_inside_tree():
			return  # re-armed (or room left) mid-spawn
	_all_spawned = true
	_check_done()

func _lever_broken() -> bool:
	return lever != null and lever.broken

## The lever tell plays, then the gates slam (unless the fight already ended).
func _shut_gates_after_pull(run_id: int) -> void:
	if lever:
		await lever.pull()
	if run_id == _run_id and is_inside_tree() and not (_all_spawned and _alive <= 0):
		_set_gates(true)

func _on_enemy_died() -> void:
	_alive -= 1
	_check_done()

func _check_done() -> void:
	if _all_spawned and _alive <= 0:
		_set_gates(false)
		GameState.mark_cleared(self)
		if lever:
			lever.set_breakable(true)
		finished.emit()

func _set_gates(closed: bool) -> void:
	_set_closed(gate, closed)
	if exit_gate:
		_set_closed(exit_gate, closed)

func _set_closed(body: StaticBody2D, closed: bool) -> void:
	body.visible = closed
	body.get_node("CollisionShape2D").set_deferred("disabled", not closed)
