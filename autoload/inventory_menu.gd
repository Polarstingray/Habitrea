extends CanvasLayer
## Inventory / equipment menu (Dark Souls style, design doc §6, §10).
## I toggles it, Esc closes it (or first cancels picking for a slot). It
## does NOT pause: while it's open the player can still walk, but can't
## attack, roll, block or use items (player.gd checks `is_open`).
##  - Left, equipment: 2 weapon slots (the one in hand has a gold border; X
##    switches outside the menu), 4 armor slots, accessory, shard slot (F), 5 hotbar slots
##    (C cycles, G uses). Click a slot, then click what goes in it (the
##    first cell, "none", empties it).
##  - Middle, the bag: tabs Weapons / Armor / Accessory / Items / Key Items,
##    plus Stats (level, attributes, derived values; read-only).
##    Click an item to select it; a gold corner means it's equipped.
##  - Right, details of the hovered (or selected) item: stats, flavor text,
##    and the selected item's actions (equip, hotbar, discard).
## Logic lives in the Inventory autoload; this is only UI.

const FONT_SIZE := 9
const ItemIcon := preload("res://scripts/ui/item_icon.gd")
const ItemDef := preload("res://scripts/items/item_def.gd")
const ConsumableDef := preload("res://scripts/items/consumable_def.gd")
const ArmorDef := preload("res://scripts/items/armor_def.gd")
const TAB_NAMES := ["Weapons", "Armor", "Accessory", "Items", "Key Items", "Stats"]
const TAB_CATEGORIES := [ItemDef.Category.WEAPON, ItemDef.Category.ARMOR, ItemDef.Category.ACCESSORY,
		ItemDef.Category.CONSUMABLE, ItemDef.Category.KEY]
const STATS_TAB := 5  ## after the item tabs; has no category
const GOLD := Color(1.0, 0.82, 0.35)
const DIM := Color(1, 1, 1, 0.5)
const CELL := 36

var is_open: bool = false

var _root: Control
var _tab: int = 0
var _tab_buttons: Array[Button] = []
var _grid: GridContainer
var _grid_note: Label
var _pick_bar: HBoxContainer
var _pick_label: Label
## Slot being filled: {} = browsing, else {"kind": "weapon"/"armor"/"accessory"/"hotbar", "index": int}.
var _picking: Dictionary = {}
var _selected: StringName = &""
## What the mouse is over: a cell's or slot's item. `_hover_on` false = nothing.
var _hovered: StringName = &""
var _hover_on: bool = false

var _weapon_slots: Array[Button] = []
var _armor_slots: Array[Button] = []
var _load_label: Label
var _accessory_slot: Button
var _shard_slot: Button
var _hotbar_slots: Array[Button] = []

var _d_icon: Control
var _d_name: Label
var _d_cat: Label
var _d_stats: Label
var _d_desc: Label
var _d_actions: VBoxContainer
var _discard_dialog: ConfirmationDialog
var _dev_box: HBoxContainer
var _stats_label: RichTextLabel  ## BBCode: buffed values green, penalties red

func _ready() -> void:
	layer = 40  # under the task menu (50): T over an open inventory still works
	add_to_group(&"menus")  # Stats timers wait while it's open
	_build()
	_root.visible = false
	Inventory.changed.connect(func(): if is_open: _refresh())
	Stats.changed.connect(func(): if is_open: _refresh())

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("inventory") and not event.is_echo():
		toggle()
		get_viewport().set_input_as_handled()
	elif is_open and event.is_action_pressed("ui_cancel"):
		if not _picking.is_empty():
			_cancel_pick()
		else:
			close()
		get_viewport().set_input_as_handled()

func _process(_delta: float) -> void:
	if is_open:
		var player := get_tree().get_first_node_in_group(&"player")
		if player and player.get("dead"):
			close()

func toggle() -> void:
	if is_open:
		close()
	else:
		open()

func open() -> void:
	var player := get_tree().get_first_node_in_group(&"player")
	if FragmentMenu.is_open or player == null or player.get("dead"):
		return
	is_open = true
	_root.visible = true
	_picking = {}
	_hover_on = false
	_dev_box.visible = DevMode.enabled
	_refresh()

