extends Node

## Chooses patrol/chase/investigate/search behavior. EnemyMovement owns motion,
## NavigationAgent3D owns pathfinding, and Perception owns vision.
enum BehaviorState { PATROL, CHASE, INVESTIGATE, SEARCH }
enum SearchPhase { TURN_LEFT, PAUSE_LEFT, TURN_RIGHT, PAUSE_RIGHT }
enum PatrolSelectionMode { CONTEXTUAL, SEQUENTIAL }

@export var patrol_enabled: bool = true
@export var chase_enabled: bool = true
@export var patrol_selection_mode: PatrolSelectionMode = PatrolSelectionMode.CONTEXTUAL
@export_range(0.0, 100.0, 1.0) var core_territory_weight: float = 80.0
@export_range(0.0, 100.0, 1.0) var room4_territory_weight: float = 15.0
@export_range(0.0, 100.0, 1.0) var hallway_territory_weight: float = 5.0
@export_range(0.1, 2.0, 0.1) var chase_repath_distance: float = 0.6
@export_range(0.0, 1.0, 0.05) var chase_sight_loss_grace: float = 0.35
@export_range(0.0, 10.0, 0.1) var patrol_wait_time: float = 1.5
@export_range(0.0, 1.0, 0.05) var observation_probability: float = 0.4
@export_range(0.5, 10.0, 0.1) var observation_duration_min: float = 3.0
@export_range(0.5, 10.0, 0.1) var observation_duration_max: float = 5.0
@export_range(0.5, 10.0, 0.1) var search_duration: float = 3.0
@export_range(10.0, 180.0, 1.0) var search_scan_angle_degrees: float = 50.0
@export_range(20.0, 360.0, 1.0) var search_turn_speed_degrees: float = 90.0
@export_range(0.1, 3.0, 0.05) var search_pause_duration: float = 0.4
@export_range(0.0, 3.0, 0.1) var hearing_retarget_cooldown: float = 0.8
@export_range(0.2, 5.0, 0.1) var hearing_retarget_distance: float = 1.2

@export_group("Patrol Selection Diagnostics")
@export var patrol_selection_diagnostics_enabled: bool = false

const PATROL_POINTS_PATH: NodePath = ^"../../PatrolPoints"
const EXTENDED_PATROL_POINTS_PATH: NodePath = ^"../../ExtendedPatrolPoints"
const PATROL_ROOM4_GROUP: StringName = &"patrol_room4"
const PATROL_HALLWAY_GROUP: StringName = &"patrol_hallway"
const PATROL_OBSERVATION_GROUP: StringName = &"patrol_observation"
const MAX_PATROL_SNAP_DISTANCE: float = 1.5
const PATROL_PATH_ENDPOINT_TOLERANCE: float = 1.0
const PATROL_DISTANCE_INFLUENCE: float = 0.025
const RECENT_VISIT_PENALTY: float = 0.1
const RECENT_VISIT_HISTORY_SIZE: int = 3
const INVESTIGATION_RECOVERY_OFFSET: float = 1.0
const INVESTIGATION_RECOVERY_MAX_TARGET_DISTANCE: float = 1.5

@onready var _enemy: CharacterBody3D = get_parent() as CharacterBody3D
@onready var _perception: Node = _enemy.get_node_or_null("Perception")

var _patrol_points: Array[Node3D] = []
var _room4_patrol_points: Array[Node3D] = []
var _hallway_patrol_points: Array[Node3D] = []
var _recent_patrol_points: Array[Node3D] = []
var _failed_patrol_points: Array[Node3D] = []
var _patrol_index: int = 0
var _active_patrol_point: Node3D
var _current_target: Node3D
var _state: BehaviorState = BehaviorState.PATROL
var _last_known_position: Vector3 = Vector3.ZERO
var _has_last_known_position: bool = false
var _last_chase_destination: Vector3 = Vector3.ZERO
var _has_chase_destination: bool = false
var _patrol_destination_active: bool = false
var _investigation_active: bool = false
var _investigation_recovery_attempted: bool = false
var _patrol_wait_timer: float = 0.0
var _search_elapsed: float = 0.0
var _search_scan_state: Dictionary = {}
var _observation_active: bool = false
var _observation_time_remaining: float = 0.0
var _observation_scan_state: Dictionary = {}
var _navigation_ready: bool = false
var _hearing_cooldown_remaining: float = 0.0
var _sight_loss_grace_remaining: float = 0.0


