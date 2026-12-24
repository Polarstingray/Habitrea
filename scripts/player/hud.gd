extends CanvasLayer
## Minimal HUD: HP + stamina bars, player level and currency (top left; the stamina bar
## turns green while stamina regen is boosted). The bars are as long as their
## max (Dark Souls style, playtest 4: a bigger max has to be visible), with a
## gold flash on the new length and the HP numbers on the bar, what's running on a timer in
## Stats (buffs and penalties, any source), and the Dark Souls
## style quick slots (bottom left): weapon in hand (X switches), shard
## slot (F, charges left / owned), selected hotbar item (G uses, C cycles;
## the dots show the 5 hotbar slots). Shard and hotbar slots stay hidden
## until there's something in them.
@export var player: Player
@onready var hp_bar: ProgressBar = %HpBar
@onready var stamina_bar: ProgressBar = %StaminaBar
@onready var currency_label: Label = %Currency

const ItemIcon := preload("res://scripts/ui/item_icon.gd")
var _weapon_icon: Control
var _weapon_name: Label
var _shard_box: Control
var _shard_icon: Control
var _hotbar_box: Control
var _hotbar_icon: Control
var _hotbar_name: Label
var _hotbar_dots: Label
var _effects_box: VBoxContainer
var _stamina_color: Color  ## the bar's own tint, from hud.tscn
const PENALTY_COLOR := Color(1, 0.55, 0.55)
const BOOSTED_STAMINA := Color(0.6, 1.6, 0.8)
var _effect_labels: Dictionary = {}  ## Stats source -> Label
## Bar length per point of max HP / stamina, capped so it never runs off screen.
const PX_PER_HP := 8.0
const PX_PER_STAMINA := 8.0
const MAX_BAR_PX := 420.0
const GROW_FLASH := Color(1.0, 0.85, 0.3, 0.9)
var _hp_text: Label
## Buff / penalty toasts (Stats.pending_toasts), top centre, one at a time,
## only counting down while no menu is open.
const TOAST_TIME := 3.5
var _toast: Label
var _toast_t: float = 0.0

func _ready() -> void:
	_hp_text = Label.new()
	_hp_text.add_theme_font_size_override("font_size", 8)
	_hp_text.add_theme_color_override("font_outline_color", Color.BLACK)
	_hp_text.add_theme_constant_override("outline_size", 3)
	_hp_text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hp_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hp_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hp_text.modulate = Color(1, 1, 1) / hp_bar.modulate  # undo the bar's red tint
	_hp_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_bar.add_child(_hp_text)
	for bar in [hp_bar, stamina_bar]:
		bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	player.health.changed.connect(_on_hp)
	player.stamina_changed.connect(func(v, m): _set_bar(stamina_bar, m, PX_PER_STAMINA); stamina_bar.value = v)
	GameState.currency_changed.connect(_refresh_currency.unbind(1))
	Stats.changed.connect(_refresh_currency)
	_set_bar(hp_bar, player.health.max_hp, PX_PER_HP, false)
	_set_bar(stamina_bar, player.max_stamina, PX_PER_STAMINA, false)
	_on_hp(player.health.hp, player.health.max_hp)
	stamina_bar.value = player.max_stamina
	_refresh_currency()
	_stamina_color = stamina_bar.modulate
	_effects_box = VBoxContainer.new()
	_effects_box.add_theme_constant_override("separation", 1)
	currency_label.add_sibling(_effects_box)
	Stats.changed.connect(_refresh_effects)
	_refresh_effects()
	_build_quick_slots()
	_build_toast()
	Inventory.changed.connect(_refresh_slots)
	_refresh_slots()

func _on_hp(hp: float, max_hp: float) -> void:
	_set_bar(hp_bar, max_hp, PX_PER_HP)
	hp_bar.value = hp
	_hp_text.text = "%d / %d" % [ceili(hp), roundi(max_hp)]

## Bar length follows the max. Growing flashes the added length gold.
func _set_bar(bar: ProgressBar, max_value: float, px_per_point: float, flash: bool = true) -> void:
	var old_width := bar.custom_minimum_size.x
	var width := minf(max_value * px_per_point, MAX_BAR_PX)
	bar.max_value = max_value
	if is_equal_approx(width, old_width):
		return
	bar.custom_minimum_size.x = width
	bar.size.x = width
	if flash and width > old_width and old_width > 0.0:
		var glow := ColorRect.new()
		glow.color = GROW_FLASH
		glow.modulate = Color(1, 1, 1) / bar.modulate
		glow.position = Vector2(old_width, 0)
		glow.size = Vector2(width - old_width, bar.custom_minimum_size.y)
		glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_child(glow)
		var tw := glow.create_tween()
		tw.tween_property(glow, "color:a", 0.0, 0.9)
		tw.tween_callback(glow.queue_free)

func _refresh_currency() -> void:
	currency_label.text = "Lv %d   Currency: %d" % [Stats.level, GameState.currency]

