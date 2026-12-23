# Playtest 2 fixes (2026-12-22)

Work list from the second hands-on playtest (`PLAYTEST-2.md`). Tick the boxes as you go.

## Context
The second hands-on playtest (`PLAYTEST-2.md`) asked for:
- smarter ambush levers
- mob pushing
- orc fixes
- a walk/sprint split
- parry crits
- a stamina consumable
- a save reset
- three bugs fixed

This plan follows the playtest 1 workflow:
- Sections A–F, with one commit per section.
- One headless test per behaviour change, kept in the scratchpad and not committed.
- Room edits go in the `.tscn` scenes, then `tools/export_ascii_maps.gd` regenerates the maps.
- Hitstop ticks (`delta == 0`) are skipped in any new timer code.
- STATUS.md and README controls are updated at the end.

Your decisions:
- **Sprint:** hold Space. A tap rolls (on release); holding sprints.
- **Stamina item:** build it now and place pickups.
- **Reset:** game progress only, tasks kept, in a "Game" tab of the T menu.
- **Stuck bug:** you could still act while drifting down, which points to a stuck `move_down` action.

Not changed: the Mutated Goblin's name and difficulty (you deferred it). Roll, crossbow goblins and drunk goblins were rated fine.


---

## A. Bugs (first, so dev mode works for the rest)

- [x] **A1 F3 crash.** Confirmed in the Godot log (`logs/godot2026-12-22T10.5x.log`): `Lambda capture at index 0 was freed … door.gd:40`. `door.gd` and `fog_gate.gd` connect `DevMode.toggled` to a lambda that captures a local `label`. Godot never disconnects it, so after any room change F3 calls it on a freed label.
- Fix: in `autoload/dev_mode.gd`, add `register(item: CanvasItem)`. It puts the item in group `dev_only` and sets its `visible`. The `enabled` setter then calls `get_tree().call_group(&"dev_only", &"set_visible", v)`. Freed nodes leave the group on their own, so nothing goes stale.
- Use it in `scripts/areas/door.gd`, `scripts/areas/fog_gate.gd` and `scripts/ai/enemy.gd` (`_dev_label`). In `scripts/areas/debug_shapes.gd`, connect a method instead of the lambda.
- Test: change rooms 3 times, then toggle F3. There must be no errors.

- [x] **A2 Light swings not registering.** The hitbox is the player's body circle (r = 10) at 24 px. That makes it about 20 px wide, while the slash drawn on screen is a ±55° arc at r = 32, about 52 px wide.
- Fix in `scripts/player/player.gd`: add one helper, `_arc_polygon(kind)`, that returns a ring sector. The inner radius is about 6 px; the outer radius is the reach plus 8 px. The angle is ±55° for light and ±75° for heavy. `_start_attack` gives `AttackHitbox` its own `ConvexPolygonShape2D` built from that polygon (position 0, rotated to `_facing`, with no more `scale` hack). `_show_swing` draws the outer edge of the same polygon, so what you see is exactly what hits.
- Replace the player.tscn AttackHitbox shape (it currently shares the `Body` sub-resource) with a placeholder that the code overwrites.
- Test: a dummy at 30 px and 40° off the facing direction gets hit (it is missed today). A dummy at 70° is not hit.

- [x] **A3 Stuck running down.**
- Self-heal in `player.gd` `_physics_process`: at `_ready`, cache each move action's physical keycodes from `InputMap`. Each tick, if `Input.is_action_pressed(a)` is true but none of its keys pass `Input.is_physical_key_pressed`, call `Input.action_release(a)`.
- Dev readout: while F3 is on, a small label (registered via A1) shows:
  - the input vector
  - velocity
  - stagger, roll, attack and heal ticks
  - `Engine.time_scale`
  - whether physics processing is on

  If it happens again, the readout will show the cause.
- Try to reproduce it headless:
  1. `Input.action_press("move_down")`.
  2. Walk into the open boss doorway (with `defeated_bosses` set), mid-stagger and mid-hitstop.
  3. Release during the scene change.
  4. Assert the player stops after the fix.

## [x] B. Reset save (`autoload/save_system.gd`, `autoload/game_state.gd`, `autoload/task_menu.gd`)
- `GameState.reset_progress()` resets these:
  - currency
  - the checkpoint fields
  - shards and charges
  - `collected_pickups`, `defeated_bosses`, `broken_levers`
  - the lost-currency drop
  - `cleared_encounters`, `killed_enemies`, `enemy_states`
  - the pending flags

  It keeps `has_start/start_*`.