func _ready() -> void:
	if _enemy == null:
		push_error("Enemy chase brain must be a child of a CharacterBody3D.")
		set_physics_process(false)
		return

	if _perception == null:
		push_error("Enemy chase brain needs a sibling Perception node on the enemy.")
		set_physics_process(false)
		return

	_set_behavior_state(_state)
	_perception.connect(&"target_detected", Callable(self, "_on_target_detected"))
	_perception.connect(&"target_lost", Callable(self, "_on_target_lost"))
	_perception.connect(&"sound_heard", Callable(self, "_on_sound_heard"))
	_collect_patrol_points()
	_wait_until_navigation_is_ready()


func _physics_process(delta: float) -> void:
	if not _navigation_ready:
		return
	_hearing_cooldown_remaining = maxf(0.0, _hearing_cooldown_remaining - delta)

	match _state:
		BehaviorState.PATROL:
			_tick_patrol(delta)
		BehaviorState.CHASE:
			_tick_chase(delta)
		BehaviorState.INVESTIGATE:
			_tick_investigate()
		BehaviorState.SEARCH:
			_tick_search(delta)


func get_state_name() -> String:
	return BehaviorState.keys()[_state]


func _set_behavior_state(next_state: BehaviorState) -> void:
	_state = next_state
	_enemy.call(&"set_chase_mode", next_state == BehaviorState.CHASE)


func _log_patrol_selection_diagnostic(event_name: String, detail: String) -> void:
	if patrol_selection_diagnostics_enabled:
		print("[PatrolSelectionDiag] %s | %s" % [event_name, detail])


func _tick_patrol(delta: float) -> void:
	if not patrol_enabled or _patrol_points.is_empty():
		return
	if _observation_active:
		_tick_observation(delta)
		return

	if _patrol_wait_timer > 0.0:
		_patrol_wait_timer = maxf(0.0, _patrol_wait_timer - delta)
		if _patrol_wait_timer == 0.0:
			_set_patrol_destination()
		return

	if not _patrol_destination_active:
		_set_patrol_destination()
	elif bool(_enemy.call(&"has_reached_destination")):
		if patrol_selection_mode == PatrolSelectionMode.SEQUENTIAL:
			_patrol_index = (_patrol_index + 1) % _patrol_points.size()
		else:
			_remember_visited_patrol_point(_active_patrol_point)
		var reached_observation_point: bool = (
			is_instance_valid(_active_patrol_point)
			and _active_patrol_point.is_in_group(PATROL_OBSERVATION_GROUP)
		)
		_failed_patrol_points.clear()
		_active_patrol_point = null
		_patrol_destination_active = false
		if reached_observation_point and randf() < observation_probability:
			_begin_observation()
		else:
			_patrol_wait_timer = patrol_wait_time
			print("Enemy reached patrol point; pausing before the next point.")
	elif bool(_enemy.call(&"has_failed_destination")):
		var failed_point_name: String = "unknown"
		if is_instance_valid(_active_patrol_point):
			failed_point_name = _active_patrol_point.name
			if patrol_selection_mode == PatrolSelectionMode.CONTEXTUAL:
				_remember_failed_patrol_point(_active_patrol_point)
		push_warning("Enemy could not reach patrol point %s; selecting another destination." % failed_point_name)
		if patrol_selection_mode == PatrolSelectionMode.SEQUENTIAL:
			_patrol_index = (_patrol_index + 1) % _patrol_points.size()
		_active_patrol_point = null
		_patrol_destination_active = false


func _tick_chase(delta: float) -> void:
	if not is_instance_valid(_current_target):
		_current_target = null
		_begin_investigation()
		return

	# Door frames can interrupt vision briefly as the enemy crosses a threshold.
	# Continue toward the last confirmed position during this grace period so a
	# one-frame visibility change does not reverse the navigation target.
	if not bool(_perception.call(&"is_target_visible", _current_target)):
		_sight_loss_grace_remaining = maxf(0.0, _sight_loss_grace_remaining - delta)
		if _sight_loss_grace_remaining == 0.0:
			_current_target = null
			print("Enemy lost sight of Player.")
			_begin_investigation()
		return

	_sight_loss_grace_remaining = chase_sight_loss_grace
	var target_position: Vector3 = _to_navigation_point(_perception.call(&"get_target_aim_point", _current_target))
	_last_known_position = target_position
	_has_last_known_position = true
	if not _has_chase_destination or _horizontal_distance(target_position, _last_chase_destination) >= chase_repath_distance:
		_enemy.call(&"move_to", target_position)
		_last_chase_destination = target_position
		_has_chase_destination = true


