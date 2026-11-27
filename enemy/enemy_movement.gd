extends CharacterBody3D

## Horizontal movement speed while following a navigation path.
@export_range(0.0, 10.0, 0.1) var move_speed: float = 2.0
@export_range(0.0, 10.0, 0.1) var alert_investigate_speed: float = 2.6
@export_range(0.0, 10.0, 0.1) var chase_move_speed: float = 3.2
@export_range(0.5, 1.0, 0.05) var flashlight_discomfort_chase_speed_scale: float = 0.82
@export_range(0.1, 10.0, 0.1) var horizontal_acceleration: float = 3.0
@export_range(0.1, 20.0, 0.1) var horizontal_deceleration: float = 5.0
@export_range(30.0, 360.0, 5.0) var turn_speed_degrees: float = 180.0
@export_range(0.1, 1.0, 0.05) var step_up_height: float = 0.35

const TARGET_CHANGE_EPSILON: float = 0.1
const SETTLED_SPEED_THRESHOLD: float = 0.05
const CORNER_SLOWDOWN_START_ANGLE_DEGREES: float = 25.0
const CORNER_FULL_SLOWDOWN_ANGLE_DEGREES: float = 110.0
const MIN_CORNER_SPEED_RATIO: float = 0.5
const PHYSICAL_BLOCK_OBSERVATION_SECONDS: float = 1.25
const PHYSICAL_BLOCK_MIN_REQUESTED_SPEED: float = 0.2
const PHYSICAL_BLOCK_MIN_MOVEMENT_RATIO: float = 0.2
const PHYSICAL_BLOCK_MAX_FLOOR_NORMAL_DOT: float = 0.7
const DOOR_PASSAGE_WAIT_TIMEOUT_SECONDS: float = 4.0
const DOORWAY_STAGE_TIMEOUT_SECONDS: float = 12.0
const DOORWAY_PHYSICAL_BLOCK_TIMEOUT_SECONDS: float = 2.0
const DOORWAY_STAGE_POSITION_TOLERANCE: float = 0.06
const DOORWAY_SETTLED_SPEED_THRESHOLD: float = 0.08
const DOORWAY_FACING_DOT_THRESHOLD: float = 0.97
const DOORWAY_FACE_MOVE_ALIGNMENT_DOT: float = 0.70710678

enum DoorwayStage { NONE, BACK_OUT, ALIGN, FACE_TRAVERSE, TRAVERSE }

@onready var navigation_agent: NavigationAgent3D = $NavigationAgent3D

var _door_body_shape: CollisionShape3D
var _has_destination: bool = false
var _destination_reached: bool = false
var _destination_failed: bool = false
var _destination_arrival_pending: bool = false
var _chase_mode: bool = false
var _flashlight_discomfort_active: bool = false
var _urgent_investigate_mode: bool = false
var _path_update_frames_remaining: int = 0
var _door_waiting: bool = false
var _waiting_door: StaticBody3D
var _door_wait_elapsed: float = 0.0
var _open_doors_being_traversed: Array[StaticBody3D] = []
var _doorway_maneuver_active: bool = false
var _doorway_maneuver_door: StaticBody3D
var _doorway_maneuver_geometry: Dictionary = {}
var _doorway_maneuver_stage: DoorwayStage = DoorwayStage.NONE
var _doorway_maneuver_side_sign: float = 0.0
var _doorway_maneuver_traversal_sign: float = 0.0
var _doorway_maneuver_staging_depth: float = 0.0
var _doorway_maneuver_exit_depth: float = 0.0
var _doorway_pending_target: Vector3 = Vector3.ZERO
var _doorway_has_pending_target: bool = false
var _doorway_pending_reason: String = ""
var _trace_waiting_door_instance_id: int = 0
var _trace_last_ready_signal_connected: bool = false
var _trace_last_door_wait_snapshot_msec: int = 0
var _trace_last_doorway_snapshot_msec: int = 0
var _trace_stage_entered_msec: int = 0
var _doorway_physical_block_elapsed: float = 0.0
var _trace_previous_stage_error: float = INF
var _trace_align_calculation: Dictionary = {}
var _trace_physics_movement: Dictionary = {}
var _trace_active_destination_reason: String = ""
var _trace_last_next_path_position: Vector3 = Vector3.ZERO
var _trace_next_path_position_frame: int = -1
var _navigation_intent_horizontal_velocity: Vector3 = Vector3.ZERO
var _trace_last_navigation_snapshot_msec: int = 0
var _trace_previous_navigation_position: Vector3 = Vector3.ZERO
var _trace_previous_navigation_distance: float = INF
var _trace_has_previous_navigation_snapshot: bool = false
var _physical_block_elapsed: float = 0.0
var _physical_block_collider_id: int = 0
var _physical_block_collider_path: String = ""
var _physical_block_partial_path: bool = false
var _trace_last_partial_block_snapshot_msec: int = 0

func _ready() -> void:
	floor_snap_length = maxf(floor_snap_length, step_up_height + 0.05)
	_door_body_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if _door_body_shape == null or _door_body_shape.shape == null:
		push_warning("Enemy door approach detection needs the existing CollisionShape3D.")


func _physics_process(delta: float) -> void:
	_trace_align_calculation.clear()
	_navigation_intent_horizontal_velocity = Vector3.ZERO
	if not is_on_floor():
		velocity += get_gravity() * delta

	if _door_waiting:
		var wait_failure_reason: String = _get_door_wait_failure_reason(delta)
		if wait_failure_reason.is_empty():
			_approach_horizontal_speed(Vector3.ZERO, 0.0, delta)
		else:
			_fail_door_passage_wait(wait_failure_reason)
	elif _doorway_maneuver_active:
		if _doorway_maneuver_stage == DoorwayStage.TRAVERSE:
			_follow_doorway_traversal(delta)
		else:
			_follow_doorway_alignment(delta)
	elif _has_destination:
		if _path_update_frames_remaining > 0:
			_trace_last_next_path_position = navigation_agent.get_next_path_position()
			_trace_next_path_position_frame = Engine.get_physics_frames()
			_path_update_frames_remaining -= 1
		else:
			_follow_navigation_path(delta)
	else:
		_approach_horizontal_speed(Vector3.ZERO, 0.0, delta)

	var position_before_step_up: Vector3 = global_position
	var velocity_before_step_up: Vector3 = velocity
	var stepped_up: bool = _try_step_up(delta)
	var position_before_slide: Vector3 = global_position
	var velocity_before_slide: Vector3 = velocity
	move_and_slide()
	var position_after_slide: Vector3 = global_position
	var velocity_after_slide: Vector3 = velocity
	var slide_collisions: Array[Dictionary] = []
	for collision_index: int in range(get_slide_collision_count()):
		var collision: KinematicCollision3D = get_slide_collision(collision_index)
		var collider: Object = collision.get_collider()
		slide_collisions.append({
			"collider": collider.name if collider is Node else str(collider),
			"collider_path": str(collider.get_path()) if collider is Node else str(collider),
			"collider_id": collider.get_instance_id() if is_instance_valid(collider) else 0,
			"normal": collision.get_normal()
		})
	_trace_physics_movement = {
		"before_step_up_position": position_before_step_up,
		"before_step_up_velocity": velocity_before_step_up,
		"step_up_handled": stepped_up,
		"before_slide_position": position_before_slide,
		"before_slide_horizontal_velocity": Vector3(velocity_before_slide.x, 0.0, velocity_before_slide.z),
		"before_slide_velocity": velocity_before_slide,
		"after_slide_position": position_after_slide,
		"after_slide_horizontal_velocity": Vector3(velocity_after_slide.x, 0.0, velocity_after_slide.z),
		"after_slide_velocity": velocity_after_slide,
		"displacement": position_after_slide - position_before_step_up,
		"slide_displacement": position_after_slide - position_before_slide,
		"slide_collision_count": get_slide_collision_count(),
		"slide_collisions": slide_collisions
	}
	_update_physical_navigation_block(delta, position_before_step_up, position_after_slide, velocity_before_slide, slide_collisions)
	_update_doorway_maneuver_after_move(delta)
	_open_collided_doors()
	_release_cleared_door_passages()
	if stepped_up:
		apply_floor_snap()
	_trace_doorway_progress_snapshot()
	_trace_navigation_progress_snapshot()
	_trace_door_wait_reference_changes()


## Starts moving toward a world-space position using the NavigationAgent3D path.
func _trace(event: String) -> void:
	pass


func _trace_state_name() -> String:
	var chase_brain: Node = get_node_or_null("ChaseBrain")
	if chase_brain != null and chase_brain.has_method(&"get_state_name"):
		return str(chase_brain.call(&"get_state_name"))
	return "unknown"


func _trace_doorway_stage(next_stage: DoorwayStage, reason: String) -> void:
	var previous_stage: DoorwayStage = _doorway_maneuver_stage
	_doorway_maneuver_stage = next_stage
	if previous_stage == next_stage:
		return
	_trace("DOORWAY_STAGE previous=%s new=%s reason=%s state=%s position=%s velocity=%s" % [DoorwayStage.keys()[previous_stage], DoorwayStage.keys()[next_stage], reason, _trace_state_name(), global_position, velocity])
	_trace_stage_entered_msec = Time.get_ticks_msec()
	_doorway_physical_block_elapsed = 0.0
	_trace_last_doorway_snapshot_msec = _trace_stage_entered_msec
	_trace_previous_stage_error = _doorway_stage_completion_error()
	_trace_doorway_progress_snapshot(true)


func _trace_waiting_door_status(reason: String) -> void:
	var waiting_door_valid: bool = is_instance_valid(_waiting_door)
	var waiting_door_name: String = _waiting_door.name if waiting_door_valid else "invalid_or_none"
	var ready_connected: bool = false
	if waiting_door_valid:
		var ready_callback := Callable(self, "_on_enemy_passage_ready").bind(_waiting_door)
		ready_connected = _waiting_door.has_signal(&"enemy_passage_ready") and _waiting_door.is_connected(&"enemy_passage_ready", ready_callback)
		_trace_waiting_door_instance_id = _waiting_door.get_instance_id()
	_trace_last_ready_signal_connected = ready_connected
	_trace("DOOR_WAIT reason=%s waiting=%s door=%s valid=%s inside_tree=%s ready_signal_connected=%s active_maneuver=%s stage=%s active_destination=%s pending=%s pending_target=%s nav_target=%s state=%s" % [reason, str(_door_waiting), waiting_door_name, str(waiting_door_valid), str(waiting_door_valid and _waiting_door.is_inside_tree()), str(ready_connected), str(_doorway_maneuver_active), DoorwayStage.keys()[_doorway_maneuver_stage], str(_has_destination), str(_doorway_has_pending_target), _doorway_pending_target, navigation_agent.target_position, _trace_state_name()])


func _trace_door_wait_reference_changes() -> void:
	if not _door_waiting:
		return
	var current_id: int = _waiting_door.get_instance_id() if is_instance_valid(_waiting_door) else 0
	if current_id != _trace_waiting_door_instance_id:
		_trace("DOOR_WAIT_REFERENCE_CHANGED previous_instance_id=%d current_instance_id=%d valid=%s" % [_trace_waiting_door_instance_id, current_id, str(is_instance_valid(_waiting_door))])
		_trace_waiting_door_instance_id = current_id
		_trace_waiting_door_status("reference_changed")
	var ready_connected: bool = false
	if is_instance_valid(_waiting_door) and _waiting_door.has_signal(&"enemy_passage_ready"):
		var ready_callback := Callable(self, "_on_enemy_passage_ready").bind(_waiting_door)
		ready_connected = _waiting_door.is_connected(&"enemy_passage_ready", ready_callback)
	if ready_connected != _trace_last_ready_signal_connected:
		_trace("DOOR_READY_CONNECTION_CHANGED connected=%s door=%s valid=%s" % [str(ready_connected), _waiting_door.name if is_instance_valid(_waiting_door) else "invalid_or_none", str(is_instance_valid(_waiting_door))])
		_trace_last_ready_signal_connected = ready_connected
	var now_msec: int = Time.get_ticks_msec()
	if now_msec - _trace_last_door_wait_snapshot_msec >= 500:
		_trace_waiting_door_status("periodic_snapshot")
		_trace_last_door_wait_snapshot_msec = now_msec


