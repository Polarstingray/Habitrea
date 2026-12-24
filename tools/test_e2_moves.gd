extends SceneTree
## Headless checks for the rest of playtest 4 E2: charged heavy, the kick
## (light while guarding), the crossbow goblin's point-blank shove and the
## mutated orc's grab.
##   HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_e2_moves.gd
## Refuses to run against the real save (it resets progress).

const AREAS := "res://scenes/areas/"
var fails := 0
var p: Node
var inv: Node
var stats: Node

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

func tap(action: StringName) -> void:
	Input.action_press(action)
	await physics(1)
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
	e.health.max_hp = 999.0
	e.health.hp = 999.0
	await physics(2)
	return e

func wait_idle(limit: int = 150) -> void:
	for i in limit:
		if not p.attacking:
			return
		await physics(1)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not OS.has_environment("HABITREA_SAVE"):
		print("Set HABITREA_SAVE (e.g. user://test_save.json): this test resets progress.")
		quit(2)
		return
	inv = root.get_node("Inventory")
	stats = root.get_node("Stats")
	root.get_node("SaveSystem").reset_progress()
	await frames(4)
	await charged_heavy()
	await kick()
	await kick_reactions()
	await crossbow_shove()
	await orc_grab()
	await orc_grab_misses()
	root.get_node("SaveSystem").reset_progress()
	await frames(2)
	print("FAILS: ", fails)
	quit(1 if fails > 0 else 0)

## Hold heavy for `hold` ticks past the press; returns the hitbox damage and
## knockback seen on the first active frame, and the swing's length.
func heavy_with_hold(hold: int) -> Dictionary:
	Input.action_press(&"attack_heavy")
	await physics(1)
	if hold <= 1:
		Input.action_release(&"attack_heavy")
	var ticks := 1
	var out := {}
	while (p.attacking or ticks < 3) and ticks < 200:
		if ticks == hold:
			Input.action_release(&"attack_heavy")
		if p.attack_hitbox.active and out.is_empty():
			out = {"damage": p.attack_hitbox.damage, "knockback": p.attack_hitbox.knockback, "at": ticks}
		await physics(1)
		ticks += 1
	Input.action_release(&"attack_heavy")
	out["length"] = ticks
	return out

func charged_heavy() -> void:
	await setup()
	var w = p.weapon
	var base: float = stats.weapon_damage(w, true)
	var quick := await heavy_with_hold(1)
	check(is_equal_approx(quick.damage, base) and is_equal_approx(quick.knockback, w.heavy_knockback), "a tapped heavy is the usual heavy (%.2f)" % quick.damage)
	p.stamina = 20.0
	await physics(5)
	var full := await heavy_with_hold(200)
	check(is_equal_approx(full.damage, base * w.charge_damage_mult), "held to the end: x1.6 damage (%.2f)" % full.damage)
	check(is_equal_approx(full.knockback, w.heavy_knockback * w.charge_knockback_mult), "and x1.4 shove")
	check(full.at - quick.at == p.heavy_charge_frames, "the charge adds %d ticks before the hit (%d)" % [p.heavy_charge_frames, full.at - quick.at])
	p.stamina = 20.0
	await physics(5)
	var half := await heavy_with_hold(w.heavy_startup + p.heavy_charge_frames / 2)
	var expect: float = base * lerpf(1.0, w.charge_damage_mult, 0.5)
	check(absf(half.damage - expect) < base * 0.05, "released halfway: about halfway (%.2f vs %.2f)" % [half.damage, expect])
	check("Charged heavy up to x1.6" in "\n".join(w.stat_lines()), "weapon details show the charge")
	var crossbow = root.get_node("Items").get_def(&"crossbow")
	check(not crossbow.can_charge_heavy and not ("Charged heavy" in "\n".join(crossbow.stat_lines())), "shots don't use it")