func _tick_investigate() -> void:
	if not _investigation_active:
		return
	if bool(_enemy.call(&"has_reached_destination")):
		_begin_search()
	elif bool(_enemy.call(&"has_failed_destination")):
		if _try_investigation_recovery():
			return
		_end_investigation()


func _tick_search(delta: float) -> void:
	_search_elapsed += delta
	if _search_elapsed >= search_duration:
		_enemy.call(&"stop_moving")
		_investigation_active = false
		_has_last_known_position = false
		_set_behavior_state(BehaviorState.PATROL)
		print("Enemy search failed; returning to patrol.")
		return

	_advance_turn_scan(delta, _search_scan_state)


func _tick_observation(delta: float) -> void:
	var scan_delta: float = minf(delta, _observation_time_remaining)
	_advance_turn_scan(scan_delta, _observation_scan_state)
	_observation_time_remaining = maxf(0.0, _observation_time_remaining - delta)
	if _observation_time_remaining == 0.0:
		_cancel_observation()


func _begin_observation() -> void:
	_enemy.call(&"stop_moving")
	_observation_active = true
	_observation_time_remaining = randf_range(
		minf(observation_duration_min, observation_duration_max),
		maxf(observation_duration_min, observation_duration_max)
	)
	_observation_scan_state = _new_turn_scan_state()
	_patrol_wait_timer = 0.0
	print("Enemy is observing for %.1f seconds." % _observation_time_remaining)


func _cancel_observation() -> void:
	_observation_active = false
	_observation_time_remaining = 0.0
	_observation_scan_state.clear()


func _new_turn_scan_state() -> Dictionary:
	return {
		"phase": SearchPhase.TURN_LEFT,
		"pause_elapsed": 0.0,
		"progress": 0.0,
	}


func _advance_turn_scan(delta: float, scan_state: Dictionary) -> void:
	var scan_angle: float = deg_to_rad(search_scan_angle_degrees)
	var max_turn_step: float = deg_to_rad(search_turn_speed_degrees) * delta
	var phase: int = int(scan_state["phase"])
	var pause_elapsed: float = float(scan_state["pause_elapsed"])
	var scan_progress: float = float(scan_state["progress"])
	match phase:
		SearchPhase.TURN_LEFT:
			var left_step: float = minf(max_turn_step, scan_angle - scan_progress)
			_enemy.rotate_y(left_step)
			scan_progress += left_step
			if scan_progress >= scan_angle:
				phase = SearchPhase.PAUSE_LEFT
				pause_elapsed = 0.0
		SearchPhase.PAUSE_LEFT:
			pause_elapsed += delta
			if pause_elapsed >= search_pause_duration:
				phase = SearchPhase.TURN_RIGHT
		SearchPhase.TURN_RIGHT:
			var right_step: float = minf(max_turn_step, scan_progress + scan_angle)
			_enemy.rotate_y(-right_step)
			scan_progress -= right_step
			if scan_progress <= -scan_angle:
				phase = SearchPhase.PAUSE_RIGHT
				pause_elapsed = 0.0
		SearchPhase.PAUSE_RIGHT:
			pause_elapsed += delta
			if pause_elapsed >= search_pause_duration:
				phase = SearchPhase.TURN_LEFT
	scan_state["phase"] = phase
	scan_state["pause_elapsed"] = pause_elapsed
	scan_state["progress"] = scan_progress


func _collect_patrol_points() -> void:
	var core_container: Node = get_node_or_null(PATROL_POINTS_PATH)
	if core_container != null:
		for child: Node in core_container.get_children():
			if child is Marker3D:
				_patrol_points.append(child as Node3D)

	var extended_container: Node = get_node_or_null(EXTENDED_PATROL_POINTS_PATH)
	if extended_container == null:
		return

	for child: Node in extended_container.get_children():
		if not (child is Node3D):
			continue
		var point: Node3D = child as Node3D
		if point.is_in_group(PATROL_ROOM4_GROUP):
			_room4_patrol_points.append(point)
		elif point.is_in_group(PATROL_HALLWAY_GROUP):
			_hallway_patrol_points.append(point)
		else:
			push_warning("Ignoring extended patrol point %s: assign a territory group." % point.name)


