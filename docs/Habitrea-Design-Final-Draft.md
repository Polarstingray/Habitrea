# Top-Down Souls-like Game Design Document

Dec 20, 2026 · @polar

A 2D top-down action-RPG where real-life habits and goals feed a souls-like’s reward/penalty system. This revision resolves the conflicts and open questions flagged in the first draft review (changelog at the end).

## 1. Vision & Pillars

**Elevator pitch:** A 2D top-down action-RPG where you connect your real-life habits and goals to the game’s reward/penalty system, incentivizing you to complete real-world goals to progress in the game.

**Design pillars**

| Pillar | What it means in practice | What we cut if it conflicts |
| --- | --- | --- |
| Every death teaches | Telegraphed attacks, readable tells, no cheap hits | Flashy one-shot attacks with no tell |
| Real-world goals have in-game consequences | Penalties for failing goals, bonuses for completing goals | *(suggested, unconfirmed)* Harsh, escalating penalties for repeated failure on one task — see Section 4’s penalty-scaling rationale |
| Incentivized exploring | Exploring unlocks areas, finds new stories, acquires new items, etc. | The number of stages may be limited at first |

**Inspirations & comparables**

| Game | What we’re borrowing | What we’re doing differently |
| --- | --- | --- |
| Void Souls | Top-down souls-like, stage progression | Based around real-life habit tracking |
| Habitica | Habit & goal tracking for rewards and penalties | Interactive top-down game |
| Dark Souls | Lock-on combat, stamina roll, bonfires, “souls,” lore- and side-quest-oriented | Top-down, less detailed |

**Definition of done for 0.1.0:** A new player can reach and defeat the first boss using a rusted sword if skilled enough, or an arming sword if not.

## 2. 0.1.0 Scope Definition

**In scope**

- One full playable area, plus a smaller connecting area that opens just after the first boss (\~1.5 areas total)
- One boss encounter
- Core combat: 5 weapons with full movesets (Rusted Sword, Arming Sword, Hunting Bow confirmed; 2 more TBD), dodge roll, stamina
- Checkpoint, death and respawn loop
- Basic progression (leveling and currency)
- Habit tracking and consequence system

**Explicitly out of scope for 0.1.0**

- Multiplayer/co-op (co-op in the future)
- Full itemization / crafting economy
- New Game+ / endgame systems
- Full narrative/dialogue system
- Offhand equipment slot (cut for now)

**Scope flexibility (cutting order):** if time runs short, cut in this order before touching the core loop — first shrink the first area’s footprint, then cut an enemy type (down to a minimum of one per role). Do not cut the boss, the dodge/stamina system, or the habit-tracking loop; those are the pillars.

**Target playtime for the slice:** 13–20 minutes, first clear (tutorial 3–5 min + exploration 5–10 min + boss 5 min — corrected to match the pacing table in Section 9; the original draft’s “5–10 min” line didn’t match its own table).

**Success criteria** *(how you’ll know the slice is working, not just finished)*

- A first-time player dies at least once to the boss and can understand why.
- A first-time player finds at least one shortcut or secret without being told it exists.
- A first-time player can easily input their habits and goals and set up their player class.
- A first-time player discovers a majority of the game mechanics (rolling, light/heavy attacks, etc.).
- A first-time player understands the purpose of a “bonfire” (checkpoint).
- A first-time player understands that completing a task they create has a positive impact in-game.

## 3. Core Gameplay Loop

**Moment-to-moment loop**

1. Explore room/read environment for threats
2. Engage enemy — observe telegraph, choose dodge/block/attack
3. Manage stamina as the limiting resource
4. Clear room → pick up loot/currency
5. Reach next checkpoint or hazard

**Session loop**

1. Mark tasks completed IRL
2. Spawn at last checkpoint
3. Traverse familiar ground — faster than the first time, using learned shortcuts
4. Reach new content / retry a wall — boss or hard room
5. Die or succeed
6. Respawn with knowledge, but without “souls” — the player is better, not just “geared”

**Core tension to preserve:** the player should feel a real incentive to complete their IRL tasks; failing to do so should be avoided. Ultimately, the game is a souls-like — one mistake can mean death, but it should feel fair.

