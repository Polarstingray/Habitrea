extends SceneTree
## Headless checks for playtest 4 E3: the Sfx autoload (named sounds, all
## files load, volume setting) and the game events that play them.
##   HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_sfx.gd
## Refuses to run against the real save (it resets progress).

const AREAS := "res://scenes/areas/"
var fails := 0
var p: Node
var sfx: Node
var inv: Node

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

func tap(action: StringName, ticks: int = 2) -> void:
	Input.action_press(action)
	await physics(ticks)
	Input.action_release(action)
	await physics(1)

## The sounds played since `mark` (an index into Sfx.history).
func since(mark: int) -> Array:
	return sfx.history.slice(mark)

## Let the same-sound gap (Sfx.MIN_GAP_MS) pass.
func gap() -> void:
	await create_timer(0.05, true, false, true).timeout

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not OS.has_environment("HABITREA_SAVE"):
		print("Set HABITREA_SAVE (e.g. user://test_save.json): this test resets progress.")
		quit(2)
		return
	sfx = root.get_node("Sfx")
	inv = root.get_node("Inventory")
	var settings = root.get_node("Settings")
	root.get_node("SaveSystem").reset_progress()
	settings.sfx_volume = 4

	# Every named sound has all its files.
	var data = load("res://data/sfx_sounds.gd")
	var missing := []
	for sound in data.SOUNDS:
		for f in data.SOUNDS[sound].files:
			if not ResourceLoader.exists(data.DIR + f):
				missing.append(f)
		if not sfx.has_sound(sound):
			missing.append(sound)
	check(missing.is_empty(), "all %d sounds load %s" % [data.SOUNDS.size(), missing])
	for kind in root.get_node("Feel").PRESETS:
		check(sfx.IMPACT_SOUNDS.has(kind), "Feel.impact(&\"%s\") has a sound" % kind)

	if inv.count(&"rusted_sword") == 0:
		inv.add(&"rusted_sword")
	inv.equip_weapon(inv.active_slot, &"rusted_sword")
	change_scene_to_file(AREAS + "test_room.tscn")
	await frames(6)
	for e in get_nodes_in_group(&"enemies"):
		if e.name != "TrainingDummy":
			e.free()
	p = current_scene.get_node("Player")
	p.use_mouse_aim = false
	p._move_keys = {}
	p.global_position = Vector2.ZERO
	p._facing = Vector2.RIGHT
	p.health.max_hp = 9999.0
	p.health.hp = 9999.0
	current_scene.get_node("TrainingDummy").global_position = Vector2(0, 400)
	await physics(3)

	# Player actions
	var mark: int = sfx.history.size()
	p.stamina = 100.0
	await tap(&"attack_light")
	await physics(40)
	check(since(mark).has(&"swing_light"), "light attack swings")
	mark = sfx.history.size()
	p.stamina = 100.0
	await tap(&"attack_heavy")
	await physics(60)
	check(since(mark).has(&"swing_heavy") and not since(mark).has(&"swing_light"), "heavy attack swings heavy")
	mark = sfx.history.size()
	p.stamina = 100.0
	p._try_roll(Vector2.RIGHT)
	await physics(30)
	check(since(mark).has(&"roll"), "roll")
	p.global_position = Vector2.ZERO  # the roll ended against the room's east wall
	await physics(2)
	mark = sfx.history.size()
	Input.action_press(&"move_left")
	await physics(40)
	Input.action_release(&"move_left")
	await physics(2)
	check(since(mark).count(&"step") >= 2, "walking makes footsteps (%d)" % since(mark).count(&"step"))

	# Combat impacts go through Feel
	for kind in [&"land_hit", &"parry", &"block", &"take_hit"]:
		await gap()
		mark = sfx.history.size()
		root.get_node("Feel").impact(kind)
		check(since(mark) == [sfx.IMPACT_SOUNDS[kind]], "Feel %s -> %s" % [kind, sfx.IMPACT_SOUNDS[kind]])
	Engine.time_scale = 1.0

	# Enemies: an attack coming out, and dying
	var g: Node2D = load("res://scenes/enemies/drunk_goblin.tscn").instantiate()
	current_scene.add_child(g)
	g.global_position = Vector2(200, 0)
	await physics(2)
	mark = sfx.history.size()
	g.get_node("Hitbox").active = true
	g.get_node("Hitbox").active = true  # held on: no second whoosh
	check(since(mark) == [&"swing_enemy"], "an enemy attack whooshes once")
	g.get_node("Hitbox").active = false
	mark = sfx.history.size()
	p.get_node("AttackHitbox").active = true
	check(since(mark).is_empty(), "the player's own hitbox doesn't whoosh (its swing does)")
	p.get_node("AttackHitbox").active = false
	mark = sfx.history.size()
	g.health.damage(9999.0)
	await physics(2)
	check(since(mark).has(&"enemy_death"), "enemy death")

	# Menus are silent; dialogue isn't
	await gap()
	mark = sfx.history.size()
	var tm = root.get_node("TaskMenu")
	tm.open()
	tm.close()
	var b := Button.new()
	current_scene.add_child(b)
	b.pressed.emit()
	check(since(mark).is_empty(), "menus and buttons are silent")
	var db = root.get_node("DialogueBox")
	mark = sfx.history.size()
	db.open("Someone", PackedStringArray(["one", "two"]), p)
	db.advance()
	db.advance()
	check(since(mark) == [&"dialogue_open", &"dialogue_page", &"dialogue_close"], "dialogue open, page, close")

	# Volume off = silent; repeats within the gap are dropped
	await gap()
	settings.sfx_volume = 0
	mark = sfx.history.size()
	sfx.play(&"hit")
	check(since(mark).is_empty(), "volume Off plays nothing")
	settings.sfx_volume = 4
	mark = sfx.history.size()
	sfx.play(&"crit")
	sfx.play(&"crit")
	check(since(mark) == [&"crit"], "the same sound twice at once plays once")

	print("FAILS: ", fails)
	quit(1 if fails > 0 else 0)