func close() -> void:
	is_open = false
	_root.visible = false
	_picking = {}
	if _discard_dialog.visible:
		_discard_dialog.hide()
	get_viewport().gui_release_focus()

# --- UI construction -------------------------------------------------------

func _build() -> void:
	var theme := Theme.new()
	theme.default_font_size = FONT_SIZE

	_root = Control.new()
	_root.theme = theme
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var dim := ColorRect.new()  # light: the game keeps running behind it
	dim.color = Color(0, 0, 0, 0.35)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(616, 320)
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 6)
	panel.add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	margin.add_child(col)

	var header := HBoxContainer.new()
	col.add_child(header)
	var title := Label.new()
	title.text = "INVENTORY"
	title.add_theme_font_size_override("font_size", 12)
	header.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	_dev_box = HBoxContainer.new()
	header.add_child(_dev_box)
	_dev_button("DEV: give all items", _dev_give_all)
	_dev_button("+1000 currency", func(): GameState.currency += 1000)
	_dev_button("+1 to every attribute", _dev_level_all)
	var hint := Label.new()
	hint.text = "  I / Esc to close"
	hint.modulate = DIM
	header.add_child(hint)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 6)
	col.add_child(body)
	body.add_child(_build_equipment())
	body.add_child(VSeparator.new())
	body.add_child(_build_bag())
	body.add_child(VSeparator.new())
	body.add_child(_build_details())

	_discard_dialog = ConfirmationDialog.new()
	_discard_dialog.title = "Discard"
	_discard_dialog.ok_button_text = "Discard"
	_discard_dialog.confirmed.connect(_on_discard_confirmed)
	_root.add_child(_discard_dialog)

func _build_equipment() -> Control:
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(150, 0)
	box.add_theme_constant_override("separation", 3)
	box.add_child(_heading("EQUIPMENT"))

	box.add_child(_small("Weapons  (X switches)"))
	var wrow := HBoxContainer.new()
	box.add_child(wrow)
	for i in Inventory.WEAPON_SLOTS:
		var b := _slot_button(str(i + 1), CELL)
		b.pressed.connect(_start_pick.bind("weapon", i))
		b.mouse_entered.connect(_hover_slot.bind(func(): return Inventory.weapon_slots[i]))
		_weapon_slots.append(b)
		wrow.add_child(b)

	box.add_child(_small("Armor"))
	var arow := HBoxContainer.new()
	arow.add_theme_constant_override("separation", 2)
	box.add_child(arow)
	for i in Inventory.ARMOR_SLOTS:
		var b := _slot_button("", CELL)
		b.pressed.connect(_start_pick.bind("armor", i))
		b.mouse_entered.connect(_hover_slot.bind(func(): return Inventory.armor_slots[i]))
		_armor_slots.append(b)
		arow.add_child(b)
	_load_label = _small("")
	_load_label.modulate = Color.WHITE
	box.add_child(_load_label)

	var pair := HBoxContainer.new()  # accessory and shard side by side
	pair.add_theme_constant_override("separation", 24)
	box.add_child(pair)
	var abox := VBoxContainer.new()
	pair.add_child(abox)
	var sbox := VBoxContainer.new()
	pair.add_child(sbox)
	abox.add_child(_small("Accessory"))
	_accessory_slot = _slot_button("", CELL)
	_accessory_slot.pressed.connect(_start_pick.bind("accessory", 0))
	_accessory_slot.mouse_entered.connect(_hover_slot.bind(func(): return Inventory.accessory))
	_accessory_slot.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	abox.add_child(_accessory_slot)

	sbox.add_child(_small("Shard  (F)"))
	_shard_slot = _slot_button("F", CELL)
	_shard_slot.pressed.connect(func(): _select(Inventory.shard_slot if Inventory.count(Inventory.shard_slot) > 0 else &""))
	_shard_slot.mouse_entered.connect(_hover_slot.bind(func():
		return Inventory.shard_slot if Inventory.count(Inventory.shard_slot) > 0 else &""))
	_shard_slot.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	sbox.add_child(_shard_slot)

	box.add_child(_small("Hotbar  (C cycles, G uses)"))
	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 2)
	box.add_child(hrow)
	for i in Inventory.HOTBAR_SIZE:
		var b := _slot_button("", 27)
		b.pressed.connect(_start_pick.bind("hotbar", i))
		b.mouse_entered.connect(_hover_slot.bind(func(): return Inventory.hotbar[i]))
		_hotbar_slots.append(b)
		hrow.add_child(b)
	return box

