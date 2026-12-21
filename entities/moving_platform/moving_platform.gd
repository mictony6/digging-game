class_name MovingPlatform
extends AnimatableBody3D
## Moves along the sum of the directions its ControlButtons are currently
## pushing.
##
## Moves on physics ticks with sync_to_physics on, so riders get its velocity.
## Drawn smoothly between ticks by physics interpolation (mode On on this node;
## the main scene root is Off). Walls are handled with test_move before stepping.

@export var speed := 2.0

var _held: Array[Vector3] = []

func push(dir: Vector3) -> void:
	_held.append(dir)

func release(dir: Vector3) -> void:
	_held.erase(dir)

func _physics_process(delta: float) -> void:
	if _held.is_empty():
		return
	var dir := Vector3.ZERO
	for d in _held:
		dir += d
	if dir.is_zero_approx():
		return

	var motion := dir.normalized() * speed * delta
	var target := global_transform

	# Slide the blocked part of the motion along whatever it hits.
	for i in 4:
		var hit := KinematicCollision3D.new()
		if not test_move(target, motion, hit):
			target.origin += motion
			break

		target.origin += hit.get_travel()
		motion = hit.get_remainder().slide(hit.get_normal())
		if motion.is_zero_approx():
			break

	global_position = target.origin
