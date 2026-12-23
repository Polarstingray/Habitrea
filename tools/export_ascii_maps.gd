extends SceneTree
## Renders every room in scenes/areas/ to an ASCII map in levels/<room>.txt.
## One character = 8 px wide x 16 px tall (terminal cells are ~2:1, so the
## map keeps the room's proportions). Rerun after changing a room:
##   flatpak run org.godotengine.Godot --headless --path . --script tools/export_ascii_maps.gd

const ROOMS_DIR := "res://scenes/areas/"
const OUT_DIR := "res://levels/"
const CELL := Vector2(8, 16)

## Enemy / item scenes -> map letter + legend name.
const ACTORS := {
	"drunk_goblin": ["g", "Drunk Goblin"],
	"crossbow_goblin": ["c", "Crossbow Goblin"],
	"mutated_goblin": ["M", "Mutated Goblin"],
	"mutated_orc": ["O", "Mutated Orc"],
	"fallen_orc_king": ["K", "The Fallen Orc King (boss)"],
	"training_dummy": ["T", "Training Dummy"],
	"checkpoint": ["C", "Checkpoint (Fragment of Light)"],
	"shard_pickup": ["H", "Health Shard pickup"],
	"stamina_draught": ["h", "Stamina Draught pickup"],
	"item_pickup": ["i", "Item pickup (weapon or other item; see notes)"],
	"ambush_lever": ["/", "Ambush lever (goblins pull it to shut the gates; break it after a clear)"],
	"lost_currency_marker": ["L", "Lost currency"],
	"player": ["P", "Player start"],
}

var _grid: Array = []      ## rows of single-char strings
var _origin: Vector2       ## world position of cell (0, 0)
var _used: Dictionary = {} ## legend entries that appear on this map
var _notes: PackedStringArray = []

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	for file in DirAccess.get_files_at(ROOMS_DIR):
		if not file.ends_with(".tscn"):
			continue
		var packed: PackedScene = load(ROOMS_DIR + file)
		var room := packed.instantiate()
		if not room.has_node("Player"):  # only real rooms, not checkpoint.tscn etc.
			room.free()
			continue
		_export(room, file.get_basename())
		room.free()
	quit()

## Global transform without adding the scene to the tree (so no _ready runs).
func _xform(n: Node) -> Transform2D:
	var t := Transform2D.IDENTITY
	while n:
		if n is Node2D:
			t = (n as Node2D).transform * t
		n = n.get_parent()
	return t

func _all(n: Node, out: Array) -> Array:
	out.append(n)
	for c in n.get_children():
		_all(c, out)
	return out

func _rect_of(shape_node: CollisionShape2D) -> Rect2:
	var s := shape_node.shape as RectangleShape2D
	var c := _xform(shape_node).origin
	return Rect2(c - s.size / 2.0, s.size)

