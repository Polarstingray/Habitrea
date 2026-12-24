extends SceneTree
## Headless checks for playtest 4 section D (playtests/PLAYTEST-4-FIXES.md):
## poise (D1), lock-on facing (D2), moving while attacking and the estoc
## step-in (D3), camera options and the Settings file (D4).
##   HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_playtest4_d.gd
## Refuses to run against the real save (it resets progress).

const AREAS := "res://scenes/areas/"
const GUARD := [&"guard_helm", &"guard_chestplate", &"guard_leggings", &"guard_boots"]
const RUSTED := [&"rusted_helm", &"rusted_chestplate", &"rusted_leggings", &"rusted_boots"]
var fails := 0
var p: Node
var dummy: Node
var inv: Node
var settings: Node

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

func near(a: float, b: float, tol: float = 0.01) -> bool:
	return absf(a - b) <= tol

## Test room with only the player (at the origin, facing east, no mouse) and the dummy.
func setup(dummy_at: Vector2, weapon: StringName = &"rusted_sword") -> void:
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
	p._move_keys = {}  # Input.action_press has no physical key: don't let the player release it
	p.global_position = Vector2.ZERO
	p._facing = Vector2.RIGHT
	p.health.max_hp = 9999.0
	p.health.hp = 9999.0
	p.stamina = 20.0
	dummy = current_scene.get_node("TrainingDummy")
	dummy.global_position = dummy_at
	await physics(3)

func wear(ids: Array) -> void:
	for slot in 4:
		inv.unequip_armor(slot)
	for id in ids:
		if inv.count(id) == 0:
			inv.add(id)
		inv.equip_armor(id)

## An enemy hit from the east: `poise` poise damage, 1 damage.
func hit(poise: float) -> void:
	var src := Node2D.new()
	current_scene.add_child(src)
	src.global_position = p.global_position + Vector2(30, 0)
	var hb: Area2D = load("res://scripts/combat/hitbox.gd").new()
	hb.poise_damage = poise
	src.add_child(hb)
	p.hurtbox.take_hit(1.0, src, true, hb)
	src.queue_free()

func fresh_defaults() -> Dictionary:
	var f = load("res://autoload/settings.gd").new()
	var d := {}
	for k in f.KEYS:
		d[k] = f.get(k)
	f.free()
	return d

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not OS.has_environment("HABITREA_SAVE"):
		print("Set HABITREA_SAVE (e.g. user://test_save.json): this test resets progress.")
		quit(2)
		return
	var saves = root.get_node("SaveSystem")
	inv = root.get_node("Inventory")
	settings = root.get_node("Settings")
	saves.reset_progress()
	await frames(4)
	var fresh = load("res://autoload/settings.gd").new()  # never added to the tree: its defaults, no file
	check(fresh.lock_face_target and fresh.cam_lookahead and fresh.cam_lock_framing and fresh.cam_smoothing == 1 and fresh.cam_zoom == 1,
		"defaults: lock-on facing, look-ahead, lock-on framing, light smoothing, 1x")
	fresh.free()
	for k in settings.KEYS:  # the tests below start from the old camera (all off)
		settings.set(k, {"lock_face_target": true, "cam_lookahead": false, "cam_lock_framing": false, "cam_smoothing": 0, "cam_zoom": 1, "sfx_volume": 4, "ambience_volume": 4}[k])

	await _poise()
	await _lock_facing()
	await _attack_move()
	await _estoc_step()
	await _camera()

	wear([])
	saves.reset_progress()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(settings.path))
	await frames(4)
	print("FAILS: ", fails)
	quit(1 if fails > 0 else 0)

# --- D1: poise -------------------------------------------------------------------

