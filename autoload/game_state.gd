extends Node
## Global game state: currency, checkpoint, lost-currency marker.
## See design doc §8 (checkpoints, death penalty).

signal currency_changed(amount: int)
## Death respawn or checkpoint rest: the world comes back (cleared ambushes re-arm).
signal world_reset

const FRAGMENTS := preload("res://data/fragments.gd")  ## where each one is (generated)

var currency: int = 0:
	set(v):
		currency = max(v, 0)
		currency_changed.emit(currency)

var last_checkpoint_id: StringName = &""
var has_checkpoint: bool = false
var checkpoint_pos: Vector2 = Vector2.ZERO
var checkpoint_scene: String = ""  ## scene file the checkpoint lives in

## Fragments rested at, by StringName id: the travel menu's destinations.
## Survives death and rest; saved. May hold ids that aren't in FRAGMENTS (the
## test rooms' own); those are never offered.
var discovered_fragments: Dictionary = {}

## Set when a save with a checkpoint was loaded at launch: the first room
## sends the player to that checkpoint instead of the main scene's spawn.
var launch_spawn_pending: bool = false

## Where the game began; the respawn point until a checkpoint is rested at.
var has_start: bool = false
var start_pos: Vector2 = Vector2.ZERO
var start_scene: String = ""

## Room transitions: where the player appears in the next scene.
var pending_spawn: Vector2 = Vector2.ZERO
var has_pending_spawn: bool = false
var pending_hp: float = 0.0   ## carried through a door so rooms don't heal you
var has_pending_hp: bool = false
var pending_stamina: float = 0.0  ## carried too (playtest 1, R14): doors don't refill it
var has_pending_stamina: bool = false

## Death penalty: one reclaim chance. A new death replaces (permanently
## loses) any unreclaimed drop, even if the new drop is 0.
var lost_currency: int = 0
var lost_pos: Vector2 = Vector2.ZERO
var lost_scene: String = ""
var has_lost_currency: bool:
	get: return lost_currency > 0

## Encounters (ambushes) cleared since the last death or rest, so leaving a
## room and coming back doesn't re-arm them. Keyed by `encounter_id()`.
## Session-only: rest wipes it, so the save never needs it.
var cleared_encounters: Dictionary = {}

## Placed enemies killed since the last death or rest, keyed by
## `encounter_id()`, so leaving a room and coming back keeps them dead.
var killed_enemies: Dictionary = {}

## Placed enemies still alive when the player last left their room, keyed
## by `encounter_id()`: {pos: Vector2, hp: float, aware: bool}. They come
## back where they were instead of at spawn. Death or rest wipes it, so the
## world resets to spawn positions; session-only, never saved.
var enemy_states: Dictionary = {}

## Ambush levers the player broke (playtest 1, R8-R12), keyed by
## `encounter_id()` of the lever. Survives death and rest; saved. A broken
## lever's ambush still spawns its goblins, but its gates stay open.
var broken_levers: Dictionary = {}

## Barred / locked doors and portcullises opened for good (level 1 x10),
## keyed by the lock id the level gives them (shared by both sides of a
## door, and by a winch and its portcullises). Survives death and rest; saved.
signal door_opened(id: String)
var opened_doors: Dictionary = {}

func open_door(id: String) -> void:
	if opened_doors.has(id):
		return
	opened_doors[id] = true
	SaveSystem.save_game()
	door_opened.emit(id)

## Launching from a save into another room: the room puts the player at
## the Fragment with this id (its saved position may be from an older layout).
var pending_checkpoint: StringName = &""

func encounter_id(node: Node) -> String:
	var root := node.owner if node.owner else node
	return "%s::%s" % [root.scene_file_path, root.get_path_to(node)]

func mark_cleared(node: Node) -> void:
	cleared_encounters[encounter_id(node)] = true

func is_cleared(node: Node) -> bool:
	return cleared_encounters.has(encounter_id(node))

## Pickups taken (any item), keyed by `encounter_id()`.
## Unlike cleared_encounters, this survives death and rest.
var collected_pickups: Dictionary = {}

## Bosses beaten (StringName ids, e.g. &"fallen_orc_king"). Survives death
## and rest; saved. Fog gates with a matching `boss_id` stay gone.
var defeated_bosses: Dictionary = {}