- `SaveSystem.reset_progress()` calls it, saves (Tasks untouched), closes the menu, unpauses, sets `Engine.time_scale = 1`, and calls `change_scene_to_file(start_scene or the project main scene)`.
- TaskMenu: a third tab, **Game**, with a "Reset game progress" button and a `ConfirmationDialog` (`process_mode = ALWAYS`, since the tree is paused). The dialog says the tasks are kept.
- Test: set a defeated boss, a broken lever, a pickup and a checkpoint, then reset. The save holds none of them but keeps the tasks; the start room loads and the boss fog gate is back.

## [x] C. Ambush: a goblin runs to the lever
Files: `scripts/areas/ambush_encounter.gd`, `scripts/areas/ambush_lever.gd`, `scripts/ai/drunk_goblin.gd`.
- **Lever:** new signal `pulled`. `start_pull()` plays the tell (handle swings, "!") over `pull_time`, then sets `_pulled` and emits `pulled`. `cancel_pull()` stops the tween and resets the pose. A broken lever ignores both.
- **Encounter:**
  - If the lever isn't broken, spawn the drunk goblin whose marker is nearest the lever first. That is `Behind` (0, -120) in the ambush room and `BehindNorth` (212, 440) in the corridor.
  - Then call `goblin.go_pull_lever(lever)`.
  - `lever.pulled` shuts the gates, if this run is still live and not finished. This replaces `_shut_gates_after_pull`.
  - If the puller dies first, the gates stay open for this run. The other goblins fight as now.
  - With a broken lever there is no puller.
- **DrunkGoblin:**
  - New states: `GO_LEVER` and `PULLING`.
  - `GO_LEVER`: `move_toward_point(lever pos + 12 px toward the room)` at 1.2x chase speed. It ignores the player and turns orange, so the run reads as a run. On arrival it enters `PULLING` and calls `lever.start_pull()`.
  - `PULLING`: ends when the lever emits `pulled`, then goes to AWARE.
  - A hit staggers it and cancels the pull. When the stagger ends, it goes back to `GO_LEVER` if the lever still isn't pulled.
  - Death cancels the pull. The dev label shows the state.
- Test:
  - Trigger the ambush and let the puller reach the lever: the gates close after `pull_time`.
  - Kill the puller on the way (Q smite): the gates never close and the ambush still clears.
  - With a broken lever: no puller and no gates.

## D. Mobs

- [x] **D1 Soft separation** (`scripts/ai/enemy.gd`, `player.gd`)
- `Enemy._separation()` runs after `_think`, before `move_and_slide`. For every other living enemy, and for the player, closer than the sum of radii + 2 px, it adds `away * overlap_ratio * separation_speed` (export, 90 px/s).
- Each body has a `push_mass` (goblins 1, orcs 3, king 6) that splits the push, so goblins get shoved off orcs.
- The player gets the matching push from overlapping enemies, except while rolling (rolls still pass through) and while dead.
- Groups are small, so plain group scans are fine.
- Test: two goblins spawned on the same point end up at least 18 px apart within 1 s. A goblin standing inside the player pushes them out.

- [x] **D2 Orc stuck behind a corner.** `has_line_of_sight()` is a thin ray, so the 15 px orc "sees" past a corner its body can't pass. It starts a combo and lunges into the wall, over and over.
- In `mutated_orc.gd` AWARE, the combo and the stampede also need `_clear_path_to(player)`, the body-sized cast already in `enemy.gd`. Otherwise the orc chases with `_force_nav_t = force_nav_time`. The stationary slam keeps the plain line-of-sight check.
- A lunge that moves less than 25% of its planned distance ends the combo: a short recovery (0.3 s), then forced nav.
- Apply the same `_clear_path_to` gate to the drunk goblin's lunge start.
- Test: an orc behind an L-corner, with the player 90 px away past the corner, reaches the player instead of repeating COMBO_WINDUP.

- [x] **D3 Stampede steering** (`mutated_orc.gd`)
- New export `stampede_turn_rate` = 40°/s. During STAMPEDE, rotate `_dir` toward the player by at most `turn_rate * delta`, only while the player is ahead (`_dir.dot(to_player_dir) > 0.2`), so it can't U-turn.
- `hitbox.position` follows `_dir`. The king inherits all of this.
- Test: with the player 150 px off to the side, the charge's end point bends toward them by more than 0 and less than 45°.

## E. Player and items

- [ ] **E1 Walk and sprint on Space** (`player.gd`)
- `move_speed` 160 becomes **128** (walk). New exports:
  - `sprint_speed` 160
  - `sprint_cost` 4 stamina per second (pauses regen like any spend)
  - `sprint_hold_frames` 10
