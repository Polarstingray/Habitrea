# Playtest 4 fixes

Plan for the notes in `PLAYTEST-4.md` (full Level 1 walkthrough). Suggested branch `playtest-4`.

Tags: **[fix]** bug, **[feel]** feedback/readability, **[tune]** numbers or placement,
**[build]** new mechanic that is already decided, **[discuss]** needs a design session first: no code yet.

Not changed (rated fine): tutorial, east courtyard (keep the Shard of Discipline in the orchard),
castle entrance, waypoints and leveling, Mutated Orc, Drunk Goblins, consumables (needs more players
before tuning), armor damage reduction.

Order: A (bugs) first, then B (readability: you can't tune what you can't see), then C and D.
E is design work with you.

---

## A. Bugs (done 2026-12-23, headless-verified, untested by hand)

New test: `tools/test_playtest4.gd` (17 checks; each fix was confirmed to fail the test without it).

### A1. War camp "invisible walls" [fix]
- Cause: the tents and the chief's tent walls were drawn in `C_CAMP`, the same color as the camp floor. They were
  solid but couldn't be seen.
- [x] Tents get their own canvas color `C_TENT` (no outline: plain contrast reads fine at this zoom; add one later if not)
- [x] The builder checks every solid wall against the floor under it (`check_contrast`, luma gap `MIN_CONTRAST` 0.05) and
      lists offenders under PROBLEMS. It found three more: garden hedges (`C_HEDGE`), library shelves and the undercroft
      cask racks (`C_WOOD`, the two in the flooded vault were nearly invisible on the water). All recolored
- [x] Rebuilt

### A2. Mutated Goblin follows closely but never attacks [fix]
- Cause (reproduced): before a lunge, `_clear_path_to` swept the goblin's whole body all the way to the
  player's centre. With the player near a wall, a goblin-sized body doesn't fit there, so it never attacked
  (up to 147 ticks in range at 1.3 px in a stable stall). Back in the open the sweep passed again.
- [x] `_clear_path_to(target, stop_short)`: attack checks sweep only to where the lunge stops (`lunge_stop_distance`).
      Used by goblins (drunk and mutated) and the orc's heavy/combo/stampede choice
- [x] Headless checks: attacks a player in a stall, against the yard wall and in the open
- [ ] Not done: a stall guard for every enemy (AWARE, in range, no attack for 1.5 s). The cause is fixed; add it if a stall shows up again

### A3. Armory orc can be cheesed from behind a weapon rack [fix]
- Cause: the racks stood 24-40 px off the armory's side walls. The player fit behind them, the orc didn't, and the
  player's swing reached the orc around the rack.
- [x] Racks are flush against the side walls (`castle_east`, x 640 and 1128). The Arming Sword stays in front of the west rack
- [x] The player's melee hitbox only hits a target it can see past world walls (`Hitbox.needs_line_of_sight`: 3 rays,
      centre and 6 px either side, so an exposed edge still counts). Gates count as walls too
- [ ] Not done: enemies repositioning when they can see the player but can't reach them. With the racks fixed and no
      hits through walls, the known cheese is closed. Chapel pews (48 px gaps, chapel orc) are the next spot to check by hand

### A4. Lock-on: the strike goes the wrong way [fix]
- Two causes: (1) move input rewrote `_facing` every tick, even mid-attack; the swing is drawn from `_facing` while the
  hitbox kept the angle from the start, so steering mid-swing drew the slash away from where it hit. (2) The facing was
  fixed at the press, and the target kept moving during the startup.
- [x] An attack keeps its facing until it ends; move input turns the player again afterwards
- [x] While locked on, the wind-up keeps turning toward the target until the first active frame, then commits
- [ ] D2 (always face the locked target while walking) is still to do

### A5. Roll from standing while locked on [fix]
- [x] No move input while locked on: the roll goes toward the target. With input, it goes along the input as before

### A6. Fragment menu closes with E [fix]
- [x] E does what Esc does: backs out of Level Up / Travel, closes the main page. The closing press doesn't rest again
      (the menu pauses the tree, so the Fragment never sees it). `tools/test_fragment_menu.gd` updated

---

## B. Readability (done 2026-12-23, headless-verified, untested by hand)

