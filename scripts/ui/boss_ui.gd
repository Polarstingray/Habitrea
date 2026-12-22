extends CanvasLayer
## Boss health bar (design doc §10: "appears on engagement") and big
## centred banners (boss name on the intro, victory text). Built in code.
## `show_bar(name, health)`, `hide_bar()`, `banner(text, color, hold)`.

var _box: VBoxContainer
var _name: Label
var _bar: ProgressBar
var _health: Health
var _banner: Label

func _ready() -> void:
	layer = 2  # over the HUD
	_box = VBoxContainer.new()
	_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_box.position = Vector2(-180, -40)
	_box.size = Vector2(360, 28)
	_box.add_theme_constant_override("separation", 1)
	_box.visible = false
	add_child(_box)
	_name = Label.new()
	_name.add_theme_font_size_override("font_size", 10)
	_name.add_theme_color_override("font_outline_color", Color.BLACK)
	_name.add_theme_constant_override("outline_size", 3)
	_box.add_child(_name)
	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(360, 8)
	_bar.show_percentage = false
	_bar.modulate = Color(0.85, 0.2, 0.15)
	_box.add_child(_bar)

	_banner = Label.new()
	_banner.set_anchors_preset(Control.PRESET_CENTER)
	_banner.size = Vector2(640, 40)
	_banner.position = Vector2(-320, -60)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.add_theme_font_size_override("font_size", 24)
	_banner.add_theme_color_override("font_outline_color", Color.BLACK)
	_banner.add_theme_constant_override("outline_size", 6)
	_banner.modulate.a = 0.0
	add_child(_banner)

func show_bar(boss_name: String, health: Health) -> void:
	if _health and _health.changed.is_connected(_on_changed):
		_health.changed.disconnect(_on_changed)
	_health = health
	_name.text = boss_name
	_bar.max_value = health.max_hp
	_bar.value = health.hp
	health.changed.connect(_on_changed)
	_box.visible = true

func hide_bar() -> void:
	_box.visible = false

func _on_changed(hp: float, max_hp: float) -> void:
	_bar.max_value = max_hp
	_bar.value = hp

## Fade a big line of text in, hold, fade out. Awaitable.
func banner(text: String, color: Color = Color(0.95, 0.9, 0.8), hold: float = 1.5) -> void:
	_banner.text = text
	_banner.add_theme_color_override("font_color", color)
	var tw := create_tween()
	tw.tween_property(_banner, "modulate:a", 1.0, 0.4)
	tw.tween_interval(hold)
	tw.tween_property(_banner, "modulate:a", 0.0, 0.6)
	await tw.finished
