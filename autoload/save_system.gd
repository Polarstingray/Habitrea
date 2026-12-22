extends Node
## Single-slot save, written on checkpoint rest (design doc §11).
## Stub: persists currency, checkpoint, tasks. Also written on every task change. Extend with stats/world state.

const SAVE_PATH := "user://save.json"

func save_game() -> void:
	var data := {
		"currency": GameState.currency,
		"checkpoint": String(GameState.last_checkpoint_id),
		"checkpoint_pos": [GameState.checkpoint_pos.x, GameState.checkpoint_pos.y],
		"has_checkpoint": GameState.has_checkpoint,
		"checkpoint_scene": GameState.checkpoint_scene,
		"shards": GameState.shards,
		"collected_pickups": GameState.collected_pickups.keys(),
		"defeated_bosses": GameState.defeated_bosses.keys().map(func(k): return String(k)),
		"broken_levers": GameState.broken_levers.keys(),
		"tasks": Tasks.tasks,
		"task_last_check": Tasks.last_check_date,
		"task_filter": Tasks.filter,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))

func load_game() -> bool:
	var data = _read()
	if data == null:
		return false
	GameState.currency = int(data.get("currency", 0))
	GameState.last_checkpoint_id = StringName(data.get("checkpoint", ""))
	var cp: Array = data.get("checkpoint_pos", [0, 0])
	GameState.checkpoint_pos = Vector2(cp[0], cp[1])
	GameState.has_checkpoint = data.get("has_checkpoint", false)
	GameState.checkpoint_scene = data.get("checkpoint_scene", "")
	GameState.shards = int(data.get("shards", 0))
	GameState.collected_pickups.clear()
	for k in data.get("collected_pickups", []):
		GameState.collected_pickups[k] = true
	GameState.defeated_bosses.clear()
	for k in data.get("defeated_bosses", []):
		GameState.defeated_bosses[StringName(k)] = true
	GameState.broken_levers.clear()
	for k in data.get("broken_levers", []):
		GameState.broken_levers[k] = true
	GameState.refill_shards()  # a load is a rest
	_load_tasks(data)
	return true

## Load only the task list (used at startup until full loading exists).
func load_tasks() -> bool:
	var data = _read()
	if data == null:
		return false
	_load_tasks(data)
	return true

func _load_tasks(data: Dictionary) -> void:
	Tasks.load_from(data.get("tasks", []), str(data.get("task_last_check", "")), data.get("task_filter", null))

func _read():
	if not FileAccess.file_exists(SAVE_PATH):
		return null
	var data = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	return data if typeof(data) == TYPE_DICTIONARY else null
