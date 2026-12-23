extends StaticBody2D
## Portcullis (level 1 x10): a gate that stays shut until `open_id` is in
## `GameState.opened_doors` (a winch opens it for good; saved). Checked in
## _ready, before the room bakes its navmesh, so an open portcullis is never
## baked in as a wall. Layer: world. Children: Visual (Polygon2D),
## CollisionShape2D (both made by tools/build_level1.py).

@export var open_id: String = ""

func _ready() -> void:
	_apply(true)
	GameState.door_opened.connect(func(id: String) -> void:
		if id == open_id:
			_apply(false))

func _apply(now: bool) -> void:
	var open := GameState.opened_doors.has(open_id)
	visible = not open
	var shape: CollisionShape2D = get_node("CollisionShape2D")
	if now:
		shape.disabled = open
	else:
		shape.set_deferred("disabled", open)
