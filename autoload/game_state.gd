extends Node
## Global game state: currency, checkpoint, lost-currency marker.
## See design doc §8 (checkpoints, death penalty).

signal currency_changed(amount: int)

var currency: int = 0:
	set(v):
		currency = max(v, 0)
		currency_changed.emit(currency)

var last_checkpoint_id: StringName = &""
var has_checkpoint: bool = false
var checkpoint_pos: Vector2 = Vector2.ZERO
var checkpoint_scene: String = ""  ## scene file the checkpoint lives in

## Where the game began; the respawn point until a checkpoint is rested at.
var has_start: bool = false
var start_pos: Vector2 = Vector2.ZERO
var start_scene: String = ""

## Room transitions: where the player appears in the next scene.
var pending_spawn: Vector2 = Vector2.ZERO
var has_pending_spawn: bool = false
var pending_hp: float = 0.0   ## carried through a door so rooms don't heal you
var has_pending_hp: bool = false

## Death penalty: one reclaim chance. A new death replaces (permanently
## loses) any unreclaimed drop, even if the new drop is 0.
var lost_currency: int = 0
var lost_pos: Vector2 = Vector2.ZERO
var lost_scene: String = ""
var has_lost_currency: bool:
	get: return lost_currency > 0

func set_checkpoint(id: StringName, pos: Vector2, scene: String = "") -> void:
	last_checkpoint_id = id
	checkpoint_pos = pos
	checkpoint_scene = scene
	has_checkpoint = true

func drop_currency(pos: Vector2, scene: String = "") -> void:
	lost_currency = currency
	lost_pos = pos
	lost_scene = scene
	currency = 0

func reclaim_currency() -> void:
	currency += lost_currency
	lost_currency = 0
