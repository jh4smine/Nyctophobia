extends CharacterBody3D

## Horizontal movement speed while following a navigation path.
@export_range(0.0, 10.0, 0.1) var move_speed: float = 2.0
@export_range(0.1, 10.0, 0.1) var horizontal_acceleration: float = 3.0
@export_range(0.1, 20.0, 0.1) var horizontal_deceleration: float = 5.0
@export_range(30.0, 360.0, 5.0) var turn_speed_degrees: float = 180.0
@export_range(0.1, 1.0, 0.05) var step_up_height: float = 0.35

const TARGET_CHANGE_EPSILON: float = 0.1
const SETTLED_SPEED_THRESHOLD: float = 0.05

@onready var navigation_agent: NavigationAgent3D = $NavigationAgent3D

var _door_body_shape: CollisionShape3D
var _has_destination: bool = false
var _destination_reached: bool = false
var _destination_failed: bool = false
var _destination_arrival_pending: bool = false
var _path_update_frames_remaining: int = 0
var _door_waiting: bool = false
var _waiting_door: StaticBody3D
var _open_doors_being_traversed: Array[StaticBody3D] = []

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
	_open_collided_doors()
	_release_cleared_door_passages()
	if stepped_up:
		apply_floor_snap()


## Starts moving toward a world-space position using the NavigationAgent3D path.
func move_to(target_position: Vector3) -> void:
	if _has_destination and navigation_agent.target_position.distance_to(target_position) < TARGET_CHANGE_EPSILON:
		return

	_has_destination = true
	_destination_reached = false
	_destination_failed = false
	_destination_arrival_pending = false
	_path_update_frames_remaining = 2
	navigation_agent.target_position = target_position


## Stops horizontal movement while leaving gravity active.
func stop_moving() -> void:
	_has_destination = false
	_destination_reached = false
	_destination_failed = false
	_destination_arrival_pending = false
	_path_update_frames_remaining = 0


## Returns true only after the NavigationAgent3D reports that the target was reached.
func has_reached_destination() -> bool:
	return _destination_reached


## Returns true when the current destination failed instead of being reached.
func has_failed_destination() -> bool:
	return _destination_failed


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
			_approach_horizontal_speed(correction_direction, minf(move_speed, correction_speed), delta)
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
		var desired_yaw: float = atan2(-direction.x, -direction.z)
		var maximum_turn: float = deg_to_rad(turn_speed_degrees) * delta
		var smoothed_yaw: float = rotate_toward(global_rotation.y, desired_yaw, maximum_turn)
		global_rotation = Vector3(0.0, smoothed_yaw, 0.0)
		# Use the remaining full path length so a nearby intermediate corner does
		# not trigger braking; subtract the arrival radius before computing the
		# physical stopping speed for the final target.
		var remaining_braking_distance: float = maxf(
			_get_remaining_path_distance(next_path_position) - navigation_agent.target_desired_distance,
			0.0
		)
		var stopping_speed: float = sqrt(2.0 * horizontal_deceleration * remaining_braking_distance)
		_approach_horizontal_speed(direction, minf(move_speed, stopping_speed), delta)
	else:
		_approach_horizontal_speed(Vector3.ZERO, 0.0, delta)


func _get_remaining_path_distance(next_path_position: Vector3) -> float:
	var path: PackedVector3Array = navigation_agent.get_current_navigation_path()
	if path.is_empty():
		return navigation_agent.distance_to_target()

	var next_path_index: int = clampi(
		navigation_agent.get_current_navigation_path_index(),
		0,
		path.size() - 1
	)
	var remaining_distance: float = global_position.distance_to(next_path_position)
	for path_index: int in range(next_path_index + 1, path.size()):
		remaining_distance += path[path_index - 1].distance_to(path[path_index])
	return remaining_distance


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
		# Preserve the current path-following direction while changing speed.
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
	if _door_waiting or _door_body_shape == null or _door_body_shape.shape == null:
		return _door_waiting

	var capsule := _door_body_shape.shape as CapsuleShape3D
	if capsule == null:
		return false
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
			return _begin_door_passage(door)
	return false


func _begin_door_passage(door: StaticBody3D) -> bool:
	if _door_waiting and _waiting_door == door:
		return true

	var ready_callback := Callable(self, "_on_enemy_passage_ready").bind(door)
	if not door.is_connected(&"enemy_passage_ready", ready_callback):
		door.connect(&"enemy_passage_ready", ready_callback)
	if not door.is_connected(&"enemy_passage_closing", Callable(self, "_on_enemy_passage_closing").bind(door)):
		door.connect(&"enemy_passage_closing", Callable(self, "_on_enemy_passage_closing").bind(door))

	_waiting_door = door
	_door_waiting = true
	var passage_ready: bool = bool(door.call(&"request_enemy_passage", self))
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
