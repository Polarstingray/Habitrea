extends Node
## Player level, attributes and everything derived from them (design doc §5):
## max HP, max stamina, melee damage, equip-load capacity, parry window.
##  - Attributes start at 1 and rise by leveling (`level_up`); the player's
##    level goes up by one per point.
##  - Derived stats are curves in DERIVED: tune the numbers there.
##  - Modifiers (`add_modifier`) raise or lower an attribute or a derived
##    stat, for good or for some in-game seconds. The clock stops while the
##    tree is paused or any node in the `menus` group has `is_open` set.
## Read values through the functions and refresh on `changed`.
## Saved by SaveSystem (to_save / load_save). Death keeps everything.

## Level, attributes or the set of modifiers changed (not emitted as timers tick).
signal changed
## A buff or penalty the player should notice just started (task done or failed,
## item used). Also queued in `pending_toasts` ({text, penalty}); the HUD shows
## them one at a time once no menu is open, so effects started in the task menu
## or from missed days at launch still get seen (playtest 4).
signal announced(text: String, is_penalty: bool)
var pending_toasts: Array[Dictionary] = []
const MAX_TOASTS := 6  ## a week away: only the latest few

const START := 1  ## starting player level and starting level of each attribute

## Display order and names.
const ATTRIBUTES := {
	&"vitality": "Vitality",
	&"strength": "Strength",
	&"endurance": "Endurance",
	&"stamina": "Stamina",
	&"discipline": "Discipline",
	&"intelligence": "Intelligence",  # no magic in 0.1.0: feeds no derived stat yet
}

## What each attribute is for, in the Fragment menu (playtest 4: Endurance
## seemed to do nothing, as it only shows once armor gets heavy).
const ATTRIBUTE_INFO := {
	&"vitality": "Max HP.",
	&"strength": "Melee damage. Weapons scale with it differently (see each weapon's Strength %).",
	&"endurance": "Equip load: how much armor and weapons you carry before your roll gets short and slow. Also speeds up stamina recovery.",
	&"stamina": "Max stamina: more attacks, rolls and blocks in a row.",
	&"discipline": "Parry window: perfect blocks are easier to time.",
	&"intelligence": "No effect yet: magic comes later.",
}

## TUNING TABLE. value = base + per_point for each attribute point above 1,
## up to soft_cap; points past it give per_point_after. Then modifiers, then
## the min/max clamp. `whole` rounds down. A row without an `attribute` is a
## flat base that only modifiers change. `text` is how the UI shows it.
const DERIVED := {
	&"max_hp": {"attribute": &"vitality", "base": 20.0, "per_point": 2.0, "soft_cap": 15, "per_point_after": 1.0,
		"min": 1.0, "max": INF, "whole": true, "text": "Max HP %d"},
	&"max_stamina": {"attribute": &"stamina", "base": 20.0, "per_point": 1.5, "soft_cap": 15, "per_point_after": 0.75,
		"min": 1.0, "max": INF, "whole": false, "text": "Max stamina %.1f"},
	# Fraction, multiplied by the weapon's str_scaling: see weapon_damage().
	&"strength_bonus": {"attribute": &"strength", "base": 0.0, "per_point": 0.08, "soft_cap": 15, "per_point_after": 0.04,
		"min": -0.5, "max": INF, "whole": false, "text": "Strength bonus %+.2f"},
	# Weight units. Inventory.load_tier() compares armor and weapons with this.
	# Playtest 4: at level 1 the Guard chestplate + leggings already overload you, so the
	# base is low and each point matters more (Guard + a sword is Heavy at Endurance 5, Normal at 10).
	&"equip_load": {"attribute": &"endurance", "base": 18.0, "per_point": 2.5, "soft_cap": 15, "per_point_after": 1.25,
		"min": 1.0, "max": INF, "whole": false, "text": "Equip load %.1f"},
	# Perfect-block window in physics ticks: +1 per 4 points, 9 at Discipline 17.
	&"parry_frames": {"attribute": &"discipline", "base": 5.0, "per_point": 0.25, "soft_cap": 17, "per_point_after": 0.0,
		"min": 3.0, "max": 9.0, "whole": true, "text": "Parry window %d frames"},
	# Multiplier on the player's stamina regen. Endurance raises it (playtest 4 design session:
	# Endurance also helps stamina recovery; x1.27 at 10, x1.42 at 15); draughts multiply it.
	&"stamina_regen": {"attribute": &"endurance", "base": 1.0, "per_point": 0.03, "soft_cap": 15, "per_point_after": 0.015,
		"min": 0.0, "max": INF, "whole": false, "text": "Stamina regen x%.2f"},
	# Plain multipliers, only changed by modifiers (draught, Shard of Light).
	&"stamina_delay": {"base": 1.0, "min": 0.0, "max": INF, "whole": false, "text": "Stamina regen delay x%.2f"},
	&"weapon_power": {"base": 1.0, "min": 0.0, "max": INF, "whole": false, "text": "Weapon damage x%.2f"},
}