func _doorway_stage_completion_error() -> float:
	if not _doorway_maneuver_active or _doorway_maneuver_geometry.is_empty():
		return INF
	var centerline: Vector3 = _doorway_maneuver_geometry["centerline"]
	var normal: Vector3 = _doorway_maneuver_geometry["traversal_normal"]
	var lateral: Vector3 = _doorway_maneuver_geometry["lateral_axis"]
	var signed_depth: float = (global_position - centerline).dot(normal)
	match _doorway_maneuver_stage:
		DoorwayStage.BACK_OUT:
			return absf(signed_depth - _doorway_maneuver_side_sign * _doorway_maneuver_staging_depth)
		DoorwayStage.ALIGN:
			return absf((global_position - centerline).dot(lateral))
		DoorwayStage.FACE_TRAVERSE:
			var desired_direction: Vector3 = normal * _doorway_maneuver_traversal_sign
			return acos(clampf(_get_horizontal_facing_direction().dot(desired_direction), -1.0, 1.0))
		DoorwayStage.TRAVERSE:
			var exit_depth: float = maxf(_doorway_maneuver_exit_depth, float(_doorway_maneuver_geometry["enemy_radius"]) + DOORWAY_STAGE_POSITION_TOLERANCE)
			return maxf(exit_depth - signed_depth * _doorway_maneuver_traversal_sign, 0.0)
	return INF


func _doorway_stage_completion_condition() -> bool:
	if not _doorway_maneuver_active or _doorway_maneuver_geometry.is_empty():
		return false
	var horizontal_speed: float = _horizontal_speed()
	var signed_depth: float = (global_position - _doorway_maneuver_geometry["centerline"]).dot(_doorway_maneuver_geometry["traversal_normal"])
	match _doorway_maneuver_stage:
		DoorwayStage.BACK_OUT:
			return absf(signed_depth - _doorway_maneuver_side_sign * _doorway_maneuver_staging_depth) <= DOORWAY_STAGE_POSITION_TOLERANCE and horizontal_speed <= DOORWAY_SETTLED_SPEED_THRESHOLD
		DoorwayStage.ALIGN:
			return absf((global_position - _doorway_maneuver_geometry["centerline"]).dot(_doorway_maneuver_geometry["lateral_axis"])) <= float(_doorway_maneuver_geometry["safe_lateral_tolerance"]) and horizontal_speed <= DOORWAY_SETTLED_SPEED_THRESHOLD
		DoorwayStage.FACE_TRAVERSE:
			var desired_direction: Vector3 = _doorway_maneuver_geometry["traversal_normal"] * _doorway_maneuver_traversal_sign
			return _get_horizontal_facing_direction().dot(desired_direction) >= DOORWAY_FACING_DOT_THRESHOLD
		DoorwayStage.TRAVERSE:
			var cleared_depth: float = maxf(_doorway_maneuver_exit_depth, float(_doorway_maneuver_geometry["enemy_radius"]) + DOORWAY_STAGE_POSITION_TOLERANCE)
			return signed_depth * _doorway_maneuver_traversal_sign >= cleared_depth
	return false


func _trace_doorway_progress_snapshot(force: bool = false) -> void:
	if not _doorway_maneuver_active:
		return
	var now_msec: int = Time.get_ticks_msec()
	if not force and now_msec - _trace_last_doorway_snapshot_msec < 500:
		return
	var centerline: Vector3 = _doorway_maneuver_geometry["centerline"]
	var normal: Vector3 = _doorway_maneuver_geometry["traversal_normal"]
	var lateral: Vector3 = _doorway_maneuver_geometry["lateral_axis"]
	var signed_depth: float = (global_position - centerline).dot(normal)
	var lateral_error: float = absf((global_position - centerline).dot(lateral))
	var completion_error: float = _doorway_stage_completion_error()
	var trend: String = "initial"
	if _trace_previous_stage_error < INF:
		if completion_error < _trace_previous_stage_error - 0.002:
			trend = "closer"
		elif completion_error > _trace_previous_stage_error + 0.002:
			trend = "farther"
		else:
			trend = "unchanged"
	var expected: String = "none"
	var expected_position: Vector3 = global_position
	match _doorway_maneuver_stage:
		DoorwayStage.BACK_OUT:
			expected = "signed_depth=%.4f" % (_doorway_maneuver_side_sign * _doorway_maneuver_staging_depth)
			expected_position = centerline + normal * (_doorway_maneuver_side_sign * _doorway_maneuver_staging_depth) + lateral * (global_position - centerline).dot(lateral)
			expected_position.y = global_position.y
		DoorwayStage.ALIGN:
			expected = "lateral_error<=%.4f" % float(_doorway_maneuver_geometry["safe_lateral_tolerance"])
			expected_position = centerline + normal * (_doorway_maneuver_side_sign * _doorway_maneuver_staging_depth)
			expected_position.y = global_position.y
		DoorwayStage.FACE_TRAVERSE:
			expected = "facing_dot>=%.4f" % DOORWAY_FACING_DOT_THRESHOLD
			expected_position = global_position + normal * _doorway_maneuver_traversal_sign
		DoorwayStage.TRAVERSE:
			expected = "signed_depth*travel_sign>=%.4f" % maxf(_doorway_maneuver_exit_depth, float(_doorway_maneuver_geometry["enemy_radius"]) + DOORWAY_STAGE_POSITION_TOLERANCE)
			expected_position = centerline + normal * (_doorway_maneuver_traversal_sign * maxf(_doorway_maneuver_exit_depth, float(_doorway_maneuver_geometry["enemy_radius"]) + DOORWAY_STAGE_POSITION_TOLERANCE))
			expected_position.y = global_position.y
	var door_name: String = _doorway_maneuver_door.name if is_instance_valid(_doorway_maneuver_door) else "invalid_or_none"
	var align_calculation: String = str(_trace_align_calculation) if _doorway_maneuver_stage == DoorwayStage.ALIGN else "not_align"
	var physics_movement: String = str(_trace_physics_movement) if _doorway_maneuver_stage == DoorwayStage.ALIGN else "not_align"
	_trace("DOORWAY_PROGRESS stage=%s stage_seconds=%.3f position=%s horizontal_velocity=%s signed_depth=%.4f lateral_error=%.4f expected=%s expected_position=%s completion_error=%.4f progress=%s condition_met=%s door=%s door_valid=%s waiting=%s waiting_door_valid=%s active_destination=%s pending=%s pending_target=%s nav_target=%s ai_state=%s align_calculation=%s physics_movement=%s" % [DoorwayStage.keys()[_doorway_maneuver_stage], float(now_msec - _trace_stage_entered_msec) / 1000.0, global_position, Vector3(velocity.x, 0.0, velocity.z), signed_depth, lateral_error, expected, expected_position, completion_error, trend, str(_doorway_stage_completion_condition()), door_name, str(is_instance_valid(_doorway_maneuver_door)), str(_door_waiting), str(is_instance_valid(_waiting_door)), str(_has_destination), str(_doorway_has_pending_target), _doorway_pending_target, navigation_agent.target_position, _trace_state_name(), align_calculation, physics_movement])
	_trace_previous_stage_error = completion_error
	_trace_last_doorway_snapshot_msec = now_msec


func _trace_navigation_progress_snapshot() -> void:
	if not _has_destination and not _doorway_has_pending_target and not _doorway_maneuver_active and not _door_waiting:
		_trace_has_previous_navigation_snapshot = false
		return
	var now_msec: int = Time.get_ticks_msec()
	if now_msec - _trace_last_navigation_snapshot_msec < 750:
		return
	_trace_last_navigation_snapshot_msec = now_msec
	var path: PackedVector3Array = navigation_agent.get_current_navigation_path()
	var path_index: int = navigation_agent.get_current_navigation_path_index()
	var path_endpoint: Vector3 = path[path.size() - 1] if not path.is_empty() else Vector3.ZERO
	var distance_to_target: float = navigation_agent.distance_to_target() if _has_destination else INF
	var position_progress: String = "initial"
	var target_distance_progress: String = "initial"
	if _trace_has_previous_navigation_snapshot:
		position_progress = "%.4f" % global_position.distance_to(_trace_previous_navigation_position)
		if is_finite(distance_to_target) and is_finite(_trace_previous_navigation_distance):
			target_distance_progress = "%.4f" % (_trace_previous_navigation_distance - distance_to_target)
		else:
			target_distance_progress = "unavailable"
	var movement_sample: String = str(_trace_physics_movement)
	var owner: String = "door_wait" if _door_waiting else ("doorway_maneuver" if _doorway_maneuver_active else ("navigation" if _has_destination else "pending_only"))
	_trace("NAV_PROGRESS owner=%s ai_state=%s active=%s active_reason=%s target=%s distance_to_target=%s target_reachable=%s navigation_finished=%s next_path_position=%s next_path_frame=%d path_index=%d path_points=%d path_endpoint=%s enemy_position=%s horizontal_velocity=%s position_delta_since_snapshot=%s target_distance_reduction_since_snapshot=%s pending=%s pending_reason=%s pending_target=%s doorway_stage=%s waiting=%s physics=%s" % [owner, _trace_state_name(), str(_has_destination), _trace_active_destination_reason, navigation_agent.target_position, str(distance_to_target), str(navigation_agent.is_target_reachable()), str(navigation_agent.is_navigation_finished()), _trace_last_next_path_position, _trace_next_path_position_frame, path_index, path.size(), path_endpoint, global_position, Vector3(velocity.x, 0.0, velocity.z), position_progress, target_distance_progress, str(_doorway_has_pending_target), _doorway_pending_reason, _doorway_pending_target, DoorwayStage.keys()[_doorway_maneuver_stage], str(_door_waiting), movement_sample])
	_trace_previous_navigation_position = global_position
	_trace_previous_navigation_distance = distance_to_target
	_trace_has_previous_navigation_snapshot = true


func _trace_reason_state(reason: String) -> String:
	var resume_prefix: String = "doorway_resume:"
	while reason.begins_with(resume_prefix):
		reason = reason.substr(resume_prefix.length())
	return reason.get_slice(":", 0)


func _reset_physical_navigation_block(reason: String = "condition_cleared") -> void:
	if _physical_block_partial_path and _physical_block_elapsed > 0.0:
		_trace("PARTIAL_PATH_NO_PROGRESS_RESET reason=%s elapsed=%.3f collider=%s" % [reason, _physical_block_elapsed, _physical_block_collider_path])
	_physical_block_elapsed = 0.0
	_physical_block_collider_id = 0
	_physical_block_collider_path = ""
	_physical_block_partial_path = false


