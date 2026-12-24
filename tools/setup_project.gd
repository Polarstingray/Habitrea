extends SceneTree
## One-shot: writes input map, layer names, autoloads, main scene into
## project.godot. Autoload order matters: Items and Inventory must load
## before SaveSystem (it fills the inventory in its _ready); check the
## [autoload] section after a rerun. Run: godot --headless --path . --script tools/setup_project.gd

func _key(code: Key, shift := false) -> InputEventKey:
	var e := InputEventKey.new()
	e.device = -1
	e.physical_keycode = code
	e.shift_pressed = shift
	return e

func _mouse(btn: MouseButton, shift := false) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.device = -1
	e.button_index = btn
	e.shift_pressed = shift
	return e

func _init() -> void:
	var actions := {
		"move_up": [_key(KEY_W)], "move_down": [_key(KEY_S)],
		"move_left": [_key(KEY_A)], "move_right": [_key(KEY_D)],
		"attack_light": [_mouse(MOUSE_BUTTON_LEFT)],
		"attack_heavy": [_mouse(MOUSE_BUTTON_LEFT, true)],
		"attack_ranged": [_mouse(MOUSE_BUTTON_RIGHT)],
		"special": [_key(KEY_Q)],
		"dodge": [_key(KEY_SPACE)],
		"block": [_mouse(MOUSE_BUTTON_RIGHT, true)],
		"lock_on": [_key(KEY_R)],
		"lock_switch": [_key(KEY_TAB)],
		"use_shard": [_key(KEY_F)],
		"use_hotbar": [_key(KEY_G)],
		"cycle_hotbar": [_key(KEY_C)],
		"switch_weapon": [_key(KEY_X)],
		"inventory": [_key(KEY_I)],
		"interact": [_key(KEY_E)],
		"task_menu": [_key(KEY_T)],
	}
	for a in actions:
		ProjectSettings.set_setting("input/" + a, {"deadzone": 0.2, "events": actions[a]})

	var layers := ["world", "player", "enemy", "hitbox", "hurtbox"]
	for i in layers.size():
		ProjectSettings.set_setting("layer_names/2d_physics/layer_%d" % (i + 1), layers[i])

	ProjectSettings.set_setting("autoload/GameState", "*res://autoload/game_state.gd")
	ProjectSettings.set_setting("autoload/Stats", "*res://autoload/stats.gd")
	ProjectSettings.set_setting("autoload/Tasks", "*res://autoload/tasks.gd")
	ProjectSettings.set_setting("autoload/Items", "*res://autoload/items.gd")
	ProjectSettings.set_setting("autoload/Inventory", "*res://autoload/inventory.gd")
	ProjectSettings.set_setting("autoload/Story", "*res://autoload/story.gd")
	ProjectSettings.set_setting("autoload/SaveSystem", "*res://autoload/save_system.gd")
	ProjectSettings.set_setting("autoload/DevMode", "*res://autoload/dev_mode.gd")
	ProjectSettings.set_setting("autoload/Settings", "*res://autoload/settings.gd")
	ProjectSettings.set_setting("autoload/TaskMenu", "*res://autoload/task_menu.gd")
	ProjectSettings.set_setting("autoload/Feel", "*res://autoload/feel.gd")
	ProjectSettings.set_setting("autoload/InventoryMenu", "*res://autoload/inventory_menu.gd")
	ProjectSettings.set_setting("autoload/FragmentMenu", "*res://autoload/fragment_menu.gd")
	ProjectSettings.set_setting("autoload/DialogueBox", "*res://autoload/dialogue_box.gd")
	ProjectSettings.set_setting("autoload/Sfx", "*res://autoload/sfx.gd")
	ProjectSettings.set_setting("autoload/Ambience", "*res://autoload/ambience.gd")

	ProjectSettings.set_setting("application/run/main_scene", "res://scenes/areas/castle_courtyard.tscn")
	ProjectSettings.set_setting("display/window/size/viewport_width", 640)
	ProjectSettings.set_setting("display/window/size/viewport_height", 360)
	ProjectSettings.set_setting("display/window/size/window_width_override", 1280)
	ProjectSettings.set_setting("display/window/size/window_height_override", 720)
	ProjectSettings.set_setting("physics/common/physics_ticks_per_second", 60)
	ProjectSettings.set_setting("physics/2d/default_gravity", 0.0)
	print("save: ", ProjectSettings.save())
	quit()