## 4. In Real Life Tasks/Habit Tracking

**Design philosophy:** a player inputs goals, habits, and tasks in their real life. Upon completion, they are rewarded; upon failure they are penalized. The goal is to create an in-game incentive to complete tasks.

**Tasks/Habits**

- Regulars (daily, weekly, monthly recurring tasks)
- Todos (one-time tasks, often by deadline)
- Habits (good habits to reinforce, or bad habits to get rid of)

**Consequences**

- Tasks are ranked by importance (trivial, easy, medium, hard, demon). The higher the rank, the higher the benefit for completing it — but the **lower** the penalty for failing it, and vice versa.
- **Design rationale (confirmed Dec 20):** harder tasks are inherently easier to fail, so stacking a harsh penalty on a task that’s already hard to complete consistently would punish ambition rather than encourage it. The reward curve rewards attempting hard goals; the penalty curve stays forgiving so repeated failure on a demon-rank task doesn’t become needlessly punishing.
- Tasks can be grouped into different categories, each corresponding to a player attribute (see Section 5).
- Benefits include: currency, buffs on stats based on task categories, items.
- Penalties include: temporary blanket stat deductions, stat deductions based on task categories, loss of currency.
- Progressive consequences on streaks.

**Still open:** exact penalty values, escalation curves, and the full task-category-to-attribute mapping are all TBD — tune with playtesting (see Section 14 risks). Whether a penalty should ever be able to make an otherwise-survivable hit lethal is also unresolved.

## 5. Player Character & Combat System

**Player attributes** (confirmed Dec 20)

| Attribute | Governs | Notes |
| --- | --- | --- |
| Vitality | HP pool |  |
| Strength | Likely melee damage scaling | TBD |
| Endurance | Weight load (equip load) and stamina recovery | Stamina regen +3% a point to 15, +1.5% after (decided Dec 23; Stamina already sets capacity) |
| Stamina | Stamina pool |  |
| Discipline | Widens the parry window (perfect-block frames) | The consumable once called “Shard of Discipline” is now the Shard of Might (Section 8); a future item may boost Discipline itself |
| Intelligence | Mana pool / magic power |  |

Task categories (Section 4) are meant to map onto these six attributes; the exact category-to-attribute mapping is still TBD.

**Core stats** *(tuned with playtesting — all values below are starting placeholders, not final)*

| Stat | Starting value | Notes |
| --- | --- | --- |
| Move speed | 5 units/sec |  |
| Roll distance / i-frame window | 5 units / 11 i-frames | A little less than a second per roll, so rolling is a tiny bit faster than running for now |
| Stamina pool | 20 | Rolls decrease stamina slightly more than running for the same amount of time |
| Stamina regen rate | 2/sec (placeholder) | Pauses 3 sec after use |
| HP pool | 20 | Note: “half an HP included” in the original draft — meaning still needs a one-line clarification |

**Attack types**

| Attack | Input | Stamina cost | Use case |
| --- | --- | --- | --- |
| Light attack | LC | 3 | Fast punish, low commitment |
| Heavy attack | Shift+LC | 5 | Serious damage, high risk |
| Ranged | RC | 1.5 | Ranged |
| Special | Q | 5 | Limited uses and different types (AOE, heavy damage, etc.) |

Startup/active/recovery frame data is still TBD for every attack — tune with playtesting.

**Defensive options**

| Option | Properties | Counters |
| --- | --- | --- |
| Dodge roll | 11 frames i-frame, 5 stamina (placeholder) | Telegraphed melee |
| Block | 40% damage reduction, 1 stamina | Unavoidable attacks |
| Perfect block (parry) | 80–100% damage reduction, 1 stamina | Doesn’t work on all attacks |

**Stamina economy rule:** running out of stamina mid-dodge leaves you exposed for a full recovery animation — never spend your last bar on offense.

**Poise (playtest 4)**

- Comes from armor only and does not level. Each piece has a poise value (Rusted set 2/3/2/1 = 8, Guard set 4/8/5/3 = 20).
- The player has a poise meter the size of their armor's total. Each unguarded hit takes its poise damage from the meter.
  While some is left, the hit only does damage: no stagger, no knockback, and your attack, roll or item use keeps going.
  The hit that empties the meter staggers as usual and refills it. The meter also refills after 3 s with no hits.
