extends Node
## What the player owns and has equipped (Dark Souls style, design doc §6, §8).
##  - counts: every item owned (id -> quantity). Weapons count too, so the
##    same sword can only sit in both weapon slots if you own two.
##  - Equipment: 2 weapon slots (X switches, an empty slot is bare hands),
##    4 armor slots (armor_def.gd Slot order), 1 accessory slot (necklace).
##  - Equip load: armor + both weapons against Stats' capacity. The tier
##    (LOAD_TIERS) changes the player's roll, regen and walk.
##  - Shard slot (F): the Health Shard for now; other shards may share it.
##  - Hotbar: 5 consumable slots, one selected (C cycles, G uses).
##  - Items that refill on rest (Health Shard) have charges: one use per
##    item owned, refilled by GameState.reset_world() (rest, death, load).
## Saved by SaveSystem (to_save / load_save). The `InventoryMenu` autoload
## is the UI; the player reads the active weapon and uses items from here.

signal changed                       ## anything at all (UI refreshes on this)
signal weapon_changed(def: Resource) ## the weapon in hand changed
signal item_used(id: StringName)

const WEAPON_SLOTS := 2
const HOTBAR_SIZE := 5
const FISTS := &"fists"
const START_WEAPON := &"rusted_sword"
const SHARD_ITEM := &"health_shard"
const ItemDef := preload("res://scripts/items/item_def.gd")
const ConsumableDef := preload("res://scripts/items/consumable_def.gd")
const ARMOR_SLOTS := 4
const ACCESSORY_SOURCE := "accessory"  ## its Stats modifiers' source
const ABSORB_CAP := 0.6  ## most damage a full set of armor can absorb

## TUNING TABLE. The first tier whose `below` is above load / capacity
## applies; exactly 100% is still heavy. The last tier is over 100%.
## `roll`: roll distance multiplier (0 = can't roll). `roll_time`: roll
## duration multiplier (longer = slower). `iframes`: added to the roll's
## i-frames. `roll_cost`: added stamina per roll. `regen`, `walk`, `sprint_mult`:
## stamina regen, walk and sprint speed multipliers. Playtest 4: heavy armor has
## to feel like weights (slower walk, a slow short roll that costs more).
const LOAD_TIERS: Array[Dictionary] = [
	{"id": &"light", "name": "Light", "below": 0.3, "roll": 1.2, "roll_time": 1.0, "iframes": 0, "roll_cost": 0.0,
		"regen": 1.0, "walk": 1.0, "sprint": true, "sprint_mult": 1.0, "text": "Longer roll"},
	{"id": &"normal", "name": "Normal", "below": 0.7, "roll": 1.0, "roll_time": 1.0, "iframes": 0, "roll_cost": 0.0,
		"regen": 1.0, "walk": 1.0, "sprint": true, "sprint_mult": 1.0, "text": "Normal roll"},
	{"id": &"heavy", "name": "Heavy", "below": 1.00001, "roll": 0.75, "roll_time": 1.25, "iframes": -4, "roll_cost": 1.0,
		"regen": 0.7, "walk": 0.85, "sprint": true, "sprint_mult": 0.85, "text": "Slow, short roll; slower walk and stamina"},
	{"id": &"overloaded", "name": "Overloaded", "below": INF, "roll": 0.0, "roll_time": 1.0, "iframes": 0, "roll_cost": 0.0,
		"regen": 0.7, "walk": 0.5, "sprint": false, "sprint_mult": 0.0, "text": "Can't roll or sprint"},
]

var counts: Dictionary = {}    ## StringName -> int
var charges: Dictionary = {}   ## refills_on_rest items: StringName -> uses left
var weapon_slots: Array[StringName] = []
var active_slot: int = 0
var armor_slots: Array[StringName] = []  ## indexed by armor_def.gd Slot
var accessory: StringName = &""
var hotbar: Array[StringName] = []
var hotbar_index: int = 0
var shard_slot: StringName = SHARD_ITEM

func _init() -> void:
	_set_defaults()

