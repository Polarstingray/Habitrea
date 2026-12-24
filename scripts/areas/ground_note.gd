extends Area2D
## A note scratched on the floor by an earlier adventurer (playtest 4 design
## session; Souls-style messages, written by us for now). Stand on it and
## press E to read it in the dialogue box. The text is data/dialogue.gd's
## NOTES[note_id]. Layer: none. Mask: player. Builds its own children.

@export var note_id: StringName = &""

var _player: Node2D
var _prompt: Label
var _mark: Node2D

func _ready() -> void:
	collision_layer = 0
	collision_mask = 2
	var shape := CollisionShape2D.new()
	var c := CircleShape2D.new()
	c.radius = 20
	shape.shape = c
	add_child(shape)
	_build_mark()
	_prompt = Label.new()
	_prompt.add_theme_font_size_override("font_size", 9)
	_prompt.size = Vector2(120, 14)
	_prompt.position = Vector2(-60, -26)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.z_index = 5
	_prompt.text = "E: Read"
	_prompt.visible = false
	add_child(_prompt)
	body_entered.connect(func(b: Node2D) -> void:
		if b.is_in_group(&"player"):
			_player = b)
	body_exited.connect(func(b: Node2D) -> void:
		if b == _player:
			_player = null)

## Pale scratches on the floor, with a faint glow so it reads as something to look at.
func _build_mark() -> void:
	_mark = Node2D.new()
	_mark.z_index = -1
	add_child(_mark)
	var glow := Polygon2D.new()
	glow.color = Color(0.95, 0.85, 0.6, 0.12)
	var pts := PackedVector2Array()
	for i in 10:
		pts.append(Vector2.from_angle(i * TAU / 10) * Vector2(14, 9))
	glow.polygon = pts
	_mark.add_child(glow)
	for s in [[-9, -3, 7, -5], [-7, 1, 9, 0], [-8, 5, 4, 4]]:
		var line := Line2D.new()
		line.width = 1.5
		line.default_color = Color(0.92, 0.88, 0.78, 0.75)
		line.points = PackedVector2Array([Vector2(s[0], s[1]), Vector2(s[2], s[3])])
		_mark.add_child(line)

func _process(_delta: float) -> void:
	_prompt.visible = _player != null and not DialogueBox.is_open

func _unhandled_input(event: InputEvent) -> void:
	if _player == null or _player.dead or DialogueBox.is_open or not event.is_action_pressed(&"interact"):
		return
	get_viewport().set_input_as_handled()
	read()

func read() -> bool:
	var text := Story.note_text(note_id)
	if text == "":
		return false
	return DialogueBox.open("", PackedStringArray([text]), self, Callable())
