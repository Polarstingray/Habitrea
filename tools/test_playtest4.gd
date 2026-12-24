extends SceneTree
## Headless checks for the playtest 4 bug fixes (playtests/PLAYTEST-4-FIXES.md, section A):
## Mutated Goblin attacks a player by a wall (A2), no melee hits through walls (A3),
## lock-on attack direction (A4), standing roll toward the lock (A5).
## Section B: bars grow with their max (B1), necklace +5 (B2), level-up preview (B3),
## task categories required and buff toasts (B4), item buffs say what they do (B5).
##   HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_playtest4.gd
## Refuses to run against the real save (it resets progress).

const AREAS := "res://scenes/areas/"
var fails := 0
var p: Node
var dummy: Node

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

func angle_near(a: float, b: float, tol: float = 0.05) -> bool:
	return absf(angle_difference(a, b)) < tol

## Test room with only the player (at the origin, facing east, no mouse) and the dummy.
func setup(dummy_at: Vector2) -> void:
	for a in [&"attack_light", &"attack_heavy", &"dodge", &"block", &"move_left", &"move_right", &"move_up", &"move_down"]:
		Input.action_release(a)
	change_scene_to_file(AREAS + "test_room.tscn")
	await frames(6)
	for e in get_nodes_in_group(&"enemies"):
		if e.name != "TrainingDummy":
			e.free()
	p = current_scene.get_node("Player")
	p.use_mouse_aim = false
	p._move_keys = {}  # Input.action_press has no physical key: don't let the player release it
	p.global_position = Vector2.ZERO
	p._facing = Vector2.RIGHT
	dummy = current_scene.get_node("TrainingDummy")
	dummy.global_position = dummy_at
	await physics(3)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not OS.has_environment("HABITREA_SAVE"):
		print("Set HABITREA_SAVE (e.g. user://test_save.json): this test resets progress.")
		quit(2)
		return
	var saves = root.get_node("SaveSystem")
	saves.reset_progress()
	await frames(4)

	await _goblin_attacks_by_walls()
	await _no_hits_through_walls()
	await _lock_on_attack()
	await _standing_roll()
	await _bars_grow()
	await _level_up_preview()
	await _toasts()
	await _renamed_shard()
	await _crossbow_leads()
	_placements()

	saves.reset_progress()
	await frames(4)
	print("FAILS: ", fails)
	quit(1 if fails > 0 else 0)

# --- A4: the strike goes where the lock-on points --------------------------

func _lock_on_attack() -> void:
	await setup(Vector2(60, 0))
	p.lock_on._set_target(dummy)
	await tap(&"attack_heavy")
	check(p.attacking, "heavy started")
	# The target moves south during the wind-up: the swing follows it.
	dummy.global_position = Vector2(0, 60)
	await physics(4)
	check(angle_near(p.attack_hitbox.rotation, PI / 2), "wind-up turns the hitbox toward the moving target")
	# Steering during the attack doesn't turn the facing away from the hitbox.
	Input.action_press(&"move_left")
	var startup: int = p.weapon.heavy_startup
	await physics(startup)
	check(p.attack_hitbox.active, "heavy is in its active frames")
	check(angle_near(p._facing.angle(), p.attack_hitbox.rotation), "holding A mid-swing keeps the facing on the hitbox")
	check(angle_near(p._swing.rotation, p.attack_hitbox.rotation), "the drawn slash matches the hitbox")
	# Committed: moving the target now doesn't drag the active swing.
	var committed: float = p.attack_hitbox.rotation
	dummy.global_position = Vector2(60, 0)
	await physics(1)
	check(angle_near(p.attack_hitbox.rotation, committed), "the swing is committed once active")
	Input.action_release(&"move_left")
	p.lock_on.release()

	# Without lock-on, steering mid-swing still can't turn the hitbox or the slash.
	await setup(Vector2(200, 0))
	await tap(&"attack_light")
	Input.action_press(&"move_down")
	await physics(p.weapon.light_startup + 1)
	check(angle_near(p.attack_hitbox.rotation, 0.0) and angle_near(p._swing.rotation, 0.0),
		"unlocked: holding S mid-swing keeps the slash east")
	Input.action_release(&"move_down")
	await physics(60)
	check(angle_near(p._facing.angle(), PI / 2) or not p.attacking, "facing follows input again after the attack")

