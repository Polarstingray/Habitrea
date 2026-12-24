extends "res://scripts/ai/mutated_orc.gd"
## The Fallen Orc King (design doc §7): a stronger Mutated Orc with the same
## three moves (close heavy, lunge combo, stampede), driven by phases:
##  1  Sits on his throne: no AI, can't be hit or locked onto. The arena's
##     BossEncounter sends his 2 Mutated Orcs together; when they're dead it calls rise().
##  2  rise(): stands, steps off the throne, fights. 100%..30% HP.
##  3  Below `phase3_threshold` HP: purple and black haze pours off him,
##     stampedes come more often, punish windows get a little longer, and he
##     casts Abyssal Fog (pools that hurt and, after 3s inside, blind).
## No class_name, so headless runs can load it.

signal phase_changed(phase: int)

@export var reach_mult: float = 1.3        ## bigger body: hitboxes reach further
@export var phase3_threshold: float = 0.3  ## fraction of max HP

@export_group("Phase 3")
@export var p3_stampede_cooldown: float = 2.0
@export var p3_punish_bonus: float = 0.3   ## added to every recover window
@export var p3_color: Color = Color(0.32, 0.18, 0.38)
@export var fog_cooldown: float = 7.0
@export var fog_cast_time: float = 1.0     ## tell: purple glow + "!!"
@export var fog_recover: float = 0.8
@export var fog_pools: int = 3             ## one on the player, the rest near them
@export var fog_spread: float = 90.0
@export var arena_rect: Rect2 = Rect2(-224, -376, 448, 352)  ## pools stay inside
@export_group("")

const FOG := preload("res://scripts/areas/abyssal_fog.gd")

var phase: int = 1
var _casting: bool = false
var _fog_cd: float = 0.0
var _haze_timer: float = 0.0

func _ready() -> void:
	can_grab = false  # E2: the grab is the Mutated Orc's; the boss keeps his three moves
	super._ready()
	health.changed.connect(_on_hp_changed)
	_sit()

func _debug_text() -> String:
	return "%s P%d [%s]" % [name, phase, "CAST" if _casting else State.keys()[state]]

## Phase 1: on the throne, out of the fight entirely.
func _sit() -> void:
	phase = 1
	remove_from_group(&"enemies")  # no lock-on, no reset() calls
	anchored = true  # playtest 3: orcs can't shove him off the throne
	add_to_group(&"anchored")
	hurtbox.set_deferred("monitorable", false)

## Phase 1 -> 2: stand up, step off the throne, fight.
func rise() -> void:
	anchored = false
	remove_from_group(&"anchored")
	_show_tell("!!")
	var tw := create_tween()
	tw.tween_property(sprite, "scale", Vector2(1.3, 1.3), 0.45)
	tw.tween_property(sprite, "scale", Vector2.ONE, 0.15)
	tw.tween_property(self, "global_position", global_position + Vector2(0, 48), 0.6)  # step off the throne, south toward the door
	await tw.finished
	knows_player = true
	sight_range = 4000.0
	add_to_group(&"enemies")
	hurtbox.monitorable = true
	phase = 2
	phase_changed.emit(2)
	_set_state(State.AWARE)

## Intro / sending an orc: a short gesture from the throne.
func gesture() -> void:
	_show_tell("!")
	var tw := create_tween()
	tw.tween_property(sprite, "scale", Vector2(0.9, 1.2), 0.2)
	tw.tween_property(sprite, "scale", Vector2.ONE, 0.2)
	tw.tween_callback(func(): if phase == 1: tell.visible = false)

func _on_hp_changed(hp: float, max_hp: float) -> void:
	if phase == 2 and hp > 0.0 and hp <= max_hp * phase3_threshold:
		phase = 3
		stampede_cooldown = p3_stampede_cooldown
		base_color = p3_color
		_fog_cd = 1.5  # first fog soon after the change
		if state in [State.IDLE, State.AWARE, State.RECOVER]:
			sprite.color = base_color
		for i in 10:
			_haze_puff()
		phase_changed.emit(3)

func _think(delta: float, to_player: Vector2) -> void:
	if phase == 1:
		return  # on the throne (or rising: the tween moves him)
	if phase == 3:
		_fog_cd -= delta
		_haze_timer -= delta
		if _haze_timer <= 0.0:
			_haze_timer = 0.12
			_haze_puff()
	if _casting:
		if _timer <= 0.0:
			_casting = false
			_cast_fog()
			_set_state(State.RECOVER, fog_recover)
		return
	if phase == 3 and state == State.AWARE and _fog_cd <= 0.0 and to_player.length() > heavy_range:
		_start_cast()
		return
	super._think(delta, to_player)

func _set_state(s: State, time: float = 0.0) -> void:
	if phase == 3 and s == State.RECOVER:
		time += p3_punish_bonus
	tell.modulate = Color.WHITE
	super._set_state(s, time)

func _arm(damage: float, parryable: bool, stagger: int, push: float, reach: float, size: float, poise: float = 10.0) -> void:
	super._arm(damage, parryable, stagger, push, reach * reach_mult, size * reach_mult, poise)

## Abyssal Fog tell: stands still, glows purple, "!!" in purple.
func _start_cast() -> void:
	_casting = true
	_timer = fog_cast_time
	_fog_cd = fog_cooldown
	hitbox.active = false
	sprite.scale = Vector2(1.1, 1.1)
	sprite.color = Color(0.6, 0.2, 0.8)
	_show_tell("!!")
	tell.modulate = Color(0.8, 0.4, 1.0)

func _cast_fog() -> void:
	if _player == null:
		return
	for i in fog_pools:
		var at := _player.global_position
		if i > 0:
			at += Vector2.from_angle(randf() * TAU) * randf_range(fog_spread * 0.5, fog_spread)
		at = at.clamp(arena_rect.position, arena_rect.end)
		var pool: Area2D = FOG.new()
		pool.position = at
		get_parent().add_child(pool)

## Phase 3 tell: purple and black haze drifting off him.
func _haze_puff() -> void:
	var p := Polygon2D.new()
	var pts := PackedVector2Array()
	for i in 8:
		pts.append(Vector2.from_angle(TAU * i / 8.0) * 4.0)
	p.polygon = pts
	p.color = Color(0.45, 0.15, 0.6, 0.7) if randf() < 0.6 else Color(0.05, 0.02, 0.08, 0.7)
	p.z_index = 5
	get_parent().add_child(p)
	p.global_position = global_position + Vector2(randf_range(-18.0, 18.0), randf_range(-14.0, 14.0))
	var tw := p.create_tween().set_parallel()
	tw.tween_property(p, "position:y", p.position.y - 18.0, 0.8)
	tw.tween_property(p, "scale", Vector2(2.2, 2.2), 0.8)
	tw.tween_property(p, "modulate:a", 0.0, 0.8)
	tw.chain().tween_callback(p.queue_free)

func _on_death() -> void:
	super._on_death()
	_casting = false
