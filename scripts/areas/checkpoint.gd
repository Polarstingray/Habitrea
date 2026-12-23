extends Area2D
## "Fragment of Light" (design doc §8). Rest: full heal, enemies respawn,
## game saves, respawn point set, then the Fragment menu opens (level up).
## Stand close and press interact (E).

signal rested

@export var id: StringName = &"fragment_1"
@onready var prompt: Label = $Prompt
var _player: Node2D

func _ready() -> void:
	prompt.visible = false
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group(&"player"):
		_player = body
		prompt.text = "E: Rest"
		prompt.visible = true

func _on_body_exited(body: Node2D) -> void:
	if body == _player:
		_player = null
		prompt.visible = false

func _unhandled_input(event: InputEvent) -> void:
	if _player and not _player.dead and event.is_action_pressed(&"interact"):
		get_viewport().set_input_as_handled()
		rest()

func rest() -> void:
	_player.rest()
	GameState.set_checkpoint(id, global_position + Vector2(0, 28), get_tree().current_scene.scene_file_path)
	get_tree().call_group(&"enemies", &"reset")
	GameState.reset_world()
	SaveSystem.save_game()
	prompt.text = "Rested"
	rested.emit()
	FragmentMenu.open(self)
