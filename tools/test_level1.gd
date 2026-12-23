extends SceneTree
## Headless checks for the level 1 x10 build (tools/build_level1.py): every
## scene loads and bakes, locks, key, portcullis, checkpoint snap, save.
##   HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_level1.gd
## Refuses to run against the real save (it resets progress).

const SCENES := ["castle_courtyard", "east_grounds", "west_grounds", "castle_ground", "castle_west", "castle_east",
	"castle_upper", "castle_library", "castle_ramparts", "royal_corridor", "castle_undercroft"]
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

func load_scene(name: String) -> Node:
	change_scene_to_file("res://scenes/areas/%s.tscn" % name)
	await frames(6)
	return current_scene

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not OS.has_environment("HABITREA_SAVE"):
		print("Set HABITREA_SAVE (e.g. user://test_save.json): this test resets progress.")
		quit(2)
		return
	var gs = root.get_node("GameState")
	var inv = root.get_node("Inventory")
	root.get_node("SaveSystem").reset_progress()
	await frames(4)
	for s in SCENES:
		var t := Time.get_ticks_msec()
		var room := await load_scene(s)
		check(room != null and room.scene_file_path.ends_with(s + ".tscn"), "%s loads (%d ms)" % [s, Time.get_ticks_msec() - t])
		check(room.nav_region != null, "%s has a navmesh" % s)
		var n := get_nodes_in_group(&"enemies").size()
		print("   enemies: ", n)
	# Locks.
	var east := await load_scene("castle_east")
	var sd = east.get_node("ServantsDoor")
	check(sd.locked, "servants' door starts barred")
	gs.open_door("servants_door")
	check(not sd.locked, "servants' door unbars")
	var eg := await load_scene("east_grounds")
	check(not eg.get_node("ServantsDoor").locked, "servants' door open from the yard too")
	var up := await load_scene("castle_upper")
	var kd = up.get_node("KeepDoor")
	check(kd.locked, "keep door locked")
	check(inv.count(&"rampart_key") == 0, "no key yet")
	inv.add(&"rampart_key")
	check(kd.locked, "key alone doesn't open it")
	kd._player = up.get_node("Player")
	var ev := InputEventAction.new()
	ev.action = &"interact"
	ev.pressed = true
	kd._unhandled_input(ev)
	check(gs.opened_doors.has("keep_door"), "using the key opens the keep door")
	await frames(6)
	check(current_scene.scene_file_path.ends_with("castle_ramparts.tscn"), "standing in it: through to the ramparts")
	# Portcullis.
	var royal := await load_scene("royal_corridor")
	var pc = royal.get_node("RoyalPortcullis")
	check(not pc.get_node("CollisionShape2D").disabled, "portcullis shut")
	var w = royal.get_node("PortcullisWinch")
	w._player = royal.get_node("Player")
	w._unhandled_input(ev)
	await frames(3)
	check(pc.get_node("CollisionShape2D").disabled, "winch raises it")
	var ground := await load_scene("castle_ground")
	check(ground.get_node("RoyalPortcullis").get_node("CollisionShape2D").disabled, "and it's up on the stair hall side")
	# Old save: Fragment 2 at its old position snaps to the new Fragment.
	gs.set_checkpoint(&"castle_fragment_2", Vector2(88, -3228), "res://scenes/areas/royal_corridor.tscn")
	gs.launch_spawn_pending = true
	await load_scene("castle_courtyard")
	await frames(6)
	var p: Node2D = current_scene.get_node("Player")
	check(current_scene.scene_file_path.ends_with("royal_corridor.tscn"), "launch goes to the Fragment's room")
	check(p.global_position.distance_to(Vector2(128, -5044)) < 1.0, "and stands at the new Fragment 2 (%s)" % p.global_position)
	# Save round trip for opened doors.
	root.get_node("SaveSystem").save_game()
	gs.opened_doors.clear()
	root.get_node("SaveSystem").load_game()
	check(gs.opened_doors.has("royal_portcullis") and gs.opened_doors.has("keep_door"), "opened doors saved and loaded")
	root.get_node("SaveSystem").reset_progress()
	await frames(4)
	check(gs.opened_doors.is_empty(), "reset clears opened doors")
	print("FAILS: ", fails)
	quit(1 if fails else 0)
