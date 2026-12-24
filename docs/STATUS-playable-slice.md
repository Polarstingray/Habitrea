# Playable slice: status

Newest first. Tasks are in `docs/TASKS-playable-slice.md`.

## 2026-12-23: Task 8, tasks change stats (headless-verified, untested by hand)

**Built**
- Task categories are now a fixed list, one per attribute (`CATEGORIES` in `autoload/tasks.gd`). Completing a task raises its attribute for a while, failing lowers it.

| Category | Attribute | Completing | Failing |
|---|---|---|---|
| Fitness | Vitality | +2 (+4 max HP) | -2 (-4 max HP) |
| Strength training | Strength | +3 (+12% sword damage at Strength 1) | -2 (-8%) |
| Cardio | Endurance | +4 (+6 equip load) | -2 (-3) |
| Chores | Stamina | +3 (+4.5 max stamina) | -2 (-3) |
| Habits | Discipline | +4 (+1 parry frame) | -2 (-1 frame at Discipline 1) |
| Study | Intelligence | +4, **no effect in the game yet** | -2, no effect yet |
| None | all six | currency only | -1 each |

| Rank | Buff | Penalty |
|---|---|---|
| Trivial / Easy / Medium / Hard / Demon | 5 / 10 / 20 / 40 / 60 min | 20 / 16 / 10 / 6 / 2 min |

- The same category again adds time, never strength, up to 3 hours. Buffs and penalties have separate timers and can run together. Timers stop in menus, while paused and while the game is closed, and the time left is saved.
- Penalties never take max HP below 80% of what the player's levels give. Shard of Sacrifice still can, as that is its price; a penalty then takes nothing more.
- Death, rest and travel don't end task effects. Reset progress does; tasks and streaks are kept.
- **Streaks**, for regular tasks: due days completed in a row. Each day after the first adds 5% currency and buff time, up to 30%. A streak breaks when a due day is failed by hand or ends uncompleted. Days the task isn't due, and today while still open, don't break it. Changing the task's kind ends it; changing its name, rank, category or schedule doesn't.
- **Old saves:** a category matching a new name is kept, in any upper or lower case. Any other becomes none; the task stays, and its row shows the old text (`was "Garden"`) until you edit the task. Streaks start from the completions since the last miss.
- Shown in the HUD (penalties in red) and the inventory's Stats tab, named after the latest task: "Morning run (Vitality +2)  9:58". The task list shows the streak and, as tooltips, what completing or failing does.
- Dev mode, T menu, Game tab: all task buffs, all task penalties, all timers to 10 s. Turn on F3 before opening the menu.

**Good to know**
- Each missed day gives a penalty, so a week away with several daily tasks can start you near the 3-hour cap.
- An Endurance penalty can push heavy armor into the next load tier: Castle Guard with one Arming Sword (97%) becomes overloaded.
- `tools/balance_sim.py` doesn't model task buffs, penalties or streaks.

**Verified headless:** `tools/test_task_buffs.gd` (new, 72 checks), all seven older `tools/test_*.gd`, `tools/build_level1.py`, `tools/balance_sim.py`.

**Untested by hand:** how the HUD rows, category list and tooltips look, a real midnight rollover, loading your real save, and whether the strengths and times feel right.

### Hand playtest checklist, Tasks 1 to 8

Copy your save file before the first launch: this version rewrites it.

1. **Stats:** level Vitality and Stamina. The bars grow and keep their fill; Strength raises the damage numbers.
2. **Fragment menu:** rest, stage points, cancel, confirm. Try mouse and keyboard. Closing it doesn't attack or roll.
3. **Travel:** find two Fragments and travel both ways, then the Flooded Vault. Check that you appear in a sensible place.
4. **Armor:** compare rolls when light, normal, heavy and overloaded. Check the slots with the mouse.
5. **Consumables:** use each shard and coin. Watch the HUD timers, the golden slash and loot on the floor.
6. **Weapons:** Estoc stab and riposte; Crossbow light, held shot and reload; Hunting Bow through dev mode.
7. **Balance:** the king at level 8 without armor, and at 10 to 12 in the Rusted set. Is the lunge (9) fair? Are the two orcs the hardest phase?
8. **Tasks:** check your old tasks and categories. Complete two in one category (time adds up), fail one, open menus (timers stop), quit and relaunch (time kept). Then dev mode's 10 s button to see them end.

