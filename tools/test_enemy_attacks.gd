extends SceneTree
## Headless checks for playtest 4 E2, step 2: one new attack per goblin type.
## Drunk Goblin follow-up sweep, Mutated Goblin leap opener.
##   HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_enemy_attacks.gd
## Refuses to run against the real save (it resets progress).

const AREAS := "res://scenes/areas/"
var fails := 0
var p: Node
var hits: Array = []  ## damage amounts the player took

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

func setup() -> void:
	for a in [&"attack_light", &"attack_heavy", &"dodge", &"block", &"move_left", &"move_right", &"move_up", &"move_down"]:
		Input.action_release(a)
	change_scene_to_file(AREAS + "test_room.tscn")
	await frames(6)
	for e in get_nodes_in_group(&"enemies"):
		e.free()
	p = current_scene.get_node("Player")
	p.use_mouse_aim = false
	p._move_keys = {}
	p.global_position = Vector2.ZERO
	p.health.max_hp = 9999.0
	p.health.hp = 9999.0
	hits.clear()
	p.get_node("Hurtbox").hit_taken.connect(func(a, _s): hits.append(a))
	await physics(3)

func spawn(scene: String, at: Vector2) -> Node2D:
	var e: Node2D = load("res://scenes/enemies/%s.tscn" % scene).instantiate()
	current_scene.add_child(e)
	e.global_position = at
	await physics(1)
	return e

## Run until `cond` holds or `max_ticks` pass; returns the states seen.
func run_until(e: Node, cond: Callable, max_ticks: int, keep_player: bool = true) -> Array:
	var seen := []
	for i in max_ticks:
		if keep_player:
			p.global_position = Vector2.ZERO  # stand still (the hits knock the player back)
			p.health.hp = 9999.0
		await physics(1)
		var s: String = e.State.keys()[e.state]
		if seen.is_empty() or seen.back() != s:
			seen.append(s)
		if cond.call():
			break
	return seen

## A player hit on the enemy (no knockback, 0.1 damage).
func poke(e: Node) -> void:
	e.hurtbox.take_hit(0.1, p)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not OS.has_environment("HABITREA_SAVE"):
		print("Set HABITREA_SAVE (e.g. user://test_save.json): this test resets progress.")
		quit(2)
		return
	root.get_node("SaveSystem").reset_progress()
	await frames(4)
	await sweep()
	await leap()
	root.get_node("SaveSystem").reset_progress()
	await frames(2)
	print("FAILS: ", fails)
	quit(1 if fails > 0 else 0)

# --- Drunk Goblin: follow-up sweep --------------------------------------------------

func sweep() -> void:
	var drunk = load("res://scenes/enemies/drunk_goblin.tscn").instantiate()
	var mutated = load("res://scenes/enemies/mutated_goblin.tscn").instantiate()
	check(drunk.sweep_chance == 0.3 and not drunk.can_leap, "Drunk Goblin: sweeps 30% of the time (was 50%: too often), never leaps")
	check(mutated.sweep_chance == 0.0 and mutated.can_leap, "Mutated Goblin: leaps, never sweeps")
	drunk.free()
	mutated.free()

	await setup()
	var g := await spawn("drunk_goblin", Vector2(50, 0))
	g.sweep_chance = 1.0
	g.health.max_hp = 999.0
	g.health.hp = 999.0
	g._set_state(g.State.AWARE)
	var seen := await run_until(g, func(): return g.state == g.State.SWEEP_WINDUP, 120)
	check(seen.has("LUNGE") and seen.back() == "SWEEP_WINDUP", "after its lunge, with the player close: a sweep wind-up (%s)" % [seen])
	check(g.tell.visible and g.sprite.color.is_equal_approx(Color(1.0, 0.7, 0.15)) and g.sprite.scale.x > 1.4,
		"its tell: '!', wide, orange-yellow (not the lunge's yellow)")
	poke(g)
	await physics(1)
	check(g.state == g.State.STAGGER, "a hit during the wind-up interrupts it")

	await setup()
	g = await spawn("drunk_goblin", Vector2(50, 0))
	g.sweep_chance = 1.0
	g._set_state(g.State.AWARE)
	await run_until(g, func(): return g.state == g.State.SWEEP_WINDUP, 150)
	hits.clear()
	await run_until(g, func(): return g.state == g.State.SWEEP, 40)
	# (active turns off again as soon as it lands, the same tick)
	check(g.state == g.State.SWEEP and is_equal_approx(g._hit_shape.scale.x, 30.0 / 9.0) and g.hitbox.damage == 3.0,
		"the sweep hits all around it (30 px, 3 damage)")
	poke(g)
	await physics(1)
	check(g.state == g.State.SWEEP, "hits don't stop the sweep itself")
	seen = await run_until(g, func(): return g.state == g.State.RECOVER, 40)
	check(hits.has(3.0), "the sweep lands for 3 (%s)" % [hits])
	check(seen.back() == "RECOVER" and g._hit_shape.scale == Vector2.ONE and g.hitbox.damage == 4.0,
		"then it recovers, its hitbox back to normal (4 damage)")

	await setup()
	g = await spawn("drunk_goblin", Vector2(50, 0))
	g.sweep_chance = 0.0
	g._set_state(g.State.AWARE)
	seen = await run_until(g, func(): return g.state == g.State.RECOVER, 120)
	check(not seen.has("SWEEP_WINDUP") and seen.back() == "RECOVER", "sweep_chance 0: straight to recovery")

	await setup()
	g = await spawn("drunk_goblin", Vector2(50, 0))
	g.sweep_chance = 1.0
	g._set_state(g.State.AWARE)
	await run_until(g, func(): return g.state == g.State.LUNGE, 120)
	var swept := false
	for i in 40:
		p.global_position = Vector2(-200, 0)  # backed off during the lunge
		await physics(1)
		swept = swept or g.state == g.State.SWEEP_WINDUP
	check(not swept, "no sweep once the player has backed off")

