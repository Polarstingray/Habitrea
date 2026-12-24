extends SceneTree
## Headless checks for playtest 4 E2, step 3: light combos (swords 3 hits
## with a finisher, the estoc's long last thrust, bare hands 2 jabs), and the
## running and roll attacks that open them.
##   HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_combos.gd
## Refuses to run against the real save (it resets progress).

const AREAS := "res://scenes/areas/"
var fails := 0
var p: Node
var inv: Node
var dummy: Node2D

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

## Press for one tick, release; 2 ticks in all.
func tap(action: StringName) -> void:
	Input.action_press(action)
	await physics(1)
	Input.action_release(action)
	await physics(1)

## Test room, player at the origin facing east, the dummy `dummy_x` px east.
func setup(weapon: StringName = &"rusted_sword", dummy_x: float = 400.0) -> void:
	for a in [&"attack_light", &"attack_heavy", &"dodge", &"block", &"move_left", &"move_right", &"move_up", &"move_down"]:
		Input.action_release(a)
	if weapon != &"fists":
		if inv.count(weapon) == 0:
			inv.add(weapon)
		inv.equip_weapon(inv.active_slot, weapon)
	else:
		inv.equip_weapon(inv.active_slot, &"")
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
	dummy = current_scene.get_node("TrainingDummy")
	dummy.global_position = Vector2(dummy_x, 0)
	dummy.get_node("Health").max_hp = 999.0
	dummy.get_node("Health").hp = 999.0
	await physics(3)

## Wait until the player's combo step becomes `step` (or `limit` ticks pass);
## returns the ticks waited, -1 if it never did.
func wait_step(step: int, limit: int = 60) -> int:
	for i in limit:
		if p.attacking and p._combo_step == step:
			return i
		await physics(1)
	return -1

func wait_idle(limit: int = 90) -> int:
	for i in limit:
		if not p.attacking:
			return i
		await physics(1)
	return -1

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
	await weapon_data()
	await sword_chain()
	await no_press_no_chain()
	await heavy_wins()
	await stamina_stops()
	await full_combo_damage()
	await fists_two_jabs()
	await estoc_long_thrust()
	await interrupted()
	await running_attack()
	await running_grace()
	await roll_attack()
	await roll_window()
	await shots_stay_plain()
	root.get_node("SaveSystem").reset_progress()
	await frames(2)
	print("FAILS: ", fails)
	quit(1 if fails > 0 else 0)

func weapon_data() -> void:
	var items := root.get_node("Items")
	for id in [&"rusted_sword", &"arming_sword", &"estoc"]:
		var w = items.get_def(id)
		check(w.combo_hits == 3 and w.has_finisher(), "%s: 3-hit combo with a finisher" % id)
	var fists = items.get_def(&"fists")
	check(fists.combo_hits == 2 and not fists.has_finisher(), "bare hands: 2 jabs, no finisher")
	for id in [&"crossbow", &"hunting_bow"]:
		check(items.get_def(id).combo_hits == 1, "%s: no combo" % id)
	var text := "\n".join(items.get_def(&"rusted_sword").stat_lines())
	check("Combo   3 hits, finisher x1.5" in text, "sword details show the combo (%s)" % text)
	check("Combo   2 hits" in "\n".join(fists.stat_lines()), "bare hands details show 2 hits")
	check(not ("Combo" in "\n".join(items.get_def(&"crossbow").stat_lines())), "crossbow details show no combo")

