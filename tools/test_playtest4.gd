extends SceneTree
## Headless checks for the playtest 4 bug fixes (playtests/PLAYTEST-4-FIXES.md, section A):
## Mutated Goblin attacks a player by a wall (A2), no melee hits through walls (A3),
## lock-on attack direction (A4), standing roll toward the lock (A5).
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
