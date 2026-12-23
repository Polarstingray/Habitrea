extends CanvasLayer
## Minimal HUD: HP + stamina bars, player level and currency (top left; the stamina bar
## turns green while stamina regen is boosted), what's running on a timer in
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

func _ready() -> void:
	player.health.changed.connect(func(hp, m): hp_bar.max_value = m; hp_bar.value = hp)
	player.stamina_changed.connect(func(v, m): stamina_bar.max_value = m; stamina_bar.value = v)
	GameState.currency_changed.connect(_refresh_currency.unbind(1))
	Stats.changed.connect(_refresh_currency)
	hp_bar.max_value = player.health.max_hp; hp_bar.value = player.health.max_hp
	stamina_bar.max_value = player.max_stamina; stamina_bar.value = player.max_stamina
	_refresh_currency()
	_stamina_color = stamina_bar.modulate
	_effects_box = VBoxContainer.new()
	_effects_box.add_theme_constant_override("separation", 1)
	currency_label.add_sibling(_effects_box)
	Stats.changed.connect(_refresh_effects)
	_refresh_effects()
	_build_quick_slots()
	Inventory.changed.connect(_refresh_slots)
	_refresh_slots()

func _refresh_currency() -> void:
	currency_label.text = "Lv %d   Currency: %d" % [Stats.level, GameState.currency]

## One row per timed source: the item's icon (if it came from one), name, time left.
func _refresh_effects() -> void:
	stamina_bar.modulate = BOOSTED_STAMINA if Stats.derived(&"stamina_regen") > 1.0 else _stamina_color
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
	_process(0.0)

func _process(_delta: float) -> void:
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
