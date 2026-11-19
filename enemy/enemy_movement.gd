extends CharacterBody3D

## Horizontal movement speed while following a navigation path.
@export_range(0.0, 10.0, 0.1) var move_speed: float = 2.0
@export_range(0.0, 10.0, 0.1) var chase_move_speed: float = 3.2
@export_range(0.1, 10.0, 0.1) var horizontal_acceleration: float = 3.0
@export_range(0.1, 20.0, 0.1) var horizontal_deceleration: float = 5.0
@export_range(30.0, 360.0, 5.0) var turn_speed_degrees: float = 180.0
@export_range(0.1, 1.0, 0.05) var step_up_height: float = 0.35

const TARGET_CHANGE_EPSILON: float = 0.1
const SETTLED_SPEED_THRESHOLD: float = 0.05
const CORNER_SLOWDOWN_START_ANGLE_DEGREES: float = 25.0
const CORNER_FULL_SLOWDOWN_ANGLE_DEGREES: float = 110.0
const MIN_CORNER_SPEED_RATIO: float = 0.5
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
var _path_update_frames_remaining: int = 0
var _door_waiting: bool = false
var _waiting_door: StaticBody3D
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

func _ready() -> void:
	floor_snap_length = maxf(floor_snap_length, step_up_height + 0.05)
	_door_body_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if _door_body_shape == null or _door_body_shape.shape == null:
		push_warning("Enemy door approach detection needs the existing CollisionShape3D.")


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity += get_gravity() * delta

	if _door_waiting:
		_approach_horizontal_speed(Vector3.ZERO, 0.0, delta)
	elif _doorway_maneuver_active:
		if _doorway_maneuver_stage == DoorwayStage.TRAVERSE:
			_follow_doorway_traversal(delta)
		else:
			_follow_doorway_alignment(delta)
	elif _has_destination:
		if _path_update_frames_remaining > 0:
			navigation_agent.get_next_path_position()
			_path_update_frames_remaining -= 1
		else:
			_follow_navigation_path(delta)
	else:
		_approach_horizontal_speed(Vector3.ZERO, 0.0, delta)

	var stepped_up: bool = _try_step_up(delta)
	move_and_slide()
	_update_doorway_maneuver_after_move()
	_open_collided_doors()
	_release_cleared_door_passages()
	if stepped_up:
		apply_floor_snap()


## Starts moving toward a world-space position using the NavigationAgent3D path.
func move_to(target_position: Vector3) -> void:
	if _doorway_maneuver_active:
		var previous_queued_target: Vector3 = _doorway_pending_target if _doorway_has_pending_target else navigation_agent.target_position
		var has_previous_target: bool = _doorway_has_pending_target or _has_destination
		if has_previous_target and previous_queued_target.distance_to(target_position) < TARGET_CHANGE_EPSILON:
			return
		_doorway_pending_target = target_position
		_doorway_has_pending_target = true
		return

	if _has_destination and navigation_agent.target_position.distance_to(target_position) < TARGET_CHANGE_EPSILON:
		return

	_has_destination = true
	_destination_reached = false
	_destination_failed = false
	_destination_arrival_pending = false
	_path_update_frames_remaining = 2
	navigation_agent.target_position = target_position


## Selects the higher speed cap used during pursuit without changing current velocity.
func set_chase_mode(enabled: bool) -> void:
	_chase_mode = enabled


## Returns the speed ceiling currently used by navigation and braking calculations.
func get_active_move_speed() -> float:
	return chase_move_speed if _chase_mode else move_speed


func _horizontal_distance(first: Vector3, second: Vector3) -> float:
	return Vector2(first.x, first.z).distance_to(Vector2(second.x, second.z))


func _get_horizontal_facing_direction() -> Vector3:
	var direction: Vector3 = -global_basis.z
	direction.y = 0.0
	return direction.normalized()


func stop_moving(preserve_active_doorway_maneuver: bool = false) -> void:
	_has_destination = false
	_destination_reached = false
	_destination_failed = false
	_destination_arrival_pending = false
	_path_update_frames_remaining = 0
	if not preserve_active_doorway_maneuver:
		_cancel_doorway_maneuver()


## Returns true only after the NavigationAgent3D reports that the target was reached.
func has_reached_destination() -> bool:
	return _destination_reached


## Returns true when the current destination failed instead of being reached.
func has_failed_destination() -> bool:
	return _destination_failed


