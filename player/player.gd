extends CharacterBody3D
@export var matthias_distance: float = 4.0
@export var matthias_flip: bool = false

signal sprint_state_changed(is_active: bool)
signal audible_footstep

var speed: float = 0.0
@onready var _cinematic_tutorial_controller: Node = $FirstChaseSprintTutorial

const WALK_SPEED: float = 2.6
const SLOW_WALK_SPEED: float = 1.8
const SPRINT_SPEED: float = 3.8
const CONTROLLER_SENSITIVITY: float = 5.0
const SENSITIVITY: float = 0.003
const LOOK_BEHIND_SMOOTHING: float = 7.0

@export_group("Movement Acceleration")
@export_range(0.1, 30.0, 0.1) var walking_acceleration: float = 9.0
@export_range(0.1, 30.0, 0.1) var sprint_acceleration: float = 8.4
@export_range(0.1, 30.0, 0.1) var walking_deceleration: float = 10.4
@export_range(0.1, 30.0, 0.1) var sprint_deceleration: float = 9.5
@export_group("Sprint Movement")
@export_range(0.5, 1.0, 0.01) var backward_sprint_multiplier: float = 0.75
@export_group("Lateral Movement Response")
@export_range(0.1, 30.0, 0.1) var sprint_lateral_acceleration: float = 12.0
@export_range(0.1, 30.0, 0.1) var sprint_lateral_deceleration: float = 14.0
@export_group("Sprint Camera FOV")
@export_range(0.0, 20.0, 0.5) var sprint_fov_increase: float = 6.0
@export_range(0.05, 1.0, 0.01) var sprint_fov_transition_duration: float = 0.30
@export_range(0.05, 1.0, 0.01) var sprint_fov_recovery_duration: float = 0.38
@export_group("Landing Camera Impact")
@export_range(0.5, 8.0, 0.1) var landing_min_impact_speed: float = 2.3
@export_range(2.0, 20.0, 0.5) var landing_hard_impact_speed: float = 8.0
@export_range(0.0, 0.08, 0.001) var landing_min_camera_dip: float = 0.015
@export_range(0.0, 0.10, 0.001) var landing_max_camera_dip: float = 0.065
@export_range(0.1, 3.0, 0.05) var sprint_landing_impact_multiplier: float = 1.1
@export_range(10.0, 300.0, 1.0) var landing_camera_spring_strength: float = 120.0
@export_range(1.0, 50.0, 0.5) var landing_camera_spring_damping: float = 22.0

@export_group("Look Inertia")
@export_range(0.0, 0.5, 0.01) var camera_look_inertia_scale: float = 0.2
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
@export_group("Idle Breathing")
@export_range(0.1, 2.0, 0.05) var flashlight_breathing_speed: float = 0.25
@export_range(0.0, 0.02, 0.001) var flashlight_breathing_amplitude: float = 0.004
@export_range(0.0, 2.0, 0.05) var flashlight_breathing_rotation_degrees: float = 0.25
@export_range(1.0, 20.0, 0.1) var flashlight_breathing_blend_speed: float = 5.0
@export_range(0.0, 0.01, 0.0005) var camera_breathing_vertical_amplitude: float = 0.002
@export_range(0.0, 0.005, 0.0005) var camera_breathing_lateral_amplitude: float = 0.001
@export_range(0.0, 0.5, 0.01) var camera_breathing_pitch_degrees: float = 0.12

const BOB_FREQ: float = 6.0
const BOB_AMP: float = 0.08
const SPRINT_FOOTSTEP_VOLUME_BOOST_DB: float = 4.0
const FIRST_ENEMY_SIGHT_CHECK_INTERVAL: float = 0.1
const HEARTBEAT_START_DELAY: float = 0.5
const HEARTBEAT_FADE_OUT_DURATION: float = 2.0
const HEARTBEAT_FADE_OUT_DB: float = -60.0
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

# Flashlight battery settings
@export_group("Flashlight Battery")
@export_range(1.0, 100.0, 1.0) var max_battery: float = 100.0
@export_range(0.1, 100.0, 0.1) var battery_drain_rate: float = 100.0 / 40.0 # 40 seconds from full to empty
@export_range(0.5, 10.0, 0.1) var battery_pickup_range: float = 2.5
var current_battery: float = 100.0
@export_range(1, 20, 1) var max_spare_batteries: int = 6
var spare_batteries: int = 0
var has_flashlight: bool = false
var _flashlight_instruction_completed: bool = false
var has_screwdriver: bool = false

## Set true during a QTE to block movement. Mouse look is intentionally
## kept active so the player can watch Matthias during the fuse repair.
var _qte_active: bool = false

# Flashlight settings
var flashlight_offset := Vector3(0.28, -0.22, -0.45)
const FLASHLIGHT_COLLISION_PROXY_RADIUS: float = 0.11
const FLASHLIGHT_COLLISION_PROXY_HEIGHT: float = 0.70
const FLASHLIGHT_COLLISION_PROXY_FORWARD_OFFSET: float = 0.13
const FLASHLIGHT_NO_CLEARANCE_REENTRY_DELAY: float = 0.30
const FLASHLIGHT_MODEL_FADE_OUT_DURATION: float = 0.12
const FLASHLIGHT_MODEL_FADE_IN_DURATION: float = 0.26
const FLASHLIGHT_LIGHT_SOURCE_CLEARANCE: float = 0.04
@export_range(0.0, 0.2, 0.01) var flashlight_collision_max_retraction: float = 0.20
@export_range(0.1, 20.0, 0.1) var flashlight_collision_retraction_speed: float = 5.0
@export_range(0.1, 10.0, 0.1) var flashlight_collision_recovery_speed: float = 1.5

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
var _was_sprinting: bool = false
var _walking_footstep_volume_db: float = 0.0
var _walking_footstep_max_db: float = 3.0
var _first_enemy_encounter_sound_played: bool = false
var _first_enemy_sight_check_timer: float = 0.0
var _first_chase_sprint_tutorial_started: bool = false
var _room3_cutscene_active: bool = false
var _slow_walk_state_active: bool = false
var _normal_camera_fov: float = 0.0
var _sprint_fov_active: bool = false
var _sprint_fov_tween: Tween
var _landing_camera_offset: float = 0.0
var _landing_camera_offset_velocity: float = 0.0

# Look inertia
var _look_input_rotation_delta: Vector2 = Vector2.ZERO
var _pending_mouse_motion: Vector2 = Vector2.ZERO
var _camera_look_offset: Vector2 = Vector2.ZERO
var _camera_look_velocity: Vector2 = Vector2.ZERO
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

# Phase 5 - Idle breathing variables
var _flashlight_breathing_time: float = 0.0
var _flashlight_idle_weight: float = 0.0

