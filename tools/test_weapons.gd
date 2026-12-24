extends SceneTree
## Headless checks for the Estoc, the Crossbow and the Hunting Bow: thrust and
## slash hitboxes, shots, reload, cancelling, ripostes, placement.
##   HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_weapons.gd
## Refuses to run against the real save (it resets progress).

const AREAS := "res://scenes/areas/"
const NEW := [&"estoc", &"crossbow", &"hunting_bow"]
var fails := 0
var stats: Node
var inv: Node
var items: Node
var saves: Node
var p: Node      ## the player, in the test room at the origin
var dummy: Node

func check(cond: bool, msg: String) -> void:
	if not cond:
		fails += 1
		print("FAIL: ", msg)
	else:
		print("ok: ", msg)

func near(a: float, b: float, tol: float = 0.01) -> bool:
	return absf(a - b) < tol

func frames(n: int) -> void:
	for i in n:
		await process_frame

func physics(n: int) -> void:
	for i in n:
		await physics_frame

func load_scene(id: String) -> Node:
	change_scene_to_file(AREAS + id + ".tscn")
	await frames(6)
	return current_scene

func press(action: StringName) -> void:
	Input.action_press(action)

func release(action: StringName) -> void:
	Input.action_release(action)

func tap(action: StringName, ticks: int = 2) -> void:
	press(action)
	await physics(ticks)
	release(action)
	await physics(1)

## Test room with only the player (facing east, no mouse) and the dummy.
func setup(weapon: StringName, dummy_at: Vector2 = Vector2(100, 0)) -> void:
	for a in [&"attack_light", &"attack_heavy", &"dodge", &"block"]:
		release(a)
	await load_scene("test_room")
	for e in get_nodes_in_group(&"enemies"):
		if e.name != "TrainingDummy":
			e.free()
	p = current_scene.get_node("Player")
	p.use_mouse_aim = false
	p.global_position = Vector2.ZERO
	p._facing = Vector2.RIGHT
	dummy = current_scene.get_node("TrainingDummy")
	dummy.global_position = dummy_at
	if weapon != &"":
		if inv.count(weapon) == 0:
			inv.add(weapon)
		inv.equip_weapon(inv.active_slot, weapon)
	await physics(3)

func hurt() -> float:
	return dummy.get_node("Health").max_hp - dummy.get_node("Health").hp

func shots() -> Array:
	return get_nodes_in_group(&"player_shots").filter(func(s): return not s.is_queued_for_deletion())

## Ticks until the player is free again (0 = never within `limit`).
func until_free(limit: int = 200) -> int:
	for i in limit:
		if not p.attacking:
			return i
		await physics_frame
	return 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not OS.has_environment("HABITREA_SAVE"):
		print("Set HABITREA_SAVE (e.g. user://test_save.json): this test resets progress.")
		quit(2)
		return
	stats = root.get_node("Stats")
	inv = root.get_node("Inventory")
	items = root.get_node("Items")
	saves = root.get_node("SaveSystem")
	root.get_node("Feel").hitstop_enabled = false  # tick counts below
	saves.reset_progress()
	await frames(4)
	await _test_equip()
	await _test_swords()
	await _test_estoc()
	await _test_crossbow()
	await _test_charge()
	await _test_cleanup()
	await _test_bow()
	await _test_hits()
	await _test_placed()
	saves.reset_progress()
	check(NEW.all(func(id): return inv.count(id) == 0), "reset progress clears the weapons")
	await frames(4)
	print("%d FAILS" % fails if fails else "ALL PASS")
	quit(1 if fails else 0)

func _test_equip() -> void:
	print("--- equip and stat lines")
	await setup(&"")
	var menu = root.get_node("InventoryMenu")
	menu._dev_give_all()
	for id in NEW:
		check(inv.count(id) == 1, "dev 'give all items' gives %s" % id)
		inv.equip_weapon(0, id)
		check(p.weapon.id == id and items.is_weapon(id), "%s equips" % id)
		var text := "\n".join(p.weapon.stat_lines())
		check("Light" in text and "Heavy" in text and "Weight" in text and "%" not in text.replace("0%", "").replace("5%", ""), "%s stat lines: %s" % [id, text.replace("\n", " | ")])
		check(p.weapon.weight > 0.0 and near(inv.equip_weight(), p.weapon.weight), "%s counts toward the equip load" % id)
	check("Reload" in "\n".join(items.get_def(&"crossbow").stat_lines()), "crossbow shows its reload")
	check("Riposte x3" in "\n".join(items.get_def(&"estoc").stat_lines()), "estoc shows its riposte")
	inv.equip_weapon(0, &"crossbow")
	saves.save_game()
	inv.equip_weapon(0, &"rusted_sword")
	saves.load_game()
	check(inv.active_weapon().id == &"crossbow", "saved and loaded")

