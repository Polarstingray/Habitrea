extends SceneTree
## Headless checks for task buffs, penalties, streaks and categories
## (autoload/tasks.gd, stats.gd), their HUD / menu display, saves, migration.
##   HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_task_buffs.gd
## Refuses to run against the real save (it replaces tasks and progress).

var fails := 0
var date := "2026-03-02"  # a Monday
var tasks: Node
var stats: Node
var gs: Node
var saves: Node

func check(cond: bool, msg: String) -> void:
	if not cond:
		fails += 1
		print("FAIL: ", msg)
	else:
		print("ok: ", msg)

func near(a: float, b: float, tolerance: float = 0.01) -> bool:
	return absf(a - b) < tolerance

func frames(n: int) -> void:
	for i in n:
		await process_frame

func physics(n: int) -> void:
	for i in n:
		await physics_frame

func _initialize() -> void:
	_run.call_deferred()

func clear_tasks() -> void:
	tasks.load_from([], date)

func read_save() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(saves.SAVE_PATH))

func write_save(data: Dictionary) -> void:
	var f := FileAccess.open(saves.SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()

func _run() -> void:
	if not OS.has_environment("HABITREA_SAVE"):
		print("Set HABITREA_SAVE (e.g. user://test_save.json): this test replaces tasks and progress.")
		quit(2)
		return
	tasks = root.get_node("Tasks")
	stats = root.get_node("Stats")
	gs = root.get_node("GameState")
	saves = root.get_node("SaveSystem")
	if saves.SAVE_PATH == saves.DEFAULT_SAVE_PATH:
		print("HABITREA_SAVE points at the real save.")
		quit(2)
		return
	var inv_menu = root.get_node("InventoryMenu")
	var task_menu = root.get_node("TaskMenu")
	tasks.today_fn = func() -> String: return date
	clear_tasks()
	saves.reset_progress()
	change_scene_to_file("res://scenes/areas/test_room.tscn")
	await frames(6)
	var p = current_scene.get_node("Player")
	var hud = current_scene.find_children("*", "CanvasLayer", true, false).filter(func(n): return "_effects_box" in n)[0]
	var K = tasks.Kind
	var R = tasks.Rank
	var FIT := "task:fitness"
	var FIT_FAIL := "task_fail:fitness"

	# Categories.
	var attrs: Array = tasks.CATEGORIES.values().map(func(c): return c.attribute)
	check(attrs.size() == 6 and stats.ATTRIBUTES.keys().all(func(a): return attrs.count(a) == 1), "categories map 1:1 onto the attributes")

	# Completing: currency + buff; the same category adds time, not strength.
	stats.set_physics_process(false)  # exact timers for the arithmetic below
	var run: Dictionary = tasks.add_task("Morning run", K.TODO, R.EASY, &"fitness")
	check(read_save().tasks[0].title == "Morning run", "tasks are stored in the HABITREA_SAVE file")
	gs.currency = 100
	tasks.complete_task(run)
	check(gs.currency == 110, "easy task pays 10")
	check(stats.attribute(&"vitality") == 3.0 and stats.max_hp() == 24.0 and p.health.max_hp == 24.0, "Fitness: Vitality +2, 24 max HP")
	check(near(stats.time_left(FIT), 600.0), "easy buff lasts 10 min")
	tasks.complete_task(run)
	check(gs.currency == 110 and near(stats.time_left(FIT), 600.0), "a done todo can't be completed again")
	tasks.complete_task(tasks.add_task("Swim", K.TODO, R.HARD, &"fitness"))
	check(near(stats.time_left(FIT), 3000.0) and stats.max_hp() == 24.0, "second Fitness task: +40 min, same strength")
	check(stats.modifiers.size() == 1 and stats.timed_effects()[0].label == "Swim (Vitality +2)", "one buff, named after the latest task")
	tasks.complete_task(tasks.add_task("Dishes", K.HABIT, R.TRIVIAL, &"chores"))
	check(near(stats.max_stamina(), 24.5) and near(stats.time_left("task:chores"), 300.0) and near(stats.time_left(FIT), 3000.0), "Chores buff runs next to it")
	var minutes: Array = [0, 1, 2, 3, 4].map(func(r): return tasks.buff_seconds({"rank": r}, 0) / 60.0)
	check(minutes == [5.0, 10.0, 20.0, 40.0, 60.0], "buff minutes by rank 5/10/20/40/60")
	for i in 4:
		tasks.complete_task(tasks.add_task("Marathon", K.TODO, R.DEMON, &"fitness"))
	check(near(stats.time_left(FIT), 3 * 3600.0) and stats.max_hp() == 24.0, "stacking stops at 3 hours")
	var before: int = stats.modifiers.size()
	tasks.complete_task(tasks.add_task("Misc", K.TODO, R.MEDIUM))
	check(stats.modifiers.size() == before, "no category: currency only")
	for id in tasks.CATEGORIES:
		stats.reset()
		tasks.complete_task(tasks.add_task("x", K.TODO, R.EASY, id))
		var a: StringName = tasks.CATEGORIES[id].attribute
		check(stats.attribute(a) == 1.0 + tasks.CATEGORIES[id].points and stats.modifiers.size() == 1, "%s raises %s only" % [id, a])
	stats.reset()
	tasks.complete_task(tasks.add_task("x", K.TODO, R.EASY, &"habits"))
	check(stats.parry_frames() == 6, "Habits buff is worth a parry frame at Discipline 1")

	# Failing.
	stats.reset()
	gs.currency = 100
	var gym: Dictionary = tasks.add_task("Gym", K.HABIT, R.TRIVIAL, &"fitness")
	tasks.fail_task(gym)
	check(gs.currency == 90 and stats.max_hp() == 16.0 and near(stats.time_left(FIT_FAIL), 1200.0), "trivial fail: -10 currency, Vitality -2 for 20 min")
	tasks.fail_task(gym)
	check(near(stats.time_left(FIT_FAIL), 2400.0) and stats.attribute(&"vitality") == -1.0, "a second fail adds time, not strength")
	var pen: Array = [0, 1, 2, 3, 4].map(func(r): return tasks.penalty_seconds({"rank": r}) / 60.0)
	check(pen == [20.0, 16.0, 10.0, 6.0, 2.0], "penalty minutes fall with rank 20/16/10/6/2")
	for i in 12:
		tasks.fail_task(gym)
	check(near(stats.time_left(FIT_FAIL), 3 * 3600.0), "penalty time stops at 3 hours")
	stats.reset()
	gs.currency = 100
	tasks.fail_task(tasks.add_task("Loose", K.HABIT, R.DEMON))
	check(stats.timed_effects().is_empty() and gs.currency == 99, "old task without a category: currency only, no penalty")
	stats.add_modifier("task_fail:", &"vitality", -1.0)  # the floor check below still wants a second penalty

	# The floor.
	tasks.fail_task(gym)
	check(stats.attribute(&"vitality") == -2.0 and stats.max_hp() == 16.0 and p.health.max_hp == 16.0, "both penalties: max HP held at 80% (16)")
	for lv in [1, 2, 9, 19]:
		var base: float = stats.derived(&"max_hp", {&"vitality": lv}, false)
		stats.add_modifier("task_fail:probe", &"max_hp", 0.0, 0.1, 5.0)
		check(stats.max_hp({&"vitality": lv}) >= base * 0.8, "floor holds at Vitality %d" % (lv + 1))
		stats.remove_modifiers("task_fail:probe")
	stats.reset()
	stats.add_modifier("item:shard_of_sacrifice", &"vitality", -3.0, 1.0, 45.0)
	check(stats.max_hp() == 14.0, "an item's own cost may go below the floor")
	tasks.fail_task(gym)
	check(stats.max_hp() == 14.0, "a penalty then takes nothing more")

	# Timers: play only.
	stats.reset()
	tasks.complete_task(tasks.add_task("Read a very long book about gardens", K.TODO, R.EASY, &"fitness"))
	tasks.fail_task(gym)
	await frames(3)
	var shown: Array = hud._effect_labels.values().map(func(l): return l.text)
	check(shown.size() == 2 and shown[0].contains("Read a very long book") and shown[0].contains("Vitality +2") and shown[0].contains("10:00"), "HUD shows name, effect and time: %s" % [shown])
	check(shown[1].contains("Gym (Vitality -2)"), "HUD shows the penalty")
	check("Gym (Vitality -2)" in inv_menu._stats_text() and "Vitality +2" in inv_menu._stats_text(), "Stats tab shows both")
	stats.set_physics_process(true)
	var t0: float = stats.time_left(FIT)
	await physics(30)
	check(stats.time_left(FIT) < t0 - 0.3, "timer runs during play")
	task_menu.open()
	t0 = stats.time_left(FIT)
	await physics(30)
	check(task_menu.is_open and stats.time_left(FIT) == t0, "stops in the task menu")
	task_menu.close()
	inv_menu.open()
	t0 = stats.time_left(FIT)
	await physics(30)
	check(inv_menu.is_open and stats.time_left(FIT) == t0, "stops in the inventory")
	inv_menu.close()
	paused = true
	t0 = stats.time_left(FIT)
	await physics(30)
	check(stats.time_left(FIT) == t0, "stops while paused")
	paused = false

	# Save round trip, death, expiry.
	stats.set_physics_process(false)
	t0 = stats.time_left(FIT)
	saves.save_game()
	stats.reset()
	check(saves.load_game() and near(stats.time_left(FIT), t0, 0.05) and stats.time_left(FIT_FAIL) > 0.0, "time left survives a save")
	check(stats.timed_effects()[1].label == "Gym (Vitality -2)", "so does the name")
	stats.clear_item_buffs()
	check(stats.has_modifiers(FIT), "death and travel don't end task effects")
	task_menu._dev_box.get_child(2).pressed.emit()
	check(near(stats.time_left(FIT), 10.0) and near(stats.time_left(FIT_FAIL), 10.0), "dev: timers to 10 s")
	stats._physics_process(9.0)
	check(stats.has_modifiers(FIT), "still on at 1 s")
	stats._physics_process(1.5)
	check(stats.modifiers.is_empty() and stats.max_hp() == 20.0 and p.health.max_hp == 20.0, "both expire and max HP is back")
	await frames(2)
	check(hud._effect_labels.is_empty(), "HUD rows gone")

	# Streaks. Weekly Mon / Wed / Fri: days in between don't break it.
	clear_tasks()
	gs.currency = 1000
	var piano: Dictionary = tasks.add_task("Piano", K.REGULAR, R.HARD, &"study", {"type": "weekly", "weekdays": [0, 2, 4]})
	for d in ["2026-03-02", "2026-03-04", "2026-03-06"]:
		date = d
		tasks.check_missed()
		tasks.complete_task(piano)
	check(piano.streak == 3, "days off don't break a streak")
	check(gs.currency == 1000 + 60 + 63 + 66, "streak pays +5% per day after the first")
	check(near(stats.time_left("task:study"), 2400.0 * 3.15), "and lengthens the buff")
	check(near(tasks.streak_bonus(7), 0.30) and near(tasks.streak_bonus(400), 0.30) and tasks.streak_bonus(1) == 0.0 and tasks.streak_bonus(0) == 0.0, "bonus stops at +30%")
	date = "2026-03-09"
	tasks.check_missed()
	check(piano.streak == 3, "an open due day doesn't break it yet")
	saves.load_game()
	piano = tasks.tasks[0]
	check(piano.streak == 3 and piano.streak is int, "streak is saved")
	date = "2026-03-11"  # Monday the 9th went by; complete before the minute timer notices
	gs.currency = 100
	tasks.complete_task(piano)
	check(piano.streak == 1 and piano.missed_dates == ["2026-03-09"], "a missed due day breaks it, today starts a new one")
	check(gs.currency == 100 - 3 + 60, "miss takes 3, then the plain reward")
	check(stats.has_modifiers("task_fail:study"), "an automatic miss gives the penalty too")
	date = "2026-03-13"
	tasks.fail_task(piano)
	check(piano.streak == 0, "failing by hand breaks it")
	date = "2026-03-16"
	tasks.complete_task(piano)
	tasks.update_task(piano, "Piano 2", K.REGULAR, R.HARD, &"study", tasks.daily_schedule(1, date))
	check(piano.streak == 1, "editing name or schedule keeps it")
	tasks.update_task(piano, "Piano 2", K.HABIT, R.HARD, &"study", {})
	check(piano.streak == 0, "changing the kind ends it")

	# Old save: free-text categories, no streaks, no stats.
	var data := read_save()
	data.erase("stats")
	data.task_last_check = date
	data.tasks = [
		{"title": "A", "kind": 0, "rank": 2, "category": "FITNESS ", "completed_dates": ["2026-03-10", "2026-03-14", "2026-03-15"], "missed_dates": ["2026-03-13"], "created": "2026-03-01"},
		{"title": "B", "kind": 1, "rank": 4, "category": "Garden", "done": true},
		{"title": "C", "kind": 2, "rank": 0, "category": ""},
		{"title": "D", "kind": 1, "rank": 1},
		{"title": "E", "kind": 2, "rank": 1, "category": "strength training"},
	]
	write_save(data)
	check(saves.load_game() and tasks.tasks.size() == 5, "old save keeps every task")
	var cats: Array = tasks.tasks.map(func(t): return t.category)
	check(cats == [&"fitness", &"", &"", &"", &"strength_training"], "known categories kept, unknown become none: %s" % [cats])
	check(tasks.tasks[1].done and tasks.tasks[1].rank == 4 and tasks.tasks[0].completed_dates.size() == 3, "ranks, done and history kept")
	check(tasks.tasks[0].streak == 2, "streak starts from the saved history")
	check(stats.modifiers.is_empty(), "no effects from an old save")
	saves.save_game()
	saves.load_game()
	check(tasks.tasks[1].get("old_category", "") == "Garden" and not tasks.tasks[2].has("old_category"), "old category text kept across saves")

	# Task menu form.
	task_menu.open()
	var garden: Dictionary = tasks.tasks[1]
	task_menu._begin_edit(garden)
	check(task_menu._cat_opt.selected == 0, "edit form: migrated task has no category")
	task_menu._cat_opt.select(4)
	task_menu._on_submit()
	check(garden.category == &"chores" and not garden.has("old_category") and garden.done, "picking a category saves it")
	task_menu._begin_edit(garden)
	check(task_menu._cat_opt.selected == 4, "edit form shows it again")
	task_menu._end_edit()
	var count: int = tasks.tasks.size()
	task_menu._title_edit.text = "New one"
	task_menu._on_submit()
	check(tasks.tasks.size() == count, "form refuses a task without a category")
	task_menu._cat_opt.select(1)
	task_menu._on_submit()
	check(tasks.tasks[-1].title == "New one" and tasks.tasks[-1].category == &"fitness", "with one picked it adds it")
	task_menu.close()

	# Dev buttons and reset.
	tasks.dev_apply_effects(true)
	tasks.dev_apply_effects(false)
	check(stats.timed_effects().size() == 12, "dev: 6 buffs, 6 penalties")
	var titles: Array = tasks.tasks.map(func(t): return t.title)
	saves.reset_progress()
	await frames(6)
	check(stats.modifiers.is_empty() and read_save().stats.modifiers.is_empty(), "reset clears temporary effects")
	check(tasks.tasks.map(func(t): return t.title) == titles and tasks.tasks[0].streak == 2, "reset keeps tasks and streaks")

	# Leave a clean test save.
	date = Time.get_date_string_from_system()
	clear_tasks()
	saves.reset_progress()
	await frames(6)
	check(read_save().tasks.is_empty(), "test save left clean")
	print("FAILS: ", fails)
	quit(1 if fails else 0)