func kick() -> void:
	await setup()
	Input.action_press(&"block")
	await physics(4)
	check(p.blocking, "guard up")
	var before: float = p.stamina
	await tap(&"attack_light")
	check(p.attacking and p._attack_kind == &"kick", "light while guarding kicks")
	check(not p.blocking, "the guard drops for it")
	check(absf(before - p.stamina - p.kick_cost) < 0.01, "it costs %.0f stamina" % p.kick_cost)
	check(p.attack_hitbox.guard_break and is_equal_approx(p.attack_hitbox.damage, p.kick_damage) and is_equal_approx(p.attack_hitbox.knockback, p.kick_knockback), "a guard-break hit: 1 damage, big shove")
	Input.action_release(&"block")
	await wait_idle()
	check(not p.attack_hitbox.guard_break, "the flag is off after")
	await tap(&"attack_light")
	check(p._attack_kind == &"light", "without the guard: a light swing")
	await wait_idle()
	await setup(&"estoc")
	Input.action_press(&"block")
	await physics(4)
	await tap(&"attack_light")
	check(p._attack_kind == &"kick" and not p._is_thrust(), "the estoc kicks too (an arc, not a thrust)")
	Input.action_release(&"block")
	await wait_idle()

## Kick an enemy at `at` (east); returns once the kick is over.
func kick_at(e: Node2D) -> void:
	await wait_idle()  # the last kick's hitstop stretches it
	p.stamina = 20.0
	Input.action_press(&"block")
	await physics(3)
	await tap(&"attack_light")
	Input.action_release(&"block")
	for i in p.kick_startup + p.kick_active + 2:
		await physics(1)

func kick_reactions() -> void:
	await setup()
	var g := await spawn("drunk_goblin", Vector2(24, 0))
	g._set_state(g.State.WINDUP)
	g._timer = 5.0
	await kick_at(g)
	check(g.state == g.State.STAGGER, "a kicked goblin reels")
	check(g._timer > g.stagger_time, "longer than from a hit (%.2f s left)" % g._timer)
	g.free()
	await wait_idle()
	var o := await spawn("mutated_orc", Vector2(26, 0))
	o._set_state(o.State.HEAVY_WINDUP)
	o._timer = 5.0
	var hp: float = o.health.hp
	await kick_at(o)
	check(o.health.hp < hp, "the kick lands on an orc")
	check(o.state == o.State.HEAVY_WINDUP, "but an orc keeps winding up")
	o.free()
	await wait_idle()  # the orc kick's real-time hitstop can outlast kick_at: don't spawn into it
	var c := await spawn("crossbow_goblin", Vector2(26, 0))
	c._set_state(c.State.AIM)
	c._timer = 5.0
	c._shove_cd = 99.0  # no shove for this one
	await kick_at(c)
	check(c.state == c.State.STAGGER and c._timer > c.stagger_time, "a kicked crossbow goblin loses its aim and reels")

func crossbow_shove() -> void:
	await setup()
	var c := await spawn("crossbow_goblin", Vector2(22, 0))
	c._set_state(c.State.AWARE)
	c._shove_cd = 0.0  # it noticed the player while spawning
	await physics(2)
	check(c.state == c.State.SHOVE_WINDUP, "the player up close: it braces to shove")
	check(c.tell.visible, "with a '!'")
	var hp: float = p.health.hp
	var x0: float = p.global_position.x
	await physics(int(c.shove_windup * 60.0) + 8)
	check(p.health.hp < hp and is_equal_approx(hp - p.health.hp, c.shove_damage), "the shove hits for %.0f" % (hp - p.health.hp))
	check(p._stagger_tick > 0 or p.global_position.x < x0 - 10.0, "and knocks the player back")
	await physics(30)
	check(p.global_position.x < x0 - 30.0, "well away (%.0f px)" % (x0 - p.global_position.x))
	# Cooldown: back up close at once, no new shove.
	p.global_position = c.global_position + Vector2(-22, 0)
	await physics(10)
	check(c.state != c.State.SHOVE_WINDUP and c.state != c.State.SHOVE, "not again before its cooldown")
	# Never out of the punish window.
	c._shove_cd = 0.0
	c._set_state(c.State.RECOVER)
	c._timer = 1.0
	await physics(5)
	check(c.state == c.State.RECOVER, "no shove out of its post-shot recovery")
	# Parried: wide open.
	c._set_state(c.State.AWARE)
	c._shove_cd = 0.0
	p.global_position = c.global_position + Vector2(-22, 0)
	await physics(int(c.shove_windup * 60.0) - 4)
	Input.action_press(&"block")
	await physics(8)
	Input.action_release(&"block")
	check(c.state == c.State.STAGGER and c._timer > c.stagger_time, "a parried shove leaves it open")

