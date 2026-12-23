extends Node
## Runs a boss fight (design doc §7, The Fallen Orc King). Crossing
## `intro_line` starts the intro: the player freezes, the camera pans to
## `intro_focus`, the boss name shows, the camera comes back and the boss bar
## appears. Phase 1: the king sends `add_count` orcs from the `add_spawns`
## markers, at most `max_adds_alive` at a time (2 and 2: both at once, one
## per pen). When the last one dies he rise()s (phases 2 and 3 live in the
## king's script). While the player is inside `arena_rect`, lock-on reaches
## `arena_lock_range` (the whole arena) instead of its usual 220/300 px. His death: the boss
## is marked defeated (saved), the seal fog dissipates, fog pools clear.
## Already defeated on load: the king is removed and nothing starts.
## Optional `exit_door` (door.gd): hidden and inert until the boss is beaten.
## Dying needs nothing here: the room reloads the checkpoint's scene, so the
## arena starts fresh next time.

signal started
signal defeated

@export var boss_id: StringName = &"fallen_orc_king"
@export var boss_name: String = "The Fallen Orc King"
@export var king: CharacterBody2D
@export var seal: Node                  ## fog_gate.gd with passable = false
@export var exit_door: Area2D           ## optional door.gd, only there once he's beaten
@export var intro_line: Area2D
@export var intro_focus: Node2D         ## where the camera pans (the throne)
@export var add_scene: PackedScene
@export var add_spawns: Node            ## Marker2D children, used in turn
@export var add_count: int = 2
@export var max_adds_alive: int = 2
@export var add_delay: float = 0.8      ## after a send that fills the cap / after a death
@export var add_stagger: float = 0.25   ## between sends of the same wave
@export var arena_rect: Rect2 = Rect2(-240, -392, 480, 384)  ## room coordinates
@export var arena_lock_range: float = 650.0  ## >= the arena's diagonal
@export var victory_text: String = "KING FELLED"

const UI := preload("res://scripts/ui/boss_ui.gd")

var ui: CanvasLayer
var phase: int = 0            ## 0 = not started
var _adds_sent: int = 0
var _adds_dead: int = 0
var _alive: int = 0
var _sending: bool = false

func _ready() -> void:
	_show_exit(GameState.defeated_bosses.has(boss_id))
	if GameState.defeated_bosses.has(boss_id):
		if is_instance_valid(king):
			king.queue_free()
		set_physics_process(false)
		return
	ui = UI.new()
	add_child(ui)
	intro_line.body_entered.connect(_on_intro_line)
	king.health.died.connect(_on_king_died)
	king.phase_changed.connect(func(p: int): phase = p)

## Arena-wide lock-on while the player stands in the arena.
func _physics_process(_delta: float) -> void:
	var player := get_tree().get_first_node_in_group(&"player") as Node2D
	if player == null or player.get("lock_on") == null:
		return
	var room := get_parent() as Node2D
	var inside := arena_rect.has_point(room.to_local(player.global_position))
	player.lock_on.range_override = arena_lock_range if inside else 0.0

func _on_intro_line(body: Node2D) -> void:
	if phase != 0 or not body.is_in_group(&"player") or body.dead:
		return
	phase = 1
	_intro.call_deferred(body)

func _intro(player: Node2D) -> void:
	started.emit()
	player.set_physics_process(false)
	player.velocity = Vector2.ZERO
	var pcam: Camera2D = player.get_node("Camera2D")
	var cam := Camera2D.new()
	cam.zoom = pcam.zoom
	get_parent().add_child(cam)
	cam.global_position = pcam.get_screen_center_position()
	cam.make_current()
	var tw := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(cam, "global_position", intro_focus.global_position + Vector2(0, 24), 1.0)  # just in front of the throne (the arena is south of it)
	await tw.finished
	king.gesture()
	await ui.banner(boss_name, Color(0.95, 0.85, 0.6), 1.0)
	tw = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(cam, "global_position", pcam.get_screen_center_position(), 0.7)
	await tw.finished
	pcam.make_current()
	cam.queue_free()
	if not player.dead:
		player.set_physics_process(true)
	ui.show_bar(boss_name, king.health)
	_send_adds()

func _show_exit(on: bool) -> void:
	if exit_door == null:
		return
	exit_door.visible = on
	exit_door.set_deferred("monitoring", on)

func _send_adds() -> void:
	if _sending:
		return
	_sending = true
	var points := add_spawns.get_children().filter(func(n): return n is Marker2D)
	while _adds_sent < add_count and _alive < max_adds_alive and is_inside_tree():
		king.gesture()
		var e: Node2D = add_scene.instantiate()
		e.position = (points[_adds_sent % points.size()] as Marker2D).global_position
		e.knows_player = true
		e.sight_range = 4000.0
		get_parent().add_child(e, true)
		e.health.died.connect(_on_add_died)
		_adds_sent += 1
		_alive += 1
		var more := _adds_sent < add_count and _alive < max_adds_alive
		await get_tree().create_timer(add_stagger if more else add_delay).timeout
	_sending = false

func _on_add_died() -> void:
	_alive -= 1
	_adds_dead += 1
	if _adds_dead >= add_count:
		await get_tree().create_timer(add_delay).timeout
		king.rise()
	else:
		await get_tree().create_timer(add_delay).timeout
		_send_adds()

func _on_king_died() -> void:
	phase = 4
	GameState.defeated_bosses[boss_id] = true
	SaveSystem.save_game()
	ui.hide_bar()
	for pool in get_tree().get_nodes_in_group(&"abyssal_fog"):
		pool.queue_free()
	var vision := get_tree().get_first_node_in_group(&"abyssal_vision")
	if vision:
		vision.clear()
	if is_instance_valid(seal):
		seal.dissipate(1.5)
	_show_exit(true)
	defeated.emit()
	ui.banner(victory_text, Color(1.0, 0.85, 0.35), 2.5)
