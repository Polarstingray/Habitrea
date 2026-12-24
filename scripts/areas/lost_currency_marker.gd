extends Area2D
## Marks where the player died with their currency. Walk over it to reclaim.
## Polls overlaps (not body_entered) so it still works if the player
## respawns on top of it. The distance check guards against the physics
## server's one-frame-stale overlap list right after a respawn teleport.

const RECLAIM_RADIUS := 20.0

func _physics_process(_delta: float) -> void:
	for b in get_overlapping_bodies():
		if b.is_in_group(&"player") and not b.dead \
				and b.global_position.distance_to(global_position) <= RECLAIM_RADIUS:
			GameState.reclaim_currency()
			Sfx.play(&"coins")
			queue_free()
			return
