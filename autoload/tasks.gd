extends Node
## Real-life task/habit tracking and consequence system (design doc §4).
## Rank -> reward/penalty curves are placeholders, tuned by playtesting.
##
## Kinds:
##  - REGULAR: recurring on a `schedule` (playtest 1, L12):
##      {type: "daily", every_n: int, start: "YYYY-MM-DD"}  every n days from start
##      {type: "weekly", weekdays: [0..6]}                  0 = Monday .. 6 = Sunday
##      {type: "monthly", days: [1..31]}                    a day past the month's end
##                                                          means its last day
##    Completable once on each day it's due. Not completed by the end of a due
##    day (local time) = failed automatically (`check_missed`, on launch and
##    once a minute).
##  - TODO: one-time. Never auto-fails.
##  - HABIT: manual +/- any time. Never auto-fails.
## Dates are "YYYY-MM-DD" strings from the system clock (`today()`), turned
## into whole day numbers (UTC midnight) for arithmetic, so DST can't skew it.

signal task_completed(task: Dictionary)
signal task_failed(task: Dictionary)
signal changed  ## any add/remove/complete/fail; the task menu redraws on it
signal missed_summary(count: int, penalty: int)  ## auto-fails from check_missed

enum Rank { TRIVIAL, EASY, MEDIUM, HARD, DEMON }
enum Kind { REGULAR, TODO, HABIT }

const RANK_NAMES := ["Trivial", "Easy", "Medium", "Hard", "Demon"]
const KIND_NAMES := ["Regular", "Todo", "Habit"]
const WEEKDAY_NAMES := ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
const MAX_HISTORY := 120  ## completed/missed dates kept per task (calendar view)

## Higher rank => higher reward but LOWER penalty (confirmed design rationale).
## Placeholder values.
const REWARD := {Rank.TRIVIAL: 5, Rank.EASY: 10, Rank.MEDIUM: 25, Rank.HARD: 60, Rank.DEMON: 150}
const PENALTY := {Rank.TRIVIAL: 10, Rank.EASY: 8, Rank.MEDIUM: 5, Rank.HARD: 3, Rank.DEMON: 1}

## Task menu filter (F4), saved. kind/rank: -1 = any. status: one of
## "default" (due today + missed + undone todos + habits), "due", "overdue",
## "done", "all". text: title search, case ignored.
const STATUS_FILTERS := ["default", "due", "overdue", "done", "all"]
const STATUS_NAMES := ["Due + todos", "Due today", "Missed", "Done", "All"]

var tasks: Array[Dictionary] = []
var last_check_date: String = ""   ## last day check_missed ran; "" = never
var filter: Dictionary = default_filter()
## Today's date. Tests swap this to fake the clock.
var today_fn: Callable = func() -> String: return Time.get_date_string_from_system()

func _ready() -> void:
	# Real-life tasks must survive restarts even though the rest of the save
	# isn't loaded at startup yet. Deferred so every autoload exists first.
	_startup.call_deferred()
	var timer := Timer.new()
	timer.wait_time = 60.0  # also catches the midnight rollover
	timer.process_mode = Node.PROCESS_MODE_ALWAYS  # the task menu pauses the tree
	timer.timeout.connect(check_missed)
	add_child(timer)
	timer.start()

func _startup() -> void:
	SaveSystem.load_tasks()
	check_missed()

static func default_filter() -> Dictionary:
	return {"kind": -1, "status": "default", "rank": -1, "text": ""}

func today() -> String:
	return today_fn.call()

# --- Dates -----------------------------------------------------------------

static func day_number(date: String) -> int:
	var p := date.split("-")
	if p.size() != 3:
		return 0
	var unix := Time.get_unix_time_from_datetime_dict({
		"year": int(p[0]), "month": int(p[1]), "day": int(p[2]),
		"hour": 0, "minute": 0, "second": 0})
	return int(floor(unix / 86400.0))

static func date_from_number(n: int) -> String:
	return Time.get_date_string_from_unix_time(n * 86400)

static func add_days(date: String, n: int) -> String:
	return date_from_number(day_number(date) + n)

## 0 = Monday .. 6 = Sunday.
static func weekday(date: String) -> int:
	var d := Time.get_datetime_dict_from_unix_time(day_number(date) * 86400)
	return (int(d.weekday) + 6) % 7

static func days_in_month(year: int, month: int) -> int:
	if month == 2:
		var leap := (year % 4 == 0 and year % 100 != 0) or year % 400 == 0
		return 29 if leap else 28
	return 30 if month in [4, 6, 9, 11] else 31

static func daily_schedule(every_n: int, start: String) -> Dictionary:
	return {"type": "daily", "every_n": maxi(every_n, 1), "start": start}

