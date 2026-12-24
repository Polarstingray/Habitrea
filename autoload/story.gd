extends Node
## NPCs and their dialogue state (playtest 4 design session). Content lives
## in data/dialogue.gd.
##  - spots: where each NPC stands. Moves apply only on rest / fast travel
##    (`on_rest`), never while the player could be watching. Saved.
##  - heard: dialogue entries played to the end, by entry id. Saved; a heard
##    entry gives only its reminder line.
## NPC nodes (scripts/areas/npc.gd) show at their spot and ask `entry_for`.

signal moved  ## spots changed (on rest): NPC nodes in the room refresh

const DATA := preload("res://data/dialogue.gd")

var spots: Dictionary = {}  ## npc id -> spot (StringName)
var heard: Dictionary = {}  ## entry id (String) -> true
var flags: Dictionary = {}  ## places reached etc. (StringName -> true), set by story_flag_zone.gd. Saved.

func _init() -> void:
	reset()

func reset() -> void:
	spots.clear()
	heard.clear()
	flags.clear()
	for id in DATA.NPCS:
		spots[id] = DATA.NPCS[id].start

func spot_of(npc: StringName) -> StringName:
	return spots.get(npc, &"")

func npc_name(npc: StringName) -> String:
	return DATA.NPCS[npc].name if DATA.NPCS.has(npc) else String(npc)

## Rest or fast travel: apply every NPC's latest move whose conditions hold.
func on_rest() -> void:
	var changed := false
	for id in DATA.NPCS:
		for m in DATA.NPCS[id].moves:
			if holds(m.when, id) and spots[id] != m.to:
				spots[id] = m.to
				changed = true
	if changed:
		moved.emit()

## The dialogue entry the NPC would use now, or {} if none.
func entry_for(npc: StringName) -> Dictionary:
	for e in DATA.LINES.get(npc, []):
		if holds(e.when, npc):
			return e
	return {}

## What talking to `npc` shows now: all pages the first time, else the reminder.
func pages_for(npc: StringName) -> PackedStringArray:
	var e := entry_for(npc)
	if e.is_empty():
		return PackedStringArray()
	if heard.has(e.id):
		return PackedStringArray([e.reminder])
	return PackedStringArray(e.pages)

func mark_heard(entry_id: String) -> void:
	if entry_id != "" and not heard.has(entry_id):
		heard[entry_id] = true
		SaveSystem.save_game()

func set_flag(id: StringName) -> void:
	if id != &"" and not flags.has(id):
		flags[id] = true
		SaveSystem.save_game()

func note_text(id: StringName) -> String:
	return DATA.NOTES.get(id, "")

func holds(when: Dictionary, npc: StringName = &"") -> bool:
	for k in when:
		var v = when[k]
		var ok := true
		match k:
			"spot": ok = spot_of(npc) == v
			"flag": ok = flags.has(v)
			"fragment": ok = GameState.discovered_fragments.has(v)
			"item": ok = Inventory.count(v) > 0
			"no_item": ok = Inventory.count(v) == 0
			"door": ok = GameState.opened_doors.has(v)
			"no_door": ok = not GameState.opened_doors.has(v)
			"boss": ok = GameState.defeated_bosses.has(v)
			_:
				push_error("dialogue: unknown condition %s" % k)
				ok = false
		if not ok:
			return false
	return true

func to_save() -> Dictionary:
	var s := {}
	for id in spots:
		s[String(id)] = String(spots[id])
	return {"spots": s, "heard": heard.keys(), "flags": flags.keys().map(func(k): return String(k))}

## Old saves have no story data: everyone at their start spot, nothing heard.
func load_save(data) -> void:
	reset()
	if typeof(data) != TYPE_DICTIONARY:
		return
	var s = data.get("spots", {})
	if typeof(s) == TYPE_DICTIONARY:
		for k in s:
			var id := StringName(k)
			if DATA.NPCS.has(id) and StringName(s[k]) in _spots_of(id):
				spots[id] = StringName(s[k])  # a spot that no longer exists: back to the start
	for k in data.get("heard", []):
		heard[str(k)] = true
	for k in data.get("flags", []):
		flags[StringName(k)] = true

## Every spot an NPC can stand at: the start and each move's target.
func _spots_of(npc: StringName) -> Array:
	var out := [DATA.NPCS[npc].start]
	for m in DATA.NPCS[npc].moves:
		out.append(m.to)
	return out
