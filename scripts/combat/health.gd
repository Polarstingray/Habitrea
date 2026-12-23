class_name Health
extends Node
## Reusable HP pool. Attach as a child of anything that can be damaged.

signal changed(hp: float, max_hp: float)
signal died

@export var max_hp: float = 20.0
var hp: float

func _ready() -> void:
	hp = max_hp

func damage(amount: float) -> void:
	if hp <= 0.0:
		return
	hp = max(hp - amount, 0.0)
	changed.emit(hp, max_hp)
	if hp == 0.0:
		died.emit()

func heal(amount: float) -> void:
	hp = min(hp + amount, max_hp)
	changed.emit(hp, max_hp)

## New maximum, keeping the same share of HP (full stays full).
func set_max_hp(value: float) -> void:
	if is_equal_approx(value, max_hp):
		return
	hp *= value / max_hp
	max_hp = value
	changed.emit(hp, max_hp)

func reset() -> void:
	hp = max_hp
	changed.emit(hp, max_hp)
