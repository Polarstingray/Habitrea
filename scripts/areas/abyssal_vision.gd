extends CanvasLayer
## Abyssal Fog's vision debuff (design doc §7: "3s in abyssal fog debuffs the
## player's vision"). Fog pools call `expose()` every tick the player stands
## in one. Exposure builds while inside (the edges darken a little as a
## warning) and drains outside; at `blind_after` seconds the screen goes dark
## except a small circle around the player for `blind_time`. Put one in any
## room that has fog, before the HUD so bars stay readable. Group: abyssal_vision.

@export var blind_after: float = 3.0
@export var blind_time: float = 5.0
@export var drain_rate: float = 1.0      ## exposure lost per second outside fog
@export var clear_radius: float = 48.0   ## px around the player that stays visible
@export var warn_strength: float = 0.35  ## darkness at full exposure, before blinding

const SHADER := """
shader_type canvas_item;
uniform vec2 center;
uniform vec2 size;
uniform float radius;
uniform float strength;
void fragment() {
	float d = distance(UV * size, center);
	float a = smoothstep(radius, radius + 70.0, d) * strength;
	COLOR = vec4(0.05, 0.0, 0.08, a);
}
"""

var exposure: float = 0.0
var _blind: float = 0.0
var _hit: bool = false
var _strength: float = 0.0
var _rect: ColorRect
var _mat: ShaderMaterial

func _ready() -> void:
	add_to_group(&"abyssal_vision")
	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sh := Shader.new()
	sh.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_rect.material = _mat
	add_child(_rect)
	_apply()

func expose() -> void:
	_hit = true

var blinded: bool:
	get: return _blind > 0.0

func clear() -> void:
	exposure = 0.0
	_blind = 0.0

func _physics_process(delta: float) -> void:
	if delta == 0.0:
		return
	if _hit:
		exposure += delta
	else:
		exposure = maxf(exposure - drain_rate * delta, 0.0)
	_hit = false
	if exposure >= blind_after:
		exposure = 0.0
		_blind = blind_time
	_blind = maxf(_blind - delta, 0.0)

func _process(delta: float) -> void:
	var target := 1.0 if _blind > 0.0 else exposure / blind_after * warn_strength
	_strength = move_toward(_strength, target, delta * 2.5)
	_apply()

func _apply() -> void:
	var size := get_viewport().get_visible_rect().size
	var center := size / 2.0
	var player := get_tree().get_first_node_in_group(&"player") as Node2D
	if player:
		center = player.get_global_transform_with_canvas().origin
	_mat.set_shader_parameter("center", center)
	_mat.set_shader_parameter("size", size)
	_mat.set_shader_parameter("radius", clear_radius)
	_mat.set_shader_parameter("strength", _strength)
	_rect.visible = _strength > 0.001