Checks added to `tools/test_playtest4.gd` (now 37).

### B1. HP and stamina bars grow with their max [feel]
- [x] Bar length = max × 8 px (`PX_PER_HP`, `PX_PER_STAMINA` in `scripts/player/hud.gd`), capped at 420 px. 20 HP = 160 px
- [x] The new length flashes gold for 0.9 s when the max goes up (levels, necklace, buffs)
- [x] `25 / 25` on the HP bar

### B2. Silver Necklace [fix] [tune]
- [x] Flat +5 max HP (decided). It used to be ×1.1, shown as "Max HP +10%"
- [x] Item text already came from the modifiers. Whole numbers now print without ".0" ("Max HP +5", not "+5.0")

### B3. Level-up preview at the Fragment [feel]
- [x] One line explaining the hovered or focused attribute (`Stats.ATTRIBUTE_INFO`), e.g. Endurance: "how much armor and
      weapons you carry before your roll gets short and slow"
- [x] "Equip load 27.0 / 30.0 (Heavy 90%)  →  27.0 / 31.5 (Heavy 86%)" under the weapon line, gold when the staged points
      change the load tier
- [x] Header hint now says "E / Esc to go back"
- [discuss] Should Endurance do more? See E4.

### B4. Task buffs you can actually notice [feel]
- [x] Every new or edited task has to pick a category ("Category..." is refused with a message). No more None
- [x] Old tasks without one still load. They give currency only, with **no** penalty (the -1 to every attribute is gone),
      and are marked "no category" in orange until edited
- [x] Toast at the top of the screen when a buff or penalty starts ("Morning run: Vitality +2 for 10:00", penalties in red).
      Toasts queue in `Stats.pending_toasts` and only show once no menu is open, so buffs from the task menu and from missed
      days at launch are seen when you get back to the game (up to 6 kept)
- [x] Stats tab: buffed attributes in green, penalized ones in red, with the value without the effect ("Max HP 24 ... (Max HP 20 without)");
      timers colored the same way

### B5. Shard of Discipline (now Shard of Might): hard to notice [feel]
- Found: it never touched parrying. By the design doc (§8) and the task list it gives **Vitality +4 and Endurance +4** for 60 s.
  Easier parrying comes from the *Discipline attribute*, not this shard, so the easier parries you noticed weren't from the shard.
- [x] Item buffs say what they do, in their HUD row and Stats tab ("Shard of Discipline (Vitality +4, Endurance +4)  0:58")
      and as a toast when used. The same goes for Shard of Light and the Stamina Draught
- [x] Renamed to **Shard of Might** (decided): it keeps Vitality +4 / Endurance +4, and the Discipline name is free for a
      future item that boosts Discipline. Id `shard_of_might`; old saves migrate (`Items.RENAMED`: owned shards, hotbar,
      a buff still running)

---

## C. Tuning and placement

### C1. Crossbow (player) too strong [tune]
- Now: light 9 dmg / 1.25 s reload, held shot up to 14.
- [ ] Default: light 9 -> 6, held shot 14 -> 10, reload 1.25 -> 1.75 s. Rerun `tools/balance_sim.py`

### C2. Crossbow Goblins lead their shots [tune]
- `scripts/ai/crossbow_goblin.gd`: aim at `player_pos + player_velocity × flight_time × lead_factor`
  (lead_factor ~0.6-0.75, not perfect, so changing direction still dodges)
- [ ] Lead computed when the aim locks (`aim_lock_time`), so the thick aim line shows where the shot goes
- [ ] Roll i-frames and sudden reversals are still the counter; keep a dev toggle to compare lead and no lead

### C3. First boss: more Health Shards [tune]
- [ ] +2 Health Shards (3 -> 5), decided:
  - `royal_corridor`: royal cloister, top-right (north-east) corner next to `CloisterCrossbowB` (1600, -5000),
    about (1630, -5030). Inside the cloister's aggro zone
  - `castle_undercroft`: pit chamber, bottom-right (south-east) corner near the east orc (424, -3560),
    about (540, -3490)
- [ ] Rerun the balance sim; check whether the king's lunge can go back to 8 once there are more heals

