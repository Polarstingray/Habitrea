extends Node
## Player options (playtest 4, D2 / D4). Kept in their own file next to the
## save (save.json -> save_settings.json), so "Reset game progress" keeps them.
## Edited in the T menu's Game tab. Listeners: `changed`.

signal changed

## D2: while locked on (and not sprinting) the player faces the target.
var lock_face_target: bool = true
## D4 camera options. Defaults picked after playtesting them: look-ahead,
## lock-on framing and light smoothing on.
var cam_lookahead: bool = true       ## lead toward the way the player moves
var cam_lock_framing: bool = true    ## centre between the player and the locked target
var cam_smoothing: int = 1           ## index into SMOOTHING
var cam_zoom: int = 1                ## index into ZOOMS

const SMOOTHING := [0.0, 8.0, 4.0]   ## Camera2D position_smoothing_speed; 0 = off
const SMOOTHING_NAMES := ["Off", "Light", "Heavy"]
const ZOOMS := [0.75, 1.0, 1.25, 1.5]
const ZOOM_NAMES := ["0.75x (see more)", "1x", "1.25x", "1.5x"]
## E3: sound effect volume, index into SFX_VOLUMES.
var sfx_volume: int = 4
const SFX_VOLUMES := [0.0, 0.25, 0.5, 0.75, 1.0]
const SFX_VOLUME_NAMES := ["Off", "25%", "50%", "75%", "100%"]
## E3: ambient loop volume, same steps as sound effects.
var ambience_volume: int = 4
const KEYS := ["lock_face_target", "cam_lookahead", "cam_lock_framing", "cam_smoothing", "cam_zoom", "sfx_volume", "ambience_volume"]

var path: String

func _ready() -> void:
	var save: String = OS.get_environment("HABITREA_SAVE") if OS.has_environment("HABITREA_SAVE") else "user://save.json"
	path = save.get_basename() + "_settings.json"
	load_settings()

func zoom() -> float:
	return ZOOMS[clampi(cam_zoom, 0, ZOOMS.size() - 1)]

func sfx_linear() -> float:
	return SFX_VOLUMES[clampi(sfx_volume, 0, SFX_VOLUMES.size() - 1)]

func ambience_linear() -> float:
	return SFX_VOLUMES[clampi(ambience_volume, 0, SFX_VOLUMES.size() - 1)]

func smoothing_speed() -> float:
	return SMOOTHING[clampi(cam_smoothing, 0, SMOOTHING.size() - 1)]

## Change one option, save, tell listeners.
func set_option(key: String, value: Variant) -> void:
	if not key in KEYS:
		return
	set(key, value)
	save_settings()
	changed.emit()

func save_settings() -> void:
	var data := {}
	for k in KEYS:
		data[k] = get(k)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data))

func load_settings() -> void:
	if not FileAccess.file_exists(path):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		return
	for k in KEYS:
		if data.has(k):
			var v = data[k]
			set(k, int(v) if typeof(get(k)) == TYPE_INT else v)
	changed.emit()
