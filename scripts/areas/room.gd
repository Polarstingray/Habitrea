extends Node2D
## Area controller: death -> death screen -> respawn at last checkpoint,
## and the lost-currency marker (design doc §8).

const MARKER_SCENE := preload("res://scenes/areas/lost_currency_marker.tscn")

@onready var player: Player = $Player
@onready var death_screen = $DeathScreen
var _marker: Node
var _start_pos: Vector2

func _ready() -> void:
	_start_pos = player.global_position
	player.health.died.connect(_on_player_died)
	if GameState.has_lost_currency:
		_spawn_marker()

func _on_player_died() -> void:
	GameState.drop_currency(player.global_position)  # replaces any old drop
	_spawn_marker.call_deferred()
	await death_screen.play()
	player.respawn(GameState.checkpoint_pos if GameState.has_checkpoint else _start_pos)
	get_tree().call_group(&"enemies", &"reset")
	await death_screen.clear()

func _spawn_marker() -> void:
	if is_instance_valid(_marker):
		_marker.queue_free()
	_marker = null
	if GameState.has_lost_currency:
		_marker = MARKER_SCENE.instantiate()
		_marker.position = GameState.lost_pos
		add_child(_marker)