func _build_bag() -> Control:
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(250, 0)
	box.add_theme_constant_override("separation", 4)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 1)
	box.add_child(tabs)
	var group := ButtonGroup.new()
	for i in TAB_NAMES.size():
		var t := _button(TAB_NAMES[i])
		t.toggle_mode = true
		t.button_group = group
		t.button_pressed = i == 0
		t.add_theme_font_size_override("font_size", 8)
		t.pressed.connect(_on_tab.bind(i))
		_tab_buttons.append(t)
		tabs.add_child(t)

	_pick_bar = HBoxContainer.new()
	box.add_child(_pick_bar)
	_pick_label = Label.new()
	_pick_label.add_theme_color_override("font_color", GOLD)
	_pick_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pick_bar.add_child(_pick_label)
	var cancel := _button("Cancel")
	cancel.pressed.connect(_cancel_pick)
	_pick_bar.add_child(cancel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	var inner := VBoxContainer.new()
	scroll.add_child(inner)
	_grid = GridContainer.new()
	_grid.columns = 6
	_grid.add_theme_constant_override("h_separation", 4)
	_grid.add_theme_constant_override("v_separation", 4)
	inner.add_child(_grid)
	_grid_note = Label.new()
	_grid_note.modulate = DIM
	inner.add_child(_grid_note)
	_stats_label = RichTextLabel.new()
	_stats_label.bbcode_enabled = true
	_stats_label.fit_content = true
	_stats_label.scroll_active = false
	_stats_label.custom_minimum_size = Vector2(260, 0)
	inner.add_child(_stats_label)
	return box

func _build_details() -> Control:
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(170, 0)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 3)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	box.add_child(top)
	_d_icon = ItemIcon.new()
	_d_icon.custom_minimum_size = Vector2(44, 44)
	top.add_child(_d_icon)
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(names)
	_d_name = Label.new()
	_d_name.add_theme_font_size_override("font_size", 11)
	_d_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	names.add_child(_d_name)
	_d_cat = Label.new()
	_d_cat.modulate = DIM
	names.add_child(_d_cat)
	_d_stats = Label.new()
	box.add_child(_d_stats)
	_d_desc = Label.new()
	_d_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_d_desc.custom_minimum_size = Vector2(170, 0)
	_d_desc.modulate = Color(0.85, 0.82, 0.75)
	box.add_child(_d_desc)
	var push := Control.new()
	push.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(push)
	_d_actions = VBoxContainer.new()
	_d_actions.add_theme_constant_override("separation", 2)
	box.add_child(_d_actions)
	return box

func _heading(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 10)
	return l

func _small(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 8)
	l.modulate = DIM
	return l

## Mouse-only buttons: no keyboard focus, so Space (dodge) never presses one.
func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	return b

func _slot_button(hint: String, px: int) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(px, px)
	var icon := ItemIcon.new()
	icon.name = "Icon"
	icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.hint = hint
	b.add_child(icon)
	b.mouse_entered.connect(func(): icon.hovered = true)
	b.mouse_exited.connect(func(): icon.hovered = false; _unhover())
	return b

func _icon_of(b: Button) -> Control:
	return b.get_node("Icon")

# --- state -------------------------------------------------------------------

func _on_tab(i: int) -> void:
	_tab = i
	_picking = {}
	_refresh()

func _start_pick(kind: String, index: int) -> void:
	_picking = {"kind": kind, "index": index}
	match kind:
		"weapon": _tab = 0
		"armor": _tab = 1
		"accessory": _tab = 2
		"hotbar": _tab = 3
	_tab_buttons[_tab].button_pressed = true
	_refresh()

func _cancel_pick() -> void:
	_picking = {}
	_refresh()

