extends Node
## Single-slot save, written on checkpoint rest (design doc §11).
## Persists currency, checkpoint, discovered Fragments, inventory (items, equipment, hotbar), stats, pickups, bosses, levers, NPC spots and heard dialogue, the
## lost-currency drop and tasks. Also written on every task change, on death,
## on reclaiming the drop and on quit. Loaded in full at startup (`_ready`),
## before the first room: the player then starts at their checkpoint.

const DEFAULT_SAVE_PATH := "user://save.json"
## HABITREA_SAVE (env) overrides the save file: headless tests use it so they
## never touch the real save.
var SAVE_PATH: String = OS.get_environment("HABITREA_SAVE") if OS.has_environment("HABITREA_SAVE") else DEFAULT_SAVE_PATH

func save_game() -> void:
	var data := {
		"currency": GameState.currency,
		"checkpoint": String(GameState.last_checkpoint_id),
		"checkpoint_pos": [GameState.checkpoint_pos.x, GameState.checkpoint_pos.y],
		"has_checkpoint": GameState.has_checkpoint,
		"checkpoint_scene": GameState.checkpoint_scene,
		"discovered_fragments": GameState.discovered_fragments.keys().map(func(k): return String(k)),
		"inventory": Inventory.to_save(),
		"stats": Stats.to_save(),
		"collected_pickups": GameState.collected_pickups.keys(),
		"defeated_bosses": GameState.defeated_bosses.keys().map(func(k): return String(k)),
		"broken_levers": GameState.broken_levers.keys(),
		"opened_doors": GameState.opened_doors.keys(),
		"story": Story.to_save(),
		"lost_currency": GameState.lost_currency,
		"lost_pos": [GameState.lost_pos.x, GameState.lost_pos.y],
		"lost_scene": GameState.lost_scene,
		"tasks": Tasks.tasks,
		"task_last_check": Tasks.last_check_date,
		"task_filter": Tasks.filter,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))

## Autoloads are ready before the main scene: load now so the first room
## (and the task check that follows) sees the saved state.
func _ready() -> void:
	if load_game():
		GameState.launch_spawn_pending = GameState.has_checkpoint

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game()  # currency picked up since the last rest

## Wipe game progress (tasks are kept), save, and restart from the start room.
func reset_progress() -> void:
	GameState.reset_progress()
	save_game()
	get_tree().paused = false
	Engine.time_scale = 1.0
	var start: String = GameState.start_scene
	if start == "":
		start = ProjectSettings.get_setting("application/run/main_scene", "")
	GameState.has_pending_spawn = GameState.has_start
	GameState.pending_spawn = GameState.start_pos
	get_tree().change_scene_to_file.call_deferred(start)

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
	GameState.discovered_fragments.clear()
	for k in data.get("discovered_fragments", []):
		GameState.discovered_fragments[StringName(k)] = true
	# Saves from before travel have no list: the Fragment last rested at counts.
	if GameState.has_checkpoint and GameState.last_checkpoint_id != &"":
		GameState.discovered_fragments[GameState.last_checkpoint_id] = true
	Stats.load_save(data.get("stats"))  # before Inventory: equipment may add modifiers
	# Old saves had only shard / draught counts; load_save migrates them.
	Inventory.load_save(data.get("inventory"), int(data.get("shards", 0)), int(data.get("stamina_draughts", 0)))
	GameState.collected_pickups.clear()
	for k in data.get("collected_pickups", []):
		GameState.collected_pickups[k] = true
	GameState.defeated_bosses.clear()
	for k in data.get("defeated_bosses", []):
		GameState.defeated_bosses[StringName(k)] = true
	GameState.broken_levers.clear()
	for k in data.get("broken_levers", []):
		GameState.broken_levers[k] = true
	GameState.opened_doors.clear()
	for k in data.get("opened_doors", []):
		GameState.opened_doors[k] = true
	Story.load_save(data.get("story"))  # old saves: none, everyone at their start spot
	GameState.lost_currency = int(data.get("lost_currency", 0))
	var lp: Array = data.get("lost_pos", [0, 0])
	GameState.lost_pos = Vector2(lp[0], lp[1])
	GameState.lost_scene = str(data.get("lost_scene", ""))
	_load_tasks(data)
	return true

func _load_tasks(data: Dictionary) -> void:
	Tasks.load_from(data.get("tasks", []), str(data.get("task_last_check", "")), data.get("task_filter", null))

func _read():
	if not FileAccess.file_exists(SAVE_PATH):
		return null
	var data = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	return data if typeof(data) == TYPE_DICTIONARY else null