var peek_collision: ShapeCast3D
var _flashlight_collision_shape: CapsuleShape3D
var _flashlight_collision_query: PhysicsShapeQueryParameters3D
var _flashlight_light_source_ray_query: PhysicsRayQueryParameters3D
var _flashlight_light_source_point_query: PhysicsPointQueryParameters3D
var _flashlight_collision_retraction: float = 0.0
var _flashlight_collision_blocked: bool = false
var _flashlight_no_clearance_fallback_active: bool = false
var _flashlight_no_clearance_clear_time: float = 0.0
var _flashlight_fallback_transparency: float = 0.0
var _flashlight_fade_start_transparency: float = 0.0
var _flashlight_fade_elapsed: float = 0.0
var _flashlight_fade_target_transparency: float = 0.0
var _flashlight_fallback_shadows_disabled: bool = false
var _flashlight_lens_original_cast_shadow: Variant
var _flashlight_body_original_cast_shadow: Variant
var _flashlight_lens_original_visible: bool = true
var _flashlight_body_original_visible: bool = true
var _flashlight_original_light_visible: bool = true
var _flashlight_light_user_visible: bool = true
var _flashlight_lens_original_transparency: float = 0.0
var _flashlight_body_original_transparency: float = 0.0
var _flashlight_light_authored_local_transform: Transform3D
var _flashlight_light_last_safe_world_position: Vector3 = Vector3.ZERO
var _flashlight_light_has_last_safe_position: bool = false
var _flashlight_light_source_failure_reported: bool = false

@onready var head: Node3D = $Head
@onready var camera_effect_pivot: Node3D = $Head/CameraEffectsPivot
@onready var camera: Camera3D = $Head/CameraEffectsPivot/Camera

@onready var flashlight_motion_pivot: Node3D = $Head/CameraEffectsPivot/Camera/FlashlightMotionPivot
@onready var flashlight_locomotion_pivot: Node3D = $Head/CameraEffectsPivot/Camera/FlashlightMotionPivot/FlashlightLocomotionPivot
@onready var flashlight_strafe_pivot: Node3D = $Head/CameraEffectsPivot/Camera/FlashlightMotionPivot/FlashlightLocomotionPivot/FlashlightStrafePivot
@onready var flashlight_collision_pivot: Node3D = $Head/CameraEffectsPivot/Camera/FlashlightMotionPivot/FlashlightLocomotionPivot/FlashlightStrafePivot/FlashlightCollisionPivot
@onready var flashlight_physical_pivot: Node3D = $Head/CameraEffectsPivot/Camera/FlashlightMotionPivot/FlashlightLocomotionPivot/FlashlightStrafePivot/FlashlightCollisionPivot/FlashlightPhysicalPivot

@onready var stair_ray: RayCast3D = get_node_or_null("Leg/stair_ray") as RayCast3D
@onready var stair_max: RayCast3D = get_node_or_null("Leg/stair_max") as RayCast3D

@onready var footstep_sound: AudioStreamPlayer3D = get_node_or_null("FootstepSound") as AudioStreamPlayer3D
@onready var breathing_sound: AudioStreamPlayer3D = get_node_or_null("BreathingSound") as AudioStreamPlayer3D
@onready var first_encounter_sound: AudioStreamPlayer = get_node_or_null("FirstEncounterSound") as AudioStreamPlayer
@onready var heartbeat_sound: AudioStreamPlayer = get_node_or_null("HeartbeatSound") as AudioStreamPlayer
@onready var denied_flashlight_sound: AudioStreamPlayer = get_node_or_null("DeniedFlashlightSound") as AudioStreamPlayer
@onready var flashlight_toggle_sound: AudioStreamPlayer = get_node_or_null("FlashlightToggleSound") as AudioStreamPlayer
@onready var flashlight_off_sound: AudioStreamPlayer = get_node_or_null("FlashlightOffSound") as AudioStreamPlayer
@onready var _flashlight_instruction: HBoxContainer = get_node_or_null("InteractionPrompt/PromptStack/FlashlightInstruction") as HBoxContainer

# Flashlight
@onready var flashlight: SpotLight3D = $Head/CameraEffectsPivot/Camera/FlashlightMotionPivot/FlashlightLocomotionPivot/FlashlightStrafePivot/FlashlightCollisionPivot/FlashlightPhysicalPivot/Flashlight/Light
@onready var flashlight_mount: Node3D = $Head/CameraEffectsPivot/Camera/FlashlightMotionPivot/FlashlightLocomotionPivot/FlashlightStrafePivot/FlashlightCollisionPivot/FlashlightPhysicalPivot/Flashlight
@onready var flashlight_lens_mesh: MeshInstance3D = $Head/CameraEffectsPivot/Camera/FlashlightMotionPivot/FlashlightLocomotionPivot/FlashlightStrafePivot/FlashlightCollisionPivot/FlashlightPhysicalPivot/Flashlight/Lens
@onready var flashlight_body_mesh: MeshInstance3D = $Head/CameraEffectsPivot/Camera/FlashlightMotionPivot/FlashlightLocomotionPivot/FlashlightStrafePivot/FlashlightCollisionPivot/FlashlightPhysicalPivot/Flashlight/Body

var camera_effect_start_position: Vector3


## Called by EnemyCatchDeath to permanently freeze player input and movement.
## Sets a flag checked in _physics_process and _unhandled_input so the freeze
## survives physics ticks without disabling the node entirely (which would
## break scene visibility and child nodes).
var _death_frozen: bool = false


func freeze_for_death() -> void:
	if _death_frozen:
		return
	_death_frozen = true
	velocity = Vector3.ZERO
	# Kill any in-progress sprint FOV tween so it doesn't restore FOV.
	if _sprint_fov_tween != null and _sprint_fov_tween.is_running():
		_sprint_fov_tween.kill()
	# Stop any movement or tension audio loops that would compete with death audio.
	for sfx_player: Node in [breathing_sound, footstep_sound, heartbeat_sound, first_encounter_sound]:
		if sfx_player != null and sfx_player.has_method(&"stop") and sfx_player.get(&"playing"):
			sfx_player.call(&"stop")
	# Prevent interaction prompts or stray clicks from firing during the death sequence.
	var interaction_ray := get_node_or_null("Head/CameraEffectsPivot/Camera/RayCast3D") as Node
	if interaction_ray != null:
		interaction_ray.set_process(false)
	var interaction_prompt := get_node_or_null("InteractionPrompt") as CanvasLayer
	if interaction_prompt != null:
		interaction_prompt.visible = false
	print("[Player] Frozen for death sequence.")


func on_enemy_active_chase_started() -> void:
	if _first_chase_sprint_tutorial_started or _room3_cutscene_active:
		return
	_first_chase_sprint_tutorial_started = true
	if is_instance_valid(_cinematic_tutorial_controller):
		_cinematic_tutorial_controller.call(&"activate")


func set_room3_cutscene_active(active: bool) -> void:
	_room3_cutscene_active = active
	if active:
		turn_off_flashlight(true)
		if is_instance_valid(flashlight_mount):
			flashlight_mount.visible = false
	elif is_instance_valid(flashlight_mount):
		flashlight_mount.visible = has_flashlight