func _wait_until_navigation_is_ready() -> void:
	await get_tree().physics_frame
	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent == null:
		push_error("Enemy chase brain needs a NavigationAgent3D child.")
		return

	var navigation_map: RID = navigation_agent.get_navigation_map()
	for _frame: int in range(120):
		if not is_inside_tree() or not navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(navigation_map) > 0:
			break
		await get_tree().physics_frame

	if not is_inside_tree() or not navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(navigation_map) == 0:
		push_error("Enemy chase brain could not find a ready navigation map.")
		return

	_navigation_ready = true
	if patrol_enabled and _patrol_points.is_empty():
		push_warning("Patrol is enabled, but no Marker3D points were found under PatrolPoints.")


## Snaps a world position onto the navigation mesh so chase/investigate targets
## are reachable even when the target's origin is not at floor level.
func _to_navigation_point(world_position: Vector3) -> Vector3:
	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent == null:
		return world_position
	var navigation_map: RID = navigation_agent.get_navigation_map()
	if not navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(navigation_map) == 0:
		return world_position
	var projection: Dictionary = _get_closest_navigation_point(
		navigation_map,
		world_position,
		navigation_agent.navigation_layers
	)
	if projection.is_empty():
		return world_position
	return projection["position"]


func _get_closest_navigation_point(
	navigation_map: RID,
	world_position: Vector3,
	navigation_layers: int
) -> Dictionary:
	var found_projection: bool = false
	var closest_point: Vector3 = Vector3.ZERO
	var closest_distance: float = INF
	for region: RID in NavigationServer3D.map_get_regions(navigation_map):
		if not region.is_valid():
			continue
		if NavigationServer3D.region_get_map(region) != navigation_map:
			continue
		if not NavigationServer3D.region_get_enabled(region):
			continue
		if (NavigationServer3D.region_get_navigation_layers(region) & navigation_layers) == 0:
			continue

		var region_point: Vector3 = NavigationServer3D.region_get_closest_point(region, world_position)
		var region_distance: float = world_position.distance_to(region_point)
		if not found_projection or region_distance < closest_distance:
			found_projection = true
			closest_point = region_point
			closest_distance = region_distance

	if not found_projection:
		return {}
	return {"position": closest_point, "distance": closest_distance}


func _horizontal_distance(first: Vector3, second: Vector3) -> float:
	return Vector2(first.x, first.z).distance_to(Vector2(second.x, second.z))


func _set_patrol_destination() -> void:
	if not patrol_enabled or _state != BehaviorState.PATROL:
		return

	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent == null:
		return
	var navigation_map: RID = navigation_agent.get_navigation_map()
	if not navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(navigation_map) == 0:
		return

	if patrol_selection_mode == PatrolSelectionMode.SEQUENTIAL:
		_set_sequential_patrol_destination(navigation_agent, navigation_map)
	else:
		_set_contextual_patrol_destination(navigation_agent, navigation_map)


func _set_sequential_patrol_destination(navigation_agent: NavigationAgent3D, navigation_map: RID) -> void:
	if _patrol_points.is_empty():
		_handle_no_reachable_patrol_points()
		return

	# This preserves the original Room 3 order for direct comparison.
	for _attempt: int in range(_patrol_points.size()):
		var point: Node3D = _patrol_points[_patrol_index]
		_patrol_index = (_patrol_index + 1) % _patrol_points.size()
		var candidate: Dictionary = _get_reachable_patrol_candidate(
			point,
			core_territory_weight / float(_patrol_points.size()),
			navigation_agent,
			navigation_map
		)
		if candidate.is_empty():
			continue

		_patrol_index = (_patrol_index + _patrol_points.size() - 1) % _patrol_points.size()
		_activate_patrol_destination(candidate)
		return

	_handle_no_reachable_patrol_points()