func _poise() -> void:
	wear([])
	check(inv.poise() == 0.0, "no armor: no poise")
	wear(RUSTED)
	check(near(inv.poise(), 8.0), "Rusted set: 8 poise (%s)" % inv.poise())
	wear(GUARD)
	check(near(inv.poise(), 20.0), "Guard set: 20 poise (%s)" % inv.poise())
	var helm = root.get_node("Items").get_def(&"guard_helm")
	check("Poise  4" in "\n".join(helm.stat_lines()), "armor details show poise")

	await setup(Vector2(200, 0))
	wear(GUARD)
	var hp: float = p.health.hp
	hit(10.0)  # a drunk goblin hit
	await physics(1)
	check(p._stagger_tick == 0 and p.health.hp < hp, "Guard set: one goblin hit hurts but doesn't stagger")
	check(near(p.poise_left, 10.0), "  and takes 10 poise (%s left)" % p.poise_left)
	hit(10.0)
	await physics(1)
	check(p._stagger_tick > 0, "  the second one staggers")
	check(near(p.poise_left, 20.0), "  and the meter refills")
	await physics(30)

	hit(10.0)
	await physics(int(p.poise_reset_time * 60.0) + 5)
	check(near(p.poise_left, 20.0), "poise refills after %.0f s with no hits" % p.poise_reset_time)

	# poise keeps an attack going
	p.stamina = 20.0
	await tap(&"attack_heavy")
	check(p.attacking, "heavy started")
	hit(5.0)
	await physics(1)
	check(p.attacking and p._stagger_tick == 0, "a hit the poise absorbs doesn't cancel the attack")
	await physics(80)

	hit(40.0)  # orc slam
	await physics(1)
	check(p._stagger_tick > 0, "an orc slam (40) staggers even a full Guard set")
	await physics(30)

	# bolts hit without a Hitbox: their poise damage comes off the bolt
	var bolt = load("res://scenes/enemies/crossbow_bolt.tscn").instantiate()
	check(near(bolt.poise_damage, 6.0), "crossbow bolt: 6 poise damage")
	current_scene.add_child(bolt)
	bolt.global_position = p.global_position + Vector2(30, 0)
	p.hurtbox.take_hit(1.0, bolt, true, null)
	await physics(1)
	check(p._stagger_tick == 0 and near(p.poise_left, 14.0), "  and a Guard set shrugs one off (%s left)" % p.poise_left)
	bolt.queue_free()
	await physics(int(p.poise_reset_time * 60.0) + 5)

	wear([])
	hit(5.0)
	await physics(1)
	check(p._stagger_tick > 0, "no armor: every hit staggers")
	await physics(30)

	var orc = load("res://scenes/enemies/mutated_orc.tscn").instantiate()
	var king = load("res://scenes/enemies/fallen_orc_king.tscn").instantiate()
	var mg = load("res://scenes/enemies/mutated_goblin.tscn").instantiate()
	var dg = load("res://scenes/enemies/drunk_goblin.tscn").instantiate()
	check(orc.slam_poise == 40.0 and orc.lunge_poise == 20.0 and orc.stampede_poise == 40.0, "orc: slam 40, lunge 20, stampede 40")
	check(king.lunge_poise == 30.0, "king lunge 30")
	check(mg.get_node("Hitbox").poise_damage == 5.0 and dg.get_node("Hitbox").poise_damage == 10.0, "mutated goblin 5 per flurry hit, drunk goblin 10")
	for n in [orc, king, mg, dg]:
		n.free()

# --- D2: lock-on facing -------------------------------------------------------------

func _lock_facing() -> void:
	await setup(Vector2(100, 0))
	p.lock_on._set_target(dummy)
	Input.action_press(&"move_left")
	await physics(10)
	check(p._facing.distance_to(Vector2.RIGHT) < 0.01, "locked on, walking away: still facing the target")
	check(p.global_position.x < -5.0, "  while backing up (x %.0f)" % p.global_position.x)
	await frames(2)
	check(absf(p._facing_mark.rotation) < 0.01, "the facing mark points at the target")
	Input.action_press(&"dodge")
	await physics(p.sprint_hold_frames + 6)
	check(p.sprinting and p._facing.distance_to(Vector2.LEFT) < 0.01, "sprinting away: facing the run")
	Input.action_release(&"dodge")
	Input.action_release(&"move_left")
	await physics(30)

	settings.lock_face_target = false
	Input.action_press(&"move_up")
	await physics(5)
	check(p._facing.distance_to(Vector2.UP) < 0.01, "option off: facing follows movement as before")
	Input.action_release(&"move_up")
	settings.lock_face_target = true
	p.lock_on.release()
	Input.action_press(&"move_up")
	await physics(5)
	check(p._facing.distance_to(Vector2.UP) < 0.01, "not locked: facing follows movement")
	Input.action_release(&"move_up")
	await physics(5)

# --- D3: moving while attacking -----------------------------------------------------

func _attack_move() -> void:
	await setup(Vector2(0, 300))
	Input.action_press(&"move_up")
	await physics(5)
	Input.action_release(&"move_up")
	await physics(2)
	var y0: float = p.global_position.y
	Input.action_press(&"move_up")
	await tap(&"attack_light")
	var ticks: int = p._attack_tick
	await physics(ticks + 1)
	Input.action_release(&"move_up")
	var moved: float = y0 - p.global_position.y
	var total: int = p.weapon.light_startup + p.weapon.light_active + p.weapon.light_recovery
	var walk_share: float = 96.0 * 0.3 * total / 60.0
	check(moved > walk_share * 0.6 and moved < walk_share * 2.0, "swinging while walking: you keep ~30%% of walk (%.1f px, about %.1f)" % [moved, walk_share])
	await physics(10)

	await setup(Vector2(0, 300))
	var x0: float = p.global_position.x
	await tap(&"attack_light")
	await physics(30)
	check(absf(p.global_position.x - x0) < 0.5, "a sword swing with no input doesn't step")

	await setup(Vector2(0, 300), &"crossbow")
	Input.action_press(&"move_right")
	await tap(&"attack_light")
	var shot_pos: Vector2 = p.global_position
	await physics(4)
	check(p.global_position.distance_to(shot_pos) < 0.5, "shots stay rooted")
	Input.action_release(&"move_right")
	await physics(150)