func sword_chain() -> void:
	await setup()
	var w = p.weapon
	var light_total: int = w.light_startup + w.light_active + w.light_recovery
	await tap(&"attack_light")
	check(p.attacking and p._combo_step == 0, "first press: hit 1")
	await physics(w.light_startup)  # into the active frames
	await tap(&"attack_light")
	check(p._combo_next == &"light", "a press during hit 1 queues hit 2")
	var t := await wait_step(1)
	var since_start: int = 2 + w.light_startup + 2 + t
	check(t >= 0, "hit 2 starts")
	check(since_start < light_total, "hit 2 cuts hit 1's recovery short (%d < %d ticks)" % [since_start, light_total])
	check(not p._is_finisher(), "hit 2 isn't the finisher")
	check(is_equal_approx(p.attack_hitbox.damage, root.get_node("Stats").weapon_damage(w, false)), "hit 2 does light damage")
	# Hit 2 draws the other way: its first drawn point is the arc's other end.
	await physics(w.light_startup + 1)
	var pts: PackedVector2Array = p._swing.points
	check(p._swing.visible and pts.size() >= 2 and pts[0].y > 0.0, "hit 2 sweeps the other way (starts at %s)" % [pts[0] if pts.size() else null])
	await tap(&"attack_light")
	t = await wait_step(2)
	check(t >= 0 and p._is_finisher(), "hit 3 is the finisher")
	var dmg: float = root.get_node("Stats").weapon_damage(w, false) * w.finisher_damage_mult
	check(is_equal_approx(p.attack_hitbox.damage, dmg), "finisher does x1.5 (%.2f)" % p.attack_hitbox.damage)
	check(is_equal_approx(p.attack_hitbox.knockback, w.light_knockback * w.finisher_knockback_mult), "and shoves x1.6")
	check(p._attack_total() == light_total + w.finisher_startup_bonus + w.finisher_recovery_bonus, "and is slower (%d ticks)" % p._attack_total())
	var outer: float = p._arc_points(false)[4].length()
	check(is_equal_approx(outer, w.light_reach + 10.0 + w.finisher_reach_bonus), "and reaches further (%.0f px)" % outer)
	var tip_angle: float = absf(p._arc_points(false)[0].angle())
	check(is_equal_approx(tip_angle, deg_to_rad(w.finisher_arc_deg)), "in a narrower arc")
	await physics(w.light_startup + w.finisher_startup_bonus)
	await tap(&"attack_light")
	check(p._combo_next == &"", "a press in the finisher doesn't queue a 4th hit")
	check(p._combo_step == 2, "and doesn't cut it short")
	await physics(p._attack_tick - 4)
	await tap(&"attack_light")  # in the last buffer_frames ticks
	t = await wait_step(0, 40)
	check(t >= 0 and p._combo_step == 0, "it buffers a fresh hit 1 instead")
	await wait_idle()
	check(p._combo_step == 0 and p._combo_next == &"", "the chain resets when the swing ends")

func no_press_no_chain() -> void:
	await setup()
	await tap(&"attack_light")
	var t := await wait_idle()
	check(t > 0 and p._combo_step == 0, "no second press: one swing, then idle")
	await tap(&"attack_light")
	check(p.attacking and p._combo_step == 0, "a press after it ends starts over at hit 1")
	await wait_idle()

func heavy_wins() -> void:
	await setup()
	var w = p.weapon
	await tap(&"attack_light")
	await physics(w.light_startup)
	await tap(&"attack_light")
	check(p._combo_next == &"light", "hit 2 queued")
	await tap(&"attack_heavy")
	check(p._combo_next == &"heavy", "a heavy pressed after it replaces the queued light")
	var heavy := false
	for i in 40:
		await physics(1)
		if p._attack_kind == &"heavy":
			heavy = true
			break
	check(heavy and p._combo_step == 0, "and comes out as a heavy")
	await wait_idle()

func stamina_stops() -> void:
	await setup()
	var w = p.weapon
	p.stamina = w.light_cost + 0.5
	await tap(&"attack_light")
	await physics(w.light_startup)
	await tap(&"attack_light")
	check(p._combo_next == &"light", "queued with too little stamina left")
	var t := await wait_step(1, 30)
	check(t < 0, "out of stamina: no hit 2")
	check(not p.attacking or p._combo_step == 0, "hit 1 just recovers")
	await wait_idle()

func full_combo_damage() -> void:
	await setup(&"rusted_sword", 24.0)
	var w = p.weapon
	var base: float = root.get_node("Stats").weapon_damage(w, false)
	await tap(&"attack_light")
	for i in 2:
		await physics(w.light_startup)
		await tap(&"attack_light")
		await wait_step(i + 1)
	await wait_idle()
	var taken: float = 999.0 - dummy.get_node("Health").hp
	check(is_equal_approx(taken, base * (2.0 + w.finisher_damage_mult)), "all 3 hits land on the dummy: %.2f (expected %.2f)" % [taken, base * (2.0 + w.finisher_damage_mult)])

