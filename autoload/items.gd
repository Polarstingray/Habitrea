extends Node
## Item registry: every item definition (data/items/*.tres), by id.
## Add a new item's .tres to DEFS. Definitions are read-only data; what the
## player owns and has equipped lives in the `Inventory` autoload.

const ItemDef := preload("res://scripts/items/item_def.gd")
const WeaponDef := preload("res://scripts/items/weapon_def.gd")
const ConsumableDef := preload("res://scripts/items/consumable_def.gd")
const ArmorDef := preload("res://scripts/items/armor_def.gd")
const AccessoryDef := preload("res://scripts/items/accessory_def.gd")

const DEFS: Array[Resource] = [
	preload("res://data/items/rusted_sword.tres"),
	preload("res://data/items/arming_sword.tres"),
	preload("res://data/items/estoc.tres"),
	preload("res://data/items/crossbow.tres"),
	preload("res://data/items/hunting_bow.tres"),
	preload("res://data/items/fists.tres"),
	preload("res://data/items/rusted_helm.tres"),
	preload("res://data/items/rusted_chestplate.tres"),
	preload("res://data/items/rusted_leggings.tres"),
	preload("res://data/items/rusted_boots.tres"),
	preload("res://data/items/guard_helm.tres"),
	preload("res://data/items/guard_chestplate.tres"),
	preload("res://data/items/guard_leggings.tres"),
	preload("res://data/items/guard_boots.tres"),
	preload("res://data/items/silver_necklace.tres"),
	preload("res://data/items/health_shard.tres"),
	preload("res://data/items/stamina_draught.tres"),
	preload("res://data/items/shard_of_might.tres"),
	preload("res://data/items/shard_of_sacrifice.tres"),
	preload("res://data/items/shard_of_light.tres"),
	preload("res://data/items/faded_coin.tres"),
	preload("res://data/items/nobles_purse.tres"),
	preload("res://data/items/rampart_key.tres"),
	preload("res://data/items/cell_key.tres"),
]

var _by_id: Dictionary = {}

## Old id -> new id, for saves written before a rename. Playtest 4: the Shard of
## Discipline became the Shard of Might (it boosts Vitality and Endurance; the
## name is free for a future item that boosts Discipline).
const RENAMED := {&"shard_of_discipline": &"shard_of_might"}

## `id` as it is called now.
func current_id(id: StringName) -> StringName:
	return RENAMED.get(id, id)

func _init() -> void:
	for d in DEFS:
		assert(not _by_id.has(d.id), "duplicate item id %s" % d.id)
		_by_id[d.id] = d

## The definition for `id`, or null if there's no such item.
func get_def(id: StringName) -> Resource:
	return _by_id.get(id)

func has(id: StringName) -> bool:
	return _by_id.has(id)

func is_weapon(id: StringName) -> bool:
	var d := get_def(id)
	return d != null and d is WeaponDef

func is_armor(id: StringName) -> bool:
	var d := get_def(id)
	return d != null and d is ArmorDef

func is_accessory(id: StringName) -> bool:
	var d := get_def(id)
	return d != null and d is AccessoryDef

func is_consumable(id: StringName) -> bool:
	var d := get_def(id)
	return d != null and d is ConsumableDef

## Every listed (non-hidden) item id, in registry order.
func all_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for d in DEFS:
		if not d.hidden:
			out.append(d.id)
	return out
