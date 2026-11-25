extends StaticBody3D

signal enemy_passage_ready(enemy_body: CharacterBody3D)
signal enemy_passage_closing(enemy_body: CharacterBody3D)
signal door_slammed_locked

var toggle: bool = false
var interactable: bool = true

@export var interaction_prompt_enabled: bool = false
@export var requires_flashlight_for_player: bool = false

const OPEN_DOOR_SOUND_TRANSMISSION: float = 1.0

@export_range(0.05, 1.0, 0.05) var closed_door_sound_transmission: float = 0.55

@export_group("One-Way Slam Settings")
@export var is_one_way: bool = true
@export_range(1.0, 10.0, 0.25) var slam_speed_scale: float = 3.5
@export var slam_animation: StringName = &"close"
@export var slam_audio: AudioStreamPlayer3D

# Auto-resolves nodes from your Door -> Hinge -> StaticBody3D hierarchy,
# while still allowing manual Inspector overrides if needed.
@export var animation_player: AnimationPlayer
@export var slam_trigger_area: Area3D

@onready var _collision_shape: CollisionShape3D = $CollisionShape3D

var _closed_collision_layer: int
var _closed_collision_mask: int
var _enemy_passage_enemies: Array[CharacterBody3D] = []
var _enemy_passage_waiters: Array[CharacterBody3D] = []
var _requested_enemy_open_animation: StringName = &"open"
var _active_close_animation: StringName = &"close"
var _is_locked: bool = false


func _ready() -> void:
	_closed_collision_layer = collision_layer
	_closed_collision_mask = collision_mask
	add_to_group(&"enemy_openable_door")
	if interaction_prompt_enabled:
		add_to_group(&"prompt_interactable_doors")

	# Auto-find AnimationPlayer and SlamTriggerArea under Door root if left empty
	var door_root := get_parent().get_parent() if get_parent() != null else null
	if animation_player == null and door_root != null:
		animation_player = door_root.get_node_or_null(^"AnimationPlayer") as AnimationPlayer
	if slam_trigger_area == null and door_root != null:
		slam_trigger_area = door_root.get_node_or_null(^"SlamTriggerArea") as Area3D

	if animation_player == null:
		push_warning("Door (%s): AnimationPlayer not found!" % name)

	if is_one_way:
		if slam_trigger_area != null:
			if not slam_trigger_area.body_entered.is_connected(_on_slam_trigger_body_entered):
				slam_trigger_area.body_entered.connect(_on_slam_trigger_body_entered)
		else:
			push_warning("Door (%s): is_one_way is enabled, but SlamTriggerArea was not found!" % name)


func get_sound_transmission() -> float:
	return OPEN_DOOR_SOUND_TRANSMISSION if toggle else closed_door_sound_transmission


func should_show_interaction_prompt() -> bool:
	return interaction_prompt_enabled and interactable and not _is_locked and animation_player != null


func can_player_interact(player: Node) -> bool:
	if not requires_flashlight_for_player:
		return true
	if is_instance_valid(player) and bool(player.get(&"has_flashlight")):
		return true
	Captions.show_caption("you cant enter, finish the task first", 2.0)
	return false


## Derive a safe approach range from this instance's actual leaf bounds and the enemy capsule.
func get_enemy_safe_approach_distance(enemy_radius: float) -> float:
	var hinge := get_parent() as Node3D
	var box_shape := _collision_shape.shape as BoxShape3D
	if hinge == null or box_shape == null:
		return enemy_radius

	var swing_radius: float = 0.0
	for x_sign: float in [-1.0, 1.0]:
		for z_sign: float in [-1.0, 1.0]:
			var local_corner := Vector3(
				x_sign * box_shape.size.x * 0.5,
				0.0,
				z_sign * box_shape.size.z * 0.5
			)
			var corner_world: Vector3 = _collision_shape.global_transform * local_corner
			var swing_offset: Vector3 = corner_world - hinge.global_position
			swing_offset.y = 0.0
			swing_radius = maxf(swing_radius, swing_offset.length())
	return swing_radius + enemy_radius * 1.5


