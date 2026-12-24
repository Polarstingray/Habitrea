# Balance: Level 1 and the Fallen Orc King

Tuned 2026-12-23 (Task 7) with `python3 tools/balance_sim.py`, which reads the real numbers from the repo. All of this comes from the simulation. Nobody has played it with these numbers yet.

## What changed

| Number | Where | Before | After |
|---|---|---|---|
| Fallen Orc King lunge damage (x3 in a combo) | `scenes/enemies/fallen_orc_king.tscn` | 7 | 9 |
| Mutated Orc slam damage | `scripts/ai/mutated_orc.gd` | 7 | 8 |
| Faded Coin value | `data/items/faded_coin.tres` | 50 | 40 |

## Targets

| Target | Before | After |
|---|---|---|
| Critical path, Rusted Sword, no armor: very hard but possible | Met. Level 9, 26 HP, a full combo leaves 5 | Met. Level 8, 26 HP, survives any 2 hits, **a full combo kills** (27), 31 light hits to kill him |
| Explorer in the Rusted set survives one lunge combo with a sliver | **Not met**: 39% HP left at level 10 | Met: 5.5 of 26 HP left (21%) at levels 8 and 10, 7.5 of 28 (27%) at level 12 |
| Explorer with the Arming Sword: phase 2 in about 15 light hits | Met: 17 / 16 / 16 at levels 8 / 10 / 12 | Same |
| Explorer level is about 8 to 12 | **Not met**: critical path + side areas gives 13 | Met: 12, and the critical path alone gives 8 |
| Phase 1 is the hardest part | Met: 1.26 times phase 2 | Met: 1.15 times |
| A day of medium tasks is worth 1 or 2 levels early on | Met: 125 currency, 1 level at each of levels 1 to 4 | Same |

## Why

- **King's lunge, 7 to 9.** Levels and armor had made the combo mild: a level 10 explorer in the Rusted set kept 39% HP. The combo has to do about 20 after armor to leave a sliver. No armor or HP change gets there alone: the Rusted set would have to drop from 24% to about 7%, or Vitality would have to be worth almost nothing. This is one number.
  - **The cost:** without armor the combo now does 27 against 26 HP, so a level 8 player who dodges none of the three lunges dies. Rolling one of them is enough to live.
  - **The softer option is 8.** The unarmored player then survives with 2 HP, and the explorer keeps 7.8 of 26 (30%), just over the 25% this pass counts as a sliver. Try it first if the fight feels unfair.
- **Orc slam, 7 to 8.** The stronger king cut phase 1's lead over phase 2 from 1.26 to 1.08, too thin for such a rough measure. Now it is 1.15. Orc HP is unchanged, as the task asked. The slam is the slow move you can parry. At level 1 (20 HP), and at level 10 with no armor or the Rusted set, the player survives as many slams as before. This applies to every orc in the level.
- **Faded Coin, 50 to 40.** Clearing the side areas gave level 13. Random drops were a quarter of all income, and most of that was coins, so the coin is the smallest cut that works. Kill rewards stay as they are.

**Left alone:** the cost curve `round(80 x 1.15^(L-1))`, kill rewards, stat gains, armor values, weapons, enemy HP and task rewards. No target needed them.

## Assumptions

They are constants at the top of the script.

- **Critical path:** tutorial, gate plaza, outer bailey, great hall, guard room, drill yard (ambush), captain's quarters (Rampart Key), the upper floor's north ring, the gatehouse and east wall walk, cloister. The Arming Sword's armory is a side room.
- **Side areas** are the other rooms of those scenes. **Full clear** adds both grounds, the west wing, library and undercroft.
- Every enemy dies once, drops are averaged, placed relics are used, and all currency goes into levels before the boss. Repeat kills after a rest add to that, and lost currency takes away from it.
- Points go to Vitality, Strength, Stamina in turn.
- A sliver is at most 25% of max HP at level 10. "About 15" hits is 14 to 16. A day is 5 medium tasks.
- **Phase pressure** is enemy HP times damage thrown per second, averaged over slam and combo. It leaves out stampedes, the phase 3 fog, and how much harder two orcs at once are to dodge.

