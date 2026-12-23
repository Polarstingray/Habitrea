extends Control
## Placeholder item icon (until real art): a dark square with the item's
## polygon (item_def.gd icon_points) and optional overlay text. Used by the
## inventory menu and the HUD quick slots.

var def: Resource:              ## item_def.gd, or null for an empty slot
	set(v): def = v; queue_redraw()
var count_text: String = "":    ## bottom right (x3, 2/3, slot number)
	set(v): count_text = v; queue_redraw()
var hint: String = "":          ## top left (key hint)
	set(v): hint = v; queue_redraw()
var center_text: String = "":   ## middle, when there's no item (e.g. "none")
	set(v): center_text = v; queue_redraw()
var dimmed: bool = false:       ## greyed out (no uses left)
	set(v): dimmed = v; queue_redraw()
var selected: bool = false:     ## gold border
	set(v): selected = v; queue_redraw()
var hovered: bool = false:      ## bright border
	set(v): hovered = v; queue_redraw()
var marked: bool = false:       ## gold corner: equipped somewhere
	set(v): marked = v; queue_redraw()

const BG := Color(0.07, 0.06, 0.05, 0.9)
const BORDER := Color(1, 1, 1, 0.18)
const GOLD := Color(1.0, 0.82, 0.35)
const FONT_SIZE := 8

func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, BG)
	var border := GOLD if selected else (Color(1, 1, 1, 0.7) if hovered else BORDER)
	draw_rect(r.grow(-0.5), border, false, 1.0)
	var font := get_theme_default_font()
	if def:
		var s := minf(size.x, size.y) / 26.0
		var pts := PackedVector2Array()
		for p in def.icon_points:
			pts.append(size / 2.0 + p * s)
		var c: Color = def.icon_color
		if dimmed:
			c = c.darkened(0.6)
		draw_colored_polygon(pts, c)
	elif center_text != "":
		_text(font, Vector2(0, size.y / 2.0 + 3), center_text, HORIZONTAL_ALIGNMENT_CENTER, Color(1, 1, 1, 0.45))
	if marked:
		draw_colored_polygon(PackedVector2Array([Vector2(size.x - 7, 1), Vector2(size.x - 1, 1), Vector2(size.x - 1, 7)]), GOLD)
	if hint != "":
		_text(font, Vector2(2, 9), hint, HORIZONTAL_ALIGNMENT_LEFT, Color(1, 1, 1, 0.65))
	if count_text != "":
		_text(font, Vector2(0, size.y - 2), count_text, HORIZONTAL_ALIGNMENT_RIGHT, Color.WHITE)

func _text(font: Font, pos: Vector2, text: String, align: HorizontalAlignment, color: Color) -> void:
	var w := size.x - 4.0
	pos.x += 2.0
	draw_string_outline(font, pos, text, align, w, FONT_SIZE, 3, Color.BLACK)
	draw_string(font, pos, text, align, w, FONT_SIZE, color)