- Space press starts a hold counter. Releasing before `sprint_hold_frames` buffers `dodge`, so the roll fires on release and the input buffer still works.
- Holding past the threshold while moving sprints. At 0 stamina it drops to walk until Space is re-pressed. Releasing after a sprint does not roll.
- `_record_buffer` changes accordingly. Roll speed (192) is now 1.5x walk.
- Test: a 4-tick tap rolls; a 30-tick hold while moving moves at 160 and drains about 2 stamina. With no stamina it moves at 128.

- [ ] **E2 Parry window** 6 → **5** frames.

- [ ] **E3 Parry crit (riposte)**
- `Enemy.open_riposte()` sets `_riposte_t` to the enemy's `parry_stun_time` (default 1.0). It is counted down in physics, skipping hitstop ticks.
- The player calls it right after `source.on_parried()`.
- Enemies install `hurtbox.damage_modifier`: while `_riposte_t > 0` and the source is the player, return the player's `crit_multiplier` (export, **2.0**) and consume the window. That is one crit per parry.
- Feedback:
  - a gold "CRIT n" damage number, using a new `Hurtbox.number_prefix` and a gold color
  - a new `Feel` preset `crit` (about 0.1 s hitstop, 4 px shake)
  - a pulsing gold "✦" above the enemy while the window is open
- Test: parry a goblin, then land a light hit: 6 damage, and the next hit does 3.

- [ ] **E4 Stamina Draught**
- Placeholder name, merchant item later.
- `GameState.stamina_draughts` (saved). It is not refilled on rest.
- New action `use_stamina_item` on **G** (added in `tools/setup_project.gd` and `project.godot`). Using it is buffered like F: a 30-tick drink at 0.3x walk speed.
- Effect: for 20 s, stamina regen x2.5 and regen delay x0.4. Using it again refreshes the timer. While active, a green tint on the HUD stamina line.
- Generalise `scripts/areas/shard_pickup.gd` with an `item` export (`shard` / `stamina_draught`), with the same persistence key scheme.
- Place 2 pickups: test room south half and the Goblin Large Corridor hall. The HUD shows "Stamina Draughts: n (G)" once you own one.
- Test: pick one up and use it; regen rate and delay change for 20 s; the count saves and loads.

## [ ] F. Arena second exit (from your uncommitted `levels/orc_king_arena.txt` edit)
- Your hand edit adds a door at cols 46–49, row 30 that appears after the boss dies. Build it into `scenes/areas/orc_king_arena.tscn`: a placeholder `door.gd` at about (64, 384), 32 px wide, with an empty target, "Arena second exit".
- Put a gap in the south wall behind it, plus a wall stub so it never opens onto the void, the same way the fog gate does.
- `BossEncounter` shows and enables it only when the boss is defeated (on load or on kill).
- Then run `tools/export_ascii_maps.gd`. It regenerates the `.txt`, replacing the hand edit with the same content.

---

## Critical files
- `scripts/player/player.gd`, `scenes/player/player.tscn`
- `scripts/ai/enemy.gd`, `mutated_orc.gd`, `drunk_goblin.gd`
- `scripts/areas/ambush_encounter.gd`, `ambush_lever.gd`, `door.gd`, `fog_gate.gd`, `debug_shapes.gd`, `shard_pickup.gd`, `boss_encounter.gd`
- `scripts/combat/hurtbox.gd`
- `autoload/dev_mode.gd`, `game_state.gd`, `save_system.gd`, `task_menu.gd`, `feel.gd`
- `project.godot` + `tools/setup_project.gd` (G binding)
- scenes `orc_king_arena.tscn`, `test_room.tscn`, `goblin_large_corridor.tscn`
- `STATUS.md`, `README.md`

## Verification
- After adding files: `flatpak run --filesystem=<scratch> org.godotengine.Godot --headless --path . --import`.
- For each test listed above, a scratch script run with `flatpak run --filesystem=<scratch> org.godotengine.Godot --headless --path . --script <test.gd>`. Reach autoloads via `root.get_node(...)`, and await `process_frame` after scene changes.
- Scan the run output for `SCRIPT ERROR` and `ERROR`.
- Regenerate the maps and check that `git diff levels/` shows only the intended changes.
- Hand-check list to give you afterwards:
  - F3 after room changes
  - slash hits at the arc edges
  - the lever run, and killing the puller
  - mobs not stacking
  - the orc around corners
  - stampede bending
  - tap roll vs hold sprint
  - parry → CRIT
  - the draught
  - Game tab reset, then refighting the boss