# --- A5: standing roll while locked on --------------------------------------

func _standing_roll() -> void:
	await setup(Vector2(0, -80))
	p.lock_on._set_target(dummy)
	await tap(&"dodge")
	check(p.rolling, "standing tap rolls")
	check(p._roll_dir.distance_to(Vector2.UP) < 0.01, "standing roll while locked on goes toward the target")
	p.lock_on.release()
	await physics(60)

	await setup(Vector2(200, 0))
	p._facing = Vector2.LEFT
	await tap(&"dodge")
	check(p._roll_dir.distance_to(Vector2.LEFT) < 0.01, "standing roll without lock-on goes the way you face")
	await physics(60)

	# Moving while locked on still rolls along the input.
	await setup(Vector2(0, -80))
	p.lock_on._set_target(dummy)
	Input.action_press(&"move_right")
	await physics(2)
	await tap(&"dodge")
	Input.action_release(&"move_right")
	check(p._roll_dir.distance_to(Vector2.RIGHT) < 0.01, "a roll with input goes along the input, lock-on or not")
	p.lock_on.release()
	await physics(60)

# --- A2: Mutated Goblin attacks a player standing by a wall -----------------

## east_grounds with one Mutated Goblin left, aware of the player. Returns it.
func grounds_with_goblin(ppos: Vector2, gpos: Vector2) -> Node:
	for a in [&"move_left", &"move_right", &"move_up", &"move_down"]:
		Input.action_release(a)
	change_scene_to_file(AREAS + "east_grounds.tscn")
	await frames(8)
	var keep: Node = null
	for e in get_nodes_in_group(&"enemies"):
		if keep == null and e.scene_file_path.ends_with("mutated_goblin.tscn"):
			keep = e
		else:
			e.free()
	p = current_scene.get_node("Player")
	p._move_keys = {}
	p.health.max_hp = 9999.0
	p.health.hp = 9999.0
	p.global_position = ppos
	keep.global_position = gpos
	keep.aggro_zone = null
	keep._lines_crossed = true
	keep.knows_player = true
	await physics(2)
	keep._set_state(keep.State.AWARE)
	return keep

## Ticks spent AWARE within attack range without starting an attack (longest run).
func longest_stall(g: Node, ticks: int) -> int:
	var run := 0
	var worst := 0
	for t in ticks:
		await physics(1)
		var in_range: bool = g.global_position.distance_to(p.global_position) <= g.attack_range
		if g.state == g.State.AWARE and in_range:
			run += 1
			worst = maxi(worst, run)
		else:
			run = 0
	return worst

func _goblin_attacks_by_walls() -> void:
	# Stable stalls: walls 16 px wide, 112 px apart, open to the south.
	var g := await grounds_with_goblin(Vector2(1032, -1940), Vector2(1032, -1780))
	check(await longest_stall(g, 300) < 20, "attacks a player standing in a stable stall")
	g = await grounds_with_goblin(Vector2(1300, -1150), Vector2(1300, -1260))
	check(await longest_stall(g, 300) < 20, "attacks a player backed against the yard wall")
	g = await grounds_with_goblin(Vector2(1300, -1700), Vector2(1300, -1620))
	check(await longest_stall(g, 300) < 20, "attacks a player in the open")

# --- A3: no melee hits through walls ----------------------------------------

## Player west of `pos`, an inert Mutated Goblin east of it; one heavy. Damage dealt.
func heavy_across(y: float) -> float:
	var g := await grounds_with_goblin(Vector2(946, y), Vector2(990, y))
	g.set_physics_process(false)  # stands still, never attacks
	p._facing = Vector2.RIGHT
	p.use_mouse_aim = false
	var hp: float = g.health.hp
	await tap(&"attack_heavy")
	await physics(60)
	return hp - g.health.hp

func _no_hits_through_walls() -> void:
	# The first stall wall: x 960..976, y -1984..-1864.
	check(await heavy_across(-1920) == 0.0, "a heavy doesn't hit through a 16 px wall")
	check(await heavy_across(-1840) > 0.0, "the same heavy hits past the wall's end")

