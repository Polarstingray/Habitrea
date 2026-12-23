# Playable slice: status

Newest first. Tasks are in `docs/TASKS-playable-slice.md`.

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