## Describes the door's actual swing side and the minimum safe distance before
## an enemy passage request can start an animation that may sweep toward it.
func get_enemy_swing_plan(enemy_body: CharacterBody3D, enemy_radius: float) -> Dictionary:
	var door_root := get_parent().get_parent() as Node3D
	var box_shape := _collision_shape.shape as BoxShape3D
	if door_root == null or box_shape == null or not is_instance_valid(enemy_body):
		return {"valid": false, "safe_to_open": false}

	var normal: Vector3 = door_root.global_basis.z
	normal.y = 0.0
	normal = normal.normalized()
	if normal.length_squared() <= 0.0001:
		return {"valid": false, "safe_to_open": false}
	var signed_side: float = (enemy_body.global_position - door_root.global_position).dot(normal)
	var side_sign: float = signf(signed_side)
	var away_open_animation: StringName = &"open_away" if side_sign < 0.0 else &"open"
	var leaf_half_depth: float = box_shape.size.z * _collision_shape.global_basis.z.length() * 0.5
	var required_standoff: float = leaf_half_depth + enemy_radius
	var swept_volume_clearance: float = get_enemy_safe_approach_distance(enemy_radius)
	var animation_name: StringName = animation_player.current_animation if animation_player != null else &""
	var animation_sweeps_negative_side: bool = animation_name in [&"open", &"close"]
	var animation_sweeps_positive_side: bool = animation_name in [&"open_away", &"close_away"]
	var active_swing_toward_enemy: bool = animation_player != null \
		and animation_player.is_playing() \
		and ((side_sign < 0.0 and animation_sweeps_negative_side) \
		or (side_sign > 0.0 and animation_sweeps_positive_side))
	if active_swing_toward_enemy:
		required_standoff = maxf(required_standoff, swept_volume_clearance)
	var is_fully_open: bool = toggle and interactable
	if is_fully_open:
		required_standoff = 0.0
	var swing_direction: Vector3 = normal if away_open_animation == &"open_away" else -normal
	return {
		"valid": true,
		"signed_side": signed_side,
		"open_animation": away_open_animation,
		"active_animation": animation_name,
		"active_swing_toward_enemy": active_swing_toward_enemy,
		"swing_direction": swing_direction,
		"required_standoff": required_standoff,
		"safe_to_open": is_fully_open or absf(signed_side) >= required_standoff,
		"opens_away_from_enemy": side_sign != 0.0
			and swing_direction.dot(normal * side_sign) < 0.0
	}


## Tests the enemy's horizontal travel corridor against the actual door leaf bounds.
func is_enemy_in_approach_corridor(
	enemy_position: Vector3,
	travel_direction: Vector3,
	lookahead: float,
	enemy_radius: float,
	enemy_height: float
) -> bool:
	var door_root := get_parent().get_parent() as Node3D
	var box_shape := _collision_shape.shape as BoxShape3D
	if door_root == null or box_shape == null:
		return false

	var direction: Vector3 = travel_direction
	direction.y = 0.0
	if direction.length_squared() <= 0.0001:
		return false
	direction = direction.normalized()

	var doorway_normal: Vector3 = door_root.global_basis.z.normalized()
	var doorway_width_axis: Vector3 = door_root.global_basis.x.normalized()
	if absf(direction.dot(doorway_normal)) < 0.65:
		return false

	var door_center: Vector3 = door_root.global_position
	var to_door: Vector3 = door_center - enemy_position
	to_door.y = 0.0
	var forward_distance: float = to_door.dot(direction)
	if forward_distance <= 0.0 or forward_distance > lookahead + 0.01:
		return false
	if absf(to_door.dot(doorway_width_axis)) > box_shape.size.x * _collision_shape.global_basis.x.length() * 0.5 + enemy_radius:
		return false

	var enemy_center_y: float = enemy_position.y + enemy_height * 0.5
	var door_half_height: float = box_shape.size.y * _collision_shape.global_basis.y.length() * 0.5
	return absf(enemy_center_y - _collision_shape.global_position.y) <= enemy_height * 0.5 + door_half_height