func orc_grab() -> void:
	await setup()
	var o := await spawn("mutated_orc", Vector2(34, 0))
	o.grab_chance = 1.0
	o._set_state(o.State.AWARE)
	await physics(2)
	check(o.state == o.State.GRAB_WINDUP, "close up, it goes for a grab")
	await physics(int(o.grab_windup * 60.0) + 3)
	check(o.state == o.State.GRAB_HOLD and p.grabbed, "the player is caught")
	var hp: float = p.health.hp
	await tap(&"attack_light")
	await tap(&"dodge")
	check(not p.attacking and not p.rolling, "held: no swing, no roll")
	var held_dist: float = p.global_position.distance_to(o.global_position)
	await physics(int(o.grab_hold * 60.0) + 2)
	check(not p.grabbed, "then let go")
	check(is_equal_approx(hp - p.health.hp, o.grab_damage), "thrown for %.0f" % (hp - p.health.hp))
	check(p._stagger_tick > 0, "and staggered")
	await physics(20)
	var thrown: float = p.global_position.distance_to(o.global_position) - held_dist
	check(thrown > 20.0, "thrown away from it (%.0f px)" % thrown)
	# Armor's poise doesn't hold a throw.
	await setup()
	inv.add(&"guard_chestplate")
	inv.equip_armor(&"guard_chestplate") if inv.has_method("equip_armor") else null
	o = await spawn("mutated_orc", Vector2(34, 0))
	o.grab_chance = 1.0
	o._set_state(o.State.AWARE)
	await physics(int(o.grab_windup * 60.0) + int(o.grab_hold * 60.0) + 8)
	check(p._stagger_tick > 0 or p._knockback.length() > 0.0, "a throw always staggers (poise %.0f)" % p.poise_max)
	# Dying mid-hold lets go.
	await setup()
	o = await spawn("mutated_orc", Vector2(34, 0))
	o.grab_chance = 1.0
	o._set_state(o.State.AWARE)
	await physics(int(o.grab_windup * 60.0) + 5)
	check(p.grabbed, "caught again")
	o.health.damage(9999.0)
	await physics(2)
	check(not p.grabbed, "the orc dies: the player is free")
	var king = load("res://scenes/enemies/fallen_orc_king.tscn").instantiate()
	current_scene.add_child(king)
	await physics(1)
	check(not king.can_grab, "the king doesn't grab")
	king.free()

func orc_grab_misses() -> void:
	# Out of reach when it lands: a whiff and a long punish window.
	await setup()
	var o := await spawn("mutated_orc", Vector2(34, 0))
	o.grab_chance = 1.0
	o._set_state(o.State.AWARE)
	await physics(2)
	await physics(int(o.grab_windup * 60.0) - 6)
	p.global_position = Vector2(-60, 0)  # stepped back
	await physics(20)
	check(not p.grabbed and o.state == o.State.RECOVER, "out of reach: a whiff, then it's open")
	# Rolling through it: i-frames beat it.
	await setup()
	o = await spawn("mutated_orc", Vector2(34, 0))
	o.grab_chance = 1.0
	o._set_state(o.State.AWARE)
	await physics(2)
	await physics(int(o.grab_windup * 60.0) - 8)
	Input.action_press(&"move_up")
	await tap(&"dodge")
	Input.action_release(&"move_up")
	await physics(10)
	check(not p.grabbed, "a roll's i-frames slip it")
	# Blocking doesn't stop it.
	await setup()
	o = await spawn("mutated_orc", Vector2(34, 0))
	o.grab_chance = 1.0
	Input.action_press(&"block")
	o._set_state(o.State.AWARE)
	await physics(int(o.grab_windup * 60.0) + 5)
	check(p.grabbed and not p.blocking, "a guard doesn't stop a grab")
	Input.action_release(&"block")
	await physics(int(o.grab_hold * 60.0) + 5)