## One row per timed source: the item's icon (if it came from one), name, time left.
func _refresh_effects() -> void:
	stamina_bar.modulate = BOOSTED_STAMINA if Stats.derived(&"stamina_regen") > Stats.derived(&"stamina_regen", {}, false) + 0.001 else _stamina_color
	for c in _effects_box.get_children():
		_effects_box.remove_child(c)
		c.queue_free()
	_effect_labels.clear()
	for e in Stats.timed_effects():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		_effects_box.add_child(row)
		var def := Items.get_def(StringName(e.source.trim_prefix(Stats.ITEM_SOURCE)))
		if def:
			var icon := ItemIcon.new()
			icon.custom_minimum_size = Vector2(12, 12)
			icon.def = def
			row.add_child(icon)
		var label := Label.new()
		label.add_theme_font_size_override("font_size", 8)
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.add_theme_constant_override("outline_size", 3)
		if Stats.is_penalty(e):
			label.add_theme_color_override("font_color", PENALTY_COLOR)
		row.add_child(label)
		_effect_labels[e.source] = label
	_update_effect_labels()

func _build_toast() -> void:
	_toast = Label.new()
	_toast.add_theme_font_size_override("font_size", 10)
	_toast.add_theme_color_override("font_outline_color", Color.BLACK)
	_toast.add_theme_constant_override("outline_size", 4)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_toast.offset_top = 40.0
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.visible = false
	add_child(_toast)

func _update_toast(delta: float) -> void:
	if get_tree().paused or Stats._menu_open():
		return
	if _toast_t > 0.0:
		_toast_t -= delta
		_toast.modulate.a = clampf(_toast_t / 0.5, 0.0, 1.0)  # fade over the last half second
		if _toast_t <= 0.0:
			_toast.visible = false
		return
	if Stats.pending_toasts.is_empty():
		return
	var next: Dictionary = Stats.pending_toasts.pop_front()
	_toast.text = next.text
	_toast.add_theme_color_override("font_color", PENALTY_COLOR if next.penalty else Color(0.6, 1.0, 0.6))
	_toast.modulate.a = 1.0
	_toast.visible = true
	_toast_t = TOAST_TIME

func _process(delta: float) -> void:
	_update_toast(delta)
	_update_effect_labels()

func _update_effect_labels() -> void:
	if _effect_labels.is_empty():
		return
	for e in Stats.timed_effects():
		if _effect_labels.has(e.source):
			_effect_labels[e.source].text = "%s  %s" % [e.label, Stats.time_text(e.time_left)]

func _build_quick_slots() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	# Anchored to the bottom-left corner, growing upward from 6 px above it.
	row.anchor_left = 0.0; row.anchor_right = 0.0
	row.anchor_top = 1.0; row.anchor_bottom = 1.0
	row.offset_left = 8.0; row.offset_bottom = -6.0; row.offset_top = -6.0
	row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	var w := _quick_slot("X")
	row.add_child(w[0]); _weapon_icon = w[1]; _weapon_name = w[2]
	var s := _quick_slot("F")
	row.add_child(s[0]); _shard_box = s[0]; _shard_icon = s[1]
	var h := _quick_slot("G")
	row.add_child(h[0]); _hotbar_box = h[0]; _hotbar_icon = h[1]; _hotbar_name = h[2]
	_hotbar_dots = Label.new()
	_hotbar_dots.add_theme_font_size_override("font_size", 8)
	_hotbar_dots.modulate = Color(1, 1, 1, 0.7)
	h[0].add_child(_hotbar_dots)

## [box, icon, name label]
func _quick_slot(key: String) -> Array:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon := ItemIcon.new()
	icon.custom_minimum_size = Vector2(32, 32)
	icon.hint = key
	box.add_child(icon)
	var name := Label.new()
	name.add_theme_font_size_override("font_size", 8)
	name.add_theme_color_override("font_outline_color", Color.BLACK)
	name.add_theme_constant_override("outline_size", 3)
	box.add_child(name)
	return [box, icon, name]

func _refresh_slots() -> void:
	var wpn: Resource = Inventory.active_weapon()
	_weapon_icon.def = wpn
	_weapon_icon.count_text = str(Inventory.active_slot + 1)
	_weapon_name.text = wpn.display_name

	var shard := Inventory.shard_slot
	_shard_box.visible = Inventory.count(shard) > 0
	_shard_icon.def = Items.get_def(shard)
	_shard_icon.count_text = "%d/%d" % [Inventory.charges_of(shard), Inventory.count(shard)]
	_shard_icon.dimmed = not Inventory.can_use(shard)

	var id := Inventory.selected_hotbar()
	_hotbar_box.visible = id != &""
	if id != &"":
		_hotbar_icon.def = Items.get_def(id)
		_hotbar_icon.count_text = "x%d" % Inventory.count(id)
		_hotbar_name.text = Items.get_def(id).display_name
	var dots := ""
	for i in Inventory.HOTBAR_SIZE:
		dots += ("●" if i == Inventory.hotbar_index else ("○" if Inventory.hotbar[i] != &"" else "·"))
	_hotbar_dots.text = dots + "  C"
