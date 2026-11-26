extends Area3D

signal target_detected(target: Node3D)
signal target_lost(target: Node3D)
signal sound_heard(approximate_position: Vector3, intensity: float)
## Emitted when awareness crosses the suspicion threshold (player glimpsed).
signal target_suspicious(target: Node3D, approximate_position: Vector3)
## Emitted when line of sight is broken after player was suspicious but before 100% detection.
signal target_suspicion_lost(target: Node3D, last_seen_position: Vector3)

@export_range(0.1, 100.0, 0.1) var sight_range: float = 12.0
@export_range(0.0, 360.0, 1.0) var field_of_view_degrees: float = 90.0
@export_range(0.0, 3.0, 0.05) var eye_height: float = 1.5
@export_range(0.0, 2.0, 0.05) var target_point_height: float = 1.0
@export_range(1.0, 40.0, 0.5) var hearing_range: float = 16.0
@export var target_group: StringName = &"player"
@export_flags_3d_physics var obstruction_collision_mask: int = 1
@export_range(0.05, 0.95, 0.05) var wall_sound_transmission: float = 0.55
@export_range(0.05, 1.0, 0.05) var minimum_visible_sample_ratio: float = 0.25

@export_group("Visual Awareness & Reaction")
## Base speed of awareness buildup per second at medium range (1.0 = ~1 second to fully detect).
@export_range(0.2, 5.0, 0.1) var detection_buildup_speed: float = 1.2
## Speed at which awareness fades per second when player leaves sight.
@export_range(0.1, 5.0, 0.1) var detection_decay_speed: float = 0.7
## Awareness level (0.0 to 1.0) that triggers suspicion if the player breaks line of sight.
@export_range(0.1, 0.9, 0.05) var suspicion_threshold: float = 0.40
## Distance within which detection is nearly instantaneous regardless of peripheral angle.
@export_range(0.5, 4.0, 0.1) var close_detection_instant_range: float = 2.0

@onready var _range_shape: CollisionShape3D = $CollisionShape3D

var _candidate_targets: Array[Node3D] = []
var _candidate_last_visible_positions: Array[Vector3] = []
var _candidate_awareness: Array[float] = []
var _candidate_suspicion_alerted: Array[bool] = []
var _line_of_sight_targets: Array[Node3D] = []
var _visible_targets: Array[Node3D] = []
var _last_visibility_failure_reason: String = ""


func _trace(event: String) -> void:
	pass


func reset_for_scripted_cutscene() -> void:
	for index: int in range(_candidate_awareness.size()):
		_candidate_awareness[index] = 0.0
		_candidate_suspicion_alerted[index] = false
	_line_of_sight_targets.clear()
	_visible_targets.clear()
	_last_visibility_failure_reason = ""