func _update_physical_navigation_block(
	delta: float,
	position_before_move: Vector3,
	position_after_move: Vector3,
	requested_velocity: Vector3,
	slide_collisions: Array[Dictionary]
) -> void:
	if not _has_destination or _doorway_maneuver_active or _door_waiting:
		_reset_physical_navigation_block("navigation_inactive_or_doorway_owned")
		return
	var current_navigation_path: PackedVector3Array = navigation_agent.get_current_navigation_path()
	var current_path_index: int = navigation_agent.get_current_navigation_path_index()
	if not navigation_agent.is_target_reachable():
		if not _physical_block_partial_path:
			_reset_physical_navigation_block("partial_path_tracking_started")
			_physical_block_partial_path = true
		_update_unreachable_partial_path_block(
			delta,
			position_before_move,
			position_after_move,
			requested_velocity,
			slide_collisions,
			current_navigation_path,
			current_path_index
		)
		return
	if _physical_block_partial_path:
		_reset_physical_navigation_block("target_became_reachable")
	if navigation_agent.distance_to_target() <= navigation_agent.target_desired_distance:
		_reset_physical_navigation_block("inside_target_arrival_radius")
		return
	var requested_horizontal_velocity := Vector3(requested_velocity.x, 0.0, requested_velocity.z)
	var requested_distance: float = requested_horizontal_velocity.length() * delta
	if requested_horizontal_velocity.length() < PHYSICAL_BLOCK_MIN_REQUESTED_SPEED or requested_distance <= 0.0001:
		_reset_physical_navigation_block("insufficient_movement_intent")
		return
	var actual_displacement := Vector3(position_after_move.x - position_before_move.x, 0.0, position_after_move.z - position_before_move.z)
	var progress_along_requested_direction: float = actual_displacement.dot(requested_horizontal_velocity.normalized())
	if progress_along_requested_direction >= requested_distance * PHYSICAL_BLOCK_MIN_MOVEMENT_RATIO:
		_reset_physical_navigation_block("meaningful_requested_direction_progress")
		return

	var blocking_collider_id: int = 0
	var blocking_collider_path: String = ""
	for collision: Dictionary in slide_collisions:
		var normal: Vector3 = collision.get("normal", Vector3.ZERO)
		if normal.dot(up_direction) >= PHYSICAL_BLOCK_MAX_FLOOR_NORMAL_DOT:
			continue
		if requested_horizontal_velocity.dot(normal) >= -0.05:
			continue
		blocking_collider_id = int(collision.get("collider_id", 0))
		blocking_collider_path = str(collision.get("collider_path", ""))
		if blocking_collider_id != 0:
			break
	if blocking_collider_id == 0:
		_reset_physical_navigation_block("no_non_floor_blocking_contact")
		return

	if blocking_collider_id != _physical_block_collider_id:
		if _physical_block_collider_id != 0:
			_trace("PHYSICAL_BLOCK_COLLIDER_CHANGED previous=%s current=%s elapsed=%.3f" % [_physical_block_collider_path, blocking_collider_path, _physical_block_elapsed])
		_physical_block_collider_id = blocking_collider_id
		_physical_block_collider_path = blocking_collider_path
	_physical_block_elapsed += delta
	if _physical_block_elapsed < PHYSICAL_BLOCK_OBSERVATION_SECONDS:
		return

	_trace("PHYSICAL_NAVIGATION_BLOCK confirmed_seconds=%.3f collider=%s requested_velocity=%s requested_distance=%.4f actual_displacement=%s progress_along_request=%.4f destination=%s reason=%s state=%s" % [_physical_block_elapsed, _physical_block_collider_path, requested_horizontal_velocity, requested_distance, actual_displacement, progress_along_requested_direction, navigation_agent.target_position, _trace_active_destination_reason, _trace_state_name()])
	_destination_reached = false
	_destination_arrival_pending = false
	_destination_failed = true
	_has_destination = false
	_path_update_frames_remaining = 0
	velocity.x = 0.0
	velocity.z = 0.0
	_reset_physical_navigation_block("destination_failed")


func _update_unreachable_partial_path_block(
	delta: float,
	position_before_move: Vector3,
	position_after_move: Vector3,
	pre_slide_velocity: Vector3,
	slide_collisions: Array[Dictionary],
	path: PackedVector3Array,
	path_index: int
) -> void:
	var next_path_position: Vector3 = path[path_index] if path_index >= 0 and path_index < path.size() else Vector3.ZERO
	if not _is_valid_partial_navigation_path(path, path_index, next_path_position):
		_reset_physical_navigation_block("invalid_unreachable_partial_path")
		return

	var final_reachable_waypoint: Vector3 = path[path.size() - 1]
	var distance_before: float = _horizontal_distance(position_before_move, final_reachable_waypoint)
	var distance_after: float = _horizontal_distance(position_after_move, final_reachable_waypoint)
	if not is_finite(distance_before) or not is_finite(distance_after):
		_reset_physical_navigation_block("invalid_partial_endpoint_distance")
		return

	var endpoint_direction: Vector3 = final_reachable_waypoint - position_before_move
	endpoint_direction.y = 0.0
	if endpoint_direction.length_squared() <= 0.0001:
		_reset_physical_navigation_block("partial_endpoint_horizontally_reached")
		return
	var navigation_intent: Vector3 = _navigation_intent_horizontal_velocity
	var intent_toward_endpoint_speed: float = navigation_intent.dot(endpoint_direction.normalized())
	var expected_toward_endpoint_distance: float = maxf(intent_toward_endpoint_speed, 0.0) * delta
	if intent_toward_endpoint_speed < PHYSICAL_BLOCK_MIN_REQUESTED_SPEED \
		or expected_toward_endpoint_distance <= 0.0001:
		_reset_physical_navigation_block("insufficient_intent_toward_partial_endpoint")
		return

	var endpoint_progress: float = distance_before - distance_after
	var blocking_contact: Dictionary = {}
	for collision: Dictionary in slide_collisions:
		var normal: Vector3 = collision.get("normal", Vector3.ZERO)
		if not normal.is_finite() or normal.length_squared() <= 0.0001:
			continue
		# Stair risers and steep slopes can have floor-like upward components.
		# For an explicitly unreachable partial route, keep them eligible only
		# when their normal opposes the controller's horizontal movement intent.
		if navigation_intent.dot(normal) >= -0.05:
			continue
		if int(collision.get("collider_id", 0)) == 0:
			continue
		blocking_contact = collision
		break

	if blocking_contact.is_empty():
		_reset_physical_navigation_block("partial_route_contact_ended")
		return
	if endpoint_progress >= expected_toward_endpoint_distance * PHYSICAL_BLOCK_MIN_MOVEMENT_RATIO:
		_reset_physical_navigation_block("meaningful_horizontal_progress_to_partial_endpoint")
		return

	var blocking_collider_id: int = int(blocking_contact.get("collider_id", 0))
	var blocking_collider_path: String = str(blocking_contact.get("collider_path", ""))
	if blocking_collider_id != _physical_block_collider_id:
		if _physical_block_collider_id != 0:
			_trace("PARTIAL_PATH_BLOCK_COLLIDER_CHANGED previous=%s current=%s elapsed=%.3f" % [_physical_block_collider_path, blocking_collider_path, _physical_block_elapsed])
		_physical_block_collider_id = blocking_collider_id
		_physical_block_collider_path = blocking_collider_path
	_physical_block_elapsed += delta

	var now_msec: int = Time.get_ticks_msec()
	if now_msec - _trace_last_partial_block_snapshot_msec >= 500:
		_trace("PARTIAL_PATH_NO_PROGRESS unreachable=%s path_points=%d path_index=%d endpoint=%s endpoint_distance_before=%.4f endpoint_distance_after=%.4f endpoint_progress=%.4f intent_velocity=%s intent_toward_endpoint_speed=%.4f expected_progress=%.4f blocking_collider=%s collider_id=%d normal=%s elapsed=%.3f target=%s pre_slide_horizontal_velocity=%s post_slide_horizontal_velocity=%s physics=%s" % [str(not navigation_agent.is_target_reachable()), path.size(), path_index, final_reachable_waypoint, distance_before, distance_after, endpoint_progress, navigation_intent, intent_toward_endpoint_speed, expected_toward_endpoint_distance, blocking_collider_path, blocking_collider_id, blocking_contact.get("normal", Vector3.ZERO), _physical_block_elapsed, navigation_agent.target_position, Vector3(pre_slide_velocity.x, 0.0, pre_slide_velocity.z), _trace_physics_movement.get("after_slide_horizontal_velocity", Vector3.ZERO), str(_trace_physics_movement)])
		_trace_last_partial_block_snapshot_msec = now_msec
	if _physical_block_elapsed < PHYSICAL_BLOCK_OBSERVATION_SECONDS:
		return

	_trace("NAVIGATION_DESTINATION_FAILED reason=unreachable_partial_path_physical_no_progress target=%s reachable_waypoint=%s endpoint_distance=%.4f path_points=%d path_index=%d elapsed=%.3f collider=%s collider_id=%d normal=%s state=%s" % [navigation_agent.target_position, final_reachable_waypoint, distance_after, path.size(), path_index, _physical_block_elapsed, blocking_collider_path, blocking_collider_id, blocking_contact.get("normal", Vector3.ZERO), _trace_state_name()])
	_destination_reached = false
	_destination_arrival_pending = false
	_destination_failed = true
	_has_destination = false
	_path_update_frames_remaining = 0
	_stop_horizontal_movement()
	_reset_physical_navigation_block("destination_failed")


func move_to(target_position: Vector3, reason: String = "unspecified") -> void:
	if _doorway_maneuver_active:
		if _should_cancel_doorway_for_new_target(target_position, reason):
			if _door_waiting:
				_clear_door_wait("destination_same_side:%s" % reason, true)
			_cancel_doorway_maneuver()
		else:
			var previous_queued_target: Vector3 = _doorway_pending_target if _doorway_has_pending_target else navigation_agent.target_position
			var has_previous_target: bool = _doorway_has_pending_target or _has_destination
			if has_previous_target and previous_queued_target.distance_to(target_position) < TARGET_CHANGE_EPSILON:
				_trace("TARGET_QUEUE_UNCHANGED reason=%s state=%s target=%s pending=%s" % [reason, _trace_state_name(), target_position, str(_doorway_has_pending_target)])
				return
			_reset_physical_navigation_block("destination_queued_during_doorway")
			_trace("TARGET_QUEUED source=move_to reason=%s state=%s previous=%s previous_pending=%s new=%s had_active_destination=%s doorway=%s" % [reason, _trace_state_name(), previous_queued_target, str(_doorway_has_pending_target), target_position, str(_has_destination), _doorway_maneuver_door.name if is_instance_valid(_doorway_maneuver_door) else "unknown"])
			_doorway_pending_target = target_position
			_doorway_has_pending_target = true
			_doorway_pending_reason = reason
			return

	if _has_destination and navigation_agent.target_position.distance_to(target_position) < TARGET_CHANGE_EPSILON:
		_trace("TARGET_ASSIGNMENT_SKIPPED reason=%s state=%s existing=%s requested=%s outcome=within_epsilon" % [reason, _trace_state_name(), navigation_agent.target_position, target_position])
		return

	if _door_waiting:
		_clear_door_wait("destination_changed", true)
	_reset_physical_navigation_block("destination_changed")
	var previous_target: Vector3 = navigation_agent.target_position
	_trace("TARGET_ASSIGNED source=move_to reason=%s state=%s previous=%s new=%s active_before=%s" % [reason, _trace_state_name(), previous_target, target_position, str(_has_destination)])
	_has_destination = true
	_destination_reached = false
	_destination_failed = false
	_destination_arrival_pending = false
	_path_update_frames_remaining = 2
	_trace_active_destination_reason = reason
	navigation_agent.target_position = target_position


## Selects the higher speed cap used during pursuit without changing current velocity.
func set_chase_mode(enabled: bool) -> void:
	_chase_mode = enabled


## Sustained flashlight discomfort eases forward pressure without stopping pursuit.
func set_flashlight_discomfort(active: bool) -> void:
	_flashlight_discomfort_active = active


## Milestone 3.2: Selects an elevated speed cap when urgently investigating loud sounds.
func set_urgent_investigate_mode(enabled: bool) -> void:
	_urgent_investigate_mode = enabled


## Returns the speed ceiling currently used by navigation and braking calculations.
func get_active_move_speed() -> float:
	if _chase_mode:
		return chase_move_speed * flashlight_discomfort_chase_speed_scale if _flashlight_discomfort_active else chase_move_speed
	if _urgent_investigate_mode:
		return alert_investigate_speed
	return move_speed


