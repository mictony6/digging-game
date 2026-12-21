class_name Crawler
extends CharacterBody3D

@export var target: Node3D
@export var CRAWLER_SPEED := 1.5
@export var TILT_SMOOTHING := 8.0
@export var TURN_SPEED := 6.0
@export var STOP_DISTANCE := 0.1

@export_group("Behaviour")
## Idle crawlers start chasing when the target comes within this distance.
@export var aggro_range := 25.0
## Chasing crawlers give up and go back to idle past this distance.
@export var lose_interest_range := 40.0
## Horizontal distance (ignoring height) at which the crawler starts biting.
@export var attack_range := 1.0
@export var attack_damage := 10.0
## The bite hitbox is switched on at this fraction (0-1) of the bite animation...
@export_range(0.0, 1.0) var bite_window_start := 0.35
## ...and switched off again at this fraction.
@export_range(0.0, 1.0) var bite_window_end := 0.6
@export var attack_cooldown := 0.8
## A next path point this much higher than the crawler triggers a jump.
@export var jump_height_threshold := 0.4
## Horizontal distance to the next path point within which the jump starts.
@export var jump_trigger_distance := 1.0
## A jump is only taken if its predicted landing point is within this distance of the navmesh.
@export var jump_landing_tolerance := 0.5
## Must be shorter than the walking route by at least this much, if a walking route exists.
@export var jump_min_shortcut := 0.5

const gravity = 9.8
## Extra height over the ledge so the body clears the edge.
const JUMP_CLEARANCE := 0.3
## Horizontal speed in the air, as a multiple of the crawler's walking speed.
const JUMP_SPEED_MULT := 2.0

@onready var nav_agent: NavigationAgent3D = $NavigationAgent3D
@onready var health: HasHealth = $HasHealth
## Area3D on the LipForward bone. Off except during the bite window.
@onready var bite_hitbox: Area3D = $BoneAttachment3D/BiteHitBox
var _bite_landed := false
@onready var state_machine: StateMachine = $StateMachine
@onready var anim_player: AnimationPlayer = $Crawler/crawler_rigged2/AnimationPlayer

# Visual pivot (mesh) that tilts to the terrain; the collision body stays upright.
@onready var visual: Node3D = $Crawler
# The visual's authored scale; the tilt rebuilds its basis every frame, so remember it.
@onready var visual_scale: Vector3 = visual.scale

@export var bite_particles: GPUParticles3D


func _ready() -> void:
	bite_hitbox.body_entered.connect(_on_bite_hitbox_body_entered)
	set_bite_active(false)
	# The agent reports "finished" within target_desired_distance (default 1.0) of the
	# target, which would stop the crawler short of attack_range. Keep it well inside.
	nav_agent.target_desired_distance = attack_range * 0.5
	# Imported glTF clips can come in non-looping, so set it explicitly.
	for anim_name in ["Idle", "Walk"]:
		anim_player.get_animation(anim_name).loop_mode = Animation.LOOP_LINEAR
	for anim_name in ["Bite01", "Jump"]:
		anim_player.get_animation(anim_name).loop_mode = Animation.LOOP_NONE


## Plays an animation. `restart` replays it even if it is already the current one.
func play_anim(anim_name: StringName, speed := 1.0, restart := false) -> void:
	if not restart and anim_player.is_playing() and anim_player.current_animation == anim_name:
		return
	anim_player.play(anim_name, 0.15, speed)


## Distance to the target on the ground plane, ignoring height differences.
func flat_distance_to_target() -> float:
	if not target:
		return INF
	var offset := target.global_position - global_position
	offset.y = 0.0
	return offset.length()


func distance_to_target() -> float:
	return global_position.distance_to(target.global_position) if target else INF


## Vector from the crawler to the next navigation path point (zero when the path is
## finished, e.g. at the closest reachable point when the target is off the navmesh).
## Keep the full vector so callers can read the height difference for jumps.
func path_vector() -> Vector3:
	if not target:
		return Vector3.ZERO
	nav_agent.target_position = target.global_position
	if nav_agent.is_navigation_finished():
		return Vector3.ZERO
	return nav_agent.get_next_path_position() - global_position


## Upward launch speed needed to rise `height` above the current position (plus clearance).
func jump_launch_speed(height: float) -> float:
	return sqrt(2.0 * gravity * (height + JUMP_CLEARANCE))


