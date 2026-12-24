# Habitrea: tasks to make the slice playable as intended

Written 2026-12-23 for claude-orch. Goal: play Level 1 the way it is meant to be played. That means leveling at Fragments, fast travel between Fragments, armor and more weapons and consumables to find, and a boss that is beatable with a leveled, geared character.

Tasks are in priority order. Each task lists what it depends on. Every task is written to stand alone as a prompt. Paste the **Shared context** section with it.

---

## Shared context (include with every task)

- **Engine:** Godot 4.7, GDScript, Compatibility renderer. Design doc: `docs/Habitrea-Design-Final-Draft.md`. Current state: `STATUS.md`.
- **No `class_name` on new scripts.** Headless runs can't see new class names until the editor refreshes its cache. Load scripts with `preload`, the way `autoload/items.gd` does.
- **Items** are `.tres` resources in `data/items/`, with scripts in `scripts/items/` (`item_def.gd`, `weapon_def.gd`, `consumable_def.gd`). A new item has to be added to `Items.DEFS` in `autoload/items.gd`. Ownership, equipment and the hotbar live in `autoload/inventory.gd`. The UI is `autoload/inventory_menu.gd`. `item_def.gd` already has `Category.ARMOR` and `Category.ACCESSORY`, but no items use them.
- **Levels are generated.** Level 1's 11 scenes are written by `python3 tools/build_level1.py`, which uses `r.item(name, x, y, item_id)`, `r.checkpoint(name, x, y, id)`, `r.enemy(...)` and `r.door(...)`. Change the layout there and rerun the script. Never hand-edit `scenes/areas/castle_*.tscn`, `east_grounds.tscn` or `west_grounds.tscn`. The script exits 1 with PROBLEMS if anything is unreachable. Layout reference: `docs/level1-x10-layout.html`.
- **Headless tests:** `HABITREA_SAVE=user://test_save.json flatpak run org.godotengine.Godot --headless --path . --script tools/test_level1.gd` (currently 33/33). Add new checks there or in a sibling `tools/test_*.gd`. Never run tests against the real save.
- **Saves:** `autoload/save_system.gd` writes one JSON file. Every new saved field needs a default when it is missing, because old saves have to keep loading. `GameState.reset_progress()` must clear every new field.
- **Rest/death:** `scripts/areas/checkpoint.gd` `rest()` calls `player.rest()`, `GameState.set_checkpoint`, `GameState.reset_world()` (enemies respawn, charges refill) and saves. Death drops currency (`GameState.drop_currency`) with one chance to reclaim it.
- **Dev mode** (`autoload/dev_mode.gd`, F3) is how features get tested by hand. Give each new system a dev shortcut, such as "give currency", "set level" or "unlock all Fragments", like the existing "DEV: give all items".
- **Hunting Bow placement is undecided.** Leave the war camp, chapel and library pedestals empty. The undercroft's NE cell is reserved for a future NPC.
- **Finish every task** by adding a dated entry at the top of `STATUS.md` in the existing style ("headless-verified, untested by hand"), and by keeping the build and test scripts passing.

### Current numbers (for tuning)

| | Value |
|---|---|
| Player | 20 HP, 20 stamina, regen 2/s after 2.25 s, roll 4 stam, block -40%, parry 100% |
| Rusted Sword | light 3 dmg / heavy 6 |
| Arming Sword | light 4 / heavy 8 (6 stam) |
| Drunk Goblin | 9 HP, 10 currency |
| Crossbow Goblin | 7 HP, 10 currency |
| Mutated Goblin | 24 HP, 25 currency |
| Mutated Orc | 45 HP, 50 currency; slam 7, lunge 4 (x3), stampede 6 |
| Fallen Orc King | 100 HP, 500 currency; slam 9, lunge 7 (x3 = 21, kills a 20 HP player in one combo) |
| Level 1 placed enemies | 85 drunk, 39 crossbow, 39 mutated goblins, 18 orcs. One full clear is about **3,100 currency**, plus about 150 from ambushes |
| Tasks | reward 5/10/25/60/150 and penalty 10/8/5/3/1 (trivial to demon) |
| Fragments | `castle_fragment_1` (courtyard), `castle_fragment_gate` (castle_ground), `castle_fragment_2` (royal_corridor, before the boss) |

With the Arming Sword the king takes 25 light hits, and one full lunge combo kills the player. That is why the fight is so hard right now.

---

## Task 1: Stats and leveling core (foundation; blocks 2, 4, 5, 7, 8)

