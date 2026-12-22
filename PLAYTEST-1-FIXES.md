# Playtest 1 fixes (2026-12-21)

Work list from the first hands-on playtest of Habitrea 0.1.0 (build `094704f`).
Source: the "Habitrea 0.1.0 playtest plan" doc, filled in by the developer.
**Do every task below, in order.** Each has the developer's words, what to
change, where, and how to know it's done. Tick the boxes as you go.

## Before you start

- Read `README.md` and `Habitrea-Design-Final-Draft.md` for the
  design. `STATUS.md` (gitignored, local) tracks progress: update it at the end.
- Godot 4.7, GDScript, Compatibility renderer. Run headless tests with:
  `flatpak run --filesystem=<scratch dir> org.godotengine.Godot --headless --path . --script <test.gd>`
  (the `--filesystem` flag goes **before** the app id). Run `--import` after
  adding new files.
- Headless test quirks: reach autoloads via `root.get_node("GameState")`, not the
  bare name; after `change_scene_to_file`, await `process_frame` until
  `current_scene != null`; don't add new `class_name`s, extend scripts by path.
- During hitstop, physics ticks run with `delta == 0`: any new timer/physics
  code must skip those ticks.
- Room layouts: edit the `.tscn` scenes, then run `tools/export_ascii_maps.gd`
  to regenerate `levels/*.txt`. Never edit the `.txt` maps by hand.
- Physics layers: 1 world, 2 player, 4 enemy, 8 hitbox, 16 hurtbox.
- **Q is a test-only 100-damage swing** (`debug_smite`, marked `TESTING ONLY` in
  `scripts/player/player.gd`). Keep it; it's handy for testing the boss.
- All numbers below are starting points. Change them in the scene or the
  script's export default, whichever currently owns the value (scene overrides win).
- Commit after each section (A, B, C...) with a short message. Write one headless
  test per behaviour change, kept in the scratchpad and not committed, and run
  it. Report what you ran.

---

## A. Player tuning (small, do first)

Values live in `scripts/player/player.gd` exports and `autoload/feel.gd` `PRESETS`.

- [ ] **A1 Roll shorter and cheaper** (M2, M6 rated 3/5): *"Roll feels a little
  too long. The roll should be less far and take a little less stamina."*
  `roll_distance` 160 → **128**, `roll_cost` 5 → **4**. Keep `iframes` 11 and
  check that `roll_frames` 36 still feels right at the shorter distance.
- [ ] **A2 Faster stamina regen start** (M4, M7 4/5): *"3 seconds feels a little
  long, maybe 2–2.5."* `regen_delay` 3.0 → **2.25**.
- [ ] **A3 Heavy attack less dominant** (C2): *"Maybe a little too strong, reduce
  damage, increase stamina use or time to attack."* `heavy_damage` 7 → **6**,
  `heavy_startup` 20 → **24** ticks. Leave the cost at 5, since stamina already
  feels tight (M7).
- [ ] **A4 Smaller parry window** (C5): *"Parry might be a bit too easy, maybe make
  the window a little smaller."* `parry_frames` 8 → **6**.
- [ ] **A5 Slightly less hitstop** (C14: hits, blocks and parries 5/5, hitstop
  4/5 *"a tiny bit too much"*). Scale every hitstop duration in `Feel.PRESETS`
  by about **0.8**. Don't touch the shake values.

Done when: the values have changed and the existing combat behaviour still works
(roll i-frames, parry, buffer).

## B. Enemy tuning

- [ ] **B1 Mutated Goblin slower** (E4, rated 3/5): *"Flurry is a bit too strong,
  very fast… slowing down the goblins and speeding up the orcs would be good."*
  In `scenes/enemies/mutated_goblin.tscn` (it uses `drunk_goblin.gd` with
  `swings = 3`): `chase_speed` 85 → **70**, `windup_time` 0.3 → **0.4**, and spread
  the 3 swings out by raising `lunge_time` (currently the default 0.25, so the
  3 hits land within 0.25 s) to about **0.5**. The player should be able to see
  the separate hits.
