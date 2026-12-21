extends CanvasLayer
## Developer mode. F3 toggles it everywhere (it survives room changes).
## When on: hitbox/hurtbox overlay, door names, enemy names + states.
## Anything debug-only should check `DevMode.enabled` and/or listen to `toggled`.

signal toggled(on: bool)

var enabled: bool = false:
	set(v):
		enabled = v
		_badge.visible = v
		toggled.emit(v)

var _badge: Label

func _ready() -> void:
	layer = 100
	_badge = Label.new()
	_badge.text = "DEV MODE (F3)"
	_badge.add_theme_font_size_override("font_size", 8)
	_badge.add_theme_color_override("font_color", Color(1.0, 0.4, 0.4))
	_badge.position = Vector2(4, 342)
	_badge.visible = false
	add_child(_badge)

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
		enabled = not enabled
