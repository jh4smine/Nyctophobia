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
enum StalkMode { NONE, OBSERVE, TRAVEL, WATCHING, DISAPPEARING, REPOSITIONING, REAPPEARING }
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
@export_group("Visible Chase Prediction")
@export_range(0.1, 0.8, 0.05) var chase_prediction_horizon: float = 0.35
@export_range(0.0, 2.0, 0.1) var chase_prediction_max_distance: float = 1.2
@export_range(0.1, 1.0, 0.05) var chase_prediction_min_speed: float = 0.35
@export var debug_chase_prediction: bool = false
@export_group("Flashlight Counterplay")
@export_range(0.1, 1.5, 0.05) var flashlight_stagger_duration: float = 0.45
@export_range(0.5, 5.0, 0.1) var flashlight_stagger_cooldown: float = 3.0
@export_range(0.5, 5.0, 0.1) var flashlight_retreat_duration: float = 2.4
@export_range(4.0, 30.0, 0.5) var flashlight_retreat_cooldown: float = 22.0
@export_range(1.0, 6.0, 0.5) var flashlight_retreat_distance: float = 3.0
@export_range(2.0, 12.0, 0.5) var flashlight_retreat_max_player_distance: float = 6.0
@export_range(2.0, 6.0, 0.25) var flashlight_retreat_close_pressure_distance: float = 2.75
@export_range(1.0, 8.0, 0.5) var flashlight_defensive_max_player_distance: float = 5.0
@export_range(3.0, 20.0, 0.5) var flashlight_close_patrol_break_duration: float = 8.0
@export_group("Stalking")
@export_range(0.0, 1.0, 0.05) var stalking_glimpse_probability: float = 0.50
@export_range(0.0, 1.0, 0.05) var stalking_trail_follow_probability: float = 0.35
@export_range(0.5, 5.0, 0.1) var stalking_pause_min: float = 1.2
@export_range(0.5, 6.0, 0.1) var stalking_pause_max: float = 2.8
@export_range(2.0, 8.0, 0.25) var stalking_min_player_distance: float = 3.5
@export_range(5.0, 14.0, 0.5) var stalking_max_player_distance: float = 9.0
@export_range(1, 4, 1) var stalking_max_moves: int = 2
@export_range(3.0, 60.0, 1.0) var stalking_cooldown: float = 14.0
@export_range(0.0, 1.0, 0.05) var watching_probability: float = 0.40
@export_range(1.0, 20.0, 0.5) var watching_max_detection_distance: float = 10.0
@export_range(5.0, 25.0, 0.5) var watching_view_cone_half_angle_degrees: float = 12.0
@export_range(0.05, 0.75, 0.01) var watching_gaze_duration: float = 0.35
@export_range(1.0, 20.0, 0.5) var watching_timeout: float = 8.0
@export_range(0.0, 60.0, 1.0) var watching_cooldown: float = 20.0
@export_group("Phase 6B Disappearance")
@export_range(0.0, 1.0, 0.05) var disappearance_probability: float = 0.15
@export_range(10.0, 120.0, 1.0) var disappearance_cooldown: float = 45.0
@export_range(0.1, 1.5, 0.05) var disappearance_fade_duration: float = 0.45
@export_range(0.0, 5.0, 0.25) var disappearance_reappearance_delay: float = 1.5
@export_range(5.0, 25.0, 0.5) var disappearance_relocation_timeout: float = 14.0
@export_range(4.0, 20.0, 0.5) var disappearance_max_navigation_distance: float = 12.0
@export_range(3.0, 12.0, 0.5) var disappearance_min_player_separation: float = 6.0
@export_group("Patrol & Search")
@export_range(0.0, 10.0, 0.1) var patrol_wait_time: float = 1.5
@export_range(0.0, 1.0, 0.05) var observation_probability: float = 0.4
@export_range(0.5, 10.0, 0.1) var observation_duration_min: float = 3.0
@export_range(0.5, 10.0, 0.1) var observation_duration_max: float = 5.0
@export_range(0.5, 10.0, 0.1) var search_duration: float = 3.0
@export_range(10.0, 180.0, 1.0) var search_scan_angle_degrees: float = 50.0
@export_range(20.0, 360.0, 1.0) var search_turn_speed_degrees: float = 90.0
@export_range(0.1, 3.0, 0.05) var search_pause_duration: float = 0.4
@export_range(0, 4, 1) var search_max_repositions: int = 2
@export_range(1.0, 2.5, 0.1) var search_fresh_radius_min: float = 1.0
@export_range(2.0, 4.0, 0.1) var search_fresh_radius_max: float = 3.0
@export_range(4.0, 8.0, 0.5) var search_stale_radius_max: float = 5.5
@export_range(6, 20, 1) var search_candidate_count: int = 12
@export_range(0.0, 1.0, 0.05) var search_heading_bias: float = 0.3
@export_range(0.0, 1.0, 0.05) var search_sound_bias: float = 0.25
@export_range(0.5, 3.0, 0.1) var search_visit_separation: float = 1.25
@export_range(0.0, 3.0, 0.1) var hearing_retarget_cooldown: float = 0.8
@export_range(0.2, 5.0, 0.1) var hearing_retarget_distance: float = 1.2

@export_group("Sound Perception Tiers")
## Below this effective intensity, sound is treated as background ambience and ignored.
@export_range(0.05, 0.5, 0.05) var sound_ignore_threshold: float = 0.15
## Faint sounds (below this threshold) softly bias future patrol and search choices.
@export_range(0.1, 0.8, 0.05) var sound_faint_threshold: float = 0.48
## Clear sounds (between faint and urgent) trigger deliberate walking investigation.
## Urgent sounds (above this threshold) trigger fast alarm investigation.
@export_range(0.8, 2.5, 0.05) var sound_urgent_threshold: float = 0.95
@export_group("Faint Sound Grouping")
## Related low-priority clues share one disturbance cluster during this window.
@export_range(0.2, 2.0, 0.1) var faint_sound_group_window: float = 1.0
## Maximum distance from a cluster's first acoustic position.
@export_range(0.5, 5.0, 0.1) var faint_sound_group_radius: float = 2.5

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
## Search points are sampled around memory, then projected and path-validated.
const SEARCH_PATH_ENDPOINT_TOLERANCE: float = 1.0
const SEARCH_MAX_CANDIDATE_SAMPLES: int = 24
const SEARCH_MAX_CANDIDATE_PATH_CHECKS: int = 8
const SEARCH_TOP_CANDIDATES_FOR_VARIATION: int = 4
const SEARCH_MEMORY_EXPANSION_AGE: float = 12.0
const SEARCH_HEADING_MEMORY_AGE: float = 8.0
const SEARCH_SOUND_HINT_MEMORY_AGE: float = 6.0
const CHASE_SAMPLE_INTERVAL: float = 0.1
const CHASE_SAMPLE_HISTORY_SIZE: int = 6
const CHASE_SAMPLE_MAX_AGE: float = 0.8
const CHASE_SAMPLE_MAX_GAP: float = 0.5
const CHASE_SAMPLE_MAX_SPEED: float = 8.0
const CHASE_PROJECTION_MAX_DISTANCE: float = 1.5
const CHASE_PATH_ENDPOINT_TOLERANCE: float = 1.0
const STALK_TRAIL_HISTORY_SIZE: int = 8
const STALK_TRAIL_MAX_AGE: float = 30.0
const STALK_MAX_TRAIL_SOURCES: int = 5
const STALK_MAX_CANDIDATES: int = 40
const MAX_NAV_DESTINATION_SNAP_DISTANCE: float = 1.25
const STALK_PATH_ENDPOINT_TOLERANCE: float = 1.0
const STALK_RECENT_DESTINATION_DISTANCE: float = 2.25
const STALK_DESTINATION_HISTORY_SIZE: int = 4
const FLASHLIGHT_RETREAT_ROUTE_GRACE: float = 3.0
const WATCHING_GAZE_CHECK_INTERVAL: float = 0.05
const WATCHING_CLOSE_CONTACT_DISTANCE: float = 0.8
const PHASE6B_VISIBILITY_CHECK_INTERVAL: float = 0.15

@onready var _enemy: CharacterBody3D = get_parent() as CharacterBody3D
@onready var _perception: Node = _enemy.get_node_or_null("Perception")
@onready var _enemy_body_shape: CollisionShape3D = _enemy.get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var _phase6b_clue_player: AudioStreamPlayer3D = _enemy.get_node_or_null("RepositionClue") as AudioStreamPlayer3D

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
var _investigation_idle_elapsed: float = 0.0
var _patrol_wait_timer: float = 0.0
var _patrol_idle_route_elapsed: float = 0.0
var _search_elapsed: float = 0.0
var _search_scan_state: Dictionary = {}
var _search_visited_positions: Array[Vector3] = []
var _search_sound_hint_position: Vector3 = Vector3.ZERO
var _search_sound_hint_strength: float = 0.0
var _search_sound_hint_age: float = INF
var _search_last_observed_direction: Vector3 = Vector3.ZERO
var _observation_active: bool = false
var _observation_time_remaining: float = 0.0
var _observation_scan_state: Dictionary = {}
var _navigation_ready: bool = false
var _hearing_cooldown_remaining: float = 0.0
var _last_accepted_sound_position: Vector3 = Vector3.ZERO
var _last_accepted_sound_tier: SoundTier = SoundTier.NONE
var _has_last_accepted_sound: bool = false
var _faint_sound_group_anchor: Vector3 = Vector3.ZERO
var _faint_sound_group_age: float = INF
var _has_faint_sound_group: bool = false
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
var _search_route_idle_elapsed: float = 0.0

## Step 5 — position stored when patrol is interrupted by investigation.
var _patrol_interrupted_position: Vector3 = Vector3.ZERO
var _has_patrol_interrupted_position: bool = false

## Step 6 — post-encounter alert bias state.
var _alert_region_position: Vector3 = Vector3.ZERO
var _alert_region_cycles_remaining: int = 0

## Stalking uses only positions cached while perception confirms visual contact.
var _stalk_observed_trail: Array[Dictionary] = []
var _stalk_recent_destinations: Array[Vector3] = []
var _retreat_recent_destinations: Array[Vector3] = []
var _stalk_mode: StalkMode = StalkMode.NONE
var _stalk_target_position: Vector3 = Vector3.ZERO
var _stalk_destination: Vector3 = Vector3.ZERO
var _stalk_pause_remaining: float = 0.0
var _stalk_cooldown_remaining: float = 0.0
var _stalk_travel_count: int = 0
var _stalk_failed_retries: int = 0
var _stalk_withdrawing: bool = false
var _watching_player: Node3D
var _watching_camera: Camera3D
var _watching_timeout_remaining: float = 0.0
var _watching_cooldown_remaining: float = 0.0
var _watching_gaze_check_remaining: float = 0.0
var _watching_gaze_sample_elapsed: float = 0.0
var _watching_gaze_duration_accumulated: float = 0.0
var _stalk_disappearance_attempted: bool = false
var _disappearance_cooldown_remaining: float = 0.0
var _phase6b_transition_elapsed: float = 0.0
var _phase6b_relocation_elapsed: float = 0.0
var _phase6b_reappearance_delay_remaining: float = 0.0
var _phase6b_visibility_check_remaining: float = 0.0
var _phase6b_fade_in_start_amount: float = 1.0
var _phase6b_fade_in_started: bool = false
var _phase6b_visible_again_reported: bool = false
var _phase6b_destination: Vector3 = Vector3.ZERO
var _phase6b_visuals: Array[GeometryInstance3D] = []
var _phase6b_original_transparencies: Array[float] = []
var _phase6b_original_shadow_settings: Array[int] = []
var _phase6b_shadows_are_hidden: bool = false

## Visible-only samples and smoothed horizontal player motion estimate.
var _chase_position_samples: Array[Dictionary] = []
var _chase_estimated_direction: Vector3 = Vector3.ZERO
var _chase_estimated_speed: float = 0.0
var _chase_prediction_confidence: float = 0.0
var _chase_prediction_destination: Vector3 = Vector3.ZERO
var _has_chase_prediction_destination: bool = false
var _chase_last_sample_time: float = -INF
var _prediction_debug_root: Node3D
var _prediction_debug_observed: MeshInstance3D
var _prediction_debug_predicted: MeshInstance3D
var _prediction_debug_line: MeshInstance3D
var _prediction_debug_label: Label3D

## Milestone 3.2: Sound tier of the current active investigation.
var _active_investigation_tier: SoundTier = SoundTier.NONE

## Flashlight reactions pause normal decisions briefly, then let the existing
## behavior resume with a fresh destination.
var _flashlight_stagger_remaining: float = 0.0
var _flashlight_stagger_cooldown_remaining: float = 0.0
var _flashlight_retreat_remaining: float = 0.0
var _flashlight_retreat_cooldown_remaining: float = 0.0
var _flashlight_retreat_destination: Vector3 = Vector3.ZERO
var _flashlight_reaction_active: bool = false
var _flashlight_retreat_route_pending: bool = false
var _flashlight_retreat_route_remaining: float = 0.0
var _flashlight_close_patrol_break_pending: bool = false
var _flashlight_patrol_break_remaining: float = 0.0
var _flashlight_patrol_break_target: Node3D
var _flashlight_retreat_source_position: Vector3 = Vector3.ZERO
var _flashlight_resume_investigation_pending: bool = false
var _flashlight_resume_destination: Vector3 = Vector3.ZERO
var _flashlight_has_resume_destination: bool = false
var _flashlight_audio_player: AudioStreamPlayer3D
var _flashlight_audio_playback: AudioStreamGeneratorPlayback

## Milestone 3.3: Memory confidence (1.0 = fresh/high certainty, 0.0 = completely faded).
var _memory_confidence: float = 0.0
## Milestone 3.3: Elapsed time since confidence was last refreshed by evidence.
var _memory_age: float = 0.0
## Milestone 3.3: Source of the stored memory (sight, urgent sound, faint sound, etc.).
var _memory_source_type: String = ""

