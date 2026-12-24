extends CanvasLayer
## Fragment menu (design doc §5, §8): opens after resting at a Fragment of
## Light (checkpoint.gd calls `open(self)`). Pauses the game while open, and
## no other menu can open over it. Mouse, or arrows / Tab and Enter / Space;
## Esc goes back a page, then closes.
##  - Main page: Level Up, Travel, Leave.
##  - Level Up: stage points with + / -, then Confirm pays and saves. Cancel,
##    Esc or leaving discards them.
##  - Travel: the Fragments rested at so far. Picking one is a rest there
##    (GameState.travel_to_fragment). The list is data/fragments.gd.
## To add a page: build a Control, `_add_page(id, control, on_show)` in
## `_build`, and open it with `show_page(id)`. `fragment_id` is the Fragment
## being rested at. The numbers live in the Stats autoload.

const FONT_SIZE := 9
const GOLD := Color(1.0, 0.82, 0.35)
const RED := Color(1, 0.45, 0.45)
const DIM := Color(1, 1, 1, 0.5)
const MAIN := &"main"
const LEVEL_UP := &"level_up"
const TRAVEL := &"travel"

var is_open: bool = false
var fragment_id: StringName = &""  ## which Fragment opened the menu ("" when closed)
var page: StringName = MAIN
var staged: Dictionary = {}  ## {attribute: points}, not paid for yet

var _fragment: Node  ## the open menu closes itself if this leaves the scene
var _root: Control
var _content: VBoxContainer
var _pages: Dictionary = {}  ## id -> {"root": Control, "on_show": Callable}
var _travel_btn: Button
var _title: Label

var _level_label: Label
var _currency_label: Label
var _cost_label: Label
var _weapon_label: Label
var _load_label: Label  ## equip load now -> after the staged Endurance
var _info_label: Label  ## what the hovered / focused attribute does
var _rows: Dictionary = {}  ## attribute -> {"value", "now", "after": Label, "minus", "plus": Button}
var _confirm_btn: Button
var _dev_btn: Button

var _travel_list: VBoxContainer
var _travel_hint: Label
var _travel_dev_btn: Button

func _ready() -> void:
	layer = 45
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group(&"menus")
	_build()
	_root.visible = false
	Stats.changed.connect(_refresh)
	GameState.currency_changed.connect(func(_c): _refresh())

func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	# E opened it, so E closes it too (playtest 4); like Esc it backs out one page.
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed(&"interact"):
		back()
	get_viewport().set_input_as_handled()  # nothing else reacts to keys (T, I, E)

func _process(_delta: float) -> void:
	if is_open and not (is_instance_valid(_fragment) and _fragment.is_inside_tree()):
		close()  # the room is gone: never stay paused

## `fragment` is the checkpoint.gd node being rested at. False if the menu
## can't open now (no living player, or the task menu is up).
func open(fragment: Node) -> bool:
	var player := get_tree().get_first_node_in_group(&"player")
	if is_open or TaskMenu.is_open or player == null or player.get("dead"):
		return false
	if InventoryMenu.is_open:
		InventoryMenu.close()
	_fragment = fragment
	fragment_id = fragment.id
	_title.text = fragment.display_name.to_upper() if fragment.display_name != "" else "FRAGMENT OF LIGHT"
	is_open = true
	_root.visible = true
	get_tree().paused = true
	show_page(MAIN)
	return true

func close() -> void:
	if not is_open:
		return
	is_open = false
	staged.clear()
	_fragment = null
	fragment_id = &""
	_root.visible = false
	get_viewport().gui_release_focus()
	get_tree().paused = false
	# Presses from before or during the menu mustn't turn into a roll or attack.
	get_tree().call_group(&"player", &"drop_input")

## Esc: sub-page -> main page -> closed.
func back() -> void:
	if page == MAIN:
		close()
	else:
		show_page(MAIN)

func show_page(id: StringName) -> void:
	page = id
	staged.clear()
	for p in _pages:
		_pages[p].root.visible = p == id
	var on_show: Callable = _pages[id].on_show
	if on_show.is_valid():
		on_show.call()
	_focus_first(_pages[id].root)

# --- leveling --------------------------------------------------------------

func staged_points() -> int:
	var n := 0
	for a in staged:
		n += staged[a]
	return n

func can_afford(points: int) -> bool:
	return Stats.level_up_cost(points) <= GameState.currency