func _ready() -> void:
	add_to_group(&"enemy_listeners")
	var sphere_shape := _range_shape.shape as SphereShape3D
	if sphere_shape == null:
		push_error("Enemy perception requires a SphereShape3D range shape.")
		set_physics_process(false)
		return

	sphere_shape.radius = sight_range
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	# The explicit range and ray checks below also decide when a visible target is lost.
	# Keeping candidates lets those checks handle an Area3D exit cleanly.
	for index: int in range(_candidate_targets.size() - 1, -1, -1):
		var target: Node3D = _candidate_targets[index]
		if not is_instance_valid(target):
			_trace("CANDIDATE_REMOVED reason=target_invalid")
			_candidate_targets.remove_at(index)
			_candidate_last_visible_positions.remove_at(index)
			_candidate_awareness.remove_at(index)
			_candidate_suspicion_alerted.remove_at(index)
			_line_of_sight_targets.erase(target)
			_visible_targets.erase(target)
			continue

		var can_see_target: bool = _is_target_visible(target)
		if can_see_target:
			if not _line_of_sight_targets.has(target):
				_line_of_sight_targets.append(target)
		else:
			_line_of_sight_targets.erase(target)
		var was_visible: bool = _visible_targets.has(target)
		var current_awareness: float = _candidate_awareness[index]
		var was_suspicious_alerted: bool = _candidate_suspicion_alerted[index]

		if can_see_target:
			# Cache positions only while vision confirms the player is visible.
			_candidate_last_visible_positions[index] = get_target_aim_point(target)
			if was_visible:
				# Target is already spotted and being actively chased.
				_candidate_awareness[index] = 1.0
			else:
				var rate: float = _calculate_awareness_rate(target)
				current_awareness = minf(1.0, current_awareness + rate * delta)
				_candidate_awareness[index] = current_awareness

				# Milestone 3.1: Suspicion trigger when movement is noticed.
				if current_awareness >= suspicion_threshold and not was_suspicious_alerted:
					_candidate_suspicion_alerted[index] = true
					target_suspicious.emit(target, _candidate_last_visible_positions[index])

				# Milestone 3.1: Full 100% awareness triggers chase.
				if current_awareness >= 1.0:
					_visible_targets.append(target)
					_trace("TARGET_DETECTED target=%s confirmed_position=%s" % [target.name, _candidate_last_visible_positions[index]])
					target_detected.emit(target)
		else:
			if was_visible:
				_visible_targets.erase(target)
				_candidate_awareness[index] = 0.0
				_candidate_suspicion_alerted[index] = false
				_trace("TARGET_LOST_EMIT target=%s last_confirmed_position=%s reason=%s" % [target.name, _candidate_last_visible_positions[index], _last_visibility_failure_reason])
				target_lost.emit(target)
			elif current_awareness > 0.0:
				# Milestone 3.1: Player broke line of sight while enemy was suspicious.
				if was_suspicious_alerted and current_awareness >= suspicion_threshold:
					target_suspicion_lost.emit(target, _candidate_last_visible_positions[index])
					_candidate_suspicion_alerted[index] = false

				# Awareness decays over time when out of sight.
				current_awareness = maxf(0.0, current_awareness - detection_decay_speed * delta)
				_candidate_awareness[index] = current_awareness
				if current_awareness <= 0.0:
					_candidate_suspicion_alerted[index] = false


func _calculate_awareness_rate(target: Node3D) -> float:
	var target_position: Vector3 = get_target_aim_point(target)
	var eye_position: Vector3 = global_position + Vector3.UP * eye_height
	var offset: Vector3 = target_position - eye_position
	var distance: float = offset.length()
	if distance <= 0.001:
		return 10.0

	# Point-blank distance gives near-instant reaction.
	if distance <= close_detection_instant_range:
		return 4.5

	# Distance scaling: closer builds faster, edge of sight range builds slower.
	var dist_factor: float = clampf(1.0 - ((distance - close_detection_instant_range) / maxf(sight_range - close_detection_instant_range, 0.1)), 0.15, 1.0)

	# Angle scaling: dead-center vision (dot ~ 1.0) gets a 1.3x boost; peripheral vision gets 0.6x.
	var horizontal_offset := Vector3(offset.x, 0.0, offset.z).normalized()
	var forward_direction := Vector3(-global_transform.basis.z.x, 0.0, -global_transform.basis.z.z).normalized()
	var forward_dot: float = clampf(forward_direction.dot(horizontal_offset), 0.0, 1.0)
	var angle_factor: float = lerpf(0.6, 1.3, forward_dot)

	return detection_buildup_speed * dist_factor * angle_factor


func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group(target_group) and not _candidate_targets.has(body):
		_candidate_targets.append(body)
		_candidate_last_visible_positions.append(get_target_aim_point(body))
		_candidate_awareness.append(0.0)
		_candidate_suspicion_alerted.append(false)


## Returns the current awareness level (0.0 to 1.0) of the given target.
func get_target_awareness(target: Node3D) -> float:
	var index: int = _candidate_targets.find(target)
	if index < 0:
		return 0.0
	return _candidate_awareness[index]


