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
## Consequences: completing gives currency and, through Stats, a timed buff on
## the category's attribute. Failing takes currency and lowers that attribute
## for a while (every attribute if there's no category). The same category
## again adds time, never strength. Stats runs the timers, during play only.
## Streaks (regulars): `streak` counts due days completed in a row. It breaks
## (back to 0) when a due day is failed by hand or passes uncompleted. Days
## the task isn't due, and today while still open, don't break it.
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

## Fixed picklist, one per attribute (Stats.ATTRIBUTES). Every new task picks
## one (playtest 4: "None" quietly gave no buff). &"" only remains on tasks
## from old saves until they are edited: currency only, no buff, no penalty.
## Saves hold the ids: rename `name` freely. `points` = how much a completed
## task raises the attribute (Discipline needs 4 for a whole parry frame).
const CATEGORIES := {
	&"fitness": {"name": "Fitness", "attribute": &"vitality", "points": 2},
	&"strength_training": {"name": "Strength training", "attribute": &"strength", "points": 3},
	&"cardio": {"name": "Cardio", "attribute": &"endurance", "points": 4},
	&"chores": {"name": "Chores", "attribute": &"stamina", "points": 3},
	&"habits": {"name": "Habits", "attribute": &"discipline", "points": 4},
	&"study": {"name": "Study", "attribute": &"intelligence", "points": 4},
}

## TUNING: temporary effects, in in-game minutes.
const BUFF_MINUTES := {Rank.TRIVIAL: 5, Rank.EASY: 10, Rank.MEDIUM: 20, Rank.HARD: 40, Rank.DEMON: 60}
const PENALTY_MINUTES_PER_POINT := 2.0  ## times PENALTY: 20 / 16 / 10 / 6 / 2 minutes
const PENALTY_POINTS := 2               ## off the category's attribute
const EFFECT_CAP_MINUTES := 180.0       ## most time one buff or penalty can stack up to
## A streak adds this much to currency and buff time per day after the first, up to the max.
const STREAK_STEP := 0.05
const STREAK_MAX := 0.30
const BUFF_SOURCE := "task:"  ## Stats source of a buff: this + the category
const LABEL_TITLE_LENGTH := 24  ## longer task names are cut in the HUD and Stats tab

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
	# SaveSystem loads the save (tasks included) in its own _ready; check for
	# missed days once every autoload exists, so penalties hit the saved currency.
	_startup.call_deferred()
	var timer := Timer.new()
	timer.wait_time = 60.0  # also catches the midnight rollover
	timer.process_mode = Node.PROCESS_MODE_ALWAYS  # the task menu pauses the tree
	timer.timeout.connect(check_missed)
	add_child(timer)
	timer.start()

func _startup() -> void:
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
	var t := {"title": title, "kind": kind, "rank": rank, "category": to_category(category), "done": false, "streak": 0,
		"created": today(), "last_completed": "", "last_failed": "",
		"completed_dates": [], "missed_dates": []}
	if kind == Kind.REGULAR:
		t.schedule = schedule if not schedule.is_empty() else daily_schedule(1, today())
	tasks.append(t)
	_commit()
	return t

## Edit title / kind / rank / category / schedule in place (task menu Edit).
## A new schedule keeps the streak; a new kind ends it.
func update_task(t: Dictionary, title: String, kind: Kind, rank: Rank,
		category: StringName, schedule: Dictionary) -> void:
	if kind != t.kind:
		t.streak = 0
	t.title = title
	t.kind = kind
	t.rank = rank
	t.category = to_category(category)
	t.erase("old_category")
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
	check_missed()  # just past midnight: yesterday's miss breaks the streak first
	if not is_actionable(t):
		return
	if t.kind == Kind.REGULAR:
		_record(t, "completed_dates", today())
		t.last_completed = today()
		t.streak += 1
	else:
		t.done = t.kind == Kind.TODO
	GameState.currency += reward(t, t.streak)
	_apply_buff(t)
	task_completed.emit(t)
	_commit()

func fail_task(t: Dictionary) -> void:
	check_missed()
	if not is_actionable(t):
		return
	if t.kind == Kind.REGULAR:
		_record(t, "missed_dates", today())
		t.last_failed = today()
		t.streak = 0
	GameState.currency -= PENALTY[t.rank]
	_apply_penalty(t)
	task_failed.emit(t)
	_commit()

# --- Rewards and temporary effects ----------------------------------------------

## The category id for `text`: an id or a category's name, case ignored. &"" if neither.
static func to_category(text: String) -> StringName:
	var key := text.strip_edges().to_lower()
	for id in CATEGORIES:
		if key == String(id) or key == CATEGORIES[id].name.to_lower():
			return id
	return &""

func streak_bonus(streak: int) -> float:
	return clampf((streak - 1) * STREAK_STEP, 0.0, STREAK_MAX)

## The streak `t` will have if it's completed now (0 for todos and habits).
func next_streak(t: Dictionary) -> int:
	return t.streak + 1 if t.kind == Kind.REGULAR else 0