## Where a jump along `dir` that must end `height` higher than now will come down.
func predict_jump_landing(dir: Vector3, height: float) -> Vector3:
	var v := jump_launch_speed(height)
	# Descending crossing of y = height: v*t - g*t^2/2 = height.
	var air_time := (v + sqrt(maxf(v * v - 2.0 * gravity * height, 0.0))) / gravity
	var flat := Vector3(dir.x, 0.0, dir.z).normalized()
	return global_position + flat * CRAWLER_SPEED * JUMP_SPEED_MULT * air_time + Vector3.UP * height


## True if jumping along `dir` to a spot `height` higher lands somewhere the crawler can
## stand and from which it can walk to the target, and the jump is a real shortcut.
func jump_leads_to_target(dir: Vector3, height: float) -> bool:
	if not target:
		return false
	var map := nav_agent.get_navigation_map()
	var landing := predict_jump_landing(dir, height)
	var landing_on_nav := NavigationServer3D.map_get_closest_point(map, landing)
	if landing.distance_to(landing_on_nav) > jump_landing_tolerance:
		return false # would land off the navmesh (in the gap, or in a wall)
	var goal := NavigationServer3D.map_get_closest_point(map, target.global_position)
	var from_landing := _route_to(landing_on_nav, goal)
	if not from_landing.reaches:
		return false # landing spot is cut off from the target
	var from_here := _route_to(global_position, goal)
	if from_here.reaches and from_landing.length > from_here.length - jump_min_shortcut:
		return false # walking is just as good, so there is no reason to jump
	return true


## Navmesh route from `from` to `goal`: its length, and whether it really gets there.
func _route_to(from: Vector3, goal: Vector3) -> Dictionary:
	var path := NavigationServer3D.map_get_path(nav_agent.get_navigation_map(), from, goal, true)
	var length := 0.0
	for i in range(1, path.size()):
		length += path[i - 1].distance_to(path[i])
	var reaches := not path.is_empty() and path[path.size() - 1].distance_to(goal) <= 0.5
	return {"length": length, "reaches": reaches}


## Gravity + horizontal movement along `dir` (flat, normalized or zero) + facing + tilt.
## Every state calls this once per tick so physics and visuals stay in one place.
func move(delta: float, dir: Vector3, speed_mult := 1.0) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta
	velocity.x = dir.x * CRAWLER_SPEED * speed_mult
	velocity.z = dir.z * CRAWLER_SPEED * speed_mult
	face_direction(dir, delta)
	move_and_slide()
	_align_visual_to_floor(delta)


## Turns toward `dir` (yaw only). Returns the angle in radians still left to turn.
func face_direction(dir: Vector3, delta: float) -> float:
	if Vector3(dir.x, 0.0, dir.z).length() < 0.001:
		return 0.0
	var desired_yaw := atan2(-dir.x, -dir.z)
	rotation.y = lerp_angle(rotation.y, desired_yaw, 1.0 - exp(-TURN_SPEED * delta))
	return absf(angle_difference(rotation.y, desired_yaw))


## Same as face_direction() but toward a world position.
func face_position(pos: Vector3, delta: float) -> float:
	return face_direction(pos - global_position, delta)


## Switches the bite hitbox on or off. Turning it on starts a fresh bite, so it can
## damage the target at most once per bite.
func set_bite_active(active: bool) -> void:
	if active:
		_bite_landed = false
	bite_hitbox.set_deferred("monitoring", active)


func _on_bite_hitbox_body_entered(body: Node3D) -> void:
	if _bite_landed:
		return
	for child in body.get_children():
		if child is HasHealth:
			_bite_landed = true
			child.take_damage(attack_damage)
			bite_particles.restart()
			bite_particles.emitting = true
			return


func _align_visual_to_floor(delta: float) -> void:
	var up := get_floor_normal() if is_on_floor() else Vector3.UP
	var back := global_basis.z.normalized()
	var right := up.cross(back).normalized()
	back = right.cross(up).normalized()
	var target_rotation := Basis(right, up, back)
	var weight := 1.0 - exp(-TILT_SMOOTHING * delta)
	var rotation_now := visual.global_basis.orthonormalized()
	# Re-apply scale: the body's global scale times the visual's own authored scale.
	var scale_now := global_basis.get_scale() * visual_scale
	visual.global_basis = rotation_now.slerp(target_rotation, weight).scaled_local(scale_now)