## Watch in the playtest

- The side-area route is only about 18 currency short of level 13, so lucky drops will tip it over. A full clear still gives level 17.
- Pieces of the Rusted set are all in optional scenes, so a player who has the full set has probably cleared more than the side-area route.
- The boss fight has 2 orc adds, not the 3 that Task 7 mentions. The simulation uses the 2 in the game.
- Castle Guard with the Arming Sword leaves 43% after a combo at level 10, at the price of a heavy load (97%).

## Simulation: after

#### Currency per route, each enemy killed once, before the boss

| Route | Drunk/Crossbow/Mutated/Orc | Kills | Placed relics | Drops (average) | Total | Level, kills only | Level |
|---|---|---|---|---|---|---|---|
| critical path | 24/13/7/6 | 845 | 0 | 244 | 1089 | 7 | **8** |
| critical + side areas | 49/22/18/12 | 1760 | 40 | 503 | 2303 | 11 | **12** |
| full clear | 98/43/39/18 | 3285 | 480 | 937 | 4702 | 15 | **17** |

#### Rewards, HP and level cost

| Enemy | HP | Currency | Average drop |
|---|---|---|---|
| drunk_goblin | 9 | 10 | 3.2 |
| crossbow_goblin | 7 | 10 | 3.2 |
| mutated_goblin | 24 | 25 | 6 |
| mutated_orc | 45 | 50 | 14 |
| fallen_orc_king | 100 | 500 | 0 |

Level-up cost: L1 80, L2 92, L3 106, L4 122, L5 140, L8 213, L10 281, L12 372, L15 566

#### Hits to kill at level 8 (vitality 4, strength 3, stamina 3), light / heavy

| Weapon | Damage | drunk_goblin | crossbow_goblin | mutated_goblin | mutated_orc | fallen_orc_king |
|---|---|---|---|---|---|---|
| rusted_sword | 3.24 / 6.48 | 3 / 2 | 3 / 2 | 8 / 4 | 14 / 7 | 31 / 16 |
| arming_sword | 4.32 / 8.64 | 3 / 2 | 2 / 1 | 6 / 3 | 11 / 6 | 24 / 12 |
| estoc | 2.7 / 6.48 | 4 / 2 | 3 / 2 | 9 / 4 | 17 / 7 | 38 / 16 |
| crossbow | 9 / 14 | 1 / 1 | 1 / 1 | 3 / 2 | 5 / 4 | 12 / 8 |
| hunting_bow | 3.12 / 8.32 | 3 / 2 | 3 / 1 | 8 / 3 | 15 / 6 | 33 / 13 |

#### Hits to kill at level 10 (vitality 4, strength 4, stamina 4), light / heavy

| Weapon | Damage | drunk_goblin | crossbow_goblin | mutated_goblin | mutated_orc | fallen_orc_king |
|---|---|---|---|---|---|---|
| rusted_sword | 3.36 / 6.72 | 3 / 2 | 3 / 2 | 8 / 4 | 14 / 7 | 30 / 15 |
| arming_sword | 4.48 / 8.96 | 3 / 2 | 2 / 1 | 6 / 3 | 11 / 6 | 23 / 12 |
| estoc | 2.8 / 6.72 | 4 / 2 | 3 / 2 | 9 / 4 | 17 / 7 | 36 / 15 |
| crossbow | 9 / 14 | 1 / 1 | 1 / 1 | 3 / 2 | 5 / 4 | 12 / 8 |
| hunting_bow | 3.18 / 8.48 | 3 / 2 | 3 / 1 | 8 / 3 | 15 / 6 | 32 / 12 |

#### Hits to kill at level 12 (vitality 5, strength 5, stamina 4), light / heavy

