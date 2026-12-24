extends SceneTree
## Headless checks for the playtest 4 design session (section E1 / E4):
## NPCs, dialogue, ground notes, Ronin's cell and key, and Endurance's
## stamina recovery.
##   HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_story.gd
## Refuses to run against the real save (it resets progress).

const AREAS := "res://scenes/areas/"
const SCENES := ["castle_courtyard", "east_grounds", "west_grounds", "castle_ground", "castle_west", "castle_east",
	"castle_upper", "castle_library", "castle_ramparts", "royal_corridor", "castle_undercroft"]
var fails := 0
var gs: Node
var story: Node
var box: Node
var inv: Node
var stats: Node
var saves: Node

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

func near(a: float, b: float, tol: float = 0.001) -> bool:
	return absf(a - b) <= tol

func press_e() -> void:
	var ev := InputEventAction.new()
	ev.action = &"interact"
	ev.pressed = true
	Input.parse_input_event(ev)
	await frames(2)
	var up := InputEventAction.new()
	up.action = &"interact"
	up.pressed = false
	Input.parse_input_event(up)
	await frames(2)

func load_scene(name: String) -> Node:
	change_scene_to_file(AREAS + name + ".tscn")
	await frames(6)
	return current_scene

func player() -> Node2D:
	return current_scene.get_node("Player")

## Put the player at `pos`, alone (enemies removed), and let the areas see it.
func stand(pos: Vector2) -> void:
	for e in get_nodes_in_group(&"enemies"):
		e.free()
	var p := player()
	p.health.max_hp = 9999.0
	p.health.hp = 9999.0
	p.global_position = pos
	await physics(4)
	await frames(2)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not OS.has_environment("HABITREA_SAVE"):
		print("Set HABITREA_SAVE (e.g. user://test_save.json): this test resets progress.")
		quit(2)
		return
	gs = root.get_node("GameState")
	story = root.get_node("Story")
	box = root.get_node("DialogueBox")
	inv = root.get_node("Inventory")
	stats = root.get_node("Stats")
	saves = root.get_node("SaveSystem")
	saves.reset_progress()
	await frames(4)
	endurance()
	data_checks()
	await placement_checks()
	await crossroads()
	await boss_gate()
	await ronin()
	await gatehouse()
	await notes()
	save_checks()
	saves.reset_progress()
	await frames(2)
	print("FAILS: ", fails)
	quit(1 if fails > 0 else 0)

# --- E4: Endurance also speeds up stamina recovery --------------------------------

func endurance() -> void:
	check(near(stats.derived(&"stamina_regen"), 1.0), "Endurance 1: stamina regen x1.00")
	check(near(stats.derived(&"stamina_regen", {&"endurance": 9}), 1.27), "Endurance 10: x1.27")
	check(near(stats.derived(&"stamina_regen", {&"endurance": 14}), 1.42), "Endurance 15: x1.42 (soft cap)")
	check(near(stats.derived(&"stamina_regen", {&"endurance": 19}), 1.495), "Endurance 20: x1.495 (half rate past the cap)")
	var t: String = stats.effect_text(&"endurance")
	check(t.contains("Equip load") and t.contains("Stamina regen"), "the menus show both Endurance effects: " + t)
	stats.add_modifier("test", &"stamina_regen", 0.0, 2.0)
	check(near(stats.derived(&"stamina_regen", {&"endurance": 9}), 2.54), "a draught still multiplies it")
	stats.remove_modifiers("test")

# --- data ---------------------------------------------------------------------

func data_checks() -> void:
	var D = story.DATA
	var ids := {}
	var ok := true
	for npc in D.NPCS:
		ok = ok and D.LINES.has(npc) and not D.LINES[npc].is_empty()
		for e in D.LINES.get(npc, []):
			ok = ok and e.has("id") and e.has("pages") and e.has("reminder") and not e.pages.is_empty()
			ok = ok and not ids.has(e.id)
			ids[e.id] = true
			for k in e.when:
				ok = ok and k in ["spot", "fragment", "item", "no_item", "door", "no_door", "boss"]
		check(D.LINES[npc].back().when.is_empty() or npc == &"emelia",
			"%s has a fallback entry with no conditions (or every spot covered)" % npc)
	check(ok, "every NPC has lines; entries have an id, pages and a reminder; ids are unique; conditions are known")
	for npc in D.NPCS:
		check(story.spot_of(npc) == D.NPCS[npc].start, "new game: %s at %s" % [npc, D.NPCS[npc].start])
		check(not story.entry_for(npc).is_empty(), "new game: %s has something to say" % npc)