- [ ] **B2 Mutated Orc stronger and less cheesable** (E table 3/5 *"a little
  weak"*; K15: *"orcs are easy to cheese, including the king, if you keep baiting
  their steam charge or slam attacks and dodging them"*). In
  `scripts/ai/mutated_orc.gd`:
  - `chase_speed` 45 → **60**, `heavy_windup` 1.0 → **0.8**, `combo_windup` 0.8 → **0.65**.
  - Shorter punish windows: `heavy_recover` 1.0 → **0.75**, `stampede_recover`
    1.2 → **0.9**, `combo_recover` 1.0 → **0.8**.
  - Break the bait loop. Mix-ups are better than stat bumps here:
    (a) after a stampede, if the player is within `heavy_range`, go straight
    into a fast slam (short wind-up, about 0.45 s) instead of RECOVER, at most
    once per stampede;
    (b) don't let the same move repeat more than twice in a row when another
    move is valid for that range.
  - The Fallen Orc King extends this script, so check that his phase 2 and 3
    still behave (he has his own scene overrides: chase 55 etc.). Bump his
    chase speed in proportion.
- [ ] **B3 Friendly fire is intended** (E8): *"Enemies should harm each other
  unless specified otherwise."* Today it happens by accident through the
  collision layers. Make it a deliberate rule: add an exported
  `hurts_enemies: bool = true` on `scripts/combat/hitbox.gd` (or the enemy
  base), document it, and keep the current behaviour as the default. Write a
  test where an orc stampede damages a goblin.

## C. Enemy AI: pathfinding and crossbow behaviour

The biggest systemic issue. *"It becomes obvious in the test room that the
enemies should have a better pathing system. They currently get stuck on walls
way too easily."* Today enemies steer straight at the player
(`scripts/ai/enemy.gd`). There is no navigation.

- [ ] **C1 Navigation for all enemies.** Add Godot navigation:
  - one `NavigationRegion2D` per room, baked from the floor rects minus the
    walls (generate it from the room's floor/wall nodes in
    `scripts/areas/room.gd` at `_ready`, or bake it in the scenes, whichever is
    robust; the rooms are axis-aligned rectangles);
  - a `NavigationAgent2D` on each enemy, used by `enemy.gd` for chasing
    whenever it has no direct line of sight, with a straight line when it can
    see the player;
  - agent radius about the enemy body radius, so they don't hug corners.

  Keep LOS noticing as it is (E7): navigation only changes how aware enemies
  move. Respect the hitstop `delta == 0` rule.
- [ ] **C2 Crossbow Goblin repositions for a clear shot**: *"often takes shots
  behind walls that it can't hit, it should navigate to a spot in which it can
  hit."* In `scripts/ai/crossbow_goblin.gd`: before CHARGE, raycast from goblin
  to player on the world layer. If it's blocked, don't shoot; navigate to a
  point that has LOS and is within the 90–220 px band (sample a few candidate
  points around the player, pick the nearest reachable one with LOS). Cancel
  aim if LOS is lost during CHARGE or AIM.
- [ ] **C3 Crossbow Goblin stops shooting when close** (bug): *"There were
  occasions when the crossbow goblins would just stop trying to shoot you
  despite being very close."* Probably the `min_distance` 90 back-away state:
  when it's cornered and can't back off, it never shoots. Reproduce (put the
  player against it in a corner), then fix it: if backing away makes no
  progress for about 0.5 s, shoot anyway (or do a short melee shove). Check
  for any other state it can get stuck in.

Done when: in the Test Room and the Goblin Large Corridor, aware enemies reach
the player around the L-wall and through door gaps without sticking (write a
headless test that places a goblin behind a wall and checks it reaches the
player within N seconds), and crossbows never fire into a wall.

## D. Rooms, doors and persistence

- [ ] **D1 Stamina carries through doors** (R14): *"Stamina should not refill
  through doors."* Mirror `pending_hp`: `scripts/areas/door.gd` stores
  `GameState.pending_stamina` (plus a flag) and the player applies it on spawn.
  Fog gates (`scripts/areas/fog_gate.gd`) carry HP the same way, so carry
  stamina there too. Rest and respawn still refill it.
- [ ] **D2 Living enemies keep their state across doors**: *"I don't like how
  enemies teleport back to their spawning locations when travelling through
  doors. The dead ones stay dead but the alive ones automatically teleport to
  where they originally spawn."* When you leave a room, save each living
  persistent enemy's position, HP and awareness in GameState (keyed like
  `killed_enemies`, see `enemy.gd` `_persists()` and
  `GameState.encounter_id`). Restore them when the room loads. Clear the
  record on `reset_world()` (rest or death), so resting still puts everyone
  back at spawn. Decide what happens to enemies that were mid-attack: put them
  back in AWARE or idle. Ambush spawns that are still alive are covered by E1.
