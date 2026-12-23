extends Area2D
## Goblin Gang Ambush trigger (design doc §7). Walking into this area (any of
## its CollisionShape2D children, e.g. one line at each end of a corridor)
## closes the gate(s) and spawns the gang from the Marker2D children of
## `spawns`, one every `spawn_delay` seconds, already alert. Both `gate` and
## the optional `exit_gate` are open until triggered, shut during the fight,
## and reopen when every goblin is dead.
## Clearing is remembered (`GameState.cleared_encounters`) until the player
## dies or rests; then the ambush re-arms. Layer: none. Mask: player.
## Optional `lever` (scripts/areas/ambush_lever.gd): the gang's first goblin
## (the one spawned nearest the lever) runs to it and pulls it, and only then
## do the gates shut. Kill it on the way and they stay open this time. Once
## cleared the player can break the lever for good: from then on the ambush
## still spawns but nobody goes for the lever and the gates stay open.
## Optional `reward_gate`: the opposite of the others: shut until the gang
## is beaten, open once cleared (e.g. a Health Shard behind the fight).

signal started
signal finished

@export var enemy_scenes: Array[PackedScene] = []
@export var spawns: Node           ## parent of Marker2D spawn points
@export var gate: StaticBody2D       ## shut while the fight runs
@export var exit_gate: StaticBody2D  ## optional second gate, same behavior
@export var lever: Area2D            ## optional ambush_lever.gd
@export var reward_gate: StaticBody2D  ## optional: shut until cleared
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
	# Immediately, not deferred: the room bakes its navmesh right after this
	# _ready, and an open gate must not be baked in as a wall.
	_set_gates(false, true)
	_set_reward_gate(not _triggered, true)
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
	_set_reward_gate(true)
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
	var points := spawns.get_children().filter(func(n): return n is Marker2D)
	var order := _spawn_order(points)
	var want_puller: bool = lever != null and not lever.broken
	if want_puller and not lever.pulled.is_connected(_on_lever_pulled):
		lever.pulled.connect(_on_lever_pulled)
	for n in order.size():
		var i: int = order[n]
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
		if want_puller and e.has_method(&"go_pull_lever"):
			want_puller = false
			e.go_pull_lever(lever)
		await get_tree().create_timer(spawn_delay).timeout
		if run_id != _run_id or not is_inside_tree():
			return  # re-armed (or room left) mid-spawn
	_all_spawned = true
	_check_done()

## Spawn indices, the lever puller's first: the goblin whose marker is
## nearest the lever spawns first, so the run to the lever starts at once.
func _spawn_order(points: Array) -> Array:
	var order: Array = range(enemy_scenes.size())
	if lever == null or lever.broken:
		return order
	var best := -1
	var best_d := INF
	for i in order:
		if not _is_puller_scene(enemy_scenes[i]):
			continue
		var d := (points[i % points.size()] as Marker2D).global_position.distance_to(lever.global_position)
		if d < best_d:
			best_d = d
			best = i
	if best > 0:
		order.erase(best)
		order.push_front(best)
	return order

## Drunk-goblin-type scenes can pull levers (their script has go_pull_lever).
func _is_puller_scene(scene: PackedScene) -> bool:
	var st := scene.get_state()
	for p in st.get_node_property_count(0):
		if st.get_node_property_name(0, p) == &"script":
			var script: Script = st.get_node_property_value(0, p)
			return script != null and script.get_script_method_list().any(
				func(m): return m.name == "go_pull_lever")
	return false

## The puller made it: the gates slam (unless the fight already ended).
func _on_lever_pulled() -> void:
	if _triggered and is_inside_tree() and not (_all_spawned and _alive <= 0):
		_set_gates(true)

func _on_enemy_died() -> void:
	_alive -= 1
	_check_done()

func _check_done() -> void:
	if _all_spawned and _alive <= 0:
		_set_gates(false)
		_set_reward_gate(false)
		GameState.mark_cleared(self)
		if lever:
			lever.set_breakable(true)
		finished.emit()

func _set_gates(closed: bool, now: bool = false) -> void:
	_set_closed(gate, closed, now)
	if exit_gate:
		_set_closed(exit_gate, closed, now)

func _set_reward_gate(closed: bool, now: bool = false) -> void:
	if reward_gate:
		_set_closed(reward_gate, closed, now)

func _set_closed(body: StaticBody2D, closed: bool, now: bool = false) -> void:
	body.visible = closed
	if now:
		body.get_node("CollisionShape2D").disabled = not closed
	else:
		body.get_node("CollisionShape2D").set_deferred("disabled", not closed)