## Fresh game: the Rusted Sword in hand, nothing else.
func _set_defaults() -> void:
	counts = {START_WEAPON: 1}
	charges = {}
	weapon_slots.clear()
	weapon_slots.resize(WEAPON_SLOTS)
	weapon_slots.fill(&"")
	weapon_slots[0] = START_WEAPON
	active_slot = 0
	armor_slots.clear()
	armor_slots.resize(ARMOR_SLOTS)
	armor_slots.fill(&"")
	accessory = &""
	hotbar.clear()
	hotbar.resize(HOTBAR_SIZE)
	hotbar.fill(&"")
	hotbar_index = 0
	shard_slot = SHARD_ITEM

func reset() -> void:
	_set_defaults()
	_apply_accessory()
	_emit_all()

func _emit_all() -> void:
	weapon_changed.emit(active_weapon())
	changed.emit()

# --- ownership --------------------------------------------------------------

func count(id: StringName) -> int:
	return counts.get(id, 0)

func charges_of(id: StringName) -> int:
	return charges.get(id, 0)

func _refills(id: StringName) -> bool:
	var d := Items.get_def(id)
	return d != null and Items.is_consumable(id) and d.refills_on_rest

## Pick up `n` of `id`. A new hotbar consumable goes into the first empty
## hotbar slot (so a found draught is usable right away).
func add(id: StringName, n: int = 1) -> void:
	if not Items.has(id) or n <= 0:
		push_warning("Inventory.add: unknown item %s" % id)
		return
	var had := count(id)
	counts[id] = had + n
	if _refills(id):
		charges[id] = charges_of(id) + n
	var d := Items.get_def(id)
	if had == 0 and Items.is_consumable(id) and d.slot == ConsumableDef.Slot.HOTBAR and not hotbar.has(id):
		var free := hotbar.find(&"")
		if free >= 0:
			hotbar[free] = id
			if hotbar[hotbar_index] == &"":
				hotbar_index = free
	changed.emit()

## Lose `n` of `id` (used up or discarded). Equipped copies past what's
## left are unequipped; a consumable at 0 leaves the hotbar.
func remove(id: StringName, n: int = 1) -> void:
	var left := maxi(count(id) - n, 0)
	if left == 0:
		counts.erase(id)
	else:
		counts[id] = left
	if _refills(id):
		charges[id] = mini(charges_of(id), left)
	var before := active_weapon()
	for i in range(WEAPON_SLOTS - 1, -1, -1):
		if weapon_slots[i] == id and weapon_slots.count(id) > left:
			weapon_slots[i] = &""
	if left == 0 and armor_slots.has(id):
		armor_slots[armor_slots.find(id)] = &""
	if accessory == id and left == 0:
		accessory = &""
		_apply_accessory()
	if left == 0 and hotbar.has(id):
		hotbar[hotbar.find(id)] = &""
		_fix_hotbar_index()
	if active_weapon() != before:
		weapon_changed.emit(active_weapon())
	changed.emit()

func can_discard(id: StringName) -> bool:
	var d := Items.get_def(id)
	return d != null and d.discardable and count(id) > 0

func discard(id: StringName, n: int = 1) -> void:
	if can_discard(id):
		remove(id, n)

## Ids owned in a category (Items' order), for the inventory grid.
func owned_in(category: int) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in Items.all_ids():
		if count(id) > 0 and Items.get_def(id).category == category:
			out.append(id)
	return out

# --- weapons ----------------------------------------------------------------

## The weapon definition in hand (bare hands for an empty slot).
func active_weapon() -> Resource:
	var id := weapon_slots[active_slot]
	return Items.get_def(id if id != &"" else FISTS)

func equip_weapon(slot: int, id: StringName) -> void:
	if id == &"":
		unequip_weapon(slot)
		return
	if not Items.is_weapon(id) or count(id) <= 0:
		return
	var before := active_weapon()
	# Only one copy owned and it's in the other slot: move it here.
	var other := 1 - slot if WEAPON_SLOTS == 2 else -1
	if other >= 0 and weapon_slots[other] == id and count(id) < 2:
		weapon_slots[other] = &""
	weapon_slots[slot] = id
	if active_weapon() != before:
		weapon_changed.emit(active_weapon())
	changed.emit()