func fists_two_jabs() -> void:
	await setup(&"fists")
	var w = p.weapon
	check(w.id == &"fists", "bare hands in hand")
	await tap(&"attack_light")
	await physics(w.light_startup)
	await tap(&"attack_light")
	var t := await wait_step(1)
	check(t >= 0 and not p._is_finisher(), "jab 2 follows, no finisher")
	check(is_equal_approx(p.attack_hitbox.damage, root.get_node("Stats").weapon_damage(w, false)), "jab 2 does light damage")
	await physics(w.light_startup)
	await tap(&"attack_light")
	check(p._combo_next == &"", "no 3rd jab queued")
	await wait_idle()

func estoc_long_thrust() -> void:
	await setup(&"estoc")
	var w = p.weapon
	var x0: float = p.global_position.x
	await tap(&"attack_light")
	await physics(w.light_startup)
	var first: float = p.global_position.x - x0
	check(absf(first - w.light_lunge) < 2.0, "thrust 1 steps in %.1f px" % first)
	await tap(&"attack_light")
	await wait_step(1)
	await physics(w.light_startup + 1)
	await tap(&"attack_light")
	await wait_step(2)
	x0 = p.global_position.x
	await physics(w.light_startup + w.finisher_startup_bonus)
	var last: float = p.global_position.x - x0
	check(absf(last - w.light_lunge * 2.0) < 3.0, "the finishing thrust steps in twice as far (%.1f px)" % last)
	check(is_equal_approx(p._thrust_points(false)[2].x, w.light_reach + 10.0 + w.finisher_reach_bonus), "and reaches +8 px")
	await wait_idle()

func interrupted() -> void:
	await setup()
	var w = p.weapon
	await tap(&"attack_light")
	await physics(w.light_startup)
	await tap(&"attack_light")
	await wait_step(1)
	await physics(w.light_startup)
	await tap(&"attack_light")
	check(p._combo_next == &"light", "hit 3 queued")
	p._poise_taken = 999.0  # no poise left: this hit staggers
	p.hurtbox.take_hit(1.0, dummy, false)
	await physics(1)
	check(not p.attacking and p._combo_step == 0 and p._combo_next == &"", "a stagger drops the chain")

## Sprint east for `ticks` (Space + right held), then press light while still holding.
func sprint_then_light(ticks: int = 20) -> void:
	Input.action_press(&"move_right")
	Input.action_press(&"dodge")
	await physics(ticks)
	check(p.sprinting, "sprinting before the swing")
	await tap(&"attack_light")
	Input.action_release(&"dodge")
	Input.action_release(&"move_right")

func running_attack() -> void:
	await setup()
	var w = p.weapon
	p._facing = Vector2.UP  # a stale facing; the run decides
	await sprint_then_light()
	check(p.attacking and p._attack_variant == &"run" and p._combo_step == 0, "a light press while sprinting is a running attack")
	check(p._facing.is_equal_approx(Vector2.RIGHT), "it swings along the run")
	var base: float = root.get_node("Stats").weapon_damage(w, false)
	check(is_equal_approx(p.attack_hitbox.damage, base * w.run_damage_mult), "x1.3 damage (%.2f)" % p.attack_hitbox.damage)
	check(is_equal_approx(p.attack_hitbox.knockback, w.light_knockback * w.run_knockback_mult), "x1.5 shove")
	check(p._attack_total() == w.light_startup + w.light_active + w.light_recovery + w.run_startup_bonus + w.run_recovery_bonus, "slower: %d ticks" % p._attack_total())
	var x0: float = p.global_position.x
	await wait_idle()
	var slid: float = p.global_position.x - x0
	check(slid > 15.0, "it slides on the momentum (%.1f px)" % slid)
	# Stamina: run cost x1.5.
	await setup()
	p.stamina = 20.0
	Input.action_press(&"move_right")
	Input.action_press(&"dodge")
	await physics(14)
	var before: float = p.stamina
	await tap(&"attack_light")
	Input.action_release(&"dodge")
	Input.action_release(&"move_right")
	var spent: float = before - p.stamina
	check(spent >= w.light_cost * w.run_cost_mult - 0.01 and spent < w.light_cost * w.run_cost_mult + 0.3, "costs x1.5 stamina (%.2f, sprint drain included)" % spent)
	# Chains into hit 2, a plain one.
	await physics(w.light_startup + w.run_startup_bonus + 1)
	await tap(&"attack_light")
	var t := await wait_step(1)
	check(t >= 0 and p._attack_variant == &"", "it opens a combo: hit 2 follows, a plain hit")
	await wait_idle()