func _export(room: Node, name: String) -> void:
	var nodes := _all(room, [])
	_used.clear()
	_notes.clear()

	# Bounds: every floor polygon and wall rect.
	var bounds := Rect2()
	var first := true
	for n in nodes:
		var r := Rect2()
		if n is Polygon2D and n.get_parent() == room:
			var t := _xform(n)
			r = Rect2(t * n.polygon[0], Vector2.ZERO)
			for p in n.polygon:
				r = r.expand(t * p)
		elif n is CollisionShape2D and n.shape is RectangleShape2D and n.get_parent() is StaticBody2D:
			r = _rect_of(n)
		else:
			continue
		bounds = r if first else bounds.merge(r)
		first = false
	_origin = bounds.position
	var cols := int(ceil(bounds.size.x / CELL.x))
	var rows := int(ceil(bounds.size.y / CELL.y))
	_grid = []
	for y in rows:
		var row := []
		row.resize(cols)
		row.fill(" ")
		_grid.append(row)

	# Floors.
	for n in nodes:
		if n is Polygon2D and n.get_parent() == room:
			var t := _xform(n)
			var poly := PackedVector2Array()
			for p in n.polygon:
				poly.append(t * p)
			_fill_poly(poly, ".")
			_used["."] = "Floor"

	# Walls and gates (gates drawn over walls).
	for n in nodes:
		if n is CollisionShape2D and n.shape is RectangleShape2D and n.get_parent() is StaticBody2D:
			var body: Node = n.get_parent()
			var body_script: String = body.get_script().resource_path if body.get_script() else ""
			if body_script.ends_with("fog_gate.gd"):
				_fill_rect(_rect_of(n), "F")
				_used["F"] = "Fog gate (E to walk through) / fog seal (solid until the boss dies)"
				var dest: String = body.target_scene.get_file().get_basename()
				if not body.passable:
					_notes.append("Fog seal at %s: solid until boss %s is defeated" % [_cell_str(_xform(body).origin), body.boss_id])
				else:
					_notes.append("Fog gate at %s (boss %s) -> %s" % [_cell_str(_xform(body).origin),
						body.boss_id, dest if dest != "" else "nowhere yet (no arena, stays solid)"])
			elif "Throne" in String(body.name):
				_fill_rect(_rect_of(n), "^")
				_used["^"] = "Throne (solid)"
			elif "Secret" in String(body.name):
				_fill_rect(_rect_of(n), "$")
				_used["$"] = "Secret door: looks like wall (unimplemented, solid)"
			elif "Gate" in String(body.name):
				_fill_rect(_rect_of(n), "=")
				_used["="] = "Gate (ambush: open until triggered, shut until the goblins are dead)"
			else:
				_fill_rect(_rect_of(n), "#")
				_used["#"] = "Wall"

	# Triggers, aggro zones, doors, spawn points.
	for n in nodes:
		var script_path: String = n.get_script().resource_path if n.get_script() else ""
		if script_path.ends_with("ambush_encounter.gd"):
			for c in n.get_children():
				if c is CollisionShape2D and c.shape is RectangleShape2D:
					_fill_rect(_rect_of(c), "~", ".")
			_used["~"] = "Ambush trigger line"
			var kinds := PackedStringArray()
			for s in n.enemy_scenes:
				kinds.append(ACTORS.get(s.resource_path.get_file().get_basename(), ["?", "?"])[1])
			var spawns: Node = n.spawns
			if spawns:
				var i := 0
				for m in spawns.get_children():
					if m is Marker2D:
						_put(_xform(m).origin, "s")
						_notes.append("s at %s (%s): ambush spawn" % [_cell_str(_xform(m).origin), m.name])
						i += 1
				_used["s"] = "Ambush spawn point"
			_notes.append("Ambush spawns, in order: " + ", ".join(kinds))
		elif script_path.ends_with("boss_encounter.gd"):
			if n.intro_line:
				for c in n.intro_line.get_children():
					if c is CollisionShape2D and c.shape is RectangleShape2D:
						_fill_rect(_rect_of(c), "~", ".")
				_used["~"] = "Boss intro line: crossing it starts the fight"
			if n.add_spawns:
				for m in n.add_spawns.get_children():
					if m is Marker2D:
						_put(_xform(m).origin, "a")
				_used["a"] = "Boss add spawn (phase 1 orcs come from here)"
			_notes.append("Boss %s: phase 1 sends %d x %s, %d at a time; then the boss fights" % [
				n.boss_id, n.add_count, n.add_scene.resource_path.get_file().get_basename() if n.add_scene else "?", n.max_adds_alive])
			if n.get("exit_door"):
				_notes.append("%s at %s appears after boss %s is killed" % [
					n.exit_door.name, _cell_str(_xform(n.exit_door).origin), n.boss_id])
		elif script_path.ends_with("door.gd"):
			for c in n.get_children():
				if c is CollisionShape2D and c.shape is RectangleShape2D:
					_fill_rect(_rect_of(c), "D")
			_used["D"] = "Door"
			var dest: String = n.target_scene.get_file().get_basename()
			_notes.append("Door at %s -> %s (\"%s\")" % [_cell_str(_xform(n).origin),
				dest if dest != "" else "nowhere yet (unimplemented, wall still solid)", n.label_text])

	for n in nodes:
		if n is Node and "aggro_zone" in n and n.aggro_zone:
			var zone: Node = n.aggro_zone  # exported Node: already resolved on instantiate
			if zone:
				for c in zone.get_children():
					if c is CollisionShape2D:
						var r := _rect_of(c)
						_notes.append("%s only notices the player inside %s: x %d..%d, y %d..%d px" % [
							n.name, zone.name, r.position.x, r.end.x, r.position.y, r.end.y])

	# Aggro lines: which enemies each one unlocks.
	var line_enemies := {}  # line node -> enemy names
	for n in nodes:
		if n is Node and "aggro_lines" in n:
			for line in n.aggro_lines:
				if line:
					if not line_enemies.has(line):
						line_enemies[line] = PackedStringArray()
					line_enemies[line].append(String(n.name))
	for line in line_enemies:
		for c in line.get_children():
			if c is CollisionShape2D and c.shape is RectangleShape2D:
				_fill_rect(_rect_of(c), "~", ".")
		var trig: String = _used.get("~", "")
		_used["~"] = "Ambush trigger / aggro line" if trig.begins_with("Ambush") else "Aggro line: listed enemies can't notice you until you cross it"
		_notes.append("Aggro line %s at %s unlocks: %s" % [line.name, _cell_str(_xform(line).origin), ", ".join(line_enemies[line])])

	# Actors last so they sit on top.
	for n in nodes:
		var key: String = n.scene_file_path.get_file().get_basename()
		if key == "shard_pickup" and n.get("item") == "stamina_draught":
			key = "stamina_draught"
		elif key == "shard_pickup" and not (n.get("item") in ["health_shard", "shard"]):
			key = "item_pickup"
			_notes.append("Item pickup %s (%s) at %s" % [n.name, n.get("item"), _cell_str(_xform(n).origin)])
		if n != room and ACTORS.has(key):
			var a: Array = ACTORS[key]
			_put(_xform(n).origin, a[0])
			_used[a[0]] = a[1]

	_write(name, room.scene_file_path, bounds, cols, rows)