| Weapon | Damage | drunk_goblin | crossbow_goblin | mutated_goblin | mutated_orc | fallen_orc_king |
|---|---|---|---|---|---|---|
| rusted_sword | 3.48 / 6.96 | 3 / 2 | 3 / 2 | 7 / 4 | 13 / 7 | 29 / 15 |
| arming_sword | 4.64 / 9.28 | 2 / 1 | 2 / 1 | 6 / 3 | 10 / 5 | 22 / 11 |
| estoc | 2.9 / 6.96 | 4 / 2 | 3 / 2 | 9 / 4 | 16 / 7 | 35 / 15 |
| crossbow | 9 / 14 | 1 / 1 | 1 / 1 | 3 / 2 | 5 / 4 | 12 / 8 |
| hunting_bow | 3.24 / 8.64 | 3 / 2 | 3 / 1 | 8 / 3 | 14 / 6 | 31 / 12 |

#### Hits to kill at level 17 (vitality 7, strength 6, stamina 6), light / heavy

| Weapon | Damage | drunk_goblin | crossbow_goblin | mutated_goblin | mutated_orc | fallen_orc_king |
|---|---|---|---|---|---|---|
| rusted_sword | 3.6 / 7.2 | 3 / 2 | 2 / 1 | 7 / 4 | 13 / 7 | 28 / 14 |
| arming_sword | 4.8 / 9.6 | 2 / 1 | 2 / 1 | 5 / 3 | 10 / 5 | 21 / 11 |
| estoc | 3 / 7.2 | 3 / 2 | 3 / 1 | 8 / 4 | 15 / 7 | 34 / 14 |
| crossbow | 9 / 14 | 1 / 1 | 1 / 1 | 3 / 2 | 5 / 4 | 12 / 8 |
| hunting_bow | 3.3 / 8.8 | 3 / 2 | 3 / 1 | 8 / 3 | 14 / 6 | 31 / 12 |

#### What the king does to the player: damage, hits survived

| Level | Max HP | Armor | Slam | Lunge | Stampede | Full combo from full HP |
|---|---|---|---|---|---|---|
| 8 | 26 | no armor (0%) | 9, 2 | 9, 2 | 8, 3 | 27, dead |
| 8 | 26 | Rusted set (24%) | 6.84, 3 | 6.84, 3 | 6.08, 4 | 20.52, left 5.48 (21%) |
| 8 | 26 | Castle Guard (45%) | 4.95, 5 | 4.95, 5 | 4.4, 5 | 14.85, left 11.15 (43%) |
| 10 | 26 | no armor (0%) | 9, 2 | 9, 2 | 8, 3 | 27, dead |
| 10 | 26 | Rusted set (24%) | 6.84, 3 | 6.84, 3 | 6.08, 4 | 20.52, left 5.48 (21%) |
| 10 | 26 | Castle Guard (45%) | 4.95, 5 | 4.95, 5 | 4.4, 5 | 14.85, left 11.15 (43%) |
| 12 | 28 | no armor (0%) | 9, 3 | 9, 3 | 8, 3 | 27, left 1 (4%) |
| 12 | 28 | Rusted set (24%) | 6.84, 4 | 6.84, 4 | 6.08, 4 | 20.52, left 7.48 (27%) |
| 12 | 28 | Castle Guard (45%) | 4.95, 5 | 4.95, 5 | 4.4, 6 | 14.85, left 13.15 (47%) |
| 17 | 32 | no armor (0%) | 9, 3 | 9, 3 | 8, 3 | 27, left 5 (16%) |
| 17 | 32 | Rusted set (24%) | 6.84, 4 | 6.84, 4 | 6.08, 5 | 20.52, left 11.48 (36%) |
| 17 | 32 | Castle Guard (45%) | 4.95, 6 | 4.95, 6 | 4.4, 7 | 14.85, left 17.15 (54%) |

#### What the orc does to the player: damage, hits survived

