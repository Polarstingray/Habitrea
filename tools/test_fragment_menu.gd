extends SceneTree
## Headless checks for the Fragment menu: resting opens it, spend flow, keys,
## other menus kept out, pause and input never left stuck.
##   HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_fragment_menu.gd
## Refuses to run against the real save (it resets progress).

var fails := 0

func check(cond: bool, msg: String) -> void:
	if not cond:
		fails += 1
		print("FAIL: ", msg)
	else:
		print("ok: ", msg)

func frames(n: int) -> void:
	for i in n:
		await process_frame

func physics(n: int) -> void:
	for i in n:
		await physics_frame

func send_key(code: Key, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = pressed
	Input.parse_input_event(e)

## A real key press and release, through the whole input pipeline.
func key(code: Key) -> void:
	send_key(code, true)
	await frames(2)
	send_key(code, false)
	await frames(2)

func saved() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(root.get_node("SaveSystem").SAVE_PATH))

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
	var inv_menu = root.get_node("InventoryMenu")
	var tasks = root.get_node("TaskMenu")
	var menu = root.get_node("FragmentMenu")
	saves.reset_progress()
	await frames(4)
	change_scene_to_file("res://scenes/areas/test_room.tscn")
	await frames(6)
	var p = current_scene.get_node("Player")
	var cp = current_scene.get_node("Checkpoint")
	var hud_label: Label = current_scene.find_child("Currency", true, false)
	for e in get_nodes_in_group(&"enemies"):
		e.process_mode = Node.PROCESS_MODE_DISABLED  # leave the player alone

	# Resting with E opens it, over an open inventory too.
	p.global_position = cp.global_position + Vector2(0, 20)
	await physics(5)
	check(cp._player == p, "player stands at the Fragment")
	p.health.damage(5.0)
	gs.currency = 200
	inv_menu.open()
	await key(KEY_E)
	check(menu.is_open and paused and menu.page == menu.MAIN, "E rests and opens the menu, paused")
	check(menu.fragment_id == cp.id, "menu knows which Fragment opened it")
	check(p.health.hp == p.health.max_hp and gs.last_checkpoint_id == cp.id, "it still rests")
	check(int(saved().currency) == 200, "it still saves")
	check(not inv_menu.is_open, "an open inventory is closed first")
	check(not menu._travel_btn.disabled, "Travel is available (see test_travel.gd)")

	# Nothing opens on top.
	for k in [KEY_T, KEY_I, KEY_F3]:
		await key(k)
	check(menu.is_open and paused and not tasks.is_open and not inv_menu.is_open, "T, I and F3 do nothing over it")
	tasks.open()
	inv_menu.open()
	check(not tasks.is_open and not inv_menu.is_open, "nor when opened from code")

	# No moving or attacking.
	var pos: Vector2 = p.global_position
	Input.action_press(&"move_right")
	Input.action_press(&"attack_light")
	await physics(10)
	Input.action_release(&"move_right")
	Input.action_release(&"attack_light")
	check(p.global_position == pos and not p.attacking, "player can't move or attack")

	# Keyboard: Enter on Level Up, Esc backs out one page and drops staged points.
	await key(KEY_ENTER)
	check(menu.page == menu.LEVEL_UP, "Enter opens Level Up")
	await frames(3)
	var panel: Control = menu._root.get_child(1).get_child(0)
	check(menu.stage(&"vitality", 1) and menu.stage(&"stamina", 1), "stage two points")
	check(menu._level_label.text == "Level 1  →  3" and menu._currency_label.text == "Currency 200  →  28", "level and currency preview")
	check("Staged: 172" in menu._cost_label.text and "costs 106" in menu._cost_label.text, "costs shown (%s)" % menu._cost_label.text)
	check(menu._rows[&"vitality"].after.text == "→  Max HP 22", "stat preview")
	check(not menu.stage(&"vitality", 1) and menu._rows[&"vitality"].plus.disabled, "can't stage a third (28 left)")
	check(not menu.stage(&"strength", -1), "can't go below the bought level")
	check(stats.level == 1 and gs.currency == 200, "staging spends nothing")
	await frames(3)
	check(panel.size.x <= 640.0 and panel.size.y <= 360.0, "fits the screen %s" % panel.size)
	await key(KEY_ESCAPE)
	check(menu.is_open and menu.page == menu.MAIN and menu.staged.is_empty(), "Esc goes back and discards")

	# Confirm, by pressing the real buttons.
	menu.show_page(menu.LEVEL_UP)
	check(not menu.confirm(), "nothing staged: nothing to confirm")
	menu._rows[&"vitality"].plus.pressed.emit()
	menu._rows[&"strength"].plus.pressed.emit()
	menu._rows[&"strength"].minus.pressed.emit()
	menu._rows[&"stamina"].plus.pressed.emit()
	menu._confirm_btn.pressed.emit()
	check(gs.currency == 28, "currency deducted (%d)" % gs.currency)
	check(stats.level == 3 and stats.attributes[&"vitality"] == 2 and stats.attributes[&"stamina"] == 2 and stats.attributes[&"strength"] == 1, "attributes raised")
	check(p.health.max_hp == 22.0 and p.health.hp == 22.0, "player HP follows")
	var d := saved()
	check(int(d.currency) == 28 and int(d.stats.level) == 3 and int(d.stats.attributes.vitality) == 2, "save written")
	check(menu.staged.is_empty() and menu._confirm_btn.disabled, "nothing left staged")
	check(hud_label.text == "Lv 3   Currency: 28", "HUD shows level and currency")

	# Refusals.
	check(not menu.stage(&"vitality", 1), "can't stage what you can't afford")
	menu.staged = {&"vitality": 1}
	check(not menu.confirm() and stats.level == 3 and gs.currency == 28, "can't confirm what you can't afford")
	menu.staged = {}
	gs.currency = stats.cost_at(3)
	check(menu.stage(&"vitality", 1), "exact price is enough to stage")
	gs.currency -= 1
	check(menu._confirm_btn.disabled and not menu.confirm(), "currency lost while staged: refused")
	menu.stage(&"vitality", -1)
	gs.currency += 1
	menu.stage(&"vitality", 1)
	check(menu.confirm() and gs.currency == 0, "exact price pays")

	# Closing gives control back; Space held or clicks made meanwhile do nothing.
	await key(KEY_ESCAPE)
	send_key(KEY_SPACE, true)
	Input.action_press(&"attack_light")
	menu.close()
	Input.action_release(&"attack_light")
	send_key(KEY_SPACE, false)
	await physics(5)
	check(not menu.is_open and not paused and menu.fragment_id == &"", "closed and unpaused")
	check(not p.rolling and not p.attacking, "the closing press doesn't roll or attack")
	Input.action_press(&"attack_light")
	await physics(3)
	Input.action_release(&"attack_light")
	check(p.attacking, "attacking works again")
	await physics(90)
	tasks.open()
	check(tasks.is_open and not menu.open(cp), "won't open over the task menu")
	tasks.close()
	check(not paused, "task menu still unpauses")

	# Main page: Esc closes. Keys work again after.
	await key(KEY_E)
	check(menu.is_open, "E opens it again")
	await key(KEY_ESCAPE)
	check(not menu.is_open and not paused, "Esc on the main page closes")

	# E closes it too (playtest 4): backs out of a page, closes the main page,
	# and the closing press doesn't rest again or reopen it.
	await key(KEY_E)
	check(menu.is_open and menu.page == menu.MAIN, "E opens it")
	menu.show_page(menu.LEVEL_UP)
	await key(KEY_E)
	check(menu.is_open and menu.page == menu.MAIN, "E on Level Up goes back to the main page")
	var rests := [0]
	cp.rested.connect(func(): rests[0] += 1)
	await key(KEY_E)
	await physics(3)
	check(not menu.is_open and not paused, "E on the main page closes")
	check(rests[0] == 0, "the closing E doesn't rest again")
	p.dead = true
	check(not menu.open(cp), "won't open while dead")
	p.dead = false

	# Room swapped under it: closes instead of leaving the game paused.
	menu.open(cp)
	change_scene_to_file("res://scenes/areas/test_room.tscn")
	await frames(6)
	check(not menu.is_open and not paused, "room change closes it")

	saves.reset_progress()
	await frames(6)
	check(stats.level == 1 and gs.currency == 0, "test save reset")
	print("FAILS: ", fails)
	quit(1 if fails else 0)
