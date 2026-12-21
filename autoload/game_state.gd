extends Node
## Global game state: currency, last checkpoint, death marker.
## See design doc §8 (checkpoints, death penalty).

signal currency_changed(amount: int)

var currency: int = 0:
	set(v):
		currency = max(v, 0)
		currency_changed.emit(currency)

var last_checkpoint_id: StringName = &""