**Goal:** add a stats system that HP, stamina, damage and equip load all come from.

- Add a new autoload `Stats` (`autoload/stats.gd`) that holds:
  - the player level and the six attribute levels from design doc §5: Vitality, Strength, Endurance, Stamina, Discipline and Intelligence;
  - a **modifier stack**: timed or permanent `{source, attribute or derived stat, add, mult, expires}` entries. Consumable buffs (Task 5) and task-based buffs and penalties (Task 8) will use it, so build it now.
- **Derived stats** come from functions, with the numbers in one tunable table or curve at the top of the file. Diminishing returns past a soft cap.
  - Vitality → max HP. Start at 20, for example +2 per point up to 15, then +1.
  - Stamina → max stamina. Start at 20, for example +1.5 per point.
  - Strength → melee damage multiplier, applied through a per-weapon `str_scaling` field. Add the field to `weapon_def.gd` with a default of about 0.5. Damage = base × (1 + scaling × strength bonus).
  - Endurance → equip-load capacity. Stub the capacity now; Task 4 adds armor weight.
  - Discipline → **makes parrying easier (decided).** It widens the perfect-block window: `player.gd` `parry_frames` (now 5) becomes a derived stat, for example 5 at base +1 frame per few points, capped at about 9. Optionally it also lengthens the riposte stun window. Parrying is already on the easy side (playtest 3), so start the base at 4 or 5 with slow growth. Exact values are tuned in playtesting; expose them in the stat table.
  - Intelligence → there is no magic in 0.1.0. Keep it as a stat with "no effect yet" in its tooltip, or hide it.
- **Level-up cost (approved baseline):** cost from level L to L+1 = `round(80 × 1.15^(L-1))`. That is about 80 at L1, 280 at L10, and about 1,600 total for the first 10 levels. Final tuning is Task 7.
- **Player wiring:** `scripts/player/player.gd` and its `Health` node read `max_hp` and `max_stamina` from `Stats`, and they update live when stats change (keep the HP ratio, or top up on level-up). Attack damage goes through Strength scaling. Keep `debug_damage` as it is.
- **Saving:** save level, attributes and permanent modifiers under `"stats"`. Old saves start at level 1. Death keeps levels (design doc §8). Reset progress clears them.
- **Read-only display:** add a Stats tab or panel to the inventory menu showing level, attributes and derived values (HP, stamina, damage per weapon slot, equip load). Weapon stat lines show damage after scaling.
- **Dev mode:** "+1000 currency" and "+1 to every attribute". F3 shows the current parry window in frames.
- **Tests:** derived stats at a few levels, cost curve, save/load round trip, old-save migration, player `max_hp` following Vitality.

---

## Task 2: Fragment menu and level-up screen (depends on 1; blocks 3)

**Goal:** resting opens a menu where you spend currency on stats.

- Pressing E at a Fragment still rests (heal, respawn the world, save). After resting it opens a **Fragment menu** with Level Up, Travel and Leave. Add Travel as a disabled placeholder; Task 3 fills it in. Closing the menu returns control. Build it as an autoload UI like `InventoryMenu`, or as a scene the checkpoint opens.
- **Level Up:** the six attributes, each with +/- buttons to stage points. Shows current → new derived stats, the cost of the next level, the total staged cost and the currency left. Confirm spends the currency and applies the points, then saves. Cancel discards the staged points.
- While the menu is open the player can't attack or move (unlike the inventory). Esc backs out.
- The HUD (`scripts/player/hud.gd`) shows the player level next to currency. Consider renaming "Currency" now; the design calls it "souls", so the name is the user's call.
- **Tests:** spend flow (currency deducted, attribute raised, save written), and refusing a level-up you can't afford.

---

## Task 3: Waypoint travel between Fragments (depends on 2)

**Goal:** fast travel between Fragments you have discovered. The design calls for this: Fragment 2 sits before the boss "teaching the player to fast travel".

