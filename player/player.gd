
extends CharacterBody3D

var speed: float = 0.0

const WALK_SPEED: float = 2.6
const SLOW_WALK_SPEED: float = 1.8
const SPRINT_SPEED: float = 3.8
const CONTROLLER_SENSITIVITY: float = 5.0
const SENSITIVITY: float = 0.003
const LOOK_BEHIND_SMOOTHING: float = 7.0

@export_range(0.0, 0.1, 0.001) var look_inertia_strength: float = 0.07
@export_range(0.0, 10.0, 0.1) var max_horizontal_look_offset_degrees: float = 7.0
@export_range(0.0, 10.0, 0.1) var max_vertical_look_offset_degrees: float = 5.5
@export_range(1.0, 300.0, 1.0) var look_inertia_spring_strength: float = 49.0
@export_range(0.0, 60.0, 0.1) var look_inertia_damping: float = 14.0

@export_range(0.0, 0.08, 0.001) var walking_flashlight_bob_amplitude: float = 0.035
@export_range(0.0, 0.12, 0.001) var sprinting_flashlight_bob_amplitude: float = 0.040
@export_range(0.1, 5.0, 0.1) var walking_flashlight_cycles_per_meter: float = 0.80
@export_range(0.1, 5.0, 0.1) var sprinting_flashlight_cycles_per_meter: float = 1.00
@export_range(0.0, 5.0, 0.1) var walking_flashlight_rotation_degrees: float = 1.75
@export_range(0.0, 8.0, 0.1) var sprinting_flashlight_rotation_degrees: float = 1.5
@export_range(0.1, 20.0, 0.1) var flashlight_locomotion_blend_speed: float = 8.0
@export_range(1.0, 40.0, 0.1) var walking_flashlight_speed_smoothing: float = 14.0
@export_range(1.0, 40.0, 0.1) var sprinting_flashlight_speed_smoothing: float = 12.0
@export_range(0.0, 0.1, 0.001) var flashlight_strafe_max_lateral_offset: float = 0.025
@export_range(0.0, 8.0, 0.1) var flashlight_strafe_max_rotation_degrees: float = 2.5
@export_range(1.0, 30.0, 0.1) var flashlight_strafe_response_speed: float = 10.0

# Phase 4 - Flashlight physical inertia
@export_group("Flashlight Physical Inertia")
@export_range(0.0, 0.01, 0.0001) var flashlight_acceleration_position_strength: float = 0.0025
@export_range(0.0, 0.01, 0.0001) var flashlight_acceleration_rotation_strength: float = 0.002
@export_range(1.0, 100.0, 1.0) var flashlight_physical_spring_strength: float = 35.0
@export_range(0.0, 40.0, 0.5) var flashlight_physical_damping: float = 11.0
@export_range(0.0, 0.1, 0.001) var flashlight_max_inertia_offset: float = 0.04
@export_range(0.0, 5.0, 0.1) var flashlight_max_inertia_rotation_degrees: float = 2.0

# Phase 5 - Idle breathing
@export_group("Flashlight Idle Breathing")
@export_range(0.1, 2.0, 0.05) var flashlight_breathing_speed: float = 0.25
@export_range(0.0, 0.02, 0.001) var flashlight_breathing_amplitude: float = 0.004
@export_range(0.0, 2.0, 0.05) var flashlight_breathing_rotation_degrees: float = 0.25
@export_range(1.0, 20.0, 0.1) var flashlight_breathing_blend_speed: float = 5.0

const BOB_FREQ: float = 6.0
const BOB_AMP: float = 0.08
const SPRINT_PANT_THRESHOLD: float = 3.0
const WALK_NOISE_STRENGTH: float = 0.75
const SPRINT_NOISE_STRENGTH: float = 1.55
const WALK_NOISE_STEP_INTERVAL: float = 0.55
const SPRINT_NOISE_STEP_INTERVAL: float = 0.36

# Sprint panting settings
const PANT_SPEED_REDUCTION: float = 0.8
const STAMINA_RECOVERY_TIME: float = 3.0

