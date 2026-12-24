extends Area2D
## Ambush gate lever (playtest 1, R8-R12). When the ambush starts a goblin
## runs to it and pulls it (handle swings down, "!"); that is what shuts the
## gates (playtest 2). Kill the goblin first and the gates stay open.
## `start_pull()` / `cancel_pull()` are driven by that goblin; `pulled` fires
## when the pull completes.
## Once the ambush has been cleared, the player can stand close and press
## interact (E) to break it: saved for good in `GameState.broken_levers`
## (survives rest and death). With the lever broken the ambush still
## spawns its goblins on every trigger, but the gates stay open.
## Driven by `scripts/areas/ambush_encounter.gd` (its `lever` export).
## Layer: none. Mask: player (the reach for the prompt).

signal broke
signal pulled

@export var pull_time: float = 0.6   ## goblin pulling it: time to kill it before the gates slam

@onready var prompt: Label = $Prompt

var broken: bool = false
var can_break: bool = false  ## set by the encounter: cleared since the last reset
var _pulled: bool = false
var _player: Node2D
var _handle: Line2D
var _tell: Label
var _pull_tween: Tween
var pulling: bool:
	get: return _pull_tween != null and _pull_tween.is_valid()
var is_pulled: bool:
	get: return _pulled

func _ready() -> void:
	broken = GameState.broken_levers.has(GameState.encounter_id(self))
	prompt.visible = false
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_build()
	_pose()

func _build() -> void:
	var base := Polygon2D.new()
	base.polygon = PackedVector2Array([Vector2(-7, 2), Vector2(7, 2), Vector2(7, 8), Vector2(-7, 8)])
	base.color = Color(0.35, 0.32, 0.3)
	add_child(base)
	_handle = Line2D.new()
	_handle.width = 2.5
	_handle.points = PackedVector2Array([Vector2.ZERO, Vector2(0, -14)])
	_handle.position = Vector2(0, 2)
	add_child(_handle)
	_tell = Label.new()
	_tell.text = "!"
	_tell.add_theme_font_size_override("font_size", 12)
	_tell.add_theme_color_override("font_color", Color(1.0, 0.9, 0.2))
	_tell.position = Vector2(-4, -34)
	_tell.visible = false
	add_child(_tell)

## Handle pose: up (armed), down (pulled), snapped (broken).
func _pose() -> void:
	if broken:
		_handle.rotation = deg_to_rad(100)
		_handle.points = PackedVector2Array([Vector2.ZERO, Vector2(0, -6)])
		_handle.default_color = Color(0.45, 0.4, 0.35)
	else:
		_handle.rotation = deg_to_rad(55 if _pulled else -35)
		_handle.default_color = Color(0.85, 0.7, 0.3)

## A goblin grabs it: the handle swings down over `pull_time` ("!" tell),
## then `pulled` fires. No-op if broken, already pulled or mid-pull.
func start_pull() -> void:
	if broken or _pulled or pulling:
		return
	_tell.visible = true
	_pull_tween = create_tween()
	_pull_tween.tween_property(_handle, "rotation", deg_to_rad(55), pull_time).set_trans(Tween.TRANS_BACK)
	_pull_tween.tween_callback(_finish_pull)

func _finish_pull() -> void:
	_pull_tween = null
	_pulled = true
	_tell.visible = false
	Sfx.play(&"lever", global_position)
	pulled.emit()

## The goblin was hit or killed mid-pull: the handle springs back up.
func cancel_pull() -> void:
	if not pulling:
		return
	_pull_tween.kill()
	_pull_tween = null
	_tell.visible = false
	_pose()

## Death or rest: the lever is back up, and can't be broken until the
## ambush is beaten again.
func rearm() -> void:
	cancel_pull()
	_pulled = false
	can_break = false
	_update_prompt()
	_pose()

func set_breakable(on: bool) -> void:
	can_break = on
	_update_prompt()

func break_lever() -> void:
	broken = true
	GameState.broken_levers[GameState.encounter_id(self)] = true
	SaveSystem.save_game()
	_update_prompt()
	_pose()
	preload("res://scripts/combat/damage_number.gd").spawn(
		global_position, "Lever broken", Color(0.95, 0.8, 0.5), true)
	broke.emit()

func _update_prompt() -> void:
	prompt.visible = _player != null and can_break and not broken

func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group(&"player"):
		_player = body
		_update_prompt()

func _on_body_exited(body: Node2D) -> void:
	if body == _player:
		_player = null
		_update_prompt()

func _unhandled_input(event: InputEvent) -> void:
	if _player and can_break and not broken and not _player.dead and event.is_action_pressed(&"interact"):
		get_viewport().set_input_as_handled()
		break_lever()
