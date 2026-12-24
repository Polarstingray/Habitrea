extends CanvasLayer
## Task menu (design doc §4, §10). T toggles it in any room; Esc also closes.
## Pauses the game while open. Two pages:
##  - List: a filter bar (status / kind / rank / title search, remembered in
##    the save), the filtered tasks with Done / Fail / Edit / Delete, and a
##    form to add or edit one. Regular tasks get a schedule row: Daily (every
##    n days), Weekly (a 7-day strip) or Monthly (a 31-day grid).
##  - Game: game-progress options (reset save; tasks are kept), and dev-mode
##    shortcuts for task buffs and penalties.
##  - Calendar: a week or month view of which regular tasks are due each day
##    and which were done (+) or missed (x); "o" is still to do.
## A toast (shown even with the menu closed) reports automatic fails.
## Logic lives in the `Tasks` autoload; this is only UI.

const FONT_SIZE := 9
const SCHED_TYPES := ["daily", "weekly", "monthly"]
const SCHED_NAMES := ["Daily", "Weekly", "Monthly"]
const DONE_COLOR := Color(0.5, 1, 0.5)
const MISS_COLOR := Color(1, 0.45, 0.45)
const TODAY_COLOR := Color(1, 0.9, 0.5)

var is_open: bool = false

var _root: Control
var _list_page: VBoxContainer
var _cal_page: VBoxContainer
var _list_tab: Button
var _cal_tab: Button
var _game_tab: Button
var _game_page: VBoxContainer
var _dev_box: HBoxContainer
## Options (Settings autoload), on the Game page.
var _opt_face: CheckBox
var _opt_lookahead: CheckBox
var _opt_framing: CheckBox
var _opt_smoothing: OptionButton
var _opt_zoom: OptionButton
var _opt_sfx: OptionButton
var _opt_ambience: OptionButton
var _reset_dialog: ConfirmationDialog
var _list: VBoxContainer
var _empty: Label
var _feedback: Label
var _feedback_tween: Tween
var _toast: Label
var _toast_tween: Tween

# filter bar
var _f_status: OptionButton
var _f_kind: OptionButton
var _f_rank: OptionButton
var _f_text: LineEdit

# add / edit form
var _title_edit: LineEdit
var _kind_opt: OptionButton
var _rank_opt: OptionButton
var _cat_opt: OptionButton  ## item 0 = "pick one" (refused on submit), then Tasks.CATEGORIES in order
var _add_btn: Button
var _cancel_btn: Button
var _editing = null  ## the task being edited, or null
var _sched_row: HBoxContainer
var _sched_type: OptionButton
var _daily_box: HBoxContainer
var _every_n: SpinBox
var _weekly_box: HBoxContainer
var _week_toggles: Array[Button] = []
var _monthly_box: GridContainer
var _month_toggles: Array[Button] = []

# calendar
var _cal_month_mode: bool = false
var _cal_anchor: String = ""
var _cal_label: Label
var _cal_week_btn: Button
var _cal_month_btn: Button
var _cal_body: Control

func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_root.visible = false
	Tasks.changed.connect(_refresh)
	Tasks.task_completed.connect(_on_completed)
	Tasks.task_failed.connect(func(t): _flash("-%d  %s   %s for %s" % [Tasks.PENALTY[t.rank], t.title,
		Tasks.penalty_text(t), Stats.time_text(Tasks.penalty_seconds(t))], MISS_COLOR))
	Tasks.missed_summary.connect(_on_missed)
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
	if FragmentMenu.is_open or (player and player.get("dead")):
		return
	is_open = true
	_root.visible = true
	get_tree().paused = true
	_dev_box.visible = DevMode.enabled
	_sync_options()
	Tasks.check_missed()
	_sync_filter_widgets()
	_refresh()
	_title_edit.grab_focus()

func close() -> void:
	is_open = false
	_root.visible = false
	_end_edit()
	# Drop focus so Space/Enter don't press a hidden button later.
	get_viewport().gui_release_focus()
	get_tree().paused = false

# --- UI construction -------------------------------------------------------

