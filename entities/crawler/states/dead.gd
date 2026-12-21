extends CrawlerState

## There is no death clip in the model, so shrink the mesh out instead.
const SHRINK_TIME := 0.4


func enter(_previous_state_path: String, _data := {}) -> void:
	crawler.velocity = Vector3.ZERO
	crawler.collision_layer = 0
	crawler.collision_mask = 0
	var tween := crawler.create_tween()
	tween.tween_property(crawler.visual, "scale", Vector3.ZERO, SHRINK_TIME)
	tween.tween_callback(crawler.queue_free)
