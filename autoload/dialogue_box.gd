extends CanvasLayer
## Paged text box for NPC dialogue and ground notes (playtest 4 design
## session). Doesn't pause the game: enemies keep moving, like in Souls.
## E turns the page (the last page closes it), Esc closes it,
## and it closes by itself when the player walks away from the speaker, dies,
## or a menu pauses the game.
## `open(speaker, pages, source, on_done)`: `on_done` runs only if the last
## page was reached (NPCs mark the entry heard there).

const FONT_SIZE := 9
const WALK_AWAY := 72.0  ## px from the source before it closes

var is_open: bool = false
var page: int = 0
var pages: PackedStringArray = []

var _source: Node2D
var _on_done: Callable
var _panel: PanelContainer
var _speaker: Label
var _text: Label
var _hint: Label

func _ready() -> void:
	layer = 40  # under the menus (45+)
	_build()
	_panel.visible = false

func _build() -> void:
	_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.06, 0.88)
	style.border_color = Color(0.6, 0.55, 0.45, 0.8)
	style.set_border_width_all(1)
	style.set_content_margin_all(8)
	_panel.add_theme_stylebox_override("panel", style)
	_panel.anchor_left = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_top = 1.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = -210
	_panel.offset_right = 210
	_panel.offset_top = -92
	_panel.offset_bottom = -12
	add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	_panel.add_child(box)
	_speaker = Label.new()
	_speaker.add_theme_font_size_override("font_size", FONT_SIZE)
	box.add_child(_speaker)
	_text = Label.new()
	_text.add_theme_font_size_override("font_size", FONT_SIZE)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_text)
	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", 8)
	_hint.modulate = Color(1, 1, 1, 0.5)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_hint)

## `speaker` "" for a note (no name line). `color` tints the name.
func open(speaker: String, text_pages: PackedStringArray, source: Node2D, on_done: Callable = Callable(),
		color: Color = Color(1.0, 0.82, 0.35)) -> bool:
	if text_pages.is_empty():
		return false
	pages = text_pages
	page = 0
	_source = source
	_on_done = on_done
	_speaker.text = speaker
	_speaker.visible = speaker != ""
	_speaker.modulate = color
	is_open = true
	Sfx.play(&"dialogue_open")
	_panel.visible = true
	_show_page()
	return true

func close() -> void:
	if not is_open:
		return
	is_open = false
	Sfx.play(&"dialogue_close")
	_panel.visible = false
	_source = null
	_on_done = Callable()

## Next page; past the last one, close and run `on_done`.
func advance() -> void:
	if not is_open:
		return
	if page + 1 < pages.size():
		page += 1
		Sfx.play(&"dialogue_page")
		_show_page()
		return
	var done := _on_done
	close()
	if done.is_valid():
		done.call()

func _show_page() -> void:
	_text.text = pages[page]
	var last := page + 1 >= pages.size()
	_hint.text = ("E: close" if last else "E: next  (%d/%d)" % [page + 1, pages.size()])

## _input, not _unhandled_input: the NPC under the player would otherwise get
## the same E first and start the talk over.
func _input(event: InputEvent) -> void:
	if not is_open:
		return
	# Not ui_accept: Space is the roll / sprint key.
	if event.is_action_pressed(&"interact"):
		get_viewport().set_input_as_handled()
		advance()
	elif event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close()

func _process(_delta: float) -> void:
	if not is_open:
		return
	if get_tree().paused or not is_instance_valid(_source) or not _source.is_inside_tree():
		close()
		return
	var player := get_tree().get_first_node_in_group(&"player") as Node2D
	if player == null or player.get("dead") or player.global_position.distance_to(_source.global_position) > WALK_AWAY:
		close()