## Add (+1) or take back (-1) one staged point. False if there's nothing to
## take back or the currency doesn't cover one more.
func stage(attr: StringName, step: int) -> bool:
	var n: int = staged.get(attr, 0) + step
	if n < 0 or (step > 0 and not can_afford(staged_points() + step)):
		return false
	if n == 0:
		staged.erase(attr)
	else:
		staged[attr] = n
	_refresh()
	return true

## Pay for the staged points, apply them and save. False, changing nothing,
## if none are staged or the currency doesn't cover them.
func confirm() -> bool:
	var n := staged_points()
	if n == 0 or not can_afford(n):
		return false
	var points := staged.duplicate()
	var cost := Stats.level_up_cost(n)
	staged.clear()
	GameState.currency -= cost
	Stats.level_up(points)
	SaveSystem.save_game()
	return true

func _refresh() -> void:
	if not is_open or page != LEVEL_UP:
		return
	var n := staged_points()
	var cost := Stats.level_up_cost(n)
	var affordable := can_afford(n)
	_level_label.text = "Level %d" % Stats.level + ("  →  %d" % (Stats.level + n) if n else "")
	_currency_label.text = "Currency %d" % GameState.currency \
			+ ("  →  %d" % (GameState.currency - cost) if n else "")
	_currency_label.modulate = Color.WHITE if affordable else RED
	_cost_label.text = "Next level costs %d      Staged: %d" % [Stats.cost_at(Stats.level + n), cost]
	var more := can_afford(n + 1)
	for a in _rows:
		var row: Dictionary = _rows[a]
		var pts: int = staged.get(a, 0)
		row.value.text = str(Stats.attributes[a] + pts)
		row.value.modulate = GOLD if pts else Color.WHITE
		row.now.text = Stats.effect_text(a)
		row.after.text = "→  " + Stats.effect_text(a, staged) if pts else ""
		row.minus.disabled = pts == 0
		row.plus.disabled = not more
	var w: Resource = Inventory.active_weapon()
	_weapon_label.text = "%s: light %s, heavy %s" % [w.display_name, _damage_text(w, false), _damage_text(w, true)]
	var load_now := Inventory.load_text()
	var load_after := Inventory.load_text(staged)
	_load_label.text = "Equip load " + load_now + ("" if load_after == load_now else "  →  " + load_after)
	var tier_changes: bool = Inventory.tier_for(Inventory.equip_weight() / Stats.equip_load_capacity(staged)).id \
			!= Inventory.load_tier().id
	_load_label.modulate = GOLD if tier_changes else DIM
	_confirm_btn.disabled = n == 0 or not affordable

func _show_info(attr: StringName) -> void:
	_info_label.text = "%s: %s" % [Stats.ATTRIBUTES[attr], Stats.ATTRIBUTE_INFO[attr]]

func _damage_text(weapon: Resource, heavy: bool) -> String:
	var now := "%.1f" % Stats.weapon_damage(weapon, heavy)
	var after := "%.1f" % Stats.weapon_damage(weapon, heavy, staged)
	return now if now == after else "%s → %s" % [now, after]

# --- travel ----------------------------------------------------------------

## Rest at another discovered Fragment. False, with the menu still open, if
## `id` is this one or can't be travelled to.
func travel(id: StringName) -> bool:
	if not is_open or id == fragment_id or id not in GameState.travel_destinations():
		return false
	close()  # unpauses; the room changes before it runs another frame
	return GameState.travel_to_fragment(id)

func _on_travel_shown() -> void:
	_travel_dev_btn.visible = DevMode.enabled
	for row in _travel_list.get_children():
		row.free()  # not queue_free: focus could land on a dying button
	var others := 0
	for id: StringName in GameState.travel_destinations():
		var here := id == fragment_id
		var fragment_name: String = GameState.FRAGMENTS.ALL[id].name
		var b := _button(fragment_name + ("  (you are here)" if here else ""), travel.bind(id))
		b.disabled = here
		_travel_list.add_child(b)
		others += int(not here)
	_travel_hint.text = "Travelling rests you there: enemies return." if others \
			else "Rest at other Fragments to travel to them."

## TESTING ONLY (dev mode).
func _dev_unlock_fragments() -> void:
	for id in GameState.FRAGMENTS.ALL:
		GameState.discovered_fragments[id] = true
	show_page(TRAVEL)

# --- UI construction -------------------------------------------------------