# Peek settings
const PEEK_ANGLE: float = 18.0
const PEEK_OFFSET: float = 0.35
const PEEK_SMOOTHING: float = 15.0
const PEEK_COLLISION_RADIUS: float = 0.15

# Flashlight settings
var flashlight_offset := Vector3(0.28, -0.22, -0.45)
const FLASHLIGHT_COLLISION_RADIUS: float = 0.12

var mouse_pitch: float = 0.0
var is_looking_behind: bool = false
var target_look_angle: float = 0.0
var current_look_angle: float = 0.0
var current_peek_angle: float = 0.0
var target_peek_angle: float = 0.0
var current_peek_offset: float = 0.0
var t_bob: float = 0.0
var camera_start_position: Vector3
var prev_bob_y: float = 0.0
var step_triggered: bool = false
var sprint_timer: float = 0.0
var _noise_footstep_timer: float = 0.0

# Look inertia
var _look_input_rotation_delta: Vector2 = Vector2.ZERO
var _flashlight_look_offset: Vector2 = Vector2.ZERO
var _flashlight_look_velocity: Vector2 = Vector2.ZERO

# Flashlight locomotion
var _flashlight_locomotion_phase: float = 0.0
var _flashlight_locomotion_weight: float = 0.0
var _flashlight_sprint_motion_blend: float = 0.0
var _flashlight_smoothed_walking_speed: float = 0.0
var _flashlight_smoothed_sprinting_speed: float = 0.0
var _flashlight_strafe_amount: float = 0.0

# Phase 4 - Physical inertia variables
var _flashlight_previous_velocity: Vector3 = Vector3.ZERO
var _flashlight_inertia_position: Vector3 = Vector3.ZERO
var _flashlight_inertia_velocity: Vector3 = Vector3.ZERO
var _flashlight_inertia_rotation: Vector3 = Vector3.ZERO
var _flashlight_inertia_rotation_velocity: Vector3 = Vector3.ZERO
var _flashlight_base_rotation: Vector3 = Vector3.ZERO

# Phase 5 - Idle breathing variables
var _flashlight_breathing_time: float = 0.0
var _flashlight_idle_weight: float = 0.0

var peek_collision: ShapeCast3D
var flashlight_collision: ShapeCast3D

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera

@onready var flashlight_motion_pivot: Node3D = $Head/Camera/FlashlightMotionPivot
@onready var flashlight_locomotion_pivot: Node3D = $Head/Camera/FlashlightMotionPivot/FlashlightLocomotionPivot
@onready var flashlight_strafe_pivot: Node3D = $Head/Camera/FlashlightMotionPivot/FlashlightLocomotionPivot/FlashlightStrafePivot

@onready var stair_ray: RayCast3D = get_node_or_null("Leg/stair_ray") as RayCast3D
@onready var stair_max: RayCast3D = get_node_or_null("Leg/stair_max") as RayCast3D

@onready var footstep_sound: AudioStreamPlayer3D = get_node_or_null("FootstepSound") as AudioStreamPlayer3D
@onready var breathing_sound: AudioStreamPlayer3D = get_node_or_null("BreathingSound") as AudioStreamPlayer3D

# Flashlight
@onready var flashlight: SpotLight3D = $Head/Camera/FlashlightMotionPivot/FlashlightLocomotionPivot/FlashlightStrafePivot/Flashlight/Light
@onready var flashlight_mount: Node3D = $Head/Camera/FlashlightMotionPivot/FlashlightLocomotionPivot/FlashlightStrafePivot/Flashlight


func _ready() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	camera_start_position = camera.position
	prev_bob_y = 0.0

	# Initialize flashlight
	_setup_flashlight_collision()
	_update_flashlight()

	_flashlight_previous_velocity = velocity
	_flashlight_base_rotation = flashlight_mount.rotation

	# Peek collision detection
	peek_collision = ShapeCast3D.new()
	peek_collision.name = "PeekCollision"

	var peek_shape := SphereShape3D.new()
	peek_shape.radius = PEEK_COLLISION_RADIUS

	peek_collision.shape = peek_shape
	peek_collision.position = camera_start_position
	peek_collision.collision_mask = collision_mask
	peek_collision.add_exception(self)

	head.add_child(peek_collision)


