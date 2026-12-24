extends SceneTree
## Headless checks for armor, accessories and equip load: absorption, load
## tiers and the roll, menu, pickups, save round trip, old saves.
##   HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_armor.gd
## Refuses to run against the real save (it resets progress).

const RUSTED: Array[StringName] = [&"rusted_helm", &"rusted_chestplate", &"rusted_leggings", &"rusted_boots"]
const GUARD: Array[StringName] = [&"guard_helm", &"guard_chestplate", &"guard_leggings", &"guard_boots"]
## item id -> [scene, node name]
const PLACED := {
	&"rusted_helm": ["west_grounds", "RustedHelm"],
	&"rusted_boots": ["east_grounds", "RustedBoots"],
	&"rusted_leggings": ["castle_west", "RustedLeggings"],
	&"rusted_chestplate": ["castle_undercroft", "RustedChestplate"],
	&"silver_necklace": ["castle_upper", "SilverNecklace"],
	&"guard_helm": ["castle_east", "GuardHelm"],
	&"guard_boots": ["castle_east", "GuardBoots"],
	&"guard_leggings": ["castle_east", "GuardLeggings"],
	&"guard_chestplate": ["castle_ground", "GuardChestplate"],
}
var fails := 0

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

## HP lost to one 10-damage hit.
func hit(p: Node, parryable: bool = true) -> float:
	p.health.reset()
	p.hurtbox.take_hit(10.0, null, parryable)
	var lost: float = p.health.max_hp - p.health.hp
	p.health.reset()
	p._stagger_tick = 0
	return lost

## Hits cause hitstop (time_scale 0): wait it out, or the player stays frozen.
func settle() -> void:
	while Engine.time_scale < 1.0:
		await process_frame
	await physics(2)

## Roll right from `from`, in real physics ticks: [distance, ticks without a hurtbox, roll length, stamina spent].
func roll(p: Node, from: Vector2) -> Array:
	await settle()
	p.global_position = from
	p.stamina = p.max_stamina
	p._start_roll(Vector2.RIGHT)
	var spent: float = p.max_stamina - p.stamina
	var ticks: int = p._roll_tick
	p.set_physics_process(true)
	var safe := 0
	var end: float = from.x
	while p.rolling:
		await physics_frame  # emitted before the player's tick: sees the last one's result
		if not p.hurtbox.monitorable:
			safe += 1
		end = p.global_position.x
	p.set_physics_process(false)
	return [end - from.x, safe, ticks, spent]

## Stamina regained in one second.
func regen(p: Node) -> float:
	p.stamina = 0.0
	p._regen_timer = 0.0
	for i in 60:
		p._regen(1.0 / 60.0)
	return p.stamina