# --- D3: estoc step-in ------------------------------------------------------------

func _step(kind: StringName) -> float:
	var x0: float = p.global_position.x
	await tap(&"attack_light" if kind == &"light" else &"attack_heavy")
	await physics(60)
	return p.global_position.x - x0

func _estoc_step() -> void:
	await setup(Vector2(0, 300), &"estoc")
	var light := await _step(&"light")
	check(light > 11.0 and light < 17.0, "estoc light: ~14 px step-in (%.1f)" % light)
	p.global_position = Vector2.ZERO
	p._facing = Vector2.RIGHT
	p.stamina = 20.0
	await physics(2)
	var heavy := await _step(&"heavy")
	check(heavy > 25.0 and heavy < 35.0, "estoc heavy: ~30 px step-in (%.1f)" % heavy)

	await setup(Vector2(30, 0), &"estoc")
	await _step(&"heavy")
	var gap: float = dummy.global_position.x - p.global_position.x
	check(gap >= 19.0, "the step stops at the target's body (centres %.1f px apart)" % gap)

	await setup(Vector2(0, 300), &"estoc")
	var wall := StaticBody2D.new()
	var cs := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(20, 100)
	cs.shape = rect
	wall.add_child(cs)
	wall.global_position = Vector2(25, 0)  # face at x 15: 5 px of room
	current_scene.add_child(wall)
	await physics(2)
	await _step(&"heavy")
	check(p.global_position.x <= 5.5, "the step stops at a wall (x %.1f)" % p.global_position.x)

	var rusted = root.get_node("Items").get_def(&"rusted_sword")
	check(rusted.light_lunge == 0.0 and rusted.heavy_lunge == 0.0 and near(rusted.attack_move, 0.3), "swords: no step-in, 30% move")

# --- D4: camera and Settings ------------------------------------------------------

func _camera() -> void:
	await setup(Vector2(120, 0))
	var cam: Camera2D = p.get_node("Camera2D")
	check(cam.zoom == Vector2.ONE and not cam.position_smoothing_enabled, "all off: the old camera (1x, no smoothing)")
	Input.action_press(&"move_right")
	await physics(30)
	await frames(30)
	check(cam.position.length() < 0.5, "  and no look-ahead")
	Input.action_release(&"move_right")

	settings.set_option("cam_zoom", 2)
	settings.set_option("cam_smoothing", 1)
	await frames(1)
	check(near(cam.zoom.x, 1.25) and cam.position_smoothing_enabled and near(cam.position_smoothing_speed, 8.0), "zoom 1.25x and light smoothing apply at once")

	settings.set_option("cam_lookahead", true)
	p.global_position = Vector2(-200, 0)
	Input.action_press(&"move_right")
	await physics(5)
	for i in 60:
		await process_frame
	check(cam.position.x > 15.0, "look-ahead leads the way you walk (%.1f px)" % cam.position.x)
	Input.action_release(&"move_right")

	settings.set_option("cam_lock_framing", true)
	p.global_position = Vector2.ZERO
	dummy.global_position = Vector2(120, 0)
	p.lock_on._set_target(dummy)
	await physics(2)
	check(cam.target_offset().distance_to(Vector2(48, 0)) < 1.0, "lock-on framing: 40%% toward the target (%s)" % cam.target_offset())
	dummy.global_position = Vector2(0, 280)
	await physics(2)
	check(near(cam.target_offset().length(), 96.0, 0.5), "  clamped to 96 px")
	p.lock_on.release()

	# saved to its own file, and kept by a progress reset
	settings.lock_face_target = false
	settings.save_settings()
	root.get_node("SaveSystem").reset_progress()
	await frames(4)
	settings.lock_face_target = true
	settings.cam_zoom = 1
	settings.load_settings()
	check(not settings.lock_face_target and settings.cam_zoom == 2 and settings.cam_lookahead, "options reload from %s after a reset" % settings.path)
	for k in settings.KEYS:
		settings.set_option(k, fresh_defaults()[k])
	var tm = root.get_node("TaskMenu")
	check(tm._opt_face != null and tm._opt_zoom.item_count == 4, "the Game tab has the options")
