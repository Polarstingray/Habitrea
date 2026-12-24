extends RefCounted
## NPC dialogue and ground notes (playtest 4 design session). PLACEHOLDER
## WRITING: rewrite freely, the ids are what the code and save use.
##
## NPCS: id -> {name, color (placeholder body), start (spot at a new game),
##   moves: [{to: spot, when: {...}}]}. Moves are checked only when the player
##   rests or fast travels (autoload/story.gd), so an NPC never vanishes in
##   view; the last move whose conditions hold wins.
## LINES: id -> [entries]. The first entry whose `when` holds is used. The
##   first talk plays all `pages`; once heard (saved by entry id), talking
##   again gives just the `reminder`.
## NOTES: in-world notes on the ground, left by earlier adventurers. The level
##   builder places them by id (tools/build_level1.py, r.note).
##
## Conditions (`when`), all must hold:
##   spot: StringName          the NPC stands at this spot
##   flag: StringName          the player has reached that place (story_flag_zone.gd)
##   fragment: StringName      that Fragment has been rested at
##   item: StringName          the player has the item
##   no_item: StringName       the player doesn't have it
##   door: String              that lock id is open (GameState.opened_doors)
##   no_door: String           that lock id is still shut
##   boss: StringName          that boss is beaten

const NPCS := {
	&"emelia": {
		"name": "Emelia",
		"color": Color(0.62, 0.7, 0.85),
		"start": &"crossroads",
		# Playtest 4: once you've made it to the castle entrance (the outer bailey), she waits there.
		"moves": [{"to": &"castle_gate", "when": {"flag": &"castle_entrance"}}],
	},
	&"survivor": {
		"name": "Hearth-keeper",
		"color": Color(0.72, 0.58, 0.4),
		"start": &"gatehouse",
		"moves": [],
	},
	&"ronin": {
		"name": "Ronin",
		"color": Color(0.55, 0.5, 0.42),
		"start": &"cell",
		"moves": [{"to": &"gatehouse", "when": {"door": "ronin_cell"}}],
	},
}

const LINES := {
	&"emelia": [
		{"id": "emelia_gate_after_king", "when": {"spot": &"castle_gate", "boss": &"fallen_orc_king"},
			"pages": [
				"So the king is dead. The castle is quieter for it.",
				"Quiet isn't the same as safe. Remember that, wherever you go next.",
			],
			"reminder": "Quiet isn't the same as safe."},
		{"id": "emelia_gate", "when": {"spot": &"castle_gate"},
			"pages": [
				"You made it to the gate. Good. I thought I'd wait somewhere nearer the walls.",
				"Haberon sealed this realm a thousand years ago. Some call it mercy. The ones left inside call it something else.",
				"The way up is shut. Whoever held this keep kept its keys close... closer to their soldiers than their throne.",
				"And if the fog ever rises from below, don't go looking for where it comes from. Not yet.",
			],
			"reminder": "The keep's keys were never far from the soldiers who guarded it."},
		{"id": "emelia_crossroads", "when": {"spot": &"crossroads"},
			"pages": [
				"Another one come to the castle. Few walk out again, but you have the look of someone who won't be told.",
				"That light is a Fragment. Rest by it and the dead stand back up... but so do you. Remember where they are.",
				"The keep lies north. Its gates aren't the problem any more. What waits inside them is.",
				"They say someone useful was dragged in when the castle fell, and kept alive behind bars. Goblins carry off anything that shines. Keys too, I'd think.",
			],
			"reminder": "Rest by the light. The keep is north. And goblins carry off anything that shines."},
	],
	&"survivor": [
		{"id": "survivor_after_king", "when": {"boss": &"fallen_orc_king"},
			"pages": ["The king... truly? Then I'll keep this fire lit a while longer."],
			"reminder": "I'll keep the fire lit."},
		{"id": "survivor_key", "when": {"item": &"rampart_key"},
			"pages": [
				"That's the captain's key. Then he's... well.",
				"The door it opens is on the floor above. The north wall. Mind the wind up there.",
			],
			"reminder": "The north wall's door is upstairs."},
		{"id": "survivor", "when": {},
			"pages": [
				"Don't... oh. You're not one of them. Forgive me. I kept the fires in this hall, once.",
				"West were the kitchens. There are stairs down from there to places I won't go.",
				"East were the barracks. The captain never let his keys out of his sight. He's dead now, I'd wager, but I doubt he let go of them.",
			],
			"reminder": "East for the captain's keys. West and down if you've no sense."},
	],
	&"ronin": [
		{"id": "ronin_gatehouse", "when": {"spot": &"gatehouse"},
			"pages": [
				"Told you I'd find you. No stock yet, the goblins saw to that. Give me time.",
				"When I've wares again, you'll get a fair price. Fairer than most, anyway.",
			],
			"reminder": "No stock yet. Give me time."},
		{"id": "ronin_freed", "when": {"door": "ronin_cell"},
			"pages": [
				"Free. Gods. I owe you, friend.",
				"Find me by a fire upstairs once I've got my legs back. I'll have wares, in time.",
				"And here's one for free: past the flooded vault there's a ladder. Comes up in the graveyard. Saves the walk.",
			],
			"reminder": "Go on. I'll catch up once I can stand properly."},
		{"id": "ronin_locked", "when": {},
			"pages": [
				"Ha. A visitor. Don't suppose you brought the key? No? Then stare through the bars all you like.",
				"Name's Ronin. I sold things, before. Good things. Get me out and you'll find I remember my friends.",
				"The brutes who threw me in took the key back with them. Wherever goblins go to brag.",
			],
			"reminder": "The key, friend. Find where the goblins brag."},
	],
}

const NOTES := {
	&"servants_door": "Barred from within. Whoever's inside isn't letting anyone in this way.",
	&"walkway_lever": "They came from both sides. There was a lever.",
	&"war_camp": "Their chief sleeps on his treasures. Don't wake him without friends.",
	&"g3_trio": "Three of them in there. Don't go in tired.",
	&"cell_corridor": "Someone in the last cell still talks. To the rats, mostly.",
	&"king_warning": "He charges the moment you back away. Don't run in a straight line.",
}
