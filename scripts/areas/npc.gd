extends Node2D
## An NPC at one of its spots (playtest 4 design session). The level builder
## places a node for every spot an NPC can stand at; only the one matching
## `Story.spot_of(npc_id)` shows, and that only changes on rest. Stand close
## and press E to talk (autoload/dialogue_box.gd); the lines come from
## data/dialogue.gd through the Story autoload.
## Placeholder body: a coloured figure. A solid body (world layer) so you
## can't walk through it.
##
## `unlock_id` / `unlock_key` (Ronin's cell): while that lock is shut and the
## player has the key, E unlocks it (GameState.open_door, which lifts the
## bars) and the talk that follows uses the freed lines.

@export var npc_id: StringName = &""
@export var spot: StringName = &""
@export var talk_radius: float = 28.0
@export var unlock_id: String = ""
@export var unlock_key: StringName = &""

var _player: Node2D
var _prompt: Label
var _body_shape: CollisionShape2D
var _area: Area2D

var active: bool:
	get: return Story.spot_of(npc_id) == spot

var can_unlock: bool:
	get: return unlock_id != "" and not GameState.opened_doors.has(unlock_id) and Inventory.count(unlock_key) > 0

func _ready() -> void:
	add_to_group(&"npcs")
	_build()
	Story.moved.connect(_refresh)
	_refresh()

func _build() -> void:
	var col: Color = Story.DATA.NPCS[npc_id].color if Story.DATA.NPCS.has(npc_id) else Color.WHITE
	var body := Polygon2D.new()
	body.color = col
	body.polygon = PackedVector2Array([Vector2(-7, -4), Vector2(7, -4), Vector2(8, 12), Vector2(-8, 12)])
	add_child(body)
	var head := Polygon2D.new()
	head.color = col.lightened(0.25)
	var pts := PackedVector2Array()
	for i in 8:
		pts.append(Vector2(0, -10) + Vector2.from_angle(i * TAU / 8) * 5.5)
	head.polygon = pts
	add_child(head)
	var solid := StaticBody2D.new()
	solid.collision_layer = 1
	solid.collision_mask = 0
	_body_shape = CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 8
	_body_shape.shape = circle
	_body_shape.position = Vector2(0, 4)
	solid.add_child(_body_shape)
	add_child(solid)
	_area = Area2D.new()
	_area.collision_layer = 0
	_area.collision_mask = 2
	var reach := CollisionShape2D.new()
	var rc := CircleShape2D.new()
	rc.radius = talk_radius
	reach.shape = rc
	_area.add_child(reach)
	add_child(_area)
	_area.body_entered.connect(_on_body_entered)
	_area.body_exited.connect(_on_body_exited)
	_prompt = Label.new()
	_prompt.add_theme_font_size_override("font_size", 9)
	_prompt.size = Vector2(140, 14)
	_prompt.position = Vector2(-70, -32)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.z_index = 5
	_prompt.visible = false
	add_child(_prompt)

## Shown only at its current spot. Collision follows (deferred: may run in a
## physics callback).
func _refresh() -> void:
	visible = active
	_body_shape.set_deferred("disabled", not active)
	_area.set_deferred("monitoring", active)
	if not active:
		_player = null
	_update_prompt()

func _update_prompt() -> void:
	_prompt.visible = active and _player != null and not DialogueBox.is_open
	_prompt.text = "E: Unlock the cell" if can_unlock else "E: Talk to %s" % Story.npc_name(npc_id)

func _process(_delta: float) -> void:
	if _player != null or _prompt.visible:
		_update_prompt()  # the box opens / closes, the key turns up

func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group(&"player"):
		_player = body
		_update_prompt()

func _on_body_exited(body: Node2D) -> void:
	if body == _player:
		_player = null
		_update_prompt()

func _unhandled_input(event: InputEvent) -> void:
	if not active or _player == null or _player.dead or DialogueBox.is_open or not event.is_action_pressed(&"interact"):
		return
	get_viewport().set_input_as_handled()
	if can_unlock:
		unlock()
	talk()

func unlock() -> void:
	preload("res://scripts/combat/damage_number.gd").spawn(global_position, "Unlocked", Color(0.95, 0.85, 0.5), true)
	GameState.open_door(unlock_id)

## Open the dialogue box with what this NPC says now.
func talk() -> bool:
	var entry := Story.entry_for(npc_id)
	if entry.is_empty():
		return false
	var col: Color = Story.DATA.NPCS[npc_id].color.lightened(0.3)
	var ok := DialogueBox.open(Story.npc_name(npc_id), Story.pages_for(npc_id), self,
		Story.mark_heard.bind(entry.id), col)
	_update_prompt()
	return ok