| Level | Max HP | Armor | Slam | Lunge | Stampede | Full combo from full HP |
|---|---|---|---|---|---|---|
| 8 | 26 | no armor (0%) | 8, 3 | 4, 6 | 6, 4 | 12, left 14 (54%) |
| 8 | 26 | Rusted set (24%) | 6.08, 4 | 3.04, 8 | 4.56, 5 | 9.12, left 16.88 (65%) |
| 8 | 26 | Castle Guard (45%) | 4.4, 5 | 2.2, 11 | 3.3, 7 | 6.6, left 19.4 (75%) |
| 10 | 26 | no armor (0%) | 8, 3 | 4, 6 | 6, 4 | 12, left 14 (54%) |
| 10 | 26 | Rusted set (24%) | 6.08, 4 | 3.04, 8 | 4.56, 5 | 9.12, left 16.88 (65%) |
| 10 | 26 | Castle Guard (45%) | 4.4, 5 | 2.2, 11 | 3.3, 7 | 6.6, left 19.4 (75%) |
| 12 | 28 | no armor (0%) | 8, 3 | 4, 6 | 6, 4 | 12, left 16 (57%) |
| 12 | 28 | Rusted set (24%) | 6.08, 4 | 3.04, 9 | 4.56, 6 | 9.12, left 18.88 (67%) |
| 12 | 28 | Castle Guard (45%) | 4.4, 6 | 2.2, 12 | 3.3, 8 | 6.6, left 21.4 (76%) |
| 17 | 32 | no armor (0%) | 8, 3 | 4, 7 | 6, 5 | 12, left 20 (62%) |
| 17 | 32 | Rusted set (24%) | 6.08, 5 | 3.04, 10 | 4.56, 7 | 9.12, left 22.88 (72%) |
| 17 | 32 | Castle Guard (45%) | 4.4, 7 | 2.2, 14 | 3.3, 9 | 6.6, left 25.4 (79%) |

#### Equip load at Endurance 1

| Armor | Weapons | Load | Tier |
|---|---|---|---|
| no armor | arming_sword | 17% | Light |
| no armor | arming_sword + rusted_sword | 27% | Light |
| Rusted set | arming_sword | 57% | Normal |
| Rusted set | arming_sword + rusted_sword | 67% | Normal |
| Castle Guard | arming_sword | 97% | Heavy |
| Castle Guard | arming_sword + rusted_sword | 107% | Overloaded |

#### Boss phase pressure (HP to cut through x damage thrown per second)

| Phase 1 (2 orcs) | Phase 2 | Phase 3, no fog | Phase 1 / phase 2 |
|---|---|---|---|
| 623 | 542 | 205 | 1.15 |

#### Targets

| Target | Result | Simulation |
|---|---|---|
| Critical path, Rusted Sword, no armor: very hard but possible | MET | L8: 26 HP. Survives any 2 hits (worst 9). A full combo does 27, leaves 0. King takes 31 light hits |
| Explorer, Rusted set: survives one lunge combo with a sliver (at most 25% at L10, alive at L8 to L12) | MET | L8 5.48 of 26 HP left (21%); L10 5.48 of 26 HP left (21%); L12 7.48 of 28 HP left (27%) |
| Explorer, Arming Sword: phase 2 in about 15 light hits (14 to 16 at L10) | MET | L8 17, L10 16, L12 16 |
| Explorer level 8 to 12 is what critical path + side areas gives | MET | L12 |
| Phase 1 is the hardest part | MET | pressure 623, then 542 and 205 |
| A day of 5 medium tasks = 1 or 2 levels early on | MET | 125 currency: +1 at L1, +1 at L2, +1 at L3, +1 at L4 |

## Simulation: before

From `python3 tools/balance_sim.py --ref ea32446`.

#### Currency per route, each enemy killed once, before the boss

| Route | Drunk/Crossbow/Mutated/Orc | Kills | Placed relics | Drops (average) | Total | Level, kills only | Level |
|---|---|---|---|---|---|---|---|
| critical path | 24/13/7/6 | 845 | 0 | 290 | 1136 | 7 | **9** |
| critical + side areas | 49/22/18/12 | 1760 | 50 | 599 | 2409 | 11 | **13** |
| full clear | 98/43/39/18 | 3285 | 500 | 1126 | 4912 | 15 | **17** |

#### Rewards, HP and level cost

| Enemy | HP | Currency | Average drop |
|---|---|---|---|
| drunk_goblin | 9 | 10 | 4 |
| crossbow_goblin | 7 | 10 | 4 |
| mutated_goblin | 24 | 25 | 7.5 |
| mutated_orc | 45 | 50 | 15 |
| fallen_orc_king | 100 | 500 | 0 |