func _horizontal_distance(first: Vector3, second: Vector3) -> float:
	return Vector2(first.x, first.z).distance_to(Vector2(second.x, second.z))


func _get_horizontal_facing_direction() -> Vector3:
	var direction: Vector3 = -global_basis.z
	direction.y = 0.0
	return direction.normalized()


func stop_moving(preserve_active_doorway_maneuver: bool = false) -> void:
	_trace("STOP_MOVING state=%s preserve_doorway=%s active_destination=%s nav_target_retained=%s doorway_active=%s pending=%s pending_target=%s" % [_trace_state_name(), str(preserve_active_doorway_maneuver), str(_has_destination), navigation_agent.target_position, str(_doorway_maneuver_active), str(_doorway_has_pending_target), _doorway_pending_target])
	if _door_waiting:
		_clear_door_wait("navigation_stopped", true)
	_reset_physical_navigation_block("navigation_stopped")
	_has_destination = false
	_destination_reached = false
	_destination_failed = false
	_destination_arrival_pending = false
	_path_update_frames_remaining = 0
	_trace_active_destination_reason = ""
	if not preserve_active_doorway_maneuver:
		_cancel_doorway_maneuver()
	else:
		_trace("STOP_MOVING_RESULT state=%s active_destination=false doorway_preserved=%s pending_preserved=%s nav_target_retained=%s" % [_trace_state_name(), str(_doorway_maneuver_active), str(_doorway_has_pending_target), navigation_agent.target_position])


## Returns true only after the NavigationAgent3D reports that the target was reached.
func has_reached_destination() -> bool:
	return _destination_reached


## Returns true when the current destination failed instead of being reached.
func has_failed_destination() -> bool:
	return _destination_failed


## True while a navigation destination or doorway operation is still in progress.
func has_active_movement() -> bool:
	return _has_destination or _doorway_has_pending_target or _doorway_maneuver_active or _door_waiting


func _follow_doorway_alignment(delta: float) -> void:
	if not is_instance_valid(_doorway_maneuver_door):
		_cancel_doorway_maneuver()
		return
	var centerline: Vector3 = _doorway_maneuver_geometry["centerline"]
	var normal: Vector3 = _doorway_maneuver_geometry["traversal_normal"]
	var lateral: Vector3 = _doorway_maneuver_geometry["lateral_axis"]
	var align_target: Vector3 = Vector3.ZERO
	var desired_direction: Vector3 = Vector3.ZERO
	var distance_to_stage_target: float = 0.0
	var position_tolerance: float = DOORWAY_STAGE_POSITION_TOLERANCE

	if _doorway_maneuver_stage == DoorwayStage.BACK_OUT:
		var current_lateral_offset: float = (global_position - centerline).dot(lateral)
		var back_out_target: Vector3 = centerline + normal * (_doorway_maneuver_side_sign * _doorway_maneuver_staging_depth)
		back_out_target += lateral * current_lateral_offset
		back_out_target.y = global_position.y
		desired_direction = back_out_target - global_position
		desired_direction.y = 0.0
		distance_to_stage_target = desired_direction.length()
	elif _doorway_maneuver_stage == DoorwayStage.ALIGN:
		var align_outward_direction: Vector3 = normal * _doorway_maneuver_side_sign
		var signed_lateral_error: float = (global_position - centerline).dot(lateral)
		var correction_distance: float = 0.0
		var candidate_direction: Vector3 = Vector3.ZERO
		var outward_direction_valid: bool = align_outward_direction.is_finite() \
			and align_outward_direction.length_squared() > 0.0001
		if outward_direction_valid:
			align_outward_direction = align_outward_direction.normalized()
			var lateral_move_axis: Vector3 = lateral.slide(align_outward_direction)
			if lateral_move_axis.is_finite() and lateral_move_axis.length_squared() > 0.0001:
				lateral_move_axis = lateral_move_axis.normalized()
				var lateral_progress_per_meter: float = lateral_move_axis.dot(lateral)
				if lateral_progress_per_meter > 0.0001:
					correction_distance = signed_lateral_error / lateral_progress_per_meter
					candidate_direction = -lateral_move_axis * signf(correction_distance)
					# Preserve the committed ALIGN safeguard, then project back onto
					# the doorway plane so the final correction stays perpendicular.
					var inward_heading_component: float = candidate_direction.dot(align_outward_direction)
					if inward_heading_component < 0.0:
						candidate_direction -= align_outward_direction * inward_heading_component
				candidate_direction = candidate_direction.slide(align_outward_direction)
				if candidate_direction.is_finite() and candidate_direction.length_squared() > 0.0001:
					candidate_direction = candidate_direction.normalized()
					var perpendicular_error: float = absf(candidate_direction.dot(align_outward_direction))
					if perpendicular_error <= 0.0001:
						desired_direction = candidate_direction
						distance_to_stage_target = absf(correction_distance)
						align_target = global_position + desired_direction * distance_to_stage_target
		align_target.y = global_position.y
		position_tolerance = DOORWAY_STAGE_POSITION_TOLERANCE
	elif _doorway_maneuver_stage == DoorwayStage.FACE_TRAVERSE:
		desired_direction = normal * _doorway_maneuver_traversal_sign
		var facing_direction: Vector3 = _turn_toward_direction(desired_direction, delta)
		var facing_dot: float = clampf(facing_direction.dot(desired_direction), -1.0, 1.0)
		if facing_dot >= DOORWAY_FACING_DOT_THRESHOLD:
			_trace_doorway_stage(DoorwayStage.TRAVERSE, "facing_threshold_reached")
		elif facing_dot >= DOORWAY_FACE_MOVE_ALIGNMENT_DOT:
			# Keep turning while taking a short, clearance-limited step. The speed
			# cap bounds lateral drift by the remaining physical doorway margin.
			# Wait to translate until forward motion dominates sideward motion.
			var lateral_offset: float = absf((global_position - centerline).dot(lateral))
			var remaining_lateral_clearance: float = maxf(
				float(_doorway_maneuver_geometry["safe_lateral_tolerance"]) - lateral_offset,
				0.0
			)
			var remaining_turn_angle: float = acos(facing_dot)
			var turn_rate: float = deg_to_rad(maxf(turn_speed_degrees, 1.0))
			var remaining_turn_time: float = maxf(remaining_turn_angle / turn_rate, delta)
			var lateral_clearance_speed: float = remaining_lateral_clearance / remaining_turn_time
			var target_speed: float = minf(
				get_active_move_speed(),
				minf(lateral_clearance_speed, _get_turn_alignment_speed_limit(facing_direction, desired_direction))
			)
			_approach_horizontal_speed(facing_direction, target_speed, delta)
		else:
			_approach_horizontal_speed(Vector3.ZERO, 0.0, delta)
		return
	else:
		return

	var lateral_offset: float = absf((global_position - centerline).dot(lateral))
	var safe_lateral_tolerance: float = float(_doorway_maneuver_geometry["safe_lateral_tolerance"])
	if _doorway_maneuver_stage == DoorwayStage.ALIGN and lateral_offset <= safe_lateral_tolerance:
		_trace_align_calculation = {
			"target": align_target,
			"direction": desired_direction,
			"direction_valid": desired_direction.is_finite() and desired_direction.length_squared() > 0.0001,
			"no_move_reason": "already_within_safe_lateral_tolerance",
			"lateral_error": lateral_offset,
			"safe_lateral_tolerance": safe_lateral_tolerance
		}
		_approach_horizontal_speed(Vector3.ZERO, 0.0, delta)
		_trace_align_calculation["assigned_horizontal_velocity"] = Vector3(velocity.x, 0.0, velocity.z)
		return
	if distance_to_stage_target <= position_tolerance:
		if _doorway_maneuver_stage == DoorwayStage.ALIGN:
			_trace_align_calculation = {
				"target": align_target,
				"direction": desired_direction,
				"direction_valid": desired_direction.is_finite() and desired_direction.length_squared() > 0.0001,
				"no_move_reason": "within_stage_position_tolerance",
				"distance_to_stage_target": distance_to_stage_target,
				"position_tolerance": position_tolerance
			}
		_approach_horizontal_speed(Vector3.ZERO, 0.0, delta)
		if _doorway_maneuver_stage == DoorwayStage.ALIGN:
			_trace_align_calculation["assigned_horizontal_velocity"] = Vector3(velocity.x, 0.0, velocity.z)
		return

	var alignment_outward_direction: Vector3 = Vector3.ZERO
	var alignment_outward_is_valid: bool = true
	if _doorway_maneuver_stage == DoorwayStage.ALIGN:
		alignment_outward_direction = normal * _doorway_maneuver_side_sign
		alignment_outward_direction.y = 0.0
		if alignment_outward_direction.length_squared() > 0.0001:
			alignment_outward_direction = alignment_outward_direction.normalized()
			var inward_heading_component: float = desired_direction.dot(alignment_outward_direction)
			if inward_heading_component < 0.0:
				desired_direction -= alignment_outward_direction * inward_heading_component
		else:
			alignment_outward_is_valid = false
			desired_direction = Vector3.ZERO
		if desired_direction.length_squared() > 0.0001:
			desired_direction = desired_direction.normalized()
		else:
			desired_direction = Vector3.ZERO
	else:
		desired_direction = desired_direction.normalized()
	var facing_direction: Vector3 = _turn_toward_direction(desired_direction, delta)
	var facing_dot: float = facing_direction.dot(desired_direction)
	var remaining_distance: float = maxf(distance_to_stage_target - position_tolerance, 0.0)
	var stopping_speed: float = sqrt(2.0 * horizontal_deceleration * remaining_distance)
	var alignment_speed: float = _get_turn_alignment_speed_limit(facing_direction, desired_direction)
	var target_speed: float = minf(get_active_move_speed(), minf(stopping_speed, alignment_speed))
	# Blend the final lateral correction into the approach once facing is mostly
	# aligned. Translation may stay lateral or move farther from the opening, but
	# it must not carry the capsule inward toward the swinging leaf.
	if _doorway_maneuver_stage == DoorwayStage.ALIGN:
		var outward_facing_dot: float = facing_direction.dot(alignment_outward_direction)
		var facing_alignment_gate_blocked: bool = not alignment_outward_is_valid \
			or facing_dot < DOORWAY_FACE_MOVE_ALIGNMENT_DOT
		var inward_facing_gate_blocked: bool = alignment_outward_is_valid \
			and outward_facing_dot < -0.01
		var base_target_speed: float = target_speed
		if facing_alignment_gate_blocked or inward_facing_gate_blocked:
			target_speed = 0.0
		else:
			var blend: float = clampf(
				(facing_dot - DOORWAY_FACE_MOVE_ALIGNMENT_DOT)
				/ (DOORWAY_FACING_DOT_THRESHOLD - DOORWAY_FACE_MOVE_ALIGNMENT_DOT),
				0.0,
				1.0
			)
			target_speed *= blend
		_trace_align_calculation = {
			"target": align_target,
			"direction": desired_direction,
			"direction_valid": desired_direction.is_finite() and desired_direction.length_squared() > 0.0001,
			"direction_outward_dot": desired_direction.dot(alignment_outward_direction),
			"facing_direction": facing_direction,
			"facing_dot": facing_dot,
			"outward_direction": alignment_outward_direction,
			"outward_facing_dot": outward_facing_dot,
			"facing_alignment_gate_blocked": facing_alignment_gate_blocked,
			"inward_facing_gate_blocked": inward_facing_gate_blocked,
			"base_target_speed": base_target_speed,
			"effective_target_speed": target_speed
		}
	elif facing_dot < DOORWAY_FACING_DOT_THRESHOLD:
		target_speed = 0.0
	_approach_horizontal_speed(facing_direction, target_speed, delta)
	if _doorway_maneuver_stage == DoorwayStage.ALIGN:
		_trace_align_calculation["assigned_horizontal_velocity"] = Vector3(velocity.x, 0.0, velocity.z)