## Returns the most recent position vision confirmed for this target.
## The value stays frozen after target_lost is emitted.
func get_last_visible_position(target: Node3D) -> Vector3:
	var index: int = _candidate_targets.find(target)
	if index < 0:
		return Vector3.ZERO
	return _candidate_last_visible_positions[index]


## Returns the point vision aims at: the center of the target's collision shape.
## Player rigs differ (origin at the feet vs. at the head), so aiming at the body
## itself is more reliable than origin + target_point_height, which is only the fallback.
func get_target_aim_point(target: Node3D) -> Vector3:
	for child: Node in target.get_children():
		var shape := child as CollisionShape3D
		if shape != null and not shape.disabled:
			return shape.global_position
	return target.global_position + Vector3.UP * target_point_height


## Returns true only after awareness is full and the target is confirmed for chase.
func is_target_visible(target: Node3D) -> bool:
	return _visible_targets.has(target)


## Geometry-only visibility. Use for targets already known to the chase brain so
## reacquisition does not wait for awareness to build from zero again.
func is_target_in_line_of_sight(target: Node3D) -> bool:
	return _line_of_sight_targets.has(target)


## Receives a single footstep event. The enemy gets only an imprecise source
## point, never a reference to the player's current position.
## Milestone 3.2: Directional uncertainty scales inversely with intensity (loud sounds are localized more accurately).
func hear_noise(source_position: Vector3, intensity: float, source_body: CollisionObject3D = null) -> void:
	if intensity <= 0.0:
		return

	var transmission: float = _get_sound_transmission(source_position, source_body)
	var effective_intensity: float = intensity * transmission
	var distance: float = global_position.distance_to(source_position)
	if distance > hearing_range * effective_intensity:
		return

	# Milestone 3.2: High-intensity noises give sharper acoustic localization;
	# muffled/quiet noises have wider positional fuzziness.
	var intensity_clarity: float = clampf(1.0 / maxf(effective_intensity, 0.5), 0.6, 2.0)
	var uncertainty: float = clampf((distance * 0.10) * intensity_clarity, 0.3, 2.5)
	var angle: float = randf_range(0.0, TAU)
	var offset_distance: float = randf_range(0.0, uncertainty)
	var approximate_position: Vector3 = source_position + Vector3(cos(angle) * offset_distance, 0.0, sin(angle) * offset_distance)
	_trace("SOUND_EMIT source=%s approximate_source=%s distance=%.3f intensity=%.3f transmission=%.3f effective=%.3f uncertainty=%.3f" % [source_position, approximate_position, distance, intensity, transmission, effective_intensity, offset_distance])
	sound_heard.emit(approximate_position, effective_intensity)


func _get_sound_transmission(source_position: Vector3, source_body: CollisionObject3D) -> float:
	var ray_origin: Vector3 = global_position + Vector3.UP * eye_height
	var ray_target: Vector3 = source_position + Vector3.UP * 0.7
	var excluded_rids: Array[RID] = []
	var enemy_body := get_parent() as CollisionObject3D
	if enemy_body != null:
		excluded_rids.append(enemy_body.get_rid())
	if source_body != null:
		excluded_rids.append(source_body.get_rid())

	var transmission: float = 1.0
	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	for _blocker_index: int in range(4):
		var query := PhysicsRayQueryParameters3D.create(
			ray_origin,
			ray_target,
			obstruction_collision_mask,
			excluded_rids
		)
		var hit: Dictionary = space_state.intersect_ray(query)
		if hit.is_empty():
			break

		var blocker: Object = hit.get("collider")
		if blocker != null and blocker.has_method(&"get_sound_transmission"):
			transmission *= float(blocker.call(&"get_sound_transmission"))
		else:
			transmission *= wall_sound_transmission

		if blocker is CollisionObject3D:
			excluded_rids.append((blocker as CollisionObject3D).get_rid())
		else:
			break
		if transmission < 0.05:
			break
	return transmission


