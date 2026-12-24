extends Camera2D
## Player camera (playtest 4, D4): switchable experiments, all set in the T
## menu's Game tab (Settings autoload). Default: look-ahead, framing, light smoothing.
##  - look-ahead: leads toward the way the player moves
##  - lock-on framing: centres between the player and the locked target
##  - smoothing: Camera2D position smoothing (off / light / heavy)
##  - zoom
## Works on `position` (local to the player); Feel's shake owns `offset`.

@export var lookahead_px: float = 48.0      ## at full sprint speed
@export var framing_share: float = 0.4      ## of the way to the locked target
@export var framing_max: float = 96.0       ## px
@export var follow_speed: float = 4.0       ## how fast the lead/framing offset settles (1/s)

var _player: Node2D

func _ready() -> void:
	_player = get_parent() as Node2D
	Settings.changed.connect(_apply)
	_apply()

func _apply() -> void:
	zoom = Vector2.ONE * Settings.zoom()
	var s := Settings.smoothing_speed()
	position_smoothing_enabled = s > 0.0
	position_smoothing_speed = s if s > 0.0 else 5.0

func _process(delta: float) -> void:
	position = position.lerp(target_offset(), 1.0 - exp(-follow_speed * delta))

## Where the camera wants to sit, relative to the player.
func target_offset() -> Vector2:
	if _player == null:
		return Vector2.ZERO
	var lock = _player.get("lock_on")
	if Settings.cam_lock_framing and lock and lock.target and is_instance_valid(lock.target):
		return ((lock.target.global_position - _player.global_position) * framing_share).limit_length(framing_max)
	if Settings.cam_lookahead and _player is CharacterBody2D:
		var v: Vector2 = (_player as CharacterBody2D).velocity
		var sprint: float = _player.get("sprint_speed") if _player.get("sprint_speed") else 160.0
		return v / sprint * lookahead_px if v.length() > 1.0 else Vector2.ZERO
	return Vector2.ZERO
