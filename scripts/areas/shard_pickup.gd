extends Area2D
## An item lying in the world. Stand close and press interact (E) to take it.
## `item`: "shard" = a Health Shard (design doc §8): one more heal per
## checkpoint reset. "stamina_draught" = one Stamina Draught (playtest 2).
## Taken for good: remembered in GameState.collected_pickups, so it doesn't
## come back on rest, death or re-entering the room.

@export_enum("shard", "stamina_draught") var item: String = "shard"

@onready var prompt: Label = $Prompt
@onready var sprite: Polygon2D = $Sprite
var _player: Node2D
var _t: float = 0.0

func _ready() -> void:
	if GameState.collected_pickups.has(GameState.encounter_id(self)):
		queue_free()
		return
	prompt.visible = false
	if item == "stamina_draught":
		sprite.color = Color(0.55, 1.0, 0.75)
		sprite.polygon = PackedVector2Array([Vector2(-2, -9), Vector2(2, -9), Vector2(2, -4), Vector2(6, 2), Vector2(4, 8), Vector2(-4, 8), Vector2(-6, 2), Vector2(-2, -4)])
		prompt.text = "E: Take draught"
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _process(delta: float) -> void:
	# Gentle bob so it reads as an item, not floor decoration.
	_t += delta
	sprite.position.y = sin(_t * 3.0) * 2.0

func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group(&"player"):
		_player = body
		prompt.visible = true

func _on_body_exited(body: Node2D) -> void:
	if body == _player:
		_player = null
		prompt.visible = false

func _unhandled_input(event: InputEvent) -> void:
	if _player and not _player.dead and event.is_action_pressed(&"interact"):
		get_viewport().set_input_as_handled()
		pick_up()

func pick_up() -> void:
	GameState.collected_pickups[GameState.encounter_id(self)] = true
	var text := "Health Shard"
	if item == "stamina_draught":
		GameState.add_draught()
		text = "Stamina Draught"
	else:
		GameState.add_shard()
	preload("res://scripts/combat/damage_number.gd").spawn(
		global_position, text, sprite.color, true)
	queue_free()
