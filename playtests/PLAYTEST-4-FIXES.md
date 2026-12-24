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

## C. Tuning and placement (done 2026-12-23, headless-verified, untested by hand)

Checks: `tools/test_playtest4.gd` (now 45), `tools/test_armor.gd` and `tools/test_weapons.gd` updated.
`tools/balance_sim.py`: all six targets still met (it doesn't model Health Shards or Endurance leveling).

### C1. Crossbow (player) too strong [tune]
- [x] Light 9 -> 6, held shot 14 -> 10, reload 1.25 -> 1.75 s (105 ticks). The king now takes 17 light / 10 held shots

### C2. Crossbow Goblins lead their shots [tune]
- [x] First pass: full lead over the whole windup. Playtest feedback: in slim hallways it over-predicted into the wall,
      and running to the side then stopping just before the shot dodged it easily (the aim committed up to 110 px ahead)
- [x] Rework (`_turn_aim` / `_shot_point` in `scripts/ai/crossbow_goblin.gd`):
  - The aim line turns toward its target at most `turn_rate` 2.5 rad/s, so a roll or sudden turn can't snap it
  - Lock 0.25 -> 0.18 s: the thick line is the shot. Rolling on it is the sure dodge
  - Lead shots aim where you'll be when the bolt arrives, using your velocity averaged over ~0.25 s (`vel_smoothing`),
    times the locked window plus the bolt's flight only (not the whole windup). Capped at `max_lead` 120 px
  - The prediction stops at the first wall in your path, and if the goblin can't see the led point (a hallway corner,
    a doorframe) it aims straight at you
  - `direct_shot_chance` 0.33: a third of shots aim straight at you, so stopping on the line doesn't beat every shot
  - The aim line is shown only in dev mode (F3). The tells left are the "!", yellow while charging and orange while aiming
  - Bolt speed 260 -> 520 px/s (`bolt_speed`), the player's light crossbow shot
- [x] Headless: a lead shot hits a steady side-walker and misses one who turns back on the lock; a direct shot hits a
      player who stops on the lock and misses one who walks on; a hidden led point falls back to direct; a wall stops the lead
