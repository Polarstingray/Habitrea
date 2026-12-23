extends "res://scripts/items/item_def.gd"
## A usable item. `slot` says where it can be equipped: the hotbar (cycled
## with C, used with G) or the shard slot (F, Health Shard for now; other
## shards may share it later). `refills_on_rest` items are Estus-like: each
## one owned is one use per checkpoint reset.

enum Effect { HEAL, STAMINA_BOOST }
enum Slot { HOTBAR, SHARD }

@export var effect: Effect = Effect.HEAL
@export var slot: Slot = Slot.HOTBAR
@export var refills_on_rest: bool = false
@export var use_frames: int = 40       ## whole use animation
@export var apply_frame: int = 24      ## the effect lands here; a hit before it wastes the item
@export var move_mult: float = 0.4     ## slow walk while using
@export var power: float = 10.0        ## HEAL: HP restored. STAMINA_BOOST: regen multiplier
@export var duration: float = 0.0      ## STAMINA_BOOST: seconds (a new one restarts it)
@export var delay_mult: float = 1.0    ## STAMINA_BOOST: regen delay multiplier

func _init() -> void:
	category = Category.CONSUMABLE

func stat_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	match effect:
		Effect.HEAL:
			lines.append("Restores %d HP" % roundi(power))
		Effect.STAMINA_BOOST:
			lines.append("Stamina regen x%s for %ds" % [str(power), roundi(duration)])
			lines.append("Regen delay x%s" % str(delay_mult))
	lines.append("Use time %.2fs" % (use_frames / 60.0))
	if refills_on_rest:
		lines.append("Refilled at Fragments of Light")
	return lines