- Poise damage per hit (placeholders): drunk goblin 10, crossbow bolt 6, mutated goblin 5 per flurry hit, orc lunge 20,
  king lunge 30, orc/king slam and stampede 40 (more than a full Guard set: always staggers).
- A full Guard set shrugs off one goblin hit; the second one staggers.

**Enemy hit reactions (playtest 4, E2)**

- Every landed hit flashes the enemy white and shoves it straight away from the player, fading out over 0.15 s.
- Shove strength is per weapon (`light_knockback` / `heavy_knockback`): swords 120 / 220 px/s, crossbow and bow shots
  70 / 140. Divided by the enemy's weight: a goblin slides about 9 px from a light hit and 16 px from a heavy, an orc a third
  of that, the king a sixth, the seated king and the training dummy not at all. Goblins still stagger on hits; orcs still don't.

**Light combos (playtest 4, E2)**

- Light presses chain: from a light hit's first active frame, a light press queues the next hit, which starts 6 ticks
  before the current recovery would end (bare hands 4). Each hit costs its light stamina; out of stamina, the chain stops.
- Swords (Rusted, Arming): 3 hits. Hits 1 and 2 are the normal light slash, sweeping opposite ways. Hit 3, the finisher,
  is a narrower (35°), longer (+6 px) overhead: x1.5 damage, x1.6 shove, +5 startup, +8 recovery, a small step forward.
- Estoc: thrust, thrust, then a finishing thrust that steps in twice as far (28 px) and reaches +8 px, x1.5 damage.
- Bare hands: 2 jabs, no finisher. Bows and the crossbow: no combo.
- A heavy pressed during a light hit (before the last of the chain) comes out once that hit recovers; the latest press
  wins. A roll still can't cut a swing short. Getting staggered, a heavy, or the chain running out resets it to hit 1.

**Running and roll attacks (playtest 4, E2)**