func _build() -> void:
	var theme := Theme.new()
	theme.default_font_size = FONT_SIZE

	_root = Control.new()
	_root.theme = theme
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	panel.add_child(margin)
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 6)
	margin.add_child(_content)

	var header := HBoxContainer.new()
	_content.add_child(header)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 12)
	header.add_child(_title)
	header.add_child(_spacer())
	var hint := Label.new()
	hint.text = "    E / Esc to go back"
	hint.modulate = DIM
	header.add_child(hint)

	_add_page(MAIN, _build_main())
	_add_page(LEVEL_UP, _build_level_up(), _on_level_up_shown)
	_add_page(TRAVEL, _build_travel(), _on_travel_shown)

## `on_show` runs each time the page opens, before it takes focus.
func _add_page(id: StringName, control: Control, on_show: Callable = Callable()) -> void:
	control.visible = false
	_content.add_child(control)
	_pages[id] = {"root": control, "on_show": on_show}

func _build_main() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.add_child(_button("Level Up", show_page.bind(LEVEL_UP)))
	_travel_btn = _button("Travel", show_page.bind(TRAVEL))
	box.add_child(_travel_btn)
	box.add_child(_button("Leave", close))
	return box

func _build_level_up() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var top := HBoxContainer.new()
	box.add_child(top)
	_level_label = Label.new()
	top.add_child(_level_label)
	top.add_child(_spacer())
	_currency_label = Label.new()
	top.add_child(_currency_label)

	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 3)
	box.add_child(grid)
	for a: StringName in Stats.ATTRIBUTES:
		var row := {}
		var name_cell := _cell(Stats.ATTRIBUTES[a], 70)
		name_cell.mouse_filter = Control.MOUSE_FILTER_PASS
		name_cell.mouse_entered.connect(_show_info.bind(a))
		grid.add_child(name_cell)
		row.minus = _button("-", stage.bind(a, -1))
		row.value = _cell("", 24)
		row.value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.plus = _button("+", stage.bind(a, 1))
		row.now = _cell("", 115)
		row.after = _cell("", 125)
		row.after.add_theme_color_override("font_color", GOLD)
		for b: Button in [row.minus, row.plus]:
			b.custom_minimum_size = Vector2(22, 0)
			b.mouse_entered.connect(_show_info.bind(a))
			b.focus_entered.connect(_show_info.bind(a))
		for key in ["minus", "value", "plus", "now", "after"]:
			grid.add_child(row[key])
		_rows[a] = row

	_info_label = Label.new()
	_info_label.add_theme_font_size_override("font_size", 10)
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_label.custom_minimum_size = Vector2(400, 0)
	box.add_child(_info_label)
	_weapon_label = Label.new()
	_weapon_label.modulate = DIM
	box.add_child(_weapon_label)
	_load_label = Label.new()
	_load_label.modulate = DIM
	box.add_child(_load_label)
	_cost_label = Label.new()
	box.add_child(_cost_label)

	var actions := HBoxContainer.new()
	box.add_child(actions)
	_confirm_btn = _button("Confirm", confirm)
	actions.add_child(_confirm_btn)
	actions.add_child(_button("Cancel", back))
	actions.add_child(_spacer())
	_dev_btn = _button("DEV: +1000 currency", func(): GameState.currency += 1000)
	actions.add_child(_dev_btn)
	return box

func _build_travel() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_travel_list = VBoxContainer.new()
	_travel_list.add_theme_constant_override("separation", 4)
	box.add_child(_travel_list)
	_travel_hint = Label.new()
	_travel_hint.modulate = DIM
	box.add_child(_travel_hint)
	var actions := HBoxContainer.new()
	box.add_child(actions)
	actions.add_child(_button("Back", back))
	actions.add_child(_spacer())
	_travel_dev_btn = _button("DEV: unlock all Fragments", _dev_unlock_fragments)
	actions.add_child(_travel_dev_btn)
	return box

func _on_level_up_shown() -> void:
	_dev_btn.visible = DevMode.enabled
	_show_info(Stats.ATTRIBUTES.keys()[0])
	_refresh()

func _button(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	if on_press.is_valid():
		b.pressed.connect(on_press)
	return b

func _cell(text: String, width: float) -> Label:
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(width, 0)
	return l

func _spacer() -> Control:
	var s := Control.new()
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return s

## Keyboard starts on the page's first usable button.
func _focus_first(node: Control) -> void:
	for b: Button in node.find_children("*", "Button", true, false):
		if not b.disabled and b.is_visible_in_tree():
			b.grab_focus()
			return