func _ready() -> void:
	if debug_chase_prediction:
		_create_prediction_debug_nodes()
	if _enemy == null:
		push_error("Enemy chase brain must be a child of a CharacterBody3D.")
		set_physics_process(false)
		return

	if _perception == null:
		push_error("Enemy chase brain needs a sibling Perception node on the enemy.")
		set_physics_process(false)
		return

	_cache_phase6b_visuals(_enemy)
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

	_flashlight_stagger_cooldown_remaining = maxf(0.0, _flashlight_stagger_cooldown_remaining - delta)
	_flashlight_retreat_cooldown_remaining = maxf(0.0, _flashlight_retreat_cooldown_remaining - delta)
	_stalk_cooldown_remaining = maxf(0.0, _stalk_cooldown_remaining - delta)
	_watching_cooldown_remaining = maxf(0.0, _watching_cooldown_remaining - delta)
	_disappearance_cooldown_remaining = maxf(0.0, _disappearance_cooldown_remaining - delta)
	_tick_stalk_trail(delta)
	if _flashlight_retreat_remaining > 0.0:
		_flashlight_retreat_remaining = maxf(0.0, _flashlight_retreat_remaining - delta)
		if _flashlight_retreat_route_is_complete():
			var retreat_reached_destination: bool = bool(_enemy.call(&"has_reached_destination"))
			if retreat_reached_destination:
				print("[AI] FLASHLIGHT: Retreat destination reached")
			else:
				print("[AI] FLASHLIGHT: Retreat destination failed")
			_finish_flashlight_reaction()
			_finish_close_retreat_route(retreat_reached_destination)
		elif _flashlight_retreat_remaining > 0.0:
			return
		else:
			_flashlight_retreat_route_pending = true
			_flashlight_retreat_route_remaining = FLASHLIGHT_RETREAT_ROUTE_GRACE
			_finish_flashlight_reaction()
	elif _flashlight_retreat_route_pending:
		if _flashlight_retreat_route_is_complete():
			var pending_retreat_reached_destination: bool = bool(_enemy.call(&"has_reached_destination"))
			_flashlight_retreat_route_pending = false
			print("[AI] FLASHLIGHT: Recovery completed" if pending_retreat_reached_destination else "[AI] FLASHLIGHT: Retreat route failed")
			print("[AI] FLASHLIGHT: Resuming %s behavior" % get_state_name())
			_finish_close_retreat_route(pending_retreat_reached_destination)
		else:
			_flashlight_retreat_route_remaining = maxf(
				0.0,
				_flashlight_retreat_route_remaining - delta
			)
			if _flashlight_retreat_route_remaining > 0.0:
				return
			_enemy.call(&"stop_moving")
			_flashlight_retreat_route_pending = false
			print("[AI] FLASHLIGHT: Recovery completed - retreat route timed out")
			print("[AI] FLASHLIGHT: Resuming %s behavior" % get_state_name())
			_finish_close_retreat_route(false)
	if _flashlight_retreat_route_pending:
		return
	if _flashlight_stagger_remaining > 0.0:
		_flashlight_stagger_remaining = maxf(0.0, _flashlight_stagger_remaining - delta)
		if _flashlight_stagger_remaining > 0.0:
			_enemy.call(&"stop_moving")
			return
		_finish_flashlight_reaction()
	_tick_flashlight_patrol_break(delta)
	if _state != BehaviorState.CHASE:
		_hide_prediction_debug()
	elif debug_chase_prediction and not is_instance_valid(_prediction_debug_root):
		_create_prediction_debug_nodes()
	_hearing_cooldown_remaining = maxf(0.0, _hearing_cooldown_remaining - delta)

	# Milestone 3.3: Decay memory confidence over time when player is not actively seen.
	if _has_last_known_position:
		_memory_age += delta
		var is_target_actively_seen: bool = (
			_state == BehaviorState.CHASE
			and is_instance_valid(_current_target)
			and _perception != null
			and bool(_perception.call(&"is_target_in_line_of_sight", _current_target))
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
	if _search_sound_hint_strength > 0.0:
		_search_sound_hint_age += delta
	if _has_faint_sound_group:
		_faint_sound_group_age += delta

	match _state:
		BehaviorState.PATROL:
			_tick_patrol(delta)
		BehaviorState.CHASE:
			_tick_chase(delta)
		BehaviorState.INVESTIGATE:
			_tick_investigate(delta)
		BehaviorState.SEARCH:
			_tick_search(delta)


func get_state_name() -> String:
	return BehaviorState.keys()[_state]


func get_current_target() -> Node3D:
	return _current_target


func reset_for_scripted_cutscene() -> void:
	_current_target = null
	_clear_last_known_memory()
	_has_chase_destination = false
	_has_chase_prediction_destination = false
	_clear_chase_position_history()
	_investigation_active = false
	_investigation_recovery_attempted = false
	_active_investigation_tier = SoundTier.NONE
	_clear_search_plan(true)
	_patrol_destination_active = false
	_active_patrol_point = null
	_patrol_wait_timer = 0.0
	_patrol_idle_route_elapsed = 0.0
	_failed_patrol_points.clear()
	_recent_patrol_points.clear()
	_sight_loss_grace_remaining = 0.0
	_patrol_selection_reason = "scripted_cutscene"
	_cancel_observation()
	_cancel_stalking()
	_flashlight_reaction_active = false
	_flashlight_stagger_remaining = 0.0
	_flashlight_retreat_remaining = 0.0
	_flashlight_retreat_route_pending = false
	_flashlight_close_patrol_break_pending = false
	_flashlight_patrol_break_remaining = 0.0
	_flashlight_patrol_break_target = null
	_flashlight_resume_investigation_pending = false
	_flashlight_has_resume_destination = false
	_set_behavior_state(BehaviorState.PATROL, "scripted_cutscene")
	_enemy.call(&"stop_moving")


func resume_patrol_after_scripted_cutscene() -> void:
	if _state != BehaviorState.PATROL or not is_instance_valid(_enemy):
		return
	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent != null:
		var navigation_map: RID = navigation_agent.get_navigation_map()
		if navigation_map.is_valid() and NavigationServer3D.map_get_iteration_id(navigation_map) > 0:
			var projection: Dictionary = _get_closest_navigation_point(
				navigation_map,
				_enemy.global_position,
				navigation_agent.navigation_layers
			)
			if not projection.is_empty() and float(projection["distance"]) <= MAX_PATROL_SNAP_DISTANCE:
				_enemy.global_position = projection["position"]
	_enemy.call(&"stop_moving")
	_active_patrol_point = null
	_patrol_destination_active = false
	_patrol_wait_timer = 0.0
	_patrol_idle_route_elapsed = 0.0
	_patrol_selection_reason = "scripted_cutscene_finished"


func is_flashlight_exposure_available() -> bool:
	return (
		_enemy != null
		and is_instance_valid(_enemy)
		and _enemy.is_visible_in_tree()
		and not _is_phase6b_stalk_mode()
	)


func set_flashlight_discomfort(active: bool) -> void:
	if _enemy == null or not is_instance_valid(_enemy):
		return
	_enemy.call(&"set_flashlight_discomfort", active)


func get_flashlight_close_retreat_distance() -> float:
	return flashlight_retreat_close_pressure_distance


func begin_flashlight_stagger(source_position: Vector3) -> void:
	if _enemy == null or not is_instance_valid(_enemy):
		print("[AI] FLASHLIGHT: Defensive reaction rejected - enemy unavailable")
		return
	if _flashlight_reaction_active or _is_flashlight_retreat_in_progress():
		print("[AI] FLASHLIGHT: Defensive reaction rejected - another reaction is active")
		return
	if _is_phase6b_stalk_mode():
		print("[AI] FLASHLIGHT: Defensive reaction rejected - Phase 6 reposition is resolving")
		return
	if _flashlight_stagger_cooldown_remaining > 0.0:
		print("[AI] FLASHLIGHT: Defensive reaction rejected - recovery cooldown active")
		return
	var player_distance: float = _horizontal_distance(_enemy.global_position, source_position)
	if player_distance > flashlight_defensive_max_player_distance:
		print("[AI] FLASHLIGHT: Defensive reaction rejected - player is outside immediate danger distance")
		return
	if _state != BehaviorState.CHASE and player_distance > flashlight_retreat_close_pressure_distance:
		print("[AI] FLASHLIGHT: Defensive reaction rejected - enemy is not under immediate pressure")
		return
	if _stalk_mode != StalkMode.NONE:
		print("[AI] FLASHLIGHT: Defensive reaction rejected - stalking priority retained")
		return
	_flashlight_reaction_active = true
	_flashlight_stagger_remaining = flashlight_stagger_duration
	_flashlight_stagger_cooldown_remaining = flashlight_stagger_cooldown
	_enemy.call(&"stop_moving")
	print("[AI] FLASHLIGHT: Defensive hesitation started")
	_log("The flashlight catches the enemy — it recoils!")


func begin_flashlight_retreat(source_position: Vector3, close_patrol_break: bool = false) -> bool:
	if _enemy == null or not is_instance_valid(_enemy):
		print("[AI] FLASHLIGHT: Retreat rejected - enemy unavailable")
		return false
	if _is_flashlight_retreat_in_progress():
		print("[AI] FLASHLIGHT: Retreat rejected - retreat already active")
		return false
	if _flashlight_retreat_cooldown_remaining > 0.0:
		print("[AI] FLASHLIGHT: Retreat rejected - cooldown active")
		return false
	if _is_phase6b_stalk_mode():
		print("[AI] FLASHLIGHT: Retreat rejected - Phase 6 reposition is resolving")
		return false
	var player_distance: float = _horizontal_distance(_enemy.global_position, source_position)
	if close_patrol_break and player_distance > flashlight_retreat_close_pressure_distance:
		print("[AI] FLASHLIGHT: Close-range retreat rejected - player is outside close-pressure distance")
		return false
	if player_distance > flashlight_retreat_max_player_distance:
		print("[AI] FLASHLIGHT: Retreat rejected - player is outside pressure distance")
		return false
	var is_under_pressure: bool = (
		_state in [BehaviorState.CHASE, BehaviorState.INVESTIGATE, BehaviorState.SEARCH]
		or _stalk_mode in [StalkMode.OBSERVE, StalkMode.TRAVEL, StalkMode.WATCHING]
	)
	if not is_under_pressure and player_distance > flashlight_retreat_close_pressure_distance:
		print("[AI] FLASHLIGHT: Retreat rejected - enemy is not under active pressure")
		return false
	var destination_result: Dictionary = _get_flashlight_retreat_destination(source_position)
	if destination_result.is_empty():
		print("[AI] FLASHLIGHT: Retreat rejected - no valid navigation route")
		return false
	var destination: Vector3 = destination_result["position"]
	var has_nearby_cover: bool = bool(destination_result.get("covered", false))
	if not has_nearby_cover and player_distance > flashlight_retreat_close_pressure_distance:
		print("[AI] FLASHLIGHT: Retreat rejected - no nearby cover")
		return false
	if destination.distance_to(_enemy.global_position) < 1.5:
		print("[AI] FLASHLIGHT: Retreat rejected - destination too close")
		return false

	if _stalk_mode == StalkMode.WATCHING:
		print("[AI] FLASHLIGHT: Watching interrupted by accepted retreat")
	_cancel_stalking()
	_stalk_cooldown_remaining = maxf(_stalk_cooldown_remaining, stalking_cooldown)
	_flashlight_reaction_active = true
	_flashlight_stagger_remaining = 0.0
	_flashlight_retreat_remaining = flashlight_retreat_duration
	_flashlight_retreat_cooldown_remaining = flashlight_retreat_cooldown
	_flashlight_retreat_destination = destination
	_flashlight_retreat_route_pending = false
	_flashlight_close_patrol_break_pending = close_patrol_break
	_flashlight_retreat_source_position = source_position
	_flashlight_resume_investigation_pending = false
	_flashlight_has_resume_destination = false
	_remember_retreat_destination(destination)
	_remember_stalk_destination(destination)
	_enemy.call(&"move_to", _flashlight_retreat_destination, "FLASHLIGHT:retreat")
	print("[AI] FLASHLIGHT: Close-range retreat accepted" if close_patrol_break else "[AI] FLASHLIGHT: Retreat accepted")
	print("[AI] FLASHLIGHT: Recovering from exposure")
	print("[AI] FLASHLIGHT: Moving to validated retreat destination at %s" % destination)
	_play_flashlight_feedback_cue()
	_log("The enemy recoils from the sustained flashlight beam!")
	return true


func _finish_close_retreat_route(reached_destination: bool) -> void:
	if not _flashlight_close_patrol_break_pending:
		return
	_flashlight_close_patrol_break_pending = false
	if not reached_destination:
		print("[AI] FLASHLIGHT: Patrol break canceled - retreat destination was not reached")
		return
	_begin_flashlight_patrol_break()


func _begin_flashlight_patrol_break() -> void:
	_flashlight_patrol_break_target = _current_target if is_instance_valid(_current_target) else null
	if _flashlight_patrol_break_target == null:
		var nearest_distance: float = INF
		for candidate: Node in get_tree().get_nodes_in_group(&"player"):
			if not candidate is Node3D or not is_instance_valid(candidate):
				continue
			var candidate_node := candidate as Node3D
			var candidate_distance: float = _horizontal_distance(
				candidate_node.global_position,
				_flashlight_retreat_source_position
			)
			if candidate_distance < nearest_distance:
				nearest_distance = candidate_distance
				_flashlight_patrol_break_target = candidate_node
	_current_target = null
	_clear_last_known_memory()
	_clear_chase_position_history()
	_has_chase_destination = false
	_has_chase_prediction_destination = false
	_enemy.call(&"stop_moving")
	_set_behavior_state(BehaviorState.PATROL, "flashlight_close_retreat_patrol_break")
	_flashlight_patrol_break_remaining = flashlight_close_patrol_break_duration
	print("[AI] FLASHLIGHT: Patrol break started (%.1f seconds)" % flashlight_close_patrol_break_duration)


func _tick_flashlight_patrol_break(delta: float) -> void:
	if _flashlight_patrol_break_remaining <= 0.0:
		return
	var target: Node3D = _flashlight_patrol_break_target
	if (
		is_instance_valid(target)
		and _perception != null
		and bool(_perception.call(&"is_target_in_line_of_sight", target))
		and _horizontal_distance(_enemy.global_position, target.global_position) <= WATCHING_CLOSE_CONTACT_DISTANCE
	):
		_flashlight_patrol_break_remaining = 0.0
		_flashlight_patrol_break_target = null
		print("[AI] FLASHLIGHT: Patrol break interrupted - player entered close-contact distance")
		_start_chase_from_confirmed_target(target, _perception.call(&"get_last_visible_position", target))
		return
	_flashlight_patrol_break_remaining = maxf(0.0, _flashlight_patrol_break_remaining - delta)
	if _flashlight_patrol_break_remaining > 0.0:
		return
	_flashlight_patrol_break_target = null
	print("[AI] FLASHLIGHT: Patrol break ended")
	if (
		is_instance_valid(target)
		and _perception != null
		and bool(_perception.call(&"is_target_visible", target))
	):
		_start_chase_from_confirmed_target(target, _perception.call(&"get_last_visible_position", target))


func _get_flashlight_retreat_destination(source_position: Vector3) -> Dictionary:
	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent == null:
		return {}
	var navigation_map: RID = navigation_agent.get_navigation_map()
	if not navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(navigation_map) == 0:
		return {}

	var away_direction: Vector3 = _enemy.global_position - source_position
	away_direction.y = 0.0
	if away_direction.length_squared() <= 0.001:
		away_direction = -_enemy.global_transform.basis.z
		away_direction.y = 0.0
	if away_direction.length_squared() <= 0.001:
		away_direction = Vector3.FORWARD
	away_direction = away_direction.normalized()
	var turn_angles: Array[float] = [0.0, -45.0, 45.0, -90.0, 90.0, -135.0, 135.0, 180.0]
	var retreat_distances: Array[float] = [0.55, 0.8, 1.0, 1.25]
	var current_source_distance: float = _horizontal_distance(_enemy.global_position, source_position)
	var best_destination: Dictionary = {}
	var best_score: float = -INF
	for turn_angle: float in turn_angles:
		var direction: Vector3 = away_direction.rotated(Vector3.UP, deg_to_rad(turn_angle))
		for distance_multiplier: float in retreat_distances:
			var candidate: Vector3 = _enemy.global_position + direction * flashlight_retreat_distance * distance_multiplier
			var projection: Dictionary = _get_closest_navigation_point(
				navigation_map,
				candidate,
				navigation_agent.navigation_layers
			)
			if projection.is_empty() or float(projection["distance"]) > MAX_NAV_DESTINATION_SNAP_DISTANCE:
				continue
			var projected: Vector3 = projection["position"]
			var distance_from_enemy: float = _horizontal_distance(_enemy.global_position, projected)
			if distance_from_enemy < 1.5 or _is_recent_retreat_destination(projected):
				continue
			var path: PackedVector3Array = NavigationServer3D.map_get_path(
				navigation_map,
				_enemy.global_position,
				projected,
				true,
				navigation_agent.navigation_layers
			)
			if path.size() < 2 \
				or path[0].distance_to(_enemy.global_position) > PATROL_PATH_ENDPOINT_TOLERANCE \
				or path[path.size() - 1].distance_to(projected) > PATROL_PATH_ENDPOINT_TOLERANCE:
				continue
			var player_separation: float = _horizontal_distance(projected, source_position)
			var separation_gain: float = player_separation - current_source_distance
			if separation_gain < 0.35:
				continue
			var path_length: float = _navigation_path_length(path)
			var covered: bool = not _has_clear_sightline(
				source_position + Vector3.UP * 1.2,
				projected + Vector3.UP * 1.25
			)
			var preferred_step: float = flashlight_retreat_distance * 0.85
			var score: float = separation_gain * 1.1 \
				- absf(distance_from_enemy - preferred_step) * 0.25 \
				- path_length * 0.04 \
				+ (2.0 if covered else 0.0) \
				+ randf_range(0.0, 0.15)
			if score > best_score:
				best_score = score
				best_destination = {"position": projected, "covered": covered, "score": score}
	return best_destination


func _flashlight_retreat_route_is_complete() -> bool:
	return bool(_enemy.call(&"has_reached_destination")) or bool(_enemy.call(&"has_failed_destination"))


func _is_flashlight_retreat_in_progress() -> bool:
	return _flashlight_retreat_remaining > 0.0 or _flashlight_retreat_route_pending


func _defer_investigation_destination(destination: Vector3) -> void:
	_flashlight_resume_investigation_pending = true
	_flashlight_resume_destination = destination
	_flashlight_has_resume_destination = true


func _finish_flashlight_reaction() -> void:
	if not _flashlight_reaction_active:
		return
	var was_retreat: bool = _flashlight_retreat_remaining > 0.0 or _flashlight_retreat_route_pending
	_flashlight_reaction_active = false
	_flashlight_retreat_remaining = 0.0
	if was_retreat and not _flashlight_retreat_route_pending:
		print("[AI] FLASHLIGHT: Recovery completed")
		print("[AI] FLASHLIGHT: Resuming %s behavior" % get_state_name())
	elif was_retreat:
		print("[AI] FLASHLIGHT: Retreat window ended - waiting for route resolution")
	else:
		print("[AI] FLASHLIGHT: Strong reaction ended")
	match _state:
		BehaviorState.PATROL:
			_cancel_stalking()
			_patrol_destination_active = false
			_active_patrol_point = null
		BehaviorState.CHASE:
			_has_chase_destination = false
		BehaviorState.INVESTIGATE:
			if _flashlight_retreat_route_pending:
				_flashlight_resume_investigation_pending = _investigation_active and _has_last_known_position
				if _flashlight_resume_investigation_pending and not _flashlight_has_resume_destination:
					_flashlight_resume_destination = _last_known_position
					_flashlight_has_resume_destination = true
			elif _investigation_active and _has_last_known_position:
				_enemy.call(&"move_to", _last_known_position, "INVESTIGATE:resume_after_flashlight")
		BehaviorState.SEARCH:
			if _search_moving_to_reposition:
				_search_moving_to_reposition = false
				_search_scan_state = _new_search_scan_state()
			if not _flashlight_retreat_route_pending:
				_enemy.call(&"stop_moving")
	if _observation_active:
		if was_retreat:
			_cancel_observation()
		else:
			_enemy.call(&"stop_moving")


func _play_flashlight_feedback_cue() -> void:
	if _flashlight_audio_player == null:
		var audio_stream := AudioStreamGenerator.new()
		audio_stream.mix_rate = 22050.0
		audio_stream.buffer_length = 0.35
		_flashlight_audio_player = AudioStreamPlayer3D.new()
		_flashlight_audio_player.name = "FlashlightReactionAudio"
		_flashlight_audio_player.stream = audio_stream
		_flashlight_audio_player.volume_db = -3.0
		_flashlight_audio_player.unit_size = 8.0
		_flashlight_audio_player.max_distance = 18.0
		_enemy.add_child(_flashlight_audio_player)
		_flashlight_audio_player.play()
		_flashlight_audio_playback = _flashlight_audio_player.get_stream_playback() as AudioStreamGeneratorPlayback
	if _flashlight_audio_playback == null:
		return

	var sample_rate: int = 22050
	var frame_count: int = 3308
	if _flashlight_audio_playback.get_frames_available() < frame_count:
		return
	var frames := PackedVector2Array()
	frames.resize(frame_count)
	for frame_index: int in range(frame_count):
		var time: float = float(frame_index) / float(sample_rate)
		var progress: float = float(frame_index) / float(frame_count)
		var envelope: float = exp(-time * 18.0) * (1.0 - progress * 0.35)
		var frequency: float = lerpf(620.0, 280.0, progress)
		var sample: float = sin(TAU * frequency * time) * envelope * 0.28
		frames[frame_index] = Vector2(sample, sample)
	_flashlight_audio_player.pitch_scale = randf_range(0.94, 1.04)
	_flashlight_audio_playback.push_buffer(frames)


func _trace(event: String) -> void:
	pass


## Human-readable console output for key AI events. Always prints.
func _log(message: String) -> void:
	print("[Enemy AI] %s" % message)


func _trace_context() -> String:
	var visible: String = "false"
	if is_instance_valid(_current_target) and _perception != null:
		visible = str(bool(_perception.call(&"is_target_in_line_of_sight", _current_target)))
	var nav_target: String = "unavailable"
	if _enemy != null:
		var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
		if navigation_agent != null:
			nav_target = str(navigation_agent.target_position)
	return "visible=%s last_known=%s enemy=%s nav_target=%s" % [visible, _last_known_position, _enemy.global_position if _enemy != null else Vector3.ZERO, nav_target]


func _set_behavior_state(next_state: BehaviorState, reason: String) -> void:
	var previous_state: BehaviorState = _state
	if _flashlight_patrol_break_remaining > 0.0 and next_state != BehaviorState.PATROL:
		_flashlight_patrol_break_remaining = 0.0
		_flashlight_patrol_break_target = null
		print("[AI] FLASHLIGHT: Patrol break interrupted - %s" % reason)
	if previous_state != next_state:
		if next_state != BehaviorState.PATROL:
			if _is_phase6b_stalk_mode():
				print("[AI] PHASE 6B: Operation interrupted - %s (%s)" % [
					BehaviorState.keys()[next_state],
					reason,
				])
			if next_state == BehaviorState.CHASE and _stalk_mode != StalkMode.NONE and not _is_phase6b_stalk_mode():
				print("[AI] CHASE: Stalking interrupted - player detected")
			_cancel_stalking()
		if next_state != BehaviorState.INVESTIGATE:
			_flashlight_resume_investigation_pending = false
			_flashlight_has_resume_destination = false
		_last_state_transition_reason = reason
		if next_state == BehaviorState.PATROL:
			_patrol_selection_reason = "state_entry:%s" % reason
			_patrol_wait_timer = 0.0
			_patrol_idle_route_elapsed = 0.0
			if not _is_flashlight_retreat_in_progress():
				_enemy.call(&"stop_moving")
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
	if previous_state != BehaviorState.CHASE and next_state == BehaviorState.CHASE:
		if (
			is_instance_valid(_current_target)
			and _current_target.is_in_group(&"player")
			and _current_target.has_method(&"on_enemy_active_chase_started")
		):
			_current_target.call_deferred(&"on_enemy_active_chase_started")
	if next_state != BehaviorState.INVESTIGATE:
		if next_state != BehaviorState.SEARCH:
			_active_investigation_tier = SoundTier.NONE
		_enemy.call(&"set_urgent_investigate_mode", false)


func _tick_patrol(delta: float) -> void:
	if _stalk_mode == StalkMode.WATCHING:
		_tick_stalking(delta)
		return
	if _is_phase6b_stalk_mode():
		_tick_stalking(delta)
		return
	if not patrol_enabled or _patrol_points.is_empty():
		return
	if _stalk_mode != StalkMode.NONE:
		_tick_stalking(delta)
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
		var reached_patrol_point: Node3D = _active_patrol_point
		var reached_observation_point: bool = (
			is_instance_valid(reached_patrol_point)
			and reached_patrol_point.is_in_group(PATROL_OBSERVATION_GROUP)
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
		if (
			_stalk_cooldown_remaining <= 0.0
			and _has_fresh_stalk_observation()
			and randf() < stalking_trail_follow_probability
		):
			var latest_observation: Dictionary = _stalk_observed_trail.back()
			var latest_observed_position: Vector3 = latest_observation["position"]
			if _begin_stalking(latest_observed_position, "recent_visual_trail"):
				return
		if reached_observation_point and randf() < observation_probability:
			_begin_observation()
		elif not is_instance_valid(reached_patrol_point):
			_patrol_wait_timer = 0.0
		else:
			# Step 3 — contextual wait time replaces the fixed patrol_wait_time.
			_patrol_wait_timer = _get_contextual_wait_time(reached_patrol_point)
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
		_patrol_idle_route_elapsed = 0.0
	else:
		var movement_active: bool = _enemy.has_method(&"has_active_movement") \
			and bool(_enemy.call(&"has_active_movement"))
		if movement_active:
			_patrol_idle_route_elapsed = 0.0
		else:
			_patrol_idle_route_elapsed += delta
			if _patrol_idle_route_elapsed >= 0.75:
				var idle_point_name: String = _active_patrol_point.name if is_instance_valid(_active_patrol_point) else "unknown"
				_trace("PATROL_ROUTE_RECOVERED reason=movement_became_idle point=%s idle_seconds=%.2f" % [idle_point_name, _patrol_idle_route_elapsed])
				_active_patrol_point = null
				_patrol_destination_active = false
				_patrol_idle_route_elapsed = 0.0
				_patrol_selection_reason = "patrol_route_became_idle"


func _tick_stalk_trail(delta: float) -> void:
	for index: int in range(_stalk_observed_trail.size() - 1, -1, -1):
		var observation: Dictionary = _stalk_observed_trail[index]
		var age: float = float(observation.get("age", 0.0)) + delta
		if age > STALK_TRAIL_MAX_AGE:
			_stalk_observed_trail.remove_at(index)
		else:
			observation["age"] = age
			_stalk_observed_trail[index] = observation


func _has_fresh_stalk_observation() -> bool:
	return not _stalk_observed_trail.is_empty()


func _record_stalk_observation(position: Vector3) -> void:
	if not position.is_finite():
		return
	if not _stalk_observed_trail.is_empty():
		var newest: Dictionary = _stalk_observed_trail.back()
		var newest_position: Vector3 = newest.get("position", Vector3.ZERO)
		if _horizontal_distance(newest_position, position) < 1.0:
			newest["age"] = 0.0
			_stalk_observed_trail[_stalk_observed_trail.size() - 1] = newest
			return
	var stored_position: Vector3 = position
	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent != null:
		var navigation_map: RID = navigation_agent.get_navigation_map()
		if navigation_map.is_valid() and NavigationServer3D.map_get_iteration_id(navigation_map) > 0:
			var projection: Dictionary = _get_closest_navigation_point(
				navigation_map,
				position,
				navigation_agent.navigation_layers
			)
			if not projection.is_empty() and float(projection["distance"]) <= 2.0:
				stored_position = projection["position"]
	_stalk_observed_trail.append({"position": stored_position, "age": 0.0})
	while _stalk_observed_trail.size() > STALK_TRAIL_HISTORY_SIZE:
		_stalk_observed_trail.pop_front()


func _begin_stalking(observed_position: Vector3, reason: String) -> bool:
	if _state != BehaviorState.PATROL or _stalk_cooldown_remaining > 0.0 or _stalk_observed_trail.is_empty():
		return false
	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent == null:
		return false
	var navigation_map: RID = navigation_agent.get_navigation_map()
	if not navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(navigation_map) == 0:
		return false
	var projection: Dictionary = _get_closest_navigation_point(
		navigation_map,
		observed_position,
		navigation_agent.navigation_layers
	)
	if projection.is_empty() or float(projection["distance"]) > 2.0:
		return false

	_stalk_target_position = projection["position"]
	_stalk_mode = StalkMode.OBSERVE
	_stalk_pause_remaining = randf_range(
		minf(stalking_pause_min, stalking_pause_max),
		maxf(stalking_pause_min, stalking_pause_max)
	)
	_stalk_travel_count = 0
	_stalk_failed_retries = 0
	_stalk_withdrawing = false
	_stalk_disappearance_attempted = false
	_patrol_destination_active = false
	_active_patrol_point = null
	_patrol_wait_timer = 0.0
	_cancel_observation()
	_enemy.call(&"stop_moving")
	print("[AI] STALKING: Entered stalking mode (%s)" % reason)
	print("[AI] STALKING: Observing player position")
	_trace("STALK_BEGIN reason=%s observed=%s pause=%.2f" % [reason, _stalk_target_position, _stalk_pause_remaining])
	return true


func _tick_stalking(delta: float) -> void:
	if _state != BehaviorState.PATROL or _flashlight_reaction_active:
		_cancel_stalking()
		return
	if _is_phase6b_stalk_mode():
		_tick_phase6b_disappearance(delta)
		return
	if _stalk_mode == StalkMode.WATCHING:
		_tick_watching(delta)
		return
	var visible_player: Dictionary = _get_visible_stalk_target()
	if not visible_player.is_empty():
		var visible_position: Vector3 = visible_player["position"]
		_record_stalk_observation(visible_position)
		_stalk_target_position = _to_navigation_point(visible_position, "stalking_visible_player")
		if _horizontal_distance(_enemy.global_position, _stalk_target_position) < _get_stalking_distance_bounds().x:
			if not _stalk_withdrawing:
				if _stalk_travel_count >= stalking_max_moves:
					_finish_stalking("player_approached_move_limit")
				else:
					_begin_stalk_withdrawal(visible_position)
			return
	if _stalk_mode == StalkMode.OBSERVE:
		_turn_toward_stalk_target(delta)
		_stalk_pause_remaining = maxf(0.0, _stalk_pause_remaining - delta)
		if _stalk_pause_remaining > 0.0:
			return
		if _stalk_travel_count >= stalking_max_moves:
			_finish_stalking("move_limit")
			return
		var destination_result: Dictionary = _pick_stalking_observation_destination()
		if destination_result.is_empty():
			_finish_stalking("no_reachable_observation_point")
			return
		_stalk_destination = destination_result["position"]
		_stalk_mode = StalkMode.TRAVEL
		_stalk_failed_retries = 0
		_enemy.call(&"move_to", _stalk_destination, "STALK:observed_trail")
		print("[AI] STALKING: Moving to observation point %s" % _stalk_destination)
		_trace("STALK_DESTINATION target=%s destination=%s score=%.3f" % [
			_stalk_target_position,
			_stalk_destination,
			float(destination_result.get("score", 0.0))
		])
		return

	if _stalk_mode != StalkMode.TRAVEL:
		return
	if bool(_enemy.call(&"has_reached_destination")):
		var reached_observation_destination: bool = not _stalk_withdrawing
		if reached_observation_destination:
			_remember_stalk_destination(_stalk_destination)
		_stalk_travel_count += 1
		_stalk_withdrawing = false
		_stalk_mode = StalkMode.OBSERVE
		_stalk_pause_remaining = randf_range(
			minf(stalking_pause_min, stalking_pause_max),
			maxf(stalking_pause_min, stalking_pause_max)
		)
		_enemy.call(&"stop_moving")
		print("[AI] STALKING: Observing player position")
		_trace("STALK_ARRIVED destination=%s move_count=%d" % [_stalk_destination, _stalk_travel_count])
		if reached_observation_destination and _try_begin_phase6b_disappearance():
			return
		if reached_observation_destination and randf() < watching_probability and _begin_watching():
			return
	elif bool(_enemy.call(&"has_failed_destination")):
		if not _stalk_withdrawing:
			_remember_stalk_destination(_stalk_destination)
		if not _stalk_withdrawing and _stalk_failed_retries < 1:
			_stalk_failed_retries += 1
			var retry_result: Dictionary = _pick_stalking_observation_destination()
			if not retry_result.is_empty():
				_stalk_destination = retry_result["position"]
				_enemy.call(&"move_to", _stalk_destination, "STALK:retry_observed_trail")
				_trace("STALK_RETRY destination=%s" % _stalk_destination)
				return
		_finish_stalking("destination_failed")


func _cache_phase6b_visuals(node: Node) -> void:
	var visual := node as GeometryInstance3D
	if visual != null:
		_phase6b_visuals.append(visual)
		_phase6b_original_transparencies.append(visual.transparency)
		_phase6b_original_shadow_settings.append(int(visual.cast_shadow))
	for child: Node in node.get_children():
		_cache_phase6b_visuals(child)


func _is_phase6b_stalk_mode() -> bool:
	return _stalk_mode in [StalkMode.DISAPPEARING, StalkMode.REPOSITIONING, StalkMode.REAPPEARING]


func _get_player_camera_context() -> Dictionary:
	var player_node: Node3D
	for candidate: Node in get_tree().get_nodes_in_group(&"player"):
		if candidate is Node3D and is_instance_valid(candidate):
			player_node = candidate as Node3D
			break
	if player_node == null:
		return {}
	var active_camera: Camera3D = get_viewport().get_camera_3d() as Camera3D
	if active_camera == null or not is_instance_valid(active_camera):
		return {}
	var camera_owner: Node = active_camera
	while camera_owner != null and camera_owner != player_node:
		camera_owner = camera_owner.get_parent()
	if camera_owner != player_node:
		return {}
	return {"player": player_node, "camera": active_camera}


func _get_enemy_visual_sample_points() -> Array[Vector3]:
	var center: Vector3 = (
		_enemy_body_shape.global_position
		if _enemy_body_shape != null
		else _enemy.global_position + Vector3.UP * 0.9
	)
	var sample_points: Array[Vector3] = [
		center - Vector3.UP * 0.55,
		center,
		center + Vector3.UP * 0.55,
	]
	return sample_points


func _is_player_observing_enemy(camera: Camera3D) -> bool:
	if camera == null or not is_instance_valid(camera):
		return false
	for sample_point: Vector3 in _get_enemy_visual_sample_points():
		if camera.is_position_in_frustum(sample_point) and _has_clear_sightline(camera.global_position, sample_point):
			return true
	return false


func _is_location_concealed_from_camera(camera: Camera3D, position: Vector3) -> bool:
	if camera == null or not is_instance_valid(camera):
		return false
	for height: float in [0.55, 1.0, 1.45]:
		if _has_clear_sightline(camera.global_position, position + Vector3.UP * height):
			return false
	return true


func _is_player_looking_toward_enemy(camera: Camera3D) -> bool:
	if camera == null or not is_instance_valid(camera):
		return false
	var offset: Vector3 = _enemy.global_position - camera.global_position
	var distance: float = offset.length()
	if distance <= 0.001 or distance > disappearance_max_navigation_distance + 4.0:
		return false
	var camera_forward: Vector3 = -camera.global_transform.basis.z.normalized()
	return camera_forward.dot(offset / distance) >= cos(deg_to_rad(30.0))


func _is_player_approaching_enemy(player_node: Node3D) -> bool:
	if not player_node is CharacterBody3D:
		return false
	var player_body := player_node as CharacterBody3D
	var horizontal_velocity := Vector3(player_body.velocity.x, 0.0, player_body.velocity.z)
	if horizontal_velocity.length() < 0.25:
		return false
	var toward_enemy := _enemy.global_position - player_node.global_position
	toward_enemy.y = 0.0
	return toward_enemy.length_squared() > 0.001 and horizontal_velocity.normalized().dot(toward_enemy.normalized()) > 0.55


func _is_destination_inside_active_flashlight(player_node: Node3D, position: Vector3) -> bool:
	if not player_node.has_method(&"is_flashlight_on") or not bool(player_node.call(&"is_flashlight_on")):
		return false
	if not player_node.has_method(&"get_flashlight_light"):
		return false
	var beam := player_node.call(&"get_flashlight_light") as SpotLight3D
	if beam == null or not is_instance_valid(beam) or not beam.is_visible_in_tree() or beam.light_energy <= 0.0:
		return false
	var target: Vector3 = position + Vector3.UP * 1.0
	var offset: Vector3 = target - beam.global_position
	var distance: float = offset.length()
	if distance <= 0.001 or distance >= beam.spot_range:
		return false
	var forward: Vector3 = -beam.global_transform.basis.z.normalized()
	if forward.dot(offset / distance) < cos(deg_to_rad(beam.spot_angle * 0.5)):
		return false
	return _has_clear_sightline(beam.global_position, target)


func _try_begin_phase6b_disappearance() -> bool:
	if _stalk_disappearance_attempted:
		return false
	_stalk_disappearance_attempted = true
	print("[AI] DISAPPEAR: Attempt started")
	if (
		_state != BehaviorState.PATROL
		or _stalk_mode != StalkMode.OBSERVE
		or _stalk_withdrawing
		or _flashlight_reaction_active
	):
		print("[AI] DISAPPEAR: Eligibility rejected - stalking conditions changed")
		return false
	if _disappearance_cooldown_remaining > 0.0:
		print("[AI] DISAPPEAR: Eligibility rejected - cooldown active")
		return false
	var player_context: Dictionary = _get_player_camera_context()
	if player_context.is_empty():
		print("[AI] DISAPPEAR: Eligibility rejected - player camera unavailable")
		return false
	var player_node: Node3D = player_context["player"]
	var camera: Camera3D = player_context["camera"]
	if _horizontal_distance(player_node.global_position, _enemy.global_position) < disappearance_min_player_separation:
		print("[AI] DISAPPEAR: Eligibility rejected - player is too close")
		return false
	if (
		_is_player_observing_enemy(camera)
		or _is_player_looking_toward_enemy(camera)
		or _is_player_approaching_enemy(player_node)
	):
		print("[AI] DISAPPEAR: Eligibility rejected - player is watching or approaching")
		return false
	if not _is_location_concealed_from_camera(camera, _enemy.global_position):
		print("[AI] DISAPPEAR: Eligibility rejected - no environmental concealment")
		return false
	_disappearance_cooldown_remaining = disappearance_cooldown
	if randf() >= disappearance_probability:
		print("[AI] DISAPPEAR: Eligibility rejected - chance roll declined")
		return false
	var destination_result: Dictionary = _pick_stalking_observation_destination(true)
	if destination_result.is_empty():
		print("[AI] REPOSITION: Navigation validation failed - no fair reachable destination")
		return false
	print("[AI] REPOSITION: Navigation validated")
	_phase6b_destination = destination_result["position"]
	_stalk_destination = _phase6b_destination
	_stalk_mode = StalkMode.DISAPPEARING
	_phase6b_transition_elapsed = 0.0
	_phase6b_relocation_elapsed = 0.0
	_phase6b_reappearance_delay_remaining = disappearance_reappearance_delay
	_phase6b_visibility_check_remaining = PHASE6B_VISIBILITY_CHECK_INTERVAL
	_phase6b_fade_in_started = false
	_phase6b_visible_again_reported = false
	_enemy.call(&"stop_moving")
	print("[AI] DISAPPEAR: Eligibility accepted")
	print("[AI] REPOSITION: Destination selected: %s" % _phase6b_destination)
	print("[AI] DISAPPEAR: Fade-out started")
	_trace("PHASE6B_DISAPPEAR_START destination=%s score=%.3f" % [
		_phase6b_destination,
		float(destination_result.get("score", 0.0)),
	])
	return true


func _tick_phase6b_disappearance(delta: float) -> void:
	_phase6b_relocation_elapsed += delta
	if _phase6b_relocation_elapsed >= disappearance_relocation_timeout:
		_abort_phase6b_disappearance("relocation timeout")
		return
	_phase6b_visibility_check_remaining -= delta
	var reappearance_is_still_hidden: bool = (
		_stalk_mode != StalkMode.REAPPEARING
		or _phase6b_reappearance_delay_remaining > 0.0
	)
	if _phase6b_visibility_check_remaining <= 0.0 and reappearance_is_still_hidden:
		_phase6b_visibility_check_remaining = PHASE6B_VISIBILITY_CHECK_INTERVAL
		var player_context: Dictionary = _get_player_camera_context()
		if player_context.is_empty():
			_abort_phase6b_disappearance("player camera unavailable")
			return
		var player_node: Node3D = player_context["player"]
		var camera: Camera3D = player_context["camera"]
		if (
			_horizontal_distance(player_node.global_position, _enemy.global_position) < disappearance_min_player_separation
			or _is_player_observing_enemy(camera)
			or _is_player_looking_toward_enemy(camera)
			or _is_player_approaching_enemy(player_node)
		):
			_abort_phase6b_disappearance("player regained interest")
			return

	match _stalk_mode:
		StalkMode.DISAPPEARING:
			_phase6b_transition_elapsed += delta
			var fade_out_progress: float = clampf(_phase6b_transition_elapsed / disappearance_fade_duration, 0.0, 1.0)
			_set_phase6b_visual_fade(_ease_phase6b_fade(fade_out_progress))
			if fade_out_progress >= 1.0:
				_set_phase6b_shadows_hidden(true)
				_stalk_mode = StalkMode.REPOSITIONING
				_phase6b_transition_elapsed = 0.0
				print("[AI] DISAPPEAR: Enemy disappeared")
				_enemy.call(&"move_to", _phase6b_destination, "STALK:phase6b_reposition")
				print("[AI] REPOSITION: Movement started to %s" % _phase6b_destination)
		StalkMode.REPOSITIONING:
			if bool(_enemy.call(&"has_failed_destination")):
				_abort_phase6b_disappearance("navigation destination failed")
				return
			if bool(_enemy.call(&"has_reached_destination")):
				_enemy.call(&"stop_moving")
				var player_context: Dictionary = _get_player_camera_context()
				if player_context.is_empty() or not _is_location_concealed_from_camera(
					player_context["camera"],
					_phase6b_destination
				):
					_abort_phase6b_disappearance("destination is no longer concealed")
					return
				_remember_stalk_destination(_phase6b_destination)
				_stalk_travel_count += 1
				_stalk_mode = StalkMode.REAPPEARING
				_phase6b_transition_elapsed = 0.0
				_phase6b_reappearance_delay_remaining = disappearance_reappearance_delay
				_phase6b_fade_in_start_amount = 1.0
				_phase6b_fade_in_started = false
				_phase6b_visible_again_reported = false
				print("[AI] REPOSITION: Movement completed at %s" % _phase6b_destination)
				print("[AI] REAPPEAR: Transition started")
				_play_phase6b_reposition_clue()
		StalkMode.REAPPEARING:
			if _phase6b_reappearance_delay_remaining > 0.0:
				_phase6b_reappearance_delay_remaining = maxf(
					0.0,
					_phase6b_reappearance_delay_remaining - delta
				)
				return
			if not _phase6b_fade_in_started:
				_phase6b_fade_in_started = true
				print("[AI] REAPPEAR: Fade-in started")
			_phase6b_transition_elapsed += delta
			var fade_in_progress: float = clampf(_phase6b_transition_elapsed / disappearance_fade_duration, 0.0, 1.0)
			if fade_in_progress >= 0.35:
				_set_phase6b_shadows_hidden(false)
			_set_phase6b_visual_fade(lerpf(
				_phase6b_fade_in_start_amount,
				0.0,
				_ease_phase6b_fade(fade_in_progress)
			))
			if fade_in_progress >= 0.35 and not _phase6b_visible_again_reported:
				_phase6b_visible_again_reported = true
				print("[AI] REAPPEAR: Enemy visible again")
			if fade_in_progress >= 1.0:
				_stalk_destination = _phase6b_destination
				_restore_phase6b_visuals()
				_stalk_mode = StalkMode.OBSERVE
				_stalk_pause_remaining = randf_range(
					minf(stalking_pause_min, stalking_pause_max),
					maxf(stalking_pause_min, stalking_pause_max)
				)
				_phase6b_destination = Vector3.ZERO
				_phase6b_relocation_elapsed = 0.0
				_stalk_disappearance_attempted = true
				print("[AI] REAPPEAR: Completed - stalking resumed")
				_trace("PHASE6B_REAPPEAR_COMPLETE position=%s" % _enemy.global_position)


func _ease_phase6b_fade(value: float) -> float:
	return value * value * (3.0 - 2.0 * value)


func _play_phase6b_reposition_clue() -> void:
	if _phase6b_clue_player == null or _phase6b_clue_player.stream == null or randf() >= 0.25:
		return
	_phase6b_clue_player.pitch_scale = randf_range(0.9, 1.05)
	_phase6b_clue_player.play()
	print("[AI] REAPPEAR: Played a restrained movement clue")


func _set_phase6b_visual_fade(amount: float) -> void:
	for index: int in range(_phase6b_visuals.size()):
		var visual: GeometryInstance3D = _phase6b_visuals[index]
		if not is_instance_valid(visual):
			continue
		visual.transparency = lerpf(_phase6b_original_transparencies[index], 1.0, clampf(amount, 0.0, 1.0))


func _set_phase6b_shadows_hidden(hidden: bool) -> void:
	if _phase6b_shadows_are_hidden == hidden:
		return
	for index: int in range(_phase6b_visuals.size()):
		var visual: GeometryInstance3D = _phase6b_visuals[index]
		if not is_instance_valid(visual):
			continue
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if hidden else _phase6b_original_shadow_settings[index]
	_phase6b_shadows_are_hidden = hidden


func _restore_phase6b_visuals() -> void:
	for index: int in range(_phase6b_visuals.size()):
		var visual: GeometryInstance3D = _phase6b_visuals[index]
		if not is_instance_valid(visual):
			continue
		visual.transparency = _phase6b_original_transparencies[index]
		visual.cast_shadow = _phase6b_original_shadow_settings[index]
	_phase6b_shadows_are_hidden = false
	_phase6b_destination = Vector3.ZERO
	_phase6b_transition_elapsed = 0.0
	_phase6b_relocation_elapsed = 0.0
	_phase6b_reappearance_delay_remaining = 0.0
	_phase6b_visibility_check_remaining = 0.0
	_phase6b_fade_in_start_amount = 1.0


func _abort_phase6b_disappearance(reason: String) -> void:
	print("[AI] PHASE 6B: Operation interrupted - %s" % reason)
	if _stalk_mode == StalkMode.REPOSITIONING:
		print("[AI] REPOSITION: Movement aborted - %s" % reason)
	if _enemy != null:
		_enemy.call(&"stop_moving")
	_phase6b_fade_in_start_amount = _get_phase6b_visual_fade_amount()
	_phase6b_destination = _enemy.global_position
	_stalk_destination = _phase6b_destination
	_phase6b_transition_elapsed = 0.0
	_phase6b_relocation_elapsed = 0.0
	_phase6b_reappearance_delay_remaining = 0.0
	_phase6b_visibility_check_remaining = 0.0
	_phase6b_fade_in_started = false
	_phase6b_visible_again_reported = false
	_stalk_mode = StalkMode.REAPPEARING
	_stalk_pause_remaining = 0.0
	print("[AI] REAPPEAR: Transition started - safely restoring visibility")
	_trace("PHASE6B_ABORT reason=%s position=%s" % [reason, _enemy.global_position])


func _get_phase6b_visual_fade_amount() -> float:
	for index: int in range(_phase6b_visuals.size()):
		var visual: GeometryInstance3D = _phase6b_visuals[index]
		if not is_instance_valid(visual):
			continue
		var transparency_range: float = 1.0 - _phase6b_original_transparencies[index]
		if transparency_range <= 0.001:
			return 0.0
		return clampf(
			(visual.transparency - _phase6b_original_transparencies[index]) / transparency_range,
			0.0,
			1.0
		)
	return 0.0


func _begin_watching() -> bool:
	if (
		_state != BehaviorState.PATROL
		or not chase_enabled
		or _watching_cooldown_remaining > 0.0
	):
		return false
	var player_node: Node3D
	for candidate: Node in get_tree().get_nodes_in_group(&"player"):
		if candidate is Node3D and is_instance_valid(candidate):
			player_node = candidate as Node3D
			break
	if player_node == null:
		return false
	var active_camera: Camera3D = get_viewport().get_camera_3d() as Camera3D
	if active_camera == null or not is_instance_valid(active_camera):
		return false
	var camera_owner: Node = active_camera
	while camera_owner != null and camera_owner != player_node:
		camera_owner = camera_owner.get_parent()
	if camera_owner != player_node:
		return false

	_watching_player = player_node
	_watching_camera = active_camera
	_watching_timeout_remaining = watching_timeout
	_watching_gaze_check_remaining = 0.0
	_watching_gaze_sample_elapsed = 0.0
	_watching_gaze_duration_accumulated = 0.0
	_stalk_mode = StalkMode.WATCHING
	_enemy.call(&"stop_moving")
	print("[AI] STALKING: Entered watching mode")
	return true


func _tick_watching(delta: float) -> void:
	if not is_instance_valid(_watching_player) or not is_instance_valid(_watching_camera):
		_finish_watching_timeout()
		return
	var visible_player: Dictionary = _get_visible_stalk_target()
	if not visible_player.is_empty():
		var visible_position: Vector3 = visible_player["position"]
		if _horizontal_distance(_enemy.global_position, visible_position) < _get_stalking_distance_bounds().x:
			_interrupt_watching_for_close_approach(visible_position)
			return
	elif _horizontal_distance(_enemy.global_position, _watching_player.global_position) <= WATCHING_CLOSE_CONTACT_DISTANCE:
		# Physical near-contact is the only fallback that reads the player's live
		# transform; it triggers an evasive withdrawal and never updates chase memory.
		_interrupt_watching_for_close_approach(_watching_player.global_position)
		return
	# Keep facing only the last location Perception legitimately observed.
	# Target observation signals may update this cached point while visible.
	_turn_toward_stalk_target(delta)
	_watching_timeout_remaining = maxf(0.0, _watching_timeout_remaining - delta)
	_watching_gaze_check_remaining -= delta
	if _is_player_inside_gaze_cone():
		_watching_gaze_sample_elapsed += delta
	else:
		_watching_gaze_sample_elapsed = 0.0
		_watching_gaze_duration_accumulated = 0.0
	if _watching_gaze_check_remaining <= 0.0:
		_watching_gaze_check_remaining = WATCHING_GAZE_CHECK_INTERVAL
		var sample_elapsed: float = _watching_gaze_sample_elapsed
		_watching_gaze_sample_elapsed = 0.0
		if _is_player_gazing_at_enemy():
			_watching_gaze_duration_accumulated += sample_elapsed
			if _watching_gaze_duration_accumulated >= watching_gaze_duration:
				_trigger_watching_chase()
				return
		else:
			_watching_gaze_duration_accumulated = 0.0
	if _watching_timeout_remaining <= 0.0:
		_finish_watching_timeout()


func _is_player_gazing_at_enemy() -> bool:
	if _enemy == null or _watching_camera == null or _enemy.get_world_3d() == null:
		return false
	if not _is_player_inside_gaze_cone():
		return false
	var enemy_aim_point: Vector3 = _get_watching_enemy_aim_point()
	var camera_position: Vector3 = _watching_camera.global_position
	return _has_clear_sightline(camera_position, enemy_aim_point)


func _interrupt_watching_for_close_approach(source_position: Vector3) -> void:
	_end_watching_encounter()
	_stalk_mode = StalkMode.OBSERVE
	_stalk_pause_remaining = 0.0
	print("[AI] STALKING: Close approach ended watching")
	_begin_stalk_withdrawal(source_position)


func _is_player_inside_gaze_cone() -> bool:
	if _enemy == null or _watching_camera == null:
		return false
	var to_enemy: Vector3 = _get_watching_enemy_aim_point() - _watching_camera.global_position
	var distance: float = to_enemy.length()
	if distance <= 0.001 or distance > watching_max_detection_distance:
		return false
	var camera_forward: Vector3 = -_watching_camera.global_transform.basis.z.normalized()
	var minimum_dot: float = cos(deg_to_rad(watching_view_cone_half_angle_degrees))
	return camera_forward.dot(to_enemy / distance) >= minimum_dot


func _get_watching_enemy_aim_point() -> Vector3:
	if _enemy_body_shape != null:
		return _enemy_body_shape.global_position
	return _enemy.global_position + Vector3.UP * 0.9


func _trigger_watching_chase() -> void:
	var target: Node3D = _watching_player
	if not is_instance_valid(target):
		_finish_watching_timeout()
		return
	var remembered_position: Vector3 = _stalk_target_position
	if (
		_perception != null
		and _perception.has_method(&"is_target_in_line_of_sight")
		and bool(_perception.call(&"is_target_in_line_of_sight", target))
		and _perception.has_method(&"get_last_visible_position")
	):
		remembered_position = _perception.call(&"get_last_visible_position", target)
	print("[AI] STALKING: Player gaze detected")
	print("[AI] CHASE: Watching interrupted - player looked at enemy")
	_cancel_stalking()
	_start_chase_from_confirmed_target(target, remembered_position)


func _finish_watching_timeout() -> void:
	var target: Node3D = _watching_player
	var target_still_visibly_confirmed: bool = (
		is_instance_valid(target)
		and _perception != null
		and _perception.has_method(&"is_target_visible")
		and bool(_perception.call(&"is_target_visible", target))
	)
	_end_watching_encounter()
	_stalk_mode = StalkMode.OBSERVE
	_stalk_pause_remaining = 0.0
	print("[AI] STALKING: Watching ended - timeout")
	if target_still_visibly_confirmed:
		# A confirmed enemy sighting resumes the ordinary detection path once the
		# temporary WATCHING exception has ended.
		var last_visible_position: Vector3 = _perception.call(&"get_last_visible_position", target)
		_start_chase_from_confirmed_target(target, last_visible_position)


func _clear_watching_data() -> void:
	_watching_player = null
	_watching_camera = null
	_watching_timeout_remaining = 0.0
	_watching_gaze_check_remaining = 0.0
	_watching_gaze_sample_elapsed = 0.0
	_watching_gaze_duration_accumulated = 0.0


func _end_watching_encounter() -> void:
	_watching_cooldown_remaining = watching_cooldown
	_clear_watching_data()


func _get_visible_stalk_target() -> Dictionary:
	if _perception == null or not _perception.has_method(&"is_target_in_line_of_sight"):
		return {}
	for player_node: Node in get_tree().get_nodes_in_group(&"player"):
		if not is_instance_valid(player_node) or not (player_node is Node3D):
			continue
		if bool(_perception.call(&"is_target_in_line_of_sight", player_node)):
			var visible_position: Vector3 = _perception.call(&"get_target_aim_point", player_node)
			return {"position": visible_position}
	return {}


func _begin_stalk_withdrawal(source_position: Vector3) -> void:
	var destination_result: Dictionary = _get_flashlight_retreat_destination(source_position)
	if destination_result.is_empty():
		_finish_stalking("player_approached_no_safe_route")
		return
	_stalk_destination = destination_result["position"]
	_stalk_target_position = _to_navigation_point(source_position, "stalking_withdrawal")
	_stalk_mode = StalkMode.TRAVEL
	_stalk_withdrawing = true
	_remember_retreat_destination(_stalk_destination)
	_remember_stalk_destination(_stalk_destination)
	_enemy.call(&"move_to", _stalk_destination, "STALK:withdraw_from_player")
	_trace("STALK_WITHDRAW destination=%s source=%s" % [_stalk_destination, source_position])


func _pick_stalking_observation_destination(reposition_for_disappearance: bool = false) -> Dictionary:
	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent == null:
		return {}
	var navigation_map: RID = navigation_agent.get_navigation_map()
	if not navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(navigation_map) == 0:
		return {}
	var relocation_player: Node3D
	var relocation_camera: Camera3D
	if reposition_for_disappearance:
		var player_context: Dictionary = _get_player_camera_context()
		if player_context.is_empty():
			return {}
		relocation_player = player_context["player"]
		relocation_camera = player_context["camera"]

	var candidates: Array[Dictionary] = []
	for point: Node3D in _patrol_points:
		if not is_instance_valid(point) or not point.is_in_group(PATROL_OBSERVATION_GROUP):
			continue
		candidates.append({
			"position": point.global_position,
			"anchor": _stalk_target_position,
			"age": 0.0,
			"authored_observation": true,
		})

	var observed_sources: Array[Dictionary] = []
	var stalking_distance_bounds: Vector2 = _get_stalking_distance_bounds()
	var first_source_index: int = maxi(0, _stalk_observed_trail.size() - STALK_MAX_TRAIL_SOURCES)
	for source_index: int in range(_stalk_observed_trail.size() - 1, first_source_index - 1, -1):
		observed_sources.append(_stalk_observed_trail[source_index])
	if _has_recent_visual_memory():
		var already_in_trail: bool = false
		for source: Dictionary in observed_sources:
			if _horizontal_distance(source.get("position", Vector3.ZERO), _last_known_position) < 1.0:
				already_in_trail = true
				break
		if not already_in_trail:
			observed_sources.append({"position": _last_known_position, "age": _memory_age})
	var ring_distances: Array[float] = [
		lerpf(stalking_distance_bounds.x, stalking_distance_bounds.y, 0.35),
		lerpf(stalking_distance_bounds.x, stalking_distance_bounds.y, 0.7),
	]
	for source: Dictionary in observed_sources:
		var anchor: Vector3 = source.get("position", Vector3.ZERO)
		var age: float = float(source.get("age", 0.0))
		if age >= 2.0 and _horizontal_distance(anchor, _stalk_target_position) >= stalking_distance_bounds.x:
			candidates.append({
				"position": anchor,
				"anchor": _stalk_target_position,
				"age": age,
				"authored_observation": false,
				"previously_occupied": true,
			})
		var angle_offset: float = randf_range(0.0, TAU)
		for ring_distance: float in ring_distances:
			for direction_index: int in range(4):
				if candidates.size() >= STALK_MAX_CANDIDATES:
					break
				var angle: float = angle_offset + TAU * float(direction_index) / 4.0
				var offset: Vector3 = Vector3(cos(angle), 0.0, sin(angle)) * ring_distance
				candidates.append({
					"position": anchor + offset,
					"anchor": anchor,
					"age": age,
					"authored_observation": false,
				})
		if candidates.size() >= STALK_MAX_CANDIDATES:
			break

	var best_result: Dictionary = {}
	var best_score: float = -INF
	var path_checks: int = 0
	var checked_positions: Array[Vector3] = []
	for candidate_data: Dictionary in candidates:
		var candidate: Vector3 = candidate_data["position"]
		var anchor: Vector3 = candidate_data["anchor"]
		var player_separation: float = _horizontal_distance(candidate, anchor)
		var previously_occupied: bool = bool(candidate_data.get("previously_occupied", false))
		if player_separation < stalking_distance_bounds.x:
			continue
		if not previously_occupied and player_separation > stalking_distance_bounds.y:
			continue
		var projection: Dictionary = _get_closest_navigation_point(
			navigation_map,
			candidate,
			navigation_agent.navigation_layers
		)
		if projection.is_empty() or float(projection["distance"]) > MAX_NAV_DESTINATION_SNAP_DISTANCE:
			continue
		var projected: Vector3 = projection["position"]
		if _horizontal_distance(_enemy.global_position, projected) < 2.0:
			continue
		if _is_recent_stalk_destination(projected):
			continue
		if reposition_for_disappearance:
			# Live player position is used only to reject unfair proximity, never as a destination anchor or score target.
			if _horizontal_distance(relocation_player.global_position, projected) < disappearance_min_player_separation:
				continue
			if not _is_location_concealed_from_camera(relocation_camera, projected):
				continue
			if _is_destination_inside_active_flashlight(relocation_player, projected):
				continue
		var duplicate_candidate: bool = false
		for checked_position: Vector3 in checked_positions:
			if _horizontal_distance(checked_position, projected) < 1.25:
				duplicate_candidate = true
				break
		if duplicate_candidate:
			continue
		checked_positions.append(projected)
		if path_checks >= 16:
			continue
		path_checks += 1
		var path: PackedVector3Array = NavigationServer3D.map_get_path(
			navigation_map,
			_enemy.global_position,
			projected,
			true,
			navigation_agent.navigation_layers
		)
		if path.size() < 2 \
			or path[0].distance_to(_enemy.global_position) > STALK_PATH_ENDPOINT_TOLERANCE \
			or path[path.size() - 1].distance_to(projected) > STALK_PATH_ENDPOINT_TOLERANCE:
			continue
		var sightline_quality: float = _get_stalk_sightline_quality(projected, anchor)
		var authored_bonus: float = 1.15 if bool(candidate_data["authored_observation"]) else 0.0
		var desired_separation: float = lerpf(stalking_distance_bounds.x, stalking_distance_bounds.y, 0.45)
		var path_length: float = _navigation_path_length(path)
		if reposition_for_disappearance and path_length > disappearance_max_navigation_distance:
			continue
		var score: float = authored_bonus + sightline_quality \
			- absf(player_separation - desired_separation) * 0.65 \
			- _horizontal_distance(_enemy.global_position, projected) * 0.08 \
			- path_length * 0.035 \
			- float(candidate_data["age"]) * 0.01 \
			+ randf_range(0.0, 0.12)
		if score > best_score:
			best_score = score
			best_result = {"position": projected, "score": score, "sightline_quality": sightline_quality}
	return best_result


func _get_stalking_distance_bounds() -> Vector2:
	return Vector2(
		minf(stalking_min_player_distance, stalking_max_player_distance),
		maxf(stalking_min_player_distance, stalking_max_player_distance)
	)


func _get_stalk_sightline_quality(observer_position: Vector3, target_position: Vector3) -> float:
	var observer_eye: Vector3 = observer_position + Vector3.UP * 1.4
	var target_aim: Vector3 = target_position + Vector3.UP * 0.8
	if _has_clear_sightline(observer_eye, target_aim):
		return 1.0
	var toward_target: Vector3 = target_position - observer_position
	toward_target.y = 0.0
	if toward_target.length_squared() <= 0.001:
		return 0.0
	toward_target = toward_target.normalized()
	var side_offset: Vector3 = Vector3(-toward_target.z, 0.0, toward_target.x) * 0.45
	if (
		_has_clear_sightline(observer_eye + side_offset, target_aim)
		or _has_clear_sightline(observer_eye - side_offset, target_aim)
	):
		return 1.2
	return -0.35


func _has_recent_visual_memory() -> bool:
	if not _has_last_known_position or _memory_confidence <= memory_expiration_threshold:
		return false
	return _memory_source_type in [
		"target_detected",
		"target_lost",
		"suspicious_glimpse",
		"target_invalid_during_chase",
		"sight_loss_grace_expired",
	]


func _turn_toward_stalk_target(delta: float) -> void:
	var direction: Vector3 = _stalk_target_position - _enemy.global_position
	direction.y = 0.0
	if direction.length_squared() <= 0.001:
		return
	var target_yaw: float = atan2(-direction.x, -direction.z)
	var yaw_difference: float = wrapf(target_yaw - _enemy.rotation.y, -PI, PI)
	var turn_step: float = minf(absf(yaw_difference), deg_to_rad(search_turn_speed_degrees) * delta)
	_enemy.rotation.y += signf(yaw_difference) * turn_step


func _finish_stalking(reason: String) -> void:
	if _stalk_mode == StalkMode.NONE:
		return
	if _is_phase6b_stalk_mode():
		_enemy.call(&"stop_moving")
		_restore_phase6b_visuals()
	print("[AI] STALKING: Resuming normal patrol (%s)" % reason)
	_trace("STALK_END reason=%s moves=%d" % [reason, _stalk_travel_count])
	if _stalk_mode == StalkMode.WATCHING:
		_end_watching_encounter()
	else:
		_clear_watching_data()
	_stalk_mode = StalkMode.NONE
	_stalk_target_position = Vector3.ZERO
	_stalk_destination = Vector3.ZERO
	_stalk_pause_remaining = 0.0
	_stalk_travel_count = 0
	_stalk_failed_retries = 0
	_stalk_withdrawing = false
	_stalk_disappearance_attempted = false
	_stalk_cooldown_remaining = stalking_cooldown


func _cancel_stalking() -> void:
	if _stalk_mode != StalkMode.NONE:
		if _is_phase6b_stalk_mode():
			_enemy.call(&"stop_moving")
			_restore_phase6b_visuals()
		if _stalk_mode == StalkMode.WATCHING:
			_end_watching_encounter()
		else:
			_clear_watching_data()
		_stalk_mode = StalkMode.NONE
		_stalk_target_position = Vector3.ZERO
		_stalk_destination = Vector3.ZERO
		_stalk_pause_remaining = 0.0
		_stalk_travel_count = 0
		_stalk_failed_retries = 0
		_stalk_withdrawing = false
		_stalk_disappearance_attempted = false
		_stalk_cooldown_remaining = maxf(_stalk_cooldown_remaining, stalking_cooldown * 0.5)


func _remember_stalk_destination(position: Vector3) -> void:
	_stalk_recent_destinations.append(position)
	while _stalk_recent_destinations.size() > STALK_DESTINATION_HISTORY_SIZE:
		_stalk_recent_destinations.pop_front()


func _is_recent_stalk_destination(position: Vector3) -> bool:
	for recent_position: Vector3 in _stalk_recent_destinations:
		if _horizontal_distance(recent_position, position) < STALK_RECENT_DESTINATION_DISTANCE:
			return true
	return false


func _remember_retreat_destination(position: Vector3) -> void:
	_retreat_recent_destinations.append(position)
	while _retreat_recent_destinations.size() > STALK_DESTINATION_HISTORY_SIZE:
		_retreat_recent_destinations.pop_front()


func _is_recent_retreat_destination(position: Vector3) -> bool:
	for recent_position: Vector3 in _retreat_recent_destinations:
		if _horizontal_distance(recent_position, position) < STALK_RECENT_DESTINATION_DISTANCE:
			return true
	return false


func _navigation_path_length(path: PackedVector3Array) -> float:
	var path_length: float = 0.0
	for index: int in range(1, path.size()):
		path_length += path[index - 1].distance_to(path[index])
	return path_length


func _has_clear_sightline(ray_from: Vector3, ray_to: Vector3) -> bool:
	var mask: int = 1
	if _perception != null:
		mask = int(_perception.get("obstruction_collision_mask"))
	var excluded_rids: Array[RID] = []
	if _enemy is CollisionObject3D:
		excluded_rids.append(_enemy.get_rid())
	for player_node: Node in get_tree().get_nodes_in_group(&"player"):
		if player_node is CollisionObject3D and player_node.global_position.distance_to(ray_from) <= 1.5:
			excluded_rids.append((player_node as CollisionObject3D).get_rid())
	var query := PhysicsRayQueryParameters3D.create(ray_from, ray_to, mask, excluded_rids)
	var hit: Dictionary = _enemy.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return true
	var collider: Object = hit.get("collider")
	if collider == _enemy:
		return true
	if collider is Node and (collider as Node).is_in_group(&"player"):
		return true
	return false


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
	if not bool(_perception.call(&"is_target_in_line_of_sight", _current_target)):
		_hide_prediction_debug()
		# A chase target can briefly regain geometric visibility before awareness
		# reaches 100%. If it hides again, discard those partial-reacquisition samples.
		if not _chase_position_samples.is_empty():
			_search_last_observed_direction = _chase_estimated_direction
			_search_last_observed_direction.y = 0.0
			if _search_last_observed_direction.length_squared() > 0.001:
				_search_last_observed_direction = _search_last_observed_direction.normalized()
			_clear_chase_position_history()
			_has_chase_prediction_destination = false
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
	_record_stalk_observation(target_aim_point)
	var target_position: Vector3 = _to_navigation_point(target_aim_point, "chase_visible_player")
	var prediction_retracted: bool = false
	if _record_visible_chase_sample(target_aim_point):
		var had_prediction_destination: bool = _has_chase_prediction_destination
		var previous_prediction_destination: Vector3 = _chase_prediction_destination
		_chase_prediction_destination = target_position
		_has_chase_prediction_destination = true
		var predicted_destination: Vector3 = _get_validated_chase_prediction(target_aim_point, target_position)
		if predicted_destination != target_position:
			_chase_prediction_destination = predicted_destination
			_trace("CHASE_PREDICTION_ACCEPTED observed=%s predicted=%s speed=%.2f confidence=%.2f" % [target_position, predicted_destination, _chase_estimated_speed, _chase_prediction_confidence])
		else:
			prediction_retracted = had_prediction_destination and _horizontal_distance(previous_prediction_destination, target_position) >= 0.2
			if _chase_estimated_speed >= chase_prediction_min_speed:
				_trace("CHASE_PREDICTION_REJECTED observed=%s speed=%.2f confidence=%.2f" % [target_position, _chase_estimated_speed, _chase_prediction_confidence])
	_set_last_known_memory(target_position, 1.0, "chase_visible_player")
	_update_prediction_debug(target_aim_point, _chase_prediction_destination, _horizontal_distance(target_position, _chase_prediction_destination) > 0.01)
	var chase_destination: Vector3 = _chase_prediction_destination if _has_chase_prediction_destination else target_position
	if prediction_retracted or not _has_chase_destination or _horizontal_distance(chase_destination, _last_chase_destination) >= chase_repath_distance:
		_enemy.call(&"move_to", chase_destination, "CHASE:_tick_chase_visible_player")
		_last_chase_destination = chase_destination
		_has_chase_destination = true


func _create_prediction_debug_nodes() -> void:
	if is_instance_valid(_prediction_debug_root):
		return
	if not is_instance_valid(_enemy) or not _enemy.is_inside_tree():
		return
	_prediction_debug_root = Node3D.new()
	_prediction_debug_root.name = "ChasePredictionDebug"
	_prediction_debug_root.top_level = true
	_enemy.add_child(_prediction_debug_root)
	_prediction_debug_observed = _create_prediction_debug_sphere(Color.GREEN)
	_prediction_debug_predicted = _create_prediction_debug_sphere(Color.BLUE)
	var line_mesh := ImmediateMesh.new()
	_prediction_debug_line = MeshInstance3D.new()
	_prediction_debug_line.mesh = line_mesh
	var line_material := StandardMaterial3D.new()
	line_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_material.albedo_color = Color.CYAN
	_prediction_debug_line.material_override = line_material
	_prediction_debug_root.add_child(_prediction_debug_line)
	_prediction_debug_label = Label3D.new()
	_prediction_debug_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_prediction_debug_label.font_size = 32
	_prediction_debug_root.add_child(_prediction_debug_label)
	_hide_prediction_debug()


func _create_prediction_debug_sphere(color: Color) -> MeshInstance3D:
	var sphere := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.09
	mesh.height = 0.18
	sphere.mesh = mesh
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	sphere.material_override = material
	_prediction_debug_root.add_child(sphere)
	return sphere


func _update_prediction_debug(observed: Vector3, predicted: Vector3, validated: bool) -> void:
	if not debug_chase_prediction:
		_hide_prediction_debug()
		return
	if not is_instance_valid(_prediction_debug_root) \
		or not _prediction_debug_root.is_inside_tree() \
		or not is_instance_valid(_prediction_debug_observed) \
		or not _prediction_debug_observed.is_inside_tree() \
		or not is_instance_valid(_prediction_debug_predicted) \
		or not _prediction_debug_predicted.is_inside_tree() \
		or not is_instance_valid(_prediction_debug_line) \
		or not _prediction_debug_line.is_inside_tree() \
		or not is_instance_valid(_prediction_debug_label) \
		or not _prediction_debug_label.is_inside_tree():
		_hide_prediction_debug()
		return
	_prediction_debug_root.visible = true
	_prediction_debug_observed.global_position = observed
	_prediction_debug_predicted.global_position = predicted
	_prediction_debug_label.global_position = observed + Vector3.UP * 0.3
	var distance: float = observed.distance_to(predicted)
	_prediction_debug_label.text = "State: %s | Visible: yes | Prediction: %s\nSpeed: %.2f m/s | Distance: %.2f m | Nav valid: %s" % [BehaviorState.keys()[_state], str(distance > 0.01), _chase_estimated_speed, distance, str(validated)]
	var immediate_mesh := _prediction_debug_line.mesh as ImmediateMesh
	immediate_mesh.clear_surfaces()
	immediate_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	immediate_mesh.surface_add_vertex(observed)
	immediate_mesh.surface_add_vertex(predicted)
	immediate_mesh.surface_end()


func _hide_prediction_debug() -> void:
	if is_instance_valid(_prediction_debug_root) and _prediction_debug_root.is_inside_tree():
		_prediction_debug_root.visible = false


func _exit_tree() -> void:
	if is_instance_valid(_prediction_debug_root):
		_prediction_debug_root.queue_free()
	_prediction_debug_root = null
	_prediction_debug_observed = null
	_prediction_debug_predicted = null
	_prediction_debug_line = null
	_prediction_debug_label = null


## Samples only positions passed from the confirmed-visible branch of _tick_chase.
## Returns true when a new sample was accepted and the estimate should be refreshed.
func _record_visible_chase_sample(observed_position: Vector3) -> bool:
	var now: float = float(Time.get_ticks_msec()) / 1000.0
	var horizontal_position := Vector3(observed_position.x, 0.0, observed_position.z)
	if not _chase_position_samples.is_empty() and now - _chase_last_sample_time < CHASE_SAMPLE_INTERVAL:
		return false
	if not _chase_position_samples.is_empty() and now - _chase_last_sample_time > CHASE_SAMPLE_MAX_GAP:
		_clear_chase_position_history()
	var sample := {"position": horizontal_position, "time": now}
	if _chase_position_samples.is_empty():
		_chase_position_samples.append(sample)
		_chase_last_sample_time = now
		return true

	var previous: Dictionary = _chase_position_samples.back()
	var elapsed: float = now - float(previous["time"])
	if elapsed <= 0.0:
		return false
	var previous_position: Vector3 = previous["position"]
	var displacement: Vector3 = horizontal_position - previous_position
	var sample_speed: float = displacement.length() / elapsed
	if sample_speed > CHASE_SAMPLE_MAX_SPEED:
		return false
	_chase_position_samples.append(sample)
	_chase_last_sample_time = now
	while _chase_position_samples.size() > CHASE_SAMPLE_HISTORY_SIZE:
		_chase_position_samples.pop_front()
	while _chase_position_samples.size() > 1 and now - float(_chase_position_samples[0]["time"]) > CHASE_SAMPLE_MAX_AGE:
		_chase_position_samples.pop_front()

	if sample_speed < chase_prediction_min_speed:
		_chase_estimated_speed = lerpf(_chase_estimated_speed, 0.0, 0.55)
		_chase_prediction_confidence *= 0.45
		return true

	var observed_direction: Vector3 = displacement / displacement.length()
	if _chase_estimated_direction.length_squared() > 0.001:
		var turn_dot: float = _chase_estimated_direction.dot(observed_direction)
		if turn_dot < 0.2:
			_chase_prediction_confidence *= 0.15
			_chase_estimated_direction = observed_direction
		else:
			_chase_estimated_direction = _chase_estimated_direction.lerp(observed_direction, 0.45).normalized()
			_chase_prediction_confidence = lerpf(_chase_prediction_confidence, clampf((turn_dot + 1.0) * 0.5, 0.0, 1.0), 0.35)
	else:
		_chase_estimated_direction = observed_direction
		_chase_prediction_confidence = 0.45
	_chase_estimated_speed = lerpf(_chase_estimated_speed, sample_speed, 0.45)
	_chase_prediction_confidence = clampf(_chase_prediction_confidence + 0.1, 0.0, 1.0)
	return true


func _clear_chase_position_history() -> void:
	_chase_position_samples.clear()
	_chase_estimated_direction = Vector3.ZERO
	_chase_estimated_speed = 0.0
	_chase_prediction_confidence = 0.0
	_chase_last_sample_time = -INF


func _get_validated_chase_prediction(observed_position: Vector3, observed_navigation_position: Vector3) -> Vector3:
	if _chase_estimated_speed < chase_prediction_min_speed or _chase_prediction_confidence < 0.35:
		return observed_navigation_position
	var lead_distance: float = minf(
		_chase_estimated_speed * chase_prediction_horizon * _chase_prediction_confidence,
		chase_prediction_max_distance
	)
	if lead_distance < 0.1:
		return observed_navigation_position
	var candidate: Vector3 = observed_navigation_position + _chase_estimated_direction * lead_distance
	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent == null:
		return observed_navigation_position
	var navigation_map: RID = navigation_agent.get_navigation_map()
	if not navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(navigation_map) == 0:
		return observed_navigation_position
	var projection: Dictionary = _get_closest_navigation_point(navigation_map, candidate, navigation_agent.navigation_layers)
	if projection.is_empty() or float(projection["distance"]) > CHASE_PROJECTION_MAX_DISTANCE:
		return observed_navigation_position
	candidate = projection["position"]
	if not _is_prediction_clear_of_obstacles(observed_position, candidate):
		return observed_navigation_position
	var path: PackedVector3Array = NavigationServer3D.map_get_path(
		navigation_map,
		_enemy.global_position,
		candidate,
		true,
		navigation_agent.navigation_layers
	)
	if path.is_empty() \
		or path[0].distance_to(_enemy.global_position) > CHASE_PATH_ENDPOINT_TOLERANCE \
		or path[path.size() - 1].distance_to(candidate) > CHASE_PATH_ENDPOINT_TOLERANCE:
		return observed_navigation_position
	return candidate


func _is_prediction_clear_of_obstacles(observed_position: Vector3, candidate: Vector3) -> bool:
	if _enemy == null or _enemy.get_world_3d() == null:
		return false
	var mask: int = int(_perception.get("obstruction_collision_mask"))
	var ray_from: Vector3 = observed_position
	var ray_to: Vector3 = candidate
	ray_to.y = ray_from.y
	var excluded_rids: Array[RID] = [_enemy.get_rid()]
	if _current_target is CollisionObject3D:
		excluded_rids.append((_current_target as CollisionObject3D).get_rid())
	var query := PhysicsRayQueryParameters3D.create(ray_from, ray_to, mask, excluded_rids)
	return _enemy.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _tick_investigate(delta: float) -> void:
	if _flashlight_resume_investigation_pending:
		_flashlight_resume_investigation_pending = false
		if _investigation_active and _flashlight_has_resume_destination:
			_enemy.call(&"move_to", _flashlight_resume_destination, "INVESTIGATE:resume_after_flashlight")
		_flashlight_has_resume_destination = false
		return
	if not _investigation_active:
		return
	if bool(_enemy.call(&"has_reached_destination")):
		_investigation_idle_elapsed = 0.0
		_trace("INVESTIGATION_DESTINATION_REACHED destination=%s %s" % [_last_known_position, _trace_context()])
		_begin_search()
	elif bool(_enemy.call(&"has_failed_destination")):
		_investigation_idle_elapsed = 0.0
		_trace("INVESTIGATION_DESTINATION_FAILED destination=%s %s" % [_last_known_position, _trace_context()])
		if _try_investigation_recovery():
			return
		_end_investigation("initial_and_recovery_destinations_unreachable")
	elif _is_flashlight_retreat_in_progress():
		_investigation_idle_elapsed = 0.0
	elif _enemy.has_method(&"has_active_movement") and bool(_enemy.call(&"has_active_movement")):
		_investigation_idle_elapsed = 0.0
	else:
		_investigation_idle_elapsed += delta
		if _investigation_idle_elapsed >= 0.75:
			_trace("INVESTIGATION_ROUTE_RECOVERED reason=movement_became_idle destination=%s" % _last_known_position)
			_investigation_idle_elapsed = 0.0
			if _try_investigation_recovery():
				return
			_end_investigation("movement_route_became_idle")


func _tick_search(delta: float) -> void:
	# Wait for a selected location to arrive or fail before the search timer resumes.
	if _search_moving_to_reposition:
		var reached: bool = bool(_enemy.call(&"has_reached_destination"))
		var failed: bool = bool(_enemy.call(&"has_failed_destination"))
		if reached or failed:
			_search_route_idle_elapsed = 0.0
			_enemy.call(&"stop_moving")
			_search_moving_to_reposition = false
			if reached:
				_trace("SEARCH_REPOSITION_REACHED position=%s" % _enemy.global_position)
			else:
				_trace("SEARCH_REPOSITION_FAILED attempt=%d" % _search_reposition_count)
			# Reset the scan so the enemy inspects from each reached position.
			_search_scan_state = _new_search_scan_state()
		elif _is_flashlight_retreat_in_progress():
			_search_route_idle_elapsed = 0.0
		elif _enemy.has_method(&"has_active_movement") and bool(_enemy.call(&"has_active_movement")):
			_search_route_idle_elapsed = 0.0
		else:
			_search_route_idle_elapsed += delta
			if _search_route_idle_elapsed >= 0.75:
				_trace("SEARCH_ROUTE_RECOVERED reason=movement_became_idle attempt=%d" % _search_reposition_count)
				_search_route_idle_elapsed = 0.0
				_search_moving_to_reposition = false
				_enemy.call(&"stop_moving")
				_investigation_active = false
				_start_alert_bias(_last_known_position)
				_clear_search_plan(true)
				_clear_last_known_memory()
				_set_behavior_state(BehaviorState.PATROL, "search_route_became_idle")
		return

	_search_elapsed += delta
	if _search_elapsed >= search_duration:
		# Step 4 — attempt a physical reposition before fully giving up.
		if _search_reposition_count < search_max_repositions and _has_last_known_position:
			var reposition_result: Dictionary = _pick_search_reposition_point()
			if not reposition_result.is_empty():
				var reposition: Vector3 = reposition_result["position"]
				_search_reposition_count += 1
				_search_elapsed = 0.0
				_search_moving_to_reposition = true
				_search_route_idle_elapsed = 0.0
				_search_visited_positions.append(reposition)
				_log("Moving to check nearby spot (%d/%d)..." % [_search_reposition_count, search_max_repositions])
				_trace("SEARCH_REPOSITION attempt=%d destination=%s score=%.3f" % [_search_reposition_count, reposition, float(reposition_result["score"])])
				_enemy.call(&"move_to", reposition, "SEARCH:reposition_%d" % _search_reposition_count)
				return
		# No valid reposition found or limit reached — return to patrol.
		_enemy.call(&"stop_moving")
		_investigation_active = false
		# Step 6 — set alert bias toward the searched area before returning.
		_start_alert_bias(_last_known_position)
		_clear_search_plan(true)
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


func _new_search_scan_state() -> Dictionary:
	var phase: int = SearchPhase.TURN_LEFT if randf() < 0.5 else SearchPhase.TURN_RIGHT
	var scan_angle: float = deg_to_rad(search_scan_angle_degrees * randf_range(0.7, 1.25))
	return {
		"phase": phase,
		"pause_elapsed": 0.0,
		"progress": 0.0,
		"scan_angle": scan_angle,
		"pause_duration": search_pause_duration * randf_range(0.75, 1.25),
	}


func _advance_turn_scan(delta: float, scan_state: Dictionary) -> void:
	var scan_angle: float = float(scan_state.get("scan_angle", deg_to_rad(search_scan_angle_degrees)))
	var pause_duration: float = float(scan_state.get("pause_duration", search_pause_duration))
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
			if pause_elapsed >= pause_duration:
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
			if pause_elapsed >= pause_duration:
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
	_patrol_idle_route_elapsed = 0.0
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
	if _try_recover_patrol_to_navmesh():
		return
	if _try_recover_patrol_via_disabled_door_link():
		return
	_active_patrol_point = null
	_enemy.call(&"stop_moving")
	_patrol_destination_active = false
	_patrol_wait_timer = maxf(patrol_wait_time, 1.0)
	_trace("PATROL_SELECTION_FAILED reason=no_reachable_candidates retry_after=%.3f trigger=%s" % [_patrol_wait_timer, _patrol_selection_reason])


func _try_recover_patrol_via_disabled_door_link() -> bool:
	if not is_instance_valid(_enemy) or _patrol_points.is_empty():
		return false
	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent == null:
		return false
	var navigation_map: RID = navigation_agent.get_navigation_map()
	if not navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(navigation_map) == 0:
		return false

	var ref_projection: Dictionary = _get_closest_navigation_point(
		navigation_map,
		_patrol_points[0].global_position,
		navigation_agent.navigation_layers
	)
	if ref_projection.is_empty():
		return false
	var reference_nav: Vector3 = ref_projection["position"]

	for candidate: Node in get_tree().root.find_children("*", "NavigationLink3D", true, false):
		var link := candidate as NavigationLink3D
		if link == null or link.enabled \
			or (link.navigation_layers & navigation_agent.navigation_layers) == 0 \
			or link.get_navigation_map() != navigation_map:
			continue
		var endpoints: Array[Vector3] = [link.get_global_start_position(), link.get_global_end_position()]
		for side_index: int in range(2):
			var near_pos: Vector3 = endpoints[side_index]
			var far_pos: Vector3 = endpoints[1 - side_index]
			var path_to_near: PackedVector3Array = NavigationServer3D.map_get_path(
				navigation_map,
				_enemy.global_position,
				near_pos,
				true,
				navigation_agent.navigation_layers
			)
			if path_to_near.is_empty() \
				or path_to_near[0].distance_to(_enemy.global_position) > PATROL_PATH_ENDPOINT_TOLERANCE \
				or path_to_near[path_to_near.size() - 1].distance_to(near_pos) > PATROL_PATH_ENDPOINT_TOLERANCE:
				continue
			var path_from_far: PackedVector3Array = NavigationServer3D.map_get_path(
				navigation_map,
				far_pos,
				reference_nav,
				true,
				navigation_agent.navigation_layers
			)
			if path_from_far.is_empty() \
				or path_from_far[0].distance_to(far_pos) > PATROL_PATH_ENDPOINT_TOLERANCE \
				or path_from_far[path_from_far.size() - 1].distance_to(reference_nav) > PATROL_PATH_ENDPOINT_TOLERANCE:
				continue
			var near_nav: Vector3 = path_to_near[path_to_near.size() - 1]
			var far_nav: Vector3 = path_from_far[0]
			_active_patrol_point = null
			_patrol_destination_active = true
			_patrol_idle_route_elapsed = 0.0
			if _horizontal_distance(_enemy.global_position, near_nav) > 0.75:
				_trace("PATROL_DISABLED_LINK_APPROACH link=%s near=%s" % [link.name, near_nav])
				_enemy.call(&"move_to", near_nav, "PATROL:recover_approach_door_link")
				return true
			if _enemy.has_method(&"cross_doorway_toward") and bool(_enemy.call(&"cross_doorway_toward", far_nav)):
				_trace("PATROL_DISABLED_LINK_CROSS link=%s far=%s" % [link.name, far_nav])
				return true
	return false


## Recovers when the enemy is stranded just off the patrol navmesh (for example
## inside a door navcut or on a disconnected threshold pocket) by stepping to a
## nearby visible navmesh point that can reach core patrol territory.
func _try_recover_patrol_to_navmesh() -> bool:
	if not is_instance_valid(_enemy) or _patrol_points.is_empty():
		return false
	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent == null:
		return false
	var navigation_map: RID = navigation_agent.get_navigation_map()
	if not navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(navigation_map) == 0:
		return false

	var reference_point: Node3D = _patrol_points[0]
	var ref_projection: Dictionary = _get_closest_navigation_point(
		navigation_map,
		reference_point.global_position,
		navigation_agent.navigation_layers
	)
	if ref_projection.is_empty():
		return false
	var reference_nav: Vector3 = ref_projection["position"]

	var best_point: Vector3 = Vector3.ZERO
	var best_distance: float = INF
	var eye_origin: Vector3 = _enemy.global_position + Vector3.UP * 0.9
	for radius: float in [0.9, 1.6]:
		for step_index: int in range(8):
			var angle: float = TAU * float(step_index) / 8.0
			var candidate: Vector3 = _enemy.global_position + Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
			var projection: Dictionary = _get_closest_navigation_point(
				navigation_map,
				candidate,
				navigation_agent.navigation_layers
			)
			if projection.is_empty() or float(projection["distance"]) > MAX_PATROL_SNAP_DISTANCE:
				continue
			var projected: Vector3 = projection["position"]
			var move_distance: float = _horizontal_distance(_enemy.global_position, projected)
			if move_distance < 0.35 or move_distance >= best_distance:
				continue
			if not _has_clear_sightline(eye_origin, projected + Vector3.UP * 0.9):
				continue
			var path_to_patrol: PackedVector3Array = NavigationServer3D.map_get_path(
				navigation_map,
				projected,
				reference_nav,
				true,
				navigation_agent.navigation_layers
			)
			if path_to_patrol.is_empty() \
				or path_to_patrol[0].distance_to(projected) > PATROL_PATH_ENDPOINT_TOLERANCE \
				or path_to_patrol[path_to_patrol.size() - 1].distance_to(reference_nav) > PATROL_PATH_ENDPOINT_TOLERANCE:
				continue
			best_distance = move_distance
			best_point = projected

	if best_distance == INF:
		return false

	_active_patrol_point = null
	_patrol_destination_active = true
	_patrol_idle_route_elapsed = 0.0
	_trace("PATROL_NAVMESH_RECOVERY destination=%s distance=%.3f" % [best_point, best_distance])
	_enemy.call(&"move_to", best_point, "PATROL:recover_to_navmesh")
	return true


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
	_clear_search_plan(reason.begins_with("sound_") or reason == "suspicious_glimpse")
	_investigation_recovery_attempted = false
	_investigation_idle_elapsed = 0.0
	if reason.begins_with("sound_") or reason == "suspicious_glimpse":
		_search_last_observed_direction = Vector3.ZERO
	_patrol_destination_active = false
	_active_patrol_point = null
	if not _has_last_known_position:
		_trace("INVESTIGATION_NOT_STARTED reason=%s result=no_last_known_position %s" % [reason, _trace_context()])
		if not _is_flashlight_retreat_in_progress():
			_enemy.call(&"stop_moving")
		_investigation_active = false
		_clear_search_plan(true)
		_set_behavior_state(BehaviorState.PATROL, "investigation_unavailable:%s" % reason)
		return

	# Step 5 — remember where patrol was interrupted so we can resume nearby.
	if _state == BehaviorState.PATROL and _enemy != null:
		_patrol_interrupted_position = _enemy.global_position
		_has_patrol_interrupted_position = true
		_trace("PATROL_INTERRUPTED_POSITION stored=%s reason=%s" % [_patrol_interrupted_position, reason])

	# Milestone 3.4: Environmental Awareness — evaluate route reachability and wall separation.
	var route_info: Dictionary = _evaluate_investigation_route(_last_known_position)
	var recovery_destination_issued: bool = false
	if not route_info.get("reachable", true):
		_log("Disturbance is in a blocked area/room — attempting path recovery...")
		if not _try_investigation_recovery():
			_end_investigation("initial_destination_unreachable")
			return
		recovery_destination_issued = true
	elif route_info.get("separated_by_walls", false):
		_log("Disturbance originated through doorway/corridor — navigating to investigate")

	var investigation_source: String = "sound_event" if reason.begins_with("sound_") else "last_known_position"
	_trace("INVESTIGATION_START reason=%s source=%s original_destination=%s navigation_destination=%s %s" % [reason, investigation_source, _last_known_position, _last_known_position, _trace_context()])
	_trace_investigation_path(_last_known_position, reason)
	_set_behavior_state(BehaviorState.INVESTIGATE, "investigation_started:%s" % reason)
	_investigation_active = true
	if recovery_destination_issued:
		_trace("INVESTIGATION_START_USING_RECOVERY reason=%s original_destination=%s %s" % [reason, _last_known_position, _trace_context()])
	elif destination_already_failed:
		_trace("INVESTIGATION_START_REUSING_FAILED_DESTINATION reason=%s destination=%s" % [reason, _last_known_position])
	elif _is_flashlight_retreat_in_progress():
		_defer_investigation_destination(_last_known_position)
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
	if _is_flashlight_retreat_in_progress():
		_defer_investigation_destination(recovery_destination)
	else:
		_enemy.call(&"move_to", recovery_destination, "INVESTIGATE:recovery")
	return true


func _end_investigation(reason: String) -> void:
	_trace("INVESTIGATION_END reason=%s outcome=return_to_patrol %s" % [reason, _trace_context()])
	if not _is_flashlight_retreat_in_progress():
		_enemy.call(&"stop_moving")
	_investigation_active = false
	_patrol_destination_active = false
	_active_patrol_point = null
	_has_chase_destination = false
	_active_investigation_tier = SoundTier.NONE
	_clear_search_plan(true)
	_enemy.call(&"set_urgent_investigate_mode", false)
	# Step 6 — record alert bias position when investigation ends without a full chase.
	_start_alert_bias(_last_known_position)
	_clear_last_known_memory()
	_set_behavior_state(BehaviorState.PATROL, "investigation_ended:%s" % reason)


func _begin_search() -> void:
	_trace("INVESTIGATION_END reason=destination_reached outcome=enter_search destination=%s" % _last_known_position)
	_enemy.call(&"stop_moving")
	_investigation_active = false
	_enemy.call(&"set_urgent_investigate_mode", false)
	_set_behavior_state(BehaviorState.SEARCH, "investigation_destination_reached")
	_search_elapsed = 0.0
	_search_scan_state = _new_search_scan_state()
	# Step 4 — reset reposition counters for a fresh search phase.
	_search_reposition_count = 0
	_search_moving_to_reposition = false
	_search_route_idle_elapsed = 0.0
	_search_visited_positions.clear()
	_search_visited_positions.append(_enemy.global_position)
	if _search_sound_hint_strength <= 0.0 or _search_sound_hint_age > SEARCH_SOUND_HINT_MEMORY_AGE:
		_search_sound_hint_strength = 0.0
		_search_sound_hint_age = INF


func _clear_search_plan(clear_sound_hint: bool = true) -> void:
	_search_elapsed = 0.0
	_search_reposition_count = 0
	_search_moving_to_reposition = false
	_search_route_idle_elapsed = 0.0
	_search_visited_positions.clear()
	_search_scan_state.clear()
	if clear_sound_hint:
		_search_sound_hint_strength = 0.0
		_search_sound_hint_age = INF


## Milestone 3.1: Triggered when visual awareness passes the suspicion threshold.
func _on_target_suspicious(target: Node3D, approximate_position: Vector3) -> void:
	if _flashlight_patrol_break_remaining > 0.0:
		return
	if _state == BehaviorState.PATROL:
		_record_stalk_observation(approximate_position)
		if _is_flashlight_retreat_in_progress():
			return
		var awareness_pct: int = 40
		if _perception != null and _perception.has_method(&"get_target_awareness"):
			awareness_pct = int(float(_perception.call(&"get_target_awareness", target)) * 100.0)
		_log("Noticed suspicious movement nearby (awareness %d%%)..." % awareness_pct)
		if _stalk_mode != StalkMode.NONE:
			_stalk_target_position = _to_navigation_point(approximate_position, "stalking_visible_glimpse")
			return
		if (
			not _observation_active
			and _stalk_cooldown_remaining <= 0.0
			and randf() < stalking_glimpse_probability
			and _begin_stalking(approximate_position, "suspicious_glimpse")
		):
			return
		# Briefly pause in place to look/listen toward the disturbance.
		_patrol_wait_timer = maxf(_patrol_wait_timer, 0.75)
		_enemy.call(&"stop_moving")
		_patrol_destination_active = false


## Milestone 3.1: Triggered when player breaks line of sight after being glimpsed suspiciously.
func _on_target_suspicion_lost(target: Node3D, last_seen_position: Vector3) -> void:
	if _flashlight_patrol_break_remaining > 0.0:
		return
	if _state == BehaviorState.PATROL:
		_record_stalk_observation(last_seen_position)
		var glimpse_point: Vector3 = _to_navigation_point(last_seen_position, "suspicious_glimpse")
		_set_last_known_memory(glimpse_point, 0.75, "suspicious_glimpse")
		if _is_flashlight_retreat_in_progress():
			return
		if _stalk_mode != StalkMode.NONE:
			_stalk_target_position = glimpse_point
			return
		if (
			_stalk_cooldown_remaining <= 0.0
			and randf() < stalking_glimpse_probability
			and _begin_stalking(glimpse_point, "suspicious_glimpse_lost")
		):
			return
		_log("Suspicious movement vanished into hiding — investigating spot...")
		_begin_investigation("suspicious_glimpse")
func _on_target_detected(target: Node3D) -> void:
	if not chase_enabled or target == null:
		return
	if _flashlight_patrol_break_remaining > 0.0:
		if _horizontal_distance(_enemy.global_position, target.global_position) <= WATCHING_CLOSE_CONTACT_DISTANCE:
			_flashlight_patrol_break_remaining = 0.0
			_flashlight_patrol_break_target = null
			print("[AI] FLASHLIGHT: Patrol break interrupted - player entered close-contact distance")
		else:
			_flashlight_patrol_break_target = target
			return
	if is_instance_valid(_current_target) and _current_target != target:
		return
	if _state == BehaviorState.CHASE and _current_target == target:
		_sight_loss_grace_remaining = chase_sight_loss_grace
		_trace("TARGET_VISIBLE_AGAIN target=%s grace_reset=%.3f %s" % [target.name, chase_sight_loss_grace, _trace_context()])
		_set_behavior_state(BehaviorState.CHASE, "target_visible_again")
		return
	var last_visible_position: Vector3 = _perception.call(&"get_last_visible_position", target)
	if _stalk_mode == StalkMode.WATCHING:
		# Keep the look-at point fresh only when Perception has confirmed another
		# legitimate sighting, while deferring the ordinary CHASE transition.
		_record_stalk_observation(last_visible_position)
		_stalk_target_position = _to_navigation_point(last_visible_position, "watching_visible_player")
		return
	_start_chase_from_confirmed_target(target, last_visible_position)


func _start_chase_from_confirmed_target(target: Node3D, last_visible_position: Vector3) -> void:
	if not chase_enabled or not is_instance_valid(target):
		return
	if is_instance_valid(_current_target) and _current_target != target:
		return
	if _state == BehaviorState.CHASE and _current_target == target:
		_sight_loss_grace_remaining = chase_sight_loss_grace
		_set_behavior_state(BehaviorState.CHASE, "target_visible_again")
		return

	_log("Spotted the player (100% awareness) — beginning chase!")
	_current_target = target
	_search_last_observed_direction = Vector3.ZERO
	_clear_search_plan(true)
	_has_last_accepted_sound = false
	_last_accepted_sound_tier = SoundTier.NONE
	_clear_chase_position_history()
	_has_chase_prediction_destination = false
	_record_stalk_observation(last_visible_position)
	var target_nav_point: Vector3 = _to_navigation_point(last_visible_position, "target_detected")
	_set_last_known_memory(target_nav_point, 1.0, "target_detected")
	_trace("TARGET_DETECTED target=%s last_visible=%s projected=%s" % [target.name, last_visible_position, _last_known_position])
	_set_behavior_state(BehaviorState.CHASE, "target_detected")
	_sight_loss_grace_remaining = chase_sight_loss_grace
	_trace("SIGHT_LOSS_GRACE_BEGIN reason=target_detected duration=%.3f" % chase_sight_loss_grace)
	if not _is_flashlight_retreat_in_progress():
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
	_search_last_observed_direction = _chase_estimated_direction
	_search_last_observed_direction.y = 0.0
	if _search_last_observed_direction.length_squared() > 0.001:
		_search_last_observed_direction = _search_last_observed_direction.normalized()
	_clear_chase_position_history()
	_has_chase_prediction_destination = false

	# Cache only the last position perception confirmed before sight was lost.
	var last_visible_position: Vector3 = _perception.call(&"get_last_visible_position", target)
	_record_stalk_observation(last_visible_position)
	var lost_nav_point: Vector3 = _to_navigation_point(last_visible_position, "target_lost")
	if _has_last_known_position:
		# The frozen visual cache may be a little newer than the brain's last
		# visible tick. Refresh the observed point without making it seem newly
		# observed or replacing its confidence/source metadata.
		_last_known_position = lost_nav_point
		_trace(
			"MEMORY_VISUAL_POSITION_REFRESH pos=%s confidence=%.2f age=%.2f source=%s"
			% [lost_nav_point, _memory_confidence, _memory_age, _memory_source_type]
		)
	else:
		# Defensive fallback: CHASE normally has visual memory from detection.
		_set_last_known_memory(lost_nav_point, 0.95, "target_lost")
	_sight_loss_grace_remaining = chase_sight_loss_grace
	_log("Lost sight of player — moving to last known position")
	_trace("SIGHT_LOST target=%s last_visible=%s projected=%s grace_started=%.3f %s" % [target.name, last_visible_position, _last_known_position, chase_sight_loss_grace, _trace_context()])
	# Keep the existing chase moving toward the last position vision confirmed;
	# never replace it with the player's hidden, live position.
	if not _is_flashlight_retreat_in_progress():
		_enemy.call(&"move_to", _last_known_position, "CHASE:target_lost_last_visible")
	# Step 6 — record the encounter region for alert bias when chase ends.
	_start_alert_bias(_last_known_position)


func _remember_faint_sound_clue(heard_point: Vector3, intensity: float) -> bool:
	var belongs_to_active_group: bool = (
		_has_faint_sound_group
		and _faint_sound_group_age <= faint_sound_group_window
		and heard_point.distance_to(_faint_sound_group_anchor) <= faint_sound_group_radius
	)
	if not belongs_to_active_group:
		_faint_sound_group_anchor = heard_point
		_has_faint_sound_group = true
	var clue_strength: float = clampf(
		(intensity - sound_ignore_threshold) / maxf(sound_faint_threshold - sound_ignore_threshold, 0.01),
		0.0,
		1.0
	)

	# Keep the cluster anchored to its first point, while letting newer footsteps
	# refine the remembered direction used by patrol and search scoring.
	_faint_sound_group_age = 0.0
	_search_sound_hint_position = heard_point
	if belongs_to_active_group:
		_search_sound_hint_strength = maxf(_search_sound_hint_strength, clue_strength)
	else:
		_search_sound_hint_strength = clue_strength
	_search_sound_hint_age = 0.0
	_patrol_sound_bias_position = heard_point
	_has_patrol_sound_bias = true
	if belongs_to_active_group:
		_trace("FAINT_SOUND_GROUP_UPDATED position=%s" % heard_point)
		return false
	_trace("FAINT_SOUND_GROUP_STARTED anchor=%s" % heard_point)
	return true


func _is_duplicate_sound_evidence(heard_point: Vector3, tier: SoundTier) -> bool:
	return (
		_has_last_accepted_sound
		and _hearing_cooldown_remaining > 0.0
		and tier <= _last_accepted_sound_tier
		and _horizontal_distance(heard_point, _last_accepted_sound_position) < hearing_retarget_distance
	)


func _remember_accepted_sound(heard_point: Vector3, tier: SoundTier) -> void:
	_last_accepted_sound_position = heard_point
	_last_accepted_sound_tier = tier
	_has_last_accepted_sound = true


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
		if bool(_perception.call(&"is_target_in_line_of_sight", _current_target)):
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

	# Faint sounds remain non-blocking clues. They bias future patrol/search choices;
	# active movement and state are left alone in every behavior.
	if tier == SoundTier.FAINT:
		if not _remember_faint_sound_clue(heard_point, _intensity):
			return
		match _state:
			BehaviorState.PATROL:
				_log("Faint movement detected — noting disturbance, adjusting patrol bias")
				_trace("PATROL_SOUND_BIAS set position=%s intensity=%.3f" % [heard_point, _intensity])
			BehaviorState.SEARCH:
				_trace("SOUND_SOFT_CLUE_RECORDED state=SEARCH position=%s" % heard_point)
			BehaviorState.INVESTIGATE:
				_trace("SOUND_SOFT_CLUE_RECORDED state=INVESTIGATE position=%s" % heard_point)
			BehaviorState.CHASE:
				_trace("SOUND_SOFT_CLUE_RECORDED state=CHASE position=%s" % heard_point)
		return

	if _state == BehaviorState.INVESTIGATE:
		var distance_to_investigation: float = _horizontal_distance(heard_point, _last_known_position)
		if tier < _active_investigation_tier:
			_trace("SOUND_IGNORED reason=lower_priority_than_investigation tier=%s active=%s" % [SoundTier.keys()[tier], SoundTier.keys()[_active_investigation_tier]])
			return
		# Stronger evidence may bypass cooldown, but a sound already covered by
		# the active destination upgrades priority without restarting movement.
		var preemption: bool = tier > _active_investigation_tier
		if preemption and distance_to_investigation < hearing_retarget_distance:
			_active_investigation_tier = tier
			_remember_accepted_sound(heard_point, tier)
			_hearing_cooldown_remaining = hearing_retarget_cooldown
			_search_sound_hint_strength = 0.0
			_search_sound_hint_age = INF
			if tier == SoundTier.URGENT:
				_enemy.call(&"set_urgent_investigate_mode", true)
			_log("Heard stronger sound near the current investigation — keeping its destination")
			return
		if not preemption:
			if _hearing_cooldown_remaining > 0.0 or distance_to_investigation < hearing_retarget_distance:
				_trace("SOUND_IGNORED reason=%s cooldown_remaining=%.3f distance_to_investigation=%.3f" % ["hearing_cooldown" if _hearing_cooldown_remaining > 0.0 else "within_retarget_distance", _hearing_cooldown_remaining, distance_to_investigation])
				return

		_active_investigation_tier = tier
		_remember_accepted_sound(heard_point, tier)
		_search_sound_hint_strength = 0.0
		_search_sound_hint_age = INF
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
		if _is_flashlight_retreat_in_progress():
			_defer_investigation_destination(_last_known_position)
		else:
			_enemy.call(&"move_to", _last_known_position, "INVESTIGATE:sound_retarget")
		return

	if _state == BehaviorState.PATROL:
		# Clear or Urgent noise from patrol triggers an active investigation.
		if _is_duplicate_sound_evidence(heard_point, tier):
			_trace("SOUND_IGNORED reason=duplicate_recent_patrol_evidence position=%s" % heard_point)
			return
		_active_investigation_tier = tier
		_remember_accepted_sound(heard_point, tier)
		_search_sound_hint_strength = 0.0
		_search_sound_hint_age = INF
		_set_last_known_memory(heard_point, 0.90 if tier == SoundTier.URGENT else 0.75, "sound_patrol")
		_hearing_cooldown_remaining = hearing_retarget_cooldown

		if tier == SoundTier.URGENT:
			if _stalk_mode != StalkMode.NONE:
				print("[AI] PRIORITY: Urgent sound interrupts stalking")
			_enemy.call(&"set_urgent_investigate_mode", true)
			_log("HEARD LOUD RUNNING NOISE! Urgently investigating disturbance!")
		else:
			_enemy.call(&"set_urgent_investigate_mode", false)
			_log("Heard clear footsteps — walking to investigate...")

		_trace("SOUND_INVESTIGATION_START destination=%s tier=%s" % [_last_known_position, SoundTier.keys()[tier]])
		_begin_investigation("sound_event_%s" % SoundTier.keys()[tier].to_lower())
		return

	if _state == BehaviorState.SEARCH:
		var distance_to_search_target: float = _horizontal_distance(heard_point, _last_known_position)
		if tier < _active_investigation_tier:
			_trace("SOUND_IGNORED reason=lower_priority_than_search_evidence tier=%s active=%s" % [SoundTier.keys()[tier], SoundTier.keys()[_active_investigation_tier]])
			return
		var preemption: bool = tier > _active_investigation_tier
		if not preemption and (_hearing_cooldown_remaining > 0.0 or distance_to_search_target < hearing_retarget_distance):
			_trace("SOUND_IGNORED reason=%s cooldown_remaining=%.3f distance_to_search_target=%.3f" % ["hearing_cooldown" if _hearing_cooldown_remaining > 0.0 else "within_search_target", _hearing_cooldown_remaining, distance_to_search_target])
			return
		# A stronger or distinct clear/urgent event takes over the search destination.
		_active_investigation_tier = tier
		_remember_accepted_sound(heard_point, tier)
		_search_sound_hint_strength = 0.0
		_search_sound_hint_age = INF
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
	_remember_accepted_sound(heard_point, tier)
	_search_sound_hint_strength = 0.0
	_search_sound_hint_age = INF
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


## Scores reachable nearby points using only remembered positions and heard clues.
## A weak heading prior reflects the last direction actually observed in CHASE.
func _pick_search_reposition_point() -> Dictionary:
	var navigation_agent := _enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent == null or not _has_last_known_position:
		return {}
	var navigation_map: RID = navigation_agent.get_navigation_map()
	if not navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(navigation_map) == 0:
		return {}

	# Age and confidence both expand the area conservatively; memory expiry remains
	# owned by the existing confidence decay in _physics_process.
	var memory_fade: float = clampf(maxf(1.0 - _memory_confidence, _memory_age / SEARCH_MEMORY_EXPANSION_AGE), 0.0, 1.0)
	var min_radius: float = lerpf(search_fresh_radius_min, minf(search_fresh_radius_min + 0.75, search_stale_radius_max - 0.5), memory_fade)
	var fresh_max_radius: float = maxf(search_fresh_radius_max, min_radius + 0.5)
	var max_radius: float = lerpf(fresh_max_radius, search_stale_radius_max, memory_fade)
	var sample_count: int = clampi(search_candidate_count, 6, SEARCH_MAX_CANDIDATE_SAMPLES)
	var angular_step: float = TAU / float(sample_count)
	var angular_offset: float = randf() * TAU
	var candidates: Array[Dictionary] = []
	var preferred_radius: float = (min_radius + max_radius) * 0.5

	for sample_index: int in range(sample_count):
		var angle: float = angular_offset + angular_step * float(sample_index)
		angle += randf_range(-angular_step * 0.2, angular_step * 0.2)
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
		var offset_from_memory: float = _horizontal_distance(projected, _last_known_position)
		if offset_from_memory < min_radius * 0.55 or offset_from_memory > max_radius + MAX_PATROL_SNAP_DISTANCE:
			continue
		if _search_position_was_visited(projected):
			continue

		var radius_score: float = 1.0 - clampf(absf(offset_from_memory - preferred_radius) / maxf(max_radius - min_radius, 0.1), 0.0, 1.0)
		var score: float = 0.25 + radius_score * 0.5
		if _search_last_observed_direction.length_squared() > 0.001:
			var heading_freshness: float = clampf(1.0 - _memory_age / SEARCH_HEADING_MEMORY_AGE, 0.0, 1.0)
			var candidate_direction: Vector3 = projected - _last_known_position
			candidate_direction.y = 0.0
			if candidate_direction.length_squared() > 0.001:
				var heading_alignment: float = (_search_last_observed_direction.dot(candidate_direction.normalized()) + 1.0) * 0.5
				score += search_heading_bias * heading_alignment * heading_freshness
		if _search_sound_hint_strength > 0.0:
			var sound_freshness: float = clampf(1.0 - _search_sound_hint_age / SEARCH_SOUND_HINT_MEMORY_AGE, 0.0, 1.0)
			var sound_proximity: float = 1.0 - clampf(
				_horizontal_distance(projected, _search_sound_hint_position) / search_stale_radius_max,
				0.0,
				1.0
			)
			score += search_sound_bias * _search_sound_hint_strength * sound_freshness * sound_proximity
		candidates.append({"position": projected, "score": score})

	if candidates.is_empty():
		return {}
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) > float(b["score"]))
	var reachable_candidates: Array[Dictionary] = []
	var path_checks: int = 0
	for candidate: Dictionary in candidates:
		if path_checks >= SEARCH_MAX_CANDIDATE_PATH_CHECKS:
			break
		path_checks += 1
		var candidate_position: Vector3 = candidate["position"]
		var path: PackedVector3Array = NavigationServer3D.map_get_path(
			navigation_map,
			_enemy.global_position,
			candidate_position,
			true,
			navigation_agent.navigation_layers
		)
		if path.is_empty() \
			or path[0].distance_to(_enemy.global_position) > SEARCH_PATH_ENDPOINT_TOLERANCE \
			or path[path.size() - 1].distance_to(candidate_position) > SEARCH_PATH_ENDPOINT_TOLERANCE:
			continue
		reachable_candidates.append(candidate)
		if reachable_candidates.size() >= SEARCH_TOP_CANDIDATES_FOR_VARIATION:
			break
	if reachable_candidates.is_empty():
		return {}
	var selection_count: int = reachable_candidates.size()
	var total_weight: float = 0.0
	for candidate_index: int in range(selection_count):
		total_weight += maxf(float(reachable_candidates[candidate_index]["score"]), 0.01)
	var selection: float = randf() * total_weight
	for candidate_index: int in range(selection_count):
		selection -= maxf(float(reachable_candidates[candidate_index]["score"]), 0.01)
		if selection <= 0.0:
			return reachable_candidates[candidate_index]
	return reachable_candidates[0]


func _search_position_was_visited(position: Vector3) -> bool:
	for visited_position: Vector3 in _search_visited_positions:
		if _horizontal_distance(position, visited_position) < search_visit_separation:
			return true
	return false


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