## Level-up cost from level L to L+1 = COST_BASE * COST_GROWTH^(L-1).
const COST_BASE := 80.0
const COST_GROWTH := 1.15

const PERMANENT := -1.0  ## a modifier's `time_left` when it never runs out
const ITEM_SOURCE := "item:"  ## source of a used item's buff: this + the item id
const PENALTY_SOURCE := "task_fail:"  ## source of a failed task's penalty (tasks.gd): this + the category
## Task penalties alone never take max HP below this share of what the bought
## points give. Items may (Shard of Sacrifice); a penalty then takes nothing more.
const PENALTY_HP_FLOOR := 0.8

var level: int = START
var attributes: Dictionary = {}  ## StringName -> int, bought points only (no modifiers)
## {source: String, stat: StringName (attribute or derived stat), add: float,
##  mult: float, time_left: float (sec, or PERMANENT), label: String}
var modifiers: Array[Dictionary] = []

func _init() -> void:
	_set_defaults()

func _set_defaults() -> void:
	level = START
	for a in ATTRIBUTES:
		attributes[a] = START
	modifiers.clear()

func reset() -> void:
	_set_defaults()
	pending_toasts.clear()
	changed.emit()

# --- values --------------------------------------------------------------------
# `staged` = extra attribute points to preview ({attribute: points}).

## Attribute level with modifiers. Can drop below 1 under a penalty.
func attribute(attr: StringName, staged: Dictionary = {}, with_modifiers: bool = true, with_penalties: bool = true) -> float:
	var v := float(attributes[attr] + int(staged.get(attr, 0)))
	return _modified(attr, v, with_penalties) if with_modifiers else v

## A DERIVED stat's value. `with_modifiers` false = what the bought points alone give.
func derived(stat: StringName, staged: Dictionary = {}, with_modifiers: bool = true) -> float:
	var v := _derived(stat, staged, with_modifiers, true)
	if stat == &"max_hp" and with_modifiers and modifiers.any(is_penalty):
		var lowest := ceilf(_derived(stat, staged, false, false) * PENALTY_HP_FLOOR - 0.0001)
		v = maxf(v, minf(_derived(stat, staged, true, false), lowest))
	return v

func _derived(stat: StringName, staged: Dictionary, with_modifiers: bool, with_penalties: bool) -> float:
	var row: Dictionary = DERIVED[stat]
	var v: float = row.base
	if row.has("attribute"):
		var points := attribute(row.attribute, staged, with_modifiers, with_penalties) - START
		var full: float = minf(points, row.soft_cap - START)
		v += full * row.per_point + (points - full) * row.per_point_after
	if with_modifiers:
		v = _modified(stat, v, with_penalties)
	v = clampf(v, row.min, row.max)
	return floorf(v + 0.0001) if row.whole else v

func max_hp(staged: Dictionary = {}) -> float:
	return derived(&"max_hp", staged)

func max_stamina(staged: Dictionary = {}) -> float:
	return derived(&"max_stamina", staged)

func equip_load_capacity(staged: Dictionary = {}) -> float:
	return derived(&"equip_load", staged)