func _set_contextual_patrol_destination(navigation_agent: NavigationAgent3D, navigation_map: RID) -> void:
	var reachable_candidates: Array[Dictionary] = []
	var core_weight: float = core_territory_weight / maxf(float(_patrol_points.size()), 1.0)
	for point: Node3D in _patrol_points:
		var candidate: Dictionary = _get_reachable_patrol_candidate(point, core_weight, navigation_agent, navigation_map)
		if not candidate.is_empty():
			reachable_candidates.append(candidate)

	for point: Node3D in _room4_patrol_points:
		var candidate: Dictionary = _get_reachable_patrol_candidate(point, room4_territory_weight, navigation_agent, navigation_map)
		if not candidate.is_empty():
			reachable_candidates.append(candidate)

	for point: Node3D in _hallway_patrol_points:
		var candidate: Dictionary = _get_reachable_patrol_candidate(point, hallway_territory_weight, navigation_agent, navigation_map)
		if not candidate.is_empty():
			reachable_candidates.append(candidate)

	if reachable_candidates.is_empty():
		_handle_no_reachable_patrol_points()
		return

	_clean_failed_patrol_history()
	var eligible_candidates: Array[Dictionary] = []
	for candidate: Dictionary in reachable_candidates:
		if not _failed_patrol_points.has(candidate["point"]):
			eligible_candidates.append(candidate)

	if eligible_candidates.is_empty():
		_wait_after_all_reachable_patrol_points_failed()
		return

	var non_arrival_candidates: Array[Dictionary] = []
	var preferred_candidates: Array[Dictionary] = []
	var non_last_visit_candidates: Array[Dictionary] = []
	var non_last_nonrecent_candidates: Array[Dictionary] = []
	var last_visited_point: Node3D = null
	if not _recent_patrol_points.is_empty() and is_instance_valid(_recent_patrol_points.front()):
		last_visited_point = _recent_patrol_points.front()

	var arrival_distance: float = navigation_agent.target_desired_distance
	for candidate: Dictionary in eligible_candidates:
		var point: Node3D = candidate["point"] as Node3D
		var destination: Vector3 = candidate["destination"]
		var distance_to_destination: float = _enemy.global_position.distance_to(destination)
		var inside_arrival_envelope: bool = distance_to_destination <= arrival_distance
		var recently_visited: bool = _recent_patrol_points.has(point)

		if inside_arrival_envelope:
			_log_patrol_selection_diagnostic(
				"patrol_candidate_rejected",
				"%s reason=inside_arrival_envelope distance=%.3f threshold=%.3f" % [
					point.name, distance_to_destination, arrival_distance,
				]
			)
		else:
			non_arrival_candidates.append(candidate)
			if not recently_visited:
				preferred_candidates.append(candidate)

		if recently_visited:
			_log_patrol_selection_diagnostic(
				"patrol_candidate_recently_visited",
				"%s history_size=%d is_last_visit=%s" % [
					point.name, _recent_patrol_points.size(), point == last_visited_point,
				]
			)

		if point != last_visited_point:
			non_last_visit_candidates.append(candidate)
			if not recently_visited:
				non_last_nonrecent_candidates.append(candidate)

	var selection_candidates: Array[Dictionary] = preferred_candidates
	if selection_candidates.is_empty():
		# Keep the arrival protection and last-visit exclusion first. If all such
		# candidates are recent, progressively allow an older visit, then allow
		# points inside the arrival envelope while continuing to avoid the last visit.
		var non_arrival_nonlast_candidates: Array[Dictionary] = []
		for candidate: Dictionary in non_arrival_candidates:
			if candidate["point"] != last_visited_point:
				non_arrival_nonlast_candidates.append(candidate)
		if not non_arrival_nonlast_candidates.is_empty():
			selection_candidates = non_arrival_nonlast_candidates
			_log_patrol_selection_diagnostic(
				"patrol_selection_fallback",
				"relaxed=older_recent_history kept_arrival_filter=true kept_last_visit_exclusion=true candidates=%d" % selection_candidates.size()
			)
		elif not non_last_nonrecent_candidates.is_empty():
			selection_candidates = non_last_nonrecent_candidates
			_log_patrol_selection_diagnostic(
				"patrol_selection_fallback",
				"relaxed=arrival_envelope kept_recent_visit_preference=true kept_last_visit_exclusion=true candidates=%d" % selection_candidates.size()
			)
		elif not non_last_visit_candidates.is_empty():
			selection_candidates = non_last_visit_candidates
			_log_patrol_selection_diagnostic(
				"patrol_selection_fallback",
				"relaxed=arrival_envelope_and_older_recent_history kept_last_visit_exclusion=true candidates=%d" % selection_candidates.size()
			)

	if selection_candidates.is_empty():
		# A single reachable point can be both the last visit and already within
		# arrival range. Reuse it rather than leaving patrol without a destination.
		selection_candidates = eligible_candidates
		_log_patrol_selection_diagnostic(
			"patrol_selection_fallback",
			"relaxed=arrival_and_last_visit_restrictions reason=no_other_reachable_candidate candidates=%d" % selection_candidates.size()
		)

	var selected_candidate: Dictionary = _select_weighted_patrol_candidate(selection_candidates)
	if selected_candidate.is_empty():
		_handle_no_reachable_patrol_points()
		return
	_activate_patrol_destination(selected_candidate)