func _follow_doorway_alignment(delta: float) -> void:
	if not is_instance_valid(_doorway_maneuver_door):
		_cancel_doorway_maneuver()
		return
	var centerline: Vector3 = _doorway_maneuver_geometry["centerline"]
	var normal: Vector3 = _doorway_maneuver_geometry["traversal_normal"]
	var lateral: Vector3 = _doorway_maneuver_geometry["lateral_axis"]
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
		var align_target: Vector3 = centerline + normal * (_doorway_maneuver_side_sign * _doorway_maneuver_staging_depth)
		align_target.y = global_position.y
		desired_direction = align_target - global_position
		desired_direction.y = 0.0
		distance_to_stage_target = desired_direction.length()
		position_tolerance = DOORWAY_STAGE_POSITION_TOLERANCE
	elif _doorway_maneuver_stage == DoorwayStage.FACE_TRAVERSE:
		desired_direction = normal * _doorway_maneuver_traversal_sign
		var facing_direction: Vector3 = _turn_toward_direction(desired_direction, delta)
		var facing_dot: float = clampf(facing_direction.dot(desired_direction), -1.0, 1.0)
		if facing_dot >= DOORWAY_FACING_DOT_THRESHOLD:
			_doorway_maneuver_stage = DoorwayStage.TRAVERSE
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
		_approach_horizontal_speed(Vector3.ZERO, 0.0, delta)
		return
	if distance_to_stage_target <= position_tolerance:
		_approach_horizontal_speed(Vector3.ZERO, 0.0, delta)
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
		if not alignment_outward_is_valid:
			target_speed = 0.0
		elif facing_dot < DOORWAY_FACE_MOVE_ALIGNMENT_DOT or outward_facing_dot < -0.01:
			target_speed = 0.0
		else:
			var blend: float = clampf(
				(facing_dot - DOORWAY_FACE_MOVE_ALIGNMENT_DOT)
				/ (DOORWAY_FACING_DOT_THRESHOLD - DOORWAY_FACE_MOVE_ALIGNMENT_DOT),
				0.0,
				1.0
			)
			target_speed *= blend
	elif facing_dot < DOORWAY_FACING_DOT_THRESHOLD:
		target_speed = 0.0
	_approach_horizontal_speed(facing_direction, target_speed, delta)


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


func _update_doorway_maneuver_after_move() -> void:
	if not _doorway_maneuver_active or not is_instance_valid(_doorway_maneuver_door):
		return
	var centerline: Vector3 = _doorway_maneuver_geometry["centerline"]
	var normal: Vector3 = _doorway_maneuver_geometry["traversal_normal"]
	var lateral: Vector3 = _doorway_maneuver_geometry["lateral_axis"]
	var signed_depth: float = (global_position - centerline).dot(normal)
	var lateral_offset: float = absf((global_position - centerline).dot(lateral))
	if _doorway_maneuver_stage == DoorwayStage.BACK_OUT:
		if absf(signed_depth - _doorway_maneuver_side_sign * _doorway_maneuver_staging_depth) <= DOORWAY_STAGE_POSITION_TOLERANCE \
			and _horizontal_speed() <= DOORWAY_SETTLED_SPEED_THRESHOLD:
			_doorway_maneuver_stage = DoorwayStage.ALIGN
			_begin_door_passage(_doorway_maneuver_door)
	elif _doorway_maneuver_stage == DoorwayStage.ALIGN:
		if lateral_offset <= float(_doorway_maneuver_geometry["safe_lateral_tolerance"]) \
			and _horizontal_speed() <= DOORWAY_SETTLED_SPEED_THRESHOLD:
			_doorway_maneuver_stage = DoorwayStage.FACE_TRAVERSE
	elif _doorway_maneuver_stage == DoorwayStage.TRAVERSE:
		var radius: float = float(_doorway_maneuver_geometry["enemy_radius"])
		var cleared_depth: float = maxf(_doorway_maneuver_exit_depth, radius + DOORWAY_STAGE_POSITION_TOLERANCE)
		if signed_depth * _doorway_maneuver_traversal_sign >= cleared_depth:
			_complete_doorway_maneuver()


func _start_doorway_maneuver(door: StaticBody3D, direction: Vector3, capsule: CapsuleShape3D) -> bool:
	if _doorway_maneuver_active:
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

	_doorway_maneuver_active = true
	_doorway_maneuver_door = door
	_doorway_maneuver_geometry = geometry
	_doorway_maneuver_geometry["enemy_radius"] = capsule.radius
	_doorway_maneuver_side_sign = side_sign
	_doorway_maneuver_traversal_sign = travel_sign
	_doorway_maneuver_staging_depth = staging_depth
	_doorway_maneuver_exit_depth = exit_depth
	_doorway_maneuver_stage = DoorwayStage.BACK_OUT
	if absf(side_offset - side_sign * staging_depth) <= DOORWAY_STAGE_POSITION_TOLERANCE:
		_doorway_maneuver_stage = DoorwayStage.ALIGN
	return true


func _find_doorway_navigation_link(geometry: Dictionary) -> NavigationLink3D:
	var centerline: Vector3 = geometry["centerline"]
	var normal: Vector3 = geometry["traversal_normal"]
	var width: float = float(geometry["opening_width"])
	var nearest_link: NavigationLink3D
	var nearest_distance: float = INF
	for candidate: Node in get_tree().root.find_children("*", "NavigationLink3D", true, false):
		var link := candidate as NavigationLink3D
		if link == null or not link.enabled \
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