# Setup flashlight collision radius
func _setup_flashlight_collision() -> void:
	flashlight_collision = ShapeCast3D.new()
	flashlight_collision.name = "FlashlightCollision"

	var flashlight_shape := SphereShape3D.new()
	flashlight_shape.radius = FLASHLIGHT_COLLISION_RADIUS

	flashlight_collision.shape = flashlight_shape
	flashlight_collision.target_position = flashlight_offset
	flashlight_collision.collision_mask = collision_mask
	flashlight_collision.add_exception(self)

	camera.add_child(flashlight_collision)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and not is_looking_behind:
		var yaw_delta: float = -event.relative.x * SENSITIVITY
		rotate_y(yaw_delta)
		_look_input_rotation_delta.x += yaw_delta

		var previous_pitch: float = mouse_pitch
		mouse_pitch = clampf(
			mouse_pitch - event.relative.y * SENSITIVITY,
			deg_to_rad(-85.0),
			deg_to_rad(85.0)
		)
		head.rotation.x = mouse_pitch
		_look_input_rotation_delta.y += mouse_pitch - previous_pitch

	if event.is_action_pressed("ui_cancel"):
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _physics_process(delta: float) -> void:

	# Flashlight toggle
	if Input.is_action_just_pressed("Light"):
		flashlight.visible = not flashlight.visible

	if not is_on_floor():
		velocity += get_gravity() * delta

	var input_dir: Vector2 = Input.get_vector("left", "right", "down", "up")
	var is_moving: bool = input_dir.length_squared() > 0.0
	var is_peeking: bool = Input.is_action_pressed("peek_left") or Input.is_action_pressed("peek_right")

	# Slow movement - Ctrl
	var is_slow_moving: bool = Input.is_action_pressed("slow_movement")

	# Sprint is disabled while slow movement is active
	var is_sprinting: bool = (
		Input.is_action_pressed("sprint")
		and is_moving
		and is_on_floor()
		and not is_slow_moving
	)

	# Sprint panting and stamina recovery
	if is_sprinting:
		sprint_timer += delta

		if sprint_timer >= SPRINT_PANT_THRESHOLD:
			if breathing_sound != null and not breathing_sound.playing:
				breathing_sound.play()

			speed = SPRINT_SPEED - PANT_SPEED_REDUCTION
		else:
			speed = SPRINT_SPEED

	else:
		sprint_timer = move_toward(
			sprint_timer,
			0.0,
			(SPRINT_PANT_THRESHOLD / STAMINA_RECOVERY_TIME) * delta
		)

		# Select movement speed
		if is_slow_moving:
			speed = SLOW_WALK_SPEED
		else:
			speed = WALK_SPEED

		if breathing_sound != null and breathing_sound.playing:
			breathing_sound.stop()

	var has_stair_sensors: bool = stair_ray != null and stair_max != null
	var is_stair_step_edge: bool = has_stair_sensors and input_dir.y > 0.1 and stair_ray.is_colliding() and not stair_max.is_colliding()

	if is_stair_step_edge:
		velocity.y = maxf(velocity.y, 2.0)

	var direction: Vector3 = -global_transform.basis.z * input_dir.y
	direction += global_transform.basis.x * input_dir.x
	direction.y = 0.0
	direction = direction.normalized()

	# Player movement continues while peeking
	if direction != Vector3.ZERO:
		velocity.x = direction.x * speed
		velocity.z = direction.z * speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, WALK_SPEED * delta * 5.0)
		velocity.z = move_toward(velocity.z, 0.0, WALK_SPEED * delta * 5.0)

	var look_x: float = Input.get_axis("look_left", "look_right")
	var look_y: float = Input.get_axis("look_up", "look_down")

	if not is_peeking:
		var yaw_delta: float = -look_x * CONTROLLER_SENSITIVITY * delta
		rotate_y(yaw_delta)
		_look_input_rotation_delta.x += yaw_delta

		var previous_pitch: float = mouse_pitch
		mouse_pitch = clampf(
			mouse_pitch - look_y * CONTROLLER_SENSITIVITY * delta,
			deg_to_rad(-85.0),
			deg_to_rad(85.0)
		)
		head.rotation.x = mouse_pitch
		_look_input_rotation_delta.y += mouse_pitch - previous_pitch

	is_looking_behind = Input.is_action_pressed("look_behind")
	target_look_angle = -PI if is_looking_behind else 0.0

	var look_blend: float = 1.0 - exp(-LOOK_BEHIND_SMOOTHING * delta)

	current_look_angle = lerp_angle(
		current_look_angle,
		target_look_angle,
		look_blend
	)

	head.rotation.y = current_look_angle

	# Peek left and right
	var peek_input: float = 0.0

	if not is_looking_behind:
		peek_input = Input.get_axis("peek_left", "peek_right")

	target_peek_angle = deg_to_rad(PEEK_ANGLE) * peek_input

	var peek_blend: float = 1.0 - exp(-PEEK_SMOOTHING * delta)

	# Check wall collision before applying camera offset
	var safe_peek_offset: float = _get_safe_peek_offset(peek_input)

	current_peek_angle = lerp(
		current_peek_angle,
		target_peek_angle,
		peek_blend
	)

	current_peek_offset = lerp(
		current_peek_offset,
		safe_peek_offset,
		peek_blend
	)

	if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	var horizontal_speed: float = Vector2(velocity.x, velocity.z).length()

	if horizontal_speed > 0.1:
		t_bob += delta * horizontal_speed

		var on_stairs: bool = is_stair_step_edge or (has_stair_sensors and (stair_ray.is_colliding() or stair_max.is_colliding()))

		var camera_target: Vector3 = camera_start_position + _headbob(t_bob, on_stairs)
		camera_target.x += current_peek_offset

		var camera_follow_speed: float = 25.0 if on_stairs else 12.0

		camera.position = camera.position.lerp(
			camera_target,
			minf(delta * camera_follow_speed, 1.0)
		)

		if is_on_floor():
			_handle_footsteps(is_sprinting)

	else:
		t_bob = 0.0

		var idle_camera_target: Vector3 = camera_start_position
		idle_camera_target.x += current_peek_offset

		camera.position = camera.position.lerp(
			idle_camera_target,
			minf(delta * 12.0, 1.0)
		)

		step_triggered = false
		prev_bob_y = 0.0

	camera.rotation.z = lerp_angle(camera.rotation.z, -current_peek_angle, peek_blend)

	move_and_slide()

	# Update flashlight systems after camera movement and rotation
	_update_flashlight()
	_update_flashlight_look_inertia(delta)
	_update_flashlight_locomotion(delta, is_sprinting)
	_update_flashlight_strafe(delta)

	# Phase 4 and Phase 5
	_update_flashlight_physical_motion(delta)

	_update_footstep_noise(delta, is_sprinting)