func unequip_weapon(slot: int) -> void:
	var before := active_weapon()
	weapon_slots[slot] = &""
	if active_weapon() != before:
		weapon_changed.emit(active_weapon())
	changed.emit()

## X: the next weapon slot that holds something (empty slots are skipped).
## False if there's nothing else to switch to.
func switch_weapon() -> bool:
	for step in range(1, WEAPON_SLOTS + 1):
		var i := (active_slot + step) % WEAPON_SLOTS
		if i == active_slot:
			break
		if weapon_slots[i] != &"":
			var before := active_weapon()
			active_slot = i
			if active_weapon() != before:
				weapon_changed.emit(active_weapon())
			changed.emit()
			return true
	return false

func set_active_slot(i: int) -> void:
	var before := active_weapon()
	active_slot = clampi(i, 0, WEAPON_SLOTS - 1)
	if active_weapon() != before:
		weapon_changed.emit(active_weapon())
	changed.emit()

# --- armor and equip load -----------------------------------------------------

## Wear `id` in the slot it's made for, replacing what's there.
func equip_armor(id: StringName) -> void:
	if not Items.is_armor(id) or count(id) <= 0:
		return
	armor_slots[Items.get_def(id).slot] = id
	changed.emit()

func unequip_armor(slot: int) -> void:
	armor_slots[slot] = &""
	changed.emit()

## Share of each hit the worn armor absorbs, 0 to ABSORB_CAP.
func absorption() -> float:
	var total := 0.0
	for id in armor_slots:
		if id != &"":
			total += Items.get_def(id).defense
	return clampf(total, 0.0, ABSORB_CAP)

## Poise of the worn armor (playtest 4, D1): the size of the player's poise meter.
func poise() -> float:
	var total := 0.0
	for id in armor_slots:
		if id != &"":
			total += Items.get_def(id).poise
	return total

## Weight of worn armor plus both weapon slots.
func equip_weight() -> float:
	var total := 0.0
	for id: StringName in armor_slots + weapon_slots:
		if id != &"":
			total += Items.get_def(id).weight
	return total

## Weight / capacity: 1.0 = full.
func load_ratio() -> float:
	return equip_weight() / Stats.equip_load_capacity()

## The LOAD_TIERS row in effect.
func load_tier() -> Dictionary:
	return tier_for(load_ratio())

## "27.0 / 30.0 (Heavy 90%)", with `staged` attribute points (Fragment menu preview).
func load_text(staged: Dictionary = {}) -> String:
	var cap := Stats.equip_load_capacity(staged)
	var ratio := equip_weight() / cap
	return "%.1f / %.1f (%s %d%%)" % [equip_weight(), cap, tier_for(ratio).name, roundi(ratio * 100.0)]

func tier_for(ratio: float) -> Dictionary:
	for t in LOAD_TIERS:
		if ratio < t.below:
			return t
	return LOAD_TIERS.back()

# --- accessory --------------------------------------------------------------

func equip_accessory(id: StringName) -> void:
	if id != &"":
		if not Items.is_accessory(id) or count(id) <= 0:
			return
	accessory = id
	_apply_accessory()
	changed.emit()

## Put the equipped accessory's modifiers on Stats, replacing the last one's.
func _apply_accessory() -> void:
	Stats.remove_modifiers(ACCESSORY_SOURCE)
	if accessory != &"":
		var d := Items.get_def(accessory)
		for m in d.modifiers:
			Stats.add_modifier(ACCESSORY_SOURCE, m.stat, m.get("add", 0.0), m.get("mult", 1.0),
				Stats.PERMANENT, d.display_name)

# --- hotbar -----------------------------------------------------------------

## Put `id` in hotbar slot `i` (&"" empties it). Already in another slot:
## the two slots swap.
func set_hotbar(i: int, id: StringName) -> void:
	if id != &"":
		var d := Items.get_def(id)
		if not Items.is_consumable(id) or d.slot != ConsumableDef.Slot.HOTBAR or count(id) <= 0:
			return
		var was := hotbar.find(id)
		if was >= 0:
			hotbar[was] = hotbar[i]
	hotbar[i] = id
	_fix_hotbar_index()
	changed.emit()