func turn_off_flashlight(play_sound: bool = true) -> void:
	var was_on: bool = (
		has_flashlight
		and (
			_flashlight_light_user_visible
			or (is_instance_valid(flashlight) and flashlight.visible)
		)
	)
	_flashlight_light_user_visible = false
	if is_instance_valid(flashlight):
		flashlight.visible = false
		flashlight.transform = _flashlight_light_authored_local_transform
	if play_sound and was_on and is_instance_valid(flashlight_off_sound):
		flashlight_off_sound.play()


func collect_screwdriver() -> void:
	has_screwdriver = true


func set_qte_active(active: bool) -> void:
	_qte_active = active
	if active:
		velocity = Vector3.ZERO
	if _death_frozen:
		return
	var interaction_ray := get_node_or_null("Head/CameraEffectsPivot/Camera/RayCast3D") as Node
	if interaction_ray != null:
		interaction_ray.set_process(not active)
	var interaction_prompt := get_node_or_null("InteractionPrompt") as CanvasLayer
	if interaction_prompt != null:
		interaction_prompt.visible = not active


func request_door3_peek_tutorial() -> void:
	if is_instance_valid(_cinematic_tutorial_controller):
		_cinematic_tutorial_controller.call(&"request_door3_peek_tutorial")


func is_sprinting_active() -> bool:
	return _was_sprinting


func is_slow_walking_active() -> bool:
	return _slow_walk_state_active


func is_peeking_active() -> bool:
	# Confirm the camera has visibly leaned, rather than completing on Q/E input alone.
	var peek_input: float = Input.get_axis("peek_left", "peek_right")
	return (
		not is_zero_approx(peek_input)
		and not is_looking_behind
		and absf(current_peek_angle) >= deg_to_rad(PEEK_ANGLE * 0.5)
		and current_peek_angle * peek_input > 0.0
	)


func is_looking_behind_active(minimum_angle_degrees: float = 145.0) -> bool:
	return (
		is_looking_behind
		and absf(current_look_angle) >= deg_to_rad(clampf(minimum_angle_degrees, 0.0, 180.0))
	)


func _ready() -> void:
	add_to_group(&"player")
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	camera_effect_start_position = camera_effect_pivot.position
	camera_start_position = camera.position
	_normal_camera_fov = camera.fov
	prev_bob_y = 0.0
	if footstep_sound != null:
		_walking_footstep_volume_db = footstep_sound.volume_db
		_walking_footstep_max_db = footstep_sound.max_db

	# Initialize flashlight
	_setup_flashlight_collision()
	_flashlight_lens_original_cast_shadow = flashlight_lens_mesh.cast_shadow
	_flashlight_body_original_cast_shadow = flashlight_body_mesh.cast_shadow
	_flashlight_lens_original_visible = flashlight_lens_mesh.visible
	_flashlight_body_original_visible = flashlight_body_mesh.visible
	_flashlight_original_light_visible = flashlight.visible
	_flashlight_light_user_visible = _flashlight_original_light_visible
	_flashlight_lens_original_transparency = flashlight_lens_mesh.transparency
	_flashlight_body_original_transparency = flashlight_body_mesh.transparency
	_flashlight_light_authored_local_transform = flashlight.transform
	_flashlight_previous_velocity = velocity
	# Keep the mount point anchored at the hand-space offset; obstruction
	# handling pivots around this point instead of pulling the model toward camera.
	flashlight_collision_pivot.position = flashlight_offset
	flashlight_mount.position = Vector3.ZERO

	# Peek collision detection
	peek_collision = ShapeCast3D.new()
	peek_collision.name = "PeekCollision"

	var peek_shape := SphereShape3D.new()
	peek_shape.radius = PEEK_COLLISION_RADIUS

	peek_collision.shape = peek_shape
	peek_collision.position = camera_effect_pivot.position + camera_start_position
	peek_collision.collision_mask = collision_mask
	peek_collision.add_exception(self)

	head.add_child(peek_collision)

	# Hide built-in flashlight at spawn until picked up
	has_flashlight = false
	flashlight_mount.visible = false
	flashlight.visible = false
	_flashlight_light_user_visible = false
	_flashlight_instruction_completed = false
	if is_instance_valid(_flashlight_instruction):
		_flashlight_instruction.hide()


## Exposes the actual beam source to enemy awareness checks.
func get_flashlight_light() -> SpotLight3D:
	return flashlight


func is_flashlight_on() -> bool:
	return (
		has_flashlight
		and is_instance_valid(flashlight)
		and _flashlight_light_user_visible
		and flashlight.is_visible_in_tree()
		and flashlight.light_energy > 0.0
	)


func _update_sprint_fov(is_sprinting: bool) -> void:
	if _sprint_fov_active == is_sprinting:
		return

	_sprint_fov_active = is_sprinting
	if _sprint_fov_tween != null and _sprint_fov_tween.is_running():
		_sprint_fov_tween.kill()

	var target_fov: float = _normal_camera_fov
	var transition_duration: float = sprint_fov_recovery_duration
	if is_sprinting:
		target_fov = minf(_normal_camera_fov + sprint_fov_increase, 179.0)
		transition_duration = sprint_fov_transition_duration

	_sprint_fov_tween = create_tween()
	_sprint_fov_tween.set_trans(Tween.TRANS_SINE)
	_sprint_fov_tween.set_ease(Tween.EASE_OUT)
	_sprint_fov_tween.tween_property(camera, "fov", target_fov, transition_duration)


func _trigger_landing_camera_impact(downward_speed: float, is_sprinting: bool) -> void:
	if downward_speed < landing_min_impact_speed:
		return

	var impact_strength: float = clampf(
		inverse_lerp(landing_min_impact_speed, landing_hard_impact_speed, downward_speed),
		0.0,
		1.0
	)
	var camera_dip: float = lerpf(
		landing_min_camera_dip,
		landing_max_camera_dip,
		impact_strength
	)
	if is_sprinting:
		camera_dip = minf(camera_dip * sprint_landing_impact_multiplier, landing_max_camera_dip)

	# Add impacts without allowing repeated falls to accumulate unbounded offset.
	_landing_camera_offset = maxf(
		_landing_camera_offset - camera_dip,
		-landing_max_camera_dip
	)
	_landing_camera_offset_velocity = minf(_landing_camera_offset_velocity, 0.0)


func _update_landing_camera_impact(delta: float) -> void:
	var spring_acceleration: float = (
		-_landing_camera_offset * landing_camera_spring_strength
		-_landing_camera_offset_velocity * landing_camera_spring_damping
	)
	_landing_camera_offset_velocity += spring_acceleration * delta
	_landing_camera_offset += _landing_camera_offset_velocity * delta
	if absf(_landing_camera_offset) < 0.0005 and absf(_landing_camera_offset_velocity) < 0.005:
		_landing_camera_offset = 0.0
		_landing_camera_offset_velocity = 0.0


