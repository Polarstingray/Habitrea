extends SceneTree
## Headless checks for waypoint travel: the generated Fragment registry
## matches the scenes, discovery, the Travel page, landing, the world reset,
## the lost-currency drop, old saves.
##   HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_travel.gd
## Refuses to run against the real save (it resets progress).

const AREAS := "res://scenes/areas/"
const VAULT := &"castle_fragment_vault"
const GATE := &"castle_fragment_gate"
const COURTYARD := &"castle_fragment_1"
## Rooms build_level1.py doesn't write: rest there, but no travel.
const UNLISTED := ["test_room", "ambush_room"]

var fails := 0
var resets := 0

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

func load_scene(name: String) -> Node:
	change_scene_to_file(AREAS + name + ".tscn")
	await frames(6)
	return current_scene

func key(code: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = pressed
		Input.parse_input_event(e)
		await frames(2)

func fragment_in(room: Node) -> Node:
	for n in room.get_children():
		if n.scene_file_path == AREAS + "checkpoint.tscn":
			return n
	return null

## Walk up to the room's Fragment and press E.
func rest_at_fragment() -> void:
	for e in get_nodes_in_group(&"enemies"):
		e.process_mode = Node.PROCESS_MODE_DISABLED  # leave the player alone
	var f := fragment_in(current_scene)
	current_scene.get_node("Player").global_position = f.global_position + Vector2(0, 20)
	await physics(5)
	await key(KEY_E)

func row_texts(menu: Node) -> Array:
	return menu._travel_list.get_children().map(func(b): return b.text)

func read_save(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))