# --- Schedules -------------------------------------------------------------

## True if REGULAR task `t` is due on `date`.
func is_due(t: Dictionary, date: String) -> bool:
	if t.kind != Kind.REGULAR:
		return false
	if t.get("created", "") != "" and date < t.created:
		return false
	var s: Dictionary = t.get("schedule", {})
	match s.get("type", "daily"):
		"daily":
			var diff := day_number(date) - day_number(s.get("start", date))
			return diff >= 0 and diff % maxi(int(s.get("every_n", 1)), 1) == 0
		"weekly":
			return s.get("weekdays", []).has(weekday(date))
		"monthly":
			var p := date.split("-")
			var last := days_in_month(int(p[0]), int(p[1]))
			for d in s.get("days", []):
				if mini(int(d), last) == int(p[2]):
					return true
			return false
	return false

func completed_on(t: Dictionary, date: String) -> bool:
	return t.get("completed_dates", []).has(date)

func missed_on(t: Dictionary, date: String) -> bool:
	return t.get("missed_dates", []).has(date)

## Short text for the schedule, e.g. "Every 3 days", "Mon Wed Fri", "Days 1, 15".
func schedule_text(t: Dictionary) -> String:
	var s: Dictionary = t.get("schedule", {})
	match s.get("type", "daily"):
		"daily":
			var n := int(s.get("every_n", 1))
			return "Daily" if n == 1 else "Every %d days" % n
		"weekly":
			var names := PackedStringArray()
			var days: Array = s.get("weekdays", []).duplicate()
			days.sort()
			for d in days:
				names.append(WEEKDAY_NAMES[int(d)])
			return " ".join(names) if not names.is_empty() else "No days"
		"monthly":
			var days: Array = s.get("days", []).duplicate()
			days.sort()
			return "Days " + ", ".join(days.map(func(d): return str(int(d)))) if not days.is_empty() else "No days"
	return ""

# --- Task actions -----------------------------------------------------------

func add_task(title: String, kind: Kind, rank: Rank, category: StringName = &"",
		schedule: Dictionary = {}) -> Dictionary:
	var t := {"title": title, "kind": kind, "rank": rank, "category": category, "done": false,
		"created": today(), "last_completed": "", "last_failed": "",
		"completed_dates": [], "missed_dates": []}
	if kind == Kind.REGULAR:
		t.schedule = schedule if not schedule.is_empty() else daily_schedule(1, today())
	tasks.append(t)
	_commit()
	return t

## Edit title / kind / rank / category / schedule in place (task menu Edit).
func update_task(t: Dictionary, title: String, kind: Kind, rank: Rank,
		category: StringName, schedule: Dictionary) -> void:
	t.title = title
	t.kind = kind
	t.rank = rank
	t.category = category
	if kind == Kind.REGULAR:
		t.schedule = schedule if not schedule.is_empty() else t.get("schedule", daily_schedule(1, today()))
	else:
		t.erase("schedule")
	_commit()

func remove_task(t: Dictionary) -> void:
	tasks.erase(t)
	_commit()

## Todos are one-time: once done they can't be completed or failed again.
## Regulars can be completed or failed once on each day they're due.
## Habits are always actionable.
func is_actionable(t: Dictionary) -> bool:
	match t.kind:
		Kind.TODO:
			return not t.done
		Kind.REGULAR:
			var d := today()
			return is_due(t, d) and not completed_on(t, d) and not missed_on(t, d)
	return true

## Regular: completed today. Todo: done. Habit: never "done".
func is_done(t: Dictionary) -> bool:
	match t.kind:
		Kind.TODO:
			return t.done
		Kind.REGULAR:
			return completed_on(t, today())
	return false

func complete_task(t: Dictionary) -> void:
	if not is_actionable(t):
		return
	if t.kind == Kind.REGULAR:
		_record(t, "completed_dates", today())
		t.last_completed = today()
	else:
		t.done = t.kind == Kind.TODO
	GameState.currency += REWARD[t.rank]
	task_completed.emit(t)
	_commit()

func fail_task(t: Dictionary) -> void:
	if not is_actionable(t):
		return
	if t.kind == Kind.REGULAR:
		_record(t, "missed_dates", today())
		t.last_failed = today()
	GameState.currency -= PENALTY[t.rank]
	task_failed.emit(t)
	_commit()

func _record(t: Dictionary, key: String, date: String) -> void:
	var list: Array = t.get(key, [])
	if not list.has(date):
		list.append(date)
		list.sort()
		while list.size() > MAX_HISTORY:
			list.pop_front()
	t[key] = list

# --- Auto-fail ----------------------------------------------------------------