func _select(id: StringName) -> void:
	_selected = id
	_refresh()

func _hover_slot(get_id: Callable) -> void:
	_hovered = get_id.call()
	_hover_on = true
	_refresh_details()

func _hover_item(id: StringName) -> void:
	_hovered = id
	_hover_on = true
	_refresh_details()

func _unhover() -> void:
	_hover_on = false
	_refresh_details()

## A bag cell was clicked: fill the slot being picked, or select the item.
func _on_cell(id: StringName) -> void:
	if _picking.is_empty():
		_select(id)
		return
	var i: int = _picking.index
	match _picking.kind:
		"weapon": Inventory.equip_weapon(i, id)
		"armor":
			if id == &"":
				Inventory.unequip_armor(i)
			else:
				Inventory.equip_armor(id)
		"accessory": Inventory.equip_accessory(id)
		"hotbar": Inventory.set_hotbar(i, id)
	_picking = {}
	if id != &"":
		_selected = id
	_refresh()

## Ids the bag shows right now (picking: only what fits the slot).
func _bag_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	if _tab == STATS_TAB:
		return ids
	for id in Inventory.owned_in(TAB_CATEGORIES[_tab]):
		var fits := true
		match _picking.get("kind", ""):
			"hotbar": fits = Items.get_def(id).slot == ConsumableDef.Slot.HOTBAR
			"armor": fits = Items.get_def(id).slot == _picking.index
		if fits:
			ids.append(id)
	return ids

func _equipped(id: StringName) -> bool:
	return Inventory.weapon_slots.has(id) or Inventory.armor_slots.has(id) or Inventory.accessory == id \
			or Inventory.hotbar.has(id) or (Inventory.shard_slot == id and Inventory.count(id) > 0)

func _count_text(id: StringName) -> String:
	var def := Items.get_def(id)
	if Items.is_consumable(id) and def.refills_on_rest:
		return "%d/%d" % [Inventory.charges_of(id), Inventory.count(id)]
	var n := Inventory.count(id)
	return "" if n <= 1 and not Items.is_consumable(id) else "x%d" % n

# --- refresh -----------------------------------------------------------------

func _refresh() -> void:
	if Inventory.count(_selected) <= 0:
		_selected = &""
	_refresh_slots()
	_refresh_bag()
	_refresh_details()

func _refresh_slots() -> void:
	for i in _weapon_slots.size():
		var icon := _icon_of(_weapon_slots[i])
		var id := Inventory.weapon_slots[i]
		icon.def = Items.get_def(id) if id != &"" else null
		icon.center_text = "empty"
		icon.selected = i == Inventory.active_slot
		icon.hovered = _picking == {"kind": "weapon", "index": i}
	for i in _armor_slots.size():
		var icon := _icon_of(_armor_slots[i])
		var id := Inventory.armor_slots[i]
		icon.def = Items.get_def(id) if id != &"" else null
		icon.center_text = ArmorDef.SLOT_NAMES[i]
		icon.hovered = _picking == {"kind": "armor", "index": i}
	var tier := Inventory.load_tier()
	_load_label.text = "%s\n%s" % [_load_text(), tier.text]
	_load_label.add_theme_color_override("font_color",
		{&"heavy": GOLD, &"overloaded": Color(1.0, 0.55, 0.5)}.get(tier.id, Color.WHITE))
	var acc := _icon_of(_accessory_slot)
	acc.def = Items.get_def(Inventory.accessory) if Inventory.accessory != &"" else null
	acc.center_text = "empty"
	acc.hovered = _picking.get("kind", "") == "accessory"
	var shard := _icon_of(_shard_slot)
	var sid := Inventory.shard_slot
	var owned := Inventory.count(sid) > 0
	shard.def = Items.get_def(sid) if owned else null
	shard.center_text = "empty"
	shard.count_text = _count_text(sid) if owned else ""
	for i in _hotbar_slots.size():
		var icon := _icon_of(_hotbar_slots[i])
		var id := Inventory.hotbar[i]
		icon.def = Items.get_def(id) if id != &"" else null
		icon.count_text = "x%d" % Inventory.count(id) if id != &"" else ""
		icon.selected = i == Inventory.hotbar_index and id != &""
		icon.hovered = _picking == {"kind": "hotbar", "index": i}