Level-up cost: L1 80, L2 92, L3 106, L4 122, L5 140, L8 213, L10 281, L12 372, L15 566

#### Hits to kill at level 9 (vitality 4, strength 4, stamina 3), light / heavy

| Weapon | Damage | drunk_goblin | crossbow_goblin | mutated_goblin | mutated_orc | fallen_orc_king |
|---|---|---|---|---|---|---|
| rusted_sword | 3.36 / 6.72 | 3 / 2 | 3 / 2 | 8 / 4 | 14 / 7 | 30 / 15 |
| arming_sword | 4.48 / 8.96 | 3 / 2 | 2 / 1 | 6 / 3 | 11 / 6 | 23 / 12 |
| estoc | 2.8 / 6.72 | 4 / 2 | 3 / 2 | 9 / 4 | 17 / 7 | 36 / 15 |
| crossbow | 9 / 14 | 1 / 1 | 1 / 1 | 3 / 2 | 5 / 4 | 12 / 8 |
| hunting_bow | 3.18 / 8.48 | 3 / 2 | 3 / 1 | 8 / 3 | 15 / 6 | 32 / 12 |

#### Hits to kill at level 10 (vitality 4, strength 4, stamina 4), light / heavy

| Weapon | Damage | drunk_goblin | crossbow_goblin | mutated_goblin | mutated_orc | fallen_orc_king |
|---|---|---|---|---|---|---|
| rusted_sword | 3.36 / 6.72 | 3 / 2 | 3 / 2 | 8 / 4 | 14 / 7 | 30 / 15 |
| arming_sword | 4.48 / 8.96 | 3 / 2 | 2 / 1 | 6 / 3 | 11 / 6 | 23 / 12 |
| estoc | 2.8 / 6.72 | 4 / 2 | 3 / 2 | 9 / 4 | 17 / 7 | 36 / 15 |
| crossbow | 9 / 14 | 1 / 1 | 1 / 1 | 3 / 2 | 5 / 4 | 12 / 8 |
| hunting_bow | 3.18 / 8.48 | 3 / 2 | 3 / 1 | 8 / 3 | 15 / 6 | 32 / 12 |

#### Hits to kill at level 13 (vitality 5, strength 5, stamina 5), light / heavy

| Weapon | Damage | drunk_goblin | crossbow_goblin | mutated_goblin | mutated_orc | fallen_orc_king |
|---|---|---|---|---|---|---|
| rusted_sword | 3.48 / 6.96 | 3 / 2 | 3 / 2 | 7 / 4 | 13 / 7 | 29 / 15 |
| arming_sword | 4.64 / 9.28 | 2 / 1 | 2 / 1 | 6 / 3 | 10 / 5 | 22 / 11 |
| estoc | 2.9 / 6.96 | 4 / 2 | 3 / 2 | 9 / 4 | 16 / 7 | 35 / 15 |
| crossbow | 9 / 14 | 1 / 1 | 1 / 1 | 3 / 2 | 5 / 4 | 12 / 8 |
| hunting_bow | 3.24 / 8.64 | 3 / 2 | 3 / 1 | 8 / 3 | 14 / 6 | 31 / 12 |

#### Hits to kill at level 17 (vitality 7, strength 6, stamina 6), light / heavy

| Weapon | Damage | drunk_goblin | crossbow_goblin | mutated_goblin | mutated_orc | fallen_orc_king |
|---|---|---|---|---|---|---|
| rusted_sword | 3.6 / 7.2 | 3 / 2 | 2 / 1 | 7 / 4 | 13 / 7 | 28 / 14 |
| arming_sword | 4.8 / 9.6 | 2 / 1 | 2 / 1 | 5 / 3 | 10 / 5 | 21 / 11 |
| estoc | 3 / 7.2 | 3 / 2 | 3 / 1 | 8 / 4 | 15 / 7 | 34 / 14 |
| crossbow | 9 / 14 | 1 / 1 | 1 / 1 | 3 / 2 | 5 / 4 | 12 / 8 |
| hunting_bow | 3.3 / 8.8 | 3 / 2 | 3 / 1 | 8 / 3 | 14 / 6 | 31 / 12 |