func write_save(path: String, d: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not OS.has_environment("HABITREA_SAVE"):
		print("Set HABITREA_SAVE (e.g. user://test_save.json): this test resets progress.")
		quit(2)
		return
	var gs = root.get_node("GameState")
	var saves = root.get_node("SaveSystem")
	var dev = root.get_node("DevMode")
	var menu = root.get_node("FragmentMenu")
	var all: Dictionary = gs.FRAGMENTS.ALL
	var path: String = saves.SAVE_PATH
	saves.reset_progress()
	await frames(4)

	# Registry against the scenes, both ways.
	check(all.size() == 4 and all.has(VAULT), "four Fragments, the vault included")
	var listed := 0
	for file in DirAccess.get_files_at(AREAS):
		if not file.ends_with(".tscn"):
			continue
		var room: Node = load(AREAS + file).instantiate()
		var f := fragment_in(room)
		if f and file.get_basename() in UNLISTED:
			check(not all.has(f.id), "%s's Fragment isn't a destination" % file)
		elif f:
			listed += 1
			var e: Dictionary = all.get(f.id, {})
			check(not e.is_empty() and e.scene == AREAS + file and e.pos == f.position and e.name == f.display_name
					and e.spawn == f.position + f.STAND_OFFSET, "registry matches %s in %s" % [f.id, file])
		room.free()
	check(listed == all.size(), "every registry entry has a Fragment")

	# Discovery: only by resting; saved.
	await load_scene("castle_courtyard")
	check(gs.discovered_fragments.is_empty(), "nothing discovered on a fresh game")
	check(not gs.travel_to_fragment(COURTYARD) and not gs.has_checkpoint, "can't travel to an undiscovered Fragment")
	await rest_at_fragment()
	check(menu.is_open and gs.discovered_fragments.keys() == [COURTYARD], "resting discovers the Fragment")
	check(read_save(path).discovered_fragments == ["castle_fragment_1"], "discovery saved")
	check(menu._title.text == "COURTYARD CROSSROADS", "menu shows the Fragment's name")
	menu._travel_btn.pressed.emit()
	check(menu.page == menu.TRAVEL and row_texts(menu) == ["Courtyard Crossroads  (you are here)"], "Travel lists only this one")
	check(menu._travel_list.get_child(0).disabled and not menu.travel(COURTYARD), "the current one can't be picked")
	check(not menu.travel(VAULT) and menu.is_open, "nor an undiscovered one")
	check(root.gui_get_focus_owner() != null, "keyboard focus is on something (Back)")
	await key(KEY_ESCAPE)
	check(menu.is_open and menu.page == menu.MAIN, "Esc goes back to the main page")
	menu.close()

	# The vault: rest there, by hand.
	var under := await load_scene("castle_undercroft")
	var ladder = under.get_node("MausoleumLadder")
	await rest_at_fragment()
	check(menu.is_open and gs.last_checkpoint_id == VAULT, "resting at the vault Fragment works")
	check(ladder._player == null, "clear of the ladder door")
	menu.show_page(menu.TRAVEL)
	check(row_texts(menu) == ["Courtyard Crossroads", "Flooded Vault  (you are here)"], "both listed, current one marked %s" % [row_texts(menu)])
	check(root.gui_get_focus_owner() == menu._travel_list.get_child(0), "focus on the first destination")

	# Travel with everything dirty: hurt, tired, boosted, stale door values,
	# a dead goblin, a cleared ambush, a drop in this room.
	var drop_pos := Vector2(-1600, -3100)
	gs.lost_currency = 77
	gs.lost_pos = drop_pos
	gs.lost_scene = AREAS + "castle_undercroft.tscn"
	gs.currency = 40
	var p = under.get_node("Player")
	p.health.damage(7.0)
	p.stamina = 1.0
	root.get_node("Stats").apply_item_buff(root.get_node("Items").get_def(&"stamina_draught"))
	gs.pending_hp = 3.0
	gs.has_pending_hp = true
	gs.pending_stamina = 2.0
	gs.has_pending_stamina = true
	gs.killed_enemies["x"] = true
	gs.enemy_states["x"] = {}
	gs.cleared_encounters["x"] = true
	gs.world_reset.connect(func(): resets += 1)
	var opened_before: Dictionary = gs.opened_doors.duplicate()
	await key(KEY_ENTER)  # picks the focused row: the courtyard
	await frames(6)
	check(current_scene.scene_file_path == AREAS + "castle_courtyard.tscn", "travel loads the destination")
	p = current_scene.get_node("Player")
	check(p.global_position.distance_to(all[COURTYARD].spawn) < 1.0, "player stands at the Fragment (%s)" % p.global_position)
	check(not menu.is_open and not paused, "menu closed, game running")
	check(resets == 1 and gs.killed_enemies.is_empty() and gs.enemy_states.is_empty() and gs.cleared_encounters.is_empty(), "world reset once")
	check(p.health.hp == p.health.max_hp and p.stamina == p.max_stamina and not root.get_node("Stats").has_modifiers("item:stamina_draught"), "full HP and stamina, no boost carried")
	check(not gs.has_pending_hp and not gs.has_pending_stamina and not gs.has_pending_spawn and gs.pending_checkpoint == &"", "nothing left pending")
	check(gs.last_checkpoint_id == COURTYARD and gs.checkpoint_scene == current_scene.scene_file_path, "it is the checkpoint now")
	var d := read_save(path)
	check(d.checkpoint == "castle_fragment_1" and Vector2(d.checkpoint_pos[0], d.checkpoint_pos[1]) == all[COURTYARD].spawn, "checkpoint saved")
	check(gs.opened_doors == opened_before and gs.currency == 40, "doors and currency untouched")
	check(gs.lost_currency == 77 and gs.lost_pos == drop_pos and gs.lost_scene == AREAS + "castle_undercroft.tscn", "the drop stays where it is")
	check(int(d.lost_currency) == 77 and d.lost_scene == gs.lost_scene, "and is saved there")
	check(current_scene._marker == null, "no marker in the courtyard")

	# Every Fragment, from the menu. Dev unlock first.
	dev.enabled = true
	await rest_at_fragment()
	menu.show_page(menu.TRAVEL)
	check(menu._travel_dev_btn.visible, "dev button shown in dev mode")
	menu._travel_dev_btn.pressed.emit()
	check(menu._travel_list.get_child_count() == all.size(), "dev unlock lists every Fragment")
	await frames(3)
	var panel: Control = menu._root.get_child(1).get_child(0)
	check(panel.size.x <= 640.0 and panel.size.y <= 360.0, "fits the screen %s" % panel.size)
	dev.enabled = false
	menu.show_page(menu.TRAVEL)
	check(not menu._travel_dev_btn.visible, "dev button hidden otherwise")
	for id in [GATE, &"castle_fragment_2", VAULT]:
		if not menu.is_open:
			await rest_at_fragment()
		check(menu.travel(id), "travel to %s" % id)
		await frames(6)
		p = current_scene.get_node("Player")
		check(current_scene.scene_file_path == all[id].scene and p.global_position.distance_to(all[id].spawn) < 1.0, "lands at %s" % all[id].name)
		await physics(5)
		check(current_scene.scene_file_path == all[id].scene and fragment_in(current_scene)._player == p, "stays there, in reach of the Fragment")
	var marker = current_scene._marker
	check(marker != null and marker.global_position == drop_pos, "the drop is still in the vault room, same spot")

	# Unlisted rooms: resting works, travelling away works, no way back.
	await load_scene("test_room")
	await rest_at_fragment()
	menu.show_page(menu.TRAVEL)
	check(gs.last_checkpoint_id == &"fragment_1" and menu._travel_list.get_child_count() == all.size(), "test room rests, but isn't listed")
	check(not gs.travel_to_fragment(&"fragment_1"), "and can't be travelled to")
	check(menu.travel(VAULT), "travel out of it works")
	await frames(6)

	# Save round trip, launch, old saves, reset.
	saves.save_game()
	var before: Dictionary = gs.discovered_fragments.duplicate()
	gs.discovered_fragments.clear()
	saves.load_game()
	check(gs.discovered_fragments == before and before.size() == 5, "discovered list saved and loaded")
	gs.launch_spawn_pending = true
	await load_scene("castle_courtyard")
	await frames(6)
	check(current_scene.scene_file_path == all[VAULT].scene and current_scene.get_node("Player").global_position.distance_to(all[VAULT].spawn) < 1.0,
			"launching after a trip starts at the destination")
	d = read_save(path)
	d.erase("discovered_fragments")
	d.checkpoint = String(GATE)
	d.checkpoint_scene = all[GATE].scene
	write_save(path, d)
	saves.load_game()
	check(gs.discovered_fragments.keys() == [GATE], "old save: its checkpoint counts as discovered")
	d.has_checkpoint = false
	d.checkpoint = ""
	write_save(path, d)
	saves.load_game()
	check(gs.discovered_fragments.is_empty(), "old save without a checkpoint: none")
	gs.discovered_fragments[VAULT] = true
	saves.reset_progress()
	await frames(6)
	check(gs.discovered_fragments.is_empty() and read_save(path).discovered_fragments == [], "reset clears them")
	print("FAILS: ", fails)
	quit(1 if fails else 0)
