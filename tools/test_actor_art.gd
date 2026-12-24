extends SceneTree
## Headless checks for playtest 4 E3: the placeholder art layer
## (scripts/combat/actor_art.gd) builds on every actor, hides the square,
## follows tells, movement and facing, and makes roll ghosts.
##   HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_actor_art.gd
## Refuses to run against the real save (it resets progress).

const AREAS := "res://scenes/areas/"
const ACTORS := {
	"drunk_goblin": &"goblin", "crossbow_goblin": &"goblin", "mutated_goblin": &"masked_orc",
	"mutated_orc": &"orc_warrior", "fallen_orc_king": &"ogre",
}
var fails := 0
var p: Node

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

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not OS.has_environment("HABITREA_SAVE"):
		print("Set HABITREA_SAVE (e.g. user://test_save.json): this test resets progress.")
		quit(2)
		return
	root.get_node("SaveSystem").reset_progress()
	change_scene_to_file(AREAS + "test_room.tscn")
	await frames(6)
	for e in get_nodes_in_group(&"enemies"):
		if e.name != "TrainingDummy":
			e.free()
	p = current_scene.get_node("Player")
	p.use_mouse_aim = false
	p.global_position = Vector2.ZERO
	await physics(2)

	# Player
	var s: Polygon2D = p.sprite
	var art: AnimatedSprite2D = s.get_node_or_null("Art")
	check(s.has_method("has_art") and s.has_art() and art != null, "player has knight art")
	check(s.self_modulate.a == 0.0, "player square hidden")
	check(art.sprite_frames.has_animation(&"run") and art.sprite_frames.get_frame_count(&"run") == 4, "knight run is 4 frames")
	check(art.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "pixel art filtered nearest")
	p._facing = Vector2.LEFT
	await frames(2)
	check(art.flip_h, "player facing left flips the art")
	p._facing = Vector2.RIGHT
	await frames(2)
	check(not art.flip_h, "player facing right: art unflipped")
	var before := current_scene.get_child_count()
	p._spawn_ghost()
	var ghost: Node = current_scene.get_child(current_scene.get_child_count() - 1)
	check(current_scene.get_child_count() == before + 1 and ghost is Sprite2D and ghost.texture != null, "roll ghost copies the art frame")

	# Enemies
	for scene in ACTORS:
		var e: Node2D = load("res://scenes/enemies/%s.tscn" % scene).instantiate()
		current_scene.add_child(e)
		e.global_position = Vector2(0, 300)
		await physics(2)
		var es: Polygon2D = e.get_node("Sprite")
		var ea: AnimatedSprite2D = es.get_node_or_null("Art")
		check(es.has_art() and ea != null and ea.sprite_frames.has_animation(&"idle"), "%s has %s art" % [scene, ACTORS[scene]])
		var mat: ShaderMaterial = ea.material
		await frames(1)
		check(is_zero_approx(mat.get_shader_parameter(&"tell_amount")), "%s: no tint at rest" % scene)
		es.color = Color(1.0, 0.9, 0.2)
		await frames(1)
		check(mat.get_shader_parameter(&"tell_amount") > 0.3 and (mat.get_shader_parameter(&"tell_color") as Color).is_equal_approx(es.color),
			"%s: a tell colour tints the art" % scene)
		es.scale = Vector2(1.3, 0.8)
		check(ea.get_global_transform().get_scale().is_equal_approx(es.get_global_transform().get_scale() * es.art_scale), "%s: squash tells reach the art" % scene)
		e.free()
		await physics(1)

	# Movement picks the run cycle, direction flips (a goblin walking left)
	var g: Node2D = load("res://scenes/enemies/drunk_goblin.tscn").instantiate()
	current_scene.add_child(g)
	g.global_position = Vector2(0, 300)
	g.set_physics_process(false)
	g.velocity = Vector2(-60, 0)
	await frames(2)
	var ga: AnimatedSprite2D = g.get_node("Sprite/Art")
	check(ga.animation == &"run" and ga.flip_h, "moving left: run cycle, flipped")
	g.velocity = Vector2.ZERO
	await frames(2)
	check(ga.animation == &"idle", "standing: idle cycle")
	var bow := g.get_node("Sprite").get_children().filter(func(c): return c is Sprite2D)
	check(bow.is_empty(), "drunk goblin holds no bow")
	g.free()
	var cg: Node2D = load("res://scenes/enemies/crossbow_goblin.tscn").instantiate()
	current_scene.add_child(cg)
	await frames(2)
	check(cg.get_node("Sprite").get_children().any(func(c): return c is Sprite2D), "crossbow goblin holds a bow")
	cg.free()

	print("FAILS: ", fails)
	quit(1 if fails > 0 else 0)