func _refresh_bag() -> void:
	for c in _grid.get_children():
		_grid.remove_child(c)
		c.queue_free()
	var picking := not _picking.is_empty()
	_pick_bar.visible = picking
	if picking:
		var what: String = {"weapon": "weapon slot %d" % (_picking.index + 1),
			"armor": "%s armor" % ArmorDef.SLOT_NAMES[_picking.index % Inventory.ARMOR_SLOTS].to_lower(),
			"accessory": "the accessory slot", "hotbar": "hotbar slot %d" % (_picking.index + 1)}[_picking.kind]
		_pick_label.text = "Choose for %s" % what
		var none := _slot_button("", CELL)
		_icon_of(none).center_text = "none"
		none.pressed.connect(_on_cell.bind(&""))
		_grid.add_child(none)
	var ids := _bag_ids()
	for id in ids:
		var b := _slot_button("", CELL)
		var icon := _icon_of(b)
		icon.def = Items.get_def(id)
		icon.count_text = _count_text(id)
		icon.marked = _equipped(id)
		icon.selected = id == _selected and not picking
		icon.dimmed = Items.is_consumable(id) and not Inventory.can_use(id)
		b.pressed.connect(_on_cell.bind(id))
		b.mouse_entered.connect(_hover_item.bind(id))
		_grid.add_child(b)
	_stats_label.visible = _tab == STATS_TAB
	if _tab == STATS_TAB:
		_stats_label.text = _stats_text()
	_grid_note.visible = ids.is_empty() and _tab != STATS_TAB
	_grid_note.text = "Nothing here yet." if not picking else "You have nothing that fits."

func _load_text() -> String:
	return "Load %.1f / %.1f (%d%%)  %s" % [Inventory.equip_weight(), Stats.equip_load_capacity(),
		roundi(Inventory.load_ratio() * 100.0), Inventory.load_tier().name]

## "Max HP 20": the attribute's derived value from bought points only.
func _effect_without_modifiers(attr: StringName) -> String:
	for stat in Stats.DERIVED:
		if Stats.DERIVED[stat].get("attribute", &"") == attr:
			return Stats.DERIVED[stat].text % Stats.derived(stat, {}, false)
	return "no effect"

func _stats_text() -> String:
	var lines := PackedStringArray()
	lines.append("Level %d      next level: %d currency" % [Stats.level, Stats.level_up_cost()])
	lines.append("")
	for a: StringName in Stats.ATTRIBUTES:
		var bought: int = Stats.attributes[a]
		var diff := Stats.attribute(a) - bought  # active buffs and penalties
		var line := "%s %d:  %s" % [Stats.ATTRIBUTES[a], bought, Stats.effect_text(a)]
		if not is_zero_approx(diff):
			# Task buffs / penalties (playtest 4: they have to be visible): green or red,
			# with what the bought points alone would give.
			line = "[color=%s]%s %d (%+d):  %s[/color]  [color=#999999](%s without)[/color]" % [
				"#99ff99" if diff > 0.0 else "#ff8c8c", Stats.ATTRIBUTES[a], bought, roundi(diff),
				Stats.effect_text(a), _effect_without_modifiers(a)]
		lines.append(line)
	for e in Stats.timed_effects():
		var col := "#ff8c8c" if Stats.is_penalty(e) else "#99ff99"
		lines.append("[color=%s]%s:  %s left[/color]" % [col, e.label.replace("[", "[lb]"), Stats.time_text(e.time_left)])  # task titles are free text
	lines.append("")
	lines.append(_load_text())
	lines.append("Armor absorbs %d%% of damage" % roundi(Inventory.absorption() * 100.0))
	lines.append("Poise %s  (hits stagger you once it runs out; a goblin hit takes 10)" % String.num(Inventory.poise(), 1))
	lines.append("")
	lines.append("Damage, light / heavy")
	for i in Inventory.WEAPON_SLOTS:
		var id := Inventory.weapon_slots[i]
		var def := Items.get_def(id if id != &"" else Inventory.FISTS)
		lines.append("%d  %s:  %.1f / %.1f" % [i + 1, def.display_name,
			Stats.weapon_damage(def, false), Stats.weapon_damage(def, true)])
	return "\n".join(lines)