func _follow_doorway_traversal(delta: float) -> void:
	if not is_instance_valid(_doorway_maneuver_door):
		_cancel_doorway_maneuver()
		return
	var direction: Vector3 = _doorway_maneuver_geometry["traversal_normal"] * _doorway_maneuver_traversal_sign
	var signed_depth: float = (global_position - _doorway_maneuver_geometry["centerline"]).dot(
		_doorway_maneuver_geometry["traversal_normal"]
	)
	var remaining_clearance: float = maxf(
		_doorway_maneuver_exit_depth - signed_depth * _doorway_maneuver_traversal_sign,
		0.0
	)
	var target_speed: float = minf(
		get_active_move_speed(),
		sqrt(2.0 * horizontal_deceleration * remaining_clearance)
	)
	var facing_direction: Vector3 = _turn_toward_direction(direction, delta)
	target_speed = minf(target_speed, _get_turn_alignment_speed_limit(facing_direction, direction))
	_approach_horizontal_speed(facing_direction, target_speed, delta)


func _update_doorway_maneuver_after_move(delta: float = 0.0) -> void:
	if not _doorway_maneuver_active or not is_instance_valid(_doorway_maneuver_door):
		return
	if _trace_stage_entered_msec > 0 \
		and float(Time.get_ticks_msec() - _trace_stage_entered_msec) / 1000.0 >= DOORWAY_STAGE_TIMEOUT_SECONDS:
		_fail_doorway_maneuver("stage_timeout")
		return
	if _is_doorway_stage_physically_blocked(delta):
		_fail_doorway_maneuver("physical_block")
		return
	var centerline: Vector3 = _doorway_maneuver_geometry["centerline"]
	var normal: Vector3 = _doorway_maneuver_geometry["traversal_normal"]
	var lateral: Vector3 = _doorway_maneuver_geometry["lateral_axis"]
	var signed_depth: float = (global_position - centerline).dot(normal)
	var lateral_offset: float = absf((global_position - centerline).dot(lateral))
	if _doorway_maneuver_stage == DoorwayStage.BACK_OUT:
		if absf(signed_depth - _doorway_maneuver_side_sign * _doorway_maneuver_staging_depth) <= DOORWAY_STAGE_POSITION_TOLERANCE \
			and _horizontal_speed() <= DOORWAY_SETTLED_SPEED_THRESHOLD:
			_trace_doorway_stage(DoorwayStage.ALIGN, "back_out_position_and_speed_satisfied")
			_begin_door_passage(_doorway_maneuver_door)
	elif _doorway_maneuver_stage == DoorwayStage.ALIGN:
		if lateral_offset <= float(_doorway_maneuver_geometry["safe_lateral_tolerance"]) \
			and _horizontal_speed() <= DOORWAY_SETTLED_SPEED_THRESHOLD:
			_trace_doorway_stage(DoorwayStage.FACE_TRAVERSE, "alignment_and_speed_satisfied")
	elif _doorway_maneuver_stage == DoorwayStage.TRAVERSE:
		var radius: float = float(_doorway_maneuver_geometry["enemy_radius"])
		var cleared_depth: float = maxf(_doorway_maneuver_exit_depth, radius + DOORWAY_STAGE_POSITION_TOLERANCE)
		if signed_depth * _doorway_maneuver_traversal_sign >= cleared_depth:
			_complete_doorway_maneuver()


func _start_doorway_maneuver(door: StaticBody3D, direction: Vector3, capsule: CapsuleShape3D) -> bool:
	if _doorway_maneuver_active:
		_trace("DOORWAY_START_IGNORED requested_door=%s active_door=%s active_door_valid=%s stage=%s" % [door.name, _doorway_maneuver_door.name if is_instance_valid(_doorway_maneuver_door) else "invalid_or_none", str(is_instance_valid(_doorway_maneuver_door)), DoorwayStage.keys()[_doorway_maneuver_stage]])
		return _doorway_maneuver_door == door
	if not door.has_method(&"get_enemy_passage_geometry"):
		return false
	var enemy_center: Vector3 = global_position + Vector3.UP * capsule.height * 0.5
	var geometry: Dictionary = door.call(&"get_enemy_passage_geometry", capsule.radius, enemy_center, self)
	if not bool(geometry.get("valid", false)):
		return false

	var centerline: Vector3 = geometry["centerline"]
	var normal: Vector3 = geometry["traversal_normal"]
	var side_offset: float = (global_position - centerline).dot(normal)
	var side_sign: float = signf(side_offset)
	if absf(side_offset) <= DOORWAY_STAGE_POSITION_TOLERANCE:
		var path_travel_sign: float = signf(direction.dot(normal))
		if is_zero_approx(path_travel_sign):
			return false
		side_sign = -path_travel_sign
	if is_zero_approx(side_sign):
		return false
	# The doorway axes have a stable orientation, but either side can be the
	# approach side. Traverse from the enemy's current side to its opposite.
	var travel_sign: float = -side_sign
	var current_side_depth: float = absf(side_offset)
	var staging_depth: float = maxf(float(geometry["minimum_standoff"]), current_side_depth)
	var exit_depth: float = float(geometry["minimum_standoff"])
	if door.has_method(&"get_enemy_swing_plan"):
		var swing_plan: Dictionary = door.call(&"get_enemy_swing_plan", self, capsule.radius)
		if bool(swing_plan.get("valid", false)):
			staging_depth = maxf(staging_depth, float(swing_plan.get("required_standoff", 0.0)))
			geometry["minimum_standoff"] = maxf(
				float(geometry["minimum_standoff"]),
				float(swing_plan.get("required_standoff", 0.0))
			)
	var matched_link: NavigationLink3D = _find_doorway_navigation_link(geometry)
	if matched_link != null:
		var start_depth: float = (matched_link.get_global_start_position() - centerline).dot(normal) * side_sign
		var end_depth: float = (matched_link.get_global_end_position() - centerline).dot(normal) * side_sign
		var far_side_depth: float = maxf(-start_depth, -end_depth)
		if far_side_depth > 0.0:
			exit_depth = maxf(exit_depth, far_side_depth)

	_trace("DOORWAY_MANEUVER_START_REQUEST door=%s door_valid=%s state=%s position=%s previous_active=%s previous_door=%s waiting=%s" % [door.name, str(is_instance_valid(door)), _trace_state_name(), global_position, str(_doorway_maneuver_active), _doorway_maneuver_door.name if is_instance_valid(_doorway_maneuver_door) else "none", str(_door_waiting)])
	_doorway_maneuver_active = true
	_doorway_maneuver_door = door
	_doorway_maneuver_geometry = geometry
	_doorway_maneuver_geometry["enemy_radius"] = capsule.radius
	_doorway_maneuver_side_sign = side_sign
	_doorway_maneuver_traversal_sign = travel_sign
	_doorway_maneuver_staging_depth = staging_depth
	_doorway_maneuver_exit_depth = exit_depth
	_trace_doorway_stage(DoorwayStage.BACK_OUT, "maneuver_started")
	if absf(side_offset - side_sign * staging_depth) <= DOORWAY_STAGE_POSITION_TOLERANCE:
		_trace_doorway_stage(DoorwayStage.ALIGN, "already_at_staging_depth")
	_trace("DOORWAY_MANEUVER_START door=%s state=%s active_destination=%s nav_target=%s pending=%s pending_target=%s stage=%s" % [door.name, _trace_state_name(), str(_has_destination), navigation_agent.target_position, str(_doorway_has_pending_target), _doorway_pending_target, DoorwayStage.keys()[_doorway_maneuver_stage]])
	_trace("DOORWAY_MANEUVER_START_RESULT active=%s door_valid=%s signed_side=%.4f side_sign=%.1f travel_sign=%.1f staging_depth=%.4f exit_depth=%.4f" % [str(_doorway_maneuver_active), str(is_instance_valid(_doorway_maneuver_door)), side_offset, side_sign, travel_sign, _doorway_maneuver_staging_depth, _doorway_maneuver_exit_depth])
	return true


func _find_doorway_navigation_link(geometry: Dictionary, include_disabled: bool = false) -> NavigationLink3D:
	var centerline: Vector3 = geometry["centerline"]
	var normal: Vector3 = geometry["traversal_normal"]
	var width: float = float(geometry["opening_width"])
	var nearest_link: NavigationLink3D
	var nearest_distance: float = INF
	for candidate: Node in get_tree().root.find_children("*", "NavigationLink3D", true, false):
		var link := candidate as NavigationLink3D
		if link == null or (not include_disabled and not link.enabled) \
			or (link.navigation_layers & navigation_agent.navigation_layers) == 0 \
			or link.get_navigation_map() != navigation_agent.get_navigation_map():
			continue
		var start: Vector3 = link.get_global_start_position()
		var end: Vector3 = link.get_global_end_position()
		var link_axis: Vector3 = end - start
		link_axis.y = 0.0
		if link_axis.length_squared() <= 0.0001 or absf(link_axis.normalized().dot(normal)) < 0.7:
			continue
		var distance: float = _horizontal_distance_to_segment(centerline, start, end)
		if distance <= maxf(1.5, width * 0.5 + 0.75) and distance < nearest_distance:
			nearest_link = link
			nearest_distance = distance
	return nearest_link


func _is_door_navigation_blocked(door: StaticBody3D, capsule: CapsuleShape3D) -> bool:
	if _trace_active_destination_reason == "PATROL:recover_cross_link":
		return false
	if not is_instance_valid(door) or not door.has_method(&"get_enemy_passage_geometry") or capsule == null:
		return false
	var enemy_center: Vector3 = global_position + Vector3.UP * capsule.height * 0.5
	var geometry: Dictionary = door.call(&"get_enemy_passage_geometry", capsule.radius, enemy_center, self)
	if not bool(geometry.get("valid", false)):
		return false
	if _find_doorway_navigation_link(geometry, false) != null:
		return false
	return _find_doorway_navigation_link(geometry, true) != null


## Forces a doorway traversal toward target_position (used to recover from
## disconnected rooms whose doorway NavigationLink3D is disabled).
func cross_doorway_toward(target_position: Vector3) -> bool:
	if _doorway_maneuver_active or _door_waiting:
		return true
	if _door_body_shape == null or not (_door_body_shape.shape is CapsuleShape3D):
		return false
	var capsule := _door_body_shape.shape as CapsuleShape3D
	var direction: Vector3 = target_position - global_position
	direction.y = 0.0
	if direction.length_squared() <= 0.0001:
		return false
	direction = direction.normalized()
	var enemy_center: Vector3 = global_position + Vector3.UP * capsule.height * 0.5
	var best_door: StaticBody3D
	var best_distance: float = INF
	for candidate: Node in get_tree().get_nodes_in_group(&"enemy_openable_door"):
		if not candidate is StaticBody3D or not candidate.has_method(&"get_enemy_passage_geometry"):
			continue
		var door := candidate as StaticBody3D
		var geometry: Dictionary = door.call(&"get_enemy_passage_geometry", capsule.radius, enemy_center, self)
		if not bool(geometry.get("valid", false)):
			continue
		var centerline: Vector3 = geometry["centerline"]
		var normal: Vector3 = geometry["traversal_normal"]
		if absf(direction.dot(normal)) < 0.5:
			continue
		var dist: float = _horizontal_distance(global_position, centerline)
		if dist <= 3.0 and dist < best_distance:
			best_distance = dist
			best_door = door
	if best_door == null:
		return false
	if not _start_doorway_maneuver(best_door, direction, capsule):
		return false
	_doorway_pending_target = target_position
	_doorway_has_pending_target = true
	_doorway_pending_reason = "PATROL:recover_cross_link"
	if _doorway_maneuver_stage != DoorwayStage.BACK_OUT:
		_begin_door_passage(best_door)
	return true


