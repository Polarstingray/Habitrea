extends SceneTree
## Headless checks for playtest 4 E3 ambience: every loop loads and loops,
## every area listed exists, beds fade in with the scene, a shared bed keeps
## running across a scene change, test rooms are silent, volume Off silences.
##   HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_ambience.gd
## Refuses to run against the real save (it resets progress).

const AREAS := "res://scenes/areas/"
var fails := 0
var amb: Node
var settings: Node

func check(cond: bool, msg: String) -> void:
	if not cond:
		fails += 1
		print("FAIL: ", msg)
	else:
		print("ok: ", msg)

func wait(sec: float) -> void:
	await create_timer(sec, true, false, true).timeout

func go(scene: String) -> void:
	change_scene_to_file(AREAS + scene + ".tscn")
	for i in 4:
		await process_frame

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not OS.has_environment("HABITREA_SAVE"):
		print("Set HABITREA_SAVE (e.g. user://test_save.json): this test resets progress.")
		quit(2)
		return
	amb = root.get_node("Ambience")
	settings = root.get_node("Settings")
	root.get_node("SaveSystem").reset_progress()
	settings.ambience_volume = 4
	var data = load("res://data/ambience_loops.gd")

	# Files and areas.
	for name in data.LOOPS:
		check(amb.has_loop(name), "loop %s loads" % name)
		var gusts: bool = data.LOOPS[name].has("gap")
		for f in data.LOOPS[name].files:
			var s: AudioStream = load(data.DIR + f)
			check(s != null and s.loop == (not gusts), "%s %s" % [f, "is a one-shot" if gusts else "loops"])
	for area in data.AREAS:
		check(ResourceLoader.exists(AREAS + area + ".tscn"), "area %s exists" % area)
		for name in data.AREAS[area]:
			check(data.LOOPS.has(name), "%s uses a known loop (%s)" % [area, name])

	# Outdoors: wind fades in, nothing else.
	await go("castle_courtyard")
	check(amb.current_area == &"castle_courtyard", "current area follows the scene")
	check(amb.target(&"wind") > 0.0 and amb.target(&"hum") == 0.0, "courtyard wants wind only")
	await wait(0.3)
	check(amb.amp(&"wind") > 0.0 and amb.amp(&"wind") < amb.target(&"wind"), "wind is fading in")
	await wait(1.6)
	check(is_equal_approx(amb.amp(&"wind"), amb.target(&"wind")) and amb.is_playing(&"wind"), "wind reaches its level and plays")

	# Indoors: wind fades out, the quiet hum comes in.
	await go("castle_ground")
	check(amb.target(&"wind") == 0.0 and amb.target(&"hum") > 0.0, "inside wants the hum")
	var indoor_hum: float = amb.target(&"hum")
	await wait(1.8)
	check(not amb.is_playing(&"wind"), "wind stopped once faded")
	check(amb.is_playing(&"hum"), "hum plays")
	var pos: float = amb._layers[&"hum"].player.get_playback_position()

	# Library shares the hum: it carries on, and the fire joins.
	await go("castle_library")
	await wait(0.2)
	var pos2: float = amb._layers[&"hum"].player.get_playback_position()
	check(amb.is_playing(&"hum") and pos2 > pos, "hum keeps running into the library (%.2f -> %.2f)" % [pos, pos2])
	check(amb.target(&"fire") > 0.0, "library has the fireplace")

	# Undercroft: the hum at full, louder than indoors.
	await go("castle_undercroft")
	check(amb.target(&"hum") > indoor_hum * 3.0, "undercroft hum is much louder than indoors")

	# Ramparts: wind plus gusts; a gust plays.
	await go("castle_ramparts")
	await wait(0.3)
	check(amb.target(&"gusts") > 0.0 and amb.is_playing(&"gusts"), "ramparts gust")

	# Boss arena.
	await go("orc_king_arena")
	check(amb.target(&"cavern") > 0.0 and amb.target(&"wind") == 0.0, "arena has the cavern bed")

	# Test rooms are silent.
	await go("test_room")
	var any := false
	for name in data.LOOPS:
		any = any or amb.target(name) > 0.0
	check(not any, "test room is silent")

	# Volume Off silences an area that has beds.
	await go("castle_courtyard")
	settings.ambience_volume = 0
	await process_frame
	check(amb.target(&"wind") == 0.0, "volume Off: no wind")
	settings.ambience_volume = 2
	await process_frame
	check(is_equal_approx(amb.target(&"wind"), db_to_linear(data.AREAS[&"castle_courtyard"][&"wind"]) * 0.5), "50% halves the level")
	settings.ambience_volume = 4

	print("FAILS: ", fails)
	quit(1 if fails > 0 else 0)