#### What the king does to the player: damage, hits survived

| Level | Max HP | Armor | Slam | Lunge | Stampede | Full combo from full HP |
|---|---|---|---|---|---|---|
| 9 | 26 | no armor (0%) | 9, 2 | 7, 3 | 8, 3 | 21, left 5 (19%) |
| 9 | 26 | Rusted set (24%) | 6.84, 3 | 5.32, 4 | 6.08, 4 | 15.96, left 10.04 (39%) |
| 9 | 26 | Castle Guard (45%) | 4.95, 5 | 3.85, 6 | 4.4, 5 | 11.55, left 14.45 (56%) |
| 10 | 26 | no armor (0%) | 9, 2 | 7, 3 | 8, 3 | 21, left 5 (19%) |
| 10 | 26 | Rusted set (24%) | 6.84, 3 | 5.32, 4 | 6.08, 4 | 15.96, left 10.04 (39%) |
| 10 | 26 | Castle Guard (45%) | 4.95, 5 | 3.85, 6 | 4.4, 5 | 11.55, left 14.45 (56%) |
| 13 | 28 | no armor (0%) | 9, 3 | 7, 3 | 8, 3 | 21, left 7 (25%) |
| 13 | 28 | Rusted set (24%) | 6.84, 4 | 5.32, 5 | 6.08, 4 | 15.96, left 12.04 (43%) |
| 13 | 28 | Castle Guard (45%) | 4.95, 5 | 3.85, 7 | 4.4, 6 | 11.55, left 16.45 (59%) |
| 17 | 32 | no armor (0%) | 9, 3 | 7, 4 | 8, 3 | 21, left 11 (34%) |
| 17 | 32 | Rusted set (24%) | 6.84, 4 | 5.32, 6 | 6.08, 5 | 15.96, left 16.04 (50%) |
| 17 | 32 | Castle Guard (45%) | 4.95, 6 | 3.85, 8 | 4.4, 7 | 11.55, left 20.45 (64%) |

#### What the orc does to the player: damage, hits survived

| Level | Max HP | Armor | Slam | Lunge | Stampede | Full combo from full HP |
|---|---|---|---|---|---|---|
| 9 | 26 | no armor (0%) | 7, 3 | 4, 6 | 6, 4 | 12, left 14 (54%) |
| 9 | 26 | Rusted set (24%) | 5.32, 4 | 3.04, 8 | 4.56, 5 | 9.12, left 16.88 (65%) |
| 9 | 26 | Castle Guard (45%) | 3.85, 6 | 2.2, 11 | 3.3, 7 | 6.6, left 19.4 (75%) |
| 10 | 26 | no armor (0%) | 7, 3 | 4, 6 | 6, 4 | 12, left 14 (54%) |
| 10 | 26 | Rusted set (24%) | 5.32, 4 | 3.04, 8 | 4.56, 5 | 9.12, left 16.88 (65%) |
| 10 | 26 | Castle Guard (45%) | 3.85, 6 | 2.2, 11 | 3.3, 7 | 6.6, left 19.4 (75%) |
| 13 | 28 | no armor (0%) | 7, 3 | 4, 6 | 6, 4 | 12, left 16 (57%) |
| 13 | 28 | Rusted set (24%) | 5.32, 5 | 3.04, 9 | 4.56, 6 | 9.12, left 18.88 (67%) |
| 13 | 28 | Castle Guard (45%) | 3.85, 7 | 2.2, 12 | 3.3, 8 | 6.6, left 21.4 (76%) |
| 17 | 32 | no armor (0%) | 7, 4 | 4, 7 | 6, 5 | 12, left 20 (62%) |
| 17 | 32 | Rusted set (24%) | 5.32, 6 | 3.04, 10 | 4.56, 7 | 9.12, left 22.88 (72%) |
| 17 | 32 | Castle Guard (45%) | 3.85, 8 | 2.2, 14 | 3.3, 9 | 6.6, left 25.4 (79%) |

