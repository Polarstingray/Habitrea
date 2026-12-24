extends "res://scripts/items/item_def.gd"
## A usable item. `slot` says where it can be equipped: the hotbar (cycled
## with C, used with G) or the shard slot (F, Health Shard for now; other
## shards may share it later). `refills_on_rest` items are Estus-like: each
## one owned is one use per checkpoint reset.

## HEAL: `power` HP. STAT_BUFF: `modifiers` on Stats for `duration` seconds.
## CURRENCY: `power` currency.
enum Effect { HEAL, STAT_BUFF, CURRENCY }
enum Slot { HOTBAR, SHARD }

@export var effect: Effect = Effect.HEAL
@export var slot: Slot = Slot.HOTBAR
@export var refills_on_rest: bool = false
@export var use_frames: int = 40       ## whole use animation
@export var apply_frame: int = 24      ## the effect lands here; a hit before it wastes the item
@export var move_mult: float = 0.4     ## slow walk while using
@export var power: float = 10.0        ## HEAL: HP restored. CURRENCY: amount gained
@export var duration: float = 0.0      ## STAT_BUFF: in-game seconds (a new one restarts it)
## STAT_BUFF: what changes. See item_def.gd modifier_lines() for the format.
@export var modifiers: Array[Dictionary] = []

func _init() -> void:
	category = Category.CONSUMABLE

func stat_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	match effect:
		Effect.HEAL:
			lines.append("Restores %d HP" % roundi(power))
		Effect.STAT_BUFF:
			lines.append_array(modifier_lines(modifiers))
			lines.append("Lasts %ds" % roundi(duration))
		Effect.CURRENCY:
			lines.append("Gives %d currency" % roundi(power))
	lines.append("Use time %.2fs" % (use_frames / 60.0))
	if refills_on_rest:
		lines.append("Refilled at Fragments of Light")
	return lines
