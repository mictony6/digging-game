extends CrawlerState

var elapsed := 0.0
var anim_length := 1.0
## Turning more than this (radians, about 10 degrees) after the bite plays the walk clip.
const TURN_ANIM_THRESHOLD := 0.175
const TURN_ANIM_SPEED := 2.0

var bite_on := false

func enter(_previous_state_path: String, _data := {}) -> void:
	elapsed = 0.0
	bite_on = false
	anim_length = crawler.anim_player.get_animation("Bite01").length
	crawler.play_anim("Bite01", 1.0, true)


func tick(delta: float) -> void:
	elapsed += delta
	crawler.move(delta, Vector3.ZERO)
	# No turning while the bite animation plays; only afterwards, during the cooldown.
	var turn_left := 0.0
	if crawler.target and elapsed >= anim_length:
		turn_left = crawler.face_position(crawler.target.global_position, delta)

	# Hitbox is only live during part of the bite animation.
	var progress := elapsed / anim_length
	var should_be_on := progress >= crawler.bite_window_start and progress < crawler.bite_window_end
	if should_be_on != bite_on:
		bite_on = should_be_on
		crawler.set_bite_active(bite_on)

	# After the bite, keep turning toward the target with legs moving instead of sliding.
	if elapsed >= anim_length:
		if turn_left > TURN_ANIM_THRESHOLD:
			crawler.play_anim("Walk", TURN_ANIM_SPEED)
		else:
			crawler.play_anim("Idle", 0.5)

	if elapsed >= anim_length + crawler.attack_cooldown:
		if crawler.flat_distance_to_target() <= crawler.attack_range:
			finished.emit(ATTACK) # bite again
		else:
			finished.emit(CHASE)


func exit() -> void:
	# Never leave the hitbox armed, e.g. if we die or get interrupted mid-bite.
	crawler.set_bite_active(false)