### C4. Flooded Vault Fragment out of the water [tune]
- Now at (-1496, -2832), inside the flooded vault.
- [ ] Move it to the dry floor of the mausoleum ladder (`Ladder` floor, x -1600..-1504, y -2752..-2656), clear
      of the rungs and the door. Decided. The ladder's arrival spot (-1552, -2790) is in the water: move it onto
      the dry landing as well, next to the Fragment but not on top of it
- [ ] Keep the old `castle_fragment_vault` id, so saves and waypoints keep working (`_snap_to_checkpoint` handles the move)

### C5. Armor that feels heavy [tune] [build]
- Now: the Heavy tier has `walk: 1.0` (no slowdown), and the full Guard set + Rusted Sword (27 / 30 capacity, 90%)
  is only Heavy at level 1.
- [ ] Load tiers (`autoload/inventory.gd` `LOAD_TIERS`): Normal walk 1.0, Heavy walk 0.85 + sprint 0.85, Overloaded
      walk 0.6. A heavy roll is slower **and** shorter: more `roll_frames`, fewer i-frames, +1 stamina cost
- [ ] Level 1 capacity 30 -> about 18 (decided): the Guard chestplate + leggings with the Rusted Sword (19) already
      overload at level 1, and the full Guard set (27, ~150%) is far too heavy. The Rusted set (15) is Heavy. Endurance
      growth may need to be faster to compensate
- [ ] Move the Guard Chestplate from the armory (`castle_east`) to the far corner of ground-floor room G3
      (`castle_ground`, the room with three Mutated Goblins, x -544..-160, y -3328..-3104). Decided. Far from the
      corridor doorway means the south-west corner, about (-520, -3128). It should be hard to get without dying: the
      goblins stand between the door and the chestplate, so nothing can be grabbed on the run. Check that the
      undercroft stairs (north-west) don't give a free back way in. If they do, move the goblins toward that corner
      as well
- [ ] Rerun the balance sim (the explorer route assumes the Rusted set)

---

## D. Decided mechanics to build

### D1. Poise [build]
- From armor only (does not level). Like Dark Souls: more poise means enemies stagger you less.
- [ ] `armor_def.gd` gets `poise`; total = sum of the equipped pieces (Rusted ~2 per piece, Guard ~5)
- [ ] Enemy attacks get `poise_damage`. The player has a poise meter equal to the total; hits take from it. At 0 the hit
      staggers and the meter refills; otherwise the hit does damage without stagger/knockback. Refills after ~3 s with no hits
- [ ] Stats tab and armor details show poise; F3 shows the meter
- [ ] Starting values: drunk/crossbow goblin 2, mutated goblin 3 per flurry hit, orc slam 12 (always staggers),
      king lunge 8. Full Guard set (~20) shrugs off one goblin hit. Tune in play