# --- Mutated Goblin: leap opener ----------------------------------------------------

func leap() -> void:
	await setup()
	var m := await spawn("mutated_goblin", Vector2(130, 0))
	m.health.max_hp = 999.0
	m.health.hp = 999.0
	m._set_state(m.State.AWARE)
	await physics(2)
	check(m.state == m.State.LEAP_WINDUP, "noticing the player 130 px away: it opens with a leap")
	check(m.tell.visible and m._leap_mark.visible and m._leap_mark.global_position.distance_to(Vector2.ZERO) < 4.0,
		"tell: '!' and a ring on the floor at the player")
	await run_until(m, func(): return m.state == m.State.LEAP, 60)
	var mid_hits := hits.size()
	poke(m)
	await physics(1)
	check(m.state == m.State.LEAP, "hits don't stop it in the air")
	await run_until(m, func(): return m.state == m.State.LAND, 60)
	check(m.global_position.distance_to(Vector2.ZERO) < 30.0, "it lands on the ring (%.0f px from it)" % m.global_position.length())
	check(is_equal_approx(m._hit_shape.scale.x, 26.0 / 11.0) and m.hitbox.poise_damage == 20.0 and m.hitbox.damage == 5.0,
		"the landing hits all around it (26 px, 20 poise)")
	await run_until(m, func(): return m.state == m.State.RECOVER, 30)
	check(hits.slice(mid_hits).has(5.0), "the landing hits for 5 (%s)" % [hits])
	check(not m._leap_mark.visible and m.hitbox.damage == 3.0 and m.hitbox.poise_damage == 5.0, "ring gone, flurry hitbox restored")
	# Once per awareness.
	await run_until(m, func(): return m.state == m.State.AWARE, 120)
	m.global_position = Vector2(130, 0)
	var seen := await run_until(m, func(): return m.state != m.State.AWARE, 20)
	check(not seen.has("LEAP_WINDUP"), "no second leap while it's still after you")
	m._set_state(m.State.IDLE)
	m.global_position = Vector2(130, 0)
	m._set_state(m.State.AWARE)
	await physics(2)
	check(m.state == m.State.LEAP_WINDUP, "after losing you (idle) it opens with a leap again")

	# Dodging: step off the ring after it commits.
	await setup()
	m = await spawn("mutated_goblin", Vector2(130, 0))
	m._set_state(m.State.AWARE)
	await run_until(m, func(): return m._timer <= m.leap_windup * 0.15 and m.state == m.State.LEAP_WINDUP, 60)
	var ring: Vector2 = m._leap_to
	hits.clear()
	for i in 60:
		p.global_position = Vector2(0, 70)  # rolled away, south
		await physics(1)
		if m.state == m.State.RECOVER:
			break
	var drift := m.global_position.distance_to(ring)
	check(drift > 5.0 and drift <= m.leap_air_steer * m.leap_time + 4.0,
		"once committed it only steers a little toward you in the air (%.0f px)" % drift)
	check(not hits.has(5.0), "and misses the player who got well off the ring")

	# Lead: it aims where you're heading.
	await setup()
	m = await spawn("mutated_goblin", Vector2(130, 0))
	m._pvel = Vector2(0, 96)  # walking south at full speed
	var led: Vector2 = m._leap_target(Vector2(-130, 0), m.leap_windup + m.leap_time)
	check(led.is_equal_approx(Vector2(-130, 0.8 * 96.0 * 0.95)), "walking past it: it leads you (%s)" % led)
	m._pvel = Vector2(0, 400)
	check(m._leap_target(Vector2(-130, 0), 1.0).y == 80.0, "the lead is capped at 80 px")

	# Running in on the crouch: the flurry instead.
	await setup()
	m = await spawn("mutated_goblin", Vector2(130, 0))
	m._set_state(m.State.AWARE)
	await physics(2)
	check(m.state == m.State.LEAP_WINDUP, "crouching to leap")
	p.global_position = Vector2(90, 0)  # ran at it: 40 px away
	m._timer = m.leap_windup * 0.5
	var seen2 := await run_until(m, func(): return m.state != m.State.LEAP_WINDUP, 5, false)
	check(m.state == m.State.LUNGE and not m._leap_mark.visible, "running in on the crouch: it pounces with the flurry (%s)" % [seen2])

	# Too close for an opener.
	await setup()
	m = await spawn("mutated_goblin", Vector2(40, 0))
	m._set_state(m.State.AWARE)
	await physics(2)
	check(m.state != m.State.LEAP_WINDUP and m._leap_used, "noticing you up close: no leap (the flurry instead)")

	# Walls: it lands short of one.
	await setup()
	m = await spawn("mutated_goblin", Vector2(130, 0))
	var wall := StaticBody2D.new()
	wall.collision_layer = 1
	var ws := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(8, 200)
	ws.shape = rect
	wall.add_child(ws)
	current_scene.add_child(wall)
	wall.global_position = Vector2(60, 0)
	await physics(2)
	m._aim_leap(Vector2(-130, 0))
	check(m._leap_to.x > 64.0, "a wall on the way: it aims short of it (%.0f)" % m._leap_to.x)
	check(not m._wants_leap(Vector2(-130, 0)), "and doesn't leap without a clear line")
