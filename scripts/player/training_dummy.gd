extends StaticBody2D
## Stationary target for testing hit detection.
func _ready() -> void:
	$Health.died.connect(func(): modulate = Color.DIM_GRAY)
	$Health.changed.connect(func(_hp, _m): modulate = Color.RED; create_tween().tween_property(self, "modulate", Color.WHITE, 0.15))