# Update flashlight position with wall collision detection
func _update_flashlight() -> void:
	if flashlight_collision == null:
		return

	# Cast a sphere from the camera toward the flashlight position
	flashlight_collision.target_position = flashlight_offset
	flashlight_collision.force_shapecast_update()

	var safe_fraction: float = 1.0

	if flashlight_collision.is_colliding():
		safe_fraction = flashlight_collision.get_closest_collision_safe_fraction()
		safe_fraction = clampf(safe_fraction, 0.0, 1.0)

	# Keep flashlight inside the safe collision distance
	flashlight_mount.position = flashlight_offset * safe_fraction


# Apply spring-damped look lag to the flashlight without affecting the camera.
func _update_flashlight_look_inertia(delta: float) -> void:
	if delta <= 0.0:
		return

	var target_offset := Vector2(
		-_look_input_rotation_delta.y,
		-_look_input_rotation_delta.x
	) * (look_inertia_strength / delta)

	_look_input_rotation_delta = Vector2.ZERO

	var max_vertical_offset: float = deg_to_rad(max_vertical_look_offset_degrees)
	var max_horizontal_offset: float = deg_to_rad(max_horizontal_look_offset_degrees)

	target_offset.x = clampf(target_offset.x, -max_vertical_offset, max_vertical_offset)
	target_offset.y = clampf(target_offset.y, -max_horizontal_offset, max_horizontal_offset)

	# Small fixed substeps keep the spring stable across frame rates and brief hitches.
	var remaining: float = delta

	while remaining > 0.0:
		var step: float = minf(remaining, 1.0 / 120.0)

		var acceleration: Vector2 = (
			(target_offset - _flashlight_look_offset) * look_inertia_spring_strength
			- _flashlight_look_velocity * look_inertia_damping
		)

		_flashlight_look_velocity += acceleration * step
		_flashlight_look_offset += _flashlight_look_velocity * step
		remaining -= step

		_flashlight_look_offset.x = clampf(_flashlight_look_offset.x, -max_vertical_offset, max_vertical_offset)
		_flashlight_look_offset.y = clampf(_flashlight_look_offset.y, -max_horizontal_offset, max_horizontal_offset)

	flashlight_motion_pivot.rotation = Vector3(
		_flashlight_look_offset.x,
		_flashlight_look_offset.y,
		0.0
	)


