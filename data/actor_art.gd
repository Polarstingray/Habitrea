extends RefCounted
## Placeholder character art (playtest 4, E3): frame rects in the 0x72
## DungeonTileset II atlas (CC0, see assets/CREDITS.md). Every animation is
## 4 frames laid out left to right from its first frame. All art faces right.
##
## Used by scripts/combat/actor_art.gd. Keys are the `art` names set on each
## actor's Sprite node.

const ATLAS := "res://assets/sprites/0x72/0x72_DungeonTilesetII_v1.7.png"
const FRAMES := 4

## size = frame size; idle/run = first frame's top-left; hit = a single frame.
const SETS := {
	&"knight_m": {"size": Vector2i(16, 28), "idle": Vector2i(128, 100), "run": Vector2i(192, 100), "hit": Vector2i(256, 100)},
	&"goblin": {"size": Vector2i(16, 16), "idle": Vector2i(368, 40), "run": Vector2i(432, 40)},
	&"masked_orc": {"size": Vector2i(16, 23), "idle": Vector2i(368, 153), "run": Vector2i(432, 153)},
	&"orc_warrior": {"size": Vector2i(16, 23), "idle": Vector2i(368, 177), "run": Vector2i(432, 177)},
	&"ogre": {"size": Vector2i(32, 36), "idle": Vector2i(16, 380), "run": Vector2i(144, 380)},
}

## Held props drawn beside the body (single frames): rect, and the grip point
## relative to the body centre when facing right.
const PROPS := {
	&"bow": {"rect": Rect2i(289, 195, 14, 26), "at": Vector2(7, 1)},
}
