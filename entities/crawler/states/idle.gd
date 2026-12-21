extends CrawlerState


func enter(_previous_state_path: String, _data := {}) -> void:
	crawler.play_anim("Idle", 0.5)


func tick(delta: float) -> void:
	crawler.move(delta, Vector3.ZERO)
	if crawler.distance_to_target() <= crawler.aggro_range:
		finished.emit(CHASE)
