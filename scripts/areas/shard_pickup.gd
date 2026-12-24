extends Area2D
## An item lying in the world (any item: Health Shards, Stamina Draughts,
## weapons). Stand close and press interact (E) to take it into the
## Inventory. `item` is an id from the Items autoload; "shard" is the old
## name for "health_shard" (scenes made before the inventory).
## Taken for good: remembered in GameState.collected_pickups, so it doesn't
## come back on rest, death or re-entering the room.
## Enemy loot (`drop` set, spawned by room.gd) isn't remembered there: it lies
## in GameState.dropped_items until taken, and vanishes on rest or death.

@export var item: String = "health_shard"
@export var amount: int = 1
var drop: Dictionary = {}  ## its GameState.dropped_items entry; empty for a placed pickup

@onready var prompt: Label = $Prompt
@onready var sprite: Polygon2D = $Sprite
var _player: Node2D
var _t: float = 0.0
var _def: Resource

func _ready() -> void:
	if not drop.is_empty():
		GameState.world_reset.connect(queue_free)
	elif GameState.collected_pickups.has(GameState.encounter_id(self)):
		queue_free()
		return
	if item == "shard":
		item = "health_shard"
	_def = Items.get_def(StringName(item))
	assert(_def != null, "unknown pickup item %s" % item)
	prompt.visible = false
	sprite.color = _def.icon_color
	sprite.polygon = _def.icon_points
	prompt.text = "E: Take %s" % _def.display_name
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
	if drop.is_empty():
		GameState.collected_pickups[GameState.encounter_id(self)] = true
	else:
		GameState.dropped_items.erase(drop)
	Inventory.add(StringName(item), amount)
	Sfx.play(&"pickup")
	var text: String = _def.display_name if amount == 1 else "%s x%d" % [_def.display_name, amount]
	preload("res://scripts/combat/damage_number.gd").spawn(
		global_position, text, sprite.color, true)
	queue_free()
