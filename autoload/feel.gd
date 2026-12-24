extends Node
## Combat feel: hitstop (brief freeze) and camera shake.
## Both run on real time, so a shake keeps moving during a hitstop.
## Accessibility (design doc §10): scale or disable each via the vars below.

var hitstop_enabled: bool = true
var shake_scale: float = 1.0  ## 0 = no shake
var damage_numbers_enabled: bool = true

## Placeholder presets, tune by playtest. Hitstop scaled x0.8 after playtest 1. [hitstop sec, shake px, shake sec]
const PRESETS := {
	&"land_hit": [0.04, 2.0, 0.12],   ## player's attack connects
	&"heavy_hit": [0.072, 4.0, 0.18],  ## player's heavy attack connects
	&"take_hit": [0.072, 5.0, 0.25],   ## player hit unguarded
	&"poise_hit": [0.05, 3.5, 0.18],   ## player hit, but their poise held (no stagger)
	&"block":    [0.032, 1.5, 0.10],
	&"parry":    [0.112, 3.5, 0.20],
	&"crit":     [0.10, 4.0, 0.20],    ## riposte: first hit after a parry
	&"death":    [0.16, 7.0, 0.40],
}

var _stop_until: int = 0      ## msec, real time
var _shake_strength: float = 0.0
var _shake_start: int = 0
var _shake_len: int = 1
var _camera: Camera2D
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

## Fire a named preset (see PRESETS).
func impact(kind: StringName) -> void:
	var p: Array = PRESETS[kind]
	Sfx.impact(kind)  # E3: the matching sound (autoload/sfx.gd)
	hitstop(p[0])
	shake(p[1], p[2])

## Freeze gameplay for `sec` real seconds. Overlapping calls extend, never stack.
func hitstop(sec: float) -> void:
	if not hitstop_enabled or sec <= 0.0:
		return
	_stop_until = maxi(_stop_until, Time.get_ticks_msec() + int(sec * 1000.0))
	Engine.time_scale = 0.0

## Shake the current camera. A stronger shake replaces a weaker one.
func shake(strength: float, sec: float) -> void:
	strength *= shake_scale
	if strength <= 0.0:
		return
	var now := Time.get_ticks_msec()
	if strength < _current_strength(now):
		return
	_shake_strength = strength
	_shake_start = now
	_shake_len = maxi(int(sec * 1000.0), 1)

func _current_strength(now: int) -> float:
	var t := float(now - _shake_start) / _shake_len
	return _shake_strength * (1.0 - t) if t < 1.0 else 0.0

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if Engine.time_scale == 0.0 and now >= _stop_until:
		Engine.time_scale = 1.0

	# Rooms swap cameras on scene change; drop a stale one.
	var cam := get_viewport().get_camera_2d()
	if cam != _camera:
		if is_instance_valid(_camera):
			_camera.offset = Vector2.ZERO
		_camera = cam
	if _camera == null:
		return
	var s := _current_strength(now)
	_camera.offset = Vector2(_rng.randf_range(-s, s), _rng.randf_range(-s, s)) if s > 0.0 else Vector2.ZERO
