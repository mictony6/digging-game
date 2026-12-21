extends State
class_name CrawlerState

const IDLE = "Idle"
const CHASE = "Chase"
const ATTACK = "Attack"
const JUMP = "Jump"
const DEAD = "Dead"

var crawler: Crawler

func _ready() -> void:
	await owner.ready
	crawler = owner as Crawler
	assert(crawler != null, "The CrawlerState state type must be used only in the crawler scene. It needs the owner to be a Crawler node.")


## Shared tick: every state leaves via its own `finished` signal when the crawler dies,
## then runs its own `tick()`. States override `tick()` rather than `physics_update()`.
func physics_update(delta: float) -> void:
	if name != DEAD and crawler.health.is_dead():
		finished.emit(DEAD)
		return
	tick(delta)


func tick(_delta: float) -> void:
	pass
