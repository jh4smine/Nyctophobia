extends Node

## Chooses patrol/chase/investigate/search behavior. EnemyMovement owns motion,
## NavigationAgent3D owns pathfinding, and Perception owns vision.
##
## Phase 2 additions (all confined to this file):
##   Step 1 — Patrol sound bias: hearing a mid-intensity sound during patrol
##             weights next destination toward that area without triggering investigation.
##   Step 2 — Territory cool-down: prevents the same territory cluster from being
##             chosen more than TERRITORY_CONSECUTIVE_THRESHOLD times in a row.
##   Step 3 — Contextual pause variation: shorter pauses in corridors, random jitter elsewhere.
##   Step 4 — Search repositioning: enemy physically checks 1–2 nearby positions
##             around the last-known location before giving up and returning to patrol.
##   Step 5 — Patrol resume point: after investigation/search, the first patrol
##             destination is biased toward where the interruption happened.
##   Step 6 — Post-encounter alert bias: the enemy weights patrol points near the
##             encounter region for a configurable number of patrol cycles.
enum BehaviorState { PATROL, CHASE, INVESTIGATE, SEARCH }
enum SearchPhase { TURN_LEFT, PAUSE_LEFT, TURN_RIGHT, PAUSE_RIGHT }
enum PatrolSelectionMode { CONTEXTUAL, SEQUENTIAL }
enum SoundTier { NONE, FAINT, CLEAR, URGENT }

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

@export_group("Sound Perception Tiers")
## Below this effective intensity, sound is treated as background ambience and ignored.
@export_range(0.05, 0.5, 0.05) var sound_ignore_threshold: float = 0.15
## Faint sounds (below this threshold) pause patrol to listen and softly bias future pathing.
@export_range(0.1, 0.8, 0.05) var sound_faint_threshold: float = 0.48
## Clear sounds (between faint and urgent) trigger deliberate walking investigation.
## Urgent sounds (above this threshold) trigger fast alarm investigation.
@export_range(0.8, 2.5, 0.05) var sound_urgent_threshold: float = 0.95

@export_group("Memory & Spatial Decay")
## Rate at which last-known player position confidence decays per second (0.05 = ~20s total lifespan).
@export_range(0.01, 0.3, 0.01) var memory_decay_rate: float = 0.05
## Confidence threshold below which the trail is considered cold, concluding the search early.
@export_range(0.05, 0.4, 0.05) var memory_expiration_threshold: float = 0.15
## Step 1 — minimum sound intensity that triggers a soft patrol bias (not investigation).
@export_range(0.0, 1.0, 0.05) var patrol_sound_bias_intensity_threshold: float = 0.35
## Step 1 — extra weight multiplier applied to candidates near the heard position.
@export_range(1.0, 6.0, 0.5) var patrol_sound_bias_weight_bonus: float = 2.5
## Step 6 — how many patrol cycles the post-encounter alert bias persists.
@export_range(0, 6, 1) var alert_bias_patrol_cycles: int = 3
## Step 6 — weight multiplier applied to candidates near the alert region.
@export_range(1.0, 4.0, 0.25) var alert_bias_weight_multiplier: float = 1.8
## Step 6 — radius within which patrol candidates receive the alert bias bonus.
@export_range(2.0, 12.0, 0.5) var alert_bias_influence_radius: float = 5.0

const PATROL_POINTS_PATH: NodePath = ^"../../PatrolPoints"
const EXTENDED_PATROL_POINTS_PATH: NodePath = ^"../../ExtendedPatrolPoints"
const PATROL_ROOM4_GROUP: StringName = &"patrol_room4"
const PATROL_HALLWAY_GROUP: StringName = &"patrol_hallway"
const PATROL_OBSERVATION_GROUP: StringName = &"patrol_observation"
## Step 3 — patrol point name suffix that marks corridor/hallway placement.
const PATROL_CORRIDOR_GROUP: StringName = &"patrol_corridor"
const MAX_PATROL_SNAP_DISTANCE: float = 1.5
const PATROL_PATH_ENDPOINT_TOLERANCE: float = 1.0
const PATROL_DISTANCE_INFLUENCE: float = 0.025
const RECENT_VISIT_PENALTY: float = 0.1
const RECENT_VISIT_HISTORY_SIZE: int = 3
const INVESTIGATION_RECOVERY_OFFSET: float = 1.0
const INVESTIGATION_RECOVERY_MAX_TARGET_DISTANCE: float = 1.5
## Step 2 — after this many consecutive visits to the same territory type,
## apply TERRITORY_COOLDOWN_FACTOR to that type's weight for the next selection.
const TERRITORY_CONSECUTIVE_THRESHOLD: int = 2
const TERRITORY_COOLDOWN_FACTOR: float = 0.3
## Step 3 — wait time multiplier for corridor/hallway-labelled patrol points.
const CORRIDOR_WAIT_MULTIPLIER: float = 0.55
## Step 3 — ± fraction of patrol_wait_time applied as random jitter.
const PATROL_WAIT_JITTER_RATIO: float = 0.20
## Step 4 — maximum number of physical repositions during one search phase.
const SEARCH_MAX_REPOSITIONS: int = 2
const SEARCH_REPOSITION_RADIUS_MIN: float = 1.0
const SEARCH_REPOSITION_RADIUS_MAX: float = 3.0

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
var _last_state_transition_reason: String = "initialization"
var _patrol_selection_reason: String = "initial_patrol"

## Step 1 — imprecise position bias toward a recently heard sound during patrol.
var _patrol_sound_bias_position: Vector3 = Vector3.ZERO
var _has_patrol_sound_bias: bool = false

## Step 2 — tracks consecutive visits per territory type to apply cool-down.
var _territory_consecutive_type: String = ""
var _territory_consecutive_count: int = 0

## Step 4 — search repositioning sub-state.
var _search_reposition_count: int = 0
var _search_moving_to_reposition: bool = false

## Step 5 — position stored when patrol is interrupted by investigation.
var _patrol_interrupted_position: Vector3 = Vector3.ZERO
var _has_patrol_interrupted_position: bool = false

## Step 6 — post-encounter alert bias state.
var _alert_region_position: Vector3 = Vector3.ZERO
var _alert_region_cycles_remaining: int = 0

## Milestone 3.2: Sound tier of the current active investigation.
var _active_investigation_tier: SoundTier = SoundTier.NONE

## Milestone 3.3: Memory confidence (1.0 = fresh/high certainty, 0.0 = completely faded).
var _memory_confidence: float = 0.0
## Milestone 3.3: Time in seconds since the last-known position was updated.
var _memory_age: float = 0.0
## Milestone 3.3: Source of the stored memory (sight, urgent sound, faint sound, etc.).
var _memory_source_type: String = ""