### Choices made by default (please confirm or change)

| Choice | Default | Where |
|---|---|---|
| Shards shipped | All three: Discipline, Sacrifice, Light | `data/items/`, `Items.DEFS` |
| Category mapping | The table above; Study does nothing until Intelligence does | `CATEGORIES` in `autoload/tasks.gd` |
| Crossbow and Estoc | Ramparts north-west tower; library reading hall | Task 6 entry below |
| Armor and necklace spots | East and west grounds, both wings, undercroft, upper floor | Task 4 entry below |
| Fragment names | Courtyard Crossroads, Gatehouse Hall, Royal Antechamber, Flooded Vault | `r.checkpoint(...)` in `tools/build_level1.py` |
| Buff and penalty strength, streak bonus | The numbers above | constants at the top of `autoload/tasks.gd` |
| King's lunge | 9 (8 is the softer option) | Task 7 entry below |

## 2026-12-23: Task 7, economy and difficulty pass (headless-verified, untested by hand)

**Built:** `tools/balance_sim.py` reads the real game numbers and prints currency and level per route, hits to kill, hits survived and each target. `--ref REV` does the same for an older revision. Reasoning and full tables: `docs/balance.md`.

| Changed | Before | After | Why |
|---|---|---|---|
| King's lunge (x3) | 7 | 9 | A level 10 explorer in the Rusted set now survives a combo with 21% HP instead of 39% |
| Orc slam | 7 | 8 | Keeps phase 1 (2 orcs) the hardest part next to the stronger king |
| Faded Coin | 50 | 40 | Critical path + side areas now gives level 12, not 13. The critical path alone gives 8 |

- All six targets are met in the simulation. The cost curve, kill rewards, stats, armor, weapons and task rewards didn't need to change.
- **Please check:** without armor, a level 8 player who dodges none of the king's three lunges now dies (27 damage, 26 HP). Lunge 8 is the softer option: they survive with 2 HP, and the explorer keeps 30%.
- Task 7 mentions 3 orc adds; the fight has 2, and that is what was tuned.

**Verified headless:** all seven `tools/test_*.gd` and `tools/build_level1.py`. `test_consumables.gd` now expects the 40-currency coin.

**Untested by hand:** how the king, the two orcs and the leveling pace feel. The simulation doesn't model dodging, stampedes or the phase 3 fog.

## 2026-12-23: Task 6, Estoc, Crossbow and Hunting Bow (headless-verified, untested by hand)

**Built**

| Weapon | Light | Heavy | Other |
|---|---|---|---|
| Estoc | 2.5 dmg, 2 stamina, 0.28 s, reach 42 px | 6 dmg, 5 stamina, 0.83 s, reach 48 px plus an 18 px step | Riposte x3 (others x2), Strength 50%, weight 4 |
| Crossbow | 9 dmg, 1.5 stamina, 0.35 s | up to 14 dmg, 2.5 stamina, hold 0.6 s | Reload 1.25 s after each shot, Strength 0%, weight 6 |
| Hunting Bow | 3 dmg, 1.5 stamina, 0.52 s | up to 8 dmg, 2.5 stamina, hold 0.8 s | No reload, Strength 25%, weight 3 |

- The estoc's hitbox is a 10 px wide blade straight along the aim, and the stab drawn is that same shape.
- Ranged light: aims at the locked target, else the mouse, then fires. Unlimited ammo, and no blocking with either weapon.
- Ranged heavy: hold the attack button, release to fire. The aim line is thin while charging, thick at full charge, and stops at walls. Letting go early gives a shot between the light and the heavy. It fires by itself 1.5 s past full charge.
- Crossbow reload: starts by itself, 40% walk speed, no attacking or sprinting, with a bar over the player's head. A roll, a hit, an item or a weapon switch interrupts it and it starts over, so swapping weapons doesn't skip it. Leaving the room, resting or respawning does load it.
- Rolling, a hit, death, a weapon swap or opening the inventory cancels a held shot. Its stamina is spent; the crossbow stays loaded.
- Shots fly 240 px. Drunk Goblins lose interest past that, so a longer range would let the player snipe them without a fight.
- Shard of Light adds its 20% to shots and turns them golden. Ripostes work with shots too.
- Swords and bare hands keep their numbers, hitboxes and timing.
- Dev mode: "give all items" gives all three. That is the only way to get the Hunting Bow.