func _horizontal_distance_to_segment(point: Vector3, start: Vector3, end: Vector3) -> float:
	var point_2d := Vector2(point.x, point.z)
	var start_2d := Vector2(start.x, start.z)
	var segment := Vector2(end.x, end.z) - start_2d
	if segment.length_squared() <= 0.0001:
		return point_2d.distance_to(start_2d)
	var parameter: float = clampf((point_2d - start_2d).dot(segment) / segment.length_squared(), 0.0, 1.0)
	return point_2d.distance_to(start_2d + segment * parameter)


func _complete_doorway_maneuver() -> void:
	var crossed_door_normal: Vector3 = _doorway_maneuver_geometry["traversal_normal"]
	_doorway_maneuver_active = false
	_doorway_maneuver_door = null
	_doorway_maneuver_geometry.clear()
	_doorway_maneuver_stage = DoorwayStage.NONE
	_doorway_maneuver_exit_depth = 0.0
	if _doorway_has_pending_target:
		var pending_target: Vector3 = _doorway_pending_target
		_doorway_has_pending_target = false
		move_to(pending_target)
	elif _has_destination:
		# The old route may still start with the near-side projection waypoint that
		# caused the detour. A tiny target change asks NavigationAgent3D for a new
		# route from the enemy's now-cleared physical position.
		var target_position: Vector3 = navigation_agent.target_position
		navigation_agent.target_position = target_position + crossed_door_normal * 0.001
		_path_update_frames_remaining = 2
		_destination_reached = false
		_destination_failed = false
		_destination_arrival_pending = false


func _cancel_doorway_maneuver() -> void:
	_doorway_maneuver_active = false
	_doorway_maneuver_door = null
	_doorway_maneuver_geometry.clear()
	_doorway_maneuver_stage = DoorwayStage.NONE
	_doorway_maneuver_exit_depth = 0.0
	_doorway_has_pending_target = false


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
			push_warning("Enemy stopped because its navigation target is unreachable.")
		return

	var direction: Vector3 = next_path_position - global_position
	direction.y = 0.0

	if direction.length_squared() > 0.0001:
		direction = direction.normalized()
		if _request_door_ahead(direction):
			_approach_horizontal_speed(Vector3.ZERO, 0.0, delta)
			return
		var facing_direction: Vector3 = _turn_toward_direction(direction, delta)
		var current_navigation_path: PackedVector3Array = navigation_agent.get_current_navigation_path()
		var current_path_index: int = navigation_agent.get_current_navigation_path_index()
		# Use the remaining path length for final-destination braking. Corner
		# braking is calculated separately from the next path vertex below.
		var remaining_braking_distance: float = maxf(
			_get_remaining_path_distance(next_path_position, current_navigation_path, current_path_index)
				- navigation_agent.target_desired_distance,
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
		_approach_horizontal_speed(facing_direction, target_speed, delta)
	else:
		_approach_horizontal_speed(Vector3.ZERO, 0.0, delta)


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
	for collision_index: int in range(get_slide_collision_count()):
		var collider: Object = get_slide_collision(collision_index).get_collider()
		if collider is StaticBody3D and collider.has_method(&"request_enemy_passage"):
			_begin_door_passage(collider as StaticBody3D)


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
						_doorway_maneuver_stage = DoorwayStage.BACK_OUT
			return _doorway_maneuver_active and _doorway_maneuver_door == door

	var ready_callback := Callable(self, "_on_enemy_passage_ready").bind(door)
	if not door.is_connected(&"enemy_passage_ready", ready_callback):
		door.connect(&"enemy_passage_ready", ready_callback)
	if not door.is_connected(&"enemy_passage_closing", Callable(self, "_on_enemy_passage_closing").bind(door)):
		door.connect(&"enemy_passage_closing", Callable(self, "_on_enemy_passage_closing").bind(door))

	_waiting_door = door
	_door_waiting = true
	var enemy_radius: float = (_door_body_shape.shape as CapsuleShape3D).radius \
		if _door_body_shape != null and _door_body_shape.shape is CapsuleShape3D else 0.0
	var passage_ready: bool = bool(door.call(&"request_enemy_passage", self, enemy_radius))
	if passage_ready:
		_track_open_door(door)
		_clear_door_wait()
		return false
	return true


func _on_enemy_passage_ready(enemy_body: CharacterBody3D, door: StaticBody3D) -> void:
	if enemy_body == self:
		_track_open_door(door)
		_clear_door_wait()


func _on_enemy_passage_closing(enemy_body: CharacterBody3D, door: StaticBody3D) -> void:
	if enemy_body != self:
		return
	if _open_doors_being_traversed.has(door):
		_begin_door_passage(door)


func _clear_door_wait() -> void:
	_door_waiting = false
	_waiting_door = null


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