# Drive flashlight gait from traveled distance and grounded horizontal speed.
func _update_flashlight_locomotion(delta: float, is_sprinting: bool) -> void:
	var horizontal_speed: float = Vector2(velocity.x, velocity.z).length()
	var is_grounded: bool = is_on_floor()

	var target_weight: float = 0.0

	if is_grounded and horizontal_speed > 0.05:
		target_weight = clampf(horizontal_speed / maxf(speed, 0.1), 0.0, 1.0)

	var blend: float = 1.0 - exp(-flashlight_locomotion_blend_speed * delta)

	_flashlight_locomotion_weight = lerpf(
		_flashlight_locomotion_weight,
		target_weight,
		blend
	)

	_flashlight_sprint_motion_blend = lerpf(
		_flashlight_sprint_motion_blend,
		1.0 if is_sprinting and is_grounded else 0.0,
		blend
	)

	var speed_blend: float = 1.0 - exp(-walking_flashlight_speed_smoothing * delta)

	_flashlight_smoothed_walking_speed = lerpf(
		_flashlight_smoothed_walking_speed,
		horizontal_speed if is_grounded else 0.0,
		speed_blend
	)

	var sprint_speed_blend: float = 1.0 - exp(-sprinting_flashlight_speed_smoothing * delta)

	_flashlight_smoothed_sprinting_speed = lerpf(
		_flashlight_smoothed_sprinting_speed,
		horizontal_speed if is_grounded else 0.0,
		sprint_speed_blend
	)

	if is_grounded and horizontal_speed > 0.05:
		var cycles_per_meter: float = lerpf(
			walking_flashlight_cycles_per_meter,
			sprinting_flashlight_cycles_per_meter,
			_flashlight_sprint_motion_blend
		)

		var gait_speed: float = lerpf(
			_flashlight_smoothed_walking_speed,
			_flashlight_smoothed_sprinting_speed,
			_flashlight_sprint_motion_blend
		)

		_flashlight_locomotion_phase += gait_speed * cycles_per_meter * TAU * delta

	var bob_amplitude: float = lerpf(
		walking_flashlight_bob_amplitude,
		sprinting_flashlight_bob_amplitude,
		_flashlight_sprint_motion_blend
	)

	var rotation_amplitude: float = deg_to_rad(lerpf(
		walking_flashlight_rotation_degrees,
		sprinting_flashlight_rotation_degrees,
		_flashlight_sprint_motion_blend
	))

	var phase: float = _flashlight_locomotion_phase

	flashlight_locomotion_pivot.position = Vector3(
		0.0,
		sin(phase) * bob_amplitude * _flashlight_locomotion_weight,
		0.0
	)

	flashlight_locomotion_pivot.rotation = Vector3(
		cos(phase) * rotation_amplitude * _flashlight_locomotion_weight,
		0.0,
		sin(phase) * rotation_amplitude * 0.35 * _flashlight_locomotion_weight
	)