**Where they are (proposals, please review)**

| Weapon | Spot | Position | Why |
|---|---|---|---|
| Crossbow | Ramparts: north-west tower, at the crossbow goblin's post | (-2260, -4320) | Tied to the goblins, and rewards walking the optional west end. Needs the Rampart Key, so it comes late |
| Estoc | Library: reading hall, north-west corner behind the shelves | (-1768, -3880) | Optional area, guarded by a crossbow goblin |

The chief's tent, chapel and library pedestals are still empty, and the undercroft's north-east cell is untouched. G4 on the ground floor (510, -3300) is still a free loot spot.

**Verified headless:** `tools/test_weapons.gd` (new, 89 checks), all six older `tools/test_*.gd`, `tools/build_level1.py`.

**Untested by hand:** mouse aiming and Shift+click hold/release with a real mouse, how the stab, aim line, bolts and reload bar look, whether the reload feels fair, and damage against real groups and the king.

## 2026-12-23: Task 5, consumables, timed buffs and enemy loot (headless-verified, untested by hand)

**Built**
- Five new items, all used from the hotbar (C / G):

| Item | Effect | Time |
|---|---|---|
| Shard of Might (was Shard of Discipline, renamed in playtest 4) | +4 Vitality (+8 max HP), +4 Endurance (+6 equip load) | 60 s |
| Shard of Sacrifice | +8 Strength (+32% sword damage at Strength 1), -3 Vitality (-6 max HP) | 45 s |
| Shard of Light | +20% weapon damage, golden and thicker slash | 45 s |
| Faded Coin | 50 currency | instant |
| Noble's Purse | 200 currency | instant |

- All timed effects, the Stamina Draught included, are now modifiers in `autoload/stats.gd`. Their timers stop in menus, while paused and while the game is closed, and are saved with the time left. Before, the draught kept counting in the inventory and was lost on quitting.
- The same item again restarts its timer and isn't stronger; different items stack. Death and Fragment travel end item buffs. A rest doesn't, as before.
- A hit before the effect lands wastes the item, relics too, as with every other item.
- HUD: name and time left of each running effect, under the currency. The inventory's Stats tab lists them too.
- Enemy loot: each enemy scene has a `drops` table. Loot waits if you leave the room, isn't saved, and vanishes on rest or death.

| Enemy | Faded Coin | Noble's Purse | Shard |
|---|---|---|---|
| Drunk, Crossbow Goblin | 8% | - | - |
| Mutated Goblin | 15% | - | Sacrifice 2.5%, Light 2.5% |
| Mutated Orc | 10% | 5% | Discipline 5% |

- For Task 7: over a full clear (about 3,100 currency) loot adds about 1,050 currency on average, and the placed relics 500 once.
- Dev mode: "give all items" gives three of each new consumable.
- Not built: the throwable (optional in the spec).
- The hotbar has 5 slots and there are now 6 hotbar items. New items take the first free slot; swap them in the inventory.

**Where the pickups are (please review).** All are loot spots already planned in `docs/level1-x10-layout.html`. G4 and the north-west tower are still free, for the Task 6 weapons.

| Pickup | Spot | Position |
|---|---|---|
| Noble's Purse | East grounds: barracks yard, north-east corner | (1800, -2510) |
| Shard of Might | East grounds: orchard, south-east corner | (1910, -340) |
| Faded Coin | West wing: well court, north-west corner | (-1820, -3936) |
| Shard of Sacrifice | Upper floor: room U2 | (400, -3040) |
| Faded Coin | Upper floor: room U3 | (-400, -3300) |
| Shard of Light | Upper floor: room U4 | (400, -3300) |
| Noble's Purse | Library: scriptorium, south-west corner | (-1760, -2720) |
| Shard of Might | Library: map room, south-east corner | (-760, -2720) |

**Verified headless:** `tools/test_consumables.gd` (new), `tools/test_armor.gd`, `tools/test_stats.gd`, `tools/test_fragment_menu.gd`, `tools/test_travel.gd`, `tools/test_level1.gd`, `tools/build_level1.py`. `test_travel.gd` was edited in two places because the player's own boost timer is gone; it checks the same thing.

**Untested by hand:** how the icons, HUD timers, golden slash and loot on the floor look, and whether the buff strengths and drop rates feel right.