# Setup a capsule proxy for the flashlight body, lens, and light origin.
func _setup_flashlight_collision() -> void:
	_flashlight_collision_shape = CapsuleShape3D.new()
	_flashlight_collision_shape.radius = FLASHLIGHT_COLLISION_PROXY_RADIUS
	_flashlight_collision_shape.height = FLASHLIGHT_COLLISION_PROXY_HEIGHT

	_flashlight_collision_query = PhysicsShapeQueryParameters3D.new()
	_flashlight_collision_query.shape = _flashlight_collision_shape
	_flashlight_collision_query.collision_mask = collision_mask
	_flashlight_collision_query.collide_with_bodies = true
	_flashlight_collision_query.collide_with_areas = false
	var excluded_rids: Array[RID] = [get_rid()]
	_flashlight_collision_query.exclude = excluded_rids

	_flashlight_light_source_ray_query = PhysicsRayQueryParameters3D.new()
	_flashlight_light_source_ray_query.collision_mask = collision_mask
	_flashlight_light_source_ray_query.collide_with_bodies = true
	_flashlight_light_source_ray_query.collide_with_areas = false
	_flashlight_light_source_ray_query.hit_from_inside = true
	_flashlight_light_source_ray_query.exclude = excluded_rids

	_flashlight_light_source_point_query = PhysicsPointQueryParameters3D.new()
	_flashlight_light_source_point_query.collision_mask = collision_mask
	_flashlight_light_source_point_query.collide_with_bodies = true
	_flashlight_light_source_point_query.collide_with_areas = false
	_flashlight_light_source_point_query.exclude = excluded_rids


func _unhandled_input(event: InputEvent) -> void:
	if _death_frozen:
		return
	if event is InputEventMouseMotion and not is_looking_behind:
		_pending_mouse_motion += event.relative

	# R key: consume one spare battery and refill the flashlight.
	if event is InputEventKey:
		if event.pressed and not event.is_echo() and event.keycode == KEY_R:
			reload_flashlight()

	if event.is_action_pressed("ui_cancel"):
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func pickup_battery(target_battery: Node3D = null) -> void:
	if target_battery == null or not is_instance_valid(target_battery):
		return
	if not target_battery.is_in_group(&"battery_pickups"):
		return
	if global_position.distance_to(target_battery.global_position) > battery_pickup_range:
		return

	if spare_batteries >= max_spare_batteries:
		print("Battery inventory is full (", max_spare_batteries, ").")
		return

	spare_batteries += 1
	target_battery.queue_free()
	print("Battery picked up. Spare batteries: ", spare_batteries, "/", max_spare_batteries)
	_update_spare_ui()

func _update_spare_ui() -> void:
	var meter := get_tree().current_scene.find_child("BatteryMeter", true, false)
	if meter:
		meter.set_spares(spare_batteries, max_spare_batteries)

func reload_flashlight() -> void:
	if not has_flashlight:
		return

	if spare_batteries <= 0:
		print("No spare batteries.")
		if is_instance_valid(denied_flashlight_sound):
			denied_flashlight_sound.play()
		var meter := get_tree().current_scene.find_child("BatteryMeter", true, false)
		if meter != null and meter.has_method("show_no_spare_alert"):
			meter.call("show_no_spare_alert")
		return

	if current_battery >= max_battery:
		print("Flashlight battery is already full.")
		return

	spare_batteries -= 1
	current_battery = max_battery
	print("Flashlight reloaded. Spare batteries: ", spare_batteries)
	_update_spare_ui()


func collect_flashlight() -> void:
	if has_flashlight:
		return
	has_flashlight = true
	flashlight_mount.visible = true
	_flashlight_light_user_visible = false
	flashlight.visible = false
	if not _flashlight_instruction_completed:
		if is_instance_valid(_flashlight_instruction):
			_flashlight_instruction.show()


func _apply_pending_mouse_look() -> void:
	var mouse_motion: Vector2 = _pending_mouse_motion
	_pending_mouse_motion = Vector2.ZERO
	if is_looking_behind or mouse_motion.length_squared() <= 0.0:
		return

	var yaw_delta: float = -mouse_motion.x * SENSITIVITY
	rotate_y(yaw_delta)
	_look_input_rotation_delta.x += yaw_delta

	var previous_pitch: float = mouse_pitch
	mouse_pitch = clampf(
		mouse_pitch - mouse_motion.y * SENSITIVITY,
		deg_to_rad(-85.0),
		deg_to_rad(85.0)
	)
	head.rotation.x = mouse_pitch
	_look_input_rotation_delta.y += mouse_pitch - previous_pitch


func _check_first_enemy_sighting(delta: float) -> void:
	if _first_enemy_encounter_sound_played or first_encounter_sound == null or first_encounter_sound.stream == null:
		return

	_first_enemy_sight_check_timer -= delta
	if _first_enemy_sight_check_timer > 0.0:
		return
	_first_enemy_sight_check_timer = FIRST_ENEMY_SIGHT_CHECK_INTERVAL

	for perception: Node in get_tree().get_nodes_in_group(&"enemy_listeners"):
		if not is_instance_valid(perception):
			continue

		var enemy := perception.get_parent() as CharacterBody3D
		if enemy != null and _is_enemy_visible_to_player(enemy):
			_first_enemy_encounter_sound_played = true
			first_encounter_sound.play()
			_queue_heartbeat_start()
			return


func _queue_heartbeat_start() -> void:
	await get_tree().create_timer(HEARTBEAT_START_DELAY).timeout
	_start_heartbeat_fade_out()


func _start_heartbeat_fade_out() -> void:
	if heartbeat_sound == null or heartbeat_sound.stream == null or heartbeat_sound.playing:
		return
	heartbeat_sound.play()
	var stream_length: float = heartbeat_sound.stream.get_length()
	if stream_length <= 0.0:
		return

	var fade_duration: float = minf(HEARTBEAT_FADE_OUT_DURATION, stream_length)
	var fade_start_delay: float = maxf(stream_length - fade_duration, 0.0)
	if fade_start_delay > 0.0:
		await get_tree().create_timer(fade_start_delay).timeout

	if not is_instance_valid(heartbeat_sound) or not heartbeat_sound.playing:
		return

	var fade_tween := create_tween()
	fade_tween.tween_property(heartbeat_sound, "volume_db", HEARTBEAT_FADE_OUT_DB, fade_duration)
	await fade_tween.finished
	if is_instance_valid(heartbeat_sound):
		heartbeat_sound.stop()


