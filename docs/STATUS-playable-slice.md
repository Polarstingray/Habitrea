# Playable slice: status

Newest first. Tasks are in `docs/TASKS-playable-slice.md`.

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