## Fail every REGULAR task once for each due day from `last_check_date` up to
## yesterday that it wasn't completed (or already failed) on. Same day or a
## clock that went backwards: nothing happens. First run ever: just starts
## counting from today.
func check_missed() -> int:
	var now := today()
	if last_check_date == "":
		last_check_date = now
		_commit()
		return 0
	if now <= last_check_date:
		return 0
	var count := 0
	var penalty := 0
	for n in range(day_number(last_check_date), day_number(now)):
		var date := date_from_number(n)
		for t in tasks:
			if is_due(t, date) and not completed_on(t, date) and not missed_on(t, date):
				_record(t, "missed_dates", date)
				t.last_failed = date
				GameState.currency -= PENALTY[t.rank]
				penalty += PENALTY[t.rank]
				count += 1
				task_failed.emit(t)
	last_check_date = now
	_commit()
	if count > 0:
		missed_summary.emit(count, penalty)
	return count

# --- Filters ------------------------------------------------------------------

## Last due day before today was missed (and not made up today).
func is_overdue(t: Dictionary) -> bool:
	if t.kind != Kind.REGULAR:
		return false
	var now := today()
	for back in range(1, 32):
		var d := add_days(now, -back)
		if is_due(t, d):
			return missed_on(t, d)
	return false

func matches_filter(t: Dictionary, f: Dictionary = filter) -> bool:
	if int(f.get("kind", -1)) >= 0 and t.kind != int(f.kind):
		return false
	if int(f.get("rank", -1)) >= 0 and t.rank != int(f.rank):
		return false
	var text := String(f.get("text", "")).strip_edges()
	if text != "" and not String(t.title).containsn(text):
		return false
	match f.get("status", "default"):
		"due":
			return is_actionable(t) and t.kind != Kind.TODO
		"overdue":
			return is_overdue(t)
		"done":
			return is_done(t)
		"all":
			return true
	# default: due today, missed, undone todos, habits
	return is_actionable(t) or is_overdue(t)

func filtered() -> Array[Dictionary]:
	return tasks.filter(func(t): return matches_filter(t))

func set_filter(f: Dictionary) -> void:
	filter = f
	_commit()

# --- Save data ------------------------------------------------------------------

## Replace the task list with saved data. JSON turns ints into floats and
## StringNames into Strings; REWARD/PENALTY lookups need int keys, so normalize.
## Old saves (no schedule) migrate to "daily, every 1 day, from today".
func load_from(data: Array, check_date: String = "", saved_filter = null) -> void:
	tasks.clear()
	for d in data:
		if typeof(d) != TYPE_DICTIONARY:
			continue
		var t := {
			"title": str(d.get("title", "")),
			"kind": clampi(int(d.get("kind", Kind.TODO)), 0, Kind.size() - 1),
			"rank": clampi(int(d.get("rank", Rank.EASY)), 0, Rank.size() - 1),
			"category": StringName(str(d.get("category", ""))),
			"done": bool(d.get("done", false)),
			"created": str(d.get("created", "")),
			"last_completed": str(d.get("last_completed", "")),
			"last_failed": str(d.get("last_failed", "")),
			"completed_dates": _strings(d.get("completed_dates", [])),
			"missed_dates": _strings(d.get("missed_dates", [])),
		}
		if t.kind == Kind.REGULAR:
			t.schedule = _load_schedule(d.get("schedule", null))
		tasks.append(t)
	last_check_date = check_date
	filter = default_filter()
	if typeof(saved_filter) == TYPE_DICTIONARY:
		filter.kind = int(saved_filter.get("kind", -1))
		filter.rank = int(saved_filter.get("rank", -1))
		filter.text = str(saved_filter.get("text", ""))
		var st := str(saved_filter.get("status", "default"))
		filter.status = st if st in STATUS_FILTERS else "default"
	changed.emit()

func _load_schedule(s) -> Dictionary:
	if typeof(s) != TYPE_DICTIONARY:
		return daily_schedule(1, today())
	match str(s.get("type", "daily")):
		"weekly":
			return {"type": "weekly", "weekdays": _ints(s.get("weekdays", []), 0, 6)}
		"monthly":
			return {"type": "monthly", "days": _ints(s.get("days", []), 1, 31)}
	return daily_schedule(int(s.get("every_n", 1)), str(s.get("start", today())))

static func _strings(a) -> Array:
	return a.map(func(x): return str(x)) if typeof(a) == TYPE_ARRAY else []

static func _ints(a, lo: int, hi: int) -> Array:
	var out := []
	if typeof(a) == TYPE_ARRAY:
		for x in a:
			var v := clampi(int(x), lo, hi)
			if not out.has(v):
				out.append(v)
	out.sort()
	return out

func _commit() -> void:
	changed.emit()
	SaveSystem.save_game()