# --- B1 / B2: bars as long as their max; the necklace shows ------------------

func _bars_grow() -> void:
	await setup(Vector2(200, 0))
	var hp_bar: ProgressBar = current_scene.find_child("HpBar", true, false)
	var st_bar: ProgressBar = current_scene.find_child("StaminaBar", true, false)
	var hud := hp_bar.owner
	check(is_equal_approx(hp_bar.custom_minimum_size.x, 20.0 * hud.PX_PER_HP), "20 HP bar is 20 x px-per-HP long")
	check(hud._hp_text.text == "20 / 20", "HP numbers on the bar")
	var inv = root.get_node("Inventory")
	inv.add(&"silver_necklace")
	inv.equip_accessory(&"silver_necklace")
	await frames(2)
	check(p.health.max_hp == 25.0, "Silver Necklace: +5 max HP")
	check(is_equal_approx(hp_bar.custom_minimum_size.x, 25.0 * hud.PX_PER_HP), "the HP bar grows with it")
	check(hp_bar.get_children().any(func(c): return c is ColorRect), "the new length flashes")
	check(hud._hp_text.text.ends_with("/ 25"), "numbers follow")
	var stats = root.get_node("Stats")
	stats.add_modifier("test", &"stamina", 20.0)
	await frames(2)
	check(st_bar.custom_minimum_size.x > 20.0 * hud.PX_PER_STAMINA, "the stamina bar grows too")
	stats.add_modifier("test", &"vitality", 500.0)
	await frames(2)
	check(hp_bar.custom_minimum_size.x == hud.MAX_BAR_PX, "bars stop at MAX_BAR_PX")
	stats.remove_modifiers("test")
	inv.equip_accessory(&"")

# --- B3: level-up preview ----------------------------------------------------

func _level_up_preview() -> void:
	await setup(Vector2(200, 0))
	var menu = root.get_node("FragmentMenu")
	var gs = root.get_node("GameState")
	menu.open(current_scene.get_node("Checkpoint"))
	menu.show_page(menu.LEVEL_UP)
	await frames(2)
	check(menu._info_label.text.begins_with("Vitality:"), "the page explains the first attribute")
	menu._show_info(&"endurance")
	check("Equip load" in menu._info_label.text, "Endurance says it is equip load")
	gs.currency = 5000
	check(not ("→" in menu._load_label.text), "nothing staged: load shown once")
	menu.stage(&"endurance", 1)
	check("→" in menu._load_label.text, "staged Endurance previews the new load %s" % menu._load_label.text)
	menu.close()

# --- B4 / B5: toasts for task and item effects --------------------------------

func _toasts() -> void:
	await setup(Vector2(200, 0))
	var stats = root.get_node("Stats")
	var tasks = root.get_node("Tasks")
	var task_menu = root.get_node("TaskMenu")
	var hud: Node = current_scene.find_child("HpBar", true, false).owner
	stats.pending_toasts.clear()
	task_menu.open()
	var t: Dictionary = tasks.add_task("Morning run", tasks.Kind.HABIT, tasks.Rank.EASY, &"fitness")
	tasks.complete_task(t)
	await physics(10)
	check(stats.pending_toasts.size() == 1 and not hud._toast.visible, "a buff started in the task menu waits for it to close")
	task_menu.close()
	await frames(3)
	check(hud._toast.visible and hud._toast.text.begins_with("Morning run: Vitality +2 for"), "then shows: %s" % hud._toast.text)
	tasks.fail_task(t)
	check(stats.pending_toasts.size() == 1 and stats.pending_toasts[0].penalty, "a fail queues a red toast")
	stats.reset()
	tasks.remove_task(t)
	# Item buffs say what they do.
	stats.apply_item_buff(root.get_node("Items").get_def(&"shard_of_might"))
	check(stats.timed_effects()[0].label == "Shard of Might (Vitality +4, Endurance +4)", "shard label: %s" % stats.timed_effects()[0].label)
	stats.reset()

# --- Shard of Discipline -> Shard of Might: old saves --------------------------

