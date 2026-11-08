extends Node

## Handles all water visual effects (splash on entry, ripple shader update).
## Connects to the existing SwimDetector — avoids dynamic Area3D creation
## which does not reliably register overlaps inside CharacterBody3D at runtime.

const SplashScene := preload("res://effects/water_splash.tscn")
const TRAIL_SLOTS := 12 # must match the shader's ripple_trail arrays
const TRAIL_SPACING := 0.4 # meters moved between trail points

var _water_mat: ShaderMaterial = null
var _area_count: int = 0
var _base_ripple_amplitude: float = 0.0
var _fade_tween: Tween = null
var _trail_pos := PackedVector2Array()
var _trail_age := PackedFloat32Array()
var _trail_next: int = 0
var _last_trail_point := Vector2.INF
var _wake_origin: float = 0.0
@onready var feet_area: Area3D = %FeetArea

func _ready() -> void:
	_water_mat = load("res://shaders/materials/water.material") as ShaderMaterial
	_base_ripple_amplitude = _water_mat.get_shader_parameter("ripple_amplitude")

	# Slots start far past ripple_trail_lifetime so they contribute nothing
	# until the player swims through and populates them.
	_trail_pos.resize(TRAIL_SLOTS)
	_trail_age.resize(TRAIL_SLOTS)
	_trail_age.fill(999.0)
	_water_mat.set_shader_parameter("ripple_trail_age", _trail_age)
	_water_mat.set_shader_parameter("wakeFoamOrigin", 0.0)

	feet_area.area_entered.connect(_on_water_entered)
	feet_area.area_exited.connect(_on_water_exited)

func _process(delta: float) -> void:
	# Ages keep advancing after the player leaves so the wake fades out.
	for i in TRAIL_SLOTS:
		_trail_age[i] += delta

	if _area_count > 0:
		var player: CharacterBody3D = get_parent()
		var pos := Vector2(player.global_position.x, player.global_position.z)
		_water_mat.set_shader_parameter("ripple_origin", pos)

		if pos.distance_to(_last_trail_point) >= TRAIL_SPACING:
			_trail_pos[_trail_next] = pos
			_trail_age[_trail_next] = 0.0
			_trail_next = (_trail_next + 1) % TRAIL_SLOTS
			_last_trail_point = pos
			_water_mat.set_shader_parameter("ripple_trail_pos", _trail_pos)

		var speed: float = Vector2(player.velocity.x, player.velocity.z).length()
		var t: float = clamp(speed / player.SPRINT_SPEED, 0.0, 1.0)
		var target: float = lerp(_base_ripple_amplitude, _base_ripple_amplitude * 1.8, t)
		var current: float = _water_mat.get_shader_parameter("ripple_amplitude")
		_water_mat.set_shader_parameter("ripple_amplitude", lerp(current, target, delta * 3.0))

		# Thin collar of foam while treading water, thicker when swimming fast.
		_wake_origin = lerp(_wake_origin, lerpf(0.3, 1.0, t), delta * 3.0)
		_water_mat.set_shader_parameter("wakeFoamOrigin", _wake_origin)

	_water_mat.set_shader_parameter("ripple_trail_age", _trail_age)

func _on_water_entered(area: Area3D) -> void:
	if not area.is_in_group("water_volume"):
		return
	if _area_count == 0:
		if _fade_tween:
			_fade_tween.kill()
			_fade_tween = null
		var player: CharacterBody3D = get_parent()
		# WaterVolume is a child of WaterArea which is a child of the water root.
		# The root's global Y is the visible water surface.
		player.water_surface_y = area.get_parent().get_parent().global_position.y
		var impact: float = clamp(abs(player.velocity.y) / 15.0, 0.0, 1.0)
		_water_mat.set_shader_parameter("ripple_amplitude", _base_ripple_amplitude * impact * 3.0)
		_spawn_splash()
	_area_count += 1

func _on_water_exited(area: Area3D) -> void:
	if not area.is_in_group("water_volume"):
		return
	_area_count -= 1
	if _area_count <= 0:
		_area_count = 0
		get_parent().water_surface_y = -INF
		_last_trail_point = Vector2.INF
		_wake_origin = 0.0
		_water_mat.set_shader_parameter("wakeFoamOrigin", 0.0)
		_fade_tween = create_tween()
		_fade_tween.tween_method(
			func(v: float) -> void: _water_mat.set_shader_parameter("ripple_amplitude", v),
			_base_ripple_amplitude, 0.0, 1.2
		)
		_fade_tween.tween_callback(func() -> void:
			_water_mat.set_shader_parameter("ripple_origin", Vector2(99999.0, 99999.0))
			_water_mat.set_shader_parameter("ripple_amplitude", _base_ripple_amplitude)
		)

func _spawn_splash() -> void:
	var splash: GPUParticles3D = SplashScene.instantiate()
	get_parent().get_parent().add_child(splash)
	splash.global_position = get_parent().global_position
	splash.emitting = true
	splash.finished.connect(splash.queue_free)