## 2026-12-23: Task 4, armor, accessories and equip load (headless-verified, untested by hand)

**Built**
- Four armor slots and the accessory slot, in the inventory menu and the save. Old saves load with empty armor slots.
- Worn armor absorbs a percentage of each hit, after block and parry. Pieces add up, to at most 60%. Damage numbers show the reduced value. Abyssal fog still ignores armor.
- Equip load: armor plus both weapon slots, against Endurance capacity (30 at Endurance 1). The tier table is `LOAD_TIERS` in `autoload/inventory.gd`.

| Tier | Load | Roll | I-frames | Stamina regen | Walk |
|---|---|---|---|---|---|
| Light | under 30% | 92 px | 11 | 2.0/s | normal |
| Normal | under 70% | 77 px (as before) | 11 | 2.0/s | normal |
| Heavy | up to 100% | 58 px | 7 | 1.4/s | normal |
| Overloaded | over 100% | none ("Too heavy") | - | 1.4/s | half speed, no sprint |

- A fresh character is at 10%, so light: **the starting roll is now 20% longer than before**.
- Weights: Rusted Sword 3, Arming Sword 5, bare hands and necklace 0.

| Set | Absorbs (helm / chest / legs / boots) | Weight | At Endurance 1 |
|---|---|---|---|
| Rusted | 4 / 10 / 6 / 4 = 24% | 2 / 5 / 3 / 2 = 12 | normal, even with both swords (67%) |
| Castle Guard | 8 / 18 / 12 / 7 = 45% | 4 / 10 / 6 / 4 = 24 | heavy with one sword (90% or 97%), overloaded with both |

- Silver Necklace: +10% max HP (20 to 22).
- The inventory shows the load, tier and its effect. The Stats tab adds total absorption.
- Dev mode: "give all items" includes the new items, and the F3 readout shows the load tier.
- Not built: poise (optional in the spec).

**Where the pieces are (please review).** None is on the route to the boss. The Rusted pieces and the necklace use loot spots already planned in `docs/level1-x10-layout.html`.

| Piece | Spot | Position |
|---|---|---|
| Rusted Boots | East grounds: stable yard, south-east corner | (1820, -1180) |
| Rusted Helm | West grounds: gardens, south-west corner | (-1860, -1000) |
| Rusted Leggings | West wing: larders by the kitchen, end of the last shelf | (-1824, -2720) |
| Rusted Chestplate | Undercroft: cask hall, north-west corner | (-1824, -3880) |
| Silver Necklace | Upper floor: room U1, behind the orc | (-400, -3040) |
| Castle Guard Helm | East wing: dormitory, between the bunks | (1392, -2784) |
| Castle Guard Boots | East wing: dormitory, north wall | (1584, -3040) |
| Castle Guard Leggings | East wing: dormitory, south-east corner | (1816, -2720) |
| Castle Guard Chestplate | East wing: armory, north-east corner | (1064, -3920) |

**Verified headless:** `tools/test_armor.gd` (new), `tools/test_stats.gd`, `tools/test_fragment_menu.gd`, `tools/test_travel.gd`, `tools/test_level1.gd`, `tools/build_level1.py`.

**Untested by hand:** how the menu, icons and pickups look, mouse clicks on the slots, and how the four tiers feel in a fight.

## 2026-12-23: Task 3, waypoint travel between Fragments (headless-verified, untested by hand)

**Built**
- Resting at a Fragment discovers it (`GameState.discovered_fragments`, saved, cleared by reset progress). Old saves count the Fragment they last rested at as discovered.
- Fragment menu, Travel page: lists the discovered Fragments with the current one marked. Picking one is a rest there: full HP and stamina, world respawned, checkpoint set, saved. A running draught boost ends. The lost-currency drop stays where it is. The menu title is now the Fragment's name.
- 4th Fragment, "Flooded Vault" (`castle_fragment_vault`), at (-1496, -2832) in the undercroft. The spec's spot, about (-1552, -2830), is inside a cask rack, so it stands just east of that rack.
- Names: Courtyard Crossroads, Gatehouse Hall, Royal Antechamber, Flooded Vault. Change them in the `r.checkpoint(...)` calls in `tools/build_level1.py`; the ids are saved, so leave those.
- `tools/build_level1.py` writes `data/fragments.gd`, the table travel uses. It also fails if an id is used twice, or if the player would appear off reachable floor or next to a door.
- `test_room` and `ambush_room` aren't built by that script, so their Fragments aren't in the table: you can rest there and travel away, but not travel to them.
- Dev mode: "unlock all Fragments" on the Travel page. Turn on F3 before resting.
- `levels/castle_undercroft.txt` and `docs/level1-x10-layout.html` show the new Fragment.

