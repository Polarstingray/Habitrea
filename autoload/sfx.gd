extends Node
## Sound effects by name (playtest 4, E3): `Sfx.play(&"hit")`, or
## `Sfx.play(&"swing_enemy", global_position)` to place it in the world
## (panned and quieter with distance). The sounds and their tuning live in
## data/sfx_sounds.gd. Volume: Settings.sfx_volume (T menu, Game tab).
##
## Feel.impact() plays the matching combat sound itself, so hits, blocks,
## parries and deaths need no extra call. Menus are silent.

const SFX_DATA := preload("res://data/sfx_sounds.gd")
const POOL := 12        ## plain players (UI, the player's own sounds)
const POOL_2D := 16     ## placed players (enemies, the world)
const MIN_GAP_MS := 30  ## the same sound twice within this is dropped (stacked hits)
const HISTORY := 64

## Feel.impact kinds -> sounds.
const IMPACT_SOUNDS := {
	&"land_hit": &"hit", &"heavy_hit": &"hit_heavy", &"take_hit": &"hurt",
	&"poise_hit": &"hurt_armored", &"block": &"block", &"parry": &"parry",
	&"crit": &"crit", &"death": &"player_death",
}

var enabled: bool = true
## Names played, newest last (tests and the dev readout read it).
var history: Array[StringName] = []

var _streams := {}      ## name -> Array[AudioStream]
var _last_pick := {}    ## name -> index of the variant played last
var _last_ms := {}      ## name -> Time.get_ticks_msec() of the last play
var _players: Array[AudioStreamPlayer] = []
var _players_2d: Array[AudioStreamPlayer2D] = []
var _next := 0
var _next_2d := 0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # menus pause the game; hitstop sets time_scale 0
	for sound in SFX_DATA.SOUNDS:
		var list: Array[AudioStream] = []
		for f in SFX_DATA.SOUNDS[sound].files:
			var path: String = SFX_DATA.DIR + f
			if ResourceLoader.exists(path):
				list.append(load(path))
			else:
				push_warning("Sfx: missing %s for %s" % [path, sound])
		if not list.is_empty():
			_streams[sound] = list
	for i in POOL:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	for i in POOL_2D:
		var p := AudioStreamPlayer2D.new()
		p.max_distance = 900.0
		p.attenuation = 1.5
		add_child(p)
		_players_2d.append(p)

func has_sound(sound: StringName) -> bool:
	return _streams.has(sound)

## Play a named sound. `at` (a global position) places it in the world.
func play(sound: StringName, at: Variant = null) -> void:
	if not enabled or not _streams.has(sound):
		return
	var volume: float = Settings.sfx_linear()
	if volume <= 0.0:
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_ms.get(sound, -100000)) < MIN_GAP_MS:
		return
	_last_ms[sound] = now
	var def: Dictionary = SFX_DATA.SOUNDS[sound]
	var list: Array = _streams[sound]
	var pick := _rng.randi_range(0, list.size() - 1)
	if list.size() > 1 and pick == int(_last_pick.get(sound, -1)):
		pick = (pick + 1) % list.size()
	_last_pick[sound] = pick
	var player: Node
	if at is Vector2:
		var p2: AudioStreamPlayer2D = _players_2d[_next_2d]
		_next_2d = (_next_2d + 1) % POOL_2D
		p2.global_position = at
		player = p2
	else:
		player = _players[_next]
		_next = (_next + 1) % POOL
	player.stream = list[pick]
	player.volume_db = float(def.get("db", 0.0)) + linear_to_db(volume)
	var jitter: float = def.get("jitter", 0.0)
	player.pitch_scale = maxf(0.05, float(def.get("pitch", 1.0)) + _rng.randf_range(-jitter, jitter))
	player.play()
	history.append(sound)
	if history.size() > HISTORY:
		history.pop_front()

## Called by Feel.impact().
func impact(kind: StringName) -> void:
	if IMPACT_SOUNDS.has(kind):
		play(IMPACT_SOUNDS[kind])