## The selected hotbar item, or &"" if the hotbar is empty.
func selected_hotbar() -> StringName:
	return hotbar[hotbar_index]

## C: select the next filled hotbar slot (wraps; skips empty ones).
func cycle_hotbar() -> bool:
	for step in range(1, HOTBAR_SIZE + 1):
		var i := (hotbar_index + step) % HOTBAR_SIZE
		if hotbar[i] != &"":
			var moved := i != hotbar_index
			hotbar_index = i
			changed.emit()
			return moved
	return false

## Keep the selection on a filled slot if there is one.
func _fix_hotbar_index() -> void:
	if hotbar[hotbar_index] != &"":
		return
	for step in range(1, HOTBAR_SIZE):
		var i := (hotbar_index + step) % HOTBAR_SIZE
		if hotbar[i] != &"":
			hotbar_index = i
			return

# --- using ------------------------------------------------------------------

## True if `id` has a use left (a charge, or one in the bag).
func can_use(id: StringName) -> bool:
	if id == &"" or not Items.is_consumable(id):
		return false
	return charges_of(id) > 0 if _refills(id) else count(id) > 0

## Spend one use of `id`. False if none left.
func consume(id: StringName) -> bool:
	if not can_use(id):
		return false
	if _refills(id):
		charges[id] = charges_of(id) - 1
		changed.emit()
	else:
		remove(id, 1)
	item_used.emit(id)
	return true

## Rest / death / load: every refill-on-rest item back to full.
func refill_charges() -> void:
	for id in counts:
		if _refills(id):
			charges[id] = counts[id]
	changed.emit()

# --- save -------------------------------------------------------------------

func to_save() -> Dictionary:
	var c := {}
	for id in counts:
		c[String(id)] = counts[id]
	return {
		"counts": c,
		"weapon_slots": weapon_slots.map(func(s): return String(s)),
		"active_slot": active_slot,
		"armor": armor_slots.map(func(s): return String(s)),
		"accessory": String(accessory),
		"hotbar": hotbar.map(func(s): return String(s)),
		"hotbar_index": hotbar_index,
	}

## `data` is the save's "inventory" (null for an old save, which only had
## shard and draught counts: `legacy_shards`, `legacy_draughts`). Unknown
## item ids are dropped. Charges come back full (a load is a rest).
func load_save(data, legacy_shards: int = 0, legacy_draughts: int = 0) -> void:
	_set_defaults()
	if typeof(data) == TYPE_DICTIONARY:
		counts.clear()
		var c: Dictionary = data.get("counts", {})
		for k in c:
			var id := Items.current_id(StringName(k))
			if Items.has(id) and int(c[k]) > 0:
				counts[id] = counts.get(id, 0) + int(c[k])
		var ws: Array = data.get("weapon_slots", [])
		for i in mini(ws.size(), WEAPON_SLOTS):
			weapon_slots[i] = _owned_or_empty(ws[i])
		active_slot = clampi(int(data.get("active_slot", 0)), 0, WEAPON_SLOTS - 1)
		for v in data.get("armor", []):  # missing in saves from before armor
			var id := _owned_or_empty(v)
			if Items.is_armor(id):
				armor_slots[Items.get_def(id).slot] = id
		var acc := _owned_or_empty(data.get("accessory", ""))
		accessory = acc if Items.is_accessory(acc) else &""
		var hb: Array = data.get("hotbar", [])
		for i in mini(hb.size(), HOTBAR_SIZE):
			hotbar[i] = _owned_or_empty(hb[i])
		hotbar_index = clampi(int(data.get("hotbar_index", 0)), 0, HOTBAR_SIZE - 1)
		_fix_hotbar_index()
	else:
		if legacy_shards > 0:
			counts[SHARD_ITEM] = legacy_shards
		if legacy_draughts > 0:
			add(&"stamina_draught", legacy_draughts)
	_apply_accessory()  # the save's Stats may hold an old copy
	refill_charges()
	_emit_all()

func _owned_or_empty(v) -> StringName:
	var id := Items.current_id(StringName(str(v)))
	return id if count(id) > 0 else &""
