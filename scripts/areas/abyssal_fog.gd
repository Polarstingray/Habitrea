extends Area2D
## Abyssal Fog pool (design doc §7, Fallen Orc King phase 3). Built in code:
## `FOG.new()`, set position, add to the room. A faint ring warns for
## `warn_time`, then the purple-black ooze hurts the player standing in it
## (`tick_damage` every `tick_interval`, straight to Health: no stagger, no
## block, i-frames don't help) and feeds the room's AbyssalVision overlay,
## which blinds after 3s of exposure. No class_name (headless runs).

@export var radius: float = 34.0
@export var warn_time: float = 0.8
@export var active_time: float = 5.0
@export var fade_time: float = 0.6
@export var tick_damage: float = 1.0
@export var tick_interval: float = 0.5

var _t: float = 0.0
var _tick: float = 0.0

func _ready() -> void:
	collision_layer = 0
	collision_mask = 2  # player
	z_index = -1        # on the floor, under bodies
	add_to_group(&"abyssal_fog")
	var cs := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = radius
	cs.shape = circle
	add_child(cs)

func _physics_process(delta: float) -> void:
	if delta == 0.0:
		return  # hitstop
	_t += delta
	queue_redraw()
	if _t >= warn_time + active_time + fade_time:
		queue_free()
		return
	if _t < warn_time or _t > warn_time + active_time:
		return
	for b in get_overlapping_bodies():
		if b.is_in_group(&"player") and not b.dead:
			var vision := get_tree().get_first_node_in_group(&"abyssal_vision")
			if vision:
				vision.expose()
			_tick -= delta
			if _tick <= 0.0:
				_tick = tick_interval
				b.health.damage(tick_damage)
				preload("res://scripts/combat/damage_number.gd").spawn(
					b.global_position, str(int(tick_damage)), Color(0.75, 0.4, 1.0))

func _draw() -> void:
	if _t < warn_time:
		var k := _t / warn_time
		draw_arc(Vector2.ZERO, radius * k, 0.0, TAU, 32, Color(0.6, 0.25, 0.85, 0.8), 1.5)
		draw_circle(Vector2.ZERO, radius * k, Color(0.4, 0.1, 0.55, 0.15))
		return
	var a := 1.0
	if _t > warn_time + active_time:
		a = 1.0 - (_t - warn_time - active_time) / fade_time
	draw_circle(Vector2.ZERO, radius, Color(0.12, 0.03, 0.18, 0.75 * a))
	for i in 6:
		var ph := _t * (0.9 + i * 0.2) + i * 1.3
		var off := Vector2(cos(ph), sin(ph * 1.3)) * radius * 0.45
		var col := Color(0.5, 0.2, 0.7, 0.35 * a) if i % 2 == 0 else Color(0.02, 0.0, 0.04, 0.5 * a)
		draw_circle(off, radius * (0.35 + 0.1 * sin(ph * 2.0)), col)