func _is_enemy_visible_to_player(enemy: CharacterBody3D) -> bool:
	var enemy_body_shape := enemy.get_node_or_null("CollisionShape3D") as CollisionShape3D
	var enemy_center: Vector3 = enemy_body_shape.global_position if enemy_body_shape != null else enemy.global_position + Vector3.UP * 0.9
	var camera_right: Vector3 = Vector3(
		camera.global_transform.basis.x.x,
		0.0,
		camera.global_transform.basis.x.z
	).normalized()
	var excluded_rids: Array[RID] = [get_rid()]

	# Require the whole body to fit in view and stay unobstructed across its width.
	for height_offset: float in [-0.6, -0.3, 0.0, 0.3, 0.6]:
		for width_offset: float in [-0.24, 0.0, 0.24]:
			var sample_position: Vector3 = (
				enemy_center
				+ Vector3.UP * height_offset
				+ camera_right * width_offset
			)
			if not camera.is_position_in_frustum(sample_position):
				return false

			var query := PhysicsRayQueryParameters3D.create(
				camera.global_position,
				sample_position,
				0xFFFFFFFF,
				excluded_rids
			)
			var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
			if hit.is_empty() or hit.get("collider") != enemy:
				return false

	return true


func _physics_process(delta: float) -> void:
	if _death_frozen:
		return
	_apply_pending_mouse_look()
	_check_first_enemy_sighting(delta)

	# QTE active: freeze movement but allow mouse look so the player can
	# watch Matthias. Gravity still acts so we don't float off the floor.
	if _qte_active:
		velocity.x = 0.0
		velocity.z = 0.0
		if is_on_floor():
			velocity.y = 0.0
		else:
			velocity += get_gravity() * delta
		move_and_slide()
		_update_landing_camera_impact(delta)
		return

	# Flashlight toggle (disabled until flashlight is picked up)
	if has_flashlight and Input.is_action_just_pressed("Light"):
		if not _flashlight_light_user_visible and current_battery <= 0.0:
			print("Flashlight battery is empty. Press R after picking up a battery.")
		else:
			_flashlight_light_user_visible = not _flashlight_light_user_visible
			flashlight.visible = _flashlight_light_user_visible
			if _flashlight_light_user_visible:
				if flashlight_toggle_sound != null:
					flashlight_toggle_sound.play()
				_flashlight_instruction_completed = true
				if is_instance_valid(_flashlight_instruction):
					_flashlight_instruction.hide()
			elif flashlight_off_sound != null:
				flashlight_off_sound.play()

	# Drain charge only while the flashlight is switched on.
	if has_flashlight and _flashlight_light_user_visible:
		current_battery = maxf(current_battery - battery_drain_rate * delta, 0.0)
		if current_battery <= 0.0:
			_flashlight_light_user_visible = false
			flashlight.visible = false
			if flashlight_off_sound != null:
				flashlight_off_sound.play()
			print("Flashlight battery empty.")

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
	_update_sprint_fov(is_sprinting)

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

	# Resolve horizontal movement into camera-relative axes so lateral momentum
	# can be tuned independently without changing forward sprint response.
	var horizontal_velocity := Vector3(velocity.x, 0.0, velocity.z)
	var forward_axis: Vector3 = -global_transform.basis.z
	forward_axis.y = 0.0
	forward_axis = forward_axis.normalized()
	var lateral_axis: Vector3 = global_transform.basis.x
	lateral_axis.y = 0.0
	lateral_axis = lateral_axis.normalized()
	var forward_velocity: float = horizontal_velocity.dot(forward_axis)
	var lateral_velocity: float = horizontal_velocity.dot(lateral_axis)
	var target_speed: float = speed
	if is_sprinting and input_dir.y < 0.0:
		target_speed *= backward_sprint_multiplier
	var target_forward_velocity: float = input_dir.y * target_speed
	var target_lateral_velocity: float = input_dir.x * target_speed
	var forward_is_decelerating: bool = absf(target_forward_velocity) < absf(forward_velocity)
	var lateral_is_decelerating: bool = absf(target_lateral_velocity) < absf(lateral_velocity)
	var has_sprint_momentum: bool = (
		_was_sprinting or horizontal_velocity.length() > WALK_SPEED + 0.01
	)
	var forward_rate: float
	if forward_is_decelerating:
		forward_rate = sprint_deceleration if has_sprint_momentum else walking_deceleration
	else:
		forward_rate = sprint_acceleration if is_sprinting else walking_acceleration
	var lateral_rate: float
	if has_sprint_momentum:
		lateral_rate = sprint_lateral_deceleration if lateral_is_decelerating else sprint_lateral_acceleration
	else:
		lateral_rate = walking_deceleration if lateral_is_decelerating else walking_acceleration

	forward_velocity = move_toward(forward_velocity, target_forward_velocity, forward_rate * delta)
	lateral_velocity = move_toward(lateral_velocity, target_lateral_velocity, lateral_rate * delta)
	horizontal_velocity = forward_axis * forward_velocity + lateral_axis * lateral_velocity
	velocity.x = horizontal_velocity.x
	velocity.z = horizontal_velocity.z
	var sprint_state_did_change: bool = _was_sprinting != is_sprinting
	_was_sprinting = is_sprinting
	if sprint_state_did_change:
		sprint_state_changed.emit(is_sprinting)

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

	_update_landing_camera_impact(delta)
	var horizontal_speed: float = Vector2(velocity.x, velocity.z).length()

	if horizontal_speed > 0.1:
		t_bob += delta * horizontal_speed

		var on_stairs: bool = is_stair_step_edge or (has_stair_sensors and (stair_ray.is_colliding() or stair_max.is_colliding()))

		var camera_target: Vector3 = camera_start_position + _headbob(t_bob, on_stairs)
		camera_target.x += current_peek_offset
		camera_target.y += _landing_camera_offset

		var camera_follow_speed: float = 25.0 if on_stairs else 12.0

		camera.position = camera.position.lerp(
			camera_target,
			minf(delta * camera_follow_speed, 1.0)
		)

		if is_on_floor():
			_handle_footsteps(is_sprinting, is_slow_moving)

	else:
		t_bob = 0.0

		var idle_camera_target: Vector3 = camera_start_position
		idle_camera_target.x += current_peek_offset
		idle_camera_target.y += _landing_camera_offset

		camera.position = camera.position.lerp(
			idle_camera_target,
			minf(delta * 12.0, 1.0)
		)

		step_triggered = false
		prev_bob_y = 0.0

	camera.rotation.z = lerp_angle(camera.rotation.z, -current_peek_angle, peek_blend)

	var was_on_floor_before_slide: bool = is_on_floor()
	var downward_velocity_before_slide: float = velocity.y
	move_and_slide()
	_update_slow_walk_state(is_moving, is_slow_moving, is_sprinting)
	if not was_on_floor_before_slide and is_on_floor() and downward_velocity_before_slide < 0.0:
		_trigger_landing_camera_impact(-downward_velocity_before_slide, is_sprinting)

	# Update flashlight systems after camera movement and rotation
	_update_look_inertia(delta)
	_update_flashlight_locomotion(delta, is_sprinting)
	_update_flashlight_strafe(delta)

	# Phase 4 and Phase 5
	_update_flashlight_physical_motion(delta)
	_update_flashlight_collision(delta)
	_update_flashlight_light_source_occlusion()

	_update_footstep_noise(delta, is_sprinting, is_slow_moving)


