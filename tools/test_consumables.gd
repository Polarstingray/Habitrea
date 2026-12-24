extends SceneTree
## Headless checks for consumables, timed buffs and enemy loot: shards and
## relics, expiry, doors, menus, saves, HUD timers, seeded drops, pickups.
##   HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_consumables.gd
## Refuses to run against the real save (it resets progress).

const AREAS := "res://scenes/areas/"
const ENEMIES := "res://scenes/enemies/"
## [scene, node name, item id]
const PLACED := [
	["east_grounds", "BarracksPurse", &"nobles_purse"],
	["east_grounds", "OrchardShard", &"shard_of_might"],
	["castle_west", "WellCoin", &"faded_coin"],
	["castle_upper", "U2Shard", &"shard_of_sacrifice"],
	["castle_upper", "U3Coin", &"faded_coin"],
	["castle_upper", "U4Shard", &"shard_of_light"],
	["castle_library", "ScriptoriumPurse", &"nobles_purse"],
	["castle_library", "MapRoomShard", &"shard_of_might"],
]
## Expected drop chance per enemy: relics, shards.
const TABLES := {
	"drunk_goblin": [0.08, 0.0], "crossbow_goblin": [0.08, 0.0],
	"mutated_goblin": [0.15, 0.05], "mutated_orc": [0.15, 0.05],
	"fallen_orc_king": [0.0, 0.0],
}
var fails := 0
var stats: Node
var gs: Node
var inv: Node
var items: Node
var saves: Node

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

## Use one `id` through the player, to the end of the animation.
func use(p: Node, id: StringName) -> void:
	if inv.count(id) == 0:
		inv.add(id)
	check(p._try_use(id), "can use %s" % id)
	while p.using_item:
		p._process_use()

func source(id: StringName) -> String:
	return stats.ITEM_SOURCE + id

## Let every timer run down to `left` seconds, without waiting for it.
func fast_forward(left: float) -> void:
	for m in stats.modifiers:
		if m.time_left != stats.PERMANENT:
			m.time_left = left

func hud_texts() -> Array:
	var hud = current_scene.find_children("*", "CanvasLayer", true, false).filter(func(n): return "_effect_labels" in n)[0]
	return hud._effect_labels.values().map(func(l): return l.text)

func dropped() -> Array:
	return current_scene.get_children().filter(func(n): return "drop" in n and not n.drop.is_empty() and not n.is_queued_for_deletion())

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not OS.has_environment("HABITREA_SAVE"):
		print("Set HABITREA_SAVE (e.g. user://test_save.json): this test resets progress.")
		quit(2)
		return
	stats = root.get_node("Stats")
	gs = root.get_node("GameState")
	inv = root.get_node("Inventory")
	items = root.get_node("Items")
	saves = root.get_node("SaveSystem")
	saves.reset_progress()
	await frames(4)
	await load_scene("test_room")
	var p = current_scene.get_node("Player")
	p.set_physics_process(false)
	await _test_buffs(p)
	await _test_doors_and_saves()
	await _test_drops()
	await _test_placed()
	saves.reset_progress()
	check(stats.modifiers.is_empty() and gs.dropped_items.is_empty() and inv.count(&"faded_coin") == 0, "reset progress clears buffs, drops and items")
	await frames(4)
	print("%d FAILS" % fails if fails else "ALL PASS")
	quit(1 if fails else 0)

