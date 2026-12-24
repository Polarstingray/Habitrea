extends RefCounted
## Named sounds for the Sfx autoload (playtest 4, E3). Placeholder CC0 audio:
## Kenney Impact Sounds / RPG Audio / Interface Sounds and artisticdude's
## Swishes (see assets/CREDITS.md). Files live under DIR.
##
## Each entry: "files" (one is picked at random, never the same twice running),
## "db" (volume), "pitch" (base pitch), "jitter" (random +/- on the pitch).
## Swap or tune entries here without touching the code that plays them.

const DIR := "res://assets/audio/sfx/"

const SOUNDS := {
	# Swings. Swishes: the shortest 4 as light, the longest 5 as heavy, the middle 4 for enemies.
	&"swing_light": {"files": ["swishes/swish-13.wav", "swishes/swish-12.wav", "swishes/swish-2.wav", "swishes/swish-11.wav"], "db": -8.0, "jitter": 0.08},
	&"swing_heavy": {"files": ["swishes/swish-9.wav", "swishes/swish-7.wav", "swishes/swish-3.wav", "swishes/swish-4.wav", "swishes/swish-8.wav"], "db": -6.0, "pitch": 0.85, "jitter": 0.06},
	&"swing_enemy": {"files": ["swishes/swish-1.wav", "swishes/swish-5.wav", "swishes/swish-6.wav", "swishes/swish-10.wav"], "db": -8.0, "pitch": 0.9, "jitter": 0.08},
	# Hits landed by the player, and on the player.
	&"hit": {"files": ["impact/impactPunch_medium_000.ogg", "impact/impactPunch_medium_001.ogg", "impact/impactPunch_medium_002.ogg", "impact/impactPunch_medium_003.ogg", "impact/impactPunch_medium_004.ogg"], "db": -2.0, "jitter": 0.1},
	&"hit_heavy": {"files": ["impact/impactPunch_heavy_000.ogg", "impact/impactPunch_heavy_001.ogg", "impact/impactPunch_heavy_002.ogg", "impact/impactPunch_heavy_003.ogg", "impact/impactPunch_heavy_004.ogg"], "db": 0.0, "jitter": 0.08},
	&"crit": {"files": ["impact/impactPlate_heavy_000.ogg", "impact/impactPlate_heavy_001.ogg", "impact/impactPlate_heavy_002.ogg", "impact/impactPlate_heavy_003.ogg", "impact/impactPlate_heavy_004.ogg"], "db": 0.0, "pitch": 0.8, "jitter": 0.04},
	&"hurt": {"files": ["impact/impactPunch_heavy_000.ogg", "impact/impactPunch_heavy_001.ogg", "impact/impactPunch_heavy_002.ogg", "impact/impactPunch_heavy_003.ogg", "impact/impactPunch_heavy_004.ogg"], "db": 0.0, "pitch": 0.7, "jitter": 0.05},
	&"hurt_armored": {"files": ["impact/impactPlate_medium_000.ogg", "impact/impactPlate_medium_001.ogg", "impact/impactPlate_medium_002.ogg", "impact/impactPlate_medium_003.ogg", "impact/impactPlate_medium_004.ogg"], "db": -3.0, "jitter": 0.06},
	&"block": {"files": ["impact/impactMetal_light_000.ogg", "impact/impactMetal_light_001.ogg", "impact/impactMetal_light_002.ogg", "impact/impactMetal_light_003.ogg", "impact/impactMetal_light_004.ogg"], "db": -3.0, "jitter": 0.08},
	&"parry": {"files": ["impact/impactBell_heavy_000.ogg", "impact/impactBell_heavy_001.ogg", "impact/impactBell_heavy_002.ogg", "impact/impactBell_heavy_003.ogg", "impact/impactBell_heavy_004.ogg"], "db": -2.0, "pitch": 1.1, "jitter": 0.03},
	&"player_death": {"files": ["impact/impactPunch_heavy_000.ogg", "impact/impactPunch_heavy_002.ogg"], "db": 2.0, "pitch": 0.5, "jitter": 0.0},
	&"enemy_death": {"files": ["impact/impactSoft_medium_000.ogg", "impact/impactSoft_medium_001.ogg", "impact/impactSoft_medium_002.ogg", "impact/impactSoft_medium_003.ogg", "impact/impactSoft_medium_004.ogg"], "db": -2.0, "pitch": 0.75, "jitter": 0.08},
	# Movement.
	&"roll": {"files": ["rpg/cloth1.ogg", "rpg/cloth2.ogg", "rpg/cloth3.ogg", "rpg/cloth4.ogg"], "db": -4.0, "jitter": 0.1},
	&"step": {"files": ["impact/footstep_concrete_000.ogg", "impact/footstep_concrete_001.ogg", "impact/footstep_concrete_002.ogg", "impact/footstep_concrete_003.ogg", "impact/footstep_concrete_004.ogg"], "db": -16.0, "jitter": 0.1},
	# Ranged.
	&"shot_bow": {"files": ["swishes/swish-12.wav", "swishes/swish-13.wav"], "db": -8.0, "pitch": 1.5, "jitter": 0.05},
	&"shot_crossbow": {"files": ["rpg/metalLatch.ogg"], "db": -4.0, "jitter": 0.06},
	&"enemy_shot": {"files": ["rpg/metalLatch.ogg"], "db": -4.0, "pitch": 0.85, "jitter": 0.06},
	&"reload": {"files": ["rpg/metalClick.ogg"], "db": -6.0, "jitter": 0.05},
	# Items and the world.
	&"use_item": {"files": ["rpg/handleSmallLeather.ogg", "rpg/handleSmallLeather2.ogg"], "db": -4.0, "jitter": 0.05},
	&"heal": {"files": ["ui/maximize_003.ogg"], "db": -6.0, "jitter": 0.0},
	&"pickup": {"files": ["rpg/handleSmallLeather.ogg", "rpg/handleSmallLeather2.ogg"], "db": -4.0, "pitch": 1.2, "jitter": 0.05},
	&"coins": {"files": ["rpg/handleCoins.ogg", "rpg/handleCoins2.ogg"], "db": -3.0, "jitter": 0.05},
	&"door": {"files": ["rpg/doorOpen_1.ogg", "rpg/doorOpen_2.ogg"], "db": -8.0, "jitter": 0.05},
	&"unlock": {"files": ["rpg/metalLatch.ogg"], "db": -3.0, "pitch": 0.7, "jitter": 0.0},
	&"gate": {"files": ["rpg/creak1.ogg", "rpg/creak2.ogg", "rpg/creak3.ogg"], "db": -3.0, "pitch": 0.7, "jitter": 0.05},
	&"lever": {"files": ["rpg/creak1.ogg", "rpg/creak2.ogg", "rpg/creak3.ogg"], "db": -3.0, "pitch": 1.2, "jitter": 0.05},
	&"rest": {"files": ["ui/bong_001.ogg"], "db": -4.0, "jitter": 0.0},
	# Dialogue.
	&"dialogue_open": {"files": ["rpg/bookOpen.ogg"], "db": -8.0, "jitter": 0.05},
	&"dialogue_page": {"files": ["rpg/bookFlip1.ogg", "rpg/bookFlip2.ogg", "rpg/bookFlip3.ogg"], "db": -10.0, "jitter": 0.05},
	&"dialogue_close": {"files": ["rpg/bookClose.ogg"], "db": -8.0, "jitter": 0.05},
	# Menus are silent (playtest: the clicks were annoying).
}

