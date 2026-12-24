extends Area2D
## Doorway to another room. Walk into it to load `target_scene`, appearing at
## `target_spawn`. Layer: none. Mask: player. An empty `target_scene` is a
## placeholder: drawn, but does nothing (keep a wall behind it).
## HP and stamina carry over (`GameState.travel`).
##
## Locks (level 1 x10): with a `lock_id` the door does nothing until that id
## is in `GameState.opened_doors` (saved; both sides of a door share the id).
##  - BARRED_INSIDE: this side has the bar. Stand in it and press E to unbar.
##  - BARRED_OUTSIDE: barred from the other side; only says so.
##  - KEY: press E with `key_item` in the Inventory to unlock (the key is kept).
## A locked door has a wall behind it like any door, so it simply goes nowhere.

enum Lock { NONE, BARRED_INSIDE, BARRED_OUTSIDE, KEY }

@export_file("*.tscn") var target_scene: String
@export var target_spawn: Vector2
@export var label_text: String = ""  ## door name; only shown in dev mode (F3)
@export var lock: Lock = Lock.NONE
@export var lock_id: String = ""
@export var key_item: StringName = &""

var _used: bool = false
var _player: Node2D
var _prompt: Label
var _slab: Polygon2D

var locked: bool:
	get: return lock != Lock.NONE and not GameState.opened_doors.has(lock_id)

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_build_indicator()
	if lock != Lock.NONE:
		_build_prompt()
		GameState.door_opened.connect(_on_door_opened)
	_refresh()

func _size() -> Vector2:
	for c in get_children():
		if c is CollisionShape2D and c.shape is RectangleShape2D:
			return c.shape.size
	return Vector2(48, 16)

## Placeholder doorway marker: a bright slab over the opening plus a label.
func _build_indicator() -> void:
	var size := _size()
	_slab = Polygon2D.new()
	_slab.polygon = PackedVector2Array([
		Vector2(-size.x / 2, -size.y / 2), Vector2(size.x / 2, -size.y / 2),
		Vector2(size.x / 2, size.y / 2), Vector2(-size.x / 2, size.y / 2)])
	_slab.z_index = -1
	add_child(_slab)
	if label_text != "":
		var label := Label.new()
		label.text = label_text
		label.add_theme_font_size_override("font_size", 8)
		label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.5))
		label.size = Vector2(120, 12)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		# Sit on the room side of the doorway, away from the wall.
		label.position = Vector2(-60, -size.y / 2 - 14 if position.y > 0 else size.y / 2 + 2)
		DevMode.register(label)
		add_child(label)

func _build_prompt() -> void:
	_prompt = Label.new()
	_prompt.add_theme_font_size_override("font_size", 9)
	_prompt.size = Vector2(140, 14)
	_prompt.position = Vector2(-70, -30)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.z_index = 5
	_prompt.visible = false
	add_child(_prompt)

func _refresh() -> void:
	if not locked:
		_slab.color = Color(0.95, 0.8, 0.3, 0.55)
	elif lock == Lock.KEY:
		_slab.color = Color(0.75, 0.2, 0.15, 0.8)
	else:
		_slab.color = Color(0.35, 0.28, 0.2, 0.9)  # bar across the door
	if _prompt == null:
		return
	_prompt.visible = _player != null and locked
	match lock:
		Lock.BARRED_INSIDE:
			_prompt.text = "E: Lift the bar"
		Lock.BARRED_OUTSIDE:
			_prompt.text = "Barred from the other side"
		Lock.KEY:
			var has_key := Inventory.count(key_item) > 0
			var d = Items.get_def(key_item)
			var key_name: String = d.display_name if d else String(key_item)
			_prompt.text = "E: Use %s" % key_name if has_key else "Locked"

func _on_body_entered(body: Node2D) -> void:
	if not body.is_in_group(&"player"):
		return
	_player = body
	if locked:
		_refresh()
		return
	_go(body)

func _on_body_exited(body: Node2D) -> void:
	if body == _player:
		_player = null
		if _prompt:
			_prompt.visible = false

func _go(body: Node2D) -> void:
	if _used or target_scene == "" or body.dead:
		return
	_used = true
	Sfx.play(&"door")
	GameState.travel(body, target_scene, target_spawn)

func _unhandled_input(event: InputEvent) -> void:
	if _player == null or _player.dead or not locked or not event.is_action_pressed(&"interact"):
		return
	if lock == Lock.BARRED_INSIDE or (lock == Lock.KEY and Inventory.count(key_item) > 0):
		get_viewport().set_input_as_handled()
		var text := "Unbarred" if lock == Lock.BARRED_INSIDE else "Unlocked"
		preload("res://scripts/combat/damage_number.gd").spawn(global_position, text, Color(0.95, 0.85, 0.5), true)
		Sfx.play(&"unlock")
		GameState.open_door(lock_id)

func _on_door_opened(id: String) -> void:
	if id != lock_id:
		return
	_refresh()
	if _player and not _player.dead:
		_go(_player)  # standing in it: straight through