func _renamed_shard() -> void:
	var saves = root.get_node("SaveSystem")
	var inv = root.get_node("Inventory")
	var stats = root.get_node("Stats")
	var f := FileAccess.open(saves.SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify({"currency": 0,
		"inventory": {"counts": {"rusted_sword": 1, "shard_of_discipline": 2}, "weapon_slots": ["rusted_sword", ""],
			"hotbar": ["shard_of_discipline", "", "", "", ""]},
		"stats": {"level": 1, "modifiers": [{"source": "item:shard_of_discipline", "stat": "vitality", "add": 4.0,
			"mult": 1.0, "time_left": 30.0, "label": "Shard of Discipline"}]}}))
	f.close()
	check(saves.load_game(), "old save loads")
	check(inv.count(&"shard_of_might") == 2 and inv.count(&"shard_of_discipline") == 0, "old shards become Shards of Might")
	check(inv.hotbar[0] == &"shard_of_might", "and stay on the hotbar")
	var m: Dictionary = stats.modifiers[0] if not stats.modifiers.is_empty() else {}
	check(m.get("source", "") == "item:shard_of_might" and m.get("label", "").begins_with("Shard of Might ("), "a running buff is renamed %s" % [m])
	saves.reset_progress()
	await frames(4)

# --- C2: crossbow goblins lead their shots (reworked after playtest 4) -------

## One crossbow goblin in the stable yard, 150 px south of the player, aware.
## The player walks east the whole time, then on the thick (locked) line:
## "walk" keeps going, "turn" turns back west, "stop" stops. `direct` forces
## the shot kind. `wall_x` > 0 drops a wall north of the goblin from that x
## east, so the led point is hidden behind it (a hallway corner).
## Returns the damage the player took from one shot.
func strafe_shot(direct: bool, on_lock: String, wall_x: float = 0.0) -> float:
	for a in [&"move_left", &"move_right", &"move_up", &"move_down"]:
		Input.action_release(a)
	change_scene_to_file(AREAS + "east_grounds.tscn")
	await frames(8)
	var g: Node = null
	for e in get_nodes_in_group(&"enemies"):
		if g == null and e.scene_file_path.ends_with("crossbow_goblin.tscn"):
			g = e
		else:
			e.free()
	p = current_scene.get_node("Player")
	p._move_keys = {}
	p.health.max_hp = 9999.0
	p.health.hp = 9999.0
	p.global_position = Vector2(1200, -1700)
	g.global_position = Vector2(1200, -1550)
	g.aggro_zone = null
	g._lines_crossed = true
	g.knows_player = true
	g.direct_shot_chance = 1.0 if direct else 0.0
	if wall_x > 0.0:
		var wall := StaticBody2D.new()
		wall.collision_layer = 1
		var cs := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(200, 20)
		cs.shape = rect
		wall.add_child(cs)
		wall.global_position = Vector2(wall_x + 100, -1600)
		current_scene.add_child(wall)
	await physics(2)
	Input.action_press(&"move_right")
	await physics(10)  # up to speed, so the smoothed velocity has caught up
	g._start_charge(p.global_position - g.global_position)
	var locked := false
	for t in 200:
		await physics(1)
		if not locked and g.state == g.State.AIM and g._timer <= g.aim_lock_time:
			locked = true
			if on_lock != "walk":
				Input.action_release(&"move_right")
			if on_lock == "turn":
				Input.action_press(&"move_left")
	for a in [&"move_left", &"move_right"]:
		Input.action_release(a)
	return 9999.0 - p.health.hp