func _cell_of(p: Vector2) -> Vector2i:
	return Vector2i(floori((p.x - _origin.x) / CELL.x), floori((p.y - _origin.y) / CELL.y))

func _cell_str(p: Vector2) -> String:
	var c := _cell_of(p)
	return "col %d, row %d" % [c.x, c.y]

func _put(p: Vector2, ch: String) -> void:
	var c := _cell_of(p)
	if c.y >= 0 and c.y < _grid.size() and c.x >= 0 and c.x < _grid[0].size():
		_grid[c.y][c.x] = ch

## Fill cells whose centre lies inside the rect; `only_over` limits it to cells
## holding that char. Rects thinner than a cell (gates, doors) would hit no
## centre: they snap to the one row / column whose centre is nearest theirs.
func _fill_rect(r: Rect2, ch: String, only_over: String = "") -> void:
	var c := r.get_center()
	# Nearest cell centre, ties going up/left (so a gate on a wall's edge lands in the wall row).
	var snap_col := ceili((c.x - _origin.x) / CELL.x - 1.0)
	var snap_row := ceili((c.y - _origin.y) / CELL.y - 1.0)
	for y in _grid.size():
		for x in _grid[0].size():
			var centre := _origin + (Vector2(x, y) + Vector2(0.5, 0.5)) * CELL
			var in_x: bool = x == snap_col if r.size.x < CELL.x else (centre.x >= r.position.x and centre.x < r.end.x)
			var in_y: bool = y == snap_row if r.size.y < CELL.y else (centre.y >= r.position.y and centre.y < r.end.y)
			if in_x and in_y and (only_over == "" or _grid[y][x] == only_over):
				_grid[y][x] = ch

func _fill_poly(poly: PackedVector2Array, ch: String) -> void:
	for y in _grid.size():
		for x in _grid[0].size():
			var centre := _origin + (Vector2(x, y) + Vector2(0.5, 0.5)) * CELL
			if Geometry2D.is_point_in_polygon(centre, poly):
				_grid[y][x] = ch

func _write(name: String, scene: String, bounds: Rect2, cols: int, rows: int) -> void:
	var lines := PackedStringArray()
	lines.append("%s  (%s)" % [name, scene])
	lines.append("Generated by tools/export_ascii_maps.gd. 1 char = %d px wide x %d px tall." % [CELL.x, CELL.y])
	lines.append("World x %d..%d, y %d..%d px. North is up." % [bounds.position.x, bounds.end.x, bounds.position.y, bounds.end.y])
	lines.append("")
	# Column ruler every 10 chars.
	var ruler := ""
	for x in cols:
		ruler += str(x / 10 % 10) if x % 10 == 0 else " "
	lines.append("     " + ruler)
	for y in rows:
		var line := "".join(PackedStringArray(_grid[y])).rstrip(" ")
		if line != "" or y < rows - 1:
			lines.append("%3d  %s" % [y, line])
	lines.append("")
	lines.append("Legend")
	for k in _used:
		lines.append("  %s  %s" % [k, _used[k]])
	if not _notes.is_empty():
		lines.append("")
		lines.append("Notes")
		for n in _notes:
			lines.append("  - " + n)
	var f := FileAccess.open(OUT_DIR + name + ".txt", FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	print("wrote ", OUT_DIR, name, ".txt  (", cols, "x", rows, ")")