func wear(inv: Node, ids: Array[StringName]) -> void:
	for id in ids:
		if inv.count(id) == 0:
			inv.add(id)
		inv.equip_armor(id)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not OS.has_environment("HABITREA_SAVE"):
		print("Set HABITREA_SAVE (e.g. user://test_save.json): this test resets progress.")
		quit(2)
		return
	var stats = root.get_node("Stats")
	var saves = root.get_node("SaveSystem")
	var inv = root.get_node("Inventory")
	var items = root.get_node("Items")
	var menu = root.get_node("InventoryMenu")
	saves.reset_progress()
	await frames(4)
	change_scene_to_file("res://scenes/areas/test_room.tscn")
	await frames(6)
	var p = current_scene.get_node("Player")
	p.set_physics_process(false)  # only on while a check needs it
	var spot: Vector2 = p.global_position - Vector2(60, 0)  # room to roll 92 px right

	# Fresh character.
	check(inv.armor_slots == [&"", &"", &"", &""] and inv.absorption() == 0.0, "fresh: no armor")
	check(inv.load_tier().id == &"light", "fresh: light (%.0f%%)" % (inv.load_ratio() * 100.0))
	check(near(hit(p), 10.0), "no armor: full damage")
	var light: Array = await roll(p, spot)
	var light_regen := regen(p)

	# Absorption.
	inv.equip_armor(&"rusted_helm")
	check(inv.armor_slots[0] == &"", "can't wear what you don't own")
	wear(inv, RUSTED)
	check(inv.armor_slots == RUSTED, "each piece goes in its own slot")
	check(near(inv.absorption(), 0.24), "Rusted set absorbs 24%")
	check(near(hit(p), 7.6), "10 damage -> 7.6")
	var numbers := current_scene.get_children().filter(func(n): return n is Label and n.text == "7.6")
	check(not numbers.is_empty(), "damage number shows 7.6")
	p._guard_tick = 30
	check(near(hit(p), 4.56), "block, then armor: 10 -> 6 -> 4.56")
	p._guard_tick = 0
	check(near(hit(p), 0.0), "a parry still takes nothing")
	p._drop_guard()
	var chest = items.get_def(&"rusted_chestplate")
	var real: float = chest.defense
	chest.defense = 0.9
	check(near(inv.absorption(), 0.6) and near(hit(p), 4.0), "absorption capped at 60%")
	chest.defense = real

	# Load tiers (playtest 4: capacity 18 at Endurance 1, +2.5 a point).
	check(near(stats.equip_load_capacity(), 18.0), "Endurance 1: capacity 18")
	check(near(inv.equip_weight(), 15.0) and inv.load_tier().id == &"heavy", "Rusted set + Rusted Sword: heavy at level 1")
	var heavy: Array = await roll(p, spot)
	var heavy_regen := regen(p)
	inv.unequip_armor(0)
	inv.unequip_armor(3)
	check(near(inv.equip_weight(), 11.0) and inv.load_tier().id == &"normal", "Rusted chest + legs: normal")
	var normal: Array = await roll(p, spot)
	inv.add(&"arming_sword")
	inv.equip_weapon(1, &"arming_sword")
	check(near(inv.equip_weight(), 16.0) and inv.load_tier().id == &"heavy", "both weapons count: heavy")
	inv.unequip_weapon(1)
	check(near(normal[0], 76.8, 1.0), "normal roll is the old one (%.1f px)" % normal[0])
	check(light[0] > normal[0] + 5.0 and heavy[0] < normal[0] - 5.0, "roll: light %.1f > normal %.1f > heavy %.1f" % [light[0], normal[0], heavy[0]])
	check(light[1] == 11 and normal[1] == 11 and heavy[1] == 7, "i-frames %d / %d / %d" % [light[1], normal[1], heavy[1]])
	check(heavy[2] == 30 and normal[2] == 24, "heavy roll lasts longer: %d ticks vs %d" % [heavy[2], normal[2]])
	check(near(light_regen, 2.0) and near(heavy_regen, 1.4), "heavy: stamina regen 2 -> 1.4 per second")
	check(near(heavy[3], 5.0) and near(normal[3], 4.0), "heavy roll costs 5 stamina, normal 4 (%.1f / %.1f)" % [heavy[3], normal[3]])
	wear(inv, GUARD)
	check(near(inv.absorption(), 0.45) and inv.load_tier().id == &"overloaded", "Castle Guard at level 1: overloaded (%.0f%%)" % (inv.load_ratio() * 100.0))
	inv.unequip_armor(0)
	inv.unequip_armor(3)
	check(near(inv.equip_weight(), 19.0) and inv.load_tier().id == &"overloaded", "Guard chest + legs alone: overloaded at level 1")
	wear(inv, GUARD)
	stats.add_modifier("t", &"equip_load", inv.equip_weight() - stats.equip_load_capacity())
	check(near(inv.load_ratio(), 1.0) and inv.load_tier().id == &"heavy", "exactly 100% is still heavy")
	stats.remove_modifiers("t")
	stats.add_modifier("t", &"equip_load", inv.equip_weight() / 0.3 - stats.equip_load_capacity())
	check(near(inv.load_ratio(), 0.3) and inv.load_tier().id == &"normal", "exactly 30% is normal")
	stats.remove_modifiers("t")
	stats.level_up({&"endurance": 4})
	check(inv.load_tier().id == &"heavy", "Endurance 5: Castle Guard is heavy (%.0f%%)" % (inv.load_ratio() * 100.0))
	stats.level_up({&"endurance": 5})
	check(inv.load_tier().id == &"normal", "Endurance 10: Castle Guard is normal (%.0f%%)" % (inv.load_ratio() * 100.0))
	stats.reset()

	# Overloaded, through the real input path. Capacity held at 30 here (Castle
	# Guard + Rusted Sword = 90%, heavy), so a second sword tips it over.
	stats.add_modifier("cap", &"equip_load", 30.0 - stats.equip_load_capacity())
	check(inv.load_tier().id == &"heavy", "Castle Guard at capacity 30: heavy")
	inv.equip_weapon(1, &"arming_sword")
	check(inv.load_tier().id == &"overloaded", "Castle Guard + both swords: overloaded (%.0f%%)" % (inv.load_ratio() * 100.0))
	await settle()
	p.global_position = spot
	p.stamina = p.max_stamina
	p.set_physics_process(true)
	p._buffered = &"dodge"
	p._buffer_tick = p.buffer_frames
	await physics(3)
	check(p._buffered == &"" and not p.rolling and p.stamina == p.max_stamina, "overloaded: no roll, no stamina spent")
	inv.unequip_weapon(1)
	p._buffered = &"dodge"
	p._buffer_tick = p.buffer_frames
	await physics(3)
	check(p.rolling, "drop a sword: rolls again")
	await physics(40)
	# Walking speed. _unstick_move_actions releases keys that aren't held: skip it.
	p._move_keys.clear()
	Input.action_press(&"move_right")
	p.global_position = spot
	await physics(3)
	check(inv.load_tier().id == &"heavy" and near(p.velocity.length(), 81.6), "heavy: walks at 0.85x (%.1f)" % p.velocity.length())
	Input.action_press(&"dodge")
	await physics(p.sprint_hold_frames * 2 + 6)  # sprint ticks past sprint_hold_frames: the release won't roll
	check(p.sprinting and near(p.velocity.length(), 136.0), "heavy: sprints at 0.85x (%.1f)" % p.velocity.length())
	Input.action_release(&"dodge")  # after a real sprint: no roll on release
	await physics(2)
	stats.add_modifier("t", &"equip_load", 200.0)
	await physics(3)
	var walk: float = p.velocity.length()
	stats.remove_modifiers("t")
	inv.equip_weapon(1, &"arming_sword")
	p._space_hold = 60
	Input.action_press(&"dodge")
	await physics(3)
	check(near(walk, 96.0) and near(p.velocity.length(), 48.0), "overloaded: walks at half speed, no sprint (%.0f -> %.0f)" % [walk, p.velocity.length()])
	Input.action_release(&"dodge")
	Input.action_release(&"move_right")
	inv.unequip_weapon(1)
	stats.remove_modifiers("cap")
	await physics(3)

	# Accessory.
	inv.add(&"silver_necklace")
	check(stats.max_hp() == 20.0, "a necklace in the bag does nothing")
	inv.equip_accessory(&"silver_necklace")
	check(stats.max_hp() == 25.0 and p.health.max_hp == 25.0, "Silver Necklace: 20 -> 25 HP")
	inv.equip_accessory(&"silver_necklace")
	check(stats.max_hp() == 25.0, "equipping it again doesn't stack")
	inv.equip_accessory(&"")
	check(stats.max_hp() == 20.0 and stats.modifiers.is_empty(), "unequip: back to 20")
	inv.equip_accessory(&"rusted_helm")
	check(inv.accessory == &"", "armor doesn't go in the accessory slot")
	check(items.get_def(&"silver_necklace").stat_lines() == PackedStringArray(["Max HP +5"]), "necklace stat line %s" % [items.get_def(&"silver_necklace").stat_lines()])
	print("   ", ", ".join(chest.stat_lines()))

	# Menu.
	menu.open()
	menu._start_pick("armor", 1)
	await frames(2)
	check(menu._bag_ids() == [&"rusted_chestplate", &"guard_chestplate"], "picking for the chest shows chest pieces only")
	menu._on_cell(&"rusted_chestplate")
	check(inv.armor_slots[1] == &"rusted_chestplate", "clicking one wears it")
	menu._start_pick("armor", 1)
	menu._on_cell(&"")
	check(inv.armor_slots[1] == &"", "\"none\" takes it off")
	menu._on_tab(1)
	menu._select(&"guard_chestplate")
	var button: Button = menu._d_actions.get_child(0)
	check(button.text == "Equip", "Equip button")
	button.pressed.emit()
	check(inv.armor_slots[1] == &"guard_chestplate" and menu._d_actions.get_child(0).text == "Unequip", "it equips, then offers Unequip")
	check("Load 27.0 / 18.0 (150%)  Overloaded" in menu._load_label.text, "load shown: %s" % menu._load_label.text.replace("\n", " | "))
	for id in items.all_ids():  # a full bag, dev buttons on: the widest the menu gets
		inv.add(id)
	menu._dev_box.visible = true
	menu._start_pick("armor", 0)
	await frames(3)
	var panel: Control = menu._root.get_child(1).get_child(0)
	check(panel.size.x <= 640.0 and panel.size.y <= 360.0, "menu fits the screen %s" % panel.size)
	menu._on_tab(menu.STATS_TAB)
	await frames(3)
	check("Armor absorbs 45%" in menu._stats_label.text, "Stats tab shows absorption")
	check(panel.size.x <= 640.0 and panel.size.y <= 360.0, "Stats tab fits too %s" % panel.size)
	menu._on_tab(0)
	menu.close()

	# Losing a worn piece.
	inv.remove(&"rusted_boots", 99)
	check(inv.armor_slots[3] == &"guard_boots", "losing a spare changes nothing")
	inv.remove(&"guard_boots", 99)
	check(inv.armor_slots[3] == &"", "losing the worn piece empties the slot")
	inv.equip_accessory(&"silver_necklace")
	inv.remove(&"silver_necklace", 99)
	check(inv.accessory == &"" and stats.max_hp() == 20.0, "losing the necklace ends its bonus")

	# Save round trip, through the file.
	inv.add(&"silver_necklace")
	inv.equip_accessory(&"silver_necklace")
	saves.save_game()
	inv.reset()
	stats.reset()
	check(inv.armor_slots.count(&"") == 4 and stats.max_hp() == 20.0, "reset empties the slots")
	saves.load_game()
	check(inv.armor_slots == [&"guard_helm", &"guard_chestplate", &"guard_leggings", &""], "worn armor saved")
	check(inv.accessory == &"silver_necklace" and stats.max_hp() == 25.0 and stats.modifiers.size() == 1, "necklace saved, bonus applied once")

	# Old save: no armor field.
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(saves.SAVE_PATH))
	data.inventory.erase("armor")
	var f := FileAccess.open(saves.SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()
	check(saves.load_game() and inv.armor_slots == [&"", &"", &"", &""] and inv.count(&"guard_helm") > 0, "old save: empty slots, items kept")

	# Placements: every piece is there, clear of walls, and can be taken.
	saves.reset_progress()
	await frames(6)
	check(stats.max_hp() == 20.0 and inv.count(&"guard_helm") == 0 and inv.accessory == &"", "reset progress clears it all")
	for id: StringName in PLACED:
		change_scene_to_file("res://scenes/areas/%s.tscn" % PLACED[id][0])
		await frames(6)
		await physics(2)
		var pickup = current_scene.get_node_or_null(PLACED[id][1])
		if pickup == null or pickup.item != String(id):
			check(false, "%s is in %s" % [id, PLACED[id][0]])
			continue
		var q := PhysicsShapeQueryParameters2D.new()
		q.shape = CircleShape2D.new()
		q.shape.radius = 10.0
		q.transform = Transform2D(0.0, pickup.global_position)
		q.collision_mask = 1
		var clear: bool = pickup.get_world_2d().direct_space_state.intersect_shape(q).is_empty()
		pickup.pick_up()
		check(clear and inv.count(id) == 1, "%s: in %s, clear of walls, picked up" % [id, PLACED[id][0]])
	change_scene_to_file("res://scenes/areas/castle_east.tscn")
	await frames(6)
	check(not current_scene.has_node("GuardHelm"), "a taken piece stays gone")

	saves.reset_progress()
	await frames(6)
	print("FAILS: ", fails)
	quit(1 if fails else 0)
