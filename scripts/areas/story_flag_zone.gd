extends Area2D
## Sets a Story flag the first time the player walks in (playtest 4: Emelia
## moves to the first boss's entrance once you've made it there). Flags are saved;
## dialogue and NPC moves test them with the `flag` condition
## (data/dialogue.gd). Layer: none. Mask: player. Built by tools/build_level1.py.

@export var flag: StringName = &""

func _ready() -> void:
	body_entered.connect(func(b: Node2D) -> void:
		if b.is_in_group(&"player"):
			Story.set_flag(flag))