func _select_weighted_patrol_candidate(candidates: Array[Dictionary]) -> Dictionary:
	if candidates.is_empty():
		return {}

	var total_weight: float = 0.0
	for candidate: Dictionary in candidates:
		var weight: float = float(candidate["weight"])
		if _recent_patrol_points.has(candidate["point"]):
			weight *= RECENT_VISIT_PENALTY
		total_weight += weight

	if total_weight <= 0.0:
		return candidates.back()

	var choice: float = randf() * total_weight
	var selected_candidate: Dictionary = candidates.back()
	for candidate: Dictionary in candidates:
		var weight: float = float(candidate["weight"])
		if _recent_patrol_points.has(candidate["point"]):
			weight *= RECENT_VISIT_PENALTY
		choice -= weight
		if choice < 0.0:
			selected_candidate = candidate
			break
	return selected_candidate


func _get_reachable_patrol_candidate(
	point: Node3D,
	base_weight: float,
	navigation_agent: NavigationAgent3D,
	navigation_map: RID
) -> Dictionary:
	var projection: Dictionary = _get_closest_navigation_point(
		navigation_map,
		point.global_position,
		navigation_agent.navigation_layers
	)
	if projection.is_empty():
		push_warning("Skipping patrol point %s: no enabled navigation region matches the enemy's navigation layers." % point.name)
		return {}

	var destination: Vector3 = projection["position"]
	var snap_distance: float = float(projection["distance"])
	if snap_distance > MAX_PATROL_SNAP_DISTANCE:
		push_warning("Skipping patrol point %s: its navigation projection is %.1f m away." % [point.name, snap_distance])
		return {}

	var path: PackedVector3Array = NavigationServer3D.map_get_path(
		navigation_map,
		_enemy.global_position,
		destination,
		true,
		navigation_agent.navigation_layers
	)
	if path.is_empty():
		push_warning("Skipping patrol point %s: there is no navigation route." % point.name)
		return {}
	if path[0].distance_to(_enemy.global_position) > PATROL_PATH_ENDPOINT_TOLERANCE:
		push_warning("Skipping patrol point %s: its path does not start near the enemy." % point.name)
		return {}
	if path[path.size() - 1].distance_to(destination) > PATROL_PATH_ENDPOINT_TOLERANCE:
		push_warning("Skipping patrol point %s: its path does not end near the destination." % point.name)
		return {}

	var path_distance: float = 0.0
	for path_index: int in range(1, path.size()):
		path_distance += path[path_index - 1].distance_to(path[path_index])
	if path.size() == 1:
		path_distance = _enemy.global_position.distance_to(destination)

	var distance_factor: float = 1.0 / (1.0 + path_distance * PATROL_DISTANCE_INFLUENCE)
	return {
		"point": point,
		"destination": destination,
		"weight": base_weight * distance_factor,
	}


func _activate_patrol_destination(candidate: Dictionary) -> void:
	_active_patrol_point = candidate["point"] as Node3D
	var destination: Vector3 = candidate["destination"]
	_enemy.call(&"move_to", destination)
	_patrol_destination_active = true
	print("Enemy patrolling to %s at %s." % [_active_patrol_point.name, destination])