#### Equip load at Endurance 1

| Armor | Weapons | Load | Tier |
|---|---|---|---|
| no armor | arming_sword | 17% | Light |
| no armor | arming_sword + rusted_sword | 27% | Light |
| Rusted set | arming_sword | 57% | Normal |
| Rusted set | arming_sword + rusted_sword | 67% | Normal |
| Castle Guard | arming_sword | 97% | Heavy |
| Castle Guard | arming_sword + rusted_sword | 107% | Overloaded |

#### Boss phase pressure (HP to cut through x damage thrown per second)

| Phase 1 (2 orcs) | Phase 2 | Phase 3, no fog | Phase 1 / phase 2 |
|---|---|---|---|
| 584 | 463 | 174 | 1.26 |

#### Targets

| Target | Result | Simulation |
|---|---|---|
| Critical path, Rusted Sword, no armor: very hard but possible | MET | L9: 26 HP. Survives any 2 hits (worst 9). A full combo does 21, leaves 5. King takes 30 light hits |
| Explorer, Rusted set: survives one lunge combo with a sliver (at most 25% at L10, alive at L8 to L12) | **NOT MET** | L8 10.04 of 26 HP left (39%); L10 10.04 of 26 HP left (39%); L12 12.04 of 28 HP left (43%) |
| Explorer, Arming Sword: phase 2 in about 15 light hits (14 to 16 at L10) | MET | L8 17, L10 16, L12 16 |
| Explorer level 8 to 12 is what critical path + side areas gives | **NOT MET** | L13 |
| Phase 1 is the hardest part | MET | pressure 584, then 463 and 174 |
| A day of 5 medium tasks = 1 or 2 levels early on | MET | 125 currency: +1 at L1, +1 at L2, +1 at L3, +1 at L4 |

## Playtest 4 changes (2026-12-23)

| Changed | Before | After | Why |
|---|---|---|---|
| Crossbow light / held / reload | 9 / 14 / 1.25 s | 6 / 10 / 1.75 s | Too strong in playtest 4 |
| Equip load at Endurance 1 | 30 | 18 | Guard chestplate + leggings should already overload a level 1 player |
| Equip load per Endurance point | 1.5 (0.75 past 15) | 2.5 (1.25 past 15) | So investing in Endurance makes the heavy sets wearable mid-game |
| Stamina regen per Endurance point (design session) | none | +3% (+1.5% past 15) | Endurance also helps stamina recovery: x1.27 at 10, x1.42 at 15; draughts multiply on top |
| Heavy tier | roll 0.75x, walk 1.0 | roll 0.75x and 1.25x as long, walk and sprint 0.85x, +1 stamina a roll | Heavy armor has to feel heavy |
| Health Shards in Level 1 | 3 | 5 | The first boss was too hard for a new player |

All six targets above are still met. The simulation doesn't model Health Shards or Endurance leveling. Its explorer build
(no Endurance) is now Heavy in the Rusted set with the Arming Sword (94%), so a Rusted-set explorer needs a few points in Endurance.


### Poise (playtest 4, D1)

Armor poise adds up into a meter; each unguarded hit takes its poise damage, and the hit that empties it staggers.
Refills after 3 s with no hits.

| Armor | Poise | | Attack | Poise damage |
|---|---|---|---|---|
| Rusted helm / chest / legs / boots | 2 / 3 / 2 / 1 (8) | | Drunk goblin | 10 |
| Guard helm / chest / legs / boots | 4 / 8 / 5 / 3 (20) | | Crossbow bolt | 6 |
| | | | Mutated goblin, per flurry hit | 5 |
| | | | Orc lunge / king lunge | 20 / 30 |
| | | | Orc or king slam, stampede | 40 |

Full Guard set: shrugs off one goblin hit, three flurry hits or three bolts. Full Rusted set: one flurry hit or one bolt.
The plan's first numbers (goblin 2, Guard set ~20) would have shrugged off nine goblin hits, so poise damage was scaled up.
The balance simulation doesn't model stagger.