- [ ] Untested by hand: turn rate, lock length and the direct-shot mix. A single lead shot still misses a player who stops
      on the lock (one bolt can't cover both spots at range); the mix is what makes stopping a gamble

### C3. First boss: more Health Shards [tune]
- [x] +2 (3 -> 5): `royal_corridor` CloisterShard (1632, -5024), north-east corner next to the crossbow goblin, inside the
      cloister's aggro zone; `castle_undercroft` PitShard (544, -3488), pit chamber's south-east corner by the east orc
- [ ] Not done: putting the king's lunge back to 8. Try the fight with 5 shards first

### C4. Flooded Vault Fragment out of the water [tune]
- [x] New dry floor `LadderLanding` (192 x 64) at the foot of the mausoleum ladder. The Fragment is at (-1632, -2800) on it, and
      the ladder's arrival spot (-1552, -2790) is now on dry floor too. Same id, so saves and travel keep working

### C5. Armor that feels heavy [tune] [build]
- [x] Equip load at Endurance 1: 30 -> **18**, and **+2.5** per Endurance point (was 1.5; after the soft cap 1.25). At level 1:
      Guard chestplate + leggings + Rusted Sword (19) is Overloaded, the full Guard set (27) 150%, the Rusted set + sword (15) Heavy.
      Guard + one sword is Heavy at Endurance 5 and Normal at Endurance 10
- [x] Heavy tier: walk and sprint 0.85x, roll 0.75x as far **and** 1.25x as long (30 ticks, about 115 px/s instead of 192),
      4 fewer i-frames (as before), +1 stamina a roll (5). Overloaded: half walk, no roll or sprint (as before)
- [x] Guard Chestplate moved from the armory to G3's south-west corner (-520, -3128); its three Mutated Goblins now stand
      between it and both ways in (corridor door east, undercroft stairs north-west)
- Side effect: the sim's explorer build puts no points in Endurance, so their Rusted set + Arming Sword is now Heavy (94%).
  A Rusted-set player needs a few Endurance points to roll normally. Check this feels right in play

---

## D. Decided mechanics to build

### D1. Poise [build]
- From armor only (does not level). Like Dark Souls: more poise means enemies stagger you less.
- [x] `armor_def.gd` `poise`; `Inventory.poise()` sums the worn pieces: Rusted 2/3/2/1 = 8, Guard 4/8/5/3 = 20
- [x] `Hitbox.poise_damage` (default 10); bolts carry their own. The player's meter (`poise_max` / `poise_left`) takes it
      per unguarded hit. While some is left: damage only, no stagger or knockback, the attack/roll/item use keeps going
      (warm flash, a lighter hit shake). The hit that empties it staggers and refills it. Refills after 3 s with no hits
- [x] Numbers rescaled from the plan (goblin 2 vs a Guard set of 20 would have shrugged off nine hits): drunk goblin 10,
      bolt 6, mutated goblin 5 per flurry hit, orc lunge 20, king lunge 30, orc/king slam and stampede 40 (always staggers).
      Guard set: shrugs off one goblin hit. Rusted set: one flurry hit or one bolt
- [x] Armor details and the Stats tab show poise; F3 readout shows `poise left/max`
- [ ] Untested by hand: whether poise is noticeable and the numbers

### D2. Lock-on facing (strafing) [build]
- [x] While locked on and not sprinting, `_facing` points at the target; walking away backs up facing it. Sprinting faces
      the run. Option "Lock-on: face the target while walking" (T menu, Game tab), on by default
- [x] A small notch on the player square shows the facing (it had no front before, so the rule was invisible)
- [x] Rolls with input go along the input; standing rolls toward the target (A5)
- [ ] Untested by hand: the feel

### D3. Moving while attacking [build]
- [x] `weapon_def.attack_move` (default 0.3): melee attacks keep 30% of walk speed for the whole attack (the plan said
      startup/active only; recovery is most of a light attack, so stopping there felt like stopping in place). Shots stay rooted
- [x] `light_lunge` / `heavy_lunge` step-in over the startup. Estoc: 14 / 30 px, `heavy_step` 180 -> 0 (replaced). Stops
      at walls (move_and_slide) and at an enemy's body (`_lunge_room`). The estoc's light thrust now reaches ~66 px
- [x] Parry/riposte and A3 checks still pass
- [ ] Untested by hand: 0.3 move share, step-in lengths; whether other swords want a small step too

### D4. Camera experiments [build] [discuss]
- [x] `scripts/player/player_camera.gd` + `Settings` autoload (`autoload/settings.gd`, saved to `<save>_settings.json`,
      kept on "Reset game progress"). T menu, Game tab, Options:
  - [x] Look-ahead: up to 48 px toward the way you move (at sprint speed)
  - [x] Lock-on framing: 40% of the way to the locked target, at most 96 px
  - [x] Smoothing off / light / heavy, zoom 0.75x / 1x / 1.25x / 1.5x
- [x] Played by hand: both camera options kept. Defaults: look-ahead + lock-on framing + light smoothing, zoom 1x
- Playtest notes: poise barely noticeable (fine for now: stronger armor sets will come); estoc and the other swords feel
  great; lock-on facing works

Headless: `tools/test_playtest4_d.gd` (40 checks).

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

### Section E decisions (design session, 2026-12-23)

**E1. NPCs and ground hints**
- NPCs (3 for now, dialogue only, no voice):
  | NPC | Where | Gives |
  |---|---|---|
  | Emelia | Courtyard Crossroads Fragment; moves to the first boss's entrance (Royal Antechamber) once you've made it there | Vague hints at where things are and what they're for, plus vague lore |
  | Survivor (name TBD) | Gatehouse Hall Fragment | Vague hints about the wings (the east barracks key, the way down from the west wing) |
  | Ronin | Undercroft NE cell, locked in | Freed with a key; tells of the mausoleum ladder; later the merchant after the boss |
- No dying knight on the ramparts: a ground message warns about the king instead. A different NPC may go there later.
- Hints are fairly vague for now. More lore comes later.
- NPCs move after events (reaching the boss's entrance, freeing Ronin), but **never teleport in view**:
  a move takes effect the next time you rest at a Fragment. Resting will later play a screen-covering animation into
  the checkpoint menu, which hides the move.
- Ground messages are **in-world notes** left by earlier adventurers (so real player messages could reuse them later).
- Ronin's Cell Key: in the war camp chief's tent, guarded by the orc, the mutated goblin and a second mutated goblin
  added there. Emelia's crossroads lines vaguely hint at someone useful behind bars and goblins carrying off keys.

**E1 built (2026-12-23, headless-verified, untested by hand):**
- [x] `Story` autoload: NPC spots (moved only on rest / fast travel), heard dialogue; both saved, old saves load with
      everyone at their start. Content in `data/dialogue.gd` (NPCS, LINES, NOTES), **placeholder writing** to rewrite.
- [x] `DialogueBox` autoload: paged box, E turns pages, Esc closes, walking away closes; doesn't pause the game.
- [x] NPC node (`scripts/areas/npc.gd`): placed by the builder at every spot an NPC can stand (`r.npc`), shows only
      at its current spot; solid placeholder body; "E: Talk". Ronin: with the Cell Key, E lifts his cell bars
      (lock id `ronin_cell`, a portcullis) and he thanks you; he leaves the cell at your next rest for the gatehouse hall.
- [x] Ground notes (`scripts/areas/ground_note.gd`, `r.note`): 6 placed (walkway ambush, servants' door, war camp,
      G3 trio, cell corridor, king warning on the ramparts).
- [x] Cell Key item; third chief guard in the war camp.
- Emelia (after review): moves to the first boss's entrance, the Royal Antechamber before the king's fog gate, once
  you've walked into it (a Story flag set by `story_flag_zone.gd`, saved), with lines for that spot.
- Tests: new `tools/test_story.gd` (62 checks); all `tools/test_*.gd` pass.
- Open: Ronin waits in the gatehouse hall after he's freed (no shop yet); the design doc's "merchant after the
  first boss" spot can replace that once the post-boss area exists. The survivor's name ("Hearth-keeper") is a placeholder.

**E2.** Agreed order: enemy hit reactions (flash + small knockback) first, then one new attack per enemy type
(drunk goblin follow-up sweep, mutated goblin leap), then a 2-3 hit light combo for swords; running and roll attacks after.
- [x] Step 1, enemy hit reactions (2026-12-24, headless-verified, untested by hand): the white hit flash already existed;
      added a knockback on every player hit, per weapon (`light_knockback` / `heavy_knockback`: swords 120 / 220 px/s,
      shots 70 / 140), divided by `push_mass` and fading over 0.15 s (goblin ~9 / 16 px, orc a third, king a sixth,
      seated king none). `knockback_mult` per enemy to tune. Test: `tools/test_hit_reactions.gd` (17 checks).
- [x] Step 2, new enemy attacks (2026-12-24, headless-verified, untested by hand), in `drunk_goblin.gd` (both goblins):
      - Drunk Goblin follow-up sweep (`sweep_chance` 0.5): after a lunge, with the player within 52 px, a 0.4 s wide
        orange wind-up ("!") then a spin hitting 30 px around it for 3, then the usual recovery. Hits interrupt the wind-up.
      - Mutated Goblin leap opener (`can_leap`): first sighting at 70-170 px with a clear line: 0.5 s crouch and a
        ring at the player (aims until the last 30%), a 0.45 s leap that ignores hits, a 26 px landing burst for 5
        damage / 20 poise, then recovery. Once per awareness; lands short of walls.
      - After playing: running at or under the leap beat it, and the sweep came too often. The leap now leads the
        player's smoothed velocity (0.8 over crouch + flight, max 80 px), locks in at the last 20% of the crouch, steers
        toward the player at 40 px/s in the air (a roll still clears it), and a player closing within 48 px during the
        crouch gets the flurry instead. Sweep chance 0.5 -> 0.3. Damage numbers felt right.
      - Test: `tools/test_enemy_attacks.gd` (29 checks). The balance sim doesn't model either attack yet.
- [x] Step 3, light combos (2026-12-24, headless-verified, untested by hand): a light press from a light hit's first
      active frame queues the next hit, started `combo_cancel` (6) ticks before the recovery ends. Swords 3 hits
      (backhand second, overhead finisher: x1.5 damage, x1.6 shove, 35° arc, +6 px, +5 startup / +8 recovery, 60 px/s
      step), Estoc 3 (finisher lunge x2, +8 px), bare hands 2 jabs (cancel 4), shots none. A heavy pressed mid-swing is
      held and comes out when the hit recovers (the 8-tick buffer alone dropped it). Slashes now draw across their
      active frames so the sweep direction reads. Weapon details show "Combo 3 hits, finisher x1.5". Exports in
      `weapon_def.gd` (`combo_hits`, `combo_cancel`, `finisher_*`). Test: `tools/test_combos.gd` (44 checks). The
      balance sim still counts single light hits.
- [x] Step 4, running and roll attacks (2026-12-24, headless-verified, untested by hand): light while sprinting (or
      within `run_attack_grace` 4 ticks) = running attack along the run, sliding 150 px/s fading over startup + active
      (~16 px, stops at bodies), x1.3 damage / x1.5 shove / x1.5 stamina, +2 startup / +8 recovery. Light within
      `roll_attack_window` 10 ticks of a roll's end = roll attack, startup -2, +10 px step-in, x1.2. Both open the combo
      as hit 1; shots unchanged; a stagger forgets them. Exports `run_*` / `roll_*` in `weapon_def.gd`. Tests in
      `tools/test_combos.gd` (69 checks in all).
- [x] Step 5, the rest (2026-12-24, headless-verified, untested by hand; the kick's input and the grab's escape were
      asked and got no answer, so the recommended options were built):
      - Charged heavy: holding heavy past the wind-up holds it up to `heavy_charge_frames` 36 ticks, damage / shove
        lerp to `charge_damage_mult` 1.6 / `charge_knockback_mult` 1.4 (`can_charge_heavy`, off for shots).
      - Kick: light while guarding (`kick_*` on the player): 3 stamina, 1 damage, 320 shove, 8/4/18 ticks, a
        `guard_break` hitbox. `Enemy.on_kicked()` hook: goblins reel `kick_stun_time` 0.9 s (not mid-lunge/sweep/leap),
        the crossbow goblin too (breaks its aim); orcs and the king just get shoved.
      - Crossbow goblin shove (`shove_*`): within 30 px in AWARE/REPOSITION/CHARGE/AIM, 0.3 s brace, 26 px burst, 2 dmg,
        300 push, 20-frame stagger, 15 poise, parryable, 2 s cooldown, never from RECOVER.
      - Orc grab (`grab_*`, `can_grab`, off for the king): `grab_chance` 0.35 of close moves, 0.5 s wind-up, 0.15 s
        reach (34 px, 60° cone), unblockable, i-frames slip it; held 1 s then thrown (10 dmg, poise can't hold it);
        whiff = 0.9 s open. The player's `grab()` / `release_grab()`; dying, reset or the orc's death lets go.
      - Test: `tools/test_e2_moves.gd` (42 checks). The balance sim doesn't model these.

**E3.** Agreed: build the sprite layer per actor and the `Sfx` autoload; research free CC0/permissive pixel art packs
(humans, goblins, orcs) and SFX packs and bring a shortlist with licenses. Character size (16 vs 32 px) decided with the shortlist.
- Shortlist (2026-12-24): art 0x72 DungeonTileset II (CC0, 16 px, idle + run only, side-on), Puny Characters (CC0,
  8-dir sword/bow attacks, no goblins), LPC (CC-BY-SA/GPL, 64 px, fullest set), Ninja Adventure (CC0, no goblins/orcs),
  Tiny Swords (custom license, skip). SFX: Kenney Impact Sounds / RPG Audio / Interface Sounds and artisticdude's
  Swishes (all CC0), CC0 ambient loops on OpenGameArt (dungeon, campfire, wind).
- Decided: **0x72 DungeonTileset II at 16 px**; SFX from the Kenney packs (Impact, RPG Audio, Interface) and Swishes. Ambient loops picked later the same day (below).
- Built: the sprite layer (`scripts/combat/actor_art.gd` on each actor's `Sprite` Polygon2D, frames in
  `data/actor_art.gd`, tint shader `assets/shaders/tell_tint.gdshader`). The square is hidden and an animated sprite is
  drawn as a child, so scale/rotation tells, the hit flash, guard tint and i-frame see-through carry over unchanged;
  `sprite.color` tells are mixed into the art (60%) whenever it differs from the scene colour. Idle/run by speed,
  flipped left/right by facing (the player's `_facing`, else movement, else toward the player while aware). Roll
  ghosts copy the current frame. Player = knight, Drunk Goblin = goblin, Crossbow Goblin = goblin + bow, Mutated
  Goblin = masked orc, Mutated Orc = orc warrior x1.5, Fallen Orc King = ogre x1.5. Hitboxes unchanged. The training
  dummy, projectiles and pickups stay polygons. Credits in `assets/CREDITS.md`. Test: `tools/test_actor_art.gd`.
- Built: the `Sfx` autoload (`autoload/sfx.gd`; sounds and their volume/pitch in `data/sfx_sounds.gd`, 30 named
  sounds, 75 files). `Sfx.play(&"name")`, or with a position for enemies and the world (panned, fades with distance).
  Random variant (never the same twice running), pitch jitter, the same sound twice within 30 ms dropped. Hooked up:
  `Feel.impact` plays hit / heavy hit / crit / hurt / armored hurt / block / parry / player death; player light and
  heavy swings, bow and crossbow shots, reload, roll, footsteps (every 26 px), item use, heal; enemy attacks whoosh
  when their hitbox comes on, crossbow goblin shots, enemy deaths; doors, unlocking, the portcullis winch, the ambush
  lever, pickups, reclaiming currency, resting; dialogue open/page/close. Volume option (Off/25/50/75/100%) in the T menu's Game tab (`Settings.sfx_volume`).
  Test: `tools/test_sfx.gd`. Swishes: the shortest 4 are the light swings, the longest 5 heavy, the middle 4 enemies.
- After listening (2026-12-24): menu sounds removed (opening/closing, button clicks, level-up confirm were annoying);
  taking damage changed from the soft thud to a deep punch (also for death). Swings were tried as Kenney knife slices,
  then put back to the Swishes. The rest is fine as a placeholder.
- Built (2026-12-24): the `Ambience` autoload (`autoload/ambience.gd`, beds per area in `data/ambience_loops.gd`, 6
  CC0 files from OpenGameArt). The castle is in daytime: the grounds and courtyard get light wind (no crickets); the
  ramparts stronger wind plus random gusts; indoor rooms the dungeon bed turned well down (about -38 dB overall), the library adds a
  fireplace; the undercroft gets the dungeon bed in full (wind and drips); the orc king arena the dark cavern loop.
  Test rooms are silent. Beds fade over 1.5 s on a scene change, and a bed shared by both rooms keeps running.
  Ambience volume option next to Sound effects (now on their own row in the Game tab). Test: `tools/test_ambience.gd`.

**E4.** Decided: Endurance also speeds up stamina recovery (Stamina already sets capacity). Built: the stamina regen
multiplier gains +3% per Endurance point to 15, +1.5% after (x1.27 at 10, x1.42 at 15); menus list both effects.

**E5.** Agreed: recheck parry ease at the next playtest, after the B and D changes.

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