## Every spot an NPC can be at is placed in some scene; every placed note has text.
func placement_checks() -> void:
	var D = story.DATA
	var spots := {}
	var notes_ok := true
	var note_count := 0
	for s in SCENES:
		var packed: PackedScene = load(AREAS + s + ".tscn")
		var room := packed.instantiate()
		for n in room.get_children():
			if n.get_script() == load("res://scripts/areas/npc.gd"):
				spots["%s:%s" % [n.npc_id, n.spot]] = s
			elif n.get_script() == load("res://scripts/areas/ground_note.gd"):
				note_count += 1
				notes_ok = notes_ok and D.NOTES.has(n.note_id)
		room.free()
	var all := true
	for npc in D.NPCS:
		var needed := [D.NPCS[npc].start]
		for m in D.NPCS[npc].moves:
			needed.append(m.to)
		for sp in needed:
			all = all and spots.has("%s:%s" % [npc, sp])
	check(all, "every NPC spot (start and moves) is placed: %s" % [spots.keys()])
	check(notes_ok and note_count == D.NOTES.size(), "%d ground notes placed, each with text" % note_count)
	await frames(1)

# --- Emelia at the crossroads ----------------------------------------------------

func crossroads() -> void:
	await load_scene("castle_courtyard")
	var em: Node2D = current_scene.get_node("EmeliaCrossroads")
	check(em.visible and em.active, "Emelia stands at the crossroads on a new game")
	await stand(em.global_position + Vector2(0, 22))
	check(em._prompt.visible and em._prompt.text == "E: Talk to Emelia", "her prompt shows up close")
	await press_e()
	check(box.is_open and box.pages.size() == 4 and box.page == 0, "E opens her 4 pages")
	check(box.pages[3].contains("Keys") or box.pages[3].contains("key"), "her last page hints at a key")
	check(not em._prompt.visible, "no prompt while the box is up")
	for i in 3:
		await press_e()
	check(box.is_open and box.page == 3, "E turns the pages")
	check(not story.heard.has("emelia_crossroads"), "not heard until the last page is closed")
	await press_e()
	check(not box.is_open and story.heard.has("emelia_crossroads"), "the last E closes it and marks it heard")
	await press_e()
	check(box.is_open and box.pages.size() == 1 and box.pages[0] == story.entry_for(&"emelia").reminder,
		"talking again gives only the reminder")
	player().global_position = em.global_position + Vector2(0, 120)
	await frames(3)
	check(not box.is_open, "walking away closes the box")
	story.on_rest()
	check(story.spot_of(&"emelia") == &"crossroads" and em.visible, "resting before reaching the boss's entrance: she stays")

# --- Emelia moves to the first boss's entrance ---------------------------------------

func boss_gate() -> void:
	await load_scene("royal_corridor")
	var at_gate: Node2D = current_scene.get_node("EmeliaBossGate")
	check(not at_gate.visible, "no Emelia at the boss's entrance on a new game")
	await stand(Vector2(0, -5040))  # the royal antechamber, before the fog gate
	check(story.flags.has(&"boss_entrance"), "walking into the antechamber sets the boss_entrance flag")
	check(not at_gate.visible and story.spot_of(&"emelia") == &"crossroads", "reaching it doesn't move her yet")
	story.on_rest()
	await physics(2)
	check(story.spot_of(&"emelia") == &"boss_gate" and at_gate.visible and not at_gate._body_shape.disabled,
		"on rest she appears at the boss's entrance")
	check(story.entry_for(&"emelia").id == "emelia_boss_gate", "with her lines for that spot")
	var frag: Node2D = current_scene.get_node("Fragment2")
	check(at_gate.global_position.distance_to(frag.global_position) > 40.0 + at_gate.talk_radius + 10.0,
		"clear of the antechamber Fragment's prompt")
	await load_scene("castle_courtyard")
	var em: Node2D = current_scene.get_node("EmeliaCrossroads")
	check(not em.visible and em._body_shape.disabled, "and the crossroads is empty")

# --- Ronin: locked, key, freed, moves on rest --------------------------------------