func _ready() -> void:
	if _enemy == null:
		push_error("Enemy chase brain must be a child of a CharacterBody3D.")
		set_physics_process(false)
		return

	if _perception == null:
		push_error("Enemy chase brain needs a sibling Perception node on the enemy.")
		set_physics_process(false)
		return

	_set_behavior_state(_state, "initialization")
	_perception.connect(&"target_detected", Callable(self, "_on_target_detected"))
	_perception.connect(&"target_lost", Callable(self, "_on_target_lost"))
	_perception.connect(&"sound_heard", Callable(self, "_on_sound_heard"))
	if _perception.has_signal(&"target_suspicious"):
		_perception.connect(&"target_suspicious", Callable(self, "_on_target_suspicious"))
	if _perception.has_signal(&"target_suspicion_lost"):
		_perception.connect(&"target_suspicion_lost", Callable(self, "_on_target_suspicion_lost"))
	_collect_patrol_points()
	_wait_until_navigation_is_ready()


func _physics_process(delta: float) -> void:
	if not _navigation_ready:
		return
	_hearing_cooldown_remaining = maxf(0.0, _hearing_cooldown_remaining - delta)

	# Milestone 3.3: Decay memory confidence over time when player is not actively seen.
	if _has_last_known_position:
		_memory_age += delta
		var is_target_actively_seen: bool = (
			_state == BehaviorState.CHASE
			and is_instance_valid(_current_target)
			and _perception != null
			and bool(_perception.call(&"is_target_visible", _current_target))
		)
		if is_target_actively_seen:
			_memory_confidence = 1.0
			_memory_age = 0.0
		else:
			_memory_confidence = maxf(0.0, _memory_confidence - memory_decay_rate * delta)
			if _memory_confidence <= memory_expiration_threshold:
				if _state == BehaviorState.INVESTIGATE or _state == BehaviorState.SEARCH:
					_log("The trail went cold (memory faded) — giving up search")
					_end_investigation("memory_trail_cold")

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


func _trace(event: String) -> void:
	pass


## Human-readable console output for key AI events. Always prints.
func _log(message: String) -> void:
	print("[Enemy AI] %s" % message)


func _trace_context() -> String:
	var visible: String = "false"
	if is_instance_valid(_current_target) and _perception != null:
		visible = str(bool(_perception.call(&"is_target_visible", _current_target)))
	var nav_target: String = "unavailable"
	if _enemy != null:
		var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
		if navigation_agent != null:
			nav_target = str(navigation_agent.target_position)
	return "visible=%s last_known=%s enemy=%s nav_target=%s" % [visible, _last_known_position, _enemy.global_position if _enemy != null else Vector3.ZERO, nav_target]


func _set_behavior_state(next_state: BehaviorState, reason: String) -> void:
	var previous_state: BehaviorState = _state
	if previous_state != next_state:
		_last_state_transition_reason = reason
		if next_state == BehaviorState.PATROL:
			_patrol_selection_reason = "state_entry:%s" % reason
		match next_state:
			BehaviorState.PATROL:
				match previous_state:
					BehaviorState.CHASE:
						_log("Lost the player — resuming patrol")
					BehaviorState.INVESTIGATE:
						_log("Nothing found — resuming patrol")
					BehaviorState.SEARCH:
						_log("Search complete — resuming patrol")
					_:
						_log("Patrolling")
			BehaviorState.CHASE:
				_log("SPOTTED PLAYER — chasing!")
			BehaviorState.INVESTIGATE:
				_log("Investigating suspicious activity...")
			BehaviorState.SEARCH:
				_log("Searching the area for the player...")
	_state = next_state
	_enemy.call(&"set_chase_mode", next_state == BehaviorState.CHASE)
	if next_state != BehaviorState.INVESTIGATE:
		_active_investigation_tier = SoundTier.NONE
		_enemy.call(&"set_urgent_investigate_mode", false)


func _tick_patrol(delta: float) -> void:
	if not patrol_enabled or _patrol_points.is_empty():
		return
	if _observation_active:
		_tick_observation(delta)
		return

	if _patrol_wait_timer > 0.0:
		_patrol_wait_timer = maxf(0.0, _patrol_wait_timer - delta)
		if _patrol_wait_timer == 0.0:
			_set_patrol_destination("patrol_wait_elapsed")
		return

	if not _patrol_destination_active:
		_set_patrol_destination(_patrol_selection_reason)
		_patrol_selection_reason = "patrol_destination_inactive"
	elif bool(_enemy.call(&"has_reached_destination")):
		if patrol_selection_mode == PatrolSelectionMode.SEQUENTIAL:
			_patrol_index = (_patrol_index + 1) % _patrol_points.size()
		else:
			_remember_visited_patrol_point(_active_patrol_point)
		var reached_observation_point: bool = (
			is_instance_valid(_active_patrol_point)
			and _active_patrol_point.is_in_group(PATROL_OBSERVATION_GROUP)
		)
		# Step 2 — update territory consecutive count before clearing the point.
		_update_territory_consecutive(_active_patrol_point)
		# Step 6 — decrement alert bias cycle on each successful patrol arrival.
		if _alert_region_cycles_remaining > 0:
			_alert_region_cycles_remaining -= 1
			_trace("ALERT_BIAS_CYCLE_DECREMENTED remaining=%d" % _alert_region_cycles_remaining)
		_failed_patrol_points.clear()
		_active_patrol_point = null
		_patrol_destination_active = false
		_patrol_selection_reason = "patrol_destination_reached"
		if reached_observation_point and randf() < observation_probability:
			_begin_observation()
		else:
			# Step 3 — contextual wait time replaces the fixed patrol_wait_time.
			_patrol_wait_timer = _get_contextual_wait_time(_active_patrol_point)
	elif bool(_enemy.call(&"has_failed_destination")):
		var failed_point_name: String = "unknown"
		if is_instance_valid(_active_patrol_point):
			failed_point_name = _active_patrol_point.name
			if patrol_selection_mode == PatrolSelectionMode.CONTEXTUAL:
				_remember_failed_patrol_point(_active_patrol_point)
		if patrol_selection_mode == PatrolSelectionMode.SEQUENTIAL:
			_patrol_index = (_patrol_index + 1) % _patrol_points.size()
		_active_patrol_point = null
		_patrol_destination_active = false
		_patrol_selection_reason = "patrol_destination_failed:%s" % failed_point_name


