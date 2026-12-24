extends Area2D
## Winch (level 1 x10): stand close and press interact (E) to raise every
## portcullis with the same `open_id`, for good (GameState.opened_doors,
## saved), including the one on the other side in another room.
## Layer: none. Mask: player. Child: CollisionShape2D (the reach).

@export var open_id: String = ""

var _player: Node2D
var _prompt: Label
var _drum: Polygon2D

func _ready() -> void:
	body_entered.connect(func(b: Node2D) -> void:
		if b.is_in_group(&"player"):
			_player = b
			_refresh())
	body_exited.connect(func(b: Node2D) -> void:
		if b == _player:
			_player = null
			_refresh())
	var base := Polygon2D.new()
	base.polygon = PackedVector2Array([Vector2(-9, -5), Vector2(9, -5), Vector2(9, 5), Vector2(-9, 5)])
	base.color = Color(0.35, 0.32, 0.3)
	add_child(base)
	_drum = Polygon2D.new()
	_drum.polygon = PackedVector2Array([Vector2(-6, -3), Vector2(6, -3), Vector2(6, 3), Vector2(-6, 3)])
	add_child(_drum)
	_prompt = Label.new()
	_prompt.text = "E: Turn the winch"
	_prompt.add_theme_font_size_override("font_size", 9)
	_prompt.size = Vector2(120, 14)
	_prompt.position = Vector2(-60, -30)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_prompt)
	_refresh()

func _refresh() -> void:
	var open := GameState.opened_doors.has(open_id)
	_drum.color = Color(0.45, 0.4, 0.35) if open else Color(0.85, 0.7, 0.3)
	_prompt.visible = _player != null and not open

func _unhandled_input(event: InputEvent) -> void:
	if _player and not _player.dead and not GameState.opened_doors.has(open_id) and event.is_action_pressed(&"interact"):
		get_viewport().set_input_as_handled()
		Sfx.play(&"gate")
		GameState.open_door(open_id)
		preload("res://scripts/combat/damage_number.gd").spawn(global_position, "The portcullis rises", Color(0.95, 0.85, 0.5), true)
		_refresh()