func _handle_no_reachable_patrol_points() -> void:
	_active_patrol_point = null
	_enemy.call(&"stop_moving")
	_patrol_destination_active = false
	_patrol_wait_timer = maxf(patrol_wait_time, 1.0)
	push_warning("Enemy found no reachable patrol points. Check the patrol markers and NavigationRegion3D links.")


func _wait_after_all_reachable_patrol_points_failed() -> void:
	_failed_patrol_points.clear()
	_active_patrol_point = null
	_enemy.call(&"stop_moving")
	_patrol_destination_active = false
	_patrol_wait_timer = maxf(patrol_wait_time, 1.0)
	push_warning("All reachable patrol points recently failed; cleared failure history and will retry after a short wait.")


func _remember_visited_patrol_point(point: Node3D) -> void:
	if not is_instance_valid(point):
		return
	_recent_patrol_points.erase(point)
	_recent_patrol_points.push_front(point)
	while _recent_patrol_points.size() > RECENT_VISIT_HISTORY_SIZE:
		_recent_patrol_points.pop_back()


func _remember_failed_patrol_point(point: Node3D) -> void:
	if not is_instance_valid(point):
		return
	_clean_failed_patrol_history()
	_failed_patrol_points.erase(point)
	_failed_patrol_points.push_front(point)
	var available_point_count: int = _patrol_points.size() + _room4_patrol_points.size() + _hallway_patrol_points.size()
	while _failed_patrol_points.size() > available_point_count:
		_failed_patrol_points.pop_back()


func _clean_failed_patrol_history() -> void:
	for index: int in range(_failed_patrol_points.size() - 1, -1, -1):
		var point: Node3D = _failed_patrol_points[index]
		if not is_instance_valid(point) or not _is_patrol_point_available(point):
			_failed_patrol_points.remove_at(index)
	var available_point_count: int = _patrol_points.size() + _room4_patrol_points.size() + _hallway_patrol_points.size()
	while _failed_patrol_points.size() > available_point_count:
		_failed_patrol_points.pop_back()


func _is_patrol_point_available(point: Node3D) -> bool:
	return _patrol_points.has(point) or _room4_patrol_points.has(point) or _hallway_patrol_points.has(point)


func _begin_investigation() -> void:
	_cancel_observation()
	_has_chase_destination = false
	_patrol_destination_active = false
	_active_patrol_point = null
	if not _has_last_known_position:
		_set_behavior_state(BehaviorState.PATROL)
		return

	_set_behavior_state(BehaviorState.INVESTIGATE)
	_investigation_active = true
	_investigation_recovery_attempted = false
	_enemy.call(&"move_to", _last_known_position)
	print("Enemy investigating last known position %s." % _last_known_position)


func _try_investigation_recovery() -> bool:
	if _investigation_recovery_attempted:
		return false
	_investigation_recovery_attempted = true

	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent == null:
		push_warning("Enemy could not recover its investigation: NavigationAgent3D is missing.")
		return false

	var navigation_map: RID = navigation_agent.get_navigation_map()
	if not navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(navigation_map) == 0:
		push_warning("Enemy could not recover its investigation: navigation map is not ready.")
		return false

	# Pick one deterministic point one meter toward the enemy, then project it
	# onto navigation. This keeps recovery close to the original target.
	var toward_enemy: Vector3 = _enemy.global_position - _last_known_position
	toward_enemy.y = 0.0
	if toward_enemy.length_squared() <= 0.0001:
		push_warning("Enemy could not recover its investigation: no nearby alternative direction is available.")
		return false

	var nearby_position: Vector3 = _last_known_position + toward_enemy.normalized() * INVESTIGATION_RECOVERY_OFFSET
	var recovery_projection: Dictionary = _get_closest_navigation_point(
		navigation_map,
		nearby_position,
		navigation_agent.navigation_layers
	)
	if recovery_projection.is_empty():
		push_warning("Enemy could not recover its investigation: no enabled navigation region matches its navigation layers.")
		return false
	var recovery_destination: Vector3 = recovery_projection["position"]
	var target_offset: float = recovery_destination.distance_to(_last_known_position)
	if target_offset < 0.2 or target_offset > INVESTIGATION_RECOVERY_MAX_TARGET_DISTANCE:
		push_warning("Enemy could not recover its investigation: the nearby navigation point is not close enough to the original target.")
		return false

	# A nearby projection can still land on a disconnected island. Only accept it
	# when the current position has a path to it on the enemy's navigation layers.
	var path: PackedVector3Array = NavigationServer3D.map_get_path(
		navigation_map,
		_enemy.global_position,
		recovery_destination,
		true,
		navigation_agent.navigation_layers
	)
	if path.is_empty():
		push_warning("Enemy could not recover its investigation: the nearby navigation point is disconnected.")
		return false
	if path[0].distance_to(_enemy.global_position) > 1.0:
		push_warning("Enemy could not recover its investigation: navigation does not begin near the enemy's current position.")
		return false
	if path[path.size() - 1].distance_to(recovery_destination) > 1.0:
		push_warning("Enemy could not recover its investigation: navigation did not reach the nearby point.")
		return false

	_enemy.call(&"move_to", recovery_destination)
	print("Enemy investigation failed; trying one nearby reachable point %s." % recovery_destination)
	return true


