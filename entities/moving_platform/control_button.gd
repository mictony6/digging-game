extends MeshInstance3D
## A direction button on a MovingPlatform. While the beam holds it, the
## platform is pushed along `direction` (local to this button, so rotating the
## button rotates the arrow).

@export var body: MovingPlatform
@export var interactable: IsLaserInteractable
@export var direction: Vector3 = Vector3.BACK

var _pushed_dir := Vector3.ZERO

func _ready() -> void:
	interactable.interacted.connect(_on_interacted)
	interactable.interaction_ended.connect(_on_interaction_ended)

func _on_interacted() -> void:
	_pushed_dir = _world_dir()
	body.push(_pushed_dir)

func _on_interaction_ended() -> void:
	# Release the same vector we pushed, even if the platform turned meanwhile.
	body.release(_pushed_dir)

## Button-local direction in world space, flattened to the ground plane.
func _world_dir() -> Vector3:
	var d := global_basis * direction
	d.y = 0.0
	return d.normalized()
