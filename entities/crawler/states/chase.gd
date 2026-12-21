extends CrawlerState

const WALK_ANIM_SPEED := 2.0


func enter(_previous_state_path: String, _data := {}) -> void:
	crawler.play_anim("Walk", WALK_ANIM_SPEED)


func tick(delta: float) -> void:
	var dist := crawler.distance_to_target()
	if dist > crawler.lose_interest_range:
		finished.emit(IDLE)
		return
	if crawler.flat_distance_to_target() <= crawler.attack_range:
		finished.emit(ATTACK)
		return

	var to_next := crawler.path_vector()
	var flat := Vector3(to_next.x, 0.0, to_next.z)

	# Next path point is well above us and close: hop up to it, but only if the jump
	# lands somewhere that actually leads to the player.
	if crawler.is_on_floor() and to_next.y > crawler.jump_height_threshold \
			and flat.length() < crawler.jump_trigger_distance \
			and crawler.jump_leads_to_target(flat.normalized(), to_next.y):
		finished.emit(JUMP, {"direction": flat.normalized(), "height": to_next.y})
		return

	# No path left (e.g. target off the navmesh) or already on the point: stand still.
	if flat.length() > crawler.STOP_DISTANCE:
		crawler.play_anim("Walk", WALK_ANIM_SPEED)
		crawler.move(delta, flat.normalized())
	else:
		crawler.play_anim("Idle", 0.5)
		crawler.move(delta, Vector3.ZERO)