## Measures the physical opening across the door's local width axis.
func get_enemy_passage_geometry(
	enemy_radius: float,
	enemy_center: Vector3,
	excluded_body: CollisionObject3D = null
) -> Dictionary:
	var door_root := get_parent().get_parent() as Node3D
	var box_shape := _collision_shape.shape as BoxShape3D
	if door_root == null or box_shape == null:
		return {"valid": false, "reason": "door_root_or_box_shape_unavailable"}

	var lateral_axis: Vector3 = door_root.global_basis.x.normalized()
	var traversal_normal: Vector3 = door_root.global_basis.z.normalized()
	lateral_axis.y = 0.0
	traversal_normal.y = 0.0
	lateral_axis = lateral_axis.normalized()
	traversal_normal = traversal_normal.normalized()
	if lateral_axis.length_squared() <= 0.0001 or traversal_normal.length_squared() <= 0.0001:
		return {"valid": false, "reason": "door_axes_degenerate"}

	var probe_origin: Vector3 = door_root.global_position
	probe_origin.y = enemy_center.y
	var leaf_width: float = box_shape.size.x * _collision_shape.global_basis.x.length()
	var probe_distance: float = maxf(leaf_width * 1.5, leaf_width + enemy_radius * 2.0)
	var excluded_rids: Array[RID] = [get_rid()]
	if is_instance_valid(excluded_body):
		excluded_rids.append(excluded_body.get_rid())
	var negative_hit: Dictionary = _raycast_doorway_width_side(
		probe_origin, -lateral_axis, probe_distance, excluded_rids
	)
	var positive_hit: Dictionary = _raycast_doorway_width_side(
		probe_origin, lateral_axis, probe_distance, excluded_rids
	)

	var centerline: Vector3 = probe_origin
	var opening_width: float = leaf_width
	var geometry_source: String = "door_leaf_width_fallback"
	if not negative_hit.is_empty() and not positive_hit.is_empty():
		var negative_distance: float = (probe_origin - negative_hit["position"]).dot(lateral_axis)
		var positive_distance: float = (positive_hit["position"] - probe_origin).dot(lateral_axis)
		if negative_distance > 0.0 and positive_distance > 0.0:
			opening_width = negative_distance + positive_distance
			centerline += lateral_axis * ((positive_distance - negative_distance) * 0.5)
			geometry_source = "physical_frame_raycast"

	var remaining_half_clearance: float = opening_width * 0.5 - enemy_radius
	var safety_margin: float = minf(enemy_radius * 0.15, maxf(remaining_half_clearance, 0.0) * 0.25)
	var safe_lateral_tolerance: float = maxf(remaining_half_clearance - safety_margin, 0.0)
	var leaf_depth: float = box_shape.size.z * _collision_shape.global_basis.z.length()
	var minimum_standoff: float = leaf_depth * 0.5 + enemy_radius * 1.5
	return {
		"valid": opening_width > enemy_radius * 2.0,
		"reason": "opening_narrower_than_enemy" if opening_width <= enemy_radius * 2.0 else "",
		"centerline": centerline,
		"traversal_normal": traversal_normal,
		"lateral_axis": lateral_axis,
		"opening_width": opening_width,
		"safe_lateral_tolerance": safe_lateral_tolerance,
		"minimum_standoff": minimum_standoff,
		"geometry_source": geometry_source
	}


func _raycast_doorway_width_side(
	origin: Vector3,
	direction: Vector3,
	distance: float,
	excluded_rids: Array[RID]
) -> Dictionary:
	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		origin,
		origin + direction * distance
	)
	query.exclude = excluded_rids
	query.collide_with_areas = false
	query.collide_with_bodies = true
	return space_state.intersect_ray(query)


func open_for_enemy(enemy_body: CharacterBody3D) -> void:
	request_enemy_passage(enemy_body)


## Returns true when an already-open door is ready for immediate enemy passage.
func request_enemy_passage(enemy_body: CharacterBody3D, enemy_radius: float = 0.0) -> bool:
	if _is_locked or not is_instance_valid(enemy_body):
		return false

	if toggle and interactable:
		_track_enemy_passage(enemy_body)
		return true
	var swing_plan: Dictionary = get_enemy_swing_plan(enemy_body, enemy_radius)
	if bool(swing_plan.get("valid", false)):
		_requested_enemy_open_animation = swing_plan["open_animation"]

	_queue_enemy_passage(enemy_body)
	if interactable and not toggle:
		interact()
	return false


## Removes a queued request when the enemy abandons its current route.
func cancel_enemy_passage(enemy_body: CharacterBody3D) -> void:
	if is_instance_valid(enemy_body):
		_enemy_passage_waiters.erase(enemy_body)