func _is_target_visible(target: Node3D) -> bool:
	_last_visibility_failure_reason = ""
	var eye_position: Vector3 = global_position + Vector3.UP * eye_height
	var target_position: Vector3 = get_target_aim_point(target)
	var offset: Vector3 = target_position - eye_position
	var distance_squared: float = offset.length_squared()
	if distance_squared <= 0.0001 or distance_squared > sight_range * sight_range:
		_last_visibility_failure_reason = "outside sight range"
		return false

	var horizontal_offset := Vector3(offset.x, 0.0, offset.z)
	var forward_direction := Vector3(-global_transform.basis.z.x, 0.0, -global_transform.basis.z.z).normalized()
	var minimum_dot: float = cos(deg_to_rad(field_of_view_degrees * 0.5))
	var horizontal_distance_squared: float = horizontal_offset.length_squared()
	var close_range_distance: float = 1.5
	if horizontal_distance_squared > close_range_distance * close_range_distance and forward_direction.dot(horizontal_offset.normalized()) < minimum_dot:
		_last_visibility_failure_reason = "outside the field of view"
		return false

	return _has_clear_line_of_sight(target, eye_position, target_position)


func _has_clear_line_of_sight(target: Node3D, from_position: Vector3, to_position: Vector3) -> bool:
	var collision_shape := _get_target_collision_shape(target)
	if collision_shape == null or not collision_shape.shape is ConvexPolygonShape3D:
		return _has_clear_line_of_sight_single(target, from_position, to_position)

	var sample_points: Array[Vector3] = _generate_body_sample_points(collision_shape, global_position)
	if sample_points.is_empty():
		return _has_clear_line_of_sight_single(target, from_position, to_position)

	var lower_from_position: Vector3 = global_position + Vector3.UP * 0.65
	var excluded_rids: Array[RID] = []
	var enemy_body := get_parent() as CollisionObject3D
	if enemy_body != null:
		excluded_rids.append(enemy_body.get_rid())
	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var visible_sample_count: int = 0
	for sample_index: int in range(sample_points.size()):
		var sample_point: Vector3 = sample_points[sample_index]
		var lower_query := PhysicsRayQueryParameters3D.create(
			lower_from_position,
			sample_point,
			obstruction_collision_mask,
			excluded_rids
		)
		var upper_query := PhysicsRayQueryParameters3D.create(
			from_position,
			sample_point,
			obstruction_collision_mask,
			excluded_rids
		)
		var lower_result: Dictionary = space_state.intersect_ray(lower_query)
		var upper_result: Dictionary = space_state.intersect_ray(upper_query)
		var sample_visible: bool = (
			lower_result.get("collider") == target
			or upper_result.get("collider") == target
		)
		if sample_visible:
			visible_sample_count += 1

	var visible_ratio: float = float(visible_sample_count) / float(sample_points.size())
	var final_visible: bool = visible_ratio >= minimum_visible_sample_ratio
	if not final_visible:
		_last_visibility_failure_reason = "visible body sample ratio below threshold"
	return final_visible


func _get_target_collision_shape(target: Node3D) -> CollisionShape3D:
	for child: Node in target.get_children():
		var shape := child as CollisionShape3D
		if shape != null and not shape.disabled and shape.shape != null:
			return shape
	return null