func _tick_chase(delta: float) -> void:
	if not is_instance_valid(_current_target):
		_trace("CHASE_TARGET_CLEARED reason=target_invalid %s" % _trace_context())
		_current_target = null
		_begin_investigation("target_invalid_during_chase")
		return
	if bool(_enemy.call(&"has_failed_destination")):
		_trace("CHASE_DESTINATION_FAILED target=%s last_known=%s %s" % [_current_target.name, _last_known_position, _trace_context()])
		_current_target = null
		_has_chase_destination = false
		_begin_investigation("chase_destination_failed", true)
		return

	# Door frames can interrupt vision briefly as the enemy crosses a threshold.
	# Continue toward the last confirmed position during this grace period so a
	# one-frame visibility change does not reverse the navigation target.
	if not bool(_perception.call(&"is_target_visible", _current_target)):
		var previous_grace: float = _sight_loss_grace_remaining
		_sight_loss_grace_remaining = maxf(0.0, _sight_loss_grace_remaining - delta)
		if _sight_loss_grace_remaining == 0.0:
			_trace("SIGHT_LOSS_GRACE_EXPIRED elapsed=%.3f target=%s %s" % [chase_sight_loss_grace - previous_grace + delta, _current_target.name, _trace_context()])
			_trace("CHASE_TARGET_CLEARED reason=sight_loss_grace_expired target=%s %s" % [_current_target.name, _trace_context()])
			_current_target = null
			_trace("LOST_SIGHT_TRANSITION target=cleared")
			_begin_investigation("sight_loss_grace_expired")
		return

	_sight_loss_grace_remaining = chase_sight_loss_grace
	var target_aim_point: Vector3 = _perception.call(&"get_target_aim_point", _current_target)
	var target_position: Vector3 = _to_navigation_point(target_aim_point, "chase_visible_player")
	_set_last_known_memory(target_position, 1.0, "chase_visible_player")
	if not _has_chase_destination or _horizontal_distance(target_position, _last_chase_destination) >= chase_repath_distance:
		_enemy.call(&"move_to", target_position, "CHASE:_tick_chase_visible_player")
		_last_chase_destination = target_position
		_has_chase_destination = true


func _tick_investigate() -> void:
	if not _investigation_active:
		return
	if bool(_enemy.call(&"has_reached_destination")):
		_trace("INVESTIGATION_DESTINATION_REACHED destination=%s %s" % [_last_known_position, _trace_context()])
		_begin_search()
	elif bool(_enemy.call(&"has_failed_destination")):
		_trace("INVESTIGATION_DESTINATION_FAILED destination=%s %s" % [_last_known_position, _trace_context()])
		if _try_investigation_recovery():
			return
		_end_investigation("initial_and_recovery_destinations_unreachable")


func _tick_search(delta: float) -> void:
	# Step 4 — if currently moving to a reposition point, wait for arrival/failure.
	if _search_moving_to_reposition:
		if bool(_enemy.call(&"has_reached_destination")) or bool(_enemy.call(&"has_failed_destination")):
			_enemy.call(&"stop_moving")
			_search_moving_to_reposition = false
			# Reset the scan so the enemy scans properly at the new position.
			_search_scan_state = _new_turn_scan_state()
		return

	_search_elapsed += delta
	if _search_elapsed >= search_duration:
		# Step 4 — attempt a physical reposition before fully giving up.
		if _search_reposition_count < SEARCH_MAX_REPOSITIONS and _has_last_known_position:
			var reposition: Vector3 = _pick_search_reposition_point()
			if reposition != Vector3.ZERO:
				_search_reposition_count += 1
				_search_elapsed = 0.0
				_search_moving_to_reposition = true
				_log("Moving to check nearby spot (%d/%d)..." % [_search_reposition_count, SEARCH_MAX_REPOSITIONS])
				_trace("SEARCH_REPOSITION attempt=%d destination=%s" % [_search_reposition_count, reposition])
				_enemy.call(&"move_to", reposition, "SEARCH:reposition_%d" % _search_reposition_count)
				return
		# No valid reposition found or limit reached — return to patrol.
		_enemy.call(&"stop_moving")
		_investigation_active = false
		# Step 6 — set alert bias toward the searched area before returning.
		_start_alert_bias(_last_known_position)
		_clear_last_known_memory()
		_set_behavior_state(BehaviorState.PATROL, "search_timeout")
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
	_log("Stopping to observe the area (%.1fs)" % _observation_time_remaining)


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
func _to_navigation_point(world_position: Vector3, trace_reason: String = "") -> Vector3:
	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent == null:
		if not trace_reason.is_empty():
			_trace("NAV_PROJECTION reason=%s result=no_navigation_agent original=%s" % [trace_reason, world_position])
		return world_position
	var navigation_map: RID = navigation_agent.get_navigation_map()
	if not navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(navigation_map) == 0:
		if not trace_reason.is_empty():
			_trace("NAV_PROJECTION reason=%s result=map_not_ready original=%s" % [trace_reason, world_position])
		return world_position
	var projection: Dictionary = _get_closest_navigation_point(
		navigation_map,
		world_position,
		navigation_agent.navigation_layers
	)
	if projection.is_empty():
		if not trace_reason.is_empty():
			_trace("NAV_PROJECTION reason=%s result=no_matching_region original=%s" % [trace_reason, world_position])
		return world_position
	var projected_position: Vector3 = projection["position"]
	if not trace_reason.is_empty():
		_trace("NAV_PROJECTION reason=%s original=%s projected=%s distance=%.3f" % [trace_reason, world_position, projected_position, float(projection["distance"])])
	return projected_position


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