- **Discovery:** resting at a Fragment for the first time adds it to `GameState.discovered_fragments`, which is saved and cleared on reset. Decision: rest-to-discover (recommended, Dark Souls style) or discover on first approach.
- **Names:** add `@export var display_name: String` to `scripts/areas/checkpoint.gd`. Extend `r.checkpoint(...)` in `build_level1.py` to take a name. Suggested names: "Courtyard Crossroads", "Gatehouse Hall", "Flooded Vault" and "Royal Antechamber" (rename freely).
- **4th Fragment (approved):** add `castle_fragment_vault` in `castle_undercroft`, in the flooded vault right before the ladder up to the graveyard mausoleum. In `build_level1.py` `undercroft()` the vault is `FloodedVault` (-1856, -3200, 384×448) and the ladder landing is `Ladder` (-1600, -2752, 96×96) with the `MausoleumLadder` door at about (-1552, -2662). Put the Fragment in the vault's south-east, about (-1552, -2830), on reachable floor and clear of the ladder door's interaction area. The build script's reachability check has to pass. Add it to the test's checkpoint checks.
- **Registry:** travel needs each Fragment's scene, id and position without loading every scene. Build a static table, for example `data/fragments.json` or a const dict that `build_level1.py` writes when it generates checkpoints, so it can't drift from the level.
- **Travel page** in the Fragment menu: lists discovered Fragments with the current one marked. Picking one acts like resting at the destination: it sets the checkpoint, refills, respawns the world, saves, and loads the destination scene with the player at that Fragment. Reuse `GameState.pending_checkpoint` and `room.gd` `_snap_to_checkpoint`, which already put the player at a Fragment by id. Use `GameState.travel` or similar, but don't carry HP over (travel is a rest).
- **Edge cases:**
  - Travelling while a lost-currency drop exists keeps the drop where it is.
  - Travel is not possible from inside the boss arena; the arena has no Fragment, so this should hold naturally.
  - A fog gate or boss left uncleared resets normally.
- **Dev mode:** "unlock all Fragments".
- **Tests:** discovery saved, travel lands at the right scene and position, world reset fires, old saves (no discovered list) treat the saved checkpoint as discovered.

---

## Task 4: Armor, accessories and equip load (depends on 1)

**Goal:** the 4-slot armor plus accessory model from design doc §6 and §8, with real items.

- **New `scripts/items/armor_def.gd`** (extends item_def): `slot` (HEAD, CHEST, LEGS, FEET), `defense` (flat damage reduction or %; recommendation: percentage absorption per piece, summed and capped at about 60%), `weight` and an optional `poise`. Include `stat_lines()`.
- **New `scripts/items/accessory_def.gd`:** a list of modifiers applied through `Stats`' modifier stack while equipped.
- **Inventory:** add 4 armor slots next to the existing `accessory`. Save them; old saves get empty slots. Equip and unequip work in the inventory menu the same way weapons do (the Armor tab already exists but is empty).
- **Damage pipeline:** the player's hurtbox damage modifier (`player.gd` `_modify_damage`) applies armor absorption after block and parry. Damage numbers show the reduced value.
- **Equip load:** total weight of the armor and both weapons, divided by Endurance capacity. Recommended tiers:
  - under 30%: light (longer roll);
  - under 70%: normal (current roll);
  - under 100%: heavy (shorter roll, fewer i-frames, slower stamina regen);
  - over 100%: overloaded (no roll, slow walk).
  Show the load in the inventory. Give weapons a weight field too.
- **Items (from design doc §8):** Rusted Helm, Rusted Chestplate, Rusted Leggings, Rusted Boots and Silver Necklace. Recommended necklace effect: +10% max HP, or +stamina regen. Optionally add a second, heavier set (for example "Castle Guard" pieces in the east-wing barracks), so there is a light-versus-heavy choice.
- **Placement:** use `r.item` in `build_level1.py`. Spread the pieces over optional areas to reward exploring, with at most one on the critical path. Good fits from the layout are the barracks and armory side (`castle_east`), the undercroft, the kitchens (`castle_west`), and the graveyard or ruined gardens. Avoid the 3 bow pedestals and the NE prisoner cell. Write the chosen spots into STATUS.md so the user can review them.
- **Tests:** absorption math, load tiers changing roll, save/load, a pickup adding the item.

---

## Task 5: More consumables and enemy drops (depends on 1)

**Goal:** give exploring and fighting more to find.

- **Generalise `consumable_def.gd` effects:** add `STAT_BUFF` (Stats modifiers for `duration` seconds, carried through doors like the stamina boost via `GameState.pending_boost*`; generalise that into a list of active buffs) and `CURRENCY` (use: gain N currency). Timers count in-game time only, so they pause in menus and while the game is closed, the same rule as task buffs in Task 8. Save active buffs with their remaining time.
- **New items** (shards from design doc §8; the user picks which ones ship):
  - **Shard of Discipline:** temporarily boosts Endurance and Vitality. Goes in the shard slot or the hotbar.
  - **Shard of Sacrifice:** temporarily +Strength, -Vitality.
  - **Shard of Light:** temporarily adds bonus damage to weapon hits. Use a flat or % bonus with a coloured slash; there are no damage types yet.
  - **Currency relics** in 2 to 3 sizes, for example "Faded Coin" 50 and "Noble's Purse" 200. They are exploration rewards; use them to bank currency safely.
  - **Optional, larger:** a throwable (firebomb or throwing knife) using the bolt projectile code in `scripts/ai/crossbow_bolt.gd`.