# Resolve the complete intended flashlight pose against nearby geometry.
func _update_flashlight_collision(delta: float) -> void:
	if _flashlight_collision_query == null:
		return

	# Reset to the original hand-space anchor before calculating the intended pose.
	flashlight_collision_pivot.position = flashlight_offset
	flashlight_collision_pivot.rotation = Vector3.ZERO
	var intended_transform: Transform3D = _get_flashlight_proxy_transform()
	var mount_basis: Basis = flashlight_mount.global_transform.basis.orthonormalized()
	# The lens/beam points along local -Z, so local +Z is backward toward the player.
	var backward_direction: Vector3 = mount_basis.z

	if _flashlight_proxy_intersects(intended_transform):
		var solution: Dictionary = _find_safe_flashlight_retraction(
			intended_transform,
			backward_direction
		)
		var target_retraction: float = float(solution["distance"])
		var has_clear_pose: bool = bool(solution["clear"])
		var was_blocked: bool = _flashlight_collision_blocked
		_flashlight_collision_blocked = not has_clear_pose
		if _flashlight_collision_blocked:
			# The maximum candidate is still obstructed; keep the bounded retreat,
			# but mark it unsafe and hide the model immediately.
			if not was_blocked:
				push_warning("Flashlight remains obstructed at its maximum retraction distance.")
			_flashlight_collision_retraction = target_retraction
			_apply_flashlight_collision_retraction(backward_direction)
			_update_flashlight_no_clearance_fallback(delta, false)
			return
		else:
			var retracted_step: float = move_toward(
				_flashlight_collision_retraction,
				target_retraction,
				flashlight_collision_retraction_speed * delta
			)
			if _flashlight_retraction_pose_is_clear(intended_transform, backward_direction, retracted_step):
				_flashlight_collision_retraction = retracted_step
			else:
				# If the eased step still overlaps, take the nearest known clear pose
				# immediately; collision safety takes priority over easing.
				_flashlight_collision_retraction = target_retraction
		_apply_flashlight_collision_retraction(backward_direction)
		_update_flashlight_no_clearance_fallback(delta, true)
		return

	_flashlight_collision_blocked = false
	# Smoothly recover only if the candidate pose remains clear.
	var recovered_retraction: float = move_toward(
		_flashlight_collision_retraction,
		0.0,
		flashlight_collision_recovery_speed * delta
	)
	if _flashlight_retraction_pose_is_clear(intended_transform, backward_direction, recovered_retraction):
		_flashlight_collision_retraction = recovered_retraction
	else:
		# The unretracted intended pose was verified clear, so snap to that known-safe
		# candidate instead of keeping a stale retraction from an earlier orientation.
		_flashlight_collision_retraction = 0.0
	_apply_flashlight_collision_retraction(backward_direction)
	_update_flashlight_no_clearance_fallback(delta, true)


func _update_flashlight_no_clearance_fallback(delta: float, pose_is_clear: bool) -> void:
	if not pose_is_clear:
		_flashlight_no_clearance_clear_time = 0.0
		if not _flashlight_no_clearance_fallback_active:
			_flashlight_no_clearance_fallback_active = true
			_set_flashlight_fallback_shadow_casting_disabled(true)
		_set_flashlight_model_fade_target(1.0)
		_advance_flashlight_model_fade(delta)
		return

	if _flashlight_no_clearance_fallback_active:
		_flashlight_no_clearance_clear_time += maxf(delta, 0.0)
		if _flashlight_no_clearance_clear_time < FLASHLIGHT_NO_CLEARANCE_REENTRY_DELAY:
			_advance_flashlight_model_fade(delta)
			return

		# Restore original shadow and visibility settings before fading the model in.
		_set_flashlight_fallback_shadow_casting_disabled(false)
		flashlight_lens_mesh.visible = _flashlight_lens_original_visible
		flashlight_body_mesh.visible = _flashlight_body_original_visible
		_flashlight_no_clearance_fallback_active = false
		_flashlight_no_clearance_clear_time = 0.0
		_set_flashlight_model_fade_target(0.0)

	_advance_flashlight_model_fade(delta)


func _set_flashlight_model_fade_target(target_transparency: float) -> void:
	if is_equal_approx(_flashlight_fade_target_transparency, target_transparency):
		return
	_flashlight_fade_start_transparency = _flashlight_fallback_transparency
	_flashlight_fade_elapsed = 0.0
	_flashlight_fade_target_transparency = target_transparency


func _advance_flashlight_model_fade(delta: float) -> void:
	if is_equal_approx(
		_flashlight_fallback_transparency,
		_flashlight_fade_target_transparency
	):
		return

	var fading_out: bool = _flashlight_fade_target_transparency > _flashlight_fade_start_transparency
	var duration: float = (
		FLASHLIGHT_MODEL_FADE_OUT_DURATION
		if fading_out
		else FLASHLIGHT_MODEL_FADE_IN_DURATION
	)
	_flashlight_fade_elapsed = minf(
		_flashlight_fade_elapsed + maxf(delta, 0.0),
		duration
	)
	var t: float = _flashlight_fade_elapsed / duration
	var eased_t: float
	if fading_out:
		# Ease-out quadratic: quick initial retreat from view, with a soft finish.
		eased_t = 1.0 - (1.0 - t) * (1.0 - t)
	else:
		# Smoothstep gives the recovery fade a gentle start and finish.
		eased_t = t * t * (3.0 - 2.0 * t)

	_flashlight_fallback_transparency = lerpf(
		_flashlight_fade_start_transparency,
		_flashlight_fade_target_transparency,
		eased_t
	)
	_apply_flashlight_model_transparency()

	if (
		_flashlight_fade_target_transparency >= 1.0
		and _flashlight_fallback_transparency >= 1.0
	):
		if _flashlight_lens_original_visible:
			flashlight_lens_mesh.visible = false
		if _flashlight_body_original_visible:
			flashlight_body_mesh.visible = false


func _apply_flashlight_model_transparency() -> void:
	var lens_transparency: float = lerpf(
		_flashlight_lens_original_transparency,
		1.0,
		_flashlight_fallback_transparency
	)
	var body_transparency: float = lerpf(
		_flashlight_body_original_transparency,
		1.0,
		_flashlight_fallback_transparency
	)
	if not is_equal_approx(flashlight_lens_mesh.transparency, lens_transparency):
		flashlight_lens_mesh.transparency = lens_transparency
	if not is_equal_approx(flashlight_body_mesh.transparency, body_transparency):
		flashlight_body_mesh.transparency = body_transparency


func _set_flashlight_fallback_shadow_casting_disabled(disabled: bool) -> void:
	if _flashlight_fallback_shadows_disabled == disabled:
		return

	if disabled:
		flashlight_lens_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flashlight_body_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	else:
		flashlight_lens_mesh.cast_shadow = _flashlight_lens_original_cast_shadow
		flashlight_body_mesh.cast_shadow = _flashlight_body_original_cast_shadow
	_flashlight_fallback_shadows_disabled = disabled