func _set_patrol_destination(trigger_reason: String) -> void:
	if not patrol_enabled or _state != BehaviorState.PATROL:
		return
	_patrol_selection_reason = trigger_reason

	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent == null:
		return
	var navigation_map: RID = navigation_agent.get_navigation_map()
	if not navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(navigation_map) == 0:
		_trace("PATROL_SELECTION_SKIPPED reason=navigation_map_not_ready trigger=%s" % trigger_reason)
		return
	_trace("PATROL_SELECTION_BEGIN trigger=%s state=%s position=%s" % [trigger_reason, get_state_name(), _enemy.global_position])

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

	# Step 2 — apply territory cool-down penalty to the overused type.
	if _territory_consecutive_count >= TERRITORY_CONSECUTIVE_THRESHOLD and not _territory_consecutive_type.is_empty():
		for candidate: Dictionary in reachable_candidates:
			if candidate.get("type", "") == _territory_consecutive_type:
				candidate["weight"] = float(candidate["weight"]) * TERRITORY_COOLDOWN_FACTOR
		_trace("TERRITORY_COOLDOWN applied type=%s count=%d factor=%.2f" % [_territory_consecutive_type, _territory_consecutive_count, TERRITORY_COOLDOWN_FACTOR])

	# Steps 1, 5, 6 — apply positional weight bonuses from active biases.
	_apply_patrol_positional_biases(reachable_candidates)

	_clean_failed_patrol_history()
	var eligible_candidates: Array[Dictionary] = []
	for candidate: Dictionary in reachable_candidates:
		if not _failed_patrol_points.has(candidate["point"]):
			eligible_candidates.append(candidate)
		else:
			var failed_point: Node3D = candidate["point"] as Node3D
			_trace("PATROL_CANDIDATE_REJECTED node=%s type=%s reason=recent_navigation_failure" % [failed_point.name, candidate.get("type", _get_patrol_candidate_type(failed_point))])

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

		if not inside_arrival_envelope:
			non_arrival_candidates.append(candidate)
			if not recently_visited:
				preferred_candidates.append(candidate)

		if point != last_visited_point:
			non_last_visit_candidates.append(candidate)
			if not recently_visited:
				non_last_nonrecent_candidates.append(candidate)

	var selection_candidates: Array[Dictionary] = preferred_candidates
	if selection_candidates.is_empty():
		var non_arrival_nonlast_candidates: Array[Dictionary] = []
		for candidate: Dictionary in non_arrival_candidates:
			if candidate["point"] != last_visited_point:
				non_arrival_nonlast_candidates.append(candidate)
		if not non_arrival_nonlast_candidates.is_empty():
			selection_candidates = non_arrival_nonlast_candidates
		elif not non_last_nonrecent_candidates.is_empty():
			selection_candidates = non_last_nonrecent_candidates
		elif not non_last_visit_candidates.is_empty():
			selection_candidates = non_last_visit_candidates

	if selection_candidates.is_empty():
		selection_candidates = eligible_candidates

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
		var fallback_candidate: Dictionary = candidates.back()
		fallback_candidate["final_selection_weight"] = 0.0
		return fallback_candidate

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
	var final_weight: float = float(selected_candidate["weight"])
	if _recent_patrol_points.has(selected_candidate["point"]):
		final_weight *= RECENT_VISIT_PENALTY
	selected_candidate["final_selection_weight"] = final_weight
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
		_trace("PATROL_CANDIDATE_REJECTED node=%s type=%s reason=no_matching_navigation_region" % [point.name, _get_patrol_candidate_type(point)])
		return {}

	var destination: Vector3 = projection["position"]
	var snap_distance: float = float(projection["distance"])
	if snap_distance > MAX_PATROL_SNAP_DISTANCE:
		_trace("PATROL_CANDIDATE_REJECTED node=%s type=%s reason=projection_too_far snap_distance=%.3f limit=%.3f" % [point.name, _get_patrol_candidate_type(point), snap_distance, MAX_PATROL_SNAP_DISTANCE])
		return {}

	var path: PackedVector3Array = NavigationServer3D.map_get_path(
		navigation_map,
		_enemy.global_position,
		destination,
		true,
		navigation_agent.navigation_layers
	)
	if path.is_empty():
		_trace("PATROL_CANDIDATE_REJECTED node=%s type=%s reason=no_path destination=%s" % [point.name, _get_patrol_candidate_type(point), destination])
		return {}
	if path[0].distance_to(_enemy.global_position) > PATROL_PATH_ENDPOINT_TOLERANCE:
		_trace("PATROL_CANDIDATE_REJECTED node=%s type=%s reason=path_start_too_far start=%s enemy=%s" % [point.name, _get_patrol_candidate_type(point), path[0], _enemy.global_position])
		return {}
	if path[path.size() - 1].distance_to(destination) > PATROL_PATH_ENDPOINT_TOLERANCE:
		_trace("PATROL_CANDIDATE_REJECTED node=%s type=%s reason=path_end_too_far end=%s destination=%s" % [point.name, _get_patrol_candidate_type(point), path[path.size() - 1], destination])
		return {}

	var path_distance: float = 0.0
	for path_index: int in range(1, path.size()):
		path_distance += path[path_index - 1].distance_to(path[path_index])
	if path.size() == 1:
		path_distance = _enemy.global_position.distance_to(destination)

	var distance_factor: float = 1.0 / (1.0 + path_distance * PATROL_DISTANCE_INFLUENCE)
	_trace("PATROL_CANDIDATE_ACCEPTED node=%s type=%s configured_position=%s destination=%s projection_distance=%.3f path_points=%d path_start=%s path_endpoint=%s path_distance=%.3f base_weight=%.3f adjusted_weight=%.5f" % [point.name, _get_patrol_candidate_type(point), point.global_position, destination, snap_distance, path.size(), path[0], path[path.size() - 1], path_distance, base_weight, base_weight * distance_factor])
	return {
		"point": point,
		"destination": destination,
		"weight": base_weight * distance_factor,
		"type": _get_patrol_candidate_type(point),
	}


func _activate_patrol_destination(candidate: Dictionary) -> void:
	_active_patrol_point = candidate["point"] as Node3D
	var destination: Vector3 = candidate["destination"]
	var final_weight: float = float(candidate.get("final_selection_weight", candidate["weight"]))
	var territory_type: String = candidate.get("type", _get_patrol_candidate_type(_active_patrol_point))
	var territory_label: String = "core territory"
	match territory_type:
		"room4":    territory_label = "Room 4"
		"hallway":  territory_label = "the hallway"
		"core":     territory_label = "core territory"
	_log("Patrolling to %s (%s)" % [_active_patrol_point.name, territory_label])
	_trace("PATROL_DESTINATION_SELECTED node=%s type=%s configured_position=%s destination=%s projection_delta=%.3f selection_weight=%.5f final_weight=%.5f trigger=%s" % [_active_patrol_point.name, territory_type, _active_patrol_point.global_position, destination, _active_patrol_point.global_position.distance_to(destination), float(candidate["weight"]), final_weight, _patrol_selection_reason])
	_enemy.call(&"move_to", destination, "PATROL:%s" % _active_patrol_point.name)
	_patrol_destination_active = true
	# Steps 1 & 5 — consume one-shot biases once a destination is committed.
	_clear_patrol_sound_bias()
	_clear_patrol_interrupted_position()


func _get_patrol_candidate_type(point: Node3D) -> String:
	if _room4_patrol_points.has(point):
		return "room4"
	if _hallway_patrol_points.has(point):
		return "hallway"
	return "core"


func _handle_no_reachable_patrol_points() -> void:
	_active_patrol_point = null
	_enemy.call(&"stop_moving")
	_patrol_destination_active = false
	_patrol_wait_timer = maxf(patrol_wait_time, 1.0)
	_trace("PATROL_SELECTION_FAILED reason=no_reachable_candidates retry_after=%.3f trigger=%s" % [_patrol_wait_timer, _patrol_selection_reason])


func _wait_after_all_reachable_patrol_points_failed() -> void:
	_failed_patrol_points.clear()
	_active_patrol_point = null
	_enemy.call(&"stop_moving")
	_patrol_destination_active = false
	_patrol_wait_timer = maxf(patrol_wait_time, 1.0)
	_trace("PATROL_SELECTION_DEFERRED reason=all_reachable_candidates_recently_failed retry_after=%.3f" % _patrol_wait_timer)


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