- [ ] **D3 Ambush gate lever** (R8–R12): *"If I beat an ambush I shouldn't have to
  do it every single time. Instead, the goblin should pull some kind of lever
  to shut the gate, but when you pull it after killing them the first time,
  you effectively break the lever so it stays open. Then ambushes still happen
  but the gates aren't closed and you can run past them if you want."*
  - Add a lever node near each ambush gate (Ambush Room corridor, both gates;
    Goblin Large Corridor south gate). When the ambush triggers, the goblins
    "pull" it: show a short animation or tell, then the gates shut, as now.
  - After the first clear, the player can interact (E) with the lever:
    "E: Break the lever". Breaking it is permanent and saved, in a new
    `GameState.broken_levers` dictionary added to `save_system.gd` like
    `defeated_bosses`, and it survives rest and death.
  - With the lever broken, the ambush still spawns its goblins on every
    trigger, but the gates stay open.
  - Without a broken lever, behaviour stays as it is now (clear → gates open
    until the next rest or death).
  - Update the ASCII exporter legend if you add a symbol (suggest `/`).
- [ ] **D4 Boss arena stays enterable after the win; fix the no-clip hole** (K12–K14
  bug): *"After killing the king you can no-clip through the wall back into the
  arena, but there is no arena, so you're just no-clipping through what should
  be walls outside of the ambush room. When you kill a boss you should still be
  able to go into their arena but the boss doesn't respawn."*
  Cause: `fog_gate.gd` `_ready` frees the whole gate when the boss is
  defeated, and the gate's body was filling the gap in the antechamber's south
  wall, so the player walks out into the void. Fix: when the boss is
  defeated, remove only the mist (visual and blocking), and turn the gate
  into a normal walk-in doorway (like `door.gd`) that still loads
  `orc_king_arena` at `target_spawn`. Add invisible side walls or an exit
  trigger so the gap never leads into the void. In the arena,
  `boss_encounter.gd` already frees the king and skips the intro; also make
  sure the seal is gone, the BackDoor works and no adds spawn. Test: defeat
  the boss → enter the arena from the antechamber → it's empty → leave by the
  BackDoor → you're back in the antechamber, and the player can never leave
  the floor rects.
- [ ] **D5 Confirm R6** (not tested in the playtest): the Goblin Large Corridor's
  west and south door placeholders do nothing, and the secret door acts as a
  wall. A quick headless check is enough.

## E. Boss: The Fallen Orc King

Files: `scripts/areas/boss_encounter.gd`, `scripts/ai/fallen_orc_king.gd`,
`scenes/areas/orc_king_arena.tscn`. K15 ratings: HP 5/5, damage 5/5, fog 4/5,
phase 1 3/5.

- [ ] **E1 Shorter phase 1** (K5): *"3 orcs back to back is too long. I'm thinking
  2 at the same time and then straight to phase 2. I killed the 3 orcs but most
  of the time I needed both of my health shards."* Set `add_count` 3 → **2**
  and `max_adds_alive` 1 → **2**, so both spawn together, one from each pen.
  When both are dead, `king.rise()` runs as now. Check the intro, the
  boss-bar timing and the reset after death still work.