# Add a subtle camera-relative sway based on actual lateral player velocity.
func _update_flashlight_strafe(delta: float) -> void:
	var target_strafe: float = 0.0

	if is_on_floor():
		var player_right_direction: Vector3 = global_transform.basis.x.normalized()
		var horizontal_velocity := Vector3(velocity.x, 0.0, velocity.z)

		target_strafe = clampf(
			horizontal_velocity.dot(player_right_direction) / maxf(speed, 0.1),
			-1.0,
			1.0
		)

	var blend: float = 1.0 - exp(-flashlight_strafe_response_speed * delta)

	_flashlight_strafe_amount = lerpf(
		_flashlight_strafe_amount,
		target_strafe,
		blend
	)

	var world_player_right: Vector3 = global_transform.basis.x.normalized()
	var strafe_parent: Node3D = flashlight_strafe_pivot.get_parent_node_3d()

	var local_player_right: Vector3 = (
		strafe_parent.global_transform.basis.inverse() * world_player_right
	).normalized()

	flashlight_strafe_pivot.position = (
		local_player_right * -_flashlight_strafe_amount * flashlight_strafe_max_lateral_offset
	)

	flashlight_strafe_pivot.rotation.z = -deg_to_rad(
		_flashlight_strafe_amount * flashlight_strafe_max_rotation_degrees
	)


# Phase 4 - Acceleration and stopping inertia
func _update_flashlight_physical_motion(delta: float) -> void:
	if delta <= 0.0:
		return

	# Calculate actual player acceleration
	var player_acceleration: Vector3 = (
		velocity - _flashlight_previous_velocity
	) / delta

	_flashlight_previous_velocity = velocity

	# Ignore vertical gravity when calculating horizontal flashlight inertia
	player_acceleration.y = 0.0

	# Convert acceleration into camera-relative space
	var local_acceleration: Vector3 = (
		camera.global_transform.basis.inverse() * player_acceleration
	)

	# Calculate the opposite movement caused by physical weight
	var target_position := Vector3(
		-local_acceleration.x * flashlight_acceleration_position_strength,
		-local_acceleration.y * flashlight_acceleration_position_strength,
		-local_acceleration.z * flashlight_acceleration_position_strength * 0.6
	)

	var max_offset := Vector3(
		flashlight_max_inertia_offset,
		flashlight_max_inertia_offset,
		flashlight_max_inertia_offset * 0.6
	)

	target_position = target_position.clamp(-max_offset, max_offset)

	# Calculate rotational inertia
	var target_rotation := Vector3(
		local_acceleration.z * flashlight_acceleration_rotation_strength,
		0.0,
		-local_acceleration.x * flashlight_acceleration_rotation_strength
	)

	var max_rotation: float = deg_to_rad(
		flashlight_max_inertia_rotation_degrees
	)

	target_rotation.x = clampf(target_rotation.x, -max_rotation, max_rotation)
	target_rotation.z = clampf(target_rotation.z, -max_rotation, max_rotation)

	# Spring-damped physical position
	var remaining: float = delta

	while remaining > 0.0:
		var step: float = minf(remaining, 1.0 / 120.0)

		var position_acceleration: Vector3 = (
			(target_position - _flashlight_inertia_position) * flashlight_physical_spring_strength
			- _flashlight_inertia_velocity * flashlight_physical_damping
		)

		_flashlight_inertia_velocity += position_acceleration * step
		_flashlight_inertia_position += _flashlight_inertia_velocity * step

		var rotation_acceleration: Vector3 = (
			(target_rotation - _flashlight_inertia_rotation) * flashlight_physical_spring_strength
			- _flashlight_inertia_rotation_velocity * flashlight_physical_damping
		)

		_flashlight_inertia_rotation_velocity += rotation_acceleration * step
		_flashlight_inertia_rotation += _flashlight_inertia_rotation_velocity * step

		remaining -= step

	# Phase 5 - Idle breathing
	var horizontal_speed: float = Vector2(
		velocity.x,
		velocity.z
	).length()

	var is_idle: bool = is_on_floor() and horizontal_speed < 0.08

	var target_idle_weight: float = 1.0 if is_idle else 0.0

	var breathing_blend: float = 1.0 - exp(
		-flashlight_breathing_blend_speed * delta
	)

	_flashlight_idle_weight = lerpf(
		_flashlight_idle_weight,
		target_idle_weight,
		breathing_blend
	)

	# Natural, slow breathing cycle
	_flashlight_breathing_time += (
		delta * flashlight_breathing_speed * TAU
	)

	var breathing_position: float = (
		sin(_flashlight_breathing_time)
		* flashlight_breathing_amplitude
		* _flashlight_idle_weight
	)

	var breathing_rotation: float = (
		sin(_flashlight_breathing_time - 0.3)
		* deg_to_rad(flashlight_breathing_rotation_degrees)
		* _flashlight_idle_weight
	)

	# Combine physical inertia and breathing with the existing flashlight position
	var final_position: Vector3 = (
		flashlight_offset
		+ _flashlight_inertia_position
	)

	final_position.y += breathing_position

	# Preserve the existing wall collision safety calculation
	var safe_fraction: float = 1.0

	if flashlight_collision != null and flashlight_collision.is_colliding():
		safe_fraction = flashlight_collision.get_closest_collision_safe_fraction()
		safe_fraction = clampf(safe_fraction, 0.0, 1.0)

	flashlight_mount.position = final_position * safe_fraction

	# Apply physical rotation without changing the existing pivot hierarchy
	flashlight_mount.rotation = (
		_flashlight_base_rotation
		+ _flashlight_inertia_rotation
		+ Vector3(breathing_rotation, 0.0, 0.0)
	)


