extends SceneTree
## Headless checks for playtest 4 E2, step 1: enemy hit reactions (the
## player's hits shove enemies back, less for heavy ones; the flash stays).
##   HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_hit_reactions.gd
## Refuses to run against the real save (it resets progress).

const AREAS := "res://scenes/areas/"
var fails := 0
var p: Node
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

## Test room, player at the origin facing east, the dummy far away.
func setup(weapon: StringName = &"rusted_sword") -> void:
	for a in [&"attack_light", &"attack_heavy", &"dodge", &"block", &"move_left", &"move_right", &"move_up", &"move_down"]:
		Input.action_release(a)
	if inv.count(weapon) == 0:
		inv.add(weapon)
	inv.equip_weapon(inv.active_slot, weapon)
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
	p.stamina = 20.0
	current_scene.get_node("TrainingDummy").global_position = Vector2(0, 400)
	await physics(3)

func spawn(scene: String, at: Vector2) -> Node2D:
	var e: Node2D = load("res://scenes/enemies/%s.tscn" % scene).instantiate()
	current_scene.add_child(e)
	e.global_position = at
	await physics(2)
	return e

## A hit from the player with `kb` knockback.
func hit(e: Node, kb: float) -> void:
	var hb: Area2D = load("res://scripts/combat/hitbox.gd").new()
	hb.knockback = kb
	current_scene.add_child(hb)
	e.hurtbox.take_hit(1.0, p, true, hb)
	hb.queue_free()

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not OS.has_environment("HABITREA_SAVE"):
		print("Set HABITREA_SAVE (e.g. user://test_save.json): this test resets progress.")
		quit(2)
		return
	inv = root.get_node("Inventory")
	root.get_node("SaveSystem").reset_progress()
	await frames(4)
	await knock_values()
	await real_swing()
	await shots_and_weapons()
	root.get_node("SaveSystem").reset_progress()
	await frames(2)
	print("FAILS: ", fails)
	quit(1 if fails > 0 else 0)

func knock_values() -> void:
	await setup()
	var g := await spawn("drunk_goblin", Vector2(60, 0))
	hit(g, 120.0)
	check(g._knock_vel.is_equal_approx(Vector2(120, 0)) and g._knock_t > 0.0, "a goblin is shoved straight away from the player at 120 px/s")
	var x0 := g.global_position.x
	await physics(12)  # past KNOCK_TIME, still inside its 0.35 s stagger
	var slid := g.global_position.x - x0
	check(slid > 6.0 and slid < 12.0, "and slides about 9 px (%.1f)" % slid)
	var o := await spawn("mutated_orc", Vector2(-80, 0))
	hit(o, 120.0)
	check(o._knock_vel.is_equal_approx(Vector2(-40, 0)), "an orc (mass 3) takes a third, away from the player (west)")
	var m := await spawn("mutated_goblin", Vector2(0, 70))
	hit(m, 220.0)
	check(m._knock_vel.is_equal_approx(Vector2(0, 220)), "a mutated goblin takes a heavy's full 220 south")
	var k := await spawn("fallen_orc_king", Vector2(0, -150))
	k.anchored = true
	k._knock_t = 0.0
	hit(k, 220.0)
	check(k._knock_t <= 0.0, "the seated king isn't moved")
	var c := await spawn("crossbow_goblin", Vector2(120, 60))
	c._knock_t = 0.0
	hit(c, 0.0)
	check(c._knock_t <= 0.0, "a hit without knockback doesn't shove")
	c.health.hp = 0.5
	hit(c, 120.0)
	check(c.dead and c._knock_t <= 0.0, "a killing blow doesn't shove the corpse")
	g.reset()
	check(g._knock_t == 0.0, "reset clears it")

func real_swing() -> void:
	await setup()
	var g := await spawn("drunk_goblin", Vector2(30, 0))
	g.health.max_hp = 999.0
	g.health.hp = 999.0
	var x0 := g.global_position.x
	var flashed := false
	Input.action_press(&"attack_light")
	for i in 20:
		await physics(1)
		if g.get_node("Sprite").modulate.r > 1.5:
			flashed = true
	Input.action_release(&"attack_light")
	check(g.health.hp < 999.0, "a light swing lands")
	check(p.attack_hitbox.knockback == 120.0, "the swing carries the weapon's light knockback")
	check(g.global_position.x > x0 + 4.0, "the goblin is pushed back (%.1f px)" % (g.global_position.x - x0))
	check(flashed, "and still flashes white")
	var d: Node2D = current_scene.get_node("TrainingDummy")
	d.global_position = Vector2(30, 0)
	g.free()
	await physics(30)
	p.stamina = 20.0
	await tap(&"attack_heavy", 40)
	await physics(30)
	check(d.global_position.is_equal_approx(Vector2(30, 0)), "the training dummy stays put")

func shots_and_weapons() -> void:
	var rusted = load("res://data/items/rusted_sword.tres")
	var bow = load("res://data/items/crossbow.tres")
	check(rusted.light_knockback == 120.0 and rusted.heavy_knockback == 220.0, "swords: light 120, heavy 220")
	check(bow.light_knockback < rusted.light_knockback and bow.heavy_knockback < rusted.heavy_knockback, "shots shove less than swings")
	await setup(&"crossbow")
	var g := await spawn("drunk_goblin", Vector2(90, 0))
	g.health.max_hp = 999.0
	g.health.hp = 999.0
	await tap(&"attack_light", 2)
	var hit_seen := false
	for i in 60:
		await physics(1)
		if g._knock_t > 0.0:
			hit_seen = true
			check(g._knock_vel.is_equal_approx(Vector2(70, 0)), "a light bolt shoves at 70 px/s, away from the player")
			break
	check(hit_seen, "the bolt hit and shoved")