func _test_swords() -> void:
	print("--- swords unchanged")
	# id -> light, heavy: [damage, cost, ticks, reach edge, half angle]
	var expected := {
		&"rusted_sword": [[3.0, 3.0, 24, 34.0, 55.0], [6.0, 5.0, 56, 42.0, 75.0]],
		&"arming_sword": [[4.0, 3.0, 24, 38.0, 50.0], [8.0, 6.0, 58, 46.0, 70.0]],
	}
	for id in expected:
		await setup(id)
		check(p.crit_multiplier == 2.0 and p.weapon.can_block and not p.weapon.is_ranged(), "%s: riposte x2, can block" % id)
		for i in 2:
			var e: Array = expected[id][i]
			p.stamina = 20.0
			p._start_attack([&"light", &"heavy"][i])
			var pts: PackedVector2Array = p._attack_shape.shape.points
			check(near(p.attack_hitbox.damage, e[0]) and near(p.stamina, 20.0 - e[1]) and p._attack_tick == e[2], "%s %d: damage, stamina, ticks" % [id, i])
			check(pts.size() == 10 and pts[0] == Vector2.ZERO and near(pts[5].x, e[3]) and near(pts[1].angle(), -deg_to_rad(e[4])), "%s %d: same wedge" % [id, i])
			p._end_attack()

func _swing_at(pos: Vector2, action: StringName) -> float:
	dummy.global_position = pos
	dummy.reset()
	p.global_position = Vector2.ZERO
	p._facing = Vector2.RIGHT
	p.stamina = 20.0
	await physics(3)
	await tap(action)
	await until_free()
	return hurt()

func _test_estoc() -> void:
	print("--- estoc")
	await setup(&"estoc")
	var arming = items.get_def(&"arming_sword")
	var e = p.weapon
	check(e.light_startup < arming.light_startup and e.light_recovery < arming.light_recovery and e.light_damage < arming.light_damage and e.light_cost < arming.light_cost, "light: faster, weaker, cheaper than the Arming Sword")
	check(near(await _swing_at(Vector2(48, 0), &"attack_light"), 2.5), "light thrust hits straight ahead")
	check(await _swing_at(Vector2(28, 28), &"attack_light") == 0.0, "but not a dummy off to the side")
	check(await _swing_at(Vector2(-30, 0), &"attack_light") == 0.0, "nor one behind")
	# playtest 4, D3: the 14 px step-in carries the thrust further
	check(near(await _swing_at(Vector2(66, 0), &"attack_light"), 2.5), "66 px: reached thanks to the step-in")
	check(await _swing_at(Vector2(84, 0), &"attack_light") == 0.0, "84 px is out of light reach, step included")
	check(near(await _swing_at(Vector2(66, 0), &"attack_heavy"), 6.0), "the heavy lunge gets there")
	check(p.global_position.x > 12.0, "stepping forward (%.0f px)" % p.global_position.x)
	check(await _swing_at(Vector2(30, 30), &"attack_heavy") == 0.0, "heavy misses to the side too")
	p._start_attack(&"light")
	p._show_swing(true)
	check(p._swing.points == p._attack_shape.shape.points, "drawn stab = hitbox")
	p._end_attack()
	inv.equip_weapon(0, &"arming_sword")
	check(await _swing_at(Vector2(28, 28), &"attack_light") > 0.0, "the Arming Sword's slash does hit that side dummy")

func _test_crossbow() -> void:
	print("--- crossbow")
	await setup(&"crossbow")
	await tap(&"attack_light")
	check(near(p.stamina, 18.5), "a shot costs 1.5 stamina")
	await physics(8)
	check(shots().size() == 1 and near(shots()[0].speed, 520.0), "one fast bolt")
	press(&"attack_light")  # mashing during recovery and reload
	await physics(15)
	release(&"attack_light")
	check(near(hurt(), 6.0), "the bolt hits the dummy for 6")
	check(shots().is_empty(), "and is gone")
	check(p._unloaded.has(&"crossbow") and p._reload_tick > 0 and p._reload_bar.visible, "reloading by itself")
	press(&"move_up")
	p._process_reload(Vector2.UP)
	release(&"move_up")
	var fired := 0
	var ticks := 0
	while p._unloaded.has(&"crossbow") and ticks < 200:
		await tap(&"attack_light", 1)
		fired += shots().size()
		ticks += 2
	check(fired == 0 and ticks > 80 and ticks < 120, "can't fire until reloaded (%d more ticks)" % ticks)
	await until_free()
	await physics(12)
	dummy.reset()
	p._unloaded.clear()
	p._cancel_reload()
	await tap(&"attack_light")
	await physics(25)
	check(near(hurt(), 6.0), "fires again once loaded")

	# Lock-on aims.
	await setup(&"crossbow", Vector2(0, 90))
	p.lock_on._set_target(dummy)
	await tap(&"attack_light")
	await physics(30)
	check(near(hurt(), 6.0), "locked on: aims at the target, not where the player faces")

	# Walls stop it; nothing behind one is hit.
	await setup(&"crossbow", Vector2(230, 0))
	await tap(&"attack_light")
	await physics(40)
	check(hurt() == 0.0 and shots().is_empty(), "a wall stops the bolt")
	# Point blank, bodies nearly on top of each other.
	await setup(&"crossbow", Vector2(4, 0))
	await tap(&"attack_light")
	await physics(20)
	check(near(hurt(), 6.0), "hits point blank")

	for id in [&"crossbow", &"hunting_bow"]:
		await setup(id)
		press(&"block")
		await physics(4)
		check(not p.blocking and near(p.stamina, 20.0), "no blocking with %s" % id)
		release(&"block")