### D2. Lock-on facing (strafing) [build]
- [ ] While locked on and not sprinting, `_facing` always points at the target; WASD strafes and backs up while facing it.
      Sprinting faces the run direction (that's how you run away). Decided: locked on = facing the target in every case
      except running. The whole idea needs tuning by feel, so keep it behind a toggle (on by default)
- [ ] Rolls still go along the input direction (A5 covers the standing case)

### D3. Moving while attacking [build]
- Now: `velocity = Vector2.ZERO` during attacks.
- [ ] Per-weapon `attack_move` (fraction of walk during startup/active frames), default ~0.3 for swords: you
      slow down to swing, you don't stop in place
- [ ] Estoc: the thrust carries the body forward, a step-in during startup into the stab (light ~14 px, heavy ~30 px,
      the existing `heavy_step` grows into this). Stops at walls and at the target's body
- [ ] Check that the parry/riposte timing and the armory-type spots don't break (A3)

### D4. Camera experiments [build] [discuss]
- Not clear what's wrong yet, so build switchable options (T menu, Game tab, or F3) and decide after trying them:
  - [ ] Look-ahead: the camera leads slightly toward the move/aim direction
  - [ ] Lock-on framing: the camera centers between the player and the locked target (with a clamp)
  - [ ] Smoothing amount, and a zoom option (1x / 1.25x / 1.5x)
- Then pick the defaults together.

---

## E. For discussion (design session with you, no code yet)

### E1. NPCs and ground hints (the biggest issue: a new player gets lost)
- Engine work that can start now, without content:
  - [ ] Dialogue system: E to talk, paged text box, no voice; per-NPC lines that can change with progress
        (key found, boss beaten), saved "already heard" state
  - [ ] Developer ground messages: a mark on the floor, E reads a short hint (in the spirit of Dark Souls messages,
        written by us). Text in data, placed with `r.message(name, x, y, text)` in the builder
- Content to decide together. Candidate NPC spots and what they'd tell you:
  | Spot | What they explain |
  |---|---|
  | Fragment 1 (Courtyard Crossroads) | Overview: the castle gate north, the grounds east and west, Fragments and resting |
  | Gatehouse Hall Fragment | The wings: the east barracks hold a key; the portcullis only opens from inside |
  | Undercroft NE cell (reserved) | Lore + the mausoleum ladder shortcut to the graveyard |
  | Ramparts / before the cloister | Warning about the king; the winch behind the portcullis |
  | (optional) West grounds chapel | Lore; points at optional loot |
- Ground message candidates: "Try the side door" by the barred servants' door, "Key ahead" at the captain's quarters,
  "Lever behind you" at ambushes, "Fragment nearby" in long stretches, "Danger: three" before mutated trios.
- To decide: how many NPCs (2 may not be enough), where they go, whether they move around as you progress, and their tone.

### E2. Combat variety
Just noting this for now. Ideas to talk through:
- Player: a 2-3 hit light combo per weapon (different arcs, the last hit stronger), sprint attack (Space held + light),
  roll attack (light within a few ticks after a roll), a heavy you can hold to charge for swords, a guard-break kick.
- Enemies: drunk goblin second swing (overhead + sweep), mutated goblin leap opener, crossbow goblin point-blank
  shove when you get close, orc grab. Enemy knockback and hit flash on the player's hits.
- Poise (D1) and moving while attacking (D3) already add some weight.

### E3. Placeholder art and audio
- Aim: get away from colored squares without waiting months for the final pixel art.
- Options to compare: free CC0 / permissive pixel packs with humanoids, goblins and orcs (4-direction walk + attack
  frames), and free CC0 SFX packs (hits, swings, footsteps, UI) plus one ambient loop per area.
- Engine side that can be built in any case: a sprite layer on each actor that swaps in for the Polygon2D but keeps
  the hitboxes, telegraph tints and i-frame transparency; an `Sfx` autoload with named sounds.
- To decide: art style and scale (16 or 32 px characters?), which packs and licenses, and how close they should look to the final art.

### E4. Endurance and attribute roles
- Endurance only raises equip load right now. Should it also give stamina regen or poise? Poise is armor-only
  by your note, so maybe regen.

### E5. Is parrying too easy with Discipline?
- Recheck after B5 and D1 change the numbers.

---

## Decisions (2026-12-23)

1. Flooded Vault Fragment: on the dry floor of the mausoleum ladder (C4).
2. Guard Chestplate: far corner of G3, guarded by its three Mutated Goblins, tough to get without dying (C5).
3. Health Shards +2: royal cloister top-right corner by the crossbow goblin; pit chamber bottom-right corner by the orc (C3).
4. Standing roll while locked on: toward the target. Locked on = facing the target except when running; tune by feel (A5, D2).

Still open with defaults (change them if you like): necklace +5 flat (B2), crossbow numbers (C1), level 1 capacity 24 (C5),
poise numbers (D1). Section E is the design session.

---

## Docs to update when done
- `STATUS.md` (dated entry, "headless-verified, untested by hand") and `docs/STATUS-playable-slice.md` for the
  tuning changes.
- `docs/balance.md` with the new crossbow, capacity and shard numbers (rerun `tools/balance_sim.py`).
- `docs/level1-x10-layout.html` for moved items and the Fragment (camp tent color, chestplate, shards, vault Fragment).
- Design doc (`docs/Habitrea-Design-Final-Draft.md`): poise, lock-on strafing, attack movement, NPC/messages once E1 is settled.
- Tests: new headless checks for A2 (mutated goblin attacks when close), A3 (no hits through walls),
  A6 (E closes the menu), D1 (poise), plus the existing `tools/test_*.gd` and the builder.
