extends Node
## Single-slot save, written on checkpoint rest (design doc §11).
## Stub: persists currency, checkpoint, tasks. Extend with stats/world state.

const SAVE_PATH := "user://save.json"

func save_game() -> void:
	var data := {
		"currency": GameState.currency,
		"checkpoint": String(GameState.last_checkpoint_id),
		"checkpoint_pos": [GameState.checkpoint_pos.x, GameState.checkpoint_pos.y],
		"has_checkpoint": GameState.has_checkpoint,
		"checkpoint_scene": GameState.checkpoint_scene,
		"tasks": Tasks.tasks,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))

func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var data = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if typeof(data) != TYPE_DICTIONARY:
		return false
	GameState.currency = int(data.get("currency", 0))
	GameState.last_checkpoint_id = StringName(data.get("checkpoint", ""))
	var cp: Array = data.get("checkpoint_pos", [0, 0])
	GameState.checkpoint_pos = Vector2(cp[0], cp[1])
	GameState.has_checkpoint = data.get("has_checkpoint", false)
	GameState.checkpoint_scene = data.get("checkpoint_scene", "")
	Tasks.tasks.assign(data.get("tasks", []))
	return true