func _build() -> void:
	var theme := Theme.new()
	theme.default_font_size = FONT_SIZE

	_toast = Label.new()
	_toast.theme = theme
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.position = Vector2(-150, 6)
	_toast.size = Vector2(300, 14)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_theme_color_override("font_color", MISS_COLOR)
	_toast.add_theme_color_override("font_outline_color", Color.BLACK)
	_toast.add_theme_constant_override("outline_size", 3)
	_toast.modulate.a = 0.0
	add_child(_toast)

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
	panel.custom_minimum_size = Vector2(608, 340)
	center.add_child(panel)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 6)
	panel.add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	margin.add_child(col)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 4)
	col.add_child(header)
	var title := Label.new()
	title.text = "TASKS"
	title.add_theme_font_size_override("font_size", 12)
	header.add_child(title)
	var tabs := ButtonGroup.new()
	_list_tab = _toggle_button("List", tabs, true)
	_list_tab.pressed.connect(_show_page.bind(0))
	header.add_child(_list_tab)
	_cal_tab = _toggle_button("Calendar", tabs, false)
	_cal_tab.pressed.connect(_show_page.bind(1))
	header.add_child(_cal_tab)
	_game_tab = _toggle_button("Game", tabs, false)
	_game_tab.pressed.connect(_show_page.bind(2))
	header.add_child(_game_tab)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var hint := Label.new()
	hint.text = "T / Esc to close"
	hint.modulate = Color(1, 1, 1, 0.5)
	header.add_child(hint)

	_list_page = VBoxContainer.new()
	_list_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list_page.add_theme_constant_override("separation", 4)
	col.add_child(_list_page)
	_build_list_page()

	_cal_page = VBoxContainer.new()
	_cal_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_cal_page.add_theme_constant_override("separation", 4)
	_cal_page.visible = false
	col.add_child(_cal_page)
	_build_calendar_page()

	_game_page = VBoxContainer.new()
	_game_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_game_page.add_theme_constant_override("separation", 6)
	_game_page.visible = false
	col.add_child(_game_page)
	_build_game_page()

	_feedback = Label.new()
	_feedback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feedback.modulate.a = 0.0
	col.add_child(_feedback)