- [ ] **E2 Third Health Shard before the first boss** (K15 difficulty: *"maybe 3
  shards will be introduced before the first boss"*). Place one more
  `shard_pickup` on the route to the boss, off the main line so it rewards
  exploring (e.g. the Goblin Large Corridor NW room, or the Ambush Room's
  second room). Give it a unique id, check that it persists like the other
  two, and note where it is in STATUS.md.
- [ ] **E3 Anti-cheese carries over.** After B2, play the king through phase 2
  in a headless sim (like the earlier `test_king_fight.gd`: drive a player
  that only rolls away from steam and slam tells). Confirm the stampede→slam
  follow-up and the shorter recovers stop a pure bait-and-roll loop from being
  free.
- [ ] **E4 Lock on from anywhere in a boss arena** (developer request after
  the playtest): *"you should be able to lock on from a further range in the
  boss arena. Probably the entire arena should be lockonable."* Today
  `scripts/player/lock_on.gd` uses `lock_range` 220 and `break_range` 300
  everywhere. Add a per-room override: an export on the arena (e.g. on
  `boss_encounter.gd` or the room root) that lifts both ranges for the boss
  and adds while the player is in the arena. The simplest version is
  "unlimited inside `arena_rect`", or a range at least the arena's diagonal
  (about 600 px for the 448×352 Orc King arena). Lock-on still can't target
  the king while he's seated in phase 1 (K4). Normal rooms keep 220/300. The
  ranges go back to normal when the player leaves the arena. Test: from the
  far corner of the arena, R locks onto the king in phase 2, and the lock
  holds across the whole arena.
- [ ] **E5 Leave alone:** no intro skip for now (K3, *"no intro skip is fine for
  now"*); keep his HP and damage. Fog (4/5) needs no change. Optional idea if
  there's time: make pools slowly drift toward the player.

## F. Task menu (habit tracker): biggest feature

Files: `autoload/tasks.gd` (data, `Kind { REGULAR, TODO, HABIT }`,
`Rank`, rewards and penalties), `autoload/task_menu.gd` (UI),
`autoload/save_system.gd`. Read the design doc's task section first and keep
the existing reward rules (a higher rank gives a bigger reward and a smaller
penalty).

Developer's words (L12): *"Regular should allow for daily, weekly, and monthly
schedules. Daily being every n days where n is set by the user. Weekly being
which days of the week every week. Monthly being which days of the month every
month. That requires a week and a month calendar view scheduler. And the game
must also track the time to be able to automatically fail you for tasks not
completed by their deadlines. I can also see the task menu being cluttered very
quickly, there should be a way to filter for certain tasks."*

- [ ] **F1 Schedule data model.** For REGULAR tasks, add a `schedule` field:
  - `{type: "daily", every_n: int, start: "YYYY-MM-DD"}`
  - `{type: "weekly", weekdays: [0..6]}`
  - `{type: "monthly", days: [1..31]}`. A day past the month's end (e.g. 31 in
    Feb) means the last day of that month.

  A task is **due** on a date when its schedule matches. Track
  `last_completed` and `last_failed` dates per task. Load and save it all,
  with old saves migrating to `daily, every_n 1`.
- [ ] **F2 Time tracking and auto-fail.** Use the system clock
  (`Time.get_datetime_dict_from_system()`). Store `last_check_date` in the
  save. On launch, and once a minute while running (plus at midnight
  rollover), for every due date between `last_check_date` and yesterday on
  which a REGULAR task wasn't completed, call `fail_task` once per missed
  date, and show a summary toast (e.g. "Missed 2 tasks: −N"). The deadline is
  the end of the due day (local time). Guard against the clock going
  backwards (if the date is earlier than `last_check_date`, do nothing).
  Decide whether Habits auto-fail. Suggestion: no, Habits are manual +/−,
  and TODOs never auto-fail.
- [ ] **F3 Schedule editor UI with week and month calendar views.** In the task
  add/edit form, pick Daily (a spin box for n), Weekly (7 day toggles shown as
  a week strip), or Monthly (a 31-cell month grid to toggle days). Also add a
  calendar view tab in the menu: a week view and a month view showing which
  tasks are due on each day and which were done or missed. Keyboard and
  mouse should both work, and it should fit the existing menu style. The
  game stays paused while the menu is open (L8).
- [ ] **F4 Filters.** Add a filter bar: by kind (Todo/Regular/Habit), by
  status (due today / overdue / done / all), and by rank, plus a text search
  on the title. Default view: **due today + overdue + undone TODOs**. Remember
  the last filter in the save.
- [ ] **F5 Tests.** Headless tests for schedule matching (every-n-days,
  weekday sets, month-end clamping), auto-fail over a multi-day gap (fake the
  date by injecting a `today()` function in `tasks.gd`), no double-fail on
  relaunch the same day, and save/load round-trip.

---

## Already good: don't change

- M1 movement, M3 roll i-frame tell, M5 controls, C1/C3 attacks, C4 block,
  C6 unparryables, C7 hit reaction, C8/C9 input buffer, C10–C12 lock-on.
- C13 lock-on through walls: *"hasn't bothered me much"*. Leave it.
- Drunk Goblin 5/5 (*"lunge seems fair"*). R5 corridor ambush 5/5.
- Health Shards work well; 10 HP per shard is fair (L7 5/5).
- Checkpoints, death, currency drop (L1–L3), task menu basics (L8–L11).
- Hit feel ratings 5/5 for hits, blocks and parries (only hitstop drops slightly, A5).

## Wrap-up

- [ ] Regenerate `levels/*.txt` with `tools/export_ascii_maps.gd` if any scene
  changed.
- [ ] Update `STATUS.md`: what changed, new values, new systems (navigation,
  levers, schedules), and the remaining "Left to do". Also fix its stale boss
  bullet, which still says the boss isn't built.
- [ ] Final summary for the developer: what was done per section, test results,
  anything skipped or changed from this plan and why, and what to playtest next
  (B2 orc feel, D3 levers, E1 phase 1 length, E4 arena lock-on, F task scheduling).
