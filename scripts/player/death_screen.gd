extends CanvasLayer
## "YOU DIED" overlay. play() awaits until it's time to respawn.

@onready var dim: ColorRect = $Dim
@onready var label: Label = $Label

func _ready() -> void:
	dim.modulate.a = 0.0
	label.modulate.a = 0.0

func play() -> void:
	var tw := create_tween().set_parallel()
	tw.tween_property(dim, "modulate:a", 0.75, 1.0)
	tw.tween_property(label, "modulate:a", 1.0, 1.0)
	await tw.finished
	await get_tree().create_timer(1.5).timeout

func clear() -> void:
	var tw := create_tween().set_parallel()
	tw.tween_property(dim, "modulate:a", 0.0, 0.5)
	tw.tween_property(label, "modulate:a", 0.0, 0.5)
	await tw.finished