# Prevent camera from clipping through walls while peeking
func _get_safe_peek_offset(peek_input: float) -> float:
	if is_zero_approx(peek_input):
		return 0.0

	peek_collision.position = camera_start_position

	peek_collision.target_position = Vector3(
		PEEK_OFFSET * peek_input,
		0.0,
		0.0
	)

	peek_collision.force_shapecast_update()

	var safe_fraction: float = peek_collision.get_closest_collision_safe_fraction()
	safe_fraction = clampf(safe_fraction, 0.0, 1.0)

	return PEEK_OFFSET * peek_input * safe_fraction


func _headbob(time: float, on_stairs: bool = false) -> Vector3:
	if on_stairs:
		return Vector3(
			0.0,
			sin(time * BOB_FREQ * 0.85) * BOB_AMP * 0.8,
			0.0
		)

	return Vector3(
		cos(time * BOB_FREQ / 2.0) * BOB_AMP,
		sin(time * BOB_FREQ) * BOB_AMP,
		0.0
	)


func _handle_footsteps(is_sprinting: bool) -> void:
	var bob_y: float = camera.position.y - camera_start_position.y

	if bob_y < prev_bob_y and not step_triggered and bob_y < -BOB_AMP * 0.4:
		_play_footstep_sound(is_sprinting)
		step_triggered = true
	elif bob_y > prev_bob_y:
		step_triggered = false

	prev_bob_y = bob_y


func _play_footstep_sound(is_sprinting: bool) -> void:
	if footstep_sound != null and footstep_sound.stream != null:
		var base_pitch: float = 1.15 if is_sprinting else 0.95

		footstep_sound.pitch_scale = randf_range(
			base_pitch - 0.05,
			base_pitch + 0.05
		)

		footstep_sound.play()


func _update_footstep_noise(delta: float, is_sprinting: bool) -> void:
	var horizontal_speed: float = Vector2(velocity.x, velocity.z).length()

	if not is_on_floor() or horizontal_speed <= 0.1:
		_noise_footstep_timer = 0.0
		return

	_noise_footstep_timer -= delta

	if _noise_footstep_timer > 0.0:
		return

	var noise_strength: float = SPRINT_NOISE_STRENGTH if is_sprinting else WALK_NOISE_STRENGTH

	get_tree().call_group(
		&"enemy_listeners",
		&"hear_noise",
		global_position + Vector3.UP * 0.7,
		noise_strength,
		self
	)

	_noise_footstep_timer = SPRINT_NOISE_STEP_INTERVAL if is_sprinting else WALK_NOISE_STEP_INTERVAL