## Loot enemies dropped since the last death or rest and nobody has taken:
## {item: StringName, pos: Vector2, scene: String}. It waits when the player
## leaves the room (its enemy stays dead too). Session-only, never saved.
signal item_dropped(drop: Dictionary)
var dropped_items: Array[Dictionary] = []

## Leave `item` on the floor of the current room, which spawns the pickup.
func drop_item(item: StringName, pos: Vector2) -> void:
	var drop := {"item": item, "pos": pos, "scene": get_tree().current_scene.scene_file_path}
	dropped_items.append(drop)
	item_dropped.emit(drop)

## Call on death respawn and on rest.
func reset_world() -> void:
	dropped_items.clear()
	cleared_encounters.clear()
	killed_enemies.clear()
	enemy_states.clear()
	Inventory.refill_charges()  # Health Shards (design doc §8)
	world_reset.emit()

## Reset save (T menu, Game tab): back to a fresh game. Tasks are not
## touched; the start point is kept (it's where the game begins).
func reset_progress() -> void:
	currency = 0
	last_checkpoint_id = &""
	has_checkpoint = false
	checkpoint_pos = Vector2.ZERO
	checkpoint_scene = ""
	discovered_fragments.clear()
	launch_spawn_pending = false
	has_pending_spawn = false
	has_pending_hp = false
	has_pending_stamina = false
	dropped_items.clear()
	lost_currency = 0
	lost_pos = Vector2.ZERO
	lost_scene = ""
	cleared_encounters.clear()
	killed_enemies.clear()
	enemy_states.clear()
	collected_pickups.clear()
	defeated_bosses.clear()
	broken_levers.clear()
	opened_doors.clear()
	pending_checkpoint = &""
	Inventory.reset()
	Stats.reset()
	Story.reset()

## Leave the current room for `scene`, appearing at `spawn`. Carries the
## player's HP and stamina (buffs live in Stats), and remembers where the room's living enemies
## are (doors and fog gates use this).
func travel(player: Node, scene: String, spawn: Vector2) -> void:
	pending_spawn = spawn
	has_pending_spawn = true
	var hp := player.get_node_or_null("Health")
	if hp:
		pending_hp = hp.hp
		has_pending_hp = true
	if "stamina" in player:
		pending_stamina = player.stamina
		has_pending_stamina = true
	player.get_tree().call_group(&"enemies", &"remember_state")
	player.get_tree().change_scene_to_file.call_deferred(scene)

func set_checkpoint(id: StringName, pos: Vector2, scene: String = "") -> void:
	last_checkpoint_id = id
	checkpoint_pos = pos
	checkpoint_scene = scene
	has_checkpoint = true
	if id != &"":
		discovered_fragments[id] = true

## Discovered Fragments that exist in the level, in menu order.
func travel_destinations() -> Array:
	return FRAGMENTS.ALL.keys().filter(func(id): return discovered_fragments.has(id))

## Fast travel: the same as resting at Fragment `id`, then standing there.
## Unlike `travel`, nothing carries over: the new room's player starts with
## full HP and stamina. The lost-currency drop stays where it is. False,
## changing nothing, if that Fragment isn't discovered or doesn't exist.
func travel_to_fragment(id: StringName) -> bool:
	if id not in travel_destinations():
		return false
	var f: Dictionary = FRAGMENTS.ALL[id]
	set_checkpoint(id, f.spawn, f.scene)
	pending_spawn = f.spawn
	has_pending_spawn = true
	pending_checkpoint = id
	has_pending_hp = false
	has_pending_stamina = false
	Stats.clear_item_buffs()
	reset_world()
	Story.on_rest()  # NPCs move only while you rest (never in view)
	SaveSystem.save_game()
	get_tree().change_scene_to_file(f.scene)
	return true

func drop_currency(pos: Vector2, scene: String = "") -> void:
	lost_currency = currency
	lost_pos = pos
	lost_scene = scene
	currency = 0
	SaveSystem.save_game()  # quitting after a death can't bring the souls back

func reclaim_currency() -> void:
	currency += lost_currency
	lost_currency = 0
	SaveSystem.save_game()