func _begin_investigation(reason: String, destination_already_failed: bool = false) -> void:
	_cancel_observation()
	_has_chase_destination = false
	_patrol_destination_active = false
	_active_patrol_point = null
	if not _has_last_known_position:
		_trace("INVESTIGATION_NOT_STARTED reason=%s result=no_last_known_position %s" % [reason, _trace_context()])
		_set_behavior_state(BehaviorState.PATROL, "investigation_unavailable:%s" % reason)
		return

	# Step 5 — remember where patrol was interrupted so we can resume nearby.
	if _state == BehaviorState.PATROL and _enemy != null:
		_patrol_interrupted_position = _enemy.global_position
		_has_patrol_interrupted_position = true
		_trace("PATROL_INTERRUPTED_POSITION stored=%s reason=%s" % [_patrol_interrupted_position, reason])

	# Milestone 3.4: Environmental Awareness — evaluate route reachability and wall separation.
	var route_info: Dictionary = _evaluate_investigation_route(_last_known_position)
	if not route_info.get("reachable", true):
		_log("Disturbance is in a blocked area/room — attempting path recovery...")
		if not _try_investigation_recovery():
			_end_investigation("initial_destination_unreachable")
			return
	elif route_info.get("separated_by_walls", false):
		_log("Disturbance originated through doorway/corridor — navigating to investigate")

	var investigation_source: String = "sound_event" if reason.begins_with("sound_") else "last_known_position"
	_trace("INVESTIGATION_START reason=%s source=%s original_destination=%s navigation_destination=%s %s" % [reason, investigation_source, _last_known_position, _last_known_position, _trace_context()])
	_trace_investigation_path(_last_known_position, reason)
	_set_behavior_state(BehaviorState.INVESTIGATE, "investigation_started:%s" % reason)
	_investigation_active = true
	_investigation_recovery_attempted = false
	if destination_already_failed:
		_trace("INVESTIGATION_START_REUSING_FAILED_DESTINATION reason=%s destination=%s" % [reason, _last_known_position])
	else:
		_enemy.call(&"move_to", _last_known_position, "INVESTIGATE:%s" % reason)


func _trace_investigation_path(destination: Vector3, reason: String) -> void:
	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent == null:
		_trace("INVESTIGATION_PATH_VALIDATION reason=%s result=no_navigation_agent destination=%s" % [reason, destination])
		return
	var navigation_map: RID = navigation_agent.get_navigation_map()
	if not navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(navigation_map) == 0:
		_trace("INVESTIGATION_PATH_VALIDATION reason=%s result=map_not_ready destination=%s" % [reason, destination])
		return
	var path: PackedVector3Array = NavigationServer3D.map_get_path(
		navigation_map,
		_enemy.global_position,
		destination,
		true,
		navigation_agent.navigation_layers
	)
	var starts_near_enemy: bool = not path.is_empty() and path[0].distance_to(_enemy.global_position) <= 1.0
	var ends_near_destination: bool = not path.is_empty() and path[path.size() - 1].distance_to(destination) <= 1.0
	_trace("INVESTIGATION_PATH_VALIDATION reason=%s reachable=%s path_points=%d starts_near_enemy=%s ends_near_destination=%s destination=%s" % [reason, str(not path.is_empty()), path.size(), str(starts_near_enemy), str(ends_near_destination), destination])


func _try_investigation_recovery() -> bool:
	if _investigation_recovery_attempted:
		_trace("INVESTIGATION_RECOVERY skipped=already_attempted destination=%s" % _last_known_position)
		return false
	_investigation_recovery_attempted = true
	_trace("INVESTIGATION_RECOVERY attempt=1 original=%s enemy=%s" % [_last_known_position, _enemy.global_position])

	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent == null:
		_trace("INVESTIGATION_RECOVERY result=failed reason=no_navigation_agent")
		return false

	var navigation_map: RID = navigation_agent.get_navigation_map()
	if not navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(navigation_map) == 0:
		_trace("INVESTIGATION_RECOVERY result=failed reason=map_not_ready")
		return false

	# Pick one deterministic point one meter toward the enemy, then project it
	# onto navigation. This keeps recovery close to the original target.
	var toward_enemy: Vector3 = _enemy.global_position - _last_known_position
	toward_enemy.y = 0.0
	if toward_enemy.length_squared() <= 0.0001:
		_trace("INVESTIGATION_RECOVERY result=failed reason=no_direction_to_enemy")
		return false

	var nearby_position: Vector3 = _last_known_position + toward_enemy.normalized() * INVESTIGATION_RECOVERY_OFFSET
	var recovery_projection: Dictionary = _get_closest_navigation_point(
		navigation_map,
		nearby_position,
		navigation_agent.navigation_layers
	)
	if recovery_projection.is_empty():
		_trace("INVESTIGATION_RECOVERY result=failed reason=no_matching_region candidate=%s" % nearby_position)
		return false
	var recovery_destination: Vector3 = recovery_projection["position"]
	var target_offset: float = recovery_destination.distance_to(_last_known_position)
	_trace("INVESTIGATION_RECOVERY projected_candidate=%s destination=%s target_offset=%.3f" % [nearby_position, recovery_destination, target_offset])
	if target_offset < 0.2 or target_offset > INVESTIGATION_RECOVERY_MAX_TARGET_DISTANCE:
		_trace("INVESTIGATION_RECOVERY result=failed reason=target_offset_out_of_range target_offset=%.3f" % target_offset)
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
	var path_starts_near_enemy: bool = not path.is_empty() and path[0].distance_to(_enemy.global_position) <= 1.0
	var path_ends_near_destination: bool = not path.is_empty() and path[path.size() - 1].distance_to(recovery_destination) <= 1.0
	_trace("INVESTIGATION_RECOVERY_PATH path_points=%d starts_near_enemy=%s ends_near_destination=%s destination=%s" % [path.size(), str(path_starts_near_enemy), str(path_ends_near_destination), recovery_destination])
	if path.is_empty():
		_trace("INVESTIGATION_RECOVERY result=failed reason=disconnected")
		return false
	if path[0].distance_to(_enemy.global_position) > 1.0:
		_trace("INVESTIGATION_RECOVERY result=failed reason=path_start_too_far distance=%.3f" % path[0].distance_to(_enemy.global_position))
		return false
	if path[path.size() - 1].distance_to(recovery_destination) > 1.0:
		_trace("INVESTIGATION_RECOVERY result=failed reason=path_end_too_far distance=%.3f" % path[path.size() - 1].distance_to(recovery_destination))
		return false

	_trace("INVESTIGATION_RECOVERY result=accepted destination=%s" % recovery_destination)
	_enemy.call(&"move_to", recovery_destination, "INVESTIGATE:recovery")
	return true