func parry_frames(staged: Dictionary = {}) -> int:
	return int(derived(&"parry_frames", staged))

## Damage of one hit with `weapon` (weapon_def.gd) after Strength scaling and weapon buffs.
func weapon_damage(weapon: Resource, heavy: bool, staged: Dictionary = {}) -> float:
	var base: float = weapon.heavy_damage if heavy else weapon.light_damage
	return base * (1.0 + weapon.str_scaling * derived(&"strength_bonus", staged)) * derived(&"weapon_power", staged)

## What an attribute does right now, for menus: "Max HP 24". An attribute
## with several stats lists them all: "Equip load 18.0, Stamina regen x1.00".
func effect_text(attr: StringName, staged: Dictionary = {}, with_modifiers: bool = true) -> String:
	var parts: PackedStringArray = []
	for stat in DERIVED:
		if DERIVED[stat].get("attribute", &"") == attr:
			parts.append(DERIVED[stat].text % derived(stat, staged, with_modifiers))
	return ", ".join(parts) if parts else "No effect yet"

func is_penalty(effect: Dictionary) -> bool:  # a modifier or a timed_effects() entry
	return effect.source.begins_with(PENALTY_SOURCE)

func _modified(stat: StringName, v: float, with_penalties: bool = true) -> float:
	var mult := 1.0
	for m in modifiers:
		if m.stat == stat and (with_penalties or not is_penalty(m)):
			v += m.add
			mult *= m.mult
	return v * mult

# --- leveling --------------------------------------------------------------------

func cost_at(from_level: int) -> int:
	return roundi(COST_BASE * pow(COST_GROWTH, from_level - 1))

## Total cost of the next `points` levels.
func level_up_cost(points: int = 1) -> int:
	var total := 0
	for i in points:
		total += cost_at(level + i)
	return total

## Add `staged` points ({attribute: points}), one level each. Doesn't spend
## currency: the caller checks and pays level_up_cost() first.
func level_up(staged: Dictionary) -> void:
	for a in staged:
		attributes[a] += int(staged[a])
		level += int(staged[a])
	changed.emit()

# --- modifiers ---------------------------------------------------------------------

## Change `stat` (an attribute or a DERIVED key) to (value + add) * mult for
## `duration` in-game seconds. The same source and stat again replaces the
## old entry; different sources stack. `label` is a name to show the player.
func add_modifier(source: String, stat: StringName, add: float = 0.0, mult: float = 1.0,
		duration: float = PERMANENT, label: String = "") -> void:
	if not ATTRIBUTES.has(stat) and not DERIVED.has(stat):
		push_error("Stats: no stat called %s" % stat)
		return
	var entry := {"source": source, "stat": stat, "add": add, "mult": mult, "time_left": duration, "label": label}
	for i in modifiers.size():
		if modifiers[i].source == source and modifiers[i].stat == stat:
			modifiers[i] = entry
			changed.emit()
			return
	modifiers.append(entry)
	changed.emit()

func remove_modifiers(source: String) -> void:
	var before := modifiers.size()
	modifiers = modifiers.filter(func(m): return m.source != source)
	if modifiers.size() != before:
		changed.emit()

func has_modifiers(source: String) -> bool:
	return modifiers.any(func(m): return m.source == source)

## Seconds until the last of `source`'s modifiers ends: 0 if it has none,
## PERMANENT if one never ends.
func time_left(source: String) -> float:
	var t := 0.0
	for m in modifiers:
		if m.source == source:
			if m.time_left == PERMANENT:
				return PERMANENT
			t = maxf(t, m.time_left)
	return t

## What's running on a timer, one entry per source, oldest first:
## {source: String, label: String, time_left: float}. The HUD lists these.
func timed_effects() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen := {}
	for m in modifiers:
		if m.time_left == PERMANENT or seen.has(m.source):
			continue
		seen[m.source] = true
		out.append({"source": m.source, "label": m.label if m.label != "" else m.source, "time_left": time_left(m.source)})
	return out

