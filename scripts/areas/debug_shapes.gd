extends Node2D
## Debug overlay: draws hitboxes (red when active, faint orange when idle),
## hurtboxes (green, grey while invulnerable) and bolts. F3 toggles it.

@export var enabled: bool = true

func _ready() -> void:
	z_index = 100
	z_as_relative = false
	set_process_unhandled_key_input(true)

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
		enabled = not enabled
		queue_redraw()

func _process(_delta: float) -> void:
	if enabled:
		queue_redraw()

func _draw() -> void:
	if not enabled:
		return
	for a in get_tree().get_nodes_in_group(&"hurtboxes"):
		var on: bool = a.monitorable
		_outline(a, Color(0.2, 1.0, 0.3, 0.9) if on else Color(0.6, 0.6, 0.6, 0.6), false)
	for a in get_tree().get_nodes_in_group(&"hitboxes"):
		var on: bool = a.monitoring
		_outline(a, Color(1.0, 0.15, 0.1, 0.95) if on else Color(1.0, 0.6, 0.2, 0.3), on)
	for a in get_tree().get_nodes_in_group(&"bolts"):
		_outline(a, Color(1.0, 0.15, 0.1, 0.95), true)

func _outline(area: Area2D, color: Color, fill: bool) -> void:
	if not area.is_inside_tree() or not area.is_visible_in_tree():
		return
	for c in area.get_children():
		if c is CollisionShape2D and c.shape and not c.disabled:
			var xf: Transform2D = get_global_transform().affine_inverse() * c.global_transform
			draw_set_transform_matrix(xf)
			if c.shape is CircleShape2D:
				var r: float = c.shape.radius
				if fill:
					draw_circle(Vector2.ZERO, r, Color(color, 0.25))
				draw_arc(Vector2.ZERO, r, 0.0, TAU, 32, color, 1.0)
			elif c.shape is RectangleShape2D:
				var rect := Rect2(-c.shape.size / 2.0, c.shape.size)
				if fill:
					draw_rect(rect, Color(color, 0.25))
				draw_rect(rect, color, false, 1.0)
	draw_set_transform_matrix(Transform2D.IDENTITY)