- **Enemy drops:** add a `drops: Array` of `{item, chance}` to `scripts/ai/enemy.gd`, rolled on death (not when already dead on load). The drop spawns a `shard_pickup.tscn` with `item`. These pickups are not saved in `collected_pickups`; they vanish on rest or death. Suggested tables: drunk and crossbow goblins drop a small coin relic about 8% of the time, mutated goblins and orcs drop a shard 5% and a relic 15%. Set the tables in the enemy `.tscn` files.
- **Placement:** add 6 to 10 consumable pickups across Level 1 via `build_level1.py`. Keep the "one Stamina Draught in the flooded vault" design unless the user says otherwise.
- **HUD and inventory:** active buffs shown as small timers on the HUD.
- **Tests:** a buff applies and expires, a buff survives a door, a currency relic adds currency, drop rolls (seeded).

---

## Task 6: Weapons — Crossbow, Estoc and the Hunting Bow (light dependency on 1 for `str_scaling`)

**Goal:** reach the 5 weapons with full movesets that 0.1.0 calls for: Rusted Sword, Arming Sword, Hunting Bow, **Crossbow** and **Estoc** (the last two decided).

- **Shared ranged attack** (used by both the crossbow and the bow): a player projectile based on `scripts/ai/crossbow_bolt.gd`, but on the player hitbox layer. Lock-on aims at the target, otherwise aim at the mouse. `can_block = false` for both (already supported). Ammo is unlimited for now. Ranged costs about 1.5 stamina (design doc §5). Add the ranged fields to `weapon_def.gd` (or a `ranged_weapon_def.gd` that extends it): projectile speed, damage, draw or reload time, and a projectile scene.
- **Crossbow** (decided): works like the Crossbow Goblin's (`scripts/ai/crossbow_goblin.gd`: aim, short charge, a fast bolt, then a slow reload). Light = fire a loaded bolt, hard-hitting and fast. After each shot comes a reload that keeps the player rooted or slowed, which is the commitment. Heavy = an aimed shot: hold for a short steady aim with a visible aim line like the goblin's, for more damage. Strength scaling is low or none; it is a flat-damage weapon. Placement: something tied to the goblins fits, for example the goblin war camp outside the chief's-tent pedestal (that pedestal is reserved), or a crossbow goblin's guard post. Propose the spot in STATUS.md.
- **Estoc** (decided): a faster thrusting "fencing" sword. Light = a quick thrust, faster than the Arming Sword (shorter startup and recovery), lower damage per hit, low stamina. Heavy = a lunging thrust with a forward step and more reach. Reach is equal to or a bit longer than the Arming Sword (light about 28–34, heavy about 36–42). The arc is narrow: the hitbox is a thin rectangle or narrow wedge along the aim direction, not a wide slash. Add a `hitbox_shape` option (SLASH / THRUST) to `weapon_def.gd` and `player.gd`'s attack code, and draw thrusts as a line or stab rather than an arc. It suits a higher riposte crit multiplier (a per-weapon `crit_multiplier`). Medium Strength scaling. Placement: optional area, for example the library or the royal cloister side; propose it in STATUS.md.
- **Hunting Bow:** uses the shared ranged attack. Light = quick shot, heavy = charged shot (hold to draw, more damage and speed). **Don't place the bow.** It is only obtainable from dev "give all items" until the user picks its pedestal.
- **Tests:** each weapon equips and its stat lines render, the estoc's thrust hitbox hits a dummy straight ahead but not one off to the side, a crossbow bolt and an arrow hit a training dummy, the crossbow reloads before firing again, no blocking with either ranged weapon.

---

## Task 7: Economy and difficulty tuning pass (depends on 1–6)

**Goal:** make the boss beatable with leveling and gear, so the first playtest of the full loop is meaningful.

