extends Polygon2D
## Placeholder art layer (playtest 4, E3). Sits on an actor's `Sprite`
## Polygon2D. With `art` set it hides the square and draws an animated
## sprite as a child instead. Everything the game already does to the
## Sprite keeps working:
##  - scale / rotation (crouch, raised club, the drunk goblin's spin): the
##    child inherits them;
##  - modulate (white hit flash, i-frame see-through, guard tint): inherited;
##  - color (attack tells): mixed into the art by assets/shaders/tell_tint
##    whenever it differs from the colour the scene gave this node (so the
##    king's phase 3 colour shows as a lasting tint).
## Hitboxes are separate nodes and don't change. With `art` empty (or an
## unknown name) the square draws as before.

const ART := preload("res://data/actor_art.gd")
const TELL_SHADER := preload("res://assets/shaders/tell_tint.gdshader")

@export var art: StringName = &""       ## a key of data/actor_art.gd SETS
@export var art_scale: float = 1.0
@export var prop: StringName = &""      ## a key of PROPS, held on the facing side
@export var tell_strength: float = 0.6  ## how far a tell colour pulls the art toward it
@export var run_speed: float = 10.0     ## px/s: faster than this plays the run cycle

var _body: AnimatedSprite2D
var _prop: Sprite2D
var _mat: ShaderMaterial
var _rest_color: Color
var _face_left: bool = false

func _ready() -> void:
	_rest_color = color
	if art == &"" or not ART.SETS.has(art) or not ResourceLoader.exists(ART.ATLAS):
		return
	var set_def: Dictionary = ART.SETS[art]
	var atlas: Texture2D = load(ART.ATLAS)
	_mat = ShaderMaterial.new()
	_mat.shader = TELL_SHADER
	_body = AnimatedSprite2D.new()
	_body.name = "Art"
	_body.sprite_frames = _build_frames(atlas, set_def)
	_body.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_body.material = _mat
	_body.scale = Vector2.ONE * art_scale
	# Feet on the bottom edge of the old square, so tall art grows upward.
	var size: Vector2 = Vector2(set_def.size) * art_scale
	_body.position = Vector2(0, _bottom() - size.y * 0.5)
	add_child(_body)
	_body.play(&"idle")
	if prop != &"" and ART.PROPS.has(prop):
		var p: Dictionary = ART.PROPS[prop]
		var tex := AtlasTexture.new()
		tex.atlas = atlas
		tex.region = Rect2(p.rect)
		_prop = Sprite2D.new()
		_prop.texture = tex
		_prop.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_prop.material = _mat
		_prop.scale = Vector2.ONE * art_scale
		add_child(_prop)
	self_modulate.a = 0.0  # hide the square; children aren't affected

func has_art() -> bool:
	return _body != null

func _build_frames(atlas: Texture2D, set_def: Dictionary) -> SpriteFrames:
	var frames := SpriteFrames.new()
	frames.remove_animation(&"default")
	for anim in [&"idle", &"run", &"hit"]:
		if not set_def.has(String(anim)):
			continue
		var count: int = 1 if anim == &"hit" else ART.FRAMES
		frames.add_animation(anim)
		frames.set_animation_speed(anim, 6.0 if anim == &"idle" else 10.0)
		frames.set_animation_loop(anim, anim != &"hit")
		for i in count:
			var tex := AtlasTexture.new()
			tex.atlas = atlas
			tex.region = Rect2(Vector2(set_def[String(anim)]) + Vector2(set_def.size.x * i, 0), Vector2(set_def.size))
			frames.add_frame(anim, tex)
	return frames

func _bottom() -> float:
	var y := 0.0
	for v in polygon:
		y = maxf(y, v.y)
	return y

func _process(_delta: float) -> void:
	if _body == null:
		return
	var actor := get_parent() as Node2D
	_mat.set_shader_parameter(&"tell_color", color)
	_mat.set_shader_parameter(&"tell_amount", 0.0 if color.is_equal_approx(_rest_color) else tell_strength)
	var vel: Vector2 = actor.get("velocity") if actor is CharacterBody2D else Vector2.ZERO
	var anim := &"run" if vel.length() > run_speed else &"idle"
	if _body.animation != anim:
		_body.play(anim)
	_update_facing(actor, vel)
	_body.flip_h = _face_left
	if _prop:
		var at: Vector2 = ART.PROPS[prop].at * art_scale
		_prop.position = _body.position + Vector2(-at.x if _face_left else at.x, at.y)
		_prop.flip_h = _face_left

## Left or right only (the art is side-on). The player says where it faces;
## enemies face where they move, or the player while aware and standing.
func _update_facing(actor: Node2D, vel: Vector2) -> void:
	if actor == null:
		return
	var facing: Variant = actor.get("_facing")
	var x := 0.0
	if facing is Vector2:
		x = facing.x
	elif absf(vel.x) > 5.0:
		x = vel.x
	else:
		var target: Variant = actor.get("_player")
		if target is Node2D and is_instance_valid(target) and actor.has_method("_is_aware") and actor._is_aware():
			x = target.global_position.x - actor.global_position.x
	if absf(x) > 0.05:
		_face_left = x < 0.0

## A frozen copy of the current frame at the same place (roll afterimages),
## added to `under`. Null without art: the caller draws its own.
func make_ghost(under: Node) -> Sprite2D:
	if _body == null:
		return null
	var g := Sprite2D.new()
	g.texture = _body.sprite_frames.get_frame_texture(_body.animation, _body.frame)
	g.flip_h = _body.flip_h
	g.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	under.add_child(g)
	g.global_transform = _body.global_transform
	return g