## "0:42", or "1:05:00" from an hour up.
func time_text(seconds: float) -> String:
	var s := ceili(seconds)
	if s >= 3600:
		return "%d:%02d:%02d" % [s / 3600, s / 60 % 60, s % 60]
	return "%d:%02d" % [s / 60, s % 60]

## Start the buff of a used item (consumable_def.gd). Using the same item
## again restarts its timer; different items run side by side.
func apply_item_buff(def: Resource) -> void:
	# The label says what it does (playtest 4: the Shard of Might's effect went unnoticed (then called the Shard of Discipline)).
	var label := _item_label(def)
	for m in def.modifiers:
		add_modifier(ITEM_SOURCE + def.id, m.stat, m.get("add", 0.0), m.get("mult", 1.0), def.duration, label)
	announce("%s for %s" % [label, time_text(def.duration)], false)

## "Shard of Might (Vitality +4, Endurance +4)".
func _item_label(def: Resource) -> String:
	var effects := ", ".join(def.modifier_lines(def.modifiers))
	return def.display_name + (" (%s)" % effects if effects != "" else "")

func announce(text: String, is_penalty: bool) -> void:
	pending_toasts.append({"text": text, "penalty": is_penalty})
	if pending_toasts.size() > MAX_TOASTS:
		pending_toasts.pop_front()
	announced.emit(text, is_penalty)

## Death and Fragment travel end item buffs. Other sources keep running.
func clear_item_buffs() -> void:
	var before := modifiers.size()
	modifiers = modifiers.filter(func(m): return not m.source.begins_with(ITEM_SOURCE))
	if modifiers.size() != before:
		changed.emit()

## Add `seconds` to `source`'s timed modifiers, up to `max_left` in total.
## A `label` replaces the shown name. False if it has none running
## (add_modifier starts one).
func extend_modifiers(source: String, seconds: float, max_left: float = INF, label: String = "") -> bool:
	var found := false
	for m in modifiers:
		if m.source == source and m.time_left != PERMANENT:
			m.time_left = minf(m.time_left + seconds, max_left)
			if label != "":
				m.label = label
			found = true
	if found:
		changed.emit()
	return found

func _physics_process(delta: float) -> void:  # doesn't run while the tree is paused
	if modifiers.is_empty() or _menu_open():
		return
	var expired := false
	for m in modifiers:
		if m.time_left != PERMANENT:
			m.time_left = maxf(m.time_left - delta, 0.0)
			expired = expired or m.time_left == 0.0
	if expired:
		modifiers = modifiers.filter(func(m): return m.time_left != 0.0)
		changed.emit()

func _menu_open() -> bool:
	return get_tree().get_nodes_in_group(&"menus").any(func(n): return n.is_open)

# --- saving ------------------------------------------------------------------------

func to_save() -> Dictionary:
	return {"level": level, "attributes": attributes.duplicate(), "modifiers": modifiers.duplicate(true)}

## `data` is the save's "stats" (null in old saves: level 1, nothing active).
func load_save(data) -> void:
	_set_defaults()
	if data is Dictionary:
		level = maxi(int(data.get("level", START)), START)
		var saved: Dictionary = data.get("attributes", {})
		for a in ATTRIBUTES:
			attributes[a] = maxi(int(saved.get(String(a), START)), START)
		for m in data.get("modifiers", []):
			var stat := StringName(m.get("stat", ""))
			if ATTRIBUTES.has(stat) or DERIVED.has(stat):  # skip stats that no longer exist
				var source := str(m.get("source", ""))
				var label := str(m.get("label", ""))
				if source.begins_with(ITEM_SOURCE):  # a renamed item's buff keeps running under its new name
					var id := StringName(source.trim_prefix(ITEM_SOURCE))
					var now := Items.current_id(id)
					if now != id and Items.has(now):
						source = ITEM_SOURCE + now
						label = _item_label(Items.get_def(now))
				modifiers.append({"source": source, "stat": stat,
					"add": float(m.get("add", 0.0)), "mult": float(m.get("mult", 1.0)),
					"time_left": float(m.get("time_left", PERMANENT)), "label": label})
	changed.emit()
