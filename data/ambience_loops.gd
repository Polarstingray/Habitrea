extends RefCounted
## Ambient beds per area (playtest 4, E3), played by autoload/ambience.gd.
## All CC0 from OpenGameArt; see assets/CREDITS.md. The castle is in daytime,
## so the grounds have wind only (no crickets). Indoors gets the dungeon bed
## turned well down, so rooms aren't dead silent; the undercroft gets it in full.

const DIR := "res://assets/audio/ambience/"

## Loops. "files" with more than one entry are gusts: one-shots played at
## random gaps of gap.x..gap.y seconds, not a seamless loop.
const LOOPS := {
	&"wind": {"files": ["wind_whoosh_loop.ogg"]},
	&"gusts": {"files": ["wind_ignasd.ogg", "wind_ignasd_2.ogg"], "gap": Vector2(4.0, 11.0)},
	&"hum": {"files": ["dungeon_ambient.ogg"]},
	&"fire": {"files": ["fireplace_loop.ogg"]},
	&"cavern": {"files": ["dark_cavern_ambient_002.ogg"]},
}

const INDOOR := {&"hum": -8.0}

## Scene file name (no extension) -> {loop: volume_db}. Scenes not listed
## (test rooms) are silent. The files are quiet (wind about -30 dB average,
## gusts -37), so most need boosting: these aim for about -24 dB outdoors,
## -38 indoors, -26 in the undercroft, against sound effects at -17 to -28.
const AREAS := {
	&"castle_courtyard": {&"wind": 6.0},
	&"east_grounds": {&"wind": 6.0},
	&"west_grounds": {&"wind": 6.0},
	&"castle_ramparts": {&"wind": 10.0, &"gusts": 14.0},
	&"castle_ground": INDOOR,
	&"castle_west": INDOOR,
	&"castle_east": INDOOR,
	&"castle_upper": INDOOR,
	&"royal_corridor": INDOOR,
	&"castle_library": {&"hum": -8.0, &"fire": 2.0},
	&"castle_undercroft": {&"hum": 3.0},
	&"orc_king_arena": {&"cavern": -8.0},
}