- Running attack: a light press while sprinting, or within 4 ticks of stopping. It swings along the run (not at the
  cursor or the locked target) and slides forward on the momentum (150 px/s fading out, about 16 px; stops at an
  enemy's body). x1.3 damage, x1.5 shove, x1.5 stamina, +2 startup, +8 recovery.
- Roll attack: a light press within 10 ticks of a roll ending (a press near the roll's end is buffered into it).
  2 ticks quicker, a 10 px step-in (on top of the Estoc's own), x1.2 damage.
- Both are hit 1 of the light combo: hit 2 and the finisher follow as usual. Heavies and shots are unchanged.

**Charged heavy and kick (playtest 4, E2)**

- Charged heavy (melee weapons): still holding heavy when its wind-up ends holds the swing there, charging, for up to
  0.6 s (the player keeps swelling, a flash at full). Releasing swings. Damage and shove grow to x1.6 / x1.4 at full
  charge. A normal click is unchanged.
- Kick: light while guarding. Drops the guard, 3 stamina, 1 damage, a big shove (320 px/s), 8 startup / 4 active / 18
  recovery, a short narrow arc. It's a guard break: goblins reel for 0.9 s (a hit: 0.35 s) unless they're mid-lunge,
  and a crossbow goblin loses its aim; orcs and the king are only shoved. Shield enemies will use the same hook.

**Enemy additions (playtest 4, E2)**

- Crossbow Goblin, point-blank shove: a player within 30 px while it backs off, repositions or lines up a shot gets a
  0.3 s brace ("!", yellow), then a burst around it (26 px): 2 damage, a 300 px/s shove, a stagger, 15 poise. Parryable
  (1 s open). 2 s cooldown; never out of its post-shot recovery.
- Mutated Orc, grab: 35% of its close-range moves. Arms spread wide ("!", yellow) for 0.5 s, then a short reach (34 px,
  in front). Can't be blocked or parried: roll through it or step out of reach. Caught: held 1 s, then thrown for 10
  damage, always staggering. A miss leaves it open for 0.9 s. The Fallen Orc King doesn't grab.

**Lock-on and movement (playtest 4)**

- Locked on = facing the target in every case except sprinting: walking or backing up keeps you facing it, sprinting
  turns you to the run (that's how you run away). A small notch on the player shows the facing. Option, on by default.
- A standing roll while locked on goes toward the target; a roll with input goes along the input.
- You slow down to swing, you don't stop in place: melee attacks keep 30% of walk speed (`attack_move` per weapon). Shots stay rooted.
- The Estoc's thrust carries the body forward: a step-in during the startup (light 14 px, heavy 30 px) that stops at walls
  and at the target's body.

**Progression hooks**

- Stat growth via leveling currency (“souls”) acquired from in-game sources and from completing goals
- Additional weapons, equipment, or movesets unlockable
- New map that shows areas the player has unlocked
- New ability TBD

## 6. Camera, Controls, Feel & Equipment

**Camera behavior**

- Angle: slight perspective tilt, e.g. \~30–45°
- Follow: hard-follow player
- Framing: locked areas aren’t visible; unexplored-but-accessible areas can be seen but obscured by the environment
- Zoom: dynamic, but maximum zoom can’t see a full area
- Playtest 4 options (T menu, Game tab; default: look-ahead, lock-on framing and light smoothing on, 1x): look-ahead toward the way
  you move, lock-on framing (centre between the player and the target, clamped), smoothing (off / light / heavy), zoom
  (0.75x / 1x / 1.25x / 1.5x)

**Input map**

| Action | Keyboard/mouse | Gamepad |
| --- | --- | --- |
| Move | WASD | TBD |
| Light attack | LC | TBD |
| Heavy attack | Shift+LC | TBD |
| Dodge/roll | Space | TBD |
| Block/parry | Shift+RC | TBD |
| Lock-on | R or E | TBD |
| Use item | F or E | TBD |
| Task menu | T | TBD |

**Equipment slots:** 4-piece armor (helm, chest, pants, shoes) + accessory (necklaces, rings later). Offhand slot cut for 0.1.0 — no offhand item needed right now.

**Game feel checklist**

- [ ] Hitstop on landed hits (duration TBD, scales with weapon weight?)
- [ ] Screen shake on heavy hits/boss attacks (subtle, not nauseating)
- [ ] Clear i-frame feedback (visual tell during dodge invincibility)
- [ ] Enemy telegraphs readable at normal play speed, not just in slow-mo review
- [ ] Lock-on behavior defined: auto-switch targets? soft lock? hard lock?
- [ ] Damage numbers/hit-flash/audio cue confirm every landed hit

## 7. Enemy & Boss Design

**Design philosophy:** every attack has a readable tell at least X frames before it hits, and at least one clean counter-window. No enemy attacks without warning.

**Enemy roster (0.1.0)**

| Name | Role | HP tier | Telegraph | Attack pattern | Counter/weakness | Reward |
| --- | --- | --- | --- | --- | --- | --- |
| Drunk Goblin | Teaches basic timing | Low | Wind-up pose, 0.5s; sweep: wide orange crouch, 0.4s | Single lunge attack; 30% of the time, if you're still close, a follow-up spin sweep (30 px around it) | Punish after lunge, but don't greed: roll or step back from the sweep | Small currency |
| Crossbow Goblin | Forces positioning | Low | 1s aim after charge up | 1s aim/0.4s charge up | Block and punish after shot | Small currency (potentially crossbow and/or bolts) |
| Mutated Goblin | Tests stamina management | High | Wind-up pose, 0.3s; leap: deep crouch 0.5s and a ring where it lands | Faster lunge attack with multiple hits lasting 0.3s; opens with a leap (70–170 px) that bursts on landing (26 px, 5 damage, 20 poise), once per sighting; it leads a moving player, steers a little in the air, and answers a rush during the crouch with the flurry | Roll off the ring once it locks in, then punish the landing; wait out the flurry | Medium currency |
| Mutated Orc | Tests attack pattern recognition. The first boss is a stronger version of this mob; weaker versions appear in the next area after the first boss | High | Wind-up pose, 3s; visual (snorting steam) | Wind-up may be a lunge combo or a close heavy; snorting steam = long-distance stampede attack | Dodge the stampede and the combo lunge, then punish; the close heavy can be parried and countered | Medium–large currency and potentially its weapon (a large club) |

**Encounter design (not a separate enemy):** Goblin Gang Ambush is not its own creature — it’s an ambush *encounter* built from the goblin types above. It punishes carelessness: slight visual cues, triggers when the player enters a room, and goblins jump in front of the entrance. Countered by recognizing the attack-and-retreat/AOE pattern and not getting surrounded.

**Minimum roster for 0.1.0:** at least one of each role above (Drunk Goblin, Crossbow Goblin, Mutated Goblin), reused across the Goblin Gang Ambush encounter and other placements rather than built as all-new types, plus the boss’s own Mutated Orc appearance.

### Boss: The Fallen Orc King

- **Theme:** a former king of orcs, mutated by the gas of the abyss
- **Role:** tests attack pattern recognition
- **Arena:** medium arena, skulls and blood
- **What it teaches:** rolling and parrying
- **Fog gate/retry friction:** the 2nd bonfire sits right before the first boss gate, teaching the player to fast travel

**Phases**

| Phase | Trigger | New moves introduced | How tells change |
| --- | --- | --- | --- |
| 1 | Boss is off-field/invulnerable on his throne. Ends when all 3 regular Mutated Orcs he sends are defeated — not an HP threshold | Sends 3 regular mutated orcs to fight first | Sitting on his throne |
| 2 | 100%–30% of his own HP (begins once he engages directly) | Stronger and has more health than a regular mutated orc | Steps up and challenges you |
| 3 | 30%–0% HP | Oozing abyssal AOE damage, stampeding more often | Purple and black haze |

*(Changed Dec 20: Phase 1 is now trigger-based — ends when the adds die — rather than tied to the boss’s own HP, since he isn’t being damaged while the adds are out.)*

**Moveset**

| Move | Telegraph / tell | Punish window | Damage/stagger |
| --- | --- | --- | --- |
| Lunge combo | Lunging position | 1s after combo finishes | Full combo kills a starter-geared player, but they can roll out of it |
| Close Heavy | Raises club to slam | 1s after the club hits | Knocks the player back and staggers them for 0.5s |
| Abyssal Fog AOE | Purple and black haze | none | 3s in abyssal fog debuffs the player’s vision |
| Phase-3-only | same | Slightly longer punish window | same |

## 8. Death, Checkpoints, Progression & Itemization

**Checkpoint system (your bonfire-equivalent):** named “Fragments of Light.” On rest: fully heals, restocks “estus” consumables, respawns regular enemies, saves the game, lets you level up stats. Placement rule: generally in new areas and at difficulty spikes.

**Death penalty:** on death, the player loses all currency drops and the spot is marked. Recovery rule: one chance to reclaim it by returning to the death spot; lost permanently on a second death. What the player keeps regardless: levels, gear, map knowledge.

**Progression/leveling:** currency comes from completing IRL tasks, killing enemies, and exploration. Currency buys stat levels and items. Cost curve increases per level (tune with playtesting).

**Itemization scope for 0.1.0**

**Weapons — 5 with full movesets:** Rusted Sword (starting weapon), Arming Sword, Hunting Bow, + 2 more TBD. *(Remaining 10-weapon long-term pool: Dagger, Estoc, Spear, Halberd, Crossbow, Magic Wand, Flintlock Pistol.)*

**Consumables — 3 for 0.1.0, Health Shard mandatory:**

- Health Shard — heals a portion of health, refilled at bonfires *(mandatory)*
- - 2 more TBD, chosen from: Shard of Might (temporarily boosts endurance and vitality; formerly “Shard of Discipline”), Shard of Sacrifice (temporarily boosts strength while debuffing vitality), Shard of Magic (temporarily boosts mana), Shard of Light (temporarily deals lightning damage from weapon), Shard of the Abyss (temporarily deals abyssal damage — wielder takes it too after a few hits)

**Equipment — 5 pieces, no offhand for now:**

- Rusted Helm
- Rusted Chestplate
- Rusted Leggings
- Rusted Boots
- Silver Necklace

## 9. Level Design & Narrative — First Area

**Layout goals**

- Interconnected loops — at least one shortcut that reopens a path back to a checkpoint
- Verticality/depth readable from a top-down camera: shadows, stairs, layered sprites, minimap
- At least one moment of “I remember this place” — a landmark visible from multiple paths

**Beat sheet / critical path**

1. Tutorial beat — safe space, teaches movement, tutorial is first task
2. First enemy encounter — teaches core combat loop
3. First checkpoint
4. Introduces second enemy type / environmental hazard
5. Mid-level landmark/shortcut unlock
6. Pre-boss checkpoint + fog gate
7. Boss encounter

**Pacing table**

| Beat | Threat/content | Purpose | Est. playtime |
| --- | --- | --- | --- |
| 1 | Tutorial | Teach movement, task system | 3–5 min |
| 2 | Area exploration | Teach combat with low level mobs | 5–10 min |
| 3 | Boss fight | Unlocks more areas | 5 min |

Total: 13–20 min — confirmed as the real target (see Section 2).

**Secrets & optional content budget:** 1 hidden shortcut, 2 hidden items, 1 NPC encounter

### World premise

The human realm “Habaritt,” one of the four realms of this world, was cut off by the Great Hero Haberon. A thousand years later the world is still dealing with the after-effects, but if not for the Great Hero, humans, elves, and beastfolk would still be under the Demon Lord’s enslavement. You are an adventurer who must find a way across the realms to slay the demon lord and free the world.

**Narrative delivery method for 0.1.0:** environmental storytelling (item placement, ruined structures, visual history), item/weapon flavor text, minimal NPC dialogue (no branching, no voice acting required). Cutscenes are flagged as likely cut for 0.1.0.

**Key NPCs for 0.1.0**

| Name | Role | Location | What they offer |
| --- | --- | --- | --- |
| Emelia | Lore-giver | 1st checkpoint (Courtyard Crossroads), later the first boss's entrance (Royal Antechamber) once you reach it | Tells you of this world, the “abyss,” the 4 sides of the world, etc. — somewhat vague; vague hints at where to go and why |
| Survivor (placeholder name “Hearth-keeper”) | Guide | Gatehouse Hall checkpoint | Vague hints about the castle wings; new lines once you hold the Rampart Key |
| Ronin | Prisoner, then merchant | Locked in the undercroft cells; once freed, the Gatehouse Hall for now (after 1st boss later) | Freed with the Cell Key from the goblin war camp chief's tent (the optional NPC encounter); tells of the mausoleum ladder; then basic weapons, consumables, equipment, some lore if asked (no shop yet) |

**NPC and hint rules (decided Dec 23, playtest 4):** dialogue only, paged text, no voice; first talk plays all lines, later talks a short reminder; lines change with progress. NPCs move after events but never in view: a move takes effect at your next rest at a checkpoint (resting will cover the screen with an animation into the checkpoint menu). Hints stay fairly vague for 0.1.0; more lore later. **Ground messages** are in-world notes left by earlier adventurers, written by us for now (e.g. a warning about the king on the ramparts), so real player messages could reuse them later.

**Tone & themes:** bleak but not hopeless. The people of this world have undergone hardship far worse, but their situation was not to be envied. Prosperity in this world was rare, but many still make the best of what they have.

## 10. UI/UX, Art & Audio Direction

**HUD elements:** health bar, stamina bar, currency counter, equipped item/weapon indicator, lock-on reticle/target indicator, minimap (after Boss 1, potentially cut from 0.1.0), boss health bar (appears on engagement).

**Menus needed for 0.1.0:** pause menu, task menu, settings (video, audio, controls), inventory/equipment, map (if minimap is in scope), death/respawn screen.

**Accessibility baseline**

- Remappable controls
- Telegraphs distinguishable without relying on color alone
- Readable default font size, UI scale option
- Option to reduce screen shake/flashing effects

### Art direction

- **Palette:** moody grim world, often cloudy but very saturated with sunlight in certain parts of the map (tune with playtesting)
- **Silhouette readability:** enemies and interactables must read clearly from a top-down camera at play distance (tune with playtesting)
- **Lighting approach:** dynamic lighting
- **Placeholder (until final art):** 0x72 DungeonTileset II characters (CC0, 16 px, side-on idle/run); see `assets/CREDITS.md`

**References:** Dark Souls 1–3 (mood and palette), Terraria (similar theme, a little more grim)

### Audio direction

- **Music approach:** adaptive layers that build in combat / ambient and sparse, building tension — fully composed per-area
- **SFX priority order:** combat feedback (hits, dodges, stamina) first, then ambience, then UI
- **Audio cues as gameplay info:** tune on playtesting (placeholder: every enemy attack whooshes when it comes out)

## 11. Technical Requirements & Platform

- **Engine:** Godot (confirmed Dec 20)
- **Target platform(s):** PC (Linux, Windows), maybe mobile down the line
- **Performance target:** resolution/frame rate/reference hardware — TBD
- **Save system:** autosave on checkpoint rest, single save slot (multiple in future); persists position, stats, world state (doors opened, enemies cleared), currency, tasks

**Must-have engineering systems for 0.1.0** *(the unglamorous stuff everything else depends on)*

- Task consequence system (bonuses/penalties tied to task completion — see Section 4)
- Enemy AI state machine (idle/aware/attack/stagger/dead)
- Hitbox/hurtbox system with frame-accurate active windows
- Input buffering (so inputs during recovery frames aren’t dropped)
- Save/load system
- Checkpoint & respawn logic (enemy reset, player reset, world-state persistence)
- Basic animation state machine driven by the combat system, not the other way around
- Input remapping support

## 12. Content Checklist for 0.1.0

- [ ] Player character controller (movement, dodge, lock-on)
- [ ] 5 weapons with full moveset
- [ ] 3 consumables (Health Shard mandatory)
- [ ] 5 pieces of equipment (no offhand)
- [ ] 3 enemy types, fully implemented (AI, animation, hitboxes) — Drunk Goblin, Crossbow Goblin, Mutated Goblin
- [ ] 1 boss, fully implemented (phases, arena, intro) — The Fallen Orc King (incl. Mutated Orc adds)
- [ ] 1.5 playable areas, grey-boxed then prop assets
- [ ] Checkpoint system
- [ ] Death/respawn loop
- [ ] Progression system (leveling and currency)
- [ ] Core HUD (health, stamina, currency)
- [ ] Main menu
- [ ] Settings menu
- [ ] Task menu
- [ ] Pause menu
- [ ] Temp music (likely cut)
- [ ] Core combat SFX set (hits, dodges, stamina depletion, death)
- [ ] Save/load system
- [ ] Credits screen (cheap, easy to forget)

*(Changed Dec 20: enemy count corrected from “4” to 3 named trash types + the boss, since Goblin Gang Ambush is an encounter, not a new creature; consumables corrected from 6 designed down to 3 for 0.1.0; weapons footnoted as 5-with-full-moveset out of a 10-weapon long-term pool.)*

## 13. Milestones & Schedule (TBD)

| Milestone | Target week | Exit criteria |
| --- | --- | --- |
| Grey-box playable loop | Week 1 | One room, one enemy, dodge/attack/die/respawn all work |
| Core combat feel pass | Week 1 | Hitstop, i-frames, telegraphs all tuned and feel good |
| Full enemy roster implemented | Week 2 | All enemy types from Section 7 in and tuned |
| Boss implemented | Week 3 | Boss fully fightable start to finish, all phases |
| Area art pass | Week 4 | First area fully art-passed with generic assets for now, not grey-box |
| UI/UX pass | Week 4 | All menus from Section 10 functional |
| Audio pass | Week 5 | Temp music and generic SFX for now |
| Polish & bug pass | Week 5 | Known blocking bugs fixed, feel pass on everything |
| 0.1.0 playtest build | Week 5 | Section 2 success criteria hold up in an outside playtest |

*As a first Godot project with no existing assets, this 5-week schedule is tight — if Week 1’s grey-box loop takes meaningfully longer than planned, that’s the signal to invoke the scope-flexibility cutting order in Section 2 rather than compress later weeks.*

## 14. Risks & Open Questions

**Open decisions**

- Engine/tech stack finalized? **Yes — Godot** (confirmed Dec 20)
- Co-op is off the table for 0.1.0 but will be implemented in the future
- Art style and music still being explored
- Combat feel benchmark: Death’s Door
- Task manager benchmark: Habitica

**Risk table**

| Risk | Likelihood | Impact | Mitigation |
| --- | --- | --- | --- |
| Combat doesn’t feel good even when “complete” | TBD | High — undermines every pillar | Playtest the grey-box loop early and often; budget time to re-tune, not just re-skin |
| Scope creep past 0.1.0 definition | TBD | High — slice never ships | Revisit Section 2 weekly; cut rather than extend deadlines |
| Boss takes longer than any other single feature | TBD | Medium | Start boss moveset prototyping in parallel with first-area grey-box |

**Still open — resolve during playtesting, not on paper**

- Exact frame data (startup/active/recovery for each attack), stamina regen rate, and most other placeholder numbers throughout Sections 5–7
- Which 2 of the 10 weapons round out the 5 full-moveset set for 0.1.0
- Which 2 consumables join Health Shard for 0.1.0
- What the Discipline attribute actually governs
- What “half an HP included” means for the HP pool (Section 5) — needs a one-line clarification
- Exact task-category-to-attribute mapping, and how many task categories exist
- Pillar 2’s “what we cut if it conflicts” cell (Section 1) — a value is suggested there but unconfirmed
- Whether task-failure penalties should ever be able to make an otherwise-survivable hit lethal, or should always cap below that line

## Changelog

**Dec 23, 2026 — playtest 4**

- Poise added (armor only, a meter that absorbs stagger), lock-on facing except while sprinting, moving while attacking,
  Estoc step-in, camera options to experiment with

**Dec 23, 2026 — playtest 4 design session (section E)**

- NPCs: Emelia (crossroads, later the first boss's entrance), a survivor at the gatehouse, Ronin as a prisoner freed with a key; NPCs move only across a rest; ground messages are in-world notes; hints vague for now
- Enemy hit reactions: player hits shove enemies back (per weapon, less for heavy enemies)
- New enemy attacks: Drunk Goblin follow-up sweep, Mutated Goblin leap opener
- Endurance also speeds up stamina recovery; Ronin's Cell Key in the war camp chief's tent (built: Story and DialogueBox autoloads, NPC spots, ground notes)
- Combat variety order: enemy hit reactions, new enemy attacks, sword light combos
- Placeholder art/audio: sprite layer + Sfx autoload, CC0 pack shortlist to come

**Dec 24, 2026 — placeholder art (E3)**

- Placeholder characters from 0x72 DungeonTileset II (CC0, 16 px) drawn over each actor; attack tells still shown by shape (scale) and a colour mix; credits in `assets/CREDITS.md`
- Placeholder sound effects (Kenney CC0 packs + Swishes) through an `Sfx` autoload: combat first (hits, blocks, parries, swings, enemy attack whooshes), then movement and the world; menus silent; SFX volume option
- Placeholder ambience per area (CC0, OpenGameArt) through an `Ambience` autoload: daytime wind outside, gusts on the ramparts, a near-silent dungeon hum indoors with a fireplace in the library, the full dungeon bed in the undercroft, a cavern bed in the boss arena; Ambience volume option

**Dec 20, 2026 — first conflict-resolution pass**

- Playtime target corrected to 13–20 min to match the pacing table (was 5–10 min)
- Scope confirmed at \~1.5 playable areas (first area + small post-boss area), not 1
- Consumables cut from 6 designed down to 3 for 0.1.0, Health Shard mandatory
- Weapons footnoted: 5 need full movesets for 0.1.0, out of a 10-weapon long-term pool (Rusted Sword, Arming Sword, Hunting Bow confirmed; 2 more TBD)
- Goblin Gang Ambush reclassified from “enemy type” to “encounter design” using existing goblins
- Boss Phase 1 changed from an HP-threshold trigger to an add-death trigger
- Player attribute list added: Vitality, Strength, Endurance, Stamina, Discipline, Intelligence
- Task-penalty design rationale clarified: higher-rank tasks get higher reward but lower penalty, intentionally, so ambition on hard goals isn’t punished
- Offhand equipment slot cut for 0.1.0
- Engine confirmed as Godot
- Scope-flexibility cutting order added (shrink area → cut enemy types → never cut the boss/core loop)
