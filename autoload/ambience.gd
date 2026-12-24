extends Node
## Ambient beds per area (playtest 4, E3). Watches the current scene and fades
## its loops in (data/ambience_loops.gd), so walking between two rooms that
## share a bed keeps it running without a restart. Volume:
## Settings.ambience_volume (T menu, Game tab).

const DATA := preload("res://data/ambience_loops.gd")
const FADE := 1.5  ## seconds from silent to full (and back)

var enabled: bool = true
## The scene file name the beds were last picked for ("" when none).
var current_area: StringName = &""

var _layers := {}  ## loop name -> {player, streams, gap, amp, target, wait}
var _scene_path := ""
var _last_ms := 0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # menus pause; hitstop sets time_scale 0
	for name in DATA.LOOPS:
		var def: Dictionary = DATA.LOOPS[name]
		var streams: Array[AudioStream] = []
		for f in def.files:
			var path: String = DATA.DIR + f
			if not ResourceLoader.exists(path):
				push_warning("Ambience: missing %s" % path)
				continue
			var s: AudioStream = load(path)
			var gusts: bool = def.has("gap")
			if "loop" in s:
				s.loop = not gusts
			streams.append(s)
		if streams.is_empty():
			continue
		var p := AudioStreamPlayer.new()
		p.volume_db = -80.0
		add_child(p)
		_layers[name] = {"player": p, "streams": streams, "gap": def.get("gap", Vector2.ZERO),
			"amp": 0.0, "level": 0.0, "mix": 0.0, "target": 0.0, "wait": 0.0}
	_last_ms = Time.get_ticks_msec()

func has_loop(name: StringName) -> bool:
	return _layers.has(name)

## The volume a loop is fading toward, linear (0 = off). Tests read it.
func target(name: StringName) -> float:
	return _layers[name].target if _layers.has(name) else 0.0

## The loop's present volume, linear.
func amp(name: StringName) -> float:
	return _layers[name].amp if _layers.has(name) else 0.0

func is_playing(name: StringName) -> bool:
	return _layers.has(name) and _layers[name].player.playing

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	var dt := minf((now - _last_ms) / 1000.0, 0.25)  # real time: hitstop must not freeze fades
	_last_ms = now
	var scene := get_tree().current_scene
	var path: String = scene.scene_file_path if scene else ""
	if path != _scene_path:
		_scene_path = path
		current_area = StringName(path.get_file().get_basename())
	_retarget()
	for name in _layers:
		_step(_layers[name], dt)

func _retarget() -> void:
	var beds: Dictionary = DATA.AREAS.get(current_area, {})
	var vol: float = Settings.ambience_linear() if enabled else 0.0
	for name in _layers:
		_layers[name].target = db_to_linear(beds[name]) * vol if beds.has(name) else 0.0

func _step(l: Dictionary, dt: float) -> void:
	var p: AudioStreamPlayer = l.player
	# A 0..1 mix fades in/out at a steady rate; the level (boosted beds go
	# above 1.0) glides between two areas that both use the loop.
	if l.target > 0.0:
		l.level = l.target if l.mix <= 0.0 else move_toward(l.level, l.target, maxf(l.level, l.target) * dt / FADE)
	l.mix = move_toward(l.mix, 1.0 if l.target > 0.0 else 0.0, dt / FADE)
	l.amp = l.level * l.mix
	if l.gap != Vector2.ZERO:
		# Gusts: one-shots at random gaps while the area wants them.
		if l.target > 0.0:
			l.wait -= dt
			if l.wait <= 0.0:
				p.stream = l.streams[_rng.randi_range(0, l.streams.size() - 1)]
				p.play()
				l.wait = _rng.randf_range(l.gap.x, l.gap.y) + p.stream.get_length()
	elif l.amp > 0.0 and not p.playing:
		p.stream = l.streams[0]
		p.play(_rng.randf_range(0.0, maxf(0.0, p.stream.get_length() - 1.0)))
	if l.amp <= 0.0 and p.playing and l.target <= 0.0:
		p.stop()
	p.volume_db = linear_to_db(l.amp) if l.amp > 0.0 else -80.0