func _horizontal_distance_to_segment(point: Vector3, start: Vector3, end: Vector3) -> float:
	var point_2d := Vector2(point.x, point.z)
	var start_2d := Vector2(start.x, start.z)
	var segment := Vector2(end.x, end.z) - start_2d
	if segment.length_squared() <= 0.0001:
		return point_2d.distance_to(start_2d)
	var parameter: float = clampf((point_2d - start_2d).dot(segment) / segment.length_squared(), 0.0, 1.0)
	return point_2d.distance_to(start_2d + segment * parameter)


func _complete_doorway_maneuver() -> void:
	_trace("DOORWAY_COMPLETE_BEGIN active=%s stage=%s door=%s waiting=%s waiting_door_valid=%s position=%s velocity=%s pending=%s pending_target=%s nav_target=%s state=%s" % [str(_doorway_maneuver_active), DoorwayStage.keys()[_doorway_maneuver_stage], _doorway_maneuver_door.name if is_instance_valid(_doorway_maneuver_door) else "invalid_or_none", str(_door_waiting), str(is_instance_valid(_waiting_door)), global_position, velocity, str(_doorway_has_pending_target), _doorway_pending_target, navigation_agent.target_position, _trace_state_name()])
	var crossed_door_normal: Vector3 = _doorway_maneuver_geometry["traversal_normal"]
	var completed_door_name: String = _doorway_maneuver_door.name if is_instance_valid(_doorway_maneuver_door) else "unknown"
	var resumed_pending_target: bool = _doorway_has_pending_target
	var pending_target: Vector3 = _doorway_pending_target
	var pending_reason: String = _doorway_pending_reason
	var pending_state: String = _trace_reason_state(pending_reason)
	_trace("DOORWAY_MANEUVER_COMPLETE door=%s state=%s pending=%s pending_target=%s pending_reason=%s pending_belongs_to_current_state=%s" % [completed_door_name, _trace_state_name(), str(resumed_pending_target), pending_target, pending_reason, str(pending_state == _trace_state_name())])
	_doorway_maneuver_active = false
	_doorway_maneuver_door = null
	_doorway_maneuver_geometry.clear()
	_trace_doorway_stage(DoorwayStage.NONE, "maneuver_completed")
	_doorway_maneuver_exit_depth = 0.0
	_doorway_physical_block_elapsed = 0.0
	_trace("DOORWAY_COMPLETE_RESULT active=%s stage=%s waiting=%s waiting_door_valid=%s pending=%s nav_target=%s state=%s" % [str(_doorway_maneuver_active), DoorwayStage.keys()[_doorway_maneuver_stage], str(_door_waiting), str(is_instance_valid(_waiting_door)), str(_doorway_has_pending_target), navigation_agent.target_position, _trace_state_name()])
	if _doorway_has_pending_target:
		_doorway_has_pending_target = false
		_doorway_pending_reason = ""
		_trace("DOORWAY_PENDING_TARGET_RESUME target=%s original_reason=%s current_state=%s belongs_to_current_state=%s" % [pending_target, pending_reason, _trace_state_name(), str(pending_state == _trace_state_name())])
		move_to(pending_target, "doorway_resume:%s" % pending_reason)
	elif _has_destination:
		# The old route may still start with the near-side projection waypoint that
		# caused the detour. A tiny target change asks NavigationAgent3D for a new
		# route from the enemy's now-cleared physical position.
		var target_position: Vector3 = navigation_agent.target_position
		var adjusted_target: Vector3 = target_position + crossed_door_normal * 0.001
		_trace("TARGET_ASSIGNED source=_complete_doorway_maneuver reason=doorway_crossing_repath state=%s previous=%s new=%s" % [_trace_state_name(), target_position, adjusted_target])
		navigation_agent.target_position = adjusted_target
		_path_update_frames_remaining = 2
		_destination_reached = false
		_destination_failed = false
		_destination_arrival_pending = false


func _fail_doorway_maneuver(reason: String) -> void:
	var door_name: String = _doorway_maneuver_door.name if is_instance_valid(_doorway_maneuver_door) else "invalid_or_none"
	_trace("DOORWAY_MANEUVER_FAILED reason=%s door=%s stage=%s state=%s position=%s target=%s" % [reason, door_name, DoorwayStage.keys()[_doorway_maneuver_stage], _trace_state_name(), global_position, navigation_agent.target_position])
	if _door_waiting:
		_clear_door_wait("doorway_failed:%s" % reason, true)
	_cancel_doorway_maneuver()
	_destination_reached = false
	_destination_arrival_pending = false
	_destination_failed = true
	_has_destination = false
	_path_update_frames_remaining = 0
	_stop_horizontal_movement()
	_reset_physical_navigation_block("doorway_maneuver_failed")


func _cancel_doorway_maneuver() -> void:
	_trace("DOORWAY_CANCEL_BEGIN active=%s stage=%s door=%s waiting=%s waiting_door=%s waiting_door_valid=%s active_destination=%s pending=%s pending_target=%s nav_target=%s state=%s" % [str(_doorway_maneuver_active), DoorwayStage.keys()[_doorway_maneuver_stage], _doorway_maneuver_door.name if is_instance_valid(_doorway_maneuver_door) else "invalid_or_none", str(_door_waiting), _waiting_door.name if is_instance_valid(_waiting_door) else "invalid_or_none", str(is_instance_valid(_waiting_door)), str(_has_destination), str(_doorway_has_pending_target), _doorway_pending_target, navigation_agent.target_position, _trace_state_name()])
	if _doorway_maneuver_active or _doorway_has_pending_target:
		_trace("DOORWAY_MANEUVER_CANCEL state=%s door=%s active_destination=%s nav_target_retained=%s pending=%s pending_target=%s pending_reason=%s" % [_trace_state_name(), _doorway_maneuver_door.name if is_instance_valid(_doorway_maneuver_door) else "unknown", str(_has_destination), navigation_agent.target_position, str(_doorway_has_pending_target), _doorway_pending_target, _doorway_pending_reason])
	_doorway_maneuver_active = false
	_doorway_maneuver_door = null
	_doorway_maneuver_geometry.clear()
	_trace_doorway_stage(DoorwayStage.NONE, "maneuver_cancelled")
	_doorway_maneuver_exit_depth = 0.0
	_doorway_has_pending_target = false
	_doorway_pending_reason = ""
	_doorway_physical_block_elapsed = 0.0
	_trace("DOORWAY_CANCEL_RESULT active=%s stage=%s door=%s waiting=%s waiting_door=%s waiting_door_valid=%s active_destination=%s pending=%s nav_target=%s state=%s" % [str(_doorway_maneuver_active), DoorwayStage.keys()[_doorway_maneuver_stage], _doorway_maneuver_door.name if is_instance_valid(_doorway_maneuver_door) else "invalid_or_none", str(_door_waiting), _waiting_door.name if is_instance_valid(_waiting_door) else "invalid_or_none", str(is_instance_valid(_waiting_door)), str(_has_destination), str(_doorway_has_pending_target), navigation_agent.target_position, _trace_state_name()])


## Cancels an active doorway maneuver when a new patrol destination lies on
## the enemy's current side of the doorway (before crossing), preventing
## patrol from finishing a stale doorway crossing into the wrong room.
func _should_cancel_doorway_for_new_target(target_position: Vector3, reason: String) -> bool:
	if not reason.begins_with("PATROL:") or _doorway_maneuver_geometry.is_empty():
		return false
	if _doorway_maneuver_stage == DoorwayStage.TRAVERSE:
		return false
	var centerline: Vector3 = _doorway_maneuver_geometry.get("centerline", Vector3.ZERO)
	var normal: Vector3 = _doorway_maneuver_geometry.get("traversal_normal", Vector3.ZERO)
	if normal.length_squared() <= 0.0001:
		return false
	var enemy_side: float = (global_position - centerline).dot(normal)
	var target_side: float = (target_position - centerline).dot(normal)
	return enemy_side * target_side > 0.0 and absf(target_side) > 0.25


## Detects when BACK_OUT, ALIGN, or TRAVERSE is physically pinned against a wall
## or prop while actively trying to move, failing fast instead of waiting out
## the full stage timeout.
func _is_doorway_stage_physically_blocked(delta: float) -> bool:
	if delta <= 0.0 or _door_waiting or _doorway_maneuver_stage == DoorwayStage.FACE_TRAVERSE:
		_doorway_physical_block_elapsed = 0.0
		return false
	var requested_velocity: Vector3 = _trace_physics_movement.get("before_slide_horizontal_velocity", Vector3.ZERO)
	var requested_speed: float = requested_velocity.length()
	var requested_distance: float = requested_speed * delta
	if requested_speed < PHYSICAL_BLOCK_MIN_REQUESTED_SPEED or requested_distance <= 0.0001:
		_doorway_physical_block_elapsed = 0.0
		return false
	var displacement: Vector3 = _trace_physics_movement.get("displacement", Vector3.ZERO)
	var horizontal_displacement := Vector3(displacement.x, 0.0, displacement.z)
	var progress: float = horizontal_displacement.dot(requested_velocity.normalized())
	if progress >= requested_distance * PHYSICAL_BLOCK_MIN_MOVEMENT_RATIO:
		_doorway_physical_block_elapsed = 0.0
		return false
	var has_blocking_contact: bool = false
	var slide_collisions: Array = _trace_physics_movement.get("slide_collisions", [])
	for collision: Dictionary in slide_collisions:
		var normal: Vector3 = collision.get("normal", Vector3.ZERO)
		if normal.dot(up_direction) >= PHYSICAL_BLOCK_MAX_FLOOR_NORMAL_DOT:
			continue
		if requested_velocity.dot(normal) < -0.05:
			has_blocking_contact = true
			break
	if not has_blocking_contact:
		_doorway_physical_block_elapsed = 0.0
		return false
	_doorway_physical_block_elapsed += delta
	return _doorway_physical_block_elapsed >= DOORWAY_PHYSICAL_BLOCK_TIMEOUT_SECONDS