## The movement controller calls this after the enemy has cleared the doorway.
func release_enemy_passage(enemy_body: CharacterBody3D) -> void:
	if not is_instance_valid(enemy_body):
		return
	if _enemy_passage_enemies.has(enemy_body):
		_enemy_passage_enemies.erase(enemy_body)


func interact() -> void:
	if _is_locked or not interactable or animation_player == null:
		return

	interactable = false
	toggle = !toggle

	if toggle:
		if not _enemy_passage_waiters.is_empty():
			var enemy_open_animation: StringName = _requested_enemy_open_animation
			_active_close_animation = &"close_away" if enemy_open_animation == &"open_away" else &"close"
			animation_player.play(enemy_open_animation)
		else:
			_active_close_animation = &"close"
			animation_player.play(&"open")
	else:
		_notify_enemy_passage_closing()
		animation_player.play(_active_close_animation)
		_collision_shape.set_deferred(&"disabled", true)

	await animation_player.animation_finished
	if not toggle:
		_enemy_passage_enemies.clear()
	collision_layer = _closed_collision_layer
	collision_mask = _closed_collision_mask
	_collision_shape.set_deferred(&"disabled", false)
	interactable = true
	if toggle:
		_notify_enemy_passage_ready()
	elif not _enemy_passage_waiters.is_empty():
		call_deferred(&"interact")


# --- ONE-WAY SLAM & LOCK LOGIC ---

func _on_slam_trigger_body_entered(body: Node3D) -> void:
	if not is_one_way or _is_locked or not toggle:
		return

	if body.is_in_group(&"player") or body.name == "Player":
		slam_and_lock()


func slam_and_lock() -> void:
	if _is_locked:
		return

	_is_locked = true
	interactable = false

	if is_in_group(&"enemy_openable_door"):
		remove_from_group(&"enemy_openable_door")
	_enemy_passage_waiters.clear()

	if toggle:
		toggle = false
		_notify_enemy_passage_closing()

		if animation_player != null:
			if animation_player.is_playing():
				await animation_player.animation_finished

			var close_anim: StringName = slam_animation if animation_player.has_animation(slam_animation) else _active_close_animation
			var previous_speed: float = animation_player.speed_scale
			animation_player.speed_scale = slam_speed_scale
			animation_player.play(close_anim)
			_collision_shape.set_deferred(&"disabled", true)

			await animation_player.animation_finished
			animation_player.speed_scale = previous_speed
			_enemy_passage_enemies.clear()

			collision_layer = _closed_collision_layer
			collision_mask = _closed_collision_mask
			_collision_shape.set_deferred(&"disabled", false)

		if slam_audio != null:
			slam_audio.play()

	door_slammed_locked.emit()

# --- HELPER METHODS ---

func _notify_enemy_passage_ready() -> void:
	for index: int in range(_enemy_passage_waiters.size() - 1, -1, -1):
		var enemy_body: CharacterBody3D = _enemy_passage_waiters[index]
		_enemy_passage_waiters.remove_at(index)
		if not is_instance_valid(enemy_body):
			continue
		_track_enemy_passage(enemy_body)
		enemy_passage_ready.emit(enemy_body)


func _queue_enemy_passage(enemy_body: CharacterBody3D) -> void:
	if not _enemy_passage_waiters.has(enemy_body):
		_enemy_passage_waiters.append(enemy_body)


func _notify_enemy_passage_closing() -> void:
	for index: int in range(_enemy_passage_enemies.size() - 1, -1, -1):
		var enemy_body: CharacterBody3D = _enemy_passage_enemies[index]
		if not is_instance_valid(enemy_body):
			_enemy_passage_enemies.remove_at(index)
		else:
			enemy_passage_closing.emit(enemy_body)


func _track_enemy_passage(enemy_body: CharacterBody3D) -> void:
	for index: int in range(_enemy_passage_enemies.size() - 1, -1, -1):
		var registered_enemy: CharacterBody3D = _enemy_passage_enemies[index]
		if not is_instance_valid(registered_enemy):
			_enemy_passage_enemies.remove_at(index)
		elif registered_enemy == enemy_body:
			return

	_enemy_passage_enemies.append(enemy_body)