func _refresh_details() -> void:
	var id := _hovered if _hover_on else _selected
	var def := Items.get_def(id) if id != &"" else null
	for c in _d_actions.get_children():
		_d_actions.remove_child(c)
		c.queue_free()
	_d_icon.def = def
	if def == null:
		_d_name.text = ""
		_d_cat.text = ""
		_d_stats.text = ""
		_d_desc.text = "Hover over an item to inspect it. Click a slot on the left to choose what goes in it." if _picking.is_empty() else ""
		return
	_d_name.text = def.display_name
	var owned := "  ·  owned %d" % Inventory.count(id) if Inventory.count(id) > 1 else ""
	_d_cat.text = def.category_name() + owned
	_d_stats.text = "\n".join(def.stat_lines())
	_d_desc.text = def.description
	if id == _selected and _picking.is_empty():
		_build_actions(id, def)

func _build_actions(id: StringName, def: Resource) -> void:
	if Items.is_weapon(id):
		for i in Inventory.WEAPON_SLOTS:
			if Inventory.weapon_slots[i] == id:
				_action("Unequip from slot %d" % (i + 1), Inventory.unequip_weapon.bind(i))
			else:
				_action("Equip in slot %d" % (i + 1), Inventory.equip_weapon.bind(i, id))
	elif Items.is_armor(id):
		if Inventory.armor_slots[def.slot] == id:
			_action("Unequip", Inventory.unequip_armor.bind(def.slot))
		else:
			_action("Equip", Inventory.equip_armor.bind(id))
	elif def.category == ItemDef.Category.ACCESSORY:
		if Inventory.accessory == id:
			_action("Unequip", Inventory.equip_accessory.bind(&""))
		else:
			_action("Equip", Inventory.equip_accessory.bind(id))
	elif Items.is_consumable(id) and def.slot == ConsumableDef.Slot.HOTBAR:
		var at := Inventory.hotbar.find(id)
		if at >= 0:
			_action("Remove from hotbar", Inventory.set_hotbar.bind(at, &""))
		else:
			var free := Inventory.hotbar.find(&"")
			var b := _action("Add to hotbar", Inventory.set_hotbar.bind(maxi(free, 0), id))
			b.disabled = free < 0
			if free < 0:
				b.text = "Hotbar full"
	if Inventory.can_discard(id):
		var d := _action("Discard one", _ask_discard.bind(id))
		d.add_theme_color_override("font_color", Color(1.0, 0.55, 0.5))

func _action(text: String, call: Callable) -> Button:
	var b := _button(text)
	b.pressed.connect(call)
	_d_actions.add_child(b)
	return b

# --- discard / dev -------------------------------------------------------------

var _discard_id: StringName = &""

func _ask_discard(id: StringName) -> void:
	_discard_id = id
	var def := Items.get_def(id)
	var equipped := "\nIt will be unequipped." if _equipped(id) and Inventory.count(id) == 1 else ""
	_discard_dialog.dialog_text = "Discard one %s? It's gone for good.%s" % [def.display_name, equipped]
	_discard_dialog.popup_centered()

func _on_discard_confirmed() -> void:
	Inventory.discard(_discard_id)
	_discard_id = &""

func _dev_button(text: String, call: Callable) -> void:
	var b := _button(text)
	b.add_theme_color_override("font_color", Color(1.0, 0.45, 0.45))
	b.pressed.connect(call)
	_dev_box.add_child(b)

## TESTING ONLY (dev mode): six levels, one in each attribute.
func _dev_level_all() -> void:
	var staged := {}
	for a in Stats.ATTRIBUTES:
		staged[a] = 1
	Stats.level_up(staged)

## TESTING ONLY (dev mode): one of every weapon, armor piece and accessory, three of every consumable.
func _dev_give_all() -> void:
	for id in Items.all_ids():
		var have := Inventory.count(id)
		var want := 3 if Items.is_consumable(id) else 1
		if have < want:
			Inventory.add(id, want - have)