func _test_charge() -> void:
	print("--- aimed shot")
	await setup(&"crossbow")
	press(&"attack_heavy")
	await physics(20)
	check(p._charge_tick > 0 and p._aim_line.visible and p._aim_line.width == 1.0 and shots().is_empty(), "holding: thin aim line, no shot")
	await physics(24)
	check(p._aim_line.width == 3.0 and shots().is_empty(), "steady: thick line, still held")
	check(near(p._aim_line.points[1].x, 144.0, 1.5), "the line stops at the wall (%.0f)" % p._aim_line.points[1].x)
	release(&"attack_heavy")
	await physics(3)
	check(not p._aim_line.visible and shots().size() == 1 and near(shots()[0].damage, 10.0), "release fires for 10")
	await physics(20)
	check(near(hurt(), 10.0), "and hits")
	await setup(&"crossbow")
	await tap(&"attack_heavy", 20)
	await physics(25)
	check(hurt() > 6.0 and hurt() < 10.0, "half steadied: in between (%.1f)" % hurt())
	await setup(&"crossbow")
	press(&"attack_heavy")
	await physics(140)
	release(&"attack_heavy")
	check(near(hurt(), 10.0), "held too long, it fires by itself")

func _test_cleanup() -> void:
	print("--- interrupted shots and reloads")
	# Roll out of the aim: no shot, still loaded.
	await setup(&"crossbow")
	press(&"attack_heavy")
	await physics(15)
	await tap(&"dodge")
	await physics(2)
	check(p.rolling and not p.attacking and not p._aim_line.visible and p.sprite.scale == Vector2.ONE, "roll cancels the aim")
	release(&"attack_heavy")
	await physics(40)
	check(shots().is_empty() and hurt() == 0.0 and p._unloaded.is_empty(), "nothing fired, still loaded")

	# Roll out of a reload: starts over.
	await tap(&"attack_light")
	await physics(50)
	var left: int = p._reload_tick
	check(left > 0 and left < 90, "reload under way (%d left)" % left)
	await tap(&"dodge")
	await physics(2)
	check(p.rolling and p._reload_tick == 0 and not p._reload_bar.visible and p._unloaded.has(&"crossbow"), "roll cancels the reload")
	await physics(26)
	check(p._reload_tick > 65, "it starts over after the roll (%d left)" % p._reload_tick)

	# Stagger during a reload, then during an aim.
	p.hurtbox.take_hit(1.0, dummy)
	check(p._reload_tick == 0 and not p._reload_bar.visible, "a hit cancels the reload")
	await setup(&"crossbow")
	press(&"attack_heavy")
	await physics(15)
	p.hurtbox.take_hit(1.0, dummy)
	check(not p.attacking and p._charge_tick == -1 and not p._aim_line.visible, "a hit cancels the aim")
	release(&"attack_heavy")
	await physics(30)
	check(shots().is_empty(), "and the shot")

	# Weapon swap mid-reload and mid-aim.
	inv.equip_weapon(1, &"rusted_sword")
	await tap(&"attack_light")
	await physics(40)
	check(p._reload_tick > 0, "reloading")
	await tap(&"switch_weapon")
	check(p.weapon.id == &"rusted_sword" and p._reload_tick == 0 and not p._reload_bar.visible, "X puts the crossbow away mid-reload")
	await tap(&"attack_light")
	check(p.attacking and p.attack_hitbox.damage == 3.0, "the sword swings at once")
	await until_free()
	await tap(&"switch_weapon")
	await physics(2)
	check(p._reload_tick > 65, "back in hand, it still has to reload")
	p._reset_ranged()
	press(&"attack_heavy")
	await physics(15)
	inv.equip_weapon(0, &"hunting_bow")
	check(not p.attacking and not p._aim_line.visible, "swapping in the menu cancels the aim")
	release(&"attack_heavy")
	inv.equip_weapon(0, &"crossbow")
	await physics(3)

	# Inventory opened while aiming.
	press(&"attack_heavy")
	await physics(15)
	var menu = root.get_node("InventoryMenu")
	menu.open()
	await physics(2)
	check(not p.attacking and shots().is_empty(), "opening the inventory cancels the aim")
	menu.close()
	release(&"attack_heavy")
	await physics(12)

	# Death and respawn.
	press(&"attack_heavy")
	await physics(15)
	p._on_died()
	check(not p.attacking and not p._aim_line.visible, "death cancels the aim")
	release(&"attack_heavy")
	p._unloaded[&"crossbow"] = true
	p.respawn(Vector2.ZERO)
	check(p._unloaded.is_empty() and p._reload_tick == 0, "respawn: loaded")

	# Scene change with a bolt in the air and a reload running.
	await setup(&"crossbow", Vector2(0, 150))
	await tap(&"attack_light")
	await physics(9)
	check(shots().size() == 1, "bolt in the air")
	await setup(&"")
	check(shots().is_empty() and p._unloaded.is_empty() and not p.attacking and not p._reload_bar.visible, "gone in the next room, crossbow loaded")

