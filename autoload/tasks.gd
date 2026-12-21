extends Node
## Real-life task/habit tracking and consequence system (design doc §4).
## Stub: rank -> reward/penalty curves are TBD and tuned by playtesting.

signal task_completed(task: Dictionary)
signal task_failed(task: Dictionary)

enum Rank { TRIVIAL, EASY, MEDIUM, HARD, DEMON }
enum Kind { REGULAR, TODO, HABIT }

## Higher rank => higher reward but LOWER penalty (confirmed design rationale).
## Placeholder values.
const REWARD := {Rank.TRIVIAL: 5, Rank.EASY: 10, Rank.MEDIUM: 25, Rank.HARD: 60, Rank.DEMON: 150}
const PENALTY := {Rank.TRIVIAL: 10, Rank.EASY: 8, Rank.MEDIUM: 5, Rank.HARD: 3, Rank.DEMON: 1}

var tasks: Array[Dictionary] = []

func add_task(title: String, kind: Kind, rank: Rank, category: StringName = &"") -> Dictionary:
	var t := {"title": title, "kind": kind, "rank": rank, "category": category, "done": false}
	tasks.append(t)
	return t

func complete_task(t: Dictionary) -> void:
	t.done = true
	GameState.currency += REWARD[t.rank]
	task_completed.emit(t)

func fail_task(t: Dictionary) -> void:
	GameState.currency -= PENALTY[t.rank]
	task_failed.emit(t)