func _test_buffs(p: Node) -> void:
	print("--- buffs and relics")
	# Discipline: Vitality and Endurance up, share of HP kept.
	p.health.damage(10.0)
	use(p, &"shard_of_might")
	check(p.health.max_hp == 28.0 and near(p.health.hp, 14.0), "Might: 28 max HP, still half full")
	check(near(stats.equip_load_capacity(), 28.0), "Might: 28 equip load (18 + 4 x 2.5)")
	check(inv.count(&"shard_of_might") == 0, "the shard is used up")
	fast_forward(5.0)
	use(p, &"shard_of_might")
	check(near(stats.time_left(source(&"shard_of_might")), 60.0) and p.health.max_hp == 28.0, "a second one restarts the timer, no stronger")

	# Sacrifice next to it: Strength up, Vitality down.
	var sword = inv.active_weapon()
	var base: float = sword.light_damage
	use(p, &"shard_of_sacrifice")
	check(p.health.max_hp == 22.0, "Sacrifice stacks with it: 22 max HP")
	check(near(stats.weapon_damage(sword, false), base * (1.0 + sword.str_scaling * 0.64)), "Sacrifice: stronger hits")
	check(stats.timed_effects().size() == 2, "one timer per item, not per stat")
	fast_forward(0.05)
	await physics(10)
	check(stats.modifiers.is_empty() and p.health.max_hp == 20.0 and near(p.health.hp, 10.0), "both expire, back to 10/20 HP")

	# Light: weapon hits, golden slash.
	use(p, &"shard_of_light")
	check(near(stats.weapon_damage(sword, false), base * 1.2) and near(stats.weapon_damage(sword, true), sword.heavy_damage * 1.2), "Light: +20% weapon damage")
	p.use_mouse_aim = false
	p._start_attack(&"light")
	check(near(p.attack_hitbox.damage, base * 1.2), "the swing carries it")
	p._show_swing(true)
	check(p._swing.default_color == p.EMPOWERED_SWING and p._swing.width == 4.0, "golden, thicker slash")
	p._end_attack()

	# HUD, and the clock: runs in play, stops in menus and while paused.
	await frames(2)
	check(hud_texts() == ["Shard of Light (Weapon damage +20%)  0:45"], "HUD timer says what it does %s" % [hud_texts()])
	check(stats.pending_toasts.any(func(t): return t.text.begins_with("Shard of Light (Weapon damage +20%) for")), "using it queues a toast")
	stats.add_modifier("task:fitness", &"vitality", 1.0, 1.0, 3900.0, "Went running")
	stats.add_modifier("always", &"vitality", 1.0)
	await frames(2)
	check(hud_texts().size() == 2 and hud_texts()[1].begins_with("Went running  1:0"), "HUD lists any timed source %s" % [hud_texts()])
	stats.remove_modifiers("task:fitness")
	stats.remove_modifiers("always")
	var t0: float = stats.time_left(source(&"shard_of_light"))
	await physics(30)
	var t1: float = stats.time_left(source(&"shard_of_light"))
	check(near(t0 - t1, 0.5, 0.1), "half a second of play costs half a second (%.2f)" % (t0 - t1))
	var menu = root.get_node("InventoryMenu")
	menu.open()
	t0 = stats.time_left(source(&"shard_of_light"))
	await physics(20)
	check(menu.is_open and stats.time_left(source(&"shard_of_light")) == t0, "stops in the inventory")
	check(menu._stats_text().contains("Shard of Light (Weapon damage +20%):  0:4"), "Stats tab lists it")
	menu.close()
	paused = true
	await physics(20)
	check(stats.time_left(source(&"shard_of_light")) == t0, "stops while paused")
	paused = false
	fast_forward(0.05)
	await physics(10)
	check(hud_texts().is_empty(), "HUD timer gone when it ends")
	p._start_attack(&"light")
	p._show_swing(true)
	check(p._swing.default_color == p.SWING and near(p.attack_hitbox.damage, base), "plain slash again")
	p._end_attack()

	# The draught works as before, through the same system.
	p.stamina = 0.0
	p._regen_timer = 0.0
	p._regen(1.0)
	check(near(p.stamina, 2.0), "stamina regen 2/s")
	p._regen_timer = 2.0
	use(p, &"stamina_draught")
	check(near(p._regen_timer, 0.9), "draught shortens the running delay to 0.9s")
	p.stamina = 0.0
	p._regen_timer = 0.0
	p._regen(1.0)
	check(near(p.stamina, 5.0), "draught: 5/s")
	p._spend(1.0)
	check(near(p._regen_timer, 0.9), "draught: delay 0.9s after a spend")
	check(near(stats.time_left(source(&"stamina_draught")), 20.0, 0.1), "draught lasts 20s")

	# Relics.
	var had: int = gs.currency
	use(p, &"faded_coin")
	check(gs.currency == had + 40, "Faded Coin gives 40")
	use(p, &"nobles_purse")
	check(gs.currency == had + 240, "Noble's Purse gives 200")
	inv.add(&"faded_coin")
	p._try_use(&"faded_coin")
	p._process_use()
	p._end_use()  # what a hit does
	check(gs.currency == had + 240 and inv.count(&"faded_coin") == 0, "a hit before it lands wastes it, like any item")

func _test_doors_and_saves() -> void:
	print("--- doors, saves, death")
	var p = current_scene.get_node("Player")
	fast_forward(15.0)
	inv.add(&"shard_of_might")
	use(p, &"shard_of_might")
	p.health.reset()
	gs.travel(p, AREAS + "castle_ground.tscn", Vector2(0, -2690))
	await frames(6)
	p = current_scene.get_node("Player")
	p.set_physics_process(false)
	check(current_scene.scene_file_path == AREAS + "castle_ground.tscn", "through a door")
	var left: float = stats.time_left(source(&"stamina_draught"))
	check(left > 13.0 and left <= 15.0 and p.health.max_hp == 28.0 and p.health.hp == 28.0, "both buffs carried, 28/28 HP")
	check(hud_texts().size() == 2, "the new room's HUD shows them")

	fast_forward(12.5)
	saves.save_game()
	stats.reset()
	check(saves.load_game() and near(stats.time_left(source(&"shard_of_might")), 12.5) and stats.max_hp() == 28.0, "saved with 12.5s left")
	# x2.5 from the draught, x1.12 from the Shard of Might's +4 Endurance (Endurance speeds up stamina recovery).
	check(near(stats.derived(&"stamina_regen"), 2.5 * 1.12) and stats.timed_effects()[0].label.begins_with("Stamina Draught ("), "the draught too")
	var f := FileAccess.open(saves.SAVE_PATH, FileAccess.WRITE)
	f.store_string('{"currency": 7, "stats": {"level": 2}}')
	f.close()
	check(saves.load_game() and gs.currency == 7 and stats.timed_effects().is_empty(), "a save from before buffs loads, none active")

	# Death ends item buffs, not other sources; the relic in the bag stays.
	stats.apply_item_buff(items.get_def(&"shard_of_sacrifice"))
	stats.add_modifier("task:fitness", &"vitality", 1.0, 1.0, 100.0, "Went running")
	inv.add(&"nobles_purse")
	gs.currency = 30
	gs.drop_item(&"faded_coin", p.global_position + Vector2(100, 0))
	await frames(2)
	check(dropped().size() == 1, "loot on the floor")
	p.health.damage(1000.0)
	check(not stats.has_modifiers(source(&"shard_of_sacrifice")) and stats.has_modifiers("task:fitness"), "death ends item buffs only")
	check(gs.currency == 0 and inv.count(&"nobles_purse") == 1, "death drops currency, not relics")
	var wait := 0
	while (gs.dropped_items.size() > 0 or paused) and wait < 1200:
		await process_frame
		wait += 1
	await frames(10)
	check(gs.dropped_items.is_empty() and dropped().is_empty(), "loot vanishes on death")
	stats.reset()

