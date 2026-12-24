# Playtest 3 fixes

Work list for the requests in `PLAYTEST-3.md`. Branch `playtest-3` (off `playtest-2`).

Not changed (rated fine or deferred): sprint/roll speed and cost, stamina draught,
parry window, orc slam, mutated goblin crits, phase 1 difficulty, lever retries (future).

## A. Walk speed
- [x] Walk 128 -> 68 px/s (beats 55-60 mobs, loses to mutated goblin 70 and king 73)
- [x] Slow-walk mults keep their old feel: heal/drink 0.55 (~37 px/s), block 0.75 (~51 px/s)
- [x] Follow-up: 68 too slow. Walk 96; goblins drunk 84, crossbow 76, mutated 100; lever run kept ~72 px/s; heal 0.4, block 0.6

## B. Forgiving roll release
- [x] A Space release rolls unless the hold actually sprinted for `sprint_hold_frames` ticks
      (holding while standing, attacking, staggered or in hitstop no longer eats the roll)
- [x] A dodge released at the end of a stagger survives it
- [x] F3 readout shows the Space hold and sprint ticks

## C. King anchored on the throne
- [x] Seated king doesn't move from separation; orcs and the player are pushed off him instead
- [x] After rise() he separates normally