## Currency for completing `t` as day number `streak` of its streak.
func reward(t: Dictionary, streak: int) -> int:
	return roundi(REWARD[t.rank] * (1.0 + streak_bonus(streak)))

func buff_seconds(t: Dictionary, streak: int) -> float:
	return BUFF_MINUTES[t.rank] * 60.0 * (1.0 + streak_bonus(streak))

func penalty_seconds(t: Dictionary) -> float:
	return PENALTY[t.rank] * PENALTY_MINUTES_PER_POINT * 60.0

## "Vitality +2", or "" without a category.
func buff_text(t: Dictionary) -> String:
	if t.category == &"":
		return ""
	var c: Dictionary = CATEGORIES[t.category]
	return "%s +%d" % [Stats.ATTRIBUTES[c.attribute], c.points]

## "Vitality -2", or "" without a category.
func penalty_text(t: Dictionary) -> String:
	if t.category == &"":
		return ""
	return "%s -%d" % [Stats.ATTRIBUTES[CATEGORIES[t.category].attribute], PENALTY_POINTS]

func _apply_buff(t: Dictionary) -> void:
	if t.category == &"":
		return  # currency only
	var c: Dictionary = CATEGORIES[t.category]
	var seconds := buff_seconds(t, t.streak)
	_apply_effect(BUFF_SOURCE + t.category, [c.attribute], c.points, seconds, _effect_label(t, buff_text(t)))
	Stats.announce("%s: %s for %s" % [t.title, buff_text(t), Stats.time_text(seconds)], false)

func _apply_penalty(t: Dictionary) -> void:
	if t.category == &"":
		return  # old uncategorized task: currency only
	var seconds := penalty_seconds(t)
	_apply_effect(Stats.PENALTY_SOURCE + t.category, [CATEGORIES[t.category].attribute], -PENALTY_POINTS, seconds,
		_effect_label(t, penalty_text(t)))
	Stats.announce("%s failed: %s for %s" % [t.title, penalty_text(t), Stats.time_text(seconds)], true)


## Names the latest task: "Morning run (Vitality +2)".
func _effect_label(t: Dictionary, effect: String) -> String:
	var title: String = t.title
	if title.length() > LABEL_TITLE_LENGTH:
		title = title.left(LABEL_TITLE_LENGTH - 3).strip_edges() + "..."
	return "%s (%s)" % [title, effect]

func _apply_effect(source: String, attributes: Array, points: int, seconds: float, label: String) -> void:
	var cap := EFFECT_CAP_MINUTES * 60.0
	if Stats.extend_modifiers(source, seconds, cap, label):
		return
	for a in attributes:
		Stats.add_modifier(source, a, points, 1.0, minf(seconds, cap), label)

## Dev mode: one medium task's worth of buff (or penalty) in every category.
## Touches no task and no currency.
func dev_apply_effects(buffs: bool) -> void:
	for id in CATEGORIES.keys():
		var t := {"title": "Dev task", "rank": Rank.MEDIUM, "category": id, "streak": 0}
		if buffs:
			_apply_buff(t)
		else:
			_apply_penalty(t)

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
				t.streak = 0
				GameState.currency -= PENALTY[t.rank]
				_apply_penalty(t)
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
## Categories used to be free text: one that isn't in the picklist becomes
## none, with the old text kept in `old_category` until the task is edited.
func load_from(data: Array, check_date: String = "", saved_filter = null) -> void:
	tasks.clear()
	for d in data:
		if typeof(d) != TYPE_DICTIONARY:
			continue
		var t := {
			"title": str(d.get("title", "")),
			"kind": clampi(int(d.get("kind", Kind.TODO)), 0, Kind.size() - 1),
			"rank": clampi(int(d.get("rank", Rank.EASY)), 0, Rank.size() - 1),
			"category": to_category(str(d.get("category", ""))),
			"done": bool(d.get("done", false)),
			"created": str(d.get("created", "")),
			"last_completed": str(d.get("last_completed", "")),
			"last_failed": str(d.get("last_failed", "")),
			"completed_dates": _strings(d.get("completed_dates", [])),
			"missed_dates": _strings(d.get("missed_dates", [])),
		}
		var old := str(d.get("old_category", "")) if t.category == &"" else ""
		if t.category == &"" and old == "":
			old = str(d.get("category", "")).strip_edges()
		if old != "":
			t.old_category = old
		t.streak = 0
		if t.kind == Kind.REGULAR:
			t.schedule = _load_schedule(d.get("schedule", null))
			t.streak = maxi(int(d.get("streak", _streak_from_history(t))), 0)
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

## For saves from before streaks: completions since the last miss.
func _streak_from_history(t: Dictionary) -> int:
	var last_miss: String = "" if t.missed_dates.is_empty() else t.missed_dates.max()
	return t.completed_dates.filter(func(d): return d > last_miss).size()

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