func _build_list_page() -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 4)
	_list_page.add_child(bar)
	var show := Label.new()
	show.text = "Show"
	bar.add_child(show)
	_f_status = _make_option(Tasks.STATUS_NAMES, 0)
	_f_status.item_selected.connect(func(_i): _on_filter_changed())
	bar.add_child(_f_status)
	_f_kind = _make_option(["Any kind"] + Tasks.KIND_NAMES, 0)
	_f_kind.item_selected.connect(func(_i): _on_filter_changed())
	bar.add_child(_f_kind)
	_f_rank = _make_option(["Any rank"] + Tasks.RANK_NAMES, 0)
	_f_rank.item_selected.connect(func(_i): _on_filter_changed())
	bar.add_child(_f_rank)
	_f_text = LineEdit.new()
	_f_text.placeholder_text = "Search..."
	_f_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_f_text.text_changed.connect(func(_t): _on_filter_changed())
	bar.add_child(_f_text)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list_page.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 2)
	scroll.add_child(_list)

	_empty = Label.new()
	_empty.modulate = Color(1, 1, 1, 0.5)
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD
	_list.add_child(_empty)

	_list_page.add_child(HSeparator.new())

	var form := HBoxContainer.new()
	form.add_theme_constant_override("separation", 4)
	_list_page.add_child(form)

	_title_edit = LineEdit.new()
	_title_edit.placeholder_text = "New task..."
	_title_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_edit.max_length = 60
	_title_edit.text_submitted.connect(func(_t): _on_submit())
	form.add_child(_title_edit)

	_kind_opt = _make_option(Tasks.KIND_NAMES, Tasks.Kind.TODO)
	_kind_opt.item_selected.connect(func(_i): _update_sched_visibility())
	form.add_child(_kind_opt)
	_rank_opt = _make_option(Tasks.RANK_NAMES, Tasks.Rank.EASY)
	form.add_child(_rank_opt)

	var cats := ["Category..."]
	for c in Tasks.CATEGORIES.values():
		cats.append("%s (%s)" % [c.name, Stats.ATTRIBUTES[c.attribute]])
	_cat_opt = _make_option(cats, 0)
	_cat_opt.tooltip_text = "Every task needs one. Completing the task raises this attribute for a while, failing lowers it."
	form.add_child(_cat_opt)

	_add_btn = Button.new()
	_add_btn.text = "Add"
	_add_btn.pressed.connect(_on_submit)
	form.add_child(_add_btn)
	_cancel_btn = Button.new()
	_cancel_btn.text = "Cancel"
	_cancel_btn.visible = false
	_cancel_btn.pressed.connect(_end_edit)
	form.add_child(_cancel_btn)

	# Schedule row (Regular only).
	_sched_row = HBoxContainer.new()
	_sched_row.add_theme_constant_override("separation", 4)
	_list_page.add_child(_sched_row)
	var rep := Label.new()
	rep.text = "Repeats"
	_sched_row.add_child(rep)
	_sched_type = _make_option(SCHED_NAMES, 0)
	_sched_type.item_selected.connect(func(_i): _update_sched_visibility())
	_sched_row.add_child(_sched_type)

	_daily_box = HBoxContainer.new()
	_sched_row.add_child(_daily_box)
	var every := Label.new()
	every.text = "every"
	_daily_box.add_child(every)
	_every_n = SpinBox.new()
	_every_n.min_value = 1
	_every_n.max_value = 365
	_every_n.value = 1
	_daily_box.add_child(_every_n)
	var days := Label.new()
	days.text = "day(s), from today"
	_daily_box.add_child(days)

	_weekly_box = HBoxContainer.new()
	_weekly_box.add_theme_constant_override("separation", 2)
	_sched_row.add_child(_weekly_box)
	for i in 7:
		var b := _toggle_button(Tasks.WEEKDAY_NAMES[i], null, false)
		b.custom_minimum_size.x = 30
		_week_toggles.append(b)
		_weekly_box.add_child(b)

	_monthly_box = GridContainer.new()
	_monthly_box.columns = 16
	_monthly_box.add_theme_constant_override("h_separation", 1)
	_monthly_box.add_theme_constant_override("v_separation", 1)
	_sched_row.add_child(_monthly_box)
	for d in range(1, 32):
		var b := _toggle_button(str(d), null, false)
		b.custom_minimum_size = Vector2(19, 0)
		b.tooltip_text = "Day %d%s" % [d, " (or the month's last day)" if d > 28 else ""]
		_month_toggles.append(b)
		_monthly_box.add_child(b)
	_update_sched_visibility()

func _build_calendar_page() -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 4)
	_cal_page.add_child(bar)
	var group := ButtonGroup.new()
	_cal_week_btn = _toggle_button("Week", group, true)
	_cal_week_btn.pressed.connect(func(): _cal_month_mode = false; _refresh_calendar())
	bar.add_child(_cal_week_btn)
	_cal_month_btn = _toggle_button("Month", group, false)
	_cal_month_btn.pressed.connect(func(): _cal_month_mode = true; _refresh_calendar())
	bar.add_child(_cal_month_btn)
	var prev := Button.new()
	prev.text = "<"
	prev.pressed.connect(_cal_step.bind(-1))
	bar.add_child(prev)
	_cal_label = Label.new()
	_cal_label.custom_minimum_size.x = 130
	_cal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bar.add_child(_cal_label)
	var next := Button.new()
	next.text = ">"
	next.pressed.connect(_cal_step.bind(1))
	bar.add_child(next)
	var today := Button.new()
	today.text = "Today"
	today.pressed.connect(func(): _cal_anchor = Tasks.today(); _refresh_calendar())
	bar.add_child(today)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)
	var legend := Label.new()
	legend.text = "+ done   x missed   o to do"
	legend.modulate = Color(1, 1, 1, 0.6)
	bar.add_child(legend)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_cal_page.add_child(scroll)
	_cal_body = MarginContainer.new()
	_cal_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_cal_body)