func _test_bow() -> void:
	print("--- hunting bow")
	await setup(&"hunting_bow")
	await tap(&"attack_light")
	await physics(40)
	check(near(hurt(), 3.0), "a quick arrow hits for 3")
	check(p._unloaded.is_empty() and p._reload_tick == 0, "no reload")
	dummy.reset()
	press(&"attack_heavy")
	await physics(52)
	release(&"attack_heavy")
	await physics(3)
	check(shots().size() == 1 and near(shots()[0].speed, 520.0), "a full draw flies faster")
	await physics(20)
	check(near(hurt(), 8.0), "and hits for 8")

func _test_hits() -> void:
	print("--- buffs, ripostes, smite")
	await setup(&"crossbow")
	inv.add(&"shard_of_light")
	stats.apply_item_buff(items.get_def(&"shard_of_light"))
	await tap(&"attack_light")
	await physics(8)
	check(shots().size() == 1 and shots()[0].empowered, "Shard of Light: golden bolt")
	await physics(20)
	check(near(hurt(), 7.2), "and +20%% on the hit (%.1f)" % hurt())
	stats.clear_item_buffs()
	stats.level_up({&"strength": 5})
	check(near(stats.weapon_damage(items.get_def(&"crossbow"), false), 6.0), "Strength does nothing for the crossbow")
	check(stats.weapon_damage(items.get_def(&"hunting_bow"), false) > 3.0, "and a little for the bow")

	# Ripostes on a real enemy: the weapon that hits decides the multiplier.
	await setup(&"estoc")
	var orc = load("res://scenes/enemies/mutated_orc.tscn").instantiate()
	orc.position = Vector2(0, 100)
	current_scene.add_child(orc)
	orc.set_physics_process(false)
	await physics(2)
	orc.open_riposte()
	orc.hurtbox.take_hit(2.0, p)
	check(near(orc.health.max_hp - orc.health.hp, 6.0), "estoc riposte x3")
	orc.health.reset()
	inv.equip_weapon(0, &"crossbow")
	p._facing = Vector2.DOWN
	await tap(&"attack_light")
	await physics(8)
	inv.equip_weapon(0, &"estoc")
	orc.open_riposte()
	await physics(15)
	check(near(orc.health.max_hp - orc.health.hp, 12.0), "a bolt in flight keeps its own x2 (%.1f)" % (orc.health.max_hp - orc.health.hp))
	inv.equip_weapon(0, &"crossbow")
	await setup(&"crossbow", Vector2(30, 0))
	await tap(&"debug_smite")
	await until_free()
	check(hurt() == 30.0 and shots().is_empty() and p._unloaded.is_empty(), "the debug smite still swings")

func _test_placed() -> void:
	print("--- placement")
	saves.reset_progress()  # reloads the first room
	await frames(6)
	for row in [["castle_ramparts", "Crossbow", &"crossbow"], ["castle_library", "Estoc", &"estoc"]]:
		await load_scene(row[0])
		var n = current_scene.get_node_or_null(row[1])
		check(n != null and n.item == String(row[2]), "%s in %s" % [row[1], row[0]])
		if n:
			n.pick_up()
			check(inv.count(row[2]) == 1, "%s goes in the bag" % row[2])
	var bows := 0
	for file in DirAccess.get_files_at(AREAS):
		if file.ends_with(".tscn"):
			bows += FileAccess.get_file_as_string(AREAS + file).count("hunting_bow")
	check(bows == 0, "the Hunting Bow isn't placed anywhere")