# Keep the enabled light source on the player side of geometry after the full
# procedural pose is applied, without depending on the model fallback state.
func _update_flashlight_light_source_occlusion() -> void:
	if _flashlight_light_source_ray_query == null:
		return

	# A manually disabled light needs no collision query. Restore its authored
	# transform so a prior correction cannot persist through the OFF state.
	if not flashlight.visible:
		flashlight.transform = _flashlight_light_authored_local_transform
		return

	# Always begin from the Inspector-authored transform so corrections never stack.
	flashlight.transform = _flashlight_light_authored_local_transform
	var intended_transform: Transform3D = flashlight.global_transform
	var intended_position: Vector3 = intended_transform.origin
	var anchor_position: Vector3 = head.global_position
	var anchor_to_source: Vector3 = intended_position - anchor_position
	var anchor_distance: float = anchor_to_source.length()
	if anchor_distance <= 0.0001:
		_flashlight_light_source_failure_reported = true
		_handle_unverified_flashlight_light_source(intended_transform)
		return

	_flashlight_light_source_ray_query.from = anchor_position
	_flashlight_light_source_ray_query.to = intended_position
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(
		_flashlight_light_source_ray_query
	)
	if hit.is_empty():
		_flashlight_light_last_safe_world_position = intended_position
		_flashlight_light_has_last_safe_position = true
		_flashlight_light_source_failure_reported = false
		return

	var hit_position: Vector3 = hit.get("position", intended_position)
	var hit_normal: Vector3 = hit.get("normal", Vector3.ZERO)
	var ray_direction: Vector3 = anchor_to_source / anchor_distance
	var distance_to_hit: float = anchor_position.distance_to(hit_position)
	if hit_normal.length_squared() <= 0.000001 or distance_to_hit <= FLASHLIGHT_LIGHT_SOURCE_CLEARANCE:
		_handle_unverified_flashlight_light_source(intended_transform)
		return

	# Stop just before the first surface, on the player-facing side of the hit.
	flashlight.global_position = hit_position - ray_direction * FLASHLIGHT_LIGHT_SOURCE_CLEARANCE
	_flashlight_light_last_safe_world_position = flashlight.global_position
	_flashlight_light_has_last_safe_position = true
	_flashlight_light_source_failure_reported = false


func _handle_unverified_flashlight_light_source(intended_transform: Transform3D) -> void:
	var direct_space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var fallback_position: Vector3 = intended_transform.origin
	var has_safe_fallback: bool = false

	# Only use point checks in this exceptional path (for example, when the ray
	# begins inside a collider and cannot provide a usable surface normal).
	if _flashlight_light_has_last_safe_position:
		if _flashlight_position_is_reachable_from_anchor(
			_flashlight_light_last_safe_world_position,
			direct_space_state
		):
			fallback_position = _flashlight_light_last_safe_world_position
			has_safe_fallback = true

	if not has_safe_fallback:
		var body_center: Vector3 = global_position + Vector3.UP * 0.8
		if _flashlight_point_is_clear(body_center, direct_space_state):
			fallback_position = body_center
			has_safe_fallback = true

	if not has_safe_fallback:
		var lower_body_point: Vector3 = global_position + Vector3.UP * 0.35
		if _flashlight_point_is_clear(lower_body_point, direct_space_state):
			fallback_position = lower_body_point
			has_safe_fallback = true

	if has_safe_fallback:
		flashlight.global_position = fallback_position
		_flashlight_light_last_safe_world_position = fallback_position
		_flashlight_light_has_last_safe_position = true
		# The point is clear, but an obstructed anchor prevented proving a clear
		# path from the player. Keep that exceptional condition visible in Output.
		if not _flashlight_light_source_failure_reported:
			push_warning(
				"Flashlight light-source anchor is obstructed; using a point-validated player-side fallback."
			)
		_flashlight_light_source_failure_reported = true
		return

	# No point has been verified clear. Keep the light enabled and report the
	# unresolved anchor condition instead of claiming this position is safe.
	if not _flashlight_light_source_failure_reported:
		push_warning(
			"Flashlight light-source anchor is obstructed; no safe source position was verified."
		)
	_flashlight_light_source_failure_reported = true


func _flashlight_point_is_clear(
	point: Vector3,
	direct_space_state: PhysicsDirectSpaceState3D
) -> bool:
	_flashlight_light_source_point_query.position = point
	return direct_space_state.intersect_point(_flashlight_light_source_point_query, 1).is_empty()


func _flashlight_position_is_reachable_from_anchor(
	point: Vector3,
	direct_space_state: PhysicsDirectSpaceState3D
) -> bool:
	if not _flashlight_point_is_clear(point, direct_space_state):
		return false
	var anchor_position: Vector3 = head.global_position
	var anchor_to_point: Vector3 = point - anchor_position
	if anchor_to_point.length_squared() <= 0.000001:
		return false
	_flashlight_light_source_ray_query.from = anchor_position
	_flashlight_light_source_ray_query.to = point
	return direct_space_state.intersect_ray(_flashlight_light_source_ray_query).is_empty()


func _get_flashlight_proxy_transform() -> Transform3D:
	var mount_basis: Basis = flashlight_mount.global_transform.basis.orthonormalized()
	var proxy_basis := Basis(mount_basis.x, mount_basis.z, -mount_basis.y)
	var proxy_position: Vector3 = (
		flashlight_mount.global_position
		+ mount_basis.z * FLASHLIGHT_COLLISION_PROXY_FORWARD_OFFSET
	)
	return Transform3D(proxy_basis, proxy_position)


func _find_safe_flashlight_retraction(
	intended_transform: Transform3D,
	backward_direction: Vector3
) -> Dictionary:
	var max_retraction: float = flashlight_collision_max_retraction
	var colliding_distance: float = 0.0
	var clear_distance: float = max_retraction
	var found_clear_pose: bool = false
	var probe_distance: float = minf(0.02, max_retraction)

	# Exponential search followed by a short binary refinement finds the nearest
	# clear candidate without sweeping from the camera or testing every increment.
	while probe_distance > 0.0:
		if _flashlight_retraction_pose_is_clear(intended_transform, backward_direction, probe_distance):
			clear_distance = probe_distance
			found_clear_pose = true
			break

		colliding_distance = probe_distance
		if probe_distance >= max_retraction:
			break
		probe_distance = minf(probe_distance * 2.0, max_retraction)

	if not found_clear_pose:
		return {"distance": max_retraction, "clear": false}

	for _iteration: int in range(6):
		var midpoint: float = (colliding_distance + clear_distance) * 0.5
		if _flashlight_retraction_pose_is_clear(intended_transform, backward_direction, midpoint):
			clear_distance = midpoint
		else:
			colliding_distance = midpoint
	return {"distance": clear_distance, "clear": true}