**Verified headless:** `tools/test_travel.gd` (new), `tools/test_fragment_menu.gd`, `tools/test_stats.gd`, `tools/test_level1.gd`, `tools/build_level1.py`.

**Untested by hand:** how the Travel page and the vault Fragment look, mouse clicks on the list. No test covers fog gates or an unbeaten boss after travelling; they should start fresh because the scene is loaded again.

## 2026-12-23: Task 2, Fragment menu and level-up screen (headless-verified, untested by hand)

**Built**
- `autoload/fragment_menu.gd` (`FragmentMenu`): E at a Fragment rests as before (heal, respawn the world, save), then opens a menu with Level Up, Travel and Leave. Travel is disabled until Task 3.
- Level Up: + / - stage points on the six attributes. It shows the level, the currency left, the cost of the next level, the staged total, each stat now and after, and the damage of the weapon in hand. You can't stage more than you can afford. Confirm pays, applies the points and saves. Cancel or Esc discards them.
- The game is paused while the menu is open. It works with the mouse, or with arrows / Tab and Enter / Space. Esc goes back a page, then closes.
- The task menu and inventory can't open over it, and an open inventory closes first. If the room changes under it, it closes and unpauses.
- Closing drops buffered input (`player.drop_input()`), so the click or Space that closes the menu doesn't attack or roll.
- HUD: "Lv 3   Currency: 28". The name "Currency" is unchanged.
- Dev mode: "+1000 currency" on the Level Up page. Turn on F3 before resting; it doesn't toggle while the menu is open.
- `tools/setup_project.gd` now lists the `Stats` and `FragmentMenu` autoloads.

**Verified headless:** `tools/test_fragment_menu.gd`, `tools/test_stats.gd`, `tools/test_level1.gd`, `tools/build_level1.py`.

**Untested by hand:** how the menu looks, mouse clicks, and moving between buttons with the arrows.

## 2026-12-23: Task 1, stats and leveling core (headless-verified, untested by hand)

**Built**
- `autoload/stats.gd` (`Stats`): player level, six attributes (all start at 1, one level per point), derived stats, level-up cost, and modifiers (permanent or timed) on any attribute or derived stat. The numbers to tune are in the `DERIVED` table at the top.

| Attribute | Gives | At 1 | Per point | Soft cap | Past it |
|---|---|---|---|---|---|
| Vitality | max HP | 20 | +2 | 15 | +1 |
| Stamina | max stamina | 20 | +1.5 | 15 | +0.75 |
| Strength | damage bonus, times the weapon's `str_scaling` | 0 | +0.08 | 15 | +0.04 |
| Endurance | equip-load capacity (nothing has weight yet) | 30 | +1.5 | 15 | +0.75 |
| Discipline | parry window, frames | 5 | +1 per 4 points | 17 | capped at 9 |
| Intelligence | no effect yet | | | | |

- Level-up cost: `round(80 * 1.15^(L-1))`. Nothing spends currency on levels yet; that is Task 2.
- Weapons have a `str_scaling` field (default 0.5; every current weapon uses it). At Strength 1 damage is unchanged. Debug smite doesn't scale.
- The player's max HP and stamina follow the stats live and keep the same share of the bar. A full bar stays full.
- Modifier timers count in-game time only: they stop while the game is paused or the inventory is open.
- Saved under `"stats"`, running timers included. Old saves start at level 1. Death keeps levels and modifiers; reset progress clears them.
- Inventory: a read-only Stats tab. Weapon stat lines show damage after scaling.
- Dev mode: "+1000 currency" and "+1 to every attribute" (six levels) in the inventory header. F3 shows the parry window.

**Verified headless:** `tools/test_stats.gd`, `tools/test_level1.gd`, `tools/build_level1.py`.

**Untested by hand:** how the Stats tab and dev buttons look, how leveled combat feels, and all balance values.

**Left out:** the optional longer riposte stun from Discipline.
