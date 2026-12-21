extends Area2D
## Doorway to another room. Walk into it to load `target_scene`, appearing at
## `target_spawn`. Layer: none. Mask: player. An empty `target_scene` is a
## placeholder: drawn, but does nothing (keep a wall behind it).

@export_file("*.tscn") var target_scene: String
@export var target_spawn: Vector2
@export var label_text: String = ""  ## door name; only shown in dev mode (F3)

var _used: bool = false

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	_build_indicator()

## Placeholder doorway marker: a bright slab over the opening plus a label.
func _build_indicator() -> void:
	var size := Vector2(48, 16)
	for c in get_children():
		if c is CollisionShape2D and c.shape is RectangleShape2D:
			size = c.shape.size
	var slab := Polygon2D.new()
	slab.polygon = PackedVector2Array([
		Vector2(-size.x / 2, -size.y / 2), Vector2(size.x / 2, -size.y / 2),
		Vector2(size.x / 2, size.y / 2), Vector2(-size.x / 2, size.y / 2)])
	slab.color = Color(0.95, 0.8, 0.3, 0.55)
	slab.z_index = -1
	add_child(slab)
	if label_text != "":
		var label := Label.new()
		label.text = label_text
		label.add_theme_font_size_override("font_size", 8)
		label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.5))
		label.size = Vector2(120, 12)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		# Sit on the room side of the doorway, away from the wall.
		label.position = Vector2(-60, -size.y / 2 - 14 if position.y > 0 else size.y / 2 + 2)
		label.visible = DevMode.enabled
		DevMode.toggled.connect(func(on: bool): label.visible = on)
		add_child(label)

func _on_body_entered(body: Node2D) -> void:
	if _used or target_scene == "" or not body.is_in_group(&"player") or body.dead:
		return
	_used = true
	GameState.pending_spawn = target_spawn
	GameState.has_pending_spawn = true
	var hp := body.get_node_or_null("Health")
	if hp:
		GameState.pending_hp = hp.hp
		GameState.has_pending_hp = true
	get_tree().change_scene_to_file.call_deferred(target_scene)
