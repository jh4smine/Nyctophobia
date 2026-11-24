extends Area3D

const PLAYER_GROUP: StringName = &"player"

@export var door_frame_path: NodePath = ^"../Door3"
@export var door_state_path: NodePath = ^"../Door3/Hinge/StaticBody3D"
@export_range(0.1, 2.0, 0.05) var doorway_clearance: float = 0.75
@export_range(0.0, 0.75, 0.05) var doorway_margin: float = 0.25

var door_fully_open: bool = false
var player_entered_through_door: bool = false

var _tutorial_latched: bool = false
var _player_approached_from_source_side: bool = false
var _player_crossed_through_door: bool = false
var _player_inside_destination_area: bool = false
var _player: CharacterBody3D
var _previous_player_position: Vector3
var _has_previous_player_position: bool = false
var _door_frame: Node3D
var _door_state: StaticBody3D


func _ready() -> void:
	_door_frame = get_node_or_null(door_frame_path) as Node3D
	_door_state = get_node_or_null(door_state_path) as StaticBody3D
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	set_physics_process(true)


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(_player):
		_find_player()
	if not is_instance_valid(_player):
		return

	if not _has_previous_player_position:
		_previous_player_position = _player.global_position
		_has_previous_player_position = true
		_update_door_open_condition()
		return

	_track_doorway_crossing()
	_update_door_open_condition()
	if (
		_player_inside_destination_area
		and _player_crossed_through_door
		and _is_player_clear_of_doorway(_player.global_position)
	):
		player_entered_through_door = true
	_try_activate_tutorial()


func _find_player() -> void:
	var candidate := get_tree().get_first_node_in_group(PLAYER_GROUP) as CharacterBody3D
	if not is_instance_valid(candidate):
		return
	_player = candidate
	_previous_player_position = _player.global_position
	_has_previous_player_position = true


func _track_doorway_crossing() -> void:
	if not is_instance_valid(_door_frame):
		_previous_player_position = _player.global_position
		return

	var current_position: Vector3 = _player.global_position
	var door_normal: Vector3 = _door_frame.global_basis.z.normalized()
	var doorway_axis: Vector3 = _door_frame.global_basis.x.normalized()
	var destination_sign: float = _get_destination_side_sign(door_normal)
	var previous_distance: float = (
		(_previous_player_position - _door_frame.global_position).dot(door_normal)
		* destination_sign
	)
	var current_distance: float = (
		(current_position - _door_frame.global_position).dot(door_normal)
		* destination_sign
	)
	var current_lateral_distance: float = absf(
		(current_position - _door_frame.global_position).dot(doorway_axis)
	)
	if (
		current_distance < -0.15
		and current_lateral_distance <= _doorway_half_width() + doorway_margin
	):
		_player_approached_from_source_side = true

	if previous_distance <= 0.0 and current_distance > 0.0:
		var crossing_fraction: float = clampf(
			-previous_distance / (current_distance - previous_distance),
			0.0,
			1.0
		)
		var crossing_position: Vector3 = _previous_player_position.lerp(
			current_position,
			crossing_fraction
		)
		var lateral_distance: float = absf(
			(crossing_position - _door_frame.global_position).dot(doorway_axis)
		)
		if (
			_player_approached_from_source_side
			and lateral_distance <= _doorway_half_width() + doorway_margin
		):
			_player_crossed_through_door = true
		_player_approached_from_source_side = false
	elif previous_distance > 0.0 and current_distance <= 0.0:
		# A return crossing cancels an uncompleted entry candidate.
		_player_crossed_through_door = false
		_player_approached_from_source_side = false

	_previous_player_position = current_position


func _get_destination_side_sign(door_normal: Vector3) -> float:
	if not is_instance_valid(_door_frame):
		return 1.0
	var destination_offset: float = (
		(global_position - _door_frame.global_position).dot(door_normal)
	)
	return signf(destination_offset) if not is_zero_approx(destination_offset) else 1.0


func _doorway_half_width() -> float:
	if not is_instance_valid(_door_state):
		return 0.5
	var door_collision := _door_state.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if door_collision == null or not (door_collision.shape is BoxShape3D):
		return 0.5
	var box_shape := door_collision.shape as BoxShape3D
	return box_shape.size.x * door_collision.global_basis.x.length() * 0.5


func _is_player_clear_of_doorway(player_position: Vector3) -> bool:
	if not is_instance_valid(_door_frame):
		return false
	var door_normal: Vector3 = _door_frame.global_basis.z.normalized()
	var destination_sign: float = _get_destination_side_sign(door_normal)
	var destination_distance: float = (
		(player_position - _door_frame.global_position).dot(door_normal)
		* destination_sign
	)
	return destination_distance >= doorway_clearance


func _update_door_open_condition() -> void:
	if door_fully_open or not is_instance_valid(_door_state):
		return
	var animation_player := _door_state.get("animation_player") as AnimationPlayer
	if animation_player == null:
		return
	var state_is_open: bool = bool(_door_state.get("toggle"))
	var interaction_is_ready: bool = bool(_door_state.get("interactable"))
	# Door.gd only restores interactable after its AnimationPlayer finishes;
	# toggle && interactable is also its existing fully-open test.
	if state_is_open and interaction_is_ready and not animation_player.is_playing():
		door_fully_open = true


func _on_body_entered(body: Node3D) -> void:
	if not body.is_in_group(PLAYER_GROUP):
		return
	if not is_instance_valid(_player):
		_find_player()
	if body == _player:
		_player_inside_destination_area = true


func _on_body_exited(body: Node3D) -> void:
	if body == _player:
		_player_inside_destination_area = false
		if not player_entered_through_door:
			_player_crossed_through_door = false
			_player_approached_from_source_side = false


func _try_activate_tutorial() -> void:
	if _tutorial_latched or not door_fully_open or not player_entered_through_door:
		return
	if not is_instance_valid(_player) or not _player.has_method(&"request_door3_peek_tutorial"):
		return
	_tutorial_latched = true
	_player.call(&"request_door3_peek_tutorial")