func _flashlight_retraction_pose_is_clear(
	intended_transform: Transform3D,
	backward_direction: Vector3,
	retraction_distance: float
) -> bool:
	var candidate_transform := intended_transform
	candidate_transform.origin += backward_direction * retraction_distance
	return not _flashlight_proxy_intersects(candidate_transform)


func _apply_flashlight_collision_retraction(backward_direction: Vector3) -> void:
	var collision_parent := flashlight_collision_pivot.get_parent_node_3d()
	var local_retraction: Vector3 = (
		collision_parent.global_transform.basis.inverse()
		* backward_direction
		* _flashlight_collision_retraction
	)
	flashlight_collision_pivot.position = flashlight_offset + local_retraction
	# This pivot is positional only: preserve its intended rotation and scale.
	flashlight_collision_pivot.rotation = Vector3.ZERO


func _flashlight_proxy_intersects(proxy_transform: Transform3D) -> bool:
	_flashlight_collision_query.transform = proxy_transform
	return not get_world_3d().direct_space_state.intersect_shape(
		_flashlight_collision_query,
		1
	).is_empty()


# Apply spring-damped visual offsets without delaying the mouse-controlled look.
func _update_look_inertia(delta: float) -> void:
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
	var camera_target_offset: Vector2 = target_offset * camera_look_inertia_scale
	var max_camera_vertical_offset: float = max_vertical_offset * camera_look_inertia_scale
	var max_camera_horizontal_offset: float = max_horizontal_offset * camera_look_inertia_scale

	# Small fixed substeps keep the spring stable across frame rates and brief hitches.
	var remaining: float = delta

	while remaining > 0.0:
		var step: float = minf(remaining, 1.0 / 120.0)

		var acceleration: Vector2 = (
			(target_offset - _flashlight_look_offset) * look_inertia_spring_strength
			- _flashlight_look_velocity * look_inertia_damping
		)
		var camera_acceleration: Vector2 = (
			(camera_target_offset - _camera_look_offset) * look_inertia_spring_strength
			- _camera_look_velocity * look_inertia_damping
		)

		_flashlight_look_velocity += acceleration * step
		_flashlight_look_offset += _flashlight_look_velocity * step
		_camera_look_velocity += camera_acceleration * step
		_camera_look_offset += _camera_look_velocity * step
		remaining -= step

		_flashlight_look_offset.x = clampf(_flashlight_look_offset.x, -max_vertical_offset, max_vertical_offset)
		_flashlight_look_offset.y = clampf(_flashlight_look_offset.y, -max_horizontal_offset, max_horizontal_offset)
		_camera_look_offset.x = clampf(
			_camera_look_offset.x,
			-max_camera_vertical_offset,
			max_camera_vertical_offset
		)
		_camera_look_offset.y = clampf(
			_camera_look_offset.y,
			-max_camera_horizontal_offset,
			max_camera_horizontal_offset
		)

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

	# A slightly uneven, slowly modulated cycle keeps the existing breath motion
	# smooth while avoiding a perfectly mechanical sine wave.
	_flashlight_breathing_time += (
		delta * flashlight_breathing_speed * TAU
	)
	var breathing_phase: float = (
		_flashlight_breathing_time
		+ sin(_flashlight_breathing_time * 0.13) * 0.04
	)
	var breathing_wave: float = (
		sin(breathing_phase)
		+ sin(breathing_phase * 2.0 - 0.55) * 0.12
	)

	var breathing_position: float = (
		breathing_wave
		* flashlight_breathing_amplitude
		* _flashlight_idle_weight
	)

	var breathing_rotation: float = (
		sin(breathing_phase - 0.3)
		* deg_to_rad(flashlight_breathing_rotation_degrees)
		* _flashlight_idle_weight
	)
	var camera_breathing_offset := Vector3(
		sin(breathing_phase - 1.15)
		* camera_breathing_lateral_amplitude
		* _flashlight_idle_weight,
		breathing_wave
		* camera_breathing_vertical_amplitude
		* _flashlight_idle_weight,
		0.0
	)
	var camera_breathing_pitch: float = (
		sin(breathing_phase - 0.3)
		* deg_to_rad(camera_breathing_pitch_degrees)
		* _flashlight_idle_weight
	)
	camera_effect_pivot.position = camera_effect_start_position + camera_breathing_offset
	camera_effect_pivot.rotation = Vector3(
		_camera_look_offset.x + camera_breathing_pitch,
		_camera_look_offset.y,
		0.0
	)

	# Physical inertia and breathing share one pivot; the mount remains at its
	# initialized baseline while collision correction owns the parent pivot.
	flashlight_physical_pivot.position = (
		_flashlight_inertia_position + Vector3(0.0, breathing_position, 0.0)
	)
	flashlight_physical_pivot.rotation = (
		_flashlight_inertia_rotation + Vector3(breathing_rotation, 0.0, 0.0)
	)


# Prevent camera from clipping through walls while peeking
func _get_safe_peek_offset(peek_input: float) -> float:
	if is_zero_approx(peek_input):
		return 0.0

	peek_collision.position = camera_effect_pivot.position + camera_start_position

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


func _handle_footsteps(is_sprinting: bool, is_slow_moving: bool = false) -> void:
	if is_slow_moving:
		step_triggered = false
		return

	var bob_y: float = camera.position.y - camera_start_position.y

	if bob_y < prev_bob_y and not step_triggered and bob_y < -BOB_AMP * 0.4:
		_play_footstep_sound(is_sprinting)
		step_triggered = true
	elif bob_y > prev_bob_y:
		step_triggered = false

	prev_bob_y = bob_y


func _play_footstep_sound(is_sprinting: bool) -> void:
	if footstep_sound != null and footstep_sound.stream != null:
		var volume_boost_db: float = SPRINT_FOOTSTEP_VOLUME_BOOST_DB if is_sprinting else 0.0
		footstep_sound.volume_db = _walking_footstep_volume_db + volume_boost_db
		footstep_sound.max_db = _walking_footstep_max_db + volume_boost_db

		var base_pitch: float = 1.15 if is_sprinting else 0.95

		footstep_sound.pitch_scale = randf_range(
			base_pitch - 0.05,
			base_pitch + 0.05
		)

		footstep_sound.play()
		audible_footstep.emit()


func _update_slow_walk_state(is_moving: bool, is_slow_moving: bool, is_sprinting: bool) -> void:
	var is_active: bool = (
		is_moving
		and is_slow_moving
		and not is_sprinting
		and is_on_floor()
		and is_equal_approx(speed, SLOW_WALK_SPEED)
		and Vector2(velocity.x, velocity.z).length() > 0.1
	)
	if _slow_walk_state_active == is_active:
		return
	_slow_walk_state_active = is_active


func _update_footstep_noise(delta: float, is_sprinting: bool, is_slow_moving: bool = false) -> void:
	var horizontal_speed: float = Vector2(velocity.x, velocity.z).length()

	if not is_on_floor() or horizontal_speed <= 0.1 or is_slow_moving:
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
	