func running_grace() -> void:
	await setup()
	Input.action_press(&"move_right")
	Input.action_press(&"dodge")
	await physics(30)  # sprints 20 ticks, so the release is no roll
	Input.action_release(&"dodge")
	Input.action_release(&"move_right")
	await physics(12)
	await tap(&"attack_light")
	check(p.attacking and p._attack_variant == &"", "a light press well after the sprint stops is a plain hit")
	await wait_idle()

## Roll east, pressing light near the roll's end (buffered).
func roll_then_light() -> void:
	Input.action_press(&"move_right")
	await tap(&"dodge")
	Input.action_release(&"move_right")
	check(p.rolling, "rolling")
	await physics(p._roll_tick - 4)
	await tap(&"attack_light")
	for i in 10:
		if p.attacking:
			break
		await physics(1)

func roll_attack() -> void:
	await setup()
	var w = p.weapon
	await roll_then_light()
	check(p.attacking and p._attack_variant == &"roll", "a light press just after a roll is a roll attack")
	check(p._attack_frames().x == maxi(w.light_startup - w.roll_startup_cut, 2), "with a quicker startup (%d)" % p._attack_frames().x)
	check(is_equal_approx(p.attack_hitbox.damage, root.get_node("Stats").weapon_damage(w, false) * w.roll_damage_mult), "x1.2 damage")
	var x0: float = p.global_position.x
	await physics(p._attack_frames().x)
	check(absf(p.global_position.x - x0 - w.roll_lunge) < 2.0, "and a 10 px step-in (%.1f)" % (p.global_position.x - x0))
	await tap(&"attack_light")
	var t := await wait_step(1)
	check(t >= 0 and p._attack_variant == &"", "it chains into hit 2")
	await wait_idle()
	# The estoc's roll thrust steps in its own lunge plus the roll's.
	await setup(&"estoc")
	w = p.weapon
	await roll_then_light()
	x0 = p.global_position.x
	await physics(p._attack_frames().x)
	check(absf(p.global_position.x - x0 - (w.light_lunge + w.roll_lunge)) < 2.0, "estoc roll thrust steps in 24 px (%.1f)" % (p.global_position.x - x0))
	await wait_idle()

func roll_window() -> void:
	await setup()
	Input.action_press(&"move_right")
	await tap(&"dodge")
	Input.action_release(&"move_right")
	while p.rolling:
		await physics(1)
	await physics(16)
	await tap(&"attack_light")
	check(p.attacking and p._attack_variant == &"", "a light press well after a roll is a plain hit")
	await wait_idle()
	await setup()
	await roll_then_light()
	p._poise_taken = 999.0
	p.hurtbox.take_hit(1.0, dummy, false)
	await physics(1)
	check(not p.attacking and p._since_roll > 100, "a stagger forgets the roll")

func shots_stay_plain() -> void:
	await setup(&"crossbow")
	await sprint_then_light()
	check(p._attack_variant == &"", "a crossbow shot while sprinting is a normal shot")
	check(not ("Run" in "\n".join(p.weapon.stat_lines())), "crossbow details show no run attack")
	check("Run / roll attack x1.3 / x1.2" in "\n".join(root.get_node("Items").get_def(&"rusted_sword").stat_lines()), "sword details show run / roll attacks")
	await wait_idle(120)