func _make_option(names: Array, selected: int) -> OptionButton:
	var opt := OptionButton.new()
	for i in names.size():
		opt.add_item(names[i], i)
	opt.select(selected)
	return opt

func _toggle_button(text: String, group: ButtonGroup, pressed: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.button_group = group
	b.button_pressed = pressed
	return b

# --- Game page ---------------------------------------------------------------

func _build_game_page() -> void:
	_build_options()
	_game_page.add_child(HSeparator.new())
	var info := Label.new()
	info.text = "Reset game progress: currency, levels, buffs and penalties, checkpoint, Fragments found, Health Shards, items,\npickups, beaten bosses, broken levers and the lost-currency drop. Your tasks are kept."
	_game_page.add_child(info)
	var btn := Button.new()
	btn.text = "Reset game progress"
	btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	btn.add_theme_color_override("font_color", MISS_COLOR)
	_game_page.add_child(btn)
	_dev_box = HBoxContainer.new()
	_dev_box.visible = false
	_game_page.add_child(_dev_box)
	_dev_button("DEV: all task buffs", Tasks.dev_apply_effects.bind(true))
	_dev_button("DEV: all task penalties", Tasks.dev_apply_effects.bind(false))
	_dev_button("DEV: all timers to 10 s", func():
		for e in Stats.timed_effects():
			Stats.extend_modifiers(e.source, 0.0, 10.0))
	_reset_dialog = ConfirmationDialog.new()
	_reset_dialog.title = "Reset game progress?"
	_reset_dialog.dialog_text = "All game progress is lost and the game restarts\nfrom the beginning. Your tasks are kept."
	_reset_dialog.ok_button_text = "Reset"
	_reset_dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	_reset_dialog.confirmed.connect(_on_reset_confirmed)
	add_child(_reset_dialog)
	btn.pressed.connect(func(): _reset_dialog.popup_centered())

## Playtest 4 (D2, D4): lock-on facing and the camera experiments.
func _build_options() -> void:
	var title := Label.new()
	title.text = "Options (saved separately, kept on reset)"
	_game_page.add_child(title)
	_opt_face = _option_check("Lock-on: face the target while walking (sprint to turn away)", "lock_face_target")
	_opt_lookahead = _option_check("Camera: look ahead where you move", "cam_lookahead")
	_opt_framing = _option_check("Camera: frame the locked-on target", "cam_lock_framing")
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = "Camera smoothing"
	row.add_child(l)
	_opt_smoothing = _make_option(Settings.SMOOTHING_NAMES, Settings.cam_smoothing)
	_opt_smoothing.item_selected.connect(func(i): Settings.set_option("cam_smoothing", i))
	row.add_child(_opt_smoothing)
	var l2 := Label.new()
	l2.text = "   Zoom"
	row.add_child(l2)
	_opt_zoom = _make_option(Settings.ZOOM_NAMES, Settings.cam_zoom)
	_opt_zoom.item_selected.connect(func(i): Settings.set_option("cam_zoom", i))
	row.add_child(_opt_zoom)
	_game_page.add_child(row)
	var sound_row := HBoxContainer.new()
	var l3 := Label.new()
	l3.text = "Sound effects"
	sound_row.add_child(l3)
	_opt_sfx = _make_option(Settings.SFX_VOLUME_NAMES, Settings.sfx_volume)
	_opt_sfx.item_selected.connect(func(i): Settings.set_option("sfx_volume", i))
	sound_row.add_child(_opt_sfx)
	var l4 := Label.new()
	l4.text = "   Ambience"
	sound_row.add_child(l4)
	_opt_ambience = _make_option(Settings.SFX_VOLUME_NAMES, Settings.ambience_volume)
	_opt_ambience.item_selected.connect(func(i): Settings.set_option("ambience_volume", i))
	sound_row.add_child(_opt_ambience)
	_game_page.add_child(sound_row)

func _option_check(text: String, key: String) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = Settings.get(key)
	c.toggled.connect(func(on): Settings.set_option(key, on))
	_game_page.add_child(c)
	return c

## Show the saved values (the file may have loaded after the page was built).
func _sync_options() -> void:
	_opt_face.set_pressed_no_signal(Settings.lock_face_target)
	_opt_lookahead.set_pressed_no_signal(Settings.cam_lookahead)
	_opt_framing.set_pressed_no_signal(Settings.cam_lock_framing)
	_opt_smoothing.select(Settings.cam_smoothing)
	_opt_zoom.select(Settings.cam_zoom)
	_opt_sfx.select(Settings.sfx_volume)
	_opt_ambience.select(Settings.ambience_volume)

func _dev_button(text: String, call: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.pressed.connect(call)
	_dev_box.add_child(b)

func _on_reset_confirmed() -> void:
	close()
	SaveSystem.reset_progress()

# --- List page ---------------------------------------------------------------

## 0 = List, 1 = Calendar, 2 = Game.
func _show_page(page: int) -> void:
	var calendar := page == 1
	_list_page.visible = page == 0
	_cal_page.visible = calendar
	_game_page.visible = page == 2
	if calendar:
		if _cal_anchor == "":
			_cal_anchor = Tasks.today()
		_refresh_calendar()

func _sync_filter_widgets() -> void:
	var f: Dictionary = Tasks.filter
	_f_status.select(maxi(Tasks.STATUS_FILTERS.find(f.get("status", "default")), 0))
	_f_kind.select(int(f.get("kind", -1)) + 1)
	_f_rank.select(int(f.get("rank", -1)) + 1)
	if _f_text.text != f.get("text", ""):
		_f_text.text = f.get("text", "")

func _on_filter_changed() -> void:
	Tasks.set_filter({
		"status": Tasks.STATUS_FILTERS[_f_status.selected],
		"kind": _f_kind.selected - 1,
		"rank": _f_rank.selected - 1,
		"text": _f_text.text,
	})

func _update_sched_visibility() -> void:
	_sched_row.visible = _kind_opt.get_selected_id() == Tasks.Kind.REGULAR
	var type: String = SCHED_TYPES[_sched_type.selected]
	_daily_box.visible = type == "daily"
	_weekly_box.visible = type == "weekly"
	_monthly_box.visible = type == "monthly"

## The schedule set in the form, or {} if it's incomplete (no days picked).
func _form_schedule() -> Dictionary:
	match SCHED_TYPES[_sched_type.selected]:
		"weekly":
			var days := []
			for i in 7:
				if _week_toggles[i].button_pressed:
					days.append(i)
			return {} if days.is_empty() else {"type": "weekly", "weekdays": days}
		"monthly":
			var days := []
			for i in 31:
				if _month_toggles[i].button_pressed:
					days.append(i + 1)
			return {} if days.is_empty() else {"type": "monthly", "days": days}
	var start := Tasks.today()
	if _editing != null and _editing.get("schedule", {}).get("type", "") == "daily":
		start = _editing.schedule.get("start", start)  # keep the rhythm when editing
	return Tasks.daily_schedule(int(_every_n.value), start)

func _on_submit() -> void:
	var text := _title_edit.text.strip_edges()
	if text.is_empty():
		_flash("Give the task a name first.", Color(1, 0.8, 0.4))
		_title_edit.grab_focus()
		return
	var kind: int = _kind_opt.get_selected_id()
	var schedule := {}
	if kind == Tasks.Kind.REGULAR:
		schedule = _form_schedule()
		if schedule.is_empty():
			_flash("Pick at least one day for the schedule.", Color(1, 0.8, 0.4))
			return
	if _cat_opt.selected <= 0:
		_flash("Pick a category: it decides which stat the task buffs.", Color(1, 0.8, 0.4))
		_cat_opt.grab_focus()
		return
	var cat: StringName = Tasks.CATEGORIES.keys()[_cat_opt.selected - 1]
	if _editing != null:
		Tasks.update_task(_editing, text, kind, _rank_opt.get_selected_id(), cat, schedule)
		_flash("Saved  " + text, Color(0.8, 0.9, 1.0))
		_end_edit()
	else:
		Tasks.add_task(text, kind, _rank_opt.get_selected_id(), cat, schedule)
		_title_edit.clear()
	_title_edit.grab_focus()

## Fill the form with `t` to edit it.
func _begin_edit(t: Dictionary) -> void:
	_editing = t
	_title_edit.text = t.title
	_kind_opt.select(t.kind)
	_rank_opt.select(t.rank)
	_cat_opt.select(Tasks.CATEGORIES.keys().find(t.category) + 1)
	_set_form_schedule(t.get("schedule", {}))
	_add_btn.text = "Save"
	_cancel_btn.visible = true
	_update_sched_visibility()
	_title_edit.grab_focus()

func _end_edit() -> void:
	_editing = null
	if _add_btn == null:
		return
	_add_btn.text = "Add"
	_cancel_btn.visible = false
	_title_edit.clear()
	_cat_opt.select(0)
	_set_form_schedule({})
	_update_sched_visibility()

func _set_form_schedule(s: Dictionary) -> void:
	var type: String = s.get("type", "daily")
	_sched_type.select(maxi(SCHED_TYPES.find(type), 0))
	_every_n.value = int(s.get("every_n", 1)) if type == "daily" else 1
	var wd: Array = s.get("weekdays", [])
	for i in 7:
		_week_toggles[i].button_pressed = wd.has(i)
	var md: Array = s.get("days", [])
	for i in 31:
		_month_toggles[i].button_pressed = md.has(i + 1)

func _refresh() -> void:
	if _list == null:
		return
	for child in _list.get_children():
		if child != _empty:
			child.queue_free()
	var shown := Tasks.filtered()
	_empty.visible = shown.is_empty()
	_empty.text = "No tasks yet. Add one below: finishing it earns currency and buffs its category's stat." if Tasks.tasks.is_empty() \
		else "Nothing matches this filter (%d task(s) hidden)." % Tasks.tasks.size()
	for t in shown:
		_list.add_child(_make_row(t))
	if _cal_page and _cal_page.visible:
		_refresh_calendar()

func _make_row(t: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	var actionable := Tasks.is_actionable(t)

	var name_label := Label.new()
	var tag := ""
	if Tasks.is_done(t):
		tag = "[done] "
	elif t.kind == Tasks.Kind.REGULAR and Tasks.is_overdue(t) and not actionable:
		tag = "[missed] "
	elif t.kind == Tasks.Kind.REGULAR and not Tasks.is_due(t, Tasks.today()):
		tag = "[not today] "
	name_label.text = tag + t.title
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if not actionable:
		name_label.modulate = Color(1, 1, 1, 0.45)
	elif Tasks.is_overdue(t):
		name_label.add_theme_color_override("font_color", MISS_COLOR)
	row.add_child(name_label)

	var meta := Label.new()
	var cat: String = Tasks.CATEGORIES[t.category].name if t.category != &"" else ""
	if t.has("old_category"):
		cat = "was \"%s\"" % t.old_category
	elif t.category == &"":
		cat = "no category"
	var kind_text: String = Tasks.schedule_text(t) if t.kind == Tasks.Kind.REGULAR else Tasks.KIND_NAMES[t.kind]
	meta.text = "%s · %s%s" % [kind_text, Tasks.RANK_NAMES[t.rank], (" · " + cat) if not cat.is_empty() else ""]
	meta.modulate = Color(1, 1, 1, 0.6)
	meta.custom_minimum_size.x = 150
	meta.tooltip_text = meta.text
	if t.category == &"":
		meta.tooltip_text += "\nNo buff or penalty until it has a category. Edit the task to pick one."
		meta.add_theme_color_override("font_color", Color(1, 0.8, 0.4))
	meta.mouse_filter = Control.MOUSE_FILTER_PASS
	meta.clip_text = true
	meta.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(meta)

	if t.streak > 0:
		var streak := Label.new()
		streak.text = "x%d" % t.streak
		streak.tooltip_text = "Done %d due day%s in a row. Next time: +%d%% currency and buff time." % [
			t.streak, "" if t.streak == 1 else "s", roundi(Tasks.streak_bonus(t.streak + 1) * 100.0)]
		streak.mouse_filter = Control.MOUSE_FILTER_PASS
		streak.add_theme_color_override("font_color", DONE_COLOR)
		row.add_child(streak)

	var stakes := Label.new()
	var next := Tasks.next_streak(t)
	stakes.text = "+%d / -%d" % [Tasks.reward(t, next), Tasks.PENALTY[t.rank]]
	stakes.tooltip_text = "Done: %s\nFail: %s" % [
		"%s for %s" % [Tasks.buff_text(t), Stats.time_text(Tasks.buff_seconds(t, next))] if t.category != &"" else "currency only",
		"%s for %s" % [Tasks.penalty_text(t), Stats.time_text(Tasks.penalty_seconds(t))] if t.category != &"" else "currency only"]
	stakes.mouse_filter = Control.MOUSE_FILTER_PASS
	stakes.custom_minimum_size.x = 48
	stakes.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	stakes.modulate = Color(1, 0.9, 0.5, 0.8)
	row.add_child(stakes)

	var done := Button.new()
	done.text = "+" if t.kind == Tasks.Kind.HABIT else "Done"
	done.disabled = not actionable
	done.pressed.connect(Tasks.complete_task.bind(t))
	row.add_child(done)

	var fail := Button.new()
	fail.text = "-" if t.kind == Tasks.Kind.HABIT else "Fail"
	fail.disabled = not actionable
	fail.pressed.connect(Tasks.fail_task.bind(t))
	row.add_child(fail)

	var edit := Button.new()
	edit.text = "Edit"
	edit.pressed.connect(_begin_edit.bind(t))
	row.add_child(edit)

	var del := Button.new()
	del.text = "x"
	del.tooltip_text = "Delete task (no reward or penalty)"
	del.pressed.connect(_delete.bind(t))
	row.add_child(del)
	return row

func _delete(t: Dictionary) -> void:
	if _editing == t:
		_end_edit()
	Tasks.remove_task(t)

# --- Calendar page -------------------------------------------------------------

func _cal_step(dir: int) -> void:
	if _cal_month_mode:
		var p := _cal_anchor.split("-")
		var y := int(p[0])
		var m := int(p[1]) + dir
		if m < 1:
			m = 12; y -= 1
		elif m > 12:
			m = 1; y += 1
		_cal_anchor = "%04d-%02d-01" % [y, m]
	else:
		_cal_anchor = Tasks.add_days(_cal_anchor, 7 * dir)
	_refresh_calendar()

## "+", "x" or "o" for task `t` on a day it's due; "" for a past day with no record.
func _mark(t: Dictionary, date: String) -> String:
	if Tasks.completed_on(t, date):
		return "+"
	if Tasks.missed_on(t, date):
		return "x"
	return "o" if date >= Tasks.today() else ""

func _regulars() -> Array:
	return Tasks.tasks.filter(func(t): return t.kind == Tasks.Kind.REGULAR)

func _refresh_calendar() -> void:
	if _cal_body == null:
		return
	if _cal_anchor == "":
		_cal_anchor = Tasks.today()
	_cal_week_btn.set_pressed_no_signal(not _cal_month_mode)
	_cal_month_btn.set_pressed_no_signal(_cal_month_mode)
	for c in _cal_body.get_children():
		c.queue_free()
	if _cal_month_mode:
		_build_month()
	else:
		_build_week()

func _build_week() -> void:
	var monday := Tasks.add_days(_cal_anchor, -Tasks.weekday(_cal_anchor))
	_cal_label.text = "Week of %s" % monday
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 3)
	_cal_body.add_child(cols)
	var regulars := _regulars()
	for i in 7:
		var date := Tasks.add_days(monday, i)
		var box := VBoxContainer.new()
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.custom_minimum_size.x = 80
		box.add_theme_constant_override("separation", 1)
		cols.add_child(box)
		var head := Label.new()
		head.text = "%s %d" % [Tasks.WEEKDAY_NAMES[i], int(date.split("-")[2])]
		if date == Tasks.today():
			head.add_theme_color_override("font_color", TODAY_COLOR)
			head.text += " (today)"
		box.add_child(head)
		box.add_child(HSeparator.new())
		var any := false
		for t in regulars:
			if not Tasks.is_due(t, date):
				continue
			any = true
			var mark := _mark(t, date)
			var l := Label.new()
			l.text = ("%s %s" % [mark, t.title]) if mark != "" else ("  " + t.title)
			l.clip_text = true
			l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			l.custom_minimum_size.x = 76
			l.tooltip_text = t.title
			l.mouse_filter = Control.MOUSE_FILTER_PASS
			if mark == "+":
				l.add_theme_color_override("font_color", DONE_COLOR)
			elif mark == "x":
				l.add_theme_color_override("font_color", MISS_COLOR)
			elif mark == "":
				l.modulate.a = 0.45
			box.add_child(l)
		if not any:
			var none := Label.new()
			none.text = "-"
			none.modulate.a = 0.35
			box.add_child(none)

func _build_month() -> void:
	var p := _cal_anchor.split("-")
	var y := int(p[0])
	var m := int(p[1])
	var first := "%04d-%02d-01" % [y, m]
	_cal_label.text = "%s %d" % [["January", "February", "March", "April", "May", "June", "July",
		"August", "September", "October", "November", "December"][m - 1], y]
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 2)
	grid.add_theme_constant_override("v_separation", 2)
	_cal_body.add_child(grid)
	for name in Tasks.WEEKDAY_NAMES:
		var h := Label.new()
		h.text = name
		h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		h.modulate.a = 0.6
		grid.add_child(h)
	for i in Tasks.weekday(first):
		grid.add_child(Control.new())
	var regulars := _regulars()
	for d in range(1, Tasks.days_in_month(y, m) + 1):
		var date := "%04d-%02d-%02d" % [y, m, d]
		var done := 0
		var missed := 0
		var todo := 0
		var names := PackedStringArray()
		for t in regulars:
			if not Tasks.is_due(t, date):
				continue
			var mark := _mark(t, date)
			match mark:
				"+": done += 1
				"x": missed += 1
				"o": todo += 1
			names.append(("%s %s" % [mark, t.title]) if mark != "" else t.title)
		var cell := Button.new()
		cell.custom_minimum_size = Vector2(82, 30)
		cell.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var counts := PackedStringArray()
		if done: counts.append("+%d" % done)
		if missed: counts.append("x%d" % missed)
		if todo: counts.append("o%d" % todo)
		cell.text = "%d\n%s" % [d, " ".join(counts)]
		cell.tooltip_text = "\n".join(names) if not names.is_empty() else "Nothing due"
		if date == Tasks.today():
			cell.add_theme_color_override("font_color", TODAY_COLOR)
		elif missed > 0:
			cell.add_theme_color_override("font_color", MISS_COLOR)
		elif done > 0 and todo == 0:
			cell.add_theme_color_override("font_color", DONE_COLOR)
		# Pressing a day opens its week.
		cell.pressed.connect(func(): _cal_anchor = date; _cal_month_mode = false; _refresh_calendar())
		grid.add_child(cell)

# --- Feedback ------------------------------------------------------------------

func _on_completed(t: Dictionary) -> void:
	var text := "+%d  %s" % [Tasks.reward(t, t.streak), t.title]
	if t.category != &"":
		text += "   %s for %s" % [Tasks.buff_text(t), Stats.time_text(Tasks.buff_seconds(t, t.streak))]
	_flash(text, DONE_COLOR)

func _on_missed(count: int, penalty: int) -> void:
	var text := "Missed %d task%s: -%d currency, stats lowered for a while" % [count, "" if count == 1 else "s", penalty]
	_flash(text, MISS_COLOR)
	_toast.text = text
	if _toast_tween:
		_toast_tween.kill()
	_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(4.0)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 1.0)

func _flash(text: String, color: Color) -> void:
	_feedback.text = text
	_feedback.add_theme_color_override("font_color", color)
	if _feedback_tween:
		_feedback_tween.kill()
	_feedback.modulate.a = 1.0
	_feedback_tween = create_tween()
	_feedback_tween.tween_interval(1.2)
	_feedback_tween.tween_property(_feedback, "modulate:a", 0.0, 0.6)