func _end_investigation(reason: String) -> void:
	_trace("INVESTIGATION_END reason=%s outcome=return_to_patrol %s" % [reason, _trace_context()])
	_enemy.call(&"stop_moving")
	_investigation_active = false
	_patrol_destination_active = false
	_active_patrol_point = null
	_has_chase_destination = false
	_active_investigation_tier = SoundTier.NONE
	_enemy.call(&"set_urgent_investigate_mode", false)
	# Step 6 — record alert bias position when investigation ends without a full chase.
	_start_alert_bias(_last_known_position)
	_clear_last_known_memory()
	_set_behavior_state(BehaviorState.PATROL, "investigation_ended:%s" % reason)


func _begin_search() -> void:
	_trace("INVESTIGATION_END reason=destination_reached outcome=enter_search destination=%s" % _last_known_position)
	_enemy.call(&"stop_moving")
	_investigation_active = false
	_active_investigation_tier = SoundTier.NONE
	_enemy.call(&"set_urgent_investigate_mode", false)
	_set_behavior_state(BehaviorState.SEARCH, "investigation_destination_reached")
	_search_elapsed = 0.0
	_search_scan_state = _new_turn_scan_state()
	# Step 4 — reset reposition counters for a fresh search phase.
	_search_reposition_count = 0
	_search_moving_to_reposition = false


## Milestone 3.1: Triggered when visual awareness passes the suspicion threshold.
func _on_target_suspicious(target: Node3D, approximate_position: Vector3) -> void:
	if _state == BehaviorState.PATROL:
		var awareness_pct: int = 40
		if _perception != null and _perception.has_method(&"get_target_awareness"):
			awareness_pct = int(float(_perception.call(&"get_target_awareness", target)) * 100.0)
		_log("Noticed suspicious movement nearby (awareness %d%%)..." % awareness_pct)
		# Briefly pause in place to look/listen toward the disturbance.
		_patrol_wait_timer = maxf(_patrol_wait_timer, 0.75)
		_enemy.call(&"stop_moving")
		_patrol_destination_active = false


## Milestone 3.1: Triggered when player breaks line of sight after being glimpsed suspiciously.
func _on_target_suspicion_lost(target: Node3D, last_seen_position: Vector3) -> void:
	if _state == BehaviorState.PATROL:
		_log("Suspicious movement vanished into hiding — investigating spot...")
		var glimpse_point: Vector3 = _to_navigation_point(last_seen_position, "suspicious_glimpse")
		_set_last_known_memory(glimpse_point, 0.75, "suspicious_glimpse")
		_begin_investigation("suspicious_glimpse")


func _on_target_detected(target: Node3D) -> void:
	if not chase_enabled or target == null:
		return
	if is_instance_valid(_current_target) and _current_target != target:
		return
	if _state == BehaviorState.CHASE and _current_target == target:
		_sight_loss_grace_remaining = chase_sight_loss_grace
		_trace("TARGET_VISIBLE_AGAIN target=%s grace_reset=%.3f %s" % [target.name, chase_sight_loss_grace, _trace_context()])
		_set_behavior_state(BehaviorState.CHASE, "target_visible_again")
		return

	_log("Spotted the player (100% awareness) — beginning chase!")
	_current_target = target
	var last_visible_position: Vector3 = _perception.call(&"get_last_visible_position", target)
	var target_nav_point: Vector3 = _to_navigation_point(last_visible_position, "target_detected")
	_set_last_known_memory(target_nav_point, 1.0, "target_detected")
	_trace("TARGET_DETECTED target=%s last_visible=%s projected=%s" % [target.name, last_visible_position, _last_known_position])
	_set_behavior_state(BehaviorState.CHASE, "target_detected")
	_sight_loss_grace_remaining = chase_sight_loss_grace
	_trace("SIGHT_LOSS_GRACE_BEGIN reason=target_detected duration=%.3f" % chase_sight_loss_grace)
	_enemy.call(&"stop_moving", true)
	_cancel_observation()
	_investigation_active = false
	_has_chase_destination = false
	_patrol_destination_active = false
	_active_patrol_point = null
	_patrol_wait_timer = 0.0


func _on_target_lost(target: Node3D) -> void:
	if _current_target != target:
		_trace("TARGET_LOST_IGNORED target=%s current_target=%s" % [target.name, _current_target.name if is_instance_valid(_current_target) else "none"])
		return

	# Cache only the last position perception confirmed before sight was lost.
	var last_visible_position: Vector3 = _perception.call(&"get_last_visible_position", target)
	var lost_nav_point: Vector3 = _to_navigation_point(last_visible_position, "target_lost")
	_set_last_known_memory(lost_nav_point, 0.95, "target_lost")
	_sight_loss_grace_remaining = chase_sight_loss_grace
	_log("Lost sight of player — moving to last known position")
	_trace("SIGHT_LOST target=%s last_visible=%s projected=%s grace_started=%.3f %s" % [target.name, last_visible_position, _last_known_position, chase_sight_loss_grace, _trace_context()])
	# Keep the existing chase moving toward the last position vision confirmed;
	# never replace it with the player's hidden, live position.
	_enemy.call(&"move_to", _last_known_position, "CHASE:target_lost_last_visible")
	# Step 6 — record the encounter region for alert bias when chase ends.
	_start_alert_bias(_last_known_position)