func _test_drops() -> void:
	print("--- enemy loot")
	const ROLLS := 20000
	for id in TABLES:
		var e = load(ENEMIES + id + ".tscn").instantiate()
		seed(12345)
		var relics := 0
		var shards := 0
		for i in ROLLS:
			for item in e.roll_drops():
				var def = items.get_def(item)
				if def.effect == def.Effect.CURRENCY:
					relics += 1
				else:
					shards += 1
		var want: Array = TABLES[id]
		check(near(float(relics) / ROLLS, want[0]) and near(float(shards) / ROLLS, want[1], 0.006),
			"%s: %.1f%% relic, %.1f%% shard" % [id, 100.0 * relics / ROLLS, 100.0 * shards / ROLLS])
		check(e.drops.all(func(d): return items.has(d.item)), "%s: known items" % id)
		seed(7)
		var a := range(200).map(func(_i): return e.roll_drops())
		seed(7)
		check(a == range(200).map(func(_i): return e.roll_drops()), "%s: same seed, same drops" % id)
		e.free()

	# A real kill, by a hit, in a real room.
	gs.reset_world()
	await load_scene("castle_west")
	var p = current_scene.get_node("Player")
	p.set_physics_process(false)
	var g = current_scene.get_children().filter(func(n): return "drops" in n)[0]
	var sure: Array[Dictionary] = [{"item": &"faded_coin", "chance": 1.0}, {"item": &"shard_of_light", "chance": 1.0}, {"item": &"nobles_purse", "chance": 0.0}]
	g.drops = sure
	var where: Vector2 = g.global_position
	var taken: int = gs.collected_pickups.size()
	g.health.damage(1000.0)
	await frames(3)
	check(dropped().map(func(d): return d.item) == ["faded_coin", "shard_of_light"], "a kill drops its loot %s" % [dropped().map(func(d): return d.item)])
	check(dropped()[0].global_position.distance_to(where) < 8.0, "where the enemy died")
	dropped()[0].pick_up()
	await frames(2)
	check(inv.count(&"faded_coin") == 1 and dropped().size() == 1, "taking it puts it in the bag")
	check(gs.collected_pickups.size() == taken, "loot isn't recorded in collected_pickups")
	saves.save_game()
	check(not FileAccess.get_file_as_string(saves.SAVE_PATH).contains("dropped"), "nor saved")

	# Leave and come back: the rest is still there, the dead enemy adds nothing.
	var name_g := String(g.name)
	await load_scene("castle_ground")
	check(dropped().is_empty(), "not in the next room")
	await load_scene("castle_west")
	check(current_scene.get_node(name_g).dead and dropped().size() == 1 and gs.dropped_items.size() == 1, "still there on return, no second roll")
	gs.reset_world()  # what a rest does
	await frames(2)
	check(dropped().is_empty() and gs.dropped_items.is_empty(), "loot vanishes on rest")

func _test_placed() -> void:
	print("--- placed pickups")
	check(PLACED.size() >= 6 and PLACED.size() <= 10, "%d placed" % PLACED.size())
	for row in PLACED:
		if current_scene.scene_file_path != AREAS + row[0] + ".tscn":
			await load_scene(row[0])
		var n = current_scene.get_node_or_null(row[1])
		check(n != null and n.item == String(row[2]), "%s in %s" % [row[1], row[0]])
		if n == null:
			continue
		var had: int = inv.count(row[2])
		n.pick_up()
		check(inv.count(row[2]) == had + 1, "%s goes in the bag" % row[2])
	await load_scene("castle_library")
	check(not current_scene.has_node("MapRoomShard"), "a placed pickup stays taken")
	var draughts := 0
	for file in DirAccess.get_files_at(AREAS):
		if file.ends_with(".tscn") and file not in ["test_room.tscn", "ambush_room.tscn", "goblin_large_corridor.tscn"]:
			draughts += FileAccess.get_file_as_string(AREAS + file).count('item = "stamina_draught"')
	check(draughts == 1, "still one Stamina Draught in Level 1")