func _crossbow_leads() -> void:
	check(await strafe_shot(false, "walk") > 0.0, "lead shot: a player walking steadily sideways is hit")
	check(await strafe_shot(false, "turn") == 0.0, "lead shot: turning back on the locked line dodges")
	check(await strafe_shot(true, "stop") > 0.0, "direct shot: stopping on the locked line is hit")
	check(await strafe_shot(true, "walk") == 0.0, "direct shot: walking on past it dodges")
	# Walls, checked on the aim itself: goblin 150 px south, player walking east.
	var g: Node = get_nodes_in_group(&"enemies")[0]
	var put_wall := func(at: Vector2, size: Vector2) -> Node:
		var wall := StaticBody2D.new()
		var cs := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = size
		cs.shape = rect
		wall.add_child(cs)
		wall.global_position = at
		current_scene.add_child(wall)
		return wall
	g.global_position = Vector2(1200, -1550)
	p.global_position = Vector2(1200, -1700)
	await physics(2)
	g._direct_shot = false
	g._vel_avg = Vector2(96, 0)
	var to_p: Vector2 = p.global_position - g.global_position
	var free_aim: Vector2 = g._shot_point(to_p)
	check(free_aim.x - to_p.x > 30.0, "open ground: the shot leads %.0f px" % (free_aim.x - to_p.x))
	# a doorframe edge hides the led point but not the player (the hallway miss)
	var frame: Node = put_wall.call(Vector2(1222 + 50, -1640), Vector2(100, 10))
	await physics(2)
	var aim: Vector2 = g._shot_point(to_p)
	check(aim.is_equal_approx(to_p), "led point hidden by a wall: aims at the player instead (%s vs %s)" % [aim, to_p])
	frame.free()
	# a wall right in front of the walking player: the prediction stops there
	put_wall.call(Vector2(1240, -1700), Vector2(20, 200))
	await physics(2)
	aim = g._shot_point(to_p)
	# wall face at x 1230, player radius 10: 20 px of room left
	check(aim.x - to_p.x <= 20.5, "player walking into a wall: no lead past it (%.1f px of room 20)" % (aim.x - to_p.x))
	# the aim line is dev-mode only; the bolt is as fast as the player's light crossbow shot
	var dev: Node = root.get_node("DevMode")
	dev.enabled = false
	g._start_charge(to_p)
	await physics(3)
	check(g.state == g.State.CHARGE and not g.aim_line.visible, "aim line hidden outside dev mode")
	dev.enabled = true
	await physics(2)
	check(g.aim_line.visible, "and shown in dev mode")
	dev.enabled = false
	var bolt: Node = null
	for t in 120:
		await physics(1)
		if bolt == null and not get_nodes_in_group(&"bolts").is_empty():
			bolt = get_nodes_in_group(&"bolts")[0]
			break
	var player_speed: float = (load("res://data/items/crossbow.tres") as Resource).light_speed
	check(bolt != null and is_equal_approx(bolt.speed, player_speed), "goblin bolt flies at the player's light shot speed (%s vs %s)" % [bolt.speed if bolt else -1, player_speed])

# --- C3 / C4 / C5: placements --------------------------------------------------

const LEVEL1 := ["castle_courtyard", "east_grounds", "west_grounds", "castle_ground", "castle_west", "castle_east",
	"castle_upper", "castle_library", "castle_ramparts", "royal_corridor", "castle_undercroft"]

func _placements() -> void:
	var shards := []
	for id in LEVEL1:
		var scene: Node = load(AREAS + id + ".tscn").instantiate()
		for n in scene.get_children():
			if n.scene_file_path.ends_with("shard_pickup.tscn") and n.get("item") == &"health_shard":
				shards.append("%s/%s" % [id, n.name])
		if id == "castle_undercroft":
			var frag: Node2D = scene.get_node("FragmentVault")
			var on := scene.get_children().filter(func(f): return f is Polygon2D and f.name.ends_with("Floor") \
				and Geometry2D.is_point_in_polygon(frag.position, f.polygon)).map(func(f): return String(f.name))
			check(on.size() == 1 and on[0].begins_with("LadderLanding"), "vault Fragment stands on the dry landing %s" % [on])
			var stand: Vector2 = frag.position + Vector2(0, 28)
			var water := scene.get_children().filter(func(f): return f is Polygon2D and f.name.begins_with("FloodedVault") \
				and Geometry2D.is_point_in_polygon(stand, f.polygon))
			check(water.is_empty(), "resting there puts you out of the water too")
		if id == "castle_ground":
			var chest: Node2D = scene.get_node_or_null("GuardChestplate")
			check(chest != null and chest.position.x < -480 and chest.position.y > -3160, "Guard Chestplate in G3's south-west corner")
		if id == "castle_east":
			check(scene.get_node_or_null("GuardChestplate") == null, "no longer in the armory")
		scene.free()
	check(shards.size() == 5 and "royal_corridor/CloisterShard" in shards and "castle_undercroft/PitShard" in shards,
		"5 Health Shards, new ones in the cloister and the pit: %s" % [shards])
