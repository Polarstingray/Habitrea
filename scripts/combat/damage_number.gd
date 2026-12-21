extends RefCounted
## Floating combat text: damage numbers and short words ("PARRY").
## Spawned into the current scene, so it outlives whatever was hit.
## Usage: preload this script and call `spawn(...)`. No class_name on purpose
## (headless runs can't see new class_names until the editor refreshes).

const RISE := 16.0      ## px the text floats up
const LIFETIME := 0.6   ## sec

## `at` is a global position (usually the hit body's). `big` for heavy numbers.
static func spawn(at: Vector2, text: String, color: Color, big: bool = false) -> void:
	if not Feel.damage_numbers_enabled:
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var parent: Node = tree.current_scene if tree.current_scene else tree.root

	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.size = Vector2(80, 14)
	label.add_theme_font_size_override("font_size", 12 if big else 9)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 3)
	label.z_index = 60
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	# Small sideways jitter so rapid hits (flurries) don't stack into one blob.
	var start := at + Vector2(randf_range(-6.0, 6.0) - 40.0, -30.0)
	label.global_position = start

	var tw := label.create_tween()
	tw.tween_property(label, "position:y", label.position.y - RISE, LIFETIME) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(label, "modulate:a", 0.0, LIFETIME * 0.4).set_delay(LIFETIME * 0.6)
	tw.tween_callback(label.queue_free)

## 3 -> "3", 2.4 -> "2.4" (blocked hits are fractional).
static func format(v: float) -> String:
	var r := snappedf(v, 0.1)
	return str(int(r)) if is_equal_approx(r, roundf(r)) else "%.1f" % r
