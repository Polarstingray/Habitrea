extends Node
## Real-life task/habit tracking and consequence system (design doc §4).
## Stub: rank -> reward/penalty curves are TBD and tuned by playtesting.

signal task_completed(task: Dictionary)
signal task_failed(task: Dictionary)
signal changed  ## any add/remove/complete/fail; the task menu redraws on it

enum Rank { TRIVIAL, EASY, MEDIUM, HARD, DEMON }
enum Kind { REGULAR, TODO, HABIT }

const RANK_NAMES := ["Trivial", "Easy", "Medium", "Hard", "Demon"]
const KIND_NAMES := ["Regular", "Todo", "Habit"]

## Higher rank => higher reward but LOWER penalty (confirmed design rationale).
## Placeholder values.
const REWARD := {Rank.TRIVIAL: 5, Rank.EASY: 10, Rank.MEDIUM: 25, Rank.HARD: 60, Rank.DEMON: 150}
const PENALTY := {Rank.TRIVIAL: 10, Rank.EASY: 8, Rank.MEDIUM: 5, Rank.HARD: 3, Rank.DEMON: 1}

var tasks: Array[Dictionary] = []

func _ready() -> void:
	# Real-life tasks must survive restarts even though the rest of the save
	# isn't loaded at startup yet.
	# Deferred so every autoload exists first.
	SaveSystem.load_tasks.call_deferred()

func add_task(title: String, kind: Kind, rank: Rank, category: StringName = &"") -> Dictionary:
	var t := {"title": title, "kind": kind, "rank": rank, "category": category, "done": false}
	tasks.append(t)
	_commit()
	return t

func remove_task(t: Dictionary) -> void:
	tasks.erase(t)
	_commit()

## Todos are one-time: once done they can't be completed or failed again.
## Regulars and habits recur, so they stay actionable (no schedule yet).
func is_actionable(t: Dictionary) -> bool:
	return not (t.kind == Kind.TODO and t.done)

func complete_task(t: Dictionary) -> void:
	if not is_actionable(t):
		return
	t.done = true
	GameState.currency += REWARD[t.rank]
	task_completed.emit(t)
	_commit()

func fail_task(t: Dictionary) -> void:
	if not is_actionable(t):
		return
	GameState.currency -= PENALTY[t.rank]
	task_failed.emit(t)
	_commit()

## Replace the task list with saved data. JSON turns ints into floats and
## StringNames into Strings; REWARD/PENALTY lookups need int keys, so normalize.
func load_from(data: Array) -> void:
	tasks.clear()
	for d in data:
		if typeof(d) != TYPE_DICTIONARY:
			continue
		tasks.append({
			"title": str(d.get("title", "")),
			"kind": clampi(int(d.get("kind", Kind.TODO)), 0, Kind.size() - 1),
			"rank": clampi(int(d.get("rank", Rank.EASY)), 0, Rank.size() - 1),
			"category": StringName(str(d.get("category", ""))),
			"done": bool(d.get("done", false)),
		})
	changed.emit()

func _commit() -> void:
	changed.emit()
	SaveSystem.save_game()
