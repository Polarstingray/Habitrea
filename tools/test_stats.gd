extends SceneTree
## Headless checks for the Stats autoload: curves, level-up cost, modifiers
## and their timers, player wiring, stats panel, save round trip, old saves.
##   HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_stats.gd
## Refuses to run against the real save (it resets progress).

var fails := 0

func check(cond: bool, msg: String) -> void:
	if not cond:
		fails += 1
		print("FAIL: ", msg)
	else:
		print("ok: ", msg)

func near(a: float, b: float) -> bool:
	return absf(a - b) < 0.01

func frames(n: int) -> void:
	for i in n:
		await process_frame

func physics(n: int) -> void:
	for i in n:
		await physics_frame

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not OS.has_environment("HABITREA_SAVE"):
		print("Set HABITREA_SAVE (e.g. user://test_save.json): this test resets progress.")
		quit(2)
		return
	var gs = root.get_node("GameState")
	var stats = root.get_node("Stats")
	var saves = root.get_node("SaveSystem")
	var inv = root.get_node("Inventory")
	var menu = root.get_node("InventoryMenu")
	var tasks = root.get_node("TaskMenu")
	saves.reset_progress()
	change_scene_to_file("res://scenes/areas/test_room.tscn")
	await frames(6)
	var p = current_scene.get_node("Player")

	# Curves and cost.
	check(stats.level == 1 and stats.max_hp() == 20.0 and stats.max_stamina() == 20.0 and stats.parry_frames() == 5, "level 1 matches the old numbers")
	check(stats.max_hp({&"vitality": 14}) == 48.0, "Vitality 15: 48 HP")
	check(stats.max_hp({&"vitality": 19}) == 53.0, "Vitality 20: 53 HP (past the soft cap)")
	check(near(stats.max_stamina({&"stamina": 4}), 26.0), "Stamina 5: 26")
	check(stats.parry_frames({&"discipline": 3}) == 5 and stats.parry_frames({&"discipline": 4}) == 6, "parry window +1 at Discipline 5")
	check(stats.parry_frames({&"discipline": 60}) == 9, "parry window capped at 9")
	check(stats.equip_load_capacity({&"endurance": 2}) > stats.equip_load_capacity(), "Endurance raises equip load")
	check(stats.effect_text(&"intelligence") == "No effect yet", "Intelligence has no effect yet")
	check(stats.level == 1 and stats.max_hp() == 20.0, "previews change nothing")
	check(stats.cost_at(1) == 80 and stats.cost_at(2) == 92 and stats.cost_at(10) == 281, "cost curve")
	check(absi(stats.level_up_cost(10) - 1624) <= 5, "first 10 levels cost about 1,600 (%d)" % stats.level_up_cost(10))

	# Player follows the stats live.
	p.health.damage(10.0)
	stats.level_up({&"vitality": 5, &"stamina": 4})
	check(stats.level == 10, "one level per point")
	check(p.health.max_hp == 30.0 and near(p.health.hp, 15.0), "player max HP follows Vitality, HP keeps its share")
	check(near(p.max_stamina, 26.0) and near(p.stamina, 26.0), "player stamina follows Stamina")
	check(current_scene.find_child("HpBar", true, false).max_value == 30.0, "HUD bar follows")

	# Strength scaling.
	var wpn = inv.active_weapon()
	p._start_attack(&"light")
	check(near(p.attack_hitbox.damage, 3.0), "Strength 1: base damage")
	p._end_attack()
	stats.level_up({&"strength": 5})
	p._start_attack(&"light")
	check(near(p.attack_hitbox.damage, 3.6), "Strength 6: 3 -> 3.6")
	p._end_attack()
	p._start_attack(&"debug")
	check(p.attack_hitbox.damage == p.debug_damage, "debug damage doesn't scale")
	p._end_attack()
	check("3.6 dmg" in wpn.stat_lines()[0], "weapon stat line shows scaled damage")

	# Modifiers.
	stats.add_modifier("test", &"vitality", 2.0)
	check(stats.max_hp() == 34.0 and p.health.max_hp == 34.0, "attribute modifier")
	stats.add_modifier("test", &"vitality", 3.0)
	check(stats.modifiers.size() == 1 and stats.max_hp() == 36.0, "same source replaces")
	stats.add_modifier("test", &"max_hp", 0.0, 1.5)
	check(stats.max_hp() == 54.0, "derived modifier multiplies")
	check(stats.derived(&"max_hp", {}, false) == 30.0, "value without modifiers")
	stats.remove_modifiers("test")
	check(stats.modifiers.is_empty() and p.health.max_hp == 30.0, "removed by source")

	# Timers: in-game time only.
	stats.add_modifier("buff", &"strength", 2.0, 1.0, 0.5, "Test buff")
	await physics(10)
	var t: float = stats.time_left("buff")
	check(t > 0.0 and t < 0.45, "timer runs (%.2f)" % t)
	menu.open()
	check(menu.is_open, "inventory opens")
	t = stats.time_left("buff")
	await physics(60)
	check(stats.time_left("buff") == t, "timer waits while the inventory is open")
	menu._on_tab(menu.STATS_TAB)
	await frames(3)
	check(menu._stats_label.visible and "Level 15" in menu._stats_label.text and "No effect yet" in menu._stats_label.text, "stats panel")
	print(menu._stats_label.text)
	menu._dev_box.visible = true
	await frames(3)
	var panel: Control = menu._root.get_child(1).get_child(0)
	check(panel.size.x <= 640.0 and panel.size.y <= 360.0, "menu still fits the screen %s" % panel.size)
	menu._on_tab(0)
	menu.close()
	tasks.open()
	t = stats.time_left("buff")
	await physics(60)
	check(stats.time_left("buff") == t, "timer waits while paused")
	tasks.close()
	check(stats.extend_modifiers("buff", 1.0, 0.6) and near(stats.time_left("buff"), 0.6), "extend, up to a cap")
	check(not stats.extend_modifiers("nobody", 1.0), "nothing to extend")
	await physics(50)
	check(not stats.has_modifiers("buff"), "expires")

	# Save round trip, through the file.
	stats.add_modifier("perm", &"max_hp", 10.0)
	stats.add_modifier("timed", &"discipline", 4.0, 1.0, 100.0, "Focus")
	saves.save_game()
	stats.reset()
	check(stats.level == 1 and p.health.max_hp == 20.0, "reset")
	saves.load_game()
	check(stats.level == 15 and stats.attributes[&"strength"] == 6 and stats.max_hp() == 40.0, "level, attributes and permanent modifier saved")
	check(stats.time_left("perm") == stats.PERMANENT and stats.time_left("timed") > 95.0 and stats.modifiers[1].label == "Focus", "timed modifier saved with its time left")

	# Death keeps levels.
	gs.drop_currency(Vector2.ZERO)
	gs.reset_world()
	check(stats.level == 15, "death keeps levels")

	# Old save: no "stats" key.
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(saves.SAVE_PATH))
	data.erase("stats")
	var f := FileAccess.open(saves.SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()
	check(saves.load_game() and stats.level == 1 and stats.modifiers.is_empty(), "old save loads at level 1")

	# Dev shortcuts and reset.
	var dev = root.get_node("DevMode")
	dev.enabled = true
	await frames(3)
	check("parry 5f" in p._dev_readout.text, "F3 readout shows the parry window")
	dev.enabled = false
	menu._dev_level_all()
	check(stats.level == 7 and stats.attributes.values().all(func(v): return v == 2), "dev: +1 to every attribute")
	saves.reset_progress()
	await frames(6)
	check(stats.level == 1 and stats.max_hp() == 20.0, "reset progress clears stats")
	print("FAILS: ", fails)
	quit(1 if fails else 0)
