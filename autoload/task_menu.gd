extends CanvasLayer
## Task menu (design doc §4, §10). T toggles it in any room; Esc also closes.
## Pauses the game while open. Lists tasks with Done / Fail / Delete and has
## a form to add one. Logic lives in the `Tasks` autoload; this is only UI.

const FONT_SIZE := 9

var is_open: bool = false

var _root: Control
var _list: VBoxContainer
var _empty: Label
var _title_edit: LineEdit
var _kind_opt: OptionButton
var _rank_opt: OptionButton
var _cat_edit: LineEdit
var _feedback: Label
var _feedback_tween: Tween

func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_root.visible = false
	Tasks.changed.connect(_refresh)
	Tasks.task_completed.connect(func(t): _flash("+%d  %s" % [Tasks.REWARD[t.rank], t.title], Color(0.5, 1, 0.5)))
	Tasks.task_failed.connect(func(t): _flash("-%d  %s" % [Tasks.PENALTY[t.rank], t.title], Color(1, 0.45, 0.45)))
	_refresh()

func _unhandled_input(event: InputEvent) -> void:
	# A focused LineEdit eats key presses, so typing "t" in a title never lands here.
	if event.is_action_pressed("task_menu") and not event.is_echo():
		toggle()
		get_viewport().set_input_as_handled()
	elif is_open and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()

func toggle() -> void:
	if is_open:
		close()
	else:
		open()

func open() -> void:
	# Pausing mid-death would stall the death screen's tweens but not its timer.
	var player := get_tree().get_first_node_in_group(&"player")
	if player and player.get("dead"):
		return
	is_open = true
	_root.visible = true
	get_tree().paused = true
	_refresh()
	_title_edit.grab_focus()

func close() -> void:
	is_open = false
	_root.visible = false
	# Drop focus so Space/Enter don't press a hidden button later.
	get_viewport().gui_release_focus()
	get_tree().paused = false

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
	_root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(480, 300)
	center.add_child(panel)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	panel.add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	margin.add_child(col)

	var header := HBoxContainer.new()
	col.add_child(header)
	var title := Label.new()
	title.text = "TASKS"
	title.add_theme_font_size_override("font_size", 12)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var hint := Label.new()
	hint.text = "T / Esc to close"
	hint.modulate = Color(1, 1, 1, 0.5)
	header.add_child(hint)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 2)
	scroll.add_child(_list)

	_empty = Label.new()
	_empty.text = "No tasks yet. Add one below: finishing it earns currency."
	_empty.modulate = Color(1, 1, 1, 0.5)
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD
	_list.add_child(_empty)

	_feedback = Label.new()
	_feedback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feedback.modulate.a = 0.0
	col.add_child(_feedback)

	col.add_child(HSeparator.new())

	var form := HBoxContainer.new()
	form.add_theme_constant_override("separation", 4)
	col.add_child(form)

	_title_edit = LineEdit.new()
	_title_edit.placeholder_text = "New task..."
	_title_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_edit.max_length = 60
	_title_edit.text_submitted.connect(func(_t): _on_add())
	form.add_child(_title_edit)

	_kind_opt = _make_option(Tasks.KIND_NAMES, Tasks.Kind.TODO)
	form.add_child(_kind_opt)
	_rank_opt = _make_option(Tasks.RANK_NAMES, Tasks.Rank.EASY)
	form.add_child(_rank_opt)

	_cat_edit = LineEdit.new()
	_cat_edit.placeholder_text = "Category"
	_cat_edit.custom_minimum_size.x = 70
	_cat_edit.max_length = 20
	_cat_edit.text_submitted.connect(func(_t): _on_add())
	form.add_child(_cat_edit)

	var add := Button.new()
	add.text = "Add"
	add.pressed.connect(_on_add)
	form.add_child(add)

func _make_option(names: Array, selected: int) -> OptionButton:
	var opt := OptionButton.new()
	for i in names.size():
		opt.add_item(names[i], i)
	opt.select(selected)
	return opt

# --- Behavior --------------------------------------------------------------

func _on_add() -> void:
	var text := _title_edit.text.strip_edges()
	if text.is_empty():
		_flash("Give the task a name first.", Color(1, 0.8, 0.4))
		_title_edit.grab_focus()
		return
	Tasks.add_task(text, _kind_opt.get_selected_id(), _rank_opt.get_selected_id(),
			StringName(_cat_edit.text.strip_edges()))
	_title_edit.clear()
	_title_edit.grab_focus()

func _refresh() -> void:
	if _list == null:
		return
	for child in _list.get_children():
		if child != _empty:
			child.queue_free()
	_empty.visible = Tasks.tasks.is_empty()
	for t in Tasks.tasks:
		_list.add_child(_make_row(t))

func _make_row(t: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var actionable := Tasks.is_actionable(t)

	var name_label := Label.new()
	name_label.text = ("[done] " if not actionable else "") + t.title
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if not actionable:
		name_label.modulate = Color(1, 1, 1, 0.45)
	row.add_child(name_label)

	var meta := Label.new()
	var cat := String(t.category)
	meta.text = "%s · %s%s" % [Tasks.KIND_NAMES[t.kind], Tasks.RANK_NAMES[t.rank],
			(" · " + cat) if not cat.is_empty() else ""]
	meta.modulate = Color(1, 1, 1, 0.6)
	row.add_child(meta)

	var stakes := Label.new()
	stakes.text = "+%d / -%d" % [Tasks.REWARD[t.rank], Tasks.PENALTY[t.rank]]
	stakes.custom_minimum_size.x = 50
	stakes.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	stakes.modulate = Color(1, 0.9, 0.5, 0.8)
	row.add_child(stakes)

	var done := Button.new()
	done.text = "Done"
	done.disabled = not actionable
	done.pressed.connect(Tasks.complete_task.bind(t))
	row.add_child(done)

	var fail := Button.new()
	fail.text = "Fail"
	fail.disabled = not actionable
	fail.pressed.connect(Tasks.fail_task.bind(t))
	row.add_child(fail)

	var del := Button.new()
	del.text = "x"
	del.tooltip_text = "Delete task (no reward or penalty)"
	del.pressed.connect(Tasks.remove_task.bind(t))
	row.add_child(del)
	return row

func _flash(text: String, color: Color) -> void:
	_feedback.text = text
	_feedback.add_theme_color_override("font_color", color)
	if _feedback_tween:
		_feedback_tween.kill()
	_feedback.modulate.a = 1.0
	_feedback_tween = create_tween()
	_feedback_tween.tween_interval(1.2)
	_feedback_tween.tween_property(_feedback, "modulate:a", 0.0, 0.6)