func _on_sound_heard(approximate_position: Vector3, _intensity: float) -> void:
	if not _navigation_ready:
		_trace("SOUND_IGNORED reason=navigation_not_ready approximate_source=%s" % approximate_position)
		return

	# Milestone 3.2: Filter out background/ambient sounds.
	if _intensity < sound_ignore_threshold:
		_trace("SOUND_IGNORED reason=below_ignore_threshold intensity=%.3f threshold=%.3f" % [_intensity, sound_ignore_threshold])
		return

	_trace("SOUND_RECEIVED approximate_source=%s intensity=%.3f state=%s investigating=%s" % [approximate_position, _intensity, get_state_name(), str(_investigation_active)])

	# Sight takes precedence over sound while actively chasing a visible player.
	if _state == BehaviorState.CHASE and is_instance_valid(_current_target):
		if bool(_perception.call(&"is_target_visible", _current_target)):
			_trace("SOUND_IGNORED reason=player_visible approximate_source=%s" % approximate_position)
			return
		# Do not let a footstep retarget the enemy while a brief doorway occlusion
		# is still inside the chase sight-loss grace period.
		if _sight_loss_grace_remaining > 0.0:
			_trace("SOUND_IGNORED reason=sight_loss_grace_remaining remaining=%.3f approximate_source=%s" % [_sight_loss_grace_remaining, approximate_position])
			return

	var heard_point: Vector3 = _to_navigation_point(approximate_position, "sound_event")

	# Milestone 3.2: Classify acoustic urgency tier based on effective intensity.
	var tier: SoundTier = SoundTier.CLEAR
	if _intensity < sound_faint_threshold:
		tier = SoundTier.FAINT
	elif _intensity >= sound_urgent_threshold:
		tier = SoundTier.URGENT

	if _state == BehaviorState.INVESTIGATE:
		# Milestone 3.2: Acoustic Urgency Preemption — louder noises override cooldown/distance filters!
		var preemption: bool = tier > _active_investigation_tier
		if not preemption:
			if _hearing_cooldown_remaining > 0.0 or _horizontal_distance(heard_point, _last_known_position) < hearing_retarget_distance:
				_trace("SOUND_IGNORED reason=%s cooldown_remaining=%.3f distance_to_investigation=%.3f" % ["hearing_cooldown" if _hearing_cooldown_remaining > 0.0 else "within_retarget_distance", _hearing_cooldown_remaining, _horizontal_distance(heard_point, _last_known_position)])
				return

		_active_investigation_tier = tier
		_set_last_known_memory(heard_point, 0.85 if tier == SoundTier.URGENT else 0.70, "sound_retarget")
		_investigation_recovery_attempted = false
		_hearing_cooldown_remaining = hearing_retarget_cooldown

		if tier == SoundTier.URGENT:
			_enemy.call(&"set_urgent_investigate_mode", true)
			_log("Heard loud running noise during investigation — urgently redirecting!")
		elif preemption:
			_log("Heard clearer noise during investigation — redirecting route!")
		else:
			_log("Heard another sound — updating investigation route")

		_trace("SOUND_INVESTIGATION_RETARGET destination=%s tier=%s preemption=%s" % [_last_known_position, SoundTier.keys()[tier], str(preemption)])
		_trace_investigation_path(_last_known_position, "sound_retarget")
		_enemy.call(&"move_to", _last_known_position, "INVESTIGATE:sound_retarget")
		return

	if _state == BehaviorState.PATROL:
		if tier == SoundTier.FAINT:
			# Faint noise: soft disturbance only. Pause to listen, drift future patrol.
			_patrol_sound_bias_position = heard_point
			_has_patrol_sound_bias = true
			_patrol_wait_timer = maxf(_patrol_wait_timer, 1.2)
			_enemy.call(&"stop_moving")
			_patrol_destination_active = false
			_log("Heard faint muffled sound — pausing patrol to listen, drifting route")
			_trace("PATROL_SOUND_BIAS set position=%s intensity=%.3f" % [heard_point, _intensity])
			return

		# Clear or Urgent noise from patrol triggers an active investigation.
		_active_investigation_tier = tier
		_set_last_known_memory(heard_point, 0.90 if tier == SoundTier.URGENT else 0.75, "sound_patrol")
		_hearing_cooldown_remaining = hearing_retarget_cooldown

		if tier == SoundTier.URGENT:
			_enemy.call(&"set_urgent_investigate_mode", true)
			_log("HEARD LOUD RUNNING NOISE! Urgently investigating disturbance!")
		else:
			_enemy.call(&"set_urgent_investigate_mode", false)
			_log("Heard clear footsteps — walking to investigate...")

		_trace("SOUND_INVESTIGATION_START destination=%s tier=%s" % [_last_known_position, SoundTier.keys()[tier]])
		_begin_investigation("sound_event_%s" % SoundTier.keys()[tier].to_lower())
		return

	if _state == BehaviorState.SEARCH:
		if tier == SoundTier.FAINT:
			_log("Heard faint noise while searching — paying attention")
			_patrol_sound_bias_position = heard_point
			_has_patrol_sound_bias = true
			return

		# Clear/Urgent noise cancels search and immediately investigates new disturbance.
		_active_investigation_tier = tier
		_set_last_known_memory(heard_point, 0.90 if tier == SoundTier.URGENT else 0.75, "sound_search")
		_hearing_cooldown_remaining = hearing_retarget_cooldown

		if tier == SoundTier.URGENT:
			_enemy.call(&"set_urgent_investigate_mode", true)
			_log("Heard loud running noise during search — urgently checking!")
		else:
			_enemy.call(&"set_urgent_investigate_mode", false)
			_log("Heard footsteps during search — investigating new noise!")

		_begin_investigation("sound_from_search")
		return

	if _state == BehaviorState.CHASE:
		_current_target = null
	_active_investigation_tier = tier
	_set_last_known_memory(heard_point, 0.90 if tier == SoundTier.URGENT else 0.75, "sound_chase")
	_hearing_cooldown_remaining = hearing_retarget_cooldown
	if tier == SoundTier.URGENT:
		_enemy.call(&"set_urgent_investigate_mode", true)
		_log("HEARD LOUD RUNNING NOISE! Urgently investigating disturbance!")
	else:
		_enemy.call(&"set_urgent_investigate_mode", false)
		_log("Heard footsteps! Moving to investigate...")
	_trace("SOUND_INVESTIGATION_START destination=%s previous_state=%s tier=%s" % [_last_known_position, get_state_name(), SoundTier.keys()[tier]])
	_begin_investigation("sound_event")


## ─────────────────────────────────────────────────────────────────────────────
## Phase 2 helper functions
## ─────────────────────────────────────────────────────────────────────────────

## Step 2 — called after each patrol point is reached to track territory runs.
func _update_territory_consecutive(point: Node3D) -> void:
	if not is_instance_valid(point):
		_territory_consecutive_type = ""
		_territory_consecutive_count = 0
		return
	var visited_type: String = _get_patrol_candidate_type(point)
	if visited_type == _territory_consecutive_type:
		_territory_consecutive_count += 1
	else:
		_territory_consecutive_type = visited_type
		_territory_consecutive_count = 1
	_trace("TERRITORY_CONSECUTIVE type=%s count=%d" % [_territory_consecutive_type, _territory_consecutive_count])


## Step 3 — returns a contextually appropriate pause duration for the given
## patrol point: shorter in corridors, jittered elsewhere.
func _get_contextual_wait_time(point: Node3D) -> float:
	# point is already cleared to null before this call in _tick_patrol;
	# fall back to the base wait time with jitter.
	if not is_instance_valid(point):
		return _jittered_wait_time(patrol_wait_time)
	if point.is_in_group(PATROL_CORRIDOR_GROUP) or point.is_in_group(PATROL_HALLWAY_GROUP):
		return _jittered_wait_time(patrol_wait_time * CORRIDOR_WAIT_MULTIPLIER)
	return _jittered_wait_time(patrol_wait_time)


func _jittered_wait_time(base_time: float) -> float:
	var jitter: float = base_time * PATROL_WAIT_JITTER_RATIO
	return base_time + randf_range(-jitter, jitter)


