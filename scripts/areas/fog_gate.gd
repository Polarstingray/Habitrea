extends StaticBody2D
## Boss fog gate (design doc §7): a wall of pale mist across a doorway. Solid
## until the player stands close and presses interact (E); they then walk
## through it and `target_scene` loads (HP and stamina carried, like a door).
## Once `boss_id` is in `GameState.defeated_bosses` the fog is gone for good
## and the gate becomes a plain walk-in doorway to the (empty) arena, with a
## solid wall just behind it so the gap never opens onto the void.
## An empty `target_scene` is a placeholder: the fog stays solid and says so.
## `passable = false` makes it a seal (e.g. behind you in a boss arena): no
## prompt, just a wall, until something calls `dissipate()`.
## Layer: world (blocks like a wall). The child "Reach" Area2D (mask: player)
## is where the prompt shows.

@export_file("*.tscn") var target_scene: String
@export var target_spawn: Vector2
@export var boss_id: StringName = &""
@export var label_text: String = ""      ## shown in dev mode (F3), like doors
@export var walk_through_time: float = 0.6
@export var walk_dir: Vector2 = Vector2.DOWN  ## which way the player crosses
@export var passable: bool = true  ## false: a seal, no prompt

@onready var shape: CollisionShape2D = $CollisionShape2D
@onready var reach: Area2D = $Reach
@onready var prompt: Label = $Prompt

var _size := Vector2(64, 16)
var _player: Node2D
var _used: bool = false
var _t: float = 0.0
var _open: bool = false  ## boss beaten: a doorway, no mist

func _ready() -> void:
	if shape.shape is RectangleShape2D:
		_size = shape.shape.size
	if boss_id != &"" and GameState.defeated_bosses.has(boss_id):
		if passable and target_scene != "":
			_become_doorway()
		else:
			queue_free()  # a seal: just gone
		return
	prompt.visible = false
	reach.body_entered.connect(_on_body_entered)
	reach.body_exited.connect(_on_body_exited)
	if label_text != "":
		var label := Label.new()
		label.text = label_text
		label.add_theme_font_size_override("font_size", 8)
		label.add_theme_color_override("font_color", Color(0.85, 0.85, 1.0))
		label.size = Vector2(120, 12)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.position = Vector2(-60, -walk_dir.y * (_size.y / 2 + 14) - 6)
		label.visible = DevMode.enabled
		DevMode.toggled.connect(func(on: bool): label.visible = on)
		add_child(label)

## Boss beaten: no mist and no blocking. Walking into the gap loads the
## arena like a door; a wall behind the gap (outside the room) stops the
## player from ever leaving the floor through it.
func _become_doorway() -> void:
	_open = true
	shape.disabled = true
	prompt.visible = false
	reach.monitoring = false
	set_process(false)
	var back := StaticBody2D.new()
	back.name = "BackWall"
	back.collision_layer = 1
	back.collision_mask = 0
	var bs := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(_size.x + 32.0, 16.0)
	bs.shape = rect
	bs.position = walk_dir * (_size.y / 2.0 + 8.0)
	back.add_child(bs)
	add_child(back)
	var trigger := Area2D.new()
	trigger.name = "Doorway"
	trigger.collision_layer = 0
	trigger.collision_mask = 2
	var ts := CollisionShape2D.new()
	var trect := RectangleShape2D.new()
	trect.size = _size
	ts.shape = trect
	trigger.add_child(ts)
	add_child(trigger)
	trigger.body_entered.connect(_on_doorway_entered)
	queue_redraw()

func _on_doorway_entered(body: Node2D) -> void:
	if _used or not body.is_in_group(&"player") or body.dead:
		return
	_used = true
	GameState.travel(body, target_scene, target_spawn)

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

## Placeholder fog: a translucent slab with drifting wisps, wider than the
## doorway so it spills onto the walls a little. Open: a door-style slab.
func _draw() -> void:
	var h := _size / 2.0
	if _open:
		draw_rect(Rect2(-h, _size), Color(0.95, 0.8, 0.3, 0.55))
		return
	draw_rect(Rect2(-h - Vector2(2, 2), _size + Vector2(4, 4)), Color(0.85, 0.87, 0.95, 0.35))
	draw_rect(Rect2(-h, _size), Color(0.9, 0.92, 1.0, 0.45))
	for i in 7:
		var phase := _t * (0.6 + i * 0.13) + i * 1.7
		var x := -h.x + fposmod(i * 11.0 + _t * (8.0 + i * 2.0), _size.x)
		var y := sin(phase) * h.y * 0.6
		draw_circle(Vector2(x, y), 4.0 + 2.0 * sin(phase * 1.3), Color(1, 1, 1, 0.22))

## Boss beaten: the mist thins out and the way opens.
func dissipate(time: float = 1.0) -> void:
	shape.set_deferred("disabled", true)
	prompt.visible = false
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, time)
	tw.tween_callback(queue_free)

func _on_body_entered(body: Node2D) -> void:
	if passable and body.is_in_group(&"player"):
		_player = body
		prompt.text = "E: Enter the fog" if target_scene != "" else "The fog holds (no arena yet)"
		prompt.visible = true

func _on_body_exited(body: Node2D) -> void:
	if body == _player:
		_player = null
		prompt.visible = false

func _unhandled_input(event: InputEvent) -> void:
	if not (_player and event.is_action_pressed(&"interact")):
		return
	if _used or target_scene == "" or _player.dead:
		return
	if _player.rolling or _player.attacking or _player.healing:
		return
	get_viewport().set_input_as_handled()
	_enter()

## The player walks through the mist (no control), then the arena loads.
func _enter() -> void:
	_used = true
	prompt.visible = false
	var p := _player
	p.set_physics_process(false)
	p.velocity = Vector2.ZERO
	shape.set_deferred("disabled", true)
	var from := Vector2(global_position.x, p.global_position.y)
	var to := global_position + walk_dir * (_size.y / 2 + 12)
	p.global_position = from
	var tw := create_tween()
	tw.tween_property(p, "global_position", to, walk_through_time)
	tw.parallel().tween_property(p, "modulate:a", 0.0, walk_through_time)
	await tw.finished
	GameState.travel(p, target_scene, target_spawn)