func _follow_navigation_path(delta: float) -> void:
	if _destination_arrival_pending:
		var distance_to_target: float = navigation_agent.distance_to_target()
		if distance_to_target > navigation_agent.target_desired_distance:
			# If residual momentum carried the body back outside the arrival radius,
			# approach the final target again with a stopping-distance speed limit.
			var correction_direction: Vector3 = navigation_agent.target_position - global_position
			correction_direction.y = 0.0
			var correction_speed: float = sqrt(
				2.0 * horizontal_deceleration *
				maxf(distance_to_target - navigation_agent.target_desired_distance, 0.0)
			)
			var facing_direction: Vector3 = _turn_toward_direction(correction_direction, delta)
			_approach_horizontal_speed(facing_direction, minf(get_active_move_speed(), correction_speed), delta)
		else:
			_approach_horizontal_speed(Vector3.ZERO, 0.0, delta)

		if _horizontal_speed() <= SETTLED_SPEED_THRESHOLD and distance_to_target <= navigation_agent.target_desired_distance:
			_stop_horizontal_movement()
			_destination_reached = true
			_destination_failed = false
			_destination_arrival_pending = false
			_has_destination = false
		return

	# Ask the agent for its current waypoint before checking completion. This also
	# lets it refresh a newly assigned path before we decide it has no route.
	var next_path_position: Vector3 = navigation_agent.get_next_path_position()
	_trace_last_next_path_position = next_path_position
	_trace_next_path_position_frame = Engine.get_physics_frames()
	if navigation_agent.is_navigation_finished():
		if navigation_agent.is_target_reached():
			_destination_arrival_pending = true
			_approach_horizontal_speed(Vector3.ZERO, 0.0, delta)
			if _horizontal_speed() <= SETTLED_SPEED_THRESHOLD:
				_stop_horizontal_movement()
				_destination_reached = true
				_destination_failed = false
				_destination_arrival_pending = false
				_has_destination = false
		else:
			_destination_reached = false
			_destination_failed = true
			_destination_arrival_pending = false
			_has_destination = false
			_approach_horizontal_speed(Vector3.ZERO, 0.0, delta)
		return

	var current_navigation_path: PackedVector3Array = navigation_agent.get_current_navigation_path()
	var current_path_index: int = navigation_agent.get_current_navigation_path_index()
	var target_is_reachable: bool = navigation_agent.is_target_reachable()
	if not target_is_reachable and not _is_valid_partial_navigation_path(
		current_navigation_path,
		current_path_index,
		next_path_position
	):
		_trace("NAVIGATION_DESTINATION_FAILED reason=unreachable_without_valid_partial_path target=%s path_points=%d path_index=%d next_path_position=%s" % [navigation_agent.target_position, current_navigation_path.size(), current_path_index, next_path_position])
		_destination_reached = false
		_destination_failed = true
		_destination_arrival_pending = false
		_has_destination = false
		_stop_horizontal_movement()
		return
	if (
		not target_is_reachable
		and not current_navigation_path.is_empty()
		and current_path_index >= current_navigation_path.size() - 1
		and _horizontal_distance(global_position, current_navigation_path[current_navigation_path.size() - 1]) <= navigation_agent.path_desired_distance
	):
		_trace("NAVIGATION_DESTINATION_FAILED reason=unreachable_partial_endpoint_reached target=%s endpoint=%s" % [navigation_agent.target_position, current_navigation_path[current_navigation_path.size() - 1]])
		_destination_reached = false
		_destination_failed = true
		_destination_arrival_pending = false
		_has_destination = false
		_stop_horizontal_movement()
		return

	var direction: Vector3 = next_path_position - global_position
	direction.y = 0.0

	if direction.length_squared() > 0.0001:
		direction = direction.normalized()
		if _request_door_ahead(direction):
			_approach_horizontal_speed(Vector3.ZERO, 0.0, delta)
			return
		var facing_direction: Vector3 = _turn_toward_direction(direction, delta)
		# Use the remaining path length for final-destination braking. Corner
		# braking is calculated separately from the next path vertex below. An
		# unreachable target can only end at the partial path's last waypoint, so
		# brake against that waypoint's threshold instead of the requested target.
		var braking_arrival_distance: float = (
			navigation_agent.path_desired_distance
			if not target_is_reachable
			else navigation_agent.target_desired_distance
		)
		var remaining_braking_distance: float = maxf(
			_get_remaining_path_distance(next_path_position, current_navigation_path, current_path_index)
				- braking_arrival_distance,
			0.0
		)
		var destination_speed_limit: float = sqrt(2.0 * horizontal_deceleration * remaining_braking_distance)
		var corner_speed_limit: float = _get_corner_speed_limit(
			current_navigation_path,
			current_path_index,
			next_path_position
		)
		var turn_alignment_speed_limit: float = _get_turn_alignment_speed_limit(
			facing_direction,
			direction
		)
		var target_speed: float = minf(
			get_active_move_speed(),
			minf(destination_speed_limit, minf(corner_speed_limit, turn_alignment_speed_limit))
		)
		_navigation_intent_horizontal_velocity = Vector3(facing_direction.x, 0.0, facing_direction.z) * target_speed
		_approach_horizontal_speed(facing_direction, target_speed, delta)
	else:
		_approach_horizontal_speed(Vector3.ZERO, 0.0, delta)


func _is_valid_partial_navigation_path(
	path: PackedVector3Array,
	path_index: int,
	next_path_position: Vector3
) -> bool:
	if path.is_empty() or path_index < 0 or path_index >= path.size():
		return false
	if not next_path_position.is_finite():
		return false
	for index: int in range(path_index, path.size()):
		if not path[index].is_finite():
			return false
	return true


func _turn_toward_direction(direction: Vector3, delta: float) -> Vector3:
	var horizontal_direction: Vector3 = direction
	horizontal_direction.y = 0.0
	if horizontal_direction.length_squared() <= 0.0001:
		return Vector3.ZERO
	horizontal_direction = horizontal_direction.normalized()
	var desired_yaw: float = atan2(-horizontal_direction.x, -horizontal_direction.z)
	var maximum_turn: float = deg_to_rad(turn_speed_degrees) * delta
	var smoothed_yaw: float = rotate_toward(global_rotation.y, desired_yaw, maximum_turn)
	global_rotation = Vector3(0.0, smoothed_yaw, 0.0)
	var facing_direction: Vector3 = -global_basis.z
	facing_direction.y = 0.0
	return facing_direction.normalized()


func _get_remaining_path_distance(
	next_path_position: Vector3,
	path: PackedVector3Array,
	next_path_index: int
) -> float:
	if path.is_empty():
		return navigation_agent.distance_to_target()

	var clamped_path_index: int = clampi(
		next_path_index,
		0,
		path.size() - 1
	)
	var remaining_distance: float = global_position.distance_to(next_path_position)
	for path_index: int in range(clamped_path_index + 1, path.size()):
		remaining_distance += path[path_index - 1].distance_to(path[path_index])
	return remaining_distance


func _get_corner_speed_limit(
	path: PackedVector3Array,
	corner_path_index: int,
	corner_position: Vector3
) -> float:
	if path.is_empty() or corner_path_index <= 0 or corner_path_index + 1 >= path.size():
		return get_active_move_speed()

	var incoming_direction: Vector3 = corner_position - path[corner_path_index - 1]
	var outgoing_direction: Vector3 = path[corner_path_index + 1] - corner_position
	incoming_direction.y = 0.0
	outgoing_direction.y = 0.0
	if incoming_direction.length_squared() <= 0.0001 or outgoing_direction.length_squared() <= 0.0001:
		return get_active_move_speed()
	incoming_direction = incoming_direction.normalized()
	outgoing_direction = outgoing_direction.normalized()
	var direction_dot: float = clampf(incoming_direction.dot(outgoing_direction), -1.0, 1.0)
	var corner_angle_degrees: float = rad_to_deg(acos(direction_dot))
	var corner_target_speed: float = _get_speed_limit_for_turn_angle(corner_angle_degrees)
	var distance_to_corner: Vector3 = corner_position - global_position
	distance_to_corner.y = 0.0
	var braking_distance: float = maxf(
		distance_to_corner.length() - navigation_agent.path_desired_distance,
		0.0
	)
	return sqrt(
		corner_target_speed * corner_target_speed
			+ 2.0 * horizontal_deceleration * braking_distance
	)


func _get_turn_alignment_speed_limit(facing_direction: Vector3, desired_direction: Vector3) -> float:
	var horizontal_facing: Vector3 = facing_direction
	var horizontal_desired: Vector3 = desired_direction
	horizontal_facing.y = 0.0
	horizontal_desired.y = 0.0
	if horizontal_facing.length_squared() <= 0.0001 or horizontal_desired.length_squared() <= 0.0001:
		return get_active_move_speed()
	horizontal_facing = horizontal_facing.normalized()
	horizontal_desired = horizontal_desired.normalized()
	var alignment_dot: float = clampf(horizontal_facing.dot(horizontal_desired), -1.0, 1.0)
	var misalignment_degrees: float = rad_to_deg(acos(alignment_dot))
	return _get_speed_limit_for_turn_angle(misalignment_degrees)


func _get_speed_limit_for_turn_angle(angle_degrees: float) -> float:
	var active_move_speed: float = get_active_move_speed()
	if angle_degrees <= CORNER_SLOWDOWN_START_ANGLE_DEGREES:
		return active_move_speed
	var turn_severity: float = clampf(
		(angle_degrees - CORNER_SLOWDOWN_START_ANGLE_DEGREES)
			/ (CORNER_FULL_SLOWDOWN_ANGLE_DEGREES - CORNER_SLOWDOWN_START_ANGLE_DEGREES),
		0.0,
		1.0
	)
	var speed_ratio: float = lerpf(1.0, MIN_CORNER_SPEED_RATIO, turn_severity)
	return active_move_speed * speed_ratio


func _approach_horizontal_speed(direction: Vector3, target_speed: float, delta: float) -> void:
	var current_horizontal_velocity := Vector2(velocity.x, velocity.z)
	var current_speed: float = current_horizontal_velocity.length()
	var clamped_target_speed: float = maxf(target_speed, 0.0)
	var rate: float = horizontal_deceleration if clamped_target_speed < current_speed else horizontal_acceleration
	var next_speed: float = move_toward(current_speed, clamped_target_speed, rate * delta)

	if next_speed <= 0.0:
		velocity.x = 0.0
		velocity.z = 0.0
	elif Vector2(direction.x, direction.z).length_squared() > 0.0001:
		# Follow the smoothed facing direction while changing speed.
		var horizontal_direction := Vector2(direction.x, direction.z).normalized()
		velocity.x = horizontal_direction.x * next_speed
		velocity.z = horizontal_direction.y * next_speed
	else:
		# There is no requested heading; retain the current one while slowing down.
		if current_speed > 0.0:
			var coast_direction: Vector2 = current_horizontal_velocity / current_speed
			velocity.x = coast_direction.x * next_speed
			velocity.z = coast_direction.y * next_speed


func _horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


## CharacterBody3D cannot climb stair risers by itself. If the current horizontal
## move hits a low, walkable step, test the same move from just above it and
## place the enemy on the landing surface.
func _try_step_up(delta: float) -> bool:
	if not is_on_floor() or Vector2(velocity.x, velocity.z).length_squared() < 0.01:
		return false

	var horizontal_motion := Vector3(velocity.x, 0.0, velocity.z) * delta
	var initial_collision := KinematicCollision3D.new()
	if not test_move(global_transform, horizontal_motion, initial_collision):
		return false
	if initial_collision.get_normal().dot(up_direction) > 0.2:
		return false

	var raised_transform: Transform3D = global_transform.translated(up_direction * step_up_height)
	if test_move(global_transform, up_direction * step_up_height):
		return false
	if test_move(raised_transform, horizontal_motion):
		return false

	var landing_transform: Transform3D = raised_transform.translated(horizontal_motion)
	var landing_collision := KinematicCollision3D.new()
	if not test_move(landing_transform, -up_direction * (step_up_height + floor_snap_length), landing_collision):
		return false
	if landing_collision.get_normal().dot(up_direction) < cos(floor_max_angle):
		return false

	global_position = landing_transform.origin + landing_collision.get_travel()
	velocity.y = 0.0
	velocity.x = 0.0
	velocity.z = 0.0
	return true


func _open_collided_doors() -> void:
	var capsule := _door_body_shape.shape as CapsuleShape3D if _door_body_shape != null else null
	for collision_index: int in range(get_slide_collision_count()):
		var collider: Object = get_slide_collision(collision_index).get_collider()
		if collider is StaticBody3D and collider.has_method(&"request_enemy_passage"):
			var door := collider as StaticBody3D
			if _is_door_navigation_blocked(door, capsule):
				continue
			_begin_door_passage(door)


