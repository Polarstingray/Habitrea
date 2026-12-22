extends Node2D
## Area controller: death -> death screen -> respawn at last checkpoint,
## and the lost-currency marker (design doc §8).
## Also bakes the room's navigation mesh at load (playtest 1, C1): the floor
## (every Polygon2D child named "...Floor") minus world-layer static colliders
## (walls, throne; disabled shapes such as open gates are skipped), shrunk by
## `nav_agent_radius`. Enemies path on it when they can't see the player.

const MARKER_SCENE := preload("res://scenes/areas/lost_currency_marker.tscn")

@onready var player: Player = $Player
@onready var death_screen = $DeathScreen
var _marker: Node
var _start_pos: Vector2

@export var nav_agent_radius: float = 12.0  ## about a goblin's body radius
var nav_region: NavigationRegion2D

func _ready() -> void:
	_build_navigation()
	_start_pos = player.global_position
	if not GameState.has_start:  # first room loaded = where the game starts
		GameState.has_start = true
		GameState.start_pos = _start_pos
		GameState.start_scene = scene_file_path
	if GameState.has_pending_spawn:  # arrived through a door
		player.global_position = GameState.pending_spawn
		GameState.has_pending_spawn = false
	if GameState.has_pending_hp:
		player.health.hp = minf(GameState.pending_hp, player.health.max_hp)
		player.health.changed.emit(player.health.hp, player.health.max_hp)
		GameState.has_pending_hp = false
	if GameState.has_pending_stamina:
		player.stamina = minf(GameState.pending_stamina, player.max_stamina)
		player.stamina_changed.emit(player.stamina, player.max_stamina)
		GameState.has_pending_stamina = false
	player.health.died.connect(_on_player_died)
	_spawn_marker()

func _on_player_died() -> void:
	GameState.drop_currency(player.global_position, scene_file_path)  # replaces any old drop
	_spawn_marker.call_deferred()
	await death_screen.play()
	# Respawn at the last checkpoint, or the game's start if none was rested at.
	var pos := GameState.checkpoint_pos if GameState.has_checkpoint else GameState.start_pos
	var scene := GameState.checkpoint_scene if GameState.has_checkpoint else GameState.start_scene
	GameState.reset_world()  # cleared ambushes come back
	if scene not in ["", scene_file_path]:
		# That point is in another room: reload there (fresh player, full HP).
		GameState.pending_spawn = pos
		GameState.has_pending_spawn = true
		get_tree().change_scene_to_file(scene)
		return
	player.respawn(pos)
	get_tree().call_group(&"enemies", &"reset")
	await death_screen.clear()

func _spawn_marker() -> void:
	if is_instance_valid(_marker):
		_marker.queue_free()
	_marker = null
	if GameState.has_lost_currency and GameState.lost_scene in ["", scene_file_path]:
		_marker = MARKER_SCENE.instantiate()
		_marker.position = GameState.lost_pos
		add_child(_marker)

## Synchronous bake; the server map picks it up a couple of physics frames
## later (until then enemies just steer straight, as before).
func _build_navigation() -> void:
	var poly := NavigationPolygon.new()
	poly.parsed_geometry_type = NavigationPolygon.PARSED_GEOMETRY_STATIC_COLLIDERS
	poly.parsed_collision_mask = 1
	poly.agent_radius = nav_agent_radius
	for n in get_children():
		if n is Polygon2D and String(n.name).ends_with("Floor"):
			var pts := PackedVector2Array()
			for v in (n as Polygon2D).polygon:
				pts.append(to_local((n as Polygon2D).to_global(v)))
			poly.add_outline(pts)
	if poly.get_outline_count() == 0:
		return
	var source := NavigationMeshSourceGeometryData2D.new()
	NavigationServer2D.parse_source_geometry_data(poly, source, self)
	NavigationServer2D.bake_from_source_geometry_data(poly, source)
	nav_region = NavigationRegion2D.new()
	nav_region.name = "Navigation"
	nav_region.navigation_polygon = poly
	add_child(nav_region)
