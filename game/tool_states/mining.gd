extends ToolState

@export var sparks_stream_player: AudioStreamPlayer3D
@export var beam: LaserBeam
@export var flicker: ToolFlicker
@export var aoe_area: Area3D
@export var hit_particles: PackedScene

const PARTICLE_POOL_SIZE = 5
var _particle_pool: Array[GPUParticles3D] = []
var _particle_index: int = 0

var _exited = false
var _current_interactable: IsLaserInteractable

func _ready() -> void:
	super._ready()
	for i in PARTICLE_POOL_SIZE:
		var p: GPUParticles3D = hit_particles.instantiate()
		add_child(p)
		p.emitting = false
		_particle_pool.append(p)
	beam.hide()
	flicker.hide()

func enter(_previous_state_path: String, _data := {}) -> void:
	_exited = false
	tool.tool_current_cooldown = tool.tool_max_cooldown
	tool.travel_arm("HoldTool_HOLD")
	await get_tree().create_timer(tool.tool_max_cooldown).timeout
	if !_exited and !sparks_stream_player.playing:
		sparks_stream_player.play()


func physics_update(delta: float) -> void:
	if not tool.is_firing() or not tool.can_hit():
		finished.emit(IDLE)
		return

	_update_interactable()

	# Interactables are held, not hit: beam on, no damage, no battery cost.
	if _current_interactable:
		beam.show()
		return

	if tick_cooldown(delta):
		perform_hit()


## Runs every rendered frame (the camera turns in _process), so the beam tip,
## light and sound track the crosshair instead of updating once per physics tick
## or once per hit.
func update(_delta: float) -> void:
	tool.tool_raycast.force_raycast_update()
	if not tool.tool_raycast.is_colliding():
		return
	var point := tool.tool_raycast.get_collision_point()
	var normal := tool.tool_raycast.get_collision_normal()
	beam.aim(point, normal)
	flicker.global_position = point + normal * 0.1
	sparks_stream_player.global_position = point

## Starts/ends interaction when the interactable under the crosshair changes.
func _update_interactable() -> void:
	var now := tool.get_laser_interactable()
	if now == _current_interactable:
		return
	_end_interaction()
	_current_interactable = now
	if _current_interactable:
		_current_interactable.start_interaction()

func _end_interaction() -> void:
	if is_instance_valid(_current_interactable):
		_current_interactable.end_interaction()
	_current_interactable = null


func exit():
	_end_interaction()
	sparks_stream_player.stop()
	beam.hide()
	flicker.hide()
	_exited = true

## Executes a single swing: damage, particles, flicker, durability, cooldown.
func perform_hit() -> void:
	var collision_point := tool.tool_raycast.get_collision_point()
	var collision_normal := tool.tool_raycast.get_collision_normal()
	var target := tool.tool_raycast.get_collider() as Node3D

	beam.show()

	aoe_area.global_position = target.global_position
	aoe_area.monitoring = true

	_damage_bodies_in_aoe(target, collision_point)
	_play_particles(collision_point, collision_normal)

	flicker.flash()
	tool.tool_current_cooldown = tool.tool_max_cooldown

	tool.consume_battery()

## Full damage to the target under the crosshair, quarter damage to the rest of the AoE.
func _damage_bodies_in_aoe(target: Node3D, collision_point: Vector3) -> void:
	var damage: float = tool.get_total_damage()
	var tier: int = tool.get_total_tier()
	for body in aoe_area.get_overlapping_bodies():
		if not body.is_in_group("IsMineable"):
			continue
		var mineable: IsMineable = body.get_node_or_null("IsMineable")
		_shake(body)
		if body == target:
			mineable.mine(damage, collision_point, tier)
		else:
			mineable.mine(damage / 4.0, Vector3.ZERO, tier)

func _play_particles(collision_point: Vector3, collision_normal: Vector3) -> void:
	var p := _particle_pool[_particle_index]
	_particle_index = (_particle_index + 1) % PARTICLE_POOL_SIZE

	p.global_position = collision_point
	# Particles emit along local +Y, so rotate +Y onto the surface normal.
	p.global_basis = Basis(Quaternion(Vector3.UP, collision_normal))
	p.restart()

func _shake(target: Node3D) -> void:
	var base := target.global_position
	var ray_dir := -tool.tool_raycast.global_transform.basis.z
	var push := ray_dir * 0.05

	var tween := target.create_tween()

	tween.tween_property(target, "global_position", base + push, 0.03)
	tween.tween_property(target, "global_position", base, 0.06)