func ronin() -> void:
	await load_scene("castle_undercroft")
	var ro: Node2D = current_scene.get_node("RoninCell")
	var bars: Node = current_scene.get_node("RoninCellBars")
	check(ro.visible and bars.visible and not bars.get_node("CollisionShape2D").disabled, "Ronin is behind closed bars")
	await stand(Vector2(512, -3248))  # the corridor, outside his cell
	check(ro._prompt.visible and ro._prompt.text == "E: Talk to Ronin", "he can be talked to through the bars")
	await press_e()
	check(box.is_open and story.entry_for(&"ronin").id == "ronin_locked", "without the key: his locked lines")
	box.close()
	await frames(2)
	inv.add(&"cell_key")
	await frames(2)
	check(ro._prompt.text == "E: Unlock the cell", "with the Cell Key the prompt offers to unlock")
	await press_e()
	await physics(2)
	check(gs.opened_doors.has("ronin_cell"), "E unlocks the cell (saved lock id)")
	check(not bars.visible and bars.get_node("CollisionShape2D").disabled, "the bars lift")
	check(box.is_open and box.pages[0].begins_with("Free."), "and he thanks you (freed lines)")
	check(ro.visible and story.spot_of(&"ronin") == &"cell", "he doesn't vanish in front of you")
	box.close()
	story.on_rest()
	await physics(2)
	check(story.spot_of(&"ronin") == &"gatehouse" and not ro.visible, "after a rest he's left the cell")

# --- the gatehouse hall: everyone who moved there ---------------------------------

func gatehouse() -> void:
	await load_scene("castle_ground")
	for n in ["SurvivorGatehouse", "RoninGatehouse"]:
		check(current_scene.get_node(n).visible, "%s is in the hall" % n)
	var sv: Node2D = current_scene.get_node("SurvivorGatehouse")
	check(story.entry_for(&"survivor").id == "survivor", "survivor: the wings, before the key")
	inv.add(&"rampart_key")
	check(story.entry_for(&"survivor").id == "survivor_key", "survivor: new lines once you hold the Rampart Key")
	await stand(sv.global_position + Vector2(20, 0))
	await press_e()
	check(box.is_open and box.pages[0].contains("captain's key"), "talking to him plays them")
	box.close()
	gs.defeated_bosses[&"fallen_orc_king"] = true
	check(story.entry_for(&"emelia").id == "emelia_boss_gate_after_king", "Emelia after the king")
	check(story.entry_for(&"ronin").id == "ronin_gatehouse", "Ronin at the gatehouse")
	gs.defeated_bosses.erase(&"fallen_orc_king")
	# Fragment and NPC prompts don't overlap: no NPC within the Fragment's reach + the talk reach.
	var frag: Node2D = current_scene.get_node("FragmentGate")
	var clear := true
	for n in get_nodes_in_group(&"npcs"):
		clear = clear and n.global_position.distance_to(frag.global_position) > 40.0 + n.talk_radius + 10.0
	check(clear, "NPCs stand clear of the Fragment's prompt")

# --- notes and the war camp ----------------------------------------------------------

func notes() -> void:
	await load_scene("east_grounds")
	check(current_scene.has_node("CellKey") and current_scene.get_node("CellKey").item == "cell_key", "the Cell Key lies in the war camp")
	check(current_scene.has_node("ChiefMutatedB"), "a second mutated goblin guards the chief's tent")
	var key: Node2D = current_scene.get_node("CellKey")
	var guards := 0
	for n in ["ChiefOrc", "ChiefMutated", "ChiefMutatedB"]:
		if current_scene.get_node(n).global_position.distance_to(key.global_position) < 360.0:
			guards += 1
	check(guards == 3, "the orc and both mutated goblins are close to the key")
	var note: Node2D = current_scene.get_node("CampNote")
	await stand(note.global_position)
	check(note._prompt.visible, "a ground note shows E: Read")
	await press_e()
	check(box.is_open and box.pages[0] == story.note_text(&"war_camp") and not box._speaker.visible, "E reads it (no speaker name)")
	await press_e()
	check(not box.is_open, "E closes it")

# --- save ---------------------------------------------------------------------------

func save_checks() -> void:
	saves.save_game()
	var spots: Dictionary = story.spots.duplicate()
	var heard: Dictionary = story.heard.duplicate()
	story.reset()
	saves.load_game()
	check(story.spots == spots and story.heard == heard and story.flags.has(&"boss_entrance"),
		"NPC spots, heard lines and flags survive save and load")
	# An old save has no story block: start spots, nothing heard.
	var data = JSON.parse_string(FileAccess.get_file_as_string(saves.SAVE_PATH))
	data.erase("story")
	var f := FileAccess.open(saves.SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()
	check(saves.load_game() and story.spot_of(&"emelia") == &"crossroads" and story.heard.is_empty(), "old saves load with everyone at their start")
	saves.reset_progress()
	check(story.spot_of(&"ronin") == &"cell", "Reset save puts Ronin back in his cell")
