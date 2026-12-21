extends CrawlerState

const MAX_AIR_TIME := 2.0

var direction := Vector3.ZERO
var air_time := 0.0


func enter(_previous_state_path: String, data := {}) -> void:
	direction = data.get("direction", -crawler.global_basis.z)
	var height: float = data.get("height", 0.5)
	air_time = 0.0
	crawler.velocity.y = crawler.jump_launch_speed(height)
	crawler.play_anim("Jump", 1.0, true)


func tick(delta: float) -> void:
	air_time += delta
	crawler.move(delta, direction, Crawler.JUMP_SPEED_MULT)
	# Skip the first frames: we are still "on the floor" right after the launch.
	if air_time > 0.1 and crawler.is_on_floor():
		finished.emit(CHASE)
	elif air_time > MAX_AIR_TIME:
		finished.emit(CHASE)