func _end_investigation() -> void:
	_enemy.call(&"stop_moving")
	_investigation_active = false
	_patrol_destination_active = false
	_active_patrol_point = null
	_has_chase_destination = false
	_has_last_known_position = false
	_set_behavior_state(BehaviorState.PATROL)
	print("Enemy could not reach the last known area after one recovery attempt; returning to patrol.")


func _begin_search() -> void:
	_enemy.call(&"stop_moving")
	_investigation_active = false
	_set_behavior_state(BehaviorState.SEARCH)
	_search_elapsed = 0.0
	_search_scan_state = _new_turn_scan_state()
	print("Enemy searching the last known area.")


func _on_target_detected(target: Node3D) -> void:
	if not chase_enabled or target == null:
		return
	if is_instance_valid(_current_target) and _current_target != target:
		return
	if _state == BehaviorState.CHASE and _current_target == target:
		_sight_loss_grace_remaining = chase_sight_loss_grace
		_set_behavior_state(BehaviorState.CHASE)
		return

	_current_target = target
	_set_behavior_state(BehaviorState.CHASE)
	_sight_loss_grace_remaining = chase_sight_loss_grace
	_enemy.call(&"stop_moving")
	_cancel_observation()
	_investigation_active = false
	_has_chase_destination = false
	_patrol_destination_active = false
	_active_patrol_point = null
	_patrol_wait_timer = 0.0
	_last_known_position = _to_navigation_point(_perception.call(&"get_last_visible_position", target))
	_has_last_known_position = true
	print("Enemy saw %s and is starting a chase." % target.name)


func _on_target_lost(target: Node3D) -> void:
	if _current_target != target:
		return

	# Cache only the last position perception confirmed before sight was lost.
	_last_known_position = _to_navigation_point(_perception.call(&"get_last_visible_position", target))
	_has_last_known_position = true
	_sight_loss_grace_remaining = chase_sight_loss_grace
	# Keep the existing chase moving toward the last position vision confirmed;
	# never replace it with the player's hidden, live position.
	_enemy.call(&"move_to", _last_known_position)


func _on_sound_heard(approximate_position: Vector3, _intensity: float) -> void:
	if not _navigation_ready:
		return
	# Sight wins over sound. The brain only receives an approximate point from
	# Perception and never queries a hidden player's live position.
	if _state == BehaviorState.CHASE and is_instance_valid(_current_target):
		if bool(_perception.call(&"is_target_visible", _current_target)):
			return
		# Do not let a footstep retarget the enemy while a brief doorway occlusion
		# is still inside the chase sight-loss grace period.
		if _sight_loss_grace_remaining > 0.0:
			return

	var heard_point: Vector3 = _to_navigation_point(approximate_position)
	if _state == BehaviorState.INVESTIGATE:
		if _hearing_cooldown_remaining > 0.0 or _horizontal_distance(heard_point, _last_known_position) < hearing_retarget_distance:
			return
		_last_known_position = heard_point
		_has_last_known_position = true
		_investigation_recovery_attempted = false
		_hearing_cooldown_remaining = hearing_retarget_cooldown
		_enemy.call(&"move_to", _last_known_position)
		return

	if _state == BehaviorState.CHASE:
		_current_target = null
	_last_known_position = heard_point
	_has_last_known_position = true
	_hearing_cooldown_remaining = hearing_retarget_cooldown
	_begin_investigation()
	print("Enemy heard a footstep and is investigating its approximate source.")
