extends Node2D
## Area controller: death -> death screen -> respawn at last checkpoint,
## and the lost-currency marker (design doc §8).
## Also bakes the room's navigation mesh at load (playtest 1, C1): the floor
## (every Polygon2D child named "...Floor") minus world-layer static colliders
## (walls, throne; disabled shapes such as open gates are skipped), shrunk by
## `nav_agent_radius`. Enemies path on it when they can't see the player.
## Bigger bodies (orcs, the king) get their own navmesh shrunk by their
## radius (`big_nav_radii`) on a separate map, so their paths keep clear of
## corners instead of clipping them; `nav_map_for(radius)` picks the map.

const MARKER_SCENE := preload("res://scenes/areas/lost_currency_marker.tscn")
const PICKUP_SCENE := preload("res://scenes/areas/shard_pickup.tscn")
const CHECKPOINT_SCRIPT := preload("res://scripts/areas/checkpoint.gd")

@onready var player: Player = $Player
@onready var death_screen = $DeathScreen
var _marker: Node
var _start_pos: Vector2

@export var nav_agent_radius: float = 12.0  ## about a goblin's body radius
@export var big_nav_radii: Array[float] = [16.0, 21.0]  ## orc (15), king (20)
var nav_region: NavigationRegion2D
var _nav_maps: Array = []  ## [radius, map RID], smallest radius first

func _ready() -> void:
	_build_navigation()
	_start_pos = player.global_position
	if not GameState.has_start:  # first room loaded = where the game starts
		GameState.has_start = true
		GameState.start_pos = _start_pos
		GameState.start_scene = scene_file_path
	if GameState.launch_spawn_pending:  # launched with a save: start at its checkpoint
		GameState.launch_spawn_pending = false
		if GameState.checkpoint_scene not in ["", scene_file_path]:
			GameState.pending_spawn = GameState.checkpoint_pos
			GameState.has_pending_spawn = true
			GameState.pending_checkpoint = GameState.last_checkpoint_id
			get_tree().change_scene_to_file.call_deferred(GameState.checkpoint_scene)
			return
		player.global_position = GameState.checkpoint_pos
		GameState.has_pending_spawn = false
		_snap_to_checkpoint(GameState.last_checkpoint_id)
	if GameState.has_pending_spawn:  # arrived through a door
		player.global_position = GameState.pending_spawn
		GameState.has_pending_spawn = false
		_snap_to_checkpoint(GameState.pending_checkpoint)
	GameState.pending_checkpoint = &""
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
	for drop in GameState.dropped_items:
		_spawn_drop(drop)
	GameState.item_dropped.connect(_on_item_dropped)

## Deferred: enemies die inside physics callbacks, where areas can't be added.
func _on_item_dropped(drop: Dictionary) -> void:
	_spawn_drop.call_deferred(drop)

func _spawn_drop(drop: Dictionary) -> void:
	if drop.scene != scene_file_path:
		return
	var pickup := PICKUP_SCENE.instantiate()
	pickup.item = String(drop.item)
	pickup.drop = drop
	pickup.position = to_local(drop.pos)
	add_child(pickup)

## Launched from a save, or travelled here: stand at the Fragment with `id` in this room, not
## at the saved position (Fragments move when a level is rebuilt).
func _snap_to_checkpoint(id: StringName) -> void:
	if id == &"":
		return
	for n in get_children():
		if n.get_script() == CHECKPOINT_SCRIPT and n.id == id:
			player.global_position = n.global_position + CHECKPOINT_SCRIPT.STAND_OFFSET
			GameState.checkpoint_pos = player.global_position
			return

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
	nav_region = _bake_region(nav_agent_radius)
	if nav_region == null:
		return
	nav_region.name = "Navigation"
	add_child(nav_region)
	_nav_maps.append([nav_agent_radius, get_world_2d().navigation_map])
	for r in big_nav_radii:
		var map := NavigationServer2D.map_create()
		NavigationServer2D.map_set_cell_size(map, NavigationServer2D.map_get_cell_size(get_world_2d().navigation_map))
		NavigationServer2D.map_set_active(map, true)
		var region := _bake_region(r)
		region.name = "Navigation%d" % int(r)
		region.set_navigation_map(map)
		add_child(region)
		_nav_maps.append([r, map])

func _bake_region(radius: float) -> NavigationRegion2D:
	var poly := NavigationPolygon.new()
	poly.parsed_geometry_type = NavigationPolygon.PARSED_GEOMETRY_STATIC_COLLIDERS
	poly.parsed_collision_mask = 1
	poly.agent_radius = radius
	for n in get_children():
		if n is Polygon2D and String(n.name).ends_with("Floor"):
			var pts := PackedVector2Array()
			for v in (n as Polygon2D).polygon:
				pts.append(to_local((n as Polygon2D).to_global(v)))
			poly.add_outline(pts)
	if poly.get_outline_count() == 0:
		return null
	var source := NavigationMeshSourceGeometryData2D.new()
	NavigationServer2D.parse_source_geometry_data(poly, source, self)
	NavigationServer2D.bake_from_source_geometry_data(poly, source)
	var region := NavigationRegion2D.new()
	region.navigation_polygon = poly
	return region

## The navigation map baked for the smallest radius that fits `radius`
## (the biggest one if none does). Invalid RID if the room has no navmesh.
func nav_map_for(radius: float) -> RID:
	if _nav_maps.is_empty():
		return RID()
	for entry in _nav_maps:
		if entry[0] >= radius:
			return entry[1]
	return _nav_maps[-1][1]

func _exit_tree() -> void:
	for entry in _nav_maps:
		if entry[1] != get_world_2d().navigation_map:
			NavigationServer2D.free_rid(entry[1])
	_nav_maps.clear()