- **Write `tools/balance_sim.py`** (or a GDScript headless equivalent). It reads the actual numbers (enemy HP, damage, rewards, weapon data, stat curves, armor) and prints:
  - currency per route: critical path only, critical path plus side areas, full clear;
  - the level reachable on each route;
  - hits to kill each enemy and the boss per weapon at those levels;
  - hits the player survives from the king's slam, lunge and full combo at those levels and armor sets.
- **Targets to tune toward** (the user can adjust these in the playtest):
  - At critical-path level with the Rusted Sword and no armor, the boss is very hard but possible. This matches the design doc's 0.1.0 "skilled enough" bar.
  - At a typical explorer's level (about 8–12) with the Arming Sword and a Rusted set, the player survives one full lunge combo with a sliver of HP, and phase 2 takes about 15 heavy-free light hits.
  - Phase 1 (3 orc adds) stays the hardest part. Tune orc damage against armor, not orc HP.
- Then adjust enemy rewards, the cost curve, stat gains and armor values, and write the reasoning and final table into `STATUS.md` or `docs/balance.md`.
- Keep task-reward currency in the same scale. One full day of medium tasks should be worth roughly one or two levels early on.

---

## Task 8: Task system → stats integration (depends on 1, ideally 5)

**Goal:** the habit pillar. Real-life tasks change stats, not just currency (design doc §4).

- **Still open:** the task-category-to-attribute mapping. Recommendation: make task categories a fixed picklist that maps 1:1 onto the attributes, for example Fitness→Vitality, Strength training→Strength, Endurance/cardio→Endurance, Chores→Stamina, Habits/discipline→Discipline, Study→Intelligence. Today `Tasks` stores a free `category` StringName; migrate unknown categories to "none".
- **Completion:** besides currency, add a temporary buff on the mapped attribute through `Stats` modifiers. Duration scales with rank (for example 5 / 10 / 20 / 40 / 60 in-game minutes from trivial to demon; tunable).
- **Decided:** buffs last a set amount of **in-game time**. They count down only while playing, not in menus or while the game is closed. Save the remaining time.
- **Decided:** buffs in the same category **stack in time, not strength.** Completing another Fitness task adds its duration to the active Fitness buff's timer instead of making a second, stronger buff. Different categories run side by side. Consider a cap on the stacked total, for example 3 hours; leave it as a tunable.
- **Failure:** a temporary penalty on the mapped attribute (or a blanket penalty if there's no category), following the inverse rank curve that already exists. Penalties use the same in-game timer and same-category stacking rule. Cap penalties so they can't drop max HP below a floor. Design doc §4 leaves open whether penalties can make a survivable hit lethal; recommendation: floor at 80% of base.
- **Streaks:** progressive bonus for N-day streaks on regulars (design doc §4, "progressive consequences on streaks").
- Show active task buffs and penalties in the HUD and in the Stats panel, with the source task name.
- **Tests:** complete gives a buff, a second same-category completion extends the timer and doesn't raise the strength, timers don't tick while paused or in a menu, fail gives a penalty, expiry, persistence across a save (remaining time kept), the penalty floor.

---

## Later (not needed for the first full-loop playtest)

- Merchant (design: Ronin, after the first boss). Possibly the undercroft prisoner NPC.
- Post-boss connecting area (0.1.0 scope: about 1.5 areas).
- Pause menu, main menu, settings, credits.
- Audio cues (playtest 3: the orc slam is hard to parry without one).
- Next goblin retrying the ambush lever after the first puller dies (playtest 3).

## Suggested orchestration order

1. **Task 1** alone. Everything else builds on `Stats`.
2. **Tasks 2, 4 and 5** in parallel. Expect merge conflicts in `autoload/inventory.gd`, `autoload/inventory_menu.gd`, `autoload/items.gd` (`DEFS`), `autoload/save_system.gd`, `tools/build_level1.py` and `STATUS.md`. If claude-orch merges worktrees automatically, run them one after another instead.
3. **Tasks 3 and 6** (3 needs 2's menu).
4. **Task 7**, then a hand playtest.
5. **Task 8** (it can run before 7 if the habit loop matters more for this playtest).

**Decided 2026-12-23:** cost curve baseline, Discipline = easier parries, Crossbow and Estoc as the 2 weapons, task buffs on in-game time with same-category time stacking, a 4th Fragment in the flooded vault before the mausoleum ladder.

**Still open:** which shards ship (Task 5; default all three), the task-category-to-attribute mapping (Task 8; default the recommended picklist), and the Crossbow and Estoc spots (proposed in STATUS.md by Task 6).