## Steps 1, 5, 6 — applies all active positional weight biases to candidates.
## Modifies the "weight" field of each dictionary in-place.
func _apply_patrol_positional_biases(candidates: Array[Dictionary]) -> void:
	for candidate: Dictionary in candidates:
		var destination: Vector3 = candidate["destination"]
		var weight: float = float(candidate["weight"])

		# Step 1 — sound bias toward an imprecise heard position.
		if _has_patrol_sound_bias:
			var sound_distance: float = _horizontal_distance(destination, _patrol_sound_bias_position)
			if sound_distance < alert_bias_influence_radius:
				var proximity: float = 1.0 - (sound_distance / alert_bias_influence_radius)
				var bonus: float = lerpf(1.0, patrol_sound_bias_weight_bonus, proximity)
				weight *= bonus

		# Step 5 — resume bias toward where patrol was interrupted.
		if _has_patrol_interrupted_position:
			var resume_distance: float = _horizontal_distance(destination, _patrol_interrupted_position)
			if resume_distance < alert_bias_influence_radius:
				var proximity: float = 1.0 - (resume_distance / alert_bias_influence_radius)
				# Modest bonus — just enough to steer back without locking a single point.
				weight *= lerpf(1.0, 1.6, proximity)

		# Step 6 — post-encounter alert bias.
		if _alert_region_cycles_remaining > 0:
			var alert_distance: float = _horizontal_distance(destination, _alert_region_position)
			if alert_distance < alert_bias_influence_radius:
				var proximity: float = 1.0 - (alert_distance / alert_bias_influence_radius)
				weight *= lerpf(1.0, alert_bias_weight_multiplier, proximity)

		candidate["weight"] = weight


## Step 4 & Milestone 3.3: Picks a navigation-valid search point near the last-known position.
## Search radius expands dynamically as memory confidence fades.
func _pick_search_reposition_point() -> Vector3:
	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent == null or not _has_last_known_position:
		return Vector3.ZERO
	var navigation_map: RID = navigation_agent.get_navigation_map()
	if not navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(navigation_map) == 0:
		return Vector3.ZERO

	# Fresh memory (< 3s, confidence > 0.7) searches tightly (1.0 - 2.5m).
	# Fading memory searches broadly (2.5 - 5.5m) because player had time to move.
	var min_radius: float = lerpf(2.5, SEARCH_REPOSITION_RADIUS_MIN, _memory_confidence)
	var max_radius: float = lerpf(5.5, SEARCH_REPOSITION_RADIUS_MAX, _memory_confidence)

	for _attempt: int in range(8):
		var angle: float = randf() * TAU
		var radius: float = randf_range(min_radius, max_radius)
		var candidate_position: Vector3 = _last_known_position + Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)

		var projection: Dictionary = _get_closest_navigation_point(
			navigation_map,
			candidate_position,
			navigation_agent.navigation_layers
		)
		if projection.is_empty():
			continue
		var projected: Vector3 = projection["position"]
		if float(projection["distance"]) > MAX_PATROL_SNAP_DISTANCE:
			continue

		var path: PackedVector3Array = NavigationServer3D.map_get_path(
			navigation_map,
			_enemy.global_position,
			projected,
			true,
			navigation_agent.navigation_layers
		)
		if path.is_empty():
			continue
		if path[0].distance_to(_enemy.global_position) > PATROL_PATH_ENDPOINT_TOLERANCE:
			continue
		return projected

	return Vector3.ZERO


## Step 6 — stores the alert region position and resets the cycle counter.
## Uses the imprecise last-known position, never the player's real location.
func _start_alert_bias(region_position: Vector3) -> void:
	if alert_bias_patrol_cycles <= 0:
		return
	_alert_region_position = region_position
	_alert_region_cycles_remaining = alert_bias_patrol_cycles
	_log("On alert — patrolling near encounter area for %d cycles" % alert_bias_patrol_cycles)
	_trace("ALERT_BIAS_STARTED position=%s cycles=%d" % [region_position, alert_bias_patrol_cycles])


## Clears the patrol sound bias. Called after one successful patrol arrival.
func _clear_patrol_sound_bias() -> void:
	if _has_patrol_sound_bias:
		_has_patrol_sound_bias = false
		_trace("PATROL_SOUND_BIAS cleared")


## Clears the patrol resume-point bias. Called after one successful patrol arrival.
func _clear_patrol_interrupted_position() -> void:
	if _has_patrol_interrupted_position:
		_has_patrol_interrupted_position = false
		_trace("PATROL_INTERRUPTED_POSITION cleared")


## Milestone 3.3: Updates last-known position with confidence score and timestamp.
func _set_last_known_memory(pos: Vector3, initial_confidence: float = 1.0, source: String = "") -> void:
	_last_known_position = pos
	_has_last_known_position = true
	_memory_confidence = clampf(initial_confidence, 0.0, 1.0)
	_memory_age = 0.0
	_memory_source_type = source
	_trace("MEMORY_SET pos=%s confidence=%.2f source=%s" % [pos, _memory_confidence, source])


## Milestone 3.3: Clears memory when expired or explicitly dropped.
func _clear_last_known_memory() -> void:
	_has_last_known_position = false
	_memory_confidence = 0.0
	_memory_age = 0.0
	_memory_source_type = ""
	_trace("MEMORY_CLEARED")


## Milestone 3.4: Evaluates reachability and environmental separation (e.g. walls/doorways) to a target.
func _evaluate_investigation_route(destination: Vector3) -> Dictionary:
	var result := {"reachable": true, "separated_by_walls": false}
	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent == null:
		return result
	var navigation_map: RID = navigation_agent.get_navigation_map()
	if not navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(navigation_map) == 0:
		return result

	var path: PackedVector3Array = NavigationServer3D.map_get_path(
		navigation_map,
		_enemy.global_position,
		destination,
		true,
		navigation_agent.navigation_layers
	)

	if path.is_empty():
		result["reachable"] = false
		return result

	var ends_near_target: bool = path[path.size() - 1].distance_to(destination) <= PATROL_PATH_ENDPOINT_TOLERANCE
	if not ends_near_target:
		result["reachable"] = false
		return result

	# Direct raycast from enemy eye to target point to detect if walls/partitions separate them.
	var space_state: PhysicsDirectSpaceState3D = _enemy.get_world_3d().direct_space_state
	var ray_from: Vector3 = _enemy.global_position + Vector3.UP * 1.5
	var ray_to: Vector3 = destination + Vector3.UP * 0.7
	var query := PhysicsRayQueryParameters3D.create(ray_from, ray_to, 1, [_enemy.get_rid()])
	var hit: Dictionary = space_state.intersect_ray(query)
	if not hit.is_empty():
		result["separated_by_walls"] = true

	return result

	if _has_patrol_interrupted_position:
		_has_patrol_interrupted_position = false
		_trace("PATROL_INTERRUPTED_POSITION cleared")