func _request_door_ahead(direction: Vector3) -> bool:
	if _doorway_maneuver_active:
		return false
	if _door_waiting or _door_body_shape == null or _door_body_shape.shape == null:
		return _door_waiting

	var capsule := _door_body_shape.shape as CapsuleShape3D
	if capsule == null:
		return false
	var current_path: PackedVector3Array = navigation_agent.get_current_navigation_path()
	var current_path_index: int = navigation_agent.get_current_navigation_path_index()
	for candidate: Node in get_tree().get_nodes_in_group(&"enemy_openable_door"):
		if not candidate is StaticBody3D or not candidate.has_method(&"is_enemy_in_approach_corridor"):
			continue
		var door := candidate as StaticBody3D
		if _is_door_navigation_blocked(door, capsule):
			continue
		var safe_distance: float = float(door.call(&"get_enemy_safe_approach_distance", capsule.radius))
		var is_approaching: bool = bool(door.call(
			&"is_enemy_in_approach_corridor",
			global_position,
			direction,
			safe_distance,
			capsule.radius,
			capsule.height
		))
		if is_approaching:
			var maneuver_started: bool = _start_doorway_maneuver(door, direction, capsule)
			if maneuver_started and _doorway_maneuver_stage == DoorwayStage.BACK_OUT:
				return true
			var passage_waiting: bool = _begin_door_passage(door)
			return passage_waiting or _doorway_maneuver_active

		# The path can first lead away from the door to rejoin navigation mesh, then
		# cross the doorway later. Detect that crossing before following the detour.
		var door_root: Node3D = _get_door_root(door)
		if door_root == null or _horizontal_distance(global_position, door_root.global_position) > maxf(safe_distance + capsule.radius, 2.5):
			continue
		if not door.has_method(&"get_enemy_passage_geometry"):
			continue
		var enemy_center: Vector3 = global_position + Vector3.UP * capsule.height * 0.5
		var geometry: Dictionary = door.call(&"get_enemy_passage_geometry", capsule.radius, enemy_center, self)
		if not bool(geometry.get("valid", false)) or _find_doorway_navigation_link(geometry) == null:
			continue
		var crossing_direction: Vector3 = _get_path_door_crossing_direction(
			geometry,
			current_path,
			current_path_index,
			capsule.radius
		)
		if crossing_direction.length_squared() > 0.0001:
			var maneuver_started: bool = _start_doorway_maneuver(door, crossing_direction, capsule)
			if maneuver_started and _doorway_maneuver_stage == DoorwayStage.BACK_OUT:
				return true
			var passage_waiting: bool = _begin_door_passage(door)
			return passage_waiting or _doorway_maneuver_active
	return false


func _get_door_root(door: StaticBody3D) -> Node3D:
	var hinge: Node = door.get_parent()
	return hinge.get_parent() as Node3D if hinge != null and hinge.get_parent() != null else null


func _get_path_door_crossing_direction(
	geometry: Dictionary,
	path: PackedVector3Array,
	path_index: int,
	enemy_radius: float
) -> Vector3:
	if path.size() < 2:
		return Vector3.ZERO
	var centerline: Vector3 = geometry["centerline"]
	var normal: Vector3 = geometry["traversal_normal"]
	var lateral: Vector3 = geometry["lateral_axis"]
	var half_width: float = float(geometry["opening_width"]) * 0.5
	var current_side: float = (global_position - centerline).dot(normal)
	var first_segment: int = clampi(path_index, 0, path.size() - 2)
	for path_segment: int in range(first_segment, path.size() - 1):
		var first_point: Vector3 = path[path_segment]
		var second_point: Vector3 = path[path_segment + 1]
		var first_side: float = (first_point - centerline).dot(normal)
		var second_side: float = (second_point - centerline).dot(normal)
		if first_side * second_side > 0.0 or is_equal_approx(first_side, second_side):
			continue
		var crossing_fraction: float = clampf(first_side / (first_side - second_side), 0.0, 1.0)
		var crossing_point: Vector3 = first_point.lerp(second_point, crossing_fraction)
		var crossing_lateral_offset: float = absf((crossing_point - centerline).dot(lateral))
		if crossing_lateral_offset > half_width + enemy_radius * 0.5:
			continue
		var travel_sign: float = signf(second_side - first_side)
		if current_side * travel_sign >= 0.0:
			continue
		return normal * travel_sign
	return Vector3.ZERO


func _begin_door_passage(door: StaticBody3D) -> bool:
	if _door_waiting and _waiting_door == door:
		_trace("DOOR_WAIT_REUSED door=%s valid=%s stage=%s" % [door.name, str(is_instance_valid(door)), DoorwayStage.keys()[_doorway_maneuver_stage]])
		return true

	var door_is_open: bool = bool(door.get("toggle"))
	var door_is_interactable: bool = bool(door.get("interactable"))
	if not (door_is_open and door_is_interactable) \
		and not (not door_is_open and not door_is_interactable) \
		and door.has_method(&"get_enemy_swing_plan") \
		and _door_body_shape != null \
		and _door_body_shape.shape is CapsuleShape3D:
		var capsule := _door_body_shape.shape as CapsuleShape3D
		var swing_plan: Dictionary = door.call(&"get_enemy_swing_plan", self, capsule.radius)
		if bool(swing_plan.get("valid", false)) and not bool(swing_plan.get("safe_to_open", false)):
			if not _doorway_maneuver_active:
				_start_doorway_maneuver(door, _get_horizontal_facing_direction(), capsule)
			elif _doorway_maneuver_door == door:
				var required_standoff: float = float(swing_plan.get("required_standoff", 0.0))
				if required_standoff > _doorway_maneuver_staging_depth:
					_doorway_maneuver_staging_depth = required_standoff
					_doorway_maneuver_geometry["minimum_standoff"] = maxf(
						float(_doorway_maneuver_geometry["minimum_standoff"]), required_standoff
					)
					var side_depth: float = absf((global_position - _doorway_maneuver_geometry["centerline"]).dot(
						_doorway_maneuver_geometry["traversal_normal"]
					))
					if side_depth + DOORWAY_STAGE_POSITION_TOLERANCE < required_standoff:
						_trace_doorway_stage(DoorwayStage.BACK_OUT, "door_swing_plan_requires_more_standoff")
			return _doorway_maneuver_active and _doorway_maneuver_door == door

	var ready_callback := Callable(self, "_on_enemy_passage_ready").bind(door)
	if not door.is_connected(&"enemy_passage_ready", ready_callback):
		door.connect(&"enemy_passage_ready", ready_callback)
	if not door.is_connected(&"enemy_passage_closing", Callable(self, "_on_enemy_passage_closing").bind(door)):
		door.connect(&"enemy_passage_closing", Callable(self, "_on_enemy_passage_closing").bind(door))

	_waiting_door = door
	_door_waiting = true
	_door_wait_elapsed = 0.0
	_trace_last_door_wait_snapshot_msec = Time.get_ticks_msec()
	_trace_waiting_door_status("wait_started")
	var enemy_radius: float = (_door_body_shape.shape as CapsuleShape3D).radius \
		if _door_body_shape != null and _door_body_shape.shape is CapsuleShape3D else 0.0
	var passage_ready: bool = bool(door.call(&"request_enemy_passage", self, enemy_radius))
	_trace_waiting_door_status("request_returned:%s" % ("ready" if passage_ready else "waiting"))
	if passage_ready:
		_track_open_door(door)
		_clear_door_wait("request_returned_ready")
		return false
	return true


func _on_enemy_passage_ready(enemy_body: CharacterBody3D, door: StaticBody3D) -> void:
	_trace("DOOR_READY_SIGNAL_RECEIVED enemy=%s is_this_enemy=%s door=%s door_valid=%s waiting=%s waiting_door=%s" % [enemy_body.name if is_instance_valid(enemy_body) else "invalid_enemy", str(enemy_body == self), door.name if is_instance_valid(door) else "invalid_door", str(is_instance_valid(door)), str(_door_waiting), _waiting_door.name if is_instance_valid(_waiting_door) else "invalid_or_none"])
	if enemy_body == self:
		_track_open_door(door)
		_clear_door_wait("enemy_passage_ready_signal")


func _on_enemy_passage_closing(enemy_body: CharacterBody3D, door: StaticBody3D) -> void:
	if enemy_body != self:
		return
	if _open_doors_being_traversed.has(door):
		_begin_door_passage(door)


func _get_door_wait_failure_reason(delta: float) -> String:
	if not is_instance_valid(_waiting_door):
		return "door_invalidated"
	if not _waiting_door.is_in_group(&"enemy_openable_door"):
		return "door_no_longer_openable"
	_door_wait_elapsed += delta
	if _door_wait_elapsed >= DOOR_PASSAGE_WAIT_TIMEOUT_SECONDS:
		return "passage_ready_timeout"
	return ""


func _fail_door_passage_wait(reason: String) -> void:
	var door_name: String = _waiting_door.name if is_instance_valid(_waiting_door) else "invalid_or_none"
	if is_instance_valid(_waiting_door) and not _waiting_door.is_in_group(&"enemy_openable_door"):
		_disable_navigation_link_for_locked_door(_waiting_door)
	_trace("DOOR_PASSAGE_WAIT_FAILED reason=%s door=%s elapsed=%.3f destination=%s state=%s" % [reason, door_name, _door_wait_elapsed, navigation_agent.target_position, _trace_state_name()])
	_clear_door_wait("passage_failed:%s" % reason, true)
	_destination_reached = false
	_destination_arrival_pending = false
	_destination_failed = true
	_has_destination = false
	_path_update_frames_remaining = 0
	_stop_horizontal_movement()
	_reset_physical_navigation_block("door_passage_wait_failed")


func _disable_navigation_link_for_locked_door(door: StaticBody3D) -> void:
	if not door.has_method(&"get_enemy_passage_geometry") or _door_body_shape == null:
		return
	var capsule := _door_body_shape.shape as CapsuleShape3D
	if capsule == null:
		return
	var enemy_center: Vector3 = global_position + Vector3.UP * capsule.height * 0.5
	var geometry: Dictionary = door.call(&"get_enemy_passage_geometry", capsule.radius, enemy_center, self)
	if not bool(geometry.get("valid", false)):
		return
	var link: NavigationLink3D = _find_doorway_navigation_link(geometry)
	if link != null:
		link.enabled = false
		_trace("DOOR_NAVIGATION_LINK_DISABLED door=%s link=%s reason=door_no_longer_openable" % [door.name, link.name])


func _clear_door_wait(reason: String, cancel_passage_request: bool = false) -> void:
	_trace_waiting_door_status("clear_begin:%s" % reason)
	var door: StaticBody3D = _waiting_door
	if cancel_passage_request and is_instance_valid(door):
		if door.has_method(&"cancel_enemy_passage"):
			door.call(&"cancel_enemy_passage", self)
		var ready_callback := Callable(self, "_on_enemy_passage_ready").bind(door)
		if door.has_signal(&"enemy_passage_ready") and door.is_connected(&"enemy_passage_ready", ready_callback):
			door.disconnect(&"enemy_passage_ready", ready_callback)
		var closing_callback := Callable(self, "_on_enemy_passage_closing").bind(door)
		if door.has_signal(&"enemy_passage_closing") and door.is_connected(&"enemy_passage_closing", closing_callback):
			door.disconnect(&"enemy_passage_closing", closing_callback)
	_door_waiting = false
	_waiting_door = null
	_door_wait_elapsed = 0.0
	_trace_waiting_door_status("clear_result:%s" % reason)


func _track_open_door(door: StaticBody3D) -> void:
	if is_instance_valid(door) and not _open_doors_being_traversed.has(door):
		_open_doors_being_traversed.append(door)


func _release_cleared_door_passages() -> void:
	for index: int in range(_open_doors_being_traversed.size() - 1, -1, -1):
		var door: StaticBody3D = _open_doors_being_traversed[index]
		if not is_instance_valid(door):
			_open_doors_being_traversed.remove_at(index)
		elif not _door_waiting:
			var capsule := _door_body_shape.shape as CapsuleShape3D if _door_body_shape != null else null
			var clear_distance: float = (
				float(door.call(&"get_enemy_safe_approach_distance", capsule.radius))
				if capsule != null
				else 0.0
			)
			if capsule == null or global_position.distance_to(door.global_position) > clear_distance:
				door.call(&"release_enemy_passage", self)
				_open_doors_being_traversed.remove_at(index)


func _stop_horizontal_movement() -> void:
	velocity.x = 0.0
	velocity.z = 0.0