func _generate_body_sample_points(shape_node: CollisionShape3D, view_origin: Vector3) -> Array[Vector3]:
	var sample_points: Array[Vector3] = []
	var convex_shape := shape_node.shape as ConvexPolygonShape3D
	if convex_shape == null or convex_shape.points.is_empty():
		return sample_points

	var shape_points: PackedVector3Array = convex_shape.points
	var min_y: float = shape_points[0].y
	var max_y: float = shape_points[0].y
	for point: Vector3 in shape_points:
		min_y = minf(min_y, point.y)
		max_y = maxf(max_y, point.y)
	if max_y - min_y <= 0.001:
		return sample_points

	var horizontal_view: Vector3 = shape_node.global_position - view_origin
	horizontal_view.y = 0.0
	if horizontal_view.length_squared() <= 0.0001:
		horizontal_view = Vector3.FORWARD
	else:
		horizontal_view = horizontal_view.normalized()
	var world_lateral: Vector3 = Vector3.UP.cross(horizontal_view).normalized()
	var local_lateral: Vector3 = shape_node.global_transform.basis.inverse() * world_lateral
	if local_lateral.length_squared() <= 0.0001:
		return sample_points
	local_lateral = local_lateral.normalized()

	# Five body-height bands, each sampled at three positions across the viewed silhouette.
	var height_fractions: Array[float] = [0.12, 0.31, 0.5, 0.69, 0.88]
	var lateral_fractions: Array[float] = [0.18, 0.5, 0.82]
	var band_half_width: float = (max_y - min_y) * 0.1
	for height_fraction: float in height_fractions:
		var sample_y: float = lerpf(min_y, max_y, height_fraction)
		var band_points: Array[Vector3] = []
		for point: Vector3 in shape_points:
			if absf(point.y - sample_y) <= band_half_width:
				band_points.append(point)
		if band_points.size() < 3:
			band_points.clear()
			var nearest_points: Array[Vector3] = []
			for point: Vector3 in shape_points:
				nearest_points.append(point)
			nearest_points.sort_custom(func(a: Vector3, b: Vector3) -> bool:
				return absf(a.y - sample_y) < absf(b.y - sample_y)
			)
			for point_index: int in range(mini(6, nearest_points.size())):
				band_points.append(nearest_points[point_index])
		if band_points.is_empty():
			continue

		var center_x: float = 0.0
		var center_z: float = 0.0
		var lateral_min: float = INF
		var lateral_max: float = -INF
		for point: Vector3 in band_points:
			center_x += point.x
			center_z += point.z
			var lateral_value: float = point.dot(local_lateral)
			lateral_min = minf(lateral_min, lateral_value)
			lateral_max = maxf(lateral_max, lateral_value)
		center_x /= float(band_points.size())
		center_z /= float(band_points.size())
		var center_lateral: float = Vector3(center_x, sample_y, center_z).dot(local_lateral)
		for lateral_fraction: float in lateral_fractions:
			var lateral_value: float = lerpf(lateral_min, lateral_max, lateral_fraction)
			var local_point := Vector3(center_x, sample_y, center_z) + local_lateral * (lateral_value - center_lateral)
			var world_point: Vector3 = shape_node.global_transform * local_point
			var is_duplicate: bool = false
			for existing_point: Vector3 in sample_points:
				if existing_point.distance_squared_to(world_point) < 0.0001:
					is_duplicate = true
					break
			if not is_duplicate:
				sample_points.append(world_point)
	return sample_points


func _has_clear_line_of_sight_single(target: Node3D, from_position: Vector3, to_position: Vector3) -> bool:
	var excluded_rids: Array[RID] = []
	var enemy_body := get_parent() as CollisionObject3D
	if enemy_body != null:
		excluded_rids.append(enemy_body.get_rid())

	# Check a lower sight line too. The closed door collision panel is shorter than
	# the enemy's eye ray, so the upper ray alone can pass above it.
	var lower_from_position: Vector3 = global_position + Vector3.UP * 0.65
	var lower_to_position: Vector3 = to_position - Vector3.UP * 0.2
	var lower_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		lower_from_position,
		lower_to_position,
		obstruction_collision_mask,
		excluded_rids
	)
	var lower_result: Dictionary = get_world_3d().direct_space_state.intersect_ray(lower_query)
	if not lower_result.is_empty() and lower_result.get("collider") != target:
		var lower_blocker: Object = lower_result.get("collider")
		_last_visibility_failure_reason = "lower line of sight blocked by %s" % (lower_blocker.name if lower_blocker != null else "an unknown object")
		return false

	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		from_position,
		to_position,
		obstruction_collision_mask,
		excluded_rids
	)
	var result: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return true

	if result.get("collider") == target:
		return true

	var blocking_node: Object = result.get("collider")
	_last_visibility_failure_reason = "line of sight blocked by %s" % (blocking_node.name if blocking_node != null else "an unknown object")
	return false
